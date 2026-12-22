#!/usr/bin/env bash
# tests/defogger/test_issue283.sh — Issue #283 synthetic fixtures:
#   i386 PE32 decode/address mode, absolute moffs/ModRM loads, x87 data
#   references, known-length unsupported vs unknown-length fallback, and
#   TEST width/condition preservation through lifting and decomp rendering.
# Independent oracle: GNU objdump on the same synthetic byte buffers.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_issue283.XXXXXX)"
trap 'rm -rf "${TMP}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/main.asm" -o "${TMP}/defogger"
    chmod +x "${TMP}/defogger"
    DEFOGGER="${TMP}/defogger"
fi
command -v objdump >/dev/null 2>&1 || fail "objdump oracle unavailable"

echo "== 1. Synthesize original PE32 + raw 32/64-bit fixtures =="
python3 - "${TMP}" <<'PY'
import struct, sys
out = sys.argv[1]

code = bytes.fromhex(
    "A1 7C 5A D1 00 "          # 401000 mov eax, [0xd15a7c]
    "8B 0D 80 5A D1 00 "       # 401005 mov ecx, [0xd15a80]
    "D9 05 94 5C E7 00 "       # 40100b fld dword [0xe75c94]
    "DA E9 "                    # 401011 fucompp
    "DF E0 "                    # 401013 fnstsw ax
    "84 C0 "                    # 401015 test al, al
    "75 F6 "                    # 401017 jne 0x40100f (oracle-confirmed target)
    "C3"                        # 401019 ret
)
assert len(code) == 26

# PE32: .text at RVA 0x1000, .data at RVA 0x915000 (= VA 0xd15000),
# .data2 at RVA 0xa75000 (= VA 0xe75000) so absolute addresses map to
# non-printable bytes and remain XREF_DATA, not string references.
sections = [
    (b".text\x00\x00\x00", 0x1000, 0x1000, len(code), 0x400),
    (b".data\x00\x00\x00", 0x915000, 0x1000, 0x1000, 0x500),
    (b".data2\x00\x00", 0xa75000, 0x1000, 0x1000, 0x1500),
]
image_base = 0x400000
opt_size = 224
file_size = 0x1500 + 0x1000
buf = bytearray(file_size)
buf[0:2] = b"MZ"
e_lfanew = 0x80
struct.pack_into("<I", buf, 0x3c, e_lfanew)
buf[e_lfanew:e_lfanew + 4] = b"PE\0\0"
coff = e_lfanew + 4
struct.pack_into("<HHIIIHH", buf, coff, 0x14c, len(sections), 0, 0, 0, opt_size, 0x102)
opt = coff + 20
struct.pack_into("<H", buf, opt, 0x10b)
struct.pack_into("<I", buf, opt + 16, 0x1000)
struct.pack_into("<I", buf, opt + 28, image_base)
struct.pack_into("<I", buf, opt + 32, 0x1000)
struct.pack_into("<I", buf, opt + 36, 0x200)
struct.pack_into("<I", buf, opt + 56, 0xa76000)
struct.pack_into("<I", buf, opt + 60, 0x400)
sec_off = opt + opt_size
for i, (name, rva, vsz, rawsz, rawptr) in enumerate(sections):
    off = sec_off + i * 40
    buf[off:off + 8] = name
    struct.pack_into("<IIII", buf, off + 8, vsz, rva, rawsz, rawptr)
    struct.pack_into("<I", buf, off + 36, 0x60000020 if i == 0 else 0x40000040)
buf[0x400:0x400 + len(code)] = code
for va in (0xd15a7c, 0xd15a80, 0xe75c94):
    rva = va - image_base
    for (_, srva, _, rawsz, rawptr) in sections:
        if srva <= rva < srva + rawsz:
            off = rawptr + (rva - srva)
            buf[off:off + 4] = bytes([0x00, 0x01, 0x02, 0x03])
            break
open(out + "/issue283_pe32.dll", "wb").write(buf)

open(out + "/issue283_addressing.bin", "wb").write(bytes.fromhex("8B 0D 80 5A D1 00"))
open(out + "/issue283_moffs32.bin", "wb").write(bytes.fromhex("A1 7C 5A D1 00 C3"))
open(out + "/issue283_moffs64.bin", "wb").write(bytes.fromhex("A1 7C 5A D1 00 00 00 00 00 C3"))
open(out + "/issue283_moffs64_trunc.bin", "wb").write(bytes.fromhex("A1 7C 5A D1 00"))
open(out + "/issue283_x87.bin", "wb").write(bytes.fromhex("D9 05 94 5C E7 00 DA E9 DF E0 84 C0 75 F6 C3"))
open(out + "/issue283_branch.bin", "wb").write(bytes.fromhex("90 90 90 90 90 90 84 C0 75 F6 C3"))
open(out + "/issue283_known.bin", "wb").write(bytes.fromhex("D9 E8 C3"))
open(out + "/issue283_unknown.bin", "wb").write(bytes.fromhex("06 C3"))
PY

echo "== 2. Same addressing bytes under explicit 32- and 64-bit modes + objdump oracle =="
python3 - "${TMP}" "${DEFOGGER}" <<'PY'
import json, re, subprocess, sys
tmp, wb = sys.argv[1], sys.argv[2]

def run(*args):
    return json.loads(subprocess.check_output([wb, *args], text=True))

def objdump(arch, path, org):
    p = subprocess.check_output(
        ["objdump", "-D", "-b", "binary", "-m", arch, "-M", "intel", f"--adjust-vma={hex(org)}", path],
        text=True,
    )
    out = []
    for line in p.splitlines():
        m = re.match(r"^\s*([0-9a-f]+):\s+((?:[0-9a-f]{2}\s+)+)\s*(.*)$", line)
        if m:
            bs = m.group(2).split()
            txt = m.group(3).strip()
            if txt == "" and out:
                a, ln, ot = out[-1]
                out[-1] = (a, ln + len(bs), ot)
            else:
                out.append((int(m.group(1), 16), len(bs), txt))
    return out

# 8B 0D 80 5A D1 00 at VA 0x786775: absolute in i386, RIP-relative in x86-64.
path = tmp + "/issue283_addressing.bin"
o32 = objdump("i386", path, 0x786775)
o64 = objdump("i386:x86-64", path, 0x786775)
assert o32[0][0] == 0x786775 and o32[0][1] == 6 and "0xd15a80" in o32[0][2], o32
assert o64[0][0] == 0x786775 and o64[0][1] == 6 and "# 0x149c1fb" in o64[0][2], o64
d32 = run("disas", "--arch", "x86_32", "--org", "0x786775", path, "0x786775", "1")
d64 = run("disas", "--arch", "x64", "--org", "0x786775", path, "0x786775", "1")
i32, i64 = d32["instructions"][0], d64["instructions"][0]
assert d32["arch"] == "x86_32" and d64["arch"] == "x86_64"
assert (int(i32["va"], 16), i32["len"], int(i32["target"], 16)) == (0x786775, 6, 0xd15a80), i32
assert (int(i64["va"], 16), i64["len"], int(i64["target"], 16)) == (0x786775, 6, 0x149c1fb), i64
assert "ecx" in i32["text"] and "[0xd15a80]" in i32["text"], i32
assert "[0x149c1fb]" in i64["text"], i64

# A1 moffs: 5-byte absolute in i386 vs 9-byte moffs64 in x86-64.
p32 = tmp + "/issue283_moffs32.bin"
p64 = tmp + "/issue283_moffs64.bin"
o32 = objdump("i386", p32, 0x401000)
o64 = objdump("i386:x86-64", p64, 0x401000)
assert o32[0][1] == 5 and "0xd15a7c" in o32[0][2], o32
assert o64[0][1] == 9 and "0xd15a7c" in o64[0][2], o64
d32 = run("disas", "--arch", "x86_32", "--org", "0x401000", p32, "0x401000", "2")["instructions"]
d64 = run("disas", "--arch", "x64", "--org", "0x401000", p64, "0x401000", "2")["instructions"]
assert [(int(x["va"], 16), x["len"]) for x in d32] == [(0x401000, 5), (0x401005, 1)], d32
assert [(int(x["va"], 16), x["len"]) for x in d64] == [(0x401000, 9), (0x401009, 1)], d64
assert int(d32[0]["target"], 16) == 0xd15a7c and int(d64[0]["target"], 16) == 0xd15a7c
assert d32[0]["text"].startswith("mov eax, [0xd15a7c]"), d32[0]
assert d64[0]["text"].startswith("mov eax, [0xd15a7c]"), d64[0]

# 64-bit truncation of the 5-byte moffs vector must not fabricate branches.
trunc = run("disas", "--arch", "x64", "--org", "0x401000", tmp + "/issue283_moffs64_trunc.bin", "0x401000", "8")["instructions"]
assert len(trunc) == 1 and trunc[0]["len"] == 5 and trunc[0]["cf"] == 0 and "target" not in trunc[0], trunc

# x87 + TEST vector: exact lengths/starts/targets vs objdump in both modes.
x87 = tmp + "/issue283_x87.bin"
for arch_name, od_arch, org, exp_fld in (
    ("x86_32", "i386", 0x401000, 0xe75c94),
    ("x64", "i386:x86-64", 0x401000, None),
):
    od = objdump(od_arch, x87, org)
    dis = run("disas", "--arch", arch_name, "--org", hex(org), x87, hex(org), str(len(od)))["instructions"]
    assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od], (arch_name, dis, od)
    assert len(dis) == 6, (arch_name, dis)
    if exp_fld is not None:
        assert int(dis[0]["target"], 16) == exp_fld, dis[0]
    else:
        m = re.search(r"# 0x([0-9a-f]+)", od[0][2])
        assert m and int(dis[0]["target"], 16) == int(m.group(1), 16), (dis[0], od[0])
    assert dis[1]["text"] == "fucompp" and dis[1]["len"] == 2 and dis[1]["cf"] == 0, dis[1]
    assert dis[2]["text"] == "fnstsw ax" and dis[2]["len"] == 2 and dis[2]["cf"] == 0, dis[2]
    assert dis[3]["text"] == "test al, al" and dis[3]["len"] == 2 and dis[3]["cf"] == 0, dis[3]
    assert dis[4]["cf"] == 2, dis[4]
    # jne target must equal oracle target.
    m = re.search(r"jne\s+0x([0-9a-f]+)", od[4][2])
    assert m and int(dis[4]["target"], 16) == int(m.group(1), 16), (arch_name, dis[4], od[4])
PY

echo "== 3. PE32 CLI: boundaries, absolute/x87 data xrefs, CFG without phantom edges =="
python3 - "${TMP}" "${DEFOGGER}" <<'PY'
import json, subprocess, sys
tmp, wb = sys.argv[1], sys.argv[2]
pe = tmp + "/issue283_pe32.dll"

def run(*args):
    return json.loads(subprocess.check_output([wb, *args], text=True))

info = run("info", pe, "summary")
assert info["format"] == "PE32" and info["arch"] == "x86_32" and info["bits"] == 32, info
dis = run("disas", pe, "0x401000", "8")
ins = dis["instructions"]
exp = [
    (0x401000, 5, "mov eax, [0xd15a7c]", None, 0xd15a7c),
    (0x401005, 6, "mov ecx, [0xd15a80]", None, 0xd15a80),
    (0x40100b, 6, "fld dword [0xe75c94]", None, 0xe75c94),
    (0x401011, 2, "fucompp", None, None),
    (0x401013, 2, "fnstsw ax", None, None),
    (0x401015, 2, "test al, al", None, None),
    (0x401017, 2, None, 2, None),
    (0x401019, 1, "ret", 6, None),
]
assert len(ins) == len(exp), ins
for got, (va, ln, text, cf, tgt) in zip(ins, exp):
    assert int(got["va"], 16) == va and got["len"] == ln, (got, va, ln)
    if text is not None:
        assert got["text"] == text, (got, text)
    if cf is not None:
        assert got["cf"] == cf, (got, cf)
    if tgt is not None:
        assert int(got["target"], 16) == tgt, (got, tgt)
assert int(ins[6]["target"], 16) == 0x40100f, ins[6]

for target, frm in ((0xd15a7c, 0x401000), (0xd15a80, 0x401005), (0xe75c94, 0x40100b)):
    xs = run("xrefs", pe, hex(target))["xrefs"]
    assert any(int(x["from"], 16) == frm and int(x["to"], 16) == target and x["kind"] == "data" for x in xs), (hex(target), xs)

cfg = run("cfg", pe, "0x401000")
blocks = cfg["blocks"]
assert [(int(b["start"], 16), int(b["end"], 16), b["insns"]) for b in blocks] == [
    (0x401000, 0x401019, 7),
    (0x401019, 0x40101a, 1),
], cfg
assert blocks[0]["succ0"] == -1 and blocks[0]["succ1"] == 1 and blocks[0]["loop_hdr"] is False, blocks[0]
assert blocks[1]["succ0"] == -1 and blocks[1]["succ1"] == -1, blocks[1]
# No phantom jump/branch instruction exists in the x87/TEST decode.
assert all(ins[i]["cf"] == 0 for i in (0, 1, 2, 3, 4, 5)), ins
assert ins[6]["cf"] == 2 and ins[7]["cf"] == 6, ins
dec = subprocess.check_output([wb, "decomp", pe, "0x401000"], text=True)
assert "ret0 = *(u32*)(0xd15a7c)" in dec, dec
assert "*(u32*)(0xe75c94)" in dec, dec
assert "unsupported;" in dec, dec
assert "if ((u8)ret0 != 0) goto bb_0x40100f;" in dec, dec
assert "0xffffffff" not in dec and "cond_" not in dec, dec
PY

echo "== 4. TEST/TEST-JCC CFG edge, width, condition, known-vs-unknown length =="
python3 - "${TMP}" "${DEFOGGER}" <<'PY'
import json, subprocess, sys
tmp, wb = sys.argv[1], sys.argv[2]

def run(*args):
    return json.loads(subprocess.check_output([wb, *args], text=True))

# Branch target (0x401000) is a real instruction boundary: loop edge must exist.
br = tmp + "/issue283_branch.bin"
dis = run("disas", "--arch", "x86_32", "--org", "0x401000", br, "0x401000", "9")["instructions"]
assert [(int(x["va"], 16), x["len"]) for x in dis] == [
    (0x401000, 1), (0x401001, 1), (0x401002, 1), (0x401003, 1), (0x401004, 1), (0x401005, 1),
    (0x401006, 2), (0x401008, 2), (0x40100a, 1),
], dis
assert dis[6]["text"] == "test al, al", dis[6]
assert dis[7]["cf"] == 2 and int(dis[7]["target"], 16) == 0x401000, dis[7]
cfg = run("cfg", "--arch", "x86_32", "--org", "0x401000", br, "0x401000")
blocks = cfg["blocks"]
assert [(int(b["start"], 16), int(b["end"], 16)) for b in blocks] == [
    (0x401000, 0x40100a), (0x40100a, 0x40100b)
], cfg
assert blocks[0]["succ0"] == 0 and blocks[0]["succ1"] == 1 and blocks[0]["loop_hdr"] is True, blocks[0]
dec = subprocess.check_output([wb, "decomp", "--arch", "x86_32", "--org", "0x401000", br, "0x401000"], text=True)
assert "(u8)ret0 != 0" in dec, dec

# Known-length unsupported x87 (D9 E8 fld1): full 2-byte length, no CF, distinct from unknown byte.
known = run("disas", "--arch", "x86_32", "--org", "0x401000", tmp + "/issue283_known.bin", "0x401000", "2")["instructions"]
assert [(int(x["va"], 16), x["len"]) for x in known] == [(0x401000, 2), (0x401002, 1)], known
assert known[0]["text"] == "unsupported" and known[0]["cf"] == 0, known[0]
assert known[1]["text"] == "ret", known[1]
unknown = run("disas", "--arch", "x86_32", "--org", "0x401000", tmp + "/issue283_unknown.bin", "0x401000", "2")["instructions"]
assert [(int(x["va"], 16), x["len"]) for x in unknown] == [(0x401000, 1), (0x401001, 1)], unknown
assert unknown[0]["text"] == "unk" and unknown[0]["cf"] == 0, unknown[0]
assert unknown[1]["text"] == "ret", unknown[1]

info = run("info", "--arch", "x86_32", "--org", "0x401000", tmp + "/issue283_moffs32.bin", "summary")
assert info["format"] == "RAW" and info["arch"] == "x86_32" and info["bits"] == 32, info
PY

echo "ALL ISSUE #283 PORTABLE I386 DECODE/FIXTURE TESTS PASSED!"
