#!/usr/bin/env bash
# tests/test_semantic_cli.sh — Verification & adversarial tests for semantically constrained Sapphire CLI:
#   Milestone 1: --only scoping (incl. typo fail-closed), --std-pin/--pin, --base-dir with stdin '-',
#                structured JSON clobber provenance (cause_file/line/symbol, actual_clobbers, peak_stack, stack_net),
#                and structured JSON assembly error metadata (error_file/line/message).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/semantic_cli.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

echo "=== 1. --only scoping (bare, comma, repeatable, qualified, fail-closed on typo) ==="
J_ONLY="$("$KY" check --target sysv_x64,aapcs64 --only put,get --contracts --check-unemitted --std-pin --json "$ROOT/std/ds/hashmap.hydro")"
python3 - "$J_ONLY" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
for r in d["results"]:
    assert r["ok"] is True and r["summary"]["proven"] == 2 and r["summary"]["violated"] == 0, r
    syms = sorted(c["symbol"] for c in r["contracts"])
    assert syms == ["get", "put"], syms
    for c in r["contracts"]:
        assert "actual_clobbers" in c and isinstance(c["peak_stack"], int) and c["stack_net"] == 0, c
PY
ok

# Qualified mod.sym match + repeatable --only
J_QUAL="$("$KY" check --target sysv_x64 --only hashmap.init --only hashmap.clear --contracts --check-unemitted --json "$ROOT/std/ds/hashmap.hydro")"
python3 - "$J_QUAL" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and d["summary"]["proven"] == 2, d
assert sorted(c["symbol"] for c in d["contracts"]) == ["clear", "init"], d
PY
ok

# Fail-closed when --only matches zero contracts (prevents silent false pass on typo)
set +e
J_TYPO="$("$KY" check --target sysv_x64 --only nonexistent_fn --check-unemitted --json "$ROOT/std/ds/hashmap.hydro")"
RC_TYPO=$?
set -e
[ "$RC_TYPO" -ne 0 ] || fail "--only with nonexistent symbol must exit non-zero"
python3 - "$J_TYPO" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and d["summary"]["proven"] == 0, d
assert any(f["rule"] == "only-no-match" for f in d["findings"]), d
PY
ok

echo "=== 2. --std-pin & --pin standalone library verification ==="
cat > "$TMP/uses_pin.asm" <<'EOF'
region text
contract get_ctx
	inputs    myctx
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end
get_ctx:
	do
		let r0 @ abi.ret0
		r0 = myctx
		ret
	end
end
EOF
J_PIN="$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --pin myctx --contracts --json "$TMP/uses_pin.asm")"
python3 - "$J_PIN" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
assert all(r["summary"]["proven"] == 1 for r in d["results"]), d
PY
ok

echo "=== 3. --base-dir with stdin '-' relative imports ==="
mkdir -p "$TMP/relproj"
cat > "$TMP/relproj/helper.asm" <<'EOF'
VAL = 42
EOF
J_BDIR="$(printf 'import "helper.asm" as h\nregion text\ncontract f\n\tinputs none\n\toutputs abi.ret0\n\tclobbers none\n\tstack_max 0\n\tstack_net 0\nend\nf:\n\tdo\n\t\tlet r0 @ abi.ret0\n\t\tr0 = h.VAL\n\t\tret\n\tend\nend\nemit text\n' \
	| "$KY" check --target sysv_x64,aapcs64 --base-dir "$TMP/relproj" --contracts --json -)"
python3 - "$J_BDIR" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
assert all(r["summary"]["proven"] == 1 for r in d["results"]), d
PY
ok

echo "=== 4. Structured JSON clobber-origin provenance & actual stats on violation ==="
cat > "$TMP/clob_prov.asm" <<'EOF'
region text
contract clobberer
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract caller_bug
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 64
	stack_net 0
end
clobberer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a1 = 99
		r0 := a0
		ret
	end
caller_bug:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke clobberer
			r0 += a1
		end
		ret
	end
end
emit text
EOF
set +e
J_CLOB="$("$KY" check --target sysv_x64,aapcs64 --only caller_bug --json "$TMP/clob_prov.asm")"
RC_CLOB=$?
set -e
[ "$RC_CLOB" -ne 0 ] || fail "clobber violation must exit non-zero"
python3 - "$J_CLOB" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and len(d["results"]) == 2, d
for r in d["results"]:
    assert r["ok"] is False and r["summary"]["violated"] == 1, r
    c = r["contracts"][0]
    assert c["status"] == "violated" and c["symbol"] == "caller_bug", c
    assert c["cause_symbol"] == "clobberer", c
    assert c["cause_line"] == 27, c
    assert c["cause_file"].endswith("clob_prov.asm"), c
    assert "actual_clobbers" in c and isinstance(c["peak_stack"], int), c
PY
ok

echo "=== 5. Structured JSON assembly error metadata (single & multi-target) ==="
printf 'region text\n\tmov rax, [\nend\n' > "$TMP/syn_err.asm"
set +e
J_ERR1="$("$KY" check --target sysv_x64 --json "$TMP/syn_err.asm" 2>/dev/null)"
RC_ERR1=$?
J_ERR2="$("$KY" check --target sysv_x64,aapcs64 --json "$TMP/syn_err.asm" 2>/dev/null)"
RC_ERR2=$?
set -e
[ "$RC_ERR1" -ne 0 ] && [ "$RC_ERR2" -ne 0 ] || fail "syntax errors must exit non-zero"
python3 - "$J_ERR1" "$J_ERR2" <<'PY'
import json, sys
d1 = json.loads(sys.argv[1])
assert d1["ok"] is False and d1["error"] == "assembly failed", d1
assert d1["error_file"].endswith("syn_err.asm") and d1["error_line"] == 2 and len(d1["error_message"]) > 0, d1
d2 = json.loads(sys.argv[2])
assert d2["ok"] is False and len(d2["results"]) == 2, d2
for r in d2["results"]:
    assert r["ok"] is False and r["error_line"] == 2 and len(r["error_message"]) > 0, r
PY
ok

echo "=== 6. Safe --fix-contracts auto-repair, JSON repair field & unsafe callee-saved rejection ==="
cat > "$TMP/repair.asm" <<'EOF'
region text
contract drift_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end
contract unsafe_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end
drift_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = 1
			r0 := a0
			r0 += t0
		end
		ret
	end
unsafe_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, cs0 @ abi.s0
		cs0 = 7
		r0 := a0
		ret
	end
end
emit text
EOF
set +e
J_REP="$("$KY" check --target sysv_x64,aapcs64 --json "$TMP/repair.asm")"
RC_REP=$?
set -e
[ "$RC_REP" -ne 0 ] || fail "repair.asm should fail before fix"
python3 - "$J_REP" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and len(d["results"]) == 2, d
for r in d["results"]:
    by_sym = {c["symbol"]: c for c in r["contracts"]}
    assert "repair" in by_sym["drift_fn"] and "abi.t0" in by_sym["drift_fn"]["repair"], by_sym["drift_fn"]
    assert "repair" not in by_sym["unsafe_fn"], f"callee-saved violation must NEVER get auto-repair: {by_sym['unsafe_fn']}"
PY
ok

# Preview diff touches ONLY drift_fn, NEVER unsafe_fn
DIFF_OUT="$("$KY" advise --target sysv_x64 --fix-contracts --diff --no-lint --no-fmt "$TMP/repair.asm")"
printf '%s\n' "$DIFF_OUT" | grep -qF '+	clobbers  abi.t0, flags' || fail "missing clobbers diff: $DIFF_OUT"
printf '%s\n' "$DIFF_OUT" | grep -qF '+	stack_max 8' || fail "missing stack_max diff: $DIFF_OUT"
ok

# Apply fix on sysv_x64 then aapcs64 (monotonic stack_max convergence) -> drift_fn PROVEN on both, unsafe_fn still VIOLATED
"$KY" advise --target sysv_x64 --fix-contracts --fix --no-lint --no-fmt "$TMP/repair.asm" >/dev/null
"$KY" advise --target aapcs64 --fix-contracts --fix --no-lint --no-fmt "$TMP/repair.asm" >/dev/null
"$KY" check --target sysv_x64,aapcs64 --only drift_fn --contracts "$TMP/repair.asm" >/dev/null
set +e
"$KY" check --target sysv_x64 --only unsafe_fn "$TMP/repair.asm" >/dev/null 2>&1
RC_UNSAFE=$?
set -e
[ "$RC_UNSAFE" -ne 0 ] || fail "unsafe_fn must remain violated after --fix-contracts"
ok

echo "=== 7. Enriched sapphire api (--search across std/, import/pin/bitfield/shader/clob) ==="
J_SRCH="$(cd /tmp && "$KY" api --search hash_bytes --json)"
python3 - "$J_SRCH" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["query"] == "hash_bytes", d
assert any(m["path"] == "std/ds/hashmap.hydro" and m["name"] == "hash_bytes" and m["kind"] == "contract" for m in d["matches"]), d
PY
ok

J_KINDS="$(printf 'import "std/algo.hydro" as algo\npin rt @ sysv_x64:r15, aapcs64:x28\nbitfield Flags: u32\n\tenable: 0..0\nend\nshader compute fill\nend\n' \
	| "$KY" api - --json)"
python3 - "$J_KINDS" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
kinds = {it["kind"] for it in d["items"]}
assert {"import", "pin", "bitfield", "shader"}.issubset(kinds), d
PY
ok

echo "=== 8. sapphire query (abi, ident, symbol, state, scope) ==="
# 8a. query abi (all 8 default + multi-target JSON + text)
J_ABI="$("$KY" query abi --json)"
python3 - "$J_ABI" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
by_abi = {a["abi"]: a for a in d["abis"]}
expected = ["sysv_x64", "win64_x64", "aapcs64", "win64_a64", "darwin_a64", "darwin_x64", "win32_x86", "sysv_x86"]
assert list(by_abi) == expected, list(by_abi)
# x86-64 profiles
s = by_abi["sysv_x64"]
assert (s["arch"], s["object_format"], s["pointer_size"], s["long_size"], s["stack_align"]) == ("x86_64", "elf", 8, 8, 16), s
assert (s["max_gp_args"], s["fp_args"], s["red_zone"], s["shadow_space"]) == (6, 8, 128, 0), s
assert (s["volatile_gp"], s["saved_gp"]) == (0x0FC7, 0xF028), s
assert s["roles"]["arg0"] == "rdi" and s["roles"]["arg2"] == "rdx" and s["roles"]["ret1"] == "rdx", s
assert s["overlaps"] == "arg2==ret1 (rdx)", s
w = by_abi["win64_x64"]
assert (w["arch"], w["object_format"], w["pointer_size"], w["long_size"], w["stack_align"]) == ("x86_64", "coff", 8, 4, 16), w
assert (w["max_gp_args"], w["fp_args"], w["red_zone"], w["shadow_space"]) == (4, 4, 0, 32), w
assert (w["volatile_gp"], w["saved_gp"]) == (0x0F07, 0xF0E8), w
assert w["roles"]["arg0"] == "rcx" and w["roles"]["arg1"] == "rdx" and w["roles"]["ret1"] == "rdx", w
assert "arg4" not in w["roles"], w
assert w["overlaps"] == "arg1==ret1 (rdx)", w
dx = by_abi["darwin_x64"]
assert (dx["arch"], dx["object_format"], dx["red_zone"]) == ("x86_64", "macho", 128), dx
assert dx["overlaps"] == "arg2==ret1 (rdx)", dx
# AArch64 profiles
a = by_abi["aapcs64"]
assert (a["arch"], a["object_format"], a["pointer_size"], a["long_size"], a["stack_align"]) == ("aarch64", "elf", 8, 8, 16), a
assert (a["max_gp_args"], a["fp_args"], a["red_zone"], a["shadow_space"]) == (8, 8, 0, 0), a
assert a["roles"]["arg0"] == "x0" and a["roles"]["ret0"] == "x0", a
assert a["roles"]["arg1"] == "x1" and a["roles"]["ret1"] == "x1", a
assert a["overlaps"] == "arg0==ret0 (x0), arg1==ret1 (x1)", a
assert "x18" not in a["reserved"], a
da = by_abi["darwin_a64"]
assert (da["arch"], da["object_format"], da["red_zone"]) == ("aarch64", "macho", 128), da
assert "x18" in da["reserved"], da
assert da["overlaps"] == "arg0==ret0 (x0), arg1==ret1 (x1)", da
wa = by_abi["win64_a64"]
assert (wa["arch"], wa["object_format"], wa["long_size"], wa["red_zone"]) == ("aarch64", "coff", 4, 0), wa
assert "x18" in wa["reserved"], wa
# x86-32 profiles
for name, obj, align in [("win32_x86", "coff", 4), ("sysv_x86", "elf", 16)]:
    x = by_abi[name]
    assert (x["arch"], x["object_format"], x["pointer_size"], x["long_size"], x["stack_align"]) == ("x86_32", obj, 4, 4, align), x
    assert (x["max_gp_args"], x["fp_args"], x["red_zone"], x["shadow_space"]) == (0, 0, 0, 0), x
    assert (x["volatile_gp"], x["saved_gp"]) == (0x07, 0xE8), x
    assert x["roles"]["ret0"] == "eax" and x["roles"]["ret1"] == "edx", x
    assert x["roles"]["t0"] == "ecx", x
    assert x["roles"]["s0"] == "ebx" and x["roles"]["s1"] == "ebp" and x["roles"]["s2"] == "edi" and x["roles"]["s3"] == "esi", x
    assert "arg0" not in x["roles"] and "arg4" not in x["roles"] and "s5" not in x["roles"], x
    assert x["overlaps"] == "none", x
    assert x["reserved"] == "none", x
PY
ok

J_ABI32="$("$KY" query abi --target win32_x86,sysv_x86 --json)"
python3 - "$J_ABI32" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
by_abi = {a["abi"]: a for a in d["abis"]}
assert list(by_abi) == ["win32_x86", "sysv_x86"], by_abi
assert by_abi["win32_x86"]["arch"] == "x86_32" and by_abi["sysv_x86"]["stack_align"] == 16, by_abi
PY
ok
ABI_TXT="$("$KY" query abi --target win32_x86)"
printf '%s\n' "$ABI_TXT" | grep -qF 'win32_x86 (arch=x86_32, object_format=coff, pointer_size=4, long_size=4, stack_align=4, max_gp_args=0, fp_args=0, red_zone=0, shadow_space=0' || fail "query abi text missing i386 profile fields: $ABI_TXT"
printf '%s\n' "$ABI_TXT" | grep -qF 'ret0=eax' || fail "query abi text missing i386 role: $ABI_TXT"
ok

# 8b. query ident (legal vs arch_register, directive, mnemonic; exit code 0 vs 1)
"$KY" query ident good_name another_ok --json | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert all(x["ok"] is True for x in d["identifiers"]), d
'
set +e
J_ID="$("$KY" query ident ok_id b3 fs emit str --json)"
RC_ID=$?
set -e
[ "$RC_ID" -eq 1 ] || fail "query ident with reserved names must exit 1 (got $RC_ID)"
python3 - "$J_ID" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
by_nm = {x["name"]: x for x in d["identifiers"]}
assert by_nm["ok_id"]["ok"] is True
assert by_nm["b3"]["ok"] is False and by_nm["b3"]["reason"] == "reserved_arch_register", by_nm["b3"]
assert by_nm["fs"]["ok"] is False and by_nm["fs"]["reason"] == "reserved_arch_register", by_nm["fs"]
assert by_nm["emit"]["ok"] is False and by_nm["emit"]["reason"] == "reserved_directive", by_nm["emit"]
assert by_nm["str"]["ok"] is False, by_nm["str"]
PY
ok

# 8c. query symbol (Hydro omits stack_max; also check an explicit bound)
J_SYM="$("$KY" query symbol "$ROOT/std/ds/hashmap.hydro" put --target sysv_x64 --check-unemitted --json)"
python3 - "$J_SYM" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["module"] == "hashmap" and d["symbol"] == "put" and d["region"] == "text", d
assert d["contract"]["stack_max"] == 0 and d["contract"]["stack_net"] == 0, d
PY
J_BOUND="$("$KY" query symbol "$ROOT/std/ds/bytebuf.asm" push_u64_dec --target sysv_x64 --check-unemitted --json)"
python3 - "$J_BOUND" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["contract"]["stack_max"] == 96 and d["contract"]["stack_net"] == 0, d
PY
ok

# 8d. query state (including clobbered_by provenance at the exact post-call line on BOTH x64 & a64!)
J_ST_X64="$("$KY" query state "$TMP/clob_prov.asm" 28 --target sysv_x64 --json)"
J_ST_A64="$("$KY" query state "$TMP/clob_prov.asm" 28 --target aapcs64 --json)"
python3 - "$J_ST_X64" "$J_ST_A64" <<'PY'
import json, sys
dx = json.loads(sys.argv[1])
assert dx["symbol"] == "caller_bug" and dx["line"] == 28 and dx["stack_depth"] == 8, dx
assert "rsi" in dx["unspecified_gp"], dx
assert any(c["reg"] == "rsi" and c["callee"] == "clobberer" and c["line"] == 27 for c in dx["clobbered_by"]), dx
da = json.loads(sys.argv[2])
assert da["symbol"] == "caller_bug" and da["line"] == 28 and da["stack_depth"] == 16, da
assert "x1" in da["unspecified_gp"], da
assert any(c["reg"] == "x1" and c["callee"] == "clobberer" and c["line"] == 27 for c in da["clobbered_by"]), da
PY
ok

# 8e. query scope (abi. with win64_x64/win32_x86 + --pin-safe, Struct., imported mod., bare)
J_SC1="$("$KY" query scope "$ROOT/std/ds/hashmap.hydro" 100 --prefix abi. --target win64_x64 --pin-safe --json)"
J_SC2="$("$KY" query scope "$ROOT/std/ds/hashmap.hydro" 100 --prefix HashMap. --check-unemitted --json)"
J_SC3="$("$KY" query scope "$ROOT/std/ds/hashmap.hydro" 100 --prefix abi. --target win32_x86 --json)"
python3 - "$J_SC1" "$J_SC2" "$J_SC3" <<'PY'
import json, sys
d1 = json.loads(sys.argv[1])
names1 = {x["name"] for x in d1["items"]}
assert "arg0" in names1 and "arg3" in names1 and "arg4" not in names1 and "s5" not in names1, names1
d2 = json.loads(sys.argv[2])
vals2 = {x["name"]: x["value"] for x in d2["items"]}
assert vals2["HashMap.SIZE"] == 32 and vals2["HashMap.len"] == 16, vals2
d3 = json.loads(sys.argv[3])
roles3 = {x["name"]: x["reg"] for x in d3["items"]}
assert roles3["ret0"] == "eax" and roles3["ret1"] == "edx" and roles3["t0"] == "ecx", roles3
assert roles3["s0"] == "ebx" and roles3["s1"] == "ebp" and roles3["s2"] == "edi" and roles3["s3"] == "esi", roles3
assert "arg0" not in roles3 and "s5" not in roles3, roles3
PY
ok

echo "=== 9. sapphire scaffold (routine, struct, module, contract + round-trip strict proofs + negative guards) ==="
# 9a. scaffold routine -> strict dual-arch check --contracts --pin-safe --lint --fmt
"$KY" scaffold routine add_pair --in 2 --out 1 --save 2 --hydro "function add_pair(a: u64, b: u64): u64" \
	| "$KY" check --target sysv_x64,aapcs64 --contracts --pin-safe --lint --fmt - >/dev/null
ok

# Reject reserved routine name & win64_x64 >4 args
set +e
"$KY" scaffold routine b3 --in 1 >/dev/null 2>&1
RC_SC1=$?
"$KY" scaffold routine too_many --target win64_x64 --in 5 >/dev/null 2>&1
RC_SC2=$?
set -e
[ "$RC_SC1" -ne 0 ] && [ "$RC_SC2" -ne 0 ] || fail "scaffold routine must reject reserved ident & win64 >4 args"
ok

# 9b. scaffold struct (C layout + packed layout -> strict check --lint --fmt)
"$KY" scaffold struct Packet --fields "magic:u32,flags:u8,payload:u8[16],crc:u64" --layout c \
	| "$KY" check --target sysv_x64,aapcs64 --pin-safe --lint --fmt - >/dev/null
"$KY" scaffold struct PackedHdr --fields "tag:u8,len:u32,val:u64" --layout packed \
	| "$KY" check --target sysv_x64,aapcs64 --pin-safe --lint --fmt - >/dev/null
ok

# 9c. scaffold module -> strict check --pin-safe --lint --fmt + JSON wrapper
"$KY" scaffold module crc16 --layer L1 --regions rodata,text \
	| "$KY" check --target sysv_x64,aapcs64 --pin-safe --lint --fmt - >/dev/null
"$KY" scaffold module crc16 --json | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert d["kind"] == "module" and d["name"] == "crc16" and "module_version 1, 0, 0" in d["code"], d
'
ok

# 9d. scaffold contract (synthesizes verified contract for uncontracted routine & round-trips through check!)
cat > "$TMP/uncon.asm" <<'EOF'
region text
my_helper:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = 42
		r0 := a0
		r0 += t0
		ret
	end
end
emit text
EOF
SYN_CT="$("$KY" scaffold contract "$TMP/uncon.asm" my_helper --in 1 --out 1 --target sysv_x64)"
{
	printf '%s\n' "$SYN_CT"
	cat "$TMP/uncon.asm"
} | "$KY" check --target sysv_x64,aapcs64 --contracts --pin-safe --lint --fmt - >/dev/null
ok

# Reject unsafe callee-saved routine during contract synthesis
cat > "$TMP/uncon_bad.asm" <<'EOF'
region text
bad_callee:
	do
		let cs0 @ abi.s0
		cs0 = 99
		ret
	end
end
emit text
EOF
set +e
"$KY" scaffold contract "$TMP/uncon_bad.asm" bad_callee --target sysv_x64 >/dev/null 2>&1
RC_SCBAD=$?
set -e
[ "$RC_SCBAD" -ne 0 ] || fail "scaffold contract must reject routine clobbering callee-saved reg"
ok

echo "=== 10. Hydro semantic CLI parity (hydro api, hydro check --json, stdin '-', --filter) ==="
HY="${HYDRO:-$ROOT/hydro}"
if [ -x "$HY" ]; then
	J_HAPI="$(printf 'export struct Point\n\tx: u64\n\ty: u32\nend\nexport union Word\n\tu: u64\n\tf: f64\nend\nexport const MAGIC: u64 = 77\nexport function add(a: u64, b: u64): u64\n\treturn a + b\nend\n' \
		| "$HY" api - --json)"
	python3 - "$J_HAPI" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
by_nm = {x["name"]: x for x in d["items"]}
assert by_nm["Point"]["kind"] == "struct" and by_nm["Point"]["size"] == 16 and by_nm["Point"]["align"] == 8, by_nm["Point"]
assert by_nm["Word"]["kind"] == "union" and by_nm["Word"]["size"] == 8, by_nm["Word"]
assert by_nm["MAGIC"]["kind"] == "const" and by_nm["MAGIC"]["value"] == 77, by_nm["MAGIC"]
assert by_nm["add"]["kind"] == "function" and by_nm["add"]["params"] == 2 and by_nm["add"]["exported"] is True, by_nm["add"]
PY
	ok

	# Hydro api --filter + hydro check --json (pass & fail)
	J_HOK="$(printf 'export function ok_fn(x: u64): u64\n\treturn x + 1\nend\n' | "$HY" check - --json)"
	set +e
	J_HBAD="$(printf 'export function bad_fn(): u64\n\treturn true\nend\n' | "$HY" check - --json 2>/dev/null)"
	RC_HBAD=$?
	set -e
	[ "$RC_HBAD" -ne 0 ] || fail "hydro check --json must exit non-zero on type error"
	python3 - "$J_HOK" "$J_HBAD" <<'PY'
import json, sys
dok = json.loads(sys.argv[1])
assert dok["ok"] is True and dok["errors"] == 0, dok
dbad = json.loads(sys.argv[2])
assert dbad["ok"] is False and dbad["errors"] >= 1 and dbad["error_line"] == 2 and len(dbad["error_message"]) > 0, dbad
PY
	ok
fi

echo "PASS: test_semantic_cli ($PASS checks)"
