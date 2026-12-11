; depends on libmemory.asm to allocate or reallocate free or move or copy the string bytes in memory

        extern memory_alloc
        extern memory_realloc
        extern memory_free
        extern memory_copy
        extern memory_move

section .text
        global string_length:function
string_length:                         ; user must set struct address in rdi
        test rdi, rdi
        jz .done

        mov rax, [rdi+8]
        ret
.done:
        mov rax, -1                    ; set rax to -1 if user did not set rdi to struct address
        ret                            ; return
        global string_init:function
string_init:                           ; initialize the string structure with capacity 4096 and length 0 and pointer with allocated memory
        mov rdi, 24
        sub rsp, 8
        call memory_alloc wrt ..plt
        add rsp, 8
        cmp rax, 0                     ; compare whether the function returned a negative error
        jl .failed_struct_alloc        ; struct allocation failed

        push rax                       ; save structure address
        mov rdi, 4096                  ; move 4096 bytes into rdi to allocate for actual string data
        call memory_alloc wrt ..plt    ; call memory_alloc to initialize 4096 bytes of memory
        cmp rax, 0                     ; compare whether the function returned a negative error
        jl .failed_string_alloc        ; string data allocation failed

        pop rdi                        ; restore structure address
        mov [rdi+0], rax               ; store the returned address in the first field of string
        mov qword [rdi+8], 0           ; set second field of string to 0 (length)
        mov qword [rdi+16], 4096       ; set third field of string to 4096 (capacity)
        mov rax, rdi
        ret
.failed_struct_alloc:
        ret
.failed_string_alloc:
        pop rdi                        ; restore structure address
        push rax                       ; save allocation error
        mov rsi, 24
        call memory_free wrt ..plt
        pop rax                        ; restore allocation error
        ret
        global string_destroy:function
string_destroy:                        ; free the string
        mov rax, 0                     ; set rax to 0
        test rdi, rdi                  ; check whether rdi (struct address) is 0
        jz .done                       ; return if user did not set rdi to struct address

        push rdi                       ; save structure address
        mov qword rsi, [rdi+16]        ; set rsi to third field value of struct (capacity)
        mov qword rdi, [rdi]           ; set rdi to first field value of struct which is data pointer address
        call memory_free wrt ..plt     ; call memory_free
        pop rdi                        ; restore struct address
        test rax, rax                  ; test if call succeeded in rax
        jnz .done                      ; jump to done if rax is non zero which means free returned failure

        mov rsi, 24                    ; move 24 into rsi
        sub rsp, 8
        call memory_free wrt ..plt     ; call memory_free to free the allocated memory for struct
        add rsp, 8
.done:
        ret
        global string_compare:function
string_compare:                        ; compare between two strings, rdi and rsi should be set to the string structures addresses
        test rdi, rdi                  ; check whether rdi is not 0
        jz .failed                     ; jump to failed

        test rsi, rsi                  ; check whether rsi is not 0
        jz .failed                     ; jump to failed

        mov rcx, [rdi+8]               ; mov first string length field to rcx
        cmp rcx, [rsi+8]               ; compare the lengths of both strings
        jne .failed                    ; if both strings length is difference then they are not same

        mov rdi, [rdi]                 ; move the rdi buffer to rdi
        mov rsi, [rsi]                 ; move the rsi buffer to rsi

        cld                            ; set direction to forward
        repe cmpsb                     ; repeat until equal compare single byte (sets ZERO_FLAG to 1 if all bytes are equal)
        jnz .failed                    ; jump to failed if the zero flag is not set

        mov rax, 0
        ret
.failed:
        mov rax, 1                     ; strings are not equal
        ret
        global string_concat:function
string_concat:                         ; user must set rdi (destination string struct address) and rsi (source string struct address)
        test rdi, rdi                  ; check that rdi(destination string address) is not 0
        jz .failed

        test rsi, rsi                  ; check that rsi(source string address) is not 0
        jz .failed

        cmp rdi, rsi                   ; check whether destination and source are not the same addresses
        je .failed

        mov rdx, [rsi+8]
        mov rsi, [rsi]

        jmp string_append

.failed:
        mov rax, -1
        ret
        global string_find:function
string_find:                           ; user must set rdi to source string struct address, rsi to substring buffer and rdx to substring length
        test rdi, rdi
        jz .failed                     ; jump to failed to return -1 cause rdi must not be 0

        test rsi, rsi
        jz .failed                     ; jump to failed to return -1 cause rsi must not be 0

        test rdx, rdx                  ; jump to empty cause cant compare if substring is empty so return 0
        jz .empty

        cmp rdx, [rdi+8]               ; compare if substring length is greater than source string
        ja .failed                     ; if substring length is greater than source string jump to failed

        mov r8, [rdi+8]                ; mov source string length into r8 register
        sub r8, rdx                    ; subtract substring length from source string length to get last possible starting index

        mov r9, [rdi]                  ; save source string actual buffer
        mov r10, rsi                   ; save substring buffer
        mov rax, 0                     ; set current index to 0

        cld                            ; set direction
.loop:                                 ; loop until
        lea rdi, [r9+rax]              ; mov source string + the rax (counter) into rdi
        mov rsi, r10                   ; mov substring buffer into rsi from r10
        mov rcx, rdx                   ; move substring length into rcx to perform cmpsb later

        repe cmpsb
        je .found

        inc rax                        ; increment current index
        cmp rax, r8                    ; compare current index is less than or equal to last possible start index
        jbe .loop                      ; if below or equal continue to loop
.failed:
        mov rax, -1                    ; move -1 to rax
        ret
.empty:
        mov rax, 0                     ; mov 0 to rax
        ret
.found:
        ret

        global string_insert:function
string_insert:                         ; user must set rdi (source string struct address), rsi (substring buffer), rdx (substring length), rcx (insertion index)
        test rdi, rdi                  ; validate rdi(source string)
        jz .failed

        test rsi, rsi                  ; validate rsi (substring)
        jz .failed

        mov r8, [rdi+8]                ; move length into r8
        cmp rcx, r8                    ; compare that rcx (insertion index) is not out of bounds with the length
        ja .failed

        test rdx, rdx                  ; check rdx(substring length) is not zero if zero return to .empty
        jz .empty

        add r8, rdx                    ; add substring length to r8(length of source string)
        jc .failed                     ; overflow check
        cmp r8, [rdi+16]               ; compare final length after insertion with capacity
        ja .insufficient
        jmp .insert

.insert:
        push rdi                       ; save source string address
        push rsi                       ; save substring
        push rdx                       ; save substring length
        push rcx                       ; save index

        mov r8, [rdi+8]                ; Source length
        sub r8, rcx                    ; Bytes to move

        mov rdi, [rdi]                 ; Buffer address
        lea rsi, [rdi+rcx]             ; Source address
        lea rdi, [rsi+rdx]             ; Destination address
        mov rdx, r8                    ; Bytes to move

        sub rsp, 8
        call memory_move wrt ..plt     ; call memory move to move the bytes
        add rsp, 8

        pop rcx                        ; restore index
        pop rdx                        ; restore substring length
        pop rsi                        ; restore substring
        pop rdi                        ; restore source string address

        push rdi                       ; save source string address
        push rdx                       ; save substring length

        mov rdi, [rdi]                 ; load string buffer address into rdi
        lea rdi, [rdi+rcx]             ; add insertion index to the buffer address

        sub rsp, 8
        call memory_copy wrt ..plt
        add rsp, 8

        pop rdx                        ; restore substring length
        pop rdi                        ; restore source string address

        add [rdi+8], rdx

        xor rax, rax
        ret

.insufficient:
        push rdi
        push rsi
        push rdx
        push rcx
        sub rsp, 8
        mov rsi, r8                    ; reserve room for the final length
        call string_reserve
        add rsp, 8
        pop rcx
        pop rdx
        pop rsi
        pop rdi

        test rax, rax
        jnz .failed
        jmp .insert

.failed:
        mov rax, -1
        ret

.empty:
        mov rax, 0
        ret

        global string_remove:function
string_remove:                         ; user must set rdi to source string struct address and rsi to start index and rdx to number of bytes to remove from start index
        test rdi, rdi                  ; check rdi is not 0
        jz .failed                     ; jump to .failed if 0

        cmp rsi, [rdi+8]               ; compare rsi(start index) with length of the source string
        ja .failed

        mov r8, rsi                    ; move rsi (start index) into r8
        add r8, rdx                    ; add rdx (count) to r8 (start index)
        jc .failed                     ; check overflow

        cmp r8, [rdi+8]                ; compare that r8 is below length and not out of bounds
        ja .failed

        push rdx
        push rdi                       ; save source string struct address

        mov rdi, [rdi]                 ; move string buffer into rdi
        lea rdi, [rdi+rsi]             ; calculate the starting address
        lea rsi, [rdi+rdx]             ; calculate end address

        pop r9
        mov rdx, [r9+8]
        sub rdx, r8
        push r9

        sub rsp, 8
        call memory_move wrt ..plt
        add rsp, 8

        pop rdi
        pop rdx

        sub qword [rdi+8], rdx
        mov rax, 0
        ret

.failed:
        mov rax, -1
        ret
        global string_trim:function
string_trim:                           ; trim whitespaces in string
        test rdi, rdi                  ; check that rdi is not 0
        jz .failed

        cmp qword [rdi+8], 0           ; check that length of the string is not 0
        je .empty

        mov r8, 0                      ; move 0 into r8 for forward counting
        mov qword r9, [rdi+8]          ; move string length into r9
        mov r10, [rdi]                 ; move rdi string buffer into r10
.forward_trim_loop:
        cmp r8, r9                     ; compare count with length if both same it means all the bytes are whitespaces
        jae .allwhitespaces

        mov al, [r10+r8]               ; move buffer byte at index[counter] into 8bit register

        cmp al, 32                     ; check that the byte is not 32 (space)
        je .forward_whitespace         ; if it is space jump to forward_whitespace to increment the counter and jump back to forward loop

        cmp al, 9                      ; check that the byte is not below 9, 9-13 are whitespace characters
        jb .nonwhitespace

        cmp al, 13                     ; check that the byte is not above 13, 9-13 are whitespace characters
        ja .nonwhitespace
.forward_whitespace:
        inc r8                         ; increment forward counter
        jmp .forward_trim_loop         ; jump back to forward loop

.allwhitespaces:
        mov qword [rdi+8], 0           ; set length field of string to 0 since all are whitespaces
        jmp .empty                     ; jump to empty label

.nonwhitespace:
.backward_trim_loop:
        cmp r9, r8                     ; compare that end index is not greater than counter
        jbe .trim                      ; if end index is less than or equal to counter it means we have to do the trimming
        mov al, [r10+r9-1]             ; move byte from backward end index to 8bit register

        cmp al, 32                     ; same comparison with space
        je .backward_whitespace

        cmp al, 9                      ; same comparison with 9-13
        jb .trim                       ; jump to trim

        cmp al, 13                     ; same comparison with 9-13
        ja .trim                       ; jump to trim

.backward_whitespace:
        dec r9                         ; decrement the end index
        jmp .backward_trim_loop        ; jump to backward loop
.trim:
        push rdi                       ; save string address
        mov rdi, [rdi]                 ; move string buffer address into rdi
        lea rsi, [rdi+r8]              ; calculate source address
        sub r9, r8                     ; calculate length to move
        mov rdx, r9                    ; store length into rdx

        push rdx                       ; save length

        sub rsp, 8
        call memory_move wrt ..plt
        add rsp, 8

        pop rdx                        ; restore length
        pop rdi                        ; restore string address
        mov qword [rdi+8], rdx         ; update string length to new length
        xor rax, rax                   ; set rax to 0
        ret
.empty:
        mov rax, 0                     ; mov 0 into rax
        ret
.failed:
        mov rax, -1                    ; move -1 into rax
        ret
        global string_prepend:function
string_prepend:                        ; prepends substring to the string, user must set rdi (source string struct address), rsi (substring buffer), rdx (substring length)
        mov rcx, 0
        jmp string_insert

        global string_append:function
string_append:                         ; appends substring to the string, user must set rdi (source string struct address), rsi (substring buffer), rdx (substring length)
        test rdi, rdi
        jz .failed

        mov rcx, [rdi+8]
        jmp string_insert
.failed:
        mov rax, -1
        ret

        global string_clear:function
string_clear:                          ; user must set rdi to string struct address, resets length to 0 (buffer and capacity are kept)
        test rdi, rdi
        jz .failed

        mov qword [rdi+8], 0           ; set length field of string to 0
        xor rax, rax
        ret
.failed:
        mov rax, -1                    ; set rax to -1 if user did not set rdi to struct address
        ret

        global string_clone:function
string_clone:                          ; user must set rdi to source string struct address, returns a new string in rax
        test rdi, rdi
        jz .failed

        mov rsi, [rdi+8]               ; source string length
        mov rdi, [rdi]                 ; source string buffer
        jmp string_from_bytes
.failed:
        mov rax, -1
        ret

        global string_to_upper:function
string_to_upper:                       ; user must set rdi to string struct address, turns the string to uppercase in place
        test rdi, rdi
        jz .failed

        mov r9, [rdi+8]                ; store length in r9
        mov r10, [rdi]                 ; store string buffer in r10
        cmp r9, 0                      ; check length is greater than 0 if 0 jump to .empty
        je .empty
        mov r8, 0                      ; set loop counter to 0
.loop:
        mov al, [r10+r8]               ; load current byte
        cmp al, 'a'
        jb .next                       ; below 'a', not a lowercase letter

        cmp al, 'z'
        ja .next                       ; above 'z', not a lowercase letter

        and al, 0xDF                   ; clear bit 5 to convert a-z to A-Z
        mov [r10+r8], al
.next:
        inc r8
        cmp r8, r9
        jb .loop

.empty:
        mov rax, 0
        ret
.failed:
        mov rax, -1
        ret

        global string_to_lower:function
string_to_lower:                       ; user must set rdi to string struct address, turns the string to lowercase in place
        test rdi, rdi
        jz .failed

        mov r9, [rdi+8]                ; store length in r9
        mov r10, [rdi]                 ; store string buffer in r10
        cmp r9, 0                      ; check length is greater than 0 if 0 jump to .empty
        je .empty
        mov r8, 0                      ; set loop counter to 0
.loop:
        mov al, [r10+r8]               ; load current byte
        cmp al, 'A'
        jb .next                       ; below 'A', not an uppercase letter

        cmp al, 'Z'
        ja .next                       ; above 'Z', not an uppercase letter

        or al, 0x20                    ; set bit 5 to convert A-Z to a-z
        mov [r10+r8], al
.next:
        inc r8
        cmp r8, r9
        jb .loop

.empty:
        mov rax, 0
        ret
.failed:
        mov rax, -1
        ret

        global string_at:function
string_at:                             ; user must set rdi to string struct address and rsi to the index, returns the byte in rax
        test rdi, rdi
        jz .failed

        cmp rsi, [rdi+8]               ; compare index with length
        jae .failed                    ; index is out of bounds

        mov rdi, [rdi]                 ; move string buffer into rdi
        movzx rax, byte [rdi+rsi]      ; load byte at index and zero extend it
        ret

.failed:
        mov rax, -1                    ; invalid struct or index out of bounds
        ret

        global string_capacity:function
string_capacity:                       ; user must set rdi to string struct address, returns the capacity in rax
        test rdi, rdi
        jz .failed

        mov rax, [rdi+16]              ; move capacity field into rax
        ret

.failed:
        mov rax, -1                    ; set rax to -1 if user did not set rdi to struct address
        ret

        global string_from_bytes:function
string_from_bytes:                     ; rdi = buffer, rsi = byte count, returns a new string or -1
        test rsi, rsi
        js .failed                     ; capacity must fit in a signed return value
        jz .allocate                   ; an empty input does not need a source buffer
        test rdi, rdi
        jz .failed
.allocate:
        push rdi                       ; save source buffer and length across allocation
        push rsi
        sub rsp, 8
        call string_init
        add rsp, 8
        pop rdx
        pop rsi
        test rax, rax
        js .failed

        test rdx, rdx
        jz .done
        mov rdi, rax
        push rax                       ; keep the new string for return or cleanup
        call string_append
        pop rdi
        test rax, rax
        jnz .cleanup
        mov rax, rdi
.done:
        ret
.cleanup:
        sub rsp, 8
        call string_destroy            ; free the partially built string
        add rsp, 8
.failed:
        mov rax, -1
        ret

        global string_data:function
string_data:                           ; rdi = string struct, returns a borrowed buffer or NULL
        xor eax, eax
        test rdi, rdi
        jz .done
        mov rax, [rdi]                 ; buffer is not guaranteed to be NUL-terminated
.done:
        ret

        global string_reserve:function
string_reserve:                        ; rdi = string struct, rsi = minimum capacity, returns 0 or -1
        test rdi, rdi
        jz .failed
        test rsi, rsi
        js .failed                     ; capacity must fit in a signed return value
        mov r8, [rdi+16]
        cmp rsi, r8
        jbe .done                      ; keep the buffer when capacity is already sufficient

        mov rdx, r8
        add rdx, rdx                   ; grow geometrically unless doubling exceeds the signed limit
        jo .use_minimum
        cmp rdx, rsi
        jae .grow
.use_minimum:
        mov rdx, rsi
.grow:
        push rdi
        push rdx
        sub rsp, 8
        mov rsi, r8                    ; old capacity
        mov rdi, [rdi]                 ; old buffer
        call memory_realloc wrt ..plt
        add rsp, 8
        pop rdx
        pop rdi
        test rax, rax
        js .failed                     ; leave the struct unchanged if allocation fails
        mov [rdi], rax
        mov [rdi+16], rdx
.done:
        xor eax, eax
        ret
.failed:
        mov rax, -1
        ret

        global string_starts_with:function
string_starts_with:                    ; rdi = string struct, rsi = prefix buffer, rdx = byte count
        xor r8d, r8d                   ; a prefix starts at offset zero
        jmp string_ends_with.check

        global string_ends_with:function
string_ends_with:                      ; rdi = string struct, rsi = suffix buffer, rdx = byte count
        mov r8d, 1                     ; a suffix starts at length minus byte count
.check:
        test rdi, rdi
        jz .failed
        test rsi, rsi
        jz .failed
        mov rax, [rdi+8]
        sub rax, rdx
        jb .mismatch                   ; pattern is longer than the string
        test rdx, rdx
        jz .match                      ; an empty pattern matches either boundary

        test r8d, r8d
        cmovz rax, r8                  ; use offset zero for a prefix
        mov rdi, [rdi]
        add rdi, rax
        mov rcx, rdx
        cld
        repe cmpsb
        jne .mismatch
.match:
        mov eax, 1
        ret
.mismatch:
        xor eax, eax
        ret
.failed:
        mov rax, -1
        ret

        global string_substr:function
string_substr:                         ; rdi = string struct, rsi = offset, rdx = count, returns a new string or -1
        test rdi, rdi
        jz .failed
        mov rax, [rdi+8]
        sub rax, rsi
        jb .failed                     ; offset is past the end
        cmp rdx, rax
        ja .failed                     ; count exceeds the bytes remaining at offset
        add rsi, [rdi]
        mov rdi, rsi
        mov rsi, rdx
        jmp string_from_bytes
.failed:
        mov rax, -1
        ret

        global string_rfind:function
string_rfind:                          ; rdi = string struct, rsi = needle buffer, rdx = byte count
        test rdi, rdi
        jz .failed
        test rsi, rsi
        jz .failed
        mov rax, [rdi+8]
        sub rax, rdx                   ; start at the last possible match, or length for an empty needle
        jb .failed
        test rdx, rdx
        jz .found

        mov r8, [rdi]
        mov r9, rsi
        cld                            ; scan candidate offsets backwards, comparing each one forwards
.loop:
        lea rdi, [r8+rax]
        mov rsi, r9
        mov rcx, rdx
        repe cmpsb
        je .found
        sub rax, 1
        jnc .loop
.failed:
        mov rax, -1
.found:
        ret

        global string_compare_lex:function
string_compare_lex:                    ; rdi and rsi = string structs, returns -1, 0, 1, or -2 for NULL
        test rdi, rdi
        jz .failed
        test rsi, rsi
        jz .failed
        mov r8, [rdi+8]
        mov r9, [rsi+8]
        mov rcx, r8
        cmp r8, r9
        cmova rcx, r9                  ; compare only the common-length prefix
        test rcx, rcx
        jz .lengths
        mov rax, [rdi]                 ; cmpsb subtracts [rdi] from [rsi]
        mov rdi, [rsi]
        mov rsi, rax
        cld
        repe cmpsb
        jne .order                     ; flags order the first differing bytes as unsigned values
.lengths:
        cmp r8, r9                     ; equal prefix: the shorter string sorts first
.order:
        jb .less
        seta al
        movzx eax, al
        ret
.less:
        mov rax, -1
        ret
.failed:
        mov rax, -2
        ret
