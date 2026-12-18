# How `execve` loads a program

This document follows the active KR32 `execve` path in `kernelshed.asm`. It is
intended as a source guide: names below refer to labels and constants in that
file. The older `syscall_execve1` implementation is retained in the source but
is not the handler installed in the syscall table. The active handler is
`syscall_execve`.

## What `execve` changes

`execve(path, argv, envp)` replaces the calling task's program image while
keeping the task itself. On success, the old program does not resume: the same
task starts at `USER_CODE_VA` with a newly prepared user stack. The current
implementation ignores `envp` and starts the heap break at `HEAP_START`.

The system call number is `SYS_EXECVE` (13). User arguments arrive in the saved
trapframe registers:

| Argument | Trapframe value | Meaning |
| --- | --- | --- |
| `path` | `TF_R1` | Pointer to a NUL-terminated executable path |
| `argv` | `TF_R2` | Pointer to a NULL-terminated array of string pointers |
| `envp` | `TF_R3` | Ignored by the current implementation |

The kernel dispatches `SVC 13` through `syscall_table` to `syscall_execve`.
That handler reads arguments from the trapframe at `SP`, because normal
registers are the kernel's working registers after trap entry.

## The loading path

### 1. Copy arguments into kernel workspace

`syscall_execve` copies the path into `exec_path` with
`copy_user_string`, bounded by `EXEC_MAX_PATH`. It counts up to
`EXEC_MAX_ARGS` argument pointers, then `copy_argv_strings` copies each
argument string into the kernel buffer `exec_strings` and records offsets in
`exec_argv_offsets`.

Keeping the strings in kernel workspace matters because the new user stack is
built before the old user stack is replaced. The current limits are defined
near the workspace as `EXEC_MAX_PATH`, `EXEC_MAX_ARGS`, `EXEC_MAX_STRINGS`, and
`EXEC_STACK_SIZE`.

### 2. Look up and validate the executable

`exec_load_binary` calls `vfs_lookup` in read-only mode. It rejects a missing
path, a directory, or an inode larger than `MAX_APP_SIZE` (`0xFFFF` bytes).
It allocates and initializes a file object so the regular `file_read` path can
read the executable through the filesystem operations table.

The TAR filesystem's `tarfs_read` uses the inode's TAR index entry to find the
payload and the file object's offset to select the next bytes. The generated
TAR image is mapped above the device MMIO window; see
[the TARFS/MMIO incident report](execve_tarfs_mmio_issue.md) for why that
address placement matters.

### 3. Allocate and map image pages

`pages_allocate_table` allocates a page table for the image plus enough
physical pages for its size. It rounds the file size up to whole 4 KiB pages.
The table stores a page count followed by the physical address of each image
page.

`pages_map_table` maps these pages consecutively from `USER_CODE_VA`
(`0x00043000`) into the current task's page table. During loading, the pages
use `USER_RW`, which permits user read/write but not execute. The data page is
also cleared before the new program starts.

### 4. Read the file a page at a time

The loader requests at most `PAGE_SIZE` (4 KiB) per `file_read`, increasing
the destination address and reducing the remaining byte count after each
successful read. A zero-byte read before the inode size is satisfied is
treated as an I/O failure.

This chunking is required because `tarfs_read` validates that its entire
destination range is a writable user range. A read spanning multiple pages
can fail validation if any page in the requested range is not mapped with the
required permissions. The loader therefore uses reads that fit inside each
page it mapped.

The TAR source and user destination must both be valid for the whole read. The
TARFS/MMIO bug demonstrated that a correct destination copy still produces
bad program bytes when the source archive address overlaps a device range.

### 5. Prepare the new user stack

After the file is loaded, `exec_build_stack_image` assembles an initial stack
in kernel memory. Its layout is:

```text
lower addresses
    argc
    argv[0] pointer ─────────┐
    argv[1] pointer ───────┐  │
    ...                    │  │
    argv[argc] = NULL      │  │
    argument strings  <────┴──┘
higher addresses
```

The pointer values are calculated for the stack's eventual user address. The
completed image is copied to the fixed user stack page ending at
`USER_STACK_TOP` (`0x00040000`); the initial user SP points at `argc`.

### 6. Commit the new image

Only after loading the file and constructing the stack does
`exec_commit_image` update task state:

- `TASK_PC` becomes `USER_CODE_VA`.
- `TASK_CODE_PAGE` points to the new image page table.
- `TASK_USP` points to the prepared stack.
- `TASK_BREAK` resets to `HEAP_START`.
- The saved trapframe is updated with `argc`, `argv`, `envp = 0`, and the new
  user PC/SP values.

The image is remapped with `KERNEL_USER_ALL` before return. That constant
currently includes user read, write, and execute permissions. The previous
image's page table and pages are freed after the new image is committed. The
trap return path resumes directly at `USER_CODE_VA`, so successful `execve`
does not return to the old program.

## Failure behavior and current limitations

Before commit, the old task PC and code-page metadata have not been replaced.
The handler returns through the normal trap path with an error when argument
copying, lookup, allocation, loading, or stack construction fails. The current
top-level failure path writes `ERR_FAULT` into the saved return register; it
does not preserve every specific error produced by the lower-level loader.

There are implementation details worth improving in a future reliability and
security pass:

- `copy_argv_strings` reads the argv vector and its strings directly. Unlike
  the bounded path-copy helper, this code does not call the general user-range
  validator for every pointer before dereferencing it.
- The final executable mapping is writable and executable (`KERNEL_USER_ALL`).
  A future permission design should separate loading permissions from runtime
  execution permissions, subject to the KR32 MMU's supported permission model.
- Some early allocation/read failure paths do not yet free every page in the
  newly allocated image table. They should be checked with allocator-count
  regressions before failure handling is considered complete.
- The `exec_*` scratch buffers are global kernel storage. If execution can be
  interleaved while a syscall is using them, they need per-task storage or
  synchronization.

These are follow-up items, not prerequisites for understanding the successful
load sequence described above.

## Regression coverage

`test/test_execve_multpage_load.py` boots the kernel, invokes
`/c/shell4.bin` through the shell's `execve` path, and compares all 38,432
loaded bytes against `tarfs/c/shell4.bin`. It also checks the formerly
problematic tail region near virtual address `0x00046BB6`.

Run it from the repository root with:

```sh
PYTHONPATH=. python3 test/test_execve_multpage_load.py
```

For the related address-layout history, see
[execve TARFS image corruption](execve_tarfs_mmio_issue.md) and the
[kernel memory map](memory_map.txt).
