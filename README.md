# libnasm

Small x86-64 Linux libraries written in NASM, using raw syscalls. There are four files:

- `libmemory.asm` — allocation, reallocation and raw memory copy/move.
- `libstring.asm` — a growing string type built on top of `libmemory.asm`.
- `libvector.asm` — a generic growing array for fixed-size elements, built on top of `libmemory.asm`.
- `libfs.asm` — file helpers using raw file syscalls.

## Build

```sh
make
```

This produces `libmemory.a`, `libmemory.so`, `libstring.a`, `libstring.so`, `libvector.a`, `libvector.so`, `libfs.a` and `libfs.so`.
When linking, `libstring` and `libvector` need `libmemory` after them:

```sh
gcc main.c -L. -lstring -lvector -lmemory
```

## Tests

```sh
make test
```

The test programs are in `tests/libmemory.c`, `tests/libstring.c`, `tests/libvector.c` and `tests/libfs.c`. They link against the static libraries and are built into `tests/bin/`.

## Calling convention

All functions use the System V AMD64 convention: arguments in `rdi`, `rsi`, `rdx`, `rcx` (in that order) and the result in `rax`. No other register is preserved, so save what you need around a call. A negative return value means failure.

## libmemory.asm

The allocator keeps a user space heap so that most calls do not enter the kernel. Memory comes from 1 MiB regions mapped with `mmap`, which are carved into 32 byte aligned blocks. Each block has a 32 byte header (magic, capacity, next free block, state) and the pointer returned to the caller points just past it.

Free blocks are kept in size-class lists. Sizes up to 4096 bytes round up to a multiple of 32 (128 classes); larger sizes round up to the next power of two (one class each). Allocating and freeing are a single list pop or push, so their cost does not grow with the number of blocks in the heap. When a class is empty the block is carved from the current region.

A block that is the last one carved from a region is given straight back to that region when freed, and `memory_realloc` grows such a block in place without copying. Other growth allocates a new block, copies the payload and frees the old one. A freshly mapped region is zero filled; a block taken from a free list still holds its old contents. Blocks are not merged, regions are never returned to the kernel, and the allocator is not thread safe.

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `memory_alloc` | `rdi` = bytes to allocate | pointer, or -1 | Rounds the size to a class, pops a block from that class or carves one from the current region, and maps a new region when needed. |
| `memory_realloc` | `rdi` = pointer, `rsi` = old size (ignored), `rdx` = new size | pointer, or -1 | Returns the same block when it is already large enough. Grows the last carved block in place, otherwise allocates a new block, copies the old payload and frees the old block. A 0 pointer allocates, a 0 size frees. |
| `memory_free` | `rdi` = pointer, `rsi` = size (ignored) | 0, or -1 | Checks the block header. The last carved block is returned to its region, any other block is pushed onto its size class. A 0 pointer is a no-op. Double and unaligned frees return -1. |
| `memory_copy` | `rdi` = destination, `rsi` = source, `rdx` = bytes | destination address | Forward `rep movsb` copy. Source and destination must not overlap. |
| `memory_move` | `rdi` = destination, `rsi` = source, `rdx` = bytes | destination address | Copy that handles overlap, like `memmove`. Uses a backward copy when the destination is above the source. |

The raw syscall helpers `memory_sys_alloc`, `memory_sys_realloc` and `memory_sys_free` are local to the file and are the only code that calls the kernel (`mmap` = 9, `mremap` = 25, `munmap` = 11). Only `mmap` is used by the current allocator.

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
| `file_exists` | `rdi` = path | 0 if the path exists, -1 if not | `stat` on the path, so symlinks are followed. |
| `file_size` | `rdi` = path | file size in bytes, or -1 | `stat` on the path and returns `st_size`. |
| `file_delete` | `rdi` = path | 0 on success, -1 on failure | `unlink` on the path. |
| `file_read` | `rdi` = path, `rsi` = buffer, `rdx` = max bytes | bytes read, 0 at end of file or when `rdx` is 0, -1 on failure | Opens read only, reads until the buffer is full or the file ends, then closes. The data is not NUL terminated. |
| `file_write` | `rdi` = path, `rsi` = buffer, `rdx` = bytes | bytes written, or -1 on failure | Opens with `O_WRONLY \| O_CREAT \| O_TRUNC`, so an existing file is truncated. A zero length write still creates or truncates the file. |
| `file_append` | `rdi` = path, `rsi` = buffer, `rdx` = bytes | bytes written, or -1 on failure | Opens with `O_WRONLY \| O_CREAT \| O_APPEND`, so the data is added at the end and the file is created if needed. |

System call numbers used: `read` = 0, `write` = 1, `open` = 2, `close` = 3, `stat` = 4, `unlink` = 87. `file_copy` and `file_move` are declared but not implemented yet.
