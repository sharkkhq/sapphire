#!/usr/bin/env bash
# tests/defogger/test_unified_defogger.sh — End-to-end tests for unified portable `./defogger`
# Cross-build all six host profiles, then invoke a single isolated binary.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"

TMP="$(mktemp -d /tmp/opencode/unified_defogger.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

assert_contains() {
    local hay="$1" ndl="$2" msg="$3"
    if ! grep -Fq -- "$ndl" <<< "$hay"; then
        echo "--- output ---" >&2
        echo "$hay" >&2
        echo "--------------" >&2
        fail "$msg (expected '$ndl')"
    fi
}

[ -x "$SAPPHIRE" ] || fail "sapphire not found at $SAPPHIRE"
[ -x "$DEFOGGER" ] || fail "defogger not found at $DEFOGGER"


echo "=== 1. Cross-build one Defogger root for all 64-bit ABI profiles ==="
python3 - "$SAPPHIRE" "$TMP" <<'PY_ABI'
from pathlib import Path
import struct, subprocess, sys
compiler, out = sys.argv[1], Path(sys.argv[2])
for abi in ('sysv_x64', 'aapcs64', 'darwin_x64', 'darwin_a64', 'win64_x64', 'win64_a64'):
    windows = abi.startswith('win64')
    x86 = abi.endswith('x64')
    folder = out/abi
    folder.mkdir()
    binary = folder/('defogger.exe' if windows else 'defogger')
    flags = ['--sign-macho'] if abi.startswith('darwin') else []
    subprocess.run([compiler, 'build', '-t', abi, *flags, 'tools/defogger/main.asm', '-o', binary], check=True)
    binary.chmod(0o755)
    data = binary.read_bytes()
    if windows:
        pe, = struct.unpack_from('<I', data, 60)
        assert data[:2] == b'MZ' and data[pe:pe+4] == b'PE\0\0'
        assert struct.unpack_from('<H', data, pe+4)[0] == (0x8664 if x86 else 0xaa64)
        assert (b'VirtualQueryEx\0' in data) == x86
        assert (b'DebugActiveProcess\0' in data) == x86
    elif abi.startswith('darwin'):
        assert struct.unpack_from('<II', data) == (0xfeedfacf, 0x1000007 if x86 else 0x100000c)
    else:
        assert data[:4] == b'\x7fELF' and struct.unpack_from('<H', data, 18)[0] == (62 if x86 else 183)
    assert b'defogger-linux-live\0' not in data
    assert b'defogger-windows.exe' not in data
    assert (b'allocation\0' in data and b'add|min|start|stop|report|reset|fail\0' in data) == (abi == 'sysv_x64')
    print('PASS:', abi, binary.name, len(data), 'bytes')
PY_ABI

echo "=== 2. Build tiny fixture binary + PM4 IB for portable verb checks ==="
cat > "$TMP/sample.asm" <<'EOF'
import "std/host_exe.asm" as exe

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=main)

add_two:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		r0 := a0
		r0 += a1
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		a0 = 20
		a1 = 22
		invoke add_two
		ret
	end

_text_end:
align exe.PAGE_SIZE
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
EOF

nice -n 10 "$SAPPHIRE" build --target sysv_x64 --defogger "$TMP/sample_x64.defogger" "$TMP/sample.asm" -o "$TMP/sample_x64"
nice -n 10 "$SAPPHIRE" build --target aapcs64 --defogger "$TMP/sample_a64.defogger" "$TMP/sample.asm" -o "$TMP/sample_a64"
chmod +x "$TMP/sample_x64" "$TMP/sample_a64"

# Minimal valid PM4 Type-3 NOP packet (0xC0001000)
python3 - "$TMP/ib.pm4" <<'PY'
import struct, sys
with open(sys.argv[1], "wb") as f:
    f.write(struct.pack("<II", 0xC0001000, 0x00000000))
PY

run_portable_verbs() {
    local label="$1"
    shift
    local runner=("$@")
    echo "=== Running portable verbs on $label ==="

    local out
    out="$("${runner[@]}" --help)"
    assert_contains "$out" "Usage: defogger" "$label --help branding"
    [[ $("${runner[@]}" help) == "$out" ]] || fail "$label help alias"
    assert_contains "$("${runner[@]}" memory --help)" 'memory diff' "$label requested memory help"
    assert_contains "$("${runner[@]}" --version)" "defogger $(awk -F '"' '/^sapphire = / {print $2}' version.toml) (commit " "$label build identity"
    assert_contains "$out" "hardware <hw" "$label --help hardware"
    if [[ $label == *sysv_x64 ]]; then
        assert_contains "$out" "live [opts]" "$label --help live"
    elif [[ $out == *'live [opts]'* ]]; then
        fail "Unsupported host advertised local tracing"
    fi
    out="$("${runner[@]}" hardware hw list)"
    assert_contains "$out" nvme "$label embedded hardware decoder"

    out="$("${runner[@]}" info "$TMP/sample_x64")"
    assert_contains "$out" '"arch":"x86_64"' "$label info"

    out="$("${runner[@]}" disas "$TMP/sample_x64" add_two 4 -g "$TMP/sample_x64.defogger")"
    assert_contains "$out" '"instructions"' "$label disas"

    out="$("${runner[@]}" decomp "$TMP/sample_x64" add_two -g "$TMP/sample_x64.defogger")"
    assert_contains "$out" "add_two" "$label decomp"

    out="$("${runner[@]}" diff "$TMP/sample_x64" "$TMP/sample_a64" add_two add_two -g "$TMP/sample_x64.defogger" --sidecar-b "$TMP/sample_a64.defogger")"
    assert_contains "$out" '"status":"EQUIVALENT"' "$label diff"

    out="$("${runner[@]}" doctor "$TMP/sample_x64" -g "$TMP/sample_x64.defogger")"
    assert_contains "$out" '"findings"' "$label doctor"

    out="$("${runner[@]}" eval "$TMP/sample_x64" "2 3 +")"
    assert_contains "$out" '"value":5' "$label eval"

    out="$("${runner[@]}" type "$TMP/sample_x64" list)"
    assert_contains "$out" '"types"' "$label type"

    out="$("${runner[@]}" pm4 "$TMP/ib.pm4")"
    assert_contains "$out" '"packets"' "$label pm4"

    out="$("${runner[@]}" tui "$TMP/sample_x64" -g "$TMP/sample_x64.defogger" --headless-render 80x24)"
    assert_contains "$out" "add_two" "$label tui headless"

    python3 - "${runner[@]}" <<'PY'
import json, subprocess, sys
cmd = sys.argv[1:] + ["serve", "--mcp"]
p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
p.stdin.write(json.dumps({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{}}}) + "\n")
p.stdin.write(json.dumps({"jsonrpc":"2.0","id":2,"method":"tools/list"}) + "\n")
p.stdin.flush()
r1 = json.loads(p.stdout.readline())
r2 = json.loads(p.stdout.readline())
assert r1["id"] == 1 and "serverInfo" in r1["result"], r1
assert r2["id"] == 2 and len(r2["result"]["tools"]) >= 25, len(r2["result"]["tools"])
p.stdin.close()
assert p.wait(timeout=10) == 0
PY
    echo "PASS: all portable verbs + serve --mcp passed on $label"
}

run_portable_verbs "host sysv_x64" "$DEFOGGER"

if command -v qemu-aarch64 >/dev/null 2>&1; then
    run_portable_verbs "qemu-aarch64 aapcs64" qemu-aarch64 "$TMP/aapcs64/defogger"
fi

echo "=== 3. Exercise the live engine with no helper programs ==="
mkdir "$TMP/isolated"
cp "$DEFOGGER" "$TMP/isolated/defogger"
DEFOGGER="$TMP/isolated/defogger"
# Even obsolete paths in a local config cannot redirect command execution.
printf '[tools]\nlinux_live = "/bin/false"\nstudio = "/bin/false"\n' > "$TMP/isolated/sapphire.toml"
cd "$TMP/isolated"
OUT_E="$(PATH=/nonexistent "$DEFOGGER" -e help)"
assert_contains "$OUT_E" "break" "embedded -e help"
OUT_LIVE="$(PATH=/nonexistent "$DEFOGGER" live -e help)"
assert_contains "$OUT_LIVE" "break" "embedded live -e help"
OUT_DD="$(PATH=/nonexistent "$DEFOGGER" -e c -- /bin/true)"
assert_contains "$OUT_DD" "exited with code 0" "live -- program"
OUT_RUN="$(PATH=/nonexistent "$DEFOGGER" run /bin/true <<< c)"
assert_contains "$OUT_RUN" "exited with code 0" "run program"
python3 - "$DEFOGGER" <<'PY'
from pathlib import Path
import resource, shutil, subprocess, sys

exe = sys.argv[1]
def limited():
    resource.setrlimit(resource.RLIMIT_AS, (96 << 20, 96 << 20))

assert 'Usage: defogger' in subprocess.check_output([exe, '--help'], preexec_fn=limited, text=True)
for flag in ('--json', '--tsv'):
    assert 'break ' in subprocess.check_output([exe, flag, '-e', 'help'], text=True)

program = Path.cwd()/'spaced executable'
shutil.copy('/bin/echo', program)
args = ['one two', '', 'x'*8192] + [str(i) for i in range(40)]
for flags in (['run'], ['-e', 'c', '--']):
    output = subprocess.check_output([exe, *flags, program, *args], input='c\n', text=True, timeout=15)
    assert ' '.join(args) in output.splitlines(), output[:200]
PY

# Verify bare `defogger run` with no program exits 2 cleanly
set +e
RUN_ERR="$("$DEFOGGER" run 2>&1)"
RUN_RC=$?
set -e
[ "$RUN_RC" -eq 2 ] || fail "expected exit 2 on bare 'defogger run', got $RUN_RC"
assert_contains "$RUN_ERR" "missing program path" "bare run diagnostic"
echo "PASS: embedded live commands, stale config and bare run verified"

echo "=== 4. Verify embedded Studio when enabled ==="
if [[ $("$DEFOGGER" --help) == *"gui <bin>"* ]]; then
    PNG_OUT="$TMP/studio_unified.png"
    "$DEFOGGER" gui "$TMP/sample_x64" -g "$TMP/sample_x64.defogger" --headless-png "$PNG_OUT"
    [ -s "$PNG_OUT" ] || fail "defogger gui did not produce non-empty PNG at $PNG_OUT"
    python3 - "$PNG_OUT" <<'PY'
import sys
with open(sys.argv[1], "rb") as f:
    sig = f.read(8)
    assert sig == b"\x89PNG\r\n\x1a\n", sig
print("PASS: integrated Studio rendered valid PNG")
PY
else
    rc=0
    "$DEFOGGER" gui --help > "$TMP/disabled" 2>&1 || rc=$?
    [[ $rc == 127 ]] && grep -q MILOTIC_DIR "$TMP/disabled" || fail 'missing Studio build instructions'
fi

echo "=== 5. Verify unsupported local debugging on AArch64 ==="
if command -v qemu-aarch64 >/dev/null 2>&1; then
    ISOLATED="$TMP/isolated_a64"
    mkdir -p "$ISOLATED"
    cp "$TMP/aapcs64/defogger" "$ISOLATED/defogger"
    chmod +x "$ISOLATED/defogger"
    set +e
    ERR_OUT="$(cd "$ISOLATED" && qemu-aarch64 "$ISOLATED/defogger" live -e help 2>&1)"
    ERR_RC=$?
    set -e
    [ "$ERR_RC" -eq 127 ] || fail "expected exit 127 on non-Linux-x64, got $ERR_RC"
    assert_contains "$ERR_OUT" "Linux x86-64" "diagnostic mentions the required ABI"
    assert_contains "$ERR_OUT" "defogger remote" "live diagnostic suggests defogger remote"
    echo "PASS: qemu-aarch64 unsupported live backend exited 127 with clear diagnostic"
fi

echo "[PASS] ALL UNIFIED DEFOGGER E2E TESTS PASSED"
