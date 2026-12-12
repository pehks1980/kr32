from pathlib import Path
import re
import unittest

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
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


EXAMPLES = KRCC_ROOT / "examples"


def compile_source(source):
    ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
    ast = SemanticAnalyzer().analyze(ast)
    ast = StorageLayout().layout(ast)
    return CodeGenerator().generate(ast)


def assemble(assembly):
    expanded = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())
    assembler = Assembler()
    assembler.build(expanded, write_output=False)
    return assembler


def run_main(assembler):
    cpu = CPU()
    cpu.physical_memory[:len(assembler.memory)] = bytes(assembler.memory)
    halt_address = 0x100
    cpu.reg[cpu.LR_REG] = halt_address
    cpu.breakpoints.add(halt_address)
    cpu.quiet = True
    cpu.run(start=assembler.labels["MAIN"], max_steps=10_000)
    return cpu


class IfCodegenTests(unittest.TestCase):
    def test_factorial_example_compiles_and_assembles(self):
        source = (EXAMPLES / "factorial.c").read_text(encoding="utf-8")
        assembly = compile_source(source)

        self.assertRegex(assembly, r"BLE if_then_\d+")
        self.assertRegex(
            assembly,
            r"(?m)^[ \t]+SUB R\d+ R\d+ R1(?:[ \t]+;.*)?$",
        )
        self.assertIn("    BL factorial", assembly)

        assembler = assemble(assembly)
        self.assertIn("FACTORIAL", assembler.labels)
        self.assertIn("MAIN", assembler.labels)

    def test_if_else_generates_both_paths_and_assembles(self):
        assembly = compile_source(
            """
            int main(void) {
                int value;
                if (2 <= 1) {
                    int branch_value;
                    branch_value = 1;
                    value = branch_value;
                } else {
                    value = 2;
                }
                return value;
            }
            """
        )

        self.assertRegex(assembly, r"BLE if_then_\d+")
        self.assertRegex(assembly, r"B if_else_\d+")
        self.assertRegex(assembly, r"B if_end_\d+")
        self.assertEqual(
            assembly.count("store value in local variable 'value'"),
            2,
        )
        self.assertIn("store value in local variable 'branch_value'", assembly)

        assembler = assemble(assembly)
        self.assertIn("MAIN", assembler.labels)
        self.assertEqual(run_main(assembler).reg[1], 2)

    def test_factorial_executes_recursive_and_base_cases(self):
        assembly = compile_source(
            """
            int factorial(int n) {
                if (n <= 1)
                    return 1;
                return n * factorial(n - 1);
            }
            int main(void) {
                return factorial(5);
            }
            """
        )
        print(assembly)
        assembler = assemble(assembly)
        cpu = run_main(assembler)

        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 120)

    def test_function_with_conditional_return_has_fallthrough_epilogue(self):
        assembly = compile_source(
            """
            void maybe_return(int condition) {
                if (condition) {
                    return;
                }
            }
            int dereference(char *text) {
                return text[0];
            }
            int main(void) {
                maybe_return(0);
                return 42;
            }
            """
        )
        cpu = run_main(assemble(assembly))

        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 42)

    def test_unary_minus_compiles_and_executes(self):
        assembly = compile_source(
            """
            int main(void) {
                return -1;
            }
            """
        )
        cpu = run_main(assemble(assembly))

        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 0xFFFFFFFF)

    def test_unary_minus_respects_expression_precedence(self):
        assembly = compile_source(
            """
            int main(void) {
                int value;
                value = 2;
                return -(value + 1) * -2 + -1;
            }
            """
        )
        cpu = run_main(assemble(assembly))

        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 5)


if __name__ == "__main__":
    unittest.main()
