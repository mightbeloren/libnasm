; file helpers using raw Linux file syscalls, no libc needed

section .text
        global file_open:function
file_open:                             ; rdi = path, rsi = Linux open flags, rdx = creation mode
        test rdi, rdi
        jz fs_failed
        or esi, 0x80000                ; O_CLOEXEC: do not leak the descriptor across exec
.retry:
        mov eax, 2                     ; open syscall, returns the descriptor on success
        syscall
        cmp rax, -4
        je .retry
        test rax, rax
        js fs_failed
        ret

        global file_close:function
file_close:                            ; rdi = file descriptor, returns 0 or -1
        mov eax, 3                     ; Linux close must not be retried, even on EINTR
        jmp fs_status_syscall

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

        global file_copy:function
file_copy:                             ; rdi = source path, rsi = destination path, returns 0 or -1
        test rdi, rdi
        jz fs_failed
        test rsi, rsi
        jz fs_failed
        push r12
        push r13
        push r14
        sub rsp, 8192                  ; reuse the I/O buffer for the initial fstat
        mov r12, rsi                   ; keep destination path for cleanup
.open_src:
        mov eax, 2                     ; open source without blocking on a FIFO
        mov esi, 0x80800               ; O_CLOEXEC | O_NONBLOCK | O_RDONLY
        syscall
        cmp rax, -4
        je .open_src
        test rax, rax
        js .failed
        mov r13, rax
        mov edi, eax
        mov rsi, rsp
        mov eax, 5                     ; fstat: only copy regular files
        syscall
        test rax, rax
        jnz .close_src_failed
        mov eax, [rsp+24]              ; st_mode
        and eax, 0o170000
        cmp eax, 0o100000
        jne .close_src_failed
.open_dst:
        mov eax, 2
        mov rdi, r12
        mov esi, 0x800c1               ; O_CLOEXEC | O_WRONLY | O_CREAT | O_EXCL
        mov edx, 0o644
        syscall
        cmp rax, -4
        je .open_dst
        test rax, rax
        js .close_src_failed
        mov r14, rax
.read:
        xor eax, eax                   ; read next chunk
        mov rdi, r13
        mov rsi, rsp
        mov edx, 8192
        syscall
        cmp rax, -4
        je .read
        test rax, rax
        js .close_both_failed
        jz .done
        mov rdx, rax
        mov rdi, r14
.write:
        mov eax, 1                     ; finish writing this chunk before reading again
        syscall
        cmp rax, -4
        je .write
        test rax, rax
        jle .close_both_failed
        add rsi, rax
        sub rdx, rax
        jnz .write
        jmp .read
.done:
        mov eax, 3
        mov rdi, r13
        syscall
        mov r8, rax
        mov eax, 3
        mov rdi, r14
        syscall
        or rax, r8
        jnz .unlink_failed
        jmp .return
.close_both_failed:
        mov eax, 3
        mov rdi, r13
        syscall
        mov eax, 3
        mov rdi, r14
        syscall
.unlink_failed:
        mov eax, 87                    ; best effort: remove the incomplete destination
        mov rdi, r12
        syscall
        jmp .failed
.close_src_failed:
        mov eax, 3
        mov rdi, r13
        syscall
.failed:
        mov rax, -1
.return:
        add rsp, 8192
        pop r14
        pop r13
        pop r12
        ret

        global file_move:function
file_move:                             ; rdi = source path, rsi = destination path, returns 0 or -1
        test rdi, rdi
        jz fs_failed
        test rsi, rsi
        jz fs_failed
        mov r10, rsi                   ; new path
        mov rsi, rdi                   ; old path
        mov edi, -100                  ; AT_FDCWD for both paths
        mov edx, edi
        mov r8d, 1                     ; RENAME_NOREPLACE: no racy existence check
        mov eax, 316                   ; renameat2 syscall
        jmp fs_status_syscall

        global dir_create:function
dir_create:                            ; rdi = path, rsi = permissions, returns 0 or -1
        test rdi, rdi
        jz fs_failed
        mov eax, 83                    ; mkdir syscall
        jmp fs_status_syscall

        global dir_remove:function
dir_remove:                            ; rdi = path to an empty directory, returns 0 or -1
        test rdi, rdi
        jz fs_failed
        mov eax, 84                    ; rmdir syscall
        jmp fs_status_syscall

        global dir_exists:function
dir_exists:                            ; rdi = path, returns 0 for a directory or -1 otherwise
        test rdi, rdi
        jz fs_failed
        sub rsp, 144
        mov rsi, rsp
        mov eax, 4                     ; stat follows symbolic links
        syscall
        test rax, rax
        jnz .stat_failed
        mov edx, [rsp+24]              ; st_mode
        add rsp, 144
        and edx, 0o170000
        cmp edx, 0o040000
        jne fs_failed
        ret
.stat_failed:
        add rsp, 144
        jmp fs_failed

; Iterator state: fd (qword), cursor and end (dwords), then 4096 bytes of getdents64 data.
; Entry: one Linux DT_* type byte followed by 256 bytes for the NUL-terminated name.
        global dir_open:function
dir_open:                              ; rdi = path, rsi = state, returns 0 or -1
        test rsi, rsi
        jz fs_failed
        mov qword [rsi], -1            ; leave a failed open in the closed state
        test rdi, rdi
        jz fs_failed
        mov r8, rsi
        mov esi, 0x90000               ; O_CLOEXEC | O_DIRECTORY | O_RDONLY
.retry:
        mov eax, 2
        syscall
        cmp rax, -4
        je .retry
        test rax, rax
        js fs_failed
        mov [r8], rax
        mov qword [r8+8], 0            ; empty buffer until the first dir_next
        xor eax, eax
        ret

        global dir_next:function
dir_next:                              ; rdi = state, rsi = entry, returns 1, 0 at EOF, or -1
        test rdi, rdi
        jz fs_failed
        test rsi, rsi
        jz fs_failed
        cmp qword [rdi], 0
        jl fs_failed
        mov r8, rdi
        mov r9, rsi
.next:
        mov eax, [r8+8]
        cmp eax, [r8+12]
        jb .record
.refill:
        mov rdi, [r8]
        lea rsi, [r8+16]
        mov edx, 4096
        mov eax, 217                   ; getdents64 syscall
        syscall
        cmp rax, -4
        je .refill
        test rax, rax
        js fs_failed
        jz .done
        mov [r8+12], eax
        xor eax, eax
.record:
        lea rsi, [r8+rax+16]
        movzx edx, word [rsi+16]       ; linux_dirent64.d_reclen
        add eax, edx
        mov [r8+8], eax
        mov r10b, [rsi+18]             ; linux_dirent64.d_type (0 means unknown)
        add rsi, 19                    ; linux_dirent64.d_name
        cmp byte [rsi], '.'
        jne .copy
        cmp byte [rsi+1], 0
        je .next
        cmp word [rsi+1], '.'          ; '..' followed by NUL
        je .next
.copy:
        xor ecx, ecx
.name_length:
        cmp ecx, 256
        jae fs_failed                  ; entry name does not fit the public buffer
        cmp byte [rsi+rcx], 0
        lea ecx, [ecx+1]
        jne .name_length
        mov [r9], r10b
        lea rdi, [r9+1]
        cld
        rep movsb
        mov eax, 1
.done:
        ret

        global dir_close:function
dir_close:                             ; rdi = state from dir_open, returns 0 or -1
        test rdi, rdi
        jz fs_failed
        mov rax, [rdi]
        test rax, rax
        js fs_failed
        mov qword [rdi], -1            ; Linux close must not be retried, even on EINTR
        mov rdi, rax
        mov eax, 3
fs_status_syscall:                     ; translate syscall status to the libfs convention
        syscall
        test rax, rax
        jnz fs_failed
        ret
fs_failed:
        mov rax, -1
        ret

        global path_join:function
path_join:                             ; rdi = left, rsi = right, rdx = output, rcx = output capacity
        test rdi, rdi
        jz fs_failed
        test rsi, rsi
        jz fs_failed
        test rdx, rdx
        jz fs_failed
        mov r8, rdi                    ; left path
        mov r9, rsi                    ; right path
        mov r10, rdx                   ; output buffer
        mov r11, rcx                   ; capacity includes the terminator
        xor ecx, ecx                   ; left length
        xor edx, edx                   ; right length
        xor edi, edi                   ; separator length
        cmp byte [r9], '/'
        je .scan_right                 ; an absolute right path replaces the left path
.scan_left:
        cmp byte [r8+rcx], 0
        je .scan_right
        inc rcx
        jmp .scan_left
.scan_right:
        cmp byte [r9+rdx], 0
        je .separator
        inc rdx
        jmp .scan_right
.separator:
        test rcx, rcx
        jz .check_size
        test rdx, rdx
        jz .check_size
        cmp byte [r8+rcx-1], '/'
        je .check_size
        mov edi, 1                     ; insert a separator only between nonempty components
.check_size:
        mov rax, rcx
        add rax, rdx
        jc fs_failed
        add rax, rdi
        jc fs_failed
        cmp rax, r11
        jae fs_failed                  ; leave output unchanged on insufficient capacity
        mov r11, rdi
        mov rdi, r10
        mov rsi, r8
        cld
        rep movsb
        test r11, r11
        jz .copy_right
        mov byte [rdi], '/'
        inc rdi
.copy_right:
        mov rsi, r9
        mov rcx, rdx
        rep movsb
        mov byte [rdi], 0
        ret

        global path_basename:function
path_basename:                         ; rdi = path, rsi = output, rdx = capacity
        xor r8d, r8d
        jmp path_dirname.scan

        global path_dirname:function
path_dirname:                          ; rdi = path, rsi = output, rdx = capacity
        mov r8d, 1
.scan:
        test rdi, rdi
        jz fs_failed
        test rsi, rsi
        jz fs_failed
        xor eax, eax
.length:
        cmp byte [rdi+rax], 0
        je .trim
        inc rax
        jmp .length
.trim:
        test rax, rax
        jz .dot
        cmp rax, 1                     ; preserve a single slash for the root
        je .component
        cmp byte [rdi+rax-1], '/'
        jne .component
        dec rax
        jmp .trim
.component:
        mov rcx, rax
.find_start:
        test rcx, rcx
        jz .start_found
        cmp byte [rdi+rcx-1], '/'
        je .start_found
        dec rcx
        jmp .find_start
.start_found:
        cmp rcx, rax                   ; all slashes: both results are '/'
        je .copy
        test r8d, r8d
        jnz .parent
        add rdi, rcx                   ; basename begins after the last separator
        sub rax, rcx
        jmp .copy
.parent:
        test rcx, rcx
        jz .dot                        ; a bare filename belongs to the current directory
        mov rax, rcx
.trim_parent:
        cmp rax, 1
        jbe .copy
        cmp byte [rdi+rax-1], '/'
        jne .copy
        dec rax
        jmp .trim_parent
.dot:
        lea rdi, [rel path_dot]
        mov eax, 1
.copy:
        cmp rax, rdx
        jae fs_failed
        mov rcx, rax
        xchg rdi, rsi
        cld
        rep movsb
        mov byte [rdi], 0
        ret

section .rodata
path_dot:
        db '.'
