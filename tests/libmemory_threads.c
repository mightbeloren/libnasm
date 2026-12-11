/* tests/libmemory_threads.c - concurrent stress test for libmemory.asm */

#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

void *memory_alloc(size_t);
long memory_free(void *, size_t);
void *memory_realloc(void *, size_t, size_t);

#define THREADS 8
#define ITERS   20000
#define SLOTS   4

static int failures;

static uint64_t rnd(uint64_t *s)
{
    uint64_t x = *s;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    return *s = x;
}

static int ok(unsigned char *p, size_t n, unsigned char v)
{
    if (n == 0)
        return 1;
    if (p[0] != v || p[n - 1] != v)
        return 0;
    for (size_t i = 0; i < n; i += 991)
        if (p[i] != v)
            return 0;
    return 1;
}

static void *worker(void *arg)
{
    int tid = (int)(intptr_t)arg;
    uint64_t seed = 0x9E3779B97F4A7C15ull * (uint64_t)(tid + 1);
    unsigned char *p[SLOTS] = { 0 };
    size_t n[SLOTS] = { 0 };
    unsigned char v = (unsigned char)(0x40 + tid);

    for (int i = 0; i < ITERS; i++) {
        int s = (int)(rnd(&seed) % SLOTS);
        uint64_t r = rnd(&seed);

        if (!p[s] || (r % 3) == 0) {
            size_t nn = (size_t)(rnd(&seed) % 20000) + 1;
            unsigned char *q = memory_alloc(nn);
            if (!q) {
                __sync_fetch_and_add(&failures, 1);
                break;
            }
            memset(q, v, nn);
            p[s] = q;
            n[s] = nn;
        } else if ((r % 3) == 1) {
            if (!ok(p[s], n[s], v))
                __sync_fetch_and_add(&failures, 1);
            if (memory_free(p[s], n[s]) != 0)
                __sync_fetch_and_add(&failures, 1);
            p[s] = NULL;
            n[s] = 0;
        } else {
            size_t nn = (size_t)(rnd(&seed) % 20000) + 1;
            size_t keep = n[s] < nn ? n[s] : nn;
            if (!ok(p[s], n[s], v))
                __sync_fetch_and_add(&failures, 1);
            unsigned char *q = memory_realloc(p[s], n[s], nn);
            if (!q) {
                __sync_fetch_and_add(&failures, 1);
                break;
            }
            p[s] = q;
            n[s] = keep;
            if (!ok(p[s], keep, v))
                __sync_fetch_and_add(&failures, 1);
            n[s] = nn;
            memset(q, v, nn);
        }
    }

    for (int i = 0; i < SLOTS; i++) {
        if (!p[i])
            continue;
        if (!ok(p[i], n[i], v))
            __sync_fetch_and_add(&failures, 1);
        if (memory_free(p[i], n[i]) != 0)
            __sync_fetch_and_add(&failures, 1);
    }
    return NULL;
}

int main(void)
{
    pthread_t t[THREADS];

    for (int i = 0; i < THREADS; i++) {
        if (pthread_create(&t[i], NULL, worker, (void *)(intptr_t)i) != 0) {
            printf("libmemory_threads: pthread_create failed\n");
            return 1;
        }
    }
    for (int i = 0; i < THREADS; i++)
        pthread_join(t[i], NULL);

    if (failures) {
        printf("libmemory_threads: %d failure(s)\n", failures);
        return 1;
    }
    printf("libmemory_threads: all tests passed\n");
    return 0;
}
