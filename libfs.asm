section .text
        global file_exists:function
file_exists:                           ; user must set rdi to filepath
        test rdi, rdi
        jz .failed

        sub rsp, 144                   ; allocate stat buffer on stack

        mov rax, 4
        mov rsi, rsp                   ; move stat buffer address into rsi
        syscall

        add rsp, 144                   ; restore stack pointer
        test rax, rax
        jnz .failed

        xor rax, rax
        ret

.failed:
        mov rax, -1
        ret

        global file_size:function
file_size:
        test rdi, rdi
        jz .failed

        sub rsp, 144                   ; allocate stat buffer on stack

        mov rax, 4
        mov rsi, rsp                   ; move stat buffer address into rsi
        syscall

        test rax, rax
        jnz .failed_stat

        mov rax, [rsp+48]              ; move length into rax
        add rsp, 144                   ; restore stack pointer
        ret

.failed_stat:
        add rsp, 144
.failed:
        mov rax, -1
        ret

        global file_delete:function
file_delete:
        test rdi, rdi
        jz .failed

        mov rax, 87
        syscall

        test rax, rax
        jnz .failed

        ret
.failed:
        mov rax, -1
        ret

        global file_read:function
file_read:
        test rdi, rdi
        jz .failed

        test rsi, rsi
        jz .failed

        test rdx, rdx
        jz .zero_read

        push rsi
.open_loop:
        mov rax, 2
        xor rsi, rsi
        syscall
        cmp rax, -4
        je .open_loop
        pop rsi

        test rax, rax
        js .failed

        mov rdi, rax
        xor r8, r8
.read_loop:
        xor rax, rax
        syscall

        cmp rax, -4
        je .read_loop

        test rax, rax
        js .failed_read
        jz .done

        add r8, rax
        add rsi, rax
        sub rdx, rax
        jnz .read_loop

.done:
        mov rax, 3
        syscall

        test rax, rax
        jnz .failed

        mov rax, r8
        ret
.failed_read:
        mov rax, 3
        syscall
        jmp .failed
.zero_read:
        xor rax, rax
        ret
.failed:
        mov rax, -1
        ret
        global file_write:function
file_write:
        mov r10, 0x241
        jmp file_write_internal
        global file_append:function
file_append:
        mov r10, 0x441
        jmp file_write_internal
file_write_internal:
        test rdi, rdi
        jz .failed

        test rsi, rsi
        jz .failed

        push rsi                       ; save rsi (write buffer)
        push rdx                       ; save rdx(length to write)

.open_loop:
        mov rax, 2
        mov rsi, r10
        mov rdx, 0o644
        syscall
        cmp rax, -4
        je .open_loop

        pop rdx                        ; restore rdx
        pop rsi                        ; restore rsi

        test rax, rax
        js .failed

        mov rdi, rax
        mov r8, 0
        cmp rdx, 0
        jz .done
.write_loop:
        mov rax, 1
        syscall

        cmp rax, -4
        je .write_loop

        test rax, rax
        jle .failed_write

        add r8, rax
        add rsi, rax
        sub rdx, rax
        jnz .write_loop

.done:
        mov rax, 3
        syscall
        test rax, rax
        jnz .failed
        mov rax, r8
        ret
.failed_write:
        mov rax, 3
        syscall
        jmp .failed
.failed:
        mov rax, -1
        ret

        global file_copy:function
        global file_move:function
