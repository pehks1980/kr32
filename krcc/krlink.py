"""Select KR32 runtime routines needed by generated KRCC assembly."""

import re
from pathlib import Path


_PROJECT_ROOT = Path(__file__).resolve().parents[1]
_DEFAULT_RUNTIME = _PROJECT_ROOT / "tarfs" / "lib" / "libc.inc"
_LIBC_INCLUDE = re.compile(
    r'^\s*#include\s+"tarfs/lib/libc\.inc"\s*$',
    re.IGNORECASE,
)
_LABEL = re.compile(r"^\s*([A-Za-z_][A-Za-z0-9_]*):")
_REFERENCE = re.compile(
    r"^\s*(?:CALL|BL|BEQ|BNE|BLT|BLE|BGT|BGE|B)\s+"
    r"([A-Za-z_][A-Za-z0-9_]*)\b",
    re.I,
)
_EQU = re.compile(r"^\s*\.EQU\b", re.I)
_IDENTIFIER = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]*\b")


# These are runtime routine boundaries in the legacy libc source. Public
# routines are available to generated programs; the remaining entries are
# private routines that can still be pulled in as dependencies.
_PUBLIC_ROUTINES = {
    "puts",
    "putchar",
    "strlen",
    "strcmp",
    "memcpy",
    "memset",
    "strcpy",
    "write",
    "read",
    "sys_pipe",
    "open",
    "close",
    "dup2",
    "mkdir",
    "rmdir",
    "unlink",
    "fork",
    "execve",
    "waitpid",
    "kill",
    "getprocs",
    "sleep",
    "exit",
    "malloc",
    "free",
    "printf",
}

_ROUTINE_BOUNDARIES = {
    # Add each externally named routine/helper here when its source is added
    # to libc.inc; call and branch dependencies are discovered automatically.
    "_start",
    *_PUBLIC_ROUTINES,
    "exit_hang",
    "malloc_init",
    "itoa_core",
    "itoa_dec",
    "itoa_hex",
    "itoa_oct",
    "itoa_bin",
    "itoa_signed_hex",
    "itoa_signed_bin",
    "_fetch_arg_r1",
    "_fetch_arg_r2",
    "_get_arg_address",
    "_arg_in_regs",
    "list_directory",
    "_print_string",
    "_print_number",
    "_print_hex",
    "_print_bin",
    "_print_oct",
}

_DATA_BOUNDARIES = {
    "block_table",
    "slash_char",
    "newline_char",
    "space_str",
    "newline_str",
    "ch_buf",
}


class LinkError(Exception):
    """Raised when the KRCC runtime cannot be linked reliably."""


def _code(line):
    return line.split(";", 1)[0].strip()


def _runtime_sections(lines):
    labels = {}
    equates = []
    for index, line in enumerate(lines):
        if _EQU.match(_code(line)):
            equates.append(line)
        match = _LABEL.match(_code(line))
        if match:
            labels[match.group(1).lower()] = index

    missing = (_ROUTINE_BOUNDARIES | _DATA_BOUNDARIES) - labels.keys()
    if missing:
        names = ", ".join(sorted(missing))
        raise LinkError(f"runtime source is missing known symbols: {names}")

    boundaries = _ROUTINE_BOUNDARIES | _DATA_BOUNDARIES
    ordered = sorted(
        (labels[name], name)
        for name in boundaries
    )
    sections = {}
    section_symbols = {}
    for position, (start, name) in enumerate(ordered):
        end = (
            ordered[position + 1][0]
            if position + 1 < len(ordered)
            else len(lines)
        )
        sections[name] = [
            line for line in lines[start:end]
            if not _EQU.match(_code(line))
        ]
        section_symbols[name] = {
            match.group(1).lower()
            for line in sections[name]
            if (match := _LABEL.match(_code(line)))
        }
    return sections, equates, section_symbols


def _referenced_sections(lines, section_symbols):
    label_owners = {
        label: section
        for section, labels in section_symbols.items()
        for label in labels
    }
    result = set()
    for line in lines:
        match = _REFERENCE.match(_code(line))
        if match:
            target = match.group(1).lower()
            owner = label_owners.get(target)
            if owner is not None:
                result.add(owner)
    return result


def _required_routines(program_lines, sections, section_symbols):
    required = {"_start"}
    label_owners = {
        label: section
        for section, labels in section_symbols.items()
        for label in labels
    }
    for line in program_lines:
        match = _REFERENCE.match(_code(line))
        if match:
            target = match.group(1).lower()
            section = label_owners.get(target)
            if section in _ROUTINE_BOUNDARIES:
                if section not in _PUBLIC_ROUTINES:
                    raise LinkError(
                        f"program references private runtime routine "
                        f"'{target}'"
                    )
                required.add(section)

    pending = list(required)
    while pending:
        routine = pending.pop()
        dependencies = _referenced_sections(
            sections[routine],
            section_symbols,
        )
        for dependency in (dependencies & _ROUTINE_BOUNDARIES) - required:
            required.add(dependency)
            pending.append(dependency)
    return required


def _required_data(required_routines, sections):
    code = "\n".join(
        _code(line)
        for routine in required_routines
        for line in sections[routine]
    )
    identifiers = {name.lower() for name in _IDENTIFIER.findall(code)}
    return _DATA_BOUNDARIES & identifiers


def link_assembly(assembly, runtime_path=None):
    """Replace the KRCC libc include with only referenced runtime routines."""
    lines = assembly.splitlines()
    include_indexes = [
        index for index, line in enumerate(lines)
        if _LIBC_INCLUDE.fullmatch(line)
    ]
    if not include_indexes:
        return assembly

    path = Path(runtime_path) if runtime_path is not None else _DEFAULT_RUNTIME
    try:
        runtime_lines = path.read_text(encoding="utf-8").splitlines()
    except OSError as error:
        raise LinkError(f"cannot read KRCC runtime {path}: {error}") from error

    sections, equates, section_symbols = _runtime_sections(runtime_lines)
    required = _required_routines(lines, sections, section_symbols)
    data = _required_data(required, sections)

    section_indexes = {
        match.group(1).lower(): index
        for index, line in enumerate(runtime_lines)
        if (match := _LABEL.match(_code(line)))
    }
    selected = []
    for name in sorted(
        required | data,
        key=section_indexes.__getitem__,
    ):
        selected.extend(sections[name])
    linked_runtime = "\n".join([*equates, *selected])

    output = []
    inserted = False
    for index, line in enumerate(lines):
        if index in include_indexes:
            if not inserted:
                output.append(linked_runtime)
                inserted = True
            continue
        output.append(line)
    return "\n".join(output) + ("\n" if assembly.endswith("\n") else "")


def exported_symbols():
    """Return runtime routines that form the public linker interface."""
    return frozenset(name.upper() for name in _PUBLIC_ROUTINES)
