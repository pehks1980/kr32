from pathlib import Path
import sys
import unittest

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
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


def compile_source(source):
    source = preprocess_source(source)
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
    cpu.reg[cpu.LR_REG] = 0x100
    cpu.breakpoints.add(0x100)
    cpu.quiet = True
    cpu.run(start=assembler.labels["MAIN"], max_steps=10_000)
    return cpu


class BooleanTests(unittest.TestCase):
    def test_bool_logical_operators(self):
        assembly = compile_source(
            """
            int main(void) {
                bool both = true && true;
                bool neither = false || false;
                if (both && !neither) {
                    return 1;
                }
                return 0;
            }
            """
        )
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 1)

    def test_bool_comparison_and_logical_not(self):
        assembly = compile_source(
            """
            int main(void) {
                bool equal = 3 == 3;
                bool unequal = !equal;
                if (unequal) {
                    return 0;
                }
                return 1;
            }
            """
        )
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 1)

    def test_bool_literals_and_assignment(self):
        assembly = compile_source(
            """
            int main(void) {
                bool enabled = true;
                bool disabled = false;
                bool normalized = 42;
                if (enabled) {
                    normalized = 0;
                }
                return normalized + disabled;
            }
            """
        )
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 0)

    def test_stdbool_header_is_accepted(self):
        assembly = compile_source(
            """
            #include <stdbool.h>
            bool main(void) {
                return true;
            }
            """
        )
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 1)

    def test_bool_return_normalizes_nonzero_values(self):
        assembly = compile_source(
            """
            bool positive(void) {
                return 25;
            }
            int main(void) {
                return positive();
            }
            """
        )
        cpu = run_main(assembly)
        self.assertEqual(cpu.reg[1], 1)


if __name__ == "__main__":
    unittest.main()
