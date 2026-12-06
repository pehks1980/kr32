import contextlib
import io
import unittest
from pathlib import Path

from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


ROOT = Path(__file__).resolve().parents[1]
SHELL_SOURCE = ROOT / "tarfs" / "bin" / "sh.asm"


class LibcStrcmpTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = SHELL_SOURCE.read_text(encoding="utf-8")
        processed = Preprocessor(SHELL_SOURCE.parent).process(source.splitlines())
        cls.assembler = Assembler()
        with contextlib.redirect_stdout(io.StringIO()):
            cls.assembler.build(processed, write_output=False)

    def compare(self, left, right):
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )

        left_address = 0x60000
        right_address = 0x60100
        cpu.physical_memory[left_address:left_address + len(left)] = left
        cpu.physical_memory[right_address:right_address + len(right)] = right

        halt_address = 0x100
        cpu.reg[1] = left_address
        cpu.reg[2] = right_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["STRCMP"],
            max_steps=10_000,
        )

        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        result = cpu.reg[1]
        if result >= 0x80000000:
            result -= 0x100000000
        return result

    def test_equal_strings_return_zero(self):
        self.assertEqual(self.compare(b"same\0", b"same\0"), 0)

    def test_different_strings_return_ordering_sign(self):
        self.assertLess(self.compare(b"abc\0", b"abd\0"), 0)
        self.assertGreater(self.compare(b"abd\0", b"abc\0"), 0)

    def test_string_bytes_are_compared_as_unsigned(self):
        self.assertGreater(self.compare(b"\x80\0", b"\x7f\0"), 0)
        self.assertLess(self.compare(b"\x7f\0", b"\x80\0"), 0)


if __name__ == "__main__":
    unittest.main()
