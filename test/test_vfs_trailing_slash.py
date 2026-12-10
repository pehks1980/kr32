#!/usr/bin/env python3
"""End-to-end regression for trailing slashes in VFS lookups."""

from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory

from device.nsfs import NSFSStore
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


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
        store = NSFSStore(Path(tmpdir) / "nsfs_store.json")
        cpu.bmi.nsfs = store
        cpu.uart.rx_fifo.extend(
            b"/bin/ls /\n"
            b"/bin/ls /c\n"
            b"/bin/ls /c/\n"
            b"/bin/ls /tmp\n"
            b"/bin/ls /tmp/\n"
            b"/bin/cp /bin/cat /tmp/file\n"
            b"/bin/ls /tmp/file/\n"
            b"/bin/cp /bin/cat /tmp/newfile/\n"
        )
        cpu.load_image(str(image))
        cpu.quiet = True

        with redirect_stdout(StringIO()):
            cpu.run(0, max_steps=8000000)

        output = bytes(cpu.uart.tx_output).decode("ascii", errors="replace")
        for path in ("/", "/c", "/c/", "/tmp", "/tmp/"):
            assert f"--- Directory: {path} ---" in output, output
        assert "ls: cannot open /tmp/file/" in output, output
        assert store._path_key(0, "/tmp/newfile") not in store.data["kv"]

    print("VFS trailing-slash regression test passed")


if __name__ == "__main__":
    main()
