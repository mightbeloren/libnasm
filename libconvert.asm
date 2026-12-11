; Integer and boolean conversion using explicit-length byte buffers.

section .text
        global convert_parse_u64:function
convert_parse_u64:                     ; rdi = bytes, rsi = length, rdx = result pointer
        xor r8d, r8d                   ; no sign allowed
        mov r9, 1844674407370955161    ; UINT64_MAX / 10
        mov r10d, 5                    ; UINT64_MAX % 10
        jmp convert_parse_i64.digits

        global convert_parse_i64:function
convert_parse_i64:                     ; same arguments, accepts an optional leading + or -
        test rdi, rdi
        jz convert_failed
        test rsi, rsi
        jz convert_failed
        xor r8d, r8d
        mov r9, 922337203685477580     ; INT64_MAX / 10 (also the quotient for |INT64_MIN|)
        mov r10d, 7
        cmp byte [rdi], '-'
        jne .plus
        mov r8d, 1                     ; remember to negate the unsigned magnitude
        inc r10d                       ; |INT64_MIN| ends in 8
        jmp .skip_sign
.plus:
        cmp byte [rdi], '+'
        jne .digits
.skip_sign:
        inc rdi
        dec rsi
.digits:
        test rdi, rdi
        jz convert_failed
        test rsi, rsi
        jz convert_failed              ; a sign alone is not a number
        test rdx, rdx
        jz convert_failed
        xor eax, eax
.next:
        movzx ecx, byte [rdi]
        sub ecx, '0'
        cmp ecx, 9
        ja convert_failed
        cmp rax, r9                    ; check overflow before multiplying by 10
        ja convert_failed
        jb .accumulate
        cmp ecx, r10d
        ja convert_failed
.accumulate:
        lea rax, [rax+rax*4]
        lea rax, [rcx+rax*2]
        inc rdi
        dec rsi
        jnz .next
        test r8d, r8d
        jz .store
        neg rax
.store:
        mov [rdx], rax                 ; leave the result untouched on any failure
        xor eax, eax
        ret

        global convert_parse_hex_u64:function
convert_parse_hex_u64:                 ; rdi = bytes, rsi = length, rdx = unsigned result pointer
        test rdi, rdi
        jz convert_failed
        test rdx, rdx
        jz convert_failed
        test rsi, rsi
        jz convert_failed
        cmp rsi, 2
        jb .digits
        movzx ecx, word [rdi]
        or ecx, 0x2000                 ; accept either 'x' or 'X' in the optional prefix
        cmp ecx, 0x7830                ; ASCII '0x' in little-endian order
        jne .digits
        add rdi, 2
        sub rsi, 2
        jz convert_failed
.digits:
        xor eax, eax
        mov r8, 0x0fffffffffffffff     ; largest accumulator that can be shifted left by 4
.next:
        movzx ecx, byte [rdi]
        sub ecx, '0'
        cmp ecx, 9
        jbe .accumulate
        movzx ecx, byte [rdi]
        or ecx, 0x20                   ; accept either case for ASCII A-F
        sub ecx, 'a'
        cmp ecx, 5
        ja convert_failed
        add ecx, 10
.accumulate:
        cmp rax, r8
        ja convert_failed
        shl rax, 4
        or rax, rcx
        inc rdi
        dec rsi
        jnz .next
        mov [rdx], rax
        xor eax, eax
        ret

        global convert_format_hex_u64:function
convert_format_hex_u64:                ; rdi = value, rsi = output, rdx = capacity
        xor r11d, r11d
        mov r10d, 16
        jmp convert_format_i64.convert

        global convert_format_u64:function
convert_format_u64:                    ; rdi = value, rsi = output, rdx = capacity
        xor r11d, r11d
        mov r10d, 10
        jmp convert_format_i64.convert

        global convert_format_i64:function
convert_format_i64:                    ; same arguments, prefixes negative values with '-'
        xor r11d, r11d
        mov r10d, 10
        test rdi, rdi
        jns .convert
        inc r11d
        neg rdi                        ; INT64_MIN becomes its unsigned magnitude
.convert:
        test rsi, rsi
        jz convert_failed
        sub rsp, 24                    ; at most 20 bytes including any sign
        lea r9, [rsp+24]
        mov r8, r9
        mov rcx, rdx                   ; save capacity across div
        mov rax, rdi
.digit:
        xor edx, edx
        div r10
        cmp dl, 9
        jbe .ascii
        add dl, 'a' - '0' - 10         ; hexadecimal digits above 9 use lowercase ASCII
.ascii:
        add dl, '0'
        dec r8
        mov [r8], dl
        test rax, rax
        jnz .digit
        test r11d, r11d
        jz .copy
        dec r8
        mov byte [r8], '-'
.copy:
        mov rax, r9
        sub rax, r8                    ; byte count (no NUL terminator)
        cmp rax, rcx
        ja .too_small                  ; don't modify the caller's buffer on failure
        mov rdi, rsi
        mov rsi, r8
        mov rcx, rax
        cld
        rep movsb
        add rsp, 24
        ret
.too_small:
        add rsp, 24
convert_failed:
        mov rax, -1
        ret

        global convert_parse_bool:function
convert_parse_bool:                    ; rdi = bytes, rsi = length, rdx = one-byte result pointer
        test rdi, rdi
        jz convert_failed
        test rdx, rdx
        jz convert_failed
        cmp rsi, 1
        je .digit
        cmp rsi, 4
        je .true
        cmp rsi, 5
        jne convert_failed
        cmp dword [rdi], 'fals'
        jne convert_failed
        cmp byte [rdi+4], 'e'
        jne convert_failed
        xor eax, eax
        jmp .store
.true:
        cmp dword [rdi], 'true'
        jne convert_failed
        mov eax, 1
        jmp .store
.digit:
        movzx eax, byte [rdi]
        sub eax, '0'
        cmp eax, 1
        ja convert_failed
.store:
        mov [rdx], al
        xor eax, eax
        ret

        global convert_format_bool:function
convert_format_bool:                   ; rdi = 0 or 1, rsi = output, rdx = capacity
        test rsi, rsi
        jz convert_failed
        cmp rdi, 1
        ja convert_failed
        mov eax, 5
        lea r8, [rel convert_false]
        test rdi, rdi
        jz .copy
        mov eax, 4
        lea r8, [rel convert_true]
.copy:
        cmp rdx, rax
        jb convert_failed
        mov rdi, rsi
        mov rsi, r8
        mov rcx, rax
        cld
        rep movsb
        ret

section .rodata
convert_false:
        db 'false'
convert_true:
        db 'true'

section .note.GNU-stack noalloc noexec nowrite progbits
