/* tests/libstring.c - tests for libstring.asm */

#include <stdio.h>
#include <string.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    char *data;
    size_t len;
    size_t cap;
} str_t;

str_t *string_init(void);
long string_length(str_t *s);
long string_capacity(str_t *s);
long string_at(str_t *s, size_t index);
long string_destroy(str_t *s);
long string_compare(str_t *a, str_t *b);
long string_concat(str_t *dest, str_t *src);
long string_find(str_t *s, const char *needle, size_t needle_len);
long string_insert(str_t *s, const char *buf, size_t len, size_t index);
long string_remove(str_t *s, size_t index, size_t count);
long string_trim(str_t *s);
long string_clear(str_t *s);
long string_to_upper(str_t *s);
long string_to_lower(str_t *s);
long string_append(str_t *s, const char *buf, size_t len);
long string_prepend(str_t *s, const char *buf, size_t len);
str_t *string_clone(str_t *s);
str_t *string_from_bytes(const char *buf, size_t len);
const char *string_data(str_t *s);
long string_reserve(str_t *s, size_t min_capacity);
long string_starts_with(str_t *s, const char *buf, size_t len);
long string_ends_with(str_t *s, const char *buf, size_t len);
str_t *string_substr(str_t *s, size_t offset, size_t len);
long string_rfind(str_t *s, const char *needle, size_t len);
long string_compare_lex(str_t *a, str_t *b);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static str_t *make(const char *text)
{
    str_t *s = string_init();
    if (s != NULL && text[0] != '\0')
        string_append(s, text, strlen(text));
    return s;
}

static int is(str_t *s, const char *text)
{
    size_t len = strlen(text);
    return s != NULL && s->len == len && memcmp(s->data, text, len) == 0;
}

#define CHECK_STR(s, text) do { \
    const char *expect = (text); \
    if (!is((s), expect)) { \
        printf("FAIL %s:%d: %s is not \"%s\" (len %zu, contents \"%.*s\")\n", \
               __FILE__, __LINE__, #s, expect, (s)->len, (int)(s)->len, (s)->data); \
        failures++; \
    } \
} while (0)

static void test_byte_string_helpers(void)
{
    char bytes[] = "a\0a\0a";
    char large[9000];
    memset(large, 'x', sizeof large);
    str_t *s = string_from_bytes(bytes, sizeof bytes - 1);
    str_t *big = string_from_bytes(large, sizeof large);
    str_t *empty = string_from_bytes(NULL, 0);
    CHECK((intptr_t)s > 0);
    CHECK((intptr_t)big > 0);
    CHECK((intptr_t)empty > 0);
    if ((intptr_t)s > 0) {
        bytes[0] = 'z';                 /* constructor owns a copy */
        CHECK(string_length(s) == 5);
        CHECK(string_data(s) == s->data);
        CHECK(memcmp(string_data(s), "a\0a\0a", 5) == 0);

        const char *borrowed = string_data(s);
        long capacity = string_capacity(s);
        CHECK(string_reserve(s, capacity) == 0);
        CHECK(string_reserve(s, 0) == 0);
        CHECK(string_data(s) == borrowed);
        CHECK(string_capacity(s) == capacity);
        CHECK(string_reserve(s, SIZE_MAX) == -1);
        CHECK(string_data(s) == borrowed);
        CHECK(string_capacity(s) == capacity);
        CHECK(string_reserve(s, 10000) == 0);
        CHECK(string_capacity(s) >= 10000);
        CHECK(string_length(s) == 5);
        CHECK(memcmp(string_data(s), "a\0a\0a", 5) == 0);

        CHECK(string_starts_with(s, "a\0", 2) == 1);
        CHECK(string_ends_with(s, "\0a", 2) == 1);
        CHECK(string_starts_with(s, "\0a", 2) == 0);
        CHECK(string_ends_with(s, "a\0", 2) == 0);
        CHECK(string_starts_with(s, "abcdef", 6) == 0);
        CHECK(string_ends_with(s, "abcdef", 6) == 0);
        CHECK(string_starts_with(s, "", 0) == 1);
        CHECK(string_ends_with(s, "", 0) == 1);
        CHECK(string_starts_with(s, NULL, 0) == -1);
        CHECK(string_ends_with(s, NULL, 0) == -1);

        CHECK(string_rfind(s, "a\0a", 3) == 2); /* overlapping matches */
        CHECK(string_rfind(s, "a\0a\0a", 5) == 0);
        CHECK(string_rfind(s, "a", 1) == 4);
        CHECK(string_rfind(s, "", 0) == 5);
        CHECK(string_rfind(s, "z", 1) == -1);
        CHECK(string_rfind(s, "abcdef", 6) == -1);
        CHECK(string_rfind(s, NULL, 0) == -1);

        str_t *part = string_substr(s, 1, 3);
        str_t *end = string_substr(s, 5, 0);
        str_t *prefix = string_substr(s, 0, 2);
        CHECK((intptr_t)part > 0);
        CHECK((intptr_t)end > 0);
        CHECK((intptr_t)prefix > 0);
        if ((intptr_t)part > 0) {
            CHECK(string_data(part) != string_data(s) + 1);
            CHECK(string_length(part) == 3);
            CHECK(memcmp(string_data(part), "\0a\0", 3) == 0);
            CHECK(string_compare_lex(part, s) == -1);
            CHECK(string_compare_lex(s, part) == 1);
            string_destroy(part);
        }
        if ((intptr_t)end > 0) {
            CHECK(string_length(end) == 0);
            CHECK(string_compare_lex(end, s) == -1);
            string_destroy(end);
        }
        if ((intptr_t)prefix > 0) {
            CHECK(string_compare_lex(prefix, s) == -1);
            CHECK(string_compare_lex(s, prefix) == 1);
            string_destroy(prefix);
        }
        CHECK((intptr_t)string_substr(s, 6, 0) == -1);
        CHECK((intptr_t)string_substr(s, 1, SIZE_MAX) == -1);
        CHECK((intptr_t)string_substr(s, SIZE_MAX, 1) == -1);
        CHECK(string_compare_lex(s, s) == 0);
        CHECK(string_compare_lex(s, NULL) == -2);
        str_t *high = string_from_bytes("\xff", 1);
        CHECK((intptr_t)high > 0);
        if ((intptr_t)high > 0) {
            CHECK(string_compare_lex(high, s) == 1); /* unsigned byte order */
            string_destroy(high);
        }
        string_destroy(s);
    }
    if ((intptr_t)big > 0) {
        CHECK(string_length(big) == (long)sizeof large);
        CHECK(memcmp(string_data(big), large, sizeof large) == 0);
        string_destroy(big);
    }
    if ((intptr_t)empty > 0) {
        CHECK(string_length(empty) == 0);
        CHECK(string_compare_lex(empty, empty) == 0);
        CHECK(string_rfind(empty, "", 0) == 0);
        CHECK(string_rfind(empty, "a", 1) == -1);
        string_destroy(empty);
    }
    CHECK((intptr_t)string_from_bytes(NULL, 1) == -1);
    CHECK((intptr_t)string_from_bytes("a", SIZE_MAX) == -1);
    CHECK(string_data(NULL) == NULL);
    CHECK(string_reserve(NULL, 0) == -1);
    CHECK(string_starts_with(NULL, "a", 1) == -1);
    CHECK(string_ends_with(NULL, "a", 1) == -1);
    CHECK((intptr_t)string_substr(NULL, 0, 0) == -1);
    CHECK(string_rfind(NULL, "a", 1) == -1);
    CHECK(string_compare_lex(NULL, NULL) == -2);
}

int main(void)
{
    test_byte_string_helpers();
    /*
     * string_init, string_length, string_capacity, string_at
     */
    str_t *s = string_init();
    CHECK(s != NULL);
    CHECK(s->data != NULL);
    CHECK(string_length(s) == 0);
    CHECK(string_capacity(s) == 4096);
    CHECK(string_at(s, 0) == -1);          /* empty string */

    CHECK(string_length(NULL) == -1);
    CHECK(string_capacity(NULL) == -1);
    CHECK(string_at(NULL, 0) == -1);

    string_destroy(s);

    /*
     * append, prepend and insert
     */
    s = make("hello");
    CHECK_STR(s, "hello");
    CHECK(string_at(s, 0) == 'h');
    CHECK(string_at(s, 4) == 'o');
    CHECK(string_at(s, 5) == -1);
    CHECK(string_at(s, 100) == -1);

    CHECK(string_append(s, "", 0) == 0);  /* empty append changes nothing */
    CHECK_STR(s, "hello");

    CHECK(string_append(s, ", world", 7) == 0);
    CHECK_STR(s, "hello, world");

    CHECK(string_append(NULL, "x", 1) == -1);
    CHECK(string_append(s, NULL, 0) == -1);

    CHECK(string_prepend(s, ">> ", 3) == 0);
    CHECK_STR(s, ">> hello, world");

    CHECK(string_prepend(s, "", 0) == 0);
    CHECK_STR(s, ">> hello, world");

    CHECK(string_prepend(NULL, "x", 1) == -1);
    CHECK(string_prepend(s, NULL, 0) == -1);

    CHECK(string_insert(s, "there ", 6, 3) == 0);
    CHECK_STR(s, ">> there hello, world");

    CHECK(string_insert(s, "!", 1, s->len) == 0); /* insert at the end */
    CHECK_STR(s, ">> there hello, world!");

    CHECK(string_insert(s, "X", 1, 0) == 0);
    CHECK_STR(s, "X>> there hello, world!");

    CHECK(string_insert(s, "", 0, 0) == 0);       /* empty insert */
    CHECK_STR(s, "X>> there hello, world!");

    CHECK(string_insert(s, "x", 1, s->len + 1) == -1); /* out of bounds */
    CHECK(string_insert(NULL, "x", 1, 0) == -1);
    CHECK(string_insert(s, NULL, 0, 0) == -1);
    string_destroy(s);

    /*
     * growth past the initial 4096 byte capacity
     */
    s = string_init();
    for (int i = 0; i < 5000; i++)
        CHECK(string_append(s, "a", 1) == 0);

    CHECK(string_length(s) == 5000);
    CHECK(string_capacity(s) >= 8192);
    for (int i = 0; i < 5000; i++)
        CHECK(s->data[i] == 'a');
    CHECK(string_insert(s, "middle", 6, 1000) == 0);
    CHECK(string_length(s) == 5006);
    CHECK(memcmp(s->data + 1000, "middle", 6) == 0);
    string_destroy(s);

    /*
     * string_remove
     */
    s = make("abcdef");
    CHECK(string_remove(s, 1, 2) == 0);
    CHECK_STR(s, "adef");

    CHECK(string_remove(s, 0, 0) == 0);   /* nothing removed */
    CHECK_STR(s, "adef");

    CHECK(string_remove(s, 3, 1) == 0);
    CHECK_STR(s, "ade");

    CHECK(string_remove(s, s->len, 0) == 0); /* index at the end, empty range */
    CHECK_STR(s, "ade");

    CHECK(string_remove(s, 2, 2) == -1);  /* past the end */
    CHECK_STR(s, "ade");

    CHECK(string_remove(s, s->len + 1, 0) == -1);
    CHECK(string_remove(NULL, 0, 1) == -1);

    CHECK(string_remove(s, 0, 3) == 0);   /* remove everything */
    CHECK_STR(s, "");
    CHECK(string_length(s) == 0);
    CHECK(string_remove(s, 0, 1) == -1);  /* empty string */
    string_destroy(s);

    /*
     * string_trim
     */
    s = make("  hello  ");
    CHECK(string_trim(s) == 0);
    CHECK_STR(s, "hello");

    s = make("\t\n\v\f\r hello \r\n\v\f\t");
    CHECK(string_trim(s) == 0);
    CHECK_STR(s, "hello");

    CHECK(string_trim(s) == 0);           /* already trimmed */
    CHECK_STR(s, "hello");

    s = make(" a b ");
    CHECK(string_trim(s) == 0);
    CHECK_STR(s, "a b");                  /* inner spaces are kept */

    s = make("   ");
    CHECK(string_trim(s) == 0);
    CHECK_STR(s, "");
    CHECK(string_length(s) == 0);

    s = make("");
    CHECK(string_trim(s) == 0);
    CHECK_STR(s, "");

    CHECK(string_trim(NULL) == -1);
    string_destroy(s);

    /*
     * string_clear
     */
    s = make("abcdef");
    CHECK(string_clear(s) == 0);
    CHECK(string_length(s) == 0);
    CHECK(string_at(s, 0) == -1);
    CHECK(string_capacity(s) == 4096);    /* capacity is kept */

    CHECK(string_append(s, "xy", 2) == 0);
    CHECK_STR(s, "xy");
    CHECK(string_clear(s) == 0);
    CHECK_STR(s, "");

    CHECK(string_clear(NULL) == -1);
    string_destroy(s);

    /*
     * string_compare
     */
    str_t *a = make("abc");
    str_t *b = make("abc");
    str_t *c = make("abd");
    str_t *d = make("ab");
    str_t *e = make("");

    CHECK(string_compare(a, b) == 0);
    CHECK(string_compare(a, a) == 0);
    CHECK(string_compare(a, c) == 1);     /* different byte */
    CHECK(string_compare(a, d) == 1);     /* different length */
    CHECK(string_compare(e, e) == 0);     /* both empty */
    CHECK(string_compare(a, e) == 1);
    CHECK(string_compare(NULL, b) == 1);
    CHECK(string_compare(a, NULL) == 1);
    CHECK(string_compare(NULL, NULL) == 1);

    string_destroy(a);
    string_destroy(b);
    string_destroy(c);
    string_destroy(d);
    string_destroy(e);

    /*
     * string_find
     */
    s = make("hello world");
    CHECK(string_find(s, "hello", 5) == 0);
    CHECK(string_find(s, "world", 5) == 6);
    CHECK(string_find(s, "o", 1) == 4);
    CHECK(string_find(s, "lo w", 4) == 3);
    CHECK(string_find(s, "hello world", 11) == 0);
    CHECK(string_find(s, "d", 1) == 10);
    CHECK(string_find(s, "xyz", 3) == -1);
    CHECK(string_find(s, "", 0) == 0);    /* empty needle */
    CHECK(string_find(s, "hello world!", 12) == -1); /* needle too long */
    CHECK(string_find(NULL, "a", 1) == -1);
    CHECK(string_find(s, NULL, 1) == -1);

    s = make("");
    CHECK(string_find(s, "a", 1) == -1);  /* empty string */
    CHECK(string_find(s, "", 0) == 0);
    string_destroy(s);

    /* find works on bytes, so an embedded NUL can be searched */
    s = string_init();
    CHECK(string_append(s, "a\0b", 3) == 0);
    CHECK(string_find(s, "\0", 1) == 1);
    CHECK(string_find(s, "b", 1) == 2);
    string_destroy(s);

    /*
     * string_concat
     */
    a = make("foo");
    b = make("bar");
    CHECK(string_concat(a, b) == 0);
    CHECK_STR(a, "foobar");
    CHECK_STR(b, "bar");                  /* source is unchanged */

    CHECK(string_concat(a, b) == 0);
    CHECK_STR(a, "foobarbar");

    CHECK(string_concat(a, a) == -1);     /* same struct */
    CHECK(string_concat(NULL, b) == -1);
    CHECK(string_concat(a, NULL) == -1);

    c = make("");
    CHECK(string_concat(a, c) == 0);      /* empty source */
    CHECK_STR(a, "foobarbar");

    for (int i = 0; i < 2000; i++)
        CHECK(string_append(c, "z", 1) == 0);
    CHECK(string_concat(a, c) == 0);
    CHECK(string_length(a) == 9 + 2000);
    CHECK(memcmp(a->data + 9, c->data, 2000) == 0);
    CHECK(memcmp(a->data, "foobarbar", 9) == 0); /* prefix is unchanged */

    string_destroy(a);
    string_destroy(b);
    string_destroy(c);

    /*
     * string_clone
     */
    a = make("clone me");
    b = string_clone(a);
    CHECK(b != NULL);
    CHECK((long)b > 0);
    CHECK(b != a);
    CHECK(b->data != a->data);
    CHECK(string_length(b) == string_length(a));
    CHECK_STR(b, "clone me");

    CHECK(string_append(b, "!", 1) == 0);
    CHECK_STR(b, "clone me!");
    CHECK_STR(a, "clone me");             /* original is unchanged */
    string_destroy(a);
    string_destroy(b);

    a = make("");
    b = string_clone(a);
    CHECK(b != NULL);
    CHECK_STR(b, "");
    CHECK(string_length(b) == 0);
    string_destroy(a);
    string_destroy(b);

    CHECK((long)string_clone(NULL) == -1);

    /*
     * string_to_upper
     */
    s = make("Hello, World! 123 [a-z]");
    CHECK(string_to_upper(s) == 0);
    CHECK_STR(s, "HELLO, WORLD! 123 [A-Z]");
    CHECK(string_to_upper(s) == 0);       /* already uppercase */
    CHECK_STR(s, "HELLO, WORLD! 123 [A-Z]");
    string_destroy(s);

    s = make("");
    CHECK(string_to_upper(s) == 0);
    CHECK_STR(s, "");
    string_destroy(s);

    s = string_init();
    CHECK(string_append(s, "\x80\xE0""ab", 4) == 0);
    CHECK(string_to_upper(s) == 0);
    CHECK((unsigned char)s->data[0] == 0x80);
    CHECK((unsigned char)s->data[1] == 0xE0);
    CHECK(s->data[2] == 'A' && s->data[3] == 'B');
    string_destroy(s);

    CHECK(string_to_upper(NULL) == -1);

    /*
     * string_to_lower
     */
    s = make("Hello, World! 123 [A-Z]");
    CHECK(string_to_lower(s) == 0);
    CHECK_STR(s, "hello, world! 123 [a-z]");
    CHECK(string_to_lower(s) == 0);       /* already lowercase */
    CHECK_STR(s, "hello, world! 123 [a-z]");
    string_destroy(s);

    s = make("");
    CHECK(string_to_lower(s) == 0);
    CHECK_STR(s, "");
    string_destroy(s);

    CHECK(string_to_lower(NULL) == -1);

    /*
     * string_destroy
     */
    CHECK(string_destroy(NULL) == 0);
    s = make("");
    CHECK(string_destroy(s) == 0);

    if (failures == 0) {
        printf("libstring: all tests passed\n");
    } else {
        printf("libstring: %d test(s) failed\n", failures);
    }
    return failures != 0;
}
