import contextlib
import io
from pathlib import Path
import sys
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(PROJECT_ROOT))
sys.path.insert(0, str(PROJECT_ROOT / "krcc"))

from codegen import CodeGenerator
from layout import StorageLayout
from lexer import Lexer
from parser import Parser
from semantic import SemanticAnalyzer
from source_preprocessor import preprocess_source
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor


class PipeSymbolTests(unittest.TestCase):
    def test_pipe_fork_call_targets_sys_pipe_wrapper(self):
        source_path = PROJECT_ROOT / "krcc" / "examples" / "pipe_fork.c"
        source = preprocess_source(
            source_path.read_text(encoding="utf-8"),
            source_path,
        )
        ast = Parser(Lexer(source).tokenize()).parse_translation_unit()
        ast = SemanticAnalyzer().analyze(ast)
        ast = StorageLayout().layout(ast)
        assembly = CodeGenerator().generate(ast)
        expanded = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())

        assembler = Assembler()
        with contextlib.redirect_stdout(io.StringIO()):
            assembler.build(expanded, write_output=False)

        call = next(
            line
            for line in assembler.listing_text().splitlines()
            if "BL sys_pipe" in line
        )
        call_address = int(call.split()[0], 16)
        call_target = int.from_bytes(
            assembler.memory[call_address + 4:call_address + 8],
            "little",
        )
        self.assertEqual(call_target, assembler.labels["SYS_PIPE"])


if __name__ == "__main__":
    unittest.main()
