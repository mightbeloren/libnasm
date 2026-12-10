section .text

        global memory_alloc:function
memory_alloc:                          ; user must set rdi the required amount of bytes
        mov rax, 9
        mov rsi, rdi                   ; Required allocation size in bytes
        mov rdi, 0                     ; No Hint
        mov rdx, 0x3                   ; PROT_READ | PROT_WRITE
        mov r10, 0x22                  ; MAP_PRIVATE | MAP_ANONYMOUS
        mov r8, -1                     ; No File Descriptor
        mov r9, 0                      ; No offset
        syscall                        ; calls mmap syscall and returns address in rax or -errno in rax (allocated memory is 0 filled)
        ret

        global memory_realloc:function
memory_realloc:                        ; user must set rdi to existing address, rsi to old size and rdx to new size
        mov rax, 25
        mov r10, 1                     ; MREMAP_MAYMOVE, kernel may move the mapping
        syscall                        ; returns new address in rax or -errno in rax
        ret
        global memory_free:function
memory_free:                           ; user must set rdi to address and rsi to length of bytes to free
        mov rax, 11
        syscall                        ; returns 0 in rax or -errno in rax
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
