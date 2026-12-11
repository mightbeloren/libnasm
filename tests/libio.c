/* tests/libio.c - tests for libio.asm */

#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

long file_open(const char *path, int flags, unsigned mode);
long file_close(int fd);
long io_read(int fd, void *buf, size_t len);
long io_write(int fd, const void *buf, size_t len);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static void test_file_descriptor(void)
{
    char dir[] = "/tmp/libnasm_libio_XXXXXX";
    char path[sizeof dir + sizeof "/file"];
    char buf[4];
    char *created = mkdtemp(dir);
    CHECK(created != NULL);
    if (!created)
        return;

    snprintf(path, sizeof path, "%s/file", dir);
    CHECK(file_open(NULL, O_RDONLY, 0) == -1);
    CHECK(file_open(path, O_RDONLY, 0) == -1);
    long fd = file_open(path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    CHECK(fd >= 0);
    if (fd >= 0) {
        int flags = fcntl((int)fd, F_GETFD);
        CHECK(flags >= 0 && (flags & FD_CLOEXEC) != 0);
        CHECK(io_write((int)fd, "ab", 2) == 2);
        CHECK(io_write((int)fd, "\0d", 2) == 2);
        CHECK(file_close((int)fd) == 0);
    }

    fd = file_open(path, O_RDONLY, 0);
    CHECK(fd >= 0);
    if (fd >= 0) {
        CHECK(io_read((int)fd, buf, 2) == 2);
        CHECK(io_read((int)fd, buf + 2, 2) == 2);
        CHECK(memcmp(buf, "ab\0d", 4) == 0);
        CHECK(io_read((int)fd, buf, sizeof buf) == 0);
        CHECK(file_close((int)fd) == 0);
        CHECK(io_read((int)fd, buf, 1) == -1);
        CHECK(file_close((int)fd) == -1);
    }
    CHECK(file_close(-1) == -1);
    CHECK(unlink(path) == 0);
    CHECK(rmdir(dir) == 0);
}

int main(void)
{
    test_file_descriptor();
    int fd[2];
    char buf[32];
    const char bytes[] = "a\0bcdef";
    int opened = pipe(fd);
    CHECK(opened == 0);
    if (opened == 0) {
        CHECK(io_read(fd[0], NULL, 0) == 0);
        CHECK(io_write(fd[1], NULL, 0) == 0);
        CHECK(io_write(fd[1], bytes, sizeof bytes - 1) == (long)sizeof bytes - 1);
        /* With the writer open, io_read returns the available bytes without filling buf. */
        CHECK(io_read(fd[0], buf, sizeof buf) == (long)sizeof bytes - 1);
        CHECK(memcmp(buf, bytes, sizeof bytes - 1) == 0);
        CHECK(close(fd[1]) == 0);
        CHECK(io_read(fd[0], buf, sizeof buf) == 0);
        CHECK(close(fd[0]) == 0);
    }

    CHECK(io_read(-1, buf, 1) == -1);
    CHECK(io_write(-1, buf, 1) == -1);
    CHECK(io_read(-1, buf, SIZE_MAX) == -1);
    CHECK(io_write(-1, buf, SIZE_MAX) == -1);
    CHECK(io_read(0, NULL, 1) == -1);
    CHECK(io_write(1, NULL, 1) == -1);

    if (failures == 0)
        puts("libio: all tests passed");
    return failures != 0;
}
