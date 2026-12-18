; Formatted output functions and their private helper code.

printf:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    SUB SP SP 80              ; local frame: 44 + 34 + padding

    ; Save R2..R12 to local array
    STW R2 [SP + 0]
    STW R3 [SP + 4]
    STW R4 [SP + 8]
    STW R5 [SP + 12]
    STW R6 [SP + 16]
    STW R7 [SP + 20]
    STW R8 [SP + 24]
    STW R9 [SP + 28]
    STW R10 [SP + 32]
    STW R11 [SP + 36]
    STW R12 [SP + 40]

    MOV R8 R1                 ; format pointer
    LI  R9 0                  ; argument index

    MOV R10 SP                ; base of saved registers
    ADD R11 SP 44             ; conversion buffer

printf_loop_FMT:
    LDB R1 [R8]     ;read fmt string char
    CMP R1 0
    BEQ printf_done_FMT

    CMP R1 37   ;check for '%'
    BNE printf_normal_char_FMT

    ADD R8 R8 1 ; its a '%', move to next char for specifier
    LDB R2 [R8]
    CMP R2 0
    BEQ printf_done_FMT

    CMP R2 37   ; check for '%%'
    BEQ printf_percent_FMT
    CMP R2 115  ; check for '%s'
    BEQ printf_string_FMT
    CMP R2 100  ;check for '%d'
    BEQ printf_int_FMT
    CMP R2 105  ;check for '%i'
    BEQ printf_int_FMT
    CMP R2 120  ;check for '%x'
    BEQ printf_hex_FMT
    CMP R2 99   ;check for '%c'
    BEQ printf_char_FMT
    CMP R2 98   ;check for '%b'
    BEQ printf_bin_FMT
    CMP R2 111  ;check for '%o'
    BEQ printf_oct_FMT

    ; unknown specifier
    LI  R1 37   ;unknown specifier, print '%'
    CALL putchar
    MOV R1 R2   ; print the unknown specifier char
    CALL putchar
    B   printf_continue_FMT

printf_normal_char_FMT:
    CALL putchar
    B   printf_continue_FMT

printf_percent_FMT:
    LI  R1 37   ;print '%'
    CALL putchar
    B   printf_continue_FMT

;------------------------------------------------------------------------------
; Argument fetch helpers (same as before)
;------------------------------------------------------------------------------
_fetch_arg_r1_FMT:
    PUSH LR 
    PUSH R3
    CALL _get_arg_address_FMT
    LDW R1 [R3]
    POP R3
    POP LR
    RET

_fetch_arg_r2_FMT:
    PUSH LR
    PUSH R3
    CALL _get_arg_address_FMT
    LDW R2 [R3]
    POP R3
    POP LR
    RET

_get_arg_address_FMT:   ; fetch the address of the next argument based on R9 (arg index)
    CMP R9 11       ; if arg index >= 11, it's on the stack
    BLT _arg_in_regs_FMT
    SUB R3 R9 11    ; R3 = number of extra args on stack
    LI  R4 4
    MUL R3 R3 R4
    ADD R3 SP R3    ; R3 = address of first extra arg on stack (not sure if this is correct)
    ADD R3 R3 104   ; offset to caller's first extra arg 104 
                    ;is the size of the local frame (80) + saved registers (44)
    RET

_arg_in_regs_FMT:       ; fetch argument from R2..R12 based on R9
    LI  R4 4        
    MUL R3 R9 R4    ; R9 = arg index, (R3 = offset in bytes)
    ADD R3 R10 R3   ; R3 = address of saved register in local array, R10 = base of saved registers
    RET

;------------------------------------------------------------------------------
; Specifier handlers
;------------------------------------------------------------------------------
printf_string_FMT:
    CALL _fetch_arg_r1_FMT  ;get string pointer from R1
    ADD R9 R9 1
    CALL _print_string_FMT  ;print the string
    B   printf_continue_FMT

printf_int_FMT:
    CALL _fetch_arg_r2_FMT  ;get integer ptr from R2
    
   ; MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
   ; CALL atoi
   ; MOV R2 R1 
    
    ADD R9 R9 1
    MOV R1 R11          ; r11 is the conversion buffer (on stack)
    CALL _print_number_FMT  ;print the integer
    B   printf_continue_FMT

printf_hex_FMT:
    CALL _fetch_arg_r2_FMT

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

    ADD R9 R9 1
    MOV R1 R11          ; r11 is the conversion buffer (on stack) and so on for other conversions helpers..
    CALL _print_hex_FMT
    B   printf_continue_FMT

printf_char_FMT:
    ;CALL _fetch_arg_r1_FMT
    CALL _fetch_arg_r2_FMT
   ; LDb R1 [R1]         ;get char by its ptr
    ADD R9 R9 1
    MOV R1 R2           ;get char 
    CALL putchar
    B   printf_continue_FMT

printf_bin_FMT:
    CALL _fetch_arg_r2_FMT
    
  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

    ADD R9 R9 1
    MOV R1 R11
    CALL _print_bin_FMT
    B   printf_continue_FMT

printf_oct_FMT:
    CALL _fetch_arg_r2_FMT

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

    ADD R9 R9 1
    MOV R1 R11
    CALL _print_oct_FMT
    B   printf_continue_FMT

printf_continue_FMT:    ;to continue processing format string
    ADD R8 R8 1
    B   printf_loop_FMT

printf_done_FMT:
    ADD SP SP 80
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_string_FMT - Write a null‑terminated string to stdout (no newline)
;
; Uses the libc `write` wrapper (fd, buffer, len) instead of direct SVC.
;
; IN:  R1 = pointer to string
; OUT: none
;------------------------------------------------------------------------------

_print_string_FMT:
    PUSH LR
    PUSH R8
    PUSH R9
    MOV R8 R1
    CALL strlen               ; R1 = length
    MOV R9 R1
    LI  R1 STDOUT_FD
    MOV R2 R8
    MOV R3 R9
    CALL write                ; libc wrapper, not direct SVC
    POP R9
    POP R8
    POP LR
    RET


;------------------------------------------------------------------------------
; _print_number_FMT - Format and print a signed integer (uses itoa_dec)
;
; IN:  R1 = destination buffer (must be ≥13 bytes)
;      R2 = signed integer
; OUT: none
;------------------------------------------------------------------------------

_print_number_FMT:
    PUSH LR
    CALL itoa_dec             ; uses R1 (buffer) and R2 (value)
    MOV R1 R1                 ; R1 still points to buffer start
    CALL _print_string_FMT
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_hex_FMT - Format and print an unsigned integer in hex (uses itoa_hex)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------

_print_hex_FMT:
    PUSH LR
    CALL itoa_hex
    MOV R1 R1
    CALL _print_string_FMT
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_hex_FMT - Format and print an unsigned integer in hex (uses itoa_hex)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------

_print_bin_FMT:
    PUSH LR
    CALL itoa_bin
    MOV R1 R1
    CALL _print_string_FMT
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_oct_FMT - Format and print an unsigned integer in octal (uses itoa_oct)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------

_print_oct_FMT:
    PUSH LR
    CALL itoa_oct
    MOV R1 R1
    CALL _print_string_FMT
    POP LR
    RET

;==============================================================================
; Data Section
;==============================================================================

space_str_FMT:
    .ASCIIZ " "

newline_str_FMT:
    .ASCIIZ "\n"
