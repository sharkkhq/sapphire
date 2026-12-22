#!/usr/bin/env bash
# Issue #283: TEST operands, signed Jcc conditions, and flags-only normalization.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_issue283_flags.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

python3 - "$TMP" <<'PY'
import pathlib, sys
out = pathlib.Path(sys.argv[1])
fixtures = {
    "test_mem_reg.bin": "84 00 75 01 C3 C3",
    "test_mem_imm_disp.bin": "F6 40 04 08 75 01 C3 C3",
    "test_mem_abs.bin": "F6 05 34 12 40 00 80 75 01 C3 C3",
    "test_high.bin": "84 E4 75 01 C3 C3",
    "test_rex_low.bin": "40 84 E4 75 01 C3 C3",
    "test_signed.bin": "84 C0 7C 01 C3 C3",
    "test_signext.bin": "48 F7 C0 00 00 00 80 7C 01 C3 C3",
    "test_and_zero.bin": "B8 01 00 00 00 85 C0 75 01 C3 C3",
    "test_imm_zero.bin": "A8 00 75 01 C3 C3",
    "test_stale.bin": "85 C0 83 C1 01 75 01 C3 C3",
    "jcc_flags.bin": "70 00 71 00 78 00 79 00 7A 00 7B 00 C3",
}
for name, encoded in fixtures.items():
    (out / name).write_bytes(bytes.fromhex(encoded))
PY

python3 - "$TMP" "$DEFOGGER" <<'PY'
import json, pathlib, subprocess, sys
root, cli = pathlib.Path(sys.argv[1]), sys.argv[2]

def run(*args):
    return json.loads(subprocess.check_output([cli, *args], text=True))

def disas(name, arch="x64"):
    path = str(root / name)
    return run("disas", "--arch", arch, "--org", "0x401000", path, "0x401000", "32")["instructions"]

def decomp(name, arch="x64"):
    path = str(root / name)
    return subprocess.check_output([cli, "decomp", "--arch", arch, "--org", "0x401000", path, "0x401000"], text=True)

mem_reg = disas("test_mem_reg.bin")
assert mem_reg[0]["text"] == "test byte [rax], al", mem_reg
mem_reg_dec = decomp("test_mem_reg.bin")
assert "unknown" in mem_reg_dec or "unsupported" in mem_reg_dec, mem_reg_dec
assert "test(" not in mem_reg_dec and "test al" not in mem_reg_dec, mem_reg_dec

mem_disp = disas("test_mem_imm_disp.bin")
assert mem_disp[0]["text"] == "test byte [rax+0x4], 0x8", mem_disp
assert mem_disp[0]["len"] == 4, mem_disp

mem_abs = disas("test_mem_abs.bin")
assert mem_abs[0]["text"].startswith("test byte [") and mem_abs[0]["text"].endswith("], 0x80"), mem_abs
assert mem_abs[0]["len"] == 7, mem_abs

assert disas("test_high.bin")[0]["text"] == "test ah, ah", disas("test_high.bin")
assert disas("test_rex_low.bin")[0]["text"] == "test spl, spl", disas("test_rex_low.bin")

signed = decomp("test_signed.bin")
assert "(i8)ret0 < 0" in signed and "(u8)ret0 < 0" not in signed, signed

signext = decomp("test_signext.bin")
assert "(i64)(ret0 & 0x80000000) < 0" in signext, signext

for name in ("test_and_zero.bin", "test_imm_zero.bin"):
    text = decomp(name)
    assert " != 0" in text or " == 0" in text, text
    assert "v_" not in text, text

stale = decomp("test_stale.bin")
assert "unknown_cond_" in stale or "cond_" in stale or "cf" in stale, stale
assert "if ((u32)ret0 != 0)" not in stale and "if ((u32)ret0 == 0)" not in stale, stale

predicates = disas("jcc_flags.bin")
assert [x["text"].split()[0] for x in predicates[:-1]] == ["jo", "jno", "js", "jns", "jp", "jnp"], predicates
PY

echo "ALL ISSUE #283 TEST/FLAGS TESTS PASSED!"
