import re
import unittest

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer


def compile_source(source):
    ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
    ast = SemanticAnalyzer().analyze(ast)
    ast = StorageLayout().layout(ast)
    return CodeGenerator().generate(ast)


def function_assembly(assembly, function_name):
    match = re.search(
        rf"^{function_name}:$(.*?)(?=^[A-Za-z_]\w*:|^; printf format string|\Z)",
        assembly,
        re.MULTILINE | re.DOTALL,
    )
    if match is None:
        raise AssertionError(f"Function {function_name} not found")
    return match.group(1)


class RegisterSaveCodegenTests(unittest.TestCase):
    def test_function_without_working_registers_saves_none(self):
        assembly = compile_source(
            """
            int main(void) {
                return 0;
            }
            """
        )

        main = function_assembly(assembly, "main")
        self.assertNotRegex(main, r"\b(?:PUSH|POP) R(?:[5-9]|1[0-2])\b")

    def test_function_saves_only_registers_used_by_expressions(self):
        assembly = compile_source(
            """
            int main(void) {
                return 1 + 2;
            }
            """
        )

        main = function_assembly(assembly, "main")
        self.assertEqual(main.count("PUSH R5"), 1)
        self.assertEqual(main.count("POP R5"), 1)
        self.assertNotRegex(main, r"\b(?:PUSH|POP) R(?:[6-9]|1[0-2])\b")

    def test_each_epilogue_restores_registers_used_later_in_function(self):
        assembly = compile_source(
            """
            int main(void) {
                int value;
                return 0;
                value = 1 + 2;
                return value;
            }
            """
        )

        main = function_assembly(assembly, "main")
        self.assertEqual(main.count("PUSH R5"), 1)
        self.assertEqual(main.count("POP R5"), 2)

    def test_printf_argument_registers_are_saved_when_used(self):
        assembly = compile_source(
            """
            int main(void) {
                printf("%d %d %d %d", 1, 2, 3, 4);
                return 0;
            }
            """
        )

        main = function_assembly(assembly, "main")
        self.assertEqual(main.count("PUSH R5"), 1)
        self.assertEqual(main.count("POP R5"), 1)
        self.assertNotRegex(main, r"\b(?:PUSH|POP) R(?:[6-9]|1[0-2])\b")


if __name__ == "__main__":
    unittest.main()
