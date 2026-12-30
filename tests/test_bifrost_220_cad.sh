#!/usr/bin/env bash
# tests/test_bifrost_220_cad.sh — Dual-Arch Verification for GitHub Issue #220 (Part A)
#   1. Polygon depth bias (GfxDesc.depth_bias_const/slope): coplanar overlay wins 100% on flat & sloped planes.
#   2. Tonemaps: Blender 5.4 AgX + Khronos PBR Neutral (CPU reference + portable shader mode on driver_cpu).
#   3. FXAA 3.11-style edge AA + 4x MSAA resolve (shaders on driver_cpu: flat interior untouched, exact 4-tap averages).
#   4. 3D textures (TextureDesc.depth = 4) + trilinear sample3d_rgba_f32 (nearest, linear, clamp/repeat).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_220_cad.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Proof Gate on Modified Modules ==="
for f in std/bifrost/types.asm std/bifrost/drivers/cpu.asm std/bifrost/drivers/amd.asm std/gpu/cpu/abi.hydro std/bifrost/ergo_post.hydro; do
	"$SAP" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
echo "PASS: types, driver_cpu, driver_amd, gpu/cpu/abi, ergo_post PROVEN (0 findings)."

cat > "$TMP/test_220.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/scene.hydro" as sc
import "std/bifrost/ergo_post.hydro" as post
import "std/gpu/cpu/abi.hydro" as cabi

shader vertex vs_solid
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

shader fragment fs_solid
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

shader vertex vs_full
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let ux @ v8, uy @ v9
	let h @ v10
	ox = in_pos.x
	oy = in_pos.y
	oz = 0.0
	ow = 1.0
	h = 0.5
	ux = fmul(ox, h)
	ux = fadd(ux, h)
	uy = fmul(oy, h)
	uy = fsub(h, uy)
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_fnv_upd:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let h @ abi.s0, p @ abi.s1, n @ abi.s2, i @ abi.s3, mulk @ abi.s4
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			h := a0
			p := a1
			n := a2
			movi @mulk, 0x100000001B3
			i = 0
			while i <u n do
				t0 = mem8[p + i]
				h ^= t0
				h *= mulk
				i += 1
			end
			r0 := h
		end
		ret
	end

align 4
_f32_close:
	do
		let a @ abi.arg0, b @ abi.arg1, tol @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		t0:32 = a:32
		t1:32 = b:32
		if t0:32 >=u t1:32 then
			t0:32 -= t1:32
		else
			t1:32 -= t0:32
			t0:32 = t1:32
		end
		r0 = 0
		if t0:32 <=u tol:32 then
			r0 = 1
		end
		ret
	end

align 4
_set_prog:
	do
		let dst @ abi.arg0, ptr @ abi.arg1, sz @ abi.arg2
		let t0 @ abi.t0
		t0:32 = bt.ProgramKind.SHADER_IR
		mem32[dst + bt.Program.kind] = t0:32
		mem64[dst + bt.Program.code_ptr] = ptr
		mem64[dst + bt.Program.code_bytes] = sz
		ret
	end

// compute packed RGBA8 color for volume texel (x: arg0, y: arg1, z: arg2)
align 4
_vol_pixel:
	do
		let x @ abi.arg0, y @ abi.arg1, z @ abi.arg2
		let acc @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		// R = 16*x + 4*y + z
		t0 = x
		t0 <<= 4
		acc = y
		acc <<= 2
		t0 += acc
		t0 += z
		// G = 2*x + 8*y + 16*z
		acc = x
		acc <<= 1
		t1 = y
		t1 <<= 3
		acc += t1
		t1 = z
		t1 <<= 4
		acc += t1
		acc <<= 8
		t0 |= acc
		// B = 4*x + 16*y + 2*z
		acc = x
		acc <<= 2
		t1 = y
		t1 <<= 4
		acc += t1
		t1 = z
		t1 <<= 1
		acc += t1
		acc <<= 16
		t0 |= acc
		movi @t1, 0xFF000000
		t0 |= t1
		r0 = t0
		ret
	end

align 4
_submit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, cmd @ abi.s1, fence @ abi.s2
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			dev := a0
			cmd := a1
			fence := a2
			a0 = cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				goto .done
			end
			a0 = dev
			a1 = bt.Queue.GFX
			a2 = cmd
			a3 = fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				goto .done
			end
			a0 = dev
			a1 = fence
			movi @a2, 0xFFFFFFFFFFFFFFFF
			invoke bf.wait
			.done:
		end
		ret
	end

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

// fill tsrc 16x16 RGBA32F with 4 vertical color bands for tonemap shader test
align 4
_fill_tone_src:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, tsrc @ abi.s1, row @ abi.s2, col @ abi.s3, band @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(c: u32[4], off: u32), align 16
			tsrc := a1
			row = 0
			.frow:
			if row >=u 16 then
				goto .fdone
			end
			band:32 = row:32
			band:32 >>= 2
			if band:32 == 0 then
				movi @t0:32, 0x00000000
				mem32[stack + frame.c + 0] = t0:32
				mem32[stack + frame.c + 4] = t0:32
				mem32[stack + frame.c + 8] = t0:32
			elseif band:32 == 1 then
				movi @t0:32, 0x3E3851EC
				mem32[stack + frame.c + 0] = t0:32
				mem32[stack + frame.c + 4] = t0:32
				mem32[stack + frame.c + 8] = t0:32
			elseif band:32 == 2 then
				movi @t0:32, 0x41200000
				mem32[stack + frame.c + 0] = t0:32
				movi @t0:32, 0x40000000
				mem32[stack + frame.c + 4] = t0:32
				movi @t0:32, 0x3F000000
				mem32[stack + frame.c + 8] = t0:32
			else
				movi @t0:32, 0x3F000000
				mem32[stack + frame.c + 0] = t0:32
				movi @t0:32, 0x3E99999A
				mem32[stack + frame.c + 4] = t0:32
				movi @t0:32, 0x3E4CCCCD
				mem32[stack + frame.c + 8] = t0:32
			end
			movi @t0:32, 0x3F800000
			mem32[stack + frame.c + 12] = t0:32
			col = 0
			.fcol:
			if col >=u 16 then
				row += 1
				goto .frow
			end
			t0:32 = row:32
			t1:32 = mem32[tsrc + bt.Texture.pitch]
			t0:32 *= t1:32
			t1:32 = col:32
			t1:32 <<= 4
			t0:32 += t1:32
			t1 = mem64[tsrc + bt.Texture.cpu_va]
			t0 += t1
			t1:32 = mem32[stack + frame.c + 0]
			mem32[t0 + 0] = t1:32
			t1:32 = mem32[stack + frame.c + 4]
			mem32[t0 + 4] = t1:32
			t1:32 = mem32[stack + frame.c + 8]
			mem32[t0 + 8] = t1:32
			t1:32 = mem32[stack + frame.c + 12]
			mem32[t0 + 12] = t1:32
			col += 1
			goto .fcol
			.fdone:
		end
		ret
	end

// fill tsrc 16x16 RGBA32F with diagonal black/white staircase (white if x >= y)
align 4
_fill_fxaa_src:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let tsrc @ abi.s0, x @ abi.s1, y @ abi.s2, pitch @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			tsrc := a1
			pitch:32 = mem32[tsrc + bt.Texture.pitch]
			y = 0
			.y_lp:
			if y >=u 16 then
				goto .done
			end
			x = 0
			.x_lp:
			if x >=u 16 then
				y += 1
				goto .y_lp
			end
			t0 = mem64[tsrc + bt.Texture.cpu_va]
			t1:32 = y:32
			t1:32 *= pitch:32
			t0 += t1
			t1:32 = x:32
			t1:32 <<= 4
			t0 += t1
			if x:32 >=u y:32 then
				movi @t1:32, 0x3F800000
				mem32[t0 + 0] = t1:32
				mem32[t0 + 4] = t1:32
				mem32[t0 + 8] = t1:32
				mem32[t0 + 12] = t1:32
			else
				t1:32 = 0
				mem32[t0 + 0] = t1:32
				mem32[t0 + 4] = t1:32
				mem32[t0 + 8] = t1:32
				mem32[t0 + 12] = t1:32
			end
			x += 1
			goto .x_lp
			.done:
		end
		ret
	end

// fill 8x8 RGBA32F MSAA source: 2x2 block (dx,dy) has min(dx+dy,4) white samples
align 4
_fill_msaa_src:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let tsrc @ abi.s0, x @ abi.s1, y @ abi.s2, pitch @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sub: u32, cntv: u32), align 16
			tsrc := a1
			pitch:32 = mem32[tsrc + bt.Texture.pitch]
			y = 0
			.y_lp:
			if y >=u 8 then
				goto .done
			end
			x = 0
			.x_lp:
			if x >=u 8 then
				y += 1
				goto .y_lp
			end
			t0 = mem64[tsrc + bt.Texture.cpu_va]
			t1:32 = y:32
			t1:32 *= pitch:32
			t0 += t1
			t1:32 = x:32
			t1:32 <<= 4
			t0 += t1
			// count = min((x>>1) + (y>>1), 4): sub = ((y&1)<<1) | (x&1)
			t1:32 = x:32
			t1:32 >>= 1
			r0:32 = y:32
			r0:32 >>= 1
			t1:32 += r0:32
			if t1:32 >u 4 then
				t1:32 = 4
			end
			mem32[stack + frame.cntv] = t1:32
			r0:32 = y:32
			r0:32 &= 1
			r0:32 <<= 1
			a1:32 = x:32
			a1:32 &= 1
			r0:32 |= a1:32
			mem32[stack + frame.sub] = r0:32
			a0:32 = mem32[stack + frame.sub]
			a1:32 = mem32[stack + frame.cntv]
			if a0:32 <u a1:32 then
				movi @t1:32, 0x3F800000
			else
				t1:32 = 0
			end
			mem32[t0 + 0] = t1:32
			mem32[t0 + 4] = t1:32
			mem32[t0 + 8] = t1:32
			mem32[t0 + 12] = t1:32
			x += 1
			goto .x_lp
			.done:
		end
		ret
	end

align 4
_check_rgba:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let ptr @ abi.s0, i @ abi.s1, tol @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(exp: u32[4]), align 16
			ptr := a0
			mem32[stack + frame.exp + 0] = a1:32
			mem32[stack + frame.exp + 4] = a2:32
			mem32[stack + frame.exp + 8] = a3:32
			mem32[stack + frame.exp + 12] = a4:32
			tol:32 = a5:32
			r0 = 1
			// channel 0
			t0:32 = mem32[ptr + 0]
			t1:32 = mem32[stack + frame.exp + 0]
			if t0:32 >=u t1:32 then
				t0:32 -= t1:32
			else
				t1:32 -= t0:32
				t0:32 = t1:32
			end
			if t0:32 >u tol:32 then
				r0 = 0
				goto .done
			end
			// channel 1
			t0:32 = mem32[ptr + 4]
			t1:32 = mem32[stack + frame.exp + 4]
			if t0:32 >=u t1:32 then
				t0:32 -= t1:32
			else
				t1:32 -= t0:32
				t0:32 = t1:32
			end
			if t0:32 >u tol:32 then
				r0 = 0
				goto .done
			end
			// channel 2
			t0:32 = mem32[ptr + 8]
			t1:32 = mem32[stack + frame.exp + 8]
			if t0:32 >=u t1:32 then
				t0:32 -= t1:32
			else
				t1:32 -= t0:32
				t0:32 = t1:32
			end
			if t0:32 >u tol:32 then
				r0 = 0
				goto .done
			end
			// channel 3
			t0:32 = mem32[ptr + 12]
			t1:32 = mem32[stack + frame.exp + 12]
			if t0:32 >=u t1:32 then
				t0:32 -= t1:32
			else
				t1:32 -= t0:32
				t0:32 = t1:32
			end
			if t0:32 >u tol:32 then
				r0 = 0
				goto .done
			end
			.done:
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let dev @ abi.s0, err @ abi.s1, ix @ abi.s2, iy @ abi.s3, iz @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d: bt.Device, dd: bt.DeviceDesc, cmd: bt.Cmd, fence: bt.Fence, gd: bt.GfxDesc, td: bt.TextureDesc, bd: bt.BufferDesc, pass: bt.Pass, dr: bt.Draw, p_base: bt.Handle, p_flat: bt.Handle, p_slope: bt.Handle, p_tone: bt.Handle, p_fxaa: bt.Handle, p_msaa: bt.Handle, tc: bt.Texture, tdepth: bt.Texture, tsrc: bt.Texture, tdst: bt.Texture, tmsrc: bt.Texture, t3d: bt.Texture, ubo: bt.Buffer, ppd: post.PostPassDesc, pu: post.PostUniforms, ctd: cabi.CpuTexDesc, tone_tbl: cabi.CpuTexDesc[2], tone_bind: bt.TexBinding[2], tone_buf: bt.Buffer, out3: u32[4], out4: u32[4], cnt: u32, cval: u32, pitch: u32, spitch: u32, hash: u64), align 16
			err = 0
			movi @t0, 0xCBF29CE484222325
			mem64[stack + frame.hash] = t0

			// ---- Open CPU device ----
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.dd
			t0:32 = bt.BackendKind.CPU
			mem32[a1 + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_dev_arena
			mem64[a1 + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[a1 + bt.DeviceDesc.mem_bytes] = t0
			t0:32 = bt.DeviceFlags.DETERMINISTIC
			mem32[a1 + bt.DeviceDesc.flags] = t0:32
			t0:32 = 1
			mem32[a1 + bt.DeviceDesc.max_workers] = t0:32
			addr_stack @a0, frame.d
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 1
				goto .fail
			end
			addr_stack @a0, frame.d
			dev := a0

			// ---- Textures ----
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.td
			t0:32 = 64
			mem32[a1 + bt.TextureDesc.width] = t0:32
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = 1
			mem32[a1 + bt.TextureDesc.mip_levels] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[a1 + bt.TextureDesc.mem] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.tc
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 2
				goto .fail
			end
			addr_stack @a1, frame.td
			t0:32 = bt.Format.D32F
			mem32[a1 + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.tdepth
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 3
				goto .fail
			end

			// 16x16 RGBA32F source/dst
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.td
			t0:32 = 16
			mem32[a1 + bt.TextureDesc.width] = t0:32
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = 1
			mem32[a1 + bt.TextureDesc.mip_levels] = t0:32
			t0:32 = bt.Format.RGBA32F
			mem32[a1 + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[a1 + bt.TextureDesc.mem] = t0:32
			t0:32 = bt.Filter.LINEAR
			mem32[a1 + bt.TextureDesc.filter] = t0:32
			t0:32 = bt.Wrap.CLAMP
			mem32[a1 + bt.TextureDesc.wrap] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.tsrc
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 4
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.tdst
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 5
				goto .fail
			end

			// 8x8 RGBA32F 2x supersampled source for MSAA4 resolve
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.td
			t0:32 = 8
			mem32[a1 + bt.TextureDesc.width] = t0:32
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = 1
			mem32[a1 + bt.TextureDesc.mip_levels] = t0:32
			t0:32 = bt.Format.RGBA32F
			mem32[a1 + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[a1 + bt.TextureDesc.mem] = t0:32
			t0:32 = bt.Filter.LINEAR
			mem32[a1 + bt.TextureDesc.filter] = t0:32
			t0:32 = bt.Wrap.CLAMP
			mem32[a1 + bt.TextureDesc.wrap] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.tmsrc
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 6
				goto .fail
			end

			// 4x4x4 RGBA8 3D volume texture
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.td
			t0:32 = 4
			mem32[a1 + bt.TextureDesc.width] = t0:32
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = 4
			mem32[a1 + bt.TextureDesc.depth] = t0:32
			t0:32 = 1
			mem32[a1 + bt.TextureDesc.mip_levels] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[a1 + bt.TextureDesc.mem] = t0:32
			t0:32 = bt.Filter.LINEAR
			mem32[a1 + bt.TextureDesc.filter] = t0:32
			t0:32 = bt.Wrap.CLAMP
			mem32[a1 + bt.TextureDesc.wrap] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.t3d
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 7
				goto .fail
			end

			// 256B UBO
			addr_stack @a0, frame.bd
			a1 = bt.BufferDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.bd
			movi @t0, 256
			mem64[a1 + bt.BufferDesc.size] = t0
			t0:32 = bt.Mem.UPLOAD
			mem32[a1 + bt.BufferDesc.mem] = t0:32
			movi @t0, 256
			mem32[a1 + bt.BufferDesc.align] = t0:32
			a0 := dev
			addr_stack @a1, frame.bd
			addr_stack @a2, frame.ubo
			invoke bf.new_buffer
			if r0 ~= bt.Status.OK then
				err = 8
				goto .fail
			end

			// ---- Pipelines ----
			// Base unbiased solid pipeline
			addr_stack @a0, frame.gd
			a1 = bt.GfxDesc.SIZE
			invoke bcore._zero
			addr_stack @a0, frame.gd + bt.GfxDesc.vs
			addr.near @a1, sh_vs_solid
			movi @a2, sh_vs_solid.SIZE
			invoke _set_prog
			addr_stack @a0, frame.gd + bt.GfxDesc.fs
			addr.near @a1, sh_fs_solid
			movi @a2, sh_fs_solid.SIZE
			invoke _set_prog
			addr_stack @a1, frame.gd
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.GfxDesc.color_fmt + 0] = t0:32
			t0:32 = 1
			mem32[a1 + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.Format.D32F
			mem32[a1 + bt.GfxDesc.depth_fmt] = t0:32
			t0:32 = bt.Topology.TRIANGLES
			mem32[a1 + bt.GfxDesc.topology] = t0:32
			t0:32 = bt.Cull.NONE
			mem32[a1 + bt.GfxDesc.cull] = t0:32
			t0:32 = bt.Front.CCW
			mem32[a1 + bt.GfxDesc.front] = t0:32
			t0:32 = bt.Blend.OPAQUE
			mem32[a1 + bt.GfxDesc.blend] = t0:32
			t0:32 = bt.Compare.LESS
			mem32[a1 + bt.GfxDesc.depth_cmp] = t0:32
			t0:32 = bt.DepthWrite.ON
			mem32[a1 + bt.GfxDesc.depth_write] = t0:32
			t0:32 = 48
			mem32[a1 + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.p_base
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 10
				goto .fail
			end

			// Flat depth-bias overlay: const = -0.01f, slope = 0
			addr_stack @a1, frame.gd
			movi @t0:32, 0xBC23D70A
			mem32[a1 + bt.GfxDesc.depth_bias_const] = t0:32
			t0:32 = 0
			mem32[a1 + bt.GfxDesc.depth_bias_slope] = t0:32
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.p_flat
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 11
				goto .fail
			end

			// Sloped depth-bias overlay: const = 0, slope = -2.0f
			addr_stack @a1, frame.gd
			t0:32 = 0
			mem32[a1 + bt.GfxDesc.depth_bias_const] = t0:32
			movi @t0:32, 0xC0000000
			mem32[a1 + bt.GfxDesc.depth_bias_slope] = t0:32
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.p_slope
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 12
				goto .fail
			end

			// Fullscreen post pipelines (RGBA32F, no depth)
			addr_stack @a0, frame.gd
			a1 = bt.GfxDesc.SIZE
			invoke bcore._zero
			addr_stack @a0, frame.gd + bt.GfxDesc.vs
			addr.near @a1, sh_vs_full
			movi @a2, sh_vs_full.SIZE
			invoke _set_prog
			addr_stack @a1, frame.gd
			t0:32 = bt.Format.RGBA32F
			mem32[a1 + bt.GfxDesc.color_fmt + 0] = t0:32
			t0:32 = 1
			mem32[a1 + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.Format.NONE
			mem32[a1 + bt.GfxDesc.depth_fmt] = t0:32
			t0:32 = bt.Topology.TRIANGLES
			mem32[a1 + bt.GfxDesc.topology] = t0:32
			t0:32 = bt.Cull.NONE
			mem32[a1 + bt.GfxDesc.cull] = t0:32
			t0:32 = bt.Front.CCW
			mem32[a1 + bt.GfxDesc.front] = t0:32
			t0:32 = bt.Blend.OPAQUE
			mem32[a1 + bt.GfxDesc.blend] = t0:32
			t0:32 = bt.Compare.ALWAYS
			mem32[a1 + bt.GfxDesc.depth_cmp] = t0:32
			t0:32 = bt.DepthWrite.OFF
			mem32[a1 + bt.GfxDesc.depth_write] = t0:32
			t0:32 = 48
			mem32[a1 + bt.GfxDesc.vb_stride] = t0:32

			addr_stack @a0, frame.gd + bt.GfxDesc.fs
			addr.near @a1, sh_fs_tone
			movi @a2, sh_fs_tone.SIZE
			invoke _set_prog
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.p_tone
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 13
				goto .fail
			end
			addr_stack @a0, frame.gd + bt.GfxDesc.fs
			addr.near @a1, sh_fs_fxaa
			movi @a2, sh_fs_fxaa.SIZE
			invoke _set_prog
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.p_fxaa
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end
			addr_stack @a0, frame.gd + bt.GfxDesc.fs
			addr.near @a1, sh_fs_msaa
			movi @a2, sh_fs_msaa.SIZE
			invoke _set_prog
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.p_msaa
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 15
				goto .fail
			end

			// ================================================================
			// Section 1a: Flat coplanar triangles with negative constant bias
			// ================================================================
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.pass
			addr_stack @a2, frame.tc
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.color + bt.Attach.tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.color + bt.Attach.load] = t0:32
			t0:32 = bt.Store.KEEP
			mem32[a1 + bt.Pass.color + bt.Attach.store] = t0:32
			t0:32 = 1
			mem32[a1 + bt.Pass.color_count] = t0:32
			addr_stack @a2, frame.tdepth
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.depth_tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.depth_load] = t0:32
			t0:32 = bt.Store.KEEP
			mem32[a1 + bt.Pass.depth_store] = t0:32
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.clear_depth] = t0:32
			t0:32 = 64
			mem32[a1 + bt.Pass.vp + bt.Viewport.w] = t0:32
			mem32[a1 + bt.Pass.vp + bt.Viewport.h] = t0:32

			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			// base red
			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.p_base]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_flat_red
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			t0:32 = 1
			mem32[a1 + bt.Draw.instances] = t0:32
			t0:32 = 48
			mem32[a1 + bt.Draw.vb_stride] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 20
				goto .fail
			end
			// biased green overlay
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.p_flat]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_flat_green
			mem64[a1 + bt.Draw.vb_va] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 21
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			a0 := dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.fence
			invoke _submit
			if r0 ~= bt.Status.OK then
				err = 22
				goto .fail
			end
			// Verify all 64x64 pixels are green 0xFF00FF00
			t0 = mem64[stack + frame.tc + bt.Texture.cpu_va]
			a0 = t0
			ix = 0
			.db1_lp:
			movi @t0, 4096
			if ix >=u t0 then
				goto .db1_ok
			end
			t0:32 = mem32[a0 + ix * 4]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 23
				goto .fail
			end
			ix += 1
			goto .db1_lp
			.db1_ok:
			a0 = mem64[stack + frame.hash]
			t0 = mem64[stack + frame.tc + bt.Texture.cpu_va]
			a1 := t0
			movi @a2, 64 * 64 * 4
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// ================================================================
			// Section 1b: Sloped coplanar triangles with slope-only bias
			// ================================================================
			// re-clear pass via new begin/pass (pass already has CLEAR)
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.p_base]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_slope_red
			mem64[a1 + bt.Draw.vb_va] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 30
				goto .fail
			end
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.p_slope]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_slope_green
			mem64[a1 + bt.Draw.vb_va] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 31
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			a0 := dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.fence
			invoke _submit
			if r0 ~= bt.Status.OK then
				err = 32
				goto .fail
			end
			t0 = mem64[stack + frame.tc + bt.Texture.cpu_va]
			a0 = t0
			ix = 0
			.db2_lp:
			movi @t0, 4096
			if ix >=u t0 then
				goto .db2_ok
			end
			t0:32 = mem32[a0 + ix * 4]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 33
				goto .fail
			end
			ix += 1
			goto .db2_lp
			.db2_ok:
			a0 = mem64[stack + frame.hash]
			t0 = mem64[stack + frame.tc + bt.Texture.cpu_va]
			a1 = t0
			movi @a2, 64 * 64 * 4
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// ================================================================
			// Section 2: Tonemaps (CPU exact reference points)
			// ================================================================
			// (0,0,0) -> 0 for AgX and PBR Neutral
			a0:32 = 0
			a1:32 = 0
			a2:32 = 0
			addr_stack @a3, frame.out3
			invoke post.tonemap_agx
			if r0 ~= bt.Status.OK then
				err = 40
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 0]
			if t0:32 ~= 0 then
				err = 41
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 4]
			if t0:32 ~= 0 then
				err = 42
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 8]
			if t0:32 ~= 0 then
				err = 43
				goto .fail
			end
			a0:32 = 0
			a1:32 = 0
			a2:32 = 0
			addr_stack @a3, frame.out3
			invoke post.tonemap_khronos_pbr_neutral
			if r0 ~= bt.Status.OK then
				err = 44
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 0]
			if t0:32 ~= 0 then
				err = 45
				goto .fail
			end

			// AgX mid-grey 0.18 -> ~0.5005 sRGB
			movi @a0:32, 0x3E3851EC
			a1:32 = a0:32
			a2:32 = a0:32
			addr_stack @a3, frame.out3
			invoke post.tonemap_agx
			if r0 ~= bt.Status.OK then
				err = 46
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 0]
			movi @a1:32, 0x3F001E29
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 47
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 4]
			movi @a1:32, 0x3F0022C6
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 48
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 8]
			movi @a1:32, 0x3F002310
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 49
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 12
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// AgX HDR (10,2,0.5): smooth desaturation in [0,1]
			movi @a0:32, 0x41200000
			movi @a1:32, 0x40000000
			movi @a2:32, 0x3F000000
			addr_stack @a3, frame.out3
			invoke post.tonemap_agx
			if r0 ~= bt.Status.OK then
				err = 50
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 0]
			movi @a1:32, 0x3F800000
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 51
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 4]
			movi @a1:32, 0x3F647C80
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 52
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 8]
			movi @a1:32, 0x3F46A307
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 53
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 12
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// Khronos PBR Neutral linear preserves base colors in linear domain
			// (0.5,0.3,0.2) -> (0.46,0.26,0.16) (uniform -0.04 toe, no compression)
			movi @a0:32, 0x3F000000
			movi @a1:32, 0x3E99999A
			movi @a2:32, 0x3E4CCCCD
			addr_stack @a3, frame.out3
			invoke post.khronos_pbr_neutral_linear
			if r0 ~= bt.Status.OK then
				err = 54
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 0]
			movi @a1:32, 0x3EEB851F
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 55
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 4]
			movi @a1:32, 0x3E851EB8
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 56
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 8]
			movi @a1:32, 0x3E23D70A
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 57
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 12
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// Khronos PBR Neutral display HDR (10,2,0.5) -> highlights roll off, desaturate
			movi @a0:32, 0x41200000
			movi @a1:32, 0x40000000
			movi @a2:32, 0x3F000000
			addr_stack @a3, frame.out3
			invoke post.tonemap_khronos_pbr_neutral
			if r0 ~= bt.Status.OK then
				err = 58
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 0]
			movi @a1:32, 0x3F7F4FE8
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 59
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 4]
			movi @a1:32, 0x3F541F8D
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 60
				goto .fail
			end
			a0:32 = mem32[stack + frame.out3 + 8]
			movi @a1:32, 0x3F4AA3B3
			movi @a2:32, 0x30000
			invoke _f32_close
			if r0 == 0 then
				err = 61
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 12
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// AgX Punchy mode keeps output in [0,1]
			movi @a0:32, 0x41200000
			movi @a1:32, 0x40000000
			movi @a2:32, 0x3F000000
			addr_stack @a3, frame.out3
			invoke post.tonemap_agx_punchy
			if r0 ~= bt.Status.OK then
				err = 62
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 0]
			movi @t1:32, 0x3F800000
			if t0:32 >u t1:32 then
				err = 63
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 4]
			if t0:32 >u t1:32 then
				err = 64
				goto .fail
			end
			t0:32 = mem32[stack + frame.out3 + 8]
			if t0:32 >u t1:32 then
				err = 65
				goto .fail
			end

			// ================================================================
			// Section 2b: Tonemap shader modes on driver_cpu
			// ================================================================
			addr_stack @a0, frame.tsrc
			addr_stack @a1, frame.tsrc
			invoke _fill_tone_src
			// mode 1 = AGX
			addr_stack @a0, frame.pu
			a1 = post.PostUniforms.SIZE
			invoke bcore._zero
			movi @t0:32, 0x3D800000 // 1/16
			mem32[stack + frame.pu + post.PostUniforms.texel_x] = t0:32
			mem32[stack + frame.pu + post.PostUniforms.texel_y] = t0:32
			movi @t0:32, 0x3F800000
			mem32[stack + frame.pu + post.PostUniforms.exposure] = t0:32
			movi @t0:32, 0x3EE8BA2F
			mem32[stack + frame.pu + post.PostUniforms.gamma_inv] = t0:32
			t0:32 = 1
			mem32[stack + frame.pu + post.PostUniforms.mode] = t0:32
			a0 = mem64[stack + frame.ubo + bt.Buffer.cpu_va]
			addr_stack @a1, frame.pu
			a2 = 32
			invoke bcore._copy
			// The tonemap references slots 0 and 1; explicitly bind an empty second slot.
			addr_stack @a0, frame.tone_bind
			a1 = bt.TexBinding.SIZE * 2
			invoke bcore._zero
			addr_stack @t0, frame.tsrc
			mem64[stack + frame.tone_bind + bt.TexBinding.tex] = t0
			addr_stack @a0, frame.tone_buf
			a1 = bt.Buffer.SIZE
			invoke bcore._zero
			addr_stack @t0, frame.tone_tbl
			mem64[stack + frame.tone_buf + bt.Buffer.cpu_va] = t0
			mem64[stack + frame.tone_buf + bt.Buffer.gpu_va] = t0
			movi @t0, cabi.CpuTexDesc.SIZE * 2
			mem64[stack + frame.tone_buf + bt.Buffer.size] = t0
			a0 := dev
			addr_stack @a1, frame.tone_buf
			addr_stack @a2, frame.tone_bind
			a3 = 2
			invoke bf.write_tex_table
			if r0 ~= bt.Status.OK then
				err = 69
				goto .fail
			end
			// ppd
			addr_stack @a0, frame.ppd
			a1 = post.PostPassDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.ppd
			t0 = mem64[stack + frame.p_tone]
			mem64[a1 + post.PostPassDesc.pipe] = t0
			t0 = mem64[stack + frame.tdst + bt.Texture.handle]
			mem64[a1 + post.PostPassDesc.dst_tex] = t0
			addr.near @t0, vb_fs_tri
			mem64[a1 + post.PostPassDesc.vb_va] = t0
			t0 = mem64[stack + frame.ubo + bt.Buffer.gpu_va]
			mem64[a1 + post.PostPassDesc.ubo_va] = t0
			t0 = mem64[stack + frame.tone_buf + bt.Buffer.gpu_va]
			mem64[a1 + post.PostPassDesc.tex_tbl_va] = t0
			t0:32 = 16
			mem32[a1 + post.PostPassDesc.vp_w] = t0:32
			mem32[a1 + post.PostPassDesc.vp_h] = t0:32
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.ppd
			invoke post.post_fxaa
			if r0 ~= bt.Status.OK then
				err = 70
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.fence
			invoke _submit
			if r0 ~= bt.Status.OK then
				err = 71
				goto .fail
			end
			// Compare 4 bands at rows 1,5,9,13 column 0 with CPU tonemap_agx
			iz = 0
			.tone1_lp:
			if iz >=u 4 then
				goto .tone1_ok
			end
			// load source band color bits
			if iz == 0 then
				t0:32 = 0
				a0:32 = 0
				a1:32 = 0
				a2:32 = 0
			elseif iz == 1 then
				movi @a0:32, 0x3E3851EC
				a1:32 = a0:32
				a2:32 = a0:32
			elseif iz == 2 then
				movi @a0:32, 0x41200000
				movi @a1:32, 0x40000000
				movi @a2:32, 0x3F000000
			else
				movi @a0:32, 0x3F000000
				movi @a1:32, 0x3E99999A
				movi @a2:32, 0x3E4CCCCD
			end
			addr_stack @a3, frame.out4
			invoke post.tonemap_agx
			if r0 ~= bt.Status.OK then
				err = 72
				goto .fail
			end
			// dest pixel (x=0, y=iz*4+1)
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iz:32
			t1:32 <<= 2
			t1:32 += 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = mem32[t0 + 0]
			a1:32 = mem32[stack + frame.out4 + 0]
			movi @a2:32, 0x60000
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 73
				goto .fail
			end
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iz:32
			t1:32 <<= 2
			t1:32 += 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = mem32[t0 + 4]
			a1:32 = mem32[stack + frame.out4 + 4]
			movi @a2:32, 0x60000
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 74
				goto .fail
			end
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iz:32
			t1:32 <<= 2
			t1:32 += 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = mem32[t0 + 8]
			a1:32 = mem32[stack + frame.out4 + 8]
			movi @a2:32, 0x60000
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 75
				goto .fail
			end
			iz += 1
			goto .tone1_lp
			.tone1_ok:
			a0 = mem64[stack + frame.hash]
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			a1 := t0
			movi @a2, 16 * 16 * 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// mode 2 = KHRONOS_PBR_NEUTRAL
			addr_stack @a0, frame.pu
			a1 = post.PostUniforms.SIZE
			invoke bcore._zero
			movi @t0:32, 0x3D800000
			mem32[stack + frame.pu + post.PostUniforms.texel_x] = t0:32
			mem32[stack + frame.pu + post.PostUniforms.texel_y] = t0:32
			movi @t0:32, 0x3F800000
			mem32[stack + frame.pu + post.PostUniforms.exposure] = t0:32
			movi @t0:32, 0x3EE8BA2F
			mem32[stack + frame.pu + post.PostUniforms.gamma_inv] = t0:32
			t0:32 = 2
			mem32[stack + frame.pu + post.PostUniforms.mode] = t0:32
			a0 = mem64[stack + frame.ubo + bt.Buffer.cpu_va]
			addr_stack @a1, frame.pu
			a2 = 32
			invoke bcore._copy
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.ppd
			invoke post.post_fxaa
			if r0 ~= bt.Status.OK then
				err = 76
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.fence
			invoke _submit
			if r0 ~= bt.Status.OK then
				err = 77
				goto .fail
			end
			iz = 0
			.tone2_lp:
			if iz >=u 4 then
				goto .tone2_ok
			end
			if iz == 0 then
				a0:32 = 0
				a1:32 = 0
				a2:32 = 0
			elseif iz == 1 then
				movi @a0:32, 0x3E3851EC
				a1:32 = a0:32
				a2:32 = a0:32
			elseif iz == 2 then
				movi @a0:32, 0x41200000
				movi @a1:32, 0x40000000
				movi @a2:32, 0x3F000000
			else
				movi @a0:32, 0x3F000000
				movi @a1:32, 0x3E99999A
				movi @a2:32, 0x3E4CCCCD
			end
			addr_stack @a3, frame.out4
			invoke post.tonemap_khronos_pbr_neutral
			if r0 ~= bt.Status.OK then
				err = 78
				goto .fail
			end
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iz:32
			t1:32 <<= 2
			t1:32 += 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = mem32[t0 + 0]
			a1:32 = mem32[stack + frame.out4 + 0]
			movi @a2:32, 0x60000
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 79
				goto .fail
			end
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iz:32
			t1:32 <<= 2
			t1:32 += 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = mem32[t0 + 4]
			a1:32 = mem32[stack + frame.out4 + 4]
			movi @a2:32, 0x60000
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 80
				goto .fail
			end
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iz:32
			t1:32 <<= 2
			t1:32 += 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = mem32[t0 + 8]
			a1:32 = mem32[stack + frame.out4 + 8]
			movi @a2:32, 0x60000
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 81
				goto .fail
			end
			iz += 1
			goto .tone2_lp
			.tone2_ok:
			a0 = mem64[stack + frame.hash]
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			a1 := t0
			movi @a2, 16 * 16 * 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// ================================================================
			// Section 3a: FXAA 3.11-style edge luma AA shader on driver_cpu
			// ================================================================
			addr_stack @a0, frame.tsrc
			addr_stack @a1, frame.tsrc
			invoke _fill_fxaa_src
			addr_stack @a0, frame.pu
			a1 = post.PostUniforms.SIZE
			invoke bcore._zero
			movi @t0:32, 0x3D800000
			mem32[stack + frame.pu + post.PostUniforms.texel_x] = t0:32
			mem32[stack + frame.pu + post.PostUniforms.texel_y] = t0:32
			movi @t0:32, 0x3F800000
			mem32[stack + frame.pu + post.PostUniforms.exposure] = t0:32
			movi @t0:32, 0x3EE8BA2F
			mem32[stack + frame.pu + post.PostUniforms.gamma_inv] = t0:32
			mem32[stack + frame.pu + post.PostUniforms.mode] = t0:32
			a0 = mem64[stack + frame.ubo + bt.Buffer.cpu_va]
			addr_stack @a1, frame.pu
			a2 = 32
			invoke bcore._copy
			addr_stack @a1, frame.ppd
			t0 = mem64[stack + frame.p_fxaa]
			mem64[a1 + post.PostPassDesc.pipe] = t0
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.ppd
			invoke post.post_fxaa
			if r0 ~= bt.Status.OK then
				err = 90
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.fence
			invoke _submit
			if r0 ~= bt.Status.OK then
				err = 91
				goto .fail
			end
			// Flat black interior pixel (1,14) must be exactly 0
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = 14
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = 1
			t1:32 <<= 4
			t0 += t1
			t0:32 = mem32[t0 + 0]
			if t0:32 ~= 0 then
				err = 92
				goto .fail
			end
			// Flat white interior pixel (14,1) must be exactly 1.0
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = 1
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = 14
			t1:32 <<= 4
			t0 += t1
			t0:32 = mem32[t0 + 0]
			movi @t1:32, 0x3F800000
			if t0:32 ~= t1:32 then
				err = 93
				goto .fail
			end
			// Count smoothed edge pixels (0.05 < r < 0.95)
			t0:32 = 0
			mem32[stack + frame.cnt] = t0:32
			iy = 0
			.fx_y:
			if iy >=u 16 then
				goto .fx_done
			end
			ix = 0
			.fx_x:
			if ix >=u 16 then
				iy += 1
				goto .fx_y
			end
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			t1:32 = iy:32
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			t1:32 *= a3:32
			t0 += t1
			t1:32 = ix:32
			t1:32 <<= 4
			t0 += t1
			t0:32 = mem32[t0 + 0]
			movi @t1:32, 0x3F800000
			if t0:32 >u t1:32 then
				err = 94
				goto .fail
			end
			movi @t1:32, 0x3D4CCCCD // 0.05
			if t0:32 >u t1:32 then
				movi @t1:32, 0x3F733333 // 0.95
				if t0:32 <u t1:32 then
					t0:32 = mem32[stack + frame.cnt]
					t0:32 += 1
					mem32[stack + frame.cnt] = t0:32
				end
			end
			ix += 1
			goto .fx_x
			.fx_done:
			t0:32 = mem32[stack + frame.cnt]
			if t0:32 <u 8 then
				err = 95
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			a1 := t0
			movi @a2, 16 * 16 * 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// ================================================================
			// Section 3b: 4x MSAA box resolve shader on driver_cpu
			// ================================================================
			addr_stack @a0, frame.tmsrc
			addr_stack @a1, frame.tmsrc
			invoke _fill_msaa_src
			addr_stack @a0, frame.pu
			a1 = post.PostUniforms.SIZE
			invoke bcore._zero
			movi @t0:32, 0x3E000000 // 1/8
			mem32[stack + frame.pu + post.PostUniforms.texel_x] = t0:32
			mem32[stack + frame.pu + post.PostUniforms.texel_y] = t0:32
			movi @t0:32, 0x3F800000
			mem32[stack + frame.pu + post.PostUniforms.exposure] = t0:32
			mem32[stack + frame.pu + post.PostUniforms.mode] = t0:32
			a0 = mem64[stack + frame.ubo + bt.Buffer.cpu_va]
			addr_stack @a1, frame.pu
			a2 = 32
			invoke bcore._copy
			addr_stack @a1, frame.ppd
			t0 = mem64[stack + frame.p_msaa]
			mem64[a1 + post.PostPassDesc.pipe] = t0
			t0 = mem64[stack + frame.tmsrc + bt.Texture.gpu_va]
			mem64[a1 + post.PostPassDesc.tex_tbl_va] = t0
			t0:32 = 4
			mem32[a1 + post.PostPassDesc.vp_w] = t0:32
			mem32[a1 + post.PostPassDesc.vp_h] = t0:32
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.ppd
			invoke post.post_msaa4_resolve
			if r0 ~= bt.Status.OK then
				err = 100
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.fence
			invoke _submit
			if r0 ~= bt.Status.OK then
				err = 101
				goto .fail
			end
			iy = 0
			.ms_y:
			if iy >=u 4 then
				goto .ms_done
			end
			ix = 0
			.ms_x:
			if ix >=u 4 then
				iy += 1
				goto .ms_y
			end
			// expected coverage = min(ix+iy,4)/4 as f32 bits
			t1:32 = ix:32
			t1:32 += iy:32
			if t1:32 >u 4 then
				t1:32 = 4
			end
			if t1:32 == 0 then
				t0:32 = 0
			elseif t1:32 == 1 then
				movi @t0:32, 0x3E800000
			elseif t1:32 == 2 then
				movi @t0:32, 0x3F000000
			elseif t1:32 == 3 then
				movi @t0:32, 0x3F400000
			else
				movi @t0:32, 0x3F800000
			end
			// dest pixel at (x,y) in tdst (16x16 RGBA32F)
			t1 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			a0:32 = iy:32
			a3:32 = mem32[stack + frame.tdst + bt.Texture.pitch]
			a0:32 *= a3:32
			t1 += a0
			a0:32 = ix:32
			a0:32 <<= 4
			t1 += a0
			t1:32 = mem32[t1 + 0]
			a1:32 = t1:32
			a2:32 = 0x400 // tolerance
			t1:32 = t0:32
			a0:32 = t1:32
			invoke _f32_close
			if r0 == 0 then
				err = 102
				goto .fail
			end
			ix += 1
			goto .ms_x
			.ms_done:
			a0 = mem64[stack + frame.hash]
			t0 = mem64[stack + frame.tdst + bt.Texture.cpu_va]
			a1 := t0
			a2 = 4 * 4 * 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// ================================================================
			// Section 4: 3D texture + trilinear sample3d_rgba_f32
			// ================================================================
			t0:32 = mem32[stack + frame.t3d + bt.Texture.pitch]
			mem32[stack + frame.pitch] = t0:32
			t0:32 <<= 2
			mem32[stack + frame.spitch] = t0:32
			// fill 4x4x4 volume
			iz = 0
			.vz_lp:
			if iz >=u 4 then
				goto .v_filled
			end
			iy = 0
			.vy_lp:
			if iy >=u 4 then
				iz += 1
				goto .vz_lp
			end
			ix = 0
			.vx_lp:
			if ix >=u 4 then
				iy += 1
				goto .vy_lp
			end
			a0:32 = ix:32
			a1:32 = iy:32
			a2:32 = iz:32
			invoke _vol_pixel
			mem32[stack + frame.cval] = r0:32
			t0 = mem64[stack + frame.t3d + bt.Texture.cpu_va]
			t1:32 = iz:32
			a0:32 = mem32[stack + frame.spitch]
			t1:32 *= a0:32
			t0 += t1
			t1:32 = iy:32
			a0:32 = mem32[stack + frame.pitch]
			t1:32 *= a0:32
			t0 += t1
			t1:32 = ix:32
			t1:32 <<= 2
			t0 += t1
			a0:32 = mem32[stack + frame.cval]
			mem32[t0] = a0:32
			ix += 1
			goto .vx_lp
			.v_filled:
			// Build CpuTexDesc for 3D volume
			addr_stack @a0, frame.ctd
			a1 = cabi.CpuTexDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.ctd
			t0 = mem64[stack + frame.t3d + bt.Texture.cpu_va]
			mem64[a1 + cabi.CpuTexDesc.data_ptr] = t0
			t0:32 = 4
			mem32[a1 + cabi.CpuTexDesc.width] = t0:32
			mem32[a1 + cabi.CpuTexDesc.height] = t0:32
			t0:32 = mem32[stack + frame.pitch]
			mem32[a1 + cabi.CpuTexDesc.stride] = t0:32
			t0:32 = cabi.CPU_TEX_FMT_RGBA8
			mem32[a1 + cabi.CpuTexDesc.fmt] = t0:32
			t0:32 = cabi.CPU_TEX_WRAP_CLAMP
			mem32[a1 + cabi.CpuTexDesc.flags] = t0:32
			t0:32 = 1
			mem32[a1 + cabi.CpuTexDesc.mip_levels] = t0:32
			t0:32 = 4
			mem32[a1 + cabi.CpuTexDesc.depth] = t0:32
			t0:32 = mem32[stack + frame.spitch]
			mem32[a1 + cabi.CpuTexDesc.slice_pitch] = t0:32

			// 4a. Linear (0.375,0.375,0.375): exact texel (1,1,1) center -> (21,26,22)/255
			addr_stack @a0, frame.ctd
			movi @a1:32, 0x3EC00000
			movi @a2:32, 0x3EC00000
			movi @a3:32, 0x3EC00000
			addr_stack @a4, frame.out3
			invoke cabi.sample3d_rgba_f32
			addr_stack @a0, frame.out3
			movi @a1:32, 0x3DA8A8A9
			movi @a2:32, 0x3DD0D0D1
			movi @a3:32, 0x3DB0B0B1
			movi @a4:32, 0x3F800000
			movi @a5:32, 0x8000
			invoke _check_rgba
			if r0 == 0 then
				err = 110
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// 4b. 8-tap trilinear (0.25,0.25,0.5): tx=0.5, ty=0.5, tz=1.5
			addr_stack @a0, frame.ctd
			movi @a1:32, 0x3E800000
			movi @a2:32, 0x3E800000
			movi @a3:32, 0x3F000000
			addr_stack @a4, frame.out3
			invoke cabi.sample3d_rgba_f32
			addr_stack @a0, frame.out3
			movi @a1:32, 0x3D38B8B9
			movi @a2:32, 0x3DE8E8E9
			movi @a3:32, 0x3D50D0D1
			movi @a4:32, 0x3F800000
			movi @a5:32, 0x8000
			invoke _check_rgba
			if r0 == 0 then
				err = 111
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// 4c. Nearest (0.625,0.125,0.875) -> floor (2,0,3) -> (35,52,14)/255
			t0:32 = cabi.CPU_TEX_WRAP_CLAMP | cabi.CPU_TEX_FILTER_NEAREST
			mem32[stack + frame.ctd + cabi.CpuTexDesc.flags] = t0:32
			addr_stack @a0, frame.ctd
			movi @a1:32, 0x3F200000
			movi @a2:32, 0x3E000000
			movi @a3:32, 0x3F600000
			addr_stack @a4, frame.out3
			invoke cabi.sample3d_rgba_f32
			addr_stack @a0, frame.out3
			movi @a1:32, 0x3E0C8C8D
			movi @a2:32, 0x3E50D0D1
			movi @a3:32, 0x3D60E0E1
			movi @a4:32, 0x3F800000
			movi @a5:32, 0x8000
			invoke _check_rgba
			if r0 == 0 then
				err = 112
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// 4d. Clamp boundary: u=1.25,v=0.375,w=0.375 -> x=4,5 clamp to 3
			t0:32 = cabi.CPU_TEX_WRAP_CLAMP
			mem32[stack + frame.ctd + cabi.CpuTexDesc.flags] = t0:32
			addr_stack @a0, frame.ctd
			movi @a1:32, 0x3FA00000
			movi @a2:32, 0x3EC00000
			movi @a3:32, 0x3EC00000
			addr_stack @a4, frame.out3
			invoke cabi.sample3d_rgba_f32
			addr_stack @a0, frame.out3
			movi @a1:32, 0x3E54D4D5
			movi @a2:32, 0x3DF0F0F1
			movi @a3:32, 0x3DF0F0F1
			movi @a4:32, 0x3F800000
			movi @a5:32, 0x10000
			invoke _check_rgba
			if r0 == 0 then
				err = 113
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// 4e. Repeat boundary: u=1.25 -> x0=4%4=0, x1=5%4=1, fx=0.5 -> x=0.5
			t0:32 = cabi.CPU_TEX_WRAP_REPEAT
			mem32[stack + frame.ctd + cabi.CpuTexDesc.flags] = t0:32
			addr_stack @a0, frame.ctd
			movi @a1:32, 0x3FA00000
			movi @a2:32, 0x3EC00000
			movi @a3:32, 0x3EC00000
			addr_stack @a4, frame.out3
			invoke cabi.sample3d_rgba_f32
			addr_stack @a0, frame.out3
			movi @a1:32, 0x3D50D0D1
			movi @a2:32, 0x3DC8C8C9
			movi @a3:32, 0x3DA0A0A1
			movi @a4:32, 0x3F800000
			movi @a5:32, 0x10000
			invoke _check_rgba
			if r0 == 0 then
				err = 114
				goto .fail
			end
			a0 = mem64[stack + frame.hash]
			addr_stack @a1, frame.out3
			a2 = 16
			invoke _fnv_upd
			mem64[stack + frame.hash] = r0

			// Close device cleanly
			a0 := dev
			invoke bf.close
			if r0 ~= bt.Status.OK then
				err = 120
				goto .fail
			end

			addr.near @a0, s_ok
			a1 = 16
			a2 = mem64[stack + frame.hash]
			invoke _print_kv_hex
			a0 = 0
			invoke osproc.exit

			.fail:
			addr.near @a0, s_fail
			a1 = 5
			a2 = err
			invoke _print_kv_hex
			a0 := err
			invoke osproc.exit
		end
	end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core
emit bf.swapchain
emit sc.text
emit post.text

align 16
sh_vs_solid:
	emit vs_solid as shader_ir
align 16
sh_fs_solid:
	emit fs_solid as shader_ir
align 16
sh_vs_full:
	emit vs_full as shader_ir
align 16
sh_fs_tone:
	emit post.tonemap_shader as shader_ir
align 16
sh_fs_fxaa:
	emit post.fxaa_shader as shader_ir
align 16
sh_fs_msaa:
	emit post.msaa4_resolve_shader as shader_ir

align 16
vb_flat_red:
	f32 -1.0,  1.0, 0.5, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0, -1.0, 0.5, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.5, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0,  1.0, 0.5, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.5, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0,  1.0, 0.5, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
align 16
vb_flat_green:
	f32 -1.0,  1.0, 0.5, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0, -1.0, 0.5, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.5, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0,  1.0, 0.5, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.5, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0,  1.0, 0.5, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
align 16
vb_slope_red:
	f32 -1.0,  1.0, 0.4, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0, -1.0, 0.6, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.6, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0,  1.0, 0.4, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.6, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0,  1.0, 0.4, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
align 16
vb_slope_green:
	f32 -1.0,  1.0, 0.4, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0, -1.0, 0.6, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.6, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0,  1.0, 0.4, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0, -1.0, 0.6, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
	f32  1.0,  1.0, 0.4, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0
align 16
vb_fs_tri:
	f32 -1.0, -1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
	f32  3.0, -1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0
	f32 -1.0,  3.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0

s_ok:   byte "CAD220_OK HASH="
s_fail: byte "FAIL="
align 4096
text_end:
region bss, nobits
	align 16
g_dev_arena:
	reserve u8[65536]
bss_end:
end
emit bss
EOF

echo "=== 2. Building dual-arch runtime test (sysv_x64 + aapcs64) ==="
"$SAP" build --target sysv_x64 "$TMP/test_220.asm" -o "$TMP/t220_x64"
"$SAP" build --target aapcs64 "$TMP/test_220.asm" -o "$TMP/t220_a64"
chmod +x "$TMP/t220_x64" "$TMP/t220_a64"

if [ "$X64_CAN_RUN" -ne 1 ] || [ "$A64_CAN_RUN" -ne 1 ]; then
	echo "SKIP: x86-64 or aarch64 execution unavailable (host=$HOST_ARCH)"
	exit 0
fi

OUT_X64="$(run_x64 "$TMP/t220_x64")"
echo "  sysv_x64: $OUT_X64"
OUT_A64="$(run_a64 "$TMP/t220_a64")"
echo "  aapcs64 : $OUT_A64"

if [[ "$OUT_X64" != CAD220_OK* ]] || [[ "$OUT_A64" != CAD220_OK* ]]; then
	echo "FAIL: test_220 runtime reported failure"
	exit 1
fi
if [ "$OUT_X64" != "$OUT_A64" ]; then
	echo "FAIL: dual-arch hash mismatch (sysv_x64 vs aapcs64)"
	exit 1
fi
echo "PASS: #220 CAD parity (depth bias, AgX/PBR Neutral, FXAA, MSAA4 resolve, 3D textures) dual-arch verified!"
