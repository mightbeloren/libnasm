/* tests/libfs.c - tests for libfs.asm */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

long file_exists(const char *path);
long file_size(const char *path);
long file_delete(const char *path);
long file_read(const char *path, void *buf, size_t len);
long file_write(const char *path, const void *buf, size_t len);
long file_append(const char *path, const void *buf, size_t len);
long file_copy(const char *src, const char *dst);
long file_move(const char *src, const char *dst);
long dir_create(const char *path, unsigned mode);
long dir_remove(const char *path);
long dir_exists(const char *path);
long dir_open(const char *path, void *state);
long dir_next(void *state, void *entry);
long dir_close(void *state);
long path_join(const char *left, const char *right, char *out, size_t cap);
long path_basename(const char *path, char *out, size_t cap);
long path_dirname(const char *path, char *out, size_t cap);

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

static void test_paths(void)
{
    char out[32] = "unchanged";
    CHECK(path_join("a", "b", out, 3) == -1 && strcmp(out, "unchanged") == 0);
    CHECK(path_join("a", "b", out, 4) == 3 && strcmp(out, "a/b") == 0);
    CHECK(path_join("a/", "b", out, sizeof out) == 3 && strcmp(out, "a/b") == 0);
    CHECK(path_join("a", "/b", out, sizeof out) == 2 && strcmp(out, "/b") == 0);
    CHECK(path_join("", "b", out, sizeof out) == 1 && strcmp(out, "b") == 0);
    CHECK(path_join("a", "", out, sizeof out) == 1 && strcmp(out, "a") == 0);
    CHECK(path_join("", "", out, 1) == 0 && out[0] == '\0');
    CHECK(path_join(NULL, "b", out, sizeof out) == -1);
    CHECK(path_join("a", "b", NULL, 0) == -1);

    CHECK(path_basename("a//file///", out, sizeof out) == 4 && strcmp(out, "file") == 0);
    CHECK(path_basename("///", out, sizeof out) == 1 && strcmp(out, "/") == 0);
    CHECK(path_basename("", out, sizeof out) == 1 && strcmp(out, ".") == 0);
    CHECK(path_basename("file", out, 4) == -1 && strcmp(out, ".") == 0);
    CHECK(path_dirname("a//file///", out, sizeof out) == 1 && strcmp(out, "a") == 0);
    CHECK(path_dirname("/file", out, sizeof out) == 1 && strcmp(out, "/") == 0);
    CHECK(path_dirname("///", out, sizeof out) == 1 && strcmp(out, "/") == 0);
    CHECK(path_dirname("file", out, sizeof out) == 1 && strcmp(out, ".") == 0);
    CHECK(path_dirname("", out, sizeof out) == 1 && strcmp(out, ".") == 0);
    CHECK(path_dirname("a/b", out, 0) == -1 && strcmp(out, ".") == 0);
}

static void test_copy_move_and_dirs(const char *src, const char *expected, size_t len)
{
    char root[] = "/tmp/libnasm_libfs_dir_XXXXXX";
    char sub[128], copy[128], moved[128], hidden[128], link[128], child[128];
    _Alignas(8) unsigned char state[4112];
    struct { unsigned char type; char name[256]; } entry;
    char out[65536];
    char *created = mkdtemp(root);
    CHECK(created != NULL);
    if (!created)
        return;

    CHECK(path_join(root, "sub", sub, sizeof sub) > 0);
    CHECK(path_join(root, "copy", copy, sizeof copy) > 0);
    CHECK(path_join(root, "moved", moved, sizeof moved) > 0);
    CHECK(path_join(root, ".hidden", hidden, sizeof hidden) > 0);
    CHECK(path_join(root, "link", link, sizeof link) > 0);
    CHECK(dir_exists(sub) == -1);
    CHECK(dir_create(sub, 0700) == 0);
    CHECK(dir_create(sub, 0700) == -1);
    CHECK(dir_exists(sub) == 0);
    CHECK(symlink(sub, link) == 0);
    CHECK(dir_exists(link) == 0);
    CHECK(dir_open(sub, state) == 0);
    CHECK(dir_next(state, &entry) == 0);
    CHECK(dir_close(state) == 0);
    CHECK(dir_next(state, &entry) == -1);

    CHECK(dir_exists(src) == -1);
    CHECK(dir_open(src, state) == -1);
    CHECK(dir_close(state) == -1);
    CHECK(file_copy(sub, copy) == -1);
    CHECK(file_exists(copy) == -1);
    CHECK(file_copy(src, copy) == 0);
    CHECK(file_copy(src, copy) == -1);
    CHECK(file_read(copy, out, sizeof out) == (long)len);
    CHECK(memcmp(out, expected, len) == 0);
    CHECK(file_write(hidden, "", 0) == 0);
    CHECK(file_move(copy, hidden) == -1);
    CHECK(file_size(hidden) == 0);
    CHECK(file_size(copy) == (long)len);
    CHECK(file_move(copy, moved) == 0);
    CHECK(file_exists(copy) == -1);
    CHECK(file_read(moved, out, sizeof out) == (long)len);
    CHECK(memcmp(out, expected, len) == 0);
    CHECK(file_move(copy, moved) == -1);
    CHECK(dir_remove(root) == -1);

    /* Enough entries to require more than one getdents64 buffer. */
    enum { count = 180 };
    for (int i = 0; i < count; ++i) {
        char name[32];
        snprintf(name, sizeof name, "entry-%03d", i);
        CHECK(path_join(root, name, child, sizeof child) > 0);
        CHECK(file_write(child, "", 0) == 0);
    }
    int seen[count] = {0};
    int special = 0;
    if (dir_open(root, state) == 0) {
        long status;
        while ((status = dir_next(state, &entry)) == 1) {
            int i;
            if (strcmp(entry.name, "sub") == 0) {
                special |= 1;
                CHECK(entry.type == 0 || entry.type == 4);
            } else if (strcmp(entry.name, "moved") == 0) {
                special |= 2;
                CHECK(entry.type == 0 || entry.type == 8);
            } else if (strcmp(entry.name, ".hidden") == 0) {
                special |= 4;
            } else if (strcmp(entry.name, "link") == 0) {
                special |= 8;
            } else if (sscanf(entry.name, "entry-%d", &i) == 1 && i >= 0 && i < count) {
                seen[i]++;
            } else {
                CHECK(0);
            }
        }
        CHECK(status == 0);
        CHECK(dir_close(state) == 0);
    } else {
        CHECK(0);
    }
    CHECK(special == 15);
    for (int i = 0; i < count; ++i) {
        char name[32];
        CHECK(seen[i] == 1);
        snprintf(name, sizeof name, "entry-%03d", i);
        CHECK(path_join(root, name, child, sizeof child) > 0);
        CHECK(file_delete(child) == 0);
    }
    CHECK(file_delete(hidden) == 0);
    CHECK(file_delete(link) == 0);
    CHECK(file_delete(moved) == 0);
    CHECK(dir_remove(sub) == 0);
    CHECK(dir_remove(root) == 0);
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
    test_paths();
    test_copy_move_and_dirs(path, big, sizeof big);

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
