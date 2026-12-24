#!/usr/bin/env bash
# tests/test_bifrost_canvas.sh — Retained 2D Canvas Verification (Layer 1, 6 ABIs)
# Proves:
#   1. 0-byte import across all 6 ABI profiles, 6-ABI pin-safe/lint/fmt proof
#      (0 findings), Layer-1 freestanding (0 syscalls), and lossless Hydro parity
#      between std/bifrost/ergo_canvas.hydro and std/bifrost/ergo_canvas.asm.
#   2. Dual-arch native/QEMU execution (sysv_x64 == aapcs64) covering:
#      - caller-owned retained hierarchy, preorder painter order, cycle-checked
#        reparenting, hierarchical translate/scale, dirty-tracked resolution cache
#      - effective axis-aligned nested clipping (viewport ∩ FLAG_CLIP ancestors),
#        inherited visibility, fractional scissor rounding, off-clip culling
#      - hit testing: topmost painter order, clip/visibility/FLAG_HIT awareness,
#        local-coordinate detail, disc circle + rotated-sprite exact tests, and
#        bounded front-to-back hit stacks
#      - ordered batch emission through existing ui2d primitives (rect, rounded,
#        border, outline, shadow, disc, sprite, gradient): scissor splits/coalescing,
#        painter-order vertex stream, scaled paint parameters, batcher capacity errors
#      - invalid-input rejection, bounded node-cap rejection, malformed hierarchy
#        rejection, and retained-state atomicity of rejected setters.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_bifrost_canvas.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import, 6-ABI Proof Gate & Freestanding Purity ==="
sapphire_zero_import "$SAP" std/bifrost/ergo_canvas.asm "$TMP"
"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/bifrost/ergo_canvas.asm" >/dev/null
if sed 's|//.*||' "$ROOT/std/bifrost/ergo_canvas.asm" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/bifrost/ergo_canvas.asm must be Layer-1 freestanding (0 syscalls)"
	exit 1
fi
echo "PASS: std/bifrost/ergo_canvas.asm emits 0 bytes on import, PROVEN across 6 ABIs (0 findings), Layer-1 pure."

echo "=== 2. Hydro Source <-> Sibling Assembly Parity ==="
sapphire_hydro_parity "$HYDRO" "$SAP" std/bifrost/ergo_canvas.hydro std/bifrost/ergo_canvas.asm "$TMP"
echo "PASS: ergo_canvas.hydro reproducibly compiles to std/bifrost/ergo_canvas.asm."

echo "=== 3. Retained Canvas Functional & Dual-Arch Suite ==="
cat > "$TMP/canvas_rt.hydro" <<'HYDRO_EOF'
module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ergo_canvas.asm" as canvas

const COL_A: u32 = 0x11223344
const COL_B: u32 = 0xFF0000FF
const COL_C: u32 = 0x00FF00FF
const COL_D: u32 = 0xFFFFFF00

region text

function near(a: f32, b: f32, eps: f32): bool
	local d = a - b
	if d < 0.0 then d = -d end
	return d <= eps
end

function bn(c: *canvas.Canvas, idx: u32, out: *canvas.Bounds): i32
	return canvas.node_bounds(c, idx, out)
end

// ---- Hierarchy / transform / order ----
function test_hierarchy(): i32
	local nodes: [32]canvas.Node
	local c: canvas.Canvas = { ..0 }
	if canvas.init(&c, &nodes[0], 32, 200, 150) ~= bt.OK then return 100 end
	if canvas.init(nil, &nodes[0], 32, 200, 150) ~= bt.ERR_INVALID then return 101 end
	if canvas.init(&c, nil, 32, 200, 150) ~= bt.ERR_INVALID then return 102 end
	if canvas.init(&c, &nodes[0], 0, 200, 150) ~= bt.ERR_INVALID then return 103 end
	if canvas.init(&c, &nodes[0], 32, 0, 150) ~= bt.ERR_INVALID then return 104 end
	if canvas.init(&c, &nodes[0], 32, 200, 150) ~= bt.OK then return 105 end

	local g = canvas.add_group(&c, canvas.NODE_ROOT)
	if g == canvas.NODE_NONE then return 106 end
	if canvas.set_rect(&c, g, 10.0, 20.0, 100.0, 80.0) ~= bt.OK then return 107 end
	if canvas.set_scale(&c, g, 2.0, 2.0) ~= bt.OK then return 108 end
	local a = canvas.add_rect(&c, g, 5.0, 6.0, 10.0, 8.0, COL_A)
	if a == canvas.NODE_NONE then return 109 end
	local b = canvas.add_rect(&c, a, 1.0, 2.0, 5.0, 5.0, COL_B)
	if b == canvas.NODE_NONE then return 110 end
	local h = canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 20.0, 20.0, COL_C)
	if h == canvas.NODE_NONE then return 111 end
	local sib = canvas.add_rect(&c, g, 90.0, 60.0, 10.0, 10.0, COL_D)
	if sib == canvas.NODE_NONE then return 112 end
	local x = canvas.add_rect(&c, canvas.NODE_ROOT, 1.0, 1.0, 2.0, 2.0, COL_A)
	if x == canvas.NODE_NONE then return 113 end

	local bo: canvas.Bounds
	if bn(&c, g, &bo) ~= bt.OK then return 114 end
	if not near(bo.x, 10.0, 0.0001) or not near(bo.y, 20.0, 0.0001) then return 115 end
	if not near(bo.w, 200.0, 0.0001) or not near(bo.h, 160.0, 0.0001) then return 116 end
	if bo.order ~= 1 then return 117 end
	if bn(&c, a, &bo) ~= bt.OK then return 118 end
	if not near(bo.x, 20.0, 0.0001) or not near(bo.y, 32.0, 0.0001) then return 119 end
	if not near(bo.w, 20.0, 0.0001) or not near(bo.h, 16.0, 0.0001) then return 120 end
	if bn(&c, b, &bo) ~= bt.OK then return 121 end
	if not near(bo.x, 22.0, 0.0001) or not near(bo.y, 36.0, 0.0001) then return 122 end
	if not near(bo.w, 10.0, 0.0001) or not near(bo.h, 10.0, 0.0001) then return 123 end
	if bn(&c, h, &bo) ~= bt.OK or bo.order ~= 5 then return 124 end
	if bn(&c, sib, &bo) ~= bt.OK or bo.order ~= 4 then return 125 end
	if bn(&c, x, &bo) ~= bt.OK or bo.order ~= 6 then return 126 end
	if bn(&c, 0, &bo) ~= bt.OK or bo.order ~= 0 then return 127 end
	if bn(&c, 99, &bo) ~= bt.ERR_INVALID then return 128 end
	if canvas.node_bounds(nil, a, &bo) ~= bt.ERR_INVALID then return 129 end

	if canvas.set_parent(&c, g, b) ~= bt.ERR_INVALID then return 130 end
	if canvas.set_parent(&c, g, a) ~= bt.ERR_INVALID then return 131 end
	if canvas.set_parent(&c, g, g) ~= bt.ERR_INVALID then return 132 end
	if canvas.set_parent(&c, canvas.NODE_ROOT, g) ~= bt.ERR_INVALID then return 133 end
	if canvas.set_parent(&c, g, 99) ~= bt.ERR_INVALID then return 134 end
	if canvas.set_parent(&c, a, canvas.NODE_ROOT) ~= bt.OK then return 135 end
	local root = &nodes[0]
	if root.first_child ~= g then return 136 end
	local gnd = &nodes[g as usize]
	if gnd.first_child ~= sib or gnd.last_child ~= sib then return 137 end
	if gnd.next_sibling ~= h then return 138 end
	if canvas.resolve(&c) ~= bt.OK then return 139 end
	if nodes[a as usize].order ~= 5 then return 140 end
	if nodes[b as usize].order ~= 6 then return 141 end
	if nodes[sib as usize].order ~= 2 then return 142 end
	if nodes[h as usize].order ~= 3 then return 143 end
	if nodes[x as usize].order ~= 4 then return 144 end
	local order_before = nodes[a as usize].order
	if canvas.set_parent(&c, a, canvas.NODE_ROOT) ~= bt.OK then return 145 end
	if nodes[a as usize].order ~= order_before then return 146 end

	// Invalid setters reject without dirtying or changing retained state
	local dirty0 = c.dirty
	if canvas.set_rect(&c, a, 0.0, 0.0, -1.0, 4.0) ~= bt.ERR_INVALID then return 147 end
	if canvas.set_scale(&c, a, 0.0, 1.0) ~= bt.ERR_INVALID then return 148 end
	if canvas.set_flags(&c, a, canvas.FLAG_VISIBLE) ~= bt.OK then return 149 end
	if c.dirty == dirty0 then return 150 end
	if canvas.resolve(&c) ~= bt.OK then return 151 end
	if not near(nodes[a as usize].w, 10.0, 0.0001) then return 152 end
	if canvas.set_radius(&c, a, -1.0) ~= bt.ERR_INVALID then return 153 end
	if canvas.set_border(&c, a, -1.0) ~= bt.ERR_INVALID then return 154 end
	if canvas.set_blur(&c, a, -1.0) ~= bt.ERR_INVALID then return 155 end
	if canvas.set_rect(&c, 99, 0.0, 0.0, 1.0, 1.0) ~= bt.ERR_INVALID then return 156 end
	if canvas.set_kind(&c, a, 99) ~= bt.ERR_INVALID then return 157 end
	// Node cap enforcement: add until full, then reject atomically
	local cap_reached: u32 = 0
	while c.node_count < c.node_cap do
		if canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 1.0, 1.0, COL_A) == canvas.NODE_NONE then
			return 158
		end
		cap_reached = cap_reached + 1
	end
	local before_count = c.node_count
	if canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 1.0, 1.0, COL_A) ~= canvas.NODE_NONE then return 159 end
	if c.node_count ~= before_count then return 160 end
	if canvas.add_rect(&c, 0, 0.0, 0.0, -2.0, 1.0, COL_A) ~= canvas.NODE_NONE then return 161 end
	if canvas.reset(&c) ~= bt.OK then return 162 end
	if c.node_count ~= 1 then return 163 end
	if canvas.add_rect(&c, canvas.NODE_ROOT, 1.0, 2.0, 3.0, 4.0, COL_A) == canvas.NODE_NONE then return 164 end
	if canvas.set_viewport(&c, 100, 90) ~= bt.OK then return 165 end
	if canvas.set_viewport(&c, 0, 90) ~= bt.ERR_INVALID then return 166 end
	// Corrupted direct node: resolve rejects without clearing dirty
	nodes[1].scale_x = 0.0
	c.dirty = 1
	if canvas.resolve(&c) ~= bt.ERR_INVALID then return 167 end
	if c.dirty == 0 then return 168 end
	nodes[1].scale_x = 1.0
	if canvas.resolve(&c) ~= bt.OK then return 169 end
	if c.dirty ~= 0 then return 170 end
	// Retained resolution cache: direct mutation needs explicit invalidate
	if canvas.set_rect(&c, 1, 7.0, 0.0, 10.0, 10.0) ~= bt.OK then return 171 end
	if bn(&c, 1, &bo) ~= bt.OK or not near(bo.x, 7.0, 0.0001) then return 172 end
	nodes[1].x = 9.0
	if bn(&c, 1, &bo) ~= bt.OK or not near(bo.x, 7.0, 0.0001) then return 173 end
	canvas.invalidate(&c)
	if bn(&c, 1, &bo) ~= bt.OK or not near(bo.x, 9.0, 0.0001) then return 174 end
	// Malformed parent link is rejected by resolve
	local saved_parent = nodes[1].parent
	nodes[1].parent = 99
	c.dirty = 1
	if canvas.resolve(&c) ~= bt.ERR_INVALID then return 175 end
	nodes[1].parent = saved_parent
	if canvas.resolve(&c) ~= bt.OK then return 176 end
	return 0
end


// ---- Clipping & visibility inheritance ----
function test_clipping(): i32
	local nodes: [32]canvas.Node
	local c: canvas.Canvas = { ..0 }
	if canvas.init(&c, &nodes[0], 32, 100, 80) ~= bt.OK then return 200 end
	local outer = canvas.add_rect(&c, canvas.NODE_ROOT, -10.0, -10.0, 30.0, 30.0, COL_A)
	if outer == canvas.NODE_NONE then return 201 end
	if canvas.set_hit(&c, outer, 0) ~= bt.OK then return 202 end
	local bo: canvas.Bounds
	if bn(&c, outer, &bo) ~= bt.OK then return 203 end
	if not near(bo.x, -10.0, 0.0001) or not near(bo.y, -10.0, 0.0001) then return 204 end
	if not near(bo.w, 30.0, 0.0001) or not near(bo.h, 30.0, 0.0001) then return 205 end
	if not near(bo.clip_x, 0.0, 0.0001) or not near(bo.clip_y, 0.0, 0.0001) then return 206 end
	if not near(bo.clip_w, 100.0, 0.0001) or not near(bo.clip_h, 80.0, 0.0001) then return 207 end
	if bo.visible ~= 1 then return 208 end

	local box = canvas.add_group(&c, canvas.NODE_ROOT)
	if box == canvas.NODE_NONE then return 209 end
	if canvas.set_rect(&c, box, 10.0, 10.0, 50.0, 40.0) ~= bt.OK then return 210 end
	if canvas.set_clip(&c, box, 1) ~= bt.OK then return 211 end
	local child = canvas.add_rect(&c, box, -20.0, 0.0, 100.0, 20.0, COL_B)
	if child == canvas.NODE_NONE then return 212 end
	if bn(&c, box, &bo) ~= bt.OK then return 213 end
	if not near(bo.clip_x, 10.0, 0.0001) or not near(bo.clip_y, 10.0, 0.0001) then return 214 end
	if not near(bo.clip_w, 50.0, 0.0001) or not near(bo.clip_h, 40.0, 0.0001) then return 215 end
	if bn(&c, child, &bo) ~= bt.OK then return 216 end
	if not near(bo.x, -10.0, 0.0001) or not near(bo.y, 10.0, 0.0001) then return 217 end
	if not near(bo.w, 100.0, 0.0001) or not near(bo.h, 20.0, 0.0001) then return 218 end
	if not near(bo.clip_x, 10.0, 0.0001) or not near(bo.clip_y, 10.0, 0.0001) then return 219 end
	if not near(bo.clip_w, 50.0, 0.0001) or not near(bo.clip_h, 40.0, 0.0001) then return 220 end
	if canvas.hit_test(&c, 15.0, 15.0) ~= child then return 221 end
	if canvas.hit_test(&c, 5.0, 15.0) ~= canvas.NODE_NONE then return 222 end
	if canvas.hit_test(&c, 70.0, 15.0) ~= canvas.NODE_NONE then return 223 end
	if canvas.hit_test(&c, -5.0, -5.0) ~= canvas.NODE_NONE then return 224 end
	if canvas.hit_test(&c, 15.0, 15.0) == outer then return 225 end

	local inner = canvas.add_group(&c, box)
	if inner == canvas.NODE_NONE then return 226 end
	if canvas.set_rect(&c, inner, 40.0, 20.0, 100.0, 100.0) ~= bt.OK then return 227 end
	if canvas.set_clip(&c, inner, 1) ~= bt.OK then return 228 end
	local leaf = canvas.add_rect(&c, inner, 0.0, 0.0, 40.0, 40.0, COL_C)
	if leaf == canvas.NODE_NONE then return 229 end
	if bn(&c, inner, &bo) ~= bt.OK then return 230 end
	if not near(bo.x, 50.0, 0.0001) or not near(bo.y, 30.0, 0.0001) then return 231 end
	if not near(bo.clip_x, 50.0, 0.0001) or not near(bo.clip_y, 30.0, 0.0001) then return 232 end
	if not near(bo.clip_w, 10.0, 0.0001) or not near(bo.clip_h, 20.0, 0.0001) then return 233 end
	if bn(&c, leaf, &bo) ~= bt.OK then return 234 end
	if not near(bo.clip_w, 10.0, 0.0001) or not near(bo.clip_h, 20.0, 0.0001) then return 235 end
	if canvas.hit_test(&c, 55.0, 35.0) ~= leaf then return 236 end
	if canvas.hit_test(&c, 30.0, 35.0) ~= box then return 237 end
	if canvas.hit_test(&c, 65.0, 35.0) ~= canvas.NODE_NONE then return 238 end

	local outside = canvas.add_rect(&c, box, 200.0, 200.0, 10.0, 10.0, COL_A)
	if canvas.set_clip(&c, outside, 1) ~= bt.OK then return 260 end
	if bn(&c, outside, &bo) ~= bt.OK or bo.clip_w ~= 0.0 or bo.clip_h ~= 0.0 then return 261 end
	if canvas.set_clip(&c, inner, 0) ~= bt.OK then return 239 end
	if bn(&c, inner, &bo) ~= bt.OK then return 240 end
	if not near(bo.clip_x, 10.0, 0.0001) or not near(bo.clip_y, 10.0, 0.0001) then return 241 end
	if not near(bo.clip_w, 50.0, 0.0001) or not near(bo.clip_h, 40.0, 0.0001) then return 242 end

	// Visibility inheritance across the whole subtree
	if canvas.set_visible(&c, box, 0) ~= bt.OK then return 243 end
	if bn(&c, child, &bo) ~= bt.OK or bo.visible ~= 0 then return 244 end
	if bn(&c, inner, &bo) ~= bt.OK or bo.visible ~= 0 then return 245 end
	if bn(&c, leaf, &bo) ~= bt.OK or bo.visible ~= 0 then return 246 end
	if canvas.hit_test(&c, 55.0, 35.0) ~= canvas.NODE_NONE then return 247 end
	if canvas.set_visible(&c, box, 1) ~= bt.OK then return 248 end
	if bn(&c, leaf, &bo) ~= bt.OK or bo.visible ~= 1 then return 249 end

	// Hierarchical scale transforms clip and geometry together
	local sg = canvas.add_group(&c, canvas.NODE_ROOT)
	if sg == canvas.NODE_NONE then return 250 end
	if canvas.set_rect(&c, sg, 5.0, 5.0, 20.0, 20.0) ~= bt.OK then return 251 end
	if canvas.set_scale(&c, sg, 2.0, 3.0) ~= bt.OK then return 252 end
	if canvas.set_clip(&c, sg, 1) ~= bt.OK then return 253 end
	if bn(&c, sg, &bo) ~= bt.OK then return 254 end
	if not near(bo.w, 40.0, 0.0001) or not near(bo.h, 60.0, 0.0001) then return 255 end
	if not near(bo.clip_x, 5.0, 0.0001) or not near(bo.clip_y, 5.0, 0.0001) then return 256 end
	if not near(bo.clip_w, 40.0, 0.0001) or not near(bo.clip_h, 60.0, 0.0001) then return 257 end
	return 0
end

// ---- Hit shapes, detail & stack ordering ----
function test_hit_shapes(): i32
	local nodes: [16]canvas.Node
	local c: canvas.Canvas = { ..0 }
	if canvas.init(&c, &nodes[0], 16, 200, 150) ~= bt.OK then return 300 end
	local disc = canvas.add_disc(&c, canvas.NODE_ROOT, 0.0, 0.0, 100.0, 100.0, COL_A)
	if disc == canvas.NODE_NONE then return 301 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= disc then return 302 end
	if canvas.hit_test(&c, 1.0, 1.0) ~= canvas.NODE_NONE then return 303 end
	if canvas.hit_test(&c, 2.0, 2.0) ~= canvas.NODE_NONE then return 304 end
	if canvas.hit_test(&c, 49.0, 50.0) ~= disc then return 305 end
	if canvas.hit_test(&c, 99.0, 50.0) ~= disc then return 306 end
	if canvas.hit_test(&c, 100.0, 50.0) ~= canvas.NODE_NONE then return 307 end
	if canvas.hit_test(&c, 50.0, 0.0) ~= disc then return 308 end
	if canvas.hit_test(nil, 50.0, 50.0) ~= canvas.NODE_NONE then return 309 end
	if canvas.hit_test(&c, 0.0, 0.0) ~= canvas.NODE_NONE then return 310 end
	local nan_v: f32 = 0.0
	nan_v = nan_v / nan_v
	if canvas.hit_test(&c, nan_v, 50.0) ~= canvas.NODE_NONE then return 311 end

	// Rotated sprite hit test follows the rotated rect, not the layout AABB
	if canvas.reset(&c) ~= bt.OK then return 312 end
	local sp = canvas.add_sprite(&c, canvas.NODE_ROOT, 0.0, 0.0, 100.0, 20.0, 0.0, 0.0, 1.0, 1.0, COL_B, 0)
	if sp == canvas.NODE_NONE then return 313 end
	if canvas.hit_test(&c, 10.0, 10.0) ~= sp then return 314 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= canvas.NODE_NONE then return 315 end
	if canvas.set_rotation(&c, sp, 1.57079633, 0.5, 0.5) ~= bt.OK then return 316 end
	if canvas.hit_test(&c, 10.0, 10.0) ~= canvas.NODE_NONE then return 317 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= sp then return 318 end
	if canvas.hit_test(&c, 50.0, 65.0) ~= canvas.NODE_NONE then return 319 end
	if canvas.hit_test(&c, 65.0, 10.0) ~= canvas.NODE_NONE then return 320 end
	if canvas.hit_test(&c, 50.0, 8.0) ~= sp then return 321 end
	local rotated: canvas.Hit
	if canvas.hit_test_detail(&c, 50.0, 50.0, &rotated) ~= bt.OK then return 350 end
	if rotated.local_x < 89.99 or rotated.local_x > 90.01 then return 351 end
	if rotated.local_y < 9.99 or rotated.local_y > 10.01 then return 352 end

	// Stacked rects: topmost hit, detail local coords, front-to-back stack
	if canvas.reset(&c) ~= bt.OK then return 322 end
	local r1 = canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 100.0, 100.0, COL_A)
	local r2 = canvas.add_rect(&c, canvas.NODE_ROOT, 20.0, 20.0, 100.0, 100.0, COL_B)
	local r3 = canvas.add_rect(&c, canvas.NODE_ROOT, 40.0, 40.0, 100.0, 100.0, COL_C)
	if r1 == canvas.NODE_NONE or r2 == canvas.NODE_NONE or r3 == canvas.NODE_NONE then return 323 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= r3 then return 324 end
	if canvas.hit_test(&c, 30.0, 30.0) ~= r2 then return 325 end
	if canvas.hit_test(&c, 10.0, 10.0) ~= r1 then return 326 end
	if canvas.hit_test(&c, 150.0, 150.0) ~= canvas.NODE_NONE then return 327 end
	local hd: canvas.Hit
	if canvas.hit_test_detail(&c, 50.0, 50.0, &hd) ~= bt.OK then return 328 end
	if hd.node ~= r3 or hd.order ~= 3 then return 329 end
	if not near(hd.local_x, 10.0, 0.0001) or not near(hd.local_y, 10.0, 0.0001) then return 330 end
	if canvas.hit_test_detail(&c, 1.0, 1.0, &hd) ~= bt.OK then return 331 end
	if hd.node ~= r1 or not near(hd.local_x, 1.0, 0.0001) then return 332 end
	if canvas.hit_test_detail(&c, 500.0, 500.0, &hd) ~= bt.OK then return 333 end
	if hd.node ~= canvas.NODE_NONE or hd.order ~= 0 then return 334 end
	if canvas.hit_test_detail(&c, 50.0, 50.0, nil) ~= bt.ERR_INVALID then return 335 end
	local stack: [8]u32
	local cnt = canvas.hit_test_all(&c, 50.0, 50.0, &stack[0], 8)
	if cnt ~= 3 then return 336 end
	if stack[0] ~= r3 or stack[1] ~= r2 or stack[2] ~= r1 then return 337 end
	local cnt2 = canvas.hit_test_all(&c, 50.0, 50.0, &stack[0], 2)
	if cnt2 ~= 2 then return 338 end
	if stack[0] ~= r3 or stack[1] ~= r2 then return 339 end
	if canvas.hit_test_all(&c, 50.0, 50.0, &stack[0], 0) ~= 0 then return 340 end
	if canvas.hit_test_all(&c, 50.0, 50.0, nil, 1) ~= bt.ERR_INVALID then return 341 end
	if canvas.set_hit(&c, r3, 0) ~= bt.OK then return 342 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= r2 then return 343 end
	if canvas.set_visible(&c, r2, 0) ~= bt.OK then return 344 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= r1 then return 345 end
	if canvas.set_visible(&c, r2, 1) ~= bt.OK then return 346 end
	if canvas.hit_test(&c, 50.0, 50.0) ~= r2 then return 347 end
	return 0
end

// ---- Reverse painter hit traversal with reordered nested nodes ----
function test_hit_reorder(): i32
	local nodes: [32]canvas.Node
	local c: canvas.Canvas = { ..0 }
	if canvas.init(&c, &nodes[0], 32, 200, 150) ~= bt.OK then return 1 end
	local back = canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 100.0, 100.0, COL_A)
	local g = canvas.add_group(&c, canvas.NODE_ROOT)
	if back == canvas.NODE_NONE or g == canvas.NODE_NONE then return 2 end
	if canvas.set_rect(&c, g, 10.0, 10.0, 80.0, 80.0) ~= bt.OK then return 3 end
	if canvas.set_hit(&c, g, 0) ~= bt.OK then return 4 end
	local mid = canvas.add_rect(&c, g, 0.0, 0.0, 80.0, 80.0, COL_B)
	local nested = canvas.add_group(&c, g)
	if mid == canvas.NODE_NONE or nested == canvas.NODE_NONE then return 5 end
	if canvas.set_rect(&c, nested, 20.0, 20.0, 40.0, 40.0) ~= bt.OK then return 6 end
	if canvas.set_hit(&c, nested, 0) ~= bt.OK then return 7 end
	local top = canvas.add_rect(&c, nested, 0.0, 0.0, 40.0, 40.0, COL_C)
	local front = canvas.add_rect(&c, canvas.NODE_ROOT, 50.0, 50.0, 50.0, 50.0, COL_D)
	if top == canvas.NODE_NONE or front == canvas.NODE_NONE then return 8 end
	// Reparent mid after front -> painter order diverges from allocation order
	if canvas.set_parent(&c, mid, canvas.NODE_ROOT) ~= bt.OK then return 9 end
	if canvas.hit_test(&c, 55.0, 55.0) ~= mid then return 10 end
	local stack: [8]u32
	local cnt = canvas.hit_test_all(&c, 55.0, 55.0, &stack[0], 8)
	if cnt ~= 4 then return 11 end
	if stack[0] ~= mid or stack[1] ~= front or stack[2] ~= top or stack[3] ~= back then return 12 end
	if canvas.hit_test_all(&c, 55.0, 55.0, &stack[0], 2) ~= 2 then return 13 end
	if stack[0] ~= mid or stack[1] ~= front then return 14 end
	local hd: canvas.Hit
	if canvas.hit_test_detail(&c, 55.0, 55.0, &hd) ~= bt.OK then return 15 end
	if hd.node ~= mid or hd.order ~= 6 then return 16 end
	if not near(hd.local_x, 55.0, 0.0001) or not near(hd.local_y, 55.0, 0.0001) then return 17 end
	// Reparent the nested subtree: allocation order 4/5 now paints above mid/front
	if canvas.set_parent(&c, nested, canvas.NODE_ROOT) ~= bt.OK then return 18 end
	if canvas.hit_test(&c, 55.0, 55.0) ~= top then return 19 end
	cnt = canvas.hit_test_all(&c, 55.0, 55.0, &stack[0], 8)
	if cnt ~= 4 then return 20 end
	if stack[0] ~= top or stack[1] ~= mid or stack[2] ~= front or stack[3] ~= back then return 21 end
	// Reordered nested node with no hit flag is skipped, revealing its parent
	if canvas.set_hit(&c, top, 0) ~= bt.OK then return 22 end
	if canvas.hit_test(&c, 55.0, 55.0) ~= mid then return 23 end
	cnt = canvas.hit_test_all(&c, 55.0, 55.0, &stack[0], 8)
	if cnt ~= 3 then return 24 end
	if stack[0] ~= mid or stack[1] ~= front or stack[2] ~= back then return 25 end
	return 0
end

// ---- Batcher helpers ----
function setup_batch(b: *ui2d.Ui2dBatcher, dev: *bt.Device, vb: *ui2d.UiVertex, vb_count: u32,
	ib: *u32, ib_count: u32, ubo: *u8, batches: *ui2d.UiBatch, batch_count: u32, vpw: u32, vph: u32): i32
	local vb_buf: bt.Buffer = { cpu_va = vb as u64, size = (vb_count as u64) * 48, ..0 }
	local ib_buf: bt.Buffer = { cpu_va = ib as u64, size = (ib_count as u64) * 4, ..0 }
	local ubo_buf: bt.Buffer = { cpu_va = ubo as u64, size = 256, ..0 }
	local cfg: ui2d.Ui2dConfig = {
		dev = dev,
		vb_buf = vb_buf,
		ib_buf = ib_buf,
		ubo_buf = ubo_buf,
		batches = batches,
		max_batches = batch_count,
		..0
	}
	local rc = ui2d.init(b, &cfg)
	if rc ~= bt.OK then return rc end
	return ui2d.begin(b, vpw, vph)
end

function v_at(b: *ui2d.Ui2dBatcher, idx: u32): *ui2d.UiVertex
	local vs = b.vb_buf.cpu_va as *ui2d.UiVertex
	return &vs[idx as usize]
end

function color_near(v: *const ui2d.UiVertex, rgba: u32): bool
	local inv: f32 = 0.00392156862745098
	local r = (((rgba >> 24) & 0xFF) as f32) * inv
	local g = (((rgba >> 16) & 0xFF) as f32) * inv
	local b = (((rgba >> 8) & 0xFF) as f32) * inv
	local a = ((rgba & 0xFF) as f32) * inv
	if not near(v.r, r, 0.0002) or not near(v.g, g, 0.0002) then return false end
	if not near(v.b, b, 0.0002) or not near(v.a, a, 0.0002) then return false end
	return true
end

// ---- Ordered batch emission, clipping scissor, coalescing ----
function test_emit_order(): i32
	local nodes: [32]canvas.Node
	local c: canvas.Canvas = { ..0 }
	local vb: [256]ui2d.UiVertex
	local ib: [384]u32
	local ubo: [64]u32
	local batches: [32]ui2d.UiBatch
	local dev: bt.Device = { ..0 }
	local b: ui2d.Ui2dBatcher = { ..0 }
	if canvas.init(&c, &nodes[0], 32, 120, 80) ~= bt.OK then return 400 end
	if setup_batch(&b, &dev, &vb[0], 256, &ib[0], 384, (&ubo[0]) as *u8, &batches[0], 32, 120, 80) ~= bt.OK then return 401 end

	local g = canvas.add_group(&c, canvas.NODE_ROOT)
	if g == canvas.NODE_NONE then return 402 end
	if canvas.set_rect(&c, g, 10.0, 10.0, 50.0, 40.0) ~= bt.OK then return 403 end
	if canvas.set_clip(&c, g, 1) ~= bt.OK then return 404 end
	local a = canvas.add_rect(&c, g, 0.0, 0.0, 100.0, 20.0, COL_A)
	local bn2 = canvas.add_rect(&c, g, 0.0, 30.0, 20.0, 10.0, COL_B)
	local hidden = canvas.add_rect(&c, canvas.NODE_ROOT, 5.0, 5.0, 10.0, 10.0, COL_C)
	local cn = canvas.add_rect(&c, canvas.NODE_ROOT, 70.0, 0.0, 10.0, 10.0, COL_C)
	local clipped_out = canvas.add_rect(&c, g, 300.0, 0.0, 10.0, 10.0, COL_D)
	if a == canvas.NODE_NONE or bn2 == canvas.NODE_NONE or hidden == canvas.NODE_NONE then return 405 end
	if cn == canvas.NODE_NONE or clipped_out == canvas.NODE_NONE then return 406 end
	if canvas.set_visible(&c, hidden, 0) ~= bt.OK then return 407 end

	if canvas.emit_batches(nil, &b) ~= bt.ERR_INVALID then return 408 end
	if canvas.emit_batches(&c, nil) ~= bt.ERR_INVALID then return 409 end
	if canvas.emit_batches(&c, &b) ~= bt.OK then return 410 end
	if b.vert_count ~= 12 or b.index_count ~= 18 then return 411 end
	if b.batch_count ~= 2 then return 412 end
	local bat0 = &batches[0]
	local bat1 = &batches[1]
	if bat0.scissor.x ~= 10 or bat0.scissor.y ~= 10 or bat0.scissor.w ~= 50 or bat0.scissor.h ~= 40 then return 413 end
	if bat0.index_count ~= 12 then return 414 end
	if bat1.scissor.x ~= 0 or bat1.scissor.y ~= 0 or bat1.scissor.w ~= 120 or bat1.scissor.h ~= 80 then return 415 end
	if bat1.index_count ~= 6 then return 416 end
	local v0 = v_at(&b, 0)
	if not near(v0.sx, 10.0, 0.0001) or not near(v0.sy, 10.0, 0.0001) then return 417 end
	if not color_near(v0, COL_A) or not near(v0.mode, 0.0, 0.0001) then return 418 end
	// Quad a extends past clip (x1=110) and is still emitted under clip scissor
	local v1 = v_at(&b, 1)
	if not near(v1.sx, 110.0, 0.0001) or not near(v1.sy, 10.0, 0.0001) then return 419 end
	local v4 = v_at(&b, 4)
	if not near(v4.sx, 10.0, 0.0001) or not near(v4.sy, 40.0, 0.0001) then return 420 end
	if not color_near(v4, COL_B) then return 421 end
	local v8 = v_at(&b, 8)
	if not near(v8.sx, 70.0, 0.0001) or not near(v8.sy, 0.0, 0.0001) then return 422 end
	if not color_near(v8, COL_C) then return 423 end
	// First index buffer triangle references quad 0
	if ib[0] ~= 0 or ib[1] ~= 1 or ib[2] ~= 2 or ib[3] ~= 0 or ib[4] ~= 2 or ib[5] ~= 3 then return 424 end
	if ib[12] ~= 8 or ib[13] ~= 9 or ib[14] ~= 10 or ib[15] ~= 8 or ib[16] ~= 10 or ib[17] ~= 11 then return 425 end

	// Fractional clip rounds outward to floor/ceil scissor pixels
	if canvas.reset(&c) ~= bt.OK then return 426 end
	if ui2d.begin(&b, 120, 80) ~= bt.OK then return 427 end
	local fg = canvas.add_group(&c, canvas.NODE_ROOT)
	if fg == canvas.NODE_NONE then return 428 end
	if canvas.set_rect(&c, fg, 1.5, 1.5, 10.25, 10.25) ~= bt.OK then return 429 end
	if canvas.set_clip(&c, fg, 1) ~= bt.OK then return 430 end
	if canvas.add_rect(&c, fg, 0.0, 0.0, 5.0, 5.0, COL_A) == canvas.NODE_NONE then return 431 end
	if canvas.emit_batches(&c, &b) ~= bt.OK then return 432 end
	if b.batch_count ~= 1 then return 433 end
	local fb = &batches[0]
	if fb.scissor.x ~= 1 or fb.scissor.y ~= 1 or fb.scissor.w ~= 11 or fb.scissor.h ~= 11 then return 434 end

	// Scissor change between ordered nodes creates ordered sub-batches
	if canvas.reset(&c) ~= bt.OK then return 435 end
	if ui2d.begin(&b, 120, 80) ~= bt.OK then return 436 end
	local g1 = canvas.add_group(&c, canvas.NODE_ROOT)
	if g1 == canvas.NODE_NONE then return 437 end
	if canvas.set_rect(&c, g1, 10.0, 10.0, 50.0, 40.0) ~= bt.OK then return 438 end
	if canvas.set_clip(&c, g1, 1) ~= bt.OK then return 439 end
	if canvas.add_rect(&c, g1, 0.0, 0.0, 5.0, 5.0, COL_A) == canvas.NODE_NONE then return 440 end
	local mid = canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 5.0, 5.0, COL_B)
	if mid == canvas.NODE_NONE then return 441 end
	local g2 = canvas.add_group(&c, canvas.NODE_ROOT)
	if g2 == canvas.NODE_NONE then return 442 end
	if canvas.set_rect(&c, g2, 10.0, 10.0, 50.0, 40.0) ~= bt.OK then return 443 end
	if canvas.set_clip(&c, g2, 1) ~= bt.OK then return 444 end
	if canvas.add_rect(&c, g2, 0.0, 0.0, 5.0, 5.0, COL_C) == canvas.NODE_NONE then return 445 end
	if canvas.emit_batches(&c, &b) ~= bt.OK then return 446 end
	if b.batch_count ~= 3 then return 447 end
	if batches[0].scissor.x ~= 10 or batches[0].index_count ~= 6 then return 448 end
	if batches[1].scissor.x ~= 0 or batches[1].index_count ~= 6 then return 449 end
	if batches[2].scissor.x ~= 10 or batches[2].index_count ~= 6 then return 450 end
	if not color_near(v_at(&b, 0), COL_A) then return 451 end
	if not color_near(v_at(&b, 4), COL_B) then return 452 end
	if not color_near(v_at(&b, 8), COL_C) then return 453 end
	return 0
end

// ---- Primitive modes through existing ui2d primitives ----
function test_emit_modes(): i32
	local nodes: [32]canvas.Node
	local c: canvas.Canvas = { ..0 }
	local vb: [256]ui2d.UiVertex
	local ib: [384]u32
	local ubo: [64]u32
	local batches: [32]ui2d.UiBatch
	local dev: bt.Device = { ..0 }
	local b: ui2d.Ui2dBatcher = { ..0 }
	if canvas.init(&c, &nodes[0], 32, 200, 150) ~= bt.OK then return 500 end
	if setup_batch(&b, &dev, &vb[0], 256, &ib[0], 384, (&ubo[0]) as *u8, &batches[0], 32, 200, 150) ~= bt.OK then return 501 end

	local r = canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 10.0, 10.0, COL_A)
	local rd = canvas.add_rounded(&c, canvas.NODE_ROOT, 10.0, 0.0, 20.0, 10.0, 3.0, COL_B)
	local bd = canvas.add_border(&c, canvas.NODE_ROOT, 30.0, 0.0, 20.0, 10.0, 4.0, 2.0, COL_C)
	local ol = canvas.add_outline(&c, canvas.NODE_ROOT, 50.0, 0.0, 10.0, 10.0, 2.0, COL_D)
	local sh = canvas.add_shadow(&c, canvas.NODE_ROOT, 0.0, 20.0, 20.0, 10.0, 3.0, COL_A)
	local di = canvas.add_disc(&c, canvas.NODE_ROOT, 30.0, 20.0, 20.0, 10.0, COL_B)
	local sp = canvas.add_sprite(&c, canvas.NODE_ROOT, 60.0, 20.0, 20.0, 10.0, 0.25, 0.5, 0.75, 1.0, COL_C, canvas.OPT_FLIP_H)
	local gr = canvas.add_grad(&c, canvas.NODE_ROOT, 0.0, 40.0, 20.0, 10.0, COL_A, COL_B, COL_C, COL_D)
	if r == canvas.NODE_NONE or rd == canvas.NODE_NONE or bd == canvas.NODE_NONE or ol == canvas.NODE_NONE then return 502 end
	if sh == canvas.NODE_NONE or di == canvas.NODE_NONE or sp == canvas.NODE_NONE or gr == canvas.NODE_NONE then return 503 end
	// Fully transparent shadow is skipped by ui2d primitive
	local sh0 = canvas.add_shadow(&c, canvas.NODE_ROOT, 0.0, 70.0, 10.0, 10.0, 2.0, 0x00000000)
	if sh0 == canvas.NODE_NONE then return 504 end
	if canvas.emit_batches(&c, &b) ~= bt.OK then return 505 end
	if b.vert_count ~= 44 then return 506 end
	if b.batch_count ~= 1 then return 507 end
	if b.index_count ~= 66 then return 508 end

	local q0 = v_at(&b, 0)
	if not near(q0.sx, 0.0, 0.0001) or not near(q0.mode, 0.0, 0.0001) then return 509 end
	if not color_near(q0, COL_A) then return 510 end
	local q1 = v_at(&b, 4)
	if not near(q1.sx, 10.0, 0.0001) or not near(q1.mode, 4.0, 0.0001) or not near(q1.param, 3.0, 0.0001) then return 511 end
	if not color_near(q1, COL_B) then return 512 end
	local q2 = v_at(&b, 8)
	if not near(q2.mode, 7.0, 0.0001) then return 513 end
	if not near(q2.param, 2052.0, 0.0001) then return 514 end // border 2 * 1024 + radius 4
	if not color_near(q2, COL_C) then return 515 end
	// outline: 4 solid quads
	for oi in 0 ..< 4 do
		local q = v_at(&b, 12 + (oi as u32) * 4)
		if not near(q.mode, 0.0, 0.0001) then return 516 end
		if not color_near(q, COL_D) then return 517 end
	end
	local shv = v_at(&b, 28)
	if not near(shv.mode, 6.0, 0.0001) then return 518 end
	if not near(shv.param, 3.0, 0.0001) then return 519 end
	if not near(shv.sx, -6.0, 0.001) or not near(shv.sy, 14.0, 0.001) then return 520 end
	if not color_near(shv, COL_A) then return 521 end
	local div = v_at(&b, 32)
	if not near(div.mode, 3.0, 0.0001) or not near(div.sx, 35.0, 0.0001) or not near(div.sy, 20.0, 0.0001) then return 522 end
	if not near(div.param, 0.0, 0.0001) then return 523 end
	if not color_near(div, COL_B) then return 524 end
	local sv = v_at(&b, 36)
	if not near(sv.mode, 1.0, 0.0001) then return 525 end
	if not near(sv.u, 0.75, 0.0001) or not near(sv.v, 0.5, 0.0001) then return 526 end
	local sv1 = v_at(&b, 37)
	if not near(sv1.u, 0.25, 0.0001) then return 527 end
	local g0 = v_at(&b, 40)
	local g1 = v_at(&b, 41)
	local g2 = v_at(&b, 42)
	local g3 = v_at(&b, 43)
	if not color_near(g0, COL_A) or not color_near(g1, COL_B) then return 528 end
	if not color_near(g2, COL_C) or not color_near(g3, COL_D) then return 529 end

	// Uneven frame intervals, exact boundary, seek, wrap and hold. Keep the horizontal flip.
	local frames: [3]canvas.SpriteFrame
	frames[0] = { end_tick = 2, u1 = 0.25, v1 = 1.0, ..0 }
	frames[1] = { end_tick = 7, u0 = 0.25, u1 = 0.5, v1 = 1.0, ..0 }
	frames[2] = { end_tick = 9, u0 = 0.5, u1 = 0.75, v1 = 1.0, ..0 }
	local clip: canvas.SpriteClip
	if clip:init(&frames[0], 3, 1) ~= bt.OK then return 550 end
	if canvas.animate_sprite(&c, r, &clip, 2) ~= bt.ERR_INVALID then return 551 end
	if canvas.animate_sprite(&c, sp, &clip, 2) ~= bt.OK or nodes[sp].u0 ~= 0.25 then return 552 end
	if canvas.animate_sprite(&c, sp, &clip, 9) ~= bt.OK or nodes[sp].u0 ~= 0.0 then return 553 end
	if canvas.animate_sprite(&c, sp, &clip, 9000000006) ~= bt.OK or nodes[sp].u0 ~= 0.25 then return 554 end
	if clip:init(&frames[0], 3, 0) ~= bt.OK then return 555 end
	if canvas.animate_sprite(&c, sp, &clip, 99) ~= bt.OK or nodes[sp].u0 ~= 0.5 then return 556 end
	if canvas.animate_sprite(&c, sp, &clip, 1) ~= bt.OK or c.dirty ~= 0 then return 557 end
	if ui2d.begin(&b, 200, 150) ~= bt.OK or canvas.emit_batches(&c, &b) ~= bt.OK then return 558 end
	if v_at(&b, 36).u ~= 0.25 or v_at(&b, 37).u ~= 0.0 then return 559 end
	// Page changes reuse descriptors without disturbing the caller's binding.
	local page_a: bt.Texture = { gpu_va = 4096, width = 32, height = 32, format = bt.FMT_RGBA8, ..0 }
	local page_b: bt.Texture = { gpu_va = 8192, width = 32, height = 32, format = bt.FMT_RGBA8, ..0 }
	frames[0].page = &page_a
	frames[1].page = &page_b
	if clip:init(&frames[0], 3, 1) ~= bt.OK then return 561 end
	if canvas.reset(&c) ~= bt.OK or ui2d.begin(&b, 200, 150) ~= bt.OK then return 562 end
	local storage: [16]u64
	b.tex_tbl_buf = { cpu_va = (&storage[0]) as u64, gpu_va = 16384, size = 128, ..0 }
	if ui2d.set_texture(&b, 32768) ~= bt.OK then return 563 end
	for i in 0 ..< 4 do
		local sprite = canvas.add_sprite(&c, 0, 0.0, 0.0, 10.0, 10.0, 0.0, 0.0, 1.0, 1.0, COL_A, 0)
		local tick: u64 = 0
		if i == 2 then tick = 2 end
		if canvas.animate_sprite(&c, sprite, &clip, tick) ~= bt.OK then return 564 end
	end
	if canvas.emit_batches(&c, &b) ~= bt.OK or b.batch_count ~= 3 then return 565 end
	if batches[0].index_count ~= 12 or batches[0].tex_table_va ~= 16384 or batches[1].tex_table_va ~= 16448 or batches[2].tex_table_va ~= 16384 then return 566 end
	if b.tex_tbl_cursor ~= 128 or b.cur_tex_va ~= 32768 then return 567 end
	if ui2d.begin(&b, 200, 150) ~= bt.OK or ui2d.set_texture(&b, 32768) ~= bt.OK then return 568 end
	b.tex_tbl_buf.size = 64
	if canvas.emit_batches(&c, &b) ~= bt.ERR_OVERFLOW or b.cur_tex_va ~= 32768 then return 569 end
	frames[1].end_tick = 2
	if clip:init(&frames[0], 3, 1) ~= bt.ERR_INVALID then return 560 end

	// Scaled node scales radius/border/blur/thickness in world units
	if canvas.reset(&c) ~= bt.OK then return 530 end
	if ui2d.begin(&b, 200, 150) ~= bt.OK then return 531 end
	local sg = canvas.add_group(&c, canvas.NODE_ROOT)
	if sg == canvas.NODE_NONE then return 532 end
	if canvas.set_scale(&c, sg, 2.0, 2.0) ~= bt.OK then return 533 end
	if canvas.add_rounded(&c, sg, 0.0, 0.0, 10.0, 10.0, 3.0, COL_A) == canvas.NODE_NONE then return 534 end
	if canvas.emit_batches(&c, &b) ~= bt.OK then return 535 end
	if b.vert_count ~= 4 then return 536 end
	local swv = v_at(&b, 0)
	if not near(swv.sx, 0.0, 0.0001) or not near(swv.sy, 0.0, 0.0001) then return 537 end
	local v2 = v_at(&b, 2)
	if not near(v2.sx, 20.0, 0.0001) or not near(v2.sy, 20.0, 0.0001) then return 538 end
	if not near(swv.param, 6.0, 0.0001) then return 539 end

	// Disc textured option and rotated disc angle pass through
	if canvas.reset(&c) ~= bt.OK then return 540 end
	if ui2d.begin(&b, 200, 150) ~= bt.OK then return 541 end
	local d2 = canvas.add_disc(&c, canvas.NODE_ROOT, 0.0, 0.0, 20.0, 20.0, COL_A)
	if d2 == canvas.NODE_NONE then return 542 end
	if canvas.set_options(&c, d2, canvas.OPT_TEXTURED) ~= bt.OK then return 543 end
	if canvas.set_uvs(&c, d2, 0.1, 0.2, 0.9, 0.8) ~= bt.OK then return 544 end
	if canvas.set_rotation(&c, d2, 1.0, 0.5, 0.5) ~= bt.OK then return 545 end
	if canvas.emit_batches(&c, &b) ~= bt.OK then return 546 end
	local dv = v_at(&b, 0)
	if not near(dv.mode, 3.0, 0.0001) or not near(dv.param, 1.0, 0.0001) then return 547 end
	if not near(dv.u, 0.1, 0.0001) or not near(dv.v, 0.2, 0.0001) then return 548 end
	return 0
end

// ---- Capacity bounds through batcher ----
function test_emit_capacity(): i32
	local nodes: [16]canvas.Node
	local c: canvas.Canvas = { ..0 }
	local vb: [4]ui2d.UiVertex
	local ib: [6]u32
	local ubo: [64]u32
	local batches: [1]ui2d.UiBatch
	local dev: bt.Device = { ..0 }
	local b: ui2d.Ui2dBatcher = { ..0 }
	if canvas.init(&c, &nodes[0], 16, 100, 100) ~= bt.OK then return 600 end
	if setup_batch(&b, &dev, &vb[0], 4, &ib[0], 6, (&ubo[0]) as *u8, &batches[0], 1, 100, 100) ~= bt.OK then return 601 end
	if canvas.add_rect(&c, canvas.NODE_ROOT, 0.0, 0.0, 10.0, 10.0, COL_A) == canvas.NODE_NONE then return 602 end
	if canvas.add_rect(&c, canvas.NODE_ROOT, 10.0, 0.0, 10.0, 10.0, COL_B) == canvas.NODE_NONE then return 603 end
	if canvas.emit_batches(&c, &b) ~= bt.ERR_OVERFLOW then return 604 end
	if b.vert_count ~= 4 or b.index_count ~= 6 then return 605 end
	if not color_near(v_at(&b, 0), COL_A) then return 606 end
	return 0
end

export function run_canvas_tests(): i32
	local rc = test_hierarchy()
	if rc ~= 0 then return rc end
	rc = test_clipping()
	if rc ~= 0 then return rc end
	rc = test_hit_shapes()
	if rc ~= 0 then return rc end
	rc = test_hit_reorder()
	if rc ~= 0 then return rc end
	rc = test_emit_order()
	if rc ~= 0 then return rc end
	rc = test_emit_modes()
	if rc ~= 0 then return rc end
	return test_emit_capacity()
end

end

HYDRO_EOF

"$HYDRO" check "$TMP/canvas_rt.hydro" >/dev/null
"$HYDRO" compile --reproducible -I "$ROOT" "$TMP/canvas_rt.hydro" -o "$TMP/canvas_rt.asm"

cat > "$TMP/driver.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ui2d.asm" as ui2d
import "std/bifrost/ergo_canvas.asm" as canvas
import "$TMP/canvas_rt.asm" as rt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke rt.run_canvas_tests
			a0 := r0
			invoke osproc.exit
		end
	end

emit osproc.text
emit bf.core
emit bf.swapchain
emit ui2d.text
emit canvas.text
emit rt.text
text_end:
align 4096
mem_end:
EOF

"$SAP" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/canvas_x64"
"$SAP" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/canvas_a64"
chmod +x "$TMP/canvas_x64" "$TMP/canvas_a64"

if [ "$X64_CAN_RUN" -eq 1 ]; then
	set +e
	run_x64 "$TMP/canvas_x64"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		echo "FAIL: sysv_x64 canvas runtime exited $rc"
		exit 1
	fi
	echo "  PASS: sysv_x64 retained canvas suite"
else
	echo "  SKIP: sysv_x64 execution unavailable on this host"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	set +e
	run_a64 "$TMP/canvas_a64"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ]; then
		echo "FAIL: aapcs64 canvas runtime exited $rc"
		exit 1
	fi
	echo "  PASS: aapcs64 retained canvas suite"
else
	echo "  SKIP: aapcs64 execution unavailable on this host"
fi

echo "ALL BIFROST RETAINED 2D CANVAS TESTS PASSED!"
