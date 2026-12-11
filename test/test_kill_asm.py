import contextlib
from io import StringIO
from pathlib import Path
import unittest

from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


PROJECT_ROOT = Path(__file__).resolve().parents[1]
STACK = 0x50000
ARGUMENTS = 0x51000
OPTION = 0x52000
PID_TEXT = 0x52010


def write_u32(cpu, address, value):
    cpu.physical_memory[address:address + 4] = (
        value & 0xFFFFFFFF
    ).to_bytes(4, "little")


class KillAssemblyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = PROJECT_ROOT / "tarfs" / "bin" / "kill.asm"
        processed = Preprocessor(source.parent).process(
            source.read_text(encoding="utf-8").splitlines()
        )
        cls.assembler = Assembler()
        with contextlib.redirect_stdout(StringIO()):
            cls.assembler.build(processed, write_output=False)

    def run_kill(self, option, pid_text, argc=3):
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        option_bytes = option.encode("ascii") + b"\0"
        pid_bytes = pid_text.encode("ascii") + b"\0"
        cpu.physical_memory[OPTION:OPTION + len(option_bytes)] = option_bytes
        cpu.physical_memory[PID_TEXT:PID_TEXT + len(pid_bytes)] = pid_bytes
        write_u32(cpu, STACK, argc)
        write_u32(cpu, STACK + 4, 0)
        write_u32(cpu, STACK + 8, OPTION)
        write_u32(cpu, STACK + 12, PID_TEXT)
        cpu.set_sp(STACK)
        cpu.quiet = True
        return cpu

    def run_to_label(self, cpu, label):
        address = self.assembler.labels[label]
        cpu.breakpoints.add(address)
        cpu.run(
            start=self.assembler.labels["_START"],
            max_steps=10_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", address))

    def test_valid_decimal_pid_is_passed_to_sigkill_syscall(self):
        for text, expected_pid in (
            ("1", 1),
            ("42", 42),
            ("2147483647", 2147483647),
        ):
            with self.subTest(pid=text):
                cpu = self.run_kill("-9", text)
                self.run_to_label(cpu, "KILL_SEND")
                self.assertEqual(cpu.r(1), expected_pid)
                self.assertEqual(cpu.r(2), 9)

    def test_invalid_syntax_and_pid_values_show_usage(self):
        for option, pid_text, argc in (
            ("-15", "42", 3),
            ("-9", "", 3),
            ("-9", "0", 3),
            ("-9", "-1", 3),
            ("-9", "4x", 3),
            ("-9", "2147483648", 3),
            ("-9", "42", 2),
        ):
            with self.subTest(option=option, pid=pid_text, argc=argc):
                cpu = self.run_kill(option, pid_text, argc)
                self.run_to_label(cpu, "KILL_USAGE")

    def test_program_fits_single_executable_page(self):
        self.assertLessEqual(self.assembler.pc - 0x43000, 4096)


if __name__ == "__main__":
    unittest.main()
