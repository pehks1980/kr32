# execve TARFS image corruption

## Symptom

Running `/c/shell4.bin` through `execve` loaded the beginning of the program,
but part of its tail appeared as zeros or unrelated bytes. The affected bytes
were visible in the TAR image, so the first suspicion was a short copy or a
loop error in `execve`.

## Root cause

The generated TAR archive was placed at physical/virtual address `0x000D0000`.
As the archive grew, `/c/shell4.bin`'s payload crossed into the device MMIO
window, which starts at `0x00100000`:

| Region | Address range |
| --- | --- |
| UART MMIO | `0x00100000-0x00100FFF` |
| PIT MMIO | `0x00101000-0x00101FFF` |
| PIC MMIO | `0x00102000-0x00102FFF` |

The shell4 payload starts at `0x000FD200`. Its file offset `0x2E00` therefore
lands at `0x00100000`, exactly the UART MMIO page. Reads at that point were
accessing device registers instead of the archive bytes. This explains why
the copied image first differed at file offset `0x2E00` (user address
`0x00045E00`), even though the TAR payload itself contained the correct bytes.

The original multi-page `file_read` request also needed to be split into
page-sized reads because TARFS validates the destination as user memory. That
change allowed reads to continue across destination pages, but it could not
correct the overlapping source address.

## Changes made

- Moved the generated TAR image base from `0x000D0000` to `0x00110000`, above
  the MMIO window. Updated `tools/build_tarfs.py` and regenerated
  `tarfs_generated.inc` so the change persists when the archive is rebuilt.
- Rounded `tarfs_end` up to a page boundary in the kernel mapping loop, so the
  last archive bytes are mapped even when the exclusive end is not aligned.
- Kept the `execve` loader's page-sized read loop. It reads each destination
  page separately and fails if TARFS returns EOF before the inode's declared
  size has been read.
- Updated [memory_map.txt](memory_map.txt) to document the new TAR range.
- Added `test/test_execve_multpage_load.py`. It runs the kernel, execs
  `/c/shell4.bin`, and compares all 38,432 bytes at the loaded user address
  `0x00043000` with the source binary. It also checks the previously reported
  tail region around `0x00046BB6`.

## Verification

The regression passed:

```sh
PYTHONPATH=. python3 test/test_execve_multpage_load.py
```

The kernel also assembled successfully into `memory.img` after regenerating
the TAR image.
