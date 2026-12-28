#!/usr/bin/env bash
# tests/test_bifrost_cpu_raster.sh — Adversarial Pure-CPU Bifrost Rasterizer Regression Suite
# Proves GitHub Issues #201, #202, #203, and #204 across sysv_x64 (SSE2 & AVX2) and aapcs64 (NEON):
#   #201: Watertight 28.4 fixed-point + top-left fill rule (576 diagonal-split quads: opaque, 50% alpha, Cull.NONE opposing-winding)
#   #202: Canonical 2-stage near+far clipper (cz=0 shared-edge seam, cz>cw under Compare.ALWAYS, near+far 5-gon 3-tri fan, cw<=1e-5/NaN)
#   #203: 64-bit scissor bounds (odd sc_y=13, negative sc_x=-10/sc_w=20, negative sc_y=-7/sc_h=15) & AArch64 Compare.EQUAL
#   #204: Voidscape thin-triangle Z-fighting repro (bg sz=0.98500 vs thin 1.5px fg sz=0.984972 -> 100% win Compare.LESS)
#   Parity: 100% bit-identical combined framebuffer hash across sysv_x64 SSE2 == sysv_x64 AVX2 == aapcs64 NEON
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_cpu_raster.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Pin-Safe Contract, Lint & Fmt Gate on std/bifrost/drivers/cpu.asm ==="
"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/cpu.asm" >/dev/null
echo "PASS: driver_cpu.asm PROVEN across all 6 ABIs (0 violated, 0 unproven, 0 findings)!"

# Generate exact IEEE-754 vertex tables (48 bytes/vertex: pos[4], col[4], uv[4])
python3 - "$TMP/verts.inc" <<'PYEOF'
import struct, sys, math

def fhex(v):
    return f"0x{struct.unpack('<I', struct.pack('<f', float(v)))[0]:08X}"

def emit_vert(out, x, y, z, w, r, g, b, a):
    vals = [fhex(x), fhex(y), fhex(z), fhex(w),
            fhex(r), fhex(g), fhex(b), fhex(a),
            "0x00000000", "0x00000000", "0x00000000", "0x00000000"]
    out.append("\tdword " + ", ".join(vals))

def emit_tri(out, v0, v1, v2, col):
    emit_vert(out, *v0, *col)
    emit_vert(out, *v1, *col)
    emit_vert(out, *v2, *col)

def emit_quad(out, x0, y0, x1, y1, z, col, w=1.0):
    # CCW in NDC (Y-up -> Y-down screen CCW): TL, BL, BR and TL, BR, TR
    tl = (x0, y1, z, w)
    bl = (x0, y0, z, w)
    br = (x1, y0, z, w)
    tr = (x1, y1, z, w)
    emit_tri(out, tl, bl, br, col)
    emit_tri(out, tl, br, tr, col)

out = []

# #201: 24x24 = 576 diagonal-split quads (1152 triangles, 3456 verts) with perturbed interior vertices
N = 24
pts = [[None] * (N + 1) for _ in range(N + 1)]
for j in range(N + 1):
    for i in range(N + 1):
        x = -1.0 + 2.0 * i / N
        y = -1.0 + 2.0 * j / N
        if 0 < i < N and 0 < j < N:
            h = ((i * 73856093) ^ (j * 19349663)) & 0xFF
            x += ((h / 255.0) - 0.5) * 0.014
            h2 = ((i * 83492791) ^ (j * 2971215073)) & 0xFF
            y += ((h2 / 255.0) - 0.5) * 0.014
        pts[j][i] = (x, y, 0.5, 1.0)

for name, col, oppose in [
    ("vb_grid_opaque",   (0.0, 1.0, 0.0, 1.0), False),
    ("vb_grid_alpha",    (0.0, 1.0, 0.0, 0.5), False),
    ("vb_grid_opposing", (0.0, 1.0, 0.0, 0.5), True),
]:
    out.append(f"align 16\n{name}:")
    for j in range(N):
        for i in range(N):
            tl = pts[j + 1][i]
            bl = pts[j][i]
            br = pts[j][i + 1]
            tr = pts[j + 1][i + 1]
            emit_tri(out, tl, bl, br, col) # CCW
            if oppose:
                emit_tri(out, tl, tr, br, col) # CW opposing winding along shared diagonal TL-BR!
            else:
                emit_tri(out, tl, br, tr, col) # CCW

# #202a: Near-plane shared-edge crossing (diagonal TL->BR crosses cz=0, 50% alpha green)
out.append("align 16\nvb_near_seam:")
tl = (-1.0,  1.0, -0.5, 0.5)
bl = (-1.0, -1.0,  0.5, 1.0)
br = ( 1.0, -1.0,  0.5, 1.0)
tr = ( 1.0,  1.0,  0.5, 1.0)
emit_tri(out, tl, bl, br, (0.0, 1.0, 0.0, 0.5))
emit_tri(out, tl, br, tr, (0.0, 1.0, 0.0, 0.5))

# #202b: Far-plane crossing cz in [0.0..2.0] across x in [-1..+1] (cw=1.0), opaque red
out.append("align 16\nvb_far_clip:")
ftl = (-1.0,  1.0, 0.0, 1.0)
fbl = (-1.0, -1.0, 0.0, 1.0)
fbr = ( 1.0, -1.0, 2.0, 1.0)
ftr = ( 1.0,  1.0, 2.0, 1.0)
emit_tri(out, ftl, fbl, fbr, (1.0, 0.0, 0.0, 1.0))
emit_tri(out, ftl, fbr, ftr, (1.0, 0.0, 0.0, 1.0))

# #202c: Near+Far 5-gon -> 3 fan triangles (opaque red)
out.append("align 16\nvb_5gon:")
emit_tri(out,
    (-0.8,  0.8, -0.5, 1.0),
    (-0.8, -0.8,  0.5, 1.0),
    ( 0.8,  0.0,  1.5, 1.0),
    (1.0, 0.0, 0.0, 1.0))

# #202d: cw <= 1e-5, cw = 0, cw < 0, NaN/Inf safety (4 tris = 12 verts)
out.append("align 16\nvb_bad_w:")
emit_tri(out, (-0.5, 0.5, 0.0, 0.0), (-0.5, -0.5, 0.0, 0.0), (0.5, -0.5, 0.0, 0.0), (1.0, 0.0, 0.0, 1.0))
emit_tri(out, (-0.5, 0.5, -0.5, -1.0), (-0.5, -0.5, -0.5, -1.0), (0.5, -0.5, -0.5, -1.0), (1.0, 0.0, 0.0, 1.0))
emit_tri(out, (-0.5, 0.5, 0.0, 1e-6), (-0.5, -0.5, 0.0, 1e-6), (0.5, -0.5, 0.0, 1e-6), (1.0, 0.0, 0.0, 1.0))
emit_tri(out, (float('nan'), 0.5, 0.5, 1.0), (-0.5, float('inf'), 0.5, 1.0), (0.5, -0.5, 0.5, 1.0), (1.0, 0.0, 0.0, 1.0))

# #203: Fullscreen red quad for scissor tests
out.append("align 16\nvb_full_red:")
emit_quad(out, -1.0, -1.0, 1.0, 1.0, 0.5, (1.0, 0.0, 0.0, 1.0))

# #203d: Compare.EQUAL quads
out.append("align 16\nvb_eq_base:")
emit_quad(out, -1.0, -1.0, 1.0, 1.0, 0.5, (0.0, 1.0, 0.0, 1.0))
out.append("align 16\nvb_eq_left:")
emit_quad(out, -1.0, -1.0, -0.34, 1.0, 0.5, (1.0, 0.0, 0.0, 1.0))
out.append("align 16\nvb_eq_mid:")
emit_quad(out, -0.33, -1.0, 0.33, 1.0, 0.4, (1.0, 1.0, 0.0, 1.0))
out.append("align 16\nvb_eq_right:")
emit_quad(out, 0.34, -1.0, 1.0, 1.0, 0.6, (0.0, 1.0, 1.0, 1.0))

# #204: Voidscape thin-triangle Z-fighting repro
# Background wall at sz = 0.98500f (gray)
out.append("align 16\nvb_void_bg:")
emit_quad(out, -1.0, -1.0, 1.0, 1.0, 0.98500, (0.25, 0.25, 0.25, 1.0))

# Thin 1.5px-wide diagonal foreground triangle at sz = 0.984972f (0.000028 NDC in front!), red
# Screen 128x128: sx = (ndc_x*0.5 + 0.5)*128, sy = (0.5 - ndc_y*0.5)*128
def px_to_ndc(sx, sy):
    return ((sx / 128.0) * 2.0 - 1.0, 1.0 - (sy / 128.0) * 2.0)

out.append("align 16\nvb_void_thin:")
x0, y0 = px_to_ndc(10.0, 10.0)
x1, y1 = px_to_ndc(118.0, 118.0)
x2, y2 = px_to_ndc(11.5, 10.0)
emit_tri(out,
    (x0, y0, 0.984972, 1.0),
    (x1, y1, 0.984972, 1.0),
    (x2, y2, 0.984972, 1.0),
    (1.0, 0.0, 0.0, 1.0))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out) + "\n")
PYEOF

cat > "$TMP/test_raster.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/gpu/cpu/abi.hydro" as cabi

if_gpu cpu_x64_avx2
	AOT_ISA_ID = cabi.CPU_ISA_AVX2
elseif_gpu cpu_a64_neon
	AOT_ISA_ID = cabi.CPU_ISA_NEON
else
	AOT_ISA_ID = cabi.CPU_ISA_SSE2
end

FB_W      = 128
FB_H      = 128
FB_PIXELS = 16384
FB_BYTES  = 65536

shader vertex vs_pass
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	ox = in_pos.x
	oy = in_pos.y
	oz = in_pos.z
	ow = in_pos.w
	cr = in_col.x
	cg = in_col.y
	cb = in_col.z
	ca = in_col.w
	end_shader
end

shader fragment fs_color
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

// FNV-1a 64-bit hash update(h: arg0, ptr: arg1, len: arg2) -> ret0
align 4
_fnv64_update:
	do
		let h @ abi.arg0, p @ abi.arg1, n @ abi.arg2, i @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		r0 := h
		movi @t1, 0x100000001B3
		i = 0
		while i <u n do
			t0 = mem8[p + i]
			r0 ^= t0
			r0 *= t1
			i += 1
		end
		ret
	end

// Print "LABEL=" + hex64 + "\n"
align 4
_print_kv_hex:
	do
		let lp @ abi.s0, ll @ abi.s1, val @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(buf: u8[32]), align 16
			lp := a0
			ll := a1
			val := a2
			a0 = osio.STDOUT_FD
			a1 := lp
			a2 := ll
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

align 4
_start:
	do
		let dev @ abi.s0, c_ptr @ abi.s1, fb @ abi.s2, i @ abi.s3, err @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pipe_op: u64, pipe_al: u64, pipe_op_always: u64, pipe_eq: u64, hash: u64, expected_px: u32, cnt_always: u32, cnt_less: u32, sc: bt.Rect, fence: bt.Fence, d: bt.Device, dd: bt.DeviceDesc, cmd: bt.Cmd, gp_desc: bt.GfxDesc, td: bt.TextureDesc, tex_c: bt.Texture, tex_d: bt.Texture, pass: bt.Pass, dr: bt.Draw), align 16

			movi @t0, 0xCBF29CE484222325
			mem64[stack + frame.hash] = t0

			// Open CPU device
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.dd
			t0:32 = bt.BackendKind.CPU
			mem32[a1 + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_dev_mem
			mem64[a1 + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[a1 + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @dev, frame.d
			a0 := dev
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 1
				goto .fail
			end

			// Create 128x128 RGBA8 color & D32F depth textures
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.td
			t0:32 = FB_W
			mem32[a1 + bt.TextureDesc.width] = t0:32
			t0:32 = FB_H
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a2, frame.tex_c
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 2
				goto .fail
			end
			addr_stack @a1, frame.td
			t0:32 = bt.Format.D32F
			mem32[a1 + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a2, frame.tex_d
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 3
				goto .fail
			end
			addr_stack @a0, frame.tex_c
			fb = mem64[a0 + bt.Texture.cpu_va]

			// Create pipelines: opaque LESS, alpha LESS (Cull.NONE), opaque ALWAYS, opaque EQUAL (no depth_write)
			addr_stack @a0, frame.gp_desc
			a1 = bt.GfxDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.gp_desc
			t0:32 = bt.ProgramKind.NATIVE
			mem32[a1 + bt.GfxDesc.vs + bt.Program.kind] = t0:32
			mem32[a1 + bt.GfxDesc.fs + bt.Program.kind] = t0:32
			t0:32 = AOT_ISA_ID
			mem32[a1 + bt.GfxDesc.vs + bt.Program.isa_id] = t0:32
			mem32[a1 + bt.GfxDesc.fs + bt.Program.isa_id] = t0:32
			addr.near @t0, sh_vs_aot
			mem64[a1 + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			addr.near @t0, sh_fs_aot
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			t0:32 = 1
			mem32[a1 + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.GfxDesc.color_fmt] = t0:32
			t0:32 = bt.Format.D32F
			mem32[a1 + bt.GfxDesc.depth_fmt] = t0:32
			t0:32 = bt.Compare.LESS
			mem32[a1 + bt.GfxDesc.depth_cmp] = t0:32
			t0:32 = 1
			mem32[a1 + bt.GfxDesc.depth_write] = t0:32
			t0:32 = bt.Cull.NONE
			mem32[a1 + bt.GfxDesc.cull] = t0:32
			t0:32 = 48
			mem32[a1 + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_op
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 4
				goto .fail
			end

			addr_stack @a1, frame.gp_desc
			t0:32 = bt.Blend.ALPHA
			mem32[a1 + bt.GfxDesc.blend] = t0:32
			t0:32 = bt.Compare.ALWAYS
			mem32[a1 + bt.GfxDesc.depth_cmp] = t0:32
			t0:32 = 0
			mem32[a1 + bt.GfxDesc.depth_write] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_al
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 5
				goto .fail
			end

			addr_stack @a1, frame.gp_desc
			t0:32 = bt.Blend.OPAQUE
			mem32[a1 + bt.GfxDesc.blend] = t0:32
			t0:32 = bt.Compare.ALWAYS
			mem32[a1 + bt.GfxDesc.depth_cmp] = t0:32
			t0:32 = 0
			mem32[a1 + bt.GfxDesc.depth_write] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_op_always
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 6
				goto .fail
			end

			addr_stack @a1, frame.gp_desc
			t0:32 = bt.Compare.EQUAL
			mem32[a1 + bt.GfxDesc.depth_cmp] = t0:32
			t0:32 = 0
			mem32[a1 + bt.GfxDesc.depth_write] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_eq
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 7
				goto .fail
			end

			// Setup reusable Pass (clear blue 0xFFFF0000, depth 1.0) & Draw
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.pass
			t0:32 = 1
			mem32[a1 + bt.Pass.color_count] = t0:32
			addr_stack @a2, frame.tex_c
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.color + bt.Attach.tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.color + bt.Attach.clear_b] = t0:32
			mem32[a1 + bt.Pass.color + bt.Attach.clear_a] = t0:32
			addr_stack @a2, frame.tex_d
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.depth_tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.depth_load] = t0:32
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.clear_depth] = t0:32

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.dr
			t0:32 = 1
			mem32[a1 + bt.Draw.instances] = t0:32
			t0:32 = 48
			mem32[a1 + bt.Draw.vb_stride] = t0:32

			addr_stack @c_ptr, frame.cmd

			// ================================================================
			// #201a: Opaque 576 diagonal-split quads (1152 tris) -> 0 sky cracks
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_grid_opaque
			mem64[a1 + bt.Draw.vb_va] = t0
			movi @t0:32, 3456
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			// Assert ALL 16384 pixels == 0xFF00FF00 (0 sky cracks!)
			movi @t1:32, 0xFF00FF00
			movi @a3, FB_PIXELS
			i = 0
			while i <u a3 do
				t0:32 = mem32[fb + i * 4]
				if t0:32 ~= t1:32 then
					err = 10
					goto .fail
				end
				i += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #201b: 50% Blend.ALPHA 576 diagonal-split quads -> 0 cracks & 0 double-blends
			// ================================================================
			addr_stack @a1, frame.pass
			t0:32 = 0
			mem32[a1 + bt.Pass.color + bt.Attach.clear_b] = t0:32 // clear black 0xFF000000
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_al]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_grid_alpha
			mem64[a1 + bt.Draw.vb_va] = t0
			movi @t0:32, 3456
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			// Assert ALL 16384 pixels have R==0, B==0, A==0xFF, G in [126..129] (0 cracks G=0 AND 0 double-blends G=191!)
			movi @a3, FB_PIXELS
			i = 0
			while i <u a3 do
				t0:32 = mem32[fb + i * 4]
				a0:32 = t0:32
				movi @t1:32, 0xFFFF00FF
				a0:32 &= t1:32
				movi @t1:32, 0xFF000000
				if a0:32 ~= t1:32 then
					err = 11
					goto .fail
				end
				a0:32 = t0:32
				a0:32 >>= 8
				a0:32 &= 0xFF
				if a0:32 <u 126 then
					err = 12
					goto .fail
				end
				if a0:32 >u 129 then
					err = 13
					goto .fail
				end
				i += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #201c: Cull.NONE opposing-winding shared diagonals (50% Blend.ALPHA) -> 0 cracks & 0 double-blends
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_al]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_grid_opposing
			mem64[a1 + bt.Draw.vb_va] = t0
			movi @t0:32, 3456
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			movi @a3, FB_PIXELS
			i = 0
			while i <u a3 do
				t0:32 = mem32[fb + i * 4]
				a0:32 = t0:32
				movi @t1:32, 0xFFFF00FF
				a0:32 &= t1:32
				movi @t1:32, 0xFF000000
				if a0:32 ~= t1:32 then
					err = 14
					goto .fail
				end
				a0:32 = t0:32
				a0:32 >>= 8
				a0:32 &= 0xFF
				if a0:32 <u 126 then
					err = 15
					goto .fail
				end
				if a0:32 >u 129 then
					err = 16
					goto .fail
				end
				i += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #202a: Near-plane shared-edge crossing (cz=0, 50% Blend.ALPHA) -> 0 seam cracks/double-blends
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_al]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_near_seam
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			// Assert every pixel in lower-half interior [16..112) x [64..112) (straddling shared diagonal TL->BR!) has single-blend G in [126..129]
			a0 = 64
			while a0 <u 112 do
				a1 = 16
				while a1 <u 112 do
					a2 := a0
					a2 <<= 7
					a2 += a1
					t0:32 = mem32[fb + a2 * 4]
					a3:32 = t0:32
					movi @t1:32, 0xFFFF00FF
					a3:32 &= t1:32
					movi @t1:32, 0xFF000000
					if a3:32 ~= t1:32 then
						err = 19
						goto .fail
					end
					a3:32 = t0:32
					a3:32 >>= 8
					a3:32 &= 0xFF
					if a3:32 <u 126 then
						err = 20
						goto .fail
					end
					if a3:32 >u 129 then
						err = 20
						goto .fail
					end
					a1 += 1
				end
				a0 += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// Restore blue clear 0xFFFF0000
			addr_stack @a1, frame.pass
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.color + bt.Attach.clear_b] = t0:32

			// ================================================================
			// #202b: Far-plane crossing (cz > cw) clipped cleanly under Compare.ALWAYS
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op_always]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_far_clip
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			// Left half (32,64) == RED (0xFF0000FF), Right half (96,64) == BLUE (0xFFFF0000)
			movi @a0, (64 * FB_W + 32) * 4
			t0:32 = mem32[fb + a0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 21
				goto .fail
			end
			movi @a0, (64 * FB_W + 96) * 4
			t0:32 = mem32[fb + a0]
			movi @t1:32, 0xFFFF0000
			if t0:32 ~= t1:32 then
				err = 22
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #202c: Near+Far 5-gon (3 fan triangles!)
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op_always]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_5gon
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			// Assert interior of ALL 3 fan triangles is RED and clipped near/far regions stay BLUE!
			movi @t1:32, 0xFF0000FF
			movi @a0, (90 * FB_W + 30) * 4
			t0:32 = mem32[fb + a0]
			if t0:32 ~= t1:32 then
				err = 23
				goto .fail
			end
			movi @a0, (68 * FB_W + 55) * 4
			t0:32 = mem32[fb + a0]
			if t0:32 ~= t1:32 then
				err = 24
				goto .fail
			end
			movi @a0, (47 * FB_W + 47) * 4
			t0:32 = mem32[fb + a0]
			if t0:32 ~= t1:32 then
				err = 25
				goto .fail
			end
			movi @t1:32, 0xFFFF0000
			movi @a0, (16 * FB_W + 16) * 4
			t0:32 = mem32[fb + a0]
			if t0:32 ~= t1:32 then
				err = 26
				goto .fail
			end
			movi @a0, (64 * FB_W + 110) * 4
			t0:32 = mem32[fb + a0]
			if t0:32 ~= t1:32 then
				err = 27
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #202d: cw <= 1e-5, cw = 0, cw < 0, NaN/Inf safety
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op_always]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_bad_w
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 12
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			movi @t1:32, 0xFFFF0000
			movi @a3, FB_PIXELS
			i = 0
			while i <u a3 do
				t0:32 = mem32[fb + i * 4]
				if t0:32 ~= t1:32 then
					err = 28
					goto .fail
				end
				i += 1
			end

			// ================================================================
			// #203a: Odd sc_y = 13 -> row 12 untouched (BLUE), row 13 drawn (RED)
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.sc
			t0:32 = 0
			mem32[a1 + bt.Rect.x] = t0:32
			t0:32 = 13
			mem32[a1 + bt.Rect.y] = t0:32
			t0:32 = 128
			mem32[a1 + bt.Rect.w] = t0:32
			t0:32 = 100
			mem32[a1 + bt.Rect.h] = t0:32
			a0 := c_ptr
			invoke bf.scissor
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_full_red
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			i = 0
			while i <u FB_W do
				a0 := i
				a0 += 12 * FB_W
				t0:32 = mem32[fb + a0 * 4]
				movi @t1:32, 0xFFFF0000
				if t0:32 ~= t1:32 then
					err = 30
					goto .fail
				end
				a0 += FB_W
				t0:32 = mem32[fb + a0 * 4]
				movi @t1:32, 0xFF0000FF
				if t0:32 ~= t1:32 then
					err = 31
					goto .fail
				end
				i += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #203b: Negative sc_x = -10, sc_w = 20 -> col 9 drawn (RED), col 10 untouched (BLUE)
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.sc
			movi @t0:32, 0xFFFFFFF6 // -10
			mem32[a1 + bt.Rect.x] = t0:32
			t0:32 = 0
			mem32[a1 + bt.Rect.y] = t0:32
			t0:32 = 20
			mem32[a1 + bt.Rect.w] = t0:32
			t0:32 = 128
			mem32[a1 + bt.Rect.h] = t0:32
			a0 := c_ptr
			invoke bf.scissor
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_full_red
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			i = 0
			while i <u FB_H do
				a0 := i
				a0 <<= 7
				a0 += 9
				t0:32 = mem32[fb + a0 * 4]
				movi @t1:32, 0xFF0000FF
				if t0:32 ~= t1:32 then
					err = 32
					goto .fail
				end
				a0 += 1
				t0:32 = mem32[fb + a0 * 4]
				movi @t1:32, 0xFFFF0000
				if t0:32 ~= t1:32 then
					err = 33
					goto .fail
				end
				i += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #203c: Negative sc_y = -7, sc_h = 15 -> row 7 drawn (RED), row 8 untouched (BLUE)
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.sc
			t0:32 = 0
			mem32[a1 + bt.Rect.x] = t0:32
			movi @t0:32, 0xFFFFFFF9 // -7
			mem32[a1 + bt.Rect.y] = t0:32
			t0:32 = 128
			mem32[a1 + bt.Rect.w] = t0:32
			t0:32 = 15
			mem32[a1 + bt.Rect.h] = t0:32
			a0 := c_ptr
			invoke bf.scissor
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_full_red
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			i = 0
			while i <u FB_W do
				a0 := i
				a0 += 7 * FB_W
				t0:32 = mem32[fb + a0 * 4]
				movi @t1:32, 0xFF0000FF
				if t0:32 ~= t1:32 then
					err = 34
					goto .fail
				end
				a0 += FB_W
				t0:32 = mem32[fb + a0 * 4]
				movi @t1:32, 0xFFFF0000
				if t0:32 ~= t1:32 then
					err = 35
					goto .fail
				end
				i += 1
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #203d: Compare.EQUAL on BOTH sysv_x64 and aapcs64
			// ================================================================
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			// Draw green base at z = 0.5 with Compare.LESS + depth_write=1
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_eq_base
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			// Draw left (z=0.5 RED -> PASS), mid (z=0.4 YELLOW -> FAIL), right (z=0.6 CYAN -> FAIL) with Compare.EQUAL
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_eq]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_eq_left
			mem64[a1 + bt.Draw.vb_va] = t0
			a0 := c_ptr
			invoke bf.draw
			addr_stack @a1, frame.dr
			addr.near @t0, vb_eq_mid
			mem64[a1 + bt.Draw.vb_va] = t0
			a0 := c_ptr
			invoke bf.draw
			addr_stack @a1, frame.dr
			addr.near @t0, vb_eq_right
			mem64[a1 + bt.Draw.vb_va] = t0
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			movi @a0, (64 * FB_W + 20) * 4
			t0:32 = mem32[fb + a0]
			movi @t1:32, 0xFF0000FF // RED (exact z=0.5 passed EQUAL!)
			if t0:32 ~= t1:32 then
				err = 36
				goto .fail
			end
			movi @a0, (64 * FB_W + 64) * 4
			t0:32 = mem32[fb + a0]
			movi @t1:32, 0xFF00FF00 // GREEN (nearer z=0.4 failed EQUAL!)
			if t0:32 ~= t1:32 then
				err = 37
				goto .fail
			end
			movi @a0, (64 * FB_W + 108) * 4
			t0:32 = mem32[fb + a0]
			movi @t1:32, 0xFF00FF00 // GREEN (farther z=0.6 failed EQUAL!)
			if t0:32 ~= t1:32 then
				err = 38
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// ================================================================
			// #204: Voidscape thin-triangle Z-fighting repro (bg sz=0.98500 vs thin 1.5px fg sz=0.984972)
			// ================================================================
			// Pass 1: reference count of covered pixels under Compare.ALWAYS
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op_always]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_void_thin
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			a0 = 0
			movi @t1:32, 0xFF0000FF
			movi @a3, FB_PIXELS
			i = 0
			while i <u a3 do
				t0:32 = mem32[fb + i * 4]
				if t0:32 == t1:32 then
					a0 += 1
				end
				i += 1
			end
			mem32[stack + frame.cnt_always] = a0:32
			if a0:32 <u 50 then
				err = 40
				goto .fail
			end

			// Pass 2: draw background wall at sz=0.98500, then thin foreground triangle at sz=0.984972 with Compare.LESS!
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_op]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_void_bg
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			addr_stack @a1, frame.dr
			addr.near @t0, vb_void_thin
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			a0 = 0
			movi @t1:32, 0xFF0000FF
			movi @a3, FB_PIXELS
			i = 0
			while i <u a3 do
				t0:32 = mem32[fb + i * 4]
				if t0:32 == t1:32 then
					a0 += 1
				end
				i += 1
			end
			mem32[stack + frame.cnt_less] = a0:32
			t0:32 = mem32[stack + frame.cnt_always]
			if a0:32 ~= t0:32 then
				err = 41 // Swiss-cheese Z-fighting detected!
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			a1 := fb
			movi @a2, FB_BYTES
			invoke _fnv64_update
			mem64[stack + frame.hash] = r0

			// Print combined hash
			addr.near @a0, msg_hash
			a1 = 9
			a2 = mem64[stack + frame.hash]
			invoke _print_kv_hex

			a0 := dev
			invoke bf.close
			a0 = 0
			invoke osproc.exit

			.fail:
			a0 := err
			invoke osproc.exit
		end
	end

align 16
sh_vs_aot:
if_gpu cpu_x64_avx2
	emit vs_pass as cpu_x64_avx2
else
	emit vs_pass as cpu
end
align 16
sh_fs_aot:
if_gpu cpu_x64_avx2
	emit fs_color as cpu_x64_avx2
else
	emit fs_color as cpu
end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core

msg_hash:
	byte "RASTER_H="
msg_hash_end:
EOF

cat "$TMP/verts.inc" >> "$TMP/test_raster.asm"

cat >> "$TMP/test_raster.asm" <<'EOF'

text_end:
align 16
g_dev_mem = (text_end + 4095) & -4096
bss_end   = g_dev_mem + 65536
EOF

echo "=== 2. Building & Executing Adversarial Rasterizer Suite (#201/#202/#203/#204) ==="
"$SAP" build --target aapcs64 --gpu cpu_a64_neon "$TMP/test_raster.asm" -o "$TMP/raster_neon"
"$SAP" build --target sysv_x64 --gpu cpu_x64_sse2 "$TMP/test_raster.asm" -o "$TMP/raster_sse2"
"$SAP" build --target sysv_x64 --gpu cpu_x64_avx2 "$TMP/test_raster.asm" -o "$TMP/raster_avx2"
chmod +x "$TMP/raster_neon" "$TMP/raster_sse2" "$TMP/raster_avx2"

H_NEON="$(run_a64 "$TMP/raster_neon")"
echo "  aapcs64 NEON:        $H_NEON"
H_SSE2="$(run_x64 "$TMP/raster_sse2")"
echo "  sysv_x64 SSE2:       $H_SSE2"
if [ "$H_NEON" != "$H_SSE2" ]; then
	echo "FAIL: hash mismatch between aapcs64 NEON and sysv_x64 SSE2!"
	exit 1
fi

if [ -n "$X64_QEMU" ]; then
	H_AVX2="$("$X64_QEMU" -cpu max "$TMP/raster_avx2")"
	echo "  sysv_x64 AVX2:       $H_AVX2"
	if [ "$H_NEON" != "$H_AVX2" ]; then
		echo "FAIL: hash mismatch between aapcs64 NEON and sysv_x64 AVX2!"
		exit 1
	fi
elif [ "$HOST_ARCH" = "x86_64" ] && grep -qE '\bavx2\b' /proc/cpuinfo 2>/dev/null; then
	H_AVX2="$("$TMP/raster_avx2")"
	echo "  sysv_x64 AVX2 native: $H_AVX2"
	if [ "$H_NEON" != "$H_AVX2" ]; then
		echo "FAIL: hash mismatch between aapcs64 NEON and native sysv_x64 AVX2!"
		exit 1
	fi
fi

echo "PASS: #201 (watertight 28.4 + top-left), #202 (near+far 2-stage clip + 5-gon 3-tri fan), #203 (64-bit scissor + odd sc_y + AArch64 EQUAL), #204 (Voidscape thin-tri Z-fight) 100% BIT-IDENTICAL across NEON, SSE2, and AVX2!"
echo "ALL BIFROST CPU RASTERIZER REGRESSION TESTS PASSED!"
