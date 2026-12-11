/* tests/libconvert.c - tests for libconvert.asm */

#include <stdint.h>
#include <stdio.h>
#include <string.h>

long convert_parse_i64(const char *buf, size_t len, int64_t *out);
long convert_parse_u64(const char *buf, size_t len, uint64_t *out);
long convert_format_i64(int64_t value, char *buf, size_t cap);
long convert_format_u64(uint64_t value, char *buf, size_t cap);
long convert_parse_hex_u64(const char *buf, size_t len, uint64_t *out);
long convert_format_hex_u64(uint64_t value, char *buf, size_t cap);
long convert_parse_bool(const char *buf, size_t len, uint8_t *out);
long convert_format_bool(uint64_t value, char *buf, size_t cap);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static void test_parse(void)
{
    const char raw[] = {'-', '4', '2'};
    int64_t i = 0;
    uint64_t u = 0;
    CHECK(convert_parse_i64(raw, sizeof raw, &i) == 0 && i == -42);
    CHECK(convert_parse_i64("+00042", 6, &i) == 0 && i == 42);
    CHECK(convert_parse_i64("-0", 2, &i) == 0 && i == 0);
    CHECK(convert_parse_i64("9223372036854775807", 19, &i) == 0 && i == INT64_MAX);
    CHECK(convert_parse_i64("-9223372036854775808", 20, &i) == 0 && i == INT64_MIN);
    CHECK(convert_parse_u64("0", 1, &u) == 0 && u == 0);
    CHECK(convert_parse_u64("18446744073709551615", 20, &u) == 0 && u == UINT64_MAX);
    const char padded_max[] = "00000000000000000000000" "18446744073709551615";
    CHECK(convert_parse_u64(padded_max, sizeof padded_max - 1, &u) == 0 && u == UINT64_MAX);

    i = 123;
    u = 456;
    CHECK(convert_parse_i64("9223372036854775808", 19, &i) == -1 && i == 123);
    CHECK(convert_parse_i64("-9223372036854775809", 20, &i) == -1 && i == 123);
    CHECK(convert_parse_u64("18446744073709551616", 20, &u) == -1 && u == 456);
    CHECK(convert_parse_u64("184467440737095516150", 21, &u) == -1 && u == 456);
    CHECK(convert_parse_i64("-", 1, &i) == -1 && i == 123);
    CHECK(convert_parse_i64("+", 1, &i) == -1 && i == 123);
    CHECK(convert_parse_i64("1\0", 2, &i) == -1 && i == 123);
    CHECK(convert_parse_i64(" 1", 2, &i) == -1 && i == 123);
    CHECK(convert_parse_i64("1\n", 2, &i) == -1 && i == 123);
    CHECK(convert_parse_u64("+1", 2, &u) == -1 && u == 456);
    CHECK(convert_parse_u64("-1", 2, &u) == -1 && u == 456);
    CHECK(convert_parse_u64("0x10", 4, &u) == -1 && u == 456);
    CHECK(convert_parse_u64("", 0, &u) == -1 && u == 456);
    CHECK(convert_parse_i64(NULL, 1, &i) == -1 && i == 123);
    CHECK(convert_parse_u64("1", 1, NULL) == -1);
}

static void test_format(void)
{
    char buf[21];
    memset(buf, '!', sizeof buf);
    CHECK(convert_format_i64(INT64_MIN, buf, 19) == -1);
    CHECK(convert_format_u64(UINT64_MAX, buf, 19) == -1);
    CHECK(memcmp(buf, "!!!!!!!!!!!!!!!!!!!!!", sizeof buf) == 0);
    CHECK(convert_format_i64(0, buf, 0) == -1 && buf[0] == '!');
    CHECK(convert_format_u64(1, NULL, 1) == -1);
    CHECK(convert_format_u64(0, buf, 1) == 1 && buf[0] == '0' && buf[1] == '!');
    CHECK(convert_format_i64(-42, buf, 3) == 3 && memcmp(buf, "-42!", 4) == 0);
    CHECK(convert_format_i64(INT64_MAX, buf, 19) == 19 && memcmp(buf, "9223372036854775807!", 20) == 0);
    CHECK(convert_format_i64(INT64_MIN, buf, 20) == 20 && memcmp(buf, "-9223372036854775808!", 21) == 0);
    CHECK(convert_format_u64(UINT64_MAX, buf, 20) == 20 && memcmp(buf, "18446744073709551615!", 21) == 0);

    const uint64_t values[] = {0, 1, 10, 999, UINT64_C(10000000000000000000), UINT64_MAX};
    for (size_t j = 0; j < sizeof values / sizeof values[0]; ++j) {
        uint64_t parsed = 0;
        long len = convert_format_u64(values[j], buf, sizeof buf);
        CHECK(len > 0);
        if (len > 0)
            CHECK(convert_parse_u64(buf, (size_t)len, &parsed) == 0 && parsed == values[j]);
    }
}

static void test_hex(void)
{
    uint64_t value = 0;
    char buf[17] = "!!!!!!!!!!!!!!!!";
    const char raw[] = {'0', 'X', 'a', 'B', 'C'};
    CHECK(convert_parse_hex_u64(raw, sizeof raw, &value) == 0 && value == 0xabc);
    CHECK(convert_parse_hex_u64("0", 1, &value) == 0 && value == 0);
    CHECK(convert_parse_hex_u64("000FFFFFFFFFFFFFFFF", 19, &value) == 0 && value == UINT64_MAX);
    CHECK(convert_parse_hex_u64("10000000000000000", 17, &value) == -1 && value == UINT64_MAX);
    CHECK(convert_parse_hex_u64("0x", 2, &value) == -1 && value == UINT64_MAX);
    CHECK(convert_parse_hex_u64("0xg", 3, &value) == -1 && value == UINT64_MAX);
    CHECK(convert_parse_hex_u64("+a", 2, &value) == -1 && value == UINT64_MAX);
    CHECK(convert_format_hex_u64(UINT64_MAX, buf, 15) == -1 && buf[0] == '!');
    CHECK(convert_format_hex_u64(UINT64_MAX, buf, 16) == 16);
    CHECK(memcmp(buf, "ffffffffffffffff", 17) == 0);
    CHECK(convert_format_hex_u64(0xabc, buf, 3) == 3 && memcmp(buf, "abcf", 4) == 0);
    CHECK(convert_parse_hex_u64(buf, 3, &value) == 0 && value == 0xabc);
    CHECK(convert_format_hex_u64(0, buf, 1) == 1 && buf[0] == '0');
}

static void test_bool(void)
{
    uint8_t result[] = {99, 99};
    char buf[] = "!!!!!!";
    CHECK(convert_parse_bool("true", 4, result) == 0 && result[0] == 1 && result[1] == 99);
    CHECK(convert_parse_bool("false", 5, result) == 0 && result[0] == 0);
    CHECK(convert_parse_bool("1", 1, result) == 0 && result[0] == 1);
    CHECK(convert_parse_bool("0", 1, result) == 0 && result[0] == 0);
    CHECK(convert_parse_bool("TRUE", 4, result) == -1 && result[0] == 0);
    CHECK(convert_parse_bool("2", 1, result) == -1 && result[0] == 0);
    CHECK(convert_parse_bool("true\0", 5, result) == -1 && result[0] == 0);
    CHECK(convert_parse_bool(NULL, 4, result) == -1);
    CHECK(convert_parse_bool("true", 4, NULL) == -1);
    CHECK(convert_format_bool(0, buf, 4) == -1 && strcmp(buf, "!!!!!!") == 0);
    CHECK(convert_format_bool(2, buf, 6) == -1 && strcmp(buf, "!!!!!!") == 0);
    CHECK(convert_format_bool(1, buf, 4) == 4 && memcmp(buf, "true!", 5) == 0);
    CHECK(convert_format_bool(0, buf, 5) == 5 && memcmp(buf, "false!", 6) == 0);
    CHECK(convert_parse_bool(buf, 5, result) == 0 && result[0] == 0);
}

int main(void)
{
    test_parse();
    test_format();
    test_hex();
    test_bool();
    if (failures == 0)
        puts("libconvert: all tests passed");
    return failures != 0;
}
