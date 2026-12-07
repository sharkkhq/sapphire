#!/usr/bin/env bash
# tests/test_std_win32_fs_proc.sh — Dual-Arch Win32 Filesystem, Overlapped I/O, Process/Pipe & Thread Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
SEED="$ROOT/bootstrap/kyogre"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_win32_fs_proc.XXXXXX)"
WIN_TMP=""
cleanup() {
    rm -rf "$TMP"
    if [ -n "$WIN_TMP" ] && [ -d "$WIN_TMP" ]; then
        rm -rf "$WIN_TMP" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== 1. Zero-Byte Import & 40/40 Dual-Arch Contract Verification ==="
cat > "$TMP/imp_fp.asm" <<'EOF'
import "std/os/win32_fs.asm" as wfs
import "std/os/win32_proc.asm" as wproc
import "std/os/config_dir.asm" as cfg
EOF
for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/imp_fp.asm" -o "$TMP/imp_${t}.bin"
    "$SEED" build --target "$t" "$TMP/imp_fp.asm" -o "$TMP/imp_${t}_s.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
    test "$(wc -c < "$TMP/imp_${t}_s.bin")" -eq 0
done

cat > "$TMP/chk_fp.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0x1000
import "std/os/win32_fs.asm" as wfs
import "std/os/win32_proc.asm" as wproc
import "std/os/config_dir.asm" as cfg
emit wfs.text
emit wproc.text
emit cfg.text
emit wfs.iat
emit wproc.iat
emit wfs.idt
emit wproc.idt
emit wfs.rdata
emit wproc.rdata
EOF
"$KY" check --target win64_a64,win64_x64 --contracts "$TMP/chk_fp.asm"
echo "PASS: 0-byte import & 40/40 contracts PROVEN on win64_a64 & win64_x64."

echo "=== 2. Build Dual-Arch Win32 FS + Process/Pipe + Thread Test Executable ==="
cat > "$TMP/win32_fp_test.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/cli.asm" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_fs.asm" as wfs
import "std/os/win32_proc.asm" as wproc
import "std/os/config_dir.asm" as cfg

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit cli.text
emit wio.text
emit wfs.text
emit wproc.text
emit cfg.text

if_arch aarch64
    // Worker thread: writes 0xDEADBEEFCAFE1234 to *(u64*)arg, returns 0
    align 4
    worker_fn:
        movi x9, 0xDEADBEEFCAFE1234
        str x9, [x0]
        mov w0, 0
        ret

    align 4
    fail:
        b wio.exit_process

    align 4
    main_entry:
        frame save x29, x30, x19..x24, locals(con: wio.WinConsole, proc: wproc.WinProcess, pipe: wproc.WinPipe, fd: w32.Win32FindDataA, th: u64[2], tslots: u64[2], ec: u32, dirp: u8[260], f1: u8[260], f2: u8[260], pat: u8[260], tmpb: u8[260], rbuf: u8[128], cmdbuf: u8[128]) align 16
            add x19, sp, frame.con
            mov x0, x19
            bl wio.con_init

            // Parse CLI paths: --dir, --f1, --f2, --pat
            bl wio.get_cmdline
            mov x20, x0
            mov x0, x20
            addr x1, s_f_dir
            add x2, sp, frame.dirp
            mov x3, 260
            bl cli.find_flag_value
            cbnz x0, .ok1
            mov w0, 1
            bl fail
        .ok1:
            mov x0, x20
            addr x1, s_f_f1
            add x2, sp, frame.f1
            mov x3, 260
            bl cli.find_flag_value
            cbnz x0, .ok2
            mov w0, 2
            bl fail
        .ok2:
            mov x0, x20
            addr x1, s_f_f2
            add x2, sp, frame.f2
            mov x3, 260
            bl cli.find_flag_value
            cbnz x0, .ok3
            mov w0, 3
            bl fail
        .ok3:
            mov x0, x20
            addr x1, s_f_pat
            add x2, sp, frame.pat
            mov x3, 260
            bl cli.find_flag_value
            cbnz x0, .ok4
            mov w0, 4
            bl fail
        .ok4:

            // 1. fs_mkdir, fs_is_dir, fs_exists, fs_getcwd, fs_get_temp_path
            add x0, sp, frame.dirp
            bl wfs.fs_mkdir
            cmp x0, 1
            b.eq .ok5
            mov w0, 5
            bl fail
        .ok5:
            add x0, sp, frame.dirp
            bl wfs.fs_is_dir
            cmp x0, 1
            b.eq .ok6
            mov w0, 6
            bl fail
        .ok6:
            add x0, sp, frame.tmpb
            mov x1, 260
            bl wfs.fs_getcwd
            cbnz x0, .ok7
            mov w0, 7
            bl fail
        .ok7:
            add x0, sp, frame.tmpb
            mov x1, 260
            bl wfs.fs_get_temp_path
            cbnz x0, .ok8
            mov w0, 8
            bl fail
        .ok8:
            add x0, sp, frame.tmpb
            bl wfs.fs_chdir
            cmp x0, 1
            b.eq .ok8b
            mov w0, 8
            bl fail
        .ok8b:

            // 2. fs_open + fs_write_all + fs_flush + fs_file_size + fs_seek + fs_read + fs_close
            add x0, sp, frame.f1
            mov w1, w32.GENERIC_READ | w32.GENERIC_WRITE
            mov w2, w32.CREATE_ALWAYS
            mov w3, w32.FILE_ATTRIBUTE_NORMAL
            bl wfs.fs_open
            mov x21, x0
            cmp x21, -1
            b.ne .ok9
            mov w0, 9
            bl fail
        .ok9:
            mov x0, x21
            addr x1, s_payload
            mov x2, 16
            bl wfs.fs_write_all
            cmp x0, 16
            b.eq .ok10
            mov w0, 10
            bl fail
        .ok10:
            mov x0, x21
            bl wfs.fs_flush
            cmp x0, 1
            b.eq .ok11
            mov w0, 11
            bl fail
        .ok11:
            mov x0, x21
            bl wfs.fs_file_size
            cmp x0, 16
            b.eq .ok12
            mov w0, 12
            bl fail
        .ok12:
            mov x0, x21
            mov x1, 4
            mov w2, w32.FILE_BEGIN
            bl wfs.fs_seek
            cmp x0, 4
            b.eq .ok13
            mov w0, 13
            bl fail
        .ok13:
            mov x0, x21
            add x1, sp, frame.rbuf
            mov x2, 8
            bl wfs.fs_read
            cmp x0, 8
            b.eq .ok14
            mov w0, 14
            bl fail
        .ok14:
            ldrb w9, [sp, frame.rbuf]
            cmp w9, '4'
            b.eq .ok15
            mov w0, 15
            bl fail
        .ok15:
            mov x0, x21
            bl wfs.fs_close

            // 3. True Overlapped Positioned I/O (FILE_FLAG_OVERLAPPED)
            add x0, sp, frame.f1
            mov w1, w32.GENERIC_READ | w32.GENERIC_WRITE
            mov w2, w32.CREATE_ALWAYS
            movi w3, w32.FILE_ATTRIBUTE_NORMAL | w32.FILE_FLAG_OVERLAPPED
            bl wfs.fs_open
            mov x21, x0
            cmp x21, -1
            b.ne .ok16
            mov w0, 16
            bl fail
        .ok16:
            mov x0, x21
            addr x1, s_ov_hi
            mov x2, 13
            mov x3, 16
            bl wfs.fs_pwrite
            cmp x0, 13
            b.eq .ok17
            mov w0, 17
            bl fail
        .ok17:
            mov x0, x21
            addr x1, s_ov_lo
            mov x2, 4
            mov x3, 0
            bl wfs.fs_pwrite
            cmp x0, 4
            b.eq .ok18
            mov w0, 18
            bl fail
        .ok18:
            mov x0, x21
            add x1, sp, frame.rbuf
            mov x2, 13
            mov x3, 16
            bl wfs.fs_pread
            cmp x0, 13
            b.eq .ok19
            mov w0, 19
            bl fail
        .ok19:
            ldrb w9, [sp, frame.rbuf]
            cmp w9, 'O'
            b.eq .ok20
            mov w0, 20
            bl fail
        .ok20:
            mov x0, x21
            add x1, sp, frame.rbuf
            mov x2, 4
            mov x3, 0
            bl wfs.fs_pread
            cmp x0, 4
            b.eq .ok21
            mov w0, 21
            bl fail
        .ok21:
            ldrb w9, [sp, frame.rbuf]
            cmp w9, 'H'
            b.eq .ok22
            mov w0, 22
            bl fail
        .ok22:
            // EOF past end of file returns 0 cleanly
            mov x0, x21
            add x1, sp, frame.rbuf
            mov x2, 8
            mov x3, 200
            bl wfs.fs_pread
            cmp x0, 0
            b.eq .ok23
            mov w0, 23
            bl fail
        .ok23:
            mov x0, x21
            bl wfs.fs_close

            // 4. fs_rename + fs_find_first/next/close + fs_delete + fs_rmdir
            add x0, sp, frame.f1
            add x1, sp, frame.f2
            bl wfs.fs_rename
            cmp x0, 1
            b.eq .ok24
            mov w0, 24
            bl fail
        .ok24:
            add x0, sp, frame.f2
            bl wfs.fs_exists
            cmp x0, 1
            b.eq .ok25
            mov w0, 25
            bl fail
        .ok25:
            add x0, sp, frame.pat
            add x1, sp, frame.fd
            bl wfs.fs_find_first
            mov x21, x0
            cmp x21, -1
            b.ne .ok26
            mov w0, 26
            bl fail
        .ok26:
            mov x22, 1                  // entry count (at least ".", "..", and f2 -> >= 3)
        .find_lp:
            mov x0, x21
            add x1, sp, frame.fd
            bl wfs.fs_find_next
            cbz x0, .find_done
            add x22, x22, 1
            b .find_lp
        .find_done:
            mov x0, x21
            bl wfs.fs_find_close
            cmp x22, 3
            b.hs .ok27
            mov w0, 27
            bl fail
        .ok27:
            add x0, sp, frame.f2
            bl wfs.fs_delete
            cmp x0, 1
            b.eq .ok28
            mov w0, 28
            bl fail
        .ok28:
            add x0, sp, frame.dirp
            bl wfs.fs_rmdir
            cmp x0, 1
            b.eq .ok29
            mov w0, 29
            bl fail
        .ok29:

            // 5. Environment set/get/unset
            addr x0, s_env_k
            addr x1, s_env_v
            bl wproc.env_set
            cmp x0, 1
            b.eq .ok30
            mov w0, 30
            bl fail
        .ok30:
            addr x0, s_env_k
            add x1, sp, frame.rbuf
            mov w2, 64
            bl wproc.env_get
            cmp w0, 6
            b.eq .ok31
            mov w0, 31
            bl fail
        .ok31:
            ldrb w9, [sp, frame.rbuf + 5]
            cmp w9, '2'
            b.eq .ok32
            mov w0, 32
            bl fail
        .ok32:
            addr x0, s_env_k
            mov x1, 0
            bl wproc.env_set
            addr x0, s_env_k
            add x1, sp, frame.rbuf
            mov w2, 64
            bl wproc.env_get
            cbz w0, .ok33
            mov w0, 33
            bl fail
        .ok33:

            // 6. Anonymous Pipe + Child Process Spawn (proc_spawn_stdio)
            add x0, sp, frame.pipe
            mov w1, 1
            bl wproc.pipe_create
            cmp x0, 1
            b.eq .ok34
            mov w0, 34
            bl fail
        .ok34:
            ldr x0, [sp, frame.pipe + wproc.WinPipe.read_h]
            mov w1, 0
            bl wproc.pipe_set_inherit

            // Copy command string into writable stack buffer
            addr x9, s_child_cmd
            add x10, sp, frame.cmdbuf
        .cp_cmd:
            ldrb w11, [x9], 1
            strb w11, [x10], 1
            cbnz w11, .cp_cmd

            add x0, sp, frame.cmdbuf
            mov x1, 0
            ldr x2, [sp, frame.pipe + wproc.WinPipe.write_h]
            add x3, sp, frame.proc
            bl wproc.proc_spawn_stdio
            cmp x0, 1
            b.eq .ok35
            mov w0, 35
            bl fail
        .ok35:
            // Close parent's write end immediately so child EOF unblocks fs_read
            ldr x0, [sp, frame.pipe + wproc.WinPipe.write_h]
            bl wfs.fs_close

            // Drain pipe output
            mov x22, 0
        .rd_pipe:
            ldr x0, [sp, frame.pipe + wproc.WinPipe.read_h]
            add x1, sp, frame.rbuf
            add x1, x1, x22
            mov x2, 100
            sub x2, x2, x22
            bl wfs.fs_read
            cmp x0, 0
            b.le .rd_done
            add x22, x22, x0
            b .rd_pipe
        .rd_done:
            ldr x0, [sp, frame.pipe + wproc.WinPipe.read_h]
            bl wfs.fs_close
            cmp x22, 13
            b.hs .ok36
            mov w0, 36
            bl fail
        .ok36:
            ldrb w9, [sp, frame.rbuf + 0]
            cmp w9, 'C'
            b.eq .ok37
            mov w0, 37
            bl fail
        .ok37:
            add x0, sp, frame.proc
            mov w1, w32.INFINITE
            bl wproc.proc_wait
            cmp w0, w32.WAIT_OBJECT_0
            b.eq .ok38
            mov w0, 38
            bl fail
        .ok38:
            add x0, sp, frame.proc
            add x1, sp, frame.ec
            bl wproc.proc_exit_code
            ldr w9, [sp, frame.ec]
            cmp w9, 7
            b.eq .ok39
            mov w0, 39
            bl fail
        .ok39:
            add x0, sp, frame.proc
            bl wproc.proc_close

            // 7. Multi-threading: thread_create x2 + wait_multiple + thread_id
            bl wproc.thread_id
            cbnz w0, .ok40
            mov w0, 40
            bl fail
        .ok40:
            str xzr, [sp, frame.tslots + 0]
            str xzr, [sp, frame.tslots + 8]
            addr x0, worker_fn
            add x1, sp, frame.tslots + 0
            mov x2, 0
            bl wproc.thread_create
            str x0, [sp, frame.th + 0]
            cbnz x0, .ok41
            mov w0, 41
            bl fail
        .ok41:
            addr x0, worker_fn
            add x1, sp, frame.tslots + 8
            mov x2, 0
            bl wproc.thread_create
            str x0, [sp, frame.th + 8]
            cbnz x0, .ok42
            mov w0, 42
            bl fail
        .ok42:
            mov w0, 2
            add x1, sp, frame.th
            mov w2, 1                   // bWaitAll = TRUE
            mov w3, w32.INFINITE
            bl wproc.wait_multiple
            cmp w0, w32.WAIT_OBJECT_0
            b.eq .ok43
            mov w0, 43
            bl fail
        .ok43:
            ldr x0, [sp, frame.th + 0]
            bl wproc.thread_close
            ldr x0, [sp, frame.th + 8]
            bl wproc.thread_close

            movi x9, 0xDEADBEEFCAFE1234
            ldr x10, [sp, frame.tslots + 0]
            cmp x10, x9
            b.eq .ok44
            mov w0, 44
            bl fail
        .ok44:
            ldr x10, [sp, frame.tslots + 8]
            cmp x10, x9
            b.eq .ok45
            mov w0, 45
            bl fail
        .ok45:
            // 8. PATH lookup (proc_find_on_path) & config_dir_resolve
            addr x0, s_cmd_bare
            add x1, sp, frame.tmpb
            mov w2, 260
            bl wproc.proc_find_on_path
            cbnz x0, .ok46
            mov w0, 46
            bl fail
        .ok46:
            addr x0, s_cmd_miss
            add x1, sp, frame.tmpb
            mov w2, 260
            bl wproc.proc_find_on_path
            cbz x0, .ok47
            mov w0, 47
            bl fail
        .ok47:
            addr x0, s_cmd_bare
            add x1, sp, frame.tmpb
            mov w2, 4
            bl wproc.proc_find_on_path
            cbz x0, .ok48
            mov w0, 48
            bl fail
        .ok48:
            addr x0, s_cfg_bad
            mov x1, 0
            add x2, sp, frame.tmpb
            mov x3, 260
            bl cfg.config_dir_resolve
            cbz x0, .ok49
            mov w0, 49
            bl fail
        .ok49:
            addr x0, s_cfg_app
            mov x1, 0
            add x2, sp, frame.tmpb
            mov x3, 260
            bl cfg.config_dir_resolve
            cbnz x0, .ok50
            mov w0, 50
            bl fail
        .ok50:
            mov x0, x19
            addr x1, s_pass
            bl wio.con_puts
            mov w0, 0
            bl wio.exit_process
        end
        ret

elseif_arch x86_64
    align 16
    worker_fn:
        mov rax, 0xDEADBEEFCAFE1234
        mov [rcx], rax
        xor eax, eax
        ret

    align 16
    fail:
        sub rsp, 40
        call wio.exit_process

    align 16
    main_entry:
        frame save rbx, rdi, rsi, r12, r13, r14, outargs 48, locals(con: wio.WinConsole, proc: wproc.WinProcess, pipe: wproc.WinPipe, fd: w32.Win32FindDataA, th: u64[2], tslots: u64[2], ec: u32, dirp: u8[260], f1: u8[260], f2: u8[260], pat: u8[260], tmpb: u8[260], rbuf: u8[128], cmdbuf: u8[128]) align 16
            lea rbx, [rsp + frame.con]
            mov rcx, rbx
            call wio.con_init

            call wio.get_cmdline
            mov r12, rax
            mov rcx, r12
            lea rdx, [rel s_f_dir]
            lea r8, [rsp + frame.dirp]
            mov r9d, 260
            call cli.find_flag_value
            test rax, rax
            jnz .ok1
            mov ecx, 1
            call fail
        .ok1:
            mov rcx, r12
            lea rdx, [rel s_f_f1]
            lea r8, [rsp + frame.f1]
            mov r9d, 260
            call cli.find_flag_value
            test rax, rax
            jnz .ok2
            mov ecx, 2
            call fail
        .ok2:
            mov rcx, r12
            lea rdx, [rel s_f_f2]
            lea r8, [rsp + frame.f2]
            mov r9d, 260
            call cli.find_flag_value
            test rax, rax
            jnz .ok3
            mov ecx, 3
            call fail
        .ok3:
            mov rcx, r12
            lea rdx, [rel s_f_pat]
            lea r8, [rsp + frame.pat]
            mov r9d, 260
            call cli.find_flag_value
            test rax, rax
            jnz .ok4
            mov ecx, 4
            call fail
        .ok4:

            // 1. fs_mkdir, fs_is_dir, fs_getcwd, fs_get_temp_path
            lea rcx, [rsp + frame.dirp]
            call wfs.fs_mkdir
            cmp rax, 1
            je .ok5
            mov ecx, 5
            call fail
        .ok5:
            lea rcx, [rsp + frame.dirp]
            call wfs.fs_is_dir
            cmp rax, 1
            je .ok6
            mov ecx, 6
            call fail
        .ok6:
            lea rcx, [rsp + frame.tmpb]
            mov edx, 260
            call wfs.fs_getcwd
            test rax, rax
            jnz .ok7
            mov ecx, 7
            call fail
        .ok7:
            lea rcx, [rsp + frame.tmpb]
            mov edx, 260
            call wfs.fs_get_temp_path
            test rax, rax
            jnz .ok8
            mov ecx, 8
            call fail
        .ok8:
            lea rcx, [rsp + frame.tmpb]
            call wfs.fs_chdir
            cmp rax, 1
            je .ok8b
            mov ecx, 8
            call fail
        .ok8b:

            // 2. fs_open + fs_write_all + fs_flush + fs_file_size + fs_seek + fs_read + fs_close
            lea rcx, [rsp + frame.f1]
            mov edx, w32.GENERIC_READ | w32.GENERIC_WRITE
            mov r8d, w32.CREATE_ALWAYS
            mov r9d, w32.FILE_ATTRIBUTE_NORMAL
            call wfs.fs_open
            mov r13, rax
            cmp r13, -1
            jne .ok9
            mov ecx, 9
            call fail
        .ok9:
            mov rcx, r13
            lea rdx, [rel s_payload]
            mov r8d, 16
            call wfs.fs_write_all
            cmp rax, 16
            je .ok10
            mov ecx, 10
            call fail
        .ok10:
            mov rcx, r13
            call wfs.fs_flush
            cmp rax, 1
            je .ok11
            mov ecx, 11
            call fail
        .ok11:
            mov rcx, r13
            call wfs.fs_file_size
            cmp rax, 16
            je .ok12
            mov ecx, 12
            call fail
        .ok12:
            mov rcx, r13
            mov edx, 4
            mov r8d, w32.FILE_BEGIN
            call wfs.fs_seek
            cmp rax, 4
            je .ok13
            mov ecx, 13
            call fail
        .ok13:
            mov rcx, r13
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 8
            call wfs.fs_read
            cmp rax, 8
            je .ok14
            mov ecx, 14
            call fail
        .ok14:
            cmp byte [rsp + frame.rbuf], '4'
            je .ok15
            mov ecx, 15
            call fail
        .ok15:
            mov rcx, r13
            call wfs.fs_close

            // 3. Overlapped Positioned I/O
            lea rcx, [rsp + frame.f1]
            mov edx, w32.GENERIC_READ | w32.GENERIC_WRITE
            mov r8d, w32.CREATE_ALWAYS
            mov r9d, w32.FILE_ATTRIBUTE_NORMAL | w32.FILE_FLAG_OVERLAPPED
            call wfs.fs_open
            mov r13, rax
            cmp r13, -1
            jne .ok16
            mov ecx, 16
            call fail
        .ok16:
            mov rcx, r13
            lea rdx, [rel s_ov_hi]
            mov r8d, 13
            mov r9d, 16
            call wfs.fs_pwrite
            cmp rax, 13
            je .ok17
            mov ecx, 17
            call fail
        .ok17:
            mov rcx, r13
            lea rdx, [rel s_ov_lo]
            mov r8d, 4
            xor r9d, r9d
            call wfs.fs_pwrite
            cmp rax, 4
            je .ok18
            mov ecx, 18
            call fail
        .ok18:
            mov rcx, r13
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 13
            mov r9d, 16
            call wfs.fs_pread
            cmp rax, 13
            je .ok19
            mov ecx, 19
            call fail
        .ok19:
            cmp byte [rsp + frame.rbuf], 'O'
            je .ok20
            mov ecx, 20
            call fail
        .ok20:
            mov rcx, r13
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 4
            xor r9d, r9d
            call wfs.fs_pread
            cmp rax, 4
            je .ok21
            mov ecx, 21
            call fail
        .ok21:
            cmp byte [rsp + frame.rbuf], 'H'
            je .ok22
            mov ecx, 22
            call fail
        .ok22:
            mov rcx, r13
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 8
            mov r9d, 200
            call wfs.fs_pread
            test rax, rax
            jz .ok23
            mov ecx, 23
            call fail
        .ok23:
            mov rcx, r13
            call wfs.fs_close

            // 4. fs_rename + FindFirst/Next/Close + fs_delete + fs_rmdir
            lea rcx, [rsp + frame.f1]
            lea rdx, [rsp + frame.f2]
            call wfs.fs_rename
            cmp rax, 1
            je .ok24
            mov ecx, 24
            call fail
        .ok24:
            lea rcx, [rsp + frame.f2]
            call wfs.fs_exists
            cmp rax, 1
            je .ok25
            mov ecx, 25
            call fail
        .ok25:
            lea rcx, [rsp + frame.pat]
            lea rdx, [rsp + frame.fd]
            call wfs.fs_find_first
            mov r13, rax
            cmp r13, -1
            jne .ok26
            mov ecx, 26
            call fail
        .ok26:
            mov r14d, 1
        .find_lp:
            mov rcx, r13
            lea rdx, [rsp + frame.fd]
            call wfs.fs_find_next
            test rax, rax
            jz .find_done
            add r14d, 1
            jmp .find_lp
        .find_done:
            mov rcx, r13
            call wfs.fs_find_close
            cmp r14d, 3
            jae .ok27
            mov ecx, 27
            call fail
        .ok27:
            lea rcx, [rsp + frame.f2]
            call wfs.fs_delete
            cmp rax, 1
            je .ok28
            mov ecx, 28
            call fail
        .ok28:
            lea rcx, [rsp + frame.dirp]
            call wfs.fs_rmdir
            cmp rax, 1
            je .ok29
            mov ecx, 29
            call fail
        .ok29:

            // 5. Environment set/get/unset
            lea rcx, [rel s_env_k]
            lea rdx, [rel s_env_v]
            call wproc.env_set
            cmp rax, 1
            je .ok30
            mov ecx, 30
            call fail
        .ok30:
            lea rcx, [rel s_env_k]
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 64
            call wproc.env_get
            cmp eax, 6
            je .ok31
            mov ecx, 31
            call fail
        .ok31:
            cmp byte [rsp + frame.rbuf + 5], '2'
            je .ok32
            mov ecx, 32
            call fail
        .ok32:
            lea rcx, [rel s_env_k]
            xor edx, edx
            call wproc.env_set
            lea rcx, [rel s_env_k]
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 64
            call wproc.env_get
            test eax, eax
            jz .ok33
            mov ecx, 33
            call fail
        .ok33:

            // 6. Anonymous Pipe + Child Process Spawn
            lea rcx, [rsp + frame.pipe]
            mov edx, 1
            call wproc.pipe_create
            cmp rax, 1
            je .ok34
            mov ecx, 34
            call fail
        .ok34:
            mov rcx, [rsp + frame.pipe + wproc.WinPipe.read_h]
            xor edx, edx
            call wproc.pipe_set_inherit

            lea rsi, [rel s_child_cmd]
            lea rdi, [rsp + frame.cmdbuf]
        .cp_cmd:
            mov al, [rsi]
            mov [rdi], al
            add rsi, 1
            add rdi, 1
            test al, al
            jnz .cp_cmd

            lea rcx, [rsp + frame.cmdbuf]
            xor edx, edx
            mov r8, [rsp + frame.pipe + wproc.WinPipe.write_h]
            lea r9, [rsp + frame.proc]
            call wproc.proc_spawn_stdio
            cmp rax, 1
            je .ok35
            mov ecx, 35
            call fail
        .ok35:
            mov rcx, [rsp + frame.pipe + wproc.WinPipe.write_h]
            call wfs.fs_close

            xor r14d, r14d
        .rd_pipe:
            mov rcx, [rsp + frame.pipe + wproc.WinPipe.read_h]
            lea rdx, [rsp + frame.rbuf]
            add rdx, r14
            mov r8d, 100
            sub r8, r14
            call wfs.fs_read
            test rax, rax
            jle .rd_done
            add r14, rax
            jmp .rd_pipe
        .rd_done:
            mov rcx, [rsp + frame.pipe + wproc.WinPipe.read_h]
            call wfs.fs_close
            cmp r14, 13
            jae .ok36
            mov ecx, 36
            call fail
        .ok36:
            cmp byte [rsp + frame.rbuf], 'C'
            je .ok37
            mov ecx, 37
            call fail
        .ok37:
            lea rcx, [rsp + frame.proc]
            mov edx, w32.INFINITE
            call wproc.proc_wait
            cmp eax, w32.WAIT_OBJECT_0
            je .ok38
            mov ecx, 38
            call fail
        .ok38:
            lea rcx, [rsp + frame.proc]
            lea rdx, [rsp + frame.ec]
            call wproc.proc_exit_code
            cmp dword [rsp + frame.ec], 7
            je .ok39
            mov ecx, 39
            call fail
        .ok39:
            lea rcx, [rsp + frame.proc]
            call wproc.proc_close

            // 7. Multi-threading: thread_create x2 + wait_multiple + thread_id
            call wproc.thread_id
            test eax, eax
            jnz .ok40
            mov ecx, 40
            call fail
        .ok40:
            mov qword [rsp + frame.tslots + 0], 0
            mov qword [rsp + frame.tslots + 8], 0
            lea rcx, [rel worker_fn]
            lea rdx, [rsp + frame.tslots + 0]
            xor r8d, r8d
            call wproc.thread_create
            mov [rsp + frame.th + 0], rax
            test rax, rax
            jnz .ok41
            mov ecx, 41
            call fail
        .ok41:
            lea rcx, [rel worker_fn]
            lea rdx, [rsp + frame.tslots + 8]
            xor r8d, r8d
            call wproc.thread_create
            mov [rsp + frame.th + 8], rax
            test rax, rax
            jnz .ok42
            mov ecx, 42
            call fail
        .ok42:
            mov ecx, 2
            lea rdx, [rsp + frame.th]
            mov r8d, 1
            mov r9d, w32.INFINITE
            call wproc.wait_multiple
            cmp eax, w32.WAIT_OBJECT_0
            je .ok43
            mov ecx, 43
            call fail
        .ok43:
            mov rcx, [rsp + frame.th + 0]
            call wproc.thread_close
            mov rcx, [rsp + frame.th + 8]
            call wproc.thread_close

            mov rax, 0xDEADBEEFCAFE1234
            cmp [rsp + frame.tslots + 0], rax
            je .ok44
            mov ecx, 44
            call fail
        .ok44:
            cmp [rsp + frame.tslots + 8], rax
            je .ok45
            mov ecx, 45
            call fail
        .ok45:
            // 8. PATH lookup (proc_find_on_path) & config_dir_resolve
            lea rcx, [rel s_cmd_bare]
            lea rdx, [rsp + frame.tmpb]
            mov r8d, 260
            call wproc.proc_find_on_path
            test rax, rax
            jnz .ok46
            mov ecx, 46
            call fail
        .ok46:
            lea rcx, [rel s_cmd_miss]
            lea rdx, [rsp + frame.tmpb]
            mov r8d, 260
            call wproc.proc_find_on_path
            test rax, rax
            jz .ok47
            mov ecx, 47
            call fail
        .ok47:
            lea rcx, [rel s_cmd_bare]
            lea rdx, [rsp + frame.tmpb]
            mov r8d, 4
            call wproc.proc_find_on_path
            test rax, rax
            jz .ok48
            mov ecx, 48
            call fail
        .ok48:
            lea rcx, [rel s_cfg_bad]
            xor edx, edx
            lea r8, [rsp + frame.tmpb]
            mov r9d, 260
            call cfg.config_dir_resolve
            test rax, rax
            jz .ok49
            mov ecx, 49
            call fail
        .ok49:
            lea rcx, [rel s_cfg_app]
            xor edx, edx
            lea r8, [rsp + frame.tmpb]
            mov r9d, 260
            call cfg.config_dir_resolve
            test rax, rax
            jnz .ok50
            mov ecx, 50
            call fail
        .ok50:
            mov rcx, rbx
            lea rdx, [rel s_pass]
            call wio.con_puts
            xor ecx, ecx
            call wio.exit_process
        end
        ret
end
align 0x1000
text_end:

rdata_start:
iat_start:
emit wio.iat
emit wfs.iat
emit wproc.iat
iat_end:

idt_start:
emit wio.idt
emit wfs.idt
emit wproc.idt
fill 20, 0
idt_end:

emit wio.rdata
emit wfs.rdata
emit wproc.rdata

s_f_dir:     cstr "--dir"
s_f_f1:      cstr "--f1"
s_f_f2:      cstr "--f2"
s_f_pat:     cstr "--pat"
s_payload:   byte "0123456789ABCDEF"
s_ov_hi:     byte "OVERLAPPED_OK"
s_ov_lo:     byte "HEAD"
s_env_k:     cstr "KYOGRE_WIN32_TEST"
s_env_v:     cstr "VAL_42"
s_child_cmd: cstr "cmd.exe /c echo CHILD_PIPE_42 && exit 7"
s_cmd_bare:  cstr "cmd"
s_cmd_miss:  cstr "kyogre_nonexistent_bin_999"
s_cfg_bad:   cstr "../evil"
s_cfg_app:   cstr "kyogre_test"
s_pass:      cstr "WIN32_FS_PROC_OK\n"
align 0x1000
rdata_end:

data_start:
    fill 0x200, 0
EOF

for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/win32_fp_test.asm" -o "$TMP/wfp_${t}.exe"
    "$SEED" build --target "$t" "$TMP/win32_fp_test.asm" -o "$TMP/wfp_${t}_s.exe"
    cmp "$TMP/wfp_${t}.exe" "$TMP/wfp_${t}_s.exe"
done
echo "PASS: Built win64_a64 & win64_x64 FS/Proc test EXEs (C17 vs selfhost byte-identical)."

echo "=== 3. Live Windows Native Execution (win64_a64 & win64_x64) ==="
win64_detect
if [ "$WIN64_A64_CAN_RUN" -eq 1 ] || [ "$WIN64_X64_CAN_RUN" -eq 1 ]; then
    WIN_TMP="$(win64_mktemp_dir kyogre_wfp)"
    for t in win64_a64 win64_x64; do
        if [ "$t" = "win64_a64" ] && [ "$WIN64_A64_CAN_RUN" -ne 1 ]; then continue; fi
        if [ "$t" = "win64_x64" ] && [ "$WIN64_X64_CAN_RUN" -ne 1 ]; then continue; fi
        cp "$TMP/wfp_${t}.exe" "$WIN_TMP/wfp_${t}.exe"
        chmod +x "$WIN_TMP/wfp_${t}.exe"
        W_DIR="$(wslpath -w "$WIN_TMP/sub_${t}")"
        W_F1="${W_DIR}\\a.bin"
        W_F2="${W_DIR}\\b.bin"
        W_PAT="${W_DIR}\\*"
        OUT="$("$WIN_TMP/wfp_${t}.exe" --dir "$W_DIR" --f1 "$W_F1" --f2 "$W_F2" --pat "$W_PAT" | tr -d '\r')"
        if [ "$OUT" != "WIN32_FS_PROC_OK" ]; then
            echo "FAIL ($t): output='$OUT' (expected WIN32_FS_PROC_OK)"
            exit 1
        fi
        echo "PASS: Live Windows $t — FS, Overlapped pread/pwrite, Dir Enum, Env, Piped Child Process & Multi-Threading!"
    done
else
    echo "INFO: No WSL2 Windows interop detected; live Windows execution skipped."
fi

echo "ALL WIN32 FS & PROC TESTS PASSED!"
