#!/usr/bin/env bash
# tests/defogger/test_cli_wb_v2.sh — Milestone B: sapphire.toml Config Discovery & Compressed CLI
# Covers:
#   1. Portable config.asm contract proofs (aapcs64, sysv_x64, darwin_a64)
#   2. defogger-wb compressed primary verbs: info, decomp, diff (2/4-arg), note, sig, trace,
#      doctor --fix using auto-discovered [tools] unown/sapphire from sapphire.toml
#   3. Backward-compatible legacy flat verbs (inspect/funcs/decompile/bindiff/etc.)
#   4. defogger-studio [defogger] theme/fonts defaults from sapphire.toml + CLI override precedence
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_cli_wb_v2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

echo "=== 1. Config Loader Contract Proofs (aapcs64, sysv_x64, darwin_a64) ==="
"$SAP" check --target aapcs64,sysv_x64,darwin_a64 --check-unemitted --std-pin --pin-safe \
    "$ROOT/tools/defogger/wb/config.asm" >/dev/null
"$SAP" check --target aapcs64,sysv_x64 --check-unemitted --std-pin --pin-safe \
    "$ROOT/tools/defogger/wb/session.asm" >/dev/null
echo "  PASS: config.asm (3-ABI) & session.asm (2-ABI) 0 findings"

echo "=== 2. Build Portable defogger-wb ==="
"$SAP" build --target "$HOST_ABI" "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb"
chmod +x "$TMP/defogger-wb"

echo "=== 3. Compressed Primary Verbs, Config Discovery, Doctor --fix & Legacy Aliases ==="
python3 - "$ROOT" "$SAP" "$TMP" "$HOST_ABI" <<'PY'
import json, os, shutil, stat, subprocess, sys

ROOT, SAP, TMP, HOST_ABI = sys.argv[1:5]
WB = os.path.join(TMP, "defogger-wb")
UNOWN = os.environ.get("UNOWN", "/home/sky/Projects/unown/build/unown")
if not os.path.exists(UNOWN):
    UNOWN = "/home/sky/Projects/unown/build/unown"
assert os.access(UNOWN, os.X_OK), f"missing unown: {UNOWN}"
assert os.access(SAP, os.X_OK), f"missing sapphire: {SAP}"

def run(cmd, cwd=None, env=None):
    return subprocess.check_output(cmd, text=True, cwd=cwd, env=env)

def run_json(cmd, cwd=None, env=None):
    return json.loads(run(cmd, cwd=cwd, env=env))

# ---- Build v1/v2 probes (x64 + a64) with sidecars, data strings ----
head = '''import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=dispatch_main)
'''
tail = '''_text_end:
align exe.PAGE_SIZE
_data_start:
\tbyte "cli_v2_marker", 0
\talign 8
\tqword 0
_data_end:
_mem_end:
emit exe.footer
'''
def make_prog(path, sub_add):
    open(path, "w").write(head + f'''
fn_add:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += a1
\t\tret
\tend

fn_sub:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 -= a1
{sub_add}
\t\tret
\tend

fn_xor:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 ^= a1
\t\tret
\tend

dispatch_main:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\ta0 = 3
\t\t\ta1 = 4
\t\t\tinvoke fn_add
\t\t\ta0 := r0
\t\t\ta1 = 1
\t\t\tinvoke fn_sub
\t\t\ta0 := r0
\t\t\ta1 = 5
\t\t\tinvoke fn_xor
\t\tend
\t\tret
\tend
''' + tail)

v1_asm = os.path.join(TMP, "probe_v1.asm")
v2_asm = os.path.join(TMP, "probe_v2.asm")
make_prog(v1_asm, "")
make_prog(v2_asm, "\t\tr0 += 2")

progs = {}
for abi, tag in (("sysv_x64", "x64"), ("aapcs64", "a64")):
    p1 = os.path.join(TMP, f"v1_{tag}")
    s1 = p1 + ".defogger"
    p2 = os.path.join(TMP, f"v2_{tag}")
    s2 = p2 + ".defogger"
    subprocess.run([SAP, "build", "--target", abi, "-g", s1, v1_asm, "-o", p1], check=True)
    subprocess.run([SAP, "build", "--target", abi, "-g", s2, v2_asm, "-o", p2], check=True)
    os.chmod(p1, 0o755)
    os.chmod(p2, 0o755)
    progs[tag] = (p1, s1, p2, s2)
v1_x64, sc1_x64, v2_x64, sc2_x64 = progs["x64"]
v1_a64, sc1_a64, _, _ = progs["a64"]

# ---- info (primary) absorbs inspect/funcs/strings/exports/imports/annotations/sections/symbols ----
info_sum = run_json([WB, "info", v1_x64])
assert info_sum["format"] == "ELF64" and info_sum["functions"] >= 3, info_sum
sum2 = run_json([WB, "info", v1_x64, "summary"])
assert {k: v for k, v in sum2.items() if k != "analysis_us"} == {k: v for k, v in info_sum.items() if k != "analysis_us"}
for kind in ("sections", "symbols", "strings", "exports", "imports"):
    j = run_json([WB, "info", v1_x64, kind, "-g", sc1_x64])
    assert isinstance(j, dict) and len(j) > 0, (kind, j)
assert any("cli_v2_marker" in s["text"] for s in run_json([WB, "info", v1_x64, "strings", "-g", sc1_x64])["strings"])
info_funcs = run_json([WB, "info", v1_x64, "funcs", "-g", sc1_x64])
assert any(f["name"] == "fn_add" for f in info_funcs["functions"]), info_funcs
legacy_funcs = run_json([WB, "funcs", v1_x64, "-g", sc1_x64])
assert info_funcs == legacy_funcs, "info funcs must match legacy funcs"
assert run_json([WB, "info", v1_x64, "notes"]) == run_json([WB, "inspect", v1_x64, "annotations"])
print("  PASS: info absorbs inspect/sections/symbols/funcs/strings/exports/imports/notes")

# ---- decomp primary + legacy decompile ----
dc_new = run([WB, "decomp", v1_x64, "fn_add", "-g", sc1_x64])
assert "fn_add" in dc_new or "arg0" in dc_new, dc_new
dc_h = run([WB, "decomp", v1_x64, "fn_add", "--style", "hydro", "-g", sc1_x64])
assert "function fn_add" in dc_h and "ret0 = arg0 + arg1" in dc_h, dc_h
assert run([WB, "decompile", v1_x64, "fn_add", "--style", "hydro", "-g", sc1_x64]) == dc_h
print("  PASS: decomp (C + --style hydro) and legacy decompile alias identical")

# ---- diff primary: 2-arg bindiff, 4-arg cross-arch SemIR equiv ----
bd2 = run_json([WB, "diff", v1_x64, v2_x64, "-g", sc1_x64, "--sidecar-b", sc2_x64])
assert bd2["changed"] >= 1 and bd2["funcs_a"] >= 3, bd2
bd2_legacy = run_json([WB, "bindiff", v1_x64, v2_x64, "-g", sc1_x64, "--sidecar-b", sc2_x64])
assert bd2 == bd2_legacy
eq4 = run_json([WB, "diff", v1_x64, v1_a64, "fn_add", "fn_add", "-g", sc1_x64, "--sidecar-b", sc1_a64])
assert eq4["status"] == "EQUIVALENT" and eq4["hash_a"] == eq4["hash_b"], eq4
div4 = run_json([WB, "diff", v1_x64, v1_a64, "fn_add", "fn_sub", "-g", sc1_x64, "--sidecar-b", sc1_a64])
assert div4["status"] == "DIVERGENT", div4
syms_a64 = run_json([WB, "symbols", v1_a64, "-g", sc1_a64])["symbols"]
add_x64_va = next(s["va"] for s in syms_x64 if s["name"] == "fn_add") if "syms_x64" in globals() else next(s["va"] for s in run_json([WB, "symbols", v1_x64, "-g", sc1_x64])["symbols"] if s["name"] == "fn_add")
add_a64_va = next(s["va"] for s in syms_a64 if s["name"] == "fn_add")
eq_legacy = run_json([WB, "equiv", v1_x64, add_x64_va, v1_a64, add_a64_va, "-g", sc1_x64])
assert eq_legacy["status"] == "EQUIVALENT", eq_legacy
print("  PASS: diff 2-arg bindiff & 4-arg cross-arch SemIR equiv (+ legacy aliases)")

# ---- note primary + list + persistence, and legacy rename/comment/retype ----
v2_notes = os.path.join(TMP, "v2.notes")
r1 = run_json([WB, "note", v1_x64, "rename", "fn_add", "add_v2", "-g", sc1_x64, "-a", v2_notes])
assert r1["ok"] is True and r1["name"] == "add_v2" and r1["notes"] == v2_notes, r1
r2 = run_json([WB, "note", v1_x64, "comment", "add_v2", "primary note comment", "-g", sc1_x64, "-a", v2_notes])
assert r2["ok"] is True, r2
r3 = run_json([WB, "note", v1_x64, "retype", "add_v2", "u64(u64, u64)", "-g", sc1_x64, "-a", v2_notes])
assert r3["ok"] is True, r3
nl = run_json([WB, "note", v1_x64, "list", "-g", sc1_x64, "-a", v2_notes])
assert nl["total"] >= 3, nl
kinds = {a["kind"] for a in nl["annotations"]}
assert {"sym", "cmt", "type"}.issubset(kinds), nl
dc_note = run([WB, "decomp", v1_x64, "add_v2", "-g", sc1_x64, "-a", v2_notes])
assert "add_v2" in dc_note and "primary note comment" in dc_note, dc_note
# Legacy aliases still work identically on a fresh notes path
leg_notes = os.path.join(TMP, "legacy.notes")
lr = run_json([WB, "rename", v1_x64, "-g", sc1_x64, "-a", leg_notes, "fn_xor", "xor_legacy"])
assert lr["ok"] is True and lr["name"] == "xor_legacy", lr
lc = run_json([WB, "comment", v1_x64, "-g", sc1_x64, "-a", leg_notes, "xor_legacy", "legacy comment"])
assert lc["ok"] is True, lc
lt = run_json([WB, "retype", v1_x64, "-g", sc1_x64, "-a", leg_notes, "xor_legacy", "u64(u64)"])
assert lt["ok"] is True, lt
print("  PASS: note rename/comment/retype/list persist & reload; legacy aliases work")

# ---- sig primary gen/match + legacy siggen/sigmatch ----
bank = os.path.join(TMP, "v1.dsig")
sg = run_json([WB, "sig", "gen", v1_x64, bank, "-g", sc1_x64])
assert sg["ok"] is True and sg["count"] >= 3 and sg["path"] == bank, sg
sm = run_json([WB, "sig", "match", v1_a64, bank, "--apply", "--all", "-a", os.path.join(TMP, "sig.notes")])
assert sm["matched"] >= 2 and sm["applied"] >= 2, sm
assert any(m["name"] == "fn_add" for m in sm["matches"]), sm
sm_l = run_json([WB, "sigmatch", v1_a64, bank, "--apply", "--all"])
assert sm_l["matched"] >= 2, sm_l
sg_l_path = os.path.join(TMP, "v1_legacy.dsig")
sg_l = run_json([WB, "siggen", v1_x64, sg_l_path, "-g", sc1_x64])
assert sg_l["ok"] is True and os.path.isfile(sg_l_path), sg_l
print("  PASS: sig gen/match (with --apply/--all) and legacy siggen/sigmatch")

# ---- trace primary (JSONL) + legacy correlate ----
syms_x64 = run_json([WB, "symbols", v1_x64, "-g", sc1_x64])["symbols"]
add_va = next(s["va"] for s in syms_x64 if s["name"] == "fn_add")
trace_path = os.path.join(TMP, "trace.jsonl")
open(trace_path, "w").write("\n".join([
    json.dumps({"kind": "insn", "pc": add_va, "actor": 1}),
    json.dumps({"kind": "insn", "pc": add_va, "actor": 1}),
]) + "\n")
tr = run_json([WB, "trace", v1_x64, trace_path, "-g", sc1_x64, "--limit", "50"])
assert tr["total_events"] == 2 and tr["insn_events"] == 2 and tr["hot_funcs"] >= 1, tr
cor = run_json([WB, "correlate", v1_x64, trace_path, "-g", sc1_x64, "--limit", "50"])
assert tr == cor, "trace must match legacy correlate"
print("  PASS: trace primary matches legacy correlate output")

# ---- doctor --fix auto-discovers [tools] unown/sapphire from sapphire.toml ----
m7_asm = os.path.join(TMP, "probe_m7.asm")
open(m7_asm, "w").write('''import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=main_m7)
work_rt:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tframe save abi.lr, locals(s0: u64), align 16
\t\t\tt0 := a0
\t\t\tmem64[stack + frame.s0] = t0
\t\t\tt0 = mem64[stack + frame.s0]
\t\t\tr0 := t0
\t\t\tr0 += 5
\t\tend
\t\tret
\tend
work_ident:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tif_arch x86
\t\t\tadd rax, 0
\t\t\tcmp rax, 0
\t\telse
\t\t\tadd x0, x0, #0
\t\tend
\t\tr0 += 2
\t\tret
\tend
main_m7:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\ta0 = 35
\t\t\tinvoke work_rt
\t\t\ta0 := r0
\t\t\tinvoke work_ident
\t\tend
\t\tret
\tend
_text_end:
align exe.PAGE_SIZE
_data_start:
\tqword 0
_data_end:
_mem_end:
emit exe.footer
''')
m7_bin = os.path.join(TMP, "probe_m7")
m7_sc = m7_bin + ".defogger"
subprocess.run([SAP, "build", "--target", HOST_ABI, "-g", m7_sc, m7_asm, "-o", m7_bin], check=True)
os.chmod(m7_bin, 0o755)

cfgbase = os.path.join(TMP, "cfgtree")
projdir = os.path.join(cfgbase, "proj")
subdir = os.path.join(projdir, "sub")
bindir = os.path.join(cfgbase, "bin")
assets = os.path.join(cfgbase, "assets")
for d in (projdir, subdir, bindir, assets):
    os.makedirs(d, exist_ok=True)
log_path = os.path.join(TMP, "tools.log")
open(log_path, "w").close()
for name, target in (("unown", UNOWN), ("sapphire", SAP)):
    w = os.path.join(bindir, name)
    open(w, "w").write(f"""#!/bin/sh
echo {name} >> "{log_path}"
cd /
exec "{target}" "$@"
""")
    os.chmod(w, 0o755)

font_src = "/home/sky/Projects/milotic/assets/fonts.glyf"
have_font = os.path.isfile(font_src)
if have_font:
    os.symlink(font_src, os.path.join(assets, "fonts.glyf"))

cfg_text = f"""# test project config
[packages]
defogger = "tools/defogger"

[check]
mode = "strict"

[tools]
unown = "../bin/unown"
sapphire = "../bin/sapphire"
hydro = "../bin/hydro"

[defogger]
theme = "light"
fonts = "{'../assets/fonts.glyf' if have_font else 'embedded'}"
notes = "auto"
"""
open(os.path.join(projdir, "sapphire.toml"), "w").write(cfg_text)

env = dict(os.environ)
env["WB_CFG_LOG"] = log_path
# Auto-discovery from nested subdirectory: ../sapphire.toml found, tools resolved relative to toml_dir!
fixed = os.path.join(TMP, "m7_fixed")
rem = run_json([WB, "doctor", m7_bin, "--fix", "--out", fixed, "-g", m7_sc], cwd=subdir, env=env)
assert rem["total"] >= 2 and rem["proven"] >= 2 and rem["rejected"] == 0, rem
assert os.path.isfile(fixed), "doctor --fix did not commit output"
os.chmod(fixed, 0o755)
logged = open(log_path).read()
assert "unown" in logged and "sapphire" in logged, f"tools not auto-discovered from sapphire.toml: {logged!r}"
doc_after = run_json([WB, "doctor", fixed, "-g", m7_sc])
assert not any(f["rule"] == "perf-stack-roundtrip" for f in doc_after["findings"]), doc_after
print("  PASS: doctor --fix auto-discovered [tools] unown/sapphire relative to sapphire.toml dir")

# Explicit --config from an unrelated cwd also resolves relative paths against toml_dir
open(log_path, "w").close()
fixed2 = os.path.join(TMP, "m7_fixed2")
rem2 = run_json([WB, "doctor", m7_bin, "--fix", "--out", fixed2, "--config", os.path.join(projdir, "sapphire.toml"), "-g", m7_sc], cwd=TMP, env=env)
assert rem2["proven"] >= 2 and os.path.isfile(fixed2), rem2
logged2 = open(log_path).read()
assert "unown" in logged2 and "sapphire" in logged2, logged2
# Legacy remediate alias also uses discovered tools
rem3 = run_json([WB, "remediate", m7_bin, "--apply", "--out", os.path.join(TMP, "m7_legacy_fixed"), "--config", os.path.join(projdir, "sapphire.toml"), "-g", m7_sc])
assert rem3["proven"] >= 2, rem3
print("  PASS: explicit --config resolves [tools] relative to config dir (doctor --fix + legacy remediate)")

# Reject empty/"-" configured tools paths -> fall back to defaults (not executed as literal paths)
badcfgdir = os.path.join(TMP, "badcfg")
fallback_dir = os.path.join(TMP, "fallback_work")
os.makedirs(badcfgdir, exist_ok=True)
os.makedirs(fallback_dir, exist_ok=True)
open(os.path.join(badcfgdir, "sapphire.toml"), "w").write("""[tools]
unown = "-"
sapphire = ""
""")
badrem = run_json([WB, "doctor", m7_bin, "--fix", "--config", os.path.join(badcfgdir, "sapphire.toml"), "-g", m7_sc], cwd=fallback_dir, env=env)
assert badrem["total"] >= 2, badrem
# "--" rejected as path: no wrapper invoked via literal "-"; remediation cannot prove without real tools
assert all(p["verdict"] != "PROVEN" for p in badrem["proposals"]), badrem
print("  PASS: empty and '-' [tools] paths rejected (safe defaults, no literal '-' exec)")

# 0-byte ./sapphire.toml is valid and shadows ../sapphire.toml; --config empty.toml succeeds
shadow_root = os.path.join(TMP, "shadowcfg")
shadow_child = os.path.join(shadow_root, "child")
os.makedirs(shadow_child, exist_ok=True)
open(os.path.join(shadow_root, "sapphire.toml"), "w").write(f"""[tools]
unown = "{os.path.join(bindir, 'unown')}"
sapphire = "{os.path.join(bindir, 'sapphire')}"

[defogger]
theme = "light"
fonts = "system"
""")
open(os.path.join(shadow_child, "sapphire.toml"), "w").close()
open(log_path, "w").close()
shadow_fixed = os.path.join(TMP, "m7_shadow_fixed")
run_json([WB, "doctor", m7_bin, "--fix", "--out", shadow_fixed, "-g", m7_sc], cwd=shadow_child, env=env)
assert open(log_path).read() == "", "0-byte ./sapphire.toml failed to shadow parent [tools]"
empty_toml = os.path.join(TMP, "empty.toml")
open(empty_toml, "w").close()
empty_info = run_json([WB, "info", v1_x64, "--config", empty_toml])
assert empty_info["format"] == "ELF64", empty_info
print("  PASS: 0-byte sapphire.toml shadows parent config and --config empty.toml succeeds")

# Trailing --config with missing argument exits 2 (never treated as positional)
trail = subprocess.run([WB, "info", v1_x64, "--config"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert trail.returncode == 2, (trail.returncode, trail.stdout, trail.stderr)
assert "missing argument for --config" in trail.stderr, trail.stderr
print("  PASS: trailing --config without argument exits 2")

# ---- --help / --help-all / legacy surface ----
h = run([WB, "--help"])
assert "info <bin>" in h and "diff <bin_a> <bin_b>" in h and "--config <sapphire.toml>" in h and "--help-all" in h, h
assert "inspect|disas" not in h and "siggen" not in h, h
ha = run([WB, "--help-all"])
assert "siggen" in ha and "bindiff" in ha and "correlate" in ha, ha
print("  PASS: concise --help primary verbs only; --help-all lists legacy aliases")
PY

echo "=== 4. defogger-studio sapphire.toml Theme/Font Defaults & CLI Precedence ==="
if [ -n "${STUDIO_BIN:-}" ]; then
    STUDIO="$STUDIO_BIN"
else
    MILOTIC_DIR="${MILOTIC_DIR:-}"
    if [ -z "$MILOTIC_DIR" ]; then
        for cand in "$ROOT/../milotic" "$HOME/Projects/milotic" "$HOME/projects/milotic"; do
            if [ -f "$cand/c_api.asm" ]; then MILOTIC_DIR="$(cd "$cand" && pwd)"; break; fi
        done
    fi
    if [ -n "$MILOTIC_DIR" ] && [ -f "$MILOTIC_DIR/c_api.asm" ]; then
        (cd "$ROOT" && make -f tools/defogger/build.mk defogger-studio HOST_ABI="$HOST_ABI" DEFOGGER_STUDIO_ABI="$HOST_ABI" >/dev/null)
        STUDIO="$ROOT/defogger-studio"
    elif [ -x "$ROOT/defogger-studio" ]; then
        STUDIO="$ROOT/defogger-studio"
    else
        echo "FAIL: defogger-studio binary unavailable" >&2
        exit 1
    fi
fi
test -x "$STUDIO" || { echo "FAIL: defogger-studio not executable: $STUDIO" >&2; exit 1; }

python3 - "$ROOT" "$SAP" "$STUDIO" "$TMP" "$HOST_ABI" <<'PY'
import os, subprocess, sys

ROOT, SAP, STUDIO, TMP, HOST_ABI = sys.argv[1:6]
SAP_BIN = os.path.join(ROOT, "sapphire")
if not os.path.exists(SAP_BIN):
    SAP_BIN = SAP

def render(cwd, config_path, binpath, out, *extra):
    cmd = [STUDIO, binpath]
    if config_path:
        cmd += ["--config", config_path]
    cmd += ["--tab", "disas", "--width", "640", "--height", "480"] + list(extra)
    cmd += ["--headless-ppm", out]
    subprocess.run(cmd, cwd=cwd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return open(out, "rb").read()

# Build a config tree with [defogger] defaults (theme + fonts) and optional custom relative font pack
base = os.path.join(TMP, "studiocfg")
proj = os.path.join(base, "proj")
sub = os.path.join(proj, "sub")
assets = os.path.join(base, "assets")
os.makedirs(sub, exist_ok=True)
os.makedirs(assets, exist_ok=True)

font_src = "/home/sky/Projects/milotic/assets/fonts.glyf"
have_font = os.path.isfile(font_src)
font_rel = "../assets/fonts.glyf"
if have_font:
    os.symlink(font_src, os.path.join(assets, "fonts.glyf"))
    fonts_val = font_rel
else:
    fonts_val = "embedded"

light_cfg = os.path.join(proj, "sapphire.toml")
open(light_cfg, "w").write(f"""[packages]
defogger = "tools/defogger"

[defogger]
theme = "light"
fonts = "{fonts_val}"
""")

# Auto-discovery from nested cwd: theme light + custom/embedded fonts become defaults
auto_light = render(sub, None, SAP_BIN, os.path.join(TMP, "st_auto_light.ppm"))
tail_explicit = ["--fonts", font_src] if have_font else []
explicit_light = render(sub, None, SAP_BIN, os.path.join(TMP, "st_exp_light.ppm"), "--light", *tail_explicit)
assert auto_light == explicit_light, "sapphire.toml [defogger] theme+fonts defaults did not match explicit --light/--fonts"

# Explicit --dark overrides [defogger] theme but config fonts still apply unless --fonts given
cfg_dark = render(sub, None, SAP_BIN, os.path.join(TMP, "st_cfg_dark.ppm"), "--dark")
exp_dark = render(sub, None, SAP_BIN, os.path.join(TMP, "st_exp_dark.ppm"), "--dark", *tail_explicit)
assert cfg_dark == exp_dark, "CLI --dark override failed to preserve config fonts / theme precedence"
assert auto_light != cfg_dark, "light and dark renders unexpectedly identical"

# Explicit --fonts overrides config font path (use embedded render as a contrasting baseline)
if have_font:
    cfg_exp_font = render(sub, None, SAP_BIN, os.path.join(TMP, "st_cfg_expfont.ppm"), "--dark", "--fonts", font_src)
    assert cfg_exp_font == exp_dark, "--fonts explicit should match resolved config font path"
else:
    assert explicit_light == auto_light

# Explicit --config resolves relative [defogger] fonts path against config dir even from unrelated cwd
explicit_cfg_light = render(TMP, light_cfg, SAP_BIN, os.path.join(TMP, "st_explicit_cfg.ppm"))
assert explicit_cfg_light == explicit_light, "--config relative [defogger] font resolution mismatch"

# 0-byte ./sapphire.toml shadows parent config and --config empty.toml succeeds
clean_dir = os.path.join(TMP, "studiocfg_clean")
shadow_dir = os.path.join(proj, "empty_shadow")
os.makedirs(clean_dir, exist_ok=True)
os.makedirs(shadow_dir, exist_ok=True)
open(os.path.join(shadow_dir, "sapphire.toml"), "w").close()
clean_default = render(clean_dir, None, SAP_BIN, os.path.join(TMP, "st_clean_default.ppm"))
shadow_default = render(shadow_dir, None, SAP_BIN, os.path.join(TMP, "st_shadow_default.ppm"))
assert shadow_default == clean_default, "0-byte ./sapphire.toml failed to shadow parent [defogger]"
assert shadow_default != auto_light, "empty config unexpectedly inherited parent light theme"
empty_studio_cfg = os.path.join(TMP, "empty_studio.toml")
open(empty_studio_cfg, "w").close()
empty_cfg_render = render(clean_dir, empty_studio_cfg, SAP_BIN, os.path.join(TMP, "st_empty_cfg.ppm"))
assert empty_cfg_render == clean_default, "--config empty.toml should produce default render"
print("  PASS: 0-byte sapphire.toml shadows parent [defogger]; --config empty.toml succeeds")

# Missing --config file exits 2
missing_cfg = subprocess.run([STUDIO, SAP_BIN, "--config", "/nonexistent"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
assert missing_cfg.returncode == 2, (missing_cfg.returncode, missing_cfg.stderr)
assert "cannot open config file" in missing_cfg.stderr, missing_cfg.stderr
print("  PASS: defogger-studio --config /nonexistent exits 2")

# [defogger] fonts = "system" applies unless CLI font flag overrides
sysdir = os.path.join(TMP, "studiocfg_sys")
os.makedirs(sysdir, exist_ok=True)
sys_cfg = os.path.join(sysdir, "sapphire.toml")
open(sys_cfg, "w").write("""[defogger]
theme = "dark"
fonts = "system"
""")
sys_default = render(sysdir, None, SAP_BIN, os.path.join(TMP, "st_sys_cfg.ppm"))
sys_explicit = render(sysdir, None, SAP_BIN, os.path.join(TMP, "st_sys_exp.ppm"), "--system-fonts")
assert sys_default == sys_explicit, "sapphire.toml fonts=system did not match --system-fonts"
print("  PASS: Studio applies [defogger] theme/fonts from sapphire.toml (auto + --config) with CLI overrides")
PY

echo "=== 5. Help Output & Legacy Surface Check ==="
if [ -x "${STUDIO_BIN:-$ROOT/defogger-studio}" ]; then
    SH="${STUDIO_BIN:-$ROOT/defogger-studio}"
    HELP="$("$SH" --help 2>&1)"
    printf '%s\n' "$HELP" | grep -q "Usage: defogger-studio" || { echo "FAIL: studio --help missing usage" >&2; exit 1; }
    for grp in "Core:" "Analysis:" "Appearance:" "Headless CI:"; do
        printf '%s\n' "$HELP" | grep -q "$grp" || { echo "FAIL: studio --help missing $grp" >&2; exit 1; }
    done
    echo "  PASS: studio --help grouped (Core, Analysis, Appearance, Headless CI)"
fi

echo "=== ALL MILESTONE B CONFIG DISCOVERY & COMPRESSED CLI TESTS PASSED ==="
