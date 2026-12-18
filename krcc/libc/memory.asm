; Memory allocator and byte operations.
.EQU MAX_BLOCKS, 48
.EQU BLOCK_ADDR, 0
.EQU BLOCK_SIZE, 4
.EQU BLOCK_USED, 8
.EQU BLOCK_DESC, 12
block_table_MEM:
    .SPACE MAX_BLOCKS * BLOCK_DESC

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
    ; We'll use R4 as index into block_table_MEM (0 to MAX_BLOCKS-1)
    LI R4 0               ; Start at first block (index 0)
    
malloc_loop_MEM:
    ; Check if we've searched all blocks
    CMP R4 MAX_BLOCKS     ; Compare index with maximum
    BGE malloc_sbrk_MEM       ; If index >= MAX_BLOCKS, no free block found
    
    ; Calculate address of this block's descriptor
    ; block_table_MEM + (index * descriptor_size)
    LI R2 block_table_MEM     ; R2 = base address of block_table_MEM
    LI R3 BLOCK_DESC      ; R3 = size of one descriptor (12 bytes)
    MUL R3 R4 R3          ; R3 = index * 12 (offset into table)
    ADD R2 R2 R3          ; R2 = &block[index]
    
    ; Check if this block is free (USED flag = 0)
    LDW R3 [R2 + BLOCK_USED]  ; Load the &block[index].block_used flag
    CMP R3 0              ; Is it 0 (free)?
    BNE malloc_next_MEM       ; If not free (used), skip to next block
    
    ; free. Check if this block is large enough for our request
    LDW R3 [R2 + BLOCK_SIZE]  ; Load the block size
    CMP R3 R5             ; Is block size >= requested size?
    BGE malloc_found_MEM      ; Yes! We found a suitable block
    
malloc_next_MEM:
    ; This block is either used or too small, try next one
    ADD R4 R4 1           ; Increment index to check next block
    B malloc_loop_MEM         ; Go back to start of loop

malloc_found_MEM:
    ; Step 3: We found a free block large enough!
    ; R2 = pointer to the block descriptor
    ; R3 = block size (we don't use it for splitting in this simple version)
    
    ; Mark the block as used (USED flag = 1)
    LI R3 1               ; R3 = 1 (used)
    STW R3 [R2 + BLOCK_USED]  ; Store 1 in the USED field
    
    ; Get the block's starting address and return it
    LDW R1 [R2 + BLOCK_ADDR]  ; R1 = address of this block
    B malloc_done_MEM         ; Jump to cleanup and return

malloc_sbrk_MEM:
    ; Step 4: No free block found in table
    ; Ask the kernel for more memory using sbrk syscall
    
    ; R5 already has the aligned size we need
    MOV R1 R5             ; R1 = size to allocate
    CALL sbrk          ; Call kernel: sbrk(size)
    
    ; Check if sbrk failed (returns -1 or 0 on error)
    CMP R1 0              ; Did sbrk return 0 or negative?
    BLT malloc_error_MEM      ; If error, return NULL
    
    ; Step 5: sbrk succeeded, we have new memory at address in R1
    ; Now we need to add this new block to our table
    
    ; Find an empty slot in the block table
    LI R4 0               ; Start at first block
    
malloc_add_MEM:
    ; Check if we've searched all blocks
    CMP R4 MAX_BLOCKS     
    BGE malloc_error_MEM      ; No empty slot! (shouldn't happen)
    
    ; Get descriptor address
    LI R2 block_table_MEM
    LI R3 BLOCK_DESC
    MUL R3 R4 R3
    ADD R2 R2 R3        ; &block[indexR4]
    
    ; Check if this slot is free (USED flag = 0)
    LDW R3 [R2 + BLOCK_USED]
    CMP R3 0
    BEQ malloc_add_MEM_found  ; Found an empty slot!
    
    ; Slot is used, try next one
    ADD R4 R4 1
    B malloc_add_MEM

malloc_add_MEM_found:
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
    B malloc_done_MEM

malloc_error_MEM:
    ; Something went wrong - return NULL (0)
    LI R1 0

malloc_done_MEM:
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
    BEQ free_done_MEM         ; If NULL, nothing to free, just return
    
    ; Step 2: Search the block table for this address
    LI R4 0               ; Start at first block
    
free_loop_MEM:
    ; Check if we've searched all blocks
    CMP R4 MAX_BLOCKS
    BGE free_done_MEM         ; Not found - ignore (could be invalid pointer)
    
    ; Get descriptor address
    LI R2 block_table_MEM
    LI R3 BLOCK_DESC      ; length of one block descriptor
    MUL R3 R4 R3          ; r4 block idx
    ADD R2 R2 R3          ; R2 = &block[i]
    
    ; Check if this block's address matches the pointer
    LDW R3 [R2 + BLOCK_ADDR]  ; R3 =  &block[i].block address
    CMP R3 R1             ; Is this our block?
    BEQ free_found_MEM        ; Yes, we found it!
    
    ; Not this block, try next
    ADD R4 R4 1
    B free_loop_MEM

free_found_MEM:
    ; Step 3: We found the block descriptor at R2
    ; Mark it as free so malloc can use it again
    
    LI R3 0               ; R3 = 0 (free)
    STW R3 [R2 + BLOCK_USED]  ; &block[i].used = 0
    
    ; NOTE: We do NOT clear the address or size
    ; They stay in the table and will be overwritten when reused
    
free_done_MEM:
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
    
malloc_init_loop_MEM:
    CMP R3 0              ; Have we cleared all bytes?
    BEQ malloc_init_done_MEM  ; Yes, we're done
    
    LI R2 0               ; R2 = 0 (value to write)
    STB R2 [R1]           ; Store 0 at current address
    ADD R1 R1 1           ; Move to next byte
    SUB R3 R3 1           ; Decrement byte counter
    B malloc_init_loop_MEM    ; Continue
    
malloc_init_done_MEM:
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

memcpy:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    MOV R8 R1
    MOV R9 R2
    MOV R10 R3
memcpy_loop_MEM:
    CMP R10 0
    BEQ memcpy_done_MEM
    LDB R1 [R9]          ; Read byte from source
    STB R1 [R8]          ; Write byte to destination
    ADD R8 R8 1          ; Advance both pointers
    ADD R9 R9 1
    SUB R10 R10 1        ; Decrement counter
    B memcpy_loop_MEM
memcpy_done_MEM:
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
memset_loop_MEM:
    CMP R10 0
    BEQ memset_done_MEM
    STB R9 [R8]          ; Store value at current position
    ADD R8 R8 1          ; Advance pointer
    SUB R10 R10 1        ; Decrement counter
    B memset_loop_MEM
memset_done_MEM:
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
