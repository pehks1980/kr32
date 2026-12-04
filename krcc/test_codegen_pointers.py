from pathlib import Path
import sys
import unittest

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer, SemanticError
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


def compile_source(source):
    ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
    ast = SemanticAnalyzer().analyze(ast)
    ast = StorageLayout().layout(ast)
    return CodeGenerator().generate(ast)


def run_main(assembly):
    expanded = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())
    assembler = Assembler()
    assembler.build(expanded, write_output=False)

    cpu = CPU()
    cpu.physical_memory[:len(assembler.memory)] = bytes(assembler.memory)
    halt_address = 0x100
    cpu.reg[cpu.LR_REG] = halt_address
    cpu.breakpoints.add(halt_address)
    cpu.quiet = True
    cpu.run(start=assembler.labels["MAIN"], max_steps=10_000)
    return cpu


class PointerCodegenTests(unittest.TestCase):
    def test_local_pointer_reads_and_writes_int(self):
        assembly = compile_source(
            """
            int main(void) {
                int value, *pointer;
                value = 10;
                pointer = &value;
                *pointer = value + 7;
                return *pointer;
            }
            """
        )

        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 17)

    def test_pointer_parameter_passes_address_and_updates_caller_local(self):
        assembly = compile_source(
            """
            int set_value(int *pointer, int value) {
                *pointer = value;
                return *pointer;
            }

            int main(void) {
                int local;
                return set_value(&local, 42);
            }
            """
        )

        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 42)

    def test_pointer_parameter_rejects_int_argument(self):
        source = """
            int read_value(int *pointer) {
                return *pointer;
            }

            int main(void) {
                int value;
                return read_value(value);
            }
        """
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(SemanticError, "must have type 'int \\*'"):
            SemanticAnalyzer().analyze(ast)

    def test_dereferencing_int_is_rejected(self):
        source = """
            int main(void) {
                int value;
                return *value;
            }
        """
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(SemanticError, "cannot dereference"):
            SemanticAnalyzer().analyze(ast)


if __name__ == "__main__":
    unittest.main()
