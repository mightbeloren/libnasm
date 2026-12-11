/* tests/libfs.c - tests for libfs.asm */

#include <stdio.h>
#include <string.h>
#include <unistd.h>

long file_exists(const char *path);
long file_size(const char *path);
long file_delete(const char *path);
long file_read(const char *path, void *buf, size_t len);
long file_write(const char *path, const void *buf, size_t len);
long file_append(const char *path, const void *buf, size_t len);

static int failures;

#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static char path[128];
static char link_path[128];
static char target_path[128];

static void make_paths(void)
{
    snprintf(path, sizeof path, "/tmp/libnasm_libfs_%d", (int)getpid());
    snprintf(link_path, sizeof link_path, "/tmp/libnasm_libfs_link_%d", (int)getpid());
    snprintf(target_path, sizeof target_path, "/tmp/libnasm_libfs_target_%d", (int)getpid());
}

int main(void)
{
    char buf[256];
    char big[65536];
    char big_out[65536];

    make_paths();
    file_delete(path);
    file_delete(link_path);
    file_delete(target_path);

    /*
     * file_exists and file_size on missing paths and null arguments
     */
    CHECK(file_exists(path) == -1);
    CHECK(file_size(path) == -1);
    CHECK(file_exists(NULL) == -1);
    CHECK(file_size(NULL) == -1);
    CHECK(file_read(NULL, buf, sizeof buf) == -1);
    CHECK(file_read(path, NULL, sizeof buf) == -1);
    CHECK(file_write(NULL, "x", 1) == -1);
    CHECK(file_write(path, NULL, 1) == -1);
    CHECK(file_append(NULL, "x", 1) == -1);
    CHECK(file_append(path, NULL, 1) == -1);

    /*
     * file_write creates the file
     */
    CHECK(file_write(path, "hello", 5) == 5);
    CHECK(file_exists(path) == 0);
    CHECK(file_size(path) == 5);

    /*
     * file_read, whole file and partial reads
     */
    memset(buf, 0, sizeof buf);
    CHECK(file_read(path, buf, sizeof buf) == 5);
    CHECK(memcmp(buf, "hello", 5) == 0);
    CHECK(buf[5] == 0);                    /* not NUL terminated by the call */

    memset(buf, 0, sizeof buf);
    CHECK(file_read(path, buf, 3) == 3);   /* only as many bytes as requested */
    CHECK(memcmp(buf, "hel", 3) == 0);

    memset(buf, 0, sizeof buf);
    CHECK(file_read(path, buf, 5) == 5);   /* exactly the file size */
    CHECK(memcmp(buf, "hello", 5) == 0);

    /*
     * file_read on an empty file and with a zero length
     */
    CHECK(file_write(path, "", 0) == 0);   /* zero length write truncates */
    CHECK(file_exists(path) == 0);
    CHECK(file_size(path) == 0);
    CHECK(file_read(path, buf, sizeof buf) == 0);

    CHECK(file_read("/tmp/libnasm_libfs_missing", buf, 0) == 0);
    CHECK(file_read(path, NULL, 0) == -1); /* buffer is checked first */

    /*
     * file_append creates and then appends
     */
    CHECK(file_append(path, "abc", 3) == 3);
    CHECK(file_size(path) == 3);
    CHECK(file_append(path, "def", 3) == 3);
    CHECK(file_size(path) == 6);
    memset(buf, 0, sizeof buf);
    CHECK(file_read(path, buf, sizeof buf) == 6);
    CHECK(memcmp(buf, "abcdef", 6) == 0);

    CHECK(file_append(path, "", 0) == 0);  /* empty append */
    CHECK(file_size(path) == 6);

    /*
     * file_write truncates an existing file
     */
    CHECK(file_write(path, "xy", 2) == 2);
    CHECK(file_size(path) == 2);
    memset(buf, 0, sizeof buf);
    CHECK(file_read(path, buf, sizeof buf) == 2);
    CHECK(memcmp(buf, "xy", 2) == 0);

    /*
     * binary data, including NUL bytes
     */
    static const char binary[] = { 'A', '\0', 'B', (char)0xFF, '\n' };
    CHECK(file_write(path, binary, sizeof binary) == (long)sizeof binary);
    CHECK(file_size(path) == (long)sizeof binary);
    memset(buf, 0, sizeof buf);
    CHECK(file_read(path, buf, sizeof buf) == (long)sizeof binary);
    CHECK(memcmp(buf, binary, sizeof binary) == 0);

    /*
     * a file larger than one page
     */
    for (int i = 0; i < (int)sizeof big; i++)
        big[i] = (char)(i % 251);
    CHECK(file_write(path, big, sizeof big) == (long)sizeof big);
    CHECK(file_size(path) == (long)sizeof big);
    memset(big_out, 0, sizeof big_out);
    CHECK(file_read(path, big_out, sizeof big_out) == (long)sizeof big_out);
    CHECK(memcmp(big_out, big, sizeof big) == 0);

    /*
     * writing into a path whose directory does not exist fails
     */
    CHECK(file_write("/tmp/libnasm_no_such_dir/file", "x", 1) == -1);
    CHECK(file_append("/tmp/libnasm_no_such_dir/file", "x", 1) == -1);

    /*
     * file_exists and file_size accept directories too (stat)
     */
    CHECK(file_exists("/tmp") == 0);
    CHECK(file_size("/tmp") >= 0);
    CHECK(file_delete("/tmp") == -1);      /* unlink on a directory fails */

    /*
     * stat follows symlinks
     */
    CHECK(file_write(target_path, "target", 6) == 6);
    CHECK(symlink(target_path, link_path) == 0);
    CHECK(file_exists(link_path) == 0);
    CHECK(file_size(link_path) == 6);
    memset(buf, 0, sizeof buf);
    CHECK(file_read(link_path, buf, sizeof buf) == 6);
    CHECK(memcmp(buf, "target", 6) == 0);

    CHECK(file_delete(link_path) == 0);    /* deletes the link, not the target */
    CHECK(file_exists(link_path) == -1);
    CHECK(file_exists(target_path) == 0);

    /* a dangling symlink does not "exist" according to stat */
    CHECK(file_delete(link_path) == -1);
    CHECK(symlink("/tmp/libnasm_libfs_no_target", link_path) == 0);
    CHECK(file_exists(link_path) == -1);
    CHECK(file_size(link_path) == -1);
    CHECK(file_delete(link_path) == 0);

    /*
     * file_delete
     */
    CHECK(file_delete(target_path) == 0);
    CHECK(file_exists(target_path) == -1);
    CHECK(file_delete(target_path) == -1); /* already gone */
    CHECK(file_delete(NULL) == -1);

    CHECK(file_delete(path) == 0);
    CHECK(file_exists(path) == -1);

    if (failures == 0) {
        printf("libfs: all tests passed\n");
    } else {
        printf("libfs: %d test(s) failed\n", failures);
    }
    return failures != 0;
}
