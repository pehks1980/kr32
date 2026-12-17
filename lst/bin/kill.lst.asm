.org 0x00043000

;==============================================================================
; kill - Send SIGKILL to one process
; Usage: kill -9 PID
;==============================================================================
.EQU SYS_EXIT,  1
.EQU SYS_WRITE, 4
.EQU SYS_KILL,  21
.EQU STDOUT_FD, 1

_start:
    ; execve places argc followed by the argv pointer array on the stack.
0x00043000       LDW R8 [SP]
0x00043004       CMP R8 3
0x00043008       BNE kill_usage

    ; Accept only the supported command form: kill -9 PID.
0x00043010       LDW R9 [SP + 8]
0x00043014       LDB R6 [R9]
0x00043018       CMP R6 45       ; '-'
0x0004301C       BNE kill_usage
0x00043024       LDB R6 [R9 + 1]
0x00043028       CMP R6 57       ; '9'
0x0004302C       BNE kill_usage
0x00043034       LDB R6 [R9 + 2]
0x00043038       CMP R6 0
0x0004303C       BNE kill_usage

0x00043044       LDW R10 [SP + 12]
0x00043048       MOV R11 R10
0x0004304C       LI R8 0
0x00043054       LI R4 10
0x0004305C       LI R5 214748364

kill_parse_pid:
0x00043064       LDB R6 [R11]
0x00043068       CMP R6 0
0x0004306C       BEQ kill_pid_parsed
0x00043074       CMP R6 48
0x00043078       BLT kill_usage
0x00043080       CMP R6 57
0x00043084       BGT kill_usage
0x0004308C       SUB R6 R6 48

    ; Reject values that would overflow a signed 32-bit PID.
0x00043090       CMP R8 R5
0x00043094       BGT kill_usage
0x0004309C       BNE kill_accumulate
0x000430A4       LI R7 7
0x000430AC       CMP R6 R7
0x000430B0       BGT kill_usage

kill_accumulate:
0x000430B8       MUL R8 R8 R4
0x000430BC       ADD R8 R8 R6
0x000430C0       ADD R11 R11 1
0x000430C4       B kill_parse_pid

kill_pid_parsed:
0x000430CC       CMP R8 0
0x000430D0       BEQ kill_usage

0x000430D8       MOV R1 R8
0x000430DC       LI R2 9
kill_send:
0x000430E4       SVC SYS_KILL
0x000430E8       CMP R1 0
0x000430EC       BLT kill_failed
0x000430F4       LI R1 0
0x000430FC       B kill_exit

kill_failed:
0x00043104       LI R2 -2
0x0004310C       CMP R1 R2
0x00043110       BEQ kill_no_process
0x00043118       LI R2 -13
0x00043120       CMP R1 R2
0x00043124       BEQ kill_denied

0x0004312C       LI R1 kill_error_message
0x00043134       LI R2 kill_error_message_end
0x0004313C       SUB R2 R2 R1
0x00043140       SUB R2 R2 1
0x00043144       BL kill_write
0x0004314C       LI R1 1
0x00043154       B kill_exit

kill_no_process:
0x0004315C       LI R1 kill_no_process_message
0x00043164       LI R2 kill_no_process_message_end
0x0004316C       SUB R2 R2 R1
0x00043170       SUB R2 R2 1
0x00043174       BL kill_write
0x0004317C       LI R1 1
0x00043184       B kill_exit

kill_denied:
0x0004318C       LI R1 kill_denied_message
0x00043194       LI R2 kill_denied_message_end
0x0004319C       SUB R2 R2 R1
0x000431A0       SUB R2 R2 1
0x000431A4       BL kill_write
0x000431AC       LI R1 1
0x000431B4       B kill_exit

kill_usage:
0x000431BC       LI R1 kill_usage_message
0x000431C4       LI R2 kill_usage_message_end
0x000431CC       SUB R2 R2 R1
0x000431D0       SUB R2 R2 1
0x000431D4       BL kill_write
0x000431DC       LI R1 2

kill_exit:
0x000431E4       SVC SYS_EXIT

; Write R2 bytes from the buffer at R1 to stdout.
kill_write:
0x000431E8       MOV R3 R2
0x000431EC       MOV R2 R1
0x000431F0       LI R1 STDOUT_FD
0x000431F8       SVC SYS_WRITE
0x000431FC       RET

kill_usage_message:
    .ASCIIZ "usage: kill -9 PID\n"
kill_usage_message_end:

kill_no_process_message:
    .ASCIIZ "kill: no such process\n"
kill_no_process_message_end:

kill_denied_message:
    .ASCIIZ "kill: permission denied\n"
kill_denied_message_end:

kill_error_message:
    .ASCIIZ "kill: operation failed\n"
kill_error_message_end:
