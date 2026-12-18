; ================================================================
; KR32 KERNEL - BOOTSTRAP AND TRAP HANDLERS (C-like macros)
; Converted by tools/convert_to_cmacros.py — original saved as kernelshed.asm.orig
; Use tools/preprocess_cmacros.py to expand and generate real assembly.
; Example: python3 tools/preprocess_cmacros.py kernelshed.asm > kernelshed_pre.asm
; ================================================================

;# ================================================================
;# KR32 ABI v1.0 — REGISTER AND CALLING CONVENTION
;# ================================================================
;#
;# REGISTER ROLES:
;#
;#   R0        = Hardwired ZERO register
;#
;#   R1-R4     = Argument registers (arg0..arg3)
;#               Also used for return values (R1-R4)
;#               Caller-saved / volatile
;#
;#   R5-R11    = General-purpose working registers
;#               Callee-saved / preserved
;#
;#   R12       = General-purpose working register
;#               Callee-saved / preserved
;#
;#   R13       = SP (Stack Pointer)
;#   R14       = FP (Frame Pointer)
;#   R15       = LR (Link Register)
;#
;# CALLING CONVENTION:
;#
;#   1. Arguments 0-3 are passed in R1-R4.
;#   2. Additional arguments are passed on the stack.
;#   3. Return values are returned in R1-R4.
;#   4. R1-R4 may be modified by the callee.
;#   5. R5-R12 must be preserved by the callee.
;#      Save only registers actually modified.
;#   6. SP must be restored before returning.
;#   7. FP must be preserved by the callee.
;#   8. LR must be preserved across nested function calls.
;#      A leaf function need not save LR if it does not overwrite it.
;#   9. Stack grows downward (towards lower addresses).
;#  10. PUSH: SP = SP - 4, then MEM[SP] = value.
;#  11. POP:  value = MEM[SP], then SP = SP + 4.
;#
;# VOLATILE REGISTERS:
;#   R1-R4
;#
;# NON-VOLATILE REGISTERS:
;#   R5-R12, R14
;#
;# SPECIAL:
;#   R0 = ZERO, R13 = SP, R15 = LR
;#
;# ================================================================

#include "errno.inc"

.org 0x0000
B KERNEL_START

; KERNEL NAME LEVEL - "BitFrosty" (Norse small rainbow bridge - introducing BMI) 

.EQU PTE_R,       0x0001    ;RD perm
.EQU PTE_W,       0x0002    ;WR perm
.EQU PTE_X,       0x0004    ;EXEC perm
.EQU PTE_U,       0x0008    ;USER mode only
.EQU PTE_P,       0x0010    ;Privileged mode
.EQU PTE_G,       0x0020    ;G bit - PTE is not flushed when switch happens (OS related) 

.EQU KERNEL_FLAGS,     0x0037    ; P|R|W|X|G, supervisor-only shared mapping  GP-XWR 
.EQU USER_RX,          0x001D    ; P|R|X|U  ;                                 -PUX-R
.EQU USER_RW,          0x001B    ; P|R|W|U  ;                                 -PU-WR ; used for load image to memory in execve
.EQU KERN_USER_RX,     0x003D    ; P|R|X|U|G, shared executable (kernel can   GPUX-R ; fetch user code); not used
.EQU KERNEL_USER_ALL,  0x001F    ; P|R|W|X|U,per-task user executable mapping -PUXWR ;needed for execve kenrel executes loaded code

.EQU PAGE_SIZE,    0x1000
.EQU PAGE_MASK,    0x0FFF
.EQU MAX_APP_SIZE, 0xFFFF   ;64 for userland app code page 

;.EQU TASK0_PTBR,   0x00010000   ; page table at 64KB (one 1 MiB one-level table per address space)
;.EQU TASK1_PTBR,   0x00020000   ; page table at 128KB
;done via alloc down .EQU TASK2_PTBR,   0x00030000   ; page table at 192KB

;need to do via alloc 
;.EQU TASK0_USTACK_PA, 0x00005000 ; physical memory address stack and data when map pages tasks 0,1,2 in memory image
;.EQU TASK1_USTACK_PA, 0x0000B000 ; func page init makes map in page table for every task (0) runs in kernel mode
;.EQU TASK2_USTACK_PA, 0x0000C000

;memory map used for data validation when make syscalls which transfer data b/w kernel and user
.EQU KERNEL_BASE,      0x00000000
.EQU KERNEL_LIMIT,     0x0003DFFF
.EQU KERNEL_STACK_TOP, 0x0003E000

.EQU USER_BASE,        0x0003E000
.EQU USER_LIMIT,       0x0005FFFF

.EQU USER_STACK_VA,    0x0003F000
.EQU USER_STACK_TOP,   0x00040000
.EQU USER_DATA_VA,     0x00042000  ; start of user data page for task (process virtual space) 4 KiB per task (form heap memory)
.EQU USER_CODE_VA,     0x00043000  ; fixed user code VA for execve-loaded user image
; USER_CODE_VA is the per-task user-space entry page for execve programs.
; Each task's active executable is always mapped here when a program is loaded.
; ================================================================
; Program break management
; ================================================================

; Each task gets a data page at USER_DATA_VA (0x6000)
; We manage a per-task heap within this page

.EQU HEAP_START,    USER_DATA_VA + 0x100   ; Start heap after some reserved space
.EQU HEAP_END,      USER_DATA_VA + 0x1000  ; End of data page


.EQU KBUFFER_SIZE,   256

.EQU UARTDEV_RX_QUEUE, 0
.EQU UARTDEV_TX_QUEUE, 4
.EQU UARTDEV_MMIO,     8
.EQU UARTDEV_SIZE,     12

.EQU STDIN_FD,       0
.EQU STDOUT_FD,      1
.EQU STDERR_FD,      2


.EQU CONSOLE_INPUT_LEN, 5

; =============================================================
; FILE struc - current with inodes
; =============================================================

.EQU FD_FLAG_READ,    1
.EQU FD_FLAG_WRITE,   2


;FILE struc uses inode
.EQU FILE_INODE,    0
.EQU FILE_OFFSET,   4
.EQU FILE_FLAGS,    8
.EQU FILE_REFCNT,   12          ;for dup
.EQU FILE_SIZE,     16

; ================================================================
; Time structure for user space
; ================================================================

.EQU TIMEVAL_SEC,   0
.EQU TIMEVAL_USEC,  4
.EQU TIMEVAL_SIZE,  8


; ==================================================
; VFS inode table struc
; ==================================================

; ==================================================
; inode struc
; ==================================================

.EQU INODE_OPS,      0
.EQU INODE_PRIVATE,  4
.EQU INODE_TYPE,     8
.EQU INODE_SIZE,    12
.EQU INODE_REFCNT,  16

.EQU INODE_SIZEOF,  20

; ================================================================
; Dirent structure for readdir (matches userspace)
; ================================================================
.EQU DT_REG,        1          ; regular file
.EQU DT_DIR,        2          ; directory

.EQU DIRENT_INODE,  0          ; uint32_t d_ino  (dummy inode)
.EQU DIRENT_SIZE,   4          ; uint32_t d_size (file size in bytes)
.EQU DIRENT_TYPE,   8          ; uint32_t d_type (DT_REG, DT_DIR)
.EQU DIRENT_NAME,   12         ; char     d_name[64]
.EQU DIRENT_NAME_LEN, 64
.EQU DIRENT_SIZEOF, 76         



; KBUFFER for kernel<->user data transfer, one per task, mapped into each address space at 0x1000-0x1FFF 
; for easy access by copy routines and device drivers. Each task has a separate KBUFFER_WR and KBUFFER_RD
; to avoid shared state and synchronization issues.      

.org 0x1000
;======================================================================================================
;
; --TASK 0 -------System idle task, runs on kernel space with kernel privs, when no other task is ready. 
; Should never exit.
;
;======================================================================================================
idle_task:
    LI R1 0
    ENABLEINT

idle_loop:
    ADD R1 R1 1
    

    ;DEBUG 10
    B idle_loop

nsfs_bootstrap_ns0:
    PUSH LR
    ;------------------------------------------------------
    ; Bootstrap the mutable root layout in namespace 0.
    ; This keeps NS0 usable for runtime data while leaving the
    ; read-only tarfs tree in place.
    ;
    ; R1 = opcode
    ; R2 = payload pointer
    ; R3 = payload length
    ; R4 = namespace

    MOV R1 NS_DELETE
    LI R2 0x00000000
    MOV R3 R2
    MOV R4 R2
    CALL bmi_call

    MOV R1 NS_CREATE
    LI R2 0x00000000
    MOV R3 R2
    MOV R4 R2
    CALL bmi_call

    MOV R1 DIR_CREATE
    LI R2 nsfs_tmp_dir
    LI R3 4
    LI R4 0
    CALL bmi_call

    MOV R1 DIR_CREATE
    LI R2 nsfs_var_dir
    LI R3 4
    LI R4 0
    CALL bmi_call

    MOV R1 DIR_CREATE
    LI R2 nsfs_var_tmp_dir
    LI R3 8
    LI R4 0
    CALL bmi_call

    MOV R1 DIR_CREATE
    LI R2 nsfs_var_run_dir
    LI R3 8
    LI R4 0
    CALL bmi_call

    MOV R1 DIR_CREATE
    LI R2 nsfs_home_dir
    LI R3 5
    LI R4 0
    CALL bmi_call

    POP LR
    RET

nsfs_tmp_dir:
    .asciiz "/tmp"

nsfs_var_dir:
    .asciiz "/var"

nsfs_var_tmp_dir:
    .asciiz "/var/tmp"

nsfs_var_run_dir:
    .asciiz "/var/run"

nsfs_home_dir:
    .asciiz "/home"

.org 0x2000

; ================================================================
; KERNEL CODE (starts at 0x2000)
; ================================================================
; Do not use `func` here: its prologue pushes FP before SP is initialized.
KERNEL_START:
        LI SP KERNEL_STACK_TOP
        MOV FP SP

        ; Initialize unified IDT (all traps go to trap_entry)
        call init_idt

        ; Initialize Page Tables
        ; check memory_map.txt for current layout
        call init_page_tables

        ; Init_task_scheduler (hard-coded)
        call init_scheduler

        ; Initialize MMIO devices (PIC, PIT, UART)
        call init_mmio_devices

        ; Bootstrap the writable namespace root once during boot so the
        ; host log shows the initial NS0 layout before user init starts.
        call nsfs_bootstrap_ns0
        LI R1 NSFS_DEFAULT_NS
        call nsfs_refresh_index

        ;init console mutex
        call init_console_mutex 

        ; Mount the built-in read-only TAR archive and show its index.
        LI R1 tarfs_start
        LI R2 tarfs_end
        SUB R2 R2 R1
        call tarfs_init
        call tarfs_dump_index
        call tarfs_dump_dir_index


        ;test read dirs from tarfs probably needs to be removed later
        LI R1 etc_path
        call tarfs_readdir1

        LI R1 bin_path
        call tarfs_readdir1

        ; Activate the first dynamically created address space before
        ; enabling translation and restoring its initial trapframe.
        LI R1 tasks
        LDW R2 [R1 + TASK_PTBR]
        SETPTBR R2
        LDW SP [R1 + TASK_KSP]

        ; Enable MMU and interrupts
        call enable_vm

        ; Start first task through the same trapframe restore path used
        ; by preemptive switches.
        ; jump to task0 entry point (0x5000) through the same trap restore 
        B trap_restore

; ================================================================
; Initialize console mutex at boot time
; ================================================================

init_console_mutex:
    PUSH LR
    LI R1 console_mutex
    BL mutex_init
    POP LR
    RET

; ================================================================
; Initialize IDT - ALL TRAPS GO TO ONE ENTRY
; ================================================================

init_idt:
    LI R1 0x00200000           ; IDT base physical address
    
    ; Only entry 0 matters - all traps go here
    LI R2 trap_entry
    STW R2 [R1]                ; IDT[0] = trap_entry
    
    ; Optional: fill other entries with same handler for safety
    LI R2 trap_entry
    STW R2 [R1+4]                ; IDT[1]
    STW R2 [R1+8]                ; IDT[2]
    STW R2 [R1+12]               ; IDT[3]
    STW R2 [R1+24]               ; IDT[6]
    STW R2 [R1+64]               ; IDT[16]
    ; set IDT root register 
    SETIDTR R1
    RET


; ================================================================
; Initialize Page Tables
; ================================================================

init_page_tables0:
    PUSH LR

    ; Page tables are created by task_create. Boot only initializes the
    ; physical-page allocator before the scheduler starts allocating tasks.
    LI R1 page_bitmap
    LI R3 16
    BL mem_zero

    POP LR
    RET

; ================================================================
; Initialize Page Tables
; used in Memory manager for user space  
; ================================================================

init_page_tables:
    PUSH LR
    ; Clear the refcount array
    LI R1 page_refcounts
    LI R3 MAX_PHYS_PAGES          ; 128 bytes = 128 pages: 1 byte for ea page (4k)
    BL mem_zero                   ; 0 - free, 1 - allocated
    POP LR
    RET

; ================================================================
; Map common kernel pages into the given page table 
; (PTBR in R1)
; ================================================================

map_common_kernel:
    PUSH LR
    PUSH R12

    ;====================================================
    ; Kernel code and static data from boot.
    ;====================================================
    LI R12 0x00000000       ;pages 0 - boot (0000)
    LI R7  0x00015000       ;till 21 - last kernel (14FFF)

map_common_kernel_loop:
    CMP R12 R7
    BGE map_common_kernel_done
    MOV R2 R12
    MOV R3 R12
    LI R4 KERNEL_FLAGS
    BL map_page
    LI R6 PAGE_SIZE
    ADD R12 R12 R6
    B map_common_kernel_loop
map_common_kernel_done:

    ;====================================
    ; BMI buffers + reg base
    ;====================================

    LI R2 0x00015000      ; page for BMI buffers for NSFS (write) - 4K each
    LI R3 0x00015000
    LI R4 KERNEL_FLAGS
    BL map_page

    LI R2 0x00016000      ; page for BMI buffers for NSFS (read) - 4K each
    LI R3 0x00016000
    LI R4 KERNEL_FLAGS
    BL map_page

    LI R2 0x00017000      ; page for MMIO BMI_REG_BASE Map for NSFS  - 4K each
    LI R3 0x00017000
    LI R4 KERNEL_FLAGS
    BL map_page

    ; Map MMIO pages (UART, Timer/PIT, and PIC) into kernel address space
    LI R2 0x00100000      ; UART physical and virtual base
    LI R3 0x00100000
    LI R4 KERNEL_FLAGS
    BL map_page

    LI R2 0x00101000      ; PIT physical and virtual base
    LI R3 0x00101000
    LI R4 KERNEL_FLAGS
    BL map_page

    LI R2 0x00102000      ; PIC physical and virtual base
    LI R3 0x00102000
    LI R4 KERNEL_FLAGS
    BL map_page

    ; Dynamically allocated page tables, kernel stacks, fd tables and
    ; kernel buffers are addressed by their physical address in kernel
    ; code. Keep the complete allocator pool identity-mapped and
    ; supervisor-only in every address space.
    LI R12 PAGE_ALLOC_BASE
    LI R7 PAGE_ALLOC_END
map_common_dynamic_loop:
    CMP R12 R7
    BGE map_common_dynamic_done
    MOV R2 R12
    MOV R3 R12
    LI R4 KERNEL_FLAGS
    BL map_page
    LI R6 PAGE_SIZE
    ADD R12 R12 R6
    B map_common_dynamic_loop
map_common_dynamic_done:

    ;===================================
    ; map static tarfs image to kernel
    ;===================================

    LI R12 tarfs_start
    LI R7  tarfs_end
    ; tarfs_end is exclusive and may fall inside its last page. Round up so
    ; every byte in the embedded archive remains mapped for TARFS reads.
    LI R6 PAGE_MASK
    ADD R7 R7 R6
    SHR R7 R7 12
    SHL R7 R7 12
map_tarfs_loop:
    CMP R12 R7
    BGE map_tarfs_done
    MOV R2 R12
    MOV R3 R12
    LI R4 KERNEL_FLAGS
    BL map_page
    LI R6 PAGE_SIZE
    ADD R12 R12 R6
    B map_tarfs_loop
map_tarfs_done:

    POP R12
    POP LR
    RET

;================================================================
; Map a single page: VA in R2, PA in R3, flags in R4
;================================================================

map_page:
    ; R1=PTBR, R2=VA, R3=PA, R4=flags. The PTE format stores the physical
    ; page base in bits [31:12] and KR32 permission bits in [11:0].
    PUSH R5
    PUSH R6
    SHR R5 R2 12               ; VPN
    SHL R5 R5 2                ; page-table byte offset
    OR R6 R3 R4                ; PTE = PA page base | flags
    STW R6 [R1 + R5]           ; store PTE in page-table: ptbr + offset
    POP R6
    POP R5
    RET

;================================================================
; Map a single page real-time : R1 PTBR, VA in R2, PA in R3, flags in R4
;================================================================

map_page_rt:
    ; Runtime page-table update. Same ABI as map_page, but also invalidates
    ; the cached translation for R2 so permission changes take effect now.
    ; The PTE format stores the physical
    ; page base in bits [31:12] and KR32 permission bits in [11:0].
    PUSH R5
    PUSH R6
    SHR R5 R2 12               ; VPN
    SHL R5 R5 2                ; page-table byte offset
    OR R6 R3 R4                ; PTE = PA page base | flags
    STW R6 [R1 + R5]           ; store PTE in page-table: ptbr + offset 
    INVLPG R2                  ; Invalidate /flush tlb cache 
    POP R6
    POP R5
    RET

; ================================================================
; Initialize MMIO devices (PIC, PIT, UART)
; ================================================================

init_mmio_devices:
    ; ----------------------------------------------------
    ; Setup MMIO PIC: Enable IRQ 0 (timer) and IRQ 1 (uart)
    ; ----------------------------------------------------
    LI R1 0x00102000
    LI R2 3                 ; IRQ 0 = bit 0, IRQ 1 = bit 1, so mask = 0b11 = 3 to enable both
    STW R2 [R1 + 0]         ; PIC_MASK = 3 (INT 0 & 1 enabled)

    ; ----------------------------------------------------
    ; Setup MMIO PIT: Set period to 2000 ms and enable ticks
    ; ----------------------------------------------------
    LI R1 0x00101000
    LI R2 2000
    STW R2 [R1 + 0]         ; PIT_PERIOD = 2000 ms
    LI R2 3                 ; PIT_ENABLE = bit 0, INT_ENABLE = bit 1, so mask = 0b11 = 3 to enable both 
    STW R2 [R1 + 4]         ; PIT_CTRL = 3 (PIT_ENABLE | INT_ENABLE)

    ; ----------------------------------------------------
    ; Setup MMIO UART: Enable RX/TX interrupts
    ; ----------------------------------------------------
    LI R1 0x00100000
    LI R2 3                 ; UART_RX_INT_ENABLE = bit 0, UART_TX_INT_ENABLE = bit 1, so mask = 0b11 = 3 to enable both
    STW R2 [R1 + 8]         ; UART_CTRL = 3 (RX_INT_ENABLE | TX_INT_ENABLE)

    RET

; ================================================================
; Enable MMU and Interrupts
; ================================================================
enable_vm:
    ENABLEMMU               ;enable MMU with current PTBR (set in init_page_tables)
    ; Interrupts are enabled by SRET from the first task trapframe.
    ; Keeping them disabled during boot avoids taking an IRQ before
    ; SSCRATCH contains a valid per-task kernel stack pointer.
    ;ENABLEINT
    ;DEBUG
    RET


; ================================================================
; UNIFIED TRAP ENTRY POINT (all traps and interrupts go here)
; ================================================================
trap_entry:
    ; Switch from interrupted task stack to this task's kernel stack.
    ; Before: SP=user/task stack, SSCRATCH=kernel stack top.
    ; After:  SP=kernel stack, SSCRATCH=interrupted task SP.
    ; so sp = u-sp, sscratch=k-sp => sp=k-sp, scratch=u-sp
    ;
    CSRRW SP SSCRATCH SP

    ; Save interrupted GPR state on the kernel stack. SP itself is
    ; saved explicitly below from SSCRATCH, because SP now points to
    ; the kernel trapframe rather than the interrupted task stack.
    PUSH R1
    PUSH R2
    PUSH R3
    PUSH R4
    PUSH R5
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12
    PUSH R14
    PUSH R15

    ; Save interrupted task SP plus privileged trap state.
    CSRR R1 SSCRATCH
    PUSH R1
    CSRR R1 SEPC
    PUSH R1
    CSRR R1 SFLAGS
    PUSH R1
    CSRR R1 SSTATUS
    PUSH R1
    CSRR R1 SCAUSE
    PUSH R1
    CSRR R1 STVAL
    PUSH R1

    ; Dispatch based on scause.
    CSRR R1 SCAUSE
    CMP R1 0
    BEQ handle_divide_zero
    
    CMP R1 1
    BEQ handle_invalid_instr
    
    CMP R1 2
    BEQ handle_page_fault
    
    CMP R1 3
    BEQ handle_syscall
    
    CMP R1 6
    BEQ handle_debug
    
    CMP R1 16
    BEQ handle_irq
    
    ; Unknown cause - halt
    HLT

handle_divide_zero:
    ; TODO: handle divide by zero
    
    DEBUG 1
    B trap_restore

handle_invalid_instr:
    ; TODO: handle invalid instruction
    
    B trap_restore

handle_page_fault:
    ; R2 contains fault address
    ; TODO: handle page fault
    HLT
    
    B trap_restore

handle_syscall:
    ;=================================================================
    ; STVAL contains the SVC immediate. User arguments are saved in the
    ; trapframe at TF_R1..TF_R4, and the return value is written to TF_R1.
    ; so essentially args get passed using stackframe very similar when we do usual bl call
    ; except that here is interrupt logic and special instructions applied
    ; so SVC is a special BL to OS call -)
    ;=================================================================

    CSRR R2 STVAL

    CMP R2 SYS_COUNT
    BGE syscall_unknown

    LI R3 syscall_table         ;compute entry by SVC x number and execute call function call on address on R5
    SHL R4 R2 2
    LDW R5 [R3 + R4]
    JR R5

syscall_unknown:
;================================================================
; For unknown syscalls, return an errno in R1 and restore.
;================================================================

    LI R1 ERR_NOSYS
    STW R1 [SP + TF_R1]
    B trap_restore

;================================================================
; SYSCALL HANDLERS  
;================================================================

syscall_table:
    .WORD syscall_yield         ; SVC 0
    .WORD syscall_exit          ; SVC 1
    .WORD syscall_getpid        ; SVC 2
    .WORD syscall_debug         ; SVC 3
    .WORD syscall_write         ; SVC 4
    .WORD syscall_read          ; SVC 5
    .WORD syscall_open          ; SVC 6
    .WORD syscall_close         ; SVC 7
    .WORD syscall_pipe          ; SVC 8
    .WORD syscall_dup           ; SVC 9
    .WORD syscall_gettime       ; SVC 10
    .WORD syscall_brk           ; SVC 11  
    .WORD syscall_sbrk          ; SVC 12  
    .WORD syscall_execve        ; SVC 13  
    .WORD syscall_fork          ; SVC 14
    .WORD syscall_sleep         ; SVC 15
    .WORD syscall_waitpid       ; SVC 16
    .WORD syscall_mkdir         ; SVC 17
    .WORD syscall_rmdir         ; SVC 18
    .WORD syscall_unlink        ; SVC 19
    .WORD syscall_dup2          ; SVC 20
    .WORD syscall_kill          ; SVC 21
    .WORD syscall_getprocs      ; SVC 22
    
    

syscall_execve1:
    ;================================================================
    ; execve(path, argv, envp)
    ; R1 = user path
    ; R2 = user argv (NULL-terminated vector of user string pointers)
    ; R3 = user envp (ignored for now)
    ;
    ; Overview:
    ; 1) copy pathname from user space into kernel buffer
    ; 2) lookup the file in TARFS/VFS and verify it is an executable file
    ; 3) allocate a new code page and map it RW at USER_CODE_VA
    ; 4) zero the task's data page and load the file content into the code page (USER_CODE_VA 0x43000)
    ; 5) commit the new task state: PC=user_code_va, USP=USER_STACK_TOP, program break reset
    ; 6) remap the code page read-only map page to code page and free any previous exec page
    ; 7) process argc argv by copy em out of order so they fit perfectly on top of user stack frame 
    ; of the new task
    ; 8) restore the trapframe to begin executing the new program
    ;
    ; On success this does not return to the caller; the current task continues
    ; with a freshly-loaded user image at USER_CODE_VA. On failure it returns
    ; errno in R1 through the normal trap_restore path.
    ;================================================================

    LDW R8 [SP + TF_R1]        ; user path pointer
    LDW R9 [SP + TF_R2]        ; user argv pointer
    PUSH R9

    MOV R1 R8
    BL copy_path_from_user
    CMP R1 0
    BEQ execve_badfault

    MOV R12 R1                ; kernel pointer to copied pathname

    MOV R1 R12
    BL vfs_lookup             ; lookup inode for the file 
    CMP R1 0
    BEQ execve_noent

    MOV R9 R1                 ; inode*
    LDW R1 [R9 + INODE_TYPE]
    LI R2 INODE_DIR
    CMP R1 R2
    BEQ execve_noexec           ; if the inode is a directory, we cannot execute it

    LDW R3 [R9 + INODE_SIZE]
    LI R4 PAGE_SIZE         ; 4096 bytes
    CMP R3 R4
    BGT execve_noexec       ; if the inode size is greater than a page, we cannot execute it

    BL file_alloc
    CMP R1 0
    BEQ execve_nomem         ; if we cannot allocate a file for this inode, return error

    MOV R10 R1                ; file*
    MOV R1 R10
    MOV R2 R9
    LI R3 FD_FLAG_READ
    BL file_init            ; initialize the file structure for reading the executable  

    BL page_alloc           ; allocate a new page for the executable code of execve program
    CMP R1 0
    BEQ execve_noexec_file

    MOV R11 R1                ; new code page PA for execve program

    GET_CURR_TASK_IDX R4    ; get current task index
    GET_TASK_PTR R5, R4

    TASK_GET_CODE_PAGE R12, R5 ; preserve old exec code page PA for rollback / cleanup
    TASK_GET_PTBR R1, R5       ; R1 = PTBR of current task
    LI R2 USER_CODE_VA         ; R2 = code page VA for execve program
    MOV R3 R11                 ; R3 = code page PA for execve program
    LI R4 USER_RW              ; R4 = temporary RW permissions so we can load the page
    BL map_page_rt             ; runtime map executable page RW at USER_CODE_VA for loading

    TASK_GET_DATA_PAGE R1, R5  ; get data page PA for current task
    CMP R1 0
    BEQ execve_data_ok         ; if the task has no data page, skip clearing it
    LI R3 PAGE_SIZE
    BL mem_zero                ; zero the current task data page before execve starts

execve_data_ok:

    MOV R1 R10              ; file* of execve program
    LI R2 USER_CODE_VA      ; VA of code page for execve program
    LI R3 PAGE_SIZE         ; size of code page for execve program
    BL file_read            ; load executable into USER_CODE_VA
    CMP R1 0
    BLT execve_read_fail    ; if read fails, restore old exec code page and return error

    MOV R1 R10              ; file* of execve program
    BL file_put             ; release file resources after successful load

    GET_CURR_TASK_IDX R4    ; this was real mistake here! I forgot to retore current task ptr
    GET_TASK_PTR R5, R4     ; reload task ptr after calls that may clobber caller-saved R5
                            ; we also added INVLPG - for good! - history comments
    ; commit new exec state after successful file load
    LI R1 USER_CODE_VA
    TASK_SET_PC R5, R1              ; start execution at USER_CODE_VA
    TASK_SET_CODE_PAGE R5, R11      ; remember physical page backing this user code
    LI R1 USER_STACK_TOP
    TASK_SET_USP R5, R1             ; reset user stack pointer
    LI R1 HEAP_START
    TASK_SET_BREAK R5, R1           ; reset program break into the task's data page

    ; Remap the new code page read-only before handing control over
    TASK_GET_PTBR R1, R5            ; get PTBR of current task
    LI R2 USER_CODE_VA              ; VA of code page for execve program
    MOV R3 R11                      ; PA of code page for execve program
    LI R4 KERNEL_USER_ALL
    BL map_page_rt                  ; switch the new code page from RW to RX

    CMP R12 0                       ; R12 = old code page PA for execve program from task metadata
    BEQ execve_commit_done          ; if no previous code page, skip freeing it
    MOV R1 R12
    BL page_put                    ; free the old exec code page now that the new one is committed

execve_commit_done:
    ; Build a fresh Unix-style initial stack:
    ;   [argc][argv pointers...][NULL][string data...]
    ; The new program can read argc/argv from the stack, and we also mirror
    ; argc/argv into R1/R2 for convenience.

    POP R4                         ; remember argv ptr from start of syscall_execve
    LI R6 0                        ; R6 = argc counter
    
    ; Step 1: Count argc - walk on argv ptrs count argc till  we find NULL check above
    MOV R7 R4
execve_argv_count_loop:
    CMP R7 0
    BEQ execve_argv_count_done
    LDW R8 [R7]
    CMP R8 0
    BEQ execve_argv_count_done
    
    CMP R6 16                      ;MAX argc count
    BGE execve_badfault
    
    ADD R6 R6 1
    ADD R7 R7 4
    B execve_argv_count_loop

execve_argv_count_done:
    ; Now we know argc = R6, argv = R4

    ;=============================================================
    ; Build initial user stack
    ;
    ; Stack layout after exec:
    ;
    ;   USER_STACK_TOP
    ;        |
    ;        |  copied strings ptrs!!! we dont toch actual strings et-al and ptrs!!!
    ;        |
    ;        |  argv[argc] = NULL
    ;        |  argv[argc-1]
    ;        |  ...
    ;        |  argv[0]
    ;        |  argc
    ;        +---------------------> initial user SP
    ;
    ; On entry:
    ;   R4 = source argv[]
    ;   R6 = argc
    ;
    ; On exit:
    ;   R1 = argc
    ;   R2 = argv
    ;   USP points at argc
    ;=============================================================

    ;-------------------------------------------------------------
    ; Start copying strings from top of user stack downward.
    ; R5 = current string cursor
    ;-------------------------------------------------------------
    LI  R5 USER_STACK_TOP

    ;-------------------------------------------------------------
    ; Temporary kernel array for argv pointers.
    ; argv_tmp[16]
    ;-------------------------------------------------------------
    LI  R11 execve_tmp_argv

    ;-------------------------------------------------------------
    ; Copy strings in reverse order so they naturally pack downward.
    ;-------------------------------------------------------------
    MOV R7 R6
    SUB R7 R7 1             ; [argc]-1

execve_copy_reverse:        ; R7(i) = (argc-1 ... 0) 
    LI  R8 -1
    CMP R7 R8
    BEQ execve_strings_done

    ; source string = argv[i] starting from last arg string
    MOV R8 R7
    SHL R8 R8 2             ;R7(i)*4+argv ptr => R9(&argv[i]) 
    ADD R9 R4 R8
    LDW R10 [R9]            ;get string ptr from last argv[argc-1] (in first iteration)

    ;-------------------------------------------------------------
    ; strlen()
    ; R12 = length including terminating NUL
    ;-------------------------------------------------------------
    LI R12 0                ;str len ctr - compute this argv string len (+ 0)

execve_strlen:

    LDB R2 [R10 + R12]
    ADD R12 R12 1
    CMP R2 0
    BNE execve_strlen

    ; reserve space - on user stack top this argv string destination 

    SUB R5 R5 R12               ; R5 dest addres argv string copy to gets updated by lenght of each string
                                ; to be copied to tmp 

    ; remember destination pointer
    MOV R8 R7
    SHL R8 R8 2                 ;R7 argv string number in argv array
    ADD R9 R11 R8               ;r9=&temp argv[i]  which is = R7(i)*4+&temp argv[] array storage
    STW R5 [R9]                 ;R5->[R9] string pointer on user stack

    ; memcpy()
    LI R8 0

execve_copy_string:             ; first copy strings ptrs from (argv array) to temp storage 
                                ; from last string to first - opposite order
    LDB R2 [R10 + R8]           ; R10 execv argv &string[i]  (last to first)
    STB R2 [R5 + R8]            ; R5 same in tmp

    CMP R2 0
    BEQ execve_copy_done

    ADD R8 R8 1                 ; to next char in string
    B execve_copy_string

execve_copy_done:

    SUB R7 R7 1                 ; to copy next string
    B execve_copy_reverse

execve_strings_done:            ;copy argv strings array to temp storage in opposite order is done

    ;-------------------------------------------------------------
    ; Reserve space for:
    ;
    ; argc
    ; argv[0..argc-1] - already updated R5 while copy str + argc(word)+null(word)
    ; NULL
    ;
    ; stack_words = argc + 2
    ;-------------------------------------------------------------
    MOV R7 R6
    ADD R7 R7 2

    MOV R8 R7
    SHL R8 R8 2 

    SUB R5 R5 R8            ;update R5 by stack words

    ;-------------------------------------------------------------
    ; R5 now becomes initial user stack pointer.
    ;-------------------------------------------------------------

    STW R6 [R5]             ; put argc to user stack see picture above (Reserve space for:)

    ADD R9 R5 4             ; R9 - move 'writing head' to next element argv in user stack
                            ; R5 - initial user stack pointer
    ;-------------------------------------------------------------
    ; argv data copied. now - Copy argv pointers
    ;-------------------------------------------------------------
    LI R7 0

execve_copy_argv:

    CMP R7 R6
    BEQ execve_copy_argv_done
    
    MOV R8 R7
    SHL R8 R8 2              ; R7 argv index

    LDW R12 [R11 + R8]       ; we copy stings pointers here (not actual strings!)
                             ; R11 - &execve_tmp_argv
    STW R12 [R9 + R8]        ; R9 - write head on user stack

    ADD R7 R7 1
    B execve_copy_argv

execve_copy_argv_done:

    ; argv[argc] = NULL
    MOV R8 R6
    SHL R8 R8 2
    ADD R10 R9 R8

    LI R12 0
    STW R12 [R10]               ; write NuLL - finish form user stack frame (arguments part!)

    ;-------------------------------------------------------------
    ; Prepare trapframe for new process.
    ;-------------------------------------------------------------

    STW R6 [SP + TF_R1]      ; argc

    MOV R1 R9
    STW R1 [SP + TF_R2]      ; argv

    LI R1 0
    STW R1 [SP + TF_R3]      ; envp

    STW R5 [SP + TF_USP]     ; initial user SP

    ; Prepare a fresh user register state for the new program.
    LI R1 0
    STW R1 [SP + TF_R4]
    STW R1 [SP + TF_R5]
    STW R1 [SP + TF_R6]
    STW R1 [SP + TF_R7]
    STW R1 [SP + TF_R8]
    STW R1 [SP + TF_R9]
    STW R1 [SP + TF_R10]
    STW R1 [SP + TF_R11]
    STW R1 [SP + TF_R12]
    LI R1   USER_CODE_VA               ; user execve program entry point
    STW R1 [SP + TF_SEPC]              ; set SEPC to the new program entry point

    B trap_restore                     ; restore kernel trapframe and start user execution at user_code_va

; as it should be clear 
; if fail occured we rollback depending at what stage fail occured and free used resources
; then we exit back to child process with fail exit code
execve_read_fail:
    MOV R1 R11
    BL page_put                    ; put-free the failed new code page

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4           ; reload task ptr before restoring USER_CODE_VA mapping

    CMP R12 0
    BEQ execve_restore_no_prev
    TASK_GET_PTBR R1, R5
    LI R2 USER_CODE_VA
    MOV R3 R12
    LI R4 USER_RX
    BL map_page_rt                ; restore previous exec page mapping at USER_CODE_VA
    MOV R1 R12
    TASK_SET_CODE_PAGE R5, R12    ; restore previous exec code page pointer
    B execve_restore_done

execve_restore_no_prev:
    TASK_GET_PTBR R1, R5
    LI R2 USER_CODE_VA
    LI R3 0
    LI R4 0
    BL map_page_rt                ; unmap USER_CODE_VA if there was no previous code page
    LI R1 0
    TASK_SET_CODE_PAGE R5, R1

execve_restore_done:
    MOV R1 R10
    BL file_put

    POP R1                      ;save stack
    LI R1 ERR_NOEXEC
    STW R1 [SP + TF_R1]
    B trap_restore

execve_nomem_file:
    MOV R1 R10
    BL file_put

    POP R1
    LI R1 ERR_NOMEM
    STW R1 [SP + TF_R1]
    B trap_restore

execve_nomem:
    POP R1
    LI R1 ERR_NOMEM
    STW R1 [SP + TF_R1]
    B trap_restore

execve_noexec_file:

    MOV R1 R10
    BL file_put
execve_noexec:
    POP R1
    LI R1 ERR_NOEXEC
    STW R1 [SP + TF_R1]
    B trap_restore

execve_noent:
    POP R1
    LI R1 ERR_NOENT
    STW R1 [SP + TF_R1]
    B trap_restore

execve_badfault:
    POP R1
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    B trap_restore

;-------------------------------------------------------------
; Temporary argv pointer storage during execve
; Supports up to 16 arguments.
;-------------------------------------------------------------
execve_tmp_argv:
    .SPACE 64        ; up to 16 × 4-byte argv pointers

;=============================================================
; exec temporary workspace
;=============================================================

.EQU EXEC_MAX_ARGS,      16      
.EQU EXEC_MAX_PATH,           128
.EQU EXEC_MAX_STRINGS,        512
;store pathname
exec_path:
    .SPACE EXEC_MAX_PATH
;store arg count
exec_argc:
    .WORD 0
;store offsets in exec_strings - starting string indexes (not ptrs) 
exec_argv_offsets:          ; eg 0,8
    .SPACE EXEC_MAX_ARGS * 4
;offset after last string - length (bytes) of blob exec_string
exec_strings_used:  ; eg 13
    .WORD 0
;strings\0args\0
exec_strings:
    .SPACE EXEC_MAX_STRINGS

;=============================================================
; exec stack image workspace
;=============================================================
;exec_stack_image->
;+----------------+
;| argc           |
;| argv[0]        |
;| argv[1]        |
;| ...            |
;| NULL           |
;| strings...     |
;+----------------+
;exec_stack_used (len)

;max stack image 
.EQU EXEC_STACK_SIZE,    1024

exec_stack_image:
    .SPACE EXEC_STACK_SIZE

exec_stack_used:
    .WORD 0

;============================================
; better execve
;============================================

syscall_execve:
    ;================================================================
    ; execve(path, argv, envp)
    ; R1 = user path
    ; R2 = user argv (NULL-terminated vector of user string pointers)
    ; R3 = user envp (ignored for now)
    ; + added multipage code support
    ; overview and why its better then previous what serous obstacles it is able to overcome

    LDW R8 [SP + TF_R1]        ; user path pointer
    LDW R9 [SP + TF_R2]        ; user argv pointer
    MOV R11 R9                 ; save to R11

    LI  R1 exec_path
    MOV R2 R8
    LI  R3 EXEC_MAX_PATH
    BL copy_user_string        ;copy path string to ws 
    CMP R1 0
    BEQ execve_badfault

    ;init execve ws
    LI R1 exec_argc
    LI R2 0
    STW R2 [R1]

    ;count argc 

    MOV R8 R9               ; user argv
    LI  R6 0                ; argc
;count ptrs in array of ptrs argv till 0 -null end
argc_loop:
    CMP R8 0                ;if no argv 0-null
    BEQ argc_done
    LDW R3 [R8]
    CMP R3 0                ;if end
    BEQ argc_done
    CMP R6 EXEC_MAX_ARGS    ;if too much MAX argc count
    BGE exec_badfault
    ADD R6 R6 1
    ADD R8 R8 4
    B argc_loop
argc_done:
    LI R1 exec_argc         ;store it to ws
    STW R6 [R1]

    MOV R9 R6               ;R9 argc R11 user argv pointer
    MOV R8 R11
    BL  copy_argv_strings   ;fill arrays in ws from argvs
    CMP R1 0
    BNE exec_fail

    LI R1 exec_path
    ; load exec image to allocted memory
    ; map_rt pages
    BL exec_load_binary
    CMP R1 0
    BEQ exec_fail

    MOV R11 R1        ; new code page
    MOV R12 R2        ; old code page
    BL exec_build_stack_image
    CMP R1 0
    BNE exec_rollback

    MOV R1 R11
    MOV R2 R12

    B exec_commit_image

exec_badfault:
    NOP
exec_fail:
    NOP
exec_rollback:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    B trap_restore
;=============================================================
; exec_commit_image
;
; Commit a successfully loaded executable.
;
; IN:
;   R1 = new code page PA
;   R2 = old code page PA (0 if none)
;
; Uses:
;   exec_stack_image
;   exec_stack_used
;   exec_argc
;
; Does not return on success.
;=============================================================

exec_commit_image:

    MOV R11 R1              ; new page
    MOV R12 R2              ; old page

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5,R4

    LI  R1 exec_stack_used
    LDW R8 [R1]
    LI  R9 USER_STACK_TOP
    SUB R9 R9 R8            ; final user SP
    MOV R1 R9               ;  R2->R9 len R8 - cpy our image for stack
    LI  R2 exec_stack_image
    MOV R3 R8
    BL memcpy

    LI R1 USER_CODE_VA      ; commit task state: 
    TASK_SET_PC R5,R1       ; PC starts to USER_CODE_VA
    TASK_SET_CODE_PAGE R5,R11 ; set new code page (tab+pages) 
    MOV R1 R9
    TASK_SET_USP R5,R1        ; set USP
    LI R1 HEAP_START
    TASK_SET_BREAK R5,R1      ; set BRK

    ; Make sure the task's fixed user stack page is still mapped RW before
    ; returning to user mode. execve rewrites the stack contents, but the
    ; page-table entry must remain valid even if the task was previously
    ; switched through another path.
    TASK_GET_PTBR R2,R5
    TASK_GET_USTACK_PAGE R3,R5
    CMP R3 0
    BEQ exec_commit_skip_stack_map
    ; ---- remap new code pages to RW ---- don know why
    MOV R1 R11
    LI R3 USER_CODE_VA
    LI R4 USER_RW
    BL pages_map_table

  ;  LI R2 USER_STACK_VA
  ;  LI R4 USER_RW
  ;  BL map_page_rt

exec_commit_skip_stack_map:

    TASK_GET_PTBR R2,R5
    MOV R1 R11
    LI R3 USER_CODE_VA
    LI R4 KERNEL_USER_ALL
    BL pages_map_table

;    LI R2 USER_CODE_VA
;    MOV R3 R11
;    LI R4 KERNEL_USER_ALL   ; map code page RX subject to permissions on X (now all X)
;    BL map_page_rt

    CMP R12 0               ; free old pa page (R12) if have
    BEQ no_old_page

    MOV R1 R12
    BL pages_free_table     ; ---- free old codepage (table and pages) ----

   ; BL page_put             ; free page
no_old_page:

    LI  R1 exec_argc
    LDW R2 [R1]
    STW R2 [SP+TF_R1]

    MOV R1 R9
    ADD R1 R1 4
    STW R1 [SP+TF_R2]       ; user sp with image on top + 4 so it points to &argv image
    
    LI R1 0                 ; envp
    STW R1 [SP+TF_R3]

    STW R9 [SP+TF_USP]      ; user sp

    LI R1 0
    STW R1 [SP+TF_R4]
    STW R1 [SP+TF_R5]
    STW R1 [SP+TF_R6]
    STW R1 [SP+TF_R7]
    STW R1 [SP+TF_R8]
    STW R1 [SP+TF_R9]
    STW R1 [SP+TF_R10]
    STW R1 [SP+TF_R11]
    STW R1 [SP+TF_R12]

    LI R1 USER_CODE_VA
    STW R1 [SP+TF_SEPC]

    B trap_restore

;====================================================================
; exec_build_stack_image
;
; Build initial process stack entirely in kernel memory.
;
; Stack layout:
;
;   +----------------------------+
;   | argc                       |
;   | argv[0]                    |
;   | argv[1]                    |
;   | ...                        |
;   | argv[argc] = NULL          |
;   | string blob                |
;   +----------------------------+
;
; INPUT:
;   exec_argc
;   exec_strings
;   exec_strings_used
;   exec_argv_offsets[]
;
; OUTPUT:
;   exec_stack_image
;   exec_stack_used
;
; RETURNS:
;   R1 = 0 success
;   R1 = ERR_NOMEM
;====================================================================

exec_build_stack_image:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    LI   R1 exec_argc   ;argc
    LDW  R6 [R1]

    MOV  R7 R6          ;pointer_bytes = (argc+2)*4
    ADD  R7 R7 2
    SHL  R7 R7 2

    LI   R1 exec_strings_used   ; strings blob len
    LDW  R8 [R1]

    ;----------------------------------------------------------
    ; total = pointer_bytes(len argv ptr array + 4b argc) + string_bytes(len string blobs)
    ;----------------------------------------------------------

    ADD  R9 R7 R8
    ; check for MAX
    LI   R1 EXEC_STACK_SIZE
    CMP  R9 R1
    BGT  exec_stack_nomem

    LI   R1 exec_stack_used     ; save used size
    STW  R9 [R1]

    LI   R10 exec_stack_image   ;stack base for image
    ; building image for stack as on picture
    STW  R6 [R10]   ;argc

    ; copy string blob
    MOV  R1 R10
    ADD  R1 R1 R7   ; skip room for pointer_bytes see picture
    LI   R2 exec_strings
    MOV  R3 R8      ; blob len
    BL   memcpy

    ;----------------------------------------------------------
    ; future user addresses
    ;----------------------------------------------------------

    LI   R11 USER_STACK_TOP
    SUB  R11 R11 R9             ; r9 total image len, R11 start address image in the user stack
    MOV  R12 R11
    ADD  R12 R12 R7             ; r12 pointer bytes ptr in image in stack - start of string blob

    ;----------------------------------------------------------
    ; argv table build
    ;----------------------------------------------------------

    ADD  R10 R10 4              ; argv[0] starts after argc
    LI   R4 exec_argv_offsets   ; args offsetss array
    LI   R5 0           
argv_loop:
    CMP  R5 R6                  ; argc
    BEQ  argv_done              ; if finished 
    MOV  R1 R5
    SHL  R1 R1 2
    LDW  R2 [R4+R1]             ; get arg[i] offset
    ADD  R2 R2 R12              ; compute R2 - blobs string adress for this arg[i] 
    STW  R2 [R10+R1]            ; store this address to argv array in image
    ADD  R5 R5 1
    B    argv_loop
argv_done:
    MOV  R1 R6
    SHL  R1 R1 2

    LI   R2 0
    STW  R2 [R10+R1]            ; put null here: argv[argc] = NULL
    ;success
    LI   R1 0
    POP  R12
    POP  R11
    POP  R10
    POP  R9
    POP  R8
    POP  LR
    RET

exec_stack_nomem:
    LI   R1 ERR_NOMEM
    POP  R12
    POP  R11
    POP  R10
    POP  R9
    POP  R8
    POP  LR
    RET

;=============================================================
; exec_load_binary
;
; Load executable into USER_CODE_VA.
;
; IN:
;   R1 = kernel pathname
;
; OUT:
;   R1 = new code page PA
;   R2 = old code page PA
;
;   R1 = 0 on failure
;   R2 = errno
;
;=============================================================
exec_load_binary:
    PUSH LR
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; Executables are looked up read-only; R2 otherwise contains argv-copy
    ; scratch data and can accidentally make vfs_lookup skip TARFS.
    LI R2 O_RDONLY
    BL vfs_lookup   ; lookup inode for the file 
    CMP R1 0
    BEQ load_noent
    MOV R9 R1

    LDW R1 [R9 + INODE_TYPE]    ;check inode type/size
    LI R2 INODE_DIR
    CMP R1 R2
    BEQ load_noexec
    LDW R3 [R9 + INODE_SIZE]
    LI R4 MAX_APP_SIZE
    CMP R3 R4
    BGT load_noexec

    BL file_alloc               ;allocate file
    CMP R1 0
    BEQ load_nomem
    MOV R10 R1                  ; savr file ptr R10
    MOV R1 R10
    MOV R2 R9
    LI R3 FD_FLAG_READ
    BL file_init

    ; ---- allocate table and code pages ----
    ; makes table page and few pages up on file size
    LDW R1 [R9 + INODE_SIZE]
    ;MOV R1 R6                  ; file size
    BL pages_allocate_table
    CMP R1 0
    BEQ load_file_fail

    MOV R11 R1                 ; new table PA
    MOV R12 R2                 ; count (not needed further)

    ; ---- map pages RW ----
    GET_CURR_TASK_IDX R4        ;current task
    GET_TASK_PTR R5,R4

    TASK_GET_CODE_PAGE R12,R5   ; save old pa code page from this task to R12

   ; TASK_GET_PTBR R1,R5
   ; LI R2 USER_CODE_VA
   ; MOV R3 R11                 ;new pa code page
   ; LI R4 USER_RW
   ; BL map_page_rt             ;map it for loading to USER_CODE_VA

    TASK_GET_PTBR R2, R5        ; PTBR
    LI R3 USER_CODE_VA          ; starting new code page VA
    LI R4 USER_RW               ; mapping flAGS
    MOV R1 R11                  ; new table PA (with pa pages)
    BL pages_map_table

    ; ---- zero data page ----
    TASK_GET_DATA_PAGE R1,R5    ; tasks va data_page
    CMP R1 0
    BEQ load_read
    LI R3 PAGE_SIZE
    BL mem_zero                 ; clean task data_page

load_read:
    MOV R1 R10                  ; file* with program
    LI  R2 USER_CODE_VA
    LDW R8 [R9 + INODE_SIZE]    ; remaining file size
    LI R7 0                     ; offset within USER_CODE_VA image
load_read_loop:
    CMP R8 0
    BEQ load_read_done
    LI R3 PAGE_SIZE             ; read one destination page at a time
    CMP R8 R3
    BLEU load_read_chunk_ready
    MOV R3 R8
load_read_chunk_ready:
    PUSH R7
    PUSH R8
    MOV R1 R10                  ; file*
    LI R2 USER_CODE_VA
    ADD R2 R2 R7
    BL file_read
    POP R8
    POP R7
    CMP R1 0
    BLT load_read_fail
    CMP R1 0
    BEQ load_read_fail          ; unexpected EOF before inode size
    SUB R8 R8 R1
    ADD R7 R7 R1
    B load_read_loop
load_read_done:

    MOV R1 R10                  ;loaded release file*
    BL file_put
    ; all loaedd R1 - new code page pa tab, R2 - old code page pa tab
    MOV R1 R11
    MOV R2 R12

exec_lb_exit:                   ;common! exit!
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP LR
    RET
; in error generally depending on state rollback allocated resources
load_read_fail:
    ; in this case release file and pa code page 
    MOV R1 R10
    BL file_put
    MOV R1 R11
    BL page_put        ;free page
    LI R1 0
    LI R2 ERR_IO
    B  exec_lb_exit

load_file_fail:
    MOV R1 R10
    BL file_put

load_nomem:
    LI R1 0
    LI R2 ERR_NOMEM
    B  exec_lb_exit

load_noexec:
    MOV R1 R10
    CMP R1 0
    BEQ noexec_skip
    BL file_put

noexec_skip:
    LI R1 0
    LI R2 ERR_NOEXEC
    B  exec_lb_exit

load_noent:
    LI R1 0
    LI R2 ERR_NOENT
    B  exec_lb_exit

;=============================================================
; Copy argv strings into kernel workspace
;
; IN:
;   R8 = user argv[]
;   R9 = argc
;
; OUT:
;   exec_strings
;   exec_argv_offsets[]
;   exec_strings_used
;
; destroys:
;   R7-R12
;=============================================================
copy_argv_strings:

    PUSH LR
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12
    ;init this at first
    LI R1 exec_strings_used
    LI R2 0
    STW R2 [R1]

    LI   R11 exec_strings      ; destination blob
    LI   R12 0                 ; current offset
    LI   R7 0                  ; argv index
                               ;  R8 = user argv[]
                               ;  R9 = argc
exec_capture_next_arg:
    ; finished?
    CMP  R7 R9
    BEQ  exec_capture_done     ; if all agvs processed

    ;---------------------------------------------
    ; load argv[i] (ptr to string)
    ;---------------------------------------------
    LDW  R10 [R8]

    CMP  R10 0
    BEQ  exec_capture_fault     ;if argv[i]==null

    ;---------------------------------------------
    ; save offset
    ;
    ; exec_argv_offsets[i]=current_offset (in R12)
    ;---------------------------------------------
    LI   R1 exec_argv_offsets
    MOV  R2 R7  ;i
    SHL  R2 R2 2
    ADD  R1 R1 R2
    STW  R12 [R1]

exec_copy_string:
    ;---------------------------------------------
    ; copy one character r10 argv[i] (ptr to string) R11 ptr to exec strings
    ;---------------------------------------------
    LDB  R3 [R10]
    STB  R3 [R11]
    ADD  R10 R10 1
    ADD  R11 R11 1
    ADD  R12 R12 1
    ; blob overflow?
    LI   R1 EXEC_MAX_STRINGS
    CMP  R12 R1
    BGT  exec_capture_fault    
    CMP  R3 0
    BNE  exec_copy_string           ; end of string?
    ADD  R8 R8 4    ;to next argv[] string    
    ADD  R7 R7 1    ;i=i+1
    B    exec_capture_next_arg

exec_capture_done:
    LI   R1 exec_strings_used
    STW  R12 [R1]           ; current offset after last string
    LI  R1 0
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP LR
    RET
exec_capture_fault:
    LI   R1 ERR_FAULT
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP LR
    RET

syscall_fork:
    ;================================================================
    ; fork()
    ; Returns child PID in the parent and 0 in the child.
    ; This clones the current task, duplicating its address space and
    ; user-writable state while preserving a new independent child thread.
    ;================================================================

    BL task_clone_current
    CMP R1 0
    BEQ fork_fail

    ; We return child PID to the parent via the trapframe.
    TASK_GET_PID R2, R1
    STW R2 [SP + TF_R1]
    B trap_restore

fork_fail:
    LI R1 ERR_NOMEM
    STW R1 [SP + TF_R1]
    B trap_restore

syscall_yield:
;================================================================
; Yield the CPU to allow other tasks to run. This is a voluntary context switch.
; The scheduler will pick the next runnable task and switch to it.
;================================================================

    LI R1 0
    STW R1 [SP + TF_R1]         ; r1=0 - success
    ; Voluntary reschedule. The return value must be written before
    ; switching, while SP still points at the yielding task's trapframe.

    B schedule_and_switch
;================================================================   
; syscall_exit: - finish user process
; in R1 - exit code
;
;1. Child calls exit()
;2. exit() stores exit code in TASK_EXIT_CODE for parent task to collect
;3. exit() marks child as ZOMBIE
;4. exit() finds parent task
;5. exit() checks if parent is waiting for this child
;6. If yes, exit() calls waitq_wake_bitmask on child_waitq
;7. waitq_wake_bitmask:
;   - Removes parent from child_waitq
;   - Marks parent as TASK_READY
;8. exit() calls schedule_and_switch
;9. Scheduler picks parent (now READY)
;10. Parent resumes right after BL schedule_call (in its waitforpid)
;11. Parent re-checks if child is ZOMBIE
;12. Parent reaps the child and returns
;================================================================
syscall_exit:
    LDW R8 [SP + TF_R1]
    GET_CURR_TASK_IDX R2
    GET_TASK_PTR R1, R2
    MOV R2 R8
    BL task_terminate
    B schedule_and_switch

; R1 = task pointer, R2 = exit status
task_terminate:
    PUSH LR
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1
    MOV R9 R2
    TASK_SET_EXIT_CODE R8, R9

    MOV R1 R8
    BL waitq_remove_task
    MOV R1 R8
    BL task_close_fds
    TASK_SET_STATE R8, TASK_ZOMBIE
    TASK_SET_WAIT R8, WAIT_NONE
    LI R1 0
    TASK_SET_WAIT_CHILD R8, R1

    TASK_GET_PPID R6, R8
    MOV R1 R6
    LI R2 0
    BL task_find
    CMP R1 0
    BEQ task_terminate_done

    MOV R7 R1
    MOV R11 R2
    TASK_GET_WAIT_CHILD R6, R7
    LI R1 -1
    CMP R6 R1
    BEQ task_terminate_wake_parent
    TASK_GET_PID R9, R8
    CMP R6 R9
    BNE task_terminate_done

task_terminate_wake_parent:
    LI R9 1
    SHL R9 R9 R11
    LI R1 child_waitq
    MOV R2 R9
    BL waitq_wake_bitmask

task_terminate_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP LR
    RET

;=================================================================
; syscall_waitpid - wait for a child process
;
; Input: R1 = PID of child to wait for (or -1 for any child)
;        R2 = pointer to status variable (user space)
;
; Returns: R1 = PID of child that exited, or -1 on error, 
; pointer to status variable is updated with exit code if not NULL
;=================================================================

syscall_waitpid:
    LDW R8 [SP + TF_R1]        ; R8 = pid to wait for
    LDW R9 [SP + TF_R2]        ; R9 = status pointer
    
    ; Validate status pointer
    CMP R9 0
    BEQ waitpid_validate_done
    MOV R1 R9
    LI R2 4
    LI R3 1
    BL user_buffer_valid_range
    CMP R1 1
    BNE waitpid_badptr

waitpid_validate_done:
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_PID R10, R5       ; R10 = current (parent proc) PID

    ; if search for any child
    LI  R2 -1
    CMP R8 R2
    BNE find_child_by_pid
    ; set task_find to search for any child of this parent
    MOV R1 R10                  ; R1 = parent PID (PPID in child task)
    LI  R2 1                    ; search by PPID
    BL task_find               ; R1 = found child task*
    CMP R1 0
    BEQ waitpid_no_child        ; No any child with PPID = this parent PID found
    ;R1 child task* found
    B find_any_child_found
find_child_by_pid:
    ; Search for child task by PID
    MOV R1 R8                  ; R1 = child PID to search for
    LI R2 0                    ; Search by PID
    BL task_find               ; R1 = found child task*
    CMP R1 0
    BEQ waitpid_no_child        ; No such child

find_any_child_found:

    MOV R7 R1                   ; R7 = child task*

    ; Verify it's actually our child by its PPID fld
    TASK_GET_PPID R1, R7
    CMP R1 R10
    BNE waitpid_no_child
    ; R7 = child task*
    ; check its state, if ZOMBIE, we can reap it and return its exit code
    TASK_GET_STATE R1, R7   
    CMP R1 TASK_ZOMBIE
    BEQ waitpid_reap_child

    ; Child running - block parent
    TASK_GET_PID R1, R7
    TASK_SET_WAIT_CHILD R5, R1
    
    LI R1 child_waitq           ; child_waitq ptr
    LI R2 WAIT_CHILD            ; reason
    LI R3 TASK_SLEEPING         ; state to set for current task
    BL waitq_prepare_sleep
    
    BL waitq_sleep_current     ; freeze the current task

    ; will resume here when child exits and wakes us up

waitpid_reap_child:
    ; Get exit code from child task
    TASK_GET_EXIT_CODE R2, R7

    ; If status pointer is not NULL, write exit code to user space
    CMP R9 0
    BEQ waitpid_reap_done

    MOV R1 R9                  ; R1 = user status pointer
    MOV R4 R2                  ; preserve exit code in kernel source register
    LI  R2 4                   ; R2 = size of exit code
    BL copy_to_user            ; write exit code to user space

waitpid_reap_done:
    TASK_GET_PID R10, R7       ; get child's PID
    MOV R1 R7                  ; R1 = child task*
    BL task_destroy

    STW R10 [SP + TF_R1]        ; save child's PID to trapframe for return
    B trap_restore
    
waitpid_no_child:
    LI R1 ERR_CHILD
    STW R1 [SP + TF_R1]
    B trap_restore

waitpid_badptr:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    B trap_restore

;============================================
; syscall_mkdir - create dir in a namespace
; in : R1 = path, R2 = namespace
; out : R1 = 0 succes, or error
;============================================

syscall_mkdir:
    ; R1 = user pathname
    LDW R8 [SP + TF_R1]
    LDW R9 [SP + TF_R2]
    MOV R1  R8
    BL copy_path_from_user     ; macro inside destroys R11, copy pathname 
                               ; to tasks Kbuf_RD buffer
                               ; R1 - pathname str ptr in the bufer
    CMP R1 0
    BEQ mkdir_fail_fault

    ; copy_path_from_user returned the current task's kernel read buffer.
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_RD R1, R5
    MOV R2 R9                  ;NS
    
    BL vfs_mkdir

    ; R1 = 0 on success
    ; R1 < 0 on error
    
    ;B trap_restore

    STW R1 [SP + TF_R1]     ;mkdir created exit!
    B trap_restore

mkdir_fail_fault:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]     ;mkdir not created ERR todo
    B trap_restore

;============================================
; syscall_rmdir - rm dir in a namespace
; in : R1 = path, R2 = namespace
; out : R1 = 0 succes, or error
;
;============================================

syscall_rmdir:
    ; R1 = user pathname
    LDW R8 [SP + TF_R1]
    LDW R9 [SP + TF_R2]
    MOV R1  R8
    BL copy_path_from_user     ; macro inside destroys R11, copy pathname 
                               ; to tasks Kbuf_RD buffer
                               ; R1 - pathname str ptr in the bufer
    CMP R1 0
    BEQ mkdir_fail_fault

    ; copy_path_from_user returned the current task's kernel read buffer.
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_RD R1, R5
    MOV R2 R9                  ;NS
    
    BL vfs_rmdir

    ; R1 = 0 on success
    ; R1 < 0 on error
    STW R1 [SP + TF_R1]     ;mkdir created exit!
    B trap_restore

rmdir_fail_fault:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]     ;rmdir  not created ERR todo
    B trap_restore

syscall_unlink:
    ;================================================================
    ; unlink(pathname)
    ; R1 = user pathname
    ; R2 = namespace
    ; Returns:
    ;   R1 = 0       success
    ;   R1 < 0       error
    ;================================================================

    LDW R8 [SP + TF_R1]        ; R8 = user pathname
    LDW R9 [SP + TF_R2]        ; R9 = namespace

    MOV R1  R8
    BL copy_path_from_user     ; copy pathname to kernel buffer
    CMP R1 0
    BEQ unlink_fail_fault

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_RD R1, R5
    MOV R2 R9                  ; NS

    BL vfs_unlink              ; perform unlink operation

    STW R1 [SP + TF_R1]        ; save result (0 or error) to trapframe
    B trap_restore

unlink_fail_fault:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]     ;unlink  not created ERR todo
    B trap_restore

;===============================================================
; vfs_mkdir
;
; R1 = pathname R2 = namespace
;
; Returns:
;   R1 = 0       success
;   R1 < 0       error
;===============================================================

vfs_mkdir:
    PUSH LR
    PUSH R8
    PUSH R9

    MOV R8 R1       ;pathname
    MOV R9 R2       ;namespace

    ; validate pathname
    MOV R1 R8
    BL validate_pathname
    CMP R1 0
    BNE mkdir_invalid

    ; First check whether directory already exists
    MOV R1 R8
    BL  nsfs_lookup
    CMP R1 0
    BNE mkdir_exists

    ; Ask writable filesystem to create directory
    MOV R1 R8
    MOV R2 R9
    BL  nsfs_mkdir
    ; R1 = 0 or error
    cmp R1 0
    BNE mkdir_error
    
    B mkdir_exit

mkdir_error:
    LI R1 ERR_IO
    B mkdir_exit

mkdir_exists:
    LI R1 ERR_EXIST
    B mkdir_exit

mkdir_invalid:
    LI R1 ERR_INVAL

mkdir_exit:
    POP R9  
    POP R8
    POP LR
    RET

;===============================================================
; vfs_rmdir - remove dir from NS
;
; R1 = pathname R2 = namespace
;
; Returns:
;   R1 = 0       success
;   R1 < 0       error
;===============================================================

vfs_rmdir:
    PUSH LR
    PUSH R8
    PUSH R9

    MOV R8 R1       ;pathname
    MOV R9 R2       ;namespace

    ; validate pathname
    MOV R1 R8
    BL validate_pathname
    CMP R1 0
    BNE rmdir_invalid

    ; First check whether directory already exists
    MOV R1 R8
    BL nsfs_lookup
    CMP R1 0
    BEQ rmdir_dont_exist

    ; Ask writable filesystem to rm directory
    MOV R1 R8
    MOV R2 R9
    BL nsfs_rmdir
    cmp R1 0
    BNE rmdir_error
    ; R1 = 0 or error
    B rmdir_exit

rmdir_error:
    LI R1 ERR_IO
    B rmdir_exit

rmdir_dont_exist:
    LI R1 ERR_DONT_EXIST
    B rmdir_exit

rmdir_invalid:
    LI R1 ERR_INVAL

rmdir_exit:
    POP R8
    POP R9
    POP LR
    RET

;===============================================================
;   vfs_unlink - remove file from NS
;
;   R1 = pathname R2 = namespace
;
;   Returns:        
;     R1 = 0       success
;     R1 < 0       error
;===============================================================   
vfs_unlink:
    PUSH LR
    PUSH R8
    PUSH R9

    MOV R8 R1       ;pathname
    MOV R9 R2       ;namespace

    ; validate pathname
    MOV R1 R8
    BL validate_pathname
    CMP R1 0
    BNE unlink_invalid

    ; First check whether file already exists
    MOV R1 R8
    BL nsfs_lookup
    CMP R1 0
    BEQ unlink_dont_exist

    ; Ask writable filesystem to unlink file
    MOV R1 R8
    MOV R2 R9
    BL nsfs_unlink
    cmp R1 0
    BNE unlink_error
    ; R1 = 0 or error
    B unlink_exit

unlink_error:
    LI R1 ERR_IO
    B unlink_exit

unlink_dont_exist:
    LI R1 ERR_DONT_EXIST
    B unlink_exit

unlink_invalid:
    LI R1 ERR_INVAL

unlink_exit:
    POP R8
    POP R9
    POP LR
    RET

;================================================================
; task_find - find a task by PID or PPID
; 
; Input:
;   R1 = PID or PPID to search for
;   R2 = search mode:
;        0 = search by PID
;        1 = search by PPID
; 
; Returns:
;   R1 = task* if found and R2 = task index
;   R1 = 0 if not found
;================================================================
task_find:
    PUSH R5
    PUSH R6
    PUSH R7
    
    MOV R5 R2                  ; Save search mode
    MOV R7 R1                  ; Save PID/PPID
    LI R2 0                    ; Task index
task_find_loop:
    LI R3 MAX_TASKS
    CMP R2 R3
    BGE task_find_not_found
    
    GET_TASK_PTR R4, R2
    TASK_GET_STATE R6, R4
    CMP R6 TASK_DEAD
    BEQ task_find_next         ; Skip dead tasks
    
    ; Search based on mode
    CMP R5 0
    BEQ task_find_by_pid
    
    ; Search by PPID
    TASK_GET_PPID R6, R4
    CMP R6 R7
    BEQ task_find_found
    B task_find_next
    
task_find_by_pid:
    TASK_GET_PID R6, R4
    CMP R6 R7
    BEQ task_find_found
    
task_find_next:
    ADD R2 R2 1
    B task_find_loop
    
task_find_found:
    MOV R1 R4                  ; Return task pointer
    MOV R2 R2                  ; Return task index
    POP R7
    POP R6
    POP R5
    RET
    
task_find_not_found:
    LI R1 0
    POP R7
    POP R6
    POP R5
    RET

syscall_getpid:
    ;================================================================
    ; Return the current task's PID. This proves that the task can read its own PID.
    ;================================================================

    GET_CURR_TASK_IDX R2
    GET_TASK_PTR R5, R2
    TASK_GET_PID R1, R5            ; get pid from task scheduler data
    
    STW R1 [SP + TF_R1]           ; save it to its trapframe which goes back when it s next time this task resumes
                                  ; on resume r1 will have pid read after svc call
    B trap_restore

;==============================================================================+
; getprocs(buffer, capacity): copy active non-idle PIDs and return total count.
; in R1 = buffer, R2 = capacity, if capacity == 0, just count active non-idle PIDs
; out R1 = count of active non-idle PIDs, or error
;==============================================================================+
syscall_getprocs:

    LDW R8 [SP + TF_R1]
    LDW R9 [SP + TF_R2]

    CMP R9 0
    BLT getprocs_invalid    ; if capacity < 0, invalid
    CMP R9 MAX_TASKS
    BGT getprocs_invalid    ; if capacity > MAX_TASKS, invalid
    CMP R9 0
    BEQ getprocs_scan_init  ; if capacity == 0, skip copying PIDs and just count

    MOV R1 R8
    MOV R2 R9
    SHL R2 R2 2
    LI R3 1
    BL user_buffer_valid_range  ; check if user buffer is valid for writing R9 * sizeof(int) bytes
    CMP R1 1
    BNE getprocs_fault

getprocs_scan_init:             ; initialize scanning variables
    LI R10 0                    ; R10 = task index
    LI R11 0                    ; R11 = count of active non-idle PIDs found
; in this loop we scan through all tasks, 
; check if they are active and non-idle, and if so, 
; copy their PIDs to the user buffer (if capacity allows) and count them.
getprocs_scan:
    CMP R10 MAX_TASKS
    BGE getprocs_done
    GET_TASK_PTR R12, R10
    TASK_GET_STATE R1, R12
    CMP R1 TASK_DEAD
    BEQ getprocs_next
    CMP R1 TASK_ZOMBIE
    BEQ getprocs_next
    TASK_GET_PID R1, R12    ; get PID of the task if it's not DEAD or ZOMBIE
    CMP R1 0
    BEQ getprocs_next

    CMP R11 R9
    BGE getprocs_count_only ; skip copying PID if we've reached the capacity of the user buffer 
                            ; or if capacity is 0 (just counting)
    MOV R1 R11
    SHL R1 R1 2
    ADD R1 R8 R1            ; R1 = user buffer + (count * sizeof(int))
    LI R2 4                 ; R2 = size of int (4 bytes)
    MOV R4 R12
    ADD R4 R4 TASK_PID      ; R4 = &task->pid
    BL copy_to_user         ; copy the PID (int) to the user buffer bytewise
    CMP R1 4
    BNE getprocs_fault      ; R1 (bytes copied) should be 4 if copy_to_user succeeded

getprocs_count_only:
    ADD R11 R11 1

getprocs_next:
    ADD R10 R10 1
    B getprocs_scan         ; update R10 and R11 and go to next scan task iteration

getprocs_done:
    MOV R1 R11              ; on exit R1 has counted active Pids
    B getprocs_return

getprocs_invalid:
    LI R1 ERR_INVAL
    B getprocs_return

getprocs_fault:
    LI R1 ERR_FAULT

getprocs_return:
    STW R1 [SP + TF_R1]
    B trap_restore

;+=====================================================================+
; kill(pid, sig): first version supports sig 0 and uncatchable SIGKILL only.
; in R1 = pid, R2 = sig, sig 0 = check existence, sig SIGKILL = terminate
; out R1 = 0 success, or error
;+=====================================================================+

syscall_kill:
    LDW R8 [SP + TF_R1]
    LDW R9 [SP + TF_R2]

    CMP R8 0
    BLE kill_invalid        ; if pid <= 0, invalid
    CMP R9 0
    BEQ kill_find_target    ; if sig == 0, just check existence
    LI R1 SIGKILL
    CMP R9 R1
    BNE kill_invalid        ; if sig != SIGKILL, invalid

kill_find_target:           ; when sig == 0 or sig == SIGKILL, find the target task
    MOV R1 R8
    LI R2 0
    BL task_find
    CMP R1 0
    BEQ kill_noent          ; if not found, return error
    MOV R10 R1
    MOV R11 R2

    TASK_GET_STATE R1, R10  ; check if target task is ZOMBIE
    CMP R1 TASK_ZOMBIE
    BEQ kill_noent          ; if target is ZOMBIE, return error
    CMP R9 0
    BEQ kill_success        ; if sig == 0, return success (target exists)

    TASK_GET_PID R1, R10    ; check if target task is the current task
    CMP R1 1
    BEQ kill_access         ; if target is PID 1 (init), return access error

    MOV R1 R10
    LI R2 137
    BL task_terminate       ; terminate the target task with exit code 137 (SIGKILL)
    GET_CURR_TASK_IDX R1    ; get current task index
    CMP R1 R11
    BEQ kill_current_task   ; if the current task is the one being killed, switch to scheduler

kill_success:               ; in this case, the target task exists and is not the current task, return success
    LI R1 0
    B kill_return

kill_noent:                 ; in this case, the target task does not exist or is a ZOMBIE, return error
    LI R1 ERR_NOENT
    B kill_return

kill_invalid:         ; in this case, the input parameters are invalid (pid <= 0 or sig not 0 or SIGKILL), return error 
    LI R1 ERR_INVAL
    B kill_return

kill_access:            ; in this case, the target task is PID 1 (init), which cannot be killed, return access error    
    LI R1 ERR_ACCES

kill_return:                   ; in this case, return the result of the kill operation (success or error) to the caller
    STW R1 [SP + TF_R1]
    B trap_restore

kill_current_task:          ; in this case, the current task is being killed, so we need to switch to the scheduler to pick the next task to run
    B schedule_and_switch

syscall_debug:
    ;================================================================
    ; Placeholder debug syscall: return the first user argument unchanged.
    ; This proves argument and return-value plumbing without nested traps.
    ;================================================================

    LDW R1 [SP + TF_R1]
    STW R1 [SP + TF_R1]
    
    B trap_restore


syscall_open:

    ;================================================================
    ; in: R1=user pathname (user space)
    ;     R2=flags
    ; out: R1 = fd / err -1
    ;================================================================

    LDW R8 [SP + TF_R1]
    LDW R9 [SP + TF_R2]
    MOV R1  R8
    BL copy_path_from_user     ; macro inside destroys R11, copy pathname 
                               ; to tasks Kbuf_RD buffer
                               ; R1 - pathname str ptr in the bufer
    CMP R1 0
    BEQ open_fail_fault

    ; copy_path_from_user returned the current task's kernel read buffer.
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_RD R1, R5
    MOV R2 R9                  ;flags
    BL vfs_open

    STW R1 [SP + TF_R1]     ;file opened if fd on exit!
    B trap_restore

open_fail_fault:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]     ;file not opened ERR
    B trap_restore


syscall_sleep:
    ;================================================================
    ; sleep(ms)
    ; R1 = milliseconds to sleep
    ; 
    ; Returns:
    ;   R1 = 0 on success (slept full duration)
    ;   R1 = -1 on error (invalid time)
    ;================================================================
    
    LDW R8 [SP + TF_R1]        ; R8 = milliseconds
    
    CMP R8 0
    BLE sleep_invalid          ; must be positive
    
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    
    ; Calculate wake time in PIT ticks (1 ms per tick).
    LI R3 timer_ticks
    LDW R6 [R3]                ; current ticks (1ms per tick)

    ; Convert ms to ticks: 1 tick = 1 ms
    MOV R7 R8                  ; R7 = ticks to sleep

    ADD R6 R6 R7               ; R6 = wake time in ticks
    
    ; Store wake time in task struct
    TASK_SET_WAKE_TIME R5, R6
    
    ; Use existing wait queue infrastructure
    LI R1 sleep_waitq           ; sleep_waitq ptr
    LI R2 WAIT_SLEEP            ; reason
    LI R3 TASK_SLEEPING         ; new state (if other then blocked_io)
    BL waitq_prepare_sleep     ; This marks task as TASK_SLEEP and adds it to the sleep_waitq

    BL waitq_sleep_current     ; freeze the current task in kernel side until it is woken up by the timer interrupt handler when the wake time is reached
    
    ; Return 0 (will be set when woken)
    LI R1 0
    STW R1 [SP + TF_R1]
    B trap_restore

sleep_invalid:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    B trap_restore


;====================================================================
; syscall_open helpers
;====================================================================

;====================================================================
; copy_path_from_user
;
;input:
; R1 = user pointer
;output:
;R1 = kernel pointer to copied NUL-terminated path
;R1 = 0 fail
;====================================================================
copy_path_from_user:
    PUSH LR
    PUSH R5
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1                  ; current user source byte

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_RD R9, R5    ; destination kernel path buffer

    PUSH R9                    ; original destination returned on success
    LI R10 0                   ; bytes copied before NUL

copy_path_loop:
    LI R11 KBUFFER_SIZE
    CMP R10 R11
    BGE copy_path_fail

    PUSH R8
    PUSH R9
    PUSH R10
    MOV R1 R8
    LI R2 1
    LI R3 0                    ; read access from user source
    BL user_buffer_valid_range
    POP R10
    POP R9
    POP R8
    CMP R1 1
    BNE copy_path_fail

    LDB R4 [R8]
    STB R4 [R9]
    CMP R4 0
    BEQ copy_path_done

    ADD R8 R8 1
    ADD R9 R9 1
    ADD R10 R10 1
    B copy_path_loop

copy_path_done:
    POP R1                     ; original kernel path pointer
    
    POP R11
    POP R10
    POP R9
    POP R8
    POP R5
    POP LR
    RET

copy_path_fail:
    POP R1                     ; discard original kernel path pointer
    
    POP R11
    POP R10
    POP R9
    POP R8
    POP R5
    LI R1 0
    POP LR
    RET

;====================================================================
; copy_user_string
;
; Copy NUL-terminated string from user memory into kernel buffer.
;
; IN:
;   R1 = kernel destination
;   R2 = user source
;   R3 = maximum bytes (including terminating NUL)
;
; OUT:
;   R1 = bytes copied (including terminating NUL)
;   R1 = 0 on failure
;
; Clobbers:
;   R4-R11
;====================================================================

copy_user_string:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1          ; kernel dst
    MOV R9 R2          ; user src
    MOV R10 R3         ; max length
    LI  R11 0          ; bytes copied

copy_user_loop:
    ; reached max?
    CMP R11 R10
    BGE copy_user_fail

    ; validate one byte
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    MOV R1 R9
    LI  R2 1
    LI  R3 0           ; read access
    BL user_buffer_valid_range
    POP R11
    POP R10
    POP R9
    POP R8
    CMP R1 1
    BNE copy_user_fail

    ; copy byte
    LDB R4 [R9]
    STB R4 [R8]
    ;cpy ctr
    ADD R11 R11 1
    CMP R4 0    ;if string ends (null)
    BEQ copy_user_done

    ADD R8 R8 1 ;advance
    ADD R9 R9 1
    B copy_user_loop
copy_user_done:
    MOV R1 R11
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET
copy_user_fail:
    LI  R1 0
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;====================================================================
; devfs_lookup - lookup device files registry
;
; input:
;   R1 = pathname /dev/....
;
; output:
;   R1 = inode for the device 
;   R1 = 0 if not found
;====================================================================

devfs_lookup:
    PUSH LR
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8 R1                  ; save pathname ptr

    LI R7 device_table
    LI R9 DEVICE_COUNT

devfs_loop:
    CMP R9 0
    BEQ devfs_lookup_fail

    ; compare pathname with device name
    MOV R1 R8
    LDW R2 [R7 + DEV_NAME]
    BL strcmp
    CMP R1 1
    BEQ devfs_found

    ADD R7 R7 DEV_SIZE
    SUB R9 R9 1
    B devfs_loop

devfs_found:
    ; 1 allocate inode
    BL inode_alloc
    CMP R1 0
    BEQ devfs_lookup_fail

    MOV R10 R1         ; inode
    ; 2 init inode
    LDW R2 [R7 + DEV_OPS]
    LDW R3 [R7 + DEV_PRIVATE]
    LI  R4 INODE_CHAR       ; inode type for dev - char
    LI  R5 0                ; size =0
    BL inode_init

    MOV R1 R10         ; 3 return new inited inode ptr for this dev
    POP R10
    POP R9
    POP R8
    POP R7
    POP LR
    RET

devfs_lookup_fail:
    LI R1 0
    POP R10
    POP R9
    POP R8
    POP R7
    POP LR
    RET

;====================================================================
; NSFS VFS driver
;
; NSFS is the writable overlay between devfs and tarfs:
;   devfs_lookup -> nsfs_lookup -> tarfs_lookup
;
; These methods define the ABI and struct shape. The real implementation will
; use BMI opcodes to query/create/delete entries in the host JSON KV store.
;====================================================================

;====================================================================
; nsfs_node_alloc - allocate a node from the pool
; short description:
;   This function searches for a free node in the nsfs_node_used idx array and allocates it. 
;   It returns a pointer to the allocated node if successful, or 0 if no free nodes are available.
;
; Returns:
;   R1 = pointer to node if successful
;   R1 = 0 if no free nodes available       
;====================================================================

nsfs_node_alloc:
    LI R2 0                  ; R2 = node index

nsfs_node_alloc_loop:
    CMP R2 NSFS_MAX_NODES    ;check if we reached the max number of nodes
    BGE nsfs_node_alloc_fail

    SHL R3 R2 2
    LI R4 nsfs_node_used     ;this is the base address of the idx array of used nodes
    ADD R4 R4 R3

    LDW R5 [R4]              ;R4 points to the word in the bitmap, R5 = value of that word
    CMP R5 0
    BEQ nsfs_node_alloc_found

    ADD R2 R2 1
    B nsfs_node_alloc_loop

nsfs_node_alloc_found:
    LI R5 1
    STW R5 [R4]              ; Mark the node as used in the bitmap

    LI R3 NSFS_NODE_SIZEOF
    MUL R6 R2 R3
    LI R1 nsfs_node_pool     ; R1 = base address of the node pool
    ADD R1 R1 R6             ; return pointer to the allocated node ptr=base + index * sizeof(node)
    RET

nsfs_node_alloc_fail:
    LI R1 0
    RET

;=====================================================================
;   nsfs_node_free - free a node back to the pool    
;
;   Input R1 = idx node to free
;=====================================================================

nsfs_node_free:
    LI R2 nsfs_node_pool
    SUB R3 R1 R2

    LI R4 NSFS_NODE_SIZEOF
    DIV R5 R3 R4

    SHL R5 R5 2
    LI R6 nsfs_node_used
    ADD R6 R6 R5

    LI R7 0
    STW R7 [R6]
    RET

;=====================================================================
; nsfs_refresh_index - refresh the NSFS index from the host JSON KV store
;
; Fetches every namespace and rebuilds the object index and derived directory
; tables from the aggregate BMI reply.
;
; in:  R1 = ignored for compatibility with existing callers
; out: R1 = 0 on success, BMI/errno status on failure
;=====================================================================

nsfs_refresh_index:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R12 R1

    LI R1 NSFS_INDEX_ALL
    LI R2 0             
    LI R3 0
    LI R4 0
    CALL bmi_call       ; R1 = status, R2 = payload ptr, R3 = payload size

    CMP R1 0
    BNE nsfs_refresh_done
    ; Payload: namespace_count, namespace IDs, entry_count, entries.
    LI R1 nsfs_index_count
    LI R2 0
    STW R2 [R1]                     ;init index count to 0
    LI R1 nsfs_index_path_next
    LI R2 nsfs_index_path_pool
    STW R2 [R1]           ;init path pool next ptr to start of path pool    
    LI R1 nsfs_dir_count
    LI R2 0
    STW R2 [R1]
    LI R1 nsfs_dir_index_count
    STW R2 [R1]

    LI R8 BMI_BUF_READ
    ADD R8 R8 BMI_HDR_SIZEOF       ; R8 = reply payload cursor
    LDW R9 [R8]                    ; namespace count
    LI R1 MAX_NSFS_NAMESPACES
    CMP R9 R1
    BGT nsfs_refresh_too_many_namespaces
    LI R1 nsfs_namespace_count
    STW R9 [R1]
    ADD R8 R8 4
    LI R10 0                       ; R10 = parsed count R8 = next is at reply payload

nsfs_refresh_namespace_loop:
    CMP R10 R9
    BGE nsfs_refresh_namespaces_done
    LI R1 nsfs_namespace_ids
    LI R2 4
    MUL R2 R10 R2
    ADD R1 R1 R2
    LDW R2 [R8]
    STW R2 [R1]
    ADD R8 R8 4
    ADD R10 R10 1
    B nsfs_refresh_namespace_loop

nsfs_refresh_namespaces_done:
    LDW R9 [R8]                    ; total entry count across namespaces
    ADD R8 R8 4
    LI R10 0

nsfs_refresh_loop:                 ;fill the nsfs_index_table with entries from the reply payload
    CMP R10 R9
    BGE nsfs_refresh_success
    LI R1 MAX_NSFS_INDEX_ENTRIES
    CMP R10 R1
    BGE nsfs_refresh_index_full

    LI R11 NSFS_INDEX_ENTRY_SIZEOF
    MUL R11 R10 R11
    LI R6 nsfs_index_table
    ADD R11 R6 R11                 ; R11 = &nsfs_index_table[R10], R8 = &reply_payload[R8]

    LDW R1 [R8 + NSFS_WIRE_NS]
    STW R1 [R11 + NSFS_INDEX_NS]
    LDW R1 [R8 + NSFS_WIRE_TYPE]    ;copy payload wire entries to index entries elements
    STW R1 [R11 + NSFS_INDEX_TYPE]
    LDW R1 [R8 + NSFS_WIRE_SIZE]
    STW R1 [R11 + NSFS_INDEX_SIZE]
    LDW R1 [R8 + NSFS_WIRE_VERSION]
    STW R1 [R11 + NSFS_INDEX_VERSION]
    LDW R5 [R8 + NSFS_WIRE_PATH_LEN]
    STW R5 [R11 + NSFS_INDEX_PATH_LEN]
    ADD R8 R8 NSFS_WIRE_HDR_SIZEOF  ; move R8 to the start of the path bytes in the wire payload

    ; Copy path bytes to path pool and append a NUL for strcmp.
    LI R6 nsfs_index_path_next    ;get next ptr in path pool blob
    LDW R1 [R6]
    STW R1 [R11 + NSFS_INDEX_PATH]; save path ptr in nsfs_index_table[] entry
    MOV R2 R8                     ; R2(R8) = source path ptr in wire payload
    MOV R3 R5               ; R3(R5) = path_len, R1 = dest path ptr in path pool blob
    BL memcpy               ; save path bytes to path pool blob
    LI R2 0
    STB R2 [R1]             ; append NUL to path in path pool blob
    ADD R1 R1 1
    LI R6 nsfs_index_path_next  ; update next ptr in R1 for path in path pool blob
    STW R1 [R6]

    ; Advance wire cursor by path_len rounded up to 4 bytes.
    ADD R8 R8 R5
    ADD R8 R8 3
    LI R6 0xFFFFFFFC
    AND R8 R8 R6

    ADD R10 R10 1
    B nsfs_refresh_loop

nsfs_refresh_success:
    LI R1 nsfs_index_count
    STW R10 [R1]        ;update index count to parsed count
    BL nsfs_build_dir_cache_all
    CMP R1 0
    BNE nsfs_refresh_done
    LI R1 0
    B nsfs_refresh_done

nsfs_refresh_too_many_namespaces:
    LI R1 ERR_NOSPC
    B nsfs_refresh_done

nsfs_refresh_index_full:
    LI R1 ERR_NOSPC

nsfs_refresh_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;=====================================================================
; nsfs_lookup - lookup a pathname in the NSFS index table
; short description:
;   This function searches for a given pathname in the NSFS index table. If found, 
; it allocates a new nsfs_node, initializes it with the corresponding index entry data, and then
;    allocates a new inode for the node. The inode is initialized with the nsfs_node and its type.
; 
; in:  R1 = pathname
; out: R1 = inode ptr if present in NSFS overlay, or 0 if not found
;=====================================================================

nsfs_lookup:
    PUSH LR
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1                       ; pathname
    LI R9 nsfs_index_table          ; start of index table
    LI R10 nsfs_index_count         ; count of items in index table
    LDW R10 [R10]

nsfs_lookup_loop:
    CMP R10 0
    BEQ nsfs_lookup_not_found

    LDW R1 [R9 + NSFS_INDEX_NS]
    CMP R1 NSFS_DEFAULT_NS
    BNE nsfs_lookup_next

    MOV R1 R8
    LDW R2 [R9 + NSFS_INDEX_PATH]
    BL path_match                  ; accept directory paths with/without final slash
    CMP R1 1
    BNE nsfs_lookup_next
    CMP R2 0
    BEQ nsfs_lookup_found
    LDW R1 [R9 + NSFS_INDEX_TYPE]
    CMP R1 NSFS_TYPE_DIR
    BEQ nsfs_lookup_found

nsfs_lookup_next:
    ADD R9 R9 NSFS_INDEX_ENTRY_SIZEOF
    SUB R10 R10 1
    B nsfs_lookup_loop

nsfs_lookup_found:
    BL nsfs_node_alloc              ; allocate a new nsfs node
    CMP R1 0
    BEQ nsfs_lookup_not_found
    MOV R11 R1                      ; nsfs node

    LDW R1 [R9 + NSFS_INDEX_NS]
    STW R1 [R11 + NSFS_NODE_NAMESPACE]
    ; The index path pool is rebuilt by nsfs_refresh_index. Keep open vnode
    ; paths stable by copying each pathname into its node-owned storage.
    LDW R7 [R9 + NSFS_INDEX_PATH]
    MOV R1 R7
    BL get_path_len
    ADD R3 R1 1
    MOV R2 R7
    MOV R1 R11
    ADD R1 R1 NSFS_NODE_PATH_BUF
    STW R1 [R11 + NSFS_NODE_PATH]
    BL memcpy
    LDW R1 [R9 + NSFS_INDEX_TYPE]
    CMP R1 NSFS_TYPE_DIR
    BEQ nsfs_lookup_type_dir
    LI R12 INODE_REG
    B nsfs_lookup_type_done
nsfs_lookup_type_dir:
    LI R12 INODE_DIR
nsfs_lookup_type_done:
    STW R12 [R11 + NSFS_NODE_TYPE]  ;node type DIR or REG
    LDW R7  [R9 + NSFS_INDEX_SIZE]
    STW R7  [R11 + NSFS_NODE_SIZE]
    ;LDW R1 [R9 + NSFS_INDEX_PATH_LEN]
    LI  R1 O_RDWR ;when created we set here rd/wr should be copied from open flags normally
    STW R1 [R11 + NSFS_NODE_FLAGS]

    BL inode_alloc
    CMP R1 0
    BEQ nsfs_lookup_free_node

    MOV R10 R1                      ; inode
    LI  R2 nsfs_ops                 ; nsfs ops table
    MOV R3 R11                      ; nsfs node as inode_private data
    MOV R4 R12                      ; inode type (DIR or REG)
    MOV R5 R7                       ; file size.
    BL inode_init
    MOV R1 R10
    B nsfs_lookup_done

nsfs_lookup_free_node:
    MOV R1 R11
    BL nsfs_node_free

nsfs_lookup_not_found:
    LI R1 0

nsfs_lookup_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP LR
    RET
;=====================================================================
; nsfs_open - open a file in the NSFS overlay
; in:  R1 = file ptr
; out: R1 = 0
;=====================================================================

nsfs_open:
    PUSH LR
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8 R1
    LDW R9 [R8 + FILE_FLAGS]
    MOV R1 R9
    AND R1 R1 O_TRUNC
    CMP R1 0
    BEQ nsfs_open_success

    MOV R1 R9
    AND R1 R1 O_ACCMODE
    CMP R1 O_RDONLY
    BEQ nsfs_open_access

    LDW R9 [R8 + FILE_INODE]
    LDW R1 [R9 + INODE_TYPE]
    LI R2 INODE_REG
    CMP R1 R2
    BNE nsfs_open_isdir
    LDW R9 [R9 + INODE_PRIVATE]
    CMP R9 0
    BEQ nsfs_open_io

    LDW R1 [R9 + NSFS_NODE_PATH]
    BL get_path_len
    MOV R6 R1

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R7, R5
    STW R6 [R7]
    MOV R1 R7
    ADD R1 R1 4
    LDW R2 [R9 + NSFS_NODE_PATH]
    MOV R3 R6
    BL memcpy

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R2, R5
    MOV R1 FILE_REWRITE
    MOV R3 R6
    ADD R3 R3 4
    LDW R4 [R9 + NSFS_NODE_NAMESPACE]
    CALL bmi_call
    CMP R1 0
    BNE nsfs_open_io

    LI R1 NSFS_DEFAULT_NS
    BL nsfs_refresh_index
    CMP R1 0
    BNE nsfs_open_io

    LI R1 0
    STW R1 [R9 + NSFS_NODE_SIZE]
    LDW R2 [R8 + FILE_INODE]
    STW R1 [R2 + INODE_SIZE]
    STW R1 [R8 + FILE_OFFSET]
    B nsfs_open_done

nsfs_open_access:
    LI R1 ERR_ACCES
    B nsfs_open_done
nsfs_open_isdir:
    LI R1 ERR_ISDIR
    B nsfs_open_done
nsfs_open_io:
    LI R1 ERR_IO
    B nsfs_open_done
nsfs_open_success:
    LI R1 0
nsfs_open_done:
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP LR
    RET
;=====================================================================
; nsfs_close
; in:  R1 = file ptr
; out: R1 = 0
;=====================================================================

nsfs_close:
    LI R1 0
    RET

;=====================================================================
; nsfs_read
; in:  R1 = file ptr, R2 = user buffer, R3 = length
; out: R1 = bytes read or errno
;=====================================================================

nsfs_read:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1
    MOV R9 R2
    MOV R10 R3

    CMP R10 0
    BEQ nsfs_read_eof

    PUSH R8
    PUSH R9
    MOV R1 R9
    MOV R2 R10
    LI R3 1                    ; destination must be user-writable
    BL user_buffer_valid_range
    POP R9
    POP R8
    CMP R1 1
    BNE nsfs_read_fault

    LDW R11 [R8 + FILE_INODE]
    LDW R5  [R11 + INODE_TYPE]
    LDW R11 [R11 + INODE_PRIVATE]
     ; ---- check if this is a directory ----
    LI  R2 INODE_DIR
    CMP R5 R2
    ; CMP R5 INODE_DIR - this will result inerror as command will be assembled in decimal number
    BEQ nsfs_read_dir

    LDW R12 [R8 + FILE_OFFSET]
    LDW R4  [R11 + NSFS_NODE_SIZE]

    CMP R12 R4
    BGEU nsfs_read_eof

    SUB R4 R4 R12             ; bytes remaining
    CMP R10 R4
    BLEU nsfs_read_count_ready
    MOV R10 R4

nsfs_read_count_ready:

;read file from nsfs 
; call bmi_read_file with the file's index and offset to get the data from the host
    MOV R1 R11                ; NSFS node
    MOV R2 R12                ; file offset
    MOV R3 R10                ; clipped read length
    MOV R4 R9                 ; user destination
    BL  nsfs_bmi_read_file
    CMP R1 0
    BLT nsfs_read_done

    ADD R12 R12 R1
    STW R12 [R8 + FILE_OFFSET]
    B nsfs_read_done

nsfs_read_dir:
    ; directory read – call our dir read function
    MOV R1 R8
    MOV R2 R9
    MOV R3 R10
    BL nsfs_readdir
    B nsfs_read_done   ; jump to the common return path

nsfs_read_fault:
    LI R1 ERR_FAULT
    B nsfs_read_done

nsfs_read_eof:
    LI R1 0

nsfs_read_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

nsfs_bmi_read_file:
    ;=====================================================================
    ; bmi_read_file - read file data from the host via BMI
    ; in:  R1 = nsfs node, R2 = offset, R3 = length, R4 = user destination
    ; out: R1 = bytes read or errno
    ;=====================================================================
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1              ; nsfs node
    MOV R9 R2              ; offset
    MOV R10 R3             ; length
    MOV R11 R4             ; current user destination
    LI R12 0               ; total bytes copied

bmi_read_file_loop:
    CMP R10 0
    BEQ bmi_read_file_done

    LI R7 BMI_BUF_WRITE
    ADD R7 R7 BMI_HDR_SIZEOF
    LDW R1 [R8 + NSFS_NODE_PATH]
    BL get_path_len
    MOV R6 R1                          ; path_len
    STW R6 [R7]                        ; u32 path_len
    STW R9 [R7 + 4]                    ; u32 offset

    LI R5 4084                         ; max BMI reply payload = 4096 - header
    CMP R10 R5
    BLEU bmi_read_file_chunk_ready
    B bmi_read_file_chunk_store
bmi_read_file_chunk_ready:
    MOV R5 R10
bmi_read_file_chunk_store:
    STW R5 [R7 + 8]                    ; u32 requested length

    ADD R1 R7 12
    LDW R2 [R8 + NSFS_NODE_PATH]
    MOV R3 R6
    BL memcpy

    LI R1 BMI_READ_FILE
    MOV R2 R7
    ADD R3 R6 12
    LDW R4 [R8 + NSFS_NODE_NAMESPACE]
    CALL bmi_call          ; call BMI to read file data
    CMP R1 0
    BNE bmi_read_file_fail

    LI R4 BMI_BUF_READ
    LDW R5 [R4 + BMI_HDR_PAYLOAD_LEN]  ; actual bytes returned
    CMP R5 0
    BEQ bmi_read_file_done
    ADD R4 R4 BMI_HDR_SIZEOF
    MOV R1 R11
    MOV R2 R5
    BL copy_to_user

    ADD R12 R12 R1
    ADD R9 R9 R1
    ADD R11 R11 R1
    SUB R10 R10 R1
    CMP R1 R5
    BNE bmi_read_file_done
    B bmi_read_file_loop

bmi_read_file_done:
    MOV R1 R12
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

bmi_read_file_fail:
    LI  R1 ERR_IO
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET
;=====================================================================
; nsfs_write
; in:  R1 = file ptr, R2 = user buffer, R3 = length
; out: R1 = bytes written or errno
;=====================================================================
nsfs_write:
    PUSH LR
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1                  ; file*
    MOV R9 R2                  ; current user source
    MOV R10 R3                 ; bytes remaining
    LI R11 0                   ; total bytes written

    CMP R10 0
    BEQ nsfs_write_done

    LDW R12 [R8 + FILE_INODE]
    LDW R1 [R12 + INODE_TYPE]
    LI R2 INODE_DIR
    CMP R1 R2
    BEQ nsfs_write_isdir

    LDW R12 [R12 + INODE_PRIVATE]      ; nsfs node
    CMP R12 0
    BEQ nsfs_write_io

    LDW R1 [R12 + NSFS_NODE_PATH]
    BL get_path_len
    MOV R6 R1                          ; path_len

    LI R2 KBUFFER_SIZE
    SUB R2 R2 4
    CMP R6 R2
    BGE nsfs_write_inval

nsfs_write_loop:
    CMP R10 0
    BEQ nsfs_write_done

    ; chunk = min(remaining, KBUFFER_SIZE - 4 - path_len)
    LI R7 KBUFFER_SIZE
    SUB R7 R7 4
    SUB R7 R7 R6
    CMP R10 R7
    BGT nsfs_write_chunk_ready
    MOV R7 R10
nsfs_write_chunk_ready:

    MOV R1 R9
    MOV R2 R7
    LI R3 0                            ; read from user source
    BL user_buffer_valid_range
    CMP R1 1
    BNE nsfs_write_fault

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R4, R5            ; payload buffer
    STW R6 [R4]                        ; u32 path_len

    MOV R1 R4
    ADD R1 R1 4
    LDW R2 [R12 + NSFS_NODE_PATH]
    MOV R3 R6
    BL memcpy

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R4, R5
    ADD R4 R4 4
    ADD R4 R4 R6                       ; data destination
    MOV R1 R9
    MOV R2 R7
    BL copy_from_user
    CMP R1 R7
    BNE nsfs_write_fault

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R2, R5            ; bmi payload source
    MOV R1 FILE_APPEND
    ADD R3 R7 R6
    ADD R3 R3 4
    LDW R4 [R12 + NSFS_NODE_NAMESPACE]
    CALL bmi_call
    CMP R1 0
    BNE nsfs_write_io

    ADD R11 R11 R7
    ADD R9 R9 R7
    SUB R10 R10 R7

    LDW R1 [R8 + FILE_OFFSET]
    ADD R1 R1 R7
    STW R1 [R8 + FILE_OFFSET]
    LDW R1 [R12 + NSFS_NODE_SIZE]
    ADD R1 R1 R7
    STW R1 [R12 + NSFS_NODE_SIZE]

    B nsfs_write_loop

nsfs_write_done:
    LI R1 NSFS_DEFAULT_NS
    BL nsfs_refresh_index
    MOV R1 R11
    B nsfs_write_return

nsfs_write_fault:
    LI R1 ERR_FAULT
    B nsfs_write_return

nsfs_write_isdir:
    LI R1 ERR_ISDIR
    B nsfs_write_return

nsfs_write_inval:
    LI R1 ERR_INVAL
    B nsfs_write_return

nsfs_write_io:
    LI R1 ERR_IO

nsfs_write_return:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP LR
    RET
;=====================================================================
; nsfs_readdir - read next directory entries from NSFS overlay
; in:  R1 = file ptr, R2 = userspace dirent buffer
; out: R1 = 1 entry, 0 EOF, or errno
;=====================================================================
nsfs_readdir:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R2              ; R8 = userspace dirent buffer ptr
    PUSH R8
    MOV R12 R1             ; R12 = file ptr

    LI R3 DIRENT_SIZEOF
    MOV R1 R8
    LI R2 DIRENT_SIZEOF
    LI R3 1
    BL user_buffer_valid_range
    CMP R1 1
    BNE nsfs_readdir_fault

    LDW R4 [R12 + FILE_INODE]
    LDW R5 [R4 + INODE_PRIVATE]
    CMP R5 0
    BEQ nsfs_readdir_eof_no_node
    LDW R10 [R5 + NSFS_NODE_NAMESPACE]
    LDW R2 [R5 + NSFS_NODE_PATH]
    MOV R1 R10
    BL nsfs_find_dir_id
    LI R2 -1
    CMP R1 R2
    BEQ nsfs_readdir_invalid_dir
    MOV R9 R1
    LDW R11 [R12 + FILE_OFFSET]

nsfs_readdir_scan:
    LI R1 nsfs_dir_index_count
    LDW R1 [R1]
    CMP R11 R1
    BGE nsfs_readdir_eof

    LI R7 NSFS_DIR_IDX_SIZEOF
    MUL R7 R11 R7
    LI R6 nsfs_dir_index
    ADD R7 R6 R7

    LDW R1 [R7 + NSFS_DIR_IDX_NS]
    CMP R1 R10
    BNE nsfs_readdir_next
    LDW R1 [R7 + NSFS_DIR_IDX_PARENT]
    CMP R1 R9
    BNE nsfs_readdir_next

    LDW R8 [R7 + NSFS_DIR_IDX_INDEX]

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R1, R5

    LI R3 NSFS_INDEX_ENTRY_SIZEOF
    MUL R3 R8 R3
    LI R6 nsfs_index_table
    ADD R3 R6 R3

    MOV R2 R8
    ADD R2 R2 1
    STW R2 [R1 + DIRENT_INODE]
    LDW R2 [R3 + NSFS_INDEX_SIZE]
    STW R2 [R1 + DIRENT_SIZE]
    LDW R2 [R7 + NSFS_DIR_IDX_TYPE]
    CMP R2 NSFS_TYPE_DIR
    BEQ nsfs_readdir_type_dir
    LI R2 DT_REG
    B nsfs_readdir_type_done
nsfs_readdir_type_dir:
    LI R2 DT_DIR
nsfs_readdir_type_done:
    STW R2 [R1 + DIRENT_TYPE]

    ADD R2 R11 1
    STW R2 [R12 + FILE_OFFSET]

    LDW R2 [R7 + NSFS_DIR_IDX_NAME]
    ADD R3 R1 DIRENT_NAME
    LI R6 0
nsfs_readdir_copy_name:
    CMP R6 63
    BGE nsfs_readdir_copy_done
    LDB R5 [R2 + R6]
    CMP R5 0
    BEQ nsfs_readdir_copy_done
    CMP R5 47
    BEQ nsfs_readdir_copy_done
    STB R5 [R3 + R6]
    ADD R6 R6 1
    B nsfs_readdir_copy_name
nsfs_readdir_copy_done:
    LI R5 0
    STB R5 [R3 + R6]

    LI R2 DIRENT_SIZEOF
    MOV R4 R1
    POP R1
    BL copy_to_user
    CMP R1 DIRENT_SIZEOF
    BNE nsfs_readdir_fault_after_pop
    MOV R1 DIRENT_SIZEOF
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

nsfs_readdir_next:
    ADD R11 R11 1
    B nsfs_readdir_scan

nsfs_readdir_eof:
    STW R11 [R12 + FILE_OFFSET]

nsfs_readdir_eof_no_node:
    POP R1
    LI R1 0
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

nsfs_readdir_invalid_dir:
    POP R1
    LI R1 ERR_INVAL
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

nsfs_readdir_fault:
    POP R1
nsfs_readdir_fault_after_pop:
    LI R1 ERR_FAULT
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET
;=====================================================================
; nsfs_create - create a new file in the NSFS overlay
; in:  R1 = pathname, R2 = mode/type flags, R3 namespace (in future, for now we use default namespace only)
; out: R1 = inode ptr if created, or errno 
;=====================================================================
nsfs_create:
    PUSH LR
    PUSH R6
    PUSH R8
    PUSH R9
    PUSH R10
    MOV  R8  R1
    MOV  R9  R2
    MOV  R10 R3
    LI   R10 NSFS_DEFAULT_NS         ; Defaut NS for now
  ;  MOV  R6  R10                      ; namespace
    ; TODO: FILE_CREATE over BMI, then nsfs_lookup can materialize inode.
    MOV  R2  R8                       ; R2 = pathname
    BL   get_path_len                 ; get length of the pathname string
    mov  R3 R1                        ; R3 = length of the pathname string
    ; create a new nsfs_node and add it to the index table, then call nsfs_lookup to get the inode
    MOV  R1 FILE_CREATE              ;opcode FILE_CREATE
    MOV  R4 R10                        ; at this time we work with default namespace only
    CALL bmi_call                   ;bmi_call adds the new file to the host JSON KV store, so after nsfs_refresh_index, nsfs_lookup will find it    
    ;check bmi_call return status
    CMP  R1 0
    BNE  nsfs_create_fail
    ; refresh the index table
    MOV R1 R10                        ; at this time we work with default namespace only
    BL nsfs_refresh_index
    CMP R1 0
    BNE nsfs_create_fail
    ;file created, now lookup the new file in the index table to get its inode
    MOV R1 R8
    ; find file and create inode for the newly created file
    BL nsfs_lookup
    cmp R1 0
    BEQ nsfs_create_fail    
    ;inode found, return inode ptr in R1
    POP R10
    POP R9
    POP R8
    POP R6    
    POP LR
    RET

nsfs_create_fail:
    LI R1 ERR_NOENT
    POP R10
    POP R9
    POP R8
    POP R6
    POP LR      
    RET 

;=====================================================================
; get_path_len - get length of a NUL-terminated string
; in:  R1 = pointer to string
; out: R1 = length of string (not including NUL)
;=====================================================================
get_path_len:
    PUSH LR
    PUSH R2
    PUSH R3
    LI R2 0
get_path_len_loop:
    LDB R3 [R1 + R2]
    CMP R3 0
    BEQ get_path_len_done
    ADD R2 R2 1
    B get_path_len_loop
get_path_len_done:  
    MOV R1 R2
    POP R3
    POP R2
    POP LR
    RET

;=====================================================================
; nsfs_unlink - remove a file from the NSFS overlay
; in:  R1 = pathname R3 = NS
; out: R1 = 0 or errno
;=====================================================================

nsfs_unlink:
    PUSH LR
    PUSH R6
    PUSH R8
    PUSH R9
    PUSH R10
    MOV  R8  R1
    MOV  R9  R2
    MOV  R10 R3
    LI   R10 NSFS_DEFAULT_NS         ; Defaut NS for now
    ; TODO: FILE_DELETE over BMI and create whiteout when shadowing tarfs.
    ; in future
    MOV  R2  R8                       ; R2 = pathname
    BL   get_path_len                 ; get length of the pathname string
    mov  R3 R1                        ; R3 = length of the pathname string
    ; bmi_call removes the object from the host JSON KV store.
    ; After nsfs_refresh_index, nsfs_lookup will no longer find it.
    MOV  R1 FILE_DELETE              ;opcode FILE_DELETE
    MOV  R4 R10                        ; at this time we work with default namespace only
    CALL bmi_call                   ;bmi_call adds the new file to the host JSON KV store, so after nsfs_refresh_index, nsfs_lookup will find it    
    ;check bmi_call return status
    CMP  R1 0
    BNE  nsfs_unlink_fail
    ; refresh the index table
    MOV R1 R10                        ; at this time we work with default namespace only
    BL nsfs_refresh_index
    CMP R1 0
    BNE nsfs_unlink_fail
    ;file deleted we done here now lookup is needed
    POP R10
    POP R9
    POP R8
    POP R6    
    POP LR
    RET

nsfs_unlink_fail:
    LI R1 ERR_NOENT
    POP R10
    POP R9
    POP R8
    POP R6
    POP LR      
    RET 

;=====================================================================
; nsfs_mkdir - create a new directory in the NSFS overlay
;
; in:  R1 = pathname
;      R2 = namespace
;
; out: R1 = 0 successful lookup - success, or errno
;=====================================================================

nsfs_mkdir:
    PUSH LR
    PUSH R6
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8  R1                  ; pathname
    MOV R10 R2                 ; namespace

    LI  R10 NSFS_DEFAULT_NS    ; default namespace for now

    MOV R2 R8
    BL  get_path_len
    
    MOV R3 R1
    LI  R1 DIR_CREATE
    MOV R4 R10
    CALL bmi_call
    CMP R1 0
    BNE nsfs_mkdir_fail

    MOV R1 R10
    BL  nsfs_refresh_index
    CMP R1 0
    BNE nsfs_mkdir_fail

   ; probably we dont need to search for created dir if bmi_call and refresh are success
   ; MOV R1 R8
   ; BL  nsfs_lookup
   ; CMP R1 0
   ; BEQ nsfs_mkdir_fail

    POP R10
    POP R9
    POP R8
    POP R6
    POP LR
    RET

nsfs_mkdir_fail:
    LI R1 ERR_NOENT
    POP R10
    POP R9
    POP R8
    POP R6
    POP LR
    RET

;=========================================================
; nsfs_rmdir
; in:  R1 = pathname R2 = NS
; out: R1 = 0 or errno
;=========================================================
nsfs_rmdir:
    PUSH LR
    PUSH R6
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8 R1                  ; pathname
    MOV R10 R2                 ; namespace

    LI  R10 NSFS_DEFAULT_NS    ; default namespace for now

    MOV R2 R8
    BL  get_path_len
    MOV R3 R1

    LI  R1 DIR_DELETE
    MOV R4 R10

    CALL bmi_call

    CMP R1 0
    BNE nsfs_rmdir_fail

    MOV R1 R10
    BL  nsfs_refresh_index

    CMP R1 0
    BNE nsfs_rmdir_fail
    ; R1 = 0 here
    ; we dont need to make extra nsfs_lookup call here 
    ;as we just deleted the directory and we dont need 
    ;to return inode ptr for it
  ;  MOV R1 R8
  ;  BL  nsfs_lookup

  ;  CMP R1 0
  ;  BNE nsfs_rmdir_fail

    POP R10
    POP R9
    POP R8
    POP R6
    POP LR
    RET

nsfs_rmdir_fail:
    LI R1 ERR_NOENT
    POP R10
    POP R9
    POP R8
    POP R6
    POP LR
    RET

;=====================================================================
; nsfs_build_dir_cache_all
;
; Build the derived NSFS directory table and child index from the object
; index. This mirrors the TARFS dir_table/dir_index design: lookup keeps
; using nsfs_index_table, while readdir walks immediate children instead of
; reparsing path strings on every call.
;
; out: R1 = 0
;=====================================================================
nsfs_build_dir_cache_all:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; Rebuild from scratch so deleted/changed entries cannot leave stale IDs.
    ; Directory IDs are array indices; child entries store those IDs as parents.
    LI R1 nsfs_dir_count
    LI R2 0
    STW R2 [R1]
    LI R1 nsfs_dir_index_count
    LI R2 0
    STW R2 [R1]

    ; Seed the default root even when the namespace has no indexed objects.
    ; The namespace loop below adds one root per reported namespace; the
    ; duplicate default root is ignored by nsfs_add_dir_to_cache.
    LI R1 NSFS_DEFAULT_NS
    LI R2 nsfs_root_path
    BL nsfs_add_dir_to_cache
    LI R2 -1
    CMP R1 R2
    BEQ nsfs_build_dir_cache_full

    ; Add roots first so every namespace has a parent for top-level objects.
    LI R8 0

nsfs_build_root_loop:
    LI R1 nsfs_namespace_count
    LDW R1 [R1]
    CMP R8 R1
    BGE nsfs_build_dir_table_start

    ; R8 is the namespace_ids[] index; each call either finds the existing
    ; root or appends it and returns its directory ID in R1.
    LI R1 nsfs_namespace_ids
    LI R2 4
    MUL R2 R8 R2
    ADD R1 R1 R2
    LDW R1 [R1]
    LI R2 nsfs_root_path
    BL nsfs_add_dir_to_cache
    LI R2 -1
    CMP R1 R2
    BEQ nsfs_build_dir_cache_full
    ADD R8 R8 1
    B nsfs_build_root_loop

nsfs_build_dir_table_start:
    ; Add every explicitly indexed directory before building child links.
    ; R8 is the object index and R9 points at nsfs_index_table[R8].
    LI R8 0                            ; object index number
    LI R9 nsfs_index_table

nsfs_build_dir_table_loop:
    LI R1 nsfs_index_count
    LDW R1 [R1]
    CMP R8 R1
    BGE nsfs_build_child_index_start

    LDW R1 [R9 + NSFS_INDEX_TYPE]
    CMP R1 NSFS_TYPE_DIR
    BNE nsfs_build_dir_table_next

    LDW R1 [R9 + NSFS_INDEX_NS]
    LDW R2 [R9 + NSFS_INDEX_PATH]
    BL nsfs_add_dir_to_cache
    LI R2 -1
    CMP R1 R2
    BEQ nsfs_build_dir_cache_full

nsfs_build_dir_table_next:
    ADD R9 R9 NSFS_INDEX_ENTRY_SIZEOF
    ADD R8 R8 1
    B nsfs_build_dir_table_loop

nsfs_build_child_index_start:
    ; For each indexed object, resolve its immediate parent and append one
    ; child record. R8 remains the object's index for NSFS_DIR_IDX_INDEX.
    LI R8 0
    LI R9 nsfs_index_table

nsfs_build_child_index_loop:
    LI R1 nsfs_index_count
    LDW R1 [R1]
    CMP R8 R1
    BGE nsfs_build_dir_cache_done

    LDW R1 [R9 + NSFS_INDEX_NS]
    LDW R2 [R9 + NSFS_INDEX_PATH]
    BL nsfs_find_parent_dir

    LI R4 -1
    CMP R1 R4
    BEQ nsfs_build_child_index_next

    ; R1 = parent dir ID, R2 = basename pointer, R3 = NSFS file/dir type.
    MOV R10 R1
    LDW R11 [R9 + NSFS_INDEX_NS]
    LI R4 nsfs_dir_index_count
    LDW R5 [R4]
    LI R1 MAX_NSFS_DIR_ENTRIES
    CMP R5 R1
    BGE nsfs_build_dir_cache_full

    LI R6 NSFS_DIR_IDX_SIZEOF
    MUL R6 R5 R6
    LI R7 nsfs_dir_index
    ADD R7 R7 R6
    STW R11 [R7 + NSFS_DIR_IDX_NS]
    STW R10 [R7 + NSFS_DIR_IDX_PARENT]
    STW R2  [R7 + NSFS_DIR_IDX_NAME]
    STW R8  [R7 + NSFS_DIR_IDX_INDEX]
    STW R3  [R7 + NSFS_DIR_IDX_TYPE]
    ADD R5 R5 1
    STW R5 [R4]

nsfs_build_child_index_next:
    ADD R9 R9 NSFS_INDEX_ENTRY_SIZEOF ;current index entry ptr
    ADD R8 R8 1 ;current index entry number
    B nsfs_build_child_index_loop

nsfs_build_dir_cache_done:
    LI R1 0
    B nsfs_build_dir_cache_return

nsfs_build_dir_cache_full:
    ; Do not expose a partially rebuilt cache if either fixed-size table fills.
    LI R1 nsfs_dir_count
    LI R2 0
    STW R2 [R1]
    LI R1 nsfs_dir_index_count
    STW R2 [R1]
    LI R1 ERR_NOSPC

nsfs_build_dir_cache_return:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET


;=====================================================================
; nsfs_add_dir_to_cache: Add a directory to the derived dir_table if not already present
; in:  R1 = namespace, R2 = directory path
; out: R1 = dir id, or -1 if full
;=====================================================================
nsfs_add_dir_to_cache:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R12

    ; Preserve the key while the lookup helper reuses argument registers.
    MOV R12 R2
    MOV  R8 R1

    ; Reuse an existing namespace/path pair to keep directory IDs unique.
    ; R1 is the existing ID, or -1 when the pair is not in the table.
    BL nsfs_find_dir_id
    LI R2 -1
    CMP R1 R2
    BNE nsfs_add_dir_done

    ; A new ID is the current count, so IDs stay dense from zero upward.
    LI R9 nsfs_dir_count
    LDW R10 [R9]
    LI R1 MAX_NSFS_DIRS
    CMP R10 R1
    BGE nsfs_add_dir_full

    LI R1 NSFS_DIR_SIZEOF
    MUL R1 R10 R1
    LI R2 nsfs_dir_table
    ADD R2 R2 R1    ; R2 = &nsfs_dir_table[dir_count]

    ; Store namespace and path together; paths may be shared across namespaces.
    STW R8  [R2 + NSFS_DIR_NS]
    STW R12 [R2 + NSFS_DIR_PATH]
    LI R1 0
    STW R1  [R2 + NSFS_DIR_FLAGS]

    MOV R1 R10
    ADD R10 R10 1
    STW R10 [R9]    ;Dir count incremented
    B nsfs_add_dir_done

nsfs_add_dir_full:
    LI R1 -1

nsfs_add_dir_done:
    POP R12
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;=====================================================================
; nsfs_find_dir_id: Find the ID of a directory in the cache (derived dir_table)
; in:  R1 = namespace, R2 = directory path
; out: R1 = dir id, or -1
;=====================================================================
nsfs_find_dir_id:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    ; Search by the full composite key (namespace, exact path), not path alone.
    ; R10 is the candidate ID and therefore the dir_table array index.
    MOV R8 R1
    MOV R9 R2
    LI R10 0

nsfs_find_dir_loop:
    LI R11 nsfs_dir_count
    LDW R11 [R11]
    CMP R10 R11
    BGE nsfs_find_dir_not_found

    ; Compute &nsfs_dir_table[R10] and skip entries from other namespaces.
    LI R1 NSFS_DIR_SIZEOF
    MUL R1 R10 R1
    LI R11 nsfs_dir_table
    ADD R11 R11 R1

    LDW R1 [R11 + NSFS_DIR_NS]
    CMP R1 R8
    BNE nsfs_find_dir_next

    MOV R1 R9
    LDW R2 [R11 + NSFS_DIR_PATH]
    BL strcmp
    CMP R1 1
    BEQ nsfs_find_dir_found

nsfs_find_dir_next:
    ADD R10 R10 1
    B nsfs_find_dir_loop

nsfs_find_dir_found:
    MOV R1 R10
    B nsfs_find_dir_done

nsfs_find_dir_not_found:
    LI R1 -1

nsfs_find_dir_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;=====================================================================
; nsfs_path_is_child
; in:  R1 = parent path, R2 = object path
; out: R1 = 1 and R2 = child name when the object is an immediate child
;=====================================================================
nsfs_path_is_child:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    ; Match the parent prefix, then accept only one remaining path component.
    ; The returned R2 points at that component in the original object path.
    MOV R8 R1
    MOV R9 R2

nsfs_path_child_compare:
    LDB R10 [R8]
    LDB R11 [R9]
    CMP R10 0
    BEQ nsfs_path_child_parent_matched
    CMP R10 R11
    BNE nsfs_path_child_no
    ADD R8 R8 1
    ADD R9 R9 1
    B nsfs_path_child_compare

nsfs_path_child_parent_matched:
    ; An exact parent path is not its own child. For root "/", the previous
    ; character test below recognizes the slash already consumed as the prefix.
    CMP R11 0
    BEQ nsfs_path_child_no

    SUB R1 R8 1
    LDB R1 [R1]
    LI R5 47
    CMP R1 R5
    BEQ nsfs_path_child_component_start

    CMP R11 R5
    BNE nsfs_path_child_no
    ADD R9 R9 1
    LDB R11 [R9]
    CMP R11 0
    BEQ nsfs_path_child_no

nsfs_path_child_component_start:
    MOV R2 R9

nsfs_path_child_scan:
    ; A single trailing slash is allowed for directory paths; another
    ; component after a slash means this object is not an immediate child.
    LDB R10 [R9]
    CMP R10 0
    BEQ nsfs_path_child_yes
    LI R5 47
    CMP R10 R5
    BNE nsfs_path_child_advance
    ADD R9 R9 1
    LDB R10 [R9]
    CMP R10 0
    BEQ nsfs_path_child_yes
    B nsfs_path_child_no

nsfs_path_child_advance:
    ADD R9 R9 1
    B nsfs_path_child_scan

nsfs_path_child_yes:
    LI R1 1
    B nsfs_path_child_done

nsfs_path_child_no:
    LI R1 0

nsfs_path_child_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;=====================================================================
; nsfs_find_parent_dir
; in:  R1 = namespace, R2 = object path
; out: R1 = parent dir id, R2 = basename ptr, R3 = object type
;=====================================================================
nsfs_find_parent_dir:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; Find a matching parent directory in this namespace, then resolve the
    ; object's own index entry so the result also includes its stored type.
    MOV R8 R1                          ; namespace
    MOV R9 R2                          ; object path
    LI R10 0

nsfs_find_parent_loop:
    LI R11 nsfs_dir_count
    LDW R11 [R11]
    CMP R10 R11
    BGE nsfs_find_parent_fail

    ; R10 is a directory ID; ignore directories belonging to other namespaces.
    LI R1 NSFS_DIR_SIZEOF
    MUL R1 R10 R1
    LI R11 nsfs_dir_table
    ADD R11 R11 R1

    LDW R1 [R11 + NSFS_DIR_NS]
    CMP R1 R8
    BNE nsfs_find_parent_next

    LDW R1 [R11 + NSFS_DIR_PATH]
    MOV R2 R9
    BL nsfs_path_is_child
    CMP R1 1
    BEQ nsfs_find_parent_found

nsfs_find_parent_next:
    ADD R10 R10 1
    B nsfs_find_parent_loop

nsfs_find_parent_found:
    ; R2 is the basename pointer from nsfs_path_is_child.
    ; Keep the basename returned by the matcher while doing the exact object
    ; lookup; that lookup supplies the type stored in the child-index record.
    MOV R12 R2
    MOV R1 R8
    MOV R2 R9
    BL nsfs_find_index_by_path
    LI R2 -1
    CMP R1 R2
    BEQ nsfs_find_parent_fail
    MOV R11 R1

    MOV R1 R10
    MOV R2 R12
    LDW R3 [R11 + NSFS_INDEX_TYPE]
    B nsfs_find_parent_done

nsfs_find_parent_fail:
    LI R1 -1
    LI R2 0
    LI R3 0

nsfs_find_parent_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;=====================================================================
; nsfs_find_index_by_path
; in:  R1 = namespace, R2 = object path
; out: R1 = object index entry ptr, or -1
;=====================================================================
nsfs_find_index_by_path:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    ; Return the address of the exact namespace/path entry, or -1 if absent.
    ; Callers use the pointer to read the entry's type and other metadata.
    MOV R8 R1                          ; namespace
    MOV R9 R2                          ; object path
    LI R10 0
    LI R11 nsfs_index_table

nsfs_find_index_loop:
    LI R1 nsfs_index_count
    LDW R1 [R1]
    CMP R10 R1
    BGE nsfs_find_index_fail

    ; R10 is the object index and R11 points to that entry.
    LDW R1 [R11 + NSFS_INDEX_NS]
    CMP R1 R8
    BNE nsfs_find_index_next

    MOV R1 R9
    LDW R2 [R11 + NSFS_INDEX_PATH]
    BL strcmp
    CMP R1 1
    BEQ nsfs_find_index_found

nsfs_find_index_next:
    ADD R11 R11 NSFS_INDEX_ENTRY_SIZEOF
    ADD R10 R10 1
    B nsfs_find_index_loop

nsfs_find_index_found:
    MOV R1 R11
    B nsfs_find_index_done

nsfs_find_index_fail:
    LI R1 -1

nsfs_find_index_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET



;====================================================================
; lookup_device in device_table - obsolete replaced by devfs_lookup
;
;input:
; R1 = user pointer to string
;output:
; R1 = device descriptor
; R1 = 0 if not found
;====================================================================
lookup_device:

    PUSH LR

    MOV R8 R1                  ; save pathname ptr

    LI R7 device_table
    LI R9 DEVICE_COUNT

lookup_loop:
    CMP R9 0
    BEQ lookup_fail

    ; compare pathname with device name

    MOV R1 R8
    LDW R2 [R7 + DEV_NAME]

    BL strcmp

    CMP R1 1
    BEQ lookup_found

    ADD R7 R7 DEV_SIZE
    SUB R9 R9 1
    B lookup_loop

lookup_found:

    MOV R1 R7                  ; return device descriptor ptr

    POP LR
    RET

lookup_fail:

    LI R1 0

    POP LR
    RET

;================
; string helpers lib
;================

;====================================================================
; strcmp
; in: R1 = str1 "dfdff"0
;     R2 = str2
;
; out:R1 = 1 equal
;     R1 = 0 not equal
;====================================================================
strcmp:

str_loop:
    LDB R3 [R1]
    LDB R4 [R2]

    CMP R3 R4
    BNE str_not_equal

    CMP R3 0
    BEQ str_equal

    ADD R1 R1 1
    ADD R2 R2 1
    B str_loop

str_equal:
    LI R1 1
    RET

str_not_equal:
    LI R1 0
    RET

; --------------------------------------------------
; path_match
;
; R1 = requested path
; R2 = indexed path
;
; Returns R1 = 1 when paths match exactly or differ only by a final slash.
; Returns R2 = 1 when the requested path has a final slash (except "/").
; The caller uses that flag to require a directory for slash-terminated paths.
; --------------------------------------------------
path_match:
    PUSH LR
    PUSH R3
    PUSH R4
    PUSH R5
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1
    MOV R9 R2
    LI R10 0

    MOV R1 R8
    BL get_path_len
    CMP R1 1
    BLE path_match_compare
    SUB R1 R1 1
    LDB R1 [R8 + R1]
    LI R11 47
    CMP R1 R11
    BNE path_match_compare
    LI R10 1

path_match_compare:
    LDB R3 [R8]
    LDB R4 [R9]
    CMP R3 R4
    BNE path_match_mismatch
    CMP R3 0
    BEQ path_match_equal
    ADD R8 R8 1
    ADD R9 R9 1
    B path_match_compare

path_match_mismatch:
    LI R5 47
    CMP R3 R5
    BNE path_match_second_slash
    CMP R4 0
    BNE path_match_not_equal
    ADD R5 R8 1
    LDB R5 [R5]
    CMP R5 0
    BNE path_match_not_equal
    B path_match_equal

path_match_second_slash:
    CMP R4 R5
    BNE path_match_not_equal
    CMP R3 0
    BNE path_match_not_equal
    ADD R5 R9 1
    LDB R5 [R5]
    CMP R5 0
    BNE path_match_not_equal
    B path_match_equal

path_match_equal:
    LI R1 1
    B path_match_done

path_match_not_equal:
    LI R1 0

path_match_done:
    MOV R2 R10
    POP R11
    POP R10
    POP R9
    POP R8
    POP R5
    POP R4
    POP R3
    POP LR
    RET

; --------------------------------------------------
; str_prefix
;
; R1 = string
; R2 = prefix
;
; returns:
;   R1 = 1  prefix matches
;   R1 = 0  no match
; examples:
;  R1 = "etc/motd"0
;  R2 = "etc/"0
; out R1=1
; --------------------------------------------------

str_prefix:
    PUSH R3
    PUSH R4 
    ;assume match ! unless first unequal
sp_loop:
    LDB R3 [R2]            ; prefix char
    CMP R3 0
    BEQ sp_match           ; reached end of prefix?

    LDB R4 [R1]            ; string char
    CMP R4 R3
    BNE sp_nomatch

    ADD R1 R1 1
    ADD R2 R2 1
    B sp_loop
sp_match:
    LI R1 1                 ;prefix ok
    POP R4
    POP R3
    RET
sp_nomatch:
    LI R1 0                 ; not ok
    POP R4
    POP R3
    RET

; --------------------------------------------------
; skip_prefix
;
; R1 = string
; R2 = prefix
;
; returns:
;   R1 = pointer after prefix (etc/motd) ptr->motd (no etc/)
;   R1 = 0 if prefix does not match
; --------------------------------------------------

skip_prefix:
    PUSH R3
    PUSH R4
sk_loop:
    LDB R3 [R2]            ; prefix char
    CMP R3 0
    BEQ sk_match           ; reached end of prefix
    LDB R4 [R1]            ; string char
    CMP R4 R3
    BNE sk_nomatch
    ADD R1 R1 1
    ADD R2 R2 1
    B sk_loop

sk_match:
    ; R1 already points past prefix
    POP R4
    POP R3
    RET

sk_nomatch:
    LI R1 0                 ; no prefix/or prefix not matching with that in src string
    POP R4
    POP R3
    RET

; --------------------------------------------------
; path_component_len
;
; R1 = path component string ie in etc/motd its len of motd0 or etc/network/interfaces its len of "network"/
;
; returns:
;   R1 = length until '/' or until NUL (0)
;   note no max length! need to do
; --------------------------------------------------

path_component_len:
    PUSH R2
    PUSH R3
    LI R2 0                ; length
pcl_loop:
    LDB R3 [R1]
    CMP R3 0
    BEQ pcl_done
    LI R4 47               ; '/'
    CMP R3 R4
    BEQ pcl_done
    ADD R2 R2 1
    ADD R1 R1 1
    B pcl_loop
pcl_done:
    MOV R1 R2
    POP R3
    POP R2
    RET

;====================================================================
; file_init using inode
; in: R1 = file pointe
;     R2 = inode pointer
;     R3 = open flags
; out:file structure initialized
;====================================================================
file_init:
    ; file->inode = inode
    STW R2 [R1 + FILE_INODE]
    ; file->offset = 0
    LI R4 0
    STW R4 [R1 + FILE_OFFSET]
    ; file->flags = O_RDONLY etc
    STW R3 [R1 + FILE_FLAGS]
     ; file->refcnt = 1
    LI R4 1
    STW R4 [R1 + FILE_REFCNT]
    RET

;====================================================================
; fd_alloc - set initialised file to process fd_table (dynamic space )
; in R1 = file pointer
; out R1 = fd number / R1 = ERR_MFILE if full
;
;====================================================================

fd_alloc:

    MOV R8 R1                  ; save file pointer

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R4, R4
    TASK_GET_FD_TABLE R4, R4   ; R4 = fd table ptr

    LI R5 3                    ; start after stdin/out/err dynamic space

fd_alloc_loop:

    CMP R5 MAX_FDS
    BGE fd_alloc_fail

    SHL R6 R5 2                ; fd * 4
    ADD R7 R4 R6               ; &fd_table[fd]

    LDW R2 [R7]
    CMP R2 0                   ; 0 - empty
    BEQ fd_alloc_found

    ADD R5 R5 1
    B fd_alloc_loop

fd_alloc_found:

    STW R8 [R7]                ; fd_table[fd] = file*

    MOV R1 R5                  ; return fd
    RET

fd_alloc_fail:

    LI R1 ERR_MFILE
    RET

syscall_close:
    ;================================================================
    ; in R1 = fd
    ; out R1 = 0 / err -1
    ;================================================================
    LDW R1 [SP + TF_R1]

    BL vfs_close

    LI R1 0
    STW R1 [SP + TF_R1]

    B trap_restore

syscall_pipe:
    ;================================================================
    ; create a pipe object
    ; in R1 = &fd[2] empty array
    ; out on success R1 = 0, fd[2] populated  fd[0]-read end fd, fd[1]-write end fd
    ; or errors are returned in R1 as negative errno values
    ; in case of error all allocated resources are freed and fd[2] is not populated
    ;================================================================

    LDW R10 [SP + TF_R1]    ; &fd[2] empty array
    
    MOV R1 R10
    LI R2 8
    LI R3 1
    BL user_buffer_valid_range  ; check if user buffer fd is valid for 8 bytes
    CMP R1 1
    BNE pipe_output_bad

    BL pipe_alloc               ; create pipe object
    CMP R1 0
    BEQ pipe_fail_nospc

    MOV R9 R1
    ; fd[0] read end          write fd[1]>--pipe-obj-->read fd[0]
    BL file_alloc        ; R1 - created file ptr for read end (fd[0])
    CMP R1 0
    BEQ pipe_fail_read_file_alloc

    MOV R11 R1          ; save read file ptr
    BL inode_alloc      ; get inode for this read end file
    CMP R1 0
    BEQ pipe_fail_read_inode_alloc
    MOV R8 R1

    MOV R1 R8
    LI R2 pipe_ops
    MOV R3 R9
    LI R4 INODE_PIPE
    LI R5 0
    BL inode_init        ; initialize inode for read end    

    MOV R1 R11
    MOV R2 R8
    LI R3 O_RDONLY
    BL file_init         ; initialize file object for read end
    LDW R4 [R9 + PIPE_READERS]  ; increment pipe read count
    ADD R4 R4 1
    STW R4 [R9 + PIPE_READERS]

    MOV R1 R11           ; R11 - read end file ptr
    BL fd_alloc          ; allocate fd for read end
    LI R2 ERR_MFILE
    CMP R1 R2
    BEQ pipe_fail_read_fd_alloc
    MOV R12 R1           ; save read fd to R12

    ; same for write end (fd[1])
    BL file_alloc
    CMP R1 0
    BEQ pipe_fail_write_file_alloc
    MOV R11 R1

    BL inode_alloc      ; get inode for this end file
    CMP R1 0
    BEQ pipe_fail_write_inode_alloc
    MOV R8 R1

    MOV R1 R8
    LI  R2 pipe_ops         ; pipe_ops table
    MOV R3 R9
    LI  R4 INODE_PIPE       ; inode type PIPE
    LI  R5 0                ; size =0
    BL inode_init           ; make inode for write end

    ; initialize file object ;write end file 
    MOV R1 R11
    MOV R2 R8
    LI R3 O_WRONLY
    BL file_init
    LDW R4 [R9 + PIPE_WRITERS]  ;increment pipe write count
    ADD R4 R4 1
    STW R4 [R9 + PIPE_WRITERS]

    MOV R1 R11
    BL  fd_alloc                ; allocate fd for write end

    LI  R2 ERR_MFILE         ; check if fd_alloc problem
    CMP R1 R2
    BEQ pipe_fail_write_fd_alloc

    STW R12 [R10]            ; R12 - read fd, R10 - user buffer ptr
    STW R1 [R10 + 4]         ; R1 - write fd, store 2 fds in user buffer (fd[0], fd[1])

    LI R1 0                  ; success
    STW R1 [SP + TF_R1]

    B trap_restore

pipe_output_bad:            ; in case user buffer is not valid for 8 bytes
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    B trap_restore

pipe_fail_read_file_alloc:  ; in case file_alloc fails for read end
    LI R1 ERR_NFILE
    STW R1 [SP + TF_R1]
    MOV R1 R9
    BL pipe_free            ; free pipe object
    B trap_restore

pipe_fail_read_inode_alloc: ; in case inode_alloc fails for read end
    LI R1 ERR_NFILE
    STW R1 [SP + TF_R1]
    MOV R1 R11
    BL file_free            ; free read end file as we have already allocated it    
    MOV R1 R9
    BL pipe_free            ; free pipe object
    B trap_restore

pipe_fail_read_fd_alloc:    ; in case fd_alloc fails for read end
    LI R1 ERR_MFILE
    STW R1 [SP + TF_R1]
    MOV R1 R11
    BL file_free            ; free read end file as we have already allocated it
    B trap_restore

pipe_fail_write_file_alloc: ; in case file_alloc fails for write end
    LI R1 ERR_NFILE
    STW R1 [SP + TF_R1]
    B pipe_fail_close_read_pipe

pipe_fail_write_inode_alloc:    ; in case inode_alloc fails for write end
    LI R1 ERR_NFILE
    STW R1 [SP + TF_R1]
    MOV R1 R11
    BL file_free                ; free write end file as we have already allocated it
    B pipe_fail_close_read_pipe

pipe_fail_write_fd_alloc:
    LI R1 ERR_MFILE
    STW R1 [SP + TF_R1]
    MOV R1 R11
    BL file_free

pipe_fail_close_read_pipe:      ; in case we need to close read end
    MOV R1 R12
    BL fd_remove                ; remove read fd from fd_table
    CMP R1 0
    BEQ pipe_fail_return
    BL file_put                 ; free read end file

pipe_fail_return:               ; in case of failure
    B trap_restore              ; here we already have error code in R1 and stored in SP + TF_R1

pipe_fail_nospc:                ; 
    LI R1 ERR_NOSPC
    STW R1 [SP + TF_R1]

    B trap_restore

;===========================================================
; syscall_dup - make another fd for FILE increase refcnt
;
; R1 = old fd
;
; returns:
;   R1 = new fd
;   or R1 = ERR_BADF
;===========================================================

syscall_dup:
    
    LDW R1 [SP + TF_R1]     ; argument fd

    BL fd_lookup            ; lookup FILE*
    CMP R1 0
    BEQ dup_badfd
    MOV R8 R1               ; keep FILE*

    BL file_get             ; FILE.ref++

    MOV R1 R8
    BL fd_alloc             ; try to allocate new fd

    LI R2 ERR_MFILE
    CMP R1 R2
    BEQ dup_fail_fd         ; if no new fd available, rollback refcnt

    STW R1 [SP + TF_R1]     ; R1 - new fd
    B trap_restore

dup_fail_fd:

    MOV R1 R8
    BL file_put             ; rollback refcnt

    LI R1 ERR_MFILE         ; R1 -err + rollback
    STW R1 [SP + TF_R1]
    B trap_restore    

dup_badfd:

    LI R1 ERR_BADF      ;R1 -err + file not found
    STW R1 [SP + TF_R1]

    B trap_restore
    
;===========================================================
; syscall_dup2 - replace newfd with a reference to oldfd
;
; R1 = oldfd
; R2 = newfd
;
; this call differs from dup in that it allows the caller to specify the new fd number, 
; and if that fd is already open, it will be closed first. 
; If oldfd == newfd, dup2 does nothing and returns newfd.
;
; returns:
;   R1 = newfd
;   or R1 = ERR_BADF
;===========================================================

syscall_dup2:

    LDW R8 [SP + TF_R1]
    LDW R9 [SP + TF_R2]

    CMP R8 0
    BLT dup2_badfd          ; oldfd < 0
    CMP R8 MAX_FDS
    BGE dup2_badfd          ; oldfd >= MAX_FDS
    CMP R9 0
    BLT dup2_badfd          ; newfd < 0
    CMP R9 MAX_FDS
    BGE dup2_badfd          ; newfd >= MAX_FDS

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R4, R4
    TASK_GET_FD_TABLE R4, R4    ;get fd_table ptr in R4 and R12
    MOV R12 R4

    SHL R5 R8 2
    ADD R5 R12 R5
    LDW R11 [R5]                ; get oldfd file ptr (r5 = &fd_table[oldfd] )
    CMP R11 0
    BEQ dup2_badfd              ; oldfd not open

    CMP R8 R9
    BEQ dup2_success            ;if oldfd == newfd, nothing to do. why we check it here? 
    ;because we don't want to close newfd if it is the same as oldfd

    SHL R5 R9 2                 
    ADD R10 R12 R5
    LDW R6 [R10]                ; get newfd file ptr (r10 = &fd_table[newfd] )

    MOV R1 R11  
    BL file_get                 ; increase refcnt of oldfd file R1 is file* of oldfd 
    STW R11 [R10]               ; store oldfd file ptr to newfd fd_table[newfd] = oldfd file*

    CMP R6 0                    ; if newfd was open (R6 != 0), close it
    BEQ dup2_success            ; if newfd was not open, done
    MOV R1 R6
    BL file_put                 ; decrease refcnt of newfd file (close it)

dup2_success:
    STW R9 [SP + TF_R1]         ; save newfd to return value it is now the new (specified)fd for the oldfd file*
    B trap_restore

dup2_badfd:
    LI R1 ERR_BADF              ; R1 -err + file not found
    STW R1 [SP + TF_R1]
    B trap_restore

;===============================================================
; syscall_gettime
;
; R1 = user pointer to struct timeval
;
; Returns:
;   R1 = 0
;   R1 = ERR_FAULT
;===============================================================

syscall_gettime:

    ;----------------------------------------------------------
    ; Get user pointer
    ;----------------------------------------------------------

    LDW R8 [SP + TF_R1]         ; user pointer to struct timeval

    ;----------------------------------------------------------
    ; Validate destination buffer
    ;----------------------------------------------------------

    MOV R1 R8
    LI  R2 TIMEVAL_SIZE
    LI  R3 1                   ; write access
    BL  user_buffer_valid_range

    CMP R1 1
    BNE gettime_badptr

    ;----------------------------------------------------------
    ; Get current kernel time
    ;----------------------------------------------------------

    BL clock_gettime           ;out: R1=sec, R2=usec

    ;----------------------------------------------------------
    ; Build timeval in kernel buffer
    ;----------------------------------------------------------

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R6, R5   ; R6 ptr kbuf_wr

    STW R1 [R6 + TIMEVAL_SEC]
    STW R2 [R6 + TIMEVAL_USEC]

    ;----------------------------------------------------------
    ; Copy to user
    ;----------------------------------------------------------

    MOV R1 R8                  ; user destination
    LI  R2 TIMEVAL_SIZE        ; size in bytes (8)
    MOV R4 R6                  ; kernel source

    BL copy_to_user

    CMP R1 TIMEVAL_SIZE
    BNE gettime_badptr

    ;----------------------------------------------------------
    ; Success
    ;----------------------------------------------------------

    LI R1 0
    STW R1 [SP + TF_R1]

    B trap_restore

gettime_badptr:

    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]

    B trap_restore

; ================================================================
; syscall_brk - Set program break
; 
; R1 = new break address (must be within data page)
; 
; Returns:
;   R1 = new break address on success, -1 on error
; ================================================================

syscall_brk:
    LDW R8 [SP + TF_R1]        ; R8 = new break address (user space VA)
    
    ; Validate the address is within the data page
    LI R2 HEAP_START
    CMP R8 R2
    BLT brk_invalid            ; if new break is below data page, return error
    
    LI R2 HEAP_END
    CMP R8 R2
    BGT brk_invalid            ; if new break is above last address in data page, return error
    
    ; Get current task
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    
    ; Set new break in task struct
    ; (We'll add this field to TASK structure)
    TASK_SET_BREAK R5, R8
    
    ; Return new break
    STW R8 [SP + TF_R1]
    
    B trap_restore

brk_invalid:
    ; Return -1
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    
    B trap_restore

; ================================================================
; syscall_sbrk - Increment program break (set new break relative to current ie sbrk)
; 
; R1 = increment (can be negative) update current break by this value
; 
; Returns:
;   R1 = old break address on success, -1 on error
; ================================================================

syscall_sbrk:
    LDW R8 [SP + TF_R1]        ; R8 = increment
    
    ; Get current task
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    
    ; Get current break
    TASK_GET_BREAK R9, R5
    
    ; Calculate new break
    ADD R10 R9 R8
    
    ; Validate it's within the data page
    LI R2 HEAP_START
    CMP R10 R2
    BLT sbrk_invalid
    
    LI R2 HEAP_END
    CMP R10 R2
    BGT sbrk_invalid
    
    ; Return old break
    STW R9 [SP + TF_R1]     ; old break address
    
    ; Update break
    TASK_SET_BREAK R5, R10  ;R10 - updated break address
    
    B trap_restore

sbrk_invalid:
    ; Return -1
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]
    B trap_restore

;===============================================================
; clock_gettime
;
; Returns current kernel time.
;
; Out:
;   R1 = seconds
;   R2 = microseconds
;===============================================================
clock_gettime:

    LI  R3 timer_ticks
    LDW R4 [R3]                ; tick counter (1 ms per tick)

    ; seconds = ticks / 1000
    MOV R1 R4
    LI  R5 1000
    DIV R1 R1 R5

    ; usec = (ticks % 1000) * 1000
    MOD R4 R4 R5
    LI  R5 1000
    MUL R2 R4 R5

    RET

pipe_read:
;=========================================================
; R1 = file*
; R2 = user buffer
; R3 = requested length
;
; returns:
;   R1 = bytes read
; this is specific pipe device read loop!
;=========================================================

    PUSH LR

    MOV R9 R1              ; file*
    MOV R7 R2              ; user buffer
    MOV R6 R3              ; requested len

    LDW R9 [R9 + FILE_INODE]
    LDW R9 [R9 + INODE_PRIVATE] ;get our Pipe instance allocated in pipe_pool (pipe*) (from its inode)
    LI R10 0
    CMP R6 0                ;fast clear from it if len=0
    BEQ pipe_read_done
;-----------------------------------------
; validate user destination buffer
;-----------------------------------------
    PUSH R7
    PUSH R6

    MOV R1 R7
    MOV R2 R6
    LI  R3 1               ; write access
    BL user_buffer_valid_range

    POP R6
    POP R7
    CMP R1 1
    BNE pipe_read_badptr

pipe_read_retry:
;-----------------------------------------
; anything in pipe?
;-----------------------------------------
    LDW R4 [R9 + PIPE_COUNT]
    CMP R4 0
    BNE pipe_read_have_data
    LDW R4 [R9 + PIPE_WRITERS]
    CMP R4 0
    BEQ pipe_read_done
    B pipe_read_sleep

pipe_read_have_data:
;-----------------------------------------
; bytes_to_read=min(len (R6),count(R4)
;-----------------------------------------
    CMP R6 R4
    BLT pipe_user_len

    MOV R5 R4
    B pipe_have_amount

pipe_user_len:
    MOV R5 R6

pipe_have_amount:
    LI R10 0              ; bytes copied

pipe_read_loop:         ;cpy pipe_buffer to user with min(pipe_count,len) bytes
    CMP R10 R5
    BGE pipe_read_done

;------------------------------------------
; tail = pipe->tail (idx in PIPE_BUFFER in pipe*(R9) struc)
;------------------------------------------
    LDW R11 [R9 + PIPE_TAIL]
;------------------------------------------
; R12 addr = pipe + PIPE_BUFFER
;------------------------------------------
    MOV R12 R9
    ADD R12 R12 PIPE_BUFFER
    ADD R12 R12 R11         ; addr += tail

    LDB R4 [R12]    ;read data from buffer[tail_idx]

;------------------------------------------
; useraddr=userbuf+copied
;------------------------------------------
    MOV R12 R7
    ADD R12 R12 R10

    STB R4 [R12]    ;copy to user side

;------------------------------------------
    ; tail=(tail+1)&255
;------------------------------------------
    ADD R11 R11 1   ;update tail inc idx if idx > 255 idx=0
    LI R2 255
    AND R11 R11 R2
    STW R11 [R9 + PIPE_TAIL]    ;save to pipe struc updated tail_idx
;------------------------------------------
; count-- (update to struc)
;------------------------------------------
    LDW R12 [R9 + PIPE_COUNT]
    SUB R12 R12 1
    STW R12 [R9 + PIPE_COUNT]

    ; copied++ loop counter
    ADD R10 R10 1
    B pipe_read_loop

pipe_read_done:
; wake blocked writers
    PUSH R10
    MOV R1 R9
    ADD R1 R1 PIPE_WWAIT
    BL waitq_wake_all
    POP R10
    MOV R1 R10          ; read bytes amount
    POP LR
    RET

pipe_read_badptr:
    LI R1 ERR_FAULT
    POP LR
    RET

pipe_read_sleep:
;------------------------------------------
; prepare sleep
;------------------------------------------
    MOV R1 R9
    ADD R1 R1 PIPE_RWAIT    ;ptr on wait queue read in pipe instance
    LI R2 WAIT_PIPE_READ    ;REASON for block in process (debug)
    BL waitq_prepare_sleep

;------------------------------------------
; race check
;------------------------------------------
    LDW R4 [R9 + PIPE_COUNT]
    CMP R4 0
    BNE pipe_read_retry

    BL waitq_sleep_current  ;freesze here untill unblock
    ;data arrived/unbloked
    B pipe_read_retry

pipe_alloc:
    ;================================================================
    ; in nothing
    ; out R1 ptr to new slot in pipe_pool, or R1 = 0 if no slots
    ;================================================================

    LI R2 0

pipe_loop:
    LI  R1 MAX_PIPES
    CMP R2 R1
    BGE pipe_alloc_fail

    SHL R3 R2 2

    LI R4 pipe_used
    ADD R4 R4 R3

    LDW R5 [R4]             ;R4 address in PIPE_USED LIST

    CMP R5 0                ; 0 -empty
    BEQ pipe_found

    ADD R2 R2 1
    B pipe_loop

pipe_found:

    LI R5 1
    STW R5 [R4]             ; set it in PIPE_USED =1 as used

    LI R4 PIPE_SIZE
    MUL R6 R2 R4            ; r2 - is idx so get full offset = PIPE_SIZE*idx

    LI R1 pipe_pool         ; R1 - is address of the to be allocated slot in pipe_pool
    ADD R1 R1 R6

    LI R7 0                 ; clean it up
    STW R7 [R1 + PIPE_HEAD]
    STW R7 [R1 + PIPE_TAIL]
    STW R7 [R1 + PIPE_COUNT]
    STW R7 [R1 + PIPE_RWAIT]
    STW R7 [R1 + PIPE_WWAIT]
    STW R7 [R1 + PIPE_READERS]
    STW R7 [R1 + PIPE_WRITERS]
    ; R1 - address of the slot
    RET

pipe_alloc_fail:
    ; R1 = NULL
    LI R1 0
    RET

pipe_free:
    ;================================================================
    ; in R1 = pipe pointer from pipe_pool
    ; marks the pipe slot free
    ;================================================================

    LI R2 pipe_pool
    SUB R3 R1 R2

    LI R4 PIPE_SIZE
    DIV R5 R3 R4

    SHL R5 R5 2
    LI R6 pipe_used
    ADD R6 R6 R5

    LI R7 0
    STW R7 [R6]

    RET

pipe_write:
;--------------------------------------------------
; R1 = file*
; R2 = user buffer
; R3 = length
;
; return:
;   R1 = bytes written
;--------------------------------------------------
    PUSH LR

    MOV R9 R1
    MOV R7 R2
    MOV R6 R3

    LDW R9 [R9 + FILE_INODE]
    LDW R9 [R9 + INODE_PRIVATE] ;get our Pipe instance allocated in pipe_pool (pipe*) (from its inode)

    ;---------------------------------------
    ; validate user source buffer
    ;---------------------------------------

    PUSH R7
    PUSH R6

    MOV R1 R7
    MOV R2 R6
    LI  R3 0           ; READ access
    BL user_buffer_valid_range

    POP R6
    POP R7

    CMP R1 1
    BNE pipe_write_badptr

    LI R10 0               ; bytes written
pipe_write_retry:
    CMP R10 R6
    BGE pipe_write_done
    LDW R11 [R9 + PIPE_READERS]
    CMP R11 0
    BEQ pipe_write_broken
;------------------------------------------
; pipe full ?
;------------------------------------------
    LDW R11 [R9 + PIPE_COUNT]
    LI R2 256
    CMP R11 R2
    BEQ pipe_write_sleep
;------------------------------------------
; head = pipe->head
;------------------------------------------
    LDW R12 [R9 + PIPE_HEAD]

    MOV R4 R7
    ADD R4 R4 R10
    LDB R5 [R4]     ; read byte from user buff addr

    MOV R4 R9
    ADD R4 R4 PIPE_BUFFER
    ADD R4 R4 R12
    STB R5 [R4]     ; put it to pipe addr - ie write user -> pipe buff

;------------------------------------------
; head=(head+1)&255
;------------------------------------------
    ADD R12 R12 1
    LI R2 255
    AND R12 R12 R2
    STW R12 [R9 + PIPE_HEAD]
;------------------------------------------
; count++
;------------------------------------------
    LDW R4 [R9 + PIPE_COUNT]
    ADD R4 R4 1
    STW R4 [R9 + PIPE_COUNT]

; written++
    ADD R10 R10 1
    B pipe_write_retry

pipe_write_done:
; wake readers
    PUSH R10
    MOV R1 R9
    ADD R1 R1 PIPE_RWAIT    ; wq ptr from pipe*
    BL waitq_wake_all
    POP R10
    MOV R1 R10      ;written bytes
    POP LR
    RET

pipe_write_badptr:
    LI R1 ERR_FAULT
    POP LR
    RET

pipe_write_empty:
    LI R1 0
    POP LR
    RET

pipe_write_broken:
    CMP R10 0
    BNE pipe_write_done
    LI R1 ERR_PIPE
    POP LR
    RET

pipe_write_sleep:
;setup tasks for block on write (pipe buffer is full)
    MOV R1 R9
    ADD R1 R1 PIPE_WWAIT    ; wq ptr from pipe*
    LI R2 WAIT_PIPE_WRITE
    BL waitq_prepare_sleep
    ; race check
    LDW R4 [R9 + PIPE_COUNT]
    LI R2 256
    CMP R4 R2
    BLT pipe_write_retry    ;if not full dont block/frezze go write

    BL waitq_sleep_current  ;block anf freeze writer here until reading buffer frees room in pipe!

    B pipe_write_retry      ; unblocked! go write!



;================================================================
; fd_lookup - найти file* по номеру fd
; in:  R1 = fd (номер дескриптора)
; out: R1 = file* (указатель на структуру файла) или 0 если не найден
;      R2 = указатель на ячейку в fd_table (для использования в fd_remove)
;================================================================
fd_lookup:
    ; Проверка валидности fd
    CMP R1 3
    BLT fd_lookup_invalid       ; fd 0,1,2 - stdio, нельзя закрыть пользователю
    CMP R1 MAX_FDS
    BGE fd_lookup_invalid       ; fd >= MAX_FDS - вне диапазона

    MOV R8 R1                   ; сохраняем fd
    ; Получаем указатель на fd_table текущего процесса
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R4, R4
    TASK_GET_FD_TABLE R4, R4    ; R4 = &fd_table[0]

    ; Вычисляем адрес fd_table[fd]
    SHL R5 R8 2                 ; R5 = fd * 4 (размер указателя)
    ADD R6 R4 R5                ; R6 = &fd_table[fd]

    LDW R1 [R6]                 ; R1 = file* из таблицы
    CMP R1 0
    BEQ fd_lookup_invalid       ; если NULL - дескриптор не занят

    MOV R2 R6                   ; возвращаем адрес ячейки для fd_remove
    RET

fd_lookup_invalid:
    LI R1 0
    LI R2 0
    RET

 ;================================================================
 ;  frees fd_entry of this fd ; fd_table[fd] = null + gives this file_ptr for file_free
 ;  in R1 = fd
 ;  out R1 = file* / R1 = 0 if invalid
 ;================================================================
 fd_remove:
    PUSH LR
    BL  fd_lookup
    CMP R1 0
    BEQ fd_remove_invalid

    MOV R8 R1          ; сохраняем file*
    LI R3 0
    STW R3 [R2]        ; fd_table[fd] = NULL (R2 из fd_lookup)
    MOV R1 R8          ; file*
    POP LR
    RET

fd_remove_invalid:
    LI R1 0
    POP LR
    RET


syscall_read:
    ;================================================================
    ; R1 = fd (from trapframe)
    ; R2 = user buffer
    ; R3 = length
    ;================================================================

    LDW R1 [SP + TF_R1]
    LDW R2 [SP + TF_R2]
    LDW R3 [SP + TF_R3]

    BL vfs_read

    STW R1 [SP + TF_R1]
    B trap_restore

; to comply with vfs interface
devfs_open:
    LI R1 0
    RET
devfs_close:
    LI R1 0
    RET


devfs_read:
    ;================================================================
    ; R1 = file ptr
    ; R2 = user buffer
    ; R3 = length
    ; this is specific con device read loop!
    ;================================================================

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12
    MOV R9 R1
    MOV R7 R2
    MOV R6 R3
    LI R8 0                    ; total bytes collected
    LDW R9 [R9 + FILE_INODE]
    LDW R9 [R9 + INODE_PRIVATE] ; console device pointer
    CMP R6 0
    BEQ read_done

    PUSH R7
    PUSH R6
    PUSH R9
    MOV R1 R7
    MOV R2 R6
    LI R3 1                ; write access for destination buffer
    BL user_buffer_valid_range
    POP R9
    POP R6
    POP R7
    CMP R1 1
    BNE con_read_fault

read_wait_uart_rx:
    LDW R4 [R9 + UARTDEV_MMIO]  ; UART MMIO Base Address
    LDW R5 [R4 + 4]             ; read UART_STATUS register
    AND R5 R5 1                 ; bit 0 = RX_READY
    CMP R5 0
    BEQ read_block_uart_rx      ; bit 0=0 no data yet in rx_queue, block this curr user task inside syscall

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_RD R1, R5
    MOV R2 R6
    MOV R3 R9
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    BL device_read          ;read data from rx_queue to KBUFFER_RD len=R2(<- R6) or if 0xd (enter sign)
    POP R9
    POP R8
    POP R7
    POP R6

    CMP R1 0
    BEQ read_wait_uart_rx

    MOV R10 R1             ; actual bytes read

    GET_CURR_TASK_IDX R5
    GET_TASK_PTR R4, R5
    TASK_GET_KBUF_RD R4, R4

    ; Remember whether this chunk ended with CR/LF before copy_to_user
    ; clobbers temporary registers.
    LI R11 0
    SUB R5 R10 1
    ADD R5 R4 R5
    LDB R5 [R5]
    CMP R5 10
    BEQ read_chunk_line_done
    CMP R5 13
    BNE read_chunk_not_newline
read_chunk_line_done:
    LI R11 1

read_chunk_not_newline:
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    MOV R1 R7              ; user destination
    MOV R2 R10
    BL copy_to_user        ; copy from kernel buffer to user buffer
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6

    ADD R7 R7 R10
    ADD R8 R8 R10
    SUB R6 R6 R10

    CMP R11 1
    BEQ read_complete
    CMP R6 0
    BGT read_wait_uart_rx

read_complete:
    MOV R1 R8
    B read_return

read_block_uart_rx:
    ; Put the current task on the UART RX wait queue before the re-check.
    ; This ordering prevents a lost wakeup if an IRQ arrives between the
    ; status check above and the actual scheduler sleep.
    LI R1 uart_rx_waitq
    LI R2 WAIT_UART_RX
    BL waitq_prepare_sleep

    LDW R4 [R9 + UARTDEV_MMIO]
    LDW R10 [R4 + 4]             ; re-check uart reg RX-ready bit 0 after marking blocked
    AND R10 R10 1
    CMP R10 0
    BNE read_unblock_uart_rx     ; if data arrived, cancel sleep and read it

    BL waitq_sleep_current       ; save this user task as frozen in kernel space

    B read_wait_uart_rx          ;repeat read uart loop

read_unblock_uart_rx:            ;mark current task as unblocked
    LI R1 uart_rx_waitq
    BL waitq_cancel_sleep_current

    B read_wait_uart_rx          ;go back and read bytes

read_done:
    LI R1 0
    B read_return

con_read_fault:
    LI R1 ERR_FAULT

read_return:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

syscall_write:
    ;================================================================
    ; R1 = fd 0-1-2
    ; R2 = user buffer
    ; R3 = length
    ;================================================================

    LDW R1 [SP + TF_R1]
    LDW R2 [SP + TF_R2]
    LDW R3 [SP + TF_R3]

    BL vfs_write

    STW R1 [SP + TF_R1]
    B trap_restore


devfs_write:
    ;================================================================
    ; R1 = file struc ptr
    ; R2 = user buffer
    ; R3 = length
    ; this is specific con device write loop!
    ;================================================================

    PUSH LR
    MOV R9 R1
    MOV R7 R2
    MOV R6 R3
    LDW R9 [R9 + FILE_INODE]
    LDW R9 [R9 + INODE_PRIVATE] ; console device pointer
    LI R8 0                    ; total bytes written
                               ;also R6-len R7-user buf ptr R9-file struc ptr
write_loop:
    CMP R6 0
    BEQ write_done             ;0 bytes

    LI R2 KBUFFER_SIZE
    CMP R6 R2                  ;here we write in chunks to dev, last one is small chunk (less then Kbuffer_size)
    BLT write_chunk_small
    LI R2 KBUFFER_SIZE
    
    B write_chunk

write_chunk_small:
    MOV R2 R6

write_chunk:
    ;================================================================
    ; Validate user buffer and length for this chunk. This is required
    ; before copying to kernel buffer or accessing the device, to prevent
    ; buffer overflows or invalid memory accesses.
    ;================================================================

    PUSH R7
    PUSH R6
    PUSH R9
    PUSH R8
    MOV R1 R7
    MOV R2 R2
    LI R3 0                ; read access for source buffer
    BL user_buffer_valid_range ;Validate user buffer and length for this chunk
    POP R8
    POP R9
    POP R6
    POP R7
    CMP R1 1
    BNE driver_bad_pointer

    PUSH R7
    PUSH R6
    ;=================================================
    ; access curr task fields to get task kbuffer_wr (to avoid nasty shared buffer things)
    ;=================================================
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R4, R5
    MOV R1 R7
    BL copy_from_user      ; copy chunk to tasks kbuffer_wr
    MOV R10 R1             ; bytes copied
    POP R6
    POP R7

    PUSH R7
    PUSH R9
    PUSH R6

; now actual send to uart chunk from  kbuffer_wr to device
write_wait_uart_tx:
    LDW R1 [R9 + UARTDEV_MMIO]
    LDW R2 [R1 + 4]
    AND R2 R2 2                     ;check bit 1 - UART_TX rdy
    CMP R2 0
    BEQ write_block_uart_tx         ;not rdy go and block this task

; can TX to UART!

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R1, R5
    MOV R2 R10
    MOV R3 R9
    ;============================================================================
    ; get R1 - kbuff_wr ptr R2 = R10 amounts to be sent (shunk/small_chunk size)
    ; R9 - ptr to Private (con_device)
    ; r1 - outputs number of written bytes to device
    ;-----------------------------------------------------------------------------

    BL device_write
    POP R6
    POP R9
    POP R7

    CMP R1 0        ;nothing is written - go again
    BEQ write_loop

    ADD R8 R8 R1     ;update ptrs
    ADD R7 R7 R1     ;R7 pointer in user buffer R8-who knows?
    SUB R6 R6 R1     ;decrease amounts for next chunk to send
    B write_loop     ;chunk is sent go to next one

write_block_uart_tx:
    ; Queue the task on UART TX before the re-check. If TX becomes ready
    ; immediately after this, cancel the queued sleep without scheduling.
    LI R1 uart_tx_waitq
    LI R2 WAIT_UART_TX
    BL waitq_prepare_sleep

    LDW R1 [R9 + UARTDEV_MMIO]
    LDW R2 [R1 + 4]             ; re-check after marking blocked
    AND R2 R2 2
    CMP R2 0
    BNE write_unblock_uart_tx   ; if suddenly TX ready - unblock it
                                ; its like to check if we have zero bytes to send at the begining
                                ; putting on frezze task costs time and effort so we dont need to do it if tx is rdy!!!

    BL waitq_sleep_current      ; if task is blocked it sleeps here inside syscall line waiting for irq UART handler ublocks it
                                ; (when TX rdy)
                                ; also this call saves task in trapframe and jumps to schedule and switch other tasks
    B write_wait_uart_tx        ; task awakes here - jumps send uart again!!

write_unblock_uart_tx:
    LI R1 uart_tx_waitq
    BL waitq_cancel_sleep_current

    B write_wait_uart_tx

write_done:
    MOV R1 R8
    POP LR
    RET

driver_bad_pointer:
    LI R1 ERR_FAULT
    POP LR
    RET

bad_fd:
    LI R1 ERR_BADF
    STW R1 [SP + TF_R1]

    B trap_restore

bad_pointer:
    LI R1 ERR_FAULT
    STW R1 [SP + TF_R1]

    B trap_restore

file_read:
    ;================================================================
    ; R1 = file ptr, R2 = user buffer, R3 = len
    ;================================================================
    LDW R4 [R1 + FILE_INODE]
    LDW R4 [R4 + INODE_OPS]
    LDW R4 [R4 + FSOPS_READ]
    JR R4

   ; LDW R4 [R1 + FILE_OPS]
   ; LDW R4 [R4 + FOPS_READ]     ; get read function xdev_read from ops
   ; JR R4                       ; execute it

file_write:
    ;================================================================
    ; R1 = file ptr, R2 = user buffer, R3 = len
    ;================================================================

    LDW R4 [R1 + FILE_INODE]
    LDW R4 [R4 + INODE_OPS]
    LDW R4 [R4 + FSOPS_WRITE]    ; get write function xdev_write from ops
    JR R4                       ; execute it

device_read:
    ;================================================================
    ; R1 = kernel buffer, R2 = len, R3 = uart device pointer
    ;================================================================

    B uart_read_kernel

device_write:
    ;================================================================
    ; R1 = kernel buffer, R2 = len, R3 = uart device pointer
    ;================================================================

    B uart_write_kernel

;================================================================
; read /dev/console - from MMIO UART, consuming currently available RX bytes
;================================================================

uart_read_kernel:
    ; R1 = kernel buffer, R2 = len, R3 = device object pointer
    ; Reads up to R2 bytes from the UART into kernel buffer at R1.
    ; Returns when the UART RX FIFO is empty, without spinning.
    ; Stops early when CR or LF is received.
    LDW R4 [R3 + UARTDEV_MMIO]  ; UART MMIO Base Address
    LI R5 0                     ; index = 0 (bytes read so far)

dr_loop:
    CMP R5 R2                   ; have we read enough bytes?
    BGE dr_done                 ; yes -> return

dr_poll_ready:
    LDW R6 [R4 + 4]             ; read UART_STATUS register
    AND R6 R6 1                 ; bit 0 = RX_READY
    CMP R6 0
    BEQ dr_done                 ; no more buffered input available

    LDW R7 [R4 + 0]             ; pop character from UART_DATA (RX FIFO)
    STB R7 [R1 + R5]            ; store it into the kernel buffer
    ADD R5 R5 1

    ; If we received a line terminator, stop reading early.
    CMP R7 10
    BEQ dr_done
    CMP R7 13
    BEQ dr_done

    B dr_loop

dr_done:
    MOV R1 R5                   ; return number of bytes actually read
    RET

;=================================================================
; write /dev/con - to MMIO UART, polling TX_READY before each byte
;================================================================

uart_write_kernel:
    ;================================================================
    ; R1 = kernel buffer, R2 = len, R3 = device object pointer
    ; Transmits R2 bytes from kernel buffer at R1 through the UART.
    ; Polls the UART_STATUS TX_READY bit before sending each byte.
    ; This is a simple synchronous write that blocks until all bytes are sent.
    ;================================================================
    PUSH LR

    ; mutex for write to console lock
    PUSH R1
    PUSH R2
    PUSH R3
    
    ; Lock console mutex
    BL console_lock
    
    ; Write to UART
    POP R3
    POP R2
    POP R1


    LDW R4 [R3 + UARTDEV_MMIO]  ; UART MMIO Base Address
    LI R5 0                     ; index = 0 (bytes written so far)

dcw_loop:
    CMP R5 R2                   ; have we written all bytes?
    BGE dcw_done                ; yes -> return

dcw_poll_tx:
    LDW R6 [R4 + 4]             ; read UART_STATUS register
    AND R6 R6 2                 ; bit 1 = TX_READY
    CMP R6 0
    BEQ dcw_done

    LDB R7 [R1 + R5]            ; load next byte from kernel buffer
    STW R7 [R4 + 0]             ; write to UART_DATA register (transmit)
    ADD R5 R5 1
    B dcw_loop

dcw_done:
    MOV R1 R5                   ; return number of bytes written


 ; Unlock console mutex for exclusive write to uart device
    PUSH R1
    BL console_unlock
    POP R1


    POP LR
    RET

null_read:
    ;================================================================
    ; R1 = file ptr, R2 = user buffer, R3 = len
    ; /dev/null always returns EOF without touching the destination.
    ;================================================================

    LI R1 0
    RET

null_write:
    ;================================================================
    ; R1 = file ptr, R2 = user buffer, R3 = len
    ; /dev/null discards valid input and reports all bytes written.
    ;================================================================

    PUSH LR
    MOV R6 R3
    CMP R6 0
    BEQ null_write_done

    PUSH R6
    MOV R1 R2
    MOV R2 R6
    LI R3 0                    ; read access from user source
    BL user_buffer_valid_range
    POP R6
    CMP R1 1
    BNE null_write_badptr

null_write_done:
    MOV R1 R6
    POP LR
    RET

null_write_badptr:
    LI R1 ERR_FAULT
    POP LR
    RET

fetch_fd_entry:
    ;================================================================
    ; R1 = fd, R2 = func check mode for read or write access
    ; Returns device object pointer in R1 if valid, or 0 if invalid.
    ; Validity checks:
    ; - fd must be in range [0, MAX_FDS)
    ; - fd table entry must have at least the required flags set
    ;
    ;================================================================
    PUSH R5
    PUSH R6
    PUSH R8

    CMP R1 0
    BLT fd_invalid
    CMP R1 MAX_FDS
    BGE fd_invalid

    MOV R8 R1                   ; preserve fd across task lookup macros
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R4, R4
    TASK_GET_FD_TABLE R4, R4

    SHL R5 R8 2
    ADD R4 R4 R5                ; r4=fd*4+FD_TABLE
    LDW R1 [R4]                 ; R1 = file ptr
    LDW R6 [R1 + FILE_FLAGS]
    AND R6 R6 O_ACCMODE
    ;check func mode for Read/Write access
    CMP R2 FD_FLAG_READ
    BEQ fd_readaccess
    CMP R2 FD_FLAG_WRITE
    BEQ fd_writeaccess

    B fd_invalid
fd_writeaccess:
    CMP R6 O_RDONLY
    BEQ fd_invalid
    B  fd_all_good
fd_readaccess:
    CMP R6 O_WRONLY
    BEQ fd_invalid

fd_all_good:
    POP R8
    POP R6
    POP R5
    RET                         ;on exit R1 - has file ptr

fd_invalid:
    POP R8
    POP R6
    POP R5

    LI R1 0
    RET


;================================================================
; vfs_read: - vfs wrapper read func reads from file/inode - independent from h/w
; R1 = fd, R2 = user buffer, R3 = length
; out: R1 = bytes read or errno
;================================================================
vfs_read:

    PUSH LR
    MOV R7 R2
    MOV R10 R3

    LI R2 FD_FLAG_READ  ; func to validate FD reader access
    BL fetch_fd_entry   ; validate FD and access mode

    CMP R1 0
    BEQ vfs_read_badfd

    MOV R9 R1
    MOV R1 R9
    MOV R2 R7
    MOV R3 R10
    BL file_read
    POP LR
    RET

vfs_read_badfd:
    LI R1 ERR_BADF
    POP LR
    RET

vfs_write:
    ;================================================================
    ; R1 = fd, R2 = user buffer, R3 = length
    ; out: R1 = bytes written or errno
    ;================================================================

    PUSH LR
    MOV R7 R2
    MOV R10 R3

    LI R2 FD_FLAG_WRITE ;func to validate FD writer access
    BL fetch_fd_entry   ;validate FD and access mode

    CMP R1 0
    BEQ vfs_write_badfd

    MOV R9 R1
    MOV R1 R9           ; R1 - file* acc to fd
    MOV R2 R7
    MOV R3 R10
    BL file_write
    POP LR
    RET

vfs_write_badfd:
    LI R1 ERR_BADF
    POP LR
    RET






user_buffer_valid_range:
    ;================================================================
    ; R1 = user ptr, R2 = length, R3 = access type (0=read,1=write)
    ; Returns 1 if the entire user buffer is valid and accessible with
    ; the requested permissions, or 0 if any byte is invalid.
    ; Validation checks:
    ; - length must be > 0
    ; - user pointer must be >= USER_BASE and the end of the buffer must be <= USER_LIMIT
    ; - each page spanned by the buffer must be present (P) and user-accessible (U) in the page table
    ; - if access type is write, pages must also have the writable (W) bit set
    ;================================================================
    PUSH R5
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    LI R4 0
    CMP R2 R4
    BEQ uv_valid

    LI R4 USER_BASE
    CMP R1 R4
    BLT uv_invalid

    LI R4 USER_LIMIT
    ADD R5 R1 R2
    SUB R5 R5 1
    CMP R5 R1
    BLT uv_invalid
    CMP R5 R4
    BGT uv_invalid
    MOV R11 R1              ; save start address; task macros clobber R1
    MOV R12 R5              ; save end address for page calculation
    MOV R4 R3               ; save access type; task macros clobber R3

    GET_CURR_TASK_IDX R6
    GET_TASK_PTR R6, R6
    TASK_GET_PTBR R6, R6
    ; Dynamic page tables live in the supervisor-only allocator pool,
    ; which is identity-mapped into every task address space.
    CMP R6 0
    BEQ uv_invalid

uv_check_pages:
    SHR R7 R11 12
    SHR R8 R12 12
uv_loop:
    ;================================================================
    ; For each page spanned by the buffer, check the corresponding PTE in the page table:
    ; - must be present (P) and user-accessible (U)
    ; - if access type is write, must also have the writable (W) bit set
    ;================================================================

    CMP R7 R8
    BGT uv_valid
    SHL R9 R7 2
    ADD R9 R9 R6
    LDW R10 [R9]
    AND R5 R10 PTE_P
    CMP R5 0
    BEQ uv_invalid
    AND R5 R10 PTE_U
    CMP R5 0
    BEQ uv_invalid
    CMP R4 0
    BEQ uv_check_read
    AND R5 R10 PTE_W
    CMP R5 0
    BEQ uv_invalid
    B uv_next

uv_check_read:
    AND R5 R10 PTE_R
    CMP R5 0
    BEQ uv_invalid

uv_next:
    ADD R7 R7 1
    B uv_loop

uv_valid:
    LI R1 1
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    RET

uv_invalid:
    LI R1 0

    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    RET

copy_from_user:
    ;================================================================
    ; R1 = src user, R2 = len, R4 = dest kernel 
    ; Copies data from user buffer at R1 to kernel buffer at R4, for R2 bytes.
    ; This is a simple byte-by-byte copy that handles unaligned addresses.
    ; Returns the number of bytes copied in R1.
    ;================================================================

   ; DEBUG 2
    PUSH R5
    PUSH R6
    PUSH R7
    LI R5 0
cfu_head:
    CMP R2 0
    BEQ cfu_done
    OR R6 R1 R4
    AND R6 R6 3
    CMP R6 0
    BEQ cfu_word
    LDB R7 [R1]
    STB R7 [R4]
    ADD R1 R1 1
    ADD R4 R4 1
    ADD R5 R5 1
    SUB R2 R2 1
    B cfu_head
cfu_word:
    CMP R2 4
    BLT cfu_tail
    LDW R7 [R1]
    STW R7 [R4]
    ADD R1 R1 4
    ADD R4 R4 4
    ADD R5 R5 4
    SUB R2 R2 4
    B cfu_word
cfu_tail:
    CMP R2 0
    BEQ cfu_done
    LDB R7 [R1]
    STB R7 [R4]
    ADD R1 R1 1
    ADD R4 R4 1
    ADD R5 R5 1
    SUB R2 R2 1
    B cfu_tail
cfu_done:
    MOV R1 R5
    POP R7
    POP R6
    POP R5
    RET

copy_to_user:
    ;================================================================
    ; R1 = dest user, R2 = len, R4 = src kernel 
    ; Copies data from kernel buffer at R4 to user buffer at R1, for R2 bytes.
    ; This is a simple byte-by-byte copy that handles unaligned addresses.
    ; Returns the number of bytes copied in R1.
    ;================================================================

   ; DEBUG 2
    PUSH R5
    PUSH R6
    PUSH R7
    LI R5 0
ctu_head:
    CMP R2 0
    BEQ ctu_done
    OR R6 R1 R4
    AND R6 R6 3
    CMP R6 0
    BEQ ctu_word
    LDB R7 [R4]
    STB R7 [R1]
    ADD R1 R1 1
    ADD R4 R4 1
    ADD R5 R5 1
    SUB R2 R2 1
    B ctu_head
ctu_word:
    CMP R2 4
    BLT ctu_tail
    LDW R7 [R4]
    STW R7 [R1]
    ADD R1 R1 4
    ADD R4 R4 4
    ADD R5 R5 4
    SUB R2 R2 4
    B ctu_word
ctu_tail:
    CMP R2 0
    BEQ ctu_done
    LDB R7 [R4]
    STB R7 [R1]
    ADD R1 R1 1
    ADD R4 R4 1
    ADD R5 R5 1
    SUB R2 R2 1
    B ctu_tail
ctu_done:
    MOV R1 R5
    POP R7
    POP R6
    POP R5
    RET

handle_debug:
    ; Debug trap - just return
    B trap_restore

handle_irq:
    ;================================================================
    ; Read the pending IRQ vector from STVAL    
    ; and dispatch based on the IRQ number. For this platform:
    ; - IRQ 0 = Timer/PIT
    ; - IRQ 1 = UART RX
    ;================================================================

    CSRR R1 STVAL

    CMP R1 0
    BEQ handle_timer_irq

    CMP R1 1
    BEQ handle_uart_irq
    ;================================================================
    ; Default IRQ handling: acknowledge PIC and restore
    ;================================================================
    LI R2 0x00102000
    STW R1 [R2 + 8]             ; PIC_ACK = R1
    B trap_restore

handle_timer_irq:

    ;================================================================
    ; Acknowledge IRQ 0 (Timer) in PIC MMIO 
    ;================================================================ 

    LI R2 0x00102000
    LI R3 0
    STW R3 [R2 + 8]             ; PIC_ACK = 0
    
    ; Increment timer tick counter
    LI R1 timer_ticks
    LDW R2 [R1]
    ADD R2 R2 1
    STW R2 [R1]

    ;================================================================
    ; Wake sleeping tasks whose time has expired
    ;================================================================
    
    LI R1 sleep_waitq
    LDW R8 [R1]                ; R8 = current sleep_waitq mask
    LI R9 0                    ; R9 = tasks to wake bitmask
    LI R3 0                    ; task index

timer_wake_scan:
    CMP R3 MAX_TASKS
    BGE timer_wake_scan_done
    
    ; Check if this task is in the sleep wait queue
    LI R6 1
    SHL R6 R6 R3               ; bit for this task
    AND R7 R8 R6
    CMP R7 0
    BEQ timer_wake_next        ; not in sleep queue
    
    ; Task is sleeping, check if it's time to wake
    GET_TASK_PTR R5, R3
    TASK_GET_WAKE_TIME R7, R5
    CMP R2 R7                  ; current time >= wake time?
    BLT timer_wake_next
    
    ; Mark this task for wakeup
    OR R9 R9 R6                 ; add to wake bitmask bitwize

timer_wake_next:
    ADD R3 R3 1
    B timer_wake_scan

timer_wake_scan_done:
    ; If no tasks to wake, skip
    CMP R9 0
    BEQ timer_no_wake
    
    ; Wake the expired tasks using our new function
    LI R1 sleep_waitq
    MOV R2 R9
    BL waitq_wake_bitmask 

timer_no_wake:

    ; Yield the CPU (reschedule and switch tasks)
    B schedule_and_switch

handle_uart_irq:
    ;================================================================
    ; Acknowledge IRQ 1, then wake tasks blocked on UART RX/TX queues.
    ; The wait queues contain exactly the tasks that blocked on this
    ; device condition, so the IRQ path no longer scans every task and
    ; decodes TASK_WAIT reasons by hand.
    ;================================================================

    LI R2 0x00102000
    LI R3 1
    STW R3 [R2 + 8]             ; PIC_ACK = 1

    ; Current UART interrupt source is coarse, so wake both sides.
    ; The resumed syscall loops re-check hardware status before doing I/O.
    LI R1 uart_rx_waitq
    BL waitq_wake_all
    LI R1 uart_tx_waitq
    BL waitq_wake_all

uart_wake_done:
    ; Resume the interrupted task immediately
    B trap_restore

trap_restore:
    ;================================================================
    ; this does a resume of task restores state frame
    ; and makes SRET - machine runs the task
    ; note SP should point to task's kernel trapframe!
    ; Restore privileged state saved after the GPRs.
    ;================================================================

    POP R1                  ; stval, informational only
    POP R1                  ; scause, informational only
    POP R1
    CSRW SSTATUS R1
    POP R1
    CSRW SFLAGS R1
    POP R1
    CSRW SEPC R1
    POP R1                  ; interrupted task SP
    CSRW SSCRATCH R1        ; task SP goes to SSCRATCH

    ; Restore interrupted GPR state in reverse order.
    POP R15
    POP R14
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    POP R4
    POP R3
    POP R2
    POP R1
    ;================================================================
    ; Switch back from kernel stack to interrupted task stack.
    ; Before: SP=kernel stack top, SSCRATCH=task SP.
    ; After:  SP=task SP, SSCRATCH=kernel stack top for next trap.
    ;================================================================

    CSRRW SP SSCRATCH SP
    SRET


; ================================================================
; TASK SCHEDULER (compatible with current KR32 assembler)
; ================================================================


;=================================================================
; Trapframe layout on kernel stack (matching trap_entry push order)
;=================================================================


.EQU TF_STVAL,     0          ; trapframe privileged state saved by trap_entry
.EQU TF_SCAUSE,    4
.EQU TF_SSTATUS,   8
.EQU TF_SFLAGS,   12
.EQU TF_SEPC,     16
.EQU TF_USP,      20          ; saved interrupted task SP
.EQU TF_R15,      24          ; saved GPRs, matching trap_restore pop order
.EQU TF_R14,      28
.EQU TF_R12,      32
.EQU TF_R11,      36
.EQU TF_R10,      40
.EQU TF_R9,       44
.EQU TF_R8,       48
.EQU TF_R7,       52
.EQU TF_R6,       56
.EQU TF_R5,       60
.EQU TF_R4,       64
.EQU TF_R3,       68
.EQU TF_R2,       72
.EQU TF_R1,       76

;=============================================================
; System Call Numbers
;=============================================================

.EQU SYS_YIELD,    0
.EQU SYS_EXIT,     1
.EQU SYS_GETPID,   2
.EQU SYS_DEBUG,    3
.EQU SYS_WRITE,    4
.EQU SYS_READ,     5
.EQU SYS_OPEN,     6
.EQU SYS_CLOSE,    7
.EQU SYS_PIPE,     8
.EQU SYS_DUP,      9
.EQU SYS_GETTIME,  10      ; NEW: get time of day - returns seconds since epoch
.EQU SYS_BRK,      11      ; NEW: change program break - memory allocation
.EQU SYS_SBRK,     12      ; NEW: increment program break - memory allocation
.EQU SYS_EXECVE,   13      ; NEW: execute a new program
.EQU SYS_FORK,     14      ; NEW: clone the current task
.EQU SYS_SLEEP,     15      ; sleep for specified milliseconds
.EQU SYS_WAITPID,   16      ; wait for child process to change state
.EQU SYS_MKDIR,     17      ; mkdir in overlay fsys
.EQU SYS_RMDIR,     18      ; rmdir in overlay fsys
.EQU SYS_UNLINK,     19     ; unlink in overlay fsys
.EQU SYS_DUP2,      20
.EQU SYS_KILL,      21
.EQU SYS_GETPROCS,  22
.EQU SYS_COUNT,     23

.EQU SIGKILL,        9


;=============================================================
; Task States
;=============================================================

.EQU TASK_DEAD,        0    ; not runnable, can be recycled for new task
.EQU TASK_READY,       1    ; ready to run
.EQU TASK_RUNNING,     2    ; currently running
.EQU TASK_BLOCKED_IO,  3    ; blocked on I/O operation
.EQU TASK_SLEEPING,    4    ; sleeping/waiting
.EQU TASK_ZOMBIE,      5    ; terminated but not yet reaped
.EQU TASK_WAIT_MUTEX,  6    ; waiting for mutex
;=============================================================
; Task wait reasons
;=============================================================

.EQU WAIT_NONE,        0
.EQU WAIT_UART_RX,     1
.EQU WAIT_UART_TX,     2
.EQU WAIT_PIPE_READ,   3
.EQU WAIT_PIPE_WRITE,  4
.EQU WAIT_SLEEP,       5    ; sleeping on timer
.EQU WAIT_CHILD,       6    ; waiting for child to exit
.EQU WAIT_MUTEX,       7    ; wait for mutex
;=============================================================
; Task resume modes
;=============================================================

.EQU RESUME_TRAP,      0
.EQU RESUME_KERNEL,    1

;=============================================================
; Wait queue layout
;=============================================================

; A wait queue is currently a fixed-task bitmask. Bit N means task N is
; waiting on this resource. This is intentionally simple while the kernel
; has a fixed small task table; it can later become a linked list without
; changing device code much.
.EQU WQ_MASK,          0
.EQU WQ_SIZE,          4

; =============================================================
; Task structure offsets
; =============================================================

.EQU TASK_KSP,     0          ; saved kernel trapframe stack pointer
.EQU TASK_USP,     4          ; last saved interrupted task stack pointer
.EQU TASK_PC,      8          ; debug/metadata: entry or last known PC
.EQU TASK_STATE,  12          ; TASK_READY, TASK_RUNNING, etc.
.EQU TASK_PID,    16          ; task ID for debugging/metadata
.EQU TASK_PTBR,   20          ; physical base of this task's page table
.EQU TASK_FD_TABLE, 24        ; pointer to task file descriptor table
.EQU TASK_WAIT,   28          ; WAIT_* reason when task is blocked
.EQU TASK_RESUME, 32          ; RESUME_* mode for TASK_KSP
.EQU TASK_KBUF_WR_PTR, 36     ; pointer to this task's kernel write buffer
.EQU TASK_KBUF_RD_PTR, 40     ; pointer to this task's kernel read buffer
.EQU TASK_DATA_PAGE, 44       ; pointer to this task's data page (user heap, exec/args, stack scratch)
.EQU TASK_CODE_PAGE, 48       ; physical page backing the current execve-loaded user image
    ; TASK_CODE_PAGE tracks the physical page mapped at USER_CODE_VA.
    ; When execve replaces a process image, the new page is allocated,
    ; mapped at USER_CODE_VA, and stored here. The previous page is freed.
.EQU TASK_USTACK_PAGE, 52     ; physical page backing fixed USER_STACK_VA
.EQU TASK_KSTACK_PAGE, 56     ; identity-mapped physical kernel stack page
.EQU TASK_PPID,        60     ; parent process ID for execve / inherited by children
.EQU TASK_BREAK,       64     ; current program break ptr
.EQU TASK_WAKE_TIME,  68     ; absolute time when sleep expires
.EQU TASK_EXIT_CODE,  72     ; exit code of terminated task
.EQU TASK_WAIT_CHILD, 76     ; PID of child being waited for
.EQU TASK_WAITQ_PTR,  80     ; wait queue this task is blocked on, or NULL
.EQU TASK_SIZE,       84     ; current task struc size



; =============================================================
; important kernel data structures and constants
; =============================================================

;.ORG 0x7300

CURRENT_TASK:
    .WORD 0
TIMER_TICKS:
    .WORD 0

;==============================================================
; kernel file pool for 32 openings open can be made for the same fd
; FILE_SIZE = file struct size
; holds list of file structs
; file_used is array of used file structs 
; in the pool, when array element is NULL means 
; free, non-NULL means used
;==============================================================

.EQU MAX_FILES, 32    ;max files can be opened

file_pool:
    .SPACE MAX_FILES * FILE_SIZE

file_used:
    .SPACE MAX_FILES * 4

;==============================================================
; File descriptor table per task and device objects
;==============================================================

.EQU MAX_FDS, 120   ;up to a page of 4k for fd tables per task, each entry is 4 bytes (file ptr) so 512 entries

;==============================================================
; File objects and console device
;==============================================================

file_stdin:
    .WORD console_inode      ; FILE_INODE
    .WORD 0                  ; FILE_OFFSET
    .WORD O_RDONLY           ; FILE_FLAGS

file_stdout:
    .WORD console_inode      ; FILE_INODE
    .WORD 0                  ; FILE_OFFSET
    .WORD O_WRONLY           ; FILE_FLAGS

file_stderr:
    .WORD console_inode      ; FILE_INODE
    .WORD 0                  ; FILE_OFFSET
    .WORD O_WRONLY           ; FILE_FLAGS

console_inode:
    .WORD dev_console_ops    ; INODE_OPS
    .WORD con_device         ; INODE_PRIVATE
    .WORD INODE_CHAR         ; INODE_TYPE
    .WORD 0                  ; size
    .WORD 1                  ; refcnt

dev_console_ops:
    .WORD devfs_open
    .WORD devfs_read
    .WORD devfs_write
    .WORD devfs_close
    .WORD 0
    .WORD devfs_lookup
    .WORD 0
    .WORD 0
    .WORD 0
    .WORD 0

null_ops:
    .WORD devfs_open
    .WORD null_read
    .WORD null_write
    .WORD devfs_close
    .WORD 0
    .WORD devfs_lookup
    .WORD 0
    .WORD 0
    .WORD 0
    .WORD 0

devfs_ops:
    .WORD devfs_open
    .WORD devfs_read
    .WORD devfs_write
    .WORD devfs_close
    .WORD 0
    .WORD devfs_lookup
    .WORD 0
    .WORD 0
    .WORD 0
    .WORD 0

;==============================================================
; NSFS data and sructures
;==============================================================

;=================================================================
; NSFS private vnode stored behind inode->private.
; Later this can hold a cached path key, namespace id, host handle,
; materialized size/type, dirty flags, and page-cache pointer.
.EQU NSFS_NODE_NAMESPACE, 0
.EQU NSFS_NODE_PATH,      4
.EQU NSFS_NODE_TYPE,      8
.EQU NSFS_NODE_SIZE,     12
.EQU NSFS_NODE_FLAGS,    16
.EQU NSFS_NODE_PATH_BUF, 20
.EQU NSFS_NODE_SIZEOF,   NSFS_NODE_PATH_BUF + EXEC_MAX_PATH
;================================================================

.EQU NSFS_DEFAULT_NS,     0
.EQU NSFS_MAX_NODES,     64

.EQU NSFS_TYPE_FILE,      1
.EQU NSFS_TYPE_DIR,       2

;=========================================================================
; payload wire (reply) format for NSFS index message. made by host and sent to guest. 
; used for building the NSFS index table in guest memory. 
;
;=========================================================================
.EQU NSFS_WIRE_NS,        0
.EQU NSFS_WIRE_TYPE,      4
.EQU NSFS_WIRE_SIZE,      8
.EQU NSFS_WIRE_VERSION,  12
.EQU NSFS_WIRE_PATH_LEN, 16
.EQU NSFS_WIRE_HDR_SIZEOF, 20

;=========================================================================
; NSFS index table item structure
;=========================================================================
.EQU NSFS_INDEX_NS,       0
.EQU NSFS_INDEX_TYPE,     4
.EQU NSFS_INDEX_SIZE,     8
.EQU NSFS_INDEX_VERSION, 12
.EQU NSFS_INDEX_PATH,    16
.EQU NSFS_INDEX_PATH_LEN,20
.EQU NSFS_INDEX_ENTRY_SIZEOF, 24

.EQU MAX_NSFS_NAMESPACES,    4
.EQU MAX_NSFS_INDEX_ENTRIES, 256
.EQU MAX_NSFS_DIRS,          512
.EQU MAX_NSFS_DIR_ENTRIES,   256


.EQU NSFS_DIR_NS,         0
.EQU NSFS_DIR_PATH,       4
.EQU NSFS_DIR_FLAGS,      8
.EQU NSFS_DIR_SIZEOF,    12

.EQU NSFS_DIR_IDX_NS,       0
.EQU NSFS_DIR_IDX_PARENT,   4
.EQU NSFS_DIR_IDX_NAME,     8
.EQU NSFS_DIR_IDX_INDEX,   12
.EQU NSFS_DIR_IDX_TYPE,    16
.EQU NSFS_DIR_IDX_SIZEOF,  20

.EQU NSFS_INDEX_PATH_POOL_SIZE, 4096

;=========================================================================
;
; nsfs_ops table for root inode and all other inodes.
;=========================================================================

nsfs_ops:
    .WORD nsfs_open
    .WORD nsfs_read
    .WORD nsfs_write
    .WORD nsfs_close
    .WORD nsfs_readdir
    .WORD nsfs_lookup
    .WORD nsfs_create
    .WORD nsfs_unlink
    .WORD nsfs_mkdir
    .WORD nsfs_rmdir

;=========================================================================
;
; nsfs root inode and root path string. The root inode is a directory with no size and a refcnt of 1.
;=========================================================================

nsfs_root_inode:
    .WORD nsfs_ops          ; INODE_OPS
    .WORD nsfs_root_node    ; INODE_PRIVATE
    .WORD INODE_DIR         ; INODE_TYPE
    .WORD 0                 ; size
    .WORD 1                 ; refcnt

nsfs_root_path:
    .ASCIIZ "/"

;=========================================================================
;
; nsfs root node. This is the private data for the root inode, 
;which is a directory with no size and a refcnt of 1.
;=========================================================================

nsfs_root_node:
    .WORD NSFS_DEFAULT_NS
    .WORD nsfs_root_path
    .WORD INODE_DIR
    .WORD 0
    .WORD 0

;=========================================================================
;
;nsfs NODE pool and used idx array, index count, index table, and path pool for index entries.
;=========================================================================

nsfs_node_pool:
    .SPACE NSFS_MAX_NODES * NSFS_NODE_SIZEOF

nsfs_node_used:
    .SPACE NSFS_MAX_NODES * 4

nsfs_namespace_count:
    .WORD 0

nsfs_namespace_ids:
    .SPACE MAX_NSFS_NAMESPACES * 4

;=========================================================================
; nsfs index table and path pool for index entries.
;=========================================================================
nsfs_index_count:
    .WORD 0

nsfs_index_table:
    .SPACE MAX_NSFS_INDEX_ENTRIES * NSFS_INDEX_ENTRY_SIZEOF

nsfs_index_path_next:
    .WORD 0
; blob of paths for index entries, 
; ptr is in NSFS_INDEX_PATH
; each path is a null-terminated string
nsfs_index_path_pool:   
    .SPACE NSFS_INDEX_PATH_POOL_SIZE

;=========================================================================
; nsfs dir table and path pool for index entries.
;=========================================================================

; Derived directory table and child index for NSFS, partitioned by namespace.
nsfs_dir_count:
    .WORD 0

nsfs_dir_index_count:
    .WORD 0

nsfs_dir_table:
    .SPACE MAX_NSFS_DIRS * NSFS_DIR_SIZEOF

nsfs_dir_index:
    .SPACE MAX_NSFS_DIR_ENTRIES * NSFS_DIR_IDX_SIZEOF


;=========================================================================
;
;uart device struct and queues for RX/TX
;=========================================================================

uart_rx_queue:
    .WORD 0

uart_tx_queue:
    .WORD 0

;=========================================================================
;
;
;=========================================================================

con_device:
    .WORD uart_rx_queue
    .WORD uart_tx_queue
    .WORD 0x00100000

;=========================================================================
; pipe ops (private)
;
;=========================================================================

pipe_ops:
    .WORD 0
    .WORD pipe_read
    .WORD pipe_write


;==============================================================
; device registry
; used for open lookups
;==============================================================

dev_console_name:
    .ASCIIZ "/dev/console"

dev_null_name:
    .ASCIIZ "/dev/null"

.EQU DEV_NAME,    0
.EQU DEV_OPS,     4
.EQU DEV_PRIVATE, 8
.EQU DEV_SIZE,    12

.EQU DEVICE_COUNT, 2

;=========================================================================
; device table - used to enumarate and find exact device and privide with ops 
; for that device
;
;=========================================================================

device_table:

dev_console:
    .WORD dev_console_name
    .WORD dev_console_ops
    .WORD con_device

dev_null:
    .WORD dev_null_name
    .WORD null_ops
    .WORD null_device

null_device:
    .WORD 0
    .WORD 0
    .WORD 0

;=========================================================================
; pipe struct
;
;=========================================================================

.EQU MAX_PIPES     4
.EQU PIPE_HEAD     0        ;used for wr to pipe
.EQU PIPE_TAIL     4        ;for rd
.EQU PIPE_COUNT    8        ;amount of wr/rd cycle
.EQU PIPE_RWAIT   12        ;rd waitq - processes waiting read (blocked) like uart_rx_waitq (by bits) task 0 - 1 bit and so on
.EQU PIPE_WWAIT   16        ;wr waitq - current procs waiting for write (blocked)
.EQU PIPE_READERS 20      ; live read endpoint file objects
.EQU PIPE_WRITERS 24      ; live write endpoint file objects
.EQU PIPE_BUFFER  28        ; circular pipe buffer
.EQU PIPE_SIZE    284

pipe_pool:
    .SPACE MAX_PIPES * PIPE_SIZE

pipe_used:
    .SPACE MAX_PIPES * 4

;==============================================================
; Wait queues for: UART console device / sleeping / waitpid
;==============================================================

; Separate queues are used for separate blocking conditions. A single UART
; device can wake readers when RX data arrives and writers when TX becomes
; ready, so it owns one queue for each condition.
uart_rx_waitq:
    .WORD 0                    ; WQ_MASK: tasks waiting for RX_READY

uart_tx_waitq:
    .WORD 0                    ; WQ_MASK: tasks waiting for TX_READY

; Wait queue for sleeping tasks (woken by timer interrupt)
sleep_waitq:
    .WORD 0                    ; WQ_MASK: tasks sleeping on timer

; Wait queue for parent tasks waiting for children to exit
child_waitq:
    .WORD 0                    ; WQ_MASK: parents waiting for children

; ==================================================
; VFS ops table struc
; ==================================================
; for TARFS in RO
.EQU FSOPS_OPEN,       0
.EQU FSOPS_READ,       4
.EQU FSOPS_WRITE,      8
.EQU FSOPS_CLOSE,     12
.EQU FSOPS_READDIR,   16
.EQU FSOPS_LOOKUP,    20
; for R/W ops
.EQU FSOPS_CREATE,    24
.EQU FSOPS_UNLINK,    28
.EQU FSOPS_MKDIR,     32
.EQU FSOPS_RMDIR,     36

.EQU FSOPS_SIZE,      40

;=========================================================================
; VFS inst for tarfs
;
;=========================================================================


tarfs_ops:
    .WORD tarfs_open
    .WORD tarfs_read
    .WORD tarfs_write      
    .WORD tarfs_close
    .WORD tarfs_readdir
    .WORD tarfs_lookup
    .WORD 0 
    .WORD 0
    .WORD 0
    .WORD 0

;=========================================================================
; VFS inode inst for tarfs
;
;=========================================================================

tarfs_inode:
    .WORD tarfs_ops
    .WORD tar_index





; ==================================================
; TARFS - RO initial system (load/start process)
; ==================================================

; ==================================================
; dir_index entry
; ==================================================

.EQU DIR_IDX_PARENT, 0       ; parent directory ID
.EQU DIR_IDX_TAR,     4      ; TAR index number
.EQU DIR_IDX_NAME,    8      ; child name pointer
.EQU DIR_IDX_TYPE,   12      ; file/dir
.EQU DIR_IDX_SIZEOF, 16

;=================================================
; dir_table entry
;=================================================

.EQU  DIR_ID_PATH, 0      ; ID for every dirs like "/bin/" etc.

;=================================================

.EQU MAX_TAR_FILES, 64
.EQU MAX_TAR_DIRS, 64

;=============================================================
; TAR index entry layout
;=============================================================

.EQU TAR_IDX_NAME,   0     ; ptr to filename string
.EQU TAR_IDX_DATA,   4     ; ptr to file data
.EQU TAR_IDX_SIZE,   8     ; file size
.EQU TAR_IDX_TYPE,  12     ; file or directory
.EQU TAR_IDX_SIZEOF, 16

tar_index:          ; the tar index is a simple array of fixed-size entries, 
                    ; each containing the file name, size, and offset in the tarfs image. 
                    ; The index is populated at boot time by scanning the tarfs image 
                    ; and extracting this metadata for each file. 
                    ; This allows for O(n) lookups by name without 
                    ; parsing the entire tar header on each access.

    .SPACE TAR_IDX_SIZEOF * MAX_TAR_FILES

tar_count:          ; number of files in the tarfs image, 
                    ; set at boot time when the index is populated

    .WORD 0

tar_limit:
    .WORD 0

; additional struc for dirs 
tar_dir_index:      ; holds strucs for directories in the tarfs image, 
                    ; set at boot time when the index is populated
    .SPACE DIR_IDX_SIZEOF * MAX_TAR_FILES
; dir ids table 
tar_dir_table:      ; holds ptrs to the pathnames of directories in the tarfs image, 
                    ; set at boot time when the index is populated
    .SPACE MAX_TAR_DIRS * 4

tar_dir_count:      ; number of directories in the tarfs image, 
                    ; set at boot time when the index is populated
    .WORD 0

;==============================================================
; TARFS file header layout and constants
;==============================================================

.EQU TAR_NAME_OFF,      0
.EQU TAR_SIZE_OFF,    124
.EQU TAR_TYPE_OFF,    156

.EQU TAR_HEADER_SIZE, 512


tarfs_open:
    LI R1 0
    RET

tarfs_close:
    LI R1 0
    RET

; --------------------------------------------------
; tarfs_lookup - lookup a file in the tar index by name, for open and read operations
;
; in R1 = pathname input (e.g. "/file.txt")
;
; returns:
;   ;R1 = new inode ptr inited for file found in lookup
;   ;R1 = 0 if not found
; --------------------------------------------------

tarfs_lookup:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8 R1              ; pathname
    LDB R2 [R8]
    LI R3 47               ; accept normal absolute paths: "/etc/motd"
    CMP R2 R3
    BNE lookup_path_ready
   ; ADD R8 R8 1           ; correction we dont skip leading / all paths for tarfs start from /...

lookup_path_ready:

    LI R9 0                ; index

    LI R10 tar_count
    LDW R10 [R10]

tar_lookup_loop:

    CMP R9 R10
    BGE tar_lookup_not_found

    ; entry address

    LI R1 tar_index

    LI R2 TAR_IDX_SIZEOF
    MUL R3 R9 R2
    ADD R1 R1 R3            ; 

    ; compare names, allowing the tar index's directory slash to be omitted
    ; by the caller while preserving the original index path for readdir.

    LDW R3 [R1 + TAR_IDX_TYPE]
    LDW R2 [R1 + TAR_IDX_NAME]
    MOV R1 R8

    BL path_match

    CMP R1 1
    BNE tar_lookup_next
    CMP R2 0
    BEQ tar_lookup_found
    LI R1 INODE_DIR
    CMP R3 R1
    BEQ tar_lookup_found

tar_lookup_next:
    ADD R9 R9 1
    B tar_lookup_loop

tar_lookup_found:

    LI R1 tar_index
    LI R2 TAR_IDX_SIZEOF
    MUL R3 R9 R2
    ADD R11 R1 R3        ; R11 = &tar_index[R9]

    ;alloc node for this file

    BL inode_alloc
    CMP R1 0
    BEQ tar_lookup_not_found
    MOV R10 R1              ; r10 = new inode ptr

    ; init this node with data from &tar_index[R9]

    MOV R1 R10              ; inode
    LI  R2 tarfs_ops        ; ops table
    MOV R3 R11              ; private = tar entry
      
    LDW R4 [R11 + TAR_IDX_TYPE] ; FILE type
    LDW R5 [R11 + TAR_IDX_SIZE] ; file size 
    BL inode_init

    MOV R1 R10              ;R1 = new node ptr inited for file found in lookup

    POP R10
    POP R9
    POP R8
    POP LR                  
    RET

tar_lookup_not_found:

    LI R1 0             ; R1 = NULL

    POP R10
    POP R9
    POP R8
    POP LR
    RET


; --------------------------------------------------
; tarfs_init - initialize the tarfs by scanning the tar archive and populating the index
; R1 = pointer to the start of the tar archive
; it also builds the directory table and index for directories for tarfs 
; readdir and lookup operations
; --------------------------------------------------

tarfs_init:
    PUSH LR

    BL tar_scan_archive
    BL tar_build_dir_table
    BL tar_build_dir_index

    POP LR
    RET

;=-------------------------------------------------=
; tar_build_dir_index - build the directory index for tarfs
; this is used for readdir and lookup operations
; it scans the tar_index and builds a directory index for all directories in the tarfs image
;=-------------------------------------------------=

tar_build_dir_index:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    LI R8 tar_index
    LI R9 0                  ; TAR index number

dir_index_loop:
    LI R1 tar_count
    LDW R1 [R1]

    CMP R9 R1
    BGE dir_index_done

    MOV R1 R9
    BL tar_find_parent_dir

    ; ------------------------------------------------------------
    ; Did we find a parent?
    ; ------------------------------------------------------------
    li R4 -1    
    CMP R1 R4
    BEQ dir_index_next

    ; ------------------------------------------------------------
    ; R1 = parent DIR_ID
    ; R2 = child name
    ; R3 = TAR type
    ;
    ; Add:
    ;
    ;   parent
    ;   tar index
    ;   child name
    ;   type
    ; ------------------------------------------------------------
    ; ------------------------------------------------------------
    ; R8 = pointer to TAR index (R1) entry
    ; ------------------------------------------------------------

    LI R4 tar_dir_index ;dir-index base

    ; R4 = R4 + R9 * DIR_IDX_SIZEOF
    ; compute address to struct item in tar_dir_index 
    LI R5 DIR_IDX_SIZEOF
    MUL R5 R9 R5
    ADD R4 R4 R5    ; R4 = &tar_dir_index[R1]

    ; R1 = parent directory ID
    ; R9 = TAR index number
    ; R2 = child name pointer
    ; R3 = TAR type
    ; add entry to tar_dir_index

    STW R1 [R4 + DIR_IDX_PARENT]
    STW R9 [R4 + DIR_IDX_TAR]
    STW R2 [R4 + DIR_IDX_NAME]
    STW R3 [R4 + DIR_IDX_TYPE]

dir_index_next:
    ADD R9 R9 1
    B dir_index_loop

dir_index_done:

    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

; ================================================================
; tar_find_parent_dir
;
; IN:
;   R1 = TAR index number
;
; OUT:
;   R1 = parent DIR_ID
;   R2 = child name pointer
;   R3 = TAR type
;
; ================================================================

tar_find_parent_dir:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; ------------------------------------------------------------
    ; R8 = pointer to TAR index (R1) entry
    ; ------------------------------------------------------------

    LI R8 tar_index

    ; R9 = R1 * TAR_IDX_SIZEOF
    LI R9 TAR_IDX_SIZEOF
    MUL R9 R1 R9
    ADD R8 R8 R9    ; R8 = &tar_index[R1]

    ; ------------------------------------------------------------
    ; Save information about the TAR object
    ; ------------------------------------------------------------

    LDW R10 [R8 + TAR_IDX_NAME]     ; R10 = full pathname
    LDW R11 [R8 + TAR_IDX_TYPE]     ; R11 = type

    ; ------------------------------------------------------------
    ; R12 = directory ID we are testing
    ; ------------------------------------------------------------

    LI R12 0

dir_find_table_loop:

    ; Have we checked all directories?

    LI R9 tar_dir_count
    LDW R9 [R9]

    CMP R12 R9
    BGE dir_find_parent_fail

    ; ------------------------------------------------------------
    ; Get directory pathname
    ;
    ; tar_dir_table[DIR_ID]
    ; ------------------------------------------------------------

    LI R9 tar_dir_table

    SHL R1 R12 2
    ADD R9 R9 R1

    LDW R9 [R9]                     ; R9 = directory path

    ; ------------------------------------------------------------
    ; Ask:
    ;
    ; Is R10 directly inside R9 ?
    ;
    ; IN:
    ;   R1 = parent path ie  "/bin/"
    ;   R2 = full object path ie  "/bin/cat"
    ;
    ; OUT:
    ;   R1 = 1 if yes
    ;   R2 = child name pointer
    ;
    ; ------------------------------------------------------------

    MOV R1 R9                       ; parent path
    MOV R2 R10                      ; object path

    BL tar_path_is_child    ;check object path is child of parent path

    CMP R1 0
    BNE dir_found_parent

    ADD R12 R12 1
    B dir_find_table_loop


dir_found_parent:

    ;=------------------------------------------------------------=
    ; Return:
    ;
    ; R1 = directory ID
    ; R2 = child name
    ; R3 = TAR type
    ;=------------------------------------------------------------=

    MOV R1 R12
    MOV R3 R11

    ; R2 already returned by tar_path_is_child

    B dir_find_parent_done


dir_find_parent_fail:

    ; No parent found.
    ;
    ; For now return -1.
    ;

    LI R1 -1
    LI R2 0
    LI R3 0
dir_find_parent_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

; ================================================================
; tar_path_is_child
;
; IN:
;   R1 = parent directory path - like "/bin/"
;   R2 = object full path - like "/bin/cat"
;
; OUT:
;   R1 = 1 if object is immediate child ie "/bin/cat" is child of "/bin/"
;   R1 = 0 otherwise
;   R2 = child name pointer when successful
;
; ================================================================


tar_path_is_child:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1              ; R8 = parent path
    MOV R9 R2              ; R9 = object path


; ------------------------------------------------
; Compare parent path with beginning of object path
; ------------------------------------------------

compare_loop:
    LDB R10 [R8]
    LDB R11 [R9]
    CMP R10 0
    BEQ parent_finished ;if parent path is empty, we have matched the parent path
    CMP R10 R11
    BNE not_child       ;if chars dont match, not a child
    ADD R8 R8 1
    ADD R9 R9 1
    B compare_loop


; ------------------------------------------------
; Parent path matched.
;
; R9 now points at remainder of object path.
;
; Example:
;
; parent = "/bin/"
; object = "/bin/cat"
;
; R9 -> "cat"
; ------------------------------------------------

parent_finished:

    ; Empty remainder?
    LDB R10 [R9]
    CMP R10 0
    BEQ not_child   ;if object path is empty, not a child

    ; Save child-name pointer
    MOV R2 R9       ;when successful, R2 = child name pointer on return


; ------------------------------------------------
; Scan remainder of the object path for additional '/' characters
;
; We accept exactly ONE path component.
;
; "cat"       -> YES
; "sub/"      -> YES (directory)
; "sub/cat"   -> NO
; ------------------------------------------------

child_loop:

    LDB R10 [R9]

    ; End of string = one component
    CMP R10 0
    BEQ child_found ; ie "/bin/cat" is an immediate child of "/bin/"

    ; Another '/' means another component
    LI  R5 47 
    CMP R10 R5
    BEQ child_slash   ; check after slash ie "/bin/sub/cat" "c" - not imm child "null" imm child
    ADD R9 R9 1
    B child_loop
; ------------------------------------------------
; We found '/'
;
; It can be:
;
; "sub/"       -> trailing slash -> YES
; "sub/cat"    -> another component -> NO
; ------------------------------------------------

child_slash:
    ADD R9 R9 1
    LDB R10 [R9]
    ; '/' was the last character
    ; therefore this is a directory name
    CMP R10 0
    BEQ child_found

    ; Something follows '/'
    ; therefore there is another component
    B not_child

; ------------------------------------------------
; Success
; ------------------------------------------------
child_found:
    LI R1 1
    B tar_path_is_child_done
; ------------------------------------------------
; Not an immediate child
; ------------------------------------------------

not_child:
    LI R1 0
tar_path_is_child_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;--------------------------------------------------
; build_dir_table - build the directory table for tarfs
;
;--------------------------------------------------

tar_build_dir_table:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; root is always directory 0
    LI R8 tar_dir_table
    LI R9 root_path             ;put root path in dir_table[0]
    STW R9 [R8]

    LI R10 1                    ; R10 = next dir id to assign
    LI R11 tar_index            ; R11 = &tar_index[0]
    LI R12 0                    ; R12 = tar_count

dir_table_loop:

    LI  R1 tar_count
    LDW R1 [R1] 
    CMP R12 R1
    BGE dir_table_done

    ; Is this TAR entry a directory?
    LDW R1 [R11 + TAR_IDX_TYPE]     ;scan index to check if this tar entry is a directory
    CMP R1 53                       ; 35 hex = '5' = directory type in tar header
    BNE dir_table_next

    ; Add its pathname to tar_dir_table
    LDW R1 [R11 + TAR_IDX_NAME]     ; get pathname of this directory from tar_index

    LI R8 tar_dir_table
    SHL R9 R10 2
    ADD R8 R8 R9
    STW R1 [R8]                     ; put pathname in tar_dir_table[R10]

    ADD R10 R10 1

dir_table_next:
    ADD R11 R11 TAR_IDX_SIZEOF
    ADD R12 R12 1
    B dir_table_loop

dir_table_done:

    LI R8 tar_dir_count
    STW R10 [R8]                    ; finish storing total directory count in tar_dir_count

    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;tarfs_init0:
; ------------------------------------------------
; tar_scan_archive
;
; Builds:
;   tar_index[]
;   tar_count
;   tar_limit
;
; R1 = TAR start
; ------------------------------------------------
tar_scan_archive:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1                  ; current tar header
    LI R11 tar_limit
    ADD R2 R1 R2
    STW R2 [R11]               ; exclusive end of archive
    LI R9 tar_index            ; current index entry
    LI R10 0                   ; file count

tar_scan_loop:
    CMP R10 MAX_TAR_FILES
    BGE tar_done                ; check before writing the next index entry

    LI R11 tar_limit
    LDW R11 [R11]
    LI R12 TAR_HEADER_SIZE
    ADD R12 R8 R12
    CMP R12 R11
    BGTU tar_done               ; truncated/corrupt header

    ; ------------------------------------
    ; end of archive?
    ; ------------------------------------

    LDB R11 [R8 + TAR_NAME_OFF]
    CMP R11 0                   ; if name[0] == 0, this is the end of the archive 
                                ; (two consecutive zero 512-byte blocks)
    BEQ tar_done

    ; ------------------------------------
    ; name pointer
    ; ------------------------------------

    MOV R11 R8
    ADD R11 R11 TAR_NAME_OFF
    STW R11 [R9 + TAR_IDX_NAME]

    ; ------------------------------------
    ; size
    ; ------------------------------------

    MOV R1 R8
    ADD R1 R1 TAR_SIZE_OFF
    ;R1 = ptr to TAR size field
    BL tar_parse_octal         ; parse octal size from tar header field to binary integer
    MOV R12 R1                 ; save file resulted binary size
    STW R12 [R9 + TAR_IDX_SIZE]

    ; ------------------------------------
    ; data pointer
    ; ------------------------------------

    MOV R11 R8
    LI R2 TAR_HEADER_SIZE
    ADD R11 R11 R2
    STW R11 [R9 + TAR_IDX_DATA]

    ; ------------------------------------
    ; type - file or directory 0 for file, 5 for directory
    ; ------------------------------------

    LI R2 TAR_TYPE_OFF
    ADD R2 R8 R2
    LDB R11 [R2]
    STW R11 [R9 + TAR_IDX_TYPE]

    ; ------------------------------------
    ; next index entry
    ; ------------------------------------

    ADD R10 R10 1               ; othewise go to next file count
    ADD R9 R9 TAR_IDX_SIZEOF

    ; ------------------------------------
    ; advance to next tar header
    ; ------------------------------------
    MOV R11 R12
    ; round up to 512 boundary

    LI R2 511
    ADD R11 R11 R2
    SHR R11 R11 9
    SHL R11 R11 9           ; R11 = size rounded up to next 512 multiple

    LI R2 TAR_HEADER_SIZE
    ADD R8 R8 R2
    ADD R8 R8 R11           ; advance to next tar header
    LI R12 tar_limit
    LDW R12 [R12]
    CMP R8 R12
    BGTU tar_done            ; file data/padding extends beyond archive
    B tar_scan_loop

tar_done:

    LI R11 tar_count        ; store total file count for this tar archive in global variable
    STW R10 [R11]

    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR

    RET

; --------------------------------------------------
; tar_parse_octal - a history of bit of unix code now in our kenrel!
;
; R1 = ptr to TAR size field
;
; TAR stores size as ASCII octal:
;
;   "144" -> 100 decimal
;
; returns:
;   R1 = binary value (converted from octal string)
; --------------------------------------------------

tar_parse_octal:

    PUSH R2
    PUSH R3
    PUSH R4
    LI   R2 0                  ; result
octal_loop:
    LDB  R3 [R1]
    ; end of field?
    ;
    ; ASCII NUL = 0
    ; ASCII SPACE = 32
    CMP  R3 0
    BEQ  octal_done
    LI   R4 32                 ; ' '
    CMP  R3 R4
    BEQ  octal_done

    ; digit = ascii - '0'
    ;
    ; ASCII '0' = 48

    LI   R4 48
    SUB  R3 R3 R4

    ; result = result * 8 + digit

    SHL  R2 R2 3               ; multiply by 8
    ADD  R2 R2 R3              ; add digit
    ADD  R1 R1 1               ; advance to next octal character
    B    octal_loop
octal_done:
    MOV  R1 R2                 ; return binary result in R1

    POP  R4
    POP  R3
    POP  R2
    RET
    
; for kputs
newline:
    .ASCIIZ "\r\n"

tarfs_banner:
    .ASCIIZ "[TARFS]\r\n"

tarfs_dir_banner:
    .ASCIIZ "[TARFS_DIR]\r\n"

etc_path:
    .ASCIIZ "etc/"

bin_path:
    .ASCIIZ "bin/"

root_path:
    .ASCIIZ "/"

;=-------------------------------------------------------------=
;tar_find_dir_id - find the directory ID for a given pathname in the tar_dir_table
;IN:
;    R1 = directory pathname
;OUT:
;   R1 = DIR_ID or -1 if not found
;=-------------------------------------------------------------=
tar_find_dir_id:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10

    MOV R8 R1              ; directory pathname
    LI R9 0                ; index

tar_find_dir_loop:

    LI R10 tar_dir_count
    LDW R10 [R10]
    CMP R9 R10
    BGE tar_find_dir_not_found

    ; entry = tar_dir_table + i*sizeof(4)
    LI R1 tar_dir_table
    SHL R2 R9 2
    ADD R1 R1 R2

    LDW R2 [R1]            ; directory pathname from table
    MOV R1 R8              ; input pathname
    BL strcmp              ; compare pathnames
    CMP R1 1               ; strcmp returns 1 if match
    BEQ tar_find_dir_found

    ADD R9 R9 1
    B tar_find_dir_loop

tar_find_dir_found:
    MOV R1 R9              ; return DIR_ID
    B tar_find_dir_done

tar_find_dir_not_found:
    LI R1 -1               ; not found
tar_find_dir_done:
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;==============================================================
; tarfs_dump_index - a simple debug function to print the contents of the tar index
; for each file, it prints the filename and size. This can be called from a debug
; syscall or from the kernel initialization code after tarfs_init to verify the 
; index was populated correctly.
;==============================================================
tarfs_dump_index:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    LI R8 0
    LI R10 tar_count
    LDW R10 [R10]

    LI R1 tarfs_banner
    BL kputs
dump_loop:
    CMP R8 R10
    BGE dump_done
    ; entry = tar_index + i*sizeof(entry)
    LI R1 tar_index
    LI R2 TAR_IDX_SIZEOF
    MUL R3 R8 R2
    ADD R9 R1 R3
    ; filename
    LDW R2 [R9 + TAR_IDX_NAME]
    ; print string somehow
    MOV R1 R2
    BL kputs
    ; newline
    LI R1 newline
    BL kputs
    ADD R8 R8 1
    B dump_loop
dump_done:
    POP R10
    POP R9
    POP R8
    POP LR
    RET    

tarfs_dump_dir_index:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    LI R8 0
    LI R10 tar_count
    LDW R10 [R10]

    LI R1 tarfs_dir_banner
    BL kputs
dir_dump_loop:
    CMP R8 R10
    BGE dir_dump_done
    ; entry = tar_index + i*sizeof(entry)
    LI R1 tar_dir_index
    LI R2 DIR_IDX_SIZEOF
    MUL R3 R8 R2
    ADD R9 R1 R3
    ; filename
    LDW R2 [R9 + DIR_IDX_NAME]
    ; print string somehow
    MOV R1 R2
    BL kputs
    ; newline
    LI R1 newline
    BL kputs
    ADD R8 R8 1
    B dir_dump_loop
dir_dump_done:
    POP R10
    POP R9
    POP R8
    POP LR
    RET    


;==============================================================
; TARFS file operations
;==============================================================

;tarfs_ops:
;    .WORD tarfs_read
;    .WORD tarfs_write

;==============================================================
; TARFS tarfs_read:
; R1=file*, R2=user destination, R3=requested length
;==============================================================

tarfs_read:
    
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1
    MOV R9 R2
    MOV R10 R3

    CMP R10 0
    BEQ tarfs_read_eof

    PUSH R8
    PUSH R9
    MOV R1 R9
    MOV R2 R10
    LI R3 1                    ; destination must be user-writable
    BL user_buffer_valid_range
    POP R9
    POP R8
    CMP R1 1
    BNE tarfs_read_fault

    LDW R11 [R8 + FILE_INODE]
    LDW R5  [R11 + INODE_TYPE]
    LDW R11 [R11 + INODE_PRIVATE]
     ; ---- check if this is a directory ----
    LI  R2 INODE_DIR
    CMP R5 R2
    ; CMP R5 INODE_DIR - this will result inerror as command will be assembled in decimal number
    BEQ tarfs_read_dir

    LDW R12 [R8 + FILE_OFFSET]
    LDW R4  [R11 + TAR_IDX_SIZE]

    CMP R12 R4
    BGEU tarfs_read_eof

    SUB R4 R4 R12             ; bytes remaining
    CMP R10 R4
    BLEU tarfs_read_count_ready
    MOV R10 R4

tarfs_read_count_ready:
    LDW R4 [R11 + TAR_IDX_DATA]
    ADD R4 R4 R12             ; kernel source
    MOV R1 R9                 ; user destination
    MOV R2 R10
    BL copy_to_user

    ADD R12 R12 R1
    STW R12 [R8 + FILE_OFFSET]
    B tarfs_read_done

tarfs_read_dir:
    ; directory read – call our dir read function
    MOV R1 R8
    MOV R2 R9
    MOV R3 R10
    BL tarfs_readdir
    B tarfs_read_done   ; jump to the common return path

tarfs_read_fault:
    LI R1 ERR_FAULT
    B tarfs_read_done

tarfs_read_eof:
    LI R1 0

tarfs_read_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

tarfs_write:
    LI R1 ERR_ACCES
    RET

;=--------------------------------------------------------------=
; tarfs_readdir
;
; R1 = file*
; R2 = user buffer
; R3 = buffer length
;
; FILE_OFFSET = position in tar_dir_index
;
; inode->private = DIR_ID
;=--------------------------------------------------------------=

tarfs_readdir:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; ------------------------------------------------------------
    ; Validate user buffer
    ; ------------------------------------------------------------

    MOV R8 R2                  ; save user buffer
    PUSH R8

    MOV R9 R3                  ; save buffer length
    MOV R12 R1                 ; save file*

    CMP R9 DIRENT_SIZEOF
    BLT readdir_short

    MOV R1 R8
    LI  R2 DIRENT_SIZEOF
    LI  R3 1
    BL  user_buffer_valid_range

    CMP R1 1
    BNE readdir_fault

    ; ------------------------------------------------------------
    ; Get directory ID
    ; ------------------------------------------------------------

    LDW R4 [R12 + FILE_INODE]
    LDW R5 [R4 + INODE_PRIVATE]
    CMP R5 0
    BEQ readdir_eof

    LDW R10 [R5 + TAR_IDX_NAME] ; R10 = full path of directory (with trailing /)
    MOV R1 R10
    BL tar_find_dir_id
    LI  r2 -1
    cmp r1 r2
    beq readdir_fault
    mov r5 r1
    ; R5 = DIR_ID

    ; ------------------------------------------------------------
    ; Current position
    ;
    ; FILE_OFFSET is now an index into tar_dir_index[]
    ; ------------------------------------------------------------

    LDW R11 [R12 + FILE_OFFSET]             ;R11 index

    ; ================================================================
    ; Scan tar_dir_index
    ; ================================================================

readdir_tar_dir_index_scan:

    LI R1 tar_count
    LDW R1 [R1]
    MOV R6 R11 ; just for this test 
    ;we will use R6 to hold the current index in previos readdir(0)
    CMP R11 R1
    BGE readdir_nsfs_start

    ; ------------------------------------------------------------
    ; R7 = &tar_dir_index[R11]
    ; ------------------------------------------------------------

    LI R7 tar_dir_index
    LI R1 DIR_IDX_SIZEOF
    MUL R3 R11 R1
    ADD R7 R7 R3

    ; ------------------------------------------------------------
    ; Is this entry a child of our directory?
    ;
    ; tar_dir_index.parent == DIR_ID
    ; ------------------------------------------------------------

    LDW R1 [R7 + DIR_IDX_PARENT]
    CMP R1 R5
    BNE readdir_tar_skip

    ; ------------------------------------------------------------
    ; Found directory entry
    ;
    ; R7 = tar_dir_index entry
    ; ------------------------------------------------------------

    LDW R9 [R7 + DIR_IDX_NAME]     ; child name

    ; ------------------------------------------------------------
    ; Get TAR entry
    ;
    ; We still need size/type, so use TAR index number.
    ; ------------------------------------------------------------

    LDW R6 [R7 + DIR_IDX_TAR]

    LI R1 TAR_IDX_SIZEOF
    MUL R3 R6 R1
    LI R1 tar_index
    ADD R1 R1 R3
    ; R1 = &tar_index[tar_number]
    PUSH R1 ;save tar entry pointer
    ; ------------------------------------------------------------
    ; Build dirent in kernel buffer
    ; ------------------------------------------------------------

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R2, R5

    POP R1  ;restore tar entry pointer

    ; R2 = kernel write buffer
    ; ------------------------------------------------------------
    ; d_ino
    ;
    ; For now use TAR index + 1
    ; ------------------------------------------------------------

    ADD R3 R6 1
    STW R3 [R2 + DIRENT_INODE]

    ; ------------------------------------------------------------
    ; d_size
    ; ------------------------------------------------------------

    LDW R3 [R1 + TAR_IDX_SIZE]
    STW R3 [R2 + DIRENT_SIZE]

    ; ------------------------------------------------------------
    ; d_type
    ; ------------------------------------------------------------

    LDW R3 [R7 + DIR_IDX_TYPE]
    LI R1 INODE_DIR

    CMP R3 R1
    BEQ readdir_tar_type_dir

    LI R3 DT_REG
    B readdir_tar_type_done

readdir_tar_type_dir:

    LI R3 DT_DIR

readdir_tar_type_done:

    STW R3 [R2 + DIRENT_TYPE]

    ; ------------------------------------------------------------
    ; d_name
    ; ------------------------------------------------------------

    MOV R3 R2
    ADD R3 R3 DIRENT_NAME

    ; child name is R9

    LI R6 0

readdir_tar_copy_name:

    CMP R6 63
    BGE readdir_tar_copy_name_done

    LDB R10 [R9 + R6]

    CMP R10 0
    BEQ readdir_tar_copy_name_done
    LI R1 47
    CMP R10 R1
    BEQ readdir_tar_copy_name_done

    STB R10 [R3 + R6]

    ADD R6 R6 1
    B readdir_tar_copy_name

readdir_tar_copy_name_done:

    LI R10 0
    STB R10 [R3 + R6]

    ; ------------------------------------------------------------
    ; Advance FILE_OFFSET
    ;
    ; IMPORTANT:
    ; FILE_OFFSET is tar_dir_index position now.
    ; ------------------------------------------------------------

    ADD R11 R11 1
    STW R11 [R12 + FILE_OFFSET]
    ;special for this test R2 - kernel buffer pointer
    MOV R1 R2
    b readdir_ops_go_on

readdir_tar_skip:

    ADD R11 R11 1
    B readdir_tar_dir_index_scan

    ; ------------------------------------------------------------
    ; Copy dirent to user
    ; ------------------------------------------------------------

    LI R2 DIRENT_SIZEOF
    MOV R4 R1              ; <-- careful: R1 currently tar entry
    ; We need kernel buffer instead.

    ; We need to preserve the kernel buffer pointer here.

   
; --------------------------------------------------
; tarfs_readdir0 - read next directory entry into user buffer
;
; R1 = file* (opened directory)
; R2 = user buffer (struct dirent*)
; R3 = buffer length (should be >= DIRENT_SIZEOF)
;
; returns:
;   R1 = DIRENT_SIZEOF (74) on success, 0 on EOF, negative errno
; --------------------------------------------------

tarfs_readdir0:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    ; ---- validate user buffer ----
    MOV R8 R2                 ; save user buffer + to stack
    PUSH R8
    MOV R9 R3                 ; save length
    MOV R12 R1                ; save file ptr
    CMP R9 DIRENT_SIZEOF
    BLT readdir_short         ; not enough space for one entry

    ;PUSH R9
    MOV R1 R8
    LI  R2 DIRENT_SIZEOF
    LI  R3 1                  ; write access
    BL  user_buffer_valid_range
    ;POP R9
    CMP R1 1
    BNE readdir_fault

    ; ---- get inode and private data ----
    LDW R4 [R12 + FILE_INODE]    ; R4 = inode* r12 -file ptf
    LDW R5 [R4 + INODE_PRIVATE] ; R5 = tar index entry for the directory itself
    CMP R5 0
    BEQ readdir_eof

    ; get directory prefix from that tar entry (e.g., "etc/")
    LDW R10 [R5 + TAR_IDX_NAME] ; R10 = full path of directory (with trailing /)

    ; load current entry index from file offset
    LDW R11 [R12 + FILE_OFFSET] ; R11 = index (number of entries already returned)

    ; ---- scan tar index from this index ----
    ;LI R12 tar_count
    ;LDW R12 [R12]             ; total number of tar entries
    MOV R6 R11                ; current scan index

readdir_scan:
    LI  R1 tar_count          ;total number entryes in index count
    LDW R1 [R1]
    CMP R6 R1
    BGE readdir_nsfs_start    ; no more tar entries; append overlay entries

    ; entry = tar_index + R6 * TAR_IDX_SIZEOF
    LI R1 tar_index
    LI R2 TAR_IDX_SIZEOF
    MUL R3 R6 R2
    ADD R7 R1 R3              ; R7 = &tar_index[R6]

    ; check if this entry's name starts with the directory prefix
    LDW R1 [R7 + TAR_IDX_NAME]
    MOV R2 R10
    BL str_prefix            ; check if tar_index entry name ie etc/motd matches prefix etc/
    CMP R1 1
    BNE readdir_skip

    ; skip the directory entry itself (exact match)
    LDW R1 [R7 + TAR_IDX_NAME]
    MOV R2 R10
    BL strcmp                ; ie skip if we read 'etc/' == etc/
    CMP R1 1
    BEQ readdir_skip

    ; ---- found a matching file/directory ----
    ; skip the prefix to get the relative component
    LDW R1 [R7 + TAR_IDX_NAME]
    MOV R2 R10
    BL skip_prefix            ; R1 = pointer after prefix omit prefix - just filename 'etc/bin' -> bin
    MOV R9 R1                 ; R9 = component name (e.g., "motd" (file) or "network/ (subdir)")

    ; compute the component length up to next '/'
    MOV R1 R9
    BL path_component_len     ; R1 = component length (L)
    MOV R8 R1                 ; R8 = component name length

    ; clamp to DIRENT_NAME_LEN - 1 to avoid overflow
    LI R2 63
    CMP R8 R2
    BLE readdir_name_ok
    MOV R8 63
readdir_name_ok:
    ; save R6 cureent entry index
    MOV R11 R6
    ;get type 
    LDW R6  [R7 + TAR_IDX_TYPE]  ;R6  R11 = tar type (0=file, 5=dir)

    ; map tar type to DT_* constants
    LI  R1 INODE_DIR     ;adapted 35hex yess
    CMP R6 R1
    ;CMP R6 5            ;needs to be adapted 35hex
    BEQ readdir_type_dir
    LI R6 DT_REG               ; default type to regular r11 - file
    B readdir_type_done
readdir_type_dir:
    LI R6 DT_DIR               ; switch type R11 - dir
readdir_type_done:

    ; ---- build struct dirent in KBUF_WR ----
    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R1, R5


   ; GET_CURR_TASK_IDX R2
   ; GET_TASK_PTR R2, R2
   ; TASK_GET_KBUF_WR R5, R2    ; R5 = kernel write buffer

    ; d_ino = index + 1 (dummy); R1 = kernel write buffer - form dirent stuc with read dir-entry
    ADD R3 R11 1
    STW R3 [R1 + DIRENT_INODE]
    ; d_type = DT_REG or DT_DIR
    STW R6 [R1 + DIRENT_TYPE]

    ; get size from tar entry
    LDW R2  [R7 + TAR_IDX_SIZE]  ; R12 = file size
    ; d_size = file size
    STW R2  [R1 + DIRENT_SIZE]

    ; ---- update file offset to next entry ----
    ;ADD R6 R6 1
    STW R3 [R12 + FILE_OFFSET] ; store new index R11+1 for next read
    

    ; d_name = component name (copy up to 64 bytes)
    MOV R2 R9                  ; source name R9 = component name (e.g., "motd" (file) or "network/ (subdir)")
    ADD R3 R1 DIRENT_NAME      ; destination dirent struc in KBUF_WR
    LI  R6 0                   ; index

readdir_copy_name:
    CMP R6 R8                  ;R8 = component name length
    BGE readdir_copy_name_done
    LDB R10 [R2 + R6]
    LI R1 47
    CMP R10 R1
    BEQ readdir_copy_name_done
    STB R10 [R3 + R6]
    ADD R6 R6 1
    B readdir_copy_name

readdir_copy_name_done:
    ; NUL-terminate
    LI R10 0
    STB R10 [R3 + R6]

 ; new readdir func jumps here   
readdir_ops_go_on:
    ; ---- copy whole dirent (DIRENT_SIZEOF bytes) to user buffer ----
    
    LI  R2 DIRENT_SIZEOF      ; len dirent
    MOV R4 R1                 ; kernel source (KBUF_WR)
    POP R1                    ; user buffer (original)
    ;MOV R1 R8                 ; user buffer (original)
    BL copy_to_user
    CMP R1 DIRENT_SIZEOF
    BNE readdir_fault

    ; return number of bytes written (DIRENT_SIZEOF)
    MOV R1 DIRENT_SIZEOF
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

readdir_skip:
    ADD R6 R6 1
    B readdir_scan

readdir_nsfs_start:
    LI R1 tar_count
    LDW R1 [R1]
    SUB R6 R6 R1              ; convert merged offset to child-index position

    ; Resolve this directory in the default namespace. The child index stores
    ; parent IDs, so descendants cannot leak into an ancestor's listing.
    LI R1 NSFS_DEFAULT_NS
    MOV R2 R10
    BL nsfs_find_dir_id
    LI R2 -1
    CMP R1 R2
    BEQ readdir_eof
    MOV R5 R1                  ; NSFS parent directory ID

readdir_nsfs_scan:
    LI R1 nsfs_dir_index_count
    LDW R1 [R1]
    CMP R6 R1
    BGE readdir_eof

    ; R6 walks the derived child records, not all object paths.
    LI R1 NSFS_DIR_IDX_SIZEOF
    MUL R3 R6 R1
    LI R7 nsfs_dir_index
    ADD R7 R7 R3              ; R7 = &nsfs_dir_index[R6]

    LDW R1 [R7 + NSFS_DIR_IDX_NS]
    CMP R1 NSFS_DEFAULT_NS
    BNE readdir_nsfs_skip

    LDW R1 [R7 + NSFS_DIR_IDX_PARENT]
    CMP R1 R5
    BNE readdir_nsfs_skip

    ; The matched child record provides its basename and object-table index.
    LDW R8 [R7 + NSFS_DIR_IDX_INDEX]
    MOV R11 R6                 ; retain child-index cursor for FILE_OFFSET

    GET_CURR_TASK_IDX R4
    GET_TASK_PTR R5, R4
    TASK_GET_KBUF_WR R1, R5

    ; Resolve size from the source object; the child record supplies name/type.
    LI R2 NSFS_INDEX_ENTRY_SIZEOF
    MUL R2 R8 R2
    LI R4 nsfs_index_table
    ADD R4 R4 R2              ; R4 = matching NSFS object entry
    MOV R3 R8
    ADD R3 R3 1
    STW R3 [R1 + DIRENT_INODE]

    LDW R2 [R4 + NSFS_INDEX_SIZE]
    STW R2 [R1 + DIRENT_SIZE]
    LDW R2 [R7 + NSFS_DIR_IDX_TYPE]
    CMP R2 NSFS_TYPE_DIR
    BEQ readdir_nsfs_type_dir
    LI R2 DT_REG
    B readdir_nsfs_type_done
readdir_nsfs_type_dir:
    LI R2 DT_DIR
readdir_nsfs_type_done:
    STW R2 [R1 + DIRENT_TYPE]

    LDW R2 [R7 + NSFS_DIR_IDX_NAME]
    ADD R3 R1 DIRENT_NAME
    LI R6 0
readdir_nsfs_copy_name:
    CMP R6 63
    BGE readdir_nsfs_copy_done
    LDB R10 [R2 + R6]
    CMP R10 0
    BEQ readdir_nsfs_copy_done
    CMP R10 47
    BEQ readdir_nsfs_copy_done
    STB R10 [R3 + R6]
    ADD R6 R6 1
    B readdir_nsfs_copy_name
readdir_nsfs_copy_done:
    LI R10 0
    STB R10 [R3 + R6]

    ; Persist the next global merged position before copying the dirent out.
    LI R2 tar_count
    LDW R2 [R2]
    ADD R2 R2 R11
    ADD R2 R2 1
    STW R2 [R12 + FILE_OFFSET]

    B readdir_ops_go_on

readdir_nsfs_skip:
    ADD R6 R6 1
    LI R1 tar_count
    LDW R1 [R1]
    ADD R2 R1 R6
    STW R2 [R12 + FILE_OFFSET]
    B readdir_nsfs_scan

readdir_eof:
    Pop R1          ;bc we saved r8 inside loop
    LI R1 0
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

readdir_short:
    Pop R1 
    LI R1 ERR_FAULT
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

readdir_fault:
    Pop R1 
readdir_fault_after_user_pop:
    LI R1 ERR_FAULT
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET


;==========================================================================
;tarfs_readdir1 - scans tar index reads files in a dir and prints output
; --------------------------------------------------
; tarfs_readdir
;
; R1 = directory prefix
;
; example:
;   "etc/"
;   "bin/"
;
; prints matching entries
; --------------------------------------------------

tarfs_readdir1:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1              ; save directory path
    LI R9 0                ; index

    LI R10 tar_count
    LDW R10 [R10]
tr_loop:
    CMP R9 R10
    BGE tr_done                     ;if all tar index scanned

    ; entry = &tar_index[i]
    LI R1 tar_index
    LI R2 TAR_IDX_SIZEOF
    MUL R3 R9 R2
    ADD R11 R1 R3
    ; entry name
    LDW R1 [R11 + TAR_IDX_NAME]
    MOV R2 R8                       ; src dirname "etc/"
    BL str_prefix                   ; check if tar_index entry name ie etc/motd matches prefix etc/
    CMP R1 1
    BNE tr_next                     ;r1=0 no match

    ; print matching name
    LDW R1 [R11 + TAR_IDX_NAME]
    MOV R2 R8                       ; prefix
    BL skip_prefix                  ; omit prefix nd print just filename

    MOV R12 R1         ; save component ptr
    BL path_component_len ; out R1-length
    MOV R2 R1
    MOV R1 R12
    BL kputsn   ; r1-ptr r2-len of string

    LI R1 newline
    BL kputs

tr_next:
    ADD R9 R9 1                     ;to next entry for check
    B tr_loop
tr_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;==============================================================
; kputs - Simple kernel printf for debugging - prints a zero-terminated string 
; to the console using uart_put
; R1 = zero terminated string
;==============================================================

kputs:
    PUSH LR
    PUSH R8
    MOV R8 R1

kputs_loop:
    LDB R1 [R8]

    CMP R1 0
    BEQ kputs_done

    BL uart_putc

    ADD R8 R8 1

    B kputs_loop

kputs_done:
    POP R8
    POP LR
    RET

;==============================================================
; kputsn - Simple kernel printf for debugging - prints n chars of string 
; to the console using uart_put
; R1 = string
; R2 = length
;==============================================================

kputsn:
    PUSH LR
    PUSH R8
    PUSH R9
    MOV R8 R1
    MOV R9 R2
kputsn_loop:
    CMP R9 0
    BEQ kputsn_done
    LDB R1 [R8]
   ; CMP R1 0
   ; BEQ kputs_done
    BL uart_putc
    ADD R8 R8 1
    SUB R9 R9 1
    B kputsn_loop
kputsn_done:
    POP R9
    POP R8
    POP LR
    RET

;=====================================    
; debug put char to uart from kernel
;=====================================
uart_putc:

    LI R3 0x00100000  ; UART MMIO Base Address
poll:
    LDW R2 [R3 + 4]   ; read UART status register
    AND R2 R2 2       ; check if TX ready (bit 1)
    CMP R2 0
    BEQ poll

    STW R1 [R3 + 0]   ; R1 is the character value
    RET



;==============================================================
; Wait queue helpers
;==============================================================

waitq_prepare_sleep:
    ;================================================================
    ; R1 = wait queue pointer
    ; R2 = WAIT_* reason for debug/task dumps
    ; R3 = optional for sleep TASK_* state to set for this task (usually TASK_BLOCKED_IO)
    ;
    ; Adds the current task to the queue bitmask and marks it blocked.
    ; Device code must re-check hardware readiness after this call. If
    ; the condition is already true, call waitq_cancel_sleep_current.
    ;================================================================
    PUSH R8
    PUSH R9
    PUSH R10
    
    MOV R9 R1                  ; preserve wait queue pointer
    MOV R10 R2                 ; preserve debug wait reason
    MOV R8 R3                  ; preserve task state to set

    GET_CURR_TASK_IDX R2       ; R2 = current task index

    LI R4 1
    SHL R4 R4 R2               ; R4 = bit for current task
    LDW R5 [R9 + WQ_MASK]
    OR R5 R5 R4
    STW R5 [R9 + WQ_MASK]

    GET_TASK_PTR R5, R2
    STW R9 [R5 + TASK_WAITQ_PTR]
    TASK_SET_STATE R5, TASK_BLOCKED_IO
    TASK_SET_WAIT R5, R10

; addition trick if R3 is set as TASK_SLEEPING then we also set the state to TASK_SLEEPING for syscall sleep/waitpid
    CMP R8 TASK_SLEEPING
    BNE waitq_prepare_done
    TASK_SET_STATE R5, TASK_SLEEPING

waitq_prepare_done:
    POP R10
    POP R9
    POP R8
    RET

waitq_cancel_sleep_current:
    ;================================================================
    ; R1 = wait queue pointer
    ;
    ; Removes the current task from the queue and marks it ready again.
    ; This is used by the device re-check path when the resource became
    ; ready before the task actually entered schedule_call.
    ;================================================================

    PUSH R9

    MOV R9 R1

    GET_CURR_TASK_IDX R2

    LDW R4 [R9 + WQ_MASK]

    LI  R5 1
    SHL R5 R5 R2        ;shift to position of current task bit

    NOT R5 R5           ; invert to get mask for clearing this bit

    AND R4 R4 R5        ; clear current task bit

    STW R4 [R9 + WQ_MASK]   ; store back updated bitmask

    GET_TASK_PTR R5, R2

    TASK_SET_STATE R5, TASK_READY   ;update task state to ready
    TASK_SET_WAIT  R5, WAIT_NONE    ;clear wait reason
    LI R4 0
    STW R4 [R5 + TASK_WAITQ_PTR]

    POP R9
    RET

; Remove a task from the wait queue it is blocked on.
; R1 = task pointer
waitq_remove_task:
    PUSH R5
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9

    MOV R8 R1
    LDW R9 [R8 + TASK_WAITQ_PTR]
    CMP R9 0
    BEQ waitq_remove_task_done

    LI R5 tasks
    MOV R6 R8
    SUB R6 R6 R5
    LI R5 TASK_SIZE
    DIV R6 R6 R5
    LI R7 1
    SHL R7 R7 R6
    NOT R7 R7
    LDW R6 [R9 + WQ_MASK]
    AND R6 R6 R7
    STW R6 [R9 + WQ_MASK]

    LI R6 0
    STW R6 [R8 + TASK_WAITQ_PTR]

waitq_remove_task_done:
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    RET

waitq_sleep_current:
    ;================================================================
    ; Schedules away after waitq_prepare_sleep has marked this task
    ; blocked. The task resumes here when an IRQ/device wake marks it
    ; runnable and the scheduler switches back to it.
    ;================================================================

    PUSH LR
    BL schedule_call
    POP LR
    RET

waitq_wake_all:
    ;================================================================
    ; R1 = wait queue pointer
    ;
    ; Wakes every task currently recorded in the queue bitmask. The
    ; queue is cleared before tasks are marked ready so repeated IRQs do
    ; not keep waking stale entries.
    ;================================================================

    PUSH LR

    MOV R9 R1
    LDW R8 [R9 + WQ_MASK]      ; snapshot queued tasks
    LI R10 0
    STW R10 [R9 + WQ_MASK]     ; consume all queue entries

    LI R2 0                    ; task index

wq_wake_loop:
    CMP R2 MAX_TASKS           ;check if we processed all tasks in bitmask
    BGE wq_wake_done

    LI R3 1 
    SHL R3 R3 R2               ; R3 = bit for task R2
    AND R4 R8 R3
    CMP R4 0
    BEQ wq_wake_next

    GET_TASK_PTR R5, R2
    TASK_SET_STATE R5, TASK_READY
    TASK_SET_WAIT R5, WAIT_NONE
    LI R3 0
    STW R3 [R5 + TASK_WAITQ_PTR]

wq_wake_next:
    ADD R2 R2 1
    B wq_wake_loop

wq_wake_done:
    POP LR
    RET

waitq_wake_bitmask:
    ;================================================================
    ; R1 = wait queue pointer
    ; R2 = bitmask of tasks to wake (1 = wake, 0 = ignore)
    ; Wakes every task currently recorded in the R2 bitmask. 
    ;================================================================

    PUSH LR

    MOV R9 R1
    LDW R8 [R9 + WQ_MASK]      ; snapshot queued tasks
    MOV R10 R2                 ;
    NOT R10 R10                ; invert bitmask to clear only specified tasks
    AND R10 R8 R10             ; clear only specified tasks
    STW R10 [R9 + WQ_MASK]     ; update queue entries to remove (tobe) woken  tasks

    MOV R8 R2                  ; R8 = bitmask of tasks to wake
    LI R2 0                    ; task index

wq_wake_b_loop:
    CMP R2 MAX_TASKS           ; check if we processed all tasks in bitmask
    BGE wq_wake_b_done

    LI R3 1 
    SHL R3 R3 R2               ; R3 = bit for task R2
    AND R4 R8 R3               ; check if this task is in the wake bitmask
    CMP R4 0
    BEQ wq_wake_b_next

    GET_TASK_PTR R5, R2        ; wake task R2 if its in the bitmask
    TASK_SET_STATE R5, TASK_READY
    TASK_SET_WAIT R5, WAIT_NONE
    LI R3 0
    STW R3 [R5 + TASK_WAITQ_PTR]

wq_wake_b_next:
    ADD R2 R2 1
    B wq_wake_b_loop

wq_wake_b_done:
    POP LR
    RET

;==============================================================
; Stack tops
; each task has 2 SP:K-when it runs in kernel space U-when in user space
;==============================================================

.EQU TASK0_KSTACK_TOP, 0x4000
.EQU TASK1_KSTACK_TOP, 0x4200
.EQU TASK2_KSTACK_TOP, 0x4400

.EQU TASK0_USTACK_TOP, 0x6000
.EQU TASK1_USTACK_TOP, 0x6000
.EQU TASK2_USTACK_TOP, 0x6000

; INODE_TYPE
.EQU INODE_REG,   1
.EQU INODE_DIR,   53   ;'5' -taken from tarfs needs to be fixed!
.EQU INODE_CHAR,  3
.EQU INODE_PIPE,  4

;eg:
;/etc/motd       REG
;/etc            DIR
;/dev/console    CHAR
;pipe            PIPE

;=================================================================
;INODE POOL
;=================================================================

.EQU MAX_INODES, 64

inode_pool:

    .SPACE INODE_SIZEOF * MAX_INODES

inode_used:

    .SPACE MAX_INODES * 4

;=================================================================
;INODE HELPERS
;=================================================================

;=================================================================
; inode_alloc
; Exactly same pattern as file_alloc:
;
; scan inode_used[]
; find free slot
; mark used
; return &inode_pool[i]
;
; out: R1 = inode ptr
;      R1 = 0 if none
;=================================================================
inode_alloc:
    LI R2 0                      ; index

ia_loop:
    CMP R2 MAX_INODES
    BGE ia_fail

    SHL R3 R2 2                   ; index * 4 (inode_used is u32 array)
    LI R4 inode_used
    ADD R4 R4 R3                  ; &inode_used[index]

    LDW R5 [R4]                   ; load used marker
    CMP R5 0
    BEQ ia_found

    ADD R2 R2 1
    B ia_loop

ia_found:
    LI R5 1
    STW R5 [R4]                  ; mark used

    LI R3 INODE_SIZEOF
    MUL R6 R2 R3                 ; offset bytes into inode_pool

    LI R1 inode_pool
    ADD R1 R1 R6                 ; return inode ptr
    RET

ia_fail:
    LI R1 0
    RET

;=================================================================
;
; inode_free
; Exactly like:
; file_free
; 
; Determine slot number from pointer.
; 
;inode ptr
;  ↓
;offset from inode_pool
;  ↓
;index
;  ↓
; inode_used[index]=0
; in: R1-inode ptr
;
;=================================================================
inode_free:
    ; in R1 = inode ptr

    LI R2 inode_pool
    SUB R3 R1 R2                  ; offset from pool base

    LI R4 INODE_SIZEOF
    DIV R5 R3 R4                 ; index

    SHL R5 R5 2                  ; index * 4 (u32 array)
    LI R6 inode_used
    ADD R6 R6 R5                 ; &inode_used[index]

    LI R7 0
    STW R7 [R6]                  ; mark free

    RET

;=================================================================
; inode_init
; 
; Prototype:
;
;  R1 = inode ptr
;  R2 = fs ops ptr
;  R3 = private ptr
;  R4 = inode type
;  R5 = size
;
;=================================================================
inode_init:

    STW R2 [R1 + INODE_OPS]
    STW R3 [R1 + INODE_PRIVATE]
    STW R4 [R1 + INODE_TYPE]
    STW R5 [R1 + INODE_SIZE]
    LI R2 1
    STW R2 [R1 + INODE_REFCNT]
    RET

;=================================================================
; inode_get
;
; Open file:
;
; open("/etc/motd")
;
; another fd references same inode.
; 
; Increment refcount: in R1 - inode ptr
;=================================================================

inode_get:
    LDW R2 [R1 + INODE_REFCNT]
    ADD R2 R2 1
    STW R2 [R1 + INODE_REFCNT]
    RET

;=================================================================
; inode_put
;
; Close file:
; close(fd)
;
; decrement refcount. in R1 - inode ptr
; free inode if no ref
;=================================================================

inode_put:
    PUSH LR
    LDW R2 [R1 + INODE_REFCNT]
    SUB R2 R2 1
    STW R2 [R1 + INODE_REFCNT]
    CMP R2 0
    BNE inode_put_done
    ; destroy inode
    BL inode_free
    
inode_put_done:
    POP LR
    RET

; ----------------------------------
; file_get - increase file refcnt++
; in R1-file*
; ----------------------------------
file_get:
    LI R2 file_stdin
    CMP R1 R2
    BEQ file_get_static
    LI R2 file_stdout
    CMP R1 R2
    BEQ file_get_static
    LI R2 file_stderr
    CMP R1 R2
    BEQ file_get_static
    LDW R2 [R1 + FILE_REFCNT]
    ADD R2 R2 1
    STW R2 [R1 + FILE_REFCNT]
    RET
file_get_static:
    RET
; ----------------------------------
; file_put - decrease file refcnt--
; in R1-file*. (if file.refcnt=0 - free_file and its inode (if inode.refcnt also =0))
; ----------------------------------
file_put:
    LI R2 file_stdin
    CMP R1 R2
    BEQ file_put_static
    LI R2 file_stdout
    CMP R1 R2
    BEQ file_put_static
    LI R2 file_stderr
    CMP R1 R2
    BEQ file_put_static
    PUSH LR
    LDW R2 [R1 + FILE_REFCNT]
    SUB R2 R2 1
    STW R2 [R1 + FILE_REFCNT]
    CMP R2 0
    BNE file_put_done
    ; file refcnt=0 - destroy file
    ; R1-file*
    BL file_free
    
file_put_done:
    POP LR
    RET
file_put_static:
    RET


; ----------------------------------
; vfs_lookup  - "wrapper fs selector"
;
; R1 = pathname
; R2 = flags O_CREATE | O_EXCL | O_TRUNC | O_APPEND
;
; returns:
;   R1 = inode
;   R1 = 0 not found
; ----------------------------------

vfs_lookup:
    PUSH LR
    PUSH R8
    PUSH R9

    MOV R8 R1          ; pathname
    MOV R9 R2          ; flags

    MOV R3 R2         ; get flags copy

    ;-------------------------------------------------------------
    ; Validate access mode
    ;-------------------------------------------------------------
    AND R3 R3 O_ACCMODE

    CMP R3 O_RDONLY
    BEQ vfs_access_ok

    CMP R3 O_WRONLY
    BEQ vfs_access_ok

    CMP R3 O_RDWR
    BEQ vfs_access_ok
    B vfs_fail_access

vfs_access_ok:

    MOV R1 R8           ;check pathname is ok /path/name
    BL validate_pathname
    CMP R1 0
    BNE vfs_bad_pathname

    MOV R1 R8  
    BL devfs_lookup    ; 1 check among /dev/.. "files"
    CMP R1 0
    BNE vfs_done       ;if exists  dev inode ok
    ; check nsfs
    MOV R1 R8 
    MOV R2 R9
    BL nsfs_lookup     ; 2 writable overlay above tarfs
    CMP R1 0
    BNE vfs_done       ; if exists nsfs inode done 
    ; check flags bf tarfs
    ; needs dbl check for rdonly mode here (to do)
    MOV R1 R8 
    MOV R2 R9
    AND R3 R2 O_ACCMODE
    cmp R3 O_RDONLY
    BNE vfs_nsfs_create_file
    BL tarfs_lookup     ; 3 check in rootfs-tarfs /... (both funcs in R1-pathname)
    CMP R1 0
    BNE vfs_done       ; if exists tarfs inode done
vfs_nsfs_create_file:   
    ; so path name valid, and not found in dev nsfs tarfs
    ; so its brand new
    ; try to create file in nsfs
    ; A terminal slash requires an existing directory; do not create a file.
    MOV R1 R8
    MOV R2 R8
    BL path_match
    CMP R2 0
    BNE vfs_fail_access
    MOV R1 R8 
    MOV R2 R9 
    ; this is a valid pathname, check flags if need to create file or not
    ;check if no RO mode is set
    AND R3 R2 1         ;check CREATE BIT 1
    cmp R3 O_CREATE
    BNE vfs_fail_access
    ; create file  if flag is set
    BL nsfs_create     ; 2 writable overlay above tarfs it should create inode for the file and return result in R1 
    CMP R1 0
    BNE vfs_done     ; if file created inode created - ok
    ;error creating file, return 0
    B vfs_err_create

vfs_done:
    POP R8
    POP R9
    POP LR          ;3 R1 - return inode
    RET

; probably need specify reason not just R1=0 (to do)
vfs_err_create:
vfs_bad_pathname:
   ; MOV R2 R1        ;err code in R2
vfs_fail_access:
vfs_not_found:
    POP R8
    POP R9
    LI R1 0         ;it can be just ret but i added it for result clarity
    POP LR          ;or R1 - Nul
    RET

;=================================================================
; validate_pathname
;
; Validate an absolute KR32 pathname.
;
; IN:
;   R1 = pathname pointer
;
; OUT:
;   R1 = 0            valid
;   R1 = ERR_INVAL    invalid pathname
;   R1 = ERR_NAMETOOLONG
;
; Rules:
;   - must not be empty
;   - must start with '/'
;   - no '//'
;   - no '/./'
;   - no '/../'
;   - no trailing '/.' or '/..'
;   - no control characters
;   - maximum length EXEC_MAX_PATH-1
;
;=================================================================

validate_pathname:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1              ; R8 = pathname
    LI  R9 0               ; R9 = index
    LI  R10 EXEC_MAX_PATH  ; maximum including NUL

    ;-------------------------------------------------------------
    ; pathname[0] must exist
    ;-------------------------------------------------------------

    LDB R11 [R8]
    CMP R11 0
    BEQ validate_invalid

    ;-------------------------------------------------------------
    ; pathname must start with '/'
    ;-------------------------------------------------------------

    LI R11 47              ; '/'
    LDB R1 [R8]
    CMP R1 R11              
    BNE validate_invalid

    ADD R9 R9 1

validate_loop:

    ;-------------------------------------------------------------
    ; length check
    ;-------------------------------------------------------------

    CMP R9 R10
    BGE validate_toolong

    LDB R11 [R8 + R9]

    ; end of string
    CMP R11 0
    BEQ validate_success
    ;-------------------------------------------------------------
    ; reject control characters
    ;
    ; ASCII < 0x20
    ;-------------------------------------------------------------
    LI R1 0x20
    CMP R11 R1
    BLT validate_invalid
    ;-------------------------------------------------------------
    ; reject "//"
    ;-------------------------------------------------------------
    LI R1 47
    CMP R11 R1
    BNE validate_next

    ; current char is '/'
    ; check previous char

    LI R1 1
    CMP R9 R1
    BEQ validate_next       ; first '/' is allowed

    SUB R1 R9 1
    LDB R1 [R8 + R1]

    LI R2 47
    CMP R1 R2
    BEQ validate_invalid
validate_next:
    ADD R9 R9 1
    B validate_loop

validate_success:
    LI R1 0
    B validate_done
validate_invalid:
    LI R1 ERR_INVAL
    B validate_done
validate_toolong:
    LI R1 ERR_NAMETOOLONG
validate_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;=================================================================
; vfs_open - open pathname file 
;
; in R1 - pathname ptr R2 - flags
; or R1 - fd of the file
;=================================================================

vfs_open:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    MOV R10 R2      ; flags

    ;check file R1=pathname ptr in kernel space
    BL vfs_lookup        ; vfs lookup (selects fs finds file/device and creates inited inode to put in file object)
    CMP R1 0
    BEQ fail_noent
    ;out: R1 new inited inode ptr
    MOV R8 R1            ; save inode ptr

    ; O_DIRECTORY is an opt-in type check used by utilities such as cat.
    LI R2 O_DIRECTORY
    AND R2 R10 R2
    CMP R2 0
    BEQ vfs_open_type_checked
    LDW R2 [R8 + INODE_TYPE]
    LI R3 INODE_DIR
    CMP R2 R3
    BNE fail_notdir

vfs_open_type_checked:

    BL file_alloc        ; out: R1 = pointer to new FILE object in file_pool
    CMP R1 0
    BEQ fail_nfile

    MOV R9 R1                ; save file*

    ; initialize file object ; 
    MOV R1 R9                ; R1 file*
    MOV R2 R8                ; inode*
    MOV R3 R10               ; flags
    BL file_init

    LDW R1 [R8 + INODE_OPS]
    LI R2 nsfs_ops
    CMP R1 R2
    BNE vfs_open_skip_fs_open
    MOV R1 R9
    BL nsfs_open
    CMP R1 0
    BNE fail_open_callback

vfs_open_skip_fs_open:
    
    MOV R1 R9
    BL fd_alloc             ; R1 inited file ptr 
    LI R2 ERR_MFILE
    CMP R1 R2
    BEQ fail_fd
                            ; R1 - holds fd
    POP R10
    POP R9
    POP R8
    POP LR
    RET

fail_fd:
    MOV R1 R9
    ; FILE_GET_INODE R2, R1    ; 
    ; R2 = [R1 file->inode] = inode
    LDW R2 [R1 + FILE_INODE]

    MOV R1 R2
    BL inode_put             ; close inode refcnt--

    MOV R1 R9
    BL file_free
    LI R1 ERR_MFILE
    B  vfs_exit

fail_open_callback:
    MOV R1 R8
    BL inode_put
    MOV R1 R9
    BL file_free
    B vfs_exit

fail_noent:
    LI R1 ERR_NOENT
    B  vfs_exit
fail_nfile:
    LI R1 ERR_NFILE
    B  vfs_exit
fail_isdir:
    LI R1 ERR_ISDIR
    B  vfs_exit
fail_notdir:
    LI R1 ERR_INVAL
    B  vfs_exit
fail_acces:
    LI R1 ERR_ACCES
vfs_exit:
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;================================================================
; vfs_close - close opened file
;
; in R1 = fd
; out R1 = 0 / ERR_BADF
;
; for documentation:
;fd_remove() — removes one file descriptor.
;file_put() — removes one FILE reference.
;file_free() — destroys the FILE and releases its inode.
;inode_put() — destroys the inode when the last FILE releases it.
;================================================================
vfs_close:
    PUSH LR   
    BL fd_remove    ;in: R1-fd out: R1-file ptr for this fd

    CMP R1 0
    BEQ badf_fail

    MOV R8 R1          ; save file*

    MOV R1 R8
    BL  file_put    ;in R1 file_ptr in file_pool it 
                    ;marks it as free (NULL) if file.refcnt==0 see doc
    LI  R1 0        ; success
    POP LR
    RET

badf_fail:
    LI R1 ERR_BADF
    POP LR
    RET


;=================================================================
;FILE HELPERS
;=================================================================

;=================================================================
; file_alloc:
; input none
; output:
; R1 = pointer to FILE object in file_pool
; R1 = 0 if no free slots
;=================================================================

file_alloc:

    LI R2 0                      ; index

fa_loop:
    CMP R2 MAX_FILES
    BGE fa_fail

    SHL R3 R2 2                  ; index * 4
    LI R4 file_used              ; look in file_used list 0 free 1 used
    ADD R4 R4 R3

    LDW R5 [R4]
    CMP R5 0
    BEQ fa_found

    ADD R2 R2 1
    B fa_loop

fa_found:
    LI R5 1
    STW R5 [R4]                  ; mark slot used

    LI R4 FILE_SIZE
    MUL R6 R2 R4

    LI R1 file_pool
    ADD R1 R1 R6                 ; R1 = file object pointer

    ;clean this slot
    LI R7 0

    STW R7 [R1 + FILE_INODE]
    STW R7 [R1 + FILE_OFFSET]
    STW R7 [R1 + FILE_FLAGS]

    RET

fa_fail:
    LI R1 0
    RET

;=================================================================
; file_free: - destroy file object
; input:
; R1 = pointer to FILE object
; none output
; note it also updates inode if it exists and destroys 
; inode if inode.refcnt=0
;=================================================================

file_free:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    MOV  R10 R1
    LDW  R2 [R1 + FILE_INODE]

    CMP R2 0
    BEQ file_free_release       ; if no inode, just release file object

    LDW R3 [R2 + INODE_TYPE]
    LI R4 INODE_PIPE
    CMP R3 R4
    BNE file_free_release_inode ; if not pipe, just release inode and file object
    ; in case of pipe, we need to wake up any readers/writers waiting 
    ; because the pipe is being closed and leaving them may cause a deadlock
    ; on the pipe before releasing the inode and file object
    LDW R9 [R2 + INODE_PRIVATE]  ; R9 = pipe inode private data - pipe object struct
    LDW R3 [R10 + FILE_FLAGS]
    AND R3 R3 O_ACCMODE
    CMP R3 O_RDONLY
    BEQ file_free_pipe_reader   ; if file is read-only, wake up writers
    ; if file is write-only, wake up readers
    LDW R4 [R9 + PIPE_WRITERS]
    CMP R4 0                    
    BEQ file_free_wake_readers  ; if no writers, wake up readers
    SUB R4 R4 1
    STW R4 [R9 + PIPE_WRITERS]  ; decrement writer count

file_free_wake_readers:
    PUSH R9
    PUSH R10
    MOV R1 R9               ; (R9) = pipe inode private data
    ADD R1 R1 PIPE_RWAIT    ; R1 = &pipe->read_wait
    BL waitq_wake_all       ; wake all readers waiting on the pipe
    POP R10
    POP R9
    B file_free_release_pipe_inode

file_free_pipe_reader:
    LDW R4 [R9 + PIPE_READERS]
    CMP R4 0
    BEQ file_free_wake_writers
    SUB R4 R4 1
    STW R4 [R9 + PIPE_READERS]  ; decrement reader count

file_free_wake_writers:
    PUSH R9
    PUSH R10
    MOV R1 R9
    ADD R1 R1 PIPE_WWAIT        ; R1 = &pipe->write_wait
    BL waitq_wake_all           ; wake all writers waiting on the pipe
    POP R10
    POP R9

file_free_release_pipe_inode:
    MOV R1 R10                  ; R10 = file ptr and its pipe (it has 2 file objects)
    LDW R1 [R1 + FILE_INODE]    ; get inode ptr from file ptr
    BL inode_put                ; decrement inode refcnt and free it if 0

    LDW R2 [R9 + PIPE_READERS]
    CMP R2 0
    BNE file_free_release       ; if there are still readers, don't free the pipe yet

    LDW R2 [R9 + PIPE_WRITERS]
    CMP R2 0
    BNE file_free_release       ; if there are still writers, don't free the pipe yet
    MOV R1 R9
    BL pipe_free                ; free the pipe object if no readers or writers remain
    B file_free_release

file_free_release_inode:        ; in case of just a file, just release the inode and file object
    MOV R1 R2                   ; R2 = inode ptr
    BL inode_put                ; decrement inode refcnt and free it if 0

file_free_release:
    MOV R1 R10                   ; R10 = file ptr    
    LI  R2 file_pool
    SUB R3 R1 R2                 ; offset from file_pool base

    LI  R4 FILE_SIZE             ; file object size
    DIV R5 R3 R4                 ; slot number = offset / FILE_SIZE 
    SHL R5 R5 2                  ; slot * 4
    LI  R6 file_used
    ADD R6 R6 R5                 ; R6 = &file_used[slot]
    LI R7 0
    STW R7 [R6]                  ; mark file_pool slot free by clearing file_used[slot]
    POP R10 
    POP R9
    POP R8
    POP LR
    RET


; ================================================================
; INIT SCHEDULER
; ================================================================

; --------------------------------------------------
; init_scheduler
; cleans task table,
; Creates:
;   PID 0 = idle
;   PID 1 = task A
;   PID 2 = task B
; Sets CURRENT_TASK=0 to start with the idle task.
; --------------------------------------------------

init_scheduler:

    ;MOV R12 SP ;important we save kernel sp becuse we form stack frame at tasks SPs

    PUSH LR

    ;---------------------------------
    ;init task table - we can do it with mem_zero since it's all zeros and we want it clean slate
    ;---------------------------------
    
    LI  R1 tasks
    LI  R2 TASK_SIZE
    LI  R3 MAX_TASKS
    MUL R3 R2 R3
    BL  mem_zero          ;zero (bytes) the whole task table for clean slate

    ; ----------------------------------
    ; idle task
    ; ----------------------------------

    LI R1 idle_task
    LI R2 0
    LI R3 0
    BL task_create

    CMP R1 0
    BEQ init_scheduler_fail

    ; ----------------------------------
    ; task_init
    ; ----------------------------------

    LI R1 TASK_INIT_START
    LI R2 1
    LI R3 0
    BL task_create

    CMP R1 0
    BEQ init_scheduler_fail

    ; ----------------------------------
    ; task A
    ; ----------------------------------

   ;  LI R1 TASK_A_START
   ;  LI R2 1
   ;  LI R3 0
   ;  BL task_create

   ;  CMP R1 0
   ;  BEQ init_scheduler_fail

    ; ----------------------------------
    ; task B
    ; ----------------------------------

    ;LI R1 TASK_B_START
    ;LI R2 2
    ;LI R3 0
    ;BL task_create

    ;CMP R1 0
    ;BEQ init_scheduler_fail

    ; ----------------------------------
    ; task C -check gettime brk,sbrk syscalls
    ; ----------------------------------

  ;  LI R1 TASK_C_START
   ; LI R2 2
    ;LI R3 0
    ;BL task_create

    ;CMP R1 0
    ;BEQ init_scheduler_fail

    ; Initialize the dynamic fork PID allocator after bootstrap tasks.
    LI R1 task_count
    LI R2 2                     ; last task_pid+1 for now (task 0 and task 1) next id is 2
    STW R2 [R1]

    ; ------------------------------------------------
    ; CURRENT_TASK = 0 - init 0 task idx to scheduler first
    ; ------------------------------------------------

    LI R2 0
    SET_CURR_TASK_IDX R2

    POP LR

    ;MOV SP R12 ;restore kernel SP after finsh dealing with tasks SPs
    RET


init_scheduler_fail:
    DEBUG 99
halt:
    B halt

; ================================================================
; SCHEDULE + SWITCH
; ================================================================

schedule_and_switch:

    ; ------------------------------------------------
    ; Load current task index
    ; ------------------------------------------------

    GET_CURR_TASK_IDX R2       ; R2 = old task index

    ; ------------------------------------------------
    ; Find next task
    ; ------------------------------------------------

    ADD R3 R2 1

wrap_check:

    CMP R3 MAX_TASKS     ;check if we processed all tasks in list - i
    BLT check_task
    LI R3 0              ;R3 next task (1) ;R2 current task (0) for eg
check_task:
    ; ------------------------------------------------
    ; Compute address of tasks[R3]
    ; ------------------------------------------------
    LI R4 TASK_SIZE
    MUL R5 R3 R4
    LI R6 tasks
    ADD R5 R5 R6               ; R5 = &tasks[R3]

    ; ------------------------------------------------
    ; Check READY state of this task
    ; ------------------------------------------------

    LDW R7 [R5 + TASK_STATE]

    CMP R7 1
    BEQ do_switch
    ; if not ready go to next task in list
    ADD R3 R3 1
    B wrap_check

; R3 next task is ready - switch to it
; R2 current task
; R3 next (+1) typically

; ================================================================
; CONTEXT SWITCH
; ================================================================

do_switch:

    ; ------------------------------------------------
    ; Save new current task index
    ; ------------------------------------------------
    ; update current task now is next one (+1)
    ; this is used for debugging and also by user_buffer_valid_range 
    ; to find the current page table base for validation of user pointers
    ;      
    SET_CURR_TASK_IDX R3
    MOV R8 R3

    ; ------------------------------------------------
    ; Compute old task address
    ; ------------------------------------------------
    ; R2 - index of old/current task - get to its structure in mem
    GET_TASK_PTR R5, R2        ; R5 = &tasks[old], clobbers R3
    MOV R3 R8
    MOV R9 R5                  ; preserve old task pointer for deferred reap

    ; ------------------------------------------------
    ; Save old task context pointers
    ; ------------------------------------------------
    ; SP points to the old task's kernel trapframe. The original
    ; interrupted task SP is an explicit trapframe slot, so keep a copy
    ; in the task table for debugging and future user/kernel separation.

    LDW R7 [SP + TF_USP]
    TASK_SET_USP R5, R7

    MOV R7 SP
    TASK_SET_KSP R5, R7

    TASK_SET_RESUME R5, RESUME_TRAP ;save it as it was stopped by usual trap/irq not in kernel's syscall

    ; ------------------------------------------------
    ; Compute new task address
    ; ------------------------------------------------
    ; now work with next task R3 - its index (+1) typic

    GET_TASK_PTR R5, R8        ; R5 = &tasks[new]
    MOV R3 R8

    ; ------------------------------------------------
    ; Restore new task trap frame SP
    ; ------------------------------------------------

    TASK_GET_PTBR R7, R5
    SETPTBR R7              ; switch address space; VM flushes non-global TLB entries

    TASK_GET_KSP SP, R5

    ; SP now belongs to the new task, so it is safe to release an exiting
    ; old task's kernel stack and remaining address-space resources.
    TASK_GET_STATE R7, R9
    CMP R7 TASK_ZOMBIE
    BNE switch_old_reaped
    PUSH R5
    MOV R1 R9
    BL task_destroy
    POP R5

switch_old_reaped:
    TASK_GET_RESUME R7, R5
    CMP R7 RESUME_KERNEL
    BEQ restore_kernel_context  ;select how to run new task - depending where it was stopped usual
                                ; trap or in kernel inside a syscall

    B trap_restore

; ================================================================
; Callable scheduler for blocking inside syscall/device code.
; Saves a kernel continuation and returns here when this task wakes.
; ================================================================

schedule_call:
    PUSH R1
    PUSH R2
    PUSH R3
    PUSH R4
    PUSH R5
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12
    PUSH R14
    PUSH R15

    GET_CURR_TASK_IDX R2       ; R2 = old task index

    ADD R3 R2 1

schedule_call_wrap_check:
    CMP R3 MAX_TASKS
    BLT schedule_call_check_task
    LI R3 0
                                ; R3 idx of next task
schedule_call_check_task:
    MOV R8 R3
    GET_TASK_PTR R5, R8        ; R5 = &tasks[R3] ptr on next task
    MOV R3 R8

    TASK_GET_STATE R7, R5
    CMP R7 TASK_READY               ; check it can be run
    BEQ schedule_call_do_switch

    ADD R3 R3 1
    B schedule_call_wrap_check

schedule_call_do_switch:
    SET_CURR_TASK_IDX R3            ; make next current (upd CURRENT_TASK)
    MOV R8 R3

    GET_TASK_PTR R5, R2        ; R5 = &tasks[old] (r2 old task idx), clobbers R3
    MOV R3 R8

    MOV R7 SP
    TASK_SET_KSP R5, R7        ; tasks[old].TASK_KSP = SP (when in trap)
    TASK_SET_RESUME R5, RESUME_KERNEL

    GET_TASK_PTR R5, R8        ; R5 = &tasks[new] (r3 new task idx)
    MOV R3 R8

    TASK_GET_PTBR R7, R5       ; load new task's page table
    SETPTBR R7

    TASK_GET_KSP SP, R5        ;restore new task KSP
    TASK_GET_RESUME R7, R5     ;check if where new task was stopeed before
    CMP R7 RESUME_KERNEL
    BEQ restore_kernel_context

    B trap_restore              ; if new task was not stopped in kernel side - do usual via SRET

restore_kernel_context:         ;in case new task was stopped in kernel jump to it via RET
    DISABLEINT                  ; RET does jump by LR(R15)
    POP R15                     ; LR=pc of next instuction of BL shedule_call in sys_read/write eg
    POP R14                     ; (in kernel)
    POP R12                     ; DI - to avoid int nesting
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    POP R4
    POP R3
    POP R2
    POP R1
    RET
; ================================================================
; Memory and user space layout  
; ================================================================

.EQU PAGE_SIZE      4096
.EQU PAGE_SHIFT     12

.EQU PAGE_ALLOC_BASE 0x00050000

.EQU MAX_PHYS_PAGES 128
.EQU PAGE_ALLOC_END  0x000D0000

; new page allocation data with refcounts and bitmap for 128 pages of 4KB each (512KB total)
page_refcounts:
    .SPACE MAX_PHYS_PAGES        ; one byte per page, initialized to 0

; 0 = free
; 1 = allocated

page_bitmap:
    .SPACE 12
    .WORD 1        ; reserve physical page 0xA0000 for the built-in TAR image

;================================================================
; Page allocation routines
; This loop implements a linear search through a bitmap to find a free memory page:

; Initialization: Start checking from page 0 (R2 = 0)

;Bounds check: Stop if we've checked all 128 pages

;Bitmap calculation: For each page index, compute:

;Which byte contains the page's status (divide by 8)

;Which bit within that byte represents the page (modulo 8)

;Status test: Extract the bit to see if it's 0 (free) or 1 (allocated)

;Found condition: When a free page is found (bit = 0):

;Set the bit to 1 (mark as allocated)

;Calculate and return the physical address

;Continue: If page is allocated, increment index and repeat

;The loop will continue until it either finds a free page or exhausts all 128 pages.


;================================================================

page_alloc0:
    PUSH  R5
    PUSH  R6
    PUSH  R7
    PUSH  R8
    PUSH  R9

    LI R2 0                  ; page index

pa_loop:
    LI R1 MAX_PHYS_PAGES

    CMP R2 R1
    BGE pa_fail                 ; if we've checked all pages, fail

    ; byte = index / 8

    MOV R3 R2
    SHR R3 R3 3                 ; divide by 8 to get byte index in bitmap

    ; bit = index & 7

    MOV R4 R2
    AND R4 R4 7                 ; modulo 8 to get bit index within the byte

    ; load bitmap byte

    LI R5 page_bitmap
    ADD R5 R5 R3                ; r3 is byte index, add to bitmap base 
                                ; to get address of byte containing this page's bit

    LDB R6 [R5]                 ; load the byte containing the bit for this page

    ; mask = 1 << bit

    LI R7 1
    SHL R7 R7 R4                ; create a mask with a 1 in the position of the bit for this page

    ; allocated ?

    AND R8 R6 R7                ; R8 = R6 & R7, will be 0 if the bit is not set (page is free), 
                                ; non-zero if allocated
    CMP R8 0
    BEQ pa_found                ; if bit is 0, page is free

    ADD R2 R2 1                 ; increment page index and check next page
    B pa_loop

pa_found:

    ; mark page allocated

    OR  R6 R6 R7
    STB R6 [R5]

    ; physical address = PAGE_ALLOC_BASE + page_index * PAGE_SIZE

    LI  R9 PAGE_ALLOC_BASE

    MOV R1 R2
    SHL R1 R1 12          ; page_index * 4096

    ADD R1 R1 R9

    POP R9
    POP R8
    POP R7
    POP R6
    POP R5  

    RET

pa_fail:

    LI R1 0                     ; no free pages

    POP R9
    POP R8
    POP R7
    POP R6
    POP R5  
    RET


;new page allocation routine with refcounts and bitmap for 128 pages of 4KB each (512KB total)

page_alloc:
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9

    LI R2 0                     ; page index

pa1_loop:
    LI R1 MAX_PHYS_PAGES
    CMP R2 R1
    BGE pa1_fail

    LI R1 page_refcounts
    ;ADD R5 R1 R2               ; address of refcount for this page
    LDB R6 [R1 + R2]           ; load refcount
    CMP R6 0
    BEQ pa1_found

    ADD R2 R2 1
    B pa1_loop

pa1_found:
    LI R6 1
    STB R6 [R1 + R2]          ; set refcount = 1

    LI R9 PAGE_ALLOC_BASE   
    MOV R1 R2
    SHL R1 R1 12                ; index * PAGE_SIZE (4kB)
    ADD R1 R1 R9                ; physical address = PAGE_ALLOC_BASE + page_index * PAGE_SIZE

    POP R9
    POP R8
    POP R7
    POP R6                     ; R1 = physical address of allocated page
    RET

pa1_fail:
    LI R1 0                     ; no free pages
    POP R9
    POP R8
    POP R7
    POP R6
    RET

;=================================================================
; page_get - increment refcount for a physical page
; in R1 = physical page address
; out R1 = physical page address (unchanged)
;=================================================================  

page_get:
    ; R1 = physical address
    ; Returns nothing; ignores invalid addresses
    CMP R1 0
    BEQ page_get_done

    ; Check lower bound
    LI R2 PAGE_ALLOC_BASE
    CMP R1 R2
    BLT page_get_done

    ; Check upper bound (exclusive)
    LI R2 PAGE_ALLOC_END
    CMP R1 R2
    BGE page_get_done

    ; Calculate index
    LI R2 PAGE_ALLOC_BASE 
    SUB R2 R1 R2       ; R1 pa  
    SHR R2 R2 12       ; R2 = page index in refcounts array
    LI R3 page_refcounts
    ADD R3 R3 R2
    LDB R4 [R3]
    ADD R4 R4 1                 ; increment refcount
    STB R4 [R3]
page_get_done:
    RET

;=================================================================
; page_put - decrement refcount for a physical page
; in R1 = physical page address
; out R1 = physical page address (unchanged)
;=================================================================  

page_put:
    ; R1 = physical address
    CMP R1 0                        ;if address is 0 - ignore
    BEQ page_put_done

    LI R2 PAGE_ALLOC_BASE           ;check R1 is valid
    CMP R1 R2
    BLT page_put_done

    LI R2 PAGE_ALLOC_END
    CMP R1 R2
    BGE page_put_done

    LI R2 PAGE_ALLOC_BASE 
    SUB R2 R1 R2      
    SHR R2 R2 12        ; R2 = page index in refcounts array
    LI R3 page_refcounts
    ADD R3 R3 R2
    LDB R4 [R3]
    CMP R4 0
    BEQ page_put_done               ;if refcount already 0 - ignore it was freed already
    SUB R4 R4 1                     ;decrement refcount
    STB R4 [R3]
    ; If refcount becomes 0, the page is now free (no further action needed)
page_put_done:
    RET

;==============================================================================
; TABLE-BASED PAGE MANAGEMENT (for multi-page executables)
;==============================================================================

;------------------------------------------------------------------------------
; pages_allocate_table - Allocate a table page and all code pages needed for a file.
;
; IN:   R1 = file size in bytes
;
; OUT:  R1 = physical address of the table page (0 on failure)
;       R2 = number of code pages allocated
;       R3 = 0 on success, ERR_NOMEM on failure
;
; The table page layout:
;   [table + 0]  : count (number of code pages)
;   [table + 4]  : physical address of code page 0
;   [table + 8]  : physical address of code page 1
;   ...
;   [table + 4 + i*4] : physical address of code page i
;
; On failure, all allocated pages are freed automatically.
;------------------------------------------------------------------------------
pages_allocate_table:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    MOV R8 R1                 ; file size
    LI  R2 PAGE_SIZE
    ; compute num_pages = ceil(size / PAGE_SIZE)
    ADD R1 R8 R2
    SUB R1 R1 1               ; (fsz + 4095) / 4096
    DIV R1 R1 R2              ; R1 = count
    MOV R9 R1                 ; save count

    ; ---- allocate table page ----
    BL page_alloc
    CMP R1 0
    BEQ table_alloc_fail
    MOV R10 R1                ; table PA
    LI R3 PAGE_SIZE
    BL mem_zero               ; zero table
    STW R9 [R10]              ; store count

    ; ---- allocate code pages and fill table ----
    LI R11 0                  ; index
    LI R12 0                  ; error flag
alloc_table_loop:
    CMP R11 R9
    BGE alloc_table_done
    BL page_alloc             ;get new page
    CMP R1 0
    BEQ alloc_table_fail
    SHL R3 R11 2
    ADD R4 R10 R3
    ADD R4 R4 4
    STW R1 [R4]               ; store R1 - new PA at table[4 + i*4]
    ADD R11 R11 1
    B alloc_table_loop
alloc_table_done:
    ; success
    MOV R1 R10                ; table PA
    MOV R2 R9                 ; count
    LI R3 0                   ; success
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

alloc_table_fail:
    ; free all already allocated code pages and the table
    MOV R12 R11               ; number allocated so far
    LI R11 0
rollback_loop:
    CMP R11 R12
    BGE rollback_done
    SHL R3 R11 2
    ADD R4 R10 R3
    ADD R4 R4 4
    LDW R1 [R4]
    CMP R1 0
    BEQ rollback_next
    BL page_put
rollback_next:
    ADD R11 R11 1
    B rollback_loop
rollback_done:
    MOV R1 R10
    BL page_put               ; free table
    LI R1 0
    LI R2 0
    LI R3 ERR_NOMEM
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

table_alloc_fail:
    LI R1 0
    LI R2 0
    LI R3 ERR_NOMEM
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; pages_free_table - Free a table and all its code pages.
;
; IN:   R1 = physical address of the table page
; OUT:  none
;------------------------------------------------------------------------------
pages_free_table:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10

    CMP R1 0
    BEQ free_table_done
    MOV R8 R1                 ; table PA
    LDW R9 [R8]               ; count
    LI R10 0
free_table_loop:
    CMP R10 R9
    BGE free_table_done_pages
    SHL R3 R10 2
    ADD R4 R8 R3
    ADD R4 R4 4
    LDW R1 [R4]
    CMP R1 0
    BEQ free_table_next
    BL page_put
free_table_next:
    ADD R10 R10 1
    B free_table_loop
free_table_done_pages:
    MOV R1 R8
    BL page_put               ; free the table page itself
free_table_done:
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;------------------------------------------------------------------------------
; pages_map_table - Map all code pages from a table to consecutive virtual addresses.
;
; IN:   R1 = table PA
;       R2 = PTBR
;       R3 = starting virtual address (page-aligned)
;       R4 = page flags (e.g., USER_RW, KERNEL_USER_ALL)
;
; OUT:  none (assumes all pages are valid)
;
; Clobbers: R5-R11
;------------------------------------------------------------------------------
pages_map_table:
    PUSH LR
    PUSH R5
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11

    MOV R8 R1                 ; table PA
    MOV R9 R2                 ; PTBR
    MOV R10 R3                ; VA start
    MOV R11 R4                ; flags
    LDW R6 [R8]               ; count
    LI R7 0
map_table_loop:
    CMP R7 R6
    BGE map_table_done
    SHL R3 R7 2
    ADD R4 R8 R3
    ADD R4 R4 4
    LDW R5 [R4]            ; physical address
    MOV R1 R9                 ; PTBR
    LI  R3 PAGE_SIZE
    MUL R3 R7 R3              ; offset = index * PAGE_SIZE
    MOV R2 R10
    ADD R2 R2 R3              ; VA for this page
    MOV R3 R5                 ; restore physical page after calculating VA offset
    MOV R4 R11
    BL map_page_rt
    ADD R7 R7 1
    B map_table_loop
map_table_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP R7
    POP R6
    POP R5
    POP LR
    RET


;================================================================
; Page deallocation routines
; in R1 = physical page address to free
; index = (addr - BASE)/4096
;================================================================

page_free0:
    PUSH  R5
    PUSH  R6
    PUSH  R7
    PUSH  R8
    PUSH  R9


    LI R2 PAGE_ALLOC_BASE
    SUB R3 R1 R2         ; calculate offset from base

    SHR R3 R3 12         ; page index = (addr - BASE)/4096

    MOV R4 R3
    SHR R4 R4 3          ; byte index in bitmap = page index / 8

    MOV R5 R3
    AND R5 R5 7          ; bit index in byte = page index % 8

    LI R6 page_bitmap
    ADD R6 R6 R4         ; address of byte in bitmap containing this page's bit

    LDB R7 [R6]

    LI R8 1
    SHL R8 R8 R5         ; mask for this page's bit

    NOT R8 R8            ; invert mask to have 0 in the page's bit position and 1s elsewhere

    AND R7 R7 R8         ; clear the bit to mark the page as free by ANDing with the inverted mask 
                         ; which has a 0 in the position of the page's bit


    STB R7 [R6]          ; store the updated byte with the cleared bit back to the bitmap

    POP R9
    POP R8
    POP R7
    POP R6
    POP R5  
    RET

;=================================================================
; Zero out a page of memory at the given address (R1) R3 = PAGE_SIZE / amount to zero out
;=================================================================

mem_zero:
    LI R2 0
pz_loop:
    CMP R3 0
    BEQ pz_done
    STB R2 [R1]
    ADD R1 R1 1
    SUB R3 R3 1
    B pz_loop
pz_done:
    RET

;=================================================================
; memory copy at the given address (R1)<(R2) R3 = amount
;=================================================================

memcpy:

cpy_loop:
    CMP R3 0
    BEQ cpy_done
    LDB R4 [R2]
    STB R4 [R1]
    ADD R1 R1 1
    ADD R2 R2 1
    SUB R3 R3 1
    B cpy_loop
cpy_done:
    RET

; ================================================================
; Copy a memory page (or other multiple of 4 bytes) by physical address.
; R1 = source physical address (should be aligned!)
; R2 = destination physical address (aligned!)
; R3 = size in bytes (must be multiple of 4) 
; each time it copyes 4 bytes (1 word) 
; ================================================================
page_copy:

page_copy_loop:
    CMP R3 0
    BEQ page_copy_done
    LDW R4 [R1]
    STW R4 [R2]
    ADD R1 R1 4
    ADD R2 R2 4
    SUB R3 R3 4
    B page_copy_loop

page_copy_done:
    RET

; ================================================================
; Task management
; ================================================================

.EQU MAX_TASKS 16

tasks:
    .SPACE TASK_SIZE * MAX_TASKS

task_count:
    .WORD 0
; --------------------------------------------------
; task_create
;
; R1 = entry point
; R2 = pid
;
; returns:
;   R1 = task*
;   R1 = 0 on failure
; --------------------------------------------------

task_create:

    PUSH LR

    MOV R8 R1          ; entry
    MOV R9 R2          ; pid
    LI R10 0           ; task pointer, kept zero until task_alloc succeeds

    ; ----------------------------------
    ; allocate task slot
    ; ----------------------------------

    BL task_alloc       ; R1 = task pointer or 0 if no free slots

    CMP R1 0
    BEQ task_create_fail

    MOV R10 R1         ; R10 = task pointer

    ; A recycled slot may still contain pointers from its previous owner.
    ; Clear it before recording resources so failure cleanup is reliable.
    MOV R1 R10
    LI R3 TASK_SIZE
    BL mem_zero
    TASK_SET_PC R10, R8
    TASK_SET_PID R10, R9

    ; ----------------------------------
    ; allocate PTBR page
    ; ----------------------------------

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail
    
    MOV R12 R1

    TASK_SET_PTBR R10, R1          ; set task page table base

    MOV R1 R12
    LI  R3 PAGE_SIZE
    BL  mem_zero                   ; zero out the sensitive new page table  

    MOV R1 R12
    BL map_common_kernel        ; map kernel space into new page table so task can run in it 
        ;and call kernel functions and access kernel data structures when needed

    ; Map only this task's executable page. User programs currently retain
    ; their assembled entry VAs; data and stack VAs are common to all tasks.
    TASK_GET_PC R8, R10
    TASK_GET_PID R9, R10
    TASK_GET_PTBR R1, R10
    MOV R2 R8
    LI R3 0xFFFFF000
    AND R2 R2 R3
    MOV R3 R2
    CMP R9 0
    BEQ task_create_map_kernel_entry
    LI R4 USER_RX
    B task_create_map_entry
task_create_map_kernel_entry:
    LI R4 KERNEL_FLAGS
task_create_map_entry:
    BL map_page

    ; ----------------------------------
    ; allocate user stack page
    ; ----------------------------------

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail

    MOV R12 R1
    TASK_SET_USTACK_PAGE R10, R12

    LI R11 USER_STACK_TOP
    TASK_SET_USP R10, R11           ; all tasks use the same virtual stack top

    TASK_GET_PTBR R1, R10       ; get task page table base to map user stack page into it

    LI  R2 USER_STACK_VA
    MOV R3 R12
    LI  R4 USER_RW
    ;R1 = page table base R2=va to map R3=pa of page to map R4=permissions
    BL map_page                 ; map user stack page into task page table with RW permissions for user

    ; ----------------------------------
    ; allocate kernel stack page
    ; ----------------------------------

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail

    TASK_SET_KSTACK_PAGE R10, R1
    LI R2 PAGE_SIZE

    MOV R12 SP             ; save kernel SP before we mess with it for stack frame setup

    ADD SP R1 R2           ; last address of the new allocated physical 
                           ; page for kernel stack top

    TASK_GET_PC R8, R10
    TASK_GET_PID R9, R10

    ; ----------------------------------
    ; build initial trap frame
    ; identical to static task init
    ; into that new page 
    ; ----------------------------------

    LI R1 0

    PUSH R1            ; R1
    PUSH R1            ; R2
    PUSH R1            ; R3
    PUSH R1            ; R4
    PUSH R1            ; R5
    PUSH R1            ; R6
    PUSH R1            ; R7
    PUSH R1            ; R8
    PUSH R1            ; R9
    PUSH R1            ; R10
    PUSH R1            ; R11
    PUSH R1            ; R12
    PUSH R1            ; R14 (FP)
    PUSH R1            ; R15 (LR)

    PUSH R11           ; R11 - user SP top

    MOV R1 R8
    PUSH R1            ; sepc = entry

    LI R1 0
    PUSH R1            ; sflags

    CMP R9 0
    BEQ task_create_kernel_status
    LI R1 0x20
    B task_create_status_ready
task_create_kernel_status:
    LI R1 0x120
task_create_status_ready:
    PUSH R1            ; sstatus

    LI R1 0
    PUSH R1            ; scause
    PUSH R1            ; stval

    ; ----------------------------------
    ; task structure
    ; ----------------------------------
    
    MOV R1 SP
    TASK_SET_KSP R10, R1                    ; save kernel trapframe SP in task struct

    MOV SP R12         ; restore kernel SP after stack frame setup

    TASK_SET_WAIT R10, WAIT_NONE            ; set wait reason to none (not sleeping)

    TASK_SET_RESUME R10, RESUME_TRAP        ; set resume switch to trap - this means 
    ;when we schedule to this task it will run via trap restore path (usual case)

    ; ----------------------------------
    ; fd table
    ; ----------------------------------

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail

    ; set task fd_table ptr to new page

    ; R1 = newly allocated fd table page

    MOV R12 R1

    LI  R3 PAGE_SIZE
    MOV R1 R12
    BL  mem_zero

    ; stdin
    LI  R2 file_stdin
    STW R2 [R12 + 0]

    ; stdout
    LI  R2 file_stdout
    STW R2 [R12 + 4]

    ; stderr
    LI  R2 file_stderr
    STW R2 [R12 + 8]

    TASK_SET_FD_TABLE R10, R12

    ; ----------------------------------
    ; kernel buffers
    ; ----------------------------------

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail

    TASK_SET_KBUF_WR R10, R1                ; set task kernel write buffer (upto whole page for now)

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail

    TASK_SET_KBUF_RD R10, R1                ; set task kernel read buffer
    
    ; ----------------------------------
    ; data page - for user buffers and heap
    ; ----------------------------------

    BL page_alloc
    CMP R1 0
    BEQ task_create_fail

    TASK_SET_DATA_PAGE R10, R1              ; set task data page

    MOV R12 R1

    TASK_GET_PTBR R1, R10
    LI  R2 USER_DATA_VA
    MOV R3 R12
    LI  R4 USER_RW
    BL map_page                 ; map task data page into task page table with RW permissions for user

    ; initialize code page pointer to zero until execve or static code assignment
    ; This means the task currently has no execve-loaded program image.
    ; When execve runs, TASK_CODE_PAGE will be updated to point to the
    ; physical page currently mapped at USER_CODE_VA.
    LI R1 0
    TASK_SET_CODE_PAGE R10, R1

    ; Publish the task only after every required resource and mapping exists.
    TASK_SET_STATE R10, TASK_READY

    ; Initialize program break pointer to HEAP_START in User_Data_VA
    LI R1 HEAP_START
    TASK_SET_BREAK R10, R1

    ; Initialize parent PID to 0 by default
    LI R1 0
    TASK_SET_PPID R10, R1

    MOV R1 R10                              ; return created task pointer

    POP LR
    RET


task_create_fail:
    ; If any step of task creation fails, we must clean up all resources allocated 
    ; so far and return 0.

    ; task_alloc can fail before R10 is assigned.
    CMP R10 0
    BEQ task_create_fail_return

    ; Release every resource already attached to the unpublished task.
    TASK_GET_PTBR R1, R10
    CMP R1 0
    BEQ task_create_free_ustack
    BL page_put         

task_create_free_ustack:
    TASK_GET_USTACK_PAGE R1, R10
    CMP R1 0
    BEQ task_create_free_kstack
    BL page_put

task_create_free_kstack:
    TASK_GET_KSTACK_PAGE R1, R10
    CMP R1 0
    BEQ task_create_free_fd
    BL page_put

task_create_free_fd:
    TASK_GET_FD_TABLE R1, R10
    CMP R1 0
    BEQ task_create_free_kwr
    BL page_put

task_create_free_kwr:
    TASK_GET_KBUF_WR R1, R10
    CMP R1 0
    BEQ task_create_free_krd
    BL page_put

task_create_free_krd:
    TASK_GET_KBUF_RD R1, R10
    CMP R1 0
    BEQ task_create_free_data
    BL page_put

task_create_free_data:
    TASK_GET_DATA_PAGE R1, R10
    CMP R1 0
    BEQ task_create_clear_slot
    BL page_put

task_create_clear_slot:
    MOV R1 R10
    LI R3 TASK_SIZE
    BL mem_zero

task_create_fail_return:
    LI R1 0

    POP LR
    RET

;================================================================
; task_clone_current - clone the currently running task for fork
; returns:
;   R1 = child task* on success
;   R1 = 0 on failure
;
; This performs a shallow process clone for the current task:
; - allocate a new task slot and page table
; - copy the current user stack, data page, and code page
; - allocate fresh kernel stacks, kernel buffers, and fd table page
; - copy the parent fd table and increment open file refcounts
; - preserve the current trapframe and return 0 in the child
;================================================================
task_clone_current:
    MOV  R8 SP ;save sp to point to task trapframe!
    PUSH LR

    ; Get the current task slot and parent task pointer.
    GET_CURR_TASK_IDX R6
    GET_TASK_PTR R7, R6           ; R7 = parent task*

    ; Allocate a fresh child task slot.
    BL task_alloc
    CMP R1 0
    BEQ clone_fail
    MOV R10 R1                    ; R10 = child task*

    ; Clear the new child task slot before use.
    MOV R1 R10
    LI R3 TASK_SIZE
    BL mem_zero

    ; Assign a new PID from the dynamic pid counter.
    LI R1 task_count
    LDW R2 [R1]

    TASK_SET_PID R10, R2        ; set new child task Pid to child task (current task_count value)
    ADD R2 R2 1
    STW R2 [R1]                 ; update task_count as we created a new task

    ; Set child parent PID to the current task's PID.
    TASK_GET_PID R2, R7
    TASK_SET_PPID R10, R2       ; pid - new, ppid - parent task's pid (new task)

    ; Copy the current task's program break.
    TASK_GET_BREAK R2, R7
    TASK_SET_BREAK R10, R2

    ; Copy current task PC for debugging/metadata.
    TASK_GET_PC R2, R7
    TASK_SET_PC R10, R2

    ; Allocate and initialize a fresh page table for the child.
    BL page_alloc
    CMP R1 0
    BEQ clone_fail
    MOV R11 R1
    TASK_SET_PTBR R10, R11

    ; Clone the parent's entire page table into the child.
    TASK_GET_PTBR R1, R7
    MOV R2 R11
    LI R3 PAGE_SIZE
    BL page_copy

    ; child will inherit code page pa (tab+codepages) from parent 
    TASK_GET_CODE_PAGE R2, R7   ; R2 = parent's code page PA table
    CMP R2 0
    BEQ skip_code_get
    ; 1) allocate new table page
    BL page_alloc
    CMP R1 0
    BEQ clone_fail
    MOV R12 R1
    ; 2) copy the table page parnt to child (it contins count and pointers to pa pages)
    MOV R1 R2
    MOV R2 R12
    LI R3 PAGE_SIZE
    BL page_copy    ;4k

; increment refcounts for each code page
    LDW R8 [R12]               ; count: +0
    LI R9 0                    ; page index in tab
clone_inc_loop:
    CMP R9 R8
    BGE clone_inc_done
    SHL R3 R9 2
    ADD R4 R12 R3
    ADD R4 R4 4
    LDW R1 [R4]                ;pa ptr: R4=R12(=+0) + 4+idx*4
    CMP R1 0
    BEQ clone_inc_next
    BL page_get                ; refcount+1
clone_inc_next:
    ADD R9 R9 1
    B clone_inc_loop
clone_inc_done:

    TASK_SET_CODE_PAGE R10, R12 ;  set child's code page PA (tab+pages)

   ; TASK_SET_CODE_PAGE R10, R2  ; set child's code page PA to parent's code page PA
    ; Now increment refcount for the shared code page (if code page is allocated). 
    ;(it is in case when execve was called before fork or when fork-execve, then fork-execve, then fork-execve etc. - all children share the same code page)
   ; MOV R1 R2
   ; BL page_get     ;increment refcount for the shared code page (if code page is allocated)
skip_code_get:

    ; The child has inherited the parent's kernel and code mappings.
    ; We will override the user stack and data mappings below.
    ; Allocate and clone the user stack page.
    BL page_alloc
    CMP R1 0
    BEQ clone_fail
    MOV R12 R1
    TASK_SET_USTACK_PAGE R10, R12   ; set new page as child user stack page

    TASK_GET_PTBR R1, R10
    LI R2 USER_STACK_VA
    MOV R3 R12
    LI R4 USER_RW
    BL map_page             ; map user stack page to child ptbr

    TASK_GET_USTACK_PAGE R1, R7
    MOV R2 R12
    LI R3 PAGE_SIZE
    BL page_copy            ; copy parent user stack page -> child user stack page
    
    ; Allocate and clone the user data page.
    BL page_alloc
    CMP R1 0
    BEQ clone_fail
    MOV R12 R1
    TASK_SET_DATA_PAGE R10, R12     ; set new page as child user data page

    TASK_GET_PTBR R1, R10
    LI R2 USER_DATA_VA
    MOV R3 R12
    LI R4 USER_RW
    BL map_page                     ; map user data page to child ptbr

    TASK_GET_DATA_PAGE R1, R7
    MOV R2 R12
    LI R3 PAGE_SIZE
    BL page_copy                    ; copy parent user data page -> child user data page

    ; Clone the fd table and honor open file refcounts.
    BL page_alloc
    CMP R1 0
    BEQ clone_fail

    MOV R12 R1

    TASK_SET_FD_TABLE R10, R12       ; set new page as child fd table page
    LI R3 PAGE_SIZE
    MOV R1 R12
    BL mem_zero                     ; clear the child fd table page just in case

    TASK_GET_FD_TABLE R1, R7         ; R1 - parent fd table page
    CMP R1 0
    BEQ clone_fd_done                ; if parent has no fd table, skip fd cloning

    ; parent → child copy FIRST
    MOV R1 R1        ; parent fd page
    MOV R2 R12       ; child fd page
    LI R3 PAGE_SIZE
    BL page_copy

    LI R4 0                      ; include stdio slots in case dup2 replaced them

clone_fd_loop:
    CMP R4 MAX_FDS
    BGE clone_fd_done

    SHL R5 R4 2                 ; multiply fd index by 4 to get byte offset
    ADD R6 R12 R5               ; R6 = &child_fd_table[i]

    LDW R7 [R6]                 ; R7 = file* from child fd table
    CMP R7 0
    BEQ clone_fd_next           ; if fd slot is empty, skip to next

    MOV R1 R7                   ; IMPORTANT: isolate argument
    BL file_get                 ; increment refcount of the file* in child fd table

clone_fd_next:
    ADD R4 R4 1
    B clone_fd_loop

clone_fd_done:
    ; Allocate fresh kernel buffers for the child.
    BL page_alloc
    CMP R1 0
    BEQ clone_fail

    TASK_SET_KBUF_WR R10, R1        ; set new page as child kernel write buffer
    LI R3 PAGE_SIZE
    BL mem_zero                     ; zero out the child kernel write buffer

    BL page_alloc
    CMP R1 0
    BEQ clone_fail
    TASK_SET_KBUF_RD R10, R1        ; set new page as child kernel read buffer
    LI R3 PAGE_SIZE 
    BL mem_zero                     ; zero out the child kernel read buffer

    ; Allocate and initialize the child's kernel stack.
    BL page_alloc
    CMP R1 0
    BEQ clone_fail
    MOV R12 R1
    TASK_SET_KSTACK_PAGE R10, R12   ; set new page as child kernel stack page
    LI R3 PAGE_SIZE
    ADD R12 R12 R3                  ; R12 = child kernel stack top

    
    ; Copy the current kernel trapframe into the child's new kernel stack.
    ; task_clone_current has one saved return address below the trapframe, so
    ; recover the trapframe from the balanced current SP instead of R8, which
    ; was reused for the code-page count above. eto pizdec nado decompose clone.
    ; issue is fixed by friend - it found SP is in balance here
    ; so SP+4 is what was in R8 here
    MOV R1 SP
    ADD R1 R1 4                   ; R1 = parent trapframe base
    MOV R6 R12
    LI R5 80                    ; trapframe size in bytes
    SUB R6 R6 R5               ; R6 = child trapframe base inside new kernel stack
    MOV R2 R6
    LI R3 80
    BL page_copy                ; so we copy 80 bytes from SP to R12-80 (child trapframe base)
    
    ; Return 0 in the child syscall result register.
    LI R4 0
    STW R4 [R6 + TF_R1]


    ; Preserve the user SP for later trap/schedule bookkeeping.
    ; User SP is already in the trapframe we copied
    ; But we also need to set it in the child's task struct
    LDW R4 [R6 + TF_USP]
    TASK_SET_USP R10, R4

    ; Save the child kernel trapframe pointer and make it runnable.
    TASK_SET_KSP R10, R6                    ;R6 = child trapframe base inside new kernel stack
    TASK_SET_RESUME R10, RESUME_TRAP
    TASK_SET_WAIT R10, WAIT_NONE
    TASK_SET_STATE R10, TASK_READY

    MOV R1 R10          ; return child task pointer

    POP LR
    RET

clone_fail:
    CMP R10 0
    BEQ clone_fail_return
    MOV R1 R10
    BL task_destroy
clone_fail_return:
    LI R1 0
    POP LR
    RET

;================================================================
; task_destroy - free all resources of a task and clear its slot in task table
; in R1 = task*
; output none
; note it zeroes the whole slot at the end of func 
; in task table at the end to make sure scheduler won't schedule 
; this task anymore and also to make sure task_create can reuse 
; this slot for a new task in the future
;================================================================
task_destroy:

    PUSH LR
    push R12 ; preserve R12 which we use for temporary storage in this function
    mov  R12 R1 ; R12 = task pointer

    TASK_GET_PTBR R2, R1
    CMP R2 0
    BEQ td_skip_ptbr    ; if task has no page table, it also has no resources to free, so skip to clearing slot and returning
    
    MOV R1 R2
    BL page_put        ; put-free process page table 

td_skip_ptbr:

    TASK_GET_USTACK_PAGE R2, R12
    CMP R2 0
    BEQ td_skip_ustack  ; if task has no user stack page, it also has no kernel stack page, fd table, user buffers or kernel buffers to free, so skip to those and move to clearing slot and returning
    MOV R1 R2
    BL page_put        ; put-free user stack page

td_skip_ustack:

    TASK_GET_KSTACK_PAGE R2, R12
    CMP R2 0
    BEQ td_skip_kstack  ; if task has no kernel stack page, it also has no fd table, user buffers or kernel buffers to free, so skip to those and move to clearing slot and returning
    MOV R1 R2
    BL page_put        ; put-free kernel stack page

td_skip_kstack:

    TASK_GET_FD_TABLE R2, R12
    CMP R2 0
    BEQ td_skip_fd    ; if task has no fd table page, it also has no user buffers or kernel buffers to free, so skip to those and move to clearing slot and returning   
    MOV R1 R12
    BL task_close_fds
    TASK_GET_FD_TABLE R2, R12
    CMP R2 0
    BEQ td_skip_fd
    MOV R1 R2
    BL page_put        ; put-free fd table page

td_skip_fd:

    TASK_GET_KBUF_WR R2, R12
    CMP R2 0
    BEQ td_skip_kwr   ; if task has no kernel write buffer page, it may still have kernel read buffer and user data page to free, but it has no user buffers to free because user buffers are allocated and mapped together in one page and there is no way to have user buffers without having kernel write buffer because we allocate kernel write buffer first before allocating and mapping user buffers in task_create, so if there is no kernel write buffer we can skip freeing user buffers and just move to checking and freeing kernel read buffer and user data page if they exist and then move to clearing slot and returning
    MOV R1 R2
    BL page_put       ; put free KBUF_WR Page

td_skip_kwr:

    TASK_GET_KBUF_RD R2, R12
    CMP R2 0
    BEQ td_skip_krd  ; if task has no kernel read buffer page, it may still have user data page to free, but it has no user buffers to free for the same reason as in td_skip_kwr, so if there is no kernel read buffer we can skip freeing user buffers and just move to checking and freeing user data page if it exists and then move to clearing slot and returning
    MOV R1 R2
    BL page_put       ; put free KBUF_RD Page

td_skip_krd:

    TASK_GET_DATA_PAGE R2, R12
    CMP R2 0
    BEQ td_skip_code
    MOV R1 R2
    BL page_put        ; put-free user data page

td_skip_code:

    TASK_GET_CODE_PAGE R2, R12
    CMP R2 0
    BEQ td_done

    MOV R1 R2
    BL pages_free_table ;codepage (tab+pages)

    ;BL page_put        ; put-free user code page

td_done:

    MOV R1 R12
    LI  R3 TASK_SIZE
    BL  mem_zero    ; clear the whole task slot for clean slate, 
                    ;this also clears the state to TASK_DEAD which 
                    ; is important to make sure scheduler won't schedule 
                    ; this slot anymore and also to make sure task_create 
                    ; can reuse this slot for a new task in the future
    
    POP R12         ; restore R12
    POP LR
    RET

;================================================================
; Closes all open file descriptors of a task and releases their references.
; in R1 = task*
; output none    
;================================================================

task_close_fds:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12

    TASK_GET_FD_TABLE R4, R1
    MOV R12 R4

    CMP R12 0
    BEQ fd_done
    LI R5 0
    MOV R11 R5

fd_loop:

    CMP R11 MAX_FDS
    BGE fd_done         ; if we processed all fd slots, we are done

    SHL R6 R11 2
    ADD R10 R12 R6      ; R10 = &fd_table[fd]

    LDW R8 [R10]
    CMP R8 0
    BEQ fd_next         ; if fd slot is empty, skip to next

    MOV R1 R8
    BL file_put
    LI R9 0
    STW R9 [R10]        ; mark fd slot as free in task's fd table

fd_next:
    ADD R11 R11 1
    B fd_loop

fd_done:
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

;================================================================
; Reclaim zombie tasks from a safe stack.
; Must only be called by a live task; it never destroys CURRENT_TASK.
;================================================================
task_reap_zombies:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10

    GET_CURR_TASK_IDX R10
    LI R8 0

task_reap_loop:
    CMP R8 MAX_TASKS
    BGE task_reap_done

    CMP R8 R10
    BEQ task_reap_next

    GET_TASK_PTR R9, R8
    TASK_GET_STATE R1, R9
    CMP R1 TASK_ZOMBIE
    BNE task_reap_next

    PUSH R8
    MOV R1 R9
    BL task_destroy
    POP R8

task_reap_next:
    ADD R8 R8 1
    B task_reap_loop

task_reap_done:
    POP R10
    POP R9
    POP R8
    POP LR
    RET

; ----------------------------------
; task_alloc
;
; returns:
;   R1 = task*
;   R1 = 0 if full
; ----------------------------------

task_alloc:

    LI R1 tasks
    LI R2 MAX_TASKS

task_alloc_loop:

    TASK_GET_STATE R3, R1                   ; load task state into R3

    CMP R3 TASK_DEAD                        ; check if this slot is free (0-dead)
    BEQ task_alloc_found

    ADD R1 R1 TASK_SIZE                     ; move to next task slot

    SUB R2 R2 1
    BNE task_alloc_loop

; no free tasks slots

    LI R1 0
    RET

task_alloc_found:                           ;R1 points to free task slot

    RET


; ================================================================
; SIMPLE MUTEX IMPLEMENTATION
; ================================================================

; Mutex structure offsets
.EQU MUTEX_OWNER,     0    ; task* of current owner (0 if unlocked)
.EQU MUTEX_WAITQ,     4    ; wait queue of tasks waiting for this mutex
.EQU MUTEX_SIZE,      8

; ================================================================
; Console mutex instance
; ================================================================

console_mutex:
    .WORD 0              ; owner (0 = unlocked)
    .WORD 0              ; wait queue (bitmask of waiting tasks)

; ================================================================
; mutex_init - Initialize a mutex
; R1 = mutex pointer
; ================================================================
mutex_init:
    PUSH R2
    
    LI R2 0
    STW R2 [R1 + MUTEX_OWNER]      ; owner = NULL
    STW R2 [R1 + MUTEX_WAITQ]      ; waitq = 0 (empty)
    
    POP R2
    RET

; ================================================================
; mutex_lock - Acquire a mutex (blocks if already locked)
; R1 = mutex pointer
;
;If (no one has the key):
;    Take the key (become owner)
;    Enter the room
;Else:
;    Get in line (add to wait queue)
;    Go to sleep (scheduler runs other tasks)
;    Wake up when key is available
;    Try to take the key again
; ================================================================

mutex_lock:

    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    
    MOV R8 R1                  ; save mutex pointer
    GET_CURR_TASK_IDX R9
    GET_TASK_PTR R9, R9        ; R9 = current task*
    
mutex_lock_retry:
    ; Check if mutex is already locked
    LDW R10 [R8 + MUTEX_OWNER]
    CMP R10 0
    BEQ mutex_lock_acquire      ; if unlocked, acquire it
    
    ; this Mutex is locked by someone else - block
    ; Add current task to mutex wait queue
    MOV R1 R8
    ADD R1 R1 MUTEX_WAITQ
    
    LI R2 WAIT_MUTEX
    LI R3 TASK_WAIT_MUTEX
    BL waitq_prepare_sleep
    
    ; Re-check if mutex became available while preparing sleep
    LDW R10 [R8 + MUTEX_OWNER]
    CMP R10 0
    BEQ mutex_lock_wake
    
    ; Still locked - go to sleep
    BL waitq_sleep_current
    
    ; Woken up - try to acquire again
    B mutex_lock_retry

mutex_lock_wake:
    ; Mutex became available, cancel sleep and acquire
    MOV R1 R8
    ADD R1 R1 MUTEX_WAITQ
    BL waitq_cancel_sleep_current
    
    B mutex_lock_retry

mutex_lock_acquire:
    ; Disable interrupts to prevent race conditions
    DISABLEINT
    
    ; Double-check it's still unlocked
    LDW R10 [R8 + MUTEX_OWNER]
    CMP R10 0
    BNE mutex_lock_race
    
    ; Set owner to current task
    STW R9 [R8 + MUTEX_OWNER]
    
    ; Re-enable interrupts
    ENABLEINT
    
    POP R10
    POP R9
    POP R8
    POP LR
    RET

mutex_lock_race:
    ; Someone else acquired it while interrupts were disabled
    ENABLEINT
    B mutex_lock_retry


; ================================================================
; mutex_unlock - Release a mutex
; R1 = mutex pointer
; If (I am the owner):
;    Give up the key (owner = NULL)
;     If (someone is waiting):
;        Wake up the first person in line
;        They will try to take the key
; ================================================================
mutex_unlock:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    
    MOV  R8 R1                  ; save mutex pointer
    GET_CURR_TASK_IDX R9
    GET_TASK_PTR R9, R9        ; R9 = current task*
    
    ; Verify ownership
    LDW  R10 [R8 + MUTEX_OWNER]
    CMP  R10 R9
    BNE  mutex_unlock_error     ; Not owner - error!
    
    ; Release the mutex
    LI  R10 0
    STW R10 [R8 + MUTEX_OWNER]
    
    ; Wake one waiting task (if someone is waiting)
    ; waky next one (of any waiting)
    MOV R1 R8
    ADD R1 R1 MUTEX_WAITQ
    BL waitq_wake_one
    
mutex_unlock_done:
    POP R10
    POP R9
    POP R8
    POP LR
    RET

mutex_unlock_error:
    ; Not owner - ignore (or panic)
    POP R10
    POP R9
    POP R8
    POP LR
    RET

; ================================================================
; waitq_wake_one - Wake exactly one task from the wait queue
; R1 = wait queue pointer
; ================================================================
waitq_wake_one:
    PUSH LR
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    
    MOV R8 R1                  ; wait queue pointer
    LDW R9 [R8 + WQ_MASK]      ; current wait queue mask
    
    CMP R9 0
    BEQ waitq_wake_one_done    ; No waiters
    
    ; Find the first waiting task
    LI R10 0                   ; task index
    
waitq_wake_one_find:
    CMP R10 MAX_TASKS
    BGE waitq_wake_one_done
    
    LI R11 1
    SHL R11 R11 R10            ; bit for this task
    AND R2 R9 R11
    CMP R2 0
    BNE waitq_wake_one_found
    
    ADD R10 R10 1
    B waitq_wake_one_find

waitq_wake_one_found:
    ; Clear this task's bit from the wait queue
    NOT R11 R11
    AND R9 R9 R11
    STW R9 [R8 + WQ_MASK]
    
    ; Wake this task
    GET_TASK_PTR R5, R10
    TASK_SET_STATE R5, TASK_READY
    TASK_SET_WAIT R5, WAIT_NONE

waitq_wake_one_done:
    POP R11
    POP R10
    POP R9
    POP R8
    POP LR
    RET

; ================================================================
; CONSOLE MUTEX WRAPPER FUNCTIONS
; ================================================================

console_lock:
    PUSH LR
    LI R1 console_mutex
    BL mutex_lock
    POP LR
    RET

console_unlock:
    PUSH LR
    LI R1 console_mutex
    BL mutex_unlock
    POP LR
    RET

;=------------------------------------------------------=
; bmi_call
;
; R1 = opcode
; R2 = payload pointer
; R3 = payload length
; R4 = namespace
;
; Returns:
;   R1 = BMI reply code
;=------------------------------------------------------=

bmi_call:
    PUSH LR
    PUSH R6
    PUSH R7
    PUSH R8
    PUSH R9

    ;------------------------------------
    ; Fill BMI packet
    ;------------------------------------
    LI  R6 BMI_BUF_WRITE

    STH R1 [R6 + BMI_HDR_OPCODE]

    LI  R7 0
    STH R7 [R6 + BMI_HDR_FLAGS]

    STW R4 [R6 + BMI_HDR_NAMESPACE]
    STW R3 [R6 + BMI_HDR_PAYLOAD_LEN]

    ; Copy payload

    ADD R7 R6 BMI_HDR_SIZEOF

    MOV R1 R7          ; dst
    MOV R2 R2          ; src
    MOV R3 R3          ; len

    BL memcpy

    ;------------------------------------
    ; Ring doorbell
    ;------------------------------------

    LI  R6 BMI_REG_BASE

    LI  R7 BMI_READY
    STW R7 [R6 + BMI_STATUS]

    LI  R7 1
    STW R7 [R6 + BMI_DOORBELL]

wait_reply:

    LDW R7 [R6 + BMI_STATUS]

    ;DEBUG 2
    
    CMP R7 BMI_DONE
    BEQ bmi_call_done

    CMP R7 BMI_ERROR
    BEQ bmi_call_error

    B wait_reply

bmi_call_done:

    ;----------------------------------------
    ; Read BMI reply packet
    ;----------------------------------------

    LI  R8 BMI_BUF_READ

    LDH R1 [R8 + BMI_HDR_OPCODE]
    LDH R2 [R8 + BMI_HDR_FLAGS]
    LDW R3 [R8 + BMI_HDR_NAMESPACE]
    LDW R4 [R8 + BMI_HDR_PAYLOAD_LEN]

    ; R8 + BMI_HDR_SIZEOF points to reply payload


    LDW R1 [R6 + BMI_REPLY]

    ; reset state

    LI R7 BMI_IDLE
    STW R7 [R6 + BMI_STATUS]

    POP R9
    POP R8
    POP R7
    POP R6
    POP LR
    RET

bmi_call_error:
    LI R1 -1
    LI R7 BMI_IDLE
    STW R7 [R6 + BMI_STATUS]

    POP R9
    POP R8
    POP R7
    POP R6
    POP LR

    RET



; ==================================================
; TAR index entry
; ==================================================

;.EQU TAR_IDX_NAME,     0      ; ptr to filename
;.EQU TAR_IDX_DATA,     4      ; ptr to file data
;.EQU TAR_IDX_SIZE,     8      ; file size
;.EQU TAR_IDX_TYPE,    12      ; file/dir

;.EQU TAR_IDX_SIZEOF,  16

; ==================================================
; VFS module
; ==================================================

; common va address in data segment of a process
.EQU USER_READ_BUF,  0x00042000
.EQU USER_WRITE_BUF, 0x00042100

; ==================================================
; BMI module
; ==================================================

.EQU BMI_HDR_OPCODE, 0
.EQU BMI_HDR_FLAGS,  2
.EQU BMI_HDR_NAMESPACE, 4
.EQU BMI_HDR_PAYLOAD_LEN, 8 
.EQU BMI_HDR_SIZEOF, 12
.EQU BMI_PAYLOAD, 12

; ==================================================
; BMI OPCODES for NSFS
; ==================================================

.EQU NS_CREATE,   0x01
.EQU NS_DELETE,   0x02
.EQU FILE_CREATE, 0x10
.EQU FILE_DELETE, 0x11
.EQU FILE_APPEND, 0x12
.EQU FILE_REWRITE, 0x13
.EQU DIR_CREATE,  0x20
.EQU DIR_DELETE,  0x21
.EQU NSFS_INDEX,  0x30
.EQU NSFS_INDEX_ALL, 0x32
.EQU BMI_READ_FILE, 0x31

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


;===================================================
;CONSTS for namepath validation used when FILE_CREATE
;===================================================
.EQU PATH_MAX, 256
.EQU NAME_MAX, 64



; ==================================================
; BMI buffers for NSFS should be alligned to 4K page boundaries and be at least 4K in size
; ==================================================
.ORG 0x15000
BMI_BUF_WRITE:
    .SPACE 4096
.ORG 0x16000
BMI_BUF_READ:
    .SPACE 4096
.ORG 0x17000
BMI_REG_BASE:
    .SPACE 4096 

.EQU BMI_STATUS,    0
.EQU BMI_DOORBELL,  4
.EQU BMI_REPLY,     8

.EQU BMI_IDLE,      0
.EQU BMI_READY,     1
.EQU BMI_BUSY,      2
.EQU BMI_DONE,      3
.EQU BMI_ERROR,     4




; ================================================================
; USER SPACE !!!! mode TASKS
; ================================================================


; --TASK 1----------------------------------------------
.ORG 0x40000

TASK_A_START:
    li R1 25
write_loop1:
    push R1
    ;DEBUG 2
    ; Prepare a write string in user memory.
    LI R1 USER_WRITE_BUF
    LI R2 0x6C6C6548         ; "Hell"
    STW R2 [R1]
    LI R2 0x57202C6F         ; "o, W"
    STW R2 [R1 + 4]
    LI R2 0x646C726F         ; "orld"
    STW R2 [R1 + 8]
    LI R2 0x21
    STB R2 [R1 + 12]
    LI R2 0x0A
    STB R2 [R1 + 13]

    LI R1 1                 ;fd
   ; DEBUG 1
    LI R2 USER_WRITE_BUF    ; user buff
    LI R3 14                ; len
    SVC SYS_WRITE
    ;DEBUG 1
    pop R1
    sub R1 R1 1
    cmp r1 0
    BNE write_loop1
    ; Exit after the write test.
    LI R1 SYS_EXIT
    SVC SYS_EXIT


; ---TASK 2---------------------------------------------

TASK_B_START:

    ; Read the built-in TARFS message through open/read/close.
    LI R1 task_b_motd_path
    LI R2 FD_FLAG_READ
    SVC SYS_OPEN
    MOV R8 R1
    CMP R8 0
    BLT task_b_open_fail

    MOV R1 R8
    LI R2 USER_READ_BUF
    LI R3 32
    SVC SYS_READ
    MOV R9 R1

    LI R1 STDOUT_FD
    LI R2 USER_READ_BUF
    MOV R3 R9
    SVC SYS_WRITE

    MOV R1 R8
    SVC SYS_CLOSE

task_b_loop:

    ;=========================================
    ; fd = open("/dev/console", WRITE)
    ;=========================================

    LI R1 task_b_console_path
    LI R2 FD_FLAG_WRITE
    SVC SYS_OPEN
    ;DEBUG 1
    MOV R8 R1                  ; save fd

    ; open failed?
    CMP R8 0
    BLT task_b_open_fail

    ;=========================================
    ; write(fd, msg, len)
    ;=========================================

    MOV R1 R8
    LI R2 task_b_msg
    LI R3 27
    SVC SYS_WRITE
    ;DEBUG 2

    ;=========================================
    ; close(fd)
    ;=========================================

    MOV R1 R8
    SVC SYS_CLOSE

    ; Block until console input is available, then echo exactly the number
    ; of bytes returned by read(). The UART driver stops at newline or after
    ; CONSOLE_INPUT_LEN bytes.
    LI R1 STDIN_FD
    LI R2 USER_READ_BUF
    LI R3 5
    SVC SYS_READ
  ;  DEBUG  2
    CMP R1 0
    BLE task_b_yield

    MOV R5 R1
    LI R1 STDOUT_FD
    LI R2 USER_READ_BUF
    MOV R3 R5
    SVC SYS_WRITE

task_b_yield:
    SVC SYS_YIELD
    B task_b_yield

task_b_open_fail:

    LI R1 1
    LI R2 open_fail_msg
    LI R3 11
    SVC SYS_WRITE

    SVC SYS_YIELD

    B task_b_loop

; task2 date page
task_b_console_path:
    .ASCIIZ "/dev/console"

task_b_motd_path:
    .ASCIIZ "/etc/motd"

task_b_msg:
    .ASCIIZ "OPEN WRITE CLOSE\r\n input:> "

task_b_msg_len:
    .WORD 18

open_fail_msg:
    .ASCIIZ "OPEN FAIL\r\n"

open_fail_msg_len:
    .WORD 11


; Test program for gettime and brk
TASK_C_START:

    ; ====================================
    ; Fork, Waitpid, and Sleep test
    ; ====================================
    ; This program demonstrates:
    ; 1. fork() - create child process
    ; 2. waitpid() - parent waits for child
    ; 3. sleep() - suspend execution for specified time
    ;
    ; Expected behavior:
    ; - Parent forks a child
    ; - Child sleeps for 2 seconds then exits
    ; - Parent waits for child and prints status
    ; - Both processes print timing information
    ; ====================================

    ; Get current time for timing.
    ; SYS_GETTIME expects R1 = user pointer to struct timeval.
    LI R6 USER_WRITE_BUF
    MOV R1 R6
    SVC SYS_GETTIME
    CMP R1 0
    BLT gettime_error
    LDW R4 [R6 + TIMEVAL_SEC]   ; Store start seconds in R4

    ; Fork a child process
    SVC SYS_FORK

    CMP R1 0
    BEQ child_process_c
    BLT fork_error_c
    MOV R5 R1          ; Parent keeps child PID

parent_process:
    ; this is to test mutex in debug in mutual printing to vy several process to console
    ; Parent process - keep both tasks active so console writes contend
    LI R6 2
pr_1:
    cmp R6 0
    Beq pr_fin
    LI R1 STDOUT_FD
    LI R2 parent_wait_msg
    LI R3 16
    SVC SYS_WRITE
    LI R1 1
    SVC SYS_SLEEP
    sub R6 R6 1
    B   pr_1
pr_fin:
    
    ; Wait for child to exit
    ;MOV R1 R5           ; Child PID from fork
    LI R1 -1            ; wait for any
    LI R2 0             ; No status pointer needed for this test
    SVC SYS_WAITPID

    CMP R1 0
    BLT wait_error_c

    ; Child exited normally
    LI R1 STDOUT_FD
    LI R2 parent_done_msg
    LI R3 13
    SVC SYS_WRITE
    
    ; Print newline
    LI R1 STDOUT_FD
    LI R2 newline
    LI R3 1
    SVC SYS_WRITE
    
    B exit_success

wait_error_c:
    LI R1 STDOUT_FD
    LI R2 wait_error_msg_с
    LI R3 14
    SVC SYS_WRITE
    B exit_failure

child_process_c:
    ; Child process - write in a tight loop so it overlaps with parent

    LI R1 STDOUT_FD
    LI R2 child_start_msg
    LI R3 13
    SVC SYS_WRITE


    ;LI R1 echo_path
    ;LI R2 echo_argv
    ;LI R3 0

    LI R1 cat_path
    LI R2 cat_argv
    LI R3 0

    ;LI R1 ls_path
    ;LI R2 ls_argv
    ;LI R3 0

    SVC SYS_EXECVE
    ; returns if error with execve

    LI R1 STDOUT_FD
    LI R2 exec_failed_msg_c
    LI R3 13
    SVC SYS_WRITE
    
    LI R1 1
    SVC SYS_SLEEP


    ; Child exits with status 42
    ;LI R1 42
    LI R1 0
    SVC SYS_EXIT

sleep_error:
    LI R1 STDOUT_FD
    LI R2 sleep_error_msg
    LI R3 12
    SVC SYS_WRITE
    LI R1 1              ; Exit with error code
    SVC SYS_EXIT

fork_error_c:
    LI R1 STDOUT_FD
    LI R2 fork_error_msg_c
    LI R3 11
    SVC SYS_WRITE
    B exit_failure

gettime_error:
    LI R1 STDOUT_FD
    LI R2 gettime_error_msg
    LI R3 14
    SVC SYS_WRITE
    B exit_failure

exit_success:
    LI R1 0
    SVC SYS_EXIT

exit_failure:
    LI R1 1
    SVC SYS_EXIT

gettime_error_msg:
    .ASCIIZ "GETTIME FAIL\r\n"

parent_wait_msg:
    .ASCIIZ "PARENT WAITING\r\n"

parent_done_msg:
    .ASCIIZ "PARENT DONE\r\n"

wait_error_msg_с:
    .ASCIIZ "WAITPID FAIL\r\n"

child_start_msg:
    .ASCIIZ "CHILD START\r\n"

child_end_msg:
    .ASCIIZ "CHILD DONE\r\n"

sleep_error_msg:
    .ASCIIZ "SLEEP FAIL\r\n"
exec_failed_msg_c:
    .ASCIIZ "EXECV FAIL\r\n"
fork_error_msg_c:
    .ASCIIZ "FORK FAIL\r\n"
;no first slash yet!
;==========
;cat
;==========
echo_path:
    .ASCIIZ "bin/echo"

echo_arg0:
    .ASCIIZ "echo"

echo_arg1:
    .ASCIIZ "Hello from execve!"

echo_arg2:
    .ASCIIZ "second arg!"

echo_argv:
    .WORD echo_path
    .WORD echo_arg1
    .WORD echo_arg2
    .WORD 0

;==========
;cat
;==========
cat_path:
    .ASCIIZ "bin/cat"

cat_arg0:
    .ASCIIZ "cat"

cat_arg1:
    .ASCIIZ "etc/motd"

cat_arg2:
    .ASCIIZ "lib/libc.inc"

cat_argv:
    .WORD 0
    .WORD 0

   ; .WORD cat_path
   ; .WORD cat_arg1
   ; .WORD cat_arg2
    .WORD 0

;==========
;ls
;==========
ls_path:
    .ASCIIZ "bin/ls1"

ls_arg0:
    .ASCIIZ "ls1"

ls_arg1:
    .ASCIIZ "etc/"

ls_arg2:
    .ASCIIZ "lib/"

ls_argv:
    .WORD ls_path
    .WORD ls_arg1
    .WORD ls_arg2
    .WORD 0


;|+================================================================+|
; task_init – PID 1 initial process
;|+================================================================+|
; This is the first user‑space process created by the kernel.
; It acts as a simple init:
;   - fork() a child
;   - child execs /bin/sh (the interactive shell)
;   - parent waits for the shell to exit, then restarts it
;|+================================================================+|
TASK_INIT_START:

    ; print a startup message
    LI R1 STDOUT_FD
    LI R2 init_start_msg
    LI R3 12
    SVC SYS_WRITE

init_loop:
    ; ------------------------------------------------------------
    ; Fork a new child
    ; ------------------------------------------------------------
    SVC SYS_FORK
    CMP R1 0
    BEQ child_process
    BLT fork_error

    ; ------------------------------------------------------------
    ; Parent process: wait for the child to terminate
    ; ------------------------------------------------------------
    MOV R5 R1                ; Save child PID (not strictly needed)
    LI R1 -1                 ; Wait for any child
    LI R2 0                  ; No status pointer needed
    SVC SYS_WAITPID
    CMP R1 0
    BLT wait_error

    ; Child exited normally – restart the shell
    LI R1 STDOUT_FD
    LI R2 restart_msg
    LI R3 14
    SVC SYS_WRITE

    B init_loop              ; Forever

    ; ------------------------------------------------------------
    ; Child process: replace itself with /bin/sh
    ; ------------------------------------------------------------
child_process:
    LI R1 sh_path
    LI R2 sh_argv
    LI R3 0                  ; No environment
    SVC SYS_EXECVE

    ; If execve returns, it failed
    LI R1 STDOUT_FD
    LI R2 exec_failed_msg
    LI R3 13
    SVC SYS_WRITE

    LI R1 1                  ; Exit with error
    SVC SYS_EXIT

    ; ------------------------------------------------------------
    ; Error handlers (print and halt)
    ; ------------------------------------------------------------
fork_error:
    LI R1 STDOUT_FD
    LI R2 fork_error_msg
    LI R3 11
    SVC SYS_WRITE
    LI R1 1
    SVC SYS_EXIT

wait_error:
    LI R1 STDOUT_FD
    LI R2 wait_error_msg
    LI R3 14
    SVC SYS_WRITE
    ; Continue looping even on wait error (maybe child vanished)
    B init_loop

    ; ------------------------------------------------------------
    ; Data section
    ; ------------------------------------------------------------
init_start_msg:
    .ASCIIZ "INIT START\r\n"

restart_msg:
    .ASCIIZ "RESTART SHELL\r\n"

exec_failed_msg:
    .ASCIIZ "EXECVE FAIL\r\n"

fork_error_msg:
    .ASCIIZ "FORK FAIL\r\n"

wait_error_msg:
    .ASCIIZ "WAITPID ERR\r\n"

; Path and argument vector for /bin/sh
; Assumes root filesystem has /bin/sh
sh_path:
    .ASCIIZ "/bin/sh"
; argv[0] is the program name
sh_arg0:
    .ASCIIZ "sh"
; argv[0] = "bin/sh"
; argv[1] = NULL (terminator)
sh_argv:
    .WORD sh_path
    .WORD 0

;==========
ls1_path:
    .ASCIIZ "bin/ls1"

ls1_arg0:
    .ASCIIZ "ls1"

ls1_arg1:
    .ASCIIZ "etc/"

ls1_arg2:
    .ASCIIZ "lib/"

ls1_argv:
    .WORD ls1_path
    .WORD ls1_arg1
    .WORD ls1_arg2
    .WORD 0

#include "tarfs_generated.inc"
