import contextlib
from io import StringIO
from pathlib import Path
import unittest

from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


PROJECT_ROOT = Path(__file__).resolve().parents[1]
USER_BUFFER = 0x50000
PAGE_TABLE = 0x610000
TRAPFRAME = 0x700000
USER_PTE_FLAGS = 0x1B


def write_u32(cpu, address, value):
    cpu.physical_memory[address:address + 4] = (
        value & 0xFFFFFFFF
    ).to_bytes(4, "little")


def read_u32(cpu, address):
    return int.from_bytes(cpu.physical_memory[address:address + 4], "little")


def assemble(source_path, include_root):
    processed = Preprocessor(include_root).process(
        source_path.read_text(encoding="utf-8").splitlines()
    )
    assembler = Assembler()
    with contextlib.redirect_stdout(StringIO()):
        assembler.build(processed, write_output=False)
    return assembler


class PsSyscallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.kernel = assemble(PROJECT_ROOT / "kernelshed.asm", PROJECT_ROOT)
        source = PROJECT_ROOT / "tarfs" / "bin" / "ps.asm"
        cls.ps = assemble(source, source.parent)

    def make_cpu(self, buffer=USER_BUFFER, capacity=16):
        assembler = self.kernel
        symbols = {**assembler.consts, **assembler.labels}
        cpu = CPU()
        cpu.physical_memory[:len(assembler.memory)] = bytes(assembler.memory)

        task_size = symbols["TASK_SIZE"]
        tasks = symbols["TASKS"]
        for index in range(symbols["MAX_TASKS"]):
            task = tasks + index * task_size
            write_u32(cpu, task + symbols["TASK_STATE"], symbols["TASK_DEAD"])

        processes = (
            (0, symbols["TASK_RUNNING"], 0),
            (1, symbols["TASK_RUNNING"], 1),
            (2, symbols["TASK_SLEEPING"], 42),
            (3, symbols["TASK_ZOMBIE"], 77),
            (4, symbols["TASK_DEAD"], 88),
            (5, symbols["TASK_READY"], 7),
        )
        for index, state, pid in processes:
            task = tasks + index * task_size
            write_u32(cpu, task + symbols["TASK_STATE"], state)
            write_u32(cpu, task + symbols["TASK_PID"], pid)

        current_task = tasks + task_size
        write_u32(cpu, symbols["CURRENT_TASK"], 1)
        write_u32(cpu, current_task + symbols["TASK_PTBR"], PAGE_TABLE)
        write_u32(
            cpu,
            PAGE_TABLE + (USER_BUFFER >> 12) * 4,
            USER_PTE_FLAGS,
        )
        write_u32(cpu, TRAPFRAME + symbols["TF_R1"], buffer)
        write_u32(cpu, TRAPFRAME + symbols["TF_R2"], capacity)
        cpu.set_sp(TRAPFRAME)
        cpu.breakpoints.add(symbols["TRAP_RESTORE"])
        cpu.quiet = True
        cpu.run(
            start=symbols["SYSCALL_GETPROCS"],
            max_steps=100_000,
        )
        self.assertEqual(
            cpu.stop_reason,
            ("breakpoint", symbols["TRAP_RESTORE"]),
        )
        return cpu, symbols

    def test_lists_active_non_idle_pids_and_excludes_dead_and_zombie_tasks(self):
        cpu, symbols = self.make_cpu()

        self.assertEqual(read_u32(cpu, TRAPFRAME + symbols["TF_R1"]), 3)
        self.assertEqual(
            [
                read_u32(cpu, USER_BUFFER + index * 4)
                for index in range(3)
            ],
            [1, 42, 7],
        )

    def test_zero_capacity_counts_without_writing_and_small_buffer_truncates(self):
        cpu, symbols = self.make_cpu(buffer=0, capacity=0)
        self.assertEqual(read_u32(cpu, TRAPFRAME + symbols["TF_R1"]), 3)

        cpu, symbols = self.make_cpu(capacity=2)
        self.assertEqual(read_u32(cpu, TRAPFRAME + symbols["TF_R1"]), 3)
        self.assertEqual(
            [read_u32(cpu, USER_BUFFER + index * 4) for index in range(2)],
            [1, 42],
        )

    def test_rejects_invalid_capacity_and_unwritable_user_buffer(self):
        cpu, symbols = self.make_cpu(capacity=17)
        self.assertEqual(
            read_u32(cpu, TRAPFRAME + symbols["TF_R1"]),
            -22 & 0xFFFFFFFF,
        )

        cpu, symbols = self.make_cpu(buffer=0x60000, capacity=1)
        self.assertEqual(
            read_u32(cpu, TRAPFRAME + symbols["TF_R1"]),
            -14 & 0xFFFFFFFF,
        )

    def test_ps_assembly_fits_page_and_uses_getprocs_syscall(self):
        self.assertIn("_START", self.ps.labels)
        self.assertIn("PS_LOOP", self.ps.labels)
        self.assertIn("SVC SYS_GETPROCS", self.ps.listing_text())
        self.assertLessEqual(self.ps.pc - 0x43000, 4096)

    def test_ps_formats_process_ids_as_decimal_text(self):
        labels = self.ps.labels
        for pid, expected in ((1, b"1\n"), (42, b"42\n"), (65535, b"65535\n")):
            with self.subTest(pid=pid):
                cpu = CPU()
                cpu.physical_memory[:len(self.ps.memory)] = bytes(self.ps.memory)
                buffer = 0x50000
                cpu.set_sp(buffer)
                cpu.setr(4, 10)
                cpu.setr(5, pid)
                cpu.setr(6, buffer + 74)
                cpu.breakpoints.add(labels["PS_WRITE"])
                cpu.quiet = True
                cpu.run(
                    start=labels["PS_CONVERT_PID"],
                    max_steps=1_000,
                )

                self.assertEqual(
                    cpu.stop_reason,
                    ("breakpoint", labels["PS_WRITE"]),
                )
                output_address = cpu.r(1)
                output_length = cpu.r(2)
                self.assertEqual(
                    bytes(
                        cpu.physical_memory[
                            output_address:output_address + output_length
                        ]
                    ),
                    expected,
                )


if __name__ == "__main__":
    unittest.main()
