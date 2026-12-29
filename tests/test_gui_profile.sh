#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sapphire_gui_profile.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

abis=(sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_a64 win64_x64)
for abi in "${abis[@]}"; do
	(cd examples/gui_profile && "$SAPPHIRE" build gui -t "$abi" -o "$TMP/gui-$abi")
	chmod +x "$TMP/gui-$abi"
	echo "CROSS-BUILD $abi: PASS"
done

python3 - "$TMP" <<'PY'
import pathlib, struct, sys
root = pathlib.Path(sys.argv[1])

def u16(b, off): return struct.unpack_from('<H', b, off)[0]
def u32(b, off): return struct.unpack_from('<I', b, off)[0]
def u64(b, off): return struct.unpack_from('<Q', b, off)[0]
def cstr(b, off): return b[off:b.index(b'\0', off)].decode()
def require(value, detail):
    if not value: raise AssertionError(detail)

def elf(abi, machine):
    b = (root / ('gui-' + abi)).read_bytes()
    require(b[:7] == b'\x7fELF\x02\x01\x01', abi + ' ELF64 magic')
    require(u16(b, 16) == 2 and u16(b, 18) == machine, abi + ' ELF machine/type')
    require(u64(b, 40) == 0 and u16(b, 56) == 3, abi + ' sectionless/3 segments')
    entry = u64(b, 24)
    ph = u64(b, 32)
    require(ph == 64, abi + ' program header offset')
    segs = []
    for i in range(3):
        off = ph + i * 56
        segs.append((u32(b, off), u32(b, off+4), u64(b, off+8), u64(b, off+16), u64(b, off+32), u64(b, off+40), u64(b, off+48)))
    text, data, stack = segs
    require(text[:2] == (1, 5) and text[2] == 0 and text[3] == 0x400000, abi + ' RX text')
    require(text[3] <= entry < text[3] + text[4] and entry == 0x400000 + 232, abi + ' entry')
    require(data[:2] == (1, 6) and data[2] == data[3] - 0x400000 and data[4] == 0x1000 and data[5] == 0x2000, abi + ' RW data/BSS')
    require(data[2] % 4096 == data[3] % 4096 and data[3] >= text[3] + text[5], abi + ' page/W^X')
    require(u64(b, data[2]) == 0x1337 and len(b) == data[2] + data[4], abi + ' initialized data/no BSS file bytes')
    require(stack[:2] == (0x6474e551, 6), abi + ' NX GNU stack')
    require(b'libc' not in b and b'heap' not in b, abi + ' implicit runtime')
    print('INSPECT ' + abi + ': ELF64 entry/RX/RW/BSS/NX PASS')

def macho(abi, machine, page):
    b = (root / ('gui-' + abi)).read_bytes()
    require(u32(b, 0) == 0xfeedfacf and u32(b, 4) == machine and u32(b, 12) == 2, abi + ' Mach-O header')
    n, size = u32(b, 16), u32(b, 20)
    pos = 32
    segments, dylibs, entry = {}, [], None
    for _ in range(n):
        cmd, length = u32(b, pos), u32(b, pos+4)
        if cmd == 0x19:
            name = cstr(b, pos+8)
            addr, vsize, off, fsize, maxprot, prot, count = struct.unpack_from('<QQQQIII', b, pos+24)
            sections = {}
            for j in range(count):
                s = pos + 72 + j * 80
                sec = cstr(b, s)
                sections[sec] = (u64(b,s+32), u64(b,s+40), u32(b,s+48), u32(b,s+64))
            segments[name] = (addr,vsize,off,fsize,maxprot,prot,sections)
        elif cmd == 0xc:
            dylibs.append(cstr(b, pos+u32(b,pos+8)))
        elif cmd == 0x80000028:
            entry = u64(b, pos+8)
        pos += length
    require(pos == 32 + size, abi + ' command sizes')
    text, data, link = segments['__TEXT'], segments['__DATA'], segments['__LINKEDIT']
    require(text[0] == 0x100000000 and text[4:6] == (5,5), abi + ' RX text')
    require(data[4:6] == (3,3) and data[1] % page == 0, abi + ' RW data')
    require(link[0] == data[0] + data[1] and link[4:6] == (1,1), abi + ' W^X/linkedit')
    require(entry is not None and text[6]['__text'][0] == text[0] + entry and entry < text[3], abi + ' entry')
    require(data[6]['__bss'][1] == 0x1000 and data[6]['__bss'][2] == 0 and data[6]['__bss'][3] & 0xff == 1, abi + ' zerofill BSS')
    require(data[6]['__data'][2] == data[2] and data[6]['__data'][1] == data[3], abi + ' initialized data')
    require(dylibs == ['/usr/lib/libSystem.B.dylib', '/usr/lib/libobjc.A.dylib', '/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit', '/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics'], abi + ' dylibs ' + repr(dylibs))
    require(b'libc' not in b and b'heap' not in b, abi + ' implicit runtime')
    print('INSPECT ' + abi + ': Mach-O entry/RX/RW/BSS/imports PASS')

def pe(abi, machine, subsystem):
    b = (root / ('gui-' + abi)).read_bytes()
    require(b[:2] == b'MZ', abi + ' MZ')
    nt = u32(b, 60)
    require(b[nt:nt+4] == b'PE\0\0' and u16(b,nt+4) == machine, abi + ' PE machine')
    opt = nt + 24
    require(u16(b,opt) == 0x20b and u16(b,opt+68) == subsystem, abi + ' subsystem')
    require(u64(b,opt+24) == 0x140000000, abi + ' image base')
    entry = u32(b,opt+16)
    sections = []
    for i in range(u16(b,nt+6)):
        s = opt + u16(b,nt+20) + i*40
        sections.append((cstr(b,s), u32(b,s+8), u32(b,s+12), u32(b,s+16), u32(b,s+20), u32(b,s+36)))
    text, rdata, data = sections
    require(text[0] == '.text' and text[5] == 0x60000020 and text[2] <= entry < text[2]+text[1], abi + ' RX entry')
    require(rdata[0] == '.rdata' and rdata[5] == 0x40000040, abi + ' RO imports')
    require(data[0] == '.data' and data[5] == 0xc0000040 and data[1] > data[3], abi + ' RW BSS')
    require(data[3] == 0x1000 and data[1] - data[3] == 0x1000, abi + ' BSS size')
    require(u64(b,opt+88) == 0 and u64(b,opt+96) == 0, abi + ' heap reserve/commit')
    imports = {}
    imp, size = u32(b,opt+120), u32(b,opt+124)
    iat, iatsize = u32(b,opt+208), u32(b,opt+212)
    require(imp and size >= 40 and iat == 0x2000 and iatsize > 0, abi + ' import/IAT')
    for off in range(imp, imp+size, 20):
        ilt, dll, table = u32(b,off), u32(b,off+12), u32(b,off+16)
        if not dll: break
        names = []
        while u64(b,ilt):
            slot = u64(b,ilt)
            require(u64(b,table) == slot, abi + ' IAT/ILT')
            names.append(cstr(b,slot+2)); ilt += 8; table += 8
        imports[cstr(b,dll)] = names
    require(set(imports) == {'KERNEL32.dll','USER32.dll','GDI32.dll'}, abi + ' DLLs ' + repr(imports))
    require(imports['KERNEL32.dll'] == ['ExitProcess'], abi + ' termination import')
    code = b[entry:entry+64]
    if machine == 0x8664:
        call = code.index(b'\x89\xc1\xff\x15') + 2
        require(entry + call + 6 + struct.unpack_from('<i', code, call+2)[0] == iat, abi + ' ExitProcess call')
    else:
        call = code.index(b'\x08\x01\x40\xf9\x00\x01\x3f\xd6')
        require(code[call-4:call] == b'\x08\x00\x00\xb0', abi + ' ExitProcess ADRP/BLR')
    require('CreateWindowExA' in imports['USER32.dll'] and 'StretchDIBits' in imports['GDI32.dll'], abi + ' GUI imports')
    require(b'libc' not in b and b'heap' not in b, abi + ' implicit runtime')
    print('INSPECT ' + abi + ': PE32+ GUI entry/RX/RO/RW/BSS/imports PASS')

elf('sysv_x64', 62)
elf('aapcs64', 183)
macho('darwin_x64', 0x01000007, 0x1000)
macho('darwin_a64', 0x0100000c, 0x4000)
pe('win64_a64', 0xaa64, 2)
pe('win64_x64', 0x8664, 2)
PY

if [[ "$X64_CAN_RUN" == 1 ]]; then
	run_x64 "$TMP/gui-sysv_x64" smoke
	echo 'EXECUTION sysv_x64 native/QEMU: initialization, event callback, exit 0 PASS'
else
	echo 'EXECUTION sysv_x64: SKIP (no runner)'
fi
if [[ "$A64_CAN_RUN" == 1 ]] || command -v qemu-aarch64 >/dev/null 2>&1; then
	run_a64 "$TMP/gui-aapcs64" smoke
	echo 'EXECUTION aapcs64 QEMU/native: initialization, event callback, exit 0 PASS'
else
	echo 'EXECUTION aapcs64: SKIP (no runner)'
fi
echo 'EXECUTION darwin_x64/darwin_a64/win64_a64/win64_x64: cross-build only (no desktop execution)'

if "$SAPPHIRE" build -t sysv_x64 --emit obj examples/gui_profile/main.asm -o "$TMP/gui.obj" >"$TMP/diagnostic" 2>&1; then
	echo 'FAIL: GUI executable unexpectedly accepted object output' >&2; exit 1
fi
grep -Fq "'org' is not allowed in relocatable object output" "$TMP/diagnostic"
echo 'DIAGNOSTIC GUI with --emit obj: PASS'

cat > "$TMP/main.hydro" <<'EOF'
region text
export function main(): i64
	return 0
end
end
EOF
"$SAPPHIRE" build -t win64_a64 "$TMP/main.hydro" -o "$TMP/standard"
python3 - "$TMP/standard" <<'PY'
import struct, sys
b = open(sys.argv[1], 'rb').read(); nt = struct.unpack_from('<I', b, 60)[0]
assert struct.unpack_from('<H', b, nt+24+68)[0] == 3
print('QUALIFY direct Hydro main: existing Windows CUI subsystem 3 unchanged PASS')
PY
