; file helpers using raw Linux file syscalls, no libc needed

section .text
        global file_exists:function
file_exists:                           ; user must set rdi to filepath, returns 0 if the path exists and -1 otherwise
        test rdi, rdi
        jz .failed

        sub rsp, 144                   ; allocate the struct stat buffer on the stack

        mov rax, 4                     ; stat syscall
        mov rsi, rsp                   ; move stat buffer address into rsi
        syscall

        add rsp, 144                   ; restore stack pointer
        test rax, rax
        jnz .failed                    ; stat failed, the path does not exist

        xor rax, rax
        ret

.failed:
        mov rax, -1
        ret

        global file_size:function
file_size:                             ; user must set rdi to filepath, returns the file size in bytes or -1
        test rdi, rdi
        jz .failed

        sub rsp, 144                   ; allocate the struct stat buffer on the stack

        mov rax, 4                     ; stat syscall
        mov rsi, rsp                   ; move stat buffer address into rsi
        syscall

        test rax, rax
        jnz .failed_stat               ; stat failed

        mov rax, [rsp+48]              ; move length into rax (st_size is at offset 48)
        add rsp, 144                   ; restore stack pointer
        ret

.failed_stat:
        add rsp, 144
.failed:
        mov rax, -1
        ret

        global file_delete:function
file_delete:                           ; user must set rdi to filepath, returns 0 on success and -1 on failure
        test rdi, rdi
        jz .failed

        mov rax, 87                    ; unlink syscall
        syscall

        test rax, rax
        jnz .failed

        ret
.failed:
        mov rax, -1
        ret

        global file_read:function
file_read:                             ; user must set rdi (filepath), rsi (buffer) and rdx (max bytes), returns bytes read or -1
        test rdi, rdi
        jz .failed

        test rsi, rsi
        jz .failed

        test rdx, rdx                  ; nothing to read, do not open the file
        jz .zero_read

        push rsi                       ; save the buffer address
.open_loop:
        mov rax, 2                     ; open syscall
        xor rsi, rsi                   ; O_RDONLY
        syscall
        cmp rax, -4                    ; EINTR, try again
        je .open_loop
        pop rsi                        ; restore the buffer address

        test rax, rax
        js .failed                     ; open failed

        mov rdi, rax                   ; file descriptor
        xor r8, r8                     ; total bytes read
.read_loop:
        xor rax, rax                   ; read syscall
        syscall

        cmp rax, -4                    ; EINTR, try again
        je .read_loop

        test rax, rax
        js .failed_read                ; read failed
        jz .done                       ; end of file

        add r8, rax                    ; count the bytes read
        add rsi, rax                   ; move the buffer forward
        sub rdx, rax                   ; reduce the remaining space
        jnz .read_loop

.done:
        mov rax, 3                     ; close syscall
        syscall

        test rax, rax
        jnz .failed                    ; close failed

        mov rax, r8                    ; return the bytes read
        ret
.failed_read:
        mov rax, 3                     ; close syscall
        syscall
        jmp .failed
.zero_read:
        xor rax, rax
        ret
.failed:
        mov rax, -1
        ret
        global file_write:function
file_write:                            ; user must set rdi (filepath), rsi (buffer) and rdx (bytes), creates or truncates the file
        mov r10, 0x241                 ; O_WRONLY | O_CREAT | O_TRUNC
        jmp file_write_internal
        global file_append:function
file_append:                           ; user must set rdi (filepath), rsi (buffer) and rdx (bytes), creates the file if needed
        mov r10, 0x441                 ; O_WRONLY | O_CREAT | O_APPEND
        jmp file_write_internal
file_write_internal:                   ; common write path, r10 holds the open flags, returns bytes written or -1
        test rdi, rdi
        jz .failed

        test rsi, rsi
        jz .failed

        push rsi                       ; save rsi (write buffer)
        push rdx                       ; save rdx(length to write)

.open_loop:
        mov rax, 2                     ; open syscall
        mov rsi, r10                   ; open flags
        mov rdx, 0o644                 ; mode for a newly created file
        syscall
        cmp rax, -4                    ; EINTR, try again
        je .open_loop

        pop rdx                        ; restore rdx
        pop rsi                        ; restore rsi

        test rax, rax
        js .failed                     ; open failed

        mov rdi, rax                   ; file descriptor
        mov r8, 0                      ; total bytes written
        cmp rdx, 0                     ; zero length write, the open already happened
        jz .done
.write_loop:
        mov rax, 1                     ; write syscall
        syscall

        cmp rax, -4                    ; EINTR, try again
        je .write_loop

        test rax, rax
        jle .failed_write              ; write failed or wrote nothing

        add r8, rax                    ; count the bytes written
        add rsi, rax                   ; move the buffer forward
        sub rdx, rax                   ; reduce the remaining bytes
        jnz .write_loop

.done:
        mov rax, 3                     ; close syscall
        syscall
        test rax, rax
        jnz .failed                    ; close failed
        mov rax, r8                    ; return the bytes written
        ret
.failed_write:
        mov rax, 3                     ; close syscall
        syscall
        jmp .failed
.failed:
        mov rax, -1
        ret

        ; the functions below are declared but not implemented yet
        global file_copy:function
        global file_move:function
