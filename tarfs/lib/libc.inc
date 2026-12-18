;==============================================================================
; Minimal KR32 userland libc scaffold
; Intended to be included by user binaries before assembly.
; fruity loops of our userland programs-)
;==============================================================================

;==============================================================================
; System Call Numbers
;==============================================================================
.EQU SYS_YIELD,  0
.EQU SYS_EXIT,   1
.EQU SYS_GETPID, 2
.EQU SYS_DEBUG,  3
.EQU SYS_WRITE,  4
.EQU SYS_READ,   5
.EQU SYS_OPEN,   6
.EQU SYS_CLOSE,  7
.EQU SYS_PIPE_NUM, 8
.EQU SYS_DUP,    9
.EQU SYS_GETTIME, 10
.EQU SYS_BRK,    11
.EQU SYS_SBRK,   12
.EQU SYS_EXECVE, 13
.EQU SYS_FORK,   14
.EQU SYS_SLEEP,  15
.EQU SYS_WAITPID, 16
.EQU SYS_MKDIR,   17
.EQU SYS_RMDIR,   18
.EQU SYS_UNLINK,  19
.EQU SYS_DUP2,    20
.EQU SYS_KILL,    21
.EQU SYS_GETPROCS, 22

.EQU STDOUT_FD, 1

;==============================================================================
; Dirent structure (matches kernel definition)
;==============================================================================
.EQU DT_REG,        1
.EQU DT_DIR,        2

.EQU DIRENT_INODE,  0
.EQU DIRENT_SIZE,   4
.EQU DIRENT_TYPE,   8
.EQU DIRENT_NAME,   12
.EQU DIRENT_SIZEOF, 76

; ================================================================
; Open flags
; ================================================================

; Access mode mask
.EQU O_ACCMODE, 0x30

; Access modes
.EQU O_RDONLY,  0x00
.EQU O_WRONLY,  0x10
.EQU O_RDWR,    0x20

; File creation / behavior flags
.EQU O_CREATE,  0x01
.EQU O_EXCL,    0x02
.EQU O_TRUNC,   0x04
.EQU O_APPEND,  0x08
.EQU O_DIRECTORY, 0x100


;==============================================================================
; _start - Program entry point
; IN:  argc at [SP], argv at [SP+4]
; OUT: Never returns - calls SYS_EXIT with main's return value
;==============================================================================
_start:
    LDW R1 [SP]          ; argc
    ADD R2 SP 4          ; argv
    LI R3 0              ; envp = NULL
    PUSH R1
    PUSH R2
    PUSH R3
    ; Initialize the allocator (must do this first!)
    CALL malloc_init
    POP  R3
    POP  R2
    POP  R1

    BL main                 ; R1 = main() return value

    PUSH R1                 ; preserve exit status
    LI R1 1
    SVC SYS_SLEEP           ; allow parent waitpid to run
    POP R1                  ; restore main() return value
    SVC SYS_EXIT

;==============================================================================
; puts - Write null-terminated string to stdout
; IN:  R1 = string pointer
; OUT: R1 = bytes written or error code
;==============================================================================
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
    SVC SYS_WRITE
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
    LI R8 ch_buf
    STB R1 [R8]          ; Store char in static buffer
    LI R1 STDOUT_FD
    MOV R2 R8
    LI R3 1
    SVC SYS_WRITE
    POP R8
    POP LR
    RET

;==============================================================================
; strlen - Calculate string length
; IN:  R1 = string pointer
; OUT: R1 = length (excluding null terminator)
;==============================================================================
strlen:
    PUSH LR
    PUSH R8
    PUSH R9
    MOV R8 R1
    LI R9 0
strlen_loop:
    LDB R2 [R8 + R9]     ; Read character at current offset
    CMP R2 0
    BEQ strlen_done
    ADD R9 R9 1          ; Increment counter
    B strlen_loop
strlen_done:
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
strcmp_loop:
    LDB R10 [R8]         ; Load char from string1
    LDB R1 [R9]          ; Load char from string2
    CMP R10 R1
    BNE strcmp_ne        ; Mismatch found
    CMP R10 0
    BEQ strcmp_done      ; Both strings ended at the same time: return zero
    ADD R8 R8 1          ; Advance both pointers
    ADD R9 R9 1
    B strcmp_loop
strcmp_ne:
    SUB R1 R10 R1        ; Unsigned bytes: sign gives lexical ordering
strcmp_done:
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
memcpy:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    MOV R8 R1
    MOV R9 R2
    MOV R10 R3
memcpy_loop:
    CMP R10 0
    BEQ memcpy_done
    LDB R1 [R9]          ; Read byte from source
    STB R1 [R8]          ; Write byte to destination
    ADD R8 R8 1          ; Advance both pointers
    ADD R9 R9 1
    SUB R10 R10 1        ; Decrement counter
    B memcpy_loop
memcpy_done:
    MOV R1 R8
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;==============================================================================
; memset - Fill memory with constant byte
; IN:  R1 = dest, R2 = value, R3 = count
; OUT: R1 = dest (end position)
;==============================================================================
memset:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    MOV R8 R1
    MOV R9 R2
    MOV R10 R3
memset_loop:
    CMP R10 0
    BEQ memset_done
    STB R9 [R8]          ; Store value at current position
    ADD R8 R8 1          ; Advance pointer
    SUB R10 R10 1        ; Decrement counter
    B memset_loop
memset_done:
    MOV R1 R8
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; write(fd, buf, len)
;
; IN:
;   R1 = fd
;   R2 = buffer
;   R3 = length
;
; OUT:
;   R1 = bytes written / errno
;------------------------------------------------------------------------------
write:
    SVC SYS_WRITE
    RET


;------------------------------------------------------------------------------
; read(fd, buf, len)
;
; IN:
;   R1 = fd
;   R2 = buffer
;   R3 = length
;
; OUT:
;   R1 = bytes read
;------------------------------------------------------------------------------
read:
    SVC SYS_READ
    RET


;------------------------------------------------------------------------------
; sys_pipe(descriptors)
; IN:  R1 = pointer to two descriptor slots
; OUT: R1 = 0 on success or negative errno
;------------------------------------------------------------------------------
sys_pipe:
    SVC SYS_PIPE_NUM
    RET


;------------------------------------------------------------------------------
; open(path, flags)
;
; IN:
;   R1 = path
;   R2 = flags
;
; OUT:
;   R1 = fd
;------------------------------------------------------------------------------
open:
    SVC SYS_OPEN
    RET


;------------------------------------------------------------------------------
; close(fd)
;------------------------------------------------------------------------------
close:
    SVC SYS_CLOSE
    RET

;------------------------------------------------------------------------------
; dup2(oldfd, newfd)
;------------------------------------------------------------------------------
dup2:
    SVC SYS_DUP2
    RET

;------------------------------------------------------------------------------
; mkdir
;------------------------------------------------------------------------------
mkdir:
    SVC SYS_MKDIR
    RET

;------------------------------------------------------------------------------
; rmdir
;------------------------------------------------------------------------------
rmdir:
    SVC SYS_RMDIR
    RET
;------------------------------------------------------------------------------
; unlink(path)  
;------------------------------------------------------------------------------
unlink:
    SVC SYS_UNLINK
    RET

;------------------------------------------------------------------------------
; fork()
;
; parent:
;   R1 = child pid
;
; child:
;   R1 = 0
;------------------------------------------------------------------------------
fork:
    SVC SYS_FORK
    RET


;------------------------------------------------------------------------------
; execve(path, argv, envp)
;------------------------------------------------------------------------------
execve:
    SVC SYS_EXECVE
    RET


;------------------------------------------------------------------------------
; waitpid(pid,status)
;------------------------------------------------------------------------------
waitpid:
    SVC SYS_WAITPID
    RET


;------------------------------------------------------------------------------
; kill(pid, signal)
;------------------------------------------------------------------------------
kill:
    SVC SYS_KILL
    RET


;------------------------------------------------------------------------------
; getprocs(pids, capacity)
;------------------------------------------------------------------------------
getprocs:
    SVC SYS_GETPROCS
    RET


;------------------------------------------------------------------------------
; sleep(milliseconds)
;------------------------------------------------------------------------------
sleep:
    SVC SYS_SLEEP
    RET


;------------------------------------------------------------------------------
; exit(status)
;
; never returns
;------------------------------------------------------------------------------
exit:
    SVC SYS_EXIT

exit_hang:
    B exit_hang


;==============================================================================
; MEMORY MANAGEMENT
;==============================================================================

;------------------------------------------------------------------------------
; VERY SIMPLE MEMORY ALLOCATOR
;
; This is a minimal malloc/free implementation that:
; 1. Uses a fixed array to track memory blocks
; 2. Does NOT coalesce (merge adjacent free blocks)
; 3. Does NOT split blocks (uses entire block as-is)
; 4. Uses first-fit search (finds first block that's big enough)
; 5. Uses sbrk syscall to get more memory from kernel
;
; Trade-offs:
; + Very simple and easy to understand
; + Predictable memory usage (fixed table)
; + No complex linked list management
; - Memory fragmentation (can't merge free blocks)
; - Wasted space (can't split large blocks)
; - Limited to MAX_BLOCKS allocations
;------------------------------------------------------------------------------

;------------------------------------------------------------------------------
; CONSTANTS
;------------------------------------------------------------------------------

.EQU MAX_BLOCKS, 48       ; Maximum number of blocks we can track
                          ; (can't allocate more than 32 times without freeing)

; Block descriptor offsets (each block needs these 3 values)
.EQU BLOCK_ADDR,  0       ; Offset: starting address of the block (4 bytes)
.EQU BLOCK_SIZE,  4       ; Offset: size of the block in bytes (4 bytes)  
.EQU BLOCK_USED,  8       ; Offset: 0=free, 1=used (4 bytes)
.EQU BLOCK_DESC,  12      ; Total size of one block descriptor (3 words = 12 bytes)

;------------------------------------------------------------------------------
; DATA SECTION - The block table 
; normally memory blocks get resereved from HEAP which is located at data segment 
; page (page address specified as user_data_va) 
;------------------------------------------------------------------------------

block_table:
    ; This is an array of MAX_BLOCKS descriptors.
    ; Each descriptor has: address, size, used_flag
    ; Total size: MAX_BLOCKS * 12 bytes
    .SPACE MAX_BLOCKS * BLOCK_DESC

;------------------------------------------------------------------------------
; malloc(size)
;
; Allocates memory from the heap.
;
; How it works:
; 1. Align the requested size to 8 bytes (makes memory management easier)
; 2. Search the block table for a free block that's large enough
; 3. If found, mark it as used and return its address
; 4. If not found, ask the kernel for more memory via sbrk syscall
; 5. Add the new memory to the block table and return it
;
; Input:  R1 = size in bytes (e.g., 100)
; Output: R1 = pointer to allocated memory (or 0 if failed)
;------------------------------------------------------------------------------
malloc:
    ; Save registers we'll use (so we don't corrupt caller's values)
    PUSH LR               ; Save return address
    
    ; Step 1: Align size to multiple of 8 bytes
    ; Why? Many CPUs work faster with aligned memory
    ; Example: size=100
    ;   ADD R1 7    -> 107
    ;   AND 0xFFFFFFF8 -> 104 (multiple of 8)
    ADD R1 R1 7           ; Add 7 to round up
    LI  R2 0xFFFFFFF8 
    AND R1 R1 R2          ; Clear lower 3 bits (make multiple of 8)
    MOV R5 R1             ; R5 = aligned size (e.g., 104)
    
    ; Step 2: Search for a free block in the table
    ; We'll use R4 as index into block_table (0 to MAX_BLOCKS-1)
    LI R4 0               ; Start at first block (index 0)
    
malloc_loop:
    ; Check if we've searched all blocks
    CMP R4 MAX_BLOCKS     ; Compare index with maximum
    BGE malloc_sbrk       ; If index >= MAX_BLOCKS, no free block found
    
    ; Calculate address of this block's descriptor
    ; block_table + (index * descriptor_size)
    LI R2 block_table     ; R2 = base address of block_table
    LI R3 BLOCK_DESC      ; R3 = size of one descriptor (12 bytes)
    MUL R3 R4 R3          ; R3 = index * 12 (offset into table)
    ADD R2 R2 R3          ; R2 = &block[index]
    
    ; Check if this block is free (USED flag = 0)
    LDW R3 [R2 + BLOCK_USED]  ; Load the &block[index].block_used flag
    CMP R3 0              ; Is it 0 (free)?
    BNE malloc_next       ; If not free (used), skip to next block
    
    ; free. Check if this block is large enough for our request
    LDW R3 [R2 + BLOCK_SIZE]  ; Load the block size
    CMP R3 R5             ; Is block size >= requested size?
    BGE malloc_found      ; Yes! We found a suitable block
    
malloc_next:
    ; This block is either used or too small, try next one
    ADD R4 R4 1           ; Increment index to check next block
    B malloc_loop         ; Go back to start of loop

malloc_found:
    ; Step 3: We found a free block large enough!
    ; R2 = pointer to the block descriptor
    ; R3 = block size (we don't use it for splitting in this simple version)
    
    ; Mark the block as used (USED flag = 1)
    LI R3 1               ; R3 = 1 (used)
    STW R3 [R2 + BLOCK_USED]  ; Store 1 in the USED field
    
    ; Get the block's starting address and return it
    LDW R1 [R2 + BLOCK_ADDR]  ; R1 = address of this block
    B malloc_done         ; Jump to cleanup and return

malloc_sbrk:
    ; Step 4: No free block found in table
    ; Ask the kernel for more memory using sbrk syscall
    
    ; R5 already has the aligned size we need
    MOV R1 R5             ; R1 = size to allocate
    SVC SYS_SBRK          ; Call kernel: sbrk(size)
    
    ; Check if sbrk failed (returns -1 or 0 on error)
    CMP R1 0              ; Did sbrk return 0 or negative?
    BLT malloc_error      ; If error, return NULL
    
    ; Step 5: sbrk succeeded, we have new memory at address in R1
    ; Now we need to add this new block to our table
    
    ; Find an empty slot in the block table
    LI R4 0               ; Start at first block
    
malloc_add:
    ; Check if we've searched all blocks
    CMP R4 MAX_BLOCKS     
    BGE malloc_error      ; No empty slot! (shouldn't happen)
    
    ; Get descriptor address
    LI R2 block_table
    LI R3 BLOCK_DESC
    MUL R3 R4 R3
    ADD R2 R2 R3        ; &block[indexR4]
    
    ; Check if this slot is free (USED flag = 0)
    LDW R3 [R2 + BLOCK_USED]
    CMP R3 0
    BEQ malloc_add_found  ; Found an empty slot!
    
    ; Slot is used, try next one
    ADD R4 R4 1
    B malloc_add

malloc_add_found:
    ; We found an empty slot at R2
    ; Store the new block's information
    
    ; Store the address (R1 from sbrk)
    STW R1 [R2 + BLOCK_ADDR]   ; block.address = address from sbrk
    
    ; Store the size (R5 = aligned size)
    STW R5 [R2 + BLOCK_SIZE]   ; block.size = size
    
    ; Mark as used (USED = 1)
    LI R3 1
    STW R3 [R2 + BLOCK_USED]   ; block.used = 1
    
    ; R1 already has the address from sbrk, so just return it
    B malloc_done

malloc_error:
    ; Something went wrong - return NULL (0)
    LI R1 0

malloc_done:
    POP LR                ; Restore return address
    RET                   ; Return to caller with R1 = pointer or NULL

;------------------------------------------------------------------------------
; free(ptr)
;
; Frees previously allocated memory.
;
; How it works:
; 1. Find the block descriptor for this address
; 2. Mark it as free (USED = 0)
; 3. Memory is now available for future malloc calls
;
; Note: This simple version does NOT coalesce adjacent free blocks!
;       So fragmentation can occur over time.
;
; Input:  R1 = pointer to memory to free (from malloc)
; Output: Nothing
;------------------------------------------------------------------------------
free:
    ; Save registers
    PUSH LR
    
    ; Step 1: Check if pointer is NULL
    CMP R1 0              ; Is R1 == 0?
    BEQ free_done         ; If NULL, nothing to free, just return
    
    ; Step 2: Search the block table for this address
    LI R4 0               ; Start at first block
    
free_loop:
    ; Check if we've searched all blocks
    CMP R4 MAX_BLOCKS
    BGE free_done         ; Not found - ignore (could be invalid pointer)
    
    ; Get descriptor address
    LI R2 block_table
    LI R3 BLOCK_DESC      ; length of one block descriptor
    MUL R3 R4 R3          ; r4 block idx
    ADD R2 R2 R3          ; R2 = &block[i]
    
    ; Check if this block's address matches the pointer
    LDW R3 [R2 + BLOCK_ADDR]  ; R3 =  &block[i].block address
    CMP R3 R1             ; Is this our block?
    BEQ free_found        ; Yes, we found it!
    
    ; Not this block, try next
    ADD R4 R4 1
    B free_loop

free_found:
    ; Step 3: We found the block descriptor at R2
    ; Mark it as free so malloc can use it again
    
    LI R3 0               ; R3 = 0 (free)
    STW R3 [R2 + BLOCK_USED]  ; &block[i].used = 0
    
    ; NOTE: We do NOT clear the address or size
    ; They stay in the table and will be overwritten when reused
    
free_done:
    ; Clean up and return
    POP LR
    RET

;------------------------------------------------------------------------------
; malloc_init - Initialize the memory allocator
;
; Clears the entire block table so all blocks are marked as free
; Should be called once at system startup before using malloc
;------------------------------------------------------------------------------
malloc_init:
    ; Save registers
    PUSH LR   
    ; Step 1: Clear the entire block table
    ; Set all bytes in block_table to 0
    LI R1 block_table     ; R1 = start address of table
    LI R3 MAX_BLOCKS * BLOCK_DESC  ; R3 = total bytes to clear
    
malloc_init_loop:
    CMP R3 0              ; Have we cleared all bytes?
    BEQ malloc_init_done  ; Yes, we're done
    
    LI R2 0               ; R2 = 0 (value to write)
    STB R2 [R1]           ; Store 0 at current address
    ADD R1 R1 1           ; Move to next byte
    SUB R3 R3 1           ; Decrement byte counter
    B malloc_init_loop    ; Continue
    
malloc_init_done:
    ; Clean up and return
    POP LR
    RET


;==============================================================================
; INTERNAL HELPERS
;==============================================================================
; ================================================================
; Convert integer into temporary buffer
;
; R9  = current value
; R10 = pointer to next free byte in temporary buffer
; R11 = base (2, 10, or 16)
; R4  = number of digits stored
;
; Each division produces:
;
;   quotient  = value / base
;   remainder = value % base
;
; The remainder is the next digit.
;
; Digits are generated backwards, for example:
;
;   123
;
; first produces:
;
;   3
;   2
;   1
;
; so the temporary buffer contains:
;
;   "321"
;
; The copy loop below will reverse it into "123".
;
;                 itoa_core
;                     |
;          ┌──────────┴──────────┐
;          │                     │
;      R9 = value           R10 = temp[]
;          │                     │
;          ↓                     ↓
;       DIV/MOD                STB
;          │                     │
;     ┌────┴────┐                │
;     ↓         ↓                │
; R6=quotient R7=remainder       │
;     │         │                │
;     │         └──→ ASCII ────--┘
;     │
;     └────→ R9 for next loop
;R8  destination pointer
;R9  current integer value
;R10 temporary-buffer pointer
;R11 base
;R12 sign flag
;R4  digit counter
;R6  quotient
;R7  remainder
;R5  scratch / divisor
; ================================================================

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
    BNE  itoa_core_unsigned
    
    CMP  R9 0
    BGE  itoa_core_unsigned
    
    ; Negative number - add minus sign
    LI   R2 45     ;'-'
    STB  R2 [R8]
    ADD  R8 R8 1
    NOT  R9 R9
    ADD  R9 R9 1
    ;NEG  R9              ; Make positive
    
itoa_core_unsigned:
    ; Special case: zero
    CMP  R9 0
    BNE  itoa_core_convert
    
    LI   R2 48    ; '0'
    STB  R2 [R8]
    ADD  R8 R8 1
    LI   R2 0
    STB  R2 [R8]
    B    itoa_core_finish

itoa_core_convert:

    LI  R4 0                  ; R4 = digit counter

itoa_core_divloop:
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
    BEQ itoa_core_hex_digit
    ; Base 2 or base 10
    ADD R7 R7 48             ; '0' + digit
    B itoa_core_store

itoa_core_hex_digit:
    CMP R7 9
    BGT itoa_core_hex_letter
    ; 0..9
    ADD R7 R7 48             ; '0' + digit
    B itoa_core_store

itoa_core_hex_letter:
    ; 10..15
    SUB R7 R7 10
    ADD R7 R7 65             ; 'A' + (digit - 10)

; ================================================================
; Store generated digit
; ================================================================

itoa_core_store:
    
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
    BNE itoa_core_divloop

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

itoa_core_copy:
    CMP R4 0
    BEQ itoa_core_done
    ; Read last generated digit
    LDB R2 [R10]
    ; Write it to destination
    STB R2 [R8]
    ADD R8 R8 1
    ; Move backwards through temporary buffer
    SUB R10 R10 1
    ; One less digit
    SUB R4 R4 1
    B itoa_core_copy

itoa_core_done:
    LI   R2 0
    STB  R2 [R8]         ; Null terminate
    
itoa_core_finish:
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
strcpy:
    PUSH LR
    MOV R3 R1              ; Save original destination pointer
    MOV R4 R2              ; Save source pointer
    
strcpy_loop:
    LDB R2 [R4]            ; Load byte from source
    STB R2 [R1]            ; Store byte to destination
    
    CMP R2 0               ; Check if it's null terminator
    BEQ strcpy_done        ; If zero, we're done
    
    ADD R1 R1 1            ; Advance destination pointer
    ADD R4 R4 1            ; Advance source pointer
    B strcpy_loop
    
strcpy_done:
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
opendir:
    PUSH LR
    PUSH R8
    PUSH R9
    
    MOV R8 R1            ; Save path
    ; Open directory with read-only flags (same as your ls.asm)
    MOV R1 R8
    LI  R2 O_RDONLY
    SVC SYS_OPEN
    MOV R9 R1           ;fd
    CMP R1 0
    BLT opendir_error
    
    ; Allocate DIR structure (small, just fd and offset)
    PUSH R9                 ;save R9 jic
    LI R1 DIR_SIZEOF
    CALL malloc
    POP  R9

    CMP R1 0
    BEQ opendir_error_close
    
    MOV R8 R1            ; Save DIR*
    
    ; Initialize DIR structure
    ; R2 still has fd from open
    STW R9 [R8 + DIR_FD]
    LI  R2 0
    STW R2 [R8 + DIR_OFFSET]
    
    MOV R1 R8            ; Return DIR*
    B opendir_done
    
opendir_error_close:
    MOV R1 R9            ; fd is in R9
    SVC SYS_CLOSE
    LI R1 0
    B opendir_done
    
opendir_error:
    LI R1 0
    
opendir_done:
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
    BEQ readdir_error
    
    ; Read one dirent from directory fd using current offset
    LDW R1 [R8 + DIR_FD] ; fd
    
    ; Use the directory's offset - we need to implement lseek or use
    ; the fact that each read gets one dirent at a time from tarfs
    MOV R2 R9            ; user buffer
    LI  R3 DIRENT_SIZEOF ; size of one dirent
    SVC SYS_READ
    CMP R1 0
    BEQ readdir_end      ; EOF
    CMP R1 DIRENT_SIZEOF
    BNE readdir_error    ; Short read or error
    
    ; Entry read successfully
    ; Update the offset in DIR structure
    LDW R2 [R8 + DIR_OFFSET]
    ADD R2 R2 1
    STW R2 [R8 + DIR_OFFSET]
    
    LI R1 1              ; Return success
    B readdir_done
    
readdir_error:
    LI R1 -1
    B readdir_done
    
readdir_end:
    LI R1 0
    
readdir_done:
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
    BEQ closedir_error
    
    ; Close the directory fd
    LDW R1 [R8 + DIR_FD]
    SVC SYS_CLOSE
    
    ; Free the DIR structure
    MOV R1 R8
    CALL free
    
    LI R1 0
    B closedir_done
    
closedir_error:
    LI R1 -1
    
closedir_done:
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
    BEQ rewinddir_done
    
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
    
rewinddir_done:
    RET

;------------------------------------------------------------------------------
; dirfd - Get file descriptor from DIR*
;
; IN:  R1 = DIR*
; OUT: R1 = file descriptor, or -1 on error
;------------------------------------------------------------------------------
dirfd:
    CMP R1 0
    BEQ dirfd_error
    
    LDW R1 [R1 + DIR_FD]
    RET
    
dirfd_error:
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
    BEQ is_dir_not_dir
    
    ; It opened as a directory
    MOV R2 R1            ; Save DIR*
    LI R1 1              ; Return true
    CALL closedir        ; Close it
    B is_dir_done
    
is_dir_not_dir:
    LI R1 0
    
is_dir_done:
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
    BEQ list_dir_error
    
    MOV R8 R1            ; DIR*
    
list_dir_loop:
    MOV R1 R8
    MOV R2 R9
    CALL readdir
    CMP R1 0
    BEQ list_dir_close
    LI  R2 -1
    CMP R1 R2
    BEQ list_dir_error
    
    ; Print the name
    ADD R1 R9 DIRENT_NAME
    CALL puts
    
    ; If it's a directory, print '/'
    LDW R2 [R9 + DIRENT_TYPE]
    CMP R2 DT_DIR
    BNE list_dir_not_dir
    
    LI R1 slash_char
    CALL putchar
    
list_dir_not_dir:
    LI R1 newline_char
    CALL putchar
    
    B list_dir_loop
    
list_dir_close:
    MOV R1 R8
    CALL closedir
    LI R1 0
    B list_dir_done
    
list_dir_error:
    LI R1 -1
    
list_dir_done:
    ADD SP SP DIRENT_SIZEOF
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; Data Section
;------------------------------------------------------------------------------
slash_char:
    .WORD 47      ;'/'
newline_char:
    .WORD 10

; Arguments are passed in R2..R12 (up to 11).
; Output is written immediately; no internal buffering.
;
; IN:  R1 = format string
; OUT: R1 = number of characters written (optional, can be ignored)
; usage:
;   printf("Hello %s, number=%d, hex=%x, char=%c\n", "world", 42, 255, 'A')
;   KR32:
;   LI R1 fmt_str
;   LI R2 42
;   LI R3 hello_str
;   BL printf
;...
;fmt_str: .ASCIIZ "Number: %d, String: %s\n"
;hello_str: .ASCIIZ "world"
;------------------------------------------------------------------------------

;------------------------------------------------------------------------------
; printf - Formatted output to stdout
;
; Supported conversions:
;   %%      literal '%'
;   %s      string (char*)
;   %d / %i signed decimal
;   %x      unsigned hexadecimal (lowercase)
;   %c      single character
;   %b      unsigned binary
;   %o      unsigned octal
;
; Arguments: R2..R12 (first 11), then on stack (caller‑pushed).
;------------------------------------------------------------------------------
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

printf_loop:
    LDB R1 [R8]     ;read fmt string char
    CMP R1 0
    BEQ printf_done

    CMP R1 37   ;check for '%'
    BNE printf_normal_char

    ADD R8 R8 1 ; its a '%', move to next char for specifier
    LDB R2 [R8]
    CMP R2 0
    BEQ printf_done

    CMP R2 37   ; check for '%%'
    BEQ printf_percent
    CMP R2 115  ; check for '%s'
    BEQ printf_string
    CMP R2 100  ;check for '%d'
    BEQ printf_int
    CMP R2 105  ;check for '%i'
    BEQ printf_int
    CMP R2 120  ;check for '%x'
    BEQ printf_hex
    CMP R2 99   ;check for '%c'
    BEQ printf_char
    CMP R2 98   ;check for '%b'
    BEQ printf_bin
    CMP R2 111  ;check for '%o'
    BEQ printf_oct

    ; unknown specifier
    LI  R1 37   ;unknown specifier, print '%'
    CALL putchar
    MOV R1 R2   ; print the unknown specifier char
    CALL putchar
    B   printf_continue

printf_normal_char:
    CALL putchar
    B   printf_continue

printf_percent:
    LI  R1 37   ;print '%'
    CALL putchar
    B   printf_continue

;------------------------------------------------------------------------------
; Argument fetch helpers (same as before)
;------------------------------------------------------------------------------
_fetch_arg_r1:
    PUSH LR 
    PUSH R3
    CALL _get_arg_address
    LDW R1 [R3]
    POP R3
    POP LR
    RET

_fetch_arg_r2:
    PUSH LR
    PUSH R3
    CALL _get_arg_address
    LDW R2 [R3]
    POP R3
    POP LR
    RET

_get_arg_address:   ; fetch the address of the next argument based on R9 (arg index)
    CMP R9 11       ; if arg index >= 11, it's on the stack
    BLT _arg_in_regs
    SUB R3 R9 11    ; R3 = number of extra args on stack
    LI  R4 4
    MUL R3 R3 R4
    ADD R3 SP R3    ; R3 = address of first extra arg on stack (not sure if this is correct)
    ADD R3 R3 104   ; offset to caller's first extra arg 104 
                    ;is the size of the local frame (80) + saved registers (44)
    RET

_arg_in_regs:       ; fetch argument from R2..R12 based on R9
    LI  R4 4        
    MUL R3 R9 R4    ; R9 = arg index, (R3 = offset in bytes)
    ADD R3 R10 R3   ; R3 = address of saved register in local array, R10 = base of saved registers
    RET

;------------------------------------------------------------------------------
; Specifier handlers
;------------------------------------------------------------------------------
printf_string:
    CALL _fetch_arg_r1  ;get string pointer from R1
    ADD R9 R9 1
    CALL _print_string  ;print the string
    B   printf_continue

printf_int:
    CALL _fetch_arg_r2  ;get integer ptr from R2
    
   ; MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
   ; CALL atoi
   ; MOV R2 R1 
    
    ADD R9 R9 1
    MOV R1 R11          ; r11 is the conversion buffer (on stack)
    CALL _print_number  ;print the integer
    B   printf_continue

printf_hex:
    CALL _fetch_arg_r2

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

    ADD R9 R9 1
    MOV R1 R11          ; r11 is the conversion buffer (on stack) and so on for other conversions helpers..
    CALL _print_hex
    B   printf_continue

printf_char:
    ;CALL _fetch_arg_r1
    CALL _fetch_arg_r2
   ; LDb R1 [R1]         ;get char by its ptr
    ADD R9 R9 1
    MOV R1 R2           ;get char 
    CALL putchar
    B   printf_continue

printf_bin:
    CALL _fetch_arg_r2
    
  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

    ADD R9 R9 1
    MOV R1 R11
    CALL _print_bin
    B   printf_continue

printf_oct:
    CALL _fetch_arg_r2

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

    ADD R9 R9 1
    MOV R1 R11
    CALL _print_oct
    B   printf_continue

printf_continue:    ;to continue processing format string
    ADD R8 R8 1
    B   printf_loop

printf_done:
    ADD SP SP 80
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_string - Write a null‑terminated string to stdout (no newline)
;
; Uses the libc `write` wrapper (fd, buffer, len) instead of direct SVC.
;
; IN:  R1 = pointer to string
; OUT: none
;------------------------------------------------------------------------------
_print_string:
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
; _print_number - Format and print a signed integer (uses itoa_dec)
;
; IN:  R1 = destination buffer (must be ≥13 bytes)
;      R2 = signed integer
; OUT: none
;------------------------------------------------------------------------------
_print_number:
    PUSH LR
    CALL itoa_dec             ; uses R1 (buffer) and R2 (value)
    MOV R1 R1                 ; R1 still points to buffer start
    CALL _print_string
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_hex - Format and print an unsigned integer in hex (uses itoa_hex)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------
_print_hex:
    PUSH LR
    CALL itoa_hex
    MOV R1 R1
    CALL _print_string
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_hex - Format and print an unsigned integer in hex (uses itoa_hex)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------
_print_bin:
    PUSH LR
    CALL itoa_bin
    MOV R1 R1
    CALL _print_string
    POP LR
    RET

;------------------------------------------------------------------------------
; _print_oct - Format and print an unsigned integer in octal (uses itoa_oct)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------
_print_oct:
    PUSH LR
    CALL itoa_oct
    MOV R1 R1
    CALL _print_string
    POP LR
    RET

;==============================================================================
; Data Section
;==============================================================================
space_str:
    .ASCIIZ " "

newline_str:
    .ASCIIZ "\n"

ch_buf:
    .ASCIIZ "\0"

;------------------------------------------------------------------------------
; atoi
;
; Convert decimal ASCII string to signed integer.
;
; IN:
;   R1 = string pointer
;
; OUT:
;   R1 = integer
;
; Supports:
;   "123"
;   "-123"
;   "0"
;
; Minimal KR32 implementation.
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
    BNE atoi_loop
    LI R10 1
    ADD R8 R8 1
atoi_loop:
    LDB R2 [R8]
    ; end of string
    CMP R2 0
    BEQ atoi_done
    ; only accept '0'..'9'
    CMP R2 48       ; '0'
    BLT atoi_done
    CMP R2 57       ; '9'
    BGT atoi_done

    ; digit = char - '0'
    SUB R2 R2 48

    ; result = result * 10 + digit
    LI  R3 10
    MUL R9 R9 R3
    ADD R9 R9 R2
    ADD R8 R8 1
    B atoi_loop
atoi_done:
    CMP R10 1
    BNE atoi_positive
    ; negate NEG =)
    NOT R9 R9
    ADD R9 R9 1
atoi_positive:
    MOV R1 R9
    POP R10
    POP R9
    POP R8
    POP LR
    RET
