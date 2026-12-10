; depends on libmemory.asm to allocate or reallocate free or move or copy the vector bytes in memory

        extern memory_alloc
        extern memory_realloc
        extern memory_free
        extern memory_copy
        extern memory_move

section .text
        global vector_init:function
vector_init:                           ; user must set rdi to the element size in bytes
        test rdi, rdi
        jz .failed

        push rdi                       ; save element size
        mov rdi, 32
        call memory_alloc wrt ..plt    ; allocate the vector structure
        pop rdi                        ; restore element size
        cmp rax, 0                     ; compare whether the function returned a negative error
        jl .failed

        push rdi                       ; save element size
        push rax                       ; save structure address
        mov rdi, [rsp+8]               ; move element size into rdi
        imul rdi, 16                   ; initial capacity is 16 elements
        jo .failed_overflow            ; overflow check
        sub rsp, 8
        call memory_alloc wrt ..plt    ; allocate the element buffer
        add rsp, 8
        cmp rax, 0                     ; compare whether the function returned a negative error
        jl .failed_struct_free

        pop rdi                        ; restore structure address
        pop rdx                        ; restore element size
        mov [rdi+0], rax               ; store buffer address in the first field
        mov qword [rdi+8], 0           ; set second field (length) to 0
        mov qword [rdi+16], 16         ; set third field (capacity) to 16
        mov [rdi+24], rdx              ; store element size in the fourth field
        mov rax, rdi
        ret
.failed_struct_free:
        pop rdi                        ; restore structure address
        pop rdx                        ; discard element size
        push rax                       ; save allocation error
        mov rsi, 32
        call memory_free wrt ..plt     ; free the structure
        pop rax                        ; restore allocation error
        ret
.failed_overflow:
        pop rdi                        ; restore structure address
        pop rdx                        ; discard element size
        mov rsi, 32
        sub rsp, 8
        call memory_free wrt ..plt     ; free the structure
        add rsp, 8
        mov rax, -1                    ; initial buffer size is too large
        ret
.failed:
        mov rax, -1                    ; set rax to -1 if element size is 0
        ret

        global vector_destroy:function
vector_destroy:                        ; user must set rdi to vector struct address
        mov rax, 0                     ; set rax to 0
        test rdi, rdi                  ; check whether rdi (struct address) is 0
        jz .done                       ; return if user did not set rdi to struct address

        push rdi                       ; save structure address
        mov rsi, [rdi+16]              ; capacity
        imul rsi, [rdi+24]             ; capacity in bytes
        mov rdi, [rdi]                 ; buffer address
        call memory_free wrt ..plt     ; free the element buffer
        pop rdi                        ; restore structure address
        test rax, rax                  ; test if call succeeded in rax
        jnz .done                      ; jump to done if rax is non zero which means free returned failure

        mov rsi, 32                    ; structure size
        sub rsp, 8
        call memory_free wrt ..plt     ; free the structure
        add rsp, 8
.done:
        ret

        global vector_at:function
vector_at:                             ; user must set rdi to vector struct address and rsi to the index
        test rdi, rdi
        jz .failed

        cmp rsi, [rdi+8]               ; compare index with length
        jae .failed                    ; index is out of bounds

        mov rax, [rdi+24]              ; element size
        imul rax, rsi                  ; index * element size
        add rax, [rdi]                 ; add buffer address
        ret                            ; return the element address

.failed:
        xor eax, eax                   ; return 0 if the struct or index is invalid
        ret

        global vector_push:function
vector_push:                           ; user must set rdi (vector struct address) and rsi (source element address)
        test rdi, rdi
        jz .failed

        test rsi, rsi
        jz .failed

        mov r8, [rdi+8]                ; length
        cmp r8, [rdi+16]               ; compare length with capacity
        jb .space                      ; room available

        push rdi                       ; save structure address
        push rsi                       ; save source element address
        push r8                        ; save length
        mov rsi, r8
        add rsi, 1                     ; need room for one more element
        call vector_reserve            ; grow the buffer
        pop r8                         ; restore length
        pop rsi                        ; restore source element address
        pop rdi                        ; restore structure address
        test rax, rax
        js .failed                     ; reserve failed

.space:
        push rdi                       ; save structure address
        mov rax, [rdi+24]              ; element size
        mov r10, rax
        imul r10, r8                   ; length * element size
        add r10, [rdi]                 ; destination address
        mov rdi, r10
        mov rdx, rax                   ; element size
        call memory_copy wrt ..plt       ; copy the element into the buffer
        pop rdi                        ; restore structure address
        add qword [rdi+8], 1           ; increase length
        xor eax, eax
        ret

.failed:
        mov rax, -1
        ret

        global vector_pop:function
vector_pop:                            ; user must set rdi to vector struct address and rsi to a destination buffer (or 0 to drop the element)
        test rdi, rdi
        jz .failed

        mov r8, [rdi+8]                ; length
        test r8, r8
        jz .failed                     ; nothing to pop

        dec r8
        mov [rdi+8], r8                ; decrease length
        test rsi, rsi
        jz .ok                         ; destination is 0, just drop the element

        push rdi                       ; save structure address
        mov rdx, [rdi+24]              ; element size
        mov rax, rdx
        imul rax, r8                   ; offset of the last element
        add rax, [rdi]                 ; source address
        mov rdi, rsi                   ; destination address
        mov rsi, rax                   ; source address
        call memory_copy wrt ..plt       ; copy the last element out
        pop rdi                        ; restore structure address

.ok:
        xor eax, eax
        ret

.failed:
        mov rax, -1
        ret

        global vector_insert:function
vector_insert:                         ; user must set rdi (vector struct address), rsi (source element address), rdx (index)
        test rdi, rdi
        jz .failed

        test rsi, rsi
        jz .failed

        mov r8, [rdi+8]                ; length
        cmp rdx, r8                    ; compare index with length
        ja .failed                     ; index is out of bounds

        cmp r8, [rdi+16]               ; compare length with capacity
        jb .space                      ; room available

        push rdi                       ; save structure address
        push rsi                       ; save source element address
        push rdx                       ; save index
        push r8                        ; save length
        mov rsi, r8
        add rsi, 1                     ; need room for one more element
        sub rsp, 8
        call vector_reserve            ; grow the buffer
        add rsp, 8
        pop r8                         ; restore length
        pop rdx                        ; restore index
        pop rsi                        ; restore source element address
        pop rdi                        ; restore structure address
        test rax, rax
        js .failed                     ; reserve failed

.space:
        push rdi                       ; save structure address
        push rsi                       ; save source element address
        push rdx                       ; save index

        mov r11, [rdi+24]              ; element size
        mov r10, r11
        imul r10, rdx                  ; index * element size
        mov r9, [rdi]                  ; buffer address
        lea rsi, [r9+r10]              ; source of the block to shift
        lea rdi, [rsi+r11]             ; destination, one element further
        mov rdx, [rsp+16]              ; vector structure address
        mov rdx, [rdx+8]               ; length
        sub rdx, [rsp]                 ; length - index
        imul rdx, r11                  ; bytes to move
        call memory_move wrt ..plt       ; shift the elements right

        pop rdx                        ; restore index
        pop rsi                        ; restore source element address
        pop rdi                        ; restore structure address

        push rdi                       ; save structure address
        push rsi                       ; save source element address
        push rdx                       ; save index
        mov r11, [rdi+24]              ; element size
        mov r10, r11
        imul r10, rdx                  ; index * element size
        add r10, [rdi]                 ; destination address
        mov rdi, r10
        mov rdx, r11                   ; element size
        call memory_copy wrt ..plt       ; copy the new element into place
        pop rdx                        ; restore index
        pop rsi                        ; restore source element address
        pop rdi                        ; restore structure address

        add qword [rdi+8], 1           ; increase length
        xor eax, eax
        ret

.failed:
        mov rax, -1
        ret

        global vector_remove:function
vector_remove:                         ; user must set rdi (vector struct address), rsi (start index), rdx (count)
        test rdi, rdi
        jz .failed

        cmp rsi, [rdi+8]               ; compare start index with length
        ja .failed                     ; start index is out of bounds

        mov r8, rsi
        add r8, rdx                    ; end index
        jc .failed                     ; overflow check

        cmp r8, [rdi+8]                ; compare end index with length
        ja .failed                     ; out of bounds

        test rdx, rdx
        jz .ok                         ; nothing to remove

        push rdi                       ; save structure address
        push rsi                       ; save start index
        push rdx                       ; save count

        mov r11, [rdi+24]              ; element size
        mov r9, [rdi]                  ; buffer address
        mov r10, r11
        imul r10, rsi                  ; start index * element size
        lea rdi, [r9+r10]              ; destination address
        mov r10, r11
        imul r10, rdx                  ; count * element size
        lea rsi, [rdi+r10]             ; source address after the removed block
        mov r10, [rsp+16]              ; vector structure address
        mov r10, [r10+8]               ; length
        sub r10, [rsp+8]               ; length - start index
        sub r10, [rsp]                 ; length - start index - count
        imul r10, r11                  ; bytes to move
        mov rdx, r10
        call memory_move wrt ..plt       ; shift the elements left

        pop rdx                        ; restore count
        pop rsi                        ; restore start index
        pop rdi                        ; restore structure address
        sub qword [rdi+8], rdx         ; decrease length

.ok:
        xor eax, eax
        ret

.failed:
        mov rax, -1
        ret

        global vector_set:function
vector_set:                            ; user must set rdi (vector struct address), rsi (index), rdx (source element address)
        test rdi, rdi
        jz .failed

        test rdx, rdx
        jz .failed

        cmp rsi, [rdi+8]               ; compare index with length
        jae .failed                    ; index is out of bounds

        push rdi                       ; save structure address
        mov r11, [rdi+24]              ; element size
        mov r10, r11
        imul r10, rsi                  ; index * element size
        add r10, [rdi]                 ; destination address
        mov rdi, r10
        mov rsi, rdx                   ; source element address
        mov rdx, r11                   ; element size
        call memory_copy wrt ..plt       ; overwrite the element
        pop rdi                        ; restore structure address
        xor eax, eax
        ret

.failed:
        mov rax, -1
        ret

        global vector_length:function
vector_length:                         ; user must set rdi to vector struct address
        test rdi, rdi
        jz .failed

        mov rax, [rdi+8]               ; move length field into rax
        ret

.failed:
        mov rax, -1                    ; set rax to -1 if user did not set rdi to struct address
        ret

        global vector_capacity:function
vector_capacity:                       ; user must set rdi to vector struct address
        test rdi, rdi
        jz .failed

        mov rax, [rdi+16]              ; move capacity field into rax
        ret

.failed:
        mov rax, -1                    ; set rax to -1 if user did not set rdi to struct address
        ret

        global vector_clear:function
vector_clear:                          ; user must set rdi to vector struct address, resets length to 0 (buffer and capacity are kept)
        test rdi, rdi
        jz .failed

        mov qword [rdi+8], 0           ; set length field of vector to 0
        xor rax, rax
        ret

.failed:
        mov rax, -1                    ; set rax to -1 if user did not set rdi to struct address
        ret

        global vector_reserve:function
vector_reserve:                        ; user must set rdi (vector struct address) and rsi (minimum capacity in elements)
        test rdi, rdi
        jz .failed

        cmp rsi, [rdi+16]              ; compare requested capacity with current capacity
        jbe .ok                        ; capacity is already enough

        mov r8, [rdi+16]               ; current capacity
        add r8, r8                     ; double it
        jc .failed                     ; overflow check
        cmp r8, rsi
        cmovb r8, rsi                  ; use requested capacity if doubling is not enough

        mov r9, r8
        imul r9, [rdi+24]              ; new capacity in bytes
        jo .failed                     ; overflow check

        push rdi                       ; save structure address
        push r8                        ; save new capacity
        mov rsi, [rdi+16]              ; old capacity
        imul rsi, [rdi+24]             ; old capacity in bytes
        mov rdi, [rdi]                 ; old buffer address
        mov rdx, r9                    ; new capacity in bytes
        sub rsp, 8
        call memory_realloc wrt ..plt
        add rsp, 8
        pop r8                         ; restore new capacity
        pop rdi                        ; restore structure address
        test rax, rax
        js .failed                     ; realloc failed

        mov [rdi], rax                 ; update buffer address
        mov [rdi+16], r8               ; update capacity

.ok:
        xor eax, eax
        ret

.failed:
        mov rax, -1
        ret
