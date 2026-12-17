import argparse
from pathlib import Path
import sys

PROJECT_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(PROJECT_ROOT))
sys.path.insert(0, str(PROJECT_ROOT / "krcc"))

from codegen import CodeGenerator
from lexer import Lexer
from parser import Parser

from semantic import SemanticAnalyzer
from layout import StorageLayout
from source_preprocessor import preprocess_source
from krlink import link_assembly

from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor


def compile_source(source_path, output_path):
    source = source_path.read_text(encoding="utf-8")
    source = preprocess_source(source, source_path)

    tokens = Lexer(source).tokenize()
    ast = Parser(tokens).parse_translation_unit()
    # Pass 1: Resolve identifiers and attach symbols to AST nodes.
    semantic = SemanticAnalyzer()
    ast = semantic.analyze(ast)

    # Pass 2: Assign stack offsets and calculate function frame sizes.
    layout = StorageLayout()
    ast = layout.layout(ast)
    assembly = CodeGenerator().generate(ast)
    assembly = link_assembly(assembly)
    assembly = Preprocessor(PROJECT_ROOT).process(assembly.splitlines())

    assembler = Assembler()
    listing_path = PROJECT_ROOT / "lst" / "c" / f"{source_path.stem}.lst.asm"
    assembler.build(
        assembly,
        write_output=False,
        listing_out=listing_path,
    )

    entry = assembler.labels.get("_START")
    if entry is None:
        entry = assembler.labels.get("PROGRAM_START")
    if entry is None:
        entry = assembler.labels.get("MAIN")
    if entry is None or assembler.pc <= entry:
        raise RuntimeError("Compiler produced an empty or invalid executable")

    binary = bytes(assembler.memory[entry:assembler.pc])
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(binary)
    print(f"Compiled {source_path} -> {output_path} ({len(binary)} bytes)")


def main():
    parser = argparse.ArgumentParser(
        description="Compile a supported C source file to a KR32 executable."
    )
    parser.add_argument("source", type=Path, help="C source file to compile")
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        help="output executable (default: tarfs/c/<source-name>.bin)",
    )
    args = parser.parse_args()

    source_path = args.source.resolve()
    output_path = args.output
    if output_path is None:
        output_path = PROJECT_ROOT / "tarfs" / "c" / f"{source_path.stem}.bin"
    elif not output_path.is_absolute():
        output_path = Path.cwd() / output_path

    compile_source(source_path, output_path)


if __name__ == "__main__":
    main()
