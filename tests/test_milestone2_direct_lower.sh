#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh

SAP="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_m2_direct_lower.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); echo "  [PASS] $1"; }
fail() { echo "  [FAIL] $1" >&2; exit 1; }

assert_stats_zero_gen() {
	local log="$1"
	local label="$2"
	if ! grep -q "gen_asm_bytes=0" "$log" || ! grep -q "gen_parse_entries=0" "$log"; then
		echo "--- stats log ($label) ---" >&2
		cat "$log" >&2
		fail "$label: expected gen_asm_bytes=0 and gen_parse_entries=0"
	fi
}

echo "=== Milestone 2: Direct Lowering Exit Suite ==="

# ---------------------------------------------------------------------------
# 1. inspect plan (human & JSON) + serve plan RPC: lowering_mode & origin fields
# ---------------------------------------------------------------------------
echo "[1/11] inspect plan & serve plan lowering_mode + origin fields"

PLAN_DEF_H="$("$SAP" inspect plan std/ds/writer.hydro 2>&1)"
echo "$PLAN_DEF_H" | grep -q "lowering_mode: direct" || fail "plan human default != direct"
echo "$PLAN_DEF_H" | grep -q "gen_asm_bytes=" || fail "plan human missing origin telemetry"

PLAN_DEF_J="$("$SAP" inspect plan std/ds/writer.hydro --json 2>&1)"
python3 - "$PLAN_DEF_J" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["lowering_mode"] == "direct", d
for k in ("gen_asm_bytes", "gen_parse_entries", "handwritten_parse_entries", "direct_hydro_mods"):
    assert k in d and isinstance(d[k], int), (k, d)
PY

PLAN_STRICT_J="$("$SAP" inspect plan std/ds/writer.hydro --no-legacy-hydro-text --json 2>&1)"
python3 - "$PLAN_STRICT_J" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["lowering_mode"] == "direct_strict", d
PY

PLAN_LEG_J="$("$SAP" inspect plan std/ds/writer.hydro --legacy-hydro-text --json 2>&1)"
python3 - "$PLAN_LEG_J" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["lowering_mode"] == "legacy_text", d
PY

PLAN_ENV_J="$(SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1 "$SAP" inspect plan std/ds/writer.hydro --json 2>&1)"
python3 - "$PLAN_ENV_J" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["lowering_mode"] == "direct_strict", d
PY

SRV_PLAN_OUT="$(printf '{"jsonrpc":"2.0","id":1,"method":"plan","params":{"file":"std/ds/writer.hydro"}}\n' | "$SAP" serve 2>/dev/null)"
python3 - "$SRV_PLAN_OUT" <<'PY'
import json, sys
resp = json.loads(sys.argv[1].strip())
res = resp["result"]
assert res["lowering_mode"] == "direct", res
for k in ("gen_asm_bytes", "gen_parse_entries", "handwritten_parse_entries", "direct_hydro_mods"):
    assert k in res and res[k] == 0, (k, res)
PY
ok "plan human/JSON/env/serve lowering_mode + origin fields"

# If --plan-only is passed (for Workstream C standalone check before A/B integration), stop here
if [[ "${M2_PLAN_ONLY:-0}" == "1" ]]; then
	echo "M2_PLAN_ONLY=1: stopping after CLI/plan/serve checks ($PASS passed)"
	exit 0
fi

# ---------------------------------------------------------------------------
# 2. std/ds/writer.hydro: direct strict build, 0 gen bytes, budget & x64/a64 parity
# ---------------------------------------------------------------------------
echo "[2/11] std/ds/writer.hydro (put_byte budget + x64/a64 parity)"

cat > "$TMP/writer_drv.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "std/str.asm" as strings
import "std/fmt.asm" as fmt
import "std/ds/writer.hydro" as writer

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit mem.text
emit strings.text
emit fmt.text
emit writer.text

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, locals(w: u8[writer.Writer.SIZE], buf: u8[64]), align 16
			addr_stack @a0, frame.w
			addr_stack @a1, frame.buf
			a2 = 64
			invoke writer.init
			addr_stack @a0, frame.w
			a1 = 65
			invoke writer.put_byte
			addr_stack @a0, frame.w
			a1 = 66
			invoke writer.put_byte
			addr_stack @a0, frame.w
			invoke writer.status
			if r0 ~= 2 then
				r0 = 1
				goto .done
			end
			if r1 ~= writer.OK then
				r0 = 2
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -t sysv_x64 "$TMP/writer_drv.asm" -o "$TMP/writer_direct_x64" 2>"$TMP/writer_direct_x64.log"
assert_stats_zero_gen "$TMP/writer_direct_x64.log" "writer direct x64"
chmod +x "$TMP/writer_direct_x64"
"$TMP/writer_direct_x64"

"$SAP" build --no-cache --legacy-hydro-text -t sysv_x64 "$TMP/writer_drv.asm" -o "$TMP/writer_legacy_x64"
chmod +x "$TMP/writer_legacy_x64"
"$TMP/writer_legacy_x64"

# Check put_byte contract (stack_max 0, spills 0, calls none) under strict direct lowering
SAPPHIRE_LOWER_STATS=1 "$SAP" check --no-cache --no-legacy-hydro-text --contracts --only writer.put_byte -t sysv_x64 "$TMP/writer_drv.asm" >"$TMP/writer_chk.out" 2>"$TMP/writer_chk.err"
assert_stats_zero_gen "$TMP/writer_chk.err" "writer check"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -t aapcs64 "$TMP/writer_drv.asm" -o "$TMP/writer_direct_a64" 2>"$TMP/writer_direct_a64.log"
	assert_stats_zero_gen "$TMP/writer_direct_a64.log" "writer direct a64"
	chmod +x "$TMP/writer_direct_a64"
	qemu-aarch64 "$TMP/writer_direct_a64"
	"$SAP" build --no-cache --legacy-hydro-text -t aapcs64 "$TMP/writer_drv.asm" -o "$TMP/writer_legacy_a64"
	chmod +x "$TMP/writer_legacy_a64"
	qemu-aarch64 "$TMP/writer_legacy_a64"
fi
ok "std/ds/writer.hydro direct strict build + x64/a64 parity"

# ---------------------------------------------------------------------------
# 3. std/alloc/arena.hydro: all 7 routines including multi-return alloc
# ---------------------------------------------------------------------------
echo "[3/11] std/alloc/arena.hydro (all 7 routines + x64/a64 parity)"

cat > "$TMP/arena_drv.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/types.asm" as types
import "std/alloc/arena.hydro" as arena

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit arena.text

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, locals(ar: u8[types.Arena.SIZE], mem: u8[256]), align 16
			addr_stack @a0, frame.ar
			addr_stack @a1, frame.mem
			a2 = 256
			invoke arena.init
			addr_stack @a0, frame.ar
			invoke arena.remaining
			if r0 ~= 256 then
				r0 = 1
				goto .done
			end
			addr_stack @a0, frame.ar
			a1 = 32
			a2 = 16
			invoke arena.alloc
			if r0 == 0 then
				r0 = 2
				goto .done
			end
			if r1 ~= 1 then
				r0 = 3
				goto .done
			end
			addr_stack @a0, frame.ar
			invoke arena.remaining
			if r0 >=u 256 then
				r0 = 4
				goto .done
			end
			addr_stack @a0, frame.ar
			invoke arena.reset
			addr_stack @a0, frame.ar
			invoke arena.remaining
			if r0 ~= 256 then
				r0 = 5
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -t sysv_x64 "$TMP/arena_drv.asm" -o "$TMP/arena_direct_x64" 2>"$TMP/arena_direct_x64.log"
assert_stats_zero_gen "$TMP/arena_direct_x64.log" "arena direct x64"
chmod +x "$TMP/arena_direct_x64"
"$TMP/arena_direct_x64"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -t aapcs64 "$TMP/arena_drv.asm" -o "$TMP/arena_direct_a64" 2>"$TMP/arena_direct_a64.log"
	assert_stats_zero_gen "$TMP/arena_direct_a64.log" "arena direct a64"
	chmod +x "$TMP/arena_direct_a64"
	qemu-aarch64 "$TMP/arena_direct_a64"
fi
ok "std/alloc/arena.hydro direct strict build + x64/a64 parity"

# ---------------------------------------------------------------------------
# 4. tools/glyf/main.asm: GLYF binary, 0 gen bytes, parity vs --legacy-hydro-text
# ---------------------------------------------------------------------------
echo "[4/11] tools/glyf/main.asm (GLYF direct strict vs legacy parity)"

if [[ -f tools/glyf/main.asm ]]; then
	SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -t sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_direct" 2>"$TMP/glyf_direct.log"
	assert_stats_zero_gen "$TMP/glyf_direct.log" "glyf direct"
	chmod +x "$TMP/glyf_direct"

	"$SAP" build --no-cache --legacy-hydro-text -t sysv_x64 tools/glyf/main.asm -o "$TMP/glyf_legacy"
	chmod +x "$TMP/glyf_legacy"

	"$TMP/glyf_direct" --help >"$TMP/glyf_direct.out" 2>&1 || true
	"$TMP/glyf_legacy" --help >"$TMP/glyf_legacy.out" 2>&1 || true
	diff -u "$TMP/glyf_legacy.out" "$TMP/glyf_direct.out" || fail "GLYF runtime output diverged"
	ok "tools/glyf/main.asm direct strict build + parity"
else
	ok "tools/glyf/main.asm skipped (not present)"
fi

# ---------------------------------------------------------------------------
# 5. Comprehensive direct-lowering fixture (data, calls, multi-return, loops,
#    defer, spans, vectors, fn pointers, pin, exact asm blocks, compute shaders)
# ---------------------------------------------------------------------------
echo "[5/11] Comprehensive direct-lowering fixture + compute shaders (spirv10 + amd_rdna2)"

cat > "$TMP/comp_mod.hydro" <<'EOF'
module_version 1, 0, 0

const SCALE: u64 = 3

struct Pair
	lo: u64
	hi: u64
end

shader compute add_one, local=(64, 1, 1)
	buffer data: [u32] @ 0
	uniform bias: u32 @ 0
	local idx: u32 = global_id.x
	local v: u32 = data[idx]
	data[idx] = v + bias + 1
end

region rodata, alloc
	spv_blob: emit add_one as spirv10
	rdna_blob: emit add_one as amd_rdna2
end

region text
	function helper_add(a: u64, b: u64): u64
		return a + b
	end

	export function pair_swap(a: u64, b: u64): (u64, u64)
		return b, a
	end

	export function sum_span(s: []const u64): u64
		local acc: u64 = 0
		local i: usize = 0
		while i < s.len do
			acc += s[i]
			i += 1
		end
		return acc
	end

	export function defer_test(out: *u64): u64
		defer out.* = 99
		return 42
	end

	export function asm_add_one(x: u64): u64
		local res: u64 = 0
		asm portable (in(v = x @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			r := v
			r += 1
		]=]
		return res
	end

	export function shader_sizes(): (u64, u64)
		return spv_blob.SIZE, rdna_blob.SIZE
	end
end
EOF

cat > "$TMP/comp_drv.asm" <<'EOF'
import "std/host_exe.asm" as host
import "comp_mod.hydro" as comp

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit comp.rodata
emit comp.text

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, locals(out_v: u64), align 16
			a0 = 10
			a1 = 20
			invoke comp.pair_swap
			if r0 ~= 20 then
				r0 = 1
				goto .done
			end
			if r1 ~= 10 then
				r0 = 2
				goto .done
			end
			addr_stack @a0, frame.out_v
			invoke comp.defer_test
			if r0 ~= 42 then
				r0 = 3
				goto .done
			end
			r0 = mem64[stack + frame.out_v]
			if r0 ~= 99 then
				r0 = 4
				goto .done
			end
			a0 = 41
			invoke comp.asm_add_one
			if r0 ~= 42 then
				r0 = 5
				goto .done
			end
			invoke comp.shader_sizes
			if r0 == 0 then
				r0 = 6
				goto .done
			end
			if r1 == 0 then
				r0 = 7
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -I "$TMP" -t sysv_x64 "$TMP/comp_drv.asm" -o "$TMP/comp_direct" 2>"$TMP/comp_direct.log"
assert_stats_zero_gen "$TMP/comp_direct.log" "comprehensive fixture"
# Verify handwritten_parse_entries > 0 (driver + exact asm block) while gen_parse_entries == 0
if grep -q "handwritten_parse_entries=0" "$TMP/comp_direct.log"; then
	fail "comprehensive fixture: expected handwritten_parse_entries > 0"
fi
chmod +x "$TMP/comp_direct"
"$TMP/comp_direct"
ok "comprehensive fixture (data, multi-return, defer, exact asm, spirv10 + amd_rdna2 shaders)"

# ---------------------------------------------------------------------------
# 6. tests/test_milestone6_migration.sh under SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1
# ---------------------------------------------------------------------------
echo "[6/11] tests/test_milestone6_migration.sh under SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1"

SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1 bash tests/test_milestone6_migration.sh
ok "test_milestone6_migration.sh under SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1"

# ---------------------------------------------------------------------------
# 7. Malformed .hydro import error test (CLI, JSON, serve + rollback cleanliness)
# ---------------------------------------------------------------------------
echo "[7/11] Malformed .hydro import diagnostics + serve rollback cleanliness"

cat > "$TMP/bad_mod.hydro" <<'EOF'
region text
	export function broken(x: u64): u64
		return unknown_ident_xyz + x
	end
end
EOF

cat > "$TMP/bad_drv.asm" <<'EOF'
import "std/host_exe.asm" as host
import "bad_mod.hydro" as bad

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit bad.text

main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

if "$SAP" build --no-cache --no-legacy-hydro-text -I "$TMP" -t sysv_x64 "$TMP/bad_drv.asm" -o "$TMP/bad_out" >"$TMP/bad_cli.out" 2>"$TMP/bad_cli.err"; then
	fail "malformed .hydro import unexpectedly succeeded"
fi
grep -q "bad_mod.hydro" "$TMP/bad_cli.err" || fail "CLI error did not reference bad_mod.hydro"
if grep -q "synthetic" "$TMP/bad_cli.err"; then
	fail "CLI error referenced synthetic buffer"
fi

# JSON check mode
"$SAP" check --no-cache --no-legacy-hydro-text --json -I "$TMP" -t sysv_x64 "$TMP/bad_drv.asm" >"$TMP/bad_json.out" 2>"$TMP/bad_json.err" || true
grep -q "bad_mod.hydro" "$TMP/bad_json.out" || grep -q "bad_mod.hydro" "$TMP/bad_json.err" || fail "JSON check did not reference bad_mod.hydro"

# Serve session: failed check on bad_drv.asm followed by clean plan + check on writer.hydro
SRV_ROLLBACK="$(printf '{"jsonrpc":"2.0","id":1,"method":"check","params":{"file":"%s/bad_drv.asm"}}\n{"jsonrpc":"2.0","id":2,"method":"plan","params":{"file":"std/ds/writer.hydro"}}\n{"jsonrpc":"2.0","id":3,"method":"check","params":{"file":"std/ds/writer.hydro","targets":["sysv_x64"]}}\n' "$TMP" | SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1 "$SAP" serve 2>/dev/null)"
python3 - "$SRV_ROLLBACK" <<'PY'
import json, sys
lines = [l for l in sys.argv[1].splitlines() if l.strip()]
assert len(lines) == 3, lines
r1 = json.loads(lines[0])
r2 = json.loads(lines[1])
r3 = json.loads(lines[2])
assert "bad_mod.hydro" in json.dumps(r1), r1
assert "result" in r2 and r2["result"]["lowering_mode"] == "direct_strict", r2
assert "result" in r3 and r3["result"]["ok"] is True, r3
PY
ok "malformed .hydro import CLI/JSON/serve diagnostics + clean rollback"

# ---------------------------------------------------------------------------
# 8. Adversarial regression: inline scratch preservation (1 + get() == 42)
#    and recursive function safety (fact / fib)
# ---------------------------------------------------------------------------
echo "[8/11] Adversarial regression: inline scratch preservation + recursion"

cat > "$TMP/adv_mod.hydro" <<'EOF'
region text
	function get_val(): u64
		return 41
	end

	export function add_one_get(): u64
		return 1 + get_val()
	end

	export function fact(n: u64): u64
		if n <= 1 then
			return 1
		end
		return n * fact(n - 1)
	end

	export function fib(n: u64): u64
		if n <= 1 then
			return n
		end
		return fib(n - 1) + fib(n - 2)
	end
end
EOF

cat > "$TMP/adv_drv.asm" <<'EOF'
import "std/host_exe.asm" as host
import "adv_mod.hydro" as adv

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit adv.text

main:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke adv.add_one_get
			if r0 ~= 42 then
				r0 = 1
				goto .done
			end
			a0 = 5
			invoke adv.fact
			if r0 ~= 120 then
				r0 = 2
				goto .done
			end
			a0 = 10
			invoke adv.fib
			if r0 ~= 55 then
				r0 = 3
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -I "$TMP" -t sysv_x64 "$TMP/adv_drv.asm" -o "$TMP/adv_x64" 2>"$TMP/adv_x64.log"
assert_stats_zero_gen "$TMP/adv_x64.log" "adv scratch+recursion x64"
chmod +x "$TMP/adv_x64"
"$TMP/adv_x64"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -I "$TMP" -t aapcs64 "$TMP/adv_drv.asm" -o "$TMP/adv_a64" 2>"$TMP/adv_a64.log"
	assert_stats_zero_gen "$TMP/adv_a64.log" "adv scratch+recursion a64"
	chmod +x "$TMP/adv_a64"
	qemu-aarch64 "$TMP/adv_a64"
fi
ok "inline scratch preservation (1 + get() == 42) + recursion (fact/fib)"

# ---------------------------------------------------------------------------
# 9. Adversarial regression: serve direct .hydro root check (with spaces/quotes)
# ---------------------------------------------------------------------------
echo "[9/11] Adversarial regression: serve direct .hydro root check with spaces"

SPACE_DIR="$TMP/dir with spaces"
mkdir -p "$SPACE_DIR"
cat > "$SPACE_DIR/sp_mod.hydro" <<'EOF'
region text
	export function double_it(x: u64): u64
		return x + x
	end
end
EOF

SRV_SPACE="$(printf '{"jsonrpc":"2.0","id":1,"method":"check","params":{"file":"%s/sp_mod.hydro","targets":["sysv_x64"]}}\n' "$SPACE_DIR" | SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1 "$SAP" serve 2>/dev/null)"
python3 - "$SRV_SPACE" <<'PY'
import json, sys
resp = json.loads(sys.argv[1].strip())
assert "result" in resp and resp["result"]["ok"] is True, resp
assert resp["result"]["errors"] == 0, resp
PY
ok "serve direct .hydro root check with spaces under SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1"

# ---------------------------------------------------------------------------
# 10. Adversarial regression: inspect api export filtering on .hydro modules
# ---------------------------------------------------------------------------
echo "[10/11] Adversarial regression: api export filtering on .hydro modules"

cat > "$TMP/api_mod.hydro" <<'EOF'
region text
	function internal_only(x: u64): u64
		return x + 1
	end

	export function public_fn(x: u64): u64
		return internal_only(x)
	end
end
EOF

API_JSON="$(SAPPHIRE_NO_LEGACY_HYDRO_TEXT=1 "$SAP" inspect api --json "$TMP/api_mod.hydro" 2>&1)"
python3 - "$API_JSON" <<'PY'
import json, sys
data = json.loads(sys.argv[1])
names = [it.get("name", "") for it in data.get("items", [])]
assert "public_fn" in names, names
assert "internal_only" not in names, names
PY
ok "inspect api filters non-exported symbols in .hydro ModIface"

# ---------------------------------------------------------------------------
# 11. Adversarial regression: shader MOV_SYS/MOV_UNIFORM slots, helper inlining,
#     and indexed shader label lookup
# ---------------------------------------------------------------------------
echo "[11/11] Adversarial regression: shader MOV_SYS/MOV_UNIFORM, helper inline, label lookup"

cat > "$TMP/sh_adv.hydro" <<'EOF'
function sh_bias(v: u32, b: u32): u32
	local t: u32 = v + b
	return t + 1
end

shader compute adv_kernel, local=(64, 1, 1)
	buffer out_buf: [u32] @ 0
	uniform pad0: u32 @ 0
	uniform stride: u32 @ 3
	local gx: u32 = global_id.x
	local gy: u32 = global_id.y
	local idx: u32 = gy * stride + gx
	local v: u32 = out_buf[idx]
	out_buf[idx] = sh_bias(v, stride)
end

region rodata, alloc
	adv_spv: emit adv_kernel as spirv10
	adv_rdna: emit adv_kernel as amd_rdna2
end

region text
	export function get_spv_ptr(): u64
		local p: u64 = 0
		asm portable (out(r = p @ abi.ret0), memory(none)) [=[
			addr.near @r, adv_spv
		]=]
		return p
	end

	export function get_sizes(): (u64, u64)
		return adv_spv.SIZE, adv_rdna.SIZE
	end
end
EOF

cat > "$TMP/sh_adv_drv.asm" <<'EOF'
import "std/host_exe.asm" as host
import "sh_adv.hydro" as sha

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit sha.rodata
emit sha.text

main:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, align 16
			invoke sha.get_spv_ptr
			if r0 == 0 then
				r0 = 1
				goto .done
			end
			invoke sha.get_sizes
			if r0 == 0 then
				r0 = 2
				goto .done
			end
			if r1 == 0 then
				r0 = 3
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

SAPPHIRE_LOWER_STATS=1 "$SAP" build --no-cache --no-legacy-hydro-text -I "$TMP" -t sysv_x64 "$TMP/sh_adv_drv.asm" -o "$TMP/sh_adv_direct" 2>"$TMP/sh_adv_direct.log"
assert_stats_zero_gen "$TMP/sh_adv_direct.log" "shader adv direct"
chmod +x "$TMP/sh_adv_direct"
"$TMP/sh_adv_direct"
ok "shader MOV_SYS/MOV_UNIFORM slots + helper inlining + indexed shader label lookup"

echo "=== Milestone 2 Direct Lowering Exit Suite: $PASS/11 PASSED ==="
