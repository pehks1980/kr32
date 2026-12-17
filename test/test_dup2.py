import contextlib
import io
from pathlib import Path
import unittest

import sys

PROJECT_ROOT = Path(__file__).resolve().parent.parent
print(f"PROJECT_ROOT: {PROJECT_ROOT}")
sys.path.insert(0, str(PROJECT_ROOT)) 
#insert the project root to sys.path so that we can import modules from the project
#print(f"PROJECT_ROOT: {PROJECT_ROOT}")
from tools.assembler import Assembler
from tools.preprocess_cmacros import Preprocessor
from vmp import CPU


#PROJECT_ROOT = Path(__file__).resolve().parents[1]
TF_R1 = 76
TF_R2 = 72
TASK_FD_TABLE = 24
FILE_REFCNT = 12
MAX_FDS = 120
ERR_BADF = -9
FD_TABLE_ADDRESS = 0x600000
SOURCE_FILE_ADDRESS = 0x601000
TRAPFRAME_ADDRESS = 0x700000

# 
class Dup2SyscallTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = (PROJECT_ROOT / "kernelshed.asm").read_text(
            encoding="utf-8"
        )
        expanded = Preprocessor(PROJECT_ROOT).process(source.splitlines())
        cls.assembler = Assembler()
        with contextlib.redirect_stdout(io.StringIO()):
            cls.assembler.build(expanded, write_output=False)
    # test run_dup2:
    def run_dup2(self, oldfd, newfd, target_file_pointer=None):
        cpu = CPU()
        cpu.physical_memory[:len(self.assembler.memory)] = bytes(
            self.assembler.memory
        )

        labels = self.assembler.labels
        cpu.mem_write_u32(labels["CURRENT_TASK"], 0)
        cpu.mem_write_u32(
            labels["TASKS"] + TASK_FD_TABLE,
            FD_TABLE_ADDRESS,
        )
        for descriptor, file_pointer in (
            (0, labels["FILE_STDIN"]),
            (1, labels["FILE_STDOUT"]),
            (2, labels["FILE_STDERR"]),
            (3, SOURCE_FILE_ADDRESS),
        ):
            cpu.mem_write_u32(
                FD_TABLE_ADDRESS + descriptor * 4,
                file_pointer,
            )
        if target_file_pointer is not None:
            cpu.mem_write_u32(
                FD_TABLE_ADDRESS + newfd * 4,
                target_file_pointer,
            )
            cpu.mem_write_u32(target_file_pointer, 0)
            cpu.mem_write_u32(
                target_file_pointer + FILE_REFCNT,
                1,
            )
        cpu.mem_write_u32(
            SOURCE_FILE_ADDRESS + FILE_REFCNT,
            1,
        )
        cpu.mem_write_u32(TRAPFRAME_ADDRESS + TF_R1, oldfd)
        cpu.mem_write_u32(TRAPFRAME_ADDRESS + TF_R2, newfd)
        cpu.setr(cpu.SP_REG, TRAPFRAME_ADDRESS)
        cpu.breakpoints.add(labels["TRAP_RESTORE"])
        cpu.quiet = True
        cpu.run(
            start=labels["SYSCALL_DUP2"],
            max_steps=1_000,
        )

        self.assertEqual(
            cpu.stop_reason,
            ("breakpoint", labels["TRAP_RESTORE"]),
        )
        return cpu
    # test_dup_source
    def test_duplicates_source_onto_existing_standard_descriptor(self):
        cpu = self.run_dup2(3, 1)

        self.assertEqual(cpu.mem_read_u32(TRAPFRAME_ADDRESS + TF_R1), 1)
        self.assertEqual(
            cpu.mem_read_u32(FD_TABLE_ADDRESS + 4),
            SOURCE_FILE_ADDRESS,
        )
        self.assertEqual(
            cpu.mem_read_u32(SOURCE_FILE_ADDRESS + FILE_REFCNT),
            2,
        )

    def test_replacing_open_descriptor_releases_its_file_reference(self):
        target_file = self.assembler.labels["FILE_POOL"]
        cpu = self.run_dup2(3, 4, target_file)

        self.assertEqual(cpu.mem_read_u32(TRAPFRAME_ADDRESS + TF_R1), 4)
        self.assertEqual(
            cpu.mem_read_u32(FD_TABLE_ADDRESS + 4 * 4),
            SOURCE_FILE_ADDRESS,
        )
        self.assertEqual(
            cpu.mem_read_u32(SOURCE_FILE_ADDRESS + FILE_REFCNT),
            2,
        )
        self.assertEqual(
            cpu.mem_read_u32(target_file + FILE_REFCNT),
            0,
        )

    def test_same_descriptor_returns_without_changing_reference_count(self):
        cpu = self.run_dup2(3, 3)

        self.assertEqual(cpu.mem_read_u32(TRAPFRAME_ADDRESS + TF_R1), 3)
        self.assertEqual(
            cpu.mem_read_u32(SOURCE_FILE_ADDRESS + FILE_REFCNT),
            1,
        )

    def test_invalid_descriptors_return_badf_without_replacing_target(self):
        for oldfd, newfd in (
            (MAX_FDS, 1),
            (4, 1),
            (3, MAX_FDS),
        ):
            with self.subTest(oldfd=oldfd, newfd=newfd):
                cpu = self.run_dup2(oldfd, newfd)

                self.assertEqual(
                    cpu.mem_read_u32(TRAPFRAME_ADDRESS + TF_R1),
                    ERR_BADF & 0xFFFFFFFF,
                )
                self.assertEqual(
                    cpu.mem_read_u32(FD_TABLE_ADDRESS + 4),
                    self.assembler.labels["FILE_STDOUT"],
                )
                self.assertEqual(
                    cpu.mem_read_u32(SOURCE_FILE_ADDRESS + FILE_REFCNT),
                    1,
                )


if __name__ == "__main__":
    unittest.main()
