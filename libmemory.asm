; user space memory allocator backed by mmap
;
; Blocks are contiguous inside regions and carry a 32 byte header and an 8 byte
; footer (the stride), so a freed block can be merged with its two neighbours.
; Adjacent free blocks are always merged, which keeps at most one free block
; between live ones.
;
; Block layout, returned pointer at +32:
;   +0  magic    block marker             +32  payload (free: next, prev, class)
;   +8  capacity usable bytes             +stride-8  stride (footer)
;   +16 region   base of the containing region
;   +24 state    0 = free, 1 = allocated
;
; Region layout:
;   +0  magic    region marker            +24  top      end of the carved blocks
;   +8  size     mapping size             +56  footer slot for the first block
;   +16 next     next region in the list
;   blocks start at +64
;
; Free blocks live in size-class lists: 32 byte stride steps up to 8192 bytes
; (255 classes), then one class per power of two. Allocate and free are a list
; pop or push. A fully free non-active region is unmapped with munmap; the
; active region is kept so that alloc/free cycles do not map and unmap.
;
; A global futex mutex makes the allocator thread safe. The locked helpers are
; used directly by memory_realloc so it does not deadlock on its own lock.

%define REGION_HEADER    64
%define BLOCK_HEADER     32
%define BLOCK_FOOTER     8
%define OVERHEAD         40
%define REGION_SIZE      0x100000
%define SMALL_STRIDE_MAX 8192
%define SMALL_CLASSES    255
%define NUM_CLASSES      320
%define MAGIC            0x4C49424E41534D42
%define REGION_MAGIC     0x524547494F4E4D31

%define R_MAGIC 0
%define R_SIZE  8
%define R_NEXT  16
%define R_TOP   24

section .data
align 16
free_lists:     times NUM_CLASSES dq 0
region_list:    dq 0
active_region:  dq 0
bump_ptr:       dq 0
bump_end:       dq 0
align 4
allocator_lock: dd 0

section .text
        global memory_alloc:function
memory_alloc:                          ; rdi = bytes, returns a pointer or -1
        push rdi
        lea rdi, [rel allocator_lock]
        call lock_acquire
        pop rdi
        sub rsp, 8
        call memory_alloc_locked
        add rsp, 8
        push rax
        lea rdi, [rel allocator_lock]
        call lock_release
        pop rax
        ret

memory_alloc_locked:                   ; rdi = bytes, the lock is already held
        push rbx
        push r12
        push r13
        test rdi, rdi
        jz .fail

        call memory_round              ; rax = capacity, rcx = class, rdx = stride
        test rax, rax
        jz .fail
        mov rbx, rax                   ; capacity
        mov r12, rcx                   ; class index
        mov r13, rdx                   ; stride

        lea rdx, [rel free_lists]
        mov r8, [rdx + r12*8]
        test r8, r8
        jz .bump
        mov r9, [r8 + BLOCK_HEADER]    ; next free block in this class
        mov [rdx + r12*8], r9
        test r9, r9
        jz .popped
        mov qword [r9 + BLOCK_HEADER + 8], 0
.popped:
        mov qword [r8+24], 1
        lea rax, [r8 + BLOCK_HEADER]
        jmp .done

.bump:
        mov r8, [rel bump_ptr]
        lea r9, [r8 + r13]
        jc .fail
        cmp r9, [rel bump_end]
        ja .new_region
.carve:
        mov [rel bump_ptr], r9
        mov r10, [rel active_region]
        mov [r10 + R_TOP], r9

        mov r10, MAGIC
        mov [r8+0], r10
        mov [r8+8], rbx
        mov r10, [rel active_region]
        mov [r8+16], r10
        mov qword [r8+24], 1
        mov [r8 + r13 - BLOCK_FOOTER], r13
        lea rax, [r8 + BLOCK_HEADER]
        jmp .done

.new_region:
        mov rdi, r13
        add rdi, REGION_HEADER
        jc .fail
        mov r10, REGION_SIZE
        cmp rdi, r10
        cmova r10, rdi
        add r10, 31                    ; region size is a multiple of 32
        and r10, -32

        push r10
        mov rdi, r10
        sub rsp, 8
        call memory_sys_alloc
        add rsp, 8
        pop r10
        test rax, rax
        js .fail

        mov r8, rax
        mov r9, REGION_MAGIC
        mov [r8 + R_MAGIC], r9
        mov [r8 + R_SIZE], r10
        mov r9, [rel region_list]
        mov [r8 + R_NEXT], r9
        lea r9, [r8 + REGION_HEADER]
        mov [r8 + R_TOP], r9
        mov qword [r8 + REGION_HEADER - BLOCK_FOOTER], 0
        mov [rel region_list], r8
        mov [rel active_region], r8
        mov [rel bump_ptr], r9
        lea r9, [r8 + r10]
        mov [rel bump_end], r9
        mov r8, [rel bump_ptr]
        mov r9, r8
        add r9, r13
        jmp .carve

.fail:
        mov rax, -1
.done:
        pop r13
        pop r12
        pop rbx
        ret

memory_round:                          ; rdi = bytes, rax = capacity, rcx = class, rdx = stride
        mov rdx, rdi
        add rdx, OVERHEAD
        jc .fail
        cmp rdx, SMALL_STRIDE_MAX
        ja .large
        add rdx, 31
        and rdx, -32
        mov rax, rdx
        sub rax, OVERHEAD
        mov rcx, rdx
        shr rcx, 5
        sub rcx, 2
        ret
.large:
        dec rdx
        bsr rcx, rdx
        inc rcx
        cmp rcx, 46
        ja .fail
        mov rdx, 1
        shl rdx, cl
        mov rax, rdx
        sub rax, OVERHEAD
        add rcx, SMALL_CLASSES - 14
        ret
.fail:
        xor eax, eax
        xor ecx, ecx
        xor edx, edx
        ret

class_index:                           ; rdi = capacity, rax = class index
        mov rax, rdi
        add rax, OVERHEAD
        cmp rax, SMALL_STRIDE_MAX
        ja .large
        shr rax, 5
        sub rax, 2
        ret
.large:
        bsr rax, rax
        sub rax, 14
        add rax, SMALL_CLASSES
        ret

unlink_block:                          ; rdi = free block header, removes it in O(1)
        mov rax, [rdi + BLOCK_HEADER + 16]   ; stored class index
        mov rdx, [rdi + BLOCK_HEADER + 8]    ; previous free block
        mov rcx, [rdi + BLOCK_HEADER]        ; next free block

        test rdx, rdx
        jz .head
        mov [rdx + BLOCK_HEADER], rcx
        jmp .next
.head:
        lea r8, [rel free_lists]
        mov [r8 + rax*8], rcx
.next:
        test rcx, rcx
        jz .done
        mov [rcx + BLOCK_HEADER + 8], rdx
.done:
        ret

memory_free_locked:                    ; rdi = pointer, rsi is ignored, the lock is held
        push rbx
        push r12
        push r13
        push r14
        push r15
        test rdi, rdi
        jz .ok
        test rdi, 31
        jnz .fail
        mov rbx, rdi
        sub rbx, BLOCK_HEADER
        mov rax, MAGIC
        cmp [rbx+0], rax
        jne .fail
        cmp qword [rbx+24], 1
        jne .fail

        mov r12, [rbx+16]              ; region
        test r12, r12
        jz .fail
        mov rax, REGION_MAGIC
        cmp [r12 + R_MAGIC], rax
        jne .fail
        mov r13, [rbx+8]               ; capacity
        add r13, OVERHEAD              ; stride
        lea rax, [rbx + r13 - BLOCK_FOOTER]
        cmp [rax], r13
        jne .fail

        ; merge with the next block if it is free
        lea r14, [rbx + r13]
        mov rax, [r12 + R_TOP]
        cmp r14, rax
        jae .prev
        mov rax, MAGIC
        cmp [r14+0], rax
        jne .prev
        cmp qword [r14+24], 0
        jne .prev
        cmp [r14+16], r12
        jne .prev
        mov rdi, r14
        call unlink_block
        mov rax, [r14+8]
        add rax, OVERHEAD
        add r13, rax
        mov rax, r13
        sub rax, OVERHEAD
        mov [rbx+8], rax
        lea rdx, [rbx + r13 - BLOCK_FOOTER]
        mov [rdx], r13

        ; merge with the previous block if it is free
.prev:
        lea rax, [r12 + REGION_HEADER]
        cmp rbx, rax
        jbe .top
        mov r14, [rbx - BLOCK_FOOTER]  ; previous stride
        test r14, r14
        jz .top
        mov r15, rbx
        sub r15, r14
        mov rax, MAGIC
        cmp [r15+0], rax
        jne .top
        cmp qword [r15+24], 0
        jne .top
        cmp [r15+16], r12
        jne .top
        mov rdi, r15
        call unlink_block
        add r13, r14
        mov rbx, r15
        mov rax, r13
        sub rax, OVERHEAD
        mov [rbx+8], rax
        lea rdx, [rbx + r13 - BLOCK_FOOTER]
        mov [rdx], r13

        ; the block ends at the active region top, give the space back
.top:
        mov rax, [rel active_region]
        cmp r12, rax
        jne .reclaim
        lea rdx, [rbx + r13]
        cmp rdx, [rel bump_ptr]
        jne .push
        mov [rel bump_ptr], rbx
        mov [r12 + R_TOP], rbx
        mov qword [rbx+0], 0
        jmp .ok

        ; a fully free non-active region is unmapped
.reclaim:
        mov rax, [r12 + R_TOP]
        lea rdx, [rbx + r13]
        cmp rdx, rax
        jne .push
        lea rax, [r12 + REGION_HEADER]
        cmp rbx, rax
        jne .push
        mov rdi, r12
        call region_unlink
        test rax, rax
        js .fail
        mov rdi, r12
        mov rsi, [r12 + R_SIZE]
        call memory_sys_free
        test rax, rax
        js .fail
        jmp .ok

.push:
        mov rdi, [rbx+8]
        call class_index               ; rax = class index
        lea rdx, [rel free_lists]
        mov rcx, [rdx + rax*8]         ; current head of the class
        mov [rbx + BLOCK_HEADER], rcx
        mov qword [rbx + BLOCK_HEADER + 8], 0
        mov [rbx + BLOCK_HEADER + 16], rax
        test rcx, rcx
        jz .no_head
        mov [rcx + BLOCK_HEADER + 8], rbx
.no_head:
        mov qword [rbx+24], 0
        mov [rdx + rax*8], rbx
.ok:
        xor eax, eax
        jmp .done
.fail:
        mov rax, -1
.done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

region_unlink:                         ; rdi = region base, returns 0 or -1
        lea rdx, [rel region_list]
        mov rcx, [rdx]
.loop:
        test rcx, rcx
        jz .missing
        cmp rcx, rdi
        je .found
        lea rdx, [rcx + R_NEXT]
        mov rcx, [rdx]
        jmp .loop
.found:
        mov rax, [rdi + R_NEXT]
        mov [rdx], rax
        xor eax, eax
        ret
.missing:
        mov rax, -1
        ret

        global memory_free:function
memory_free:                           ; rdi = pointer, rsi is ignored
        push rdi
        lea rdi, [rel allocator_lock]
        call lock_acquire
        pop rdi
        sub rsp, 8
        call memory_free_locked
        add rsp, 8
        push rax
        lea rdi, [rel allocator_lock]
        call lock_release
        pop rax
        ret

memory_realloc_locked:                 ; rdi = pointer, rsi is ignored, rdx = new size
        push rbx
        push r12
        push r13
        push r14
        push r15
        test rdi, rdi
        jz .alloc
        test rdx, rdx
        jz .free_zero
        test rdi, 31
        jnz .fail
        mov rbx, rdi
        sub rbx, BLOCK_HEADER
        mov rax, MAGIC
        cmp [rbx+0], rax
        jne .fail
        cmp qword [rbx+24], 1
        jne .fail
        mov r12, [rbx+8]               ; old capacity
        mov r13, r12
        add r13, OVERHEAD              ; old stride
        lea rax, [rbx + r13 - BLOCK_FOOTER]
        cmp [rax], r13
        jne .fail

        mov rdi, rdx
        call memory_round              ; rax = capacity, rdx = stride
        test rax, rax
        jz .fail
        mov r14, rax                   ; new capacity
        mov r15, rdx                   ; new stride
        cmp r14, r12
        jbe .same

        mov rax, [rel active_region]
        cmp [rbx+16], rax
        jne .move
        lea rcx, [rbx + r13]
        cmp rcx, [rel bump_ptr]
        jne .move
        lea rcx, [rbx + r15]
        jc .fail
        cmp rcx, [rel bump_end]
        ja .move

        mov [rel bump_ptr], rcx        ; grow the top block in place
        mov [rax + R_TOP], rcx
        mov [rbx+8], r14
        lea rax, [rbx + r15 - BLOCK_FOOTER]
        mov [rax], r15
        lea rax, [rbx + BLOCK_HEADER]
        jmp .done

.same:
        lea rax, [rbx + BLOCK_HEADER]
        jmp .done

.move:
        mov rdi, r14
        call memory_alloc_locked
        test rax, rax
        js .fail
        mov r14, rax                   ; new payload
        mov rdi, r14
        lea rsi, [rbx + BLOCK_HEADER]
        mov rdx, r12
        call memory_copy
        lea rdi, [rbx + BLOCK_HEADER]
        mov rsi, r12
        call memory_free_locked
        mov rax, r14
        jmp .done

.alloc:
        mov rdi, rdx
        call memory_alloc_locked
        jmp .done
.free_zero:
        call memory_free_locked
        test rax, rax
        js .fail
        xor eax, eax
        jmp .done
.fail:
        mov rax, -1
.done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

        global memory_realloc:function
memory_realloc:                        ; rdi = pointer, rsi = old size (ignored), rdx = new size
        push rdi
        push rdx
        sub rsp, 8
        lea rdi, [rel allocator_lock]
        call lock_acquire
        add rsp, 8
        pop rdx
        pop rdi
        sub rsp, 8
        call memory_realloc_locked
        add rsp, 8
        push rax
        lea rdi, [rel allocator_lock]
        call lock_release
        pop rax
        ret

lock_acquire:                          ; rdi = lock word, futex based mutex
        xor eax, eax
        mov edx, 1
        lock cmpxchg dword [rdi], edx
        jz .acquired
.contended:
        mov eax, 1
        mov edx, 2
        lock cmpxchg dword [rdi], edx
.retry:
        cmp dword [rdi], 0
        je .again
        mov eax, 202                   ; futex
        xor esi, esi                   ; FUTEX_WAIT
        mov edx, 2
        xor r10d, r10d                 ; no timeout
        syscall
.again:
        xor eax, eax
        mov edx, 2
        lock cmpxchg dword [rdi], edx
        jz .acquired
        jmp .retry
.acquired:
        ret

lock_release:                          ; rdi = lock word
        xor eax, eax
        xchg dword [rdi], eax
        cmp eax, 2
        jne .done
        mov eax, 202                   ; futex
        mov esi, 1                     ; FUTEX_WAKE
        mov edx, 1
        syscall
.done:
        ret

memory_sys_alloc:                      ; rdi = bytes, returns address or -errno
        mov rax, 9
        mov rsi, rdi
        mov rdi, 0
        mov rdx, 0x3                   ; PROT_READ | PROT_WRITE
        mov r10, 0x22                  ; MAP_PRIVATE | MAP_ANONYMOUS
        mov r8, -1
        mov r9, 0
        syscall
        ret

memory_sys_free:                       ; rdi = address, rsi = length, returns 0 or -errno
        mov rax, 11
        syscall
        ret

        global memory_copy:function
memory_copy:                           ; rdi = destination, rsi = source, rdx = bytes
        mov rax, rdi
        mov rcx, rdx
        cld
        rep movsb
        ret

        global memory_move:function
memory_move:                           ; rdi = destination, rsi = source, rdx = bytes
        mov rax, rdi
        mov rcx, rdx
        cmp rcx, 0
        je .done
        cmp rdi, rsi
        je .done
        jbe .forward
.backward:
        add rdi, rcx
        sub rdi, 1
        add rsi, rcx
        sub rsi, 1
        std
        rep movsb
        cld
        ret
.forward:
        cld
        rep movsb
.done:
        ret

