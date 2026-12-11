import contextlib
import io
from pathlib import Path
import sys
import unittest
PROJECT_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT_ROOT)) 
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU



TF_R1 = 76
TASK_PTBR = 20
TASK_FD_TABLE = 24
FILE_FLAGS = 8
USER_LIMIT = 0x5FFFF
USER_FDS = 0x50000
USER_WRITE_BUFFER = 0x50100
USER_READ_BUFFER = 0x50200
PTE_USER_READ_WRITE = 0x1B
O_RDONLY = 0x00
O_WRONLY = 0x10
ERR_FAULT = -14
ERR_PIPE = -32
ERR_MFILE = -24
FD_TABLE_ADDRESS = 0x600000
PAGE_TABLE_ADDRESS = 0x610000
TRAPFRAME_ADDRESS = 0x700000
HALT_ADDRESS = 0x100
MAX_FDS = 120
MAX_FILES = 32
MAX_INODES = 64
MAX_PIPES = 4
PIPE_READERS = 20
PIPE_WRITERS = 24


class PipeSyscallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = (PROJECT_ROOT / "kernelshed.asm").read_text(
            encoding="utf-8"
        )
        expanded = Preprocessor(PROJECT_ROOT).process(source.splitlines())
        cls.assembler = Assembler()
        with contextlib.redirect_stdout(io.StringIO()):
            cls.assembler.build(expanded, write_output=False)

    def make_cpu(self, occupied_fds=()):
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )

        labels = self.assembler.labels
        task = labels["TASKS"]
        cpu.mem_write_u32(labels["CURRENT_TASK"], 0)
        cpu.mem_write_u32(task + TASK_PTBR, PAGE_TABLE_ADDRESS)
        cpu.mem_write_u32(task + TASK_FD_TABLE, FD_TABLE_ADDRESS)
        cpu.mem_write_u32(
            PAGE_TABLE_ADDRESS + (USER_FDS >> 12) * 4,
            PTE_USER_READ_WRITE,
        )
        for descriptor, file_pointer in enumerate(
            (
                labels["FILE_STDIN"],
                labels["FILE_STDOUT"],
                labels["FILE_STDERR"],
            )
        ):
            cpu.mem_write_u32(
                FD_TABLE_ADDRESS + descriptor * 4,
                file_pointer,
            )
        for descriptor in occupied_fds:
            cpu.mem_write_u32(FD_TABLE_ADDRESS + descriptor * 4, 1)

        cpu.physical_memory[USER_FDS:USER_FDS + 8] = b"\xff" * 8
        cpu.mem_write_u32(TRAPFRAME_ADDRESS + TF_R1, USER_FDS)
        cpu.setr(cpu.SP_REG, TRAPFRAME_ADDRESS)
        return cpu

    def run_pipe(self, cpu, user_fds=USER_FDS):
        labels = self.assembler.labels
        cpu.mem_write_u32(TRAPFRAME_ADDRESS + TF_R1, user_fds)
        cpu.breakpoints.add(labels["TRAP_RESTORE"])
        cpu.quiet = True
        cpu.run(
            start=labels["SYSCALL_PIPE"],
            max_steps=10_000,
        )
        self.assertEqual(
            cpu.stop_reason,
            ("breakpoint", labels["TRAP_RESTORE"]),
        )
        return cpu.mem_read_u32(TRAPFRAME_ADDRESS + TF_R1)

    def run_vfs_call(self, cpu, function, arguments):
        labels = self.assembler.labels
        for index, value in enumerate(arguments, start=1):
            cpu.setr(index, value)
        cpu.setr(cpu.LR_REG, HALT_ADDRESS)
        cpu.breakpoints.add(HALT_ADDRESS)
        cpu.run(
            start=labels[function],
            max_steps=10_000,
        )
        self.assertEqual(cpu.stop_reason, ("breakpoint", HALT_ADDRESS))
        return cpu.r(1)

    def assert_pipe_resources_unused(self, cpu):
        labels = self.assembler.labels
        for table, count in (
            ("FILE_USED", MAX_FILES),
            ("INODE_USED", MAX_INODES),
            ("PIPE_USED", MAX_PIPES),
        ):
            with self.subTest(table=table):
                self.assertEqual(
                    [
                        cpu.mem_read_u32(labels[table] + index * 4)
                        for index in range(count)
                    ],
                    [0] * count,
                )

    def test_pipe_creation_sets_endpoint_modes_and_transfers_data(self):
        cpu = self.make_cpu()

        self.assertEqual(self.run_pipe(cpu), 0)
        read_fd = cpu.mem_read_u32(USER_FDS)
        write_fd = cpu.mem_read_u32(USER_FDS + 4)
        self.assertEqual((read_fd, write_fd), (3, 4))

        read_file = cpu.mem_read_u32(FD_TABLE_ADDRESS + read_fd * 4)
        write_file = cpu.mem_read_u32(FD_TABLE_ADDRESS + write_fd * 4)
        self.assertEqual(
            cpu.mem_read_u32(read_file + FILE_FLAGS),
            O_RDONLY,
        )
        self.assertEqual(
            cpu.mem_read_u32(write_file + FILE_FLAGS),
            O_WRONLY,
        )

        payload = b"pipe-data"
        cpu.physical_memory[
            USER_WRITE_BUFFER:USER_WRITE_BUFFER + len(payload)
        ] = payload
        self.assertEqual(
            self.run_vfs_call(
                cpu,
                "VFS_WRITE",
                (write_fd, USER_WRITE_BUFFER, len(payload)),
            ),
            len(payload),
        )
        self.assertEqual(
            self.run_vfs_call(
                cpu,
                "VFS_READ",
                (read_fd, USER_READ_BUFFER, len(payload)),
            ),
            len(payload),
        )
        self.assertEqual(
            bytes(
                cpu.physical_memory[
                    USER_READ_BUFFER:USER_READ_BUFFER + len(payload)
                ]
            ),
            payload,
        )

    def test_invalid_output_buffer_does_not_allocate_pipe_resources(self):
        cpu = self.make_cpu()

        self.assertEqual(
            self.run_pipe(cpu, USER_LIMIT + 1),
            ERR_FAULT & 0xFFFFFFFF,
        )
        self.assertEqual(
            bytes(cpu.physical_memory[USER_FDS:USER_FDS + 8]),
            b"\xff" * 8,
        )
        self.assertEqual(
            cpu.mem_read_u32(FD_TABLE_ADDRESS + 3 * 4),
            0,
        )
        self.assert_pipe_resources_unused(cpu)

    def test_fd_exhaustion_rolls_back_partial_pipe_allocation(self):
        occupied = range(3, MAX_FDS)
        cpu = self.make_cpu(occupied_fds=occupied)

        self.assertEqual(
            self.run_pipe(cpu),
            ERR_MFILE & 0xFFFFFFFF,
        )
        self.assert_pipe_resources_unused(cpu)

    def test_second_fd_exhaustion_closes_first_endpoint_and_frees_pipe(self):
        occupied = range(4, MAX_FDS)
        cpu = self.make_cpu(occupied_fds=occupied)

        self.assertEqual(
            self.run_pipe(cpu),
            ERR_MFILE & 0xFFFFFFFF,
        )
        self.assertEqual(
            cpu.mem_read_u32(FD_TABLE_ADDRESS + 3 * 4),
            0,
        )
        self.assert_pipe_resources_unused(cpu)

    def test_writer_close_drains_buffer_then_returns_eof_and_frees_pipe(self):
        cpu = self.make_cpu()
        self.assertEqual(self.run_pipe(cpu), 0)
        read_fd = cpu.mem_read_u32(USER_FDS)
        write_fd = cpu.mem_read_u32(USER_FDS + 4)
        read_file = cpu.mem_read_u32(FD_TABLE_ADDRESS + read_fd * 4)
        pipe_inode = cpu.mem_read_u32(read_file)
        pipe_pointer = cpu.mem_read_u32(pipe_inode + 4)

        payload = b"last-bytes"
        cpu.physical_memory[
            USER_WRITE_BUFFER:USER_WRITE_BUFFER + len(payload)
        ] = payload
        self.assertEqual(
            self.run_vfs_call(
                cpu,
                "VFS_WRITE",
                (write_fd, USER_WRITE_BUFFER, len(payload)),
            ),
            len(payload),
        )
        self.assertEqual(
            self.run_vfs_call(cpu, "VFS_CLOSE", (write_fd,)),
            0,
        )
        self.assertEqual(
            cpu.mem_read_u32(pipe_pointer + PIPE_WRITERS),
            0,
        )
        self.assertEqual(
            self.run_vfs_call(
                cpu,
                "VFS_READ",
                (read_fd, USER_READ_BUFFER, len(payload)),
            ),
            len(payload),
        )
        self.assertEqual(
            bytes(
                cpu.physical_memory[
                    USER_READ_BUFFER:USER_READ_BUFFER + len(payload)
                ]
            ),
            payload,
        )
        self.assertEqual(
            self.run_vfs_call(
                cpu,
                "VFS_READ",
                (read_fd, USER_READ_BUFFER, len(payload)),
            ),
            0,
        )
        self.assertEqual(
            self.run_vfs_call(cpu, "VFS_CLOSE", (read_fd,)),
            0,
        )
        self.assertEqual(
            cpu.mem_read_u32(pipe_pointer + PIPE_READERS),
            0,
        )
        self.assert_pipe_resources_unused(cpu)

    def test_writer_returns_broken_pipe_after_last_reader_closes(self):
        cpu = self.make_cpu()
        self.assertEqual(self.run_pipe(cpu), 0)
        read_fd = cpu.mem_read_u32(USER_FDS)
        write_fd = cpu.mem_read_u32(USER_FDS + 4)
        self.assertEqual(
            self.run_vfs_call(cpu, "VFS_CLOSE", (read_fd,)),
            0,
        )
        self.assertEqual(
            self.run_vfs_call(
                cpu,
                "VFS_WRITE",
                (write_fd, USER_WRITE_BUFFER, 1),
            ),
            ERR_PIPE & 0xFFFFFFFF,
        )
        self.assertEqual(
            self.run_vfs_call(cpu, "VFS_CLOSE", (write_fd,)),
            0,
        )
        self.assert_pipe_resources_unused(cpu)


if __name__ == "__main__":
    unittest.main()
