# libnasm

Small x86-64 Linux libraries written in NASM, using raw syscalls. There are two files:

- `libmemory.asm` — allocation, reallocation and raw memory copy/move.
- `libstring.asm` — a growing string type built on top of `libmemory.asm`.

## Build

```sh
make
```

This produces `libmemory.a`, `libmemory.so`, `libstring.a` and `libstring.so`.
When linking, `libstring` needs `libmemory` after it:

```sh
gcc main.c -L. -lstring -lmemory
```

## Calling convention

All functions use the System V AMD64 convention: arguments in `rdi`, `rsi`, `rdx`, `rcx` (in that order) and the result in `rax`. No other register is preserved, so save what you need around a call. Negative return values come from the kernel (mmap, mremap, munmap) and mean failure, the value is `-errno`.

## libmemory.asm

| Function | Arguments | Returns | Description |
|---|---|---|---|
| `memory_alloc` | `rdi` = bytes to allocate | address of new memory, or negative errno | Anonymous read/write mapping via `mmap`. Memory is zero filled. |
| `memory_realloc` | `rdi` = old address, `rsi` = old size, `rdx` = new size | new address, or negative errno | Resizes a mapping via `mremap` with `MREMAP_MAYMOVE`, so the address can change. |
| `memory_free` | `rdi` = address, `rsi` = length in bytes | 0, or negative errno | Unmaps memory with `munmap`. |
| `memory_copy` | `rdi` = destination, `rsi` = source, `rdx` = bytes | destination address | Forward `rep movsb` copy. Source and destination must not overlap. |
| `memory_move` | `rdi` = destination, `rsi` = source, `rdx` = bytes | destination address | Copy that handles overlap, like `memmove`. Uses a backward copy when the destination is above the source. |

System call numbers used: `mmap` = 9, `munmap` = 11, `mremap` = 25.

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
| `string_init` | none | struct address, or negative errno | Allocates the 24 byte struct and a 1024 byte buffer. Length 0, capacity 1024. |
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
