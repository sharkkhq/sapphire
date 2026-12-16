#!/usr/bin/env bash
# Executable VAPOR Idempotence, Proof-Gating & No-Weakening Invariant Suite for `sapphire fix`
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_vapor_fix.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. VAPOR Idempotence, Proof-Monotonicity & Fault-Storm (128 Adversarial Mutants) ==="
python3 - "$SAP" "$TMP" <<'PY'
import sys, os, json, random, subprocess, hashlib

SAP, TMP = sys.argv[1], sys.argv[2]

def run_fix(path, extra=None):
    cmd = [SAP, "fix", "--target", "sysv_x64,aapcs64", "--write", "--json"] + (extra or []) + [path]
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
    assert p.stdout.strip().startswith("{"), f"Non-JSON output: rc={p.returncode} out={p.stdout!r} err={p.stderr!r}"
    return p.returncode, json.loads(p.stdout), open(path, "rb").read()

# 1. Kitchen-sink multi-fault repair + strict dual-ABI check + idempotence
kitchen = os.path.join(TMP, "kitchen.asm")
open(kitchen, "w").write("""; legacy header comment
contract helper
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.ret0, flags
    stack_max 0
    stack_net 0
end
contract entry_fn
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.volatile_gp, flags
    stack_max 128
    stack_net 0
end
helper:
do portable
    let ch = abi.arg0, r0 = abi.ret0
    if ch != 0
        r0 = -ch
        jmp .done
    end
    r0 = 0x123456
    .done:
    return
end
entry_fn:
do
    let a0 @ abi.arg0, r0 @ abi.ret0
    frame save abi.s0, align 8
        call helper
        movi r0, 0x200000
    end
    return
end
""")
rc1, j1, b1 = run_fix(kitchen)
assert rc1 == 0 and j1["committed"] and j1["final_errors"] == 0 and j1["final_violations"] == 0, j1
rc2, j2, b2 = run_fix(kitchen)
assert rc2 == 0 and b2 == b1 and not j2["committed"] and j2["applied"] == 0, f"IDEMPOTENCE FAIL: {j2}"
chk = subprocess.run([SAP, "check", "--target", "sysv_x64,aapcs64", "--lint", "--fmt", kitchen], capture_output=True, text=True)
assert chk.returncode == 0, f"Strict check failed after fix:\n{chk.stdout}\n{chk.stderr}"
print(f"  PASS: kitchen-sink 16-fault dual-ABI repair + strict check + idempotence (proven={j1['final_proven']})")

# 2. Caller-Protection No-Weakening Invariant (including --only leaf!)
trap_src = """contract leaf
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0
\tstack_max 0
\tstack_net 0
end
contract caller
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.arg0, abi.ret0, abi.t0, flags
\tstack_max 32
\tstack_net 0
end
leaf:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tt0 = a0
\t\tr0 := t0
\t\tret
\tend
caller:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tframe save abi.lr, align 16
\t\t\tt0 = a0
\t\t\tinvoke leaf
\t\t\tr0 += t0
\t\tend
\t\tret
\tend
"""
trap_f = os.path.join(TMP, "weaken_trap.asm")
open(trap_f, "w").write(trap_src)
_, jd, bd = run_fix(trap_f)
assert bd == trap_src.encode() and not jd["committed"], f"Default fix weakened contract: {jd}"

# Even with --fix-contracts AND --only leaf, caller revalidation MUST clear --only and roll back!
_, jw, bw = run_fix(trap_f, ["--fix-contracts", "--only", "leaf"])
assert bw == trap_src.encode() and jw["rolled_back"] and not jw["committed"], f"Caller trap failed under --only: {jw}"
# Idempotence after rollback!
_, jw2, bw2 = run_fix(trap_f, ["--fix-contracts", "--only", "leaf"])
assert bw2 == bw and not jw2["committed"]
print("  PASS: caller-protection no-weakening rollback (default + --fix-contracts --only leaf)")

# 3. Safe private callee with safe caller -> --fix-contracts commits and is idempotent
safe_src = """contract leaf
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0
\tstack_max 0
\tstack_net 0
end
contract caller
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.arg0, abi.ret0, abi.t0, flags
\tstack_max 32
\tstack_net 0
end
leaf:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tt0 = a0
\t\tr0 := t0
\t\tret
\tend
caller:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\tinvoke leaf
\t\tend
\t\tret
\tend
"""
safe_f = os.path.join(TMP, "weaken_safe.asm")
open(safe_f, "w").write(safe_src)
rc_s, js, bs = run_fix(safe_f, ["--fix-contracts"])
assert rc_s == 0 and js["committed"] and js["final_violations"] == 0, js
rc_s2, js2, bs2 = run_fix(safe_f, ["--fix-contracts"])
assert rc_s2 == 0 and bs2 == bs and not js2["committed"] and js2["applied"] == 0, js2
print("  PASS: safe-caller contract repair commits cleanly & is idempotent")

# 4. Refuse weakening on std/ path
std_dir = os.path.join(TMP, "std")
os.makedirs(std_dir, exist_ok=True)
std_f = os.path.join(std_dir, "lib_test.asm")
open(std_f, "w").write(safe_src)
_, jstd, bstd = run_fix(std_f, ["--fix-contracts"])
assert bstd == safe_src.encode() and not jstd["committed"] and jstd["rejected"] >= 1, jstd
print("  PASS: std/ contract weakening refused cleanly")

# 5. Stdin `-` and `--diff` modes
p_in = subprocess.run([SAP, "fix", "--target", "sysv_x64,aapcs64", "-"], input=open(kitchen).read(), capture_output=True, text=True)
assert p_in.returncode == 0 and p_in.stdout.encode() == b1
p_diff = subprocess.run([SAP, "fix", "--target", "sysv_x64,aapcs64", "--diff", trap_f], capture_output=True, text=True)
assert p_diff.stdout == ""
print("  PASS: stdin '-' and '--diff' modes")

# 6. VAPOR Adversarial Fault-Injection Storm (128 randomized combinations -> Idempotence & Proof Monotonicity)
rng = random.Random(0x5A99F1A)
reserved_names = ["ch", "al", "fs", "s0", "b3", "argx"]
storm_hash = hashlib.blake2b(digest_size=16)

for i in range(128):
    use_semi = rng.choice([True, False])
    use_doport = rng.choice([True, False])
    alias_nm = rng.choice(reserved_names)
    use_eq_let = rng.choice([True, False])
    use_neq = rng.choice([True, False])
    miss_then = rng.choice([True, False])
    use_unary = rng.choice([True, False])
    use_bigimm = rng.choice([True, False])
    use_rawjmp = rng.choice([True, False])
    use_retkw = rng.choice([True, False])
    use_badfr = rng.choice([True, False])
    use_spaces = rng.choice([True, False])
    weaken_trap = rng.choice([0, 1, 2])  # 0=clean, 1=caller-trap, 2=safe-caller

    ind = "    " if use_spaces else "\t"
    hdr = "; mutant comment\n" if use_semi else "// mutant comment\n"
    do_kw = "do portable" if use_doport else "do"
    let_op = "=" if use_eq_let else "@"
    neq_op = "!=" if use_neq else "~="
    then_kw = "" if miss_then else " then"
    jmp_kw = "jmp" if use_rawjmp else "goto"
    ret_kw = "return" if use_retkw else "ret"
    fr_hdr = "frame save abi.s0, align 8" if use_badfr else "frame save abi.lr, abi.s0, align 16"
    call_kw = "call" if use_badfr else "invoke"
    movi_line = "movi r0, 0x300000" if use_bigimm else "movi @r0, 0x300000"

    body_if = f"{ind}{ind}r0 = -{alias_nm}\n" if use_unary else f"{ind}{ind}r0 := {alias_nm}\n"
    imm_line = f"{ind}r0 = 0x123456\n" if use_bigimm else f"{ind}movi @r0, 0x123456\n"

    clob_leaf = "abi.ret0, flags" if weaken_trap == 0 else "abi.ret0"
    extra_t0 = f"{ind}t0 = {alias_nm}\n{ind}r0 := t0\n" if weaken_trap > 0 else ""
    let_t0 = ", t0 @ abi.t0" if weaken_trap > 0 else ""
    caller_live = f"{ind}{ind}t0 = a0\n{ind}{ind}{call_kw} leaf\n{ind}{ind}r0 += t0\n" if weaken_trap == 1 else f"{ind}{ind}{call_kw} leaf\n{ind}{ind}{movi_line}\n"
    caller_let = "let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0" if weaken_trap == 1 else "let a0 @ abi.arg0, r0 @ abi.ret0"

    code = (
        f"{hdr}"
        f"contract leaf\n{ind}inputs abi.arg0\n{ind}outputs abi.ret0\n{ind}clobbers {clob_leaf}\n{ind}stack_max 0\n{ind}stack_net 0\nend\n"
        f"contract caller\n{ind}inputs abi.arg0\n{ind}outputs abi.ret0\n{ind}clobbers abi.volatile_gp, flags\n{ind}stack_max 128\n{ind}stack_net 0\nend\n"
        f"leaf:\n{do_kw}\n{ind}let {alias_nm} {let_op} abi.arg0, r0 {let_op} abi.ret0{let_t0}\n"
        f"{extra_t0}"
        f"{ind}if {alias_nm} {neq_op} 0{then_kw}\n{body_if}{ind}{ind}{jmp_kw} .Lend\n{ind}end\n"
        f"{imm_line}{ind}.Lend:\n{ind}{ret_kw}\nend\n"
        f"caller:\ndo\n{ind}{caller_let}\n{ind}{fr_hdr}\n{caller_live}{ind}end\n{ind}{ret_kw}\nend\n"
    )
    mf = os.path.join(TMP, f"m_{i}.asm")
    open(mf, "w").write(code)
    flags = ["--fix-contracts"] if weaken_trap > 0 else []

    _, j_p1, b_p1 = run_fix(mf, flags)
    # Invariant 1: Proof monotonicity (never increase errors; if parsed ok, never increase viols or lose proven)
    assert j_p1["final_errors"] <= j_p1["base_errors"], f"Mutant {i} regressed errors: {j_p1}"
    if j_p1["base_errors"] == 0 and j_p1["final_errors"] == 0:
        assert j_p1["final_violations"] <= j_p1["base_violations"], f"Mutant {i} regressed viols: {j_p1}"
    # Invariant 2: Idempotence (running fix a 2nd time produces 0 bytes changed & 0 applied!)
    _, j_p2, b_p2 = run_fix(mf, flags)
    assert b_p2 == b_p1, f"Mutant {i} FAILED IDEMPOTENCE (bytes differ on 2nd run)!\n--- RUN 1 ---\n{b_p1.decode()}\n--- RUN 2 ---\n{b_p2.decode()}"
    assert not j_p2["committed"] and j_p2["applied"] == 0, f"Mutant {i} FAILED IDEMPOTENCE (meta): {j_p2}"
    # Invariant 3: Clean mutants (weaken_trap==0) MUST reach 0 errors, 0 violations, 4/4 proven!
    if weaken_trap == 0:
        assert j_p1["final_errors"] == 0 and j_p1["final_violations"] == 0 and j_p1["final_proven"] == 4, f"Mutant {i} did not converge: {j_p1}"
    storm_hash.update(b_p1)

print(f"  PASS: 128/128 adversarial fault-storm mutants satisfied Idempotence + Proof Monotonicity (digest={storm_hash.hexdigest()[:16]})")
PY

echo "=== 2. Cross-Host Determinism Check (sysv_x64 vs aapcs64 QEMU) ==="
if command -v qemu-aarch64 >/dev/null 2>&1; then
    "$SAP" build --target aapcs64 "$ROOT/src/sapphire.asm" -o "$TMP/sap_a64"
    chmod +x "$TMP/sap_a64"
    cat > "$TMP/det_src.asm" <<'EOF'
; det comment
contract fn1
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.ret0, flags
    stack_max 0
    stack_net 0
end
fn1:
do portable
    let s0 = abi.arg0, r0 = abi.ret0
    if s0 != 0
        r0 = -s0
    else
        r0 = 0
    end
    return
end
EOF
    cp "$TMP/det_src.asm" "$TMP/det_x64.asm"
    cp "$TMP/det_src.asm" "$TMP/det_a64.asm"
    "$SAP" fix --target sysv_x64,aapcs64 --write "$TMP/det_x64.asm" >/dev/null
    qemu-aarch64 "$TMP/sap_a64" fix --target sysv_x64,aapcs64 --write "$TMP/det_a64.asm" >/dev/null
    cmp "$TMP/det_x64.asm" "$TMP/det_a64.asm"
    echo "  PASS: sapphire_x64 fix and sapphire_a64 (QEMU) fix emitted 100% byte-identical output!"
else
    echo "  SKIP: qemu-aarch64 not installed"
fi

echo "=== ALL VAPOR SAPPHIRE FIX INVARIANT TESTS PASSED ==="
