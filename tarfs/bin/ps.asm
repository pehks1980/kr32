.org 0x00043000

;==============================================================================
; ps - List active process IDs
;==============================================================================
.EQU SYS_EXIT,     1
.EQU SYS_WRITE,    4
.EQU SYS_GETPROCS, 22
.EQU STDOUT_FD,    1
.EQU MAX_TASKS,    16

_start:
    ; Reserve 16 PID slots (64 bytes) plus a 16-byte decimal output buffer.
    LI R3 80
    SUB SP SP R3
    MOV R8 SP                 ; R8 points to the PID array.

    ; getprocs fills the array and returns the total number of active PIDs.
    MOV R1 R8
    LI R2 MAX_TASKS
    SVC SYS_GETPROCS
    CMP R1 0
    BLT ps_error
    MOV R9 R1

    LI R1 ps_header
    LI R2 4
    BL ps_write
    LI R10 0

ps_loop:
    ; Stop after printing every PID returned by getprocs.
    CMP R10 R9
    BGE ps_done

    ; Load the next PID from the array.
    MOV R2 R10
    SHL R2 R2 2
    ADD R2 R8 R2
    LDW R5 [R2]

    ; Convert the PID to decimal, writing digits from right to left.
    LI R6 74
    ADD R6 SP R6
    LI R4 10
ps_convert_pid:
    MOD R3 R5 R4
    ADD R3 R3 48
    STB R3 [R6]
    SUB R6 R6 1
    DIV R5 R5 R4
    CMP R5 0
    BNE ps_convert_pid
    ADD R6 R6 1

    ; Append a newline and write the digits plus newline to stdout.
    LI R3 10
    STB R3 [SP + 75]
    MOV R1 R6
    LI R2 76
    ADD R2 SP R2
    SUB R2 R2 R6
    BL ps_write

    ADD R10 R10 1
    B ps_loop

ps_error:
    ; getprocs failed; report it and return a nonzero exit status.
    LI R1 ps_error_message
    LI R2 ps_error_message_end
    SUB R2 R2 R1
    SUB R2 R2 1
    BL ps_write
    LI R1 1
    B ps_exit

ps_done:
    LI R1 0

ps_exit:
    ; Release the local buffers before exiting with the selected status.
    LI R2 80
    ADD SP SP R2
    SVC SYS_EXIT

; Write R2 bytes from the buffer at R1 to stdout.
ps_write:
    MOV R3 R2
    MOV R2 R1
    LI R1 STDOUT_FD
    SVC SYS_WRITE
    RET

ps_header:
    .ASCIIZ "PID\n"

ps_error_message:
    .ASCIIZ "ps: process list unavailable\n"
ps_error_message_end:
