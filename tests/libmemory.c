/* tests/libmemory.c - tests for libmemory.asm */

#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>

void *memory_alloc(size_t size);
void *memory_realloc(void *ptr, size_t old_size, size_t new_size);
long memory_free(void *ptr, size_t size);
void *memory_copy(void *dest, const void *src, size_t size);
void *memory_move(void *dest, const void *src, size_t size);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static int aligned32(void *p)
{
    return ((uintptr_t)p & 31) == 0;
}

/* 1 when p falls inside any mapping in /proc/self/maps, 0 when it does not.
   Uses open/read so the check itself does not call the allocator. */
static int mapped(const void *p)
{
    static char buf[65536];
    int fd = open("/proc/self/maps", O_RDONLY);
    if (fd < 0)
        return -1;
    ssize_t n = read(fd, buf, sizeof buf - 1);
    close(fd);
    if (n <= 0)
        return -1;
    buf[n] = 0;

    unsigned long addr = (unsigned long)p;
    char *line = buf;
    while (line && *line) {
        char *eol = strchr(line, '\n');
        unsigned long lo, hi;
        if (sscanf(line, "%lx-%lx", &lo, &hi) == 2 && addr >= lo && addr < hi)
            return 1;
        line = eol ? eol + 1 : NULL;
    }
    return 0;
}

int main(void)
{
    /*
     * memory_alloc, first blocks come from a fresh (zero filled) region
     */
    unsigned char *a = memory_alloc(100);
    CHECK((long)a > 0);
    CHECK(aligned32(a));
    CHECK(a[0] == 0);
    CHECK(a[99] == 0);

    unsigned char *b = memory_alloc(33);
    CHECK((long)b > 0);
    CHECK(aligned32(b));
    CHECK(b != a);
    CHECK(b[0] == 0);
    CHECK(b[32] == 0);

    CHECK((long)memory_alloc(0) == -1);    /* zero size is rejected */

    /* sizes around the 32 byte rounding boundary */
    for (size_t size = 1; size <= 64; size++) {
        void *p = memory_alloc(size);
        CHECK((long)p > 0);
        CHECK(aligned32(p));
        CHECK(memory_free(p, size) == 0);
    }

    /*
     * memory_free, reuse of a freed block and invalid pointers
     */
    memset(a, 0xA5, 100);
    CHECK(memory_free(a, 100) == 0);
    CHECK(memory_free(b, 33) == 0);

    unsigned char *r1 = memory_alloc(200);
    CHECK((long)r1 > 0);
    CHECK(aligned32(r1));
    memset(r1, 0xA5, 200);
    CHECK(memory_free(r1, 200) == 0);

    unsigned char *r2 = memory_alloc(200);
    CHECK(r2 == r1);                       /* the just freed block is reused */
    CHECK(r2[0] == 0xA5);                  /* reused memory is not cleared */
    CHECK(r2[199] == 0xA5);
    CHECK(memory_free(r2, 200) == 0);

    CHECK(memory_free(r2, 200) == -1);     /* double free */

    unsigned char *u = memory_alloc(64);
    CHECK((long)u > 0);
    memset(u, 0x11, 64);
    CHECK(memory_free(u + 1, 63) == -1);   /* unaligned pointer */
    CHECK(memory_free(u + 32, 32) == -1);  /* aligned, but not a block start */
    CHECK(memory_free(u, 64) == 0);

    CHECK(memory_free(NULL, 0) == 0);      /* free(0) is a no-op */

    /*
     * memory_realloc, shrink keeps the block and the contents
     */
    unsigned char *p = memory_alloc(100);
    CHECK((long)p > 0);
    for (int i = 0; i < 100; i++)
        p[i] = (unsigned char)i;

    unsigned char *q = memory_realloc(p, 100, 50);
    CHECK(q == p);
    for (int i = 0; i < 50; i++)
        CHECK(q[i] == (unsigned char)i);

    /*
     * memory_realloc, grow copies the old payload
     */
    unsigned char *g = memory_realloc(q, 50, 1000);
    CHECK((long)g > 0);
    CHECK(aligned32(g));
    for (int i = 0; i < 50; i++)
        CHECK(g[i] == (unsigned char)i);
    g[999] = 0x5C;                         /* the whole new block is usable */
    CHECK(memory_free(g, 1000) == 0);

    /*
     * memory_realloc with a null pointer and with a zero size
     */
    void *n = memory_realloc(NULL, 0, 77);
    CHECK((long)n > 0);
    CHECK(aligned32(n));
    CHECK(memory_free(n, 77) == 0);

    unsigned char *z = memory_alloc(64);
    CHECK((long)z > 0);
    CHECK(memory_realloc(z, 64, 0) == 0);  /* frees the block */
    CHECK(memory_free(z, 64) == -1);       /* already freed */

    unsigned char *w = memory_alloc(64);
    CHECK((long)w > 0);
    CHECK((long)memory_realloc(w + 1, 64, 128) == -1); /* unaligned pointer */
    CHECK((long)memory_realloc(u + 32, 64, 128) == -1); /* not a block start */
    CHECK(memory_free(w, 64) == 0);

    /*
     * size classes: growth in place and reuse of a freed block
     */
    unsigned char *ip = memory_alloc(6000);   /* class 8192 */
    CHECK((long)ip > 0);
    memset(ip, 0x42, 6000);
    unsigned char *ip2 = memory_realloc(ip, 6000, 13000); /* class 16384 */
    CHECK(ip2 == ip);                      /* the last carved block grows in place */
    for (int i = 0; i < 6000; i++)
        CHECK(ip2[i] == 0x42);
    CHECK(memory_free(ip2, 13000) == 0);   /* returns the space to the region */

    unsigned char *rb = memory_alloc(13000);
    CHECK(rb == ip2);                      /* the region space is used again */
    CHECK(memory_free(rb, 13000) == 0);
    CHECK(memory_free(rb, 13000) == -1);   /* the header was cleared */

    /* a block that is not the last carved one is copied, not moved */
    unsigned char *cp = memory_alloc(7000);   /* class 8192 */
    unsigned char *guard = memory_alloc(7000);
    CHECK((long)cp > 0 && (long)guard > 0);
    memset(cp, 0x24, 7000);
    unsigned char *cp2 = memory_realloc(cp, 7000, 15000); /* class 16384 */
    CHECK((long)cp2 > 0);
    CHECK(cp2 != cp);
    for (int i = 0; i < 7000; i++)
        CHECK(cp2[i] == 0x24);
    CHECK(memory_free(cp2, 15000) == 0);
    CHECK(memory_free(guard, 7000) == 0);

    /* a freed block is reused by the next allocation of its class */
    unsigned char *fc = memory_alloc(25000);  /* class 32768 */
    unsigned char *fc_guard = memory_alloc(25000);
    CHECK((long)fc > 0 && (long)fc_guard > 0);
    CHECK(memory_free(fc, 25000) == 0);    /* not the last block, goes to its class */
    unsigned char *fc2 = memory_alloc(25000);
    CHECK(fc2 == fc);                      /* popped from the class list */
    CHECK(memory_free(fc2, 25000) == 0);
    CHECK(memory_free(fc_guard, 25000) == 0);

    /*
     * coalescing: two free neighbours merge into one larger block
     */
    unsigned char *ca = memory_alloc(3000);   /* stride 3040, capacity 3000 */
    unsigned char *cb = memory_alloc(3000);
    unsigned char *cc = memory_alloc(3000);
    CHECK((long)ca > 0 && (long)cb > 0 && (long)cc > 0);
    CHECK(memory_free(cb, 3000) == 0);     /* next block is live, no merge */
    CHECK(memory_free(ca, 3000) == 0);     /* merges with cb, stride 6080 */
    unsigned char *cm = memory_alloc(6040);/* exactly the merged capacity */
    CHECK(cm == ca);
    CHECK(memory_free(cm, 6040) == 0);
    CHECK(memory_free(cc, 3000) == 0);

    /*
     * a fully free non-active region is unmapped
     */
    size_t region_bytes = 8 * 1024 * 1024;
    unsigned char *ra = memory_alloc(region_bytes);
    unsigned char *rb2 = memory_alloc(region_bytes);
    CHECK((long)ra > 0 && (long)rb2 > 0);
    CHECK(mapped(ra) == 1);
    memset(ra, 1, region_bytes);
    memset(rb2, 2, region_bytes);
    CHECK(memory_free(rb2, region_bytes) == 0); /* active region, kept */
    CHECK(mapped(ra) == 1);
    CHECK(memory_free(ra, region_bytes) == 0);  /* non-active region, unmapped */
    CHECK(mapped(ra) == 0);

    /*
     * large allocation, which needs its own region
     */
    size_t big_size = 2 * 1024 * 1024;
    unsigned char *big = memory_alloc(big_size);
    CHECK((long)big > 0);
    CHECK(aligned32(big));
    memset(big, 0x11, big_size);           /* the block is writable end to end */
    CHECK(big[0] == 0x11);
    CHECK(big[big_size - 1] == 0x11);
    memset(big, 0x3C, big_size);

    unsigned char *bigger = memory_realloc(big, big_size, 3 * 1024 * 1024);
    CHECK((long)bigger > 0);
    CHECK(aligned32(bigger));
    CHECK(bigger[0] == 0x3C);
    CHECK(bigger[big_size - 1] == 0x3C);
    CHECK(memory_free(bigger, 3 * 1024 * 1024) == 0);

    /*
     * memory_copy
     */
    unsigned char *src = memory_alloc(4096);
    unsigned char *dst = memory_alloc(4096);
    CHECK((long)src > 0 && (long)dst > 0);
    memset(src, 0x6D, 4096);

    CHECK(memory_copy(dst, src, 4096) == dst);
    CHECK(memcmp(dst, src, 4096) == 0);

    CHECK(memory_copy(dst, src, 0) == dst); /* zero length copy */
    CHECK(memcmp(dst, src, 4096) == 0);

    CHECK(memory_copy(dst, "12345", 6) == dst);
    CHECK(dst[0] == '1' && dst[4] == '5' && dst[5] == '\0');

    CHECK(memory_free(src, 4096) == 0);
    CHECK(memory_free(dst, 4096) == 0);

    /*
     * memory_move, forward copy (destination below source)
     */
    unsigned char buf[16];
    memcpy(buf, "0123456789", 11);
    CHECK(memory_move(buf, buf + 2, 8) == buf);
    CHECK(memcmp(buf, "2345678989", 10) == 0);

    /* backward copy (destination above source) */
    memcpy(buf, "0123456789", 11);
    CHECK(memory_move(buf + 2, buf, 8) == buf + 2);
    CHECK(memcmp(buf, "0101234567", 10) == 0);

    /* same address and zero length */
    memcpy(buf, "0123456789", 11);
    CHECK(memory_move(buf, buf, 10) == buf);
    CHECK(memcmp(buf, "0123456789", 10) == 0);

    CHECK(memory_move(buf + 3, buf, 0) == buf + 3);
    CHECK(memcmp(buf, "0123456789", 10) == 0);

    /*
     * stress: many blocks of different sizes
     */
    enum { N = 512 };
    static void *blocks[N];
    static size_t sizes[N];

    for (int i = 0; i < N; i++) {
        sizes[i] = (size_t)((i * 53) % 300) + 1;
        blocks[i] = memory_alloc(sizes[i]);
        CHECK((long)blocks[i] > 0);
        CHECK(aligned32(blocks[i]));
        memset(blocks[i], i & 0xFF, sizes[i]);
    }
    for (int i = 0; i < N; i++) {
        unsigned char *p2 = blocks[i];
        int ok = 1;
        for (size_t j = 0; j < sizes[i]; j++)
            if (p2[j] != (unsigned char)(i & 0xFF))
                ok = 0;
        CHECK(ok);
        CHECK(memory_free(blocks[i], sizes[i]) == 0);
    }

    /* a second pass reuses the freed blocks */
    for (int i = 0; i < N; i++) {
        blocks[i] = memory_alloc(sizes[i]);
        CHECK((long)blocks[i] > 0);
        CHECK(aligned32(blocks[i]));
    }
    for (int i = 0; i < N; i++)
        CHECK(memory_free(blocks[i], sizes[i]) == 0);

    /*
     * stress: repeated realloc growth keeps the payload
     */
    size_t cap = 16;
    unsigned char *grow = memory_alloc(cap);
    CHECK((long)grow > 0);
    memset(grow, 0x77, cap);

    for (int i = 0; i < 12; i++) {
        size_t next_cap = cap * 2;
        grow = memory_realloc(grow, cap, next_cap);
        CHECK((long)grow > 0);
        CHECK(aligned32(grow));
        for (size_t j = 0; j < cap; j++)
            CHECK(grow[j] == 0x77);
        memset(grow + cap, 0x77, next_cap - cap);
        cap = next_cap;
    }
    CHECK(memory_free(grow, cap) == 0);

    if (failures == 0) {
        printf("libmemory: all tests passed\n");
    } else {
        printf("libmemory: %d test(s) failed\n", failures);
    }
    return failures != 0;
}
