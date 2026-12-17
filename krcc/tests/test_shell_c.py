import struct
import unittest
from pathlib import Path

import sys

PROJECT_ROOT = Path(__file__).resolve().parents[2]
KRCC_ROOT = PROJECT_ROOT / "krcc"
sys.path.insert(0, str(KRCC_ROOT))
sys.path.insert(0, str(PROJECT_ROOT))

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer
from source_preprocessor import preprocess_source
from krlink import link_assembly
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


SHELL_SOURCE = KRCC_ROOT / "examples" / "shell.c"
SHELL1_SOURCE = KRCC_ROOT / "examples" / "shell1.c"
SHELL2_SOURCE = KRCC_ROOT / "examples" / "shell2.c"
SHELL3_SOURCE = KRCC_ROOT / "examples" / "shell3.c"


def compile_shell(source_path):
    source = source_path.read_text(encoding="utf-8")
    source = preprocess_source(source, source_path)
    ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
    ast = SemanticAnalyzer().analyze(ast)
    ast = StorageLayout().layout(ast)
    assembly = CodeGenerator().generate(ast)
    assembly = link_assembly(assembly)
    expanded = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())
    assembler = Assembler()
    assembler.build(expanded, write_output=False)
    return assembler


class CShellTestHarness(unittest.TestCase):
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


class CShellTests(CShellTestHarness):
    @classmethod
    def setUpClass(cls):
        cls.assembler = compile_shell(SHELL_SOURCE)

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


class CShell1Tests(CShellTestHarness):
    @classmethod
    def setUpClass(cls):
        cls.assembler = compile_shell(SHELL1_SOURCE)

    def parse_pipeline(self, command):
        line_address = 0x50000
        left_arguments_address = 0x51000
        right_arguments_address = 0x52000
        source = command.encode("latin-1") + b"\0"
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[
            line_address:line_address + len(source)
        ] = source

        halt_address = 0x100
        cpu.reg[1] = line_address
        cpu.reg[2] = left_arguments_address
        cpu.reg[3] = right_arguments_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["PARSE_PIPELINE"],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        return (
            cpu,
            cpu.reg[1],
            left_arguments_address,
            right_arguments_address,
        )

    def read_arguments(self, cpu, address):
        arguments = []
        for index in range(9):
            pointer = struct.unpack_from(
                "<I",
                cpu.physical_memory,
                address + index * 4,
            )[0]
            if pointer == 0:
                break
            arguments.append(self.read_c_string(cpu, pointer))
        return arguments

    def test_pipeline_splits_commands_and_preserves_quoted_pipe(self):
        cpu, result, left_address, right_address = self.parse_pipeline(
            '/bin/echo "a|b" | /bin/cat'
        )

        self.assertEqual(result, 1)
        self.assertEqual(
            self.read_arguments(cpu, left_address),
            ["/bin/echo", "a|b"],
        )
        self.assertEqual(
            self.read_arguments(cpu, right_address),
            ["/bin/cat"],
        )

    def test_pipeline_rejects_redirection_multiple_or_empty_stages(self):
        for command in (
            "/bin/echo > output.txt",
            "/bin/cat < input.txt",
            "/bin/echo a | /bin/cat | /bin/echo",
            "/bin/echo | ",
            " | /bin/cat",
        ):
            with self.subTest(command=command):
                _, result, _, _ = self.parse_pipeline(command)
                self.assertEqual(result, 0xFFFFFFFF)

    def test_escaped_pipe_is_not_a_pipeline_operator(self):
        _, result, _, _ = self.parse_pipeline(r"/bin/echo a\|b")
        self.assertEqual(result, 0)

    def test_pipeline_uses_pipe_dup2_and_execve(self):
        listing = self.assembler.listing_text()

        self.assertIn("BL sys_pipe", listing)
        self.assertIn("BL dup2", listing)
        self.assertIn("BL execve", listing)


class CShell2Tests(CShellTestHarness):
    @classmethod
    def setUpClass(cls):
        cls.assembler = compile_shell(SHELL2_SOURCE)

    def read_arguments(self, cpu, address):
        arguments = []
        for index in range(9):
            pointer = struct.unpack_from(
                "<I",
                cpu.physical_memory,
                address + index * 4,
            )[0]
            if pointer == 0:
                break
            arguments.append(self.read_c_string(cpu, pointer))
        return arguments

    def parse_redirection(self, command):
        line_address = 0x50000
        arguments_address = 0x51000
        redirect_path_address = 0x52000
        append_address = 0x52004
        source = command.encode("latin-1") + b"\0"
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[
            line_address:line_address + len(source)
        ] = source

        halt_address = 0x100
        cpu.reg[1] = line_address
        cpu.reg[2] = redirect_path_address
        cpu.reg[3] = append_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["PARSE_REDIRECTION"],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        result = cpu.reg[1]
        arguments = []
        if result == 1:
            cpu.reg[1] = line_address
            cpu.reg[2] = arguments_address
            cpu.reg[cpu.LR_REG] = halt_address
            cpu.run(
                start=self.assembler.labels["PARSE_COMMAND"],
                max_steps=100_000,
            )
            self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
            arguments = self.read_arguments(cpu, arguments_address)
        return (
            cpu,
            result,
            arguments,
            struct.unpack_from(
                "<I",
                cpu.physical_memory,
                redirect_path_address,
            )[0],
            struct.unpack_from(
                "<I",
                cpu.physical_memory,
                append_address,
            )[0],
        )

    def test_parse_overwrite_and_append_redirection(self):
        cases = (
            (
                "/bin/echo value > output.txt",
                ["/bin/echo", "value"],
                "output.txt",
                0,
            ),
            (
                '/bin/echo value>>"output file.txt"',
                ["/bin/echo", "value"],
                "output file.txt",
                1,
            ),
            (
                'echo "left > right" > result',
                ["echo", "left > right"],
                "result",
                0,
            ),
        )

        for command, expected_arguments, expected_path, expected_append in cases:
            with self.subTest(command=command):
                cpu, result, arguments, path_pointer, append = (
                    self.parse_redirection(command)
                )
                self.assertEqual(result, 1)
                self.assertEqual(arguments, expected_arguments)
                self.assertEqual(
                    self.read_c_string(cpu, path_pointer),
                    expected_path,
                )
                self.assertEqual(append, expected_append)

    def test_pipeline_redirection_preserves_pipeline_for_parsing(self):
        command = "/bin/echo value | /bin/cat > output.txt"
        line_address = 0x50000
        redirect_path_address = 0x52000
        append_address = 0x52004
        source = command.encode("latin-1") + b"\0"
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[
            line_address:line_address + len(source)
        ] = source

        halt_address = 0x100
        cpu.reg[1] = line_address
        cpu.reg[2] = redirect_path_address
        cpu.reg[3] = append_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["PARSE_REDIRECTION"],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        self.assertEqual(cpu.reg[1], 1)

        left_arguments_address = 0x53000
        right_arguments_address = 0x54000
        cpu.reg[1] = line_address
        cpu.reg[2] = left_arguments_address
        cpu.reg[3] = right_arguments_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.run(
            start=self.assembler.labels["PARSE_PIPELINE"],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        self.assertEqual(cpu.reg[1], 1)
        self.assertEqual(
            self.read_arguments(cpu, left_arguments_address),
            ["/bin/echo", "value"],
        )
        self.assertEqual(
            self.read_arguments(cpu, right_arguments_address),
            ["/bin/cat"],
        )

    def test_rejects_malformed_or_unsupported_redirection(self):
        for command in (
            "/bin/echo >",
            "/bin/echo > one > two",
            "/bin/echo > one two",
            "/bin/echo < input",
            "> output",
        ):
            with self.subTest(command=command):
                _, result, _, _, _ = self.parse_redirection(command)
                self.assertEqual(result, 0xFFFFFFFF)

    def test_shell_syscall_wrappers_are_emitted(self):
        listing = self.assembler.listing_text()

        self.assertIn("BL open", listing)
        self.assertIn("BL dup2", listing)
        self.assertIn("BL execve", listing)
        self.assertIn("BL kill", listing)
        self.assertIn("SVC SYS_KILL", listing)

    def test_parse_kill_pid_accepts_positive_decimal_and_rejects_invalid(self):
        for text, expected in (
            ("1", 1),
            ("42", 42),
            ("2147483647", 2147483647),
            ("", 0xFFFFFFFF),
            ("0", 0xFFFFFFFF),
            ("-1", 0xFFFFFFFF),
            ("12x", 0xFFFFFFFF),
            ("2147483648", 0xFFFFFFFF),
        ):
            with self.subTest(text=text):
                address = 0x50000
                source = text.encode("ascii") + b"\0"
                cpu = CPU()
                cpu.physical_memory[:len(self.assembler.memory)] = bytes(
                    self.assembler.memory
                )
                cpu.physical_memory[address:address + len(source)] = source

                halt_address = 0x100
                cpu.reg[1] = address
                cpu.reg[cpu.LR_REG] = halt_address
                cpu.breakpoints.add(halt_address)
                cpu.quiet = True
                cpu.run(
                    start=self.assembler.labels["PARSE_KILL_PID"],
                    max_steps=100_000,
                )

                self.assertEqual(
                    cpu.stop_reason,
                    ("breakpoint", halt_address),
                )
                self.assertEqual(cpu.reg[1], expected)


class CShell3Tests(CShellTestHarness):
    @classmethod
    def setUpClass(cls):
        cls.assembler = compile_shell(SHELL3_SOURCE)

    def scan_separator(self, command):
        line_address = 0x50000
        position_address = 0x51000
        background_address = 0x51004
        source = command.encode("latin-1") + b"\0"
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )
        cpu.physical_memory[
            line_address:line_address + len(source)
        ] = source

        halt_address = 0x100
        cpu.reg[1] = line_address
        cpu.reg[2] = position_address
        cpu.reg[3] = background_address
        cpu.reg[cpu.LR_REG] = halt_address
        cpu.breakpoints.add(halt_address)
        cpu.quiet = True
        cpu.run(
            start=self.assembler.labels["SCAN_COMMAND_SEPARATOR"],
            max_steps=100_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", halt_address))
        return (
            cpu.reg[1],
            struct.unpack_from(
                "<I",
                cpu.physical_memory,
                position_address,
            )[0],
            struct.unpack_from(
                "<I",
                cpu.physical_memory,
                background_address,
            )[0],
        )

    def test_command_separators_ignore_quotes_and_escapes(self):
        command = '/bin/echo "a;b&c"; /bin/cat'
        self.assertEqual(
            self.scan_separator(command),
            (1, command.rindex(";"), 0),
        )

        command = r"/bin/echo a\;b & /bin/cat"
        self.assertEqual(
            self.scan_separator(command),
            (2, command.index("&"), 1),
        )

        self.assertEqual(
            self.scan_separator("/bin/echo 'a;b&c'"),
            (0, 0xFFFFFFFF, 0),
        )
        self.assertEqual(
            self.scan_separator('/bin/echo "a&&b"'),
            (0, 0xFFFFFFFF, 0),
        )

    def test_command_separator_rejects_and_and_unclosed_quotes(self):
        self.assertEqual(
            self.scan_separator("/bin/echo a && /bin/cat")[0],
            0xFFFFFFFF,
        )
        self.assertEqual(
            self.scan_separator('/bin/echo "unfinished')[0],
            0xFFFFFFFF,
        )

if __name__ == "__main__":
    unittest.main()
