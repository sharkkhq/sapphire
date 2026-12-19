#!/usr/bin/env bash
# tests/defogger/test_analysis_types.sh — Issue #226/#227 tests:
#   Offline PE32/ELF64 image open, strings/find-*/funcs/xref/callers/callees/
#   callgraph/cfg/vtables, structured type registry & typed decode, str/ptr/
#   list-walk/cpp helpers, and offline + live binary memory dumps.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_analysis.XXXXXX)"

cleanup() { rm -rf "${TMP}"; }
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

assert_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if ! grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (expected '${needle}')"
    fi
}

assert_not_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (unexpected '${needle}')"
    fi
}

[[ -x "${SAPPHIRE}" ]] || fail "sapphire not found at ${SAPPHIRE}"
if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${TMP}/defogger"
    chmod +x "${TMP}/defogger"
    DEFOGGER="${TMP}/defogger"
fi

echo "== 1. Synthesize offline PE32 fixture (3 funcs, jump table, strings, vtable, types, list, MSVC string) =="
python3 - "${TMP}/fixture32.exe" <<'PY'
import struct, sys
path = sys.argv[1]
image_base = 0x400000
sections = [
    (b'.text\x00\x00\x00', 0x1000, 0x1000, 0x1000, 0x400),
    (b'.rdata\x00\x00', 0x2000, 0x1000, 0x1000, 0x1400),
    (b'.data\x00\x00\x00', 0x3000, 0x1000, 0x1000, 0x2400),
]
opt_size = 224
buf = bytearray(0x400 + 0x1000 + 0x1000 + 0x1000)
buf[0:2] = b'MZ'
struct.pack_into('<I', buf, 0x3c, 0x80)
buf[0x80:0x84] = b'PE\0\0'
coff = 0x84
struct.pack_into('<HHIIIHH', buf, coff, 0x14c, len(sections), 0, 0, 0, opt_size, 0x102)
opt = coff + 20
struct.pack_into('<H', buf, opt, 0x10b)
struct.pack_into('<I', buf, opt + 4, 0x1000)
struct.pack_into('<I', buf, opt + 16, 0x1000)
struct.pack_into('<I', buf, opt + 28, image_base)
struct.pack_into('<II', buf, opt + 32, 0x1000, 0x200)
struct.pack_into('<I', buf, opt + 56, 0x4000)
struct.pack_into('<I', buf, opt + 60, 0x400)
struct.pack_into('<I', buf, opt + 92, 0)
sec_off = opt + opt_size
for i, (nm, va, vs, rs, rp) in enumerate(sections):
    o = sec_off + i * 40
    buf[o:o+8] = nm
    struct.pack_into('<IIII', buf, o + 8, vs, va, rs, rp)
    struct.pack_into('<I', buf, o + 36, 0x60000020 if i == 0 else (0x40000040 if i == 1 else 0xC0000040))

def rva2off(rva):
    for nm, va, vs, rs, rp in sections:
        if va <= rva < va + rs:
            return rp + (rva - va)
    raise ValueError(hex(rva))

def w(rva, data):
    buf[rva2off(rva):rva2off(rva) + len(data)] = data

def va(rva):
    return image_base + rva

# --- .text: func_a @0x401000, func_b @0x401020, func_c @0x401040 ---
text = bytearray(0x1000)

def put(off, data):
    text[off:off + len(data)] = data

# func_a: push ebp; mov ebp,esp; push 0x402000; call func_b; call func_c; pop ebp; ret
a = bytearray([0x55, 0x8b, 0xec])
a += b'\x68' + struct.pack('<I', va(0x2000))
a += b'\xe8' + struct.pack('<i', 0x1020 - (0x1000 + len(a) + 5))
a += b'\xe8' + struct.pack('<i', 0x1040 - (0x1000 + len(a) + 5))
a += b'\x5d\xc3'
put(0x00, a)
assert len(a) == 0x14
# func_b: push ebp; mov ebp,esp; mov eax,0x401000; push 0x402020; pop ecx; pop ebp; ret
b = bytearray([0x55, 0x8b, 0xec, 0xb8]) + struct.pack('<I', va(0x1000))
b += b'\x68' + struct.pack('<I', va(0x2020)) + b'\x59\x5d\xc3'
put(0x20, b)
# func_c: switch via indexed indirect jump at 0x401048
base_rva = 0x1000 + 0x40
c = bytearray([0x55, 0x8b, 0xec, 0x83, 0xf8, 0x02])  # push ebp; mov ebp,esp; cmp eax,2
c += b'\x73\x00'                                       # jae default (patched)
c += b'\xff\x24\x85' + struct.pack('<I', va(0x2200))  # jmp [eax*4 + 0x402200]
assert len(c) == 0x0f
case0 = va(base_rva + len(c))
c += b'\xb8' + struct.pack('<I', 0x111) + b'\xe9\x00\x00\x00\x00'
case1 = va(base_rva + len(c))
c += b'\xb8' + struct.pack('<I', 0x222) + b'\xe9\x00\x00\x00\x00'
case2 = va(base_rva + len(c))
c += b'\xb8' + struct.pack('<I', 0x333) + b'\xe9\x00\x00\x00\x00'
default = va(base_rva + len(c))
c += b'\x31\xc0'
end = va(base_rva + len(c))
c += b'\x5d\xc3'
c[7] = (default - va(0x1048)) & 0xff
idx = 0
while True:
    j = c.find(b'\xe9', idx)
    if j < 0:
        break
    rel = (end - va(base_rva + j + 5)) & 0xffffffff
    c[j + 1:j + 5] = struct.pack('<I', rel)
    idx = j + 5
put(0x40, c)
w(0x1000, text)

# --- .rdata ---
w(0x2000, b'Hello, Offline!\x00')
w(0x2020, 'WideString'.encode('utf-16le') + b'\x00\x00')
w(0x2060, b'NameStr\x00')
w(0x2080, 'WideName'.encode('utf-16le') + b'\x00\x00')
# 3-entry vtable @ 0x402100
w(0x2100, struct.pack('<III', va(0x1000), va(0x1020), va(0x1040)))
# 3-entry jump table @ 0x402200
w(0x2200, struct.pack('<III', case0, case1, case2))
# Outer struct data @ 0x402300: Inner{u16,u16}; u32[3]; cstr; wstr; ptr32; u8
outer = bytearray(32)
struct.pack_into('<HH', outer, 0, 0x1234, 0x5678)
struct.pack_into('<III', outer, 4, 10, 20, 30)
struct.pack_into('<I', outer, 16, va(0x2060))
struct.pack_into('<I', outer, 20, va(0x2080))
struct.pack_into('<I', outer, 24, va(0x2400))
outer[28] = 0x7f
w(0x2300, outer)
# Linked list @ 0x402400: {u32 val; ptr32 next;} x3
for i in range(3):
    nxt = va(0x2400 + 0x10 * (i + 1)) if i < 2 else 0
    w(0x2400 + 0x10 * i, struct.pack('<II', 0x11111111 * (i + 1), nxt))
# MSVC 32-bit SSO std::string @ 0x402440: buf[16], size u32=10, cap u32=15
sso = bytearray(24)
sso[0:10] = b'SSO-string'
struct.pack_into('<II', sso, 16, 10, 15)
w(0x2440, sso)
# vector @ 0x402460: begin/end/cap pointers to {1,2,3} @ 0x402480
w(0x2460, struct.pack('<III', va(0x2480), va(0x248C), va(0x248C)))
w(0x2480, struct.pack('<III', 1, 2, 3))
# pointer chain @ 0x402500 -> 0x402510 -> 0x402520 -> 0x402600 "ChainEnd"
w(0x2500, struct.pack('<I', va(0x2510)))
w(0x2510, struct.pack('<I', va(0x2520)))
w(0x2520, struct.pack('<I', va(0x2600)))
w(0x2600, b'ChainEnd\x00')
# length-prefixed strings @ 0x402700/0x402720
w(0x2700, struct.pack('<H', 5) + b'Len16')
w(0x2720, struct.pack('<I', 5) + b'Len32')
open(path, 'wb').write(buf)
PY
[[ -s "${TMP}/fixture32.exe" ]] || fail "PE32 fixture synthesis failed"
cat > "${TMP}/fixture32.exe.types" <<'TYPES'
struct Side { a:u16; b:u16; }
TYPES
echo "PASS: PE32 fixture + type sidecar generated"

echo "== 2. Offline open/strings/find-*/funcs/xref/callers/callees/callgraph/cfg/vtables =="
OUT="$("${DEFOGGER}" \
    -e "open ${TMP}/fixture32.exe" \
    -e "strings ${TMP}/fixture32.exe" \
    -e "find-bytes 558bec" \
    -e "find-imm 0x402000" \
    -e "find-string Hello" \
    -e "funcs ${TMP}/fixture32.exe" \
    -e "xref 0x401020" \
    -e "xref 0x402000" \
    -e 'xref "Hello"' \
    -e "callers 0x401020" \
    -e "callees 0x401000" \
    -e "callgraph ${TMP}/fixture32.exe" \
    -e "cfg 0x401040" \
    -e "vtables ${TMP}/fixture32.exe" \
    -e "analysis status")"
assert_contains "${OUT}" "loaded: base=0x0000000000400000" "offline PE32 open"
assert_contains "${OUT}" "kind=PE32" "offline PE32 kind"
assert_contains "${OUT}" "va=0x0000000000402000 off=0x0000000000001400 section=.rdata enc=ascii \"Hello, Offline!\"" "strings ASCII exact VA"
assert_contains "${OUT}" "va=0x0000000000402020 off=0x0000000000001420 section=.rdata enc=utf16le \"WideString\"" "strings UTF-16LE exact VA"
assert_contains "${OUT}" "match va=0x0000000000401000 off=0x0000000000000400 section=.text" "find-bytes func_a"
assert_contains "${OUT}" "match va=0x0000000000401020 off=0x0000000000000420 section=.text" "find-bytes func_b"
assert_contains "${OUT}" "match va=0x0000000000401040 off=0x0000000000000440 section=.text" "find-bytes func_c"
assert_contains "${OUT}" "match va=0x0000000000401004 off=0x0000000000000404 section=.text" "find-imm immediate"
assert_contains "${OUT}" "match va=0x0000000000402000 off=0x0000000000001400 section=.rdata" "find-string exact VA"
assert_contains "${OUT}" "func 0x0000000000401000..0x0000000000401020" "funcs func_a range"
assert_contains "${OUT}" "func 0x0000000000401020..0x0000000000401040" "funcs func_b range"
assert_contains "${OUT}" "func 0x0000000000401040..0x0000000000401071" "funcs func_c range"
FUNC_LINES="$(grep -c '^func ' <<< "${OUT}" || true)"
[[ "${FUNC_LINES}" == "3" ]] || fail "funcs discovered ${FUNC_LINES} functions, expected 3"
assert_contains "${OUT}" "from=0x0000000000401008 -> 0x0000000000401020 kind=call section=.text" "xref code call"
assert_contains "${OUT}" "from=0x0000000000402104 -> 0x0000000000401020 kind=data section=.rdata" "xref data vtable pointer"
assert_contains "${OUT}" "from=0x0000000000401003 -> 0x0000000000402000 kind=imm section=.text" "xref imm string ref"
assert_contains "${OUT}" 'string 0x0000000000402000 "Hello":' "xref quoted string target"
assert_contains "${OUT}" "caller 0x0000000000401008 calls 0x0000000000401020" "callers exact edge"
assert_contains "${OUT}" "data-hint 0x0000000000402104 -> 0x0000000000401020 (vtable/data pointer hint)" "callers data vtable hint"
assert_contains "${OUT}" "callee 0x0000000000401020" "callees func_b"
assert_contains "${OUT}" "callee 0x0000000000401040" "callees func_c"
assert_contains "${OUT}" "call 0x0000000000401020 <prologue>" "callgraph edge"
assert_contains "${OUT}" "block 0x0000000000401048..0x000000000040104f insns=1 term=switch" "cfg switch block"
assert_contains "${OUT}" "table=0x0000000000402200" "cfg switch table address"
assert_contains "${OUT}" "targets=0x000000000040104f,0x0000000000401059,0x0000000000401063" "cfg switch targets"
assert_contains "${OUT}" "block 0x000000000040106d..0x0000000000401071 insns=3 term=ret" "cfg ret block"
assert_contains "${OUT}" "vtable 0x0000000000402100 count=3 width=4 section=.rdata" "vtables detection"
assert_contains "${OUT}" "[0] 0x0000000000401000" "vtable entry 0"
assert_contains "${OUT}" "[2] 0x0000000000401040" "vtable entry 2"
assert_contains "${OUT}" "strings=" "analysis status counters"
echo "PASS: static analysis engine (strings/find/funcs/xref/callgraph/cfg/vtables)"

echo "== 3. Type registry, typed decode, str/ptr/list-walk/cpp, offline dump =="
OUT2="$("${DEFOGGER}" \
    -e "open ${TMP}/fixture32.exe" \
    -e "type list" \
    -e "type define Inner { x:u16; y:u16; }" \
    -e "type define Outer { inner:Inner; arr:u32[3]; name:cstr; wname:wstr; next:ptr32; flag:u8; }" \
    -e "type list" \
    -e "type show Outer" \
    -e "x/2 Outer 0x402300" \
    -e "x Outer 0x402300" \
    -e "xt Inner 0x402300" \
    -e "str 0x402000" \
    -e "str 0x402020 utf16" \
    -e "str 0x402700 len16" \
    -e "str 0x402720 len32" \
    -e "ptr 0x402500 4" \
    -e "type define Node { val:u32; next:ptr32; }" \
    -e "list-walk 0x402400 4 4 Node" \
    -e "cpp string 0x402440 msvc32" \
    -e "cpp vector 0x402460 4" \
    -e "dump 0x402000 64 ${TMP}/dump_off.bin")"
assert_contains "${OUT2}" "type Side size=4" "auto-import .types sidecar"
assert_contains "${OUT2}" "defined type Inner size=4 fields=2 align=2" "type define Inner"
assert_contains "${OUT2}" "defined type Outer size=32 fields=6 align=4" "type define Outer (nested/array/padded)"
assert_contains "${OUT2}" "type Outer size=32 align=4 fields=6" "type list/show size"
assert_contains "${OUT2}" "off=0x00000010 size=4 type=cstr field=name" "type show field offset"
assert_contains "${OUT2}" "0x0000000000402300 Outer:" "x/2 typed outer 1"
assert_contains "${OUT2}" "0x0000000000402320 Outer:" "x/2 typed outer 2 stride=sizeof"
assert_contains "${OUT2}" "+0x00: x: u16 = 0x1234" "nested struct field x"
assert_contains "${OUT2}" "+0x02: y: u16 = 0x5678" "nested struct field y"
assert_contains "${OUT2}" "arr: u32[3] = [0x0000000a, 0x00000014, 0x0000001e]" "array decode"
assert_contains "${OUT2}" 'name: cstr = 0x0000000000402060 -> "NameStr"' "cstr pointer preview"
assert_contains "${OUT2}" 'wname: wstr = 0x0000000000402080 -> "WideName"' "wstr pointer preview"
assert_contains "${OUT2}" "flag: u8 = 0x7f" "trailing scalar"
assert_contains "${OUT2}" "str 0x0000000000402000 utf8: \"Hello, Offline!\"" "str utf8"
assert_contains "${OUT2}" "str 0x0000000000402020 utf16: \"WideString\"" "str utf16"
assert_contains "${OUT2}" "str 0x0000000000402700 len16: \"Len16\"" "str len16 prefix"
assert_contains "${OUT2}" "str 0x0000000000402720 len32: \"Len32\"" "str len32 prefix"
assert_contains "${OUT2}" "0x0000000000402500 -> 0x0000000000402510" "ptr hop 1"
assert_contains "${OUT2}" "0x0000000000402510 -> 0x0000000000402520" "ptr hop 2"
assert_contains "${OUT2}" "0x0000000000402520 -> 0x0000000000402600" "ptr hop 3"
assert_contains "${OUT2}" '"ChainEnd"' "ptr string preview"
assert_contains "${OUT2}" "node 0x0000000000402400" "list-walk node 0"
assert_contains "${OUT2}" "node 0x0000000000402410" "list-walk node 1"
assert_contains "${OUT2}" "node 0x0000000000402420" "list-walk node 2"
assert_contains "${OUT2}" "val: u32 = 0x11111111" "list-walk typed node 0"
assert_contains "${OUT2}" "val: u32 = 0x33333333" "list-walk typed node 2"
assert_contains "${OUT2}" "end" "list-walk end marker"
assert_contains "${OUT2}" 'cpp string msvc32 size=10 cap=15 [inline] "SSO-string"' "cpp msvc32 SSO string"
assert_contains "${OUT2}" "cpp vector begin=0x0000000000402480 end=0x000000000040248c cap=0x000000000040248c count=3 elem_size=4" "cpp vector header"
assert_contains "${OUT2}" "elem[0] = 0x00000001" "cpp vector elem 0"
assert_contains "${OUT2}" "elem[2] = 0x00000003" "cpp vector elem 2"
assert_contains "${OUT2}" "wrote 64 bytes to ${TMP}/dump_off.bin" "offline dump report"
assert_not_contains "${OUT2}" "partial dump" "offline dump full read"
python3 - "${TMP}/fixture32.exe" "${TMP}/dump_off.bin" <<'PY'
import sys
exp = open(sys.argv[1], 'rb').read()[0x1400:0x1440]
got = open(sys.argv[2], 'rb').read()
assert got == exp, f"offline dump mismatch: {got[:16].hex()} != {exp[:16].hex()}"
PY
echo "PASS: types, str/ptr/list-walk/cpp, offline dump"

echo "== 4. Offline ELF64 open + strings/funcs/find-string/disas =="
python3 - "${TMP}/mini.elf" <<'PY'
import struct, sys
path = sys.argv[1]
base = 0x400000
# layout: ehdr/phdr @0, .text @ file 0x1000/va 0x401000, .rodata @0x2000/va 0x402000,
# .shstrtab @0x2100, section headers @0x2200
buf = bytearray(0x2400)
shstr = b'\x00.text\x00.rodata\x00.shstrtab\x00'
buf[0x2100:0x2100 + len(shstr)] = shstr
text = bytes([0x55, 0x48, 0x89, 0xe5, 0x5d, 0xc3])
buf[0x1000:0x1000 + len(text)] = text
ro = b'ELFHello\x00'
buf[0x2000:0x2000 + len(ro)] = ro
# ELF64 header
buf[0:4] = b'\x7fELF'
buf[4] = 2  # ELFCLASS64
buf[5] = 1  # little endian
buf[6] = 1  # version
struct.pack_into('<H', buf, 16, 2)      # ET_EXEC
struct.pack_into('<H', buf, 18, 62)     # x86-64
struct.pack_into('<I', buf, 20, 1)
struct.pack_into('<Q', buf, 24, 0x401000)  # e_entry
struct.pack_into('<Q', buf, 32, 64)        # e_phoff
struct.pack_into('<Q', buf, 40, 0x2200)    # e_shoff
struct.pack_into('<H', buf, 52, 64)        # e_ehsize
struct.pack_into('<H', buf, 54, 56)        # e_phentsize
struct.pack_into('<H', buf, 56, 1)         # e_phnum
struct.pack_into('<H', buf, 58, 64)        # e_shentsize
struct.pack_into('<H', buf, 60, 4)         # e_shnum
struct.pack_into('<H', buf, 62, 3)         # e_shstrndx
# PT_LOAD
ph = 64
struct.pack_into('<IIQQQQQQ', buf, ph, 1, 5, 0, base, base, 0x3000, 0x3000, 0x1000)
# section headers: 0 null; 1 .text; 2 .rodata; 3 .shstrtab
sh = 0x2200
# sh_name indices: .text=1, .rodata=7, .shstrtab=15
struct.pack_into('<IIQQQQIIQQ', buf, sh + 64, 1, 1, 6, 0x401000, 0x1000, len(text), 0, 0, 16, 0)
struct.pack_into('<IIQQQQIIQQ', buf, sh + 128, 7, 1, 2, 0x402000, 0x2000, len(ro), 0, 0, 1, 0)
struct.pack_into('<IIQQQQIIQQ', buf, sh + 192, 15, 3, 0, 0, 0x2100, len(shstr), 0, 0, 1, 0)
open(path, 'wb').write(buf)
PY
OUT_ELF="$("${DEFOGGER}" \
    -e "elf load ${TMP}/mini.elf" \
    -e "modules" \
    -e "strings ${TMP}/mini.elf" \
    -e "funcs ${TMP}/mini.elf" \
    -e "find-string ELFHello" \
    -e "disas 0x401000 3")"
assert_contains "${OUT_ELF}" "kind=ELF64" "ELF64 image kind"
assert_contains "${OUT_ELF}" 'va=0x0000000000402000 off=0x0000000000002000 section=.rodata enc=ascii "ELFHello"' "ELF64 strings section/VA"
assert_contains "${OUT_ELF}" "func 0x0000000000401000..0x0000000000401006" "ELF64 funcs prologue+ret end"
assert_contains "${OUT_ELF}" "match va=0x0000000000402000 off=0x0000000000002000 section=.rodata" "ELF64 find-string"
assert_contains "${OUT_ELF}" "push rbp" "ELF64 disas"
echo "PASS: offline ELF64 image support"

echo "== 5. Live target typed x and binary dump =="
nice -n 10 "${SAPPHIRE}" build --target sysv_x64 \
    --map "${TMP}/basic.map" "${ROOT}/tests/defogger/fixtures/cpu/basic.asm" -o "${TMP}/basic"
chmod +x "${TMP}/basic"
GBUF="$(awk '/basic\.g_buf$/{print $1}' "${TMP}/basic.map")"
[[ -n "${GBUF}" ]] || fail "basic.g_buf not found in map"
LIVE="$("${DEFOGGER}" -m "${TMP}/basic.map" \
    -e "run ${TMP}/basic" \
    -e "break add_ten" \
    -e "c" \
    -e "type define Q { lo:u32; hi:u32; }" \
    -e "x Q ${GBUF}" \
    -e "dump ${GBUF} 8 ${TMP}/dump_live.bin" \
    -e "kill")"
assert_contains "${LIVE}" "hit breakpoint 1 at" "live breakpoint hit"
assert_contains "${LIVE}" "0x0000000000401000 Q:" "live typed x header"
assert_contains "${LIVE}" "lo: u32 = 0x55667788" "live typed x lo"
assert_contains "${LIVE}" "hi: u32 = 0x11223344" "live typed x hi"
assert_contains "${LIVE}" "wrote 8 bytes to ${TMP}/dump_live.bin" "live dump report"
python3 - "${TMP}/dump_live.bin" <<'PY'
import sys
got = open(sys.argv[1], 'rb').read()
exp = bytes.fromhex('8877665544332211')
assert got == exp, f"live dump mismatch: {got.hex()} != {exp.hex()}"
PY
echo "PASS: live typed x + binary dump"

echo "== 6. Adversarial regression tests (bounds, cycles, escapes, overflow) =="
python3 - "${TMP}/adv.elf" "${TMP}/bad_shoff.elf" <<'PY'
import struct, sys
adv_path, bad_path = sys.argv[1], sys.argv[2]
base = 0x400000
file_size = 0x4a00
buf = bytearray(file_size)
ascii_s = b'Line1\nLine2\tEnd\0'
u16_str = 'A' * 590 + '\n\t' + '\u00e9' * 8
assert len(u16_str) == 600
u16_bytes = u16_str.encode('utf-16le') + b'\x00\x00'
ro = bytearray(0x2000)
ro[0:len(ascii_s)] = ascii_s
ro[0x100:0x100 + len(u16_bytes)] = u16_bytes
buf[0x2000:0x4000] = ro
data = bytearray(0x1000)
# MSVC64 string header: data ptr @+0, size @+16, cap @+24 (corrupt huge size)
struct.pack_into('<QQQQ', data, 0x100, 0x500000, 0, 0xfffffffffffffff8, 32)
buf[0x4000:0x5000] = data
text = bytes([0x55, 0x48, 0x89, 0xe5, 0x5d, 0xc3])
buf[0x1000:0x1000 + len(text)] = text
shstr = b'\x00.text\x00.rodata\x00.data\x00.shstrtab\x00'
shstr_off = 0x4700
buf[shstr_off:shstr_off + len(shstr)] = shstr
buf[0:4] = b'\x7fELF'
buf[4] = 2
buf[5] = 1
buf[6] = 1
struct.pack_into('<H', buf, 16, 2)
struct.pack_into('<H', buf, 18, 62)
struct.pack_into('<I', buf, 20, 1)
struct.pack_into('<Q', buf, 24, 0x401000)
struct.pack_into('<Q', buf, 32, 64)
struct.pack_into('<Q', buf, 40, 0x4800)
struct.pack_into('<H', buf, 52, 64)
struct.pack_into('<H', buf, 54, 56)
struct.pack_into('<H', buf, 56, 1)
struct.pack_into('<H', buf, 58, 64)
struct.pack_into('<H', buf, 60, 5)
struct.pack_into('<H', buf, 62, 4)
struct.pack_into('<IIQQQQQQ', buf, 64, 1, 5, 0, base, base, file_size, file_size, 0x1000)
sh = 0x4800
struct.pack_into('<IIQQQQIIQQ', buf, sh + 64, 1, 1, 6, 0x401000, 0x1000, len(text), 0, 0, 16, 0)
struct.pack_into('<IIQQQQIIQQ', buf, sh + 128, 7, 1, 2, 0x402000, 0x2000, 0x2000, 0, 0, 1, 0)
struct.pack_into('<IIQQQQIIQQ', buf, sh + 192, 15, 1, 3, 0x404000, 0x4000, 0x1000, 0, 0, 1, 0)
struct.pack_into('<IIQQQQIIQQ', buf, sh + 256, 21, 3, 0, 0, shstr_off, len(shstr), 0, 0, 1, 0)
open(adv_path, 'wb').write(buf)
# Corrupt e_shoff that wraps base+64 to 0 under 64-bit addition.
bad = bytearray(buf)
struct.pack_into('<Q', bad, 40, 0xffffffffffffffc0)
open(bad_path, 'wb').write(bad)
PY

timeout 20 "${DEFOGGER}" \
    -e "open ${TMP}/adv.elf" \
    -e "str 0x402100 utf16" \
    -e "str 0x402000" \
    -e "cpp string 0x404100 msvc64" > "${TMP}/adv.out" 2>&1
ADV_OUT="$(cat "${TMP}/adv.out")"
python3 - "${TMP}/adv.out" <<'PY'
import sys
text = open(sys.argv[1]).read()
lines = text.splitlines()
u16 = [l for l in lines if 'utf16:' in l]
assert len(u16) == 1, u16
body = u16[0].split('utf16: ', 1)[1]
assert body.startswith('"') and body.endswith('"'), body[:40]
inner = body[1:-1]
exp = 'A' * 590 + r'\n\t' + r'\u00e9' * 8
assert inner == exp, f"UTF-16 escaped string mismatch: len={len(inner)} tail={inner[-48:]!r}"
u8 = [l for l in lines if 'utf8:' in l]
assert len(u8) == 1, u8
body8 = u8[0].split('utf8: ', 1)[1]
assert body8 == r'"Line1\nLine2\tEnd"', body8
PY
assert_contains "${ADV_OUT}" 'cpp string msvc64 size=18446744073709551608 cap=32 [heap] "" ... (truncated)' "cpp string corrupt size clamped/truncated"

BAD_OUT="$(timeout 20 "${DEFOGGER}" \
    -e "open ${TMP}/bad_shoff.elf" \
    -e "strings ${TMP}/bad_shoff.elf" 2>&1)"
assert_contains "${BAD_OUT}" "no strings found" "corrupt ELF64 e_shoff rejected cleanly"

CYC_OUT="$(timeout 20 "${DEFOGGER}" \
    -e "type define A { b:A; }" \
    -e "type define Big { arr:u64[2305843009213693952]; }" 2>&1)"
assert_contains "${CYC_OUT}" "error: invalid struct field specification" "cyclic/overflow type rejected"
assert_not_contains "${CYC_OUT}" "defined type A" "self-referential type not defined"
assert_not_contains "${CYC_OUT}" "defined type Big" "overflowing array type not defined"

MUT_OUT="$(timeout 20 "${DEFOGGER}" \
    -e "type define A { x:u32; }" \
    -e "type define B { a:A; }" \
    -e "type define A { b:B; }" 2>&1)"
A_DEFS="$(grep -c '^defined type A ' <<< "${MUT_OUT}" || true)"
[[ "${A_DEFS}" == "1" ]] || fail "mutually cyclic type redefinition accepted (A definitions=${A_DEFS})"
assert_contains "${MUT_OUT}" "error: invalid struct field specification" "mutually cyclic redefinition rejected"

NEST_ARGS=(-e "open ${TMP}/adv.elf")
for i in $(seq 0 66); do
    if [[ "${i}" == "0" ]]; then
        NEST_ARGS+=(-e "type define T0 { x:u32; }")
    else
        prev=$((i - 1))
        NEST_ARGS+=(-e "type define T${i} { a:T${prev}; }")
    fi
done
NEST_OUT="$(timeout 20 "${DEFOGGER}" "${NEST_ARGS[@]}" -e "x T66 0x404100" 2>&1)"
assert_contains "${NEST_OUT}" "<max-depth>" "decode nesting depth guard"

PTR_OUT="$(timeout 20 "${DEFOGGER}" \
    -e "open ${TMP}/fixture32.exe" \
    -e "ptr 0x402500 0x2000000000000000" 2>&1)"
assert_contains "${PTR_OUT}" "0x0000000000402500 -> 0x0000000000402510" "ptr huge depth clamped cleanly"
assert_contains "${PTR_OUT}" "<unmapped>" "ptr huge depth terminates"

LONGDIR="${TMP}/$(python3 -c 'print("d" * 40)')"
mkdir -p "${LONGDIR}"
LONGKTR="${LONGDIR}/$(python3 -c 'print("t" * 60)').ktr"
printf 'KTR1' > "${LONGKTR}"
[[ ${#LONGKTR} -gt 64 ]] || fail "long KTR path fixture too short (${#LONGKTR})"
[[ ${#LONGKTR} -lt 448 ]] || fail "long KTR path fixture too long (${#LONGKTR})"
KTR_OUT="$(timeout 20 "${DEFOGGER}" -e "open ${LONGKTR}" 2>&1)"
assert_contains "${KTR_OUT}" "open: failed to open KTR" "long KTR path delegated to replay open"
assert_not_contains "${KTR_OUT}" "error: failed to load image" "long KTR path not misrouted to binary loader"
echo "PASS: adversarial regression tests"

echo "ALL ANALYSIS/TYPES TESTS PASSED!"
