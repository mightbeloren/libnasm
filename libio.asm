; File descriptor I/O using raw Linux syscalls, no libc needed.

section .text
        global io_read:function
io_read:                               ; rdi = fd, rsi = buffer, rdx = limit, returns bytes read or -1
        test rdx, rdx
        js io_failed                   ; byte counts must fit in a signed return value
        jz io_empty
        test rsi, rsi
        jz io_failed
.retry:
        xor eax, eax                   ; read syscall
        syscall
        cmp rax, -4                    ; EINTR
        je .retry
        test rax, rax
        js io_failed
        ret                            ; a successful read may be short; 0 means EOF

        global io_write:function
io_write:                              ; rdi = fd, rsi = buffer, rdx = count, returns count or -1
        test rdx, rdx
        js io_failed
        jz io_empty
        test rsi, rsi
        jz io_failed
        mov r8, rdx                    ; save the original count
.write:
        mov eax, 1                     ; write syscall
        syscall
        cmp rax, -4                    ; EINTR
        je .write
        test rax, rax
        jle io_failed                  ; a zero-byte write would not advance the loop
        add rsi, rax
        sub rdx, rax
        jnz .write
        mov rax, r8
        ret

io_empty:
        xor eax, eax
        ret
io_failed:
        mov rax, -1
        ret

section .note.GNU-stack noalloc noexec nowrite progbits
