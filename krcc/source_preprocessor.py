"""Expand the compiler's supported quoted source-header includes."""

import re
from pathlib import Path


_INCLUDE_DIRECTIVE = re.compile(
    r'^\s*#\s*include\s+(?:"([^"]+)"|<([^>]+)>)\s*(?://.*)?$'
)
_DEFINE_DIRECTIVE = re.compile(
    r'^\s*#\s*define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(.+?)\s*$'
)
_IDENTIFIER = re.compile(r'\b[A-Za-z_][A-Za-z0-9_]*\b')


class SourcePreprocessorError(Exception):
    pass


def preprocess_source(source, source_path=None, include_dirs=()):
    """Expand quoted includes, resolving paths beside the source and KRCC."""
    source_directory = (
        Path(source_path).resolve().parent
        if source_path is not None
        else Path.cwd()
    )
    search_directories = [
        source_directory,
        *(Path(directory).resolve() for directory in include_dirs),
        Path(__file__).resolve().parent,
    ]
    macros = {}

    def expand_macros(line):
        return _IDENTIFIER.sub(
            lambda match: macros.get(match.group(0), match.group(0)),
            line,
        )

    def resolve_include(
        include_name, current_directory, source_name, line_number
    ):
        candidates = [current_directory / include_name]
        candidates.extend(
            directory / include_name for directory in search_directories
        )

        for candidate in candidates:
            try:
                path = candidate.resolve(strict=True)
            except FileNotFoundError:
                continue
            if path.is_file():
                return path

        raise SourcePreprocessorError(
            f"{source_name}:{line_number}: quoted header "
            f"{include_name!r} was not found"
        )

    def expand(text, current_directory, source_name, include_stack):
        expanded = []
        for line_number, line in enumerate(text.splitlines(), start=1):
            stripped = line.lstrip()
            if not stripped.startswith("#"):
                expanded.append(expand_macros(line))
                continue

            define_match = _DEFINE_DIRECTIVE.fullmatch(line)
            if define_match is not None:
                macro_name, replacement = define_match.groups()
                macros[macro_name] = replacement.split("//", 1)[0].strip()
                continue

            match = _INCLUDE_DIRECTIVE.fullmatch(line)
            if match is None:
                raise SourcePreprocessorError(
                    f"{source_name}:{line_number}: only quoted "
                    "#include directives are supported"
                )

            include_name = match.group(1) or match.group(2)
            include_path = resolve_include(
                include_name,
                current_directory,
                source_name,
                line_number,
            )
            if include_path in include_stack:
                raise SourcePreprocessorError(
                    f"{source_name}:{line_number}: recursive include of "
                    f"{include_path}"
                )

            included_source = include_path.read_text(encoding="utf-8")
            expanded.append(
                expand(
                    included_source,
                    include_path.parent,
                    str(include_path),
                    (*include_stack, include_path),
                )
            )

        return "\n".join(expanded)

    entry_path = Path(source_path).resolve() if source_path is not None else None
    entry_name = str(entry_path) if entry_path is not None else "<source>"
    stack = (entry_path,) if entry_path is not None else ()
    return expand(source, source_directory, entry_name, stack)
