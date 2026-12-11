# libnasm

Small x86-64 Linux libraries written in NASM, using raw syscalls:

- `libmemory.asm` — allocation, reallocation and raw memory copy/move.
- `libstring.asm` — a growing string type built on top of `libmemory.asm`.
- `libvector.asm` — a generic growing array for fixed-size elements, built on top of `libmemory.asm`.
- `libfs.asm` — file, directory, and path helpers.
- `libio.asm` — byte reads and writes on open file descriptors.
- `libconvert.asm` — decimal, hexadecimal, and boolean conversion using byte buffers.

## Build

```sh
make
```

This produces static (`.a`) and shared (`.so`) builds of `libmemory`, `libstring`, `libvector`, `libfs`, `libio`, and `libconvert`.
When linking, `libstring` and `libvector` need `libmemory` after them:

```sh
gcc main.c -L. -lstring -lvector -lmemory
```

## Tests

```sh
make test
```

The test programs are in `tests/`. They link against the static libraries and are built into `tests/bin/`. The thread test needs `-pthread`, which the Makefile adds for that target.

## Calling convention

All functions use the System V AMD64 convention: arguments in `rdi`, `rsi`, `rdx`, `rcx` (in that order) and the result in `rax`. No other register is preserved, so save what you need around a call. A negative return value means failure.

## libmemory.asm

The allocator keeps a user space heap so that most calls do not enter the kernel. Memory comes from regions mapped with `mmap`, usually 1 MiB each. Blocks are carved from the active region and carry a 32 byte header plus an 8 byte footer holding the stride, so a freed block can find both neighbours. Adjacent free blocks are merged. Each block records the region that contains it.

Free blocks live in doubly-linked size-class lists: 32 byte stride steps up to 8192 bytes (255 classes), then one class per power of two. Allocate and free are a list pop or push, and unlinking a merged neighbour is O(1). A fully free region that is not the active one is unmapped with `munmap`; the active region is kept so alloc/free cycles do not map and unmap it. A block at the top of the active region is returned to the region when freed, and `memory_realloc` grows such a block in place without copying.

A freshly mapped region is zero filled, but a block reused from a free list or from the active region keeps its old contents. A global futex-based mutex makes the allocator thread safe; calls are serialized, so it does not scale across cores.

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `memory_alloc` | `rdi` = bytes to allocate | pointer, or -1 | Rounds the size to a class, pops a block from that class or carves one from the current region, and maps a new region when needed. |
| `memory_realloc` | `rdi` = pointer, `rsi` = old size (ignored), `rdx` = new size | pointer, or -1 | Returns the same block when it is already large enough. Grows the last carved block in place, otherwise allocates a new block, copies the old payload and frees the old block. A 0 pointer allocates, a 0 size frees. |
| `memory_free` | `rdi` = pointer, `rsi` = size (ignored) | 0, or -1 | Checks the block header and footer, merges the block with free neighbours, and either returns it to the active region top, unmaps its region if that region is now completely free, or pushes it onto its size class. A 0 pointer is a no-op. Double and unaligned frees return -1. |
| `memory_copy` | `rdi` = destination, `rsi` = source, `rdx` = bytes | destination address | Forward `rep movsb` copy. Source and destination must not overlap. |
| `memory_move` | `rdi` = destination, `rsi` = source, `rdx` = bytes | destination address | Copy that handles overlap, like `memmove`. Uses a backward copy when the destination is above the source. |

The raw syscall helpers `memory_sys_alloc` and `memory_sys_free` are local to the file and are the only code that calls the kernel (`mmap` = 9, `munmap` = 11). The thread lock also uses `futex` = 202 when it has to wait.

## libstring.asm

The string is a 24 byte structure:

| Offset | Field | Meaning |
|---|---|---|
| 0 | `data` | pointer to the character buffer |
| 8 | `length` | used bytes, not including a terminator |
| 16 | `capacity` | allocated bytes for the buffer |

All functions that take a "struct" argument expect a pointer to this structure in `rdi`. Strings are not NUL terminated, the length field is what counts. Functions that take a substring take a plain buffer plus its length.

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `string_init` | none | struct address, or negative errno | Allocates the 24 byte struct and a 4096 byte buffer. Length 0, capacity 4096. |
| `string_length` | `rdi` = struct | length, or -1 if `rdi` is 0 | Returns the length field. |
| `string_capacity` | `rdi` = struct | capacity, or -1 if `rdi` is 0 | Returns the capacity field. |
| `string_at` | `rdi` = struct, `rsi` = index | byte value 0-255, or -1 if `rdi` is 0 or the index is past the length | Returns one byte without changing the string. |
| `string_destroy` | `rdi` = struct | 0 on success, negative errno, or 0 if `rdi` is 0 | Frees the buffer using its capacity, then the struct. If freeing the buffer fails the struct is left allocated. |
| `string_compare` | `rdi`, `rsi` = structs | 0 if equal, 1 if not | Compares lengths first, then the bytes. |
| `string_find` | `rdi` = struct, `rsi` = substring buffer, `rdx` = substring length | index of the first match, -1 if not found, 0 if `rdx` is 0 | Linear search. |
| `string_insert` | `rdi` = struct, `rsi` = buffer, `rdx` = length, `rcx` = index | 0 on success, -1 on failure | Inserts the buffer at `rcx`. Grows the buffer (doubling, or to the needed size) when capacity is too small. With valid arguments and `rdx` = 0 it returns 0 without changing the string. |
| `string_remove` | `rdi` = struct, `rsi` = start index, `rdx` = count | 0 on success, -1 on failure | Removes `rdx` bytes starting at `rsi` and shortens the length. |
| `string_trim` | `rdi` = struct | 0 on success, -1 on failure | Removes leading and trailing whitespace (space, and bytes 9 to 13). |
| `string_clear` | `rdi` = struct | 0 on success, -1 if `rdi` is 0 | Sets the length to 0. The buffer and capacity are kept. |
| `string_to_upper` | `rdi` = struct | 0 on success, -1 if `rdi` is 0 | Converts ASCII `a`-`z` to `A`-`Z` in place. |
| `string_to_lower` | `rdi` = struct | 0 on success, -1 if `rdi` is 0 | Converts ASCII `A`-`Z` to `a`-`z` in place. |
| `string_append` | `rdi` = struct, `rsi` = buffer, `rdx` = length | 0 on success, -1 on failure | Inserts the buffer at the end of the string. |
| `string_prepend` | `rdi` = struct, `rsi` = buffer, `rdx` = length | 0 on success, -1 on failure | Inserts the buffer at index 0. |
| `string_concat` | `rdi` = destination struct, `rsi` = source struct | 0 on success, -1 on failure | Appends the whole source string to the destination. Fails if both arguments are the same address. |
| `string_clone` | `rdi` = struct | new struct address, or -1 on failure | Creates a new string with the same contents. The caller must destroy the clone with `string_destroy`. |
| `string_from_bytes` | `rdi` = buffer, `rsi` = byte count | new struct address, or -1 on failure | Copies the input into a new string. A NULL buffer is allowed only for a byte count of 0. |
| `string_data` | `rdi` = struct | buffer address, or NULL if `rdi` is 0 | Borrows the buffer without copying. Read only `string_length` bytes; there is no NUL-terminator guarantee. |
| `string_reserve` | `rdi` = struct, `rsi` = minimum capacity | 0 on success, -1 on failure | Grows the buffer if necessary without changing length or contents. A failed request leaves the string unchanged. |
| `string_starts_with` | `rdi` = struct, `rsi` = prefix buffer, `rdx` = byte count | 1 on match, 0 on mismatch, -1 for NULL arguments | Tests the start of the string. A zero-length pattern with a non-NULL buffer matches. |
| `string_ends_with` | `rdi` = struct, `rsi` = suffix buffer, `rdx` = byte count | 1 on match, 0 on mismatch, -1 for NULL arguments | Tests the end of the string. A zero-length pattern with a non-NULL buffer matches. |
| `string_substr` | `rdi` = struct, `rsi` = offset, `rdx` = byte count | new struct address, or -1 on failure | Copies a byte range into a new string. Out-of-range requests fail rather than clamp; a zero-length range at the end is valid. |
| `string_rfind` | `rdi` = struct, `rsi` = needle buffer, `rdx` = byte count | last matching index, or -1 if not found or either pointer is NULL | Searches from the end. An empty needle with a non-NULL buffer matches at the string length. |
| `string_compare_lex` | `rdi`, `rsi` = structs | -1 if less, 0 if equal, 1 if greater, -2 for NULL arguments | Compares unsigned bytes in order. If one string is a prefix of the other, the shorter one sorts first. |

Destroy strings returned by `string_from_bytes` and `string_substr` with `string_destroy`. Do not free a pointer returned by `string_data`; reacquire it after any operation that can grow the string. It is invalid after destruction. Do not use a string's borrowed buffer as the source of an insert, append, or prepend into that same string.

`string_insert` can also fail with -1 when the index is past the length, when `rdi` or `rsi` is 0, or when capacity arithmetic overflows.

## libvector.asm

The vector is a 32 byte structure:

| Offset | Field | Meaning |
|---|---|---|
| 0 | `data` | pointer to the element buffer |
| 8 | `length` | number of stored elements |
| 16 | `capacity` | number of elements the buffer can hold |
| 24 | `element size` | bytes per element |

`vector_init` takes the element size in bytes and starts with room for 16 elements. Elements are copied by value, so the vector can hold any fixed-size type. Functions that take an "element address" copy the element from that address. When the buffer is full it doubles the capacity (or grows to the needed size, whichever is larger).

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `vector_init` | `rdi` = element size in bytes | struct address, or a negative value | Allocates the 32 byte struct and a buffer for 16 elements. Length 0, capacity 16. |
| `vector_destroy` | `rdi` = struct | 0 on success, negative errno, or 0 if `rdi` is 0 | Frees the element buffer, then the struct. If freeing the buffer fails the struct is left allocated. |
| `vector_at` | `rdi` = struct, `rsi` = index | address of the element, or 0 | Returns a pointer into the buffer, it is not a copy. Valid until the next resize. |
| `vector_push` | `rdi` = struct, `rsi` = element address | 0 on success, -1 on failure | Copies the element to the end and increases the length. |
| `vector_pop` | `rdi` = struct, `rsi` = destination or 0 | 0 on success, -1 if empty | Copies the last element to `rsi` and decreases the length. If `rsi` is 0 the element is dropped. |
| `vector_insert` | `rdi` = struct, `rsi` = element address, `rdx` = index | 0 on success, -1 on failure | Shifts the elements from the index onward one place to the right, then copies the new element in. |
| `vector_remove` | `rdi` = struct, `rsi` = start index, `rdx` = count | 0 on success, -1 on failure | Shifts the elements after the removed block left and decreases the length. |
| `vector_set` | `rdi` = struct, `rsi` = index, `rdx` = element address | 0 on success, -1 on failure | Overwrites an existing element. The index must be below the length. |
| `vector_length` | `rdi` = struct | element count, or -1 if `rdi` is 0 | Returns the length field. |
| `vector_capacity` | `rdi` = struct | element capacity, or -1 if `rdi` is 0 | Returns the capacity field. |
| `vector_clear` | `rdi` = struct | 0 on success, -1 if `rdi` is 0 | Sets the length to 0. The buffer and capacity are kept. |
| `vector_reserve` | `rdi` = struct, `rsi` = minimum capacity | 0 on success, -1 on failure | Grows the buffer to at least `rsi` elements. Does nothing if the capacity is already enough. |

`vector_insert` accepts an index equal to the length (append). These functions return -1 when the struct pointer is 0, and `vector_insert`, `vector_push` and `vector_set` also return -1 when the element pointer is 0. `vector_insert` and `vector_remove` return -1 when an index or count is out of bounds.

## libfs.asm

File helpers using raw syscalls. Paths are ordinary NUL terminated strings. No buffers are allocated by these functions; the caller passes the buffer for reads and writes.

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `file_open` | `rdi` = path, `rsi` = Linux `open` flags, `rdx` = creation mode | open descriptor (0 or greater), or -1 | Adds `O_CLOEXEC`. Use the returned descriptor with `libio`, then release it with `file_close`. Pass mode 0 when the flags don't require a creation mode. |
| `file_close` | `rdi` = file descriptor | 0 on success, -1 on failure | Closes the descriptor. Do not retry a failed close on Linux: the descriptor may already have been released. |
| `file_exists` | `rdi` = path | 0 if the path exists, -1 if not | `stat` on the path, so symlinks are followed. |
| `file_size` | `rdi` = path | file size in bytes, or -1 | `stat` on the path and returns `st_size`. |
| `file_delete` | `rdi` = path | 0 on success, -1 on failure | `unlink` on the path. |
| `file_read` | `rdi` = path, `rsi` = buffer, `rdx` = max bytes | bytes read, 0 at end of file or when `rdx` is 0, -1 on failure | Opens read only, reads until the buffer is full or the file ends, then closes. The data is not NUL terminated. |
| `file_write` | `rdi` = path, `rsi` = buffer, `rdx` = bytes | bytes written, or -1 on failure | Opens with `O_WRONLY \| O_CREAT \| O_TRUNC`, so an existing file is truncated. A zero length write still creates or truncates the file. |
| `file_append` | `rdi` = path, `rsi` = buffer, `rdx` = bytes | bytes written, or -1 on failure | Opens with `O_WRONLY \| O_CREAT \| O_APPEND`, so the data is added at the end and the file is created if needed. |
| `file_copy` | `rdi` = source, `rsi` = destination | 0 or -1 | Copies a regular file in chunks (follows source symlinks). Creates the destination with mode `0644` before umask; never replaces an existing entry or preserves source metadata. On I/O failure it attempts to remove the incomplete copy. |
| `file_move` | `rdi` = source, `rsi` = destination | 0 or -1 | Uses Linux `renameat2` with `RENAME_NOREPLACE`. Fails if the destination exists, the move crosses filesystems, or the kernel/filesystem lacks support for the flag. |
| `dir_create` | `rdi` = path, `rsi` = mode | 0 or -1 | Creates one directory. Its parent must exist. |
| `dir_remove` | `rdi` = path | 0 or -1 | Removes one empty directory. |
| `dir_exists` | `rdi` = path | 0 for a directory, -1 otherwise | Follows symlinks. |
| `dir_open` | `rdi` = path, `rsi` = iterator state | 0 or -1 | Opens a directory for iteration. Do not reopen a live state without closing it first. |
| `dir_next` | `rdi` = iterator state, `rsi` = output entry | 1 for an entry, 0 at EOF, -1 on failure | Returns entries in filesystem order, skipping `.` and `..` but retaining other dotfiles. |
| `dir_close` | `rdi` = iterator state | 0 or -1 | Closes an iterator after a successful open, even if iteration stops early. |
| `path_join` | `rdi` = left, `rsi` = right, `rdx` = output, `rcx` = capacity | output length or -1 | Inserts a slash if needed. An absolute right path replaces the left path; an empty component adds nothing. |
| `path_basename` | `rdi` = path, `rsi` = output, `rdx` = capacity | output length or -1 | Returns the last component ignoring trailing slashes, `/` for an all-slash path, or `.` for an empty path. |
| `path_dirname` | `rdi` = path, `rsi` = output, `rdx` = capacity | output length or -1 | Removes the last component and trailing separators. Returns `.` for a bare name or empty input, and `/` for an all-slash path or direct child of root. |

For directory iteration, the caller provides a 4112-byte, 8-byte-aligned state buffer and a separate 257-byte entry buffer. Treat the state as opaque. The entry has a Linux `DT_*` byte at offset 0 (`0` means unknown) and a NUL-terminated name at offset 1 (up to 255 bytes plus NUL). The name is relative to the directory. Only inspect the entry after `dir_next` returns 1.

Path helpers are lexical: they do not access the filesystem, resolve symlinks, or simplify `.` and `..`. Inputs are NUL-terminated and must not overlap the output buffer. Capacity includes room for the terminator; the returned length excludes it. Failure leaves the output unchanged.

## libio.asm

These functions use caller-owned buffers and file descriptors; they do not allocate, open, or close anything.

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `io_read` | `rdi` = fd, `rsi` = buffer, `rdx` = limit | bytes read, 0 at EOF, or -1 | Retries `EINTR`, then returns after one successful read, which may be short. |
| `io_write` | `rdi` = fd, `rsi` = buffer, `rdx` = count | count on success, or -1 | Retries `EINTR` and handles partial writes. An error may occur after some bytes have already been written. Normal Linux `SIGPIPE` behavior applies. |

Use `file_open` to keep a file open across calls, or pass an existing descriptor such as `0` (stdin) or `1` (stdout). Both functions handle raw bytes, without adding or looking for a NUL terminator. Zero-byte requests return 0 without touching the descriptor or buffer. I/O errors, including `EAGAIN` on nonblocking descriptors, return -1.

## libconvert.asm

Conversion with caller-owned buffers and no library dependencies.

| Function | Arguments | Returns |
|---|---|---|
| `convert_parse_i64` | `rdi` = bytes, `rsi` = length, `rdx` = signed 64-bit result pointer | 0 on success, -1 on failure |
| `convert_parse_u64` | `rdi` = bytes, `rsi` = length, `rdx` = unsigned 64-bit result pointer | 0 on success, -1 on failure |
| `convert_format_i64` | `rdi` = signed 64-bit value, `rsi` = output, `rdx` = capacity | bytes written or -1 on failure |
| `convert_format_u64` | `rdi` = unsigned 64-bit value, `rsi` = output, `rdx` = capacity | bytes written or -1 on failure |
| `convert_parse_hex_u64` | `rdi` = bytes, `rsi` = length, `rdx` = unsigned 64-bit result pointer | 0 on success, -1 on failure |
| `convert_format_hex_u64` | `rdi` = unsigned 64-bit value, `rsi` = output, `rdx` = capacity | bytes written or -1 on failure |
| `convert_parse_bool` | `rdi` = bytes, `rsi` = length, `rdx` = one-byte result pointer | 0 on success, -1 on failure; stores 0 or 1 |
| `convert_format_bool` | `rdi` = 0 or 1, `rsi` = output, `rdx` = capacity | bytes written or -1 on failure |

Parsing consumes the entire input. Decimal parsing requires at least one digit and accepts leading zeros; only signed decimal accepts a leading `+` or `-`. Hexadecimal accepts either case and an optional `0x` or `0X` prefix followed by at least one digit. Boolean parsing accepts exactly `true`, `false`, `1`, or `0`. Whitespace, embedded NULs, and overflow are rejected. The result is unchanged on failure.

Formatting emits decimal text, lowercase hexadecimal without a prefix, or `true` / `false`. No NUL terminator is written. A 20-byte buffer fits every supported value; smaller buffers work if the result fits. An insufficient buffer is left unchanged. Pass the returned length to `io_write` or `string_from_bytes`, and use `string_data` and `string_length` to parse a `libstring` value.
