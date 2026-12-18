; Standard output routines.
.EQU STDOUT_FD, 1
ch_buf_STDIO:
    .ASCIIZ "\0"

puts:
    PUSH LR
    PUSH R8
    PUSH R9
    MOV R8 R1            ; Save string pointer
    BL strlen            ; Get string length
    MOV R9 R1            ; Save length
    LI R1 STDOUT_FD
    MOV R2 R8            ; Buffer = string
    MOV R3 R9            ; Count = length
    CALL write
    ;LI  R1 10             ; Newline character
    ;BL  putchar           ; Write newline
    POP R9
    POP R8
    POP LR
    RET

;==============================================================================
; putchar - Write single character to stdout
; IN:  R1 = character
; OUT: R1 = bytes written (1) or error code
;==============================================================================

putchar:
    PUSH LR
    PUSH R8
    LI R8 ch_buf_STDIO
    STB R1 [R8]          ; Store char in static buffer
    LI R1 STDOUT_FD
    MOV R2 R8
    LI R3 1
    CALL write
    POP R8
    POP LR
    RET

;==============================================================================
; strlen - Calculate string length
; IN:  R1 = string pointer
; OUT: R1 = length (excluding null terminator)
;==============================================================================
