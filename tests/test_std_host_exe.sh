#!/usr/bin/env bash
# tests/test_std_host_exe.sh — Unified Cross-OS Host Executable Façade (std/host_exe.asm) 6-ABI Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_std_host_exe.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

ALL_ABIS=(sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64)

echo "=== 1. Zero-Byte-On-Import & IMAGE_BASE Constants Check (All 6 ABIs) ==="
cat > "$TMP/zero_import.asm" <<'EOF'
import "std/host_exe.asm" as host

if_abi linux
	assert host.IMAGE_BASE == 0x400000
	assert host.ORG_BASE == 0x400000
	assert host.PAGE_SIZE == 0x1000
elseif_abi darwin
	assert host.IMAGE_BASE == 0x100000000
	assert host.ORG_BASE == 0x100000000
	if_arch aarch64
		assert host.PAGE_SIZE == 0x4000
	else
		assert host.PAGE_SIZE == 0x1000
	end
elseif_abi win64
	assert host.IMAGE_BASE == 0x140000000
	assert host.ORG_BASE == 0
	assert host.PAGE_SIZE == 0x1000
end
EOF

for tgt in "${ALL_ABIS[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero_${tgt}.bin"
	sz="$(wc -c < "$TMP/zero_${tgt}.bin" | tr -d ' ')"
	test "$sz" -eq 0 || { echo "FAIL: $tgt emitted $sz bytes on import"; exit 1; }
done
echo "PASS: 0 bytes emitted on import and IMAGE_BASE/ORG_BASE/PAGE_SIZE verified across all 6 ABIs."

echo "=== 2. Direct 6-ABI Contract, Lint, Format & Pin-Safety Gate on std/host_exe.asm ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts --lint --fmt --pin-safe std/host_exe.asm
echo "PASS: std/host_exe.asm passes --contracts --lint --fmt --pin-safe across all 6 ABIs (0 findings)."

echo "=== 3. Single Zero-Boilerplate Cross-OS CLI Binary (header_wx + start_main + footer) Across All 6 ABIs ==="
cat > "$TMP/cli_wx.asm" <<'EOF'
import "std/host_exe.asm" as host

pin rt @ sysv_x64:r15, aapcs64:x28

org host.ORG_BASE

emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract main
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 32
	stack_net 0
end

align 16
main:
	do
		let argc @ abi.arg0, argv @ abi.arg1, envp @ abi.arg2
		let p @ abi.t0, b @ abi.t1
		let r0 @ abi.ret0

		frame save abi.lr, align 16
			if argc == 0 then
				r0 = 42
				goto .done
			end
			if argc ~= 3 then
				r0 = 10
				goto .done
			end
			if argv == 0 then
				r0 = 11
				goto .done
			end
			if envp == 0 then
				r0 = 12
				goto .done
			end
			// Verify argv[1] == "foo"
			p = mem64[argv + 8]
			if p == 0 then
				r0 = 13
				goto .done
			end
			b = mem8[p]
			if b ~= 'f' then
				r0 = 14
				goto .done
			end
			b = mem8[p + 1]
			if b ~= 'o' then
				r0 = 15
				goto .done
			end
			b = mem8[p + 2]
			if b ~= 'o' then
				r0 = 16
				goto .done
			end
			b = mem8[p + 3]
			if b ~= 0 then
				r0 = 17
				goto .done
			end
			// Verify argv[2] == "bar"
			p = mem64[argv + 16]
			if p == 0 then
				r0 = 18
				goto .done
			end
			b = mem8[p]
			if b ~= 'b' then
				r0 = 19
				goto .done
			end
			b = mem8[p + 1]
			if b ~= 'a' then
				r0 = 20
				goto .done
			end
			b = mem8[p + 2]
			if b ~= 'r' then
				r0 = 21
				goto .done
			end
			b = mem8[p + 3]
			if b ~= 0 then
				r0 = 22
				goto .done
			end
			// Verify argv[argc] == NULL
			p = mem64[argv + argc * 8]
			if p ~= 0 then
				r0 = 23
				goto .done
			end
			r0 = 42
			.done:
		end
		ret
	end

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts "$TMP/cli_wx.asm"

for tgt in "${ALL_ABIS[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/cli_wx.asm" -o "$TMP/cli_wx_${tgt}"
	chmod +x "$TMP/cli_wx_${tgt}"
done

# 3a. Execute Linux sysv_x64 natively & aapcs64 via qemu-aarch64
if command -v file >/dev/null 2>&1; then
	file "$TMP/cli_wx_sysv_x64" | grep -q "ELF 64-bit"
	file "$TMP/cli_wx_aapcs64" | grep -q "ELF 64-bit.*ARM aarch64"
fi

set +e
run_x64 "$TMP/cli_wx_sysv_x64" foo bar
rc_x64=$?
run_x64 "$TMP/cli_wx_sysv_x64" wrong_arg
rc_x64_bad=$?
run_a64 "$TMP/cli_wx_aapcs64" foo bar
rc_a64=$?
run_a64 "$TMP/cli_wx_aapcs64" wrong_arg
rc_a64_bad=$?
set -e

test "$rc_x64" -eq 42 || { echo "FAIL: sysv_x64 exited with $rc_x64 (expected 42)"; exit 1; }
test "$rc_x64_bad" -eq 10 || { echo "FAIL: sysv_x64 bad-argc exited with $rc_x64_bad (expected 10)"; exit 1; }
test "$rc_a64" -eq 42 || { echo "FAIL: aapcs64 exited with $rc_a64 (expected 42)"; exit 1; }
test "$rc_a64_bad" -eq 10 || { echo "FAIL: aapcs64 bad-argc exited with $rc_a64_bad (expected 10)"; exit 1; }
echo "PASS: Linux sysv_x64 (rc=42, bad=10) and aapcs64 via qemu-aarch64 (rc=42, bad=10) verified."

# 3b. Validate Darwin Mach-O 64 (darwin_a64 & darwin_x64) via file(1) + Python
if command -v file >/dev/null 2>&1; then
	file "$TMP/cli_wx_darwin_a64" | grep -qi "Mach-O 64-bit.*arm64"
	file "$TMP/cli_wx_darwin_x64" | grep -qi "Mach-O 64-bit.*x86_64"
fi

python3 - "$TMP/cli_wx_darwin_a64" "$TMP/cli_wx_darwin_x64" <<'PY'
import struct, sys

def check_macho(path, expected_cputype, expected_page):
    data = open(path, "rb").read()
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf, f"{path}: bad magic {hex(magic)}"
    assert cputype == expected_cputype, f"{path}: cputype {hex(cputype)} != {hex(expected_cputype)}"
    assert filetype == 2, f"{path}: filetype {filetype} != MH_EXECUTE(2)"
    off = 32
    segs = {}
    lc_main_entry = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:  # LC_SEGMENT_64
            segname = data[off+8:off+24].split(b"\x00", 1)[0].decode()
            vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, sflags = struct.unpack_from("<QQQQIIII", data, off+24)
            segs[segname] = (vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects)
        elif cmd == 0x80000028:  # LC_MAIN
            entryoff, stacksize = struct.unpack_from("<QQ", data, off+8)
            lc_main_entry = entryoff
        off += cmdsize
    assert "__PAGEZERO" in segs, f"{path}: missing __PAGEZERO"
    assert "__TEXT" in segs, f"{path}: missing __TEXT"
    assert "__DATA" in segs, f"{path}: missing __DATA"
    assert "__LINKEDIT" in segs, f"{path}: missing __LINKEDIT"
    text_vmaddr, text_vmsize, text_fileoff, text_filesize, _, text_initprot, _ = segs["__TEXT"]
    data_vmaddr, data_vmsize, data_fileoff, data_filesize, _, data_initprot, _ = segs["__DATA"]
    le_vmaddr, _, _, _, _, _, _ = segs["__LINKEDIT"]
    assert text_vmaddr == 0x100000000, f"{path}: __TEXT vmaddr {hex(text_vmaddr)}"
    assert text_vmsize % expected_page == 0 and text_vmsize > 0, f"{path}: __TEXT vmsize {hex(text_vmsize)}"
    assert text_initprot == 5, f"{path}: __TEXT initprot {text_initprot} != RX(5)"
    assert data_vmsize >= expected_page and data_vmsize % expected_page == 0, f"{path}: __DATA vmsize {hex(data_vmsize)}"
    assert (data_initprot & 2) != 0, f"{path}: __DATA not writable ({data_initprot})"
    assert le_vmaddr == data_vmaddr + data_vmsize, f"{path}: __LINKEDIT overlaps __DATA"
    assert lc_main_entry is not None and 0 < lc_main_entry < text_filesize, f"{path}: bad LC_MAIN entryoff {lc_main_entry}"

check_macho(sys.argv[1], 0x0100000c, 0x4000)
check_macho(sys.argv[2], 0x01000007, 0x1000)
print("PASS: darwin_a64 (ARM64) & darwin_x64 (x86_64) Mach-O 64 headers, segments & LC_MAIN verified.")
PY

# 3c. Validate Win64 PE32+ (win64_x64 & win64_a64) via file(1) + Python
if command -v file >/dev/null 2>&1; then
	file "$TMP/cli_wx_win64_x64" | grep -qi "PE32+"
	file "$TMP/cli_wx_win64_a64" | grep -qi "PE32+"
fi

python3 - "$TMP/cli_wx_win64_x64" "$TMP/cli_wx_win64_a64" <<'PY'
import struct, sys

def check_pe(path, expected_machine):
    data = open(path, "rb").read()
    assert data[:2] == b"MZ", f"{path}: missing MZ magic"
    e_lfanew = struct.unpack_from("<I", data, 60)[0]
    assert data[e_lfanew:e_lfanew+4] == b"PE\x00\x00", f"{path}: missing PE signature"
    machine, nsects, _, _, _, opt_sz, chars = struct.unpack_from("<HHIIIHH", data, e_lfanew + 4)
    assert machine == expected_machine, f"{path}: machine {hex(machine)} != {hex(expected_machine)}"
    assert nsects == 3, f"{path}: expected 3 sections, got {nsects}"
    opt_off = e_lfanew + 24
    opt_magic = struct.unpack_from("<H", data, opt_off)[0]
    assert opt_magic == 0x020B, f"{path}: not PE32+ ({hex(opt_magic)})"
    entry_rva = struct.unpack_from("<I", data, opt_off + 16)[0]
    image_base = struct.unpack_from("<Q", data, opt_off + 24)[0]
    size_of_image = struct.unpack_from("<I", data, opt_off + 56)[0]
    subsystem = struct.unpack_from("<H", data, opt_off + 68)[0]
    assert image_base == 0x140000000, f"{path}: image_base {hex(image_base)}"
    assert subsystem == 3, f"{path}: subsystem {subsystem} != CUI(3)"
    assert entry_rva >= 0x1000, f"{path}: bad entry_rva {hex(entry_rva)}"
    assert size_of_image >= 0x4000 and size_of_image % 0x1000 == 0, f"{path}: bad size_of_image {hex(size_of_image)}"
    # Validate all 3 section headers have VirtualSize > 0 and SizeOfRawData % 0x200 == 0
    sec_base = opt_off + opt_sz
    for i in range(nsects):
        vsize, vaddr, raw_sz, raw_ptr = struct.unpack_from("<IIII", data, sec_base + i * 40 + 8)
        assert vsize > 0, f"{path}: section {i} has VirtualSize == 0"
        assert raw_sz % 0x200 == 0, f"{path}: section {i} SizeOfRawData {hex(raw_sz)} not 0x200-aligned"
    # Data directories: Import (idx 1), IAT (idx 12)
    imp_rva, imp_sz = struct.unpack_from("<II", data, opt_off + 112 + 1 * 8)
    iat_rva, iat_sz = struct.unpack_from("<II", data, opt_off + 112 + 12 * 8)
    assert imp_rva > 0 and imp_sz >= 40, f"{path}: bad import dir ({hex(imp_rva)}, {imp_sz})"
    assert iat_rva > 0 and iat_sz >= 16, f"{path}: bad IAT dir ({hex(iat_rva)}, {iat_sz})"
    ilt_rva, ts, fwd, name_rva, ft_rva = struct.unpack_from("<IIIII", data, imp_rva)
    dll_name = data[name_rva:data.index(b"\x00", name_rva)].decode()
    assert dll_name == "KERNEL32.dll", f"{path}: unexpected DLL {dll_name!r}"
    assert ft_rva == iat_rva, f"{path}: FirstThunk {hex(ft_rva)} != IAT RVA {hex(iat_rva)}"
    assert data[imp_rva+20:imp_rva+40] == b"\x00" * 20, f"{path}: missing IDT null terminator"
    hn_rva = struct.unpack_from("<Q", data, ilt_rva)[0]
    iat_hn_rva = struct.unpack_from("<Q", data, iat_rva)[0]
    assert hn_rva == iat_hn_rva and hn_rva > 0, f"{path}: ILT/IAT mismatch"
    fn_name = data[hn_rva+2:data.index(b"\x00", hn_rva+2)].decode()
    assert fn_name == "ExitProcess", f"{path}: expected ExitProcess import, got {fn_name!r}"

check_pe(sys.argv[1], 0x8664)
check_pe(sys.argv[2], 0xAA64)
print("PASS: win64_x64 (0x8664) & win64_a64 (0xAA64) PE32+ headers, sections & KERNEL32!ExitProcess import verified.")
PY

echo "=== 4. Full header(entry, text_end, data_start, data_end, mem_end) + Mutable .data + Unaligned .bss (All 6 ABIs) ==="
cat > "$TMP/cli_data.asm" <<'EOF'
import "std/host_exe.asm" as host

pin rt @ sysv_x64:r15, aapcs64:x28

org host.ORG_BASE

emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract main
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 32
	stack_net 0
end

align 16
main:
	do
		let p @ abi.t0, v @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			// Read, mutate, and verify initialized .data variable (40 -> 42)
			addr.near @p, counter
			v = mem64[p]
			v += 2
			mem64[p] = v
			// Write mutated value into unaligned .bss slot and read back
			addr.near @p, bss_slot
			mem64[p] = v
			addr.near @p, counter
			r0 = mem64[p]
			addr.near @p, bss_slot
			v = mem64[p]
			if r0 ~= v then
				r0 = 99
			end
		end
		ret
	end

align host.PAGE_SIZE
text_end:
emit host.footer
data_start:
counter:
	qword 40
	align host.PAGE_SIZE
data_end:
region bss, nobits
bss_slot:
	reserve u8[64]
mem_end:
end
emit bss
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts "$TMP/cli_data.asm"

for tgt in "${ALL_ABIS[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/cli_data.asm" -o "$TMP/cli_data_${tgt}"
	chmod +x "$TMP/cli_data_${tgt}"
done

set +e
run_x64 "$TMP/cli_data_sysv_x64"
rc_d_x64=$?
run_a64 "$TMP/cli_data_aapcs64"
rc_d_a64=$?
set -e
test "$rc_d_x64" -eq 42 || { echo "FAIL: cli_data sysv_x64 exited with $rc_d_x64 (expected 42)"; exit 1; }
test "$rc_d_a64" -eq 42 || { echo "FAIL: cli_data aapcs64 exited with $rc_d_a64 (expected 42)"; exit 1; }

python3 - "$TMP/cli_data_darwin_a64" "$TMP/cli_data_darwin_x64" "$TMP/cli_data_win64_x64" "$TMP/cli_data_win64_a64" <<'PY'
import struct, sys

# Validate Darwin strict W^X: __TEXT (RX) strictly over text, __DATA (RW) with file-backed __data + S_ZEROFILL __bss
for path, cputype, page in [(sys.argv[1], 0x0100000c, 0x4000), (sys.argv[2], 0x01000007, 0x1000)]:
    data = open(path, "rb").read()
    magic, ct, _, ft, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf and ct == cputype and ft == 2 and ncmds == 10, f"{path}: bad header"
    off = 32
    segs = {}
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            segname = data[off+8:off+24].split(b"\x00", 1)[0].decode()
            vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, _ = struct.unpack_from("<QQQQIIII", data, off+24)
            segs[segname] = (vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects)
        off += cmdsize
    text_vm, text_vs, text_fo, text_fs, text_mp, text_ip, _ = segs["__TEXT"]
    data_vm, data_vs, data_fo, data_fs, data_mp, data_ip, data_ns = segs["__DATA"]
    le_vm, le_vs, le_fo, le_fs, _, _, _ = segs["__LINKEDIT"]
    assert text_ip == 5 and (text_ip & 2) == 0, f"{path}: __TEXT must be RX (not writable), got {text_ip}"
    assert (data_ip & 2) != 0 and (data_mp & 2) != 0, f"{path}: __DATA must be writable, got init={data_ip} max={data_mp}"
    assert data_vm == text_vm + text_vs, f"{path}: __DATA vmaddr {hex(data_vm)} != end of __TEXT {hex(text_vm + text_vs)}"
    assert data_fo == text_fs and data_fs == page, f"{path}: __DATA fileoff={hex(data_fo)} filesize={hex(data_fs)} expected {hex(page)}"
    assert data_vs == page * 2, f"{path}: __DATA vmsize {hex(data_vs)} != 2*page ({hex(page*2)})"
    assert data_ns == 2, f"{path}: expected 2 sections (__data + __bss) in __DATA, got {data_ns}"
    assert le_vm == data_vm + data_vs and le_fo == data_fo + data_fs, f"{path}: __LINKEDIT geometry invalid"
    counter_val = struct.unpack_from("<Q", data, data_fo)[0]
    assert counter_val == 40, f"{path}: initialized .data counter={counter_val} != 40"

# Validate Win64 PE32+: SizeOfImage rounded up to 0x1000 even with unaligned 64B .bss, initialized counter == 40
for path, expected_machine in [(sys.argv[3], 0x8664), (sys.argv[4], 0xAA64)]:
    data = open(path, "rb").read()
    e_lfanew = struct.unpack_from("<I", data, 60)[0]
    machine = struct.unpack_from("<H", data, e_lfanew + 4)[0]
    assert machine == expected_machine
    opt_off = e_lfanew + 24
    size_of_image = struct.unpack_from("<I", data, opt_off + 56)[0]
    assert size_of_image % 0x1000 == 0, f"{path}: SizeOfImage {hex(size_of_image)} not 0x1000-aligned!"
    sec_off = opt_off + 240 + 2 * 40  # 3rd section (.data)
    name = data[sec_off:sec_off+8].rstrip(b"\x00")
    vsize, vaddr, raw_sz, raw_ptr = struct.unpack_from("<IIII", data, sec_off + 8)
    assert name == b".data", f"{path}: 3rd section {name!r}"
    assert raw_sz == 0x1000 and raw_sz % 0x200 == 0, f"{path}: .data raw_sz={hex(raw_sz)}"
    assert vsize == 0x2000, f"{path}: .data vsize={hex(vsize)} != 0x2000 (1 page .data + 64B .bss rounded to 0x1000)"
    assert size_of_image == vaddr + vsize, f"{path}: SizeOfImage {hex(size_of_image)} != vaddr+vsize {hex(vaddr+vsize)}"
    val = struct.unpack_from("<Q", data, raw_ptr)[0]
    assert val == 40, f"{path}: .data counter mismatch {val} != 40"

print("PASS: host.header() with mutable .data (40->42) + unaligned .bss verified across all 6 ABIs.")
PY

echo "=== 5. header_wx + nobits BSS (8192 bytes) Across All 6 ABIs ==="
cat > "$TMP/cli_wx_bss.asm" <<'EOF'
import "std/host_exe.asm" as host

pin rt @ sysv_x64:r15, aapcs64:x28

org host.ORG_BASE

emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract main
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.lr, flags
	stack_max 32
	stack_net 0
end

align 16
main:
	do
		let p @ abi.t0, v @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @p, bss_tail
			v = 42
			mem64[p] = v
			r0 = mem64[p]
		end
		ret
	end

align host.PAGE_SIZE
text_end:
emit host.footer
region bss, nobits
bss_buf:
	reserve u8[8184]
bss_tail:
	reserve u8[8]
mem_end:
end
emit bss
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts "$TMP/cli_wx_bss.asm"

for tgt in "${ALL_ABIS[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/cli_wx_bss.asm" -o "$TMP/cli_wx_bss_${tgt}"
	chmod +x "$TMP/cli_wx_bss_${tgt}"
done

set +e
run_x64 "$TMP/cli_wx_bss_sysv_x64"
rc_b_x64=$?
run_a64 "$TMP/cli_wx_bss_aapcs64"
rc_b_a64=$?
set -e
test "$rc_b_x64" -eq 42 || { echo "FAIL: cli_wx_bss sysv_x64 exited with $rc_b_x64 (expected 42)"; exit 1; }
test "$rc_b_a64" -eq 42 || { echo "FAIL: cli_wx_bss aapcs64 exited with $rc_b_a64 (expected 42)"; exit 1; }

python3 - "$TMP/cli_wx_bss_darwin_a64" "$TMP/cli_wx_bss_darwin_x64" "$TMP/cli_wx_bss_win64_x64" "$TMP/cli_wx_bss_win64_a64" <<'PY'
import struct, sys

# Darwin: header_wx honors mem_end via __DATA,__bss (vmsize >= 8192 rounded to page)
for path, cputype, page, expected_vs in [(sys.argv[1], 0x0100000c, 0x4000, 0x4000), (sys.argv[2], 0x01000007, 0x1000, 0x2000)]:
    data = open(path, "rb").read()
    magic, ct, _, ft, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", data, 0)
    assert magic == 0xfeedfacf and ct == cputype and ft == 2
    off = 32
    found = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            segname = data[off+8:off+24].split(b"\x00", 1)[0].decode()
            if segname == "__DATA":
                vmaddr, vmsize, fileoff, filesize, maxprot, initprot, _ = struct.unpack_from("<QQQQIII", data, off+24)
                assert vmsize == expected_vs, f"{path}: __DATA vmsize {hex(vmsize)} != {hex(expected_vs)}"
                assert (initprot & 2) != 0 and filesize == 0, f"{path}: bad __DATA prot/filesize"
                found = True
        off += cmdsize
    assert found, f"{path}: missing __DATA in header_wx"

# Win64: header_wx honors 8192B BSS (vsize == 0x2000) and 0x1000-aligned SizeOfImage
for path, expected_machine in [(sys.argv[3], 0x8664), (sys.argv[4], 0xAA64)]:
    data = open(path, "rb").read()
    e_lfanew = struct.unpack_from("<I", data, 60)[0]
    machine = struct.unpack_from("<H", data, e_lfanew + 4)[0]
    assert machine == expected_machine
    opt_off = e_lfanew + 24
    size_of_image = struct.unpack_from("<I", data, opt_off + 56)[0]
    assert size_of_image % 0x1000 == 0, f"{path}: SizeOfImage {hex(size_of_image)} not 0x1000-aligned"
    sec_off = opt_off + 240 + 2 * 40
    vsize, vaddr, raw_sz, raw_ptr = struct.unpack_from("<IIII", data, sec_off + 8)
    assert vsize == 0x2000 and raw_sz == 0, f"{path}: expected .data vsize=0x2000 raw_sz=0, got {hex(vsize)}, {hex(raw_sz)}"
    assert size_of_image == vaddr + vsize

print("PASS: header_wx + 8192B nobits BSS verified across all 6 ABIs.")
PY

echo "=== ALL STD/HOST_EXE.ASM 6-ABI TESTS PASSED ==="
