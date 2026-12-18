; Directory routines.
.EQU O_RDONLY, 0x00
.EQU DIR_FD, 0
.EQU DIR_OFFSET, 4
.EQU DIR_SIZEOF, 8
.EQU DIRENT_SIZEOF, 76
.EQU DIRENT_NAME, 12
.EQU DIRENT_TYPE, 8
.EQU DT_DIR, 2
slash_char_FS:
    .WORD 47
newline_char_FS:
    .WORD 10

opendir:
    PUSH LR
    PUSH R8
    PUSH R9
    
    MOV R8 R1            ; Save path
    ; Open directory with read-only flags (same as your ls.asm)
    MOV R1 R8
    LI  R2 O_RDONLY
    CALL open
    MOV R9 R1           ;fd
    CMP R1 0
    BLT opendir_error_FS
    
    ; Allocate DIR structure (small, just fd and offset)
    PUSH R9                 ;save R9 jic
    LI R1 DIR_SIZEOF
    CALL malloc
    POP  R9

    CMP R1 0
    BEQ opendir_error_FS_close_FS
    
    MOV R8 R1            ; Save DIR*
    
    ; Initialize DIR structure
    ; R2 still has fd from open
    STW R9 [R8 + DIR_FD]
    LI  R2 0
    STW R2 [R8 + DIR_OFFSET]
    
    MOV R1 R8            ; Return DIR*
    B opendir_done_FS
    
opendir_error_FS_close_FS:
    MOV R1 R9            ; fd is in R9
    CALL close
    LI R1 0
    B opendir_done_FS
    
opendir_error_FS:
    LI R1 0
    
opendir_done_FS:
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; readdir - Read next directory entry
;
; IN:  R1 = DIR* (from opendir)
;      R2 = pointer to struct dirent to fill
; OUT: R1 = 1 if entry read, 0 if no more entries, -1 on error
;
; Reads the next directory entry using the kernel's readdir via SYS_READ
;------------------------------------------------------------------------------
readdir:
    PUSH LR
    PUSH R8
    PUSH R9
    
    MOV R8 R1            ; DIR*
    MOV R9 R2            ; User's dirent buffer
    
    ; Check if DIR pointer is valid
    CMP R8 0
    BEQ readdir_error_FS
    
    ; Read one dirent from directory fd using current offset
    LDW R1 [R8 + DIR_FD] ; fd
    
    ; Use the directory's offset - we need to implement lseek or use
    ; the fact that each read gets one dirent at a time from tarfs
    MOV R2 R9            ; user buffer
    LI  R3 DIRENT_SIZEOF ; size of one dirent
    CALL read
    CMP R1 0
    BEQ readdir_end_FS      ; EOF
    CMP R1 DIRENT_SIZEOF
    BNE readdir_error_FS    ; Short read or error
    
    ; Entry read successfully
    ; Update the offset in DIR structure
    LDW R2 [R8 + DIR_OFFSET]
    ADD R2 R2 1
    STW R2 [R8 + DIR_OFFSET]
    
    LI R1 1              ; Return success
    B readdir_done_FS
    
readdir_error_FS:
    LI R1 -1
    B readdir_done_FS
    
readdir_end_FS:
    LI R1 0
    
readdir_done_FS:
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; closedir - Close directory stream
;
; IN:  R1 = DIR*
; OUT: R1 = 0 on success, -1 on error
;------------------------------------------------------------------------------
closedir:
    PUSH LR
    PUSH R8
    
    MOV R8 R1
    CMP R8 0
    BEQ closedir_error_FS
    
    ; Close the directory fd
    LDW R1 [R8 + DIR_FD]
    CALL close
    
    ; Free the DIR structure
    MOV R1 R8
    CALL free
    
    LI R1 0
    B closedir_done_FS
    
closedir_error_FS:
    LI R1 -1
    
closedir_done_FS:
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; rewinddir - Reset directory stream to beginning
;
; IN:  R1 = DIR*
;------------------------------------------------------------------------------
rewinddir:
    CMP R1 0
    BEQ rewinddir_done_FS
    
    LI R2 0
    STW R2 [R1 + DIR_OFFSET]
    
    ; Need to seek to beginning of directory
    ; For tarfs, this means closing and reopening, or using lseek
    ; Simple approach: close and reopen
    PUSH LR
    PUSH R8
    
    MOV R8 R1
    ; Save the path - we don't have it stored, so this is tricky
    ; In a real implementation, store path in DIR structure
    
    ; For now, just reset offset and rely on readdir's behavior
    
    POP R8
    POP LR
    
rewinddir_done_FS:
    RET

;------------------------------------------------------------------------------
; dirfd - Get file descriptor from DIR*
;
; IN:  R1 = DIR*
; OUT: R1 = file descriptor, or -1 on error
;------------------------------------------------------------------------------
dirfd:
    CMP R1 0
    BEQ dirfd_error_FS
    
    LDW R1 [R1 + DIR_FD]
    RET
    
dirfd_error_FS:
    LI R1 -1
    RET

;------------------------------------------------------------------------------
; Helper: is_dir - Check if a path is a directory
;
; IN:  R1 = path
; OUT: R1 = 1 if directory, 0 if not, -1 on error
;------------------------------------------------------------------------------
is_dir:
    PUSH LR
    
    ; Try to open as directory
    CALL opendir
    CMP R1 0
    BEQ is_dir_not_dir_FS
    
    ; It opened as a directory
    MOV R2 R1            ; Save DIR*
    LI R1 1              ; Return true
    CALL closedir        ; Close it
    B is_dir_done_FS
    
is_dir_not_dir_FS:
    LI R1 0
    
is_dir_done_FS:
    POP LR
    RET

;------------------------------------------------------------------------------
; Example usage function - list directory contents (like ls)
; This demonstrates how to use opendir/readdir/closedir
;------------------------------------------------------------------------------
list_directory:
    PUSH LR
    PUSH R8
    PUSH R9
    
    MOV R8 R1            ; path
    
    ; Allocate dirent on stack
    SUB SP SP DIRENT_SIZEOF
    MOV R9 SP
    
    ; Open directory
    MOV R1 R8
    CALL opendir
    CMP R1 0
    BEQ list_dir_error_FS
    
    MOV R8 R1            ; DIR*
    
list_dir_loop_FS:
    MOV R1 R8
    MOV R2 R9
    CALL readdir
    CMP R1 0
    BEQ list_dir_close_FS
    LI  R2 -1
    CMP R1 R2
    BEQ list_dir_error_FS
    
    ; Print the name
    ADD R1 R9 DIRENT_NAME
    CALL puts
    
    ; If it's a directory, print '/'
    LDW R2 [R9 + DIRENT_TYPE]
    CMP R2 DT_DIR
    BNE list_dir_not_dir_FS
    
    LI R1 slash_char_FS
    CALL putchar
    
list_dir_not_dir_FS:
    LI R1 newline_char_FS
    CALL putchar
    
    B list_dir_loop_FS
    
list_dir_close_FS:
    MOV R1 R8
    CALL closedir
    LI R1 0
    B list_dir_done_FS
    
list_dir_error_FS:
    LI R1 -1
    
list_dir_done_FS:
    ADD SP SP DIRENT_SIZEOF
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; Data Section
;------------------------------------------------------------------------------
