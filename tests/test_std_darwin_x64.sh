#!/usr/bin/env bash
# tests/test_std_darwin_x64.sh — Issue #136: darwin_x64 parity across std/macho64_exe, std/os/*, std/crypto/random
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_std_darwin_x64.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee & Mach-O x86-64 Constants (darwin_a64 & darwin_x64) ==="
cat > "$TMP/zero_import.asm" <<'EOF'
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/config_dir.asm" as cfg
import "std/os/darwin.asm" as dos
import "std/os/darwin_fs.asm" as dfs
import "std/os/darwin_proc.asm" as dproc
import "std/os/kqueue_darwin.asm" as kq
import "std/os/sync_darwin.asm" as dsync
import "std/os/thread_darwin.asm" as dthr
import "std/os/poll.asm" as os_poll
import "std/os/proc.asm" as os_proc
import "std/os/fs.asm" as os_fs
import "std/os/io.asm" as os_io
import "std/os/sync.asm" as os_sync
import "std/os/thread.asm" as os_thr
import "std/crypto/random_darwin.asm" as drng
import "std/crypto/random.asm" as os_rng

assert mo.CPU_TYPE_X86_64 == 0x01000007
assert mo.CPU_SUBTYPE_X86_64_ALL == 3
assert mo.X86_64_PAGE_SIZE == 0x1000
assert mo.ARM64_PAGE_SIZE == 0x4000
EOF

cat > "$TMP/zero_import_time.asm" <<'EOF'
import "std/os/time.asm" as os_time
EOF

for tgt in darwin_a64 darwin_x64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero_${tgt}.bin"
	sz="$(wc -c < "$TMP/zero_${tgt}.bin" | tr -d ' ')"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: $tgt emitted $sz bytes on import (expected 0)" >&2
		exit 1
	fi
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import_time.asm" -o "$TMP/zero_time_${tgt}.bin"
	sz="$(wc -c < "$TMP/zero_time_${tgt}.bin" | tr -d ' ')"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: $tgt emitted $sz bytes on time import (expected 0)" >&2
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across darwin_a64 & darwin_x64."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe on All Modified Modules ==="
for mod in \
	std/abi/macho64.asm \
	std/macho64_exe.asm \
	std/os/config_dir.asm \
	std/os/darwin.asm \
	std/os/darwin_fs.asm \
	std/os/darwin_proc.asm \
	std/os/kqueue_darwin.asm \
	std/os/sync_darwin.asm \
	std/os/thread_darwin.asm \
	std/os/poll.asm \
	std/os/proc.asm \
	std/os/io.asm \
	std/os/time.asm \
	std/os/sync.asm \
	std/os/thread.asm \
	std/crypto/random_darwin.asm \
	std/crypto/random.asm; do
	"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/$mod" >/dev/null
done
echo "PASS: All 17 modules passed direct --contracts --lint --fmt --pin-safe on darwin_a64 & darwin_x64 with 0 findings."

echo "=== 3. Combined Emitted Pin-Safe Contract Proof (darwin_a64:x28 & darwin_x64:r15) ==="
cat > "$TMP/pin_all.asm" <<'EOF'
pin rt @ darwin_a64:x28, darwin_x64:r15
import "std/atomic.asm" as atom
import "std/os/darwin.asm" as dos
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/poll.asm" as os_poll
import "std/os/sync.asm" as os_sync
import "std/os/thread.asm" as os_thr
import "std/os/config_dir.asm" as cfg
import "std/crypto/random.asm" as rng

org 0x100000000
emit atom.text
emit dos.text
emit os_fs.text
emit os_proc.text
emit os_poll.text
emit os_sync.text
emit os_thr.text
emit cfg.text
emit rng.text
EOF

"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts "$TMP/pin_all.asm" > "$TMP/pin_all.out"
grep '# check summary:' "$TMP/pin_all.out"
CLEAN_CNT="$(grep -c '0 violated, 0 unproven, 0 findings' "$TMP/pin_all.out")"
if [ "$CLEAN_CNT" -ne 2 ]; then
	echo "FAIL: expected 2 clean summaries, got $CLEAN_CNT" >&2
	cat "$TMP/pin_all.out" >&2
	exit 1
fi
echo "PASS: Combined pin-safe contract proof passed on both darwin_a64 & darwin_x64."

echo "=== 4. Verify config_dir.asm darwin_x64 Uses macOS Branch (Not Linux Fallthrough) ==="
cat > "$TMP/cfg_x64.asm" <<'EOF'
import "std/os/config_dir.asm" as cfg
org 0x100000000
emit cfg.text
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/cfg_x64.asm" -o "$TMP/cfg_x64.bin"
python3 - "$TMP/cfg_x64.bin" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
assert b"Library/Application Support/" in data, "missing macOS Application Support path in darwin_x64 config_dir"
assert b"XDG_CONFIG_HOME=" not in data, "Linux XDG_CONFIG_HOME leaked into darwin_x64 config_dir!"
assert b".config/" not in data, "Linux .config/ leaked into darwin_x64 config_dir!"
PY
echo "PASS: config_dir.asm on darwin_x64 compiles macOS branch with zero Linux XDG fallthrough."

echo "=== 5. Build & Validate Real darwin_x64 Mach-O 64 Executables via std/macho64_exe.asm ==="

# 5a: hdr_minimal
cat > "$TMP/min_x64.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos

mach_hdr:
	emit mo_exe.hdr_minimal(entry=_start, base=mach_hdr, text_end=text_end, file_end=file_end)

emit dos.text

align 16
_start:
	xor edi, edi
	jmp dos.exit

text_end:
align 0x1000
file_end:
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/min_x64.asm" -o "$TMP/min_x64"

# 5b: hdr_minimal_bss
cat > "$TMP/min_bss_x64.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos

mach_hdr:
	emit mo_exe.hdr_minimal_bss(entry=_start, file_end=file_end, bss_size=8192)

emit dos.text

align 16
_start:
	xor edi, edi
	jmp dos.exit

text_end:
align 0x1000
file_end:
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/min_bss_x64.asm" -o "$TMP/min_bss_x64"

# 5c: hdr_libsystem + hdr_libsystem_bss + hdr_metal/got_metal/fixups_metal on darwin_x64
cat > "$TMP/libsystem_x64.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos

mach_hdr:
	emit mo_exe.hdr_libsystem(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end)

emit dos.text

align 16
_start:
	xor edi, edi
	jmp dos.exit

text_end:
align 0x1000

data_seg:
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
align 0x1000

linkedit_seg:
	dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
	dword 1, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
	dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
	dword 24
	word  mo.X86_64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - mach_hdr
	dword 0
	word  1, 0
cf_imports:
	dword 1 | ((sym_exit - cf_syms) << 9)
cf_syms:
	byte 0
sym_exit: byte "_exit", 0
align 16
linkedit_end:
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/libsystem_x64.asm" -o "$TMP/libsystem_x64"

cat > "$TMP/libsystem_bss_x64.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos

mach_hdr:
	emit mo_exe.hdr_libsystem_bss(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=8192)

emit dos.text

align 16
_start:
	xor edi, edi
	jmp dos.exit

text_end:
align 0x1000

data_seg:
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
align 0x1000

linkedit_seg:
	dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
	dword 1, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
	dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
	dword 24
	word  mo.X86_64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - mach_hdr
	dword 0
	word  1, 0
cf_imports:
	dword 1 | ((sym_exit - cf_syms) << 9)
cf_syms:
	byte 0
sym_exit: byte "_exit", 0
align 16
linkedit_end:
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/libsystem_bss_x64.asm" -o "$TMP/libsystem_bss_x64"

cat > "$TMP/metal_x64.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos

mach_hdr:
	emit mo_exe.hdr_metal(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end)

emit dos.text

align 16
_start:
	xor edi, edi
	jmp dos.exit

text_end:
align 0x1000

data_seg:
	emit mo_exe.got_metal

linkedit_seg:
	emit mo_exe.fixups_metal(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/metal_x64.asm" -o "$TMP/metal_x64"

# 5d: hdr_metal_cocoa + got_metal_cocoa + fixups_metal_cocoa (both darwin_x64 & darwin_a64)
cat > "$TMP/cocoa_dual.asm" <<'EOF'
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos

mach_hdr:
	emit mo_exe.hdr_metal_cocoa(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end)

emit dos.text

if_arch x86_64
	align 16
	_start:
		xor edi, edi
		jmp dos.exit
	text_end:
	align 0x1000
elseif_arch aarch64
	align 4
	_start:
		mov x0, 0
		b dos.exit
	text_end:
	align 0x4000
end

data_seg:
	emit mo_exe.got_metal_cocoa

linkedit_seg:
	emit mo_exe.fixups_metal_cocoa(base=mach_hdr, data_seg=data_seg, linkedit_seg=linkedit_seg)
linkedit_end:
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/cocoa_dual.asm" -o "$TMP/cocoa_x64"
"$SAPPHIRE" build --target darwin_a64 "$TMP/cocoa_dual.asm" -o "$TMP/cocoa_a64"

python3 - "$TMP/min_x64" "$TMP/min_bss_x64" "$TMP/libsystem_x64" "$TMP/libsystem_bss_x64" "$TMP/metal_x64" "$TMP/cocoa_x64" "$TMP/cocoa_a64" <<'PY'
import struct, sys

def parse_macho(path):
    data = open(path, "rb").read()
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf, f"{path}: bad magic {hex(magic)}"
    assert filetype == 2, f"{path}: bad filetype {filetype}"
    assert reserved == 0
    pad_start = 32 + sizeofcmds
    assert data[pad_start:pad_start + 64] == b"\x00" * 64, f"{path}: missing 64B headerpad"
    off = 32
    segs = {}
    seg_list = []
    entryoff = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            segname, vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, sflags = struct.unpack_from("<16sQQQQIIII", data, off + 8)
            name = segname.split(b"\x00", 1)[0].decode("ascii")
            seg = {"name": name, "vmaddr": vmaddr, "vmsize": vmsize, "fileoff": fileoff, "filesize": filesize, "nsects": nsects}
            segs[name] = seg
            seg_list.append(seg)
        elif cmd == 0x80000028:
            entryoff, _ = struct.unpack_from("<QQ", data, off + 8)
        off += cmdsize
    assert off == 32 + sizeofcmds
    for a, b in zip(seg_list, seg_list[1:]):
        assert a["vmaddr"] + a["vmsize"] <= b["vmaddr"], f"{path}: segment overlap {a['name']} and {b['name']}"
    return data, cputype, cpusubtype, ncmds, segs, entryoff

# 5a: min_x64
data, cpu, sub, ncmds, segs, entry = parse_macho(sys.argv[1])
assert cpu == 0x01000007 and sub == 3, f"expected x86_64, got {hex(cpu)}/{sub}"
assert ncmds == 9
assert segs["__TEXT"]["vmsize"] == len(data) and (len(data) % 0x1000) == 0
assert segs["__LINKEDIT"]["vmsize"] == 0x1000
assert entry is not None and entry > 0

# 5b: min_bss_x64
data, cpu, sub, ncmds, segs, entry = parse_macho(sys.argv[2])
assert cpu == 0x01000007 and sub == 3
assert ncmds == 10
assert segs["__DATA"]["vmsize"] == 8192 and segs["__DATA"]["filesize"] == 0
assert segs["__LINKEDIT"]["vmsize"] == 0x1000

# 5c: libsystem_x64
data, cpu, sub, ncmds, segs, entry = parse_macho(sys.argv[3])
assert cpu == 0x01000007 and sub == 3
assert ncmds == 10
assert segs["__DATA"]["vmsize"] == 0x1000 and segs["__DATA"]["filesize"] == 0x1000
assert segs["__LINKEDIT"]["vmsize"] == 0x1000 and segs["__LINKEDIT"]["filesize"] > 0

# 5c2: libsystem_bss_x64
data, cpu, sub, ncmds, segs, entry = parse_macho(sys.argv[4])
assert cpu == 0x01000007 and sub == 3
assert ncmds == 10
assert segs["__DATA"]["vmsize"] == 0x1000 + 8192 and segs["__DATA"]["filesize"] == 0x1000
assert segs["__DATA"]["nsects"] == 2
assert segs["__LINKEDIT"]["vmaddr"] == segs["__DATA"]["vmaddr"] + segs["__DATA"]["vmsize"]
assert segs["__LINKEDIT"]["vmsize"] == 0x1000

# 5c3: metal_x64
data, cpu, sub, ncmds, segs, entry = parse_macho(sys.argv[5])
assert cpu == 0x01000007 and sub == 3
assert ncmds == 12
assert segs["__DATA"]["vmsize"] == 0x1000 and segs["__DATA"]["filesize"] == 0x1000
assert segs["__LINKEDIT"]["vmsize"] == 0x1000
assert b"_MTLCreateSystemDefaultDevice\x00" in data

# 5d: cocoa_x64 & cocoa_a64
for path, exp_cpu, exp_sub, exp_page in [
    (sys.argv[6], 0x01000007, 3, 0x1000),
    (sys.argv[7], 0x0100000c, 0, 0x4000),
]:
    data, cpu, sub, ncmds, segs, entry = parse_macho(path)
    assert cpu == exp_cpu and sub == exp_sub, f"{path}: expected {hex(exp_cpu)}/{exp_sub}, got {hex(cpu)}/{sub}"
    assert ncmds == 14
    assert segs["__DATA"]["vmsize"] == exp_page and segs["__DATA"]["filesize"] == exp_page
    assert segs["__LINKEDIT"]["vmsize"] == exp_page
    assert b"_CGColorSpaceCreateDeviceRGB\x00" in data
    assert b"_CGColorSpaceCreateWithName\x00" in data
    assert b"_kCGColorSpaceSRGB\x00" in data
    assert b"_CGWarpMouseCursorPosition\x00" in data
    # Verify GOT chain covers all 6 MacExtProcs slots 12..17 (+160..+200 in __DATA)
    data_off = segs["__DATA"]["fileoff"]
    slot11, z0, z1, s12, s13, s14, s15, s16, s17 = struct.unpack_from("<QQQQQQQQQ", data, data_off + 136)
    assert z0 == 0 and z1 == 0
    assert ((slot11 >> 51) & 0xfff) == 6, f"{path}: slot11 next stride != 6"
    for idx, (sv, exp_next) in enumerate([(s12, 2), (s13, 2), (s14, 2), (s15, 2), (s16, 2), (s17, 0)], start=12):
        assert (sv & 0xffffff) == idx and ((sv >> 51) & 0xfff) == exp_next, f"{path}: slot {idx} mismatch"
PY

if command -v file >/dev/null 2>&1; then
	FILE_OUT="$(file "$TMP/min_x64")"
	echo "file(1): $FILE_OUT"
	echo "$FILE_OUT" | grep -qi "Mach-O 64-bit.*x86_64.*executable"
fi

echo "=== 6. Native x86_64 Runtime Execution of Pure-Userspace darwin_x64 Code (config_dir.resolve + sync_darwin.mutex_trylock) ==="
cat > "$TMP/dar_x64_payload.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/config_dir.asm" as cfg
import "std/os/sync_darwin.asm" as dsync
import "std/os/darwin.asm" as dos

org 0x401000
qword cfg.resolve
qword dsync.mutex_init
qword dsync.mutex_trylock
qword dos.clock_monotonic_ns
emit atom.text
emit cfg.text
emit dsync.text
emit dos.text
EOF
"$SAPPHIRE" build --target darwin_x64 "$TMP/dar_x64_payload.asm" -o "$TMP/dar_x64_payload.bin" --list "$TMP/dar_x64_payload.lst"

# Verify clock_monotonic_ns uses Apple XNU commpage base 0x7fffffe00050 and shrd
grep -q "7fffffe00050" "$TMP/dar_x64_payload.lst"
grep -q "shrd" "$TMP/dar_x64_payload.lst"

cat > "$TMP/run_dar_x64.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 16
_start:
	// Test 1: config_dir.resolve("sapphire", envp, dst, 256) -> "/Users/alice/Library/Application Support/sapphire" (49 bytes)
	lea rbx, [rel dar_tbl]
	lea rdi, [rel s_app]
	lea rsi, [rel envp_tbl]
	lea rdx, [rel out_buf]
	mov ecx, 256
	call [rbx + 0]
	cmp rax, 49
	jne .fail1

	// Compare exact output bytes
	lea rsi, [rel out_buf]
	lea rdi, [rel s_expected]
	xor ecx, ecx
.cmp_lp:
	cmp rcx, 50
	jae .cmp_ok
	mov al, [rsi + rcx]
	cmp al, [rdi + rcx]
	jne .fail2
	add rcx, 1
	jmp .cmp_lp
.cmp_ok:

	// Test 2: invalid app_name "../bad" -> 0
	lea rdi, [rel s_bad]
	lea rsi, [rel envp_tbl]
	lea rdx, [rel out_buf]
	mov ecx, 256
	call [rbx + 0]
	test rax, rax
	jnz .fail3

	// Test 3: sync_darwin.mutex_init + mutex_trylock (first=1, second=0)
	lea rdi, [rel g_mtx]
	call [rbx + 8]
	lea rdi, [rel g_mtx]
	call [rbx + 16]
	cmp rax, 1
	jne .fail4
	lea rdi, [rel g_mtx]
	call [rbx + 16]
	test rax, rax
	jnz .fail5

	xor edi, edi
	mov eax, sys.SYS_EXIT_GROUP
	syscall

.fail1: mov edi, 11
	jmp .die
.fail2: mov edi, 12
	jmp .die
.fail3: mov edi, 13
	jmp .die
.fail4: mov edi, 14
	jmp .die
.fail5: mov edi, 15
.die:
	mov eax, sys.SYS_EXIT_GROUP
	syscall

s_app:      byte "sapphire", 0
s_bad:      byte "../bad", 0
s_xdg:      byte "XDG_CONFIG_HOME=/should/ignore", 0
s_home:     byte "HOME=/Users/alice/", 0
s_expected: byte "/Users/alice/Library/Application Support/sapphire", 0
align 8
envp_tbl:
	qword s_xdg
	qword s_home
	qword 0

align 0x1000
dar_tbl:
assert dar_tbl == 0x401000
incbin "$TMP/dar_x64_payload.bin"

text_end:
align 0x1000
region bss, nobits
out_buf: reserve u8[256]
g_mtx:   reserve u64
end
emit bss
mem_end:
EOF
"$SAPPHIRE" build --target sysv_x64 "$TMP/run_dar_x64.asm" -o "$TMP/run_dar_x64"
chmod +x "$TMP/run_dar_x64"
if [ "$(uname -m)" = "x86_64" ]; then
	"$TMP/run_dar_x64"
	echo "PASS: Native x86_64 runtime execution of darwin_x64 config_dir.resolve & sync_darwin.mutex_trylock passed (exit 0)."
else
	echo "SKIP: non-x86_64 host; binary built and commpage disassembly verified."
fi

echo "=== ALL DARWIN_X64 PARITY TESTS PASSED ==="
