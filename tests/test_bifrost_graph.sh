#!/usr/bin/env bash
# tests/test_bifrost_graph.sh — Bifrost Ergo Render Graph Compiler Verification:
#   1. Hydro check, reproducible .asm sibling match, 6-ABI lint/proof/pin-safety, 0-byte import, standalone Hydro caller
#   2. Focused runtime tests (native x86-64 + QEMU AArch64 when available):
#      - Dependency pruning (dead branches, dead WAR readers, USE_FLAG_DISCARD overwrite pruning, side-effect roots)
#      - Deterministic topological ordering (out-of-order declaration, diamond tie-break, multi-writer RAW/WAR/WAW, coalesced uses)
#      - Hazard rejection (cycle -> ERR_HAZARD, unproduced transient read -> ERR_HAZARD)
#      - Transient lifetime & slot aliasing (disjoint reuse, overlap separation, format incompatibility, buffer growth, peak bytes)
#      - Hazard & barrier planning (RAW/WAR/WAW/ALIAS, exact bt.BARRIER_* masks, RAR 0-barrier, redundant barrier elision)
#      - Bifrost SIM backend barrier execution & validation/error paths (ERR_INVALID, ERR_OOM, ERR_OVERFLOW, idempotence, reset)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_graph.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Static Verification, Reproducibility, 6-ABI Proof & 0-Byte Import ==="
(cd "$ROOT" && "$HYDRO" check std/bifrost/ergo_graph.hydro >/dev/null)
(cd "$ROOT" && "$HYDRO" compile --reproducible std/bifrost/ergo_graph.hydro -o "$TMP/ergo_graph_repro.asm")
compare_hydro_assembly "$SAP" "$ROOT/std/bifrost/ergo_graph.asm" "$TMP/ergo_graph_repro.asm"
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,darwin_a64,win64_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/bifrost/ergo_graph.asm" >/dev/null

# Verify 0-byte import
cat > "$TMP/zero_import.asm" <<'EOF'
import "std/bifrost/ergo_graph.asm" as rg
EOF
"$SAP" build --target sysv_x64 "$TMP/zero_import.asm" -o "$TMP/zero_import.bin"
ZERO_BYTES="$(wc -c < "$TMP/zero_import.bin")"
if [ "$ZERO_BYTES" -ne 0 ]; then
	echo "FAIL: ergo_graph.asm emitted $ZERO_BYTES bytes on import (expected 0)" >&2
	exit 1
fi

# Verify standalone Hydro caller importing ONLY ergo_graph.asm
cat > "$TMP/standalone_caller.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/ergo_graph.asm" as rg

region text
export function probe_scratch(p: u32, r: u32, u: u32): u64
	return rg.scratch_bytes(p, r, u)
end
end
EOF
(cd "$ROOT" && "$HYDRO" check "$TMP/standalone_caller.hydro" >/dev/null)
(cd "$ROOT" && "$HYDRO" compile "$TMP/standalone_caller.hydro" -o "$TMP/standalone_caller.asm")
"$SAP" check --target sysv_x64,aapcs64 --check-unemitted --lint --fmt "$TMP/standalone_caller.asm" >/dev/null
echo "PASS 1: 6-ABI proof/lint/fmt clean, reproducible sibling, 0-byte import, standalone Hydro caller OK"

echo "=== 2. Runtime Render Graph Suite (Pruning, Ordering, Aliasing, Hazards, SIM) ==="
cat > "$TMP/graph_tests.hydro" <<'EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ergo_graph.asm" as rg

export struct Harness
	resources: [32]rg.Resource
	passes:    [32]rg.Pass
	uses:      [128]rg.Use
	order:     [32]u32
	slots:     [32]rg.TransientSlot
	barriers:  [128]rg.BarrierOp
	scratch:   [16384]u8
	dev:       bt.Device
	cmd:       bt.Cmd
	sim_mem:   [32768]u8
end

region text

function _init_gp(h: *Harness, g: *rg.Graph, p: *rg.Plan): i32
	local rc = g:init(&h.resources[0], 32, &h.passes[0], 32, &h.uses[0], 128)
	if rc ~= bt.OK then return rc end
	return p:init(&h.order[0], 32, &h.slots[0], 32, &h.barriers[0], 128)
end

// Test 1: Dependency pruning, dead WAR reader pruning, USE_FLAG_DISCARD overwrite pruning, side-effect retention
function test_pruning(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 101 end

	local r_dead: u32 = 0
	local r_out: u32 = 0
	local r_side: u32 = 0
	if g:add_texture(bt.FMT_RGBA8, 256, 256, 262144, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 1, &r_dead) ~= bt.OK then return 102 end
	if g:add_texture(bt.FMT_RGBA8, 256, 256, 262144, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 2, &r_out) ~= bt.OK then return 103 end
	if g:add_buffer(4096, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 3, &r_side) ~= bt.OK then return 104 end

	local pd_gfx: rg.PassDesc = { queue = bt.QUEUE_GFX, flags = rg.PASS_FLAG_NONE, tag = 10, ..0 }
	local pd_side: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = rg.PASS_FLAG_SIDE_EFFECT, tag = 20, ..0 }

	local p_dead_gen: u32 = 0
	local p_dead_use: u32 = 0
	local p_old_writer: u32 = 0
	local p_dead_war: u32 = 0
	local p_discard_out: u32 = 0
	local p_side_gen: u32 = 0
	local p_side_sink: u32 = 0

	if g:add_pass(&pd_gfx, &p_dead_gen) ~= bt.OK then return 105 end
	if g:add_pass(&pd_gfx, &p_dead_use) ~= bt.OK then return 106 end
	if g:add_pass(&pd_gfx, &p_old_writer) ~= bt.OK then return 107 end
	if g:add_pass(&pd_gfx, &p_dead_war) ~= bt.OK then return 108 end
	if g:add_pass(&pd_gfx, &p_discard_out) ~= bt.OK then return 109 end
	if g:add_pass(&pd_gfx, &p_side_gen) ~= bt.OK then return 110 end
	if g:add_pass(&pd_side, &p_side_sink) ~= bt.OK then return 111 end

	// Dead branch
	if g:add_use(p_dead_gen, r_dead, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 112 end
	if g:add_use(p_dead_use, r_dead, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 113 end
	// Overwritten output branch: p_old_writer -> p_dead_war (dead reader) -> p_discard_out (DISCARD)
	if g:add_use(p_old_writer, r_out, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 114 end
	if g:add_use(p_dead_war, r_out, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 115 end
	if g:add_use(p_discard_out, r_out, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, rg.USE_FLAG_DISCARD) ~= bt.OK then return 116 end
	// Side-effect branch: p_side_gen -> p_side_sink
	if g:add_use(p_side_gen, r_side, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 117 end
	if g:add_use(p_side_sink, r_side, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 118 end

	local rc = g:compile(&p, &h.scratch[0], 16384)
	if rc ~= bt.OK then return 119 end

	// Only p_discard_out, p_side_gen, p_side_sink should survive (3 live, 4 pruned)
	if p.live_passes ~= 3 or p.pruned_passes ~= 4 or p.order_count ~= 3 then return 120 end
	if p.live_resources ~= 2 or p.pruned_resources ~= 1 then return 121 end
	if h.passes[p_dead_gen].live ~= 0 or h.passes[p_dead_use].live ~= 0 then return 122 end
	if h.passes[p_old_writer].live ~= 0 or h.passes[p_dead_war].live ~= 0 then return 123 end
	if h.passes[p_discard_out].live ~= 1 or h.passes[p_side_gen].live ~= 1 or h.passes[p_side_sink].live ~= 1 then return 124 end
	if h.resources[r_dead].live ~= 0 or h.resources[r_out].live ~= 1 or h.resources[r_side].live ~= 1 then return 125 end
	// Order: p_discard_out (4), p_side_gen (5), p_side_sink (6)
	if h.order[0] ~= p_discard_out or h.order[1] ~= p_side_gen or h.order[2] ~= p_side_sink then return 126 end
	return 0
end

// Test 2: Out-of-order declaration, diamond DAG tie-breaking, external WAR, coalesced duplicate uses
function test_ordering(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 201 end

	local r_swap: u32 = 0
	local r_post: u32 = 0
	local r_hdr: u32 = 0
	local r_shadow: u32 = 0
	local r_gbuf: u32 = 0
	if g:add_texture(bt.FMT_BGRA8, 1280, 720, 3686400, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 1, &r_swap) ~= bt.OK then return 202 end
	if g:add_texture(bt.FMT_RGBA16F, 1280, 720, 7372800, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 2, &r_post) ~= bt.OK then return 203 end
	if g:add_texture(bt.FMT_RGBA16F, 1280, 720, 7372800, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 3, &r_hdr) ~= bt.OK then return 204 end
	if g:add_texture(bt.FMT_D32F, 1024, 1024, 4194304, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 4, &r_shadow) ~= bt.OK then return 205 end
	if g:add_texture(bt.FMT_RGBA8, 1280, 720, 3686400, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 5, &r_gbuf) ~= bt.OK then return 206 end

	local pd: rg.PassDesc = { queue = bt.QUEUE_GFX, flags = 0, tag = 0, ..0 }
	local p_present: u32 = 0
	local p_post: u32 = 0
	local p_light: u32 = 0
	local p_shadow: u32 = 0
	local p_gbuf: u32 = 0
	if g:add_pass(&pd, &p_present) ~= bt.OK then return 207 end
	if g:add_pass(&pd, &p_post) ~= bt.OK then return 208 end
	if g:add_pass(&pd, &p_light) ~= bt.OK then return 209 end
	if g:add_pass(&pd, &p_shadow) ~= bt.OK then return 210 end
	if g:add_pass(&pd, &p_gbuf) ~= bt.OK then return 211 end

	// Declare uses in reverse dependency order + duplicate split uses on p_light
	if g:add_use(p_present, r_post, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 212 end
	if g:add_use(p_present, r_swap, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 213 end
	if g:add_use(p_post, r_hdr, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 214 end
	if g:add_use(p_post, r_post, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 215 end
	if g:add_use(p_light, r_shadow, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 216 end
	if g:add_use(p_light, r_gbuf, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 217 end
	// Split read+write on same (p_light, r_hdr) must coalesce without self-loop
	if g:add_use(p_light, r_hdr, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 218 end
	if g:add_use(p_light, r_hdr, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 219 end
	if g:add_use(p_shadow, r_shadow, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_DEPTH, 0) ~= bt.OK then return 220 end
	if g:add_use(p_gbuf, r_gbuf, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 221 end

	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 222 end
	if p.order_count ~= 5 then return 223 end
	// Exact deterministic order: shadow(3) -> gbuf(4) -> light(2) -> post(1) -> present(0)
	if h.order[0] ~= p_shadow or h.order[1] ~= p_gbuf or h.order[2] ~= p_light or h.order[3] ~= p_post or h.order[4] ~= p_present then
		return 224
	end

	// External read-before-write WAR ordering
	if g:reset() ~= bt.OK then return 225 end
	local r_ext: u32 = 0
	local r_out: u32 = 0
	if g:add_buffer(256, bt.MEM_GPU, rg.RES_FLAG_EXTERNAL, 1, &r_ext) ~= bt.OK then return 226 end
	if g:add_buffer(256, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 2, &r_out) ~= bt.OK then return 227 end
	local pd_se: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = rg.PASS_FLAG_SIDE_EFFECT, tag = 0, ..0 }
	local pd_c: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = 0, tag = 0, ..0 }
	local p_w: u32 = 0
	local p_r_before: u32 = 0
	local p_r_after: u32 = 0
	// Add writer first (id 0), reader-before second (id 1) so WAR must force id 1 before id 0!
	if g:add_pass(&pd_c, &p_w) ~= bt.OK then return 228 end
	if g:add_pass(&pd_se, &p_r_before) ~= bt.OK then return 229 end
	if g:add_pass(&pd_c, &p_r_after) ~= bt.OK then return 230 end
	// Declare uses in order: p_r_before reads ext, p_w writes ext, p_r_after reads ext & writes out
	if g:add_use(p_r_before, r_ext, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 231 end
	if g:add_use(p_w, r_ext, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 232 end
	if g:add_use(p_r_after, r_ext, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 233 end
	if g:add_use(p_r_after, r_out, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 234 end
	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 235 end
	if p.order_count ~= 3 then return 236 end
	if h.order[0] ~= p_r_before or h.order[1] ~= p_w or h.order[2] ~= p_r_after then return 237 end

	// An early transient reader must run between the first and second writers,
	// even when the second writer has the lowest ID.
	if g:reset() ~= bt.OK then return 238 end
	if g:add_buffer(256, bt.MEM_GPU, 0, 0, &r_hdr) ~= bt.OK then return 239 end
	if g:add_pass(&pd_se, &p_post) ~= bt.OK then return 240 end
	if g:add_pass(&pd_se, &p_light) ~= bt.OK then return 241 end
	if g:add_pass(&pd_se, &p_shadow) ~= bt.OK then return 242 end
	if g:add_use(p_light, r_hdr, 0, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 243 end
	if g:add_use(p_shadow, r_hdr, 0, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 244 end
	if g:add_use(p_post, r_hdr, 0, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 245 end
	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 246 end
	if h.order[0] ~= p_shadow or h.order[1] ~= p_light or h.order[2] ~= p_post then return 247 end
	return 0
end

// Test 3: Cycle detection and unproduced transient read rejection -> bt.ERR_HAZARD
function test_hazard_errors(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 301 end

	local r1: u32 = 0
	local r2: u32 = 0
	local r_out: u32 = 0
	if g:add_buffer(128, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 1, &r1) ~= bt.OK then return 302 end
	if g:add_buffer(128, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 2, &r2) ~= bt.OK then return 303 end
	if g:add_buffer(128, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 3, &r_out) ~= bt.OK then return 304 end
	local pd: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = 0, tag = 0, ..0 }
	local pa: u32 = 0
	local pb: u32 = 0
	if g:add_pass(&pd, &pa) ~= bt.OK then return 305 end
	if g:add_pass(&pd, &pb) ~= bt.OK then return 306 end
	// Cycle: pa reads r2, writes r1; pb reads r1, writes r2 & r_out
	if g:add_use(pa, r2, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 307 end
	if g:add_use(pa, r1, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 308 end
	if g:add_use(pb, r1, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 309 end
	if g:add_use(pb, r2, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 310 end
	if g:add_use(pb, r_out, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 311 end
	if g:compile(&p, &h.scratch[0], 16384) ~= bt.ERR_HAZARD then return 312 end

	// Unproduced transient read
	if g:reset() ~= bt.OK then return 313 end
	local r_uninit: u32 = 0
	local r_out2: u32 = 0
	if g:add_buffer(64, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 1, &r_uninit) ~= bt.OK then return 314 end
	if g:add_buffer(64, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 2, &r_out2) ~= bt.OK then return 315 end
	local p0: u32 = 0
	if g:add_pass(&pd, &p0) ~= bt.OK then return 316 end
	if g:add_use(p0, r_uninit, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 317 end
	if g:add_use(p0, r_out2, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 318 end
	if g:compile(&p, &h.scratch[0], 16384) ~= bt.ERR_HAZARD then return 319 end
	return 0
end

// Test 4: Transient resource lifetime analysis, slot aliasing, format isolation, buffer growth & ALIAS hazard
function test_transient_aliasing(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 401 end

	local tex_a: u32 = 0
	local tex_b: u32 = 0
	local tex_c: u32 = 0
	local tex_depth: u32 = 0
	local buf_small: u32 = 0
	local buf_big: u32 = 0
	local tex_out: u32 = 0

	if g:add_texture(bt.FMT_RGBA8, 1280, 720, 4000000, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 1, &tex_a) ~= bt.OK then return 402 end
	if g:add_texture(bt.FMT_RGBA8, 1280, 720, 4000000, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 2, &tex_b) ~= bt.OK then return 403 end
	if g:add_texture(bt.FMT_RGBA8, 1280, 720, 4000000, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 3, &tex_c) ~= bt.OK then return 404 end
	if g:add_texture(bt.FMT_D32F, 1280, 720, 4000000, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 4, &tex_depth) ~= bt.OK then return 405 end
	if g:add_buffer(1024, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 5, &buf_small) ~= bt.OK then return 406 end
	if g:add_buffer(4096, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 6, &buf_big) ~= bt.OK then return 407 end
	if g:add_texture(bt.FMT_BGRA8, 1280, 720, 4000000, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 7, &tex_out) ~= bt.OK then return 408 end

	local pd: rg.PassDesc = { queue = bt.QUEUE_GFX, flags = 0, tag = 0, ..0 }
	local p0: u32 = 0
	local p1: u32 = 0
	local p2: u32 = 0
	local p3: u32 = 0
	if g:add_pass(&pd, &p0) ~= bt.OK then return 409 end
	if g:add_pass(&pd, &p1) ~= bt.OK then return 410 end
	if g:add_pass(&pd, &p2) ~= bt.OK then return 411 end
	if g:add_pass(&pd, &p3) ~= bt.OK then return 412 end

	// p0: writes tex_a [0,1], writes buf_small [0,0]
	if g:add_use(p0, tex_a, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 413 end
	if g:add_use(p0, buf_small, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 414 end
	// p1: reads tex_a [0,1], writes tex_b [1,2]
	if g:add_use(p1, tex_a, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 415 end
	if g:add_use(p1, tex_b, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 416 end
	// p2: reads tex_b [1,2], writes tex_c [2,3] (aliases tex_a!), writes tex_depth [2,3] (diff fmt), writes buf_big [2,3] (aliases buf_small!)
	if g:add_use(p2, tex_b, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 417 end
	if g:add_use(p2, tex_c, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 418 end
	if g:add_use(p2, tex_depth, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_DEPTH, 0) ~= bt.OK then return 419 end
	if g:add_use(p2, buf_big, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 420 end
	// p3: reads tex_c, tex_depth, buf_big, writes tex_out
	if g:add_use(p3, tex_c, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 421 end
	if g:add_use(p3, tex_depth, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 422 end
	if g:add_use(p3, buf_big, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 423 end
	if g:add_use(p3, tex_out, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 424 end

	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 425 end

	// 6 transient resources -> 4 physical slots (2 reuses: tex_c->tex_a, buf_big->buf_small)
	if p.transient_resources ~= 6 or p.slot_count ~= 4 or p.aliased_reuses ~= 2 then return 426 end
	local sl_a = h.resources[tex_a].slot
	local sl_b = h.resources[tex_b].slot
	local sl_c = h.resources[tex_c].slot
	local sl_d = h.resources[tex_depth].slot
	local sl_bs = h.resources[buf_small].slot
	local sl_bb = h.resources[buf_big].slot
	if sl_a == rg.INVALID_INDEX or sl_c ~= sl_a then return 427 end
	if sl_b == sl_a or sl_d == sl_a or sl_d == sl_b then return 428 end
	if sl_bs == rg.INVALID_INDEX or sl_bb ~= sl_bs then return 429 end
	if h.resources[tex_out].slot ~= rg.INVALID_INDEX then return 430 end
	// Buffer slot must grow to max(1024, 4096) == 4096
	if h.slots[sl_bs].bytes ~= 4096 or h.slots[sl_bs].reuse_count ~= 2 then return 431 end
	if h.slots[sl_a].reuse_count ~= 2 then return 432 end
	// Unaliased = 4*4M + 1024 + 4096 = 16005120, Peak = 3*4M + 4096 = 12004096
	if p.unaliased_transient_bytes ~= 16005120 or p.peak_transient_bytes ~= 12004096 then return 433 end

	// Verify ALIAS hazard was emitted before p2 when tex_c took over tex_a's slot
	local found_alias: bool = false
	local bi = h.passes[p2].barrier_first
	local bend = bi + h.passes[p2].barrier_count
	while bi < bend do
		if h.barriers[bi].hazard == rg.HAZARD_ALIAS and h.barriers[bi].slot == sl_a then
			found_alias = true
		end
		bi = bi + 1
	end
	if not found_alias then return 434 end
	return 0
end

// Test 4b: Stable counting-sort transient ordering by (first_exec, res_id) with ties, gaps & exact scratch
function test_transient_order_stability(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 450 end

	// Declare transients in reverse first_exec order with same-first_exec ties, a dead transient & PERSISTENT
	local r_late_0: u32 = 0
	local r_late_1: u32 = 0
	local r_mid: u32 = 0
	local r_early_0: u32 = 0
	local r_early_1: u32 = 0
	local r_dead: u32 = 0
	local r_persist: u32 = 0
	local r_out: u32 = 0
	if g:add_buffer(2048, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 1, &r_late_0) ~= bt.OK then return 451 end
	if g:add_buffer(1024, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 2, &r_late_1) ~= bt.OK then return 452 end
	if g:add_buffer(4096, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 3, &r_mid) ~= bt.OK then return 453 end
	if g:add_buffer(512, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 4, &r_early_0) ~= bt.OK then return 454 end
	if g:add_buffer(256, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 5, &r_early_1) ~= bt.OK then return 455 end
	if g:add_buffer(8192, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 6, &r_dead) ~= bt.OK then return 456 end
	if g:add_buffer(8192, bt.MEM_GPU, rg.RES_FLAG_PERSISTENT, 7, &r_persist) ~= bt.OK then return 457 end
	if g:add_buffer(64, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 8, &r_out) ~= bt.OK then return 458 end

	local pd: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = 0, tag = 0, ..0 }
	local p0: u32 = 0
	local p1: u32 = 0
	local p2: u32 = 0
	local p3: u32 = 0
	local p4: u32 = 0
	local p_dead: u32 = 0
	if g:add_pass(&pd, &p0) ~= bt.OK then return 459 end
	if g:add_pass(&pd, &p1) ~= bt.OK then return 460 end
	if g:add_pass(&pd, &p2) ~= bt.OK then return 461 end
	if g:add_pass(&pd, &p3) ~= bt.OK then return 462 end
	if g:add_pass(&pd, &p4) ~= bt.OK then return 463 end
	if g:add_pass(&pd, &p_dead) ~= bt.OK then return 464 end

	// p0 [exec 0]: writes r_early_0, r_early_1 (tie at first_exec=0) and r_persist
	if g:add_use(p0, r_early_0, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 465 end
	if g:add_use(p0, r_early_1, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 466 end
	if g:add_use(p0, r_persist, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 467 end
	// p1 [exec 1]: reads r_persist, writes r_mid [1,2]
	if g:add_use(p1, r_persist, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 468 end
	if g:add_use(p1, r_mid, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 469 end
	// p2 [exec 2]: reads r_mid, writes r_persist (empty first_exec bucket 2)
	if g:add_use(p2, r_mid, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 470 end
	if g:add_use(p2, r_persist, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 471 end
	// p3 [exec 3]: reads r_persist, writes r_late_0, r_late_1 (tie at first_exec=3)
	if g:add_use(p3, r_persist, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 472 end
	if g:add_use(p3, r_late_0, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 473 end
	if g:add_use(p3, r_late_1, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 474 end
	// p4 [exec 4]: reads r_late_0, r_late_1, writes r_out (empty first_exec bucket 4)
	if g:add_use(p4, r_late_0, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 475 end
	if g:add_use(p4, r_late_1, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 476 end
	if g:add_use(p4, r_out, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 477 end
	// p_dead: writes r_dead (pruned)
	if g:add_use(p_dead, r_dead, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 478 end

	local need = rg.scratch_bytes(g.pass_count, g.resource_count, g.use_count)
	if g:compile(&p, &h.scratch[0], need) ~= bt.OK then return 479 end

	// Stable (first_exec, res_id) order: r_early_0(3)->slot0, r_early_1(4)->slot1,
	// r_mid(2)->slot0 (grows 512->4096), r_late_0(0)->slot0 (fits 4096), r_late_1(1)->slot1 (grows 256->1024).
	if p.transient_resources ~= 5 or p.slot_count ~= 2 or p.aliased_reuses ~= 3 then return 480 end
	if h.resources[r_early_0].slot ~= 0 or h.resources[r_early_1].slot ~= 1 then return 481 end
	if h.resources[r_mid].slot ~= 0 or h.resources[r_late_0].slot ~= 0 or h.resources[r_late_1].slot ~= 1 then return 482 end
	if h.resources[r_dead].slot ~= rg.INVALID_INDEX or h.resources[r_persist].slot ~= rg.INVALID_INDEX then return 483 end
	if h.slots[0].bytes ~= 4096 or h.slots[0].reuse_count ~= 3 or h.slots[0].first_exec ~= 0 or h.slots[0].last_exec ~= 4 then return 484 end
	if h.slots[1].bytes ~= 1024 or h.slots[1].reuse_count ~= 2 or h.slots[1].first_exec ~= 0 or h.slots[1].last_exec ~= 4 then return 485 end
	if p.peak_transient_bytes ~= 5120 or p.unaliased_transient_bytes ~= 7936 then return 486 end

	// Zero aliasable transients on a live graph (only PERSISTENT + OUTPUT) with exact scratch
	if g:reset() ~= bt.OK then return 487 end
	local r_na: u32 = 0
	local r_o2: u32 = 0
	local q0: u32 = 0
	if g:add_buffer(128, bt.MEM_GPU, rg.RES_FLAG_PERSISTENT, 9, &r_na) ~= bt.OK then return 488 end
	if g:add_buffer(128, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 10, &r_o2) ~= bt.OK then return 489 end
	if g:add_pass(&pd, &q0) ~= bt.OK then return 490 end
	if g:add_use(q0, r_na, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 491 end
	if g:add_use(q0, r_o2, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 492 end
	need = rg.scratch_bytes(g.pass_count, g.resource_count, g.use_count)
	if g:compile(&p, &h.scratch[0], need) ~= bt.OK then return 493 end
	if p.order_count ~= 1 or p.transient_resources ~= 0 or p.slot_count ~= 0 or p.peak_transient_bytes ~= 0 or p.unaliased_transient_bytes ~= 0 then return 494 end
	return 0
end

// Test 5: Exact bt.BARRIER_* planning, RAR 0-barrier, redundant barrier elision & Bifrost SIM execution
function visit_pass(cmd: *bt.Cmd, pass: *const rg.Pass, user: u64): i32
	local cursor = user as *u32
	if pass.exec_order ~= cursor[0] then return bt.ERR_INVALID end
	if cursor[0] == cursor[1] then return bt.ERR_OOM end
	cursor[0] += 1
	return bt.OK
end

function test_barriers_and_sim(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 501 end

	local r_ind: u32 = 0
	local r_shared: u32 = 0
	local r_color: u32 = 0
	local r_rb: u32 = 0
	if g:add_buffer(1024, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 1, &r_ind) ~= bt.OK then return 502 end
	if g:add_texture(bt.FMT_RGBA8, 64, 64, 16384, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 2, &r_shared) ~= bt.OK then return 503 end
	if g:add_texture(bt.FMT_RGBA8, 64, 64, 16384, bt.MEM_GPU, rg.RES_FLAG_TRANSIENT, 3, &r_color) ~= bt.OK then return 504 end
	if g:add_buffer(1024, bt.MEM_READBACK, rg.RES_FLAG_OUTPUT, 4, &r_rb) ~= bt.OK then return 505 end

	local pd_c: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = 0, tag = 0, ..0 }
	local pd_g: rg.PassDesc = { queue = bt.QUEUE_GFX, flags = 0, tag = 0, ..0 }
	local pd_g_se: rg.PassDesc = { queue = bt.QUEUE_GFX, flags = rg.PASS_FLAG_SIDE_EFFECT, tag = 0, ..0 }
	local pd_c_se: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = rg.PASS_FLAG_SIDE_EFFECT, tag = 0, ..0 }

	local p0_cull: u32 = 0
	local p1_draw: u32 = 0
	local p2_read1: u32 = 0
	local p3_read2: u32 = 0
	local p4_comp: u32 = 0
	local p5_host: u32 = 0
	if g:add_pass(&pd_c, &p0_cull) ~= bt.OK then return 506 end
	if g:add_pass(&pd_g, &p1_draw) ~= bt.OK then return 507 end
	if g:add_pass(&pd_g_se, &p2_read1) ~= bt.OK then return 508 end
	if g:add_pass(&pd_g_se, &p3_read2) ~= bt.OK then return 509 end
	if g:add_pass(&pd_c, &p4_comp) ~= bt.OK then return 510 end
	if g:add_pass(&pd_c_se, &p5_host) ~= bt.OK then return 511 end

	// p0 (COMPUTE): writes r_ind & r_shared
	if g:add_use(p0_cull, r_ind, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 512 end
	if g:add_use(p0_cull, r_shared, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 513 end
	// p1 (GFX): reads r_ind (INDIRECT), writes r_color
	if g:add_use(p1_draw, r_ind, bt.STAGE_ALL_GFX, rg.ACCESS_READ_INDIRECT, 0) ~= bt.OK then return 514 end
	if g:add_use(p1_draw, r_color, bt.STAGE_FRAGMENT, rg.ACCESS_WRITE_COLOR, 0) ~= bt.OK then return 515 end
	// p2 (GFX): reads r_color + r_shared (r_shared already synced by p1's COMPUTE->GFX barrier!)
	if g:add_use(p2_read1, r_color, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 516 end
	if g:add_use(p2_read1, r_shared, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 517 end
	// p3 (GFX): RAR on r_color (must need 0 barriers!)
	if g:add_use(p3_read2, r_color, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 518 end
	// p4 (COMPUTE): reads r_color, writes r_rb
	if g:add_use(p4_comp, r_color, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 519 end
	if g:add_use(p4_comp, r_rb, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 520 end
	// p5 (COMPUTE side-effect): reads r_rb as HOST readback
	if g:add_use(p5_host, r_rb, bt.STAGE_COMPUTE, rg.ACCESS_READ_HOST, 0) ~= bt.OK then return 521 end

	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 522 end
	if p.order_count ~= 6 then return 523 end

	// p0: no prior hazards -> 0
	if h.passes[p0_cull].before_barrier ~= 0 then return 524 end
	// p1: COMPUTE -> INDIRECT + GFX
	local exp_p1: u32 = bt.BARRIER_COMPUTE | bt.BARRIER_TO_INDIRECT | bt.BARRIER_TO_GFX
	if h.passes[p1_draw].before_barrier ~= exp_p1 then return 525 end
	// p2: GFX -> GFX for r_color ONLY (r_shared COMPUTE->GFX already covered by p1!)
	local exp_p2: u32 = bt.BARRIER_GFX | bt.BARRIER_TO_GFX
	if h.passes[p2_read1].before_barrier ~= exp_p2 then return 526 end
	if h.passes[p2_read1].barrier_count ~= 1 then return 527 end
	// p3: RAR on r_color -> 0 barriers!
	if h.passes[p3_read2].before_barrier ~= 0 or h.passes[p3_read2].barrier_count ~= 0 then return 528 end
	// p4: GFX -> COMPUTE
	local exp_p4: u32 = bt.BARRIER_GFX | bt.BARRIER_TO_COMPUTE
	if h.passes[p4_comp].before_barrier ~= exp_p4 then return 529 end
	// p5: COMPUTE -> HOST
	local exp_p5: u32 = bt.BARRIER_COMPUTE | bt.BARRIER_TO_HOST
	if (h.passes[p5_host].before_barrier & exp_p5) ~= exp_p5 then return 530 end

	// Execute planned barriers on Bifrost SIM backend
	local dd: bt.DeviceDesc = {
		kind = bt.BACKEND_SIM,
		power = bt.POWER_ANY,
		flags = bt.DEV_FLAG_REQUIRE_GFX,
		mem = (&h.sim_mem[0]) as u64,
		mem_bytes = 32768,
		..0
	}
	if bf.open(&h.dev, &dd) ~= bt.OK then return 531 end
	local ib_desc: bt.BufferDesc = { size = 4096, align = 256, mem = bt.MEM_CMD, ..0 }
	local ib: bt.Buffer = { ..0 }
	if bf.new_buffer(&h.dev, &ib_desc, &ib) ~= bt.OK then return 532 end
	if bf.begin(&h.dev, &h.cmd, &ib) ~= bt.OK then return 533 end
	local cursor: [2]u32
	cursor[0] = 0
	cursor[1] = 0xFFFFFFFF
	if g:record(&h.cmd, visit_pass, (&cursor[0]) as u64) ~= bt.OK or cursor[0] ~= 6 then return 534 end
	cursor[0] = 0
	cursor[1] = 1
	if g:record(&h.cmd, visit_pass, (&cursor[0]) as u64) ~= bt.ERR_OOM or cursor[0] ~= 1 then return 552 end
	if g:reset() ~= bt.OK then return 553 end
	if g:record(&h.cmd, visit_pass, (&cursor[0]) as u64) ~= bt.ERR_INVALID then return 554 end
	if bf.finish(&h.cmd) ~= bt.OK then return 539 end
	local fence: bt.Fence = { ..0 }
	if bf.submit(&h.dev, bt.QUEUE_GFX, &h.cmd, &fence) ~= bt.OK then return 535 end
	if bf.wait(&h.dev, &fence, 1000000000) ~= bt.OK then return 536 end
	if bf.free_buffer(&h.dev, &ib) ~= bt.OK then return 537 end
	if bf.close(&h.dev) ~= bt.OK then return 538 end

	// Both readers must finish before the slot can be recycled, even across queues.
	if g:reset() ~= bt.OK then return 539 end
	if g:add_buffer(64, bt.MEM_GPU, 0, 0, &r_ind) ~= bt.OK then return 540 end
	if g:add_buffer(64, bt.MEM_GPU, 0, 0, &r_shared) ~= bt.OK then return 541 end
	local side: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = rg.PASS_FLAG_SIDE_EFFECT, ..0 }
	if g:add_pass(&side, &p0_cull) ~= bt.OK then return 542 end
	side.queue = bt.QUEUE_GFX
	if g:add_pass(&side, &p1_draw) ~= bt.OK then return 543 end
	side.queue = bt.QUEUE_COMPUTE
	if g:add_pass(&side, &p2_read1) ~= bt.OK then return 544 end
	if g:add_pass(&side, &p3_read2) ~= bt.OK then return 545 end
	if g:add_use(p0_cull, r_ind, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 546 end
	if g:add_use(p1_draw, r_ind, bt.STAGE_FRAGMENT, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 547 end
	if g:add_use(p2_read1, r_ind, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.OK then return 548 end
	if g:add_use(p3_read2, r_shared, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 549 end
	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 550 end
	if p.slot_count ~= 1 or (h.passes[p3_read2].before_barrier & bt.BARRIER_GFX) == 0 then return 551 end
	return 0
end

// Test 6: Validation, ERR_OOM, ERR_OVERFLOW, empty/no-output graphs, idempotent re-compile
function test_validation_and_edges(h: *Harness): i32
	local g: rg.Graph
	local p: rg.Plan
	if _init_gp(h, &g, &p) ~= bt.OK then return 601 end

	// Empty graph compiles cleanly
	if g:compile(&p, &h.scratch[0], 16384) ~= bt.OK then return 602 end
	if p.order_count ~= 0 or p.live_passes ~= 0 then return 603 end

	// Invalid arguments
	if g:add_use(0, 0, bt.STAGE_COMPUTE, rg.ACCESS_READ_SAMPLED, 0) ~= bt.ERR_INVALID then return 604 end
	local r0: u32 = 0
	local p0: u32 = 0
	if g:add_buffer(64, bt.MEM_GPU, rg.RES_FLAG_OUTPUT, 1, &r0) ~= bt.OK then return 605 end
	local pd: rg.PassDesc = { queue = bt.QUEUE_COMPUTE, flags = 0, tag = 0, ..0 }
	if g:add_pass(&pd, &p0) ~= bt.OK then return 606 end
	if g:add_use(p0, r0, bt.STAGE_COMPUTE, 0, 0) ~= bt.ERR_INVALID then return 607 end
	if g:add_use(p0, r0, bt.STAGE_COMPUTE, rg.ACCESS_WRITE_STORAGE, 0) ~= bt.OK then return 608 end

	// Scratch too small -> ERR_OOM
	local need = rg.scratch_bytes(g.pass_count, g.resource_count, g.use_count)
	if need == 0 then return 609 end
	if g:compile(&p, &h.scratch[0], need - 1) ~= bt.ERR_OOM then return 610 end
	if g:compile(&p, nil, need) ~= bt.ERR_INVALID then return 611 end

	// Order cap too small -> ERR_OVERFLOW
	local tiny_plan: rg.Plan
	if tiny_plan:init(&h.order[0], 0, &h.slots[0], 32, &h.barriers[0], 128) ~= bt.OK then return 612 end
	if g:compile(&tiny_plan, &h.scratch[0], need) ~= bt.ERR_OVERFLOW then return 613 end

	// Exact scratch succeeds & repeated compile is idempotent
	if g:compile(&p, &h.scratch[0], need) ~= bt.OK then return 614 end
	if p.order_count ~= 1 or h.order[0] ~= p0 then return 615 end
	if g:compile(&p, &h.scratch[0], need) ~= bt.OK then return 616 end
	if p.order_count ~= 1 or h.order[0] ~= p0 then return 617 end
	return 0
end

export function run_all(h: *Harness): i32
	local rc = test_pruning(h)
	if rc ~= 0 then return rc end
	rc = test_ordering(h)
	if rc ~= 0 then return rc end
	rc = test_hazard_errors(h)
	if rc ~= 0 then return rc end
	rc = test_transient_aliasing(h)
	if rc ~= 0 then return rc end
	rc = test_transient_order_stability(h)
	if rc ~= 0 then return rc end
	rc = test_barriers_and_sim(h)
	if rc ~= 0 then return rc end
	rc = test_validation_and_edges(h)
	return rc
end

end
EOF

(cd "$ROOT" && "$HYDRO" check "$TMP/graph_tests.hydro" >/dev/null)
(cd "$ROOT" && "$HYDRO" compile "$TMP/graph_tests.hydro" -o "$TMP/graph_tests.asm")

cat > "$TMP/runner.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ergo_graph.asm" as rg
import "$TMP/graph_tests.asm" as gt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, harness_buf
			invoke gt.run_all
			a0 := r0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit bf.core
emit rg.text
emit rg.recording
emit gt.text

align 4096
text_end:
region bss, address=text_end
	harness_buf: reserve u8[gt.Harness.SIZE], align=16
	bss_end:
end
EOF

"$SAP" build --target sysv_x64 "$TMP/runner.asm" -o "$TMP/runner_x64"
chmod +x "$TMP/runner_x64"
"$TMP/runner_x64"
echo "PASS 2a: Native sysv_x64 runtime suite passed (all 6 test groups)!"

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAP" build --target aapcs64 "$TMP/runner.asm" -o "$TMP/runner_a64"
	chmod +x "$TMP/runner_a64"
	if [ "$HOST_ARCH" = "aarch64" ]; then
		"$TMP/runner_a64"
	else
		"$A64_QEMU" "$TMP/runner_a64"
	fi
	echo "PASS 2b: AArch64 (aapcs64) runtime suite passed (all 6 test groups)!"
fi

echo "PASS: test_bifrost_graph.sh — all static, 6-ABI, and runtime render graph checks succeeded!"
