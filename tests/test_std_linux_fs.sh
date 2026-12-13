#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HOST_ARCH="$(uname -m)"
QEMU_X64="${QEMU_X64:-$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)}"
QEMU_A64="${QEMU_A64:-$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)}"

TMP="$(mktemp -d /tmp/opencode/test_std_linux_fs.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (aapcs64 & sysv_x64 + std/os/fs.asm across all OS ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/linux_fs.asm" as lfs
import "std/cli.asm" as cli
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

cat > "$TMP/import_only_fs.asm" <<'EOF'
import "std/os/fs.asm" as os_fs
EOF

for target in aapcs64 sysv_x64 darwin_a64 win64_x64 win64_a64; do
    "$KY" build --target "$target" "$TMP/import_only_fs.asm" -o "$TMP/imp_fs_${target}.bin"
    sz=$(wc -c < "$TMP/imp_fs_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: std/os/fs.asm import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64, sysv_x64 (and std/os/fs.asm across all 5 OS ABIs)."

echo "=== 2. Build Full Dual-Arch Test Fixture ==="
cat > "$TMP/test_linux_fs_cli.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux_fs.asm" as lfs
import "std/cli.asm" as cli

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit lfs.text
emit cli.text

contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract cstr_eq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract mem_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract classify_walk_entry
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 64
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

align 4
sys_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

// fail_code(arg0=code) -> exits with code
fail_code:
    do
        tail_invoke sys_exit
    end

// cstr_eq(arg0=a, arg1=b) -> ret0=1 if equal, 0 else
cstr_eq:
    do
        let a @ abi.arg0, b @ abi.arg1
        let idx @ abi.arg2, c1 @ abi.arg3, c2 @ abi.arg4
        let res @ abi.ret0
        idx = 0
        repeat
            c1 = mem8[a + idx]
            c2 = mem8[b + idx]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            if c1:32 == 0 then
                res = 1
                ret
            end
            idx += 1
        until idx <s 0
        res = 0
        ret
    end

// mem_eq(arg0=a, arg1=b, arg2=len) -> ret0=1 if equal, 0 else
mem_eq:
    do
        let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
        let res @ abi.ret0
        idx = 0
        while idx <u len do
            c1 = mem8[a + idx]
            c2 = mem8[b + idx]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            idx += 1
        end
        res = 1
        ret
    end

// classify_walk_entry(arg0=*DirWalkEntry) -> ret0=bitmask (1<<0..1<<8) or 0 if invalid/unexpected
classify_walk_entry:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let ent @ abi.s0, p @ abi.s1, plen @ abi.s2, dt @ abi.s3, dep @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ent = a0
            p = mem64[ent + lfs.DirWalkEntry.path_ptr]
            plen = mem32[ent + lfs.DirWalkEntry.path_len]
            dt = mem8[ent + lfs.DirWalkEntry.d_type]
            dep = mem8[ent + lfs.DirWalkEntry.depth]
            a2 = mem64[ent + lfs.DirWalkEntry.d_ino]
            res = 0
            if a2 ~= 0 then
                // 0x001: "walkroot/a_before.txt" (len 21, DT_REG, depth 0)
                a0 = p
                addr.near @a1, s_w_a
                invoke cstr_eq
                if res == 1 then
                    res = 0
                    if plen == 21 then
                        if dt == sys.DT_REG then
                            if dep == 0 then
                                res = 0x001
                            end
                        end
                    end
                else
                    // 0x002: "walkroot/b_mid" (len 14, DT_DIR, depth 0)
                    a0 = p
                    addr.near @a1, s_w_b
                    invoke cstr_eq
                    if res == 1 then
                        res = 0
                        if plen == 14 then
                            if dt == sys.DT_DIR then
                                if dep == 0 then
                                    res = 0x002
                                end
                            end
                        end
                    else
                        // 0x004: "walkroot/b_mid/nested.txt" (len 25, DT_REG, depth 1)
                        a0 = p
                        addr.near @a1, s_w_nested
                        invoke cstr_eq
                        if res == 1 then
                            res = 0
                            if plen == 25 then
                                if dt == sys.DT_REG then
                                    if dep == 1 then
                                        res = 0x004
                                    end
                                end
                            end
                        else
                            // 0x008: "walkroot/b_mid/deep" (len 19, DT_DIR, depth 1)
                            a0 = p
                            addr.near @a1, s_w_deep
                            invoke cstr_eq
                            if res == 1 then
                                res = 0
                                if plen == 19 then
                                    if dt == sys.DT_DIR then
                                        if dep == 1 then
                                            res = 0x008
                                        end
                                    end
                                end
                            else
                                // 0x010: "walkroot/b_mid/deep/leaf.txt" (len 28, DT_REG, depth 2)
                                a0 = p
                                addr.near @a1, s_w_leaf
                                invoke cstr_eq
                                if res == 1 then
                                    res = 0
                                    if plen == 28 then
                                        if dt == sys.DT_REG then
                                            if dep == 2 then
                                                res = 0x010
                                            end
                                        end
                                    end
                                else
                                    // 0x020: "walkroot/c_after.txt" (len 20, DT_REG, depth 0)
                                    a0 = p
                                    addr.near @a1, s_w_c
                                    invoke cstr_eq
                                    if res == 1 then
                                        res = 0
                                        if plen == 20 then
                                            if dt == sys.DT_REG then
                                                if dep == 0 then
                                                    res = 0x020
                                                end
                                            end
                                        end
                                    else
                                        // 0x040: "walkroot/d_after2.txt" (len 21, DT_REG, depth 0)
                                        a0 = p
                                        addr.near @a1, s_w_d
                                        invoke cstr_eq
                                        if res == 1 then
                                            res = 0
                                            if plen == 21 then
                                                if dt == sys.DT_REG then
                                                    if dep == 0 then
                                                        res = 0x040
                                                    end
                                                end
                                            end
                                        else
                                            // 0x080: "walkroot/e_after3.txt" (len 21, DT_REG, depth 0)
                                            a0 = p
                                            addr.near @a1, s_w_e
                                            invoke cstr_eq
                                            if res == 1 then
                                                res = 0
                                                if plen == 21 then
                                                    if dt == sys.DT_REG then
                                                        if dep == 0 then
                                                            res = 0x080
                                                        end
                                                    end
                                                end
                                            else
                                                // 0x100: "walkroot/sym_loop" (len 17, DT_LNK, depth 0)
                                                a0 = p
                                                addr.near @a1, s_w_sym
                                                invoke cstr_eq
                                                if res == 1 then
                                                    res = 0
                                                    if plen == 17 then
                                                        if dt == sys.DT_LNK then
                                                            if dep == 0 then
                                                                res = 0x100
                                                            end
                                                        end
                                                    end
                                                else
                                                    res = 0
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0, ok @ abi.ret1
        let fd @ abi.s0, nread @ abi.s1, off @ abi.s2, rec @ abi.s3, found @ abi.s4
        let real_envp @ abi.s5

        // Capture Linux startup stack pointer BEFORE frame save modifies sp
        if_arch x86
            mov @real_envp, rsp
        elseif_arch aarch64
            mov @real_envp, sp
        end
        // Compute real_envp = init_sp + (argc + 2) * 8
        a0 = mem64[real_envp]
        a0 += 2
        a0 <<= 3
        real_envp += a0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(how: sys.OpenHow), align 16
            // 1. mkdirat(AT_FDCWD, "tdir", 0755)
            a0 = sys.AT_FDCWD
            addr.near @a1, s_dir
            a2 = 0x1ed
            invoke lfs.mkdirat
            if res ~= 0 then
                a0 = 1
                invoke fail_code
            end

            // 2. file_exists("tdir/a.txt") == 0 before creation
            addr.near @a0, s_file_a
            invoke lfs.file_exists
            if res ~= 0 then
                a0 = 2
                invoke fail_code
            end

            // 3. write_file_all("tdir/a.txt", "hello world!", 12) == 0
            addr.near @a0, s_file_a
            addr.near @a1, s_payload
            a2 = 12
            invoke lfs.write_file_all
            if res ~= 0 then
                a0 = 3
                invoke fail_code
            end

            // 4. file_exists("tdir/a.txt") == 1 after creation
            addr.near @a0, s_file_a
            invoke lfs.file_exists
            if res ~= 1 then
                a0 = 4
                invoke fail_code
            end

            // 5. read_file_buf("tdir/a.txt", rw_buf, 64) == 12 and matches payload
            addr.near @a0, s_file_a
            addr.near @a1, rw_buf
            a2 = 64
            invoke lfs.read_file_buf
            if res ~= 12 then
                a0 = 5
                invoke fail_code
            end
            addr.near @a0, rw_buf
            addr.near @a1, s_payload
            a2 = 12
            invoke mem_eq
            if res ~= 1 then
                a0 = 6
                invoke fail_code
            end

            // 6. read_file_buf with cap=8 (< 12) returns -ENOSPC
            addr.near @a0, s_file_a
            addr.near @a1, rw_buf
            a2 = 8
            invoke lfs.read_file_buf
            a1 = -sys.ENOSPC
            if res ~= a1 then
                a0 = 7
                invoke fail_code
            end

            // 7. read_file_buf with exact cap=12 succeeds and returns 12
            addr.near @a0, s_file_a
            addr.near @a1, rw_buf
            a2 = 12
            invoke lfs.read_file_buf
            if res ~= 12 then
                a0 = 8
                invoke fail_code
            end

            // 8. Open "tdir/a.txt" O_RDWR, lseek to 2, pwrite64 at offset 6 ("SAPPHIRE", 6),
            //    verify lseek(fd, 0, SEEK_CUR) is STILL 2, pread64 at offset 0 (12 bytes) == "hello SAPPHIRE",
            //    verify lseek(fd, 0, SEEK_CUR) is STILL 2, fsync & fdatasync == 0, close fd.
            a0 = sys.AT_FDCWD
            addr.near @a1, s_file_a
            a2 = sys.O_RDWR
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                a0 = 9
                invoke fail_code
            end
            fd = res

            a0 = fd
            a1 = 2
            a2 = sys.SEEK_SET
            invoke lfs.lseek
            if res ~= 2 then
                a0 = 10
                invoke fail_code
            end

            a0 = fd
            addr.near @a1, s_patch
            a2 = 6
            a3 = 6
            invoke lfs.pwrite64
            if res ~= 6 then
                a0 = 11
                invoke fail_code
            end

            // Verify cursor unchanged after pwrite64
            a0 = fd
            a1 = 0
            a2 = sys.SEEK_CUR
            invoke lfs.lseek
            if res ~= 2 then
                a0 = 12
                invoke fail_code
            end

            // pread64 at offset 0
            a0 = fd
            addr.near @a1, rw_buf
            a2 = 12
            a3 = 0
            invoke lfs.pread64
            if res ~= 12 then
                a0 = 13
                invoke fail_code
            end
            addr.near @a0, rw_buf
            addr.near @a1, s_patched
            a2 = 12
            invoke mem_eq
            if res ~= 1 then
                a0 = 14
                invoke fail_code
            end

            // Verify cursor unchanged after pread64
            a0 = fd
            a1 = 0
            a2 = sys.SEEK_CUR
            invoke lfs.lseek
            if res ~= 2 then
                a0 = 15
                invoke fail_code
            end

            // fsync and fdatasync
            a0 = fd
            invoke lfs.fsync
            if res ~= 0 then
                a0 = 16
                invoke fail_code
            end
            a0 = fd
            invoke lfs.fdatasync
            if res ~= 0 then
                a0 = 17
                invoke fail_code
            end

            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // 9. getdents64 on "tdir" finding "a.txt"
            a0 = sys.AT_FDCWD
            addr.near @a1, s_dir
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                a0 = 18
                invoke fail_code
            end
            fd = res

            a0 = fd
            addr.near @a1, rw_buf
            a2 = 1024
            invoke lfs.getdents64
            if res <=s 0 then
                a0 = 19
                invoke fail_code
            end
            nread = res
            off = 0
            found = 0
            while off <s nread do
                addr.near @rec, rw_buf
                rec += off
                a0 = rec
                a0 += lfs.LinuxDirent64.SIZE
                addr.near @a1, s_name_a
                invoke cstr_eq
                if res == 1 then
                    found = 1
                    break
                end
                a0 = mem16[rec + lfs.LinuxDirent64.d_reclen]
                if a0 == 0 then
                    break
                end
                off += a0
            end
            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end
            if found ~= 1 then
                a0 = 20
                invoke fail_code
            end

            // 10. renameat2("tdir/a.txt" -> "tdir/b.txt")
            a0 = sys.AT_FDCWD
            addr.near @a1, s_file_a
            a2 = sys.AT_FDCWD
            addr.near @a3, s_file_b
            a4 = 0
            invoke lfs.renameat2
            if res ~= 0 then
                a0 = 21
                invoke fail_code
            end
            addr.near @a0, s_file_a
            invoke lfs.file_exists
            if res ~= 0 then
                a0 = 22
                invoke fail_code
            end
            addr.near @a0, s_file_b
            invoke lfs.file_exists
            if res ~= 1 then
                a0 = 23
                invoke fail_code
            end

            // 11. unlinkat file + AT_REMOVEDIR dir
            a0 = sys.AT_FDCWD
            addr.near @a1, s_file_b
            a2 = 0
            invoke lfs.unlinkat
            if res ~= 0 then
                a0 = 24
                invoke fail_code
            end
            a0 = sys.AT_FDCWD
            addr.near @a1, s_dir
            a2 = sys.AT_REMOVEDIR
            invoke lfs.unlinkat
            if res ~= 0 then
                a0 = 25
                invoke fail_code
            end

            // 12. getcwd + chdir
            addr.near @a0, rw_buf
            a1 = 512
            invoke lfs.getcwd
            if res <=s 0 then
                a0 = 26
                invoke fail_code
            end
            addr.near @a0, rw_buf
            a1 = mem8[a0]
            if a1:32 ~= '/' then
                a0 = 27
                invoke fail_code
            end
            addr.near @a0, rw_buf
            invoke lfs.chdir
            if res ~= 0 then
                a0 = 28
                invoke fail_code
            end

            // 13. readlinkat("/proc/self/exe")
            a0 = sys.AT_FDCWD
            addr.near @a1, s_proc_exe
            addr.near @a2, rw_buf
            a3 = 256
            invoke lfs.readlinkat
            if res <=s 0 then
                a0 = 29
                invoke fail_code
            end

            // 14. pipe2 read/write round-trip
            addr.near @a0, rw_pipefds
            a1 = 0
            invoke lfs.pipe2
            if res ~= 0 then
                a0 = 30
                invoke fail_code
            end
            addr.near @rec, rw_pipefds
            fd = mem32[rec + 4]             // write end
            a0 = fd
            addr.near @a1, s_pipe_msg
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_WRITE
            elseif_arch aarch64
                sys_trap sys.SYS_WRITE
            end
            if res ~= 8 then
                a0 = 31
                invoke fail_code
            end
            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            addr.near @rec, rw_pipefds
            fd = mem32[rec]                 // read end
            a0 = fd
            addr.near @a1, rw_buf
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            if res ~= 8 then
                a0 = 32
                invoke fail_code
            end
            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            addr.near @a0, rw_buf
            addr.near @a1, s_pipe_msg
            a2 = 8
            invoke mem_eq
            if res ~= 1 then
                a0 = 33
                invoke fail_code
            end

            // 15. -EBADF error propagation
            a0 = -1
            invoke lfs.fsync
            a1 = -sys.EBADF
            if res ~= a1 then
                a0 = 34
                invoke fail_code
            end
            a0 = -1
            a1 = 0
            a2 = sys.SEEK_SET
            invoke lfs.lseek
            a1 = -sys.EBADF
            if res ~= a1 then
                a0 = 35
                invoke fail_code
            end
            a0 = -1
            addr.near @a1, rw_buf
            a2 = 4
            a3 = 0
            invoke lfs.pread64
            a1 = -sys.EBADF
            if res ~= a1 then
                a0 = 36
                invoke fail_code
            end

            // 16. std/cli.asm tests: has_flag
            // argv = ["prog", "-v", "--out-dir=nope", "--out", "a.bin", "--mode=fast", "--", "--after", "--k=v"]
            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_v
            invoke cli.has_flag
            if res ~= 1 then
                a0 = 40
                invoke fail_code
            end

            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_missing
            invoke cli.has_flag
            if res ~= 0 then
                a0 = 41
                invoke fail_code
            end

            // Flag after "--" must NOT match
            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_after
            invoke cli.has_flag
            if res ~= 0 then
                a0 = 42
                invoke fail_code
            end

            // 17. find_flag: "--out a.bin" (skips "--out-dir=nope" prefix collision)
            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_out
            invoke cli.find_flag
            if res == 0 then
                a0 = 43
                invoke fail_code
            end
            a0 := res
            addr.near @a1, s_val_abin
            invoke cstr_eq
            if res ~= 1 then
                a0 = 44
                invoke fail_code
            end

            // find_flag: "--mode=fast"
            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_mode
            invoke cli.find_flag
            if res == 0 then
                a0 = 45
                invoke fail_code
            end
            a0 := res
            addr.near @a1, s_val_fast
            invoke cstr_eq
            if res ~= 1 then
                a0 = 46
                invoke fail_code
            end

            // find_flag: missing
            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_missing
            invoke cli.find_flag
            if res ~= 0 then
                a0 = 47
                invoke fail_code
            end

            // find_flag: after "--" must NOT match
            a0 = 9
            addr.near @a1, test_argv
            addr.near @a2, s_flag_k
            invoke cli.find_flag
            if res ~= 0 then
                a0 = 48
                invoke fail_code
            end

            // 18. env_get: present, prefix-collision non-match, missing
            addr.near @a0, test_envp
            addr.near @a1, s_key_foo
            invoke cli.env_get
            if res == 0 then
                a0 = 49
                invoke fail_code
            end
            a0 := res
            addr.near @a1, s_val_real
            invoke cstr_eq
            if res ~= 1 then
                a0 = 50
                invoke fail_code
            end

            // Prefix collision only ("BAR_EXTRA=1", searching "BAR" -> 0)
            addr.near @a0, test_envp
            addr.near @a1, s_key_bar
            invoke cli.env_get
            if res ~= 0 then
                a0 = 51
                invoke fail_code
            end

            // Missing key -> 0
            addr.near @a0, test_envp
            addr.near @a1, s_key_missing
            invoke cli.env_get
            if res ~= 0 then
                a0 = 52
                invoke fail_code
            end

            // 18b. cmdline_has_flag & cmdline_find_flag (single-string cmdline)
            addr.near @a0, s_cmdline_test
            addr.near @a1, s_flag_vsync
            invoke cli.cmdline_has_flag
            if res ~= 1 then
                a0 = 240
                invoke fail_code
            end

            addr.near @a0, s_cmdline_test
            addr.near @a1, s_flag_missing
            invoke cli.cmdline_has_flag
            if res ~= 0 then
                a0 = 241
                invoke fail_code
            end

            // Quoted value with spaces: --out "a b/c.ppm"
            addr.near @a0, s_cmdline_test
            addr.near @a1, s_flag_out
            addr.near @a2, rw_buf
            a3 = 64
            invoke cli.cmdline_find_flag
            if res == 0 then
                a0 = 242
                invoke fail_code
            end
            a0 := res
            addr.near @a1, s_val_quoted
            invoke cstr_eq
            if res ~= 1 then
                a0 = 243
                invoke fail_code
            end

            // '=' delimiter: --mode=fast
            addr.near @a0, s_cmdline_test
            addr.near @a1, s_flag_mode
            addr.near @a2, rw_buf
            a3 = 64
            invoke cli.cmdline_find_flag
            if res == 0 then
                a0 = 244
                invoke fail_code
            end
            a0 := res
            addr.near @a1, s_val_fast
            invoke cstr_eq
            if res ~= 1 then
                a0 = 245
                invoke fail_code
            end

            // Missing flag -> 0
            addr.near @a0, s_cmdline_test
            addr.near @a1, s_flag_missing
            addr.near @a2, rw_buf
            a3 = 64
            invoke cli.cmdline_find_flag
            if res ~= 0 then
                a0 = 246
                invoke fail_code
            end

            // out_cap < 2 -> 0
            addr.near @a0, s_cmdline_test
            addr.near @a1, s_flag_mode
            addr.near @a2, rw_buf
            a3 = 1
            invoke cli.cmdline_find_flag
            if res ~= 0 then
                a0 = 247
                invoke fail_code
            end

            // 19. openat2 (RESOLVE_BENEATH, RESOLVE_NO_SYMLINKS, RESOLVE_NO_MAGICLINKS, short size -> -EINVAL)
            // Pre-created directory layout in CWD: oa2/sub/{ok.txt, sym.txt -> ok.txt}, oa2/outside.txt
            a0 = sys.AT_FDCWD
            addr.near @a1, s_oa2_sub
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                a0 = 53
                invoke fail_code
            end
            fd = res

            // 19a. openat2(dirfd, "ok.txt", RESOLVE_BENEATH) -> fd >= 0
            a0 = sys.O_RDONLY
            mem64[stack + frame.how + sys.OpenHow.flags] = a0
            a0 = 0
            mem64[stack + frame.how + sys.OpenHow.mode] = a0
            a0 = sys.RESOLVE_BENEATH
            mem64[stack + frame.how + sys.OpenHow.resolve] = a0

            a0 = fd
            addr.near @a1, s_oa2_ok
            addr_stack @a2, frame.how
            a3 = sys.OpenHow.SIZE
            invoke lfs.openat2
            if res <s 0 then
                a0 = 54
                invoke fail_code
            end
            off = res
            a0 = off
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // 19b. openat2(dirfd, "../outside.txt", RESOLVE_BENEATH) -> -EXDEV
            a0 = fd
            addr.near @a1, s_oa2_esc
            addr_stack @a2, frame.how
            a3 = sys.OpenHow.SIZE
            invoke lfs.openat2
            movi @a1, -sys.EXDEV
            if res ~= a1 then
                a0 = 55
                invoke fail_code
            end

            // 19c. openat2(dirfd, "sym.txt", RESOLVE_NO_SYMLINKS) -> -ELOOP
            a0 = sys.RESOLVE_NO_SYMLINKS
            mem64[stack + frame.how + sys.OpenHow.resolve] = a0
            a0 = fd
            addr.near @a1, s_oa2_sym
            addr_stack @a2, frame.how
            a3 = sys.OpenHow.SIZE
            invoke lfs.openat2
            movi @a1, -sys.ELOOP
            if res ~= a1 then
                a0 = 56
                invoke fail_code
            end

            // 19d. openat2(AT_FDCWD, "/proc/self/exe", RESOLVE_NO_MAGICLINKS) -> -ELOOP
            a0 = sys.RESOLVE_NO_MAGICLINKS
            mem64[stack + frame.how + sys.OpenHow.resolve] = a0
            a0 = sys.AT_FDCWD
            addr.near @a1, s_proc_exe
            addr_stack @a2, frame.how
            a3 = sys.OpenHow.SIZE
            invoke lfs.openat2
            movi @a1, -sys.ELOOP
            if res ~= a1 then
                a0 = 57
                invoke fail_code
            end

            // 19e. openat2 with short size (8 < 24) -> -EINVAL
            a0 = fd
            addr.near @a1, s_oa2_ok
            addr_stack @a2, frame.how
            a3 = 8
            invoke lfs.openat2
            movi @a1, -sys.EINVAL
            if res ~= a1 then
                a0 = 58
                invoke fail_code
            end

            // Close oa2/sub dirfd
            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // 20. flock: two independent open file descriptions on oa2/sub/ok.txt
            a0 = sys.AT_FDCWD
            addr.near @a1, s_oa2_ok_full
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                a0 = 59
                invoke fail_code
            end
            fd = res

            a0 = sys.AT_FDCWD
            addr.near @a1, s_oa2_ok_full
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                a0 = 60
                invoke fail_code
            end
            off = res

            // Exclusive lock on fd1 succeeds
            a0 = fd
            a1 = sys.LOCK_EX | sys.LOCK_NB
            invoke lfs.flock
            if res ~= 0 then
                a0 = 61
                invoke fail_code
            end

            // Contending non-blocking EX and SH locks on fd2 fail with -EWOULDBLOCK
            a0 = off
            a1 = sys.LOCK_EX | sys.LOCK_NB
            invoke lfs.flock
            movi @a1, -sys.EWOULDBLOCK
            if res ~= a1 then
                a0 = 62
                invoke fail_code
            end

            a0 = off
            a1 = sys.LOCK_SH | sys.LOCK_NB
            invoke lfs.flock
            movi @a1, -sys.EWOULDBLOCK
            if res ~= a1 then
                a0 = 63
                invoke fail_code
            end

            // Unlock fd1, then both acquire LOCK_SH concurrently
            a0 = fd
            a1 = sys.LOCK_UN
            invoke lfs.flock
            if res ~= 0 then
                a0 = 64
                invoke fail_code
            end

            a0 = fd
            a1 = sys.LOCK_SH | sys.LOCK_NB
            invoke lfs.flock
            if res ~= 0 then
                a0 = 65
                invoke fail_code
            end

            a0 = off
            a1 = sys.LOCK_SH | sys.LOCK_NB
            invoke lfs.flock
            if res ~= 0 then
                a0 = 66
                invoke fail_code
            end

            // Unlock both + bad fd -> -EBADF
            a0 = fd
            a1 = sys.LOCK_UN
            invoke lfs.flock
            a0 = off
            a1 = sys.LOCK_UN
            invoke lfs.flock

            a0 = -1
            a1 = sys.LOCK_EX | sys.LOCK_NB
            invoke lfs.flock
            movi @a1, -sys.EBADF
            if res ~= a1 then
                a0 = 67
                invoke fail_code
            end

            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end
            a0 = off
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // 21. auxv_get: real Linux startup envp AT_PAGESZ + synthetic edge cases
            a0 = real_envp
            a1 = sys.AT_PAGESZ
            invoke lfs.auxv_get
            if ok ~= 1 then
                a0 = 68
                invoke fail_code
            end
            movi @a2, 4096
            if res <u a2 then
                a0 = 69
                invoke fail_code
            end
            // Power-of-two page size check: (pagesz & (pagesz - 1)) == 0
            a1 = res
            a1 -= 1
            a1 &= res
            if a1 ~= 0 then
                a0 = 70
                invoke fail_code
            end

            // Synthetic: NULL envp -> (0, 0)
            a0 = 0
            a1 = sys.AT_PAGESZ
            invoke lfs.auxv_get
            if ok ~= 0 then
                a0 = 71
                invoke fail_code
            end
            if res ~= 0 then
                a0 = 72
                invoke fail_code
            end

            // Synthetic: AT_NULL request -> (0, 0)
            addr.near @a0, synth_env_auxv
            a1 = sys.AT_NULL
            invoke lfs.auxv_get
            if ok ~= 0 then
                a0 = 73
                invoke fail_code
            end

            // Synthetic: present tag with value 0 (AT_SECURE = 0) -> (0, 1)
            addr.near @a0, synth_env_auxv
            a1 = sys.AT_SECURE
            invoke lfs.auxv_get
            if ok ~= 1 then
                a0 = 74
                invoke fail_code
            end
            if res ~= 0 then
                a0 = 75
                invoke fail_code
            end

            // Synthetic: 64 KiB page size after empty envp -> (65536, 1)
            addr.near @a0, synth_empty_env_auxv
            a1 = sys.AT_PAGESZ
            invoke lfs.auxv_get
            if ok ~= 1 then
                a0 = 76
                invoke fail_code
            end
            movi @a2, 65536
            if res ~= a2 then
                a0 = 77
                invoke fail_code
            end

            // Synthetic: decoy tag after AT_NULL must NOT be found -> (0, 0)
            addr.near @a0, synth_empty_env_auxv
            a1 = sys.AT_CLKTCK
            invoke lfs.auxv_get
            if ok ~= 0 then
                a0 = 78
                invoke fail_code
            end
            if res ~= 0 then
                a0 = 79
                invoke fail_code
            end

            // 22. mmap_file_ro tests
            // 22a. Regular file with max_size=0 (unlimited): exact content + size + munmap
            addr.near @a0, s_mmap_reg
            a1 = 0
            invoke lfs.mmap_file_ro
            if res <=s 0 then
                a0 = 80
                invoke fail_code
            end
            if ok ~= 16 then
                a0 = 81
                invoke fail_code
            end
            fd = res                        // mapped addr
            nread = ok                      // mapped len
            a0 = fd
            addr.near @a1, s_mmap_expect
            a2 = 16
            invoke mem_eq
            if res ~= 1 then
                a0 = 82
                invoke fail_code
            end
            a0 = fd
            a1 = nread
            if_arch x86
                sys_trap sys.SYS_MUNMAP
            elseif_arch aarch64
                sys_trap sys.SYS_MUNMAP
            end
            if res ~= 0 then
                a0 = 83
                invoke fail_code
            end

            // 22b. Empty file -> (0, 0)
            addr.near @a0, s_mmap_empty
            a1 = 0
            invoke lfs.mmap_file_ro
            if res ~= 0 then
                a0 = 84
                invoke fail_code
            end
            if ok ~= 0 then
                a0 = 85
                invoke fail_code
            end

            // 22c. Exact max_size == 16 passes + munmap
            addr.near @a0, s_mmap_reg
            a1 = 16
            invoke lfs.mmap_file_ro
            if res <=s 0 then
                a0 = 86
                invoke fail_code
            end
            if ok ~= 16 then
                a0 = 87
                invoke fail_code
            end
            fd = res
            nread = ok
            a0 = fd
            addr.near @a1, s_mmap_expect
            a2 = 16
            invoke mem_eq
            if res ~= 1 then
                a0 = 88
                invoke fail_code
            end
            a0 = fd
            a1 = nread
            if_arch x86
                sys_trap sys.SYS_MUNMAP
            elseif_arch aarch64
                sys_trap sys.SYS_MUNMAP
            end
            if res ~= 0 then
                a0 = 89
                invoke fail_code
            end

            // 22d. max_size exceeded (15 < 16) -> (-ENOSPC, 0)
            addr.near @a0, s_mmap_reg
            a1 = 15
            invoke lfs.mmap_file_ro
            if ok ~= 0 then
                a0 = 91
                invoke fail_code
            end
            movi @a3, -sys.ENOSPC
            if res ~= a3 then
                a0 = 90
                invoke fail_code
            end

            // 22e. Directory -> (-EISDIR, 0)
            addr.near @a0, s_w_root
            a1 = 0
            invoke lfs.mmap_file_ro
            if ok ~= 0 then
                a0 = 93
                invoke fail_code
            end
            movi @a3, -sys.EISDIR
            if res ~= a3 then
                a0 = 92
                invoke fail_code
            end

            // 22f. Missing file -> (-ENOENT, 0)
            addr.near @a0, s_mmap_missing
            a1 = 0
            invoke lfs.mmap_file_ro
            if ok ~= 0 then
                a0 = 95
                invoke fail_code
            end
            movi @a3, -sys.ENOENT
            if res ~= a3 then
                a0 = 94
                invoke fail_code
            end

            // 23. DirWalker tests
            // 23a. Full recursive walk (max_depth=4) with siblings before/after subdir + symlink to dir
            addr.near @a0, rw_walker
            addr.near @a1, s_w_root
            addr.near @a2, rw_scratch
            movi @a3, 8192
            a4 = 4
            invoke lfs.dir_walk_init
            if res ~= 0 then
                a0 = 100
                invoke fail_code
            end
            found = 0                       // bitmask of visited entries
            nread = 0                       // total entries yielded
            while nread <u 64 do
                addr.near @a0, rw_walker
                addr.near @a1, rw_entry
                invoke lfs.dir_walk_next
                if res == 0 then
                    break
                end
                if res ~= 1 then
                    a0 = 101
                    invoke fail_code
                end
                nread += 1
                addr.near @a0, rw_entry
                invoke classify_walk_entry
                if res == 0 then
                    a0 = 102
                    invoke fail_code
                end
                a2 = found
                a2 &= res
                if a2 ~= 0 then
                    // Duplicate entry!
                    a0 = 103
                    invoke fail_code
                end
                found |= res
            end
            if nread ~= 9 then
                a0 = 104
                invoke fail_code
            end
            movi @a1, 0x1ff
            if found ~= a1 then
                a0 = 105
                invoke fail_code
            end
            // Verify walker closed cleanly (depth == 0)
            addr.near @rec, rw_walker
            a0 = mem32[rec + lfs.DirWalker.depth]
            if a0 ~= 0 then
                a0 = 106
                invoke fail_code
            end

            // 23b. max_depth=1 (root only, 6 immediate children, bitmask 0x1e3)
            // Also tests trailing slash stripping ("walkroot/")
            addr.near @a0, rw_walker
            addr.near @a1, s_w_root_slash
            addr.near @a2, rw_scratch
            movi @a3, 8192
            a4 = 1
            invoke lfs.dir_walk_init
            if res ~= 0 then
                a0 = 107
                invoke fail_code
            end
            found = 0
            nread = 0
            while nread <u 64 do
                addr.near @a0, rw_walker
                addr.near @a1, rw_entry
                invoke lfs.dir_walk_next
                if res == 0 then
                    break
                end
                if res ~= 1 then
                    a0 = 108
                    invoke fail_code
                end
                nread += 1
                addr.near @a0, rw_entry
                invoke classify_walk_entry
                if res == 0 then
                    a0 = 109
                    invoke fail_code
                end
                found |= res
            end
            if nread ~= 6 then
                a0 = 110
                invoke fail_code
            end
            movi @a1, 0x1e3
            if found ~= a1 then
                a0 = 111
                invoke fail_code
            end

            // 23c. max_depth=2 (root + 1 subdir level, 8 entries, excludes deep/leaf.txt, bitmask 0x1ef)
            addr.near @a0, rw_walker
            addr.near @a1, s_w_root
            addr.near @a2, rw_scratch
            movi @a3, 8192
            a4 = 2
            invoke lfs.dir_walk_init
            if res ~= 0 then
                a0 = 112
                invoke fail_code
            end
            found = 0
            nread = 0
            while nread <u 64 do
                addr.near @a0, rw_walker
                addr.near @a1, rw_entry
                invoke lfs.dir_walk_next
                if res == 0 then
                    break
                end
                if res ~= 1 then
                    a0 = 113
                    invoke fail_code
                end
                nread += 1
                addr.near @a0, rw_entry
                invoke classify_walk_entry
                if res == 0 then
                    a0 = 114
                    invoke fail_code
                end
                found |= res
            end
            if nread ~= 8 then
                a0 = 115
                invoke fail_code
            end
            movi @a1, 0x1ef
            if found ~= a1 then
                a0 = 116
                invoke fail_code
            end

            // 23d. Early-stop + dir_walk_close idempotency
            addr.near @a0, rw_walker
            addr.near @a1, s_w_root
            addr.near @a2, rw_scratch
            movi @a3, 8192
            a4 = 4
            invoke lfs.dir_walk_init
            if res ~= 0 then
                a0 = 117
                invoke fail_code
            end
            addr.near @a0, rw_walker
            addr.near @a1, rw_entry
            invoke lfs.dir_walk_next
            if res ~= 1 then
                a0 = 118
                invoke fail_code
            end
            addr.near @a0, rw_walker
            invoke lfs.dir_walk_close
            addr.near @a0, rw_walker
            invoke lfs.dir_walk_close
            addr.near @rec, rw_walker
            a0 = mem32[rec + lfs.DirWalker.depth]
            if a0 ~= 0 then
                a0 = 119
                invoke fail_code
            end
            addr.near @a0, rw_walker
            addr.near @a1, rw_entry
            invoke lfs.dir_walk_next
            if res ~= 0 then
                a0 = 120
                invoke fail_code
            end

            // 23e. Non-directory root -> -ENOTDIR
            addr.near @a0, rw_walker
            addr.near @a1, s_w_a
            addr.near @a2, rw_scratch
            movi @a3, 8192
            a4 = 4
            invoke lfs.dir_walk_init
            movi @a1, -sys.ENOTDIR
            if res ~= a1 then
                a0 = 121
                invoke fail_code
            end
            addr.near @a0, rw_walker
            invoke lfs.dir_walk_close

            // 23f. Invalid max_depth=0 -> -EINVAL, tiny scratch -> -ENOSPC
            addr.near @a0, rw_walker
            addr.near @a1, s_w_root
            addr.near @a2, rw_scratch
            movi @a3, 8192
            a4 = 0
            invoke lfs.dir_walk_init
            movi @a1, -sys.EINVAL
            if res ~= a1 then
                a0 = 122
                invoke fail_code
            end

            addr.near @a0, rw_walker
            addr.near @a1, s_w_root
            addr.near @a2, rw_scratch
            a3 = 64
            a4 = 4
            invoke lfs.dir_walk_init
            movi @a1, -sys.ENOSPC
            if res ~= a1 then
                a0 = 123
                invoke fail_code
            end

            // 24. read_file_jailed_buf & read_file_jailed tests
            // Open oa2/sub as root_fd
            a0 = sys.AT_FDCWD
            addr.near @a1, s_oa2_sub
            movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                a0 = 130
                invoke fail_code
            end
            fd = res

            // 24a. read_file_jailed_buf: valid regular file inside root (cap=64) -> 16 bytes
            a0 = fd
            addr.near @a1, s_jail_data
            addr.near @a2, rw_buf
            a3 = 64
            invoke lfs.read_file_jailed_buf
            if res ~= 16 then
                a0 = 131
                invoke fail_code
            end
            addr.near @a0, rw_buf
            addr.near @a1, s_mmap_expect
            a2 = 16
            invoke mem_eq
            if res ~= 1 then
                a0 = 132
                invoke fail_code
            end

            // 24b. read_file_jailed_buf: exact cap=16 succeeds
            a0 = fd
            addr.near @a1, s_jail_data
            addr.near @a2, rw_buf
            a3 = 16
            invoke lfs.read_file_jailed_buf
            if res ~= 16 then
                a0 = 133
                invoke fail_code
            end

            // 24c. read_file_jailed_buf: > cap (15 < 16) -> -EFBIG
            a0 = fd
            addr.near @a1, s_jail_data
            addr.near @a2, rw_buf
            a3 = 15
            invoke lfs.read_file_jailed_buf
            movi @a1, -sys.EFBIG
            if res ~= a1 then
                a0 = 134
                invoke fail_code
            end

            // 24d. read_file_jailed_buf: empty file (cap=64 and dst=0,cap=0) -> 0
            a0 = fd
            addr.near @a1, s_jail_empty
            addr.near @a2, rw_buf
            a3 = 64
            invoke lfs.read_file_jailed_buf
            if res ~= 0 then
                a0 = 135
                invoke fail_code
            end
            a0 = fd
            addr.near @a1, s_jail_empty
            a2 = 0
            a3 = 0
            invoke lfs.read_file_jailed_buf
            if res ~= 0 then
                a0 = 136
                invoke fail_code
            end

            // 24e. read_file_jailed_buf: symlink rejected (-ELOOP)
            a0 = fd
            addr.near @a1, s_oa2_sym
            addr.near @a2, rw_buf
            a3 = 64
            invoke lfs.read_file_jailed_buf
            movi @a1, -sys.ELOOP
            if res ~= a1 then
                a0 = 137
                invoke fail_code
            end

            // 24f. read_file_jailed_buf: ../ escape rejected (-EXDEV)
            a0 = fd
            addr.near @a1, s_oa2_esc
            addr.near @a2, rw_buf
            a3 = 64
            invoke lfs.read_file_jailed_buf
            movi @a1, -sys.EXDEV
            if res ~= a1 then
                a0 = 138
                invoke fail_code
            end

            // 24g. read_file_jailed_buf: directory rejected (-EISDIR)
            a0 = fd
            addr.near @a1, s_jail_dir
            addr.near @a2, rw_buf
            a3 = 64
            invoke lfs.read_file_jailed_buf
            movi @a1, -sys.EISDIR
            if res ~= a1 then
                a0 = 139
                invoke fail_code
            end

            // 24h. read_file_jailed_buf: invalid args (rel_path==0, dst==0&&cap>0) -> -EINVAL
            a0 = fd
            a1 = 0
            addr.near @a2, rw_buf
            a3 = 64
            invoke lfs.read_file_jailed_buf
            movi @a1, -sys.EINVAL
            if res ~= a1 then
                a0 = 140
                invoke fail_code
            end
            a0 = fd
            addr.near @a1, s_jail_data
            a2 = 0
            a3 = 16
            invoke lfs.read_file_jailed_buf
            movi @a1, -sys.EINVAL
            if res ~= a1 then
                a0 = 141
                invoke fail_code
            end

            // 24i. read_file_jailed: valid regular file (max_bytes=64) -> (buf >= 0, 16) + mem_eq + munmap
            a0 = fd
            addr.near @a1, s_jail_data
            a2 = 64
            invoke lfs.read_file_jailed
            if res <=s 0 then
                a0 = 142
                invoke fail_code
            end
            if ok ~= 16 then
                a0 = 143
                invoke fail_code
            end
            off = res
            nread = ok
            a0 = off
            addr.near @a1, s_mmap_expect
            a2 = 16
            invoke mem_eq
            if res ~= 1 then
                a0 = 144
                invoke fail_code
            end
            a0 = off
            a1 = nread
            sys_trap sys.SYS_MUNMAP
            if res ~= 0 then
                a0 = 145
                invoke fail_code
            end

            // 24j. read_file_jailed: > max_bytes (15 < 16) -> (-EFBIG, 0)
            a0 = fd
            addr.near @a1, s_jail_data
            a2 = 15
            invoke lfs.read_file_jailed
            if ok ~= 0 then
                a0 = 146
                invoke fail_code
            end
            movi @a1, -sys.EFBIG
            if res ~= a1 then
                a0 = 147
                invoke fail_code
            end

            // 24k. read_file_jailed: empty file -> (valid non-null buf > 0, 0) + munmap(buf, 4096)
            a0 = fd
            addr.near @a1, s_jail_empty
            a2 = 64
            invoke lfs.read_file_jailed
            if res <=s 0 then
                a0 = 148
                invoke fail_code
            end
            if ok ~= 0 then
                a0 = 149
                invoke fail_code
            end
            a0 := res
            movi @a1, 4096
            sys_trap sys.SYS_MUNMAP
            if res ~= 0 then
                a0 = 150
                invoke fail_code
            end

            // 24l. read_file_jailed: symlink (-ELOOP), ../ escape (-EXDEV), dir (-EISDIR), NULL path (-EINVAL)
            a0 = fd
            addr.near @a1, s_oa2_sym
            a2 = 64
            invoke lfs.read_file_jailed
            if ok ~= 0 then
                a0 = 151
                invoke fail_code
            end
            movi @a1, -sys.ELOOP
            if res ~= a1 then
                a0 = 152
                invoke fail_code
            end

            a0 = fd
            addr.near @a1, s_oa2_esc
            a2 = 64
            invoke lfs.read_file_jailed
            if ok ~= 0 then
                a0 = 153
                invoke fail_code
            end
            movi @a1, -sys.EXDEV
            if res ~= a1 then
                a0 = 154
                invoke fail_code
            end

            a0 = fd
            addr.near @a1, s_jail_dir
            a2 = 64
            invoke lfs.read_file_jailed
            if ok ~= 0 then
                a0 = 155
                invoke fail_code
            end
            movi @a1, -sys.EISDIR
            if res ~= a1 then
                a0 = 156
                invoke fail_code
            end

            a0 = fd
            a1 = 0
            a2 = 64
            invoke lfs.read_file_jailed
            if ok ~= 0 then
                a0 = 157
                invoke fail_code
            end
            movi @a1, -sys.EINVAL
            if res ~= a1 then
                a0 = 158
                invoke fail_code
            end

            // Close oa2/sub root_fd
            a0 = fd
            sys_trap sys.SYS_CLOSE

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

// ---- Read-only test strings & tables ----
s_dir:          byte "tdir", 0
s_file_a:       byte "tdir/a.txt", 0
s_file_b:       byte "tdir/b.txt", 0
s_name_a:       byte "a.txt", 0
s_payload:      byte "hello world!", 0
s_patch:        byte "SAPPHIRE", 0
s_patched:      byte "hello SAPPHIRE", 0
s_proc_exe:     byte "/proc/self/exe", 0
s_pipe_msg:     byte "PIPE1234", 0

s_arg0:         byte "prog", 0
s_flag_v:       byte "-v", 0
s_arg_outdir:   byte "--out-dir=nope", 0
s_flag_out:     byte "--out", 0
s_val_abin:     byte "a.bin", 0
s_arg_mode:     byte "--mode=fast", 0
s_flag_mode:    byte "--mode", 0
s_val_fast:     byte "fast", 0
s_dashdash:     byte "--", 0
s_flag_after:   byte "--after", 0
s_arg_after_kv: byte "--k=v", 0
s_flag_k:       byte "--k", 0
s_flag_missing: byte "--missing", 0

s_env0:         byte "FOO_PREFIX=wrong", 0
s_env1:         byte "BAR_EXTRA=1", 0
s_env2:         byte "FOO=real_val", 0
s_key_foo:      byte "FOO", 0
s_val_real:     byte "real_val", 0
s_key_bar:      byte "BAR", 0
s_key_missing:  byte "NOPE", 0
s_cmdline_test: byte "demo.exe --out \"a b/c.ppm\" --mode=fast --vsync", 0
s_flag_vsync:   byte "--vsync", 0
s_val_quoted:   byte "a b/c.ppm", 0
s_oa2_sub:      byte "oa2/sub", 0
s_oa2_ok:       byte "ok.txt", 0
s_oa2_ok_full:  byte "oa2/sub/ok.txt", 0
s_oa2_esc:      byte "../outside.txt", 0
s_oa2_sym:      byte "sym.txt", 0
s_jail_data:    byte "data.txt", 0
s_jail_empty:   byte "empty.txt", 0
s_jail_dir:     byte "sub_dir", 0
s_mmap_reg:     byte "mmap_reg.txt", 0
s_mmap_empty:   byte "mmap_empty.txt", 0
s_mmap_missing: byte "no_such_file.txt", 0
s_mmap_expect:  byte "0123456789ABCDEF", 0
s_w_root:       byte "walkroot", 0
s_w_root_slash: byte "walkroot/", 0
s_w_a:          byte "walkroot/a_before.txt", 0
s_w_b:          byte "walkroot/b_mid", 0
s_w_nested:     byte "walkroot/b_mid/nested.txt", 0
s_w_deep:       byte "walkroot/b_mid/deep", 0
s_w_leaf:       byte "walkroot/b_mid/deep/leaf.txt", 0
s_w_c:          byte "walkroot/c_after.txt", 0
s_w_d:          byte "walkroot/d_after2.txt", 0
s_w_e:          byte "walkroot/e_after3.txt", 0
s_w_sym:        byte "walkroot/sym_loop", 0

align 8
test_argv:
    qword s_arg0, s_flag_v, s_arg_outdir, s_flag_out, s_val_abin, s_arg_mode, s_dashdash, s_flag_after, s_arg_after_kv, 0
test_envp:
    qword s_env0, s_env1, s_env2, 0
synth_env_auxv:
    qword s_env0, 0
    qword sys.AT_SECURE, 0
    qword sys.AT_PAGESZ, 16384
    qword sys.AT_NULL, 0
synth_empty_env_auxv:
    qword 0
    qword sys.AT_PAGESZ, 65536
    qword sys.AT_NULL, 0
    qword sys.AT_CLKTCK, 100

align 0x1000
text_end:
rw_start:
rw_pipefds: fill 16, 0
rw_buf:     fill 2048, 0
align 8
rw_walker:  fill 64, 0
rw_entry:   fill 32, 0
rw_scratch: fill 8192, 0
file_end:
mem_end:
EOF

echo "=== 3. Multi-Target Contract Check (sysv_x64,aapcs64) ==="
set +e
CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/test_linux_fs_cli.asm" 2>&1)
CHECK_RC=$?
set -e
printf '%s\n' "$CHECK_OUT"
if [ "$CHECK_RC" -ne 0 ]; then
    echo "FAIL: sapphire check exited with status $CHECK_RC"
    exit 1
fi
if printf '%s\n' "$CHECK_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: contract check had VIOLATED or UNPROVEN entries!"
    exit 1
fi
PROVEN_CNT=$(printf '%s\n' "$CHECK_OUT" | grep -c '^\[PROVEN' || true)
if [ "$PROVEN_CNT" -lt 74 ]; then
    echo "FAIL: expected >= 74 PROVEN entries across both targets (got $PROVEN_CNT)"
    exit 1
fi
echo "PASS: sapphire check --target sysv_x64,aapcs64 --contracts -> $PROVEN_CNT PROVEN, 0 VIOLATED, 0 UNPROVEN."

echo "=== 3b. Pin-Safety Check (pin rt @ sysv_x64:r15, aapcs64:x28) on linux_fs.asm & fs.asm ==="
cat > "$TMP/pin_check.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/linux_fs.asm" as lfs
org 0x400000
emit lfs.text
EOF
PIN_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_check.asm" 2>&1)
PIN_SUM=$(printf '%s\n' "$PIN_OUT" | grep -c '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$PIN_SUM" -ne 2 ]; then
    printf '%s\n' "$PIN_OUT"
    echo "FAIL: pin-safety check failed for std/os/linux_fs.asm (expected 2 clean summaries, got $PIN_SUM)"
    exit 1
fi

cat > "$TMP/pin_check_fs.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/fs.asm" as os_fs
org 0x400000
emit os_fs.text
EOF
PIN_FS_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_check_fs.asm" 2>&1)
PIN_FS_SUM=$(printf '%s\n' "$PIN_FS_OUT" | grep -c '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$PIN_FS_SUM" -ne 2 ]; then
    printf '%s\n' "$PIN_FS_OUT"
    echo "FAIL: pin-safety check failed for std/os/fs.asm (expected 2 clean summaries, got $PIN_FS_SUM)"
    exit 1
fi
echo "PASS: std/os/linux_fs.asm & std/os/fs.asm passed pin-safety check (0 [pin-clobber] on sysv_x64 & aapcs64)."

echo "=== 3c. Build & Contract-Check std/os/fs.asm Facade Fixture (write_file_jailed, slices, auxv_get) ==="
cat > "$TMP/test_fs_facade.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/fs.asm" as os_fs

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit os_fs.text

contract sys_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract fail_code
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract mem_eq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, flags
	stack_max 0
	stack_net 0
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
	stack_max 5120
	noreturn
end

align 4
sys_exit:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

fail_code:
	do
		tail_invoke sys_exit
	end

mem_eq:
	do
		let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
		let idx @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
		let res @ abi.ret0
		idx = 0
		while idx <u len do
			c1 = mem8[a + idx]
			c2 = mem8[b + idx]
			if c1:32 ~= c2:32 then
				res = 0
				ret
			end
			idx += 1
		end
		res = 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let res @ abi.ret0, ok @ abi.ret1
		let root_fd @ abi.s0, real_envp @ abi.s5

		// Capture Linux startup stack pointer BEFORE frame save modifies sp
		if_arch x86
			mov @real_envp, rsp
		elseif_arch aarch64
			mov @real_envp, sp
		end
		a0 = mem64[real_envp]
		a0 += 2
		a0 <<= 3
		real_envp += a0

		frame save abi.lr, abi.s0, abi.s5, align 16
			// 1. Open oa2/sub as root_fd
			a0 = sys.AT_FDCWD
			addr.near @a1, s_oa2_sub
			movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_OPENAT
			if res <s 0 then
				a0 = 1
				invoke fail_code
			end
			root_fd = res

			// 2. write_file_jailed -> read_file_jailed_buf round-trip via std/os/fs.asm
			a0 = root_fd
			addr.near @a1, s_written
			addr.near @a2, s_write_payload
			a3 = 21
			invoke os_fs.write_file_jailed
			if res ~= 21 then
				a0 = 2
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_written
			addr.near @a2, rw_buf
			a3 = 64
			invoke os_fs.read_file_jailed_buf
			if res ~= 21 then
				a0 = 3
				invoke fail_code
			end
			addr.near @a0, rw_buf
			addr.near @a1, s_write_payload
			a2 = 21
			invoke mem_eq
			if res ~= 1 then
				a0 = 4
				invoke fail_code
			end

			// 3. write_file_jailed truncates existing file (O_TRUNC)
			a0 = root_fd
			addr.near @a1, s_written
			addr.near @a2, s_short_payload
			a3 = 5
			invoke os_fs.write_file_jailed
			if res ~= 5 then
				a0 = 5
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_written
			addr.near @a2, rw_buf
			a3 = 64
			invoke os_fs.read_file_jailed_buf
			if res ~= 5 then
				a0 = 6
				invoke fail_code
			end
			addr.near @a0, rw_buf
			addr.near @a1, s_short_payload
			a2 = 5
			invoke mem_eq
			if res ~= 1 then
				a0 = 7
				invoke fail_code
			end

			// 4. write_file_jailed empty write (len=0)
			a0 = root_fd
			addr.near @a1, s_written_empty
			a2 = 0
			a3 = 0
			invoke os_fs.write_file_jailed
			if res ~= 0 then
				a0 = 8
				invoke fail_code
			end
			a0 = root_fd
			addr.near @a1, s_written_empty
			addr.near @a2, rw_buf
			a3 = 64
			invoke os_fs.read_file_jailed_buf
			if res ~= 0 then
				a0 = 9
				invoke fail_code
			end

			// 5. write_file_jailed rejects ../escape (-EXDEV) and symlink (-ELOOP)
			a0 = root_fd
			addr.near @a1, s_escape
			addr.near @a2, s_short_payload
			a3 = 5
			invoke os_fs.write_file_jailed
			movi @a1, -sys.EXDEV
			if res ~= a1 then
				a0 = 10
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_sym
			addr.near @a2, s_short_payload
			a3 = 5
			invoke os_fs.write_file_jailed
			movi @a1, -sys.ELOOP
			if res ~= a1 then
				a0 = 11
				invoke fail_code
			end

			// 6. write_file_jailed rejects NULL rel_path and NULL src with len > 0 (-EINVAL)
			a0 = root_fd
			a1 = 0
			addr.near @a2, s_short_payload
			a3 = 5
			invoke os_fs.write_file_jailed
			movi @a1, -sys.EINVAL
			if res ~= a1 then
				a0 = 12
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_written
			a2 = 0
			a3 = 5
			invoke os_fs.write_file_jailed
			movi @a1, -sys.EINVAL
			if res ~= a1 then
				a0 = 13
				invoke fail_code
			end

			// 7. write_file_jailed_slice & read_file_jailed_slice on non-NUL-terminated slice
			a0 = root_fd
			addr.near @a1, s_slice_nonnul
			a2 = 12
			addr.near @a3, s_slice_payload
			a4 = 14
			invoke os_fs.write_file_jailed_slice
			if res ~= 14 then
				a0 = 14
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_slice_nonnul
			a2 = 12
			addr.near @a3, rw_buf
			a4 = 64
			invoke os_fs.read_file_jailed_slice
			if res ~= 14 then
				a0 = 15
				invoke fail_code
			end
			addr.near @a0, rw_buf
			addr.near @a1, s_slice_payload
			a2 = 14
			invoke mem_eq
			if res ~= 1 then
				a0 = 16
				invoke fail_code
			end

			// 8. Slice variants reject embedded NUL ("a\0b") with -EINVAL (-22)
			a0 = root_fd
			addr.near @a1, s_embedded_nul
			a2 = 3
			addr.near @a3, s_slice_payload
			a4 = 14
			invoke os_fs.write_file_jailed_slice
			movi @a1, -sys.EINVAL
			if res ~= a1 then
				a0 = 17
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_embedded_nul
			a2 = 3
			addr.near @a3, rw_buf
			a4 = 64
			invoke os_fs.read_file_jailed_slice
			movi @a1, -sys.EINVAL
			if res ~= a1 then
				a0 = 18
				invoke fail_code
			end

			// 9. Slice variants reject overlong path (len == 4096) with -ENAMETOOLONG (-36)
			a0 = root_fd
			addr.near @a1, s_slice_nonnul
			movi @a2, 4096
			addr.near @a3, s_slice_payload
			a4 = 14
			invoke os_fs.write_file_jailed_slice
			movi @a1, -sys.ENAMETOOLONG
			if res ~= a1 then
				a0 = 19
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_slice_nonnul
			movi @a2, 4096
			addr.near @a3, rw_buf
			a4 = 64
			invoke os_fs.read_file_jailed_slice
			movi @a1, -sys.ENAMETOOLONG
			if res ~= a1 then
				a0 = 20
				invoke fail_code
			end

			// 10. Slice variants reject NULL rel_ptr (-EINVAL) and ../escape (-EXDEV)
			a0 = root_fd
			a1 = 0
			a2 = 4
			addr.near @a3, s_slice_payload
			a4 = 14
			invoke os_fs.write_file_jailed_slice
			movi @a1, -sys.EINVAL
			if res ~= a1 then
				a0 = 21
				invoke fail_code
			end

			a0 = root_fd
			a1 = 0
			a2 = 4
			addr.near @a3, rw_buf
			a4 = 64
			invoke os_fs.read_file_jailed_slice
			movi @a1, -sys.EINVAL
			if res ~= a1 then
				a0 = 22
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_escape
			a2 = 14
			addr.near @a3, s_slice_payload
			a4 = 14
			invoke os_fs.write_file_jailed_slice
			movi @a1, -sys.EXDEV
			if res ~= a1 then
				a0 = 23
				invoke fail_code
			end

			a0 = root_fd
			addr.near @a1, s_escape
			a2 = 14
			addr.near @a3, rw_buf
			a4 = 64
			invoke os_fs.read_file_jailed_slice
			movi @a1, -sys.EXDEV
			if res ~= a1 then
				a0 = 24
				invoke fail_code
			end

			// 11. os_fs.auxv_get accessible through std/os/fs.asm
			a0 = real_envp
			a1 = sys.AT_PAGESZ
			invoke os_fs.auxv_get
			if ok ~= 1 then
				a0 = 25
				invoke fail_code
			end
			movi @a2, 4096
			if res <u a2 then
				a0 = 26
				invoke fail_code
			end
			a1 = res
			a1 -= 1
			a1 &= res
			if a1 ~= 0 then
				a0 = 27
				invoke fail_code
			end

			// Close root_fd and exit 0
			a0 = root_fd
			sys_trap sys.SYS_CLOSE
			a0 = 0
			invoke sys_exit
		end
	end

s_oa2_sub:       byte "oa2/sub", 0
s_written:       byte "written.txt", 0
s_written_empty: byte "written_empty.txt", 0
s_write_payload: byte "jailed write payload!", 0
s_short_payload: byte "short", 0
s_escape:        byte "../outside.txt", 0
s_sym:           byte "sym.txt", 0
s_slice_nonnul:  byte "slice_ok.txtTRAILING_GARBAGE", 0
s_slice_payload: byte "slice payload!", 0
s_embedded_nul:  byte "a", 0, "b"

align 0x1000
text_end:
rw_start:
rw_buf: fill 256, 0
file_end:
mem_end:
EOF

set +e
FS_CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/test_fs_facade.asm" 2>&1)
FS_CHECK_RC=$?
set -e
printf '%s\n' "$FS_CHECK_OUT"
if [ "$FS_CHECK_RC" -ne 0 ]; then
    echo "FAIL: sapphire check on test_fs_facade.asm exited with status $FS_CHECK_RC"
    exit 1
fi
if printf '%s\n' "$FS_CHECK_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: test_fs_facade.asm contract check had VIOLATED or UNPROVEN entries!"
    exit 1
fi
echo "PASS: test_fs_facade.asm passed dual-arch contract verification (0 VIOLATED, 0 UNPROVEN)."

echo "=== 4. Build Freestanding W^X ELF64 Binaries (aapcs64 & sysv_x64) ==="
"$KY" build --target aapcs64 "$TMP/test_linux_fs_cli.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/test_linux_fs_cli.asm" -o "$TMP/test_x64"
"$KY" build --target aapcs64 "$TMP/test_fs_facade.asm" -o "$TMP/test_fs_a64"
"$KY" build --target sysv_x64 "$TMP/test_fs_facade.asm" -o "$TMP/test_fs_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64" "$TMP/test_fs_a64" "$TMP/test_fs_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B), test_x64 ($(wc -c < "$TMP/test_x64")B), test_fs_a64 ($(wc -c < "$TMP/test_fs_a64")B), test_fs_x64 ($(wc -c < "$TMP/test_fs_x64")B)."

setup_oa2_dir() {
    mkdir -p "$1/oa2/sub/sub_dir"
    printf 'ok' > "$1/oa2/sub/ok.txt"
    printf '0123456789ABCDEF' > "$1/oa2/sub/data.txt"
    : > "$1/oa2/sub/empty.txt"
    printf 'escape' > "$1/oa2/outside.txt"
    ln -sf ok.txt "$1/oa2/sub/sym.txt"

    # mmap_file_ro fixtures
    printf '0123456789ABCDEF' > "$1/mmap_reg.txt"
    : > "$1/mmap_empty.txt"

    # DirWalker fixtures: siblings before & after subdir + nested deep + symlink to dir
    mkdir -p "$1/walkroot/b_mid/deep"
    printf 'a' > "$1/walkroot/a_before.txt"
    printf 'n' > "$1/walkroot/b_mid/nested.txt"
    printf 'l' > "$1/walkroot/b_mid/deep/leaf.txt"
    printf 'c' > "$1/walkroot/c_after.txt"
    printf 'd' > "$1/walkroot/d_after2.txt"
    printf 'e' > "$1/walkroot/e_after3.txt"
    ln -s b_mid "$1/walkroot/sym_loop"
}

if [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 5. Execute Natively (sysv_x64) ==="
    setup_oa2_dir "$TMP/run_x64"
    (cd "$TMP/run_x64" && "$TMP/test_x64")
    setup_oa2_dir "$TMP/run_fs_x64"
    (cd "$TMP/run_fs_x64" && "$TMP/test_fs_x64")
    echo "PASS: Native sysv_x64 execution succeeded (exit 0)."

    if [ -n "$QEMU_A64" ]; then
        echo "=== 6. Execute via $QEMU_A64 (aapcs64) ==="
        setup_oa2_dir "$TMP/run_a64"
        (cd "$TMP/run_a64" && "$QEMU_A64" "$TMP/test_a64")
        setup_oa2_dir "$TMP/run_fs_a64"
        (cd "$TMP/run_fs_a64" && "$QEMU_A64" "$TMP/test_fs_a64")
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    fi
else
    echo "=== 5. Execute Natively (aapcs64) ==="
    setup_oa2_dir "$TMP/run_a64"
    (cd "$TMP/run_a64" && "$TMP/test_a64")
    setup_oa2_dir "$TMP/run_fs_a64"
    (cd "$TMP/run_fs_a64" && "$TMP/test_fs_a64")
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."

    if [ -n "$QEMU_X64" ]; then
        echo "=== 6. Execute via $QEMU_X64 (sysv_x64) ==="
        setup_oa2_dir "$TMP/run_x64"
        (cd "$TMP/run_x64" && "$QEMU_X64" "$TMP/test_x64")
        setup_oa2_dir "$TMP/run_fs_x64"
        (cd "$TMP/run_fs_x64" && "$QEMU_X64" "$TMP/test_fs_x64")
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
fi

echo "=== ALL TESTS PASSED ==="
