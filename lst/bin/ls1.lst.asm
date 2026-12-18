.org 0x00043000
;==============================================================================
; ls - List directory contents using opendir/readdir/closedir wrappers
;==============================================================================
; Simple ls implementation that reads each directory specified on the command
; line and prints the contents (file/dir names) to stdout.
; If a filename is a directory, it appends a '/' to the name.
;==============================================================================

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
0x00043000       LDW R1 [SP]          ; argc
0x00043004       ADD R2 SP 4          ; argv
0x00043008       LI R3 0              ; envp = NULL
0x00043010       PUSH R1
0x00043014       PUSH R2
0x00043018       PUSH R3
    ; Initialize the allocator (must do this first!)
0x0004301C   CALL malloc_init
0x00043024       POP  R3
0x00043028       POP  R2
0x0004302C       POP  R1

0x00043030       BL main                 ; R1 = main() return value

0x00043038       PUSH R1                 ; preserve exit status
0x0004303C       LI R1 1
0x00043044       SVC SYS_SLEEP           ; allow parent waitpid to run
0x00043048       POP R1                  ; restore main() return value
0x0004304C       SVC SYS_EXIT

;==============================================================================
; puts - Write null-terminated string to stdout
; IN:  R1 = string pointer
; OUT: R1 = bytes written or error code
;==============================================================================
puts:
0x00043050       PUSH LR
0x00043054       PUSH R8
0x00043058       PUSH R9
0x0004305C       MOV R8 R1            ; Save string pointer
0x00043060       BL strlen            ; Get string length
0x00043068       MOV R9 R1            ; Save length
0x0004306C       LI R1 STDOUT_FD
0x00043074       MOV R2 R8            ; Buffer = string
0x00043078       MOV R3 R9            ; Count = length
0x0004307C       SVC SYS_WRITE
    ;LI  R1 10             ; Newline character
    ;BL  putchar           ; Write newline
0x00043080       POP R9
0x00043084       POP R8
0x00043088       POP LR
0x0004308C       RET

;==============================================================================
; putchar - Write single character to stdout
; IN:  R1 = character
; OUT: R1 = bytes written (1) or error code
;==============================================================================
putchar:
0x00043090       PUSH LR
0x00043094       PUSH R8
0x00043098       LI R8 ch_buf
0x000430A0       STB R1 [R8]          ; Store char in static buffer
0x000430A4       LI R1 STDOUT_FD
0x000430AC       MOV R2 R8
0x000430B0       LI R3 1
0x000430B8       SVC SYS_WRITE
0x000430BC       POP R8
0x000430C0       POP LR
0x000430C4       RET

;==============================================================================
; strlen - Calculate string length
; IN:  R1 = string pointer
; OUT: R1 = length (excluding null terminator)
;==============================================================================
strlen:
0x000430C8       PUSH LR
0x000430CC       PUSH R8
0x000430D0       PUSH R9
0x000430D4       MOV R8 R1
0x000430D8       LI R9 0
strlen_loop:
0x000430E0       LDB R2 [R8 + R9]     ; Read character at current offset
0x000430E4       CMP R2 0
0x000430E8       BEQ strlen_done
0x000430F0       ADD R9 R9 1          ; Increment counter
0x000430F4       B strlen_loop
strlen_done:
0x000430FC       MOV R1 R9
0x00043100       POP R9
0x00043104       POP R8
0x00043108       POP LR
0x0004310C       RET

;==============================================================================
; strcmp - Compare two strings
; IN:  R1 = string1, R2 = string2
; OUT: R1 = 0 if equal, negative if string1 < string2, positive if greater
;==============================================================================
strcmp:
0x00043110       PUSH LR
0x00043114       PUSH R8
0x00043118       PUSH R9
0x0004311C       PUSH R10
0x00043120       MOV R8 R1
0x00043124       MOV R9 R2
strcmp_loop:
0x00043128       LDB R10 [R8]         ; Load char from string1
0x0004312C       LDB R1 [R9]          ; Load char from string2
0x00043130       CMP R10 R1
0x00043134       BNE strcmp_ne        ; Mismatch found
0x0004313C       CMP R10 0
0x00043140       BEQ strcmp_done      ; Both strings ended at the same time: return zero
0x00043148       ADD R8 R8 1          ; Advance both pointers
0x0004314C       ADD R9 R9 1
0x00043150       B strcmp_loop
strcmp_ne:
0x00043158       SUB R1 R10 R1        ; Unsigned bytes: sign gives lexical ordering
strcmp_done:
0x0004315C       POP R10
0x00043160       POP R9
0x00043164       POP R8
0x00043168       POP LR
0x0004316C       RET

;==============================================================================
; memcpy - Copy memory block
; IN:  R1 = dest, R2 = src, R3 = count
; OUT: R1 = dest (end position)
;==============================================================================
memcpy:
0x00043170       PUSH LR
0x00043174       PUSH R8
0x00043178       PUSH R9
0x0004317C       PUSH R10
0x00043180       MOV R8 R1
0x00043184       MOV R9 R2
0x00043188       MOV R10 R3
memcpy_loop:
0x0004318C       CMP R10 0
0x00043190       BEQ memcpy_done
0x00043198       LDB R1 [R9]          ; Read byte from source
0x0004319C       STB R1 [R8]          ; Write byte to destination
0x000431A0       ADD R8 R8 1          ; Advance both pointers
0x000431A4       ADD R9 R9 1
0x000431A8       SUB R10 R10 1        ; Decrement counter
0x000431AC       B memcpy_loop
memcpy_done:
0x000431B4       MOV R1 R8
0x000431B8       POP R10
0x000431BC       POP R9
0x000431C0       POP R8
0x000431C4       POP LR
0x000431C8       RET

;==============================================================================
; memset - Fill memory with constant byte
; IN:  R1 = dest, R2 = value, R3 = count
; OUT: R1 = dest (end position)
;==============================================================================
memset:
0x000431CC       PUSH LR
0x000431D0       PUSH R8
0x000431D4       PUSH R9
0x000431D8       PUSH R10
0x000431DC       MOV R8 R1
0x000431E0       MOV R9 R2
0x000431E4       MOV R10 R3
memset_loop:
0x000431E8       CMP R10 0
0x000431EC       BEQ memset_done
0x000431F4       STB R9 [R8]          ; Store value at current position
0x000431F8       ADD R8 R8 1          ; Advance pointer
0x000431FC       SUB R10 R10 1        ; Decrement counter
0x00043200       B memset_loop
memset_done:
0x00043208       MOV R1 R8
0x0004320C       POP R10
0x00043210       POP R9
0x00043214       POP R8
0x00043218       POP LR
0x0004321C       RET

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
0x00043220       SVC SYS_WRITE
0x00043224       RET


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
0x00043228       SVC SYS_READ
0x0004322C       RET


;------------------------------------------------------------------------------
; sys_pipe(descriptors)
; IN:  R1 = pointer to two descriptor slots
; OUT: R1 = 0 on success or negative errno
;------------------------------------------------------------------------------
sys_pipe:
0x00043230       SVC SYS_PIPE_NUM
0x00043234       RET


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
0x00043238       SVC SYS_OPEN
0x0004323C       RET


;------------------------------------------------------------------------------
; close(fd)
;------------------------------------------------------------------------------
close:
0x00043240       SVC SYS_CLOSE
0x00043244       RET

;------------------------------------------------------------------------------
; dup2(oldfd, newfd)
;------------------------------------------------------------------------------
dup2:
0x00043248       SVC SYS_DUP2
0x0004324C       RET

;------------------------------------------------------------------------------
; mkdir
;------------------------------------------------------------------------------
mkdir:
0x00043250       SVC SYS_MKDIR
0x00043254       RET

;------------------------------------------------------------------------------
; rmdir
;------------------------------------------------------------------------------
rmdir:
0x00043258       SVC SYS_RMDIR
0x0004325C       RET
;------------------------------------------------------------------------------
; unlink(path)
;------------------------------------------------------------------------------
unlink:
0x00043260       SVC SYS_UNLINK
0x00043264       RET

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
0x00043268       SVC SYS_FORK
0x0004326C       RET


;------------------------------------------------------------------------------
; execve(path, argv, envp)
;------------------------------------------------------------------------------
execve:
0x00043270       SVC SYS_EXECVE
0x00043274       RET


;------------------------------------------------------------------------------
; waitpid(pid,status)
;------------------------------------------------------------------------------
waitpid:
0x00043278       SVC SYS_WAITPID
0x0004327C       RET


;------------------------------------------------------------------------------
; kill(pid, signal)
;------------------------------------------------------------------------------
kill:
0x00043280       SVC SYS_KILL
0x00043284       RET


;------------------------------------------------------------------------------
; getprocs(pids, capacity)
;------------------------------------------------------------------------------
getprocs:
0x00043288       SVC SYS_GETPROCS
0x0004328C       RET


;------------------------------------------------------------------------------
; sleep(milliseconds)
;------------------------------------------------------------------------------
sleep:
0x00043290       SVC SYS_SLEEP
0x00043294       RET


;------------------------------------------------------------------------------
; exit(status)
;
; never returns
;------------------------------------------------------------------------------
exit:
0x00043298       SVC SYS_EXIT

exit_hang:
0x0004329C       B exit_hang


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
0x000434E4       PUSH LR               ; Save return address

    ; Step 1: Align size to multiple of 8 bytes
    ; Why? Many CPUs work faster with aligned memory
    ; Example: size=100
    ;   ADD R1 7    -> 107
    ;   AND 0xFFFFFFF8 -> 104 (multiple of 8)
0x000434E8       ADD R1 R1 7           ; Add 7 to round up
0x000434EC       LI  R2 0xFFFFFFF8
0x000434F4       AND R1 R1 R2          ; Clear lower 3 bits (make multiple of 8)
0x000434F8       MOV R5 R1             ; R5 = aligned size (e.g., 104)

    ; Step 2: Search for a free block in the table
    ; We'll use R4 as index into block_table (0 to MAX_BLOCKS-1)
0x000434FC       LI R4 0               ; Start at first block (index 0)

malloc_loop:
    ; Check if we've searched all blocks
0x00043504       CMP R4 MAX_BLOCKS     ; Compare index with maximum
0x00043508       BGE malloc_sbrk       ; If index >= MAX_BLOCKS, no free block found

    ; Calculate address of this block's descriptor
    ; block_table + (index * descriptor_size)
0x00043510       LI R2 block_table     ; R2 = base address of block_table
0x00043518       LI R3 BLOCK_DESC      ; R3 = size of one descriptor (12 bytes)
0x00043520       MUL R3 R4 R3          ; R3 = index * 12 (offset into table)
0x00043524       ADD R2 R2 R3          ; R2 = &block[index]

    ; Check if this block is free (USED flag = 0)
0x00043528       LDW R3 [R2 + BLOCK_USED]  ; Load the &block[index].block_used flag
0x0004352C       CMP R3 0              ; Is it 0 (free)?
0x00043530       BNE malloc_next       ; If not free (used), skip to next block

    ; free. Check if this block is large enough for our request
0x00043538       LDW R3 [R2 + BLOCK_SIZE]  ; Load the block size
0x0004353C       CMP R3 R5             ; Is block size >= requested size?
0x00043540       BGE malloc_found      ; Yes! We found a suitable block

malloc_next:
    ; This block is either used or too small, try next one
0x00043548       ADD R4 R4 1           ; Increment index to check next block
0x0004354C       B malloc_loop         ; Go back to start of loop

malloc_found:
    ; Step 3: We found a free block large enough!
    ; R2 = pointer to the block descriptor
    ; R3 = block size (we don't use it for splitting in this simple version)

    ; Mark the block as used (USED flag = 1)
0x00043554       LI R3 1               ; R3 = 1 (used)
0x0004355C       STW R3 [R2 + BLOCK_USED]  ; Store 1 in the USED field

    ; Get the block's starting address and return it
0x00043560       LDW R1 [R2 + BLOCK_ADDR]  ; R1 = address of this block
0x00043564       B malloc_done         ; Jump to cleanup and return

malloc_sbrk:
    ; Step 4: No free block found in table
    ; Ask the kernel for more memory using sbrk syscall

    ; R5 already has the aligned size we need
0x0004356C       MOV R1 R5             ; R1 = size to allocate
0x00043570       SVC SYS_SBRK          ; Call kernel: sbrk(size)

    ; Check if sbrk failed (returns -1 or 0 on error)
0x00043574       CMP R1 0              ; Did sbrk return 0 or negative?
0x00043578       BLT malloc_error      ; If error, return NULL

    ; Step 5: sbrk succeeded, we have new memory at address in R1
    ; Now we need to add this new block to our table

    ; Find an empty slot in the block table
0x00043580       LI R4 0               ; Start at first block

malloc_add:
    ; Check if we've searched all blocks
0x00043588       CMP R4 MAX_BLOCKS
0x0004358C       BGE malloc_error      ; No empty slot! (shouldn't happen)

    ; Get descriptor address
0x00043594       LI R2 block_table
0x0004359C       LI R3 BLOCK_DESC
0x000435A4       MUL R3 R4 R3
0x000435A8       ADD R2 R2 R3        ; &block[indexR4]

    ; Check if this slot is free (USED flag = 0)
0x000435AC       LDW R3 [R2 + BLOCK_USED]
0x000435B0       CMP R3 0
0x000435B4       BEQ malloc_add_found  ; Found an empty slot!

    ; Slot is used, try next one
0x000435BC       ADD R4 R4 1
0x000435C0       B malloc_add

malloc_add_found:
    ; We found an empty slot at R2
    ; Store the new block's information

    ; Store the address (R1 from sbrk)
0x000435C8       STW R1 [R2 + BLOCK_ADDR]   ; block.address = address from sbrk

    ; Store the size (R5 = aligned size)
0x000435CC       STW R5 [R2 + BLOCK_SIZE]   ; block.size = size

    ; Mark as used (USED = 1)
0x000435D0       LI R3 1
0x000435D8       STW R3 [R2 + BLOCK_USED]   ; block.used = 1

    ; R1 already has the address from sbrk, so just return it
0x000435DC       B malloc_done

malloc_error:
    ; Something went wrong - return NULL (0)
0x000435E4       LI R1 0

malloc_done:
0x000435EC       POP LR                ; Restore return address
0x000435F0       RET                   ; Return to caller with R1 = pointer or NULL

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
0x000435F4       PUSH LR

    ; Step 1: Check if pointer is NULL
0x000435F8       CMP R1 0              ; Is R1 == 0?
0x000435FC       BEQ free_done         ; If NULL, nothing to free, just return

    ; Step 2: Search the block table for this address
0x00043604       LI R4 0               ; Start at first block

free_loop:
    ; Check if we've searched all blocks
0x0004360C       CMP R4 MAX_BLOCKS
0x00043610       BGE free_done         ; Not found - ignore (could be invalid pointer)

    ; Get descriptor address
0x00043618       LI R2 block_table
0x00043620       LI R3 BLOCK_DESC      ; length of one block descriptor
0x00043628       MUL R3 R4 R3          ; r4 block idx
0x0004362C       ADD R2 R2 R3          ; R2 = &block[i]

    ; Check if this block's address matches the pointer
0x00043630       LDW R3 [R2 + BLOCK_ADDR]  ; R3 =  &block[i].block address
0x00043634       CMP R3 R1             ; Is this our block?
0x00043638       BEQ free_found        ; Yes, we found it!

    ; Not this block, try next
0x00043640       ADD R4 R4 1
0x00043644       B free_loop

free_found:
    ; Step 3: We found the block descriptor at R2
    ; Mark it as free so malloc can use it again

0x0004364C       LI R3 0               ; R3 = 0 (free)
0x00043654       STW R3 [R2 + BLOCK_USED]  ; &block[i].used = 0

    ; NOTE: We do NOT clear the address or size
    ; They stay in the table and will be overwritten when reused

free_done:
    ; Clean up and return
0x00043658       POP LR
0x0004365C       RET

;------------------------------------------------------------------------------
; malloc_init - Initialize the memory allocator
;
; Clears the entire block table so all blocks are marked as free
; Should be called once at system startup before using malloc
;------------------------------------------------------------------------------
malloc_init:
    ; Save registers
0x00043660       PUSH LR
    ; Step 1: Clear the entire block table
    ; Set all bytes in block_table to 0
0x00043664       LI R1 block_table     ; R1 = start address of table
0x0004366C       LI R3 MAX_BLOCKS * BLOCK_DESC  ; R3 = total bytes to clear

malloc_init_loop:
0x00043674       CMP R3 0              ; Have we cleared all bytes?
0x00043678       BEQ malloc_init_done  ; Yes, we're done

0x00043680       LI R2 0               ; R2 = 0 (value to write)
0x00043688       STB R2 [R1]           ; Store 0 at current address
0x0004368C       ADD R1 R1 1           ; Move to next byte
0x00043690       SUB R3 R3 1           ; Decrement byte counter
0x00043694       B malloc_init_loop    ; Continue

malloc_init_done:
    ; Clean up and return
0x0004369C       POP LR
0x000436A0       RET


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
0x000436A4       PUSH LR
0x000436A8       PUSH R5
0x000436AC       PUSH R6
0x000436B0       PUSH R7
0x000436B4       PUSH R8
0x000436B8       PUSH R9
0x000436BC       PUSH R10
0x000436C0       PUSH R11
0x000436C4       PUSH R12

0x000436C8       MOV  R8  R1          ; Save destination
0x000436CC       MOV  R9  R2          ; Working value
0x000436D0       MOV  R11 R3          ; Base
0x000436D4       MOV  R12 R4          ; Sign flag
    ; Allocate temp buffer (size passed in R5)
0x000436D8       SUB  SP SP R5
0x000436DC       MOV  R10 SP          ; Temp buffer pointer

0x000436E0       PUSH R5              ; save R5 for frame leave
0x000436E4       PUSH R8              ; save result bufer

    ; Check for sign (if signed and negative)
0x000436E8       CMP  R12 1
0x000436EC       BNE  itoa_core_unsigned

0x000436F4       CMP  R9 0
0x000436F8       BGE  itoa_core_unsigned

    ; Negative number - add minus sign
0x00043700       LI   R2 45     ;'-'
0x00043708       STB  R2 [R8]
0x0004370C       ADD  R8 R8 1
0x00043710       NOT  R9 R9
0x00043714       ADD  R9 R9 1
    ;NEG  R9              ; Make positive

itoa_core_unsigned:
    ; Special case: zero
0x00043718       CMP  R9 0
0x0004371C       BNE  itoa_core_convert

0x00043724       LI   R2 48    ; '0'
0x0004372C       STB  R2 [R8]
0x00043730       ADD  R8 R8 1
0x00043734       LI   R2 0
0x0004373C       STB  R2 [R8]
0x00043740       B    itoa_core_finish

itoa_core_convert:

0x00043748       LI  R4 0                  ; R4 = digit counter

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
0x00043750       MOV R5 R9
    ; R6 = quotient
0x00043754       DIV R6 R5 R11
    ; R7 = remainder
0x00043758       MOD R7 R9 R11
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
0x0004375C       CMP R11 16
0x00043760       BEQ itoa_core_hex_digit
    ; Base 2 or base 10
0x00043768       ADD R7 R7 48             ; '0' + digit
0x0004376C       B itoa_core_store

itoa_core_hex_digit:
0x00043774       CMP R7 9
0x00043778       BGT itoa_core_hex_letter
    ; 0..9
0x00043780       ADD R7 R7 48             ; '0' + digit
0x00043784       B itoa_core_store

itoa_core_hex_letter:
    ; 10..15
0x0004378C       SUB R7 R7 10
0x00043790       ADD R7 R7 65             ; 'A' + (digit - 10)

; ================================================================
; Store generated digit
; ================================================================

itoa_core_store:

0x00043794       STB R7 [R10]    ;R10 is the temporary-buffer pointer.

0x00043798       ADD R10 R10 1
0x0004379C       ADD R4 R4 1     ; One more digit generated

    ; ------------------------------------------------------------
    ; The quotient becomes the value for the next iteration.
    ;
    ; Example:
    ;
    ;   123 / 10 = 12
    ;    12 / 10 = 1
    ;     1 / 10 = 0
    ; ------------------------------------------------------------

0x000437A0       MOV R9 R6

    ; Continue until quotient becomes zero
0x000437A4       CMP R9 0
0x000437A8       BNE itoa_core_divloop

; ================================================================
; Digits are now stored backwards in temporary buffer.
; temp = "321"
;
; R10 points just AFTER the last digit.
;
; Move back to the final digit:
; ================================================================

0x000437B0       SUB R10 R10 1

; ================================================================
; Copy digits from temporary buffer backwards
; ================================================================

itoa_core_copy:
0x000437B4       CMP R4 0
0x000437B8       BEQ itoa_core_done
    ; Read last generated digit
0x000437C0       LDB R2 [R10]
    ; Write it to destination
0x000437C4       STB R2 [R8]
0x000437C8       ADD R8 R8 1
    ; Move backwards through temporary buffer
0x000437CC       SUB R10 R10 1
    ; One less digit
0x000437D0       SUB R4 R4 1
0x000437D4       B itoa_core_copy

itoa_core_done:
0x000437DC       LI   R2 0
0x000437E4       STB  R2 [R8]         ; Null terminate

itoa_core_finish:
0x000437E8       POP  R1              ; Return original pointer
0x000437EC       POP  R5
    ; Clean up temp buffer
0x000437F0       ADD  SP SP R5

0x000437F4       POP R12
0x000437F8       POP R11
0x000437FC       POP R10
0x00043800       POP R9
0x00043804       POP R8
0x00043808       POP R7
0x0004380C       POP R6
0x00043810       POP R5
0x00043814       POP LR
0x00043818       RET

;---------------------------------------------------------
; itoa_dec - Decimal conversion wrapper
;
; R1 = destination buffer
; R2 = signed integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_dec:
0x0004381C       PUSH LR

    ; Max 11 digits + sign + null = 13 bytes
0x00043820       LI   R3 10           ; Base 10
0x00043828       LI   R4 1            ; Signed
0x00043830       LI   R5 13           ; Temp buffer size
0x00043838   CALL itoa_core

0x00043840       POP  LR
0x00043844       RET

;---------------------------------------------------------
; itoa_hex - Hexadecimal conversion wrapper
;
; R1 = destination buffer
; R2 = unsigned integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_hex:
0x00043848       PUSH LR

    ; Max 8 digits + null = 9 bytes
0x0004384C       LI   R3 16           ; Base 16
0x00043854       LI   R4 0            ; Unsigned (shows raw bits)
0x0004385C       LI   R5 9            ; Temp buffer size
0x00043864   CALL itoa_core

0x0004386C       POP  LR
0x00043870       RET


;---------------------------------------------------------
; itoa_oct - Octal conversion wrapper
;
; R1 = destination buffer
; R2 = unsigned integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_oct:
0x00043874       PUSH LR

    ; Max 12 digits + null = 13 bytes
0x00043878       LI   R3 8            ; Base 8
0x00043880       LI   R4 0            ; Unsigned (shows raw bits)
0x00043888       LI   R5 13           ; Temp buffer size
0x00043890   CALL itoa_core

0x00043898       POP  LR
0x0004389C       RET

;---------------------------------------------------------
; itoa_bin - Binary conversion wrapper
;
; R1 = destination buffer
; R2 = unsigned integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_bin:
0x000438A0       PUSH LR

    ; Max 32 bits + null = 33 bytes
0x000438A4       LI   R3 2            ; Base 2
0x000438AC       LI   R4 0            ; Unsigned (shows raw bits)
0x000438B4       LI   R5 33           ; Temp buffer size
0x000438BC   CALL itoa_core

0x000438C4       POP  LR
0x000438C8       RET

;---------------------------------------------------------
; itoa_signed_hex - Signed hexadecimal wrapper
;
; R1 = destination buffer
; R2 = signed integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_signed_hex:
0x000438CC       PUSH LR

    ; Max 8 digits + sign + null = 10 bytes
0x000438D0       LI   R3 16           ; Base 16
0x000438D8       LI   R4 1            ; Signed (shows sign)
0x000438E0       LI   R5 10           ; Temp buffer size
0x000438E8   CALL itoa_core

0x000438F0       POP  LR
0x000438F4       RET

;---------------------------------------------------------
; itoa_signed_bin - Signed binary wrapper
;
; R1 = destination buffer
; R2 = signed integer
; Returns: R1 = original buffer pointer
;---------------------------------------------------------
itoa_signed_bin:
0x000438F8       PUSH LR

    ; Max 32 bits + sign + null = 34 bytes
0x000438FC       LI   R3 2            ; Base 2
0x00043904       LI   R4 1            ; Signed (shows sign)
0x0004390C       LI   R5 34           ; Temp buffer size
0x00043914   CALL itoa_core

0x0004391C       POP  LR
0x00043920       RET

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
0x00043924       PUSH LR
0x00043928       MOV R3 R1              ; Save original destination pointer
0x0004392C       MOV R4 R2              ; Save source pointer

strcpy_loop:
0x00043930       LDB R2 [R4]            ; Load byte from source
0x00043934       STB R2 [R1]            ; Store byte to destination

0x00043938       CMP R2 0               ; Check if it's null terminator
0x0004393C       BEQ strcpy_done        ; If zero, we're done

0x00043944       ADD R1 R1 1            ; Advance destination pointer
0x00043948       ADD R4 R4 1            ; Advance source pointer
0x0004394C       B strcpy_loop

strcpy_done:
0x00043954       MOV R1 R3              ; Return original destination pointer
0x00043958       POP LR
0x0004395C       RET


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
0x00043960       PUSH LR
0x00043964       PUSH R8
0x00043968       PUSH R9

0x0004396C       MOV R8 R1            ; Save path
    ; Open directory with read-only flags (same as your ls.asm)
0x00043970       MOV R1 R8
0x00043974       LI  R2 O_RDONLY
0x0004397C       SVC SYS_OPEN
0x00043980       MOV R9 R1           ;fd
0x00043984       CMP R1 0
0x00043988       BLT opendir_error

    ; Allocate DIR structure (small, just fd and offset)
0x00043990       PUSH R9                 ;save R9 jic
0x00043994       LI R1 DIR_SIZEOF
0x0004399C   CALL malloc
0x000439A4       POP  R9

0x000439A8       CMP R1 0
0x000439AC       BEQ opendir_error_close

0x000439B4       MOV R8 R1            ; Save DIR*

    ; Initialize DIR structure
    ; R2 still has fd from open
0x000439B8       STW R9 [R8 + DIR_FD]
0x000439BC       LI  R2 0
0x000439C4       STW R2 [R8 + DIR_OFFSET]

0x000439C8       MOV R1 R8            ; Return DIR*
0x000439CC       B opendir_done

opendir_error_close:
0x000439D4       MOV R1 R9            ; fd is in R9
0x000439D8       SVC SYS_CLOSE
0x000439DC       LI R1 0
0x000439E4       B opendir_done

opendir_error:
0x000439EC       LI R1 0

opendir_done:
0x000439F4       POP R9
0x000439F8       POP R8
0x000439FC       POP LR
0x00043A00       RET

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
0x00043A04       PUSH LR
0x00043A08       PUSH R8
0x00043A0C       PUSH R9

0x00043A10       MOV R8 R1            ; DIR*
0x00043A14       MOV R9 R2            ; User's dirent buffer

    ; Check if DIR pointer is valid
0x00043A18       CMP R8 0
0x00043A1C       BEQ readdir_error

    ; Read one dirent from directory fd using current offset
0x00043A24       LDW R1 [R8 + DIR_FD] ; fd

    ; Use the directory's offset - we need to implement lseek or use
    ; the fact that each read gets one dirent at a time from tarfs
0x00043A28       MOV R2 R9            ; user buffer
0x00043A2C       LI  R3 DIRENT_SIZEOF ; size of one dirent
0x00043A34       SVC SYS_READ
0x00043A38       CMP R1 0
0x00043A3C       BEQ readdir_end      ; EOF
0x00043A44       CMP R1 DIRENT_SIZEOF
0x00043A48       BNE readdir_error    ; Short read or error

    ; Entry read successfully
    ; Update the offset in DIR structure
0x00043A50       LDW R2 [R8 + DIR_OFFSET]
0x00043A54       ADD R2 R2 1
0x00043A58       STW R2 [R8 + DIR_OFFSET]

0x00043A5C       LI R1 1              ; Return success
0x00043A64       B readdir_done

readdir_error:
0x00043A6C       LI R1 -1
0x00043A74       B readdir_done

readdir_end:
0x00043A7C       LI R1 0

readdir_done:
0x00043A84       POP R9
0x00043A88       POP R8
0x00043A8C       POP LR
0x00043A90       RET

;------------------------------------------------------------------------------
; closedir - Close directory stream
;
; IN:  R1 = DIR*
; OUT: R1 = 0 on success, -1 on error
;------------------------------------------------------------------------------
closedir:
0x00043A94       PUSH LR
0x00043A98       PUSH R8

0x00043A9C       MOV R8 R1
0x00043AA0       CMP R8 0
0x00043AA4       BEQ closedir_error

    ; Close the directory fd
0x00043AAC       LDW R1 [R8 + DIR_FD]
0x00043AB0       SVC SYS_CLOSE

    ; Free the DIR structure
0x00043AB4       MOV R1 R8
0x00043AB8   CALL free

0x00043AC0       LI R1 0
0x00043AC8       B closedir_done

closedir_error:
0x00043AD0       LI R1 -1

closedir_done:
0x00043AD8       POP R8
0x00043ADC       POP LR
0x00043AE0       RET

;------------------------------------------------------------------------------
; rewinddir - Reset directory stream to beginning
;
; IN:  R1 = DIR*
;------------------------------------------------------------------------------
rewinddir:
0x00043AE4       CMP R1 0
0x00043AE8       BEQ rewinddir_done

0x00043AF0       LI R2 0
0x00043AF8       STW R2 [R1 + DIR_OFFSET]

    ; Need to seek to beginning of directory
    ; For tarfs, this means closing and reopening, or using lseek
    ; Simple approach: close and reopen
0x00043AFC       PUSH LR
0x00043B00       PUSH R8

0x00043B04       MOV R8 R1
    ; Save the path - we don't have it stored, so this is tricky
    ; In a real implementation, store path in DIR structure

    ; For now, just reset offset and rely on readdir's behavior

0x00043B08       POP R8
0x00043B0C       POP LR

rewinddir_done:
0x00043B10       RET

;------------------------------------------------------------------------------
; dirfd - Get file descriptor from DIR*
;
; IN:  R1 = DIR*
; OUT: R1 = file descriptor, or -1 on error
;------------------------------------------------------------------------------
dirfd:
0x00043B14       CMP R1 0
0x00043B18       BEQ dirfd_error

0x00043B20       LDW R1 [R1 + DIR_FD]
0x00043B24       RET

dirfd_error:
0x00043B28       LI R1 -1
0x00043B30       RET

;------------------------------------------------------------------------------
; Helper: is_dir - Check if a path is a directory
;
; IN:  R1 = path
; OUT: R1 = 1 if directory, 0 if not, -1 on error
;------------------------------------------------------------------------------
is_dir:
0x00043B34       PUSH LR

    ; Try to open as directory
0x00043B38   CALL opendir
0x00043B40       CMP R1 0
0x00043B44       BEQ is_dir_not_dir

    ; It opened as a directory
0x00043B4C       MOV R2 R1            ; Save DIR*
0x00043B50       LI R1 1              ; Return true
0x00043B58   CALL closedir
0x00043B60       B is_dir_done

is_dir_not_dir:
0x00043B68       LI R1 0

is_dir_done:
0x00043B70       POP LR
0x00043B74       RET

;------------------------------------------------------------------------------
; Example usage function - list directory contents (like ls)
; This demonstrates how to use opendir/readdir/closedir
;------------------------------------------------------------------------------
list_directory:
0x00043B78       PUSH LR
0x00043B7C       PUSH R8
0x00043B80       PUSH R9

0x00043B84       MOV R8 R1            ; path

    ; Allocate dirent on stack
0x00043B88       SUB SP SP DIRENT_SIZEOF
0x00043B8C       MOV R9 SP

    ; Open directory
0x00043B90       MOV R1 R8
0x00043B94   CALL opendir
0x00043B9C       CMP R1 0
0x00043BA0       BEQ list_dir_error

0x00043BA8       MOV R8 R1            ; DIR*

list_dir_loop:
0x00043BAC       MOV R1 R8
0x00043BB0       MOV R2 R9
0x00043BB4   CALL readdir
0x00043BBC       CMP R1 0
0x00043BC0       BEQ list_dir_close
0x00043BC8       LI  R2 -1
0x00043BD0       CMP R1 R2
0x00043BD4       BEQ list_dir_error

    ; Print the name
0x00043BDC       ADD R1 R9 DIRENT_NAME
0x00043BE0   CALL puts

    ; If it's a directory, print '/'
0x00043BE8       LDW R2 [R9 + DIRENT_TYPE]
0x00043BEC       CMP R2 DT_DIR
0x00043BF0       BNE list_dir_not_dir

0x00043BF8       LI R1 slash_char
0x00043C00   CALL putchar

list_dir_not_dir:
0x00043C08       LI R1 newline_char
0x00043C10   CALL putchar

0x00043C18       B list_dir_loop

list_dir_close:
0x00043C20       MOV R1 R8
0x00043C24   CALL closedir
0x00043C2C       LI R1 0
0x00043C34       B list_dir_done

list_dir_error:
0x00043C3C       LI R1 -1

list_dir_done:
0x00043C44       ADD SP SP DIRENT_SIZEOF
0x00043C48       POP R9
0x00043C4C       POP R8
0x00043C50       POP LR
0x00043C54       RET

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
0x00043C60       PUSH LR
0x00043C64       PUSH R8
0x00043C68       PUSH R9
0x00043C6C       PUSH R10
0x00043C70       PUSH R11
0x00043C74       PUSH R12

0x00043C78       SUB SP SP 80              ; local frame: 44 + 34 + padding

    ; Save R2..R12 to local array
0x00043C7C       STW R2 [SP + 0]
0x00043C80       STW R3 [SP + 4]
0x00043C84       STW R4 [SP + 8]
0x00043C88       STW R5 [SP + 12]
0x00043C8C       STW R6 [SP + 16]
0x00043C90       STW R7 [SP + 20]
0x00043C94       STW R8 [SP + 24]
0x00043C98       STW R9 [SP + 28]
0x00043C9C       STW R10 [SP + 32]
0x00043CA0       STW R11 [SP + 36]
0x00043CA4       STW R12 [SP + 40]

0x00043CA8       MOV R8 R1                 ; format pointer
0x00043CAC       LI  R9 0                  ; argument index

0x00043CB4       MOV R10 SP                ; base of saved registers
0x00043CB8       ADD R11 SP 44             ; conversion buffer

printf_loop:
0x00043CBC       LDB R1 [R8]     ;read fmt string char
0x00043CC0       CMP R1 0
0x00043CC4       BEQ printf_done

0x00043CCC       CMP R1 37   ;check for '%'
0x00043CD0       BNE printf_normal_char

0x00043CD8       ADD R8 R8 1 ; its a '%', move to next char for specifier
0x00043CDC       LDB R2 [R8]
0x00043CE0       CMP R2 0
0x00043CE4       BEQ printf_done

0x00043CEC       CMP R2 37   ; check for '%%'
0x00043CF0       BEQ printf_percent
0x00043CF8       CMP R2 115  ; check for '%s'
0x00043CFC       BEQ printf_string
0x00043D04       CMP R2 100  ;check for '%d'
0x00043D08       BEQ printf_int
0x00043D10       CMP R2 105  ;check for '%i'
0x00043D14       BEQ printf_int
0x00043D1C       CMP R2 120  ;check for '%x'
0x00043D20       BEQ printf_hex
0x00043D28       CMP R2 99   ;check for '%c'
0x00043D2C       BEQ printf_char
0x00043D34       CMP R2 98   ;check for '%b'
0x00043D38       BEQ printf_bin
0x00043D40       CMP R2 111  ;check for '%o'
0x00043D44       BEQ printf_oct

    ; unknown specifier
0x00043D4C       LI  R1 37   ;unknown specifier, print '%'
0x00043D54   CALL putchar
0x00043D5C       MOV R1 R2   ; print the unknown specifier char
0x00043D60   CALL putchar
0x00043D68       B   printf_continue

printf_normal_char:
0x00043D70   CALL putchar
0x00043D78       B   printf_continue

printf_percent:
0x00043D80       LI  R1 37   ;print '%'
0x00043D88   CALL putchar
0x00043D90       B   printf_continue

;------------------------------------------------------------------------------
; Argument fetch helpers (same as before)
;------------------------------------------------------------------------------
_fetch_arg_r1:
0x00043D98       PUSH LR
0x00043D9C       PUSH R3
0x00043DA0   CALL _get_arg_address
0x00043DA8       LDW R1 [R3]
0x00043DAC       POP R3
0x00043DB0       POP LR
0x00043DB4       RET

_fetch_arg_r2:
0x00043DB8       PUSH LR
0x00043DBC       PUSH R3
0x00043DC0   CALL _get_arg_address
0x00043DC8       LDW R2 [R3]
0x00043DCC       POP R3
0x00043DD0       POP LR
0x00043DD4       RET

_get_arg_address:   ; fetch the address of the next argument based on R9 (arg index)
0x00043DD8       CMP R9 11       ; if arg index >= 11, it's on the stack
0x00043DDC       BLT _arg_in_regs
0x00043DE4       SUB R3 R9 11    ; R3 = number of extra args on stack
0x00043DE8       LI  R4 4
0x00043DF0       MUL R3 R3 R4
0x00043DF4       ADD R3 SP R3    ; R3 = address of first extra arg on stack (not sure if this is correct)
0x00043DF8       ADD R3 R3 104   ; offset to caller's first extra arg 104
                    ;is the size of the local frame (80) + saved registers (44)
0x00043DFC       RET

_arg_in_regs:       ; fetch argument from R2..R12 based on R9
0x00043E00       LI  R4 4
0x00043E08       MUL R3 R9 R4    ; R9 = arg index, (R3 = offset in bytes)
0x00043E0C       ADD R3 R10 R3   ; R3 = address of saved register in local array, R10 = base of saved registers
0x00043E10       RET

;------------------------------------------------------------------------------
; Specifier handlers
;------------------------------------------------------------------------------
printf_string:
0x00043E14   CALL _fetch_arg_r1
0x00043E1C       ADD R9 R9 1
0x00043E20   CALL _print_string
0x00043E28       B   printf_continue

printf_int:
0x00043E30   CALL _fetch_arg_r2

   ; MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
   ; CALL atoi
   ; MOV R2 R1

0x00043E38       ADD R9 R9 1
0x00043E3C       MOV R1 R11          ; r11 is the conversion buffer (on stack)
0x00043E40   CALL _print_number
0x00043E48       B   printf_continue

printf_hex:
0x00043E50   CALL _fetch_arg_r2

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

0x00043E58       ADD R9 R9 1
0x00043E5C       MOV R1 R11          ; r11 is the conversion buffer (on stack) and so on for other conversions helpers..
0x00043E60   CALL _print_hex
0x00043E68       B   printf_continue

printf_char:
    ;CALL _fetch_arg_r1
0x00043E70   CALL _fetch_arg_r2
   ; LDb R1 [R1]         ;get char by its ptr
0x00043E78       ADD R9 R9 1
0x00043E7C       MOV R1 R2           ;get char
0x00043E80   CALL putchar
0x00043E88       B   printf_continue

printf_bin:
0x00043E90   CALL _fetch_arg_r2

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

0x00043E98       ADD R9 R9 1
0x00043E9C       MOV R1 R11
0x00043EA0   CALL _print_bin
0x00043EA8       B   printf_continue

printf_oct:
0x00043EB0   CALL _fetch_arg_r2

  ;  MOV R1 R2           ;convert number from string format cmd to integer (may be singed)
  ;  CALL atoi
  ;  MOV R2 R1

0x00043EB8       ADD R9 R9 1
0x00043EBC       MOV R1 R11
0x00043EC0   CALL _print_oct
0x00043EC8       B   printf_continue

printf_continue:    ;to continue processing format string
0x00043ED0       ADD R8 R8 1
0x00043ED4       B   printf_loop

printf_done:
0x00043EDC       ADD SP SP 80
0x00043EE0       POP R12
0x00043EE4       POP R11
0x00043EE8       POP R10
0x00043EEC       POP R9
0x00043EF0       POP R8
0x00043EF4       POP LR
0x00043EF8       RET

;------------------------------------------------------------------------------
; _print_string - Write a null‑terminated string to stdout (no newline)
;
; Uses the libc `write` wrapper (fd, buffer, len) instead of direct SVC.
;
; IN:  R1 = pointer to string
; OUT: none
;------------------------------------------------------------------------------
_print_string:
0x00043EFC       PUSH LR
0x00043F00       PUSH R8
0x00043F04       PUSH R9
0x00043F08       MOV R8 R1
0x00043F0C   CALL strlen
0x00043F14       MOV R9 R1
0x00043F18       LI  R1 STDOUT_FD
0x00043F20       MOV R2 R8
0x00043F24       MOV R3 R9
0x00043F28   CALL write
0x00043F30       POP R9
0x00043F34       POP R8
0x00043F38       POP LR
0x00043F3C       RET


;------------------------------------------------------------------------------
; _print_number - Format and print a signed integer (uses itoa_dec)
;
; IN:  R1 = destination buffer (must be ≥13 bytes)
;      R2 = signed integer
; OUT: none
;------------------------------------------------------------------------------
_print_number:
0x00043F40       PUSH LR
0x00043F44   CALL itoa_dec
0x00043F4C       MOV R1 R1                 ; R1 still points to buffer start
0x00043F50   CALL _print_string
0x00043F58       POP LR
0x00043F5C       RET

;------------------------------------------------------------------------------
; _print_hex - Format and print an unsigned integer in hex (uses itoa_hex)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------
_print_hex:
0x00043F60       PUSH LR
0x00043F64   CALL itoa_hex
0x00043F6C       MOV R1 R1
0x00043F70   CALL _print_string
0x00043F78       POP LR
0x00043F7C       RET

;------------------------------------------------------------------------------
; _print_hex - Format and print an unsigned integer in hex (uses itoa_hex)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------
_print_bin:
0x00043F80       PUSH LR
0x00043F84   CALL itoa_bin
0x00043F8C       MOV R1 R1
0x00043F90   CALL _print_string
0x00043F98       POP LR
0x00043F9C       RET

;------------------------------------------------------------------------------
; _print_oct - Format and print an unsigned integer in octal (uses itoa_oct)
;
; IN:  R1 = destination buffer (must be ≥9 bytes)
;      R2 = unsigned integer
; OUT: none
;------------------------------------------------------------------------------
_print_oct:
0x00043FA0       PUSH LR
0x00043FA4   CALL itoa_oct
0x00043FAC       MOV R1 R1
0x00043FB0   CALL _print_string
0x00043FB8       POP LR
0x00043FBC       RET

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
0x00043FC6       PUSH LR
0x00043FCA       PUSH R8
0x00043FCE       PUSH R9
0x00043FD2       PUSH R10

0x00043FD6       MOV R8 R1          ; R8 = string
0x00043FDA       LI  R9 0           ; R9 = result
0x00043FE2       LI  R10 0          ; R10 = negative flag

    ; Check '-'
0x00043FEA       LDB R2 [R8]
0x00043FEE       CMP R2 45          ; '-'
0x00043FF2       BNE atoi_loop
0x00043FFA       LI R10 1
0x00044002       ADD R8 R8 1
atoi_loop:
0x00044006       LDB R2 [R8]
    ; end of string
0x0004400A       CMP R2 0
0x0004400E       BEQ atoi_done
    ; only accept '0'..'9'
0x00044016       CMP R2 48       ; '0'
0x0004401A       BLT atoi_done
0x00044022       CMP R2 57       ; '9'
0x00044026       BGT atoi_done

    ; digit = char - '0'
0x0004402E       SUB R2 R2 48

    ; result = result * 10 + digit
0x00044032       LI  R3 10
0x0004403A       MUL R9 R9 R3
0x0004403E       ADD R9 R9 R2
0x00044042       ADD R8 R8 1
0x00044046       B atoi_loop
atoi_done:
0x0004404E       CMP R10 1
0x00044052       BNE atoi_positive
    ; negate NEG =)
0x0004405A       NOT R9 R9
0x0004405E       ADD R9 R9 1
atoi_positive:
0x00044062       MOV R1 R9
0x00044066       POP R10
0x0004406A       POP R9
0x0004406E       POP R8
0x00044072       POP LR
0x00044076       RET

;==============================================================================
; Constants (already defined in libc.inc, but redefined here for clarity)
;==============================================================================
.EQU O_RDONLY,      0

;==============================================================================
; main - Program entry point
; IN:  R1 = argc, R2 = argv
; OUT: R1 = 0 on success, 1 if any directory could not be opened
;==============================================================================
main:
0x0004407A       PUSH LR
0x0004407E       PUSH R6
0x00044082       PUSH R7
0x00044086       PUSH R8
0x0004408A       PUSH R9
0x0004408E       PUSH R10
0x00044092       PUSH R11
0x00044096       PUSH R12

    ; allocate 76-byte buffer on stack for directory entry
0x0004409A       LI  R3 DIRENT_SIZEOF
0x000440A2       SUB SP SP R3
0x000440A6       MOV R12 SP              ; R12 = pointer to struct dirent buffer

0x000440AA       MOV R8 R1               ; R8 = argc
0x000440AE       MOV R9 R2               ; R9 = argv

0x000440B2       CMP R8 2                ; Need at least one argument (argv[1])
0x000440B6       BLT usage



0x000440BE       LI R10 1                ; R10 = current argument index (argv[1])
0x000440C6       LI R6 0                 ; R6 = return code (0 = success)

dir_loop:
0x000440CE       CMP R10 R8              ; if index >= argc, done
0x000440D2       BGE dir_done

    ; Get the path string from argv[index]
0x000440DA       MOV R2 R10
0x000440DE       SHL R2 R2 2
0x000440E2       ADD R2 R9 R2
0x000440E6       LDW R1 [R2]             ; R1 = directory path (e.g., "etc/")
0x000440EA       PUSH R1

    ; Print header: "\n--- Directory: path ---\n"
0x000440EE       LI R1 newline_str
0x000440F6   CALL puts
0x000440FE       LI R1 dir_header_prefix
0x00044106   CALL puts
    ; print the directory name
0x0004410E       MOV R2 R10
0x00044112       SHL R2 R2 2
0x00044116       ADD R2 R9 R2
0x0004411A       LDW R1 [R2]
0x0004411E   CALL puts
0x00044126       LI R1 dir_header_suffix
0x0004412E   CALL puts
0x00044136       LI R1 newline_str
0x0004413E   CALL puts

    ; open directory using opendir wrapper
0x00044146       POP R1                  ; path
0x0004414A   CALL opendir

0x00044152       MOV R11 R1              ; R11 = DIR* handle

0x00044156       CMP R11 0
0x0004415A       BEQ open_failed         ; opendir returns 0 on error

read_dir_loop:
    ; Read next directory entry
0x00044162       MOV R1 R11              ; DIR*
0x00044166       MOV R2 R12              ; pointer to dirent buffer
0x0004416A   CALL readdir
0x00044172       CMP R1 0
0x00044176       BEQ read_done           ; EOF
0x0004417E       LI  R2 -1
0x00044186       CMP R1 R2
0x0004418A       BEQ read_done           ; error

    ; parse the directory entry
0x00044192       LDW R5 [R12 + DIRENT_TYPE]   ; R5 = d_type (DT_REG or DT_DIR)

    ; print filename (null-terminated at R12 + DIRENT_NAME)
0x00044196       ADD R1 R12 DIRENT_NAME
0x0004419A   CALL puts

    ; if directory, print '/'
0x000441A2       CMP R5 DT_DIR
0x000441A6       BNE not_dir_entry
0x000441AE       LI R1 slash_str
0x000441B6   CALL puts
not_dir_entry:

    ; print newline
0x000441BE       LI R1 newline_str
0x000441C6   CALL puts

0x000441CE       B read_dir_loop

read_done:
    ; close directory using closedir wrapper
0x000441D6       MOV R1 R11
0x000441DA   CALL closedir

0x000441E2       ADD R10 R10 1           ; next directory
0x000441E6       B dir_loop

open_failed:
    ; print error message for this directory
0x000441EE       LI R1 error_prefix
0x000441F6   CALL puts
    ; print the directory name
0x000441FE       MOV R2 R10
0x00044202       SHL R2 R2 2
0x00044206       ADD R2 R9 R2
0x0004420A       LDW R1 [R2]
0x0004420E   CALL puts
0x00044216       LI R1 ls_newline_str
0x0004421E   CALL puts

0x00044226       LI R6 1                 ; set return code to error
0x0004422E       ADD R10 R10 1           ; next directory
0x00044232       B dir_loop

dir_done:
    ; free buffer
0x0004423A       LI  R3 DIRENT_SIZEOF
0x00044242       ADD SP SP R3

0x00044246       MOV R1 R6               ; return code
0x0004424A       POP R12
0x0004424E       POP R11
0x00044252       POP R10
0x00044256       POP R9
0x0004425A       POP R8
0x0004425E       POP R7
0x00044262       POP R6
0x00044266       POP LR
0x0004426A       RET

;==============================================================================
; usage - Print usage message and exit
;==============================================================================
usage:
0x0004426E       LI R1 usage_str
0x00044276   CALL puts
0x0004427E       LI R6 1                 ; error
0x00044286       B dir_done

;==============================================================================
; Data Section
;==============================================================================
usage_str:
    .ASCIIZ "usage: ls directory ...\n"
error_prefix:
    .ASCIIZ "ls: cannot open "
dir_header_prefix:
    .ASCIIZ "--- Directory: "
dir_header_suffix:
    .ASCIIZ " ---"
slash_str:
    .ASCIIZ "/"
ls_newline_str:
    .ASCIIZ "\n"

;==============================================================================
; Include the standard libc scaffold
;==============================================================================
; ... (rest of libc.inc goes here, including opendir/readdir/closedir)
