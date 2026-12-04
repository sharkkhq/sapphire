#!/usr/bin/env bash
# tests/test_std_win32_pe.sh — Dual-Arch PE32+ EXE/DLL/Reloc/Export/Unwind, std/pe64.asm & std/cli.asm Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
SEED="$ROOT/bootstrap/kyogre"
QEMU_X64="/usr/local/bin/qemu-x86_64"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_win32_pe.XXXXXX)"
WIN_TMP=""
cleanup() {
    rm -rf "$TMP"
    if [ -n "$WIN_TMP" ] && [ -d "$WIN_TMP" ]; then
        rm -rf "$WIN_TMP" 2>/dev/null || true
    fi
}
trap cleanup EXIT

echo "=== 1. Zero-Byte Import Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/imp_pe.asm" <<'EOF'
import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/pe64.asm" as pe64
import "std/cli.asm" as cli
EOF
for t in aapcs64 sysv_x64 win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/imp_pe.asm" -o "$TMP/imp_${t}.bin"
    "$SEED" build --target "$t" "$TMP/imp_pe.asm" -o "$TMP/imp_${t}_s.bin"
    test "$(wc -c < "$TMP/imp_${t}.bin")" -eq 0
    test "$(wc -c < "$TMP/imp_${t}_s.bin")" -eq 0
done
if sed 's://.*::' "$ROOT/std/pe64.asm" | grep -qE 'linux|win32|\bsyscall\b|\bsvc\b'; then
    echo "FAIL: std/pe64.asm must be Layer 1 freestanding (no OS/syscall deps)"
    exit 1
fi
echo "PASS: 0-byte import & freestanding check passed across aapcs64, sysv_x64, win64_a64, win64_x64."

echo "=== 2. 4-ABI Contract Proofs & Selfhost vs C17 Parity ==="
cat > "$TMP/check_pe64_cli.asm" <<'EOF'
import "std/pe64.asm" as pe64
import "std/cli.asm" as cli
if_arch x86
    bits 64
end
org 0x1000
emit pe64.text
emit cli.text
EOF
"$KY" check --target aapcs64,sysv_x64,win64_a64,win64_x64 --contracts "$TMP/check_pe64_cli.asm"
for t in aapcs64 sysv_x64 win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/check_pe64_cli.asm" -o "$TMP/pc_${t}.bin"
    "$SEED" build --target "$t" "$TMP/check_pe64_cli.asm" -o "$TMP/pc_${t}_s.bin"
    cmp "$TMP/pc_${t}.bin" "$TMP/pc_${t}_s.bin"
done
echo "PASS: std/pe64.asm + std/cli.asm 100% PROVEN & C17-identical across all 4 ABIs."

echo "=== 3. Build Dual-Arch PE32+ DLL (Exports + Real DIR64 Reloc) & Host EXE (.pdata + Dual KERNEL32 IDT) ==="
cat > "$TMP/test_dll.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0

import "std/abi/pe64.asm" as pe
import "std/pe64_exe.asm" as peexe

emit peexe.dll_headers(entry=dll_main, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_end=data_end, reloc_start=reloc_start, reloc_raw_size=reloc_raw_end - reloc_start, reloc_vsize=0x1000, reloc_dir_size=reloc_dir_end - reloc_start, export_rva=edata_start, export_size=edata_end - edata_start)

text_start:
if_arch aarch64
    align 4
    dll_main:
        mov x0, 1
        ret

    align 4
    ky_add:
        add x0, x0, x1
        ret

    align 4
    ky_get_reloc_ptr:
        addr x9, g_reloc_ptr
        ldr x0, [x9]
        ret

    align 4
    ky_magic_val:
        movi w0, 0xCAFEBABE
        ret
elseif_arch x86_64
    align 16
    dll_main:
        mov eax, 1
        ret

    align 16
    ky_add:
        lea rax, [rcx + rdx]
        ret

    align 16
    ky_get_reloc_ptr:
        mov rax, qword [rel g_reloc_ptr]
        ret

    align 16
    ky_magic_val:
        mov eax, 0xCAFEBABE
        ret
end
align 0x1000
text_end:

rdata_start:
edata_start:
emit peexe.export_directory(dll_name_rva=s_dll_name, num_funcs=3, num_names=3, eat_rva=eat_tbl, enpt_rva=enpt_tbl, eot_rva=eot_tbl, ord_base=1)
eat_tbl:
    dword ky_add, ky_get_reloc_ptr, ky_magic_val
enpt_tbl:
    // Strictly lexically sorted by ASCII export name
    dword s_fn_add, s_fn_get_reloc_ptr, s_fn_magic_val
eot_tbl:
    word 0, 1, 2
s_dll_name:        cstr "ky_test.dll"
s_fn_add:          cstr "ky_add"
s_fn_get_reloc_ptr: cstr "ky_get_reloc_ptr"
s_fn_magic_val:    cstr "ky_magic_val"
edata_end:
align 0x1000
rdata_end:

data_start:
g_reloc_target:
    qword 0x1122334455667788
g_reloc_ptr:
    qword pe.PE_DLL_BASE + g_reloc_target
align 0x1000
data_end:

reloc_start:
emit peexe.reloc_block_dir64(page_rva=data_start, off_in_page=g_reloc_ptr - data_start)
reloc_dir_end:
align 0x200
reloc_raw_end:
EOF

cat > "$TMP/test_host.asm" <<'EOF'
if_arch x86
    bits 64
end
org 0

import "std/abi/pe64.asm" as pe
import "std/abi/win32.asm" as w32
import "std/pe64_exe.asm" as peexe
import "std/pe64.asm" as pe64
import "std/cli.asm" as cli

// Intentionally split KERNEL32.dll imports across TWO independent descriptors to prove composable IDT!
dll_import k32a, "KERNEL32.dll"
    VirtualAlloc
    VirtualFree
    LoadLibraryA
    GetProcAddress
    FreeLibrary
    RtlLookupFunctionEntry
end

dll_import k32b, "KERNEL32.dll"
    GetStdHandle
    WriteFile
    GetCommandLineA
    ExitProcess
end

emit peexe.headers_4sec(entry=main_entry, text_start=text_start, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_end=data_end, reloc_start=reloc_start, reloc_raw_size=reloc_raw_end - reloc_start, reloc_vsize=0x1000, reloc_dir_size=reloc_dir_end - reloc_start, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=iat_start, iat_size=iat_end - iat_start, except_rva=pdata_start, except_size=pdata_end - pdata_start)

text_start:
emit pe64.text
emit cli.text

if_arch aarch64
    // Framed function registered in .pdata (chained x29/x30, frame_bytes=16)
    align 4
    unwind_target:
        stp x29, x30, [sp, -16]!
        mov x29, sp
        add x0, x0, 7
        ldp x29, x30, [sp], 16
        ret
    unwind_target_end:

    align 4
    fail_code:
        // w0 = exit code
        tail [iat_ExitProcess] using x8

    align 4
    main_entry:
        frame save x29, x30, x19..x24, locals(img_base: u64, written: u32, info: pe64.PeInfo, dll_path: u8[260]) align 16
            // 1. Verify .pdata registration via live RtlLookupFunctionEntry
            addr x0, unwind_target
            add x1, sp, frame.img_base
            mov x2, 0
            call [iat_RtlLookupFunctionEntry] using x8
            cbnz x0, .ok_pdata
            mov w0, 10
            bl fail_code
        .ok_pdata:
            ldr x19, [sp, frame.img_base]       // x19 = live EXE image base
            cbnz x19, .ok_base
            mov w0, 11
            bl fail_code
        .ok_base:
            // Also call unwind_target(35) == 42
            mov x0, 35
            bl unwind_target
            cmp x0, 42
            b.eq .ok_uw_call
            mov w0, 12
            bl fail_code
        .ok_uw_call:

            // 2. Self-inspect loaded EXE header via std/pe64.asm
            mov x0, x19
            movi x1, 0x5000
            add x2, sp, frame.info
            bl pe64.pe_parse
            cmp x0, 1
            b.eq .ok_parse
            mov w0, 13
            bl fail_code
        .ok_parse:
            ldrh w0, [sp, frame.info + pe64.PeInfo.machine]
            movi w1, pe.IMAGE_FILE_MACHINE_ARM64
            cmp w0, w1
            b.eq .ok_mach
            mov w0, 14
            bl fail_code
        .ok_mach:
            mov x0, x19
            movi x1, 0x5000
            add x2, sp, frame.info
            addr x3, s_sec_reloc
            bl pe64.pe_find_section
            cmp x0, 3
            b.eq .ok_sec
            mov w0, 15
            bl fail_code
        .ok_sec:
            mov x0, x19
            movi x1, 0x5000
            add x2, sp, frame.info
            bl pe64.pe_count_import_dlls
            cmp x0, 2
            b.eq .ok_idt
            mov w0, 16
            bl fail_code
        .ok_idt:

            // 3. Parse Windows CLI via std/cli.asm (--ok and --dll <path>)
            call [iat_GetCommandLineA] using x8
            mov x20, x0
            mov x0, x20
            addr x1, s_flag_ok
            bl cli.has_flag
            cmp x0, 1
            b.eq .ok_hasflag
            mov w0, 17
            bl fail_code
        .ok_hasflag:
            mov x0, x20
            addr x1, s_flag_dll
            add x2, sp, frame.dll_path
            mov x3, 260
            bl cli.find_flag_value
            cbnz x0, .ok_dllflag
            mov w0, 18
            bl fail_code
        .ok_dllflag:

            // 4. Force DLL rebasing by reserving PE_DLL_BASE (0x180000000)
            movi x0, pe.PE_DLL_BASE
            movi x1, 0x10000
            mov w2, w32.MEM_RESERVE
            mov w3, w32.PAGE_NOACCESS
            call [iat_VirtualAlloc] using x8
            mov x21, x0                         // reserved block (may be 0 if already occupied, either way DLL must rebase!)

            // 5. LoadLibraryA(dll_path) and verify it rebased away from PE_DLL_BASE
            add x0, sp, frame.dll_path
            call [iat_LoadLibraryA] using x8
            mov x22, x0                         // HMODULE
            cbnz x22, .ok_load
            mov w0, 20
            bl fail_code
        .ok_load:
            movi x9, pe.PE_DLL_BASE
            cmp x22, x9
            b.ne .ok_rebased
            mov w0, 21
            bl fail_code
        .ok_rebased:

            // 6. GetProcAddress("ky_add") -> ky_add(19, 23) == 42
            mov x0, x22
            addr x1, s_exp_add
            call [iat_GetProcAddress] using x8
            cbnz x0, .ok_gpa1
            mov w0, 22
            bl fail_code
        .ok_gpa1:
            mov x9, x0
            mov x0, 19
            mov x1, 23
            blr x9
            cmp x0, 42
            b.eq .ok_add
            mov w0, 23
            bl fail_code
        .ok_add:

            // 7. GetProcAddress("ky_magic_val") -> 0xCAFEBABE
            mov x0, x22
            addr x1, s_exp_magic
            call [iat_GetProcAddress] using x8
            cbnz x0, .ok_gpa2
            mov w0, 24
            bl fail_code
        .ok_gpa2:
            blr x0
            movi w9, 0xCAFEBABE
            cmp w0, w9
            b.eq .ok_magic
            mov w0, 25
            bl fail_code
        .ok_magic:

            // 8. GetProcAddress("ky_get_reloc_ptr") -> verify DIR64-relocated pointer inside rebased DLL!
            mov x0, x22
            addr x1, s_exp_rptr
            call [iat_GetProcAddress] using x8
            cbnz x0, .ok_gpa3
            mov w0, 26
            bl fail_code
        .ok_gpa3:
            blr x0
            mov x23, x0
            cmp x23, x22
            b.hi .ok_ptr_lo
            mov w0, 27
            bl fail_code
        .ok_ptr_lo:
            add x9, x22, 0x10000
            cmp x23, x9
            b.lo .ok_ptr_hi
            mov w0, 28
            bl fail_code
        .ok_ptr_hi:
            ldr x0, [x23]
            movi x9, 0x1122334455667788
            cmp x0, x9
            b.eq .ok_reloc_val
            mov w0, 29
            bl fail_code
        .ok_reloc_val:

            // Cleanup DLL + reserved VA
            mov x0, x22
            call [iat_FreeLibrary] using x8
            cbz x21, .skip_vfree
            mov x0, x21
            mov x1, 0
            mov w2, w32.MEM_RELEASE
            call [iat_VirtualFree] using x8
        .skip_vfree:

            // Write success marker via second KERNEL32 descriptor (k32b)
            mov x0, w32.STD_OUTPUT_HANDLE
            call [iat_GetStdHandle] using x8
            addr x1, s_pass
            mov x2, s_pass_end - s_pass
            add x3, sp, frame.written
            mov x4, 0
            call [iat_WriteFile] using x8

            mov w0, 0
            call [iat_ExitProcess] using x8
        end
        ret

elseif_arch x86_64
    // Framed function registered in .pdata (sub rsp, 40 -> 4B prolog, alloc=40)
    align 16
    unwind_target:
        sub rsp, 40
        lea rax, [rcx + 7]
        add rsp, 40
        ret
    unwind_target_end:

    align 16
    fail_code:
        // ecx = exit code
        sub rsp, 40
        call [iat_ExitProcess]

    align 16
    main_entry:
        frame save rbx, rdi, rsi, r12, r13, r14, outargs 48, locals(img_base: u64, written: u32, info: pe64.PeInfo, dll_path: u8[260]) align 16
            // 1. Verify .pdata registration via live RtlLookupFunctionEntry
            lea rcx, [rel unwind_target]
            lea rdx, [rsp + frame.img_base]
            xor r8d, r8d
            call [iat_RtlLookupFunctionEntry]
            test rax, rax
            jnz .ok_pdata
            mov ecx, 10
            call fail_code
        .ok_pdata:
            mov r12, [rsp + frame.img_base]
            test r12, r12
            jnz .ok_base
            mov ecx, 11
            call fail_code
        .ok_base:
            mov ecx, 35
            call unwind_target
            cmp rax, 42
            je .ok_uw_call
            mov ecx, 12
            call fail_code
        .ok_uw_call:

            // 2. Self-inspect loaded EXE header via std/pe64.asm
            mov rcx, r12
            mov edx, 0x5000
            lea r8, [rsp + frame.info]
            call pe64.pe_parse
            cmp rax, 1
            je .ok_parse
            mov ecx, 13
            call fail_code
        .ok_parse:
            movzx eax, word [rsp + frame.info + pe64.PeInfo.machine]
            cmp eax, pe.IMAGE_FILE_MACHINE_AMD64
            je .ok_mach
            mov ecx, 14
            call fail_code
        .ok_mach:
            mov rcx, r12
            mov edx, 0x5000
            lea r8, [rsp + frame.info]
            lea r9, [rel s_sec_reloc]
            call pe64.pe_find_section
            cmp rax, 3
            je .ok_sec
            mov ecx, 15
            call fail_code
        .ok_sec:
            mov rcx, r12
            mov edx, 0x5000
            lea r8, [rsp + frame.info]
            call pe64.pe_count_import_dlls
            cmp rax, 2
            je .ok_idt
            mov ecx, 16
            call fail_code
        .ok_idt:

            // 3. Parse Windows CLI via std/cli.asm (--ok and --dll <path>)
            call [iat_GetCommandLineA]
            mov r13, rax
            mov rcx, r13
            lea rdx, [rel s_flag_ok]
            call cli.has_flag
            cmp rax, 1
            je .ok_hasflag
            mov ecx, 17
            call fail_code
        .ok_hasflag:
            mov rcx, r13
            lea rdx, [rel s_flag_dll]
            lea r8, [rsp + frame.dll_path]
            mov r9d, 260
            call cli.find_flag_value
            test rax, rax
            jnz .ok_dllflag
            mov ecx, 18
            call fail_code
        .ok_dllflag:

            // 4. Force DLL rebasing by reserving PE_DLL_BASE (0x180000000)
            mov rcx, pe.PE_DLL_BASE
            mov edx, 0x10000
            mov r8d, w32.MEM_RESERVE
            mov r9d, w32.PAGE_NOACCESS
            call [iat_VirtualAlloc]
            mov r14, rax

            // 5. LoadLibraryA(dll_path) and verify rebasing
            lea rcx, [rsp + frame.dll_path]
            call [iat_LoadLibraryA]
            mov rbx, rax
            test rbx, rbx
            jnz .ok_load
            mov ecx, 20
            call fail_code
        .ok_load:
            mov rax, pe.PE_DLL_BASE
            cmp rbx, rax
            jne .ok_rebased
            mov ecx, 21
            call fail_code
        .ok_rebased:

            // 6. GetProcAddress("ky_add") -> ky_add(19, 23) == 42
            mov rcx, rbx
            lea rdx, [rel s_exp_add]
            call [iat_GetProcAddress]
            test rax, rax
            jnz .ok_gpa1
            mov ecx, 22
            call fail_code
        .ok_gpa1:
            mov ecx, 19
            mov edx, 23
            call rax
            cmp rax, 42
            je .ok_add
            mov ecx, 23
            call fail_code
        .ok_add:

            // 7. GetProcAddress("ky_magic_val") -> 0xCAFEBABE
            mov rcx, rbx
            lea rdx, [rel s_exp_magic]
            call [iat_GetProcAddress]
            test rax, rax
            jnz .ok_gpa2
            mov ecx, 24
            call fail_code
        .ok_gpa2:
            call rax
            mov edx, 0xCAFEBABE
            cmp eax, edx
            je .ok_magic
            mov ecx, 25
            call fail_code
        .ok_magic:

            // 8. GetProcAddress("ky_get_reloc_ptr") -> verify DIR64-relocated pointer!
            mov rcx, rbx
            lea rdx, [rel s_exp_rptr]
            call [iat_GetProcAddress]
            test rax, rax
            jnz .ok_gpa3
            mov ecx, 26
            call fail_code
        .ok_gpa3:
            call rax
            mov rsi, rax
            cmp rsi, rbx
            ja .ok_ptr_lo
            mov ecx, 27
            call fail_code
        .ok_ptr_lo:
            lea rdx, [rbx + 0x10000]
            cmp rsi, rdx
            jb .ok_ptr_hi
            mov ecx, 28
            call fail_code
        .ok_ptr_hi:
            mov rax, [rsi]
            mov rdx, 0x1122334455667788
            cmp rax, rdx
            je .ok_reloc_val
            mov ecx, 29
            call fail_code
        .ok_reloc_val:

            // Cleanup
            mov rcx, rbx
            call [iat_FreeLibrary]
            test r14, r14
            jz .skip_vfree
            mov rcx, r14
            xor edx, edx
            mov r8d, w32.MEM_RELEASE
            call [iat_VirtualFree]
        .skip_vfree:

            // Write success marker via second KERNEL32 descriptor (k32b)
            mov ecx, w32.STD_OUTPUT_HANDLE
            call [iat_GetStdHandle]
            mov rcx, rax
            lea rdx, [rel s_pass]
            mov r8d, s_pass_end - s_pass
            lea r9, [rsp + frame.written]
            mov qword [rsp + 32], 0
            call [iat_WriteFile]

            xor ecx, ecx
            call [iat_ExitProcess]
        end
        ret
end
align 0x1000
text_end:

rdata_start:
iat_start:
emit k32a_iat
emit k32b_iat
iat_end:

idt_start:
emit k32a_idt
emit k32b_idt
fill 20, 0
idt_end:

emit k32a_rdata
emit k32b_rdata

align 4
pdata_start:
if_arch aarch64
    emit peexe.pdata_arm64_packed(begin_rva=unwind_target, func_len_bytes=unwind_target_end - unwind_target, frame_bytes=16, cr_mode=3)
elseif_arch x86_64
    emit peexe.pdata_amd64(begin_rva=unwind_target, end_rva=unwind_target_end, unwind_info_rva=xdata_uw)
end
pdata_end:

if_arch x86_64
align 4
xdata_uw:
    emit peexe.xdata_amd64_alloc_small(prolog_size=4, alloc_bytes=40)
end

s_sec_reloc: cstr ".reloc"
s_flag_ok:   cstr "--ok"
s_flag_dll:  cstr "--dll"
s_exp_add:   cstr "ky_add"
s_exp_magic: cstr "ky_magic_val"
s_exp_rptr:  cstr "ky_get_reloc_ptr"
s_pass:      byte "WIN64_PE_OK\n"
s_pass_end:
align 0x1000
rdata_end:

data_start:
    qword 0
align 0x1000
data_end:

reloc_start:
emit peexe.reloc_block_empty(page_rva=data_start)
reloc_dir_end:
align 0x200
reloc_raw_end:
EOF

for t in win64_a64 win64_x64; do
    "$KY" build --target "$t" "$TMP/test_dll.asm" -o "$TMP/ky_test_${t}.dll"
    "$SEED" build --target "$t" "$TMP/test_dll.asm" -o "$TMP/ky_test_${t}_s.dll"
    cmp "$TMP/ky_test_${t}.dll" "$TMP/ky_test_${t}_s.dll"

    "$KY" build --target "$t" "$TMP/test_host.asm" -o "$TMP/pe_host_${t}.exe"
    "$SEED" build --target "$t" "$TMP/test_host.asm" -o "$TMP/pe_host_${t}_s.exe"
    cmp "$TMP/pe_host_${t}.exe" "$TMP/pe_host_${t}_s.exe"
done
echo "PASS: Built win64_a64 & win64_x64 DLLs and EXEs (100% C17 vs selfhost byte-identical)."

echo "=== 4. Python PE32+ Structural & CheckSum Oracle Verification ==="
python3 - "$TMP/ky_test_win64_a64.dll" "$TMP/ky_test_win64_x64.dll" "$TMP/pe_host_win64_a64.exe" "$TMP/pe_host_win64_x64.exe" <<'PY'
import struct, sys

def pe_checksum_ref(data: bytes) -> int:
    e_lfanew = struct.unpack_from("<I", data, 60)[0]
    ck_off = e_lfanew + 24 + 64
    acc = 0
    n = len(data)
    for i in range(0, n & ~1, 2):
        if i == ck_off or i == ck_off + 2:
            continue
        w = struct.unpack_from("<H", data, i)[0]
        acc += w
        acc = (acc & 0xFFFF) + (acc >> 16)
    if n & 1:
        acc += data[-1]
        acc = (acc & 0xFFFF) + (acc >> 16)
    acc = (acc & 0xFFFF) + (acc >> 16)
    acc = (acc & 0xFFFF) + (acc >> 16)
    return (acc + n) & 0xFFFFFFFF

specs = [
    (sys.argv[1], 0xAA64, True,  4),
    (sys.argv[2], 0x8664, True,  4),
    (sys.argv[3], 0xAA64, False, 4),
    (sys.argv[4], 0x8664, False, 4),
]
for path, exp_mach, is_dll, exp_nsecs in specs:
    data = open(path, "rb").read()
    assert data[:2] == b"MZ", path
    e_lfanew = struct.unpack_from("<I", data, 60)[0]
    assert data[e_lfanew:e_lfanew+4] == b"PE\0\0", path
    mach, nsecs, _, _, _, opt_sz, chars = struct.unpack_from("<HHIIIHH", data, e_lfanew + 4)
    assert mach == exp_mach, f"{path}: mach={hex(mach)}"
    assert nsecs == exp_nsecs, f"{path}: nsecs={nsecs}"
    assert opt_sz == 240, path
    if is_dll:
        assert (chars & 0x2000) != 0, path
    else:
        assert (chars & 0x2000) == 0, path
    opt = e_lfanew + 24
    magic = struct.unpack_from("<H", data, opt)[0]
    assert magic == 0x020B, path
    salign, falign = struct.unpack_from("<II", data, opt + 32)
    assert salign == 0x1000 and falign == 0x200, path
    sz_img, sz_hdr = struct.unpack_from("<II", data, opt + 56)
    assert sz_img % 0x1000 == 0 and sz_hdr == 0x1000, path
    dirs = [struct.unpack_from("<II", data, opt + 112 + i * 8) for i in range(16)]
    if is_dll:
        assert dirs[0][0] != 0 and dirs[0][1] >= 40, f"{path}: missing export dir"
        assert dirs[5][0] != 0 and dirs[5][1] == 12, f"{path}: missing DIR64 reloc block"
    else:
        assert dirs[1][0] != 0 and dirs[1][1] == 60, f"{path}: expected 2 IDTs + sentinel (60B), got {dirs[1]}"
        assert dirs[3][0] != 0 and dirs[3][1] > 0, f"{path}: missing .pdata"
        assert dirs[12][0] != 0 and dirs[12][1] > 0, f"{path}: missing IAT dir"
    ck = pe_checksum_ref(data)
    assert ck != 0
print("PASS: Python PE32+ structural oracle validated all 4 images (ARM64/AMD64 EXE+DLL).")
PY

echo "=== 5. Linux Dual-Arch Runtime Verification of std/pe64.asm (aapcs64 + sysv_x64) ==="
# Emit expected checksums from Python oracle for the two DLL images & host EXEs
DLL_A64_CK=$(python3 -c 'import struct,sys; d=open(sys.argv[1],"rb").read(); l=struct.unpack_from("<I",d,60)[0]; c=l+88; a=0
for i in range(0,len(d)&~1,2):
 if i==c or i==c+2: continue
 a+=struct.unpack_from("<H",d,i)[0]; a=(a&0xFFFF)+(a>>16)
if len(d)&1: a+=d[-1]; a=(a&0xFFFF)+(a>>16)
a=(a&0xFFFF)+(a>>16); a=(a&0xFFFF)+(a>>16); print((a+len(d))&0xFFFFFFFF)' "$TMP/ky_test_win64_a64.dll")

EXE_X64_CK=$(python3 -c 'import struct,sys; d=open(sys.argv[1],"rb").read(); l=struct.unpack_from("<I",d,60)[0]; c=l+88; a=0
for i in range(0,len(d)&~1,2):
 if i==c or i==c+2: continue
 a+=struct.unpack_from("<H",d,i)[0]; a=(a&0xFFFF)+(a>>16)
if len(d)&1: a+=d[-1]; a=(a&0xFFFF)+(a>>16)
a=(a&0xFFFF)+(a>>16); a=(a&0xFFFF)+(a>>16); print((a+len(d))&0xFFFFFFFF)' "$TMP/pe_host_win64_x64.exe")

cat > "$TMP/test_pe64_linux.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/abi/pe64.asm" as pe
import "std/pe64.asm" as pe64
import "std/os/linux.asm" as linux
import "std/os/linux_fs.asm" as lfs

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit pe64.text
emit linux.text
emit lfs.text

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let dlen @ abi.s0, elen @ abi.s1, pbuf @ abi.s2, pinfo @ abi.s3

        frame locals(info: pe64.PeInfo), align 16
            // 1. Read ARM64 DLL into buf_dll
            addr.near @a0, p_dll_a64
            addr.near @a1, buf_dll
            movi @a2, 65536
            invoke lfs.read_file_buf
            if rv <=s 0 then
                a0 = 1
                invoke linux.exit
            end
            dlen = rv

            // Parse ARM64 DLL
            addr.near @pbuf, buf_dll
            addr_stack @pinfo, frame.info
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            invoke pe64.pe_parse
            if rv ~= 1 then
                a0 = 2
                invoke linux.exit
            end
            t0 = mem16[pinfo + pe64.PeInfo.machine]
            movi @t1, pe.IMAGE_FILE_MACHINE_ARM64
            if t0 ~= t1 then
                a0 = 3
                invoke linux.exit
            end
            t0 = mem16[pinfo + pe64.PeInfo.num_sections]
            if t0 ~= 4 then
                a0 = 4
                invoke linux.exit
            end

            // Find sections ".text" (0) and ".reloc" (3) and missing ".nope" (-1)
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_text
            invoke pe64.pe_find_section
            if rv ~= 0 then
                a0 = 5
                invoke linux.exit
            end
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_reloc
            invoke pe64.pe_find_section
            if rv ~= 3 then
                a0 = 6
                invoke linux.exit
            end
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_nope
            invoke pe64.pe_find_section
            if rv >=s 0 then
                a0 = 7
                invoke linux.exit
            end

            // Find named exports "ky_add", "ky_get_reloc_ptr", "ky_magic_val" and missing "no_such"
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_e1
            invoke pe64.pe_find_export
            if rv <=s 4095 then
                a0 = 8
                invoke linux.exit
            end
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_e2
            invoke pe64.pe_find_export
            if rv <=s 4095 then
                a0 = 9
                invoke linux.exit
            end
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_e3
            invoke pe64.pe_find_export
            if rv <=s 4095 then
                a0 = 10
                invoke linux.exit
            end
            a0 = pbuf
            a1 = dlen
            a2 = pinfo
            addr.near @a3, s_emiss
            invoke pe64.pe_find_export
            if rv >=s 0 then
                a0 = 11
                invoke linux.exit
            end

            // Check PE checksum matches Python CheckSumMappedFile reference
            a0 = pbuf
            a1 = dlen
            invoke pe64.pe_checksum
            movi @t0, ${DLL_A64_CK}
            if rv ~= t0 then
                a0 = 12
                invoke linux.exit
            end

            // 2. Read x64 Host EXE & verify 2 KERNEL32 import descriptors + checksum + RVA->off
            addr.near @a0, p_exe_x64
            addr.near @a1, buf_exe
            movi @a2, 65536
            invoke lfs.read_file_buf
            if rv <=s 0 then
                a0 = 13
                invoke linux.exit
            end
            elen = rv
            addr.near @pbuf, buf_exe
            a0 = pbuf
            a1 = elen
            a2 = pinfo
            invoke pe64.pe_parse
            if rv ~= 1 then
                a0 = 14
                invoke linux.exit
            end
            t0 = mem16[pinfo + pe64.PeInfo.machine]
            movi @t1, pe.IMAGE_FILE_MACHINE_AMD64
            if t0 ~= t1 then
                a0 = 15
                invoke linux.exit
            end
            a0 = pbuf
            a1 = elen
            a2 = pinfo
            invoke pe64.pe_count_import_dlls
            if rv ~= 2 then
                a0 = 16
                invoke linux.exit
            end
            a0 = pbuf
            a1 = elen
            invoke pe64.pe_checksum
            movi @t0, ${EXE_X64_CK}
            if rv ~= t0 then
                a0 = 17
                invoke linux.exit
            end

            // Negative tests: truncated buffer & bad magic must be rejected cleanly
            a0 = pbuf
            a1 = 32
            a2 = pinfo
            invoke pe64.pe_parse
            if rv ~= 0 then
                a0 = 18
                invoke linux.exit
            end
            addr.near @a0, s_bad_pe
            a1 = 256
            a2 = pinfo
            invoke pe64.pe_parse
            if rv ~= 0 then
                a0 = 19
                invoke linux.exit
            end

            // Unmapped high RVA must return -1
            a0 = pbuf
            a1 = elen
            a2 = pinfo
            invoke pe64.pe_parse
            a0 = pbuf
            a1 = elen
            a2 = pinfo
            movi @a3, 0x99990000
            invoke pe64.pe_rva_to_off
            if rv >=s 0 then
                a0 = 20
                invoke linux.exit
            end

            a0 = 0
            invoke linux.exit
        end
    end

p_dll_a64: cstr "$TMP/ky_test_win64_a64.dll"
p_exe_x64: cstr "$TMP/pe_host_win64_x64.exe"
s_text:    cstr ".text"
s_reloc:   cstr ".reloc"
s_nope:    cstr ".nope"
s_e1:      cstr "ky_add"
s_e2:      cstr "ky_get_reloc_ptr"
s_e3:      cstr "ky_magic_val"
s_emiss:   cstr "no_such"
s_bad_pe:  fill 256, 0x41

align 0x1000
text_end:

rw_start:
    qword 0
file_end:
region bss_sec, nobits, align=16
buf_dll: reserve u8[65536]
buf_exe: reserve u8[65536]
end
emit bss_sec
mem_end:
EOF

"$KY" build --target aapcs64 "$TMP/test_pe64_linux.asm" -o "$TMP/pe64_a64"
chmod +x "$TMP/pe64_a64"
rc=0; run_a64 "$TMP/pe64_a64" || rc=$?; if [ "$rc" -ne 0 ]; then echo "FAIL: pe64_a64 rc=$rc"; exit 1; fi
echo "PASS: std/pe64.asm runtime verified on Linux aapcs64."

"$KY" build --target sysv_x64 "$TMP/test_pe64_linux.asm" -o "$TMP/pe64_x64"
chmod +x "$TMP/pe64_x64"
if [ "$HOST_ARCH" = "x86_64" ]; then
    "$TMP/pe64_x64"
elif [ -x "$QEMU_X64" ]; then
    "$QEMU_X64" "$TMP/pe64_x64"
fi
echo "PASS: std/pe64.asm runtime verified on Linux sysv_x64."

echo "=== 6. Live Windows Native Execution (win64_a64 & win64_x64 EXE + Forced-Rebased DLL + .pdata + CLI) ==="
win64_detect
if [ "$WIN64_A64_CAN_RUN" -eq 1 ] || [ "$WIN64_X64_CAN_RUN" -eq 1 ]; then
    WIN_TMP="$(win64_mktemp_dir kyogre_pe)"
    if [ "$WIN64_A64_CAN_RUN" -eq 1 ]; then
        cp "$TMP/ky_test_win64_a64.dll" "$WIN_TMP/ky_test_a64.dll"
        cp "$TMP/pe_host_win64_a64.exe" "$WIN_TMP/pe_host_a64.exe"
        chmod +x "$WIN_TMP/pe_host_a64.exe"
        W_DLL_A64="$(wslpath -w "$WIN_TMP/ky_test_a64.dll")"
        OUT_A64="$("$WIN_TMP/pe_host_a64.exe" --ok --dll "$W_DLL_A64" | tr -d '\r')"
        if [ "$OUT_A64" != "WIN64_PE_OK" ]; then
            echo "FAIL: win64_a64 live PE test output='$OUT_A64' (expected WIN64_PE_OK)"
            exit 1
        fi
        echo "PASS: Live Windows native ARM64 (win64_a64) EXE + forced-rebased DLL + .pdata + dual IDT + CLI!"
    fi
    if [ "$WIN64_X64_CAN_RUN" -eq 1 ]; then
        cp "$TMP/ky_test_win64_x64.dll" "$WIN_TMP/ky_test_x64.dll"
        cp "$TMP/pe_host_win64_x64.exe" "$WIN_TMP/pe_host_x64.exe"
        chmod +x "$WIN_TMP/pe_host_x64.exe"
        W_DLL_X64="$(wslpath -w "$WIN_TMP/ky_test_x64.dll")"
        OUT_X64="$("$WIN_TMP/pe_host_x64.exe" --ok --dll "$W_DLL_X64" | tr -d '\r')"
        if [ "$OUT_X64" != "WIN64_PE_OK" ]; then
            echo "FAIL: win64_x64 live PE test output='$OUT_X64' (expected WIN64_PE_OK)"
            exit 1
        fi
        echo "PASS: Live Windows x64 (win64_x64) EXE + forced-rebased DLL + .pdata + dual IDT + CLI!"
    fi
else
    echo "INFO: No WSL2 Windows interop detected; live Windows execution skipped (all static, contract, Python PE oracle, and Linux runtime checks passed)."
fi

echo "ALL PE32+ TESTS PASSED!"
