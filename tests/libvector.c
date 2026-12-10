/* tests/libvector.c - tests for libvector.asm */

#include <stdio.h>
#include <string.h>
#include <stddef.h>

typedef struct {
    void *data;
    size_t len;
    size_t cap;
    size_t elem;
} vec_t;

vec_t *vector_init(size_t elem_size);
long vector_destroy(vec_t *v);
void *vector_at(vec_t *v, size_t index);
long vector_push(vec_t *v, const void *elem);
long vector_pop(vec_t *v, void *dest);
long vector_insert(vec_t *v, const void *elem, size_t index);
long vector_remove(vec_t *v, size_t index, size_t count);
long vector_set(vec_t *v, size_t index, const void *elem);
long vector_length(vec_t *v);
long vector_capacity(vec_t *v);
long vector_clear(vec_t *v);
long vector_reserve(vec_t *v, size_t minimum);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static int int_at(vec_t *v, size_t index, int value)
{
    int *p = vector_at(v, index);
    return p != NULL && *p == value;
}

int main(void)
{
    /*
     * vector_init, length, capacity, at, destroy
     */
    vec_t *v = vector_init(sizeof(int));
    CHECK(v != NULL);
    CHECK((long)v > 0);
    CHECK(v->data != NULL);
    CHECK(v->elem == sizeof(int));
    CHECK(vector_length(v) == 0);
    CHECK(vector_capacity(v) == 16);
    CHECK(vector_at(v, 0) == NULL);
    CHECK(vector_at(NULL, 0) == NULL);
    CHECK(vector_length(NULL) == -1);
    CHECK(vector_capacity(NULL) == -1);
    CHECK(vector_destroy(NULL) == 0);

    /*
     * vector_push, growth and element access
     */
    for (int i = 0; i < 16; i++)
        CHECK(vector_push(v, &i) == 0);

    CHECK(vector_length(v) == 16);
    CHECK(vector_capacity(v) == 16);      /* full but not grown yet */
    for (int i = 0; i < 16; i++)
        CHECK(int_at(v, i, i));
    CHECK(vector_at(v, 16) == NULL);
    CHECK((int *)vector_at(v, 1) == (int *)v->data + 1);

    int val = 16;
    CHECK(vector_push(v, &val) == 0);     /* this push grows the buffer */
    CHECK(vector_length(v) == 17);
    CHECK(vector_capacity(v) == 32);
    for (int i = 0; i < 17; i++)
        CHECK(int_at(v, i, i));

    for (int i = 17; i < 100; i++)
        CHECK(vector_push(v, &i) == 0);
    CHECK(vector_length(v) == 100);
    CHECK(vector_capacity(v) >= 100);
    for (int i = 0; i < 100; i++)
        CHECK(int_at(v, i, i));

    CHECK(vector_push(NULL, &val) == -1);
    CHECK(vector_push(v, NULL) == -1);
    CHECK(vector_length(v) == 100);       /* failed pushes changed nothing */

    /*
     * vector_pop
     */
    int out = -1;
    CHECK(vector_pop(v, &out) == 0);
    CHECK(out == 99);
    CHECK(vector_length(v) == 99);
    CHECK(vector_at(v, 99) == NULL);

    CHECK(vector_pop(v, NULL) == 0);      /* drop without a destination */
    CHECK(vector_length(v) == 98);
    CHECK(int_at(v, 97, 97));

    CHECK(vector_pop(NULL, &out) == -1);

    /*
     * vector_insert
     */
    vec_t *ins = vector_init(sizeof(int));
    for (int i = 0; i < 5; i++)
        CHECK(vector_push(ins, &i) == 0);

    val = 99;
    CHECK(vector_insert(ins, &val, 0) == 0);      /* at the start */
    CHECK(vector_length(ins) == 6);
    CHECK(int_at(ins, 0, 99));
    CHECK(int_at(ins, 1, 0));

    val = 55;
    CHECK(vector_insert(ins, &val, 3) == 0);      /* in the middle */
    CHECK(vector_length(ins) == 7);
    CHECK(int_at(ins, 3, 55));
    CHECK(int_at(ins, 2, 1));
    CHECK(int_at(ins, 4, 2));

    val = 77;
    CHECK(vector_insert(ins, &val, vector_length(ins)) == 0); /* at the end */
    CHECK(int_at(ins, 7, 77));

    CHECK(vector_insert(ins, &val, vector_length(ins) + 1) == -1);
    CHECK(vector_insert(ins, NULL, 0) == -1);
    CHECK(vector_insert(NULL, &val, 0) == -1);

    vec_t *empty = vector_init(sizeof(int));
    CHECK(vector_insert(empty, &val, 0) == 0);    /* insert into empty */
    CHECK(vector_length(empty) == 1);
    CHECK(int_at(empty, 0, 77));
    vector_destroy(empty);
    vector_destroy(ins);

    /* insert into a full vector grows it and keeps the order */
    vec_t *full = vector_init(sizeof(int));
    for (int i = 0; i < 16; i++)
        CHECK(vector_push(full, &i) == 0);
    val = 123;
    CHECK(vector_insert(full, &val, 0) == 0);
    CHECK(vector_capacity(full) == 32);
    CHECK(vector_length(full) == 17);
    CHECK(int_at(full, 0, 123));
    for (int i = 0; i < 16; i++)
        CHECK(int_at(full, i + 1, i));
    vector_destroy(full);

    /*
     * vector_remove
     */
    vec_t *rem = vector_init(sizeof(int));
    for (int i = 0; i < 10; i++)
        CHECK(vector_push(rem, &i) == 0);

    CHECK(vector_remove(rem, 2, 3) == 0);          /* middle block */
    CHECK(vector_length(rem) == 7);
    CHECK(int_at(rem, 0, 0));
    CHECK(int_at(rem, 1, 1));
    CHECK(int_at(rem, 2, 5));
    CHECK(int_at(rem, 6, 9));

    CHECK(vector_remove(rem, 0, 0) == 0);          /* empty range */
    CHECK(vector_length(rem) == 7);

    CHECK(vector_remove(rem, 6, 1) == 0);          /* last element */
    CHECK(vector_length(rem) == 6);
    CHECK(int_at(rem, 5, 8));

    CHECK(vector_remove(rem, 0, 1) == 0);          /* first element */
    CHECK(int_at(rem, 0, 1));
    CHECK(vector_length(rem) == 5);

    CHECK(vector_remove(rem, vector_length(rem), 0) == 0); /* index at end */
    CHECK(vector_remove(rem, vector_length(rem), 1) == -1);
    CHECK(vector_remove(rem, 3, 10) == -1);        /* past the end */
    CHECK(vector_remove(rem, 6, 0) == -1);
    CHECK(vector_remove(NULL, 0, 1) == -1);
    CHECK(vector_length(rem) == 5);

    CHECK(vector_remove(rem, 0, 5) == 0);          /* everything */
    CHECK(vector_length(rem) == 0);
    CHECK(vector_at(rem, 0) == NULL);
    CHECK(vector_remove(rem, 0, 1) == -1);         /* empty vector */
    vector_destroy(rem);

    /*
     * vector_set
     */
    vec_t *set = vector_init(sizeof(int));
    for (int i = 0; i < 4; i++)
        CHECK(vector_push(set, &i) == 0);

    val = 42;
    CHECK(vector_set(set, 0, &val) == 0);
    CHECK(int_at(set, 0, 42));

    val = 24;
    CHECK(vector_set(set, 3, &val) == 0);
    CHECK(int_at(set, 3, 24));

    CHECK(vector_set(set, 4, &val) == -1);         /* index == length */
    CHECK(vector_set(set, 100, &val) == -1);
    CHECK(vector_set(set, 0, NULL) == -1);
    CHECK(vector_set(NULL, 0, &val) == -1);
    CHECK(int_at(set, 0, 42));                     /* failed sets changed nothing */
    vector_destroy(set);

    /*
     * vector_reserve
     */
    vec_t *res = vector_init(sizeof(int));
    CHECK(vector_reserve(res, 10) == 0);           /* below capacity */
    CHECK(vector_capacity(res) == 16);
    CHECK(vector_reserve(res, 16) == 0);           /* equal capacity */
    CHECK(vector_capacity(res) == 16);
    CHECK(vector_reserve(res, 17) == 0);           /* doubles */
    CHECK(vector_capacity(res) == 32);
    CHECK(vector_reserve(res, 100) == 0);          /* grows to the request */
    CHECK(vector_capacity(res) == 100);
    CHECK(vector_reserve(res, 50) == 0);           /* below capacity */
    CHECK(vector_capacity(res) == 100);
    CHECK(vector_reserve(res, 0) == 0);
    CHECK(vector_capacity(res) == 100);

    for (int i = 0; i < 100; i++)
        CHECK(vector_push(res, &i) == 0);
    CHECK(vector_capacity(res) == 100);            /* no growth needed */
    val = 100;
    CHECK(vector_push(res, &val) == 0);            /* one more grows it */
    CHECK(vector_capacity(res) == 200);
    for (int i = 0; i <= 100; i++)
        CHECK(int_at(res, i, i));

    CHECK(vector_reserve(NULL, 10) == -1);
    vector_destroy(res);

    /*
     * vector_clear
     */
    vec_t *clr = vector_init(sizeof(int));
    for (int i = 0; i < 20; i++)
        CHECK(vector_push(clr, &i) == 0);

    CHECK(vector_clear(clr) == 0);
    CHECK(vector_length(clr) == 0);
    CHECK(vector_capacity(clr) == 32);             /* capacity is kept */
    CHECK(vector_at(clr, 0) == NULL);

    val = 5;
    CHECK(vector_push(clr, &val) == 0);            /* usable again */
    CHECK(vector_length(clr) == 1);
    CHECK(int_at(clr, 0, 5));

    CHECK(vector_clear(clr) == 0);                 /* already empty */
    CHECK(vector_clear(NULL) == -1);
    vector_destroy(clr);

    /*
     * other element sizes: char
     */
    vec_t *chars = vector_init(sizeof(char));
    CHECK(chars->elem == 1);
    for (int i = 0; i < 260; i++) {
        char ch = (char)('a' + i % 26);
        CHECK(vector_push(chars, &ch) == 0);
    }
    CHECK(vector_length(chars) == 260);
    for (int i = 0; i < 260; i++)
        CHECK(*(char *)vector_at(chars, i) == 'a' + i % 26);
    vector_destroy(chars);

    /*
     * other element sizes: double
     */
    vec_t *doubles = vector_init(sizeof(double));
    CHECK(doubles->elem == sizeof(double));
    for (int i = 0; i < 20; i++) {
        double d = i * 0.5;
        CHECK(vector_push(doubles, &d) == 0);
    }
    for (int i = 0; i < 20; i++)
        CHECK(*(double *)vector_at(doubles, i) == i * 0.5);
    vector_destroy(doubles);

    /*
     * other element sizes: struct with padding
     */
    typedef struct {
        char tag;
        int value;
    } item_t;

    vec_t *items = vector_init(sizeof(item_t));
    CHECK(items->elem == sizeof(item_t));
    for (int i = 0; i < 40; i++) {
        item_t it = { (char)i, i * 10 };
        CHECK(vector_push(items, &it) == 0);
    }
    CHECK(vector_length(items) == 40);
    for (int i = 0; i < 40; i++) {
        item_t *p = vector_at(items, i);
        CHECK(p != NULL);
        CHECK(p->tag == (char)i);
        CHECK(p->value == i * 10);
    }

    item_t ins_item = { 'X', 1234 };
    CHECK(vector_insert(items, &ins_item, 10) == 0);
    CHECK(vector_length(items) == 41);
    CHECK(((item_t *)vector_at(items, 10))->value == 1234);
    CHECK(((item_t *)vector_at(items, 11))->tag == 10);

    CHECK(vector_remove(items, 10, 1) == 0);
    CHECK(vector_length(items) == 40);
    CHECK(((item_t *)vector_at(items, 10))->tag == 10);
    vector_destroy(items);

    /*
     * rejected initialisation
     */
    CHECK((long)vector_init(0) < 0);
    CHECK((long)vector_init((size_t)1 << 60) < 0); /* element size overflow */

    /*
     * null argument checks
     */
    val = 1;
    CHECK(vector_push(NULL, &val) == -1);
    CHECK(vector_pop(NULL, &out) == -1);
    CHECK(vector_insert(NULL, &val, 0) == -1);
    CHECK(vector_remove(NULL, 0, 1) == -1);
    CHECK(vector_set(NULL, 0, &val) == -1);
    CHECK(vector_length(NULL) == -1);
    CHECK(vector_capacity(NULL) == -1);
    CHECK(vector_clear(NULL) == -1);
    CHECK(vector_reserve(NULL, 1) == -1);
    CHECK(vector_at(NULL, 0) == NULL);
    CHECK(vector_destroy(NULL) == 0);

    vector_destroy(v);

    if (failures == 0) {
        printf("libvector: all tests passed\n");
    } else {
        printf("libvector: %d test(s) failed\n", failures);
    }
    return failures != 0;
}
