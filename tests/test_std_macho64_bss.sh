#!/usr/bin/env bash
# tests/test_std_macho64_bss.sh — Mach-O 64-bit S_ZEROFILL & __DATA,__bss verification suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/macho64_bss.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-On-Import Check (std/abi/macho64.asm + std/macho64_exe.asm) ==="
cat > "$TMP/zero_import.asm" << 'EOF'
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
EOF
for tgt in darwin_a64 darwin_x64 sysv_x64 aapcs64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero_import.asm" -o "$TMP/zero.bin"
	sz="$(wc -c < "$TMP/zero.bin" | tr -d ' ')"
	test "$sz" -eq 0 || { echo "FAIL: $tgt emitted $sz bytes on import"; exit 1; }
done
echo "PASS: 0 bytes emitted on import across all 6 ABIs."

echo "=== 2. Formatting Gate (sapphire advise --fmt) ==="
"$SAPPHIRE" advise --fmt std/abi/macho64.asm
"$SAPPHIRE" advise --fmt std/macho64_exe.asm
echo "PASS: std/abi/macho64.asm and std/macho64_exe.asm pass advise --fmt."

echo "=== 3. hdr_minimal_bss (3-arg & 5-arg forms, multiple bss_size values, contracts & Mach-O invariants) ==="
verify_minimal_bss() {
	local bss_size="$1"
	local form="$2"
	local asm_file="$TMP/min_bss_${form}_${bss_size}.asm"
	local bin_file="$TMP/min_bss_${form}_${bss_size}.bin"

	if [ "$form" = "3arg" ]; then
		cat > "$asm_file" << EOF
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/abi/darwin.asm" as dar

mach_hdr:
	emit mo_exe.hdr_minimal_bss(entry=_start, file_end=file_end, bss_size=${bss_size})

contract _start
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

align 4
_start:
	do
		let p @ abi.t0, val @ abi.t1, code @ abi.arg0
		addr.near @p, bss_base
		val = 42
		mem64[p] = val
		code = 0
		sys_trap dar.SYS_EXIT
		ret
	end

text_end:
align 0x4000
file_end:
bss_base:
EOF
	else
		cat > "$asm_file" << EOF
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/abi/darwin.asm" as dar

mach_hdr:
	emit mo_exe.hdr_minimal_bss(entry=_start, base=mach_hdr, text_end=text_end, file_end=file_end, bss_size=${bss_size}, uuid1=0x62737334)

contract _start
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

align 4
_start:
	do
		let p @ abi.t0, val @ abi.t1, code @ abi.arg0
		addr.near @p, bss_base
		val = 7
		mem64[p] = val
		code = 0
		sys_trap dar.SYS_EXIT
		ret
	end

text_end:
align 0x4000
file_end:
bss_base:
EOF
	fi

	"$SAPPHIRE" check --target darwin_a64 --contracts "$asm_file" >/dev/null
	"$SAPPHIRE" build --target darwin_a64 "$asm_file" -o "$bin_file"

	python3 - "$bin_file" "$bss_size" << 'PY'
import struct, sys

path = sys.argv[1]
bss_size = int(sys.argv[2])
data = open(path, "rb").read()
file_len = len(data)
PAGE = 0x4000

def align_up(v, a):
    return (v + a - 1) & ~(a - 1)

# mach_header_64
magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIIII", data, 0)
assert magic == 0xfeedfacf, f"bad magic: {hex(magic)}"
assert cputype == 0x0100000c, f"bad cputype: {hex(cputype)}"
assert cpusubtype == 0, f"bad cpusubtype: {cpusubtype}"
assert filetype == 2, f"bad filetype: {filetype}"
assert ncmds == 10, f"expected ncmds=10, got {ncmds}"
assert sizeofcmds == 656, f"expected sizeofcmds=656, got {sizeofcmds}"
assert flags == (0x1 | 0x4 | 0x80 | 0x200000), f"bad flags: {hex(flags)}"
assert reserved == 0, f"bad reserved: {reserved}"

# Verify 64-byte zero headerpad right after load commands for codesign / sapphire_sign
pad_start = 32 + sizeofcmds
assert data[pad_start:pad_start + 64] == b"\x00" * 64, "headerpad not 64 zero bytes"

off = 32
segs = {}
seg_list = []
entryoff = None
found_cmds = []

for i in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", data, off)
    assert cmdsize >= 8 and (cmdsize % 8) == 0, f"cmd {i} bad cmdsize {cmdsize}"
    found_cmds.append(cmd)
    if cmd == 0x80000022:  # LC_DYLD_INFO_ONLY: no rebases, binds or exports
        assert cmdsize == 48 and data[off + 8:off + 48] == bytes(40)
    if cmd == 0x19:  # LC_SEGMENT_64
        segname, vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, sflags = struct.unpack_from(
            "<16sQQQQIIII", data, off + 8
        )
        name = segname.split(b"\x00", 1)[0].decode("ascii")
        expected_sz = 72 + nsects * 80
        assert cmdsize == expected_sz, f"seg {name} cmdsize {cmdsize} != {expected_sz}"
        sects = []
        soff = off + 72
        for s in range(nsects):
            sectname, s_segname, addr, size, foff, align, reloff, nreloc, sfl, r1, r2, r3 = struct.unpack_from(
                "<16s16sQQIIIIIIII", data, soff
            )
            sects.append({
                "sectname": sectname.split(b"\x00", 1)[0].decode("ascii"),
                "segname": s_segname.split(b"\x00", 1)[0].decode("ascii"),
                "addr": addr, "size": size, "offset": foff, "align": align,
                "reloff": reloff, "nreloc": nreloc, "flags": sfl,
                "r1": r1, "r2": r2, "r3": r3,
            })
            soff += 80
        seg = {
            "name": name, "vmaddr": vmaddr, "vmsize": vmsize,
            "fileoff": fileoff, "filesize": filesize,
            "maxprot": maxprot, "initprot": initprot,
            "nsects": nsects, "flags": sflags, "sects": sects,
            "cmdsize": cmdsize,
        }
        segs[name] = seg
        seg_list.append(seg)
    elif cmd == 0x80000028:  # LC_MAIN
        assert cmdsize == 24
        entryoff, stacksize = struct.unpack_from("<QQ", data, off + 8)
    off += cmdsize

assert off == 32 + sizeofcmds, f"load command walk mismatch: {off} != {32 + sizeofcmds}"

# Segment order & non-overlap
assert [s["name"] for s in seg_list] == ["__PAGEZERO", "__TEXT", "__DATA", "__LINKEDIT"]
for a, b in zip(seg_list, seg_list[1:]):
    assert a["vmaddr"] + a["vmsize"] <= b["vmaddr"], f"segment overlap: {a['name']} and {b['name']}"

# __PAGEZERO
pz = segs["__PAGEZERO"]
assert (pz["vmaddr"], pz["vmsize"], pz["fileoff"], pz["filesize"], pz["maxprot"], pz["initprot"], pz["nsects"]) == (
    0, 0x100000000, 0, 0, 0, 0, 0
)

# __TEXT
tx = segs["__TEXT"]
assert tx["vmaddr"] == 0x100000000
assert tx["vmsize"] == file_len and (tx["vmsize"] % PAGE) == 0
assert tx["fileoff"] == 0 and tx["filesize"] == tx["vmsize"]
assert tx["maxprot"] == 5 and tx["initprot"] == 5 and tx["nsects"] == 1
tsec = tx["sects"][0]
assert tsec["sectname"] == "__text" and tsec["segname"] == "__TEXT"
assert tsec["flags"] == (0x80000000 | 0x00000400)
assert tsec["addr"] == tx["vmaddr"] + tsec["offset"]
assert tsec["addr"] + tsec["size"] <= tx["vmaddr"] + tx["vmsize"]

# __DATA + __bss (S_ZEROFILL)
da = segs["__DATA"]
exp_bss_vmsize = align_up(bss_size, PAGE)
assert da["cmdsize"] == 152
assert da["vmaddr"] == tx["vmaddr"] + tx["vmsize"]
assert da["vmsize"] == exp_bss_vmsize and da["vmsize"] >= PAGE
assert da["fileoff"] == 0 and da["filesize"] == 0
assert da["maxprot"] == 3 and da["initprot"] == 3 and da["nsects"] == 1
bsec = da["sects"][0]
assert bsec["sectname"] == "__bss" and bsec["segname"] == "__DATA"
assert bsec["addr"] == da["vmaddr"]
assert bsec["size"] == bss_size and bsec["size"] <= da["vmsize"]
assert bsec["offset"] == 0
assert bsec["align"] == 4
assert bsec["reloff"] == 0 and bsec["nreloc"] == 0
assert bsec["flags"] == 0x1, f"expected S_ZEROFILL (0x1), got {hex(bsec['flags'])}"
assert (bsec["r1"], bsec["r2"], bsec["r3"]) == (0, 0, 0)

# __LINKEDIT (codesign-compatible tail right after __DATA in VM and __TEXT on disk)
le = segs["__LINKEDIT"]
assert le["vmaddr"] == da["vmaddr"] + da["vmsize"]
assert le["vmsize"] == PAGE
assert le["fileoff"] == tx["filesize"]
assert le["filesize"] == 0
assert le["maxprot"] == 1 and le["initprot"] == 1 and le["nsects"] == 0

# LC_MAIN entryoff inside __text and after headerpad
assert entryoff is not None
assert entryoff >= pad_start + 64
assert tsec["offset"] <= entryoff < tsec["offset"] + tsec["size"]

# Required load commands present
for req in (0x0e, 0x0c, 0x32, 0x1b, 0x80000028, 0x80000022):
    assert req in found_cmds, f"missing load command {hex(req)}"
PY
}

for sz in 1 4096 16384 65536 100000; do
	verify_minimal_bss "$sz" "3arg"
	verify_minimal_bss "$sz" "5arg"
done
echo "PASS: hdr_minimal_bss verified for bss_size={1,4096,16384,65536,100000} in 3-arg and 5-arg forms."

echo "=== 4. hdr_libsystem_bss (16 KiB GOT + S_ZEROFILL __bss + LC_DYLD_CHAINED_FIXUPS) ==="
verify_libsystem_bss() {
	local bss_size="$1"
	local asm_file="$TMP/sys_bss_${bss_size}.asm"
	local bin_file="$TMP/sys_bss_${bss_size}.bin"

	cat > "$asm_file" << EOF
org 0x100000000
import "std/abi/macho64.asm" as mo
import "std/macho64_exe.asm" as mo_exe
import "std/abi/darwin.asm" as dar

mach_hdr:
	emit mo_exe.hdr_libsystem_bss(entry=_start, base=mach_hdr, text_end=text_end, data_seg=data_seg, linkedit_seg=linkedit_seg, linkedit_end=linkedit_end, bss_size=${bss_size})

contract _start
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

align 4
_start:
	do
		let code @ abi.arg0
		code = 0
		sys_trap dar.SYS_EXIT
		ret
	end

text_end:
align 0x4000

data_seg:
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
align 0x4000

linkedit_seg:
	dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
	dword 1, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
	dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
	dword 24
	word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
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

	"$SAPPHIRE" check --target darwin_a64 --contracts "$asm_file" >/dev/null
	"$SAPPHIRE" build --target darwin_a64 "$asm_file" -o "$bin_file"

	python3 - "$bin_file" "$bss_size" << 'PY'
import struct, sys

path = sys.argv[1]
bss_size = int(sys.argv[2])
data = open(path, "rb").read()
PAGE = 0x4000

def align_up(v, a):
    return (v + a - 1) & ~(a - 1)

magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIIII", data, 0)
assert magic == 0xfeedfacf
assert cputype == 0x0100000c
assert filetype == 2
assert ncmds == 10, f"expected ncmds=10, got {ncmds}"
assert sizeofcmds == 704, f"expected sizeofcmds=704, got {sizeofcmds}"
assert data[32 + sizeofcmds:32 + sizeofcmds + 64] == b"\x00" * 64

off = 32
segs = {}
seg_list = []
cf_off = cf_sz = None
entryoff = None

for _ in range(ncmds):
    cmd, cmdsize = struct.unpack_from("<II", data, off)
    if cmd == 0x19:
        segname, vmaddr, vmsize, fileoff, filesize, maxprot, initprot, nsects, sflags = struct.unpack_from(
            "<16sQQQQIIII", data, off + 8
        )
        name = segname.split(b"\x00", 1)[0].decode("ascii")
        assert cmdsize == 72 + nsects * 80
        sects = []
        soff = off + 72
        for _ in range(nsects):
            sectname, s_segname, addr, size, foff, align, reloff, nreloc, sfl, r1, r2, r3 = struct.unpack_from(
                "<16s16sQQIIIIIIII", data, soff
            )
            sects.append({
                "sectname": sectname.split(b"\x00", 1)[0].decode("ascii"),
                "segname": s_segname.split(b"\x00", 1)[0].decode("ascii"),
                "addr": addr, "size": size, "offset": foff, "align": align,
                "flags": sfl,
            })
            soff += 80
        seg = {
            "name": name, "vmaddr": vmaddr, "vmsize": vmsize,
            "fileoff": fileoff, "filesize": filesize,
            "maxprot": maxprot, "initprot": initprot,
            "nsects": nsects, "sects": sects, "cmdsize": cmdsize,
        }
        segs[name] = seg
        seg_list.append(seg)
    elif cmd == 0x80000034:  # LC_DYLD_CHAINED_FIXUPS
        assert cmdsize == 16
        cf_off, cf_sz = struct.unpack_from("<II", data, off + 8)
    elif cmd == 0x80000028:
        entryoff, _ = struct.unpack_from("<QQ", data, off + 8)
    off += cmdsize

assert off == 32 + sizeofcmds
assert [s["name"] for s in seg_list] == ["__PAGEZERO", "__TEXT", "__DATA", "__LINKEDIT"]
for a, b in zip(seg_list, seg_list[1:]):
    assert a["vmaddr"] + a["vmsize"] <= b["vmaddr"], f"segment overlap: {a['name']} and {b['name']}"

tx = segs["__TEXT"]
da = segs["__DATA"]
le = segs["__LINKEDIT"]
exp_bss_vmsize = align_up(bss_size, PAGE)

assert da["cmdsize"] == 232
assert da["vmaddr"] == tx["vmaddr"] + tx["vmsize"]
assert da["fileoff"] == tx["filesize"]
assert da["filesize"] == PAGE
assert da["vmsize"] == PAGE + exp_bss_vmsize
assert da["maxprot"] == 3 and da["initprot"] == 3 and da["nsects"] == 2

dsec, bsec = da["sects"]
assert dsec["sectname"] == "__data" and dsec["segname"] == "__DATA"
assert dsec["addr"] == da["vmaddr"] and dsec["size"] == PAGE
assert dsec["offset"] == da["fileoff"] and dsec["flags"] == 0x0

assert bsec["sectname"] == "__bss" and bsec["segname"] == "__DATA"
assert bsec["addr"] == da["vmaddr"] + PAGE and bsec["size"] == bss_size
assert bsec["offset"] == 0 and bsec["align"] == 4 and bsec["flags"] == 0x1

assert le["vmaddr"] == da["vmaddr"] + da["vmsize"]
assert le["fileoff"] == da["fileoff"] + da["filesize"]
assert le["filesize"] > 0 and le["fileoff"] + le["filesize"] == len(data)
assert (cf_off, cf_sz) == (le["fileoff"], le["filesize"])
assert entryoff is not None and tx["sects"][0]["offset"] <= entryoff < tx["sects"][0]["offset"] + tx["sects"][0]["size"]
PY
}

for sz in 4096 65536 100000; do
	verify_libsystem_bss "$sz"
done
echo "PASS: hdr_libsystem_bss verified for bss_size={4096,65536,100000}."
echo "ALL MACHO64 BSS TESTS PASSED."
