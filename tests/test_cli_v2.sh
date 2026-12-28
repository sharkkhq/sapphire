#!/usr/bin/env bash
# tests/test_cli_v2.sh — Verify sapphire.toml v2 & compressed sapphire CLI surface
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"

TMP="$(mktemp -d /tmp/opencode/sapphire_cli_v2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; exit 1; }

echo "=== 1. --help (concise) vs --help-all (full) ==="
HELP_OUT="$("$SAPPHIRE" --help)"
HELP_LINES="$(printf '%s\n' "$HELP_OUT" | wc -l)"
if [ "$HELP_LINES" -gt 45 ]; then
	fail "--help too long ($HELP_LINES lines, expected <= 45)"
fi
for kw in "build" "check" "fix" "test" "inspect" "new" "exe" "serve" "version" "--profile" "--debug" "--help-all" "sapphire.toml"; do
	if ! printf '%s\n' "$HELP_OUT" | grep -q -- "$kw"; then
		fail "--help missing '$kw'"
	fi
done
ok "--help is concise ($HELP_LINES lines) and covers all 9 core verbs + v2 flags"

HELP_ALL_OUT="$("$SAPPHIRE" --help-all)"
HELP_ALL_LINES="$(printf '%s\n' "$HELP_ALL_OUT" | wc -l)"
if [ "$HELP_ALL_LINES" -le "$HELP_LINES" ]; then
	fail "--help-all should be longer than --help ($HELP_ALL_LINES <= $HELP_LINES)"
fi
if ! printf '%s\n' "$HELP_ALL_OUT" | grep -q -- "std-manifest"; then
	fail "--help-all missing full catalog entries"
fi
ok "--help-all prints full legacy/advanced option catalog ($HELP_ALL_LINES lines)"

echo "=== 2. sapphire.toml v2 ([project], [check], [tools], [defogger], [bin.<name>]) ==="
mkdir -p "$TMP/v2proj/inc" "$TMP/v2proj/src" "$TMP/v2proj/build"
cat > "$TMP/v2proj/inc/defs.asm" <<'EOF'
MAGIC_V2 = 0x55AA1234
EOF
cat > "$TMP/v2proj/src/app.asm" <<'EOF'
include "defs.asm" as defs

contract add_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, flags
	stack_max 0
	stack_net 0
end

add_one:
	do
		let a @ abi.arg0, r @ abi.ret0
		a += 1
		r := a
		ret
	end

dword defs.MAGIC_V2
EOF
cat > "$TMP/v2proj/sapphire.toml" <<'EOF'
[project]
name = "v2demo"
targets = ["sysv_x64", "aapcs64"]
opt = "safe"
prune = false
include = ["inc"]

[check]
profile = "strict"
failures_only = true

[tools]
hydro = "./hydro"
unown = "./unown"
sapphire = "./sapphire"

[defogger]
theme = "dark"
fonts = "mono"
notes = "demo"

[bin.app]
entry = "src/app.asm"
out = "build/app.bin"
targets = "sysv_x64"
sidecar = true
EOF

(
	cd "$TMP/v2proj"
	"$SAPPHIRE" build app
)
if [ ! -s "$TMP/v2proj/build/app.bin" ]; then
	fail "sapphire build app did not produce build/app.bin"
fi
if [ ! -s "$TMP/v2proj/build/app.bin.defogger" ]; then
	fail "sapphire build app with sidecar=true did not produce build/app.bin.defogger"
fi
ok "sapphire build <bin_name> resolves [bin.app], include=[inc], and sidecar=true"

# Sole [bin.*] 0-arg build + explicit CLI -o override
(
	cd "$TMP/v2proj"
	"$SAPPHIRE" build -o "$TMP/v2proj/build/override.bin"
)
if [ ! -s "$TMP/v2proj/build/override.bin" ]; then
	fail "0-arg sapphire build with sole [bin.app] and -o override failed"
fi
ok "0-arg sapphire build resolves sole [bin.*] and respects CLI -o override"

# --debug auto-sidecar on direct .asm build
(
	cd "$TMP/v2proj"
	"$SAPPHIRE" build --debug src/app.asm -o "$TMP/v2proj/build/dbg.bin"
)
if [ ! -s "$TMP/v2proj/build/dbg.bin.defogger" ]; then
	fail "sapphire build --debug did not emit dbg.bin.defogger"
fi
ok "sapphire build --debug auto-emits <out>.defogger sidecar"

echo "=== 3. sapphire.toml v2 negative validation ==="
neg_v2() {
	local name="$1"
	local body="$2"
	local d="$TMP/neg_$name"
	mkdir -p "$d"
	printf '%s\n' "$body" > "$d/sapphire.toml"
	printf 'nop\n' > "$d/ok.asm"
	if (cd "$d" && "$SAPPHIRE" build --target sysv_x64 ok.asm -o out.bin 2>/dev/null); then
		fail "accepted invalid sapphire.toml ($name)"
	fi
}
neg_v2 "other_sec" '[other]'
neg_v2 "top_kv" 'foo = "bar"'
neg_v2 "bad_proj_key" $'[project]\nbogus = "1"'
neg_v2 "bad_opt_val" $'[project]\nopt = "turbo"'
neg_v2 "bad_chk_prof" $'[check]\nprofile = "ultra"'
neg_v2 "bad_bool" $'[check]\nlint = maybe'
neg_v2 "dup_bin" $'[bin.a]\nentry = "ok.asm"\n[bin.a]\nentry = "ok.asm"'
neg_v2 "bad_bin_name" $'[bin.123bad]\nentry = "ok.asm"'
ok "All 8 v2 negative sapphire.toml cases rejected cleanly"

echo "=== 4. check --profile fast|strict|stdlib + [check] defaults + --prove ==="
# Verify [project].targets (multi-target) + [check] profile=strict + failures_only=true inherited
CHK_OUT="$(cd "$TMP/v2proj" && "$SAPPHIRE" check src/app.asm)"
if ! printf '%s\n' "$CHK_OUT" | grep -q "# target: sysv_x64"; then
	fail "check did not inherit multi-target [project].targets (missing sysv_x64): $CHK_OUT"
fi
if ! printf '%s\n' "$CHK_OUT" | grep -q "# target: aapcs64"; then
	fail "check did not inherit multi-target [project].targets (missing aapcs64): $CHK_OUT"
fi
ok "sapphire check inherits [project].targets and [check] profile=strict"

# Explicit --profile fast|strict|stdlib
(cd "$TMP/v2proj" && "$SAPPHIRE" check --target sysv_x64 --profile fast src/app.asm >/dev/null)
(cd "$TMP/v2proj" && "$SAPPHIRE" check --target sysv_x64 --profile strict src/app.asm >/dev/null)
ok "sapphire check --profile fast|strict passes"

# Bad formatting file fails --profile strict, passes --profile fast, fixed by fix --fmt-only --write
cat > "$TMP/v2proj/src/badfmt.asm" <<'EOF'
add_two:
	do
        let a @ abi.arg0, r @ abi.ret0
		a += 2
		r := a
		ret
	end
EOF
if (cd "$TMP/v2proj" && "$SAPPHIRE" check --target sysv_x64 --profile strict src/badfmt.asm >/dev/null 2>&1); then
	fail "--profile strict should fail on space-indented badfmt.asm"
fi
(cd "$TMP/v2proj" && "$SAPPHIRE" check --target sysv_x64 --profile fast src/badfmt.asm >/dev/null)
(cd "$TMP/v2proj" && "$SAPPHIRE" fix --target sysv_x64 --fmt-only --diff src/badfmt.asm >/dev/null)
(cd "$TMP/v2proj" && "$SAPPHIRE" fix --target sysv_x64 --fmt-only --write src/badfmt.asm >/dev/null)
(cd "$TMP/v2proj" && "$SAPPHIRE" check --target sysv_x64 --profile strict src/badfmt.asm >/dev/null)
ok "sapphire fix --fmt-only --diff / --write fixes formatting and passes --profile strict"

# --profile stdlib on a freestanding std/ library (auto-enables --check-unemitted --std-pin)
"$SAPPHIRE" check --target sysv_x64 --profile stdlib --failures-only -S "$ROOT/std" "$ROOT/std/mem.hydro" >/dev/null
ok "sapphire check --profile stdlib validates std/mem.hydro"

# check --prove routes to verify.run_prove_cmd (using --emit-smt so it works with or without z3)
cat > "$TMP/v2proj/src/prove_ok.asm" <<'EOF'
contract id_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0
	stack_max 0
	stack_net 0
	ensures   abi.ret0 == abi.arg0
end

id_fn:
	do
		let x @ abi.arg0, r @ abi.ret0
		r := x
		ret
	end
EOF
PROVE_NEW="$(cd "$TMP/v2proj" && "$SAPPHIRE" check --prove --target sysv_x64 src/prove_ok.asm 2>&1 || true)"
PROVE_OLD="$(cd "$TMP/v2proj" && "$SAPPHIRE" prove --target sysv_x64 src/prove_ok.asm 2>&1 || true)"
if ! printf '%s\n' "$PROVE_NEW" | grep -q "# prove summary:"; then
	fail "sapphire check --prove did not route to formal prover: $PROVE_NEW"
fi
if [ "$PROVE_NEW" != "$PROVE_OLD" ]; then
	fail "sapphire check --prove differs from sapphire prove"
fi
ok "sapphire check --prove routes cleanly to formal prover (identical to sapphire prove)"

echo "=== 5. Grouped verbs: exe, inspect, new + legacy backward compatibility ==="
# Build a minimal EXE1 binary to test `sapphire exe inspect` and `sapphire exe status`
cat > "$TMP/tiny_exe.asm" <<'EOF'
export _start
region text, exec, align=16
_start:
	do
		ret
	end
end
EOF
"$SAPPHIRE" build --target sysv_x64 --emit exe "$TMP/tiny_exe.asm" -o "$TMP/tiny.exe"

EXE_INSP="$("$SAPPHIRE" exe inspect "$TMP/tiny.exe")"
LEG_INSP="$("$SAPPHIRE" inspect "$TMP/tiny.exe")"
if [ "$EXE_INSP" != "$LEG_INSP" ]; then
	fail "sapphire exe inspect differs from legacy sapphire inspect <file.exe>"
fi
ok "sapphire exe inspect == legacy sapphire inspect <file.exe>"

"$SAPPHIRE" exe status "$TMP/tiny.exe" -S "$ROOT/std" >/dev/null
ok "sapphire exe status works"

# inspect api / abi / ident / disasm
API_NEW="$("$SAPPHIRE" inspect api --filter mem -S "$ROOT/std")"
API_OLD="$("$SAPPHIRE" api --filter mem -S "$ROOT/std")"
if [ "$API_NEW" != "$API_OLD" ]; then
	fail "sapphire inspect api differs from legacy sapphire api"
fi
ok "sapphire inspect api == legacy sapphire api"

ABI_NEW="$("$SAPPHIRE" inspect abi --target sysv_x64 --json)"
ABI_OLD="$("$SAPPHIRE" query abi --target sysv_x64 --json)"
if [ "$ABI_NEW" != "$ABI_OLD" ]; then
	fail "sapphire inspect abi differs from legacy sapphire query abi"
fi
ok "sapphire inspect abi == legacy sapphire query abi"

DIS_NEW="$("$SAPPHIRE" inspect disasm --target sysv_x64 "$TMP/v2proj/build/app.bin")"
DIS_OLD="$("$SAPPHIRE" disasm --target sysv_x64 "$TMP/v2proj/build/app.bin")"
if [ "$DIS_NEW" != "$DIS_OLD" ]; then
	fail "sapphire inspect disasm differs from legacy sapphire disasm"
fi
ok "sapphire inspect disasm == legacy sapphire disasm"

# new routine == legacy scaffold routine
NEW_OUT="$("$SAPPHIRE" new routine demo_fn --in 1 --out 1)"
SCF_OUT="$("$SAPPHIRE" scaffold routine demo_fn --in 1 --out 1)"
if [ "$NEW_OUT" != "$SCF_OUT" ]; then
	fail "sapphire new routine differs from legacy sapphire scaffold routine"
fi
ok "sapphire new routine == legacy sapphire scaffold routine"

# Adversarial regression checks (Hydrogen audit):
# 1. sapphire fix --fmt-only on real file (must load in_path cleanly without crash)
mkdir -p "$TMP/fmtproj"
cat > "$TMP/fmtproj/badfmt.asm" <<'EOF'
_start:
    do
        ret
    end
EOF
"$SAPPHIRE" fix --fmt-only --diff --target sysv_x64 "$TMP/fmtproj/badfmt.asm" >/dev/null
ok "sapphire fix --fmt-only --diff runs cleanly with initialized in_path"

# 2. [check] profile = "strict" with explicit lint = false, fmt = false clears those checks
mkdir -p "$TMP/chk_off"
cat > "$TMP/chk_off/sapphire.toml" <<'EOF'
[project]
targets = ["sysv_x64"]

[check]
profile = "strict"
lint = false
fmt = false
EOF
cp "$TMP/fmtproj/badfmt.asm" "$TMP/chk_off/badfmt.asm"
CHK_OFF_OUT="$(cd "$TMP/chk_off" && "$SAPPHIRE" check badfmt.asm 2>&1)"
if printf '%s\n' "$CHK_OFF_OUT" | grep -q "format"; then
	fail "[check] fmt = false did not disable fmt check under profile = strict: $CHK_OFF_OUT"
fi
ok "[check] explicit lint = false / fmt = false overrides profile = strict"

# 3. Empty string entry = "" and empty array targets = [] rejected cleanly
mkdir -p "$TMP/empty_entry"
printf '[bin.app]\nentry = ""\n' > "$TMP/empty_entry/sapphire.toml"
printf 'nop\n' > "$TMP/empty_entry/ok.asm"
if (cd "$TMP/empty_entry" && "$SAPPHIRE" build --target sysv_x64 ok.asm -o out.bin 2>/dev/null); then
	fail "accepted empty entry = \"\" in sapphire.toml"
fi
mkdir -p "$TMP/empty_arr"
printf '[project]\ntargets = []\n' > "$TMP/empty_arr/sapphire.toml"
printf 'nop\n' > "$TMP/empty_arr/ok.asm"
if (cd "$TMP/empty_arr" && "$SAPPHIRE" build --target sysv_x64 ok.asm -o out.bin 2>/dev/null); then
	fail "accepted empty array targets = [] in sapphire.toml"
fi
ok "empty string and empty array in sapphire.toml rejected cleanly"

echo "=== 6. Milestone 2 CLI: no-arg help, scoped help, new project, run, fmt, inspect plan, serve plan ==="
# No-arg sapphire prints concise help on stdout and exits 0
NOARG_OUT="$("$SAPPHIRE")"
if ! printf '%s\n' "$NOARG_OUT" | grep -q "Usage: sapphire"; then
	fail "no-arg sapphire did not print concise help on stdout"
fi
ok "no-arg sapphire prints concise help on stdout (exit 0)"

# Scoped per-verb --help teaches that verb (not top-level catalog)
BLD_HELP="$("$SAPPHIRE" build --help)"
if ! printf '%s\n' "$BLD_HELP" | grep -q "Examples:"; then
	fail "sapphire build --help missing Examples section: $BLD_HELP"
fi
if printf '%s\n' "$BLD_HELP" | grep -q "Core verbs:"; then
	fail "sapphire build --help repeated top-level catalog instead of scoped help"
fi
RUN_HELP="$("$SAPPHIRE" run --help)"
if ! printf '%s\n' "$RUN_HELP" | grep -q "sapphire run"; then
	fail "sapphire run --help missing scoped run help"
fi
ok "scoped per-verb --help teaches build/run without repeating top-level catalog"

# sapphire new project <name> + conventional src/main.hydro build & run
(
	cd "$TMP"
	"$SAPPHIRE" new project hello_m2 >/dev/null
)
if [ ! -f "$TMP/hello_m2/sapphire.toml" ] || [ ! -f "$TMP/hello_m2/src/main.hydro" ]; then
	fail "sapphire new project hello_m2 did not create manifest and src/main.hydro"
fi
if (cd "$TMP" && "$SAPPHIRE" new project hello_m2 >/dev/null 2>&1); then
	fail "sapphire new project overwrote existing directory"
fi
(
	cd "$TMP/hello_m2"
	"$SAPPHIRE" build
	"$SAPPHIRE" run
)
# Dynamic host ABI detection (portable across sysv_x64, aapcs64, darwin_a64)
HOST_ARCH="$(uname -m)"
HOST_OS="$(uname -s)"
if [ "$HOST_OS" = "Darwin" ] && [ "$HOST_ARCH" = "arm64" ]; then
	HOST_ABI="darwin_a64"
	FOREIGN_ABI="sysv_x64"
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	HOST_ABI="aapcs64"
	FOREIGN_ABI="sysv_x64"
else
	HOST_ABI="sysv_x64"
	FOREIGN_ABI="aapcs64"
fi
if [ ! -s "$TMP/hello_m2/build/$HOST_ABI/hello_m2" ]; then
	fail "conventional src/main.hydro build did not emit build/$HOST_ABI/hello_m2"
fi
ok "sapphire new project + conventional src/main.hydro build & run work end-to-end"

# sapphire run refuses non-host target, raw arch target, and non-executable emit
if (cd "$TMP/hello_m2" && "$SAPPHIRE" run -t "$FOREIGN_ABI" >/dev/null 2>&1); then
	fail "sapphire run accepted non-host target $FOREIGN_ABI on $HOST_ABI"
fi
if (cd "$TMP/hello_m2" && "$SAPPHIRE" run -t aarch64 >/dev/null 2>&1); then
	fail "sapphire run accepted raw arch target -t aarch64"
fi
if (cd "$TMP/hello_m2" && "$SAPPHIRE" run --emit obj >/dev/null 2>&1); then
	fail "sapphire run accepted non-executable --emit obj"
fi
ok "sapphire run refuses non-host targets, raw arch targets, and non-executable formats"

# Argumentless fmt outside a project exits non-zero cleanly (no null deref)
if (cd "$TMP" && "$SAPPHIRE" fmt >/dev/null 2>&1); then
	fail "argumentless sapphire fmt outside a project should exit non-zero"
fi
ok "argumentless sapphire fmt without input fails cleanly (no crash)"

# sapphire fmt alias
cp "$TMP/fmtproj/badfmt.asm" "$TMP/fmtproj/badfmt2.asm"
"$SAPPHIRE" fmt --diff --target sysv_x64 "$TMP/fmtproj/badfmt2.asm" >/dev/null
"$SAPPHIRE" fmt --write --target sysv_x64 "$TMP/fmtproj/badfmt2.asm" >/dev/null
"$SAPPHIRE" check --target sysv_x64 --profile strict "$TMP/fmtproj/badfmt2.asm" >/dev/null
ok "sapphire fmt --diff / --write formats cleanly"

# sapphire inspect plan (human + JSON) + serve plan parity + [project].default + multi-bin listing
mkdir -p "$TMP/multi/src"
printf 'nop\n' > "$TMP/multi/src/a.asm"
printf 'nop\n' > "$TMP/multi/src/b.asm"
cat > "$TMP/multi/sapphire.toml" <<'EOF'
[project]
name = "studio"
default = "viewer"
opt = "safe"

[bin.viewer]
entry = "src/a.asm"
sidecar = true

[bin.boot]
entry = "src/b.asm"
targets = ["sysv_x64"]
out = "build/boot.bin"
EOF
PLAN_HUM="$(cd "$TMP/multi" && "$SAPPHIRE" inspect plan)"
if ! printf '%s\n' "$PLAN_HUM" | grep -q "project.default"; then
	fail "inspect plan did not report project.default origin: $PLAN_HUM"
fi
PLAN_CLI_JSON="$(cd "$TMP/multi" && "$SAPPHIRE" inspect plan boot --json)"
if ! printf '%s\n' "$PLAN_CLI_JSON" | grep -q '"target_origin":"bin.boot"'; then
	fail "inspect plan boot --json missing bin.boot target origin: $PLAN_CLI_JSON"
fi
PLAN_SRV_JSON="$(cd "$TMP/multi" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{"bin":"boot"}}\n' | "$SAPPHIRE" serve)"
if ! printf '%s\n' "$PLAN_SRV_JSON" | grep -Fq "$PLAN_CLI_JSON"; then
	fail "serve plan JSON did not match CLI inspect plan --json: srv=$PLAN_SRV_JSON cli=$PLAN_CLI_JSON"
fi
ok "sapphire inspect plan (human + JSON) matches sapphire serve plan RPC"

# Multi-bin without default lists valid binary names
mkdir -p "$TMP/ambig/src"
printf 'nop\n' > "$TMP/ambig/src/a.asm"
printf 'nop\n' > "$TMP/ambig/src/b.asm"
cat > "$TMP/ambig/sapphire.toml" <<'EOF'
[bin.alpha]
entry = "src/a.asm"

[bin.beta]
entry = "src/b.asm"
EOF
AMBIG_ERR="$(cd "$TMP/ambig" && "$SAPPHIRE" build 2>&1 || true)"
if ! printf '%s\n' "$AMBIG_ERR" | grep -q "alpha" || ! printf '%s\n' "$AMBIG_ERR" | grep -q "beta"; then
	fail "ambiguous multi-bin build did not list available binaries: $AMBIG_ERR"
fi
ok "ambiguous multi-bin build refuses and lists valid [bin.*] names"

# Multi-RPC warm serve session: consecutive plan RPCs do not concatenate stale output or leak target
MULTI_SRV="$(cd "$TMP/multi" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{"bin":"boot","target":"aapcs64"}}\n{"jsonrpc":"2.0","id":2,"method":"plan","params":{"bin":"boot"}}\n' | "$SAPPHIRE" serve)"
SECOND_LINE="$(printf '%s\n' "$MULTI_SRV" | tail -n 1)"
if ! printf '%s\n' "$SECOND_LINE" | grep -q '"target":"sysv_x64"'; then
	fail "warm serve plan RPC leaked previous target or corrupted JSON: $SECOND_LINE"
fi
ok "warm serve consecutive plan RPCs isolate ST_OUT_LEN and ST_ABI"

# Negative manifest checks: invalid default, duplicate key, colliding outputs (including non-final CSV target)
neg_v2 "bad_default" $'[project]\ndefault = "missing"\n[bin.a]\nentry = "ok.asm"'
neg_v2 "dup_key" $'[project]\nname = "a"\nname = "b"'
neg_v2 "collide_out" $'[bin.a]\nentry = "ok.asm"\nout = "build/same.bin"\n[bin.b]\nentry = "ok.asm"\nout = "build/same.bin"'
neg_v2 "collide_out_csv" $'[bin.a]\nentry = "ok.asm"\ntargets = ["sysv_x64", "aapcs64"]\nout = "build/same.bin"\n[bin.b]\nentry = "ok.asm"\ntargets = ["sysv_x64"]\nout = "build/same.bin"'
ok "invalid project.default, duplicate keys, and colliding outputs (incl. non-final CSV target) rejected cleanly"

# Empty proof selection is NOT success
if (cd "$TMP/v2proj" && "$SAPPHIRE" prove --target sysv_x64 --only nonexistent_symbol src/prove_ok.asm >/dev/null 2>&1); then
	fail "sapphire prove succeeded on empty proof selection (--only nonexistent_symbol)"
fi
ok "sapphire prove rejects empty proof selection with non-zero exit"

echo "PASS: test_cli_v2 ($PASS checks)"
