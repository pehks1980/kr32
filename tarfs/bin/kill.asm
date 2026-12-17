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
    LDW R8 [SP]
    CMP R8 3
    BNE kill_usage

    ; Accept only the supported command form: kill -9 PID.
    LDW R9 [SP + 8]
    LDB R6 [R9]
    CMP R6 45       ; '-'
    BNE kill_usage
    LDB R6 [R9 + 1]
    CMP R6 57       ; '9'
    BNE kill_usage
    LDB R6 [R9 + 2]
    CMP R6 0
    BNE kill_usage

    LDW R10 [SP + 12]
    MOV R11 R10
    LI R8 0
    LI R4 10
    LI R5 214748364

kill_parse_pid:
    LDB R6 [R11]
    CMP R6 0
    BEQ kill_pid_parsed
    CMP R6 48
    BLT kill_usage
    CMP R6 57
    BGT kill_usage
    SUB R6 R6 48

    ; Reject values that would overflow a signed 32-bit PID.
    CMP R8 R5
    BGT kill_usage
    BNE kill_accumulate
    LI R7 7
    CMP R6 R7
    BGT kill_usage

kill_accumulate:
    MUL R8 R8 R4
    ADD R8 R8 R6
    ADD R11 R11 1
    B kill_parse_pid

kill_pid_parsed:
    CMP R8 0
    BEQ kill_usage

    MOV R1 R8
    LI R2 9
kill_send:
    SVC SYS_KILL
    CMP R1 0
    BLT kill_failed
    LI R1 0
    B kill_exit

kill_failed:
    LI R2 -2
    CMP R1 R2
    BEQ kill_no_process
    LI R2 -13
    CMP R1 R2
    BEQ kill_denied

    LI R1 kill_error_message
    LI R2 kill_error_message_end
    SUB R2 R2 R1
    SUB R2 R2 1
    BL kill_write
    LI R1 1
    B kill_exit

kill_no_process:
    LI R1 kill_no_process_message
    LI R2 kill_no_process_message_end
    SUB R2 R2 R1
    SUB R2 R2 1
    BL kill_write
    LI R1 1
    B kill_exit

kill_denied:
    LI R1 kill_denied_message
    LI R2 kill_denied_message_end
    SUB R2 R2 R1
    SUB R2 R2 1
    BL kill_write
    LI R1 1
    B kill_exit

kill_usage:
    LI R1 kill_usage_message
    LI R2 kill_usage_message_end
    SUB R2 R2 R1
    SUB R2 R2 1
    BL kill_write
    LI R1 2

kill_exit:
    SVC SYS_EXIT

; Write R2 bytes from the buffer at R1 to stdout.
kill_write:
    MOV R3 R2
    MOV R2 R1
    LI R1 STDOUT_FD
    SVC SYS_WRITE
    RET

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
