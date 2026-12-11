; user space memory allocator backed by mmap
;
; memory_alloc, memory_realloc and memory_free work on a heap made of regions
; mapped with mmap. The kernel is only called when a new region is needed, so
; allocate/free/realloc calls that fit in existing space stay in user space.
;
; Block layout (32 bytes; the pointer returned to the caller points after it):
;   +0  magic    block marker
;   +8  capacity payload size in bytes
;   +16 next     next block in the same size class (only valid while free)
;   +24 state    0 = free, 1 = allocated
;
; Blocks are 32 byte aligned, so returned pointers are 32 byte aligned.
;
; Free blocks are kept in size classes, one list per class. Sizes up to 4096
; bytes round up to a multiple of 32 (128 classes). Larger sizes round up to
; the next power of two (one class each). Allocating and freeing are a single
; list pop or push, so they do not depend on how many blocks are in the heap.
;
; When the class list is empty the block is carved from the current region. A
; block that is the last one carved from the region is returned to the region
; when it is freed, and memory_realloc grows such a block in place without
; copying. Regions are never returned to the kernel and the allocator is not
; thread safe. A freshly mapped region is zero filled, a block taken from a
; free list is not.

%define BLOCK_HEADER  32
%define REGION_SIZE   0x100000
%define SMALL_MAX     4096
%define SMALL_CLASSES 128
%define NUM_CLASSES   176
%define MAGIC         0x4C49424E41534D42

section .data
align 16
free_lists:     times NUM_CLASSES dq 0
bump_ptr:       dq 0
bump_end:       dq 0

section .text
        global memory_alloc:function
memory_alloc:                          ; user must set rdi to the number of bytes, returns a pointer or -1
        push rbx
        test rdi, rdi
        jz .failed_pop

        call memory_round              ; rax = class capacity, rcx = class index
        test rax, rax
        jz .failed_pop

        mov rbx, rax                   ; rbx holds the class capacity
        lea rdx, [rel free_lists]
        mov r8, [rdx + rcx*8]          ; first block in this size class
        test r8, r8
        jz .bump

        mov r9, [r8+16]                ; unlink the block from the class list
        mov [rdx + rcx*8], r9
        mov qword [r8+24], 1           ; mark it allocated
        lea rax, [r8 + BLOCK_HEADER]
        pop rbx
        ret

.bump:
        mov r8, [rel bump_ptr]
        lea r9, [r8 + BLOCK_HEADER]
        add r9, rbx                    ; end of the new block
        jc .failed_pop
        cmp r9, [rel bump_end]
        ja .new_region

.carve:
        mov [rel bump_ptr], r9
        mov r10, MAGIC
        mov [r8+0], r10
        mov [r8+8], rbx
        mov qword [r8+16], 0
        mov qword [r8+24], 1
        lea rax, [r8 + BLOCK_HEADER]
        pop rbx
        ret

.new_region:
        mov rdi, rbx
        add rdi, BLOCK_HEADER          ; bytes needed for this block
        jc .failed_pop
        mov r10, REGION_SIZE
        cmp rdi, r10
        cmova r10, rdi                 ; map at least one full region

        push r10                       ; save the region size
        mov rdi, r10
        sub rsp, 8
        call memory_sys_alloc
        add rsp, 8
        pop r10
        test rax, rax
        js .failed_pop

        mov r8, rax
        mov [rel bump_ptr], r8         ; start a fresh region
        lea r9, [r8 + r10]
        mov [rel bump_end], r9
        lea r9, [r8 + BLOCK_HEADER]
        add r9, rbx
        jmp .carve

.failed_pop:
        pop rbx
.failed:
        mov rax, -1
        ret

memory_round:                          ; rdi = requested bytes, returns rax = class capacity and rcx = class index (0 on failure)
        cmp rdi, 32
        jbe .min

        cmp rdi, SMALL_MAX
        ja .large

        add rdi, 31                    ; round up to a multiple of 32
        and rdi, -32
        mov rax, rdi
        mov rcx, rdi
        shr rcx, 5
        dec rcx                        ; class index = size / 32 - 1
        ret

.min:
        mov eax, 32
        xor ecx, ecx
        ret

.large:
        dec rdi
        bsr rcx, rdi                   ; round up to the next power of two
        inc rcx
        cmp rcx, 46                    ; larger than the usable address space
        ja .fail
        mov rax, 1
        shl rax, cl
        add rcx, SMALL_CLASSES - 13    ; the first large class is 8192 (2^13)
        ret

.fail:
        xor eax, eax
        ret

        global memory_free:function
memory_free:                           ; user must set rdi to the pointer, rsi is ignored, returns 0 or -1
        test rdi, rdi
        jz .ok

        test rdi, 31                   ; payloads are 32 byte aligned
        jnz .failed

        mov rax, rdi
        sub rax, BLOCK_HEADER
        mov rcx, MAGIC
        cmp [rax+0], rcx               ; validate the block header
        jne .failed
        cmp qword [rax+24], 1          ; catch a double free
        jne .failed

        mov rcx, [rel bump_ptr]        ; is it the last block carved from the region?
        lea rdx, [rax + BLOCK_HEADER]
        add rdx, [rax+8]
        cmp rdx, rcx
        jne .push

        mov [rel bump_ptr], rax        ; give the space back to the region
        mov qword [rax+0], 0           ; clear the header, a second free must fail
        xor eax, eax
        ret

.push:
        mov rdx, [rax+8]               ; the capacity selects the size class
        push rax
        mov rdi, rdx
        call class_index
        pop rdx
        lea rcx, [rel free_lists]
        mov r8, [rcx + rax*8]
        mov [rdx+16], r8               ; link the block at the head of its class
        mov qword [rdx+24], 0
        mov [rcx + rax*8], rdx
.ok:
        xor eax, eax
        ret
.failed:
        mov rax, -1
        ret

class_index:                           ; rdi = block capacity, returns rax = class index
        cmp rdi, SMALL_MAX
        ja .large
        mov rax, rdi
        shr rax, 5
        dec rax
        ret
.large:
        bsr rax, rdi
        sub rax, 13
        add rax, SMALL_CLASSES
        ret

        global memory_realloc:function
memory_realloc:                        ; user must set rdi to the pointer, rsi to the old size (ignored) and rdx to the new size
        test rdi, rdi
        jz .alloc                      ; realloc(0, size) behaves like alloc

        test rdx, rdx
        jz .free_zero                  ; realloc(ptr, 0) frees the block and returns 0

        test rdi, 31
        jnz .failed

        mov rax, rdi
        sub rax, BLOCK_HEADER
        mov rcx, MAGIC
        cmp [rax+0], rcx               ; validate the block header
        jne .failed
        cmp qword [rax+24], 1
        jne .failed

        push rbx
        push r12
        sub rsp, 8
        mov rbx, rax                   ; rbx holds the old block header

        mov rdi, rdx
        call memory_round              ; rax = new capacity
        test rax, rax
        jz .failed_pop
        cmp rax, [rbx+8]               ; the block is already big enough
        jbe .same

        mov r8, [rel bump_ptr]         ; only the last block of the region can grow in place
        lea r9, [rbx + BLOCK_HEADER]
        add r9, [rbx+8]
        cmp r9, r8
        jne .move

        lea r9, [rbx + BLOCK_HEADER]
        add r9, rax                    ; new end of the block
        jc .failed_pop
        cmp r9, [rel bump_end]
        ja .move

        mov [rel bump_ptr], r9         ; grow in place, nothing is copied
        mov [rbx+8], rax
        lea rax, [rbx + BLOCK_HEADER]
        jmp .done

.same:
        lea rax, [rbx + BLOCK_HEADER]
        jmp .done

.move:
        mov rdi, rax
        call memory_alloc              ; allocate a bigger block
        test rax, rax
        js .failed_pop
        mov r12, rax                   ; save the new payload pointer

        mov rsi, rbx
        add rsi, BLOCK_HEADER          ; source is the old payload
        mov rdi, r12                   ; destination is the new payload
        mov rdx, [rbx+8]               ; copy the whole old payload
        call memory_copy
        lea rdi, [rbx + BLOCK_HEADER]  ; release the old block
        mov rsi, [rbx+8]
        call memory_free
        mov rax, r12
.done:
        add rsp, 8
        pop r12
        pop rbx
        ret
.failed_pop:
        add rsp, 8
        pop r12
        pop rbx
.failed:
        mov rax, -1
        ret

.alloc:
        mov rdi, rdx
        jmp memory_alloc

.free_zero:
        sub rsp, 8
        call memory_free
        add rsp, 8
        test rax, rax
        js .failed
        xor eax, eax
        ret

; raw syscall helpers used as the backing store by the allocator, local to this file
memory_sys_alloc:                      ; rdi = bytes, returns address or -errno
        mov rax, 9
        mov rsi, rdi                   ; required allocation size in bytes
        mov rdi, 0                     ; no hint
        mov rdx, 0x3                   ; PROT_READ | PROT_WRITE
        mov r10, 0x22                  ; MAP_PRIVATE | MAP_ANONYMOUS
        mov r8, -1                     ; no file descriptor
        mov r9, 0                      ; no offset
        syscall                        ; mmap, the memory is zero filled
        ret

memory_sys_realloc:                    ; rdi = old address, rsi = old size, rdx = new size, returns address or -errno
        mov rax, 25
        mov r10, 1                     ; MREMAP_MAYMOVE, the kernel may move the mapping
        syscall                        ; mremap
        ret

memory_sys_free:                       ; rdi = address, rsi = length in bytes, returns 0 or -errno
        mov rax, 11
        syscall                        ; munmap
        ret

        global memory_copy:function
memory_copy:                           ; user must set rdi to destination address, and rsi to source address and rdx to length of bytes to copy
        mov rax, rdi                   ; return destination address in rax
        mov rcx, rdx                   ; load length from rdx to rcx cause rcx is used by movsb as counter to increment
        cld                            ; copy direction (forward) std for backward
        rep movsb                      ; repeat moving bytes until rcx is 0
        ret

        global memory_move:function
memory_move:                           ; user must set rdi (destination address) rsi (source address) rdx (bytes to move)
        mov rax, rdi                   ; return destination address in rax
        mov rcx, rdx                   ; load length from rdx
        cmp rcx, 0                     ; compare whether rcx is 0
        je .done                       ; if rcx is 0 just return

        cmp rdi, rsi                   ; compare destination with source to decide the copy direction
        je .done                       ; if both addresses are the same there is nothing to move
        jbe .forward                   ; jump to .forward local label to perform forward copy when destination is lower than source

.backward:                             ; does backward (insertion) copy
        add rdi, rcx                   ; add (rcx) length to rdi (destination)
        sub rdi, 1                     ; subtract 1 from (rdi) destination to get the effective address with 0 based indexing
        add rsi, rcx                   ; add (rcx) length to rsi (source)
        sub rsi, 1                     ; subtract 1 from (rsi) source to get the effective address with 0 based indexing

        std                            ; set direction backward to push bytes due to insertion in the middle
        rep movsb
        cld                            ; set direction back to forward
        ret
.forward:                              ; does forward (removal) copy
        cld                            ; set direction to forward to move the bytes to removed parts in the array
        rep movsb

.done:                                 ; returns
        ret
