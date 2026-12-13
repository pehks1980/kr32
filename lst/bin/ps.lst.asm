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
0x00043000       LI R3 80
0x00043008       SUB SP SP R3
0x0004300C       MOV R8 SP                 ; R8 points to the PID array.

    ; getprocs fills the array and returns the total number of active PIDs.
0x00043010       MOV R1 R8
0x00043014       LI R2 MAX_TASKS
0x0004301C       SVC SYS_GETPROCS
0x00043020       CMP R1 0
0x00043024       BLT ps_error
0x0004302C       MOV R9 R1

0x00043030       LI R1 ps_header
0x00043038       LI R2 4
0x00043040       BL ps_write
0x00043048       LI R10 0

ps_loop:
    ; Stop after printing every PID returned by getprocs.
0x00043050       CMP R10 R9
0x00043054       BGE ps_done

    ; Load the next PID from the array.
0x0004305C       MOV R2 R10
0x00043060       SHL R2 R2 2
0x00043064       ADD R2 R8 R2
0x00043068       LDW R5 [R2]

    ; Convert the PID to decimal, writing digits from right to left.
0x0004306C       LI R6 74
0x00043074       ADD R6 SP R6
0x00043078       LI R4 10
ps_convert_pid:
0x00043080       MOD R3 R5 R4
0x00043084       ADD R3 R3 48
0x00043088       STB R3 [R6]
0x0004308C       SUB R6 R6 1
0x00043090       DIV R5 R5 R4
0x00043094       CMP R5 0
0x00043098       BNE ps_convert_pid
0x000430A0       ADD R6 R6 1

    ; Append a newline and write the digits plus newline to stdout.
0x000430A4       LI R3 10
0x000430AC       STB R3 [SP + 75]
0x000430B0       MOV R1 R6
0x000430B4       LI R2 76
0x000430BC       ADD R2 SP R2
0x000430C0       SUB R2 R2 R6
0x000430C4       BL ps_write

0x000430CC       ADD R10 R10 1
0x000430D0       B ps_loop

ps_error:
    ; getprocs failed; report it and return a nonzero exit status.
0x000430D8       LI R1 ps_error_message
0x000430E0       LI R2 ps_error_message_end
0x000430E8       SUB R2 R2 R1
0x000430EC       SUB R2 R2 1
0x000430F0       BL ps_write
0x000430F8       LI R1 1
0x00043100       B ps_exit

ps_done:
0x00043108       LI R1 0

ps_exit:
    ; Release the local buffers before exiting with the selected status.
0x00043110       LI R2 80
0x00043118       ADD SP SP R2
0x0004311C       SVC SYS_EXIT

; Write R2 bytes from the buffer at R1 to stdout.
ps_write:
0x00043120       MOV R3 R2
0x00043124       MOV R2 R1
0x00043128       LI R1 STDOUT_FD
0x00043130       SVC SYS_WRITE
0x00043134       RET

ps_header:
    .ASCIIZ "PID\n"

ps_error_message:
    .ASCIIZ "ps: process list unavailable\n"
ps_error_message_end:
