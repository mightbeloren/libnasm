/* tests/libmemory.c - tests for libmemory.asm */

#include <stdio.h>
#include <string.h>
#include <stddef.h>

void *memory_alloc(size_t size);
void *memory_realloc(void *addr, size_t old_size, size_t new_size);
long memory_free(void *addr, size_t size);
void *memory_copy(void *dest, const void *src, size_t size);
void *memory_move(void *dest, const void *src, size_t size);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

int main(void)
{
    /*
     * memory_alloc
     */
    unsigned char *a = memory_alloc(4096);
    CHECK(a != NULL);
    CHECK((long)a > 0);
    CHECK(a[0] == 0);                     /* mmap memory is zero filled */
    CHECK(a[4095] == 0);

    memset(a, 0xAA, 4096);
    CHECK(a[0] == 0xAA);
    CHECK(a[4095] == 0xAA);

    unsigned char *b = memory_alloc(4096);
    CHECK(b != NULL);
    CHECK(b != a);                        /* separate mappings */
    CHECK(b[0] == 0);                     /* and still zero filled */

    CHECK((long)memory_alloc(0) < 0);     /* mmap rejects a length of 0 */

    unsigned char *big = memory_alloc(1024 * 1024);
    CHECK(big != NULL);
    CHECK(big[0] == 0);
    CHECK(big[1024 * 1024 - 1] == 0);
    big[0] = 1;
    big[1024 * 1024 - 1] = 2;             /* the whole mapping is usable */
    CHECK(memory_free(big, 1024 * 1024) == 0);

    /*
     * memory_copy
     */
    unsigned char *dst = memory_alloc(4096);
    CHECK(dst != NULL);
    CHECK(memory_copy(dst, a, 4096) == dst);
    CHECK(memcmp(dst, a, 4096) == 0);

    CHECK(memory_copy(dst, a, 0) == dst); /* zero length copy */
    CHECK(memcmp(dst, a, 4096) == 0);

    CHECK(memory_copy(dst, "12345", 6) == dst);
    CHECK(dst[0] == '1' && dst[4] == '5' && dst[5] == '\0');

    /*
     * memory_move, forward copy (destination below source)
     */
    unsigned char buf[16];
    memcpy(buf, "0123456789", 11);
    CHECK(memory_move(buf, buf + 2, 8) == buf);
    CHECK(memcmp(buf, "2345678989", 10) == 0);

    /*
     * memory_move, backward copy (destination above source)
     */
    memcpy(buf, "0123456789", 11);
    CHECK(memory_move(buf + 2, buf, 8) == buf + 2);
    CHECK(memcmp(buf, "0101234567", 10) == 0);

    /*
     * memory_move, same address and zero length
     */
    memcpy(buf, "0123456789", 11);
    CHECK(memory_move(buf, buf, 10) == buf);
    CHECK(memcmp(buf, "0123456789", 10) == 0);

    CHECK(memory_move(buf + 3, buf, 0) == buf + 3);
    CHECK(memcmp(buf, "0123456789", 10) == 0);

    /*
     * memory_realloc, grow
     */
    unsigned char *c = memory_alloc(4096);
    CHECK(c != NULL);
    memset(c, 0x5A, 4096);

    unsigned char *grown = memory_realloc(c, 4096, 8192);
    CHECK(grown != NULL);
    CHECK((long)grown > 0);
    CHECK(grown[0] == 0x5A);              /* old contents are kept */
    CHECK(grown[4095] == 0x5A);
    CHECK(grown[4096] == 0);              /* the new area is zero filled */
    CHECK(grown[8191] == 0);
    grown[8191] = 0x5B;

    /*
     * memory_realloc, shrink
     */
    unsigned char *shrunk = memory_realloc(grown, 8192, 4096);
    CHECK(shrunk != NULL);
    CHECK((long)shrunk > 0);
    CHECK(shrunk[0] == 0x5A);
    CHECK(shrunk[4095] == 0x5A);

    /*
     * memory_realloc, rejected arguments
     */
    CHECK((long)memory_realloc(shrunk + 1, 4096, 4096) < 0); /* unaligned */
    CHECK((long)memory_realloc(shrunk, 4096, 0) < 0);        /* zero size */

    /*
     * memory_free
     */
    CHECK(memory_free(shrunk, 4096) == 0);
    CHECK(memory_free(a, 4096) == 0);
    CHECK(memory_free(b, 4096) == 0);
    CHECK(memory_free(dst, 4096) == 0);

    unsigned char *d = memory_alloc(4096);
    CHECK(d != NULL);
    CHECK(memory_free(d + 1, 4096) < 0);  /* unaligned address */
    CHECK(memory_free(d, 4096) == 0);

    CHECK(memory_free(NULL, 0) < 0);      /* zero length munmap */

    if (failures == 0) {
        printf("libmemory: all tests passed\n");
    } else {
        printf("libmemory: %d test(s) failed\n", failures);
    }
    return failures != 0;
}
