#!/usr/bin/env python3
"""Regression for loading a multi-page TARFS executable with execve."""

from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory

from device.nsfs import NSFSStore
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU, MODE_USER


def main():
    root = Path(__file__).resolve().parents[1]
    source = root / "kernelshed.asm"
    processed = Preprocessor(root).process(
        source.read_text(encoding="utf-8").splitlines()
    )

    with TemporaryDirectory() as tmpdir:
        image = Path(tmpdir) / "memory.img"
        assembler = Assembler()
        with redirect_stdout(StringIO()):
            assembler.build(processed, out=str(image))

        cpu = CPU()
        cpu.bmi.nsfs = NSFSStore(Path(tmpdir) / "nsfs_store.json")
        cpu.uart.rx_fifo.extend(b"/c/shell4.bin\n")
        cpu.load_image(str(image))
        cpu.quiet = True

        # Replace init's shell path with the target binary, then stop on the
        # kernel return from execve.
        labels = {**assembler.consts, **assembler.labels}
        path = b"/c/shell4.bin\0"
        path_addr = assembler.labels["SH_PATH"]
        cpu.physical_memory[path_addr:path_addr + len(path)] = path
        # Stop just before the newly loaded program executes. Since the shell
        # uses execve for commands, its fresh image entry is the precise point.
        restore_pc = 0x43000
        cpu.breakpoints.add(restore_pc)
        with redirect_stdout(StringIO()):
            cpu.run(0, max_steps=8_000_000)

        assert cpu.last_execve_path == "/c/shell4.bin", cpu.last_execve_path

        loaded = bytearray()
        read_u32 = lambda address: int.from_bytes(
            cpu.physical_memory[address:address + 4], "little"
        )
        task = labels["TASKS"] + read_u32(labels["CURRENT_TASK"]) * labels["TASK_SIZE"]
        ptbr = read_u32(task + labels["TASK_PTBR"])
        for offset in range(0, 38432):
            virtual = 0x43000 + offset
            pte = read_u32(ptbr + ((virtual >> 12) * 4))
            physical = (pte & ~0xFFF) | (virtual & 0xFFF)
            loaded.append(cpu.physical_memory[physical])

        # This is the location where the observed image previously turned to
        # zeros. Compare the complete loaded binary against its TARFS source.
        binary = root / "tarfs" / "c" / "shell4.bin"
        expected = binary.read_bytes()
        assert len(expected) == 38432, len(expected)
        assert loaded == expected, (
            "execve image differs from TARFS binary; first mismatch at "
            f"{next((i for i, (a, b) in enumerate(zip(loaded, expected)) if a != b), 'unknown'):#x}; loaded={loaded[0x2df0:0x2e20].hex()} expected={expected[0x2df0:0x2e20].hex()}"
        )
        assert any(loaded[0x46BB6 - 0x43000:]), "reported tail region is all zero"

    print("Multi-page execve load regression test passed")


if __name__ == "__main__":
    main()
