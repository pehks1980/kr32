import unittest

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer, SemanticError


class VoidFunctionTests(unittest.TestCase):
    def test_void_function_can_be_called_as_a_statement(self):
        source = """
void update(int *value)
{
    *value = 1;
    return;
}

int main(void)
{
    int result;
    update(&result);
    return 0;
}
"""
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
        ast = SemanticAnalyzer().analyze(ast)
        ast = StorageLayout().layout(ast)
        assembly = CodeGenerator().generate(ast)

        self.assertIn("BL update", assembly)
        update_body = assembly.split("update:", 1)[1].split("main:", 1)[0]
        self.assertNotIn("default return value", update_body)

    def test_void_function_cannot_return_a_value(self):
        source = """
void invalid(void)
{
    return 1;
}

int main(void)
{
    return 0;
}
"""
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(
            SemanticError,
            "void function cannot return a value",
        ):
            SemanticAnalyzer().analyze(ast)


if __name__ == "__main__":
    unittest.main()
