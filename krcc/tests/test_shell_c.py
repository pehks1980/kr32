import struct
import unittest
from pathlib import Path

import sys

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer
from source_preprocessor import preprocess_source
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


PROJECT_ROOT = Path(__file__).resolve().parent.parent
SHELL_SOURCE = Path(__file__).resolve().parent / "examples" / "shell.c"


class CShellTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = SHELL_SOURCE.read_text(encoding="utf-8")
        source = preprocess_source(source, SHELL_SOURCE)
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
        ast = SemanticAnalyzer().analyze(ast)
        ast = StorageLayout().layout(ast)
        assembly = CodeGenerator().generate(ast)
        expanded = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())
        cls.assembler = Assembler()
        cls.assembler.build(expanded, write_output=False)

    def run_function(self, name, arguments):
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        for index, value in enumerate(arguments, start=1):
            cpu.reg[index] = value
        halt_address = 0x100
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels[name.upper()],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        return cpu

    def read_c_string(self, cpu, address):
        end = cpu.physical_memory.index(0, address)
        return bytes(cpu.physical_memory[address:end]).decode("latin-1")

    def test_normalize_input_removes_newlines_and_applies_backspace(self):
        buffer_address = 0x50000
        source = b"abX\x08c\r\nY\x7fZ"
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[
            buffer_address:buffer_address + len(source)
        ] = source

        halt_address = 0x100
        cpu.reg[1] = buffer_address
        cpu.reg[2] = len(source)
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["NORMALIZE_INPUT"],
            max_steps=100_000,
        )

        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        self.assertEqual(self.read_c_string(cpu, buffer_address), "abcZ")

    def test_parse_command_handles_quotes_and_escapes(self):
        line_address = 0x50000
        arguments_address = 0x51000
        source = (
            b'/bin/echo "hello world" \'two words\' '
            b'a\\ b x\\n y\\q\0'
        )
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[
            line_address:line_address + len(source)
        ] = source

        halt_address = 0x100
        cpu.reg[1] = line_address
        cpu.reg[2] = arguments_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["PARSE_COMMAND"],
            max_steps=100_000,
        )

        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        parsed_arguments = []
        for index in range(9):
            pointer = struct.unpack_from(
                "<I",
                cpu.physical_memory,
                arguments_address + index * 4,
            )[0]
            if pointer == 0:
                break
            parsed_arguments.append(self.read_c_string(cpu, pointer))

        self.assertEqual(
            parsed_arguments,
            ["/bin/echo", "hello world", "two words", "a b", "x\n", "yq"],
        )

    def test_quit_command_matches_exact_word(self):
        command_address = 0x50000
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[command_address:command_address + 8] = (
            b"quit\0x\0\0"
        )

        halt_address = 0x100
        cpu.reg[1] = command_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["IS_QUIT"],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        self.assertEqual(cpu.reg[1], 1)

        cpu = self.run_function("is_quit", [command_address + 5])
        self.assertEqual(cpu.reg[1], 0)


if __name__ == "__main__":
    unittest.main()
