from pathlib import Path
import sys
import unittest

PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT))

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser, ParserError
from semantic import SemanticAnalyzer, SemanticError
from source_preprocessor import preprocess_source
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


def compile_source(source, source_path=None):
    source = preprocess_source(source, source_path)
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
    def test_prototype_can_precede_a_function_definition(self):
        assembly = compile_source(
            """
            int multiply(int, int);

            int main(void) {
                return multiply(3, 4);
            }

            int multiply(int left, int right) {
                return left * right;
            }
            """
        )

        self.assertIn("BL multiply", assembly)
        self.assertEqual(assembly.count("multiply:"), 1)
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 12)

    def test_kr32_header_declares_external_calls_without_emitting_bodies(self):
        assembly = compile_source(
            """
            #include "kr32.h"

            int main(void) {
                char *buffer;
                buffer = malloc(12);
                free(buffer);
                return 0;
            }
            """,
            PROJECT_ROOT / "krcc" / "examples" / "header_test.c",
        )

        self.assertIn("BL malloc", assembly)
        self.assertIn("BL free", assembly)
        self.assertNotRegex(assembly, r"(?m)^(malloc|free):$")
        expanded = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())
        assembler = Assembler()
        assembler.build(expanded, write_output=False)
        self.assertIn("MALLOC", assembler.labels)
        self.assertIn("FREE", assembler.labels)

    def test_write_accepts_const_char_pointer(self):
        assembly = compile_source(
            """
            #include "kr32.h"

            int main(void) {
                const char *message = "quit";
                return write(1, message, 4);
            }
            """,
            PROJECT_ROOT / "krcc" / "examples" / "header_test.c",
        )

        self.assertIn("BL write", assembly)

    def test_conflicting_function_prototypes_are_rejected(self):
        source = """
            int convert(int value);
            int convert(char value);

            int main(void) {
                return 0;
            }
        """
        source = preprocess_source(source)
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(
            SemanticError,
            "conflicting declarations for function 'convert'",
        ):
            SemanticAnalyzer().analyze(ast)

    def test_prototype_checks_call_argument_types(self):
        source = preprocess_source(
            """
            #include "kr32.h"

            int main(void) {
                char *buffer;
                return malloc(buffer);
            }
            """
        )
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(
            SemanticError,
            "argument for parameter 'size' of function 'malloc'",
        ):
            SemanticAnalyzer().analyze(ast)

    def test_fixed_char_and_int_arrays_are_indexed_and_decay_to_pointers(self):
        assembly = compile_source(
            """
            int combine(char *text, int *values) {
                return text[1] + values[2];
            }

            int main(void) {
                char text[3];
                int values[3];

                text[0] = 'A';
                text[1] = 'B';
                text[2] = 0;
                values[0] = 1;
                values[1] = 2;
                values[2] = 3;
                return combine(text, values);
            }
            """
        )

        self.assertIn("scale array index", assembly)
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], ord("B") + 3)

    def test_arrays_of_pointers_support_argv_style_subscripts(self):
        assembly = compile_source(
            """
            int main(void) {
                char first;
                char second;
                char *arguments[2];
                char **items;

                first = 'A';
                second = 'B';
                arguments[0] = &first;
                arguments[1] = &second;
                items = arguments;
                return items[1][0];
            }
            """
        )

        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], ord("B"))

    def test_array_size_must_be_a_positive_integer_literal(self):
        source = """
            int main(void) {
                char buffer[0];
                return 0;
            }
        """

        with self.assertRaisesRegex(
            ParserError,
            "array size must be a positive integer literal",
        ):
            Parser(Lexer(source).tokenize()).parse_translation_unit()

    def test_array_index_must_be_integer_typed(self):
        source = """
            int main(void) {
                char buffer[2];
                return buffer[buffer];
            }
        """
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(
            SemanticError,
            "array index must be an integer",
        ):
            SemanticAnalyzer().analyze(ast)

    def test_large_array_frame_uses_register_sized_stack_reservation(self):
        assembly = compile_source(
            """
            int main(void) {
                char buffer[128];
                buffer[0] = 'Z';
                return buffer[0];
            }
            """
        )

        self.assertIn("SUB SP SP R12", assembly)
        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], ord("Z"))

    def test_nested_char_pointer_read_and_write(self):
        assembly = compile_source(
            """
            int main(void) {
                char value;
                char *pointer;
                char **pointer_to_pointer;

                value = 'A';
                pointer = &value;
                pointer_to_pointer = &pointer;
                **pointer_to_pointer = 'Z';
                return **pointer_to_pointer;
            }
            """
        )

        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], ord("Z"))

    def test_null_pointer_assignment_argument_and_comparison(self):
        assembly = compile_source(
            """
            int is_null(char **pointer) {
                if (0 == pointer) {
                    return 7;
                }
                return 1;
            }

            int main(void) {
                char **pointer;
                char *target;
                char **target_address;

                pointer = 0;
                target_address = &target;
                *target_address = 0;
                if (pointer == 0) {
                    if (target == 0) {
                        return is_null(0);
                    }
                }
                return 1;
            }
            """
        )

        cpu = run_main(assembly)
        self.assertEqual(cpu.stop_reason, ("breakpoint", 0x100))
        self.assertEqual(cpu.reg[1], 7)

    def test_nonzero_integer_is_not_a_null_pointer_constant(self):
        source = """
            int main(void) {
                char **pointer;
                pointer = 1;
                return 0;
            }
        """
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(SemanticError, "cannot assign 'int'"):
            SemanticAnalyzer().analyze(ast)

    def test_nested_pointer_types_are_not_interchangeable(self):
        source = """
            int accept_pointer_to_pointer(char **pointer) {
                return 0;
            }

            int main(void) {
                char *pointer;
                return accept_pointer_to_pointer(pointer);
            }
        """
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(
            SemanticError,
            "must have type 'char \\* \\*', got 'char \\*'",
        ):
            SemanticAnalyzer().analyze(ast)

    def test_const_char_pointer_rejects_writes(self):
        source = """
            int main(void) {
                const char *text = "quit";
                text[0] = 'Q';
                return 0;
            }
        """

        with self.assertRaisesRegex(
            SemanticError,
            "cannot assign to a const array element",
        ):
            compile_source(source)

    def test_signed_char_uses_byte_loads_and_stores(self):
        assembly = compile_source(
            """
            int main(void) {
                char value;
                int aligned;
                value = 200;
                aligned = 1;
                return value;
            }
            """
        )

        self.assertIn("STB R1 [FP -1]", assembly)
        self.assertIn("STW R1 [FP -8]", assembly)
        self.assertIn("LDBS R1 [FP -1]", assembly)
        cpu = run_main(assembly)
        self.assertEqual(cpu.reg[1], 0xFFFFFFC8)

    def test_char_pointer_parameter_reads_and_writes_a_byte(self):
        assembly = compile_source(
            """
            int set_char(char *pointer, char value) {
                *pointer = value;
                return *pointer;
            }

            int main(void) {
                char local;
                char *pointer;
                pointer = &local;
                return set_char(pointer, 'Z');
            }
            """
        )

        self.assertIn("STW R1 [FP -4]", assembly)
        self.assertIn("STB R2 [FP -5]", assembly)
        self.assertIn("STB R1 [R5]", assembly)
        self.assertIn("LDBS R1 [R5]", assembly)
        self.assertIn("STW R1 [FP -8]", assembly)
        cpu = run_main(assembly)
        self.assertEqual(cpu.reg[1], ord("Z"))

    def test_char_literal_escape(self):
        assembly = compile_source(
            """
            int main(void) {
                char value;
                value = '\\n';
                return value;
            }
            """
        )

        cpu = run_main(assembly)
        self.assertEqual(cpu.reg[1], ord("\n"))

    def test_char_pointer_rejects_address_of_int(self):
        source = """
            int main(void) {
                int value;
                char *pointer;
                pointer = &value;
                return 0;
            }
        """
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()

        with self.assertRaisesRegex(
            SemanticError,
            "cannot assign 'int \\*' to variable 'pointer' of type 'char \\*'",
        ):
            SemanticAnalyzer().analyze(ast)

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
