; Number conversion and parsing routines.

itoa_core:
    PUSH LR
    PUSH R5
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12 

    MOV  R8  R1          ; Save destination
    MOV  R9  R2          ; Working value
    MOV  R11 R3          ; Base
    MOV  R12 R4          ; Sign flag
    ; Allocate temp buffer (size passed in R5)
    SUB  SP SP R5
    MOV  R10 SP          ; Temp buffer pointer
 
    PUSH R5              ; save R5 for frame leave
    PUSH R8              ; save result bufer
    
    ; Check for sign (if signed and negative)
    CMP  R12 1
    BNE  itoa_core_unsigned_HELP
    
    CMP  R9 0
    BGE  itoa_core_unsigned_HELP
    
    ; Negative number - add minus sign
    LI   R2 45     ;'-'
    STB  R2 [R8]
    ADD  R8 R8 1
    NOT  R9 R9
    ADD  R9 R9 1
    ;NEG  R9              ; Make positive
    
itoa_core_unsigned_HELP:
    ; Special case: zero
    CMP  R9 0
    BNE  itoa_core_convert_HELP
    
    LI   R2 48    ; '0'
    STB  R2 [R8]
    ADD  R8 R8 1
    LI   R2 0
    STB  R2 [R8]
    B    itoa_core_finish_HELP

itoa_core_convert_HELP:

    LI  R4 0                  ; R4 = digit counter

itoa_core_divloop_HELP:
    ; ------------------------------------------------------------
    ; Divide current value by base
    ;
    ; R9  = current value
    ; R11 = base
    ;
    ; We need to keep R9 unchanged for MOD, so use R5
    ; as the DIV source.
    ; ------------------------------------------------------------
    MOV R5 R9
    ; R6 = quotient
    DIV R6 R5 R11
    ; R7 = remainder
    MOD R7 R9 R11
    ; ------------------------------------------------------------
    ; Convert remainder to ASCII
    ;
    ; For base 2 and 10:
    ;     0..9 -> '0'..'9'
    ;
    ; For base 16:
    ;     0..9  -> '0'..'9'
    ;     10..15 -> 'A'..'F'
    ; ------------------------------------------------------------
    CMP R11 16
    BEQ itoa_core_hex_digit_HELP
    ; Base 2 or base 10
    ADD R7 R7 48             ; '0' + digit
    B itoa_core_store_HELP

itoa_core_hex_digit_HELP:
    CMP R7 9
    BGT itoa_core_hex_letter_HELP
    ; 0..9
    ADD R7 R7 48             ; '0' + digit
    B itoa_core_store_HELP

itoa_core_hex_letter_HELP:
    ; 10..15
    SUB R7 R7 10
    ADD R7 R7 65             ; 'A' + (digit - 10)

; ================================================================
; Store generated digit
; ================================================================

itoa_core_store_HELP:
    
    STB R7 [R10]    ;R10 is the temporary-buffer pointer.

    ADD R10 R10 1
    ADD R4 R4 1     ; One more digit generated

    ; ------------------------------------------------------------
    ; The quotient becomes the value for the next iteration.
    ;
    ; Example:
    ;
    ;   123 / 10 = 12
    ;    12 / 10 = 1
    ;     1 / 10 = 0
    ; ------------------------------------------------------------

    MOV R9 R6

    ; Continue until quotient becomes zero
    CMP R9 0
    BNE itoa_core_divloop_HELP

; ================================================================
; Digits are now stored backwards in temporary buffer.
; temp = "321"
;
; R10 points just AFTER the last digit.
;
; Move back to the final digit:
; ================================================================

    SUB R10 R10 1

; ================================================================
; Copy digits from temporary buffer backwards
; ================================================================

itoa_core_copy_HELP:
    CMP R4 0
    BEQ itoa_core_done_HELP
    ; Read last generated digit
    LDB R2 [R10]
    ; Write it to destination
    STB R2 [R8]
    ADD R8 R8 1
    ; Move backwards through temporary buffer
    SUB R10 R10 1
    ; One less digit
    SUB R4 R4 1
    B itoa_core_copy_HELP

itoa_core_done_HELP:
    LI   R2 0
    STB  R2 [R8]         ; Null terminate
    
itoa_core_finish_HELP:
    POP  R1              ; Return original pointer
    POP  R5
    ; Clean up temp buffer
    ADD  SP SP R5
    
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    POP LR
    RET

;---------------------------------------------------------
; itoa_dec - Decimal conversion wrapper
;
; R1 = destination buffer
; R2 = signed integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_dec:
    PUSH LR
    
    ; Max 11 digits + sign + null = 13 bytes
    LI   R3 10           ; Base 10
    LI   R4 1            ; Signed
    LI   R5 13           ; Temp buffer size
    CALL itoa_core
    
    POP  LR
    RET

;---------------------------------------------------------
; itoa_hex - Hexadecimal conversion wrapper
;
; R1 = destination buffer
; R2 = unsigned integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_hex:
    PUSH LR
    
    ; Max 8 digits + null = 9 bytes
    LI   R3 16           ; Base 16
    LI   R4 0            ; Unsigned (shows raw bits)
    LI   R5 9            ; Temp buffer size
    CALL itoa_core
    
    POP  LR
    RET


;---------------------------------------------------------
; itoa_oct - Octal conversion wrapper
;
; R1 = destination buffer
; R2 = unsigned integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_oct:
    PUSH LR
    
    ; Max 12 digits + null = 13 bytes
    LI   R3 8            ; Base 8
    LI   R4 0            ; Unsigned (shows raw bits)
    LI   R5 13           ; Temp buffer size
    CALL itoa_core
    
    POP  LR
    RET

;---------------------------------------------------------
; itoa_bin - Binary conversion wrapper
;
; R1 = destination buffer
; R2 = unsigned integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_bin:
    PUSH LR
    
    ; Max 32 bits + null = 33 bytes
    LI   R3 2            ; Base 2
    LI   R4 0            ; Unsigned (shows raw bits)
    LI   R5 33           ; Temp buffer size
    CALL itoa_core
    
    POP  LR
    RET

;---------------------------------------------------------
; itoa_signed_hex - Signed hexadecimal wrapper
;
; R1 = destination buffer
; R2 = signed integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_signed_hex:
    PUSH LR
    
    ; Max 8 digits + sign + null = 10 bytes
    LI   R3 16           ; Base 16
    LI   R4 1            ; Signed (shows sign)
    LI   R5 10           ; Temp buffer size
    CALL itoa_core
    
    POP  LR
    RET

;---------------------------------------------------------
; itoa_signed_bin - Signed binary wrapper
;
; R1 = destination buffer
; R2 = signed integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_signed_bin:
    PUSH LR
    
    ; Max 32 bits + sign + null = 34 bytes
    LI   R3 2            ; Base 2
    LI   R4 1            ; Signed (shows sign)
    LI   R5 34           ; Temp buffer size
    CALL itoa_core
    
    POP  LR
    RET

;------------------------------------------------------------------------------
; strcpy(dest, src)
;
; Copies string from src to dest including terminating null character
;
; Input:
;   R1 = destination pointer
;   R2 = source pointer
;
; Output:
;   R1 = destination pointer (original)
;------------------------------------------------------------------------------

atoi:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8 R1          ; R8 = string
    LI  R9 0           ; R9 = result
    LI  R10 0          ; R10 = negative flag

    ; Check '-'
    LDB R2 [R8]
    CMP R2 45          ; '-'
    BNE atoi_loop_HELP
    LI R10 1
    ADD R8 R8 1
atoi_loop_HELP:
    LDB R2 [R8]
    ; end of string
    CMP R2 0
    BEQ atoi_done_HELP
    ; only accept '0'..'9'
    CMP R2 48       ; '0'
    BLT atoi_done_HELP
    CMP R2 57       ; '9'
    BGT atoi_done_HELP

    ; digit = char - '0'
    SUB R2 R2 48

    ; result = result * 10 + digit
    LI  R3 10
    MUL R9 R9 R3
    ADD R9 R9 R2
    ADD R8 R8 1
    B atoi_loop_HELP
atoi_done_HELP:
    CMP R10 1
    BNE atoi_positive_HELP
    ; negate NEG =)
    NOT R9 R9
    ADD R9 R9 1
atoi_positive_HELP:
    MOV R1 R9
    POP R10
    POP R9
    POP R8
    POP LR
    RET
