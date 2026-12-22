#!/usr/bin/env bash
# tests/defogger/test_issue283_address.sh — Issue #283 follow-up regressions:
# i386 near rel16 branches, LDS/LES vs VEX, x87 addressing/REX.B/mnemonics/state
# widths and store decomp, RIP/EIP addressing with final length + 32-bit truncation,
# FS/GS moffs xref suppression, i386 INC/DEC imm=1, and ModRM store operands.
# Synthetic fixtures only; boundaries cross-checked against GNU objdump.
# Not registered in tools/run_suites.py by design; run directly.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_issue283_addr.XXXXXX)"
trap 'rm -rf "${TMP}"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/main.asm" -o "${TMP}/defogger"
    chmod +x "${TMP}/defogger"
    DEFOGGER="${TMP}/defogger"
fi
command -v objdump >/dev/null 2>&1 || fail "objdump oracle unavailable"

echo "== 1. Synthesize raw 32/64-bit + PE32 address fixtures =="
python3 - "${TMP}" <<'PY'
import struct, sys
out = sys.argv[1]
files = {
    "call66.bin": "66 E8 02 00 90 90 C3",
    "jmp66.bin": "66 E9 02 00 90 90 C3",
    "jcc66.bin": "66 0F 85 02 00 90 90 C3",
    "lds.bin": "C5 00 C4 00 C3",
    "x87idx.bin": "D9 04 8D 34 12 40 00 C3",
    "testrip.bin": "F6 05 10 00 00 00 80 C3",
    "abs32x64.bin": "67 8B 04 25 00 00 00 80 C3",
    "eip32x64.bin": "67 8B 05 10 00 00 00 C3",
    "movrip64.bin": "8B 05 10 00 00 00 C3",
    "fs_moffs32.bin": "64 A1 34 12 40 00 C3",
    "gs_moffs32.bin": "65 A1 34 12 40 00 C3",
    "fs_moffs64.bin": "64 A1 34 12 40 00 00 00 00 00 C3",
    "fstp.bin": "DD 1D 34 12 40 00 C3",
    "fldesp.bin": "D9 44 24 08 C3",
    "fldrex.bin": "41 D9 00 C3",
    "fiadd.bin": "DA 00 DA 08 DA 10 DA 18 DA 20 DA 28 DA 30 DA 38 "
                 "DE 00 DE 08 DE 10 DE 18 DE 20 DE 28 DE 30 DE 38 C3",
    "state66.bin": "66 DD 20 66 D9 20 C3",
    "state_no66.bin": "DD 20 D9 20 C3",
    "incdec.bin": "40 48 C3",
    "store89_32.bin": "89 0D 34 12 40 00 C3",
    "store89_64.bin": "48 89 05 10 00 00 00 C3",
}
for name, hx in files.items():
    open(out + "/" + name, "wb").write(bytes.fromhex(hx))

# PE32: .text has indexed x87 (must not xref), FS moffs (must not xref),
# and an absolute ModRM store (must produce a concrete data xref).
code = bytes.fromhex(
    "D9 04 8D 00 20 40 00 "   # 0x401000 fld dword [ecx*4+0x402000]
    "64 A1 00 20 40 00 "      # 0x401007 mov eax, fs:[0x402000]
    "89 0D 00 20 40 00 "      # 0x40100d str [0x402000], ecx
    "C3"                      # 0x401013 ret
)
sections = [
    (b".text\x00\x00\x00", 0x1000, 0x1000, 0x200, 0x400, 0x60000020),
    (b".data\x00\x00\x00", 0x2000, 0x1000, 0x200, 0x600, 0xC0000040),
]
image_base = 0x400000
opt_size = 224
e_lfanew = 0x80
file_size = 0x800
buf = bytearray(file_size)
buf[0:2] = b"MZ"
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
struct.pack_into("<I", buf, opt + 56, 0x3000)
struct.pack_into("<I", buf, opt + 60, 0x400)
sec_off = opt + opt_size
for i, (name, rva, vsz, rawsz, rawptr, flags) in enumerate(sections):
    off = sec_off + i * 40
    buf[off:off + 8] = name
    struct.pack_into("<IIII", buf, off + 8, vsz, rva, rawsz, rawptr)
    struct.pack_into("<I", buf, off + 36, flags)
buf[0x400:0x400 + len(code)] = code
buf[0x600:0x608] = bytes([0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88])
open(out + "/issue283_addr_pe32.dll", "wb").write(buf)
PY

echo "== 2. Decode boundaries, address facts, x87 semantics, and decomp =="
python3 - "${TMP}" "${DEFOGGER}" <<'PY'
import json, re, subprocess, sys
tmp, wb = sys.argv[1], sys.argv[2]

def run(*args):
    return json.loads(subprocess.check_output([wb, *args], text=True))

def disas(name, arch, org, va, count):
    return run("disas", "--arch", arch, "--org", hex(org), tmp + "/" + name, hex(va), str(count))["instructions"]

def decomp(name, arch, org, va):
    return subprocess.check_output(
        [wb, "decomp", "--arch", arch, "--org", hex(org), tmp + "/" + name, hex(va)], text=True
    )

def oracle(arch, name, org):
    p = subprocess.check_output(
        ["objdump", "-D", "-b", "binary", "-m", arch, "-M", "intel", f"--adjust-vma={hex(org)}", tmp + "/" + name],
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

def oracle_target(text):
    m = re.search(r"#\s*0x([0-9a-f]+)", text)
    if m:
        return int(m.group(1), 16)
    return None

# --- i386 near rel16: 66 E8 / 66 E9 / 66 0F 85 ---
for name, exp_len, exp_target, exp_cf in (
    ("call66.bin", 4, 0x1006, 3),
    ("jmp66.bin", 4, 0x1006, 1),
    ("jcc66.bin", 5, 0x1007, 2),
):
    od = oracle("i386", name, 0x401000)
    dis = disas(name, "x86_32", 0x401000, 0x401000, 4)
    assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od[:4]], (name, dis, od)
    assert dis[0]["len"] == exp_len and dis[0]["cf"] == exp_cf, dis[0]
    assert int(dis[0]["target"], 16) == exp_target == int(od[0][2].split()[-1], 16), (name, dis[0], od[0])
    assert dis[1]["text"] == "nop" and dis[2]["text"] == "nop" and dis[3]["text"] == "ret", dis

# --- i386 C5/C4 are LDS/LES, not VEX ---
lds = disas("lds.bin", "x86_32", 0x401000, 0x401000, 3)
assert [(int(x["va"], 16), x["len"]) for x in lds] == [(0x401000, 2), (0x401002, 2), (0x401004, 1)], lds
assert lds[0]["text"] == "lds eax, [eax]" and lds[1]["text"] == "les eax, [eax]", lds
assert [x["text"] for x in lds] == ["lds eax, [eax]", "les eax, [eax]", "ret"], lds

# --- indexed x87: ecx*4+disp, not an absolute target/xref ---
for arch_name, od_arch, regname in (("x86_32", "i386", "ecx"), ("x64", "i386:x86-64", "rcx")):
    od = oracle(od_arch, "x87idx.bin", 0x401000)
    dis = disas("x87idx.bin", arch_name, 0x401000, 0x401000, 2)
    assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od], (arch_name, dis, od)
    assert dis[0]["len"] == 7 and dis[0]["cf"] == 0, dis[0]
    assert "target" not in dis[0], dis[0]
    assert f"fld dword [{regname}*4+0x401234]" == dis[0]["text"], dis[0]

# --- x64 RIP-relative target includes trailing imm8 ---
od = oracle("i386:x86-64", "testrip.bin", 0x401000)
dis = disas("testrip.bin", "x64", 0x401000, 0x401000, 2)
assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od], (dis, od)
ot = oracle_target(od[0][2])
assert ot == 0x401017 and dis[0]["len"] == 7, (ot, dis[0])
assert int(dis[0]["target"], 16) == ot, dis[0]
assert dis[0]["text"] == "test byte [0x401017], 0x80", dis[0]

# --- x64 address-size override: zero-extended abs32 SIB + EIP-relative 32-bit truncation ---
od = oracle("i386:x86-64", "abs32x64.bin", 0x401000)
dis = disas("abs32x64.bin", "x64", 0x401000, 0x401000, 2)
assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od], (dis, od)
assert dis[0]["len"] == 8 and int(dis[0]["target"], 16) == 0x80000000, dis[0]
assert "[0x80000000]" in dis[0]["text"], dis[0]

od = oracle("i386:x86-64", "eip32x64.bin", 0x401000)
dis = disas("eip32x64.bin", "x64", 0x401000, 0x401000, 2)
assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od], (dis, od)
assert int(dis[0]["target"], 16) == oracle_target(od[0][2]) == 0x401017, (dis[0], od[0])
# Same bytes at a non-zero high 32 bits: EIP+disp wraps/truncates to 32 bits.
dis_hi = disas("eip32x64.bin", "x64", 0xfffffff8, 0xfffffff8, 2)
assert dis_hi[0]["len"] == 7 and int(dis_hi[0]["target"], 16) == 0xf, dis_hi[0]
assert disas("movrip64.bin", "x64", 0x401000, 0x401000, 2)[0]["len"] == 6

# --- FS/GS moffs suppress concrete targets ---
for name, arch_name, org, exp_len in (
    ("fs_moffs32.bin", "x86_32", 0x401000, 6),
    ("gs_moffs32.bin", "x86_32", 0x401000, 6),
    ("fs_moffs64.bin", "x64", 0x401000, 10),
):
    dis = disas(name, arch_name, org, org, 2)
    assert dis[0]["len"] == exp_len and dis[0]["cf"] == 0, dis[0]
    assert "target" not in dis[0], dis[0]
    seg = "fs" if name.startswith("fs") else "gs"
    assert f"{seg}:[0x401234]" in dis[0]["text"], dis[0]
    assert dis[1]["text"] == "ret", dis[1]

# --- x87 FSTP store decomp: no fabricated stored value ---
for arch_name, org in (("x86_32", 0x401000), ("x64", 0x401000)):
    dis = disas("fstp.bin", arch_name, org, org, 2)
    assert dis[0]["len"] == 6 and dis[0]["cf"] == 0, dis[0]
    assert "fstp qword [" in dis[0]["text"], dis[0]
    dec = decomp("fstp.bin", arch_name, org, org)
    assert "unsupported;" in dec, (arch_name, dec)
    assert "=" not in dec, (arch_name, dec)

# --- x87 dynamic addressing (base+disp, REX.B) + integer op mnemonics ---
assert disas("fldesp.bin", "x86_32", 0x401000, 0x401000, 2)[0]["text"] == "fld dword [esp+0x8]"
assert disas("fldesp.bin", "x64", 0x401000, 0x401000, 2)[0]["text"] == "fld dword [rsp+0x8]"
fldr = disas("fldrex.bin", "x64", 0x401000, 0x401000, 2)
assert fldr[0]["len"] == 3 and fldr[0]["text"] == "fld dword [r8]" and "target" not in fldr[0], fldr[0]

fi = disas("fiadd.bin", "x86_32", 0x401000, 0x401000, 17)
ops = ["fiadd", "fimul", "ficom", "ficomp", "fisub", "fisubr", "fidiv", "fidivr"]
assert [x["text"] for x in fi[:8]] == [f"{op} dword [eax]" for op in ops], fi
assert [x["text"] for x in fi[8:16]] == [f"{op} word [eax]" for op in ops], fi
assert all("fadd" not in x["text"] for x in fi), fi

# --- x87 state widths under 66 prefix: 94/14 bytes (vs 108/28 default) ---
dec66 = decomp("state66.bin", "x86_32", 0x401000, 0x401000)
assert "u752*" in dec66 and "u112*" in dec66, dec66
assert "u864*" not in dec66 and "u224*" not in dec66, dec66
dec_no66 = decomp("state_no66.bin", "x86_32", 0x401000, 0x401000)
assert "u864*" in dec_no66 and "u224*" in dec_no66, dec_no66

# --- i386 INC/DEC require immediate 1 ---
od = oracle("i386", "incdec.bin", 0x401000)
dis = disas("incdec.bin", "x86_32", 0x401000, 0x401000, 3)
assert [(int(x["va"], 16), x["len"]) for x in dis] == [(a, l) for a, l, _ in od], (dis, od)
assert [x["len"] for x in dis] == [1, 1, 1], dis
assert "0x1" in dis[0]["text"] and "0x1" in dis[1]["text"], dis
decinc = decomp("incdec.bin", "x86_32", 0x401000, 0x401000)
assert "+ 0x1" in decinc and "- 0x1" in decinc, decinc

# --- ModRM stores: destination address and source register distinguished ---
s32 = disas("store89_32.bin", "x86_32", 0x401000, 0x401000, 2)
assert s32[0]["len"] == 6 and int(s32[0]["target"], 16) == 0x401234, s32[0]
assert s32[0]["text"] == "str [0x401234], ecx", s32[0]
assert "ecx+" not in s32[0]["text"] and "ecx+0x401234" not in s32[0]["text"], s32[0]

os64 = oracle("i386:x86-64", "store89_64.bin", 0x401000)
s64 = disas("store89_64.bin", "x64", 0x401000, 0x401000, 2)
assert [(int(x["va"], 16), x["len"]) for x in s64] == [(a, l) for a, l, _ in os64], (s64, os64)
assert int(s64[0]["target"], 16) == oracle_target(os64[0][2]) == 0x401017, (s64[0], os64[0])
assert s64[0]["text"] == "str [0x401017], rax", s64[0]

# --- PE32 xrefs: indexed x87 and FS moffs do not create false xrefs; store does ---
pe = tmp + "/issue283_addr_pe32.dll"
info = run("info", pe, "summary")
assert info["format"] == "PE32" and info["arch"] == "x86_32", info
dis = run("disas", pe, "0x401000", "4")["instructions"]
assert [(int(x["va"], 16), x["len"]) for x in dis] == [
    (0x401000, 7), (0x401007, 6), (0x40100d, 6), (0x401013, 1)
], dis
assert "target" not in dis[0] and "ecx*4" in dis[0]["text"], dis[0]
assert "target" not in dis[1] and "fs:[0x402000]" in dis[1]["text"], dis[1]
assert int(dis[2]["target"], 16) == 0x402000 and "[0x402000], ecx" in dis[2]["text"], dis[2]

xs = run("xrefs", pe, "0x402000")["xrefs"]
assert len(xs) == 1, xs
assert int(xs[0]["from"], 16) == 0x40100d and int(xs[0]["to"], 16) == 0x402000 and xs[0]["kind"] == "data", xs
PY

echo "ALL ISSUE #283 ADDRESS/X87/BOUNDARY REGRESSION TESTS PASSED!"
