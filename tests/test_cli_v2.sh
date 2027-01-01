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
	if ! grep -q -- "$kw" <<< "$HELP_OUT"; then
		fail "--help missing '$kw'"
	fi
done
ok "--help is concise ($HELP_LINES lines) and covers all 9 core verbs + v2 flags"

HELP_ALL_OUT="$("$SAPPHIRE" --help-all)"
HELP_ALL_LINES="$(printf '%s\n' "$HELP_ALL_OUT" | wc -l)"
if [ "$HELP_ALL_LINES" -le "$HELP_LINES" ]; then
	fail "--help-all should be longer than --help ($HELP_ALL_LINES <= $HELP_LINES)"
fi
if ! grep -q -- "std-manifest" <<< "$HELP_ALL_OUT"; then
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
if ! grep -q -- "# target: sysv_x64" <<< "$CHK_OUT"; then
	fail "check did not inherit multi-target [project].targets (missing sysv_x64): $CHK_OUT"
fi
if ! grep -q -- "# target: aapcs64" <<< "$CHK_OUT"; then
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
if ! grep -q -- "# prove summary:" <<< "$PROVE_NEW"; then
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
if grep -q -- "format" <<< "$CHK_OFF_OUT"; then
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
if ! grep -q -- "Usage: sapphire" <<< "$NOARG_OUT"; then
	fail "no-arg sapphire did not print concise help on stdout"
fi
ok "no-arg sapphire prints concise help on stdout (exit 0)"

# Scoped per-verb --help teaches that verb (not top-level catalog)
BLD_HELP="$("$SAPPHIRE" build --help)"
if ! grep -q -- "Examples:" <<< "$BLD_HELP"; then
	fail "sapphire build --help missing Examples section: $BLD_HELP"
fi
if grep -q -- "Core verbs:" <<< "$BLD_HELP"; then
	fail "sapphire build --help repeated top-level catalog instead of scoped help"
fi
RUN_HELP="$("$SAPPHIRE" run --help)"
if ! grep -q -- "sapphire run" <<< "$RUN_HELP"; then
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
(
	cd "$TMP/hello_m2"
	"$SAPPHIRE" build
)
if [ ! -s "$TMP/hello_m2/build/$HOST_ABI/hello_m2" ]; then
	fail "conventional src/main.hydro build did not emit build/$HOST_ABI/hello_m2"
fi
if [ ! -x "$TMP/hello_m2/build/$HOST_ABI/hello_m2" ]; then
	fail "sapphire build did not mark native executable build/$HOST_ABI/hello_m2 as executable (+x)"
fi
"$TMP/hello_m2/build/$HOST_ABI/hello_m2" >/dev/null
(
	cd "$TMP/hello_m2"
	"$SAPPHIRE" run
)
ok "sapphire new project + conventional src/main.hydro build (+x executable directly) & run work end-to-end"

# Conventional src/main.asm project: build (+x), direct execution, run, inspect plan, and serve plan
mkdir -p "$TMP/hello_asm/src"
cat > "$TMP/hello_asm/sapphire.toml" <<'EOF'
[project]
name = "hello_asm"
EOF
cat > "$TMP/hello_asm/src/main.asm" <<'EOF'
import "std/host_exe.asm" as host
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		let ret0 @ abi.ret0
		ret0 = 0
		ret
	end
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
(
	cd "$TMP/hello_asm"
	"$SAPPHIRE" build
)
if [ ! -s "$TMP/hello_asm/build/$HOST_ABI/hello_asm" ] || [ ! -x "$TMP/hello_asm/build/$HOST_ABI/hello_asm" ]; then
	fail "conventional src/main.asm build did not emit executable build/$HOST_ABI/hello_asm"
fi
"$TMP/hello_asm/build/$HOST_ABI/hello_asm"
(
	cd "$TMP/hello_asm"
	"$SAPPHIRE" run
)
ASM_PLAN_JSON="$(cd "$TMP/hello_asm" && "$SAPPHIRE" inspect plan --json)"
if ! grep -q -- '"entry_origin":"convention"' <<< "$ASM_PLAN_JSON" || ! grep -q -- '"is_hydro":false' <<< "$ASM_PLAN_JSON"; then
	fail "conventional src/main.asm inspect plan --json unexpected: $ASM_PLAN_JSON"
fi
ASM_PLAN_SRV="$(cd "$TMP/hello_asm" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{}}\n' | "$SAPPHIRE" serve)"
if ! grep -Fq -- "$ASM_PLAN_JSON" <<< "$ASM_PLAN_SRV"; then
	fail "serve plan JSON did not match CLI inspect plan --json for src/main.asm"
fi
# Raw flat binary and object files must NOT be marked executable; Mach-O 64 cross-target MUST be marked executable
"$SAPPHIRE" build -t "$HOST_ABI" -o "$TMP/hello_asm/raw.bin" - <<< $'nop\n'
if [ -x "$TMP/hello_asm/raw.bin" ]; then
	fail "raw flat binary was unexpectedly marked executable"
fi
printf 'region text, align=16\nexport main\nmain:\n\tdo\n\t\tret\n\tend\nend\n' > "$TMP/hello_asm/obj.asm"
"$SAPPHIRE" build -t "$HOST_ABI" --emit obj -o "$TMP/hello_asm/obj.o" "$TMP/hello_asm/obj.asm"
if [ -x "$TMP/hello_asm/obj.o" ]; then
	fail "object file was unexpectedly marked executable"
fi
(
	cd "$TMP/hello_asm"
	"$SAPPHIRE" build -t darwin_a64 -o "$TMP/hello_asm/macho.bin" src/main.asm
)
if [ ! -x "$TMP/hello_asm/macho.bin" ]; then
	fail "Mach-O 64 executable was not marked executable"
fi
# Rebuilding an existing executable path as raw/object clears stale +x; cache-hit rebuild restores +x
cp "$TMP/hello_asm/macho.bin" "$TMP/hello_asm/overwrite.bin"
chmod +x "$TMP/hello_asm/overwrite.bin"
"$SAPPHIRE" build -t "$HOST_ABI" -o "$TMP/hello_asm/overwrite.bin" - <<< $'nop\n'
if [ -x "$TMP/hello_asm/overwrite.bin" ]; then
	fail "stale +x survived non-executable raw rebuild"
fi
chmod +x "$TMP/hello_asm/overwrite.bin"
"$SAPPHIRE" build -t "$HOST_ABI" --emit obj -o "$TMP/hello_asm/overwrite.bin" "$TMP/hello_asm/obj.asm"
if [ -x "$TMP/hello_asm/overwrite.bin" ]; then
	fail "stale +x survived --emit obj rebuild"
fi
rm -f "$TMP/hello_asm/build/$HOST_ABI/hello_asm"
(
	cd "$TMP/hello_asm"
	"$SAPPHIRE" build --cache-report "$TMP/hello_asm/cache.json"
)
if [ ! -x "$TMP/hello_asm/build/$HOST_ABI/hello_asm" ]; then
	fail "cached rebuild of src/main.asm did not preserve +x"
fi
if ! grep -q -- '"image_hit":true' "$TMP/hello_asm/cache.json"; then
	fail "cached rebuild of src/main.asm did not hit image cache: $(cat "$TMP/hello_asm/cache.json")"
fi
"$TMP/hello_asm/build/$HOST_ABI/hello_asm"
# Ambiguous conventional project (both src/main.hydro and src/main.asm) must fail cleanly
mkdir -p "$TMP/both_conv/src"
printf 'nop\n' > "$TMP/both_conv/src/main.asm"
printf 'export function main(): i64\n\treturn 0\nend\n' > "$TMP/both_conv/src/main.hydro"
BOTH_ERR="$(cd "$TMP/both_conv" && "$SAPPHIRE" build 2>&1 || true)"
if (cd "$TMP/both_conv" && "$SAPPHIRE" build >/dev/null 2>&1) || ! grep -q -- "both src/main.hydro and src/main.asm" <<< "$BOTH_ERR"; then
	fail "both src/main.hydro and src/main.asm did not fail cleanly: $BOTH_ERR"
fi
if (cd "$TMP/both_conv" && "$SAPPHIRE" inspect plan >/dev/null 2>&1); then
	fail "inspect plan did not reject both src/main.hydro and src/main.asm"
fi
ok "conventional src/main.asm discovery, +x executable bits (ELF/Mach-O vs raw/obj), and dual-entry rejection verified"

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
if ! grep -q -- "project.default" <<< "$PLAN_HUM"; then
	fail "inspect plan did not report project.default origin: $PLAN_HUM"
fi
PLAN_CLI_JSON="$(cd "$TMP/multi" && "$SAPPHIRE" inspect plan boot --json)"
if ! grep -q -- '"target_origin":"bin.boot"' <<< "$PLAN_CLI_JSON"; then
	fail "inspect plan boot --json missing bin.boot target origin: $PLAN_CLI_JSON"
fi
PLAN_SRV_JSON="$(cd "$TMP/multi" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{"bin":"boot"}}\n' | "$SAPPHIRE" serve)"
if ! grep -Fq -- "$PLAN_CLI_JSON" <<< "$PLAN_SRV_JSON"; then
	fail "serve plan JSON did not match CLI inspect plan --json: srv=$PLAN_SRV_JSON cli=$PLAN_CLI_JSON"
fi
ok "sapphire inspect plan (human + JSON) matches sapphire serve plan RPC"

# Multi-bin without default builds all [bin.*] targets, plans all, and refuses sapphire run
mkdir -p "$TMP/ambig/src"
cp "$TMP/hello_asm/src/main.asm" "$TMP/ambig/src/a.asm"
cp "$TMP/hello_m2/src/main.hydro" "$TMP/ambig/src/b.hydro"
cat > "$TMP/ambig/sapphire.toml" <<'EOF'
[bin.alpha]
entry = "src/a.asm"

[bin.beta]
entry = "src/b.hydro"
EOF
(
	cd "$TMP/ambig"
	"$SAPPHIRE" build
)
if [ ! -x "$TMP/ambig/build/$HOST_ABI/alpha" ] || [ ! -x "$TMP/ambig/build/$HOST_ABI/beta" ]; then
	fail "multi-bin sapphire build without default did not emit executable alpha and beta"
fi
"$TMP/ambig/build/$HOST_ABI/alpha"
"$TMP/ambig/build/$HOST_ABI/beta"
# Multi-bin inspect plan (human + JSON) and serve plan RPC parity
MPLAN_HUM="$(cd "$TMP/ambig" && "$SAPPHIRE" inspect plan)"
if ! grep -q -- "bin:      alpha" <<< "$MPLAN_HUM" || ! grep -q -- "bin:      beta" <<< "$MPLAN_HUM"; then
	fail "multi-bin inspect plan human output missing alpha/beta: $MPLAN_HUM"
fi
MPLAN_JSON="$(cd "$TMP/ambig" && "$SAPPHIRE" inspect plan --json)"
if ! grep -q -- '"plans":\[' <<< "$MPLAN_JSON" || ! grep -q -- '"bin":"alpha"' <<< "$MPLAN_JSON" || ! grep -q -- '"bin":"beta"' <<< "$MPLAN_JSON"; then
	fail "multi-bin inspect plan --json missing plans array: $MPLAN_JSON"
fi
MPLAN_SRV="$(cd "$TMP/ambig" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{}}\n' | "$SAPPHIRE" serve)"
if ! grep -Fq -- "$MPLAN_JSON" <<< "$MPLAN_SRV"; then
	fail "serve plan JSON did not match multi-bin CLI inspect plan --json: srv=$MPLAN_SRV cli=$MPLAN_JSON"
fi
# Explicit --all builds all bins even when [project].default is set (and matches serve {"all":true})
(
	cd "$TMP/multi"
	"$SAPPHIRE" build --all
)
if [ ! -s "$TMP/multi/build/$HOST_ABI/viewer" ] || [ ! -s "$TMP/multi/build/boot.bin" ]; then
	fail "sapphire build --all with [project].default did not build both viewer and boot"
fi
ALL_PLAN_JSON="$(cd "$TMP/multi" && "$SAPPHIRE" inspect plan --all --json)"
ALL_PLAN_SRV="$(cd "$TMP/multi" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{"all":true}}\n' | "$SAPPHIRE" serve)"
if ! grep -Fq -- "$ALL_PLAN_JSON" <<< "$ALL_PLAN_SRV"; then
	fail "serve plan all:true JSON did not match CLI inspect plan --all --json"
fi
# Multi-bin refusal cases: run without default, --all with explicit input, --all with no bins, single-output -o, sidecar collision
AMBIG_ERR="$(cd "$TMP/ambig" && "$SAPPHIRE" run 2>&1 || true)"
if (cd "$TMP/ambig" && "$SAPPHIRE" run >/dev/null 2>&1) || ! grep -q -- "alpha" <<< "$AMBIG_ERR" || ! grep -q -- "beta" <<< "$AMBIG_ERR"; then
	fail "ambiguous multi-bin run did not refuse and list available binaries: $AMBIG_ERR"
fi
if (cd "$TMP/ambig" && "$SAPPHIRE" build --all alpha >/dev/null 2>&1); then
	fail "sapphire build --all alpha should have failed"
fi
if (cd "$TMP/hello_asm" && "$SAPPHIRE" build --all >/dev/null 2>&1); then
	fail "sapphire build --all with no [bin.*] should have failed"
fi
if (cd "$TMP/ambig" && "$SAPPHIRE" build -o "$TMP/ambig/one.bin" >/dev/null 2>&1); then
	fail "multi-bin build with -o should have failed"
fi
if (cd "$TMP/ambig" && "$SAPPHIRE" inspect plan -o "$TMP/ambig/one.bin" >/dev/null 2>&1); then
	fail "multi-bin inspect plan with -o should have failed"
fi
mkdir -p "$TMP/sc_collide/src"
printf 'nop\n' > "$TMP/sc_collide/src/a.asm"
printf 'nop\n' > "$TMP/sc_collide/src/b.asm"
cat > "$TMP/sc_collide/sapphire.toml" <<'EOF'
[bin.a]
entry = "src/a.asm"
out = "build/foo"
sidecar = true

[bin.b]
entry = "src/b.asm"
out = "build/foo.defogger"
EOF
if (cd "$TMP/sc_collide" && "$SAPPHIRE" build --debug >/dev/null 2>&1); then
	fail "multi-bin build --debug did not reject primary/sidecar collision"
fi
if (cd "$TMP/sc_collide" && "$SAPPHIRE" inspect plan >/dev/null 2>&1); then
	fail "multi-bin inspect plan did not reject primary/sidecar collision"
fi
if (cd "$TMP/sc_collide" && "$SAPPHIRE" inspect plan --json >/dev/null 2>&1); then
	fail "multi-bin inspect plan --json did not reject primary/sidecar collision"
fi
SC_SRV="$(cd "$TMP/sc_collide" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{}}\n' | "$SAPPHIRE" serve)"
if ! grep -q -- '"error":' <<< "$SC_SRV"; then
	fail "serve plan RPC did not reject primary/sidecar collision: $SC_SRV"
fi
# Multi-bin output colliding with another bin's entry source must be rejected without clobbering source
mkdir -p "$TMP/entry_collide/src"
printf 'nop\n' > "$TMP/entry_collide/src/a.asm"
printf 'nop\n' > "$TMP/entry_collide/src/b.asm"
cat > "$TMP/entry_collide/sapphire.toml" <<'EOF'
[bin.a]
entry = "src/a.asm"
out = "src/b.asm"

[bin.b]
entry = "src/b.asm"
out = "build/b.bin"
EOF
if (cd "$TMP/entry_collide" && "$SAPPHIRE" build >/dev/null 2>&1); then
	fail "multi-bin build did not reject output colliding with another bin's entry"
fi
if [ "$(cat "$TMP/entry_collide/src/b.asm")" != "nop" ]; then
	fail "multi-bin build clobbered src/b.asm despite collision"
fi
if (cd "$TMP/entry_collide" && "$SAPPHIRE" inspect plan >/dev/null 2>&1); then
	fail "multi-bin inspect plan did not reject output colliding with another bin's entry"
fi
# Mixed-target multi-bin state isolation: raw x86 bin followed by default host ABI executable bin
mkdir -p "$TMP/mixed_bins/src"
printf 'nop\n' > "$TMP/mixed_bins/src/raw.asm"
cp "$TMP/hello_asm/src/main.asm" "$TMP/mixed_bins/src/app.asm"
cat > "$TMP/mixed_bins/sapphire.toml" <<'EOF'
[bin.raw]
entry = "src/raw.asm"
targets = ["x86"]

[bin.app]
entry = "src/app.asm"
EOF
(
	cd "$TMP/mixed_bins"
	"$SAPPHIRE" build
)
if [ ! -s "$TMP/mixed_bins/build/x86/raw" ] || [ -x "$TMP/mixed_bins/build/x86/raw" ]; then
	fail "mixed-target multi-bin raw output missing or unexpectedly executable"
fi
if [ ! -x "$TMP/mixed_bins/build/$HOST_ABI/app" ]; then
	fail "mixed-target multi-bin host app output not executable"
fi
"$TMP/mixed_bins/build/$HOST_ABI/app"
# Multi-bin failure on a later bin exits non-zero cleanly
mkdir -p "$TMP/fail_later/src"
printf 'nop\n' > "$TMP/fail_later/src/ok.asm"
printf 'definitely_not_a_valid_instruction_xyz\n' > "$TMP/fail_later/src/bad.asm"
cat > "$TMP/fail_later/sapphire.toml" <<'EOF'
[bin.first]
entry = "src/ok.asm"

[bin.second]
entry = "src/bad.asm"
EOF
if (cd "$TMP/fail_later" && "$SAPPHIRE" build >/dev/null 2>&1); then
	fail "multi-bin build succeeded despite failure in second bin"
fi
# Raw target (x86/aarch64) plan/build output parity and invalid TOML target rejection in inspect plan
mkdir -p "$TMP/rawtgt/src"
printf 'nop\n' > "$TMP/rawtgt/src/a.asm"
cat > "$TMP/rawtgt/sapphire.toml" <<'EOF'
[bin.a]
entry = "src/a.asm"
targets = ["x86"]
EOF
RAW_PLAN="$(cd "$TMP/rawtgt" && "$SAPPHIRE" inspect plan --json)"
if ! grep -q -- '"target":"x86"' <<< "$RAW_PLAN" || ! grep -q -- '"out":"build/x86/a"' <<< "$RAW_PLAN"; then
	fail "raw target inspect plan unexpected: $RAW_PLAN"
fi
(cd "$TMP/rawtgt" && "$SAPPHIRE" build)
if [ ! -s "$TMP/rawtgt/build/x86/a" ]; then
	fail "raw target build did not emit planned build/x86/a"
fi
CLI_RAW_PLAN="$(cd "$TMP/rawtgt" && "$SAPPHIRE" inspect plan -t aarch64 --json)"
if ! grep -q -- '"target":"aarch64"' <<< "$CLI_RAW_PLAN" || ! grep -q -- '"out":"build/aarch64/a"' <<< "$CLI_RAW_PLAN"; then
	fail "CLI raw target -t aarch64 inspect plan unexpected: $CLI_RAW_PLAN"
fi
mkdir -p "$TMP/badtgt/src"
printf 'nop\n' > "$TMP/badtgt/src/a.asm"
cat > "$TMP/badtgt/sapphire.toml" <<'EOF'
[bin.a]
entry = "src/a.asm"
targets = ["not_a_real_target"]
EOF
if (cd "$TMP/badtgt" && "$SAPPHIRE" inspect plan >/dev/null 2>&1); then
	fail "inspect plan accepted invalid TOML target"
fi
ok "multi-bin build/plan/serve (--all, auto-all, sidecar collision, raw targets, run refusal) verified"

# Multi-RPC warm serve session: consecutive plan RPCs do not concatenate stale output or leak target
MULTI_SRV="$(cd "$TMP/multi" && printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{"bin":"boot","target":"aapcs64"}}\n{"jsonrpc":"2.0","id":2,"method":"plan","params":{"bin":"boot"}}\n' | "$SAPPHIRE" serve)"
SECOND_LINE="$(tail -n 1 <<< "$MULTI_SRV")"
if ! grep -q -- '"target":"sysv_x64"' <<< "$SECOND_LINE"; then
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
