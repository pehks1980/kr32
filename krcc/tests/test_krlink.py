import sys
import unittest
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[2]
KRCC_ROOT = PROJECT_ROOT / "krcc"
sys.path.insert(0, str(KRCC_ROOT))
sys.path.insert(0, str(PROJECT_ROOT))

from codegen import CodeGenerator
from krlink import LinkError, exported_symbols, link_assembly
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer
from source_preprocessor import preprocess_source
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor


def compile_source(source):
    source = preprocess_source(source)
    ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
    ast = SemanticAnalyzer().analyze(ast)
    ast = StorageLayout().layout(ast)
    assembly = CodeGenerator().generate(ast)
    linked = link_assembly(assembly)
    expanded = Preprocessor(PROJECT_ROOT).process(linked.splitlines())
    assembler = Assembler()
    assembler.build(expanded, write_output=False)
    return linked, assembler


class KRLinkTests(unittest.TestCase):
    def test_links_referenced_routines_and_transitive_dependencies(self):
        source = """
#include <stdio.h>
#include <string.h>
int main(void)
{
    if (strcmp("hello", "hello") == 0)
        puts("hello");
    return 0;
}
"""
        linked, assembler = compile_source(source)

        self.assertIn("puts:", linked)
        self.assertIn("strlen:", linked)
        self.assertIn("strcmp:", linked)
        self.assertNotIn("printf:", linked)
        self.assertIn("_START", assembler.labels)
        self.assertIn("PUTS", assembler.labels)
        self.assertIn("STRLEN", assembler.labels)
        self.assertNotIn("PRINTF", assembler.labels)

    def test_string_header_links_only_used_string_routine(self):
        source = """
#include <string.h>
int main(void)
{
    return strcmp("a", "b");
}
"""
        linked, assembler = compile_source(source)

        self.assertIn("strcmp:", linked)
        self.assertNotIn("strcpy:", linked)
        self.assertNotIn("memcpy:", linked)
        self.assertIn("STRCMP", assembler.labels)
        self.assertNotIn("STRLEN", assembler.labels)

    def test_runtime_helpers_are_linkable_but_not_public(self):
        self.assertIn("STRLEN", exported_symbols())
        self.assertNotIn("MALLOC_INIT", exported_symbols())

    def test_program_cannot_call_private_runtime_routines(self):
        assembly = """
.ORG 0x00043000
#include "tarfs/lib/libc.inc"
main:
    BL malloc_init
"""
        with self.assertRaisesRegex(LinkError, "private runtime routine"):
            link_assembly(assembly)
