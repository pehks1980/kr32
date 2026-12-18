; String routines.

strlen:
    PUSH LR
    PUSH R8
    PUSH R9
    MOV R8 R1
    LI R9 0
strlen_loop_STR:
    LDB R2 [R8 + R9]     ; Read character at current offset
    CMP R2 0
    BEQ strlen_done_STR
    ADD R9 R9 1          ; Increment counter
    B strlen_loop_STR
strlen_done_STR:
    MOV R1 R9
    POP R9
    POP R8
    POP LR
    RET

;==============================================================================
; strcmp - Compare two strings
; IN:  R1 = string1, R2 = string2
; OUT: R1 = 0 if equal, negative if string1 < string2, positive if greater
;==============================================================================

strcmp:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    MOV R8 R1
    MOV R9 R2
strcmp_loop_STR:
    LDB R10 [R8]         ; Load char from string1
    LDB R1 [R9]          ; Load char from string2
    CMP R10 R1
    BNE strcmp_ne_STR        ; Mismatch found
    CMP R10 0
    BEQ strcmp_done_STR      ; Both strings ended at the same time: return zero
    ADD R8 R8 1          ; Advance both pointers
    ADD R9 R9 1
    B strcmp_loop_STR
strcmp_ne_STR:
    SUB R1 R10 R1        ; Unsigned bytes: sign gives lexical ordering
strcmp_done_STR:
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;==============================================================================
; memcpy - Copy memory block
; IN:  R1 = dest, R2 = src, R3 = count
; OUT: R1 = dest (end position)
;==============================================================================

strcpy:
    PUSH LR
    MOV R3 R1              ; Save original destination pointer
    MOV R4 R2              ; Save source pointer
    
strcpy_loop_STR:
    LDB R2 [R4]            ; Load byte from source
    STB R2 [R1]            ; Store byte to destination
    
    CMP R2 0               ; Check if it's null terminator
    BEQ strcpy_done_STR        ; If zero, we're done
    
    ADD R1 R1 1            ; Advance destination pointer
    ADD R4 R4 1            ; Advance source pointer
    B strcpy_loop_STR
    
strcpy_done_STR:
    MOV R1 R3              ; Return original destination pointer
    POP LR
    RET


;==============================================================================
; DIRECTORY OPERATIONS - Matching your kernel's tarfs_readdir
;==============================================================================

;------------------------------------------------------------------------------
; Directory structure (opaque to user)
;------------------------------------------------------------------------------
.EQU DIR_FD,       0       ; File descriptor (4 bytes)
.EQU DIR_OFFSET,   4       ; Current position in directory stream (4 bytes)  
.EQU DIR_SIZEOF,   8

;------------------------------------------------------------------------------
; opendir - Open a directory for reading
;
; IN:  R1 = path (null-terminated string)
; OUT: R1 = DIR* (handle) or 0 on error
;
; Opens a directory file and returns a handle for readdir
;------------------------------------------------------------------------------
