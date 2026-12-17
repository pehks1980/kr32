import contextlib
from io import StringIO
from pathlib import Path
import unittest

from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


PROJECT_ROOT = Path(__file__).resolve().parents[1]

# 
def write_u32(cpu, address, value):
    cpu.physical_memory[address:address + 4] = (
        value & 0xFFFFFFFF
    ).to_bytes(4, "little")


def read_u32(cpu, address):
    return int.from_bytes(cpu.physical_memory[address:address + 4], "little")


def build_kernel():
    source = PROJECT_ROOT / "kernelshed.asm"
    processed = Preprocessor(source.parent).process(
        source.read_text(encoding="utf-8").splitlines()
    )
    assembler = Assembler()
    with contextlib.redirect_stdout(StringIO()):
        assembler.build(processed, write_output=False)
    return assembler


def make_cpu(assembler, pid, signal_number, current_index=0, stop_at="TRAP_RESTORE"):
    cpu = CPU()
    cpu.physical_memory[:len(assembler.memory)] = bytes(assembler.memory)

    labels = {**assembler.consts, **assembler.labels}
    task_size = labels["TASK_SIZE"]
    tasks = labels["TASKS"]
    parent = tasks
    target_index = 2
    target = tasks + target_index * task_size
    wait_queue = 0x70000
    stack = 0x50000

    write_u32(cpu, labels["CURRENT_TASK"], current_index)
    write_u32(cpu, parent + labels["TASK_STATE"], labels["TASK_SLEEPING"])
    write_u32(cpu, parent + labels["TASK_PID"], 1)
    write_u32(cpu, parent + labels["TASK_PPID"], 0)
    write_u32(cpu, parent + labels["TASK_WAIT"], labels["WAIT_CHILD"])
    write_u32(cpu, parent + labels["TASK_WAIT_CHILD"], 42)
    write_u32(cpu, parent + labels["TASK_WAITQ_PTR"], labels["CHILD_WAITQ"])
    target_state = (
        labels["TASK_RUNNING"]
        if current_index == target_index
        else labels["TASK_SLEEPING"]
    )
    write_u32(cpu, target + labels["TASK_STATE"], target_state)
    write_u32(cpu, target + labels["TASK_PID"], 42)
    write_u32(cpu, target + labels["TASK_PPID"], 1)
    if target_state == labels["TASK_SLEEPING"]:
        write_u32(cpu, target + labels["TASK_WAIT"], labels["WAIT_PIPE_READ"])
        write_u32(cpu, target + labels["TASK_WAITQ_PTR"], wait_queue)
        write_u32(cpu, wait_queue + labels["WQ_MASK"], 1 << target_index)
    write_u32(cpu, labels["CHILD_WAITQ"] + labels["WQ_MASK"], 1)

    write_u32(cpu, stack + labels["TF_R1"], pid)
    write_u32(cpu, stack + labels["TF_R2"], signal_number)
    cpu.set_sp(stack)
    cpu.breakpoints.add(labels[stop_at])
    cpu.quiet = True
    cpu.run(
        start=labels["SYSCALL_KILL"],
        max_steps=100_000,
    )
    if cpu.stop_reason != ("breakpoint", labels[stop_at]):
        raise AssertionError(f"unexpected stop reason: {cpu.stop_reason!r}")
    return cpu, parent, target, wait_queue, stack


class KillSyscallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.assembler = build_kernel()

    def test_sigkill_terminates_and_wakes_parent_of_blocked_target(self):
        cpu, parent, target, wait_queue, stack = make_cpu(
            self.assembler,
            42,
            9,
        )
        labels = {**self.assembler.consts, **self.assembler.labels}

        self.assertEqual(read_u32(cpu, stack + labels["TF_R1"]), 0)
        self.assertEqual(
            read_u32(cpu, target + labels["TASK_STATE"]),
            labels["TASK_ZOMBIE"],
        )
        self.assertEqual(read_u32(cpu, target + labels["TASK_EXIT_CODE"]), 137)
        self.assertEqual(read_u32(cpu, wait_queue + labels["WQ_MASK"]), 0)
        self.assertEqual(read_u32(cpu, target + labels["TASK_WAITQ_PTR"]), 0)
        self.assertEqual(
            read_u32(cpu, parent + labels["TASK_STATE"]),
            labels["TASK_READY"],
        )
        self.assertEqual(read_u32(cpu, parent + labels["TASK_WAITQ_PTR"]), 0)
        self.assertEqual(
            read_u32(cpu, labels["CHILD_WAITQ"] + labels["WQ_MASK"]),
            0,
        )

    def test_self_sigkill_schedules_away_without_trap_return(self):
        cpu, _, target, _, _ = make_cpu(
            self.assembler,
            42,
            9,
            current_index=2,
            stop_at="SCHEDULE_AND_SWITCH",
        )
        labels = {**self.assembler.consts, **self.assembler.labels}

        self.assertEqual(
            read_u32(cpu, target + labels["TASK_STATE"]),
            labels["TASK_ZOMBIE"],
        )
        self.assertEqual(read_u32(cpu, target + labels["TASK_EXIT_CODE"]), 137)

    def test_signal_zero_checks_pid_without_terminating(self):
        cpu, _, target, _, stack = make_cpu(self.assembler, 42, 0)
        labels = {**self.assembler.consts, **self.assembler.labels}

        self.assertEqual(read_u32(cpu, stack + labels["TF_R1"]), 0)
        self.assertEqual(
            read_u32(cpu, target + labels["TASK_STATE"]),
            labels["TASK_SLEEPING"],
        )

    def test_sigkill_cannot_terminate_pid_one(self):
        cpu, parent, _, _, stack = make_cpu(self.assembler, 1, 9)
        labels = {**self.assembler.consts, **self.assembler.labels}

        self.assertEqual(
            read_u32(cpu, stack + labels["TF_R1"]),
            -13 & 0xFFFFFFFF,
        )
        self.assertEqual(
            read_u32(cpu, parent + labels["TASK_STATE"]),
            labels["TASK_SLEEPING"],
        )

    def test_unsupported_signal_and_missing_pid_return_errors(self):
        invalid_pid_cpu, _, _, _, invalid_pid_stack = make_cpu(
            self.assembler,
            0,
            9,
        )
        labels = {**self.assembler.consts, **self.assembler.labels}
        self.assertEqual(
            read_u32(invalid_pid_cpu, invalid_pid_stack + labels["TF_R1"]),
            -22 & 0xFFFFFFFF,
        )

        invalid_cpu, _, invalid_target, _, invalid_stack = make_cpu(
            self.assembler,
            42,
            15,
        )
        self.assertEqual(
            read_u32(invalid_cpu, invalid_stack + labels["TF_R1"]),
            -22 & 0xFFFFFFFF,
        )
        self.assertEqual(
            read_u32(invalid_cpu, invalid_target + labels["TASK_STATE"]),
            labels["TASK_SLEEPING"],
        )

        missing_cpu, _, _, _, missing_stack = make_cpu(
            self.assembler,
            999,
            9,
        )
        self.assertEqual(
            read_u32(missing_cpu, missing_stack + labels["TF_R1"]),
            -2 & 0xFFFFFFFF,
        )


if __name__ == "__main__":
    unittest.main()
