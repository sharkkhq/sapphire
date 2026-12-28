#!/usr/bin/env bash
# tests/test_std_win32_io.sh — Dual-Arch Win32 Core I/O, Buffered I/O & BCrypt CSPRNG Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
SEED="$ROOT/bootstrap/sapphire"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_win32_io.XXXXXX)"
WIN_TMP=""
cleanup() {
    rm -rf "$TMP"
    if [ -n "$WIN_TMP" ] && [ -d "$WIN_TMP" ]; then
        rm -rf "$WIN_TMP" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== 1. Zero-Byte Import & 40/40 Dual-Arch Contract Verification ==="
cat > "$TMP/imp_io.asm" <<'EOF'
import "std/os/win32_io.asm" as wio
import "std/os/win32_bufio.asm" as wbio
import "std/crypto/random_win32.asm" as wrng
EOF
for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/imp_io.asm" -o "$TMP/imp_${t}.bin"
    "$SEED" build --target "$t" "$TMP/imp_io.asm" -o "$TMP/imp_${t}_s.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
    test "$(wc -c < "$TMP/imp_${t}_s.bin")" -eq 0
done

cat > "$TMP/chk_io.asm" <<'EOF'
org 0x1000
import "std/os/win32_io.asm" as wio
import "std/os/win32_bufio.asm" as wbio
import "std/crypto/random_win32.asm" as wrng
emit wio.text
emit wbio.text
emit wrng.text
emit wio.iat
emit wbio.iat
emit wrng.iat
emit wio.idt
emit wbio.idt
emit wrng.idt
emit wio.rdata
emit wbio.rdata
emit wrng.rdata
EOF
"$KY" check --target win64_a64,win64_x64 --contracts "$TMP/chk_io.asm"
echo "PASS: 0-byte import & 40/40 contracts PROVEN on win64_a64 & win64_x64."

echo "=== 2. Build Dual-Arch Win32 I/O + BufIO + BCrypt Test Executable ==="
cat > "$TMP/win32_io_test.asm" <<'EOF'
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/cli.hydro" as cli
import "std/os/win32_io.asm" as wio
import "std/os/win32_bufio.asm" as wbio
import "std/crypto/random_win32.asm" as wrng

// Extra KERNEL32 import for opening raw file handles to test WinBufWriter/WinBufReader directly
dll_import k32x, "KERNEL32.dll"
    CreateFileA
    CloseHandle
end

emit peexe.headers(machine=pe.PE_HOST_MACHINE, entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=0x2000, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start)

text_start:
emit cli.text
emit wio.text
emit wbio.text
emit wrng.text

if_arch aarch64
    align 4
    fail:
        b wio.exit_process

    align 4
    main_entry:
        frame save x29, x30, x19..x24, locals(con: wio.WinConsole, clk: wio.WinClock, bw: wbio.WinBufWriter, br: wbio.WinBufReader, r1: u64, r2: u64, path1: u8[260], path2: u8[260], rbuf: u8[128], line: u8[64], iobuf: u8[16], rng1: u8[32], rng2: u8[32]) align 16
            // 1. Console init + formatted output + stderr
            add x19, sp, frame.con
            mov x0, x19
            bl wio.con_init
            mov x0, x19
            addr x1, s_hdr
            bl wio.con_puts
            mov x0, x19
            movi x1, 123456
            bl wio.con_put_u64
            mov x0, x19
            addr x1, s_sp
            bl wio.con_puts
            mov x0, x19
            mov x1, -987
            bl wio.con_put_i64
            mov x0, x19
            addr x1, s_nl
            bl wio.con_puts

            mov x0, x19
            addr x1, s_err
            mov x2, s_err_end - s_err
            bl wio.con_write_err
            cmp x0, s_err_end - s_err
            b.eq .ok_err
            mov w0, 1
            bl fail
        .ok_err:
            // con_enable_vt should return 0 or 1 cleanly without crashing on pipe
            mov x0, x19
            bl wio.con_enable_vt

            // 2. PID, HMODULE, LoadLibrary/GetProcAddress
            bl wio.get_pid
            mov w20, w0
            cbnz w20, .ok_pid
            mov w0, 2
            bl fail
        .ok_pid:
            bl wio.get_module_handle
            cbnz x0, .ok_hmod
            mov w0, 3
            bl fail
        .ok_hmod:
            addr x0, s_k32
            bl wio.load_library
            mov x21, x0
            cbnz x21, .ok_ll
            mov w0, 4
            bl fail
        .ok_ll:
            mov x0, x21
            addr x1, s_gpid
            bl wio.get_proc_address
            cbnz x0, .ok_gpa
            mov w0, 5
            bl fail
        .ok_gpa:
            blr x0
            cmp w0, w20
            b.eq .ok_pid2
            mov w0, 6
            bl fail
        .ok_pid2:
            mov x0, x21
            bl wio.free_library

            // 3. VirtualAlloc + VirtualProtect + VirtualFree
            movi x0, 65536
            bl wio.vmem_alloc
            mov x21, x0
            cbnz x21, .ok_va
            mov w0, 7
            bl fail
        .ok_va:
            movi x9, 0x55AA1234
            str x9, [x21]
            mov x0, x21
            movi x1, 4096
            mov w2, w32.PAGE_READONLY
            bl wio.vmem_protect
            cmp x0, 1
            b.eq .ok_vp1
            mov w0, 8
            bl fail
        .ok_vp1:
            ldr x10, [x21]
            movi x9, 0x55AA1234
            cmp x10, x9
            b.eq .ok_vread
            mov w0, 9
            bl fail
        .ok_vread:
            mov x0, x21
            movi x1, 4096
            mov w2, w32.PAGE_READWRITE
            bl wio.vmem_protect
            cmp x0, 1
            b.eq .ok_vp2
            mov w0, 10
            bl fail
        .ok_vp2:
            mov x0, x21
            bl wio.vmem_free

            // 4. QPC monotonic ns clock + sleep_ms + elapsed_f32
            add x21, sp, frame.clk
            mov x0, x21
            bl wio.clock_init
            mov x0, x21
            bl wio.clock_monotonic_ns
            mov x22, x0
            mov w0, 20
            bl wio.sleep_ms
            mov x0, x21
            bl wio.clock_monotonic_ns
            sub x9, x0, x22
            movi x10, 5000000
            cmp x9, x10
            b.hs .ok_clk
            mov w0, 11
            bl fail
        .ok_clk:
            mov x0, x21
            bl wio.clock_elapsed_f32
            fcmp s0, 0.0
            b.gt .ok_f32
            mov w0, 12
            bl fail
        .ok_f32:

            // 5. CLI paths --f1 and --f2
            bl wio.get_cmdline
            mov x22, x0
            mov x0, x22
            addr x1, s_fl1
            add x2, sp, frame.path1
            mov x3, 260
            bl cli.cmdline_find_flag
            cbnz x0, .ok_p1
            mov w0, 13
            bl fail
        .ok_p1:
            mov x0, x22
            addr x1, s_fl2
            add x2, sp, frame.path2
            mov x3, 260
            bl cli.cmdline_find_flag
            cbnz x0, .ok_p2
            mov w0, 14
            bl fail
        .ok_p2:

            // 6. file_write_two + file_read_all + negative missing-file GetLastError
            add x0, sp, frame.path1
            addr x1, s_part1
            mov x2, s_part1_end - s_part1
            addr x3, s_part2
            mov x4, s_part2_end - s_part2
            bl wio.file_write_two
            cmp x0, 1
            b.eq .ok_fwt
            mov w0, 15
            bl fail
        .ok_fwt:
            add x0, sp, frame.path1
            add x1, sp, frame.rbuf
            mov x2, 128
            bl wio.file_read_all
            cmp x0, (s_part1_end - s_part1) + (s_part2_end - s_part2)
            b.eq .ok_fra
            mov w0, 16
            bl fail
        .ok_fra:
            ldrb w9, [sp, frame.rbuf + 0]
            cmp w9, 'H'
            b.eq .ok_fb0
            mov w0, 17
            bl fail
        .ok_fb0:
            ldrb w9, [sp, frame.rbuf + 6]
            cmp w9, 'W'
            b.eq .ok_fb6
            mov w0, 18
            bl fail
        .ok_fb6:
            addr x0, s_missing
            add x1, sp, frame.rbuf
            mov x2, 16
            bl wio.file_read_all
            cmp x0, -1
            b.eq .ok_miss
            mov w0, 19
            bl fail
        .ok_miss:

            // 7. WinBufWriter + WinBufReader roundtrip with 16-byte buffer
            add x0, sp, frame.path2
            mov w1, w32.GENERIC_WRITE
            mov w2, 0
            mov x3, 0
            mov w4, w32.CREATE_ALWAYS
            mov w5, w32.FILE_ATTRIBUTE_NORMAL
            mov x6, 0
            call [iat_CreateFileA] using x8
            mov x23, x0
            cmp x23, -1
            b.ne .ok_cfw
            mov w0, 20
            bl fail
        .ok_cfw:
            add x0, sp, frame.bw
            mov x1, x23
            add x2, sp, frame.iobuf
            mov x3, 16
            bl wbio.writer_init

            add x0, sp, frame.bw
            addr x1, s_line1
            bl wbio.writer_write_cstr
            cmp x0, 6
            b.eq .ok_bw1
            mov w0, 21
            bl fail
        .ok_bw1:
            add x0, sp, frame.bw
            addr x1, s_line2
            mov x2, s_line2_end - s_line2
            bl wbio.writer_write
            cmp x0, s_line2_end - s_line2
            b.eq .ok_bw2
            mov w0, 22
            bl fail
        .ok_bw2:
            add x0, sp, frame.bw
            mov w1, 'Z'
            bl wbio.writer_write_byte
            cmp x0, 1
            b.eq .ok_bw3
            mov w0, 23
            bl fail
        .ok_bw3:
            add x0, sp, frame.bw
            mov w1, 10
            bl wbio.writer_write_byte
            add x0, sp, frame.bw
            bl wbio.writer_flush
            cmp x0, 0
            b.eq .ok_bfl
            mov w0, 24
            bl fail
        .ok_bfl:
            mov x0, x23
            call [iat_CloseHandle] using x8

            // Reopen for WinBufReader
            add x0, sp, frame.path2
            mov w1, w32.GENERIC_READ
            mov w2, w32.FILE_SHARE_READ
            mov x3, 0
            mov w4, w32.OPEN_EXISTING
            mov w5, w32.FILE_ATTRIBUTE_NORMAL
            mov x6, 0
            call [iat_CreateFileA] using x8
            mov x23, x0
            cmp x23, -1
            b.ne .ok_cfr
            mov w0, 25
            bl fail
        .ok_cfr:
            add x0, sp, frame.br
            mov x1, x23
            add x2, sp, frame.iobuf
            mov x3, 16
            bl wbio.reader_init

            add x0, sp, frame.br
            add x1, sp, frame.line
            mov x2, 64
            bl wbio.reader_read_line
            cmp x0, 6
            b.eq .ok_rl1
            mov w0, 26
            bl fail
        .ok_rl1:
            add x0, sp, frame.br
            add x1, sp, frame.line
            mov x2, 64
            bl wbio.reader_read_line
            cmp x0, s_line2_end - s_line2
            b.eq .ok_rl2
            mov w0, 27
            bl fail
        .ok_rl2:
            add x0, sp, frame.br
            add x1, sp, frame.line
            mov x2, 64
            bl wbio.reader_read_line
            cmp x0, 2
            b.eq .ok_rl3
            mov w0, 28
            bl fail
        .ok_rl3:
            ldrb w9, [sp, frame.line]
            cmp w9, 'Z'
            b.eq .ok_rl3z
            mov w0, 29
            bl fail
        .ok_rl3z:
            add x0, sp, frame.br
            add x1, sp, frame.line
            mov x2, 64
            bl wbio.reader_read_line
            cmp x0, 0
            b.eq .ok_rleof
            mov w0, 30
            bl fail
        .ok_rleof:
            mov x0, x23
            call [iat_CloseHandle] using x8

            // 8. BCryptGenRandom: fill + u64
            add x0, sp, frame.rng1
            mov x1, 32
            bl wrng.fill_bytes
            cmp x0, 0
            b.eq .ok_rf1
            mov w0, 31
            bl fail
        .ok_rf1:
            add x0, sp, frame.rng2
            mov x1, 32
            bl wrng.fill_bytes
            cmp x0, 0
            b.eq .ok_rf2
            mov w0, 32
            bl fail
        .ok_rf2:
            ldr x9,  [sp, frame.rng1]
            ldr x10, [sp, frame.rng2]
            cmp x9, x10
            b.ne .ok_rneq
            mov w0, 33
            bl fail
        .ok_rneq:
            bl wrng.u64
            cmp x1, 1
            b.eq .ok_ru1
            mov w0, 34
            bl fail
        .ok_ru1:
            str x0, [sp, frame.r1]
            bl wrng.u64
            cmp x1, 1
            b.eq .ok_ru2
            mov w0, 35
            bl fail
        .ok_ru2:
            str x0, [sp, frame.r2]
            ldr x9,  [sp, frame.r1]
            ldr x10, [sp, frame.r2]
            cmp x9, x10
            b.ne .ok_all
            mov w0, 36
            bl fail
        .ok_all:
            mov w0, 0
            bl wio.exit_process
        end
        ret

elseif_arch x86_64
    align 16
    fail:
        sub rsp, 40
        call wio.exit_process

    align 16
    main_entry:
        frame save rbx, rdi, rsi, r12, r13, r14, outargs 64, locals(con: wio.WinConsole, clk: wio.WinClock, bw: wbio.WinBufWriter, br: wbio.WinBufReader, r1: u64, r2: u64, path1: u8[260], path2: u8[260], rbuf: u8[128], line: u8[64], iobuf: u8[16], rng1: u8[32], rng2: u8[32]) align 16
            // 1. Console init + formatted output + stderr
            lea rbx, [rsp + frame.con]
            mov rcx, rbx
            call wio.con_init
            mov rcx, rbx
            lea rdx, [rel s_hdr]
            call wio.con_puts
            mov rcx, rbx
            mov edx, 123456
            call wio.con_put_u64
            mov rcx, rbx
            lea rdx, [rel s_sp]
            call wio.con_puts
            mov rcx, rbx
            mov rdx, -987
            call wio.con_put_i64
            mov rcx, rbx
            lea rdx, [rel s_nl]
            call wio.con_puts

            mov rcx, rbx
            lea rdx, [rel s_err]
            mov r8d, s_err_end - s_err
            call wio.con_write_err
            cmp rax, s_err_end - s_err
            je .ok_err
            mov ecx, 1
            call fail
        .ok_err:
            mov rcx, rbx
            call wio.con_enable_vt

            // 2. PID, HMODULE, LoadLibrary/GetProcAddress
            call wio.get_pid
            mov r12d, eax
            test r12d, r12d
            jnz .ok_pid
            mov ecx, 2
            call fail
        .ok_pid:
            call wio.get_module_handle
            test rax, rax
            jnz .ok_hmod
            mov ecx, 3
            call fail
        .ok_hmod:
            lea rcx, [rel s_k32]
            call wio.load_library
            mov r13, rax
            test r13, r13
            jnz .ok_ll
            mov ecx, 4
            call fail
        .ok_ll:
            mov rcx, r13
            lea rdx, [rel s_gpid]
            call wio.get_proc_address
            test rax, rax
            jnz .ok_gpa
            mov ecx, 5
            call fail
        .ok_gpa:
            call rax
            cmp eax, r12d
            je .ok_pid2
            mov ecx, 6
            call fail
        .ok_pid2:
            mov rcx, r13
            call wio.free_library

            // 3. VirtualAlloc + VirtualProtect + VirtualFree
            mov ecx, 65536
            call wio.vmem_alloc
            mov r13, rax
            test r13, r13
            jnz .ok_va
            mov ecx, 7
            call fail
        .ok_va:
            mov qword [r13], 0x55AA1234
            mov rcx, r13
            mov edx, 4096
            mov r8d, w32.PAGE_READONLY
            call wio.vmem_protect
            cmp rax, 1
            je .ok_vp1
            mov ecx, 8
            call fail
        .ok_vp1:
            cmp qword [r13], 0x55AA1234
            je .ok_vread
            mov ecx, 9
            call fail
        .ok_vread:
            mov rcx, r13
            mov edx, 4096
            mov r8d, w32.PAGE_READWRITE
            call wio.vmem_protect
            cmp rax, 1
            je .ok_vp2
            mov ecx, 10
            call fail
        .ok_vp2:
            mov rcx, r13
            call wio.vmem_free

            // 4. QPC monotonic ns clock + sleep_ms + elapsed_f32
            lea r13, [rsp + frame.clk]
            mov rcx, r13
            call wio.clock_init
            mov rcx, r13
            call wio.clock_monotonic_ns
            mov r14, rax
            mov ecx, 20
            call wio.sleep_ms
            mov rcx, r13
            call wio.clock_monotonic_ns
            sub rax, r14
            cmp rax, 5000000
            jae .ok_clk
            mov ecx, 11
            call fail
        .ok_clk:
            mov rcx, r13
            call wio.clock_elapsed_f32
            xorps xmm1, xmm1
            ucomiss xmm0, xmm1
            ja .ok_f32
            mov ecx, 12
            call fail
        .ok_f32:

            // 5. CLI paths --f1 and --f2
            call wio.get_cmdline
            mov r14, rax
            mov rcx, r14
            lea rdx, [rel s_fl1]
            lea r8, [rsp + frame.path1]
            mov r9d, 260
            call cli.cmdline_find_flag
            test rax, rax
            jnz .ok_p1
            mov ecx, 13
            call fail
        .ok_p1:
            mov rcx, r14
            lea rdx, [rel s_fl2]
            lea r8, [rsp + frame.path2]
            mov r9d, 260
            call cli.cmdline_find_flag
            test rax, rax
            jnz .ok_p2
            mov ecx, 14
            call fail
        .ok_p2:

            // 6. file_write_two + file_read_all + negative missing file
            lea rcx, [rsp + frame.path1]
            lea rdx, [rel s_part1]
            mov r8d, s_part1_end - s_part1
            lea r9, [rel s_part2]
            mov qword [rsp + 32], s_part2_end - s_part2
            call wio.file_write_two
            cmp rax, 1
            je .ok_fwt
            mov ecx, 15
            call fail
        .ok_fwt:
            lea rcx, [rsp + frame.path1]
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 128
            call wio.file_read_all
            cmp rax, (s_part1_end - s_part1) + (s_part2_end - s_part2)
            je .ok_fra
            mov ecx, 16
            call fail
        .ok_fra:
            cmp byte [rsp + frame.rbuf + 0], 'H'
            je .ok_fb0
            mov ecx, 17
            call fail
        .ok_fb0:
            cmp byte [rsp + frame.rbuf + 6], 'W'
            je .ok_fb6
            mov ecx, 18
            call fail
        .ok_fb6:
            lea rcx, [rel s_missing]
            lea rdx, [rsp + frame.rbuf]
            mov r8d, 16
            call wio.file_read_all
            cmp rax, -1
            je .ok_miss
            mov ecx, 19
            call fail
        .ok_miss:

            // 7. WinBufWriter + WinBufReader roundtrip with 16-byte buffer
            lea rcx, [rsp + frame.path2]
            mov edx, w32.GENERIC_WRITE
            xor r8d, r8d
            xor r9d, r9d
            mov dword [rsp + 32], w32.CREATE_ALWAYS
            mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
            mov qword [rsp + 48], 0
            call [iat_CreateFileA]
            mov rdi, rax
            cmp rdi, -1
            jne .ok_cfw
            mov ecx, 20
            call fail
        .ok_cfw:
            lea rcx, [rsp + frame.bw]
            mov rdx, rdi
            lea r8, [rsp + frame.iobuf]
            mov r9d, 16
            call wbio.writer_init

            lea rcx, [rsp + frame.bw]
            lea rdx, [rel s_line1]
            call wbio.writer_write_cstr
            cmp rax, 6
            je .ok_bw1
            mov ecx, 21
            call fail
        .ok_bw1:
            lea rcx, [rsp + frame.bw]
            lea rdx, [rel s_line2]
            mov r8d, s_line2_end - s_line2
            call wbio.writer_write
            cmp rax, s_line2_end - s_line2
            je .ok_bw2
            mov ecx, 22
            call fail
        .ok_bw2:
            lea rcx, [rsp + frame.bw]
            mov edx, 'Z'
            call wbio.writer_write_byte
            cmp rax, 1
            je .ok_bw3
            mov ecx, 23
            call fail
        .ok_bw3:
            lea rcx, [rsp + frame.bw]
            mov edx, 10
            call wbio.writer_write_byte
            lea rcx, [rsp + frame.bw]
            call wbio.writer_flush
            test rax, rax
            jz .ok_bfl
            mov ecx, 24
            call fail
        .ok_bfl:
            mov rcx, rdi
            call [iat_CloseHandle]

            // Reopen for WinBufReader
            lea rcx, [rsp + frame.path2]
            mov edx, w32.GENERIC_READ
            mov r8d, w32.FILE_SHARE_READ
            xor r9d, r9d
            mov dword [rsp + 32], w32.OPEN_EXISTING
            mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
            mov qword [rsp + 48], 0
            call [iat_CreateFileA]
            mov rdi, rax
            cmp rdi, -1
            jne .ok_cfr
            mov ecx, 25
            call fail
        .ok_cfr:
            lea rcx, [rsp + frame.br]
            mov rdx, rdi
            lea r8, [rsp + frame.iobuf]
            mov r9d, 16
            call wbio.reader_init

            lea rcx, [rsp + frame.br]
            lea rdx, [rsp + frame.line]
            mov r8d, 64
            call wbio.reader_read_line
            cmp rax, 6
            je .ok_rl1
            mov ecx, 26
            call fail
        .ok_rl1:
            lea rcx, [rsp + frame.br]
            lea rdx, [rsp + frame.line]
            mov r8d, 64
            call wbio.reader_read_line
            cmp rax, s_line2_end - s_line2
            je .ok_rl2
            mov ecx, 27
            call fail
        .ok_rl2:
            lea rcx, [rsp + frame.br]
            lea rdx, [rsp + frame.line]
            mov r8d, 64
            call wbio.reader_read_line
            cmp rax, 2
            je .ok_rl3
            mov ecx, 28
            call fail
        .ok_rl3:
            cmp byte [rsp + frame.line], 'Z'
            je .ok_rl3z
            mov ecx, 29
            call fail
        .ok_rl3z:
            lea rcx, [rsp + frame.br]
            lea rdx, [rsp + frame.line]
            mov r8d, 64
            call wbio.reader_read_line
            test rax, rax
            jz .ok_rleof
            mov ecx, 30
            call fail
        .ok_rleof:
            mov rcx, rdi
            call [iat_CloseHandle]

            // 8. BCryptGenRandom
            lea rcx, [rsp + frame.rng1]
            mov edx, 32
            call wrng.fill_bytes
            test rax, rax
            jz .ok_rf1
            mov ecx, 31
            call fail
        .ok_rf1:
            lea rcx, [rsp + frame.rng2]
            mov edx, 32
            call wrng.fill_bytes
            test rax, rax
            jz .ok_rf2
            mov ecx, 32
            call fail
        .ok_rf2:
            mov rax, [rsp + frame.rng1]
            cmp rax, [rsp + frame.rng2]
            jne .ok_rneq
            mov ecx, 33
            call fail
        .ok_rneq:
            call wrng.u64
            cmp rdx, 1
            je .ok_ru1
            mov ecx, 34
            call fail
        .ok_ru1:
            mov [rsp + frame.r1], rax
            call wrng.u64
            cmp rdx, 1
            je .ok_ru2
            mov ecx, 35
            call fail
        .ok_ru2:
            mov [rsp + frame.r2], rax
            mov rax, [rsp + frame.r1]
            cmp rax, [rsp + frame.r2]
            jne .ok_all
            mov ecx, 36
            call fail
        .ok_all:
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
emit wbio.iat
emit wrng.iat
emit k32x_iat
iat_end:

idt_start:
emit wio.idt
emit wbio.idt
emit wrng.idt
emit k32x_idt
fill 20, 0
idt_end:

emit wio.rdata
emit wbio.rdata
emit wrng.rdata
emit k32x_rdata

s_hdr:      cstr "WIO_OK "
s_sp:       cstr " "
s_nl:       cstr "\n"
s_err:      byte "WIO_ERR_OK\n"
s_err_end:
s_k32:      cstr "KERNEL32.dll"
s_gpid:     cstr "GetCurrentProcessId"
s_fl1:      cstr "--f1"
s_fl2:      cstr "--f2"
s_part1:    byte "Hello,"
s_part1_end:
s_part2:    byte "World!\n"
s_part2_end:
s_missing:  cstr "C:\\__sapphire_definitely_does_not_exist_12345.bin"
s_line1:    cstr "alpha\n"
s_line2:    byte "0123456789abcdef_long_line_over_16B\n"
s_line2_end:
align 0x1000
rdata_end:

data_start:
    fill 0x200, 0
EOF

for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/win32_io_test.asm" -o "$TMP/wio_${t}.exe"
    "$SEED" build --target "$t" "$TMP/win32_io_test.asm" -o "$TMP/wio_${t}_s.exe"
    cmp "$TMP/wio_${t}.exe" "$TMP/wio_${t}_s.exe"
done
echo "PASS: Built win64_a64 & win64_x64 test EXEs (C17 vs selfhost byte-identical)."

echo "=== 3. Live Windows Native Execution (win64_a64 & win64_x64) ==="
win64_detect
if [ "$WIN64_A64_CAN_RUN" -eq 1 ] || [ "$WIN64_X64_CAN_RUN" -eq 1 ]; then
    WIN_TMP="$(win64_mktemp_dir sapphire_wio)"
    for t in win64_a64 win64_x64; do
        if [ "$t" = "win64_a64" ] && [ "$WIN64_A64_CAN_RUN" -ne 1 ]; then continue; fi
        if [ "$t" = "win64_x64" ] && [ "$WIN64_X64_CAN_RUN" -ne 1 ]; then continue; fi
        cp "$TMP/wio_${t}.exe" "$WIN_TMP/wio_${t}.exe"
        chmod +x "$WIN_TMP/wio_${t}.exe"
        F1_W="$(wslpath -w "$WIN_TMP/f1_${t}.txt")"
        F2_W="$(wslpath -w "$WIN_TMP/f2_${t}.txt")"
        OUT="$("$WIN_TMP/wio_${t}.exe" --f1 "$F1_W" --f2 "$F2_W" 2>"$TMP/err_${t}.txt" | tr -d '\r')"
        ERR="$(tr -d '\r' < "$TMP/err_${t}.txt")"
        if [ "$OUT" != "WIO_OK 123456 -987" ]; then
            echo "FAIL ($t): stdout='$OUT' (expected 'WIO_OK 123456 -987')"
            exit 1
        fi
        if [ "$ERR" != "WIO_ERR_OK" ]; then
            echo "FAIL ($t): stderr='$ERR' (expected 'WIO_ERR_OK')"
            exit 1
        fi
        echo "PASS: Live Windows $t — Console, VMem, QPC/Sleep, Files, WinBufWriter/Reader & BCrypt CSPRNG!"
    done
else
    echo "INFO: No WSL2 Windows interop detected; live Windows execution skipped."
fi

echo "ALL WIN32 IO / BUFIO / RNG TESTS PASSED!"
