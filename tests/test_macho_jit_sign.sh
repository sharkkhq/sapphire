#!/usr/bin/env bash
# tests/test_macho_jit_sign.sh — Issues #151 & #154 verification suite:
#   - std/abi/darwin.asm: MAP_JIT = 0x0800
#   - std/macho64_exe.asm: hdr_cocoa_bss, got_cocoa, fixups_cocoa, hdr_metal_cocoa_bss,
#                          got_jit, fixups_jit, start_main (darwin_a64 & darwin_x64)
#   - std/os/vm.asm: jit_alloc, jit_write_begin, jit_seal, jit_free (all 6 ABIs + live x64/a64 JIT)
#   - sapphire build --sign-macho: pure-Sapphire LC_CODE_SIGNATURE SHA-256 SuperBlob verification
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_macho_jit_sign.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-On-Import & MAP_JIT Constant Check (all 6 ABIs) ==="
cat > "$TMP/zero_imp.asm" <<'EOF'
import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/os/vm.asm" as vm

assert dar.MAP_JIT == 0x0800
assert vm.JitProcs.SIZE == 16
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_imp.asm" -o "$TMP/zero_${tgt}.bin"
	sz="$(wc -c < "$TMP/zero_${tgt}.bin" | tr -d ' ')"
	test "$sz" -eq 0 || { echo "FAIL: $tgt emitted $sz bytes on import"; exit 1; }
done
echo "PASS: 0 bytes on import and MAP_JIT == 0x0800 across all 6 ABIs."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe Gates ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts --lint --fmt --pin-safe "$ROOT/std/os/vm.asm" >/dev/null
"$SAPPHIRE" check --target darwin_a64,darwin_x64 \
	--contracts --lint --fmt --pin-safe "$ROOT/std/macho64_exe.asm" >/dev/null
echo "PASS: std/os/vm.asm (all 6 ABIs) and std/macho64_exe.asm (darwin_a64,darwin_x64) passed with 0 findings."

echo "=== 3. Emitted Pin-Safe Contract Proofs for vm.text + vm.text_jit (all 6 ABIs) ==="
cat > "$TMP/vm_linux.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/vm.asm" as vm
org 0x400000
emit vm.text
emit vm.text_jit
EOF
OUT="$("$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/vm_linux.asm" 2>&1)"
CNT="$(printf '%s\n' "$OUT" | grep -c '13 proven, 0 violated, 0 unproven, 0 findings' || true)"
test "$CNT" -eq 2 || { printf '%s\n' "$OUT"; echo "FAIL: Linux vm+jit contracts"; exit 1; }

cat > "$TMP/vm_darwin.asm" <<'EOF'
pin rt @ darwin_a64:x28, darwin_x64:r15
import "std/os/vm.asm" as vm
org 0x100000000
emit vm.text
emit vm.text_jit
EOF
OUT="$("$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts "$TMP/vm_darwin.asm" 2>&1)"
CNT="$(printf '%s\n' "$OUT" | grep -c '13 proven, 0 violated, 0 unproven, 0 findings' || true)"
test "$CNT" -eq 2 || { printf '%s\n' "$OUT"; echo "FAIL: Darwin vm+jit contracts"; exit 1; }

cat > "$TMP/vm_win64.asm" <<'EOF'
import "std/os/vm.asm" as vm
org 0x1000
emit vm.text
emit vm.text_jit
align 8
emit vm.iat
align 4
emit vm.idt
align 8
emit vm.rdata
EOF
OUT="$("$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/vm_win64.asm" 2>&1)"
CNT="$(printf '%s\n' "$OUT" | grep -c '11 proven, 0 violated, 0 unproven, 0 findings' || true)"
test "$CNT" -eq 2 || { printf '%s\n' "$OUT"; echo "FAIL: Win64 vm+jit contracts"; exit 1; }
echo "PASS: 13 (Linux/Darwin) and 11 (Win64) proven, 0 violated, 0 unproven, 0 findings across all 6 ABIs."

echo "=== 4. Mach-O Templates (hdr_cocoa_bss, hdr_metal_cocoa_bss, got_jit + start_main) & --sign-macho ==="
cat > "$TMP/cocoa_bss.asm" <<'EOF'
org 0x100000000
import "std/macho64_exe.asm" as mo_exe
import "std/abi/darwin.asm" as dar

mach_hdr:
	emit mo_exe.hdr_cocoa_bss(entry=mo_exe._start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=24576)

emit mo_exe.start_main(entry_fn=app_main)

app_main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

text_end:
if_arch aarch64
	align 0x4000
else
	align 0x1000
end
data_seg:
	emit mo_exe.got_cocoa
linkedit_seg:
	emit mo_exe.fixups_cocoa(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
EOF

cat > "$TMP/metal_cocoa_bss.asm" <<'EOF'
org 0x100000000
import "std/macho64_exe.asm" as mo_exe

mach_hdr:
	emit mo_exe.hdr_metal_cocoa_bss(entry=mo_exe._start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=8192)

emit mo_exe.start_main(entry_fn=app_main)

app_main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

text_end:
if_arch aarch64
	align 0x4000
else
	align 0x1000
end
data_seg:
	emit mo_exe.got_metal_cocoa
linkedit_seg:
	emit mo_exe.fixups_metal_cocoa(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
EOF

cat > "$TMP/jit_darwin.asm" <<'EOF'
org 0x100000000
import "std/macho64_exe.asm" as mo_exe
import "std/os/vm.asm" as vm

mach_hdr:
	emit mo_exe.hdr_libsystem_bss(entry=mo_exe._start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=4096)

emit mo_exe.start_main(entry_fn=app_main)
emit vm.text
emit vm.text_jit

app_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 64
			invoke vm.jit_alloc
			if r0 ~= 0 then
				a0 := r0
				a1 = 64
				addr.near @a2, data_seg
				invoke vm.jit_write_begin
			end
			r0 = 0
		end
		ret
	end

text_end:
if_arch aarch64
	align 0x4000
else
	align 0x1000
end
data_seg:
	emit mo_exe.got_jit
linkedit_seg:
	emit mo_exe.fixups_jit(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
EOF

for tgt in darwin_a64 darwin_x64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/cocoa_bss.asm" -o "$TMP/cocoa_${tgt}.unsigned"
	"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/cocoa_bss.asm" -o "$TMP/cocoa_${tgt}.signed"
	"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/metal_cocoa_bss.asm" -o "$TMP/mc_${tgt}.signed"
	"$SAPPHIRE" build --target "$tgt" --sign-macho "$TMP/jit_darwin.asm" -o "$TMP/jit_${tgt}.signed"
done

python3 - "$TMP" <<'PY'
import hashlib, os, struct, sys

tmp = sys.argv[1]

def parse_macho(path):
    data = open(path, "rb").read()
    magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, resv = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf, f"{path}: bad magic {magic:#x}"
    assert filetype == 2
    off = 32
    segs = {}
    dylibs = []
    code_sig = None
    chained = None
    main_off = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:  # LC_SEGMENT_64
            segname = data[off+8:off+24].split(b"\0", 1)[0].decode()
            vmaddr, vmsize, fileoff, filesize, maxp, initp, nsects, sflags = struct.unpack_from("<QQQQIIII", data, off+24)
            sects = []
            soff = off + 72
            for _s in range(nsects):
                sname = data[soff:soff+16].split(b"\0", 1)[0].decode()
                sseg = data[soff+16:soff+32].split(b"\0", 1)[0].decode()
                saddr, ssize, sfoff, salign, sreloff, snreloc, stype, r1, r2, r3 = struct.unpack_from("<QQIIIIIIII", data, soff+32)
                sects.append((sname, sseg, saddr, ssize, sfoff, stype))
                soff += 80
            segs[segname] = (vmaddr, vmsize, fileoff, filesize, sects)
        elif cmd == 0x0c:  # LC_LOAD_DYLIB
            name_off = struct.unpack_from("<I", data, off+8)[0]
            name = data[off+name_off:off+cmdsize].split(b"\0", 1)[0].decode()
            dylibs.append(name)
        elif cmd == 0x1d:  # LC_CODE_SIGNATURE
            dataoff, datasize = struct.unpack_from("<II", data, off+8)
            code_sig = (dataoff, datasize)
        elif cmd == 0x80000034:  # LC_DYLD_CHAINED_FIXUPS
            cf_off, cf_sz = struct.unpack_from("<II", data, off+8)
            chained = (cf_off, cf_sz)
        elif cmd == 0x80000028:  # LC_MAIN
            entryoff, stacksz = struct.unpack_from("<QQ", data, off+8)
            main_off = entryoff
        off += cmdsize
    assert off == 32 + sizeofcmds
    return data, cputype, ncmds, sizeofcmds, segs, dylibs, code_sig, chained, main_off

def verify_codesig(path, expected_ident, page_align):
    data, cputype, ncmds, sizeofcmds, segs, dylibs, code_sig, chained, main_off = parse_macho(path)
    assert code_sig is not None, f"{path}: missing LC_CODE_SIGNATURE"
    dataoff, datasize = code_sig
    assert dataoff % 16 == 0 and datasize % 16 == 0
    assert dataoff + datasize == len(data), f"{path}: size mismatch"
    le_vm, le_vmsz, le_foff, le_fsz, _ = segs["__LINKEDIT"]
    assert le_fsz == len(data) - le_foff
    assert le_vmsz == ((le_fsz + page_align - 1) & ~(page_align - 1))

    # Parse SuperBlob (big-endian)
    sb_magic, sb_len, sb_cnt, slot_type, slot_off = struct.unpack_from(">IIIII", data, dataoff)
    assert sb_magic == 0xfade0cc0
    assert sb_cnt == 1 and slot_type == 0 and slot_off == 20
    assert ((sb_len + 15) & ~15) == datasize

    cd_off = dataoff + slot_off
    cd_magic, cd_len, cd_ver, cd_flags, hash_off, ident_off, n_spec, n_code, code_lim = struct.unpack_from(">IIIIIIIII", data, cd_off)
    hash_sz, hash_type, plat, page_sz_log2 = struct.unpack_from(">BBBB", data, cd_off + 36)
    exec_base, exec_lim, exec_flags = struct.unpack_from(">QQQ", data, cd_off + 64)

    assert cd_magic == 0xfade0c02
    assert cd_ver == 0x20400
    assert cd_flags == 0x20002
    assert ident_off == 88
    assert n_spec == 0
    assert code_lim == dataoff
    assert hash_sz == 32 and hash_type == 2 and plat == 0 and page_sz_log2 == 12
    assert n_code == (dataoff + 4095) // 4096
    text_vm, text_vmsz, text_foff, text_fsz, _ = segs["__TEXT"]
    assert exec_base == text_foff and exec_lim == text_fsz and exec_flags == 1

    ident = data[cd_off + ident_off : cd_off + hash_off].rstrip(b"\0").decode()
    assert ident == expected_ident, f"{path}: ident={ident!r}, expected={expected_ident!r}"

    # Verify EVERY 4 KiB page SHA-256 hash!
    for i in range(n_code):
        p0 = i * 4096
        p1 = min(p0 + 4096, code_lim)
        want = hashlib.sha256(data[p0:p1]).digest()
        got = data[cd_off + hash_off + i * 32 : cd_off + hash_off + (i + 1) * 32]
        assert got == want, f"{path}: page {i} SHA-256 mismatch!"

for tgt, exp_cpu, pg in [("darwin_a64", 0x0100000c, 0x4000), ("darwin_x64", 0x01000007, 0x1000)]:
    # 1. hdr_cocoa_bss (unsigned vs signed)
    u_data, u_cpu, u_nc, u_sc, u_segs, u_libs, u_cs, u_cf, u_main = parse_macho(f"{tmp}/cocoa_{tgt}.unsigned")
    assert u_cpu == exp_cpu and u_nc == 13 and u_cs is None
    assert not any("Metal" in lib for lib in u_libs), f"{tgt}: hdr_cocoa_bss must NOT link Metal.framework!"
    assert any("AppKit" in lib for lib in u_libs)
    assert any("CoreGraphics" in lib for lib in u_libs)
    assert any("libobjc" in lib for lib in u_libs)
    d_vm, d_vmsz, d_foff, d_fsz, d_sects = u_segs["__DATA"]
    assert d_fsz == pg and len(d_sects) == 2
    assert d_sects[0][0] == "__data" and d_sects[0][5] == 0
    assert d_sects[1][0] == "__bss" and d_sects[1][3] == 24576 and d_sects[1][5] == 1
    le_vm = u_segs["__LINKEDIT"][0]
    assert le_vm >= d_vm + d_vmsz, f"{tgt}: __LINKEDIT overlaps __DATA+__bss!"
    verify_codesig(f"{tmp}/cocoa_{tgt}.signed", f"cocoa_{tgt}.signed", pg)

    # 2. hdr_metal_cocoa_bss (signed)
    _, mc_cpu, mc_nc, _, mc_segs, mc_libs, _, _, _ = parse_macho(f"{tmp}/mc_{tgt}.signed")
    assert mc_cpu == exp_cpu and mc_nc == 15  # 14 + LC_CODE_SIGNATURE
    assert any("Metal" in lib for lib in mc_libs)
    assert any("AppKit" in lib for lib in mc_libs)
    assert mc_segs["__DATA"][4][1][0] == "__bss" and mc_segs["__DATA"][4][1][5] == 1
    verify_codesig(f"{tmp}/mc_{tgt}.signed", f"mc_{tgt}.signed", pg)

    # 3. hdr_libsystem_bss + got_jit + fixups_jit + start_main (signed)
    j_data, j_cpu, j_nc, _, j_segs, j_libs, _, j_cf, j_main = parse_macho(f"{tmp}/jit_{tgt}.signed")
    assert j_cpu == exp_cpu and j_nc == 11 and j_main > 0  # 10 + LC_CODE_SIGNATURE
    assert j_cf is not None
    cf_off, cf_sz = j_cf
    cf_blob = j_data[cf_off : cf_off + cf_sz]
    assert b"_pthread_jit_write_protect_np\0" in cf_blob
    assert b"_sys_icache_invalidate\0" in cf_blob
    verify_codesig(f"{tmp}/jit_{tgt}.signed", f"jit_{tgt}.signed", pg)

print("PASS: All darwin_a64 & darwin_x64 templates and --sign-macho SHA-256 SuperBlobs verified!")
PY

echo "=== 5. Negative Tests: --sign-macho rejects non-Mach-O, zero-headerpad, and bad __LINKEDIT ==="
cat > "$TMP/not_macho.asm" <<'EOF'
byte 0x7f, "ELF", 0, 0, 0, 0
fill 64, 0
EOF
if "$SAPPHIRE" build --target sysv_x64 --sign-macho "$TMP/not_macho.asm" -o "$TMP/not_macho.bin" 2>/dev/null; then
	echo "FAIL: --sign-macho unexpectedly accepted a non-Mach-O binary"
	exit 1
fi

# Zero-headerpad Mach-O whose __text begins directly at 32 + sizeofcmds (with 16 zero bytes at _start)
cat > "$TMP/zero_hdrpad.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
base:
	dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
	dword 4, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, file_end - base, 0, file_end - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (_start - base), file_end - _start
	dword _start - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (file_end - base), mo.ARM64_PAGE_SIZE, file_end - base, 0
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword _start - base, 0
.cmds_end:
_start:
	fill 32, 0
align 0x4000
file_end:
EOF
if "$SAPPHIRE" build --target darwin_a64 --sign-macho "$TMP/zero_hdrpad.asm" -o "$TMP/zero_hdrpad.bin" 2>/dev/null; then
	echo "FAIL: --sign-macho unexpectedly accepted a zero-headerpad Mach-O whose __text starts at 32+sizeofcmds"
	exit 1
fi

# Unaligned Mach-O where __LINKEDIT.fileoff > file_size
cat > "$TMP/bad_linkedit.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
base:
	dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
	dword 3, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, 0x4000, 0, 0x4000
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (_start - base), 16
	dword _start - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + 0x4000, mo.ARM64_PAGE_SIZE, 0x8000, 0
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword _start - base, 0
.cmds_end:
	fill 64, 0
_start:
	ret
EOF
if "$SAPPHIRE" build --target darwin_a64 --sign-macho "$TMP/bad_linkedit.asm" -o "$TMP/bad_linkedit.bin" 2>/dev/null; then
	echo "FAIL: --sign-macho unexpectedly accepted a Mach-O with __LINKEDIT.fileoff > file_size"
	exit 1
fi
echo "PASS: --sign-macho cleanly rejected non-Mach-O, zero-headerpad, and bad __LINKEDIT binaries."

echo "=== 6. LIVE W^X JIT Execution Test (sysv_x64 native & aapcs64 qemu-aarch64) ==="
cat > "$TMP/live_jit.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/vm.asm" as vm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit vm.text
emit vm.text_jit

contract cb_jit_fn
	callback
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract exit_with
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit_with:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0
		let jptr @ abi.s0

		// Negative edge cases
		a0 = 0
		invoke vm.jit_alloc
		if r0 ~= 0 then
			a0 = 1
			invoke exit_with
		end
		a0 = 0
		a1 = 64
		a2 = 0
		invoke vm.jit_write_begin
		if r0 >=s 0 then
			a0 = 2
			invoke exit_with
		end
		a0 = 0
		a1 = 64
		a2 = 0
		invoke vm.jit_seal
		if r0 >=s 0 then
			a0 = 3
			invoke exit_with
		end

		a0 = 0
		a1 = 64
		invoke vm.jit_free
		if r0 >=s 0 then
			a0 = 12
			invoke exit_with
		end

		// 1. Allocate W^X JIT page
		a0 = 64
		invoke vm.jit_alloc
		if r0 == 0 then
			a0 = 4
			invoke exit_with
		end
		jptr = r0

		// 2. Begin write & emit tiny `return 42` function
		a0 = jptr
		a1 = 64
		a2 = 0
		invoke vm.jit_write_begin
		if r0 ~= 0 then
			a0 = 5
			invoke exit_with
		end

		if_arch x86
			// mov eax, 42 (b8 2a 00 00 00); ret (c3)
			mov byte [@jptr + 0], 0xb8
			mov dword [@jptr + 1], 42
			mov byte [@jptr + 5], 0xc3
		elseif_arch aarch64
			// mov w0, #42 (0x52800540); ret (0xd65f03c0)
			mov w9, 0x0540
			movk w9, 0x5280, lsl 16
			str w9, [@jptr, 0]
			mov w9, 0x03c0
			movk w9, 0xd65f, lsl 16
			str w9, [@jptr, 4]
		end

		// 3. Seal RX + flush icache & execute -> expect 42
		a0 = jptr
		a1 = 64
		a2 = 0
		invoke vm.jit_seal
		if r0 ~= 0 then
			a0 = 6
			invoke exit_with
		end

		if_arch x86
			call @jptr // advise:contract cb_jit_fn
		elseif_arch aarch64
			blr @jptr // advise:contract cb_jit_fn
		end
		if r0 ~= 42 then
			a0 = 7
			invoke exit_with
		end

		// 4. Re-open RW, patch to `return 99`, re-seal RX + flush icache -> expect 99
		a0 = jptr
		a1 = 64
		a2 = 0
		invoke vm.jit_write_begin
		if r0 ~= 0 then
			a0 = 8
			invoke exit_with
		end

		if_arch x86
			mov dword [@jptr + 1], 99
		elseif_arch aarch64
			// mov w0, #99 (0x52800c60)
			mov w9, 0x0c60
			movk w9, 0x5280, lsl 16
			str w9, [@jptr, 0]
		end

		a0 = jptr
		a1 = 64
		a2 = 0
		invoke vm.jit_seal
		if r0 ~= 0 then
			a0 = 9
			invoke exit_with
		end

		if_arch x86
			call @jptr // advise:contract cb_jit_fn
		elseif_arch aarch64
			blr @jptr // advise:contract cb_jit_fn
		end
		if r0 ~= 99 then
			a0 = 10
			invoke exit_with
		end

		// 5. Negative jit_free(valid_ptr, 0) < 0, then free JIT page cleanly
		a0 = jptr
		a1 = 0
		invoke vm.jit_free
		if r0 >=s 0 then
			a0 = 13
			invoke exit_with
		end
		a0 = jptr
		a1 = 64
		invoke vm.jit_free
		if r0 ~= 0 then
			a0 = 11
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/live_jit.asm" -o "$TMP/live_jit_x64"
chmod +x "$TMP/live_jit_x64"
run_x64 "$TMP/live_jit_x64"
echo "PASS: sysv_x64 live W^X JIT (42 -> re-patch -> 99) succeeded!"

"$SAPPHIRE" build --target aapcs64 "$TMP/live_jit.asm" -o "$TMP/live_jit_a64"
chmod +x "$TMP/live_jit_a64"
run_a64 "$TMP/live_jit_a64"
echo "PASS: aapcs64 live W^X JIT (42 -> re-patch -> 99 + dc cvau/ic ivau) succeeded!"

echo "ALL TESTS PASSED: test_macho_jit_sign.sh"
