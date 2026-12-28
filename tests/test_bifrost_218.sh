#!/usr/bin/env bash
# tests/test_bifrost_218.sh — Dual-Arch Verification for #218:
#   1. std/bifrost dynamic resource tables remove fixed caps (>64 slabs, >256 buffers,
#      >128 textures, >128 pipelines) with handles preserved across table growth & clean close.
#   2. Lazy worker-pool init: cold open+close allocates/spawns nothing; max_workers=1 runs
#      compute & raster inline with zero worker threads; max_workers=2 lazily initializes pool.
#   3. DeviceFlags.DETERMINISTIC forces SHADER_IR non-FMA interpretation + sequential inline
#      execution, producing bit-identical compute & RGBA32F raster hashes on sysv_x64 == aapcs64.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_218.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI/3-ABI check gate on modified modules ==="
for f in types.asm drivers/cpu_interp.asm drivers/cpu.asm drivers/metal.asm auto.asm; do
	"$SAP" check --target sysv_x64,aapcs64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt \
		"$ROOT/std/bifrost/$f" >/dev/null
done
"$SAP" check --target sysv_x64,aapcs64,darwin_a64 --gpu cpu \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/static.asm" >/dev/null
echo "PASS: types, cpu_interp, driver_cpu, driver_metal, auto, static PROVEN (0 findings)!"

cat > "$TMP/test_218.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/os/pool.asm" as pool
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/cpu.asm" as cpu_drv
import "std/gpu/cpu/abi.hydro" as cabi

if_arch aarch64
	DET_ISA = cabi.CPU_ISA_NEON
else
	DET_ISA = cabi.CPU_ISA_SSE2
end

// ---- Deterministic floating-point compute shader with multiply-add (fma) ----
shader compute cs_fma, local=(4, 1, 1)
	buffer out_buf @ 0
	let gid @ v0, a @ v1, b @ v2, c @ v3, r @ v4, t @ v5, off @ v6
	gid = global_id.x
	off = gid << 2
	// Signed -4 then unsigned +4, including wrapping accumulators at gid < 4.
	v7 = 0xffffffff
	v8 = 0x01010101
	v9 = dot4_i8(v7, v8, gid)
	gid = dot4_u8(v8, v8, v9)
	t = u32_to_f32(gid)
	a = 1.0000001
	b = 3.1415927
	c = 0.12345679
	c = c + t
	r = fma(a, b, c)
	r = fma(r, a, c)
	store32 out_buf[off], r
	end_shader
end

// ---- Passthrough vertex shader ----
shader vertex vs_pass
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	let ux @ v12, uy @ v13
	ox = in_pos.x
	oy = in_pos.y
	oz = in_pos.z
	ow = in_pos.w
	cr = in_col.x
	cg = in_col.y
	cb = in_col.z
	ca = in_col.w
	ux = in_uv.x
	uy = in_uv.y
	end_shader
end

// ---- Floating-point fragment shader with multiply-add (fma) ----
shader fragment fs_fma
	let a @ v4, b @ v5, c @ v6, r @ v7
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	a = v0
	b = v1
	c = v2
	r = fma(a, b, c)
	v0 = r
	r = fma(b, c, a)
	v1 = r
	r = fma(c, a, b)
	v2 = r
	v3 = 1.0
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

// ---- FNV-1a 64-bit hash (ptr: arg0, len: arg1) -> ret0 ----
align 4
_fnv64:
	do
		let a0 @ abi.arg0, n @ abi.arg1, i @ abi.arg2, p @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		p := a0
		movi @r0, 0xCBF29CE484222325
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

// ---- Print "LABEL=" + hex64 + "\n" (label_ptr: arg0, label_len: arg1, val: arg2) ----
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

// ---- Initialize ProgramEntry (e: arg0, isa: arg1, kind: arg2, code_ptr: arg3) ----
align 4
_set_entry:
	do
		let e @ abi.arg0, isa @ abi.arg1, k @ abi.arg2, cp @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		t1 = 0
		while t0 <u bt.ProgramEntry.SIZE do
			mem64[e + t0] = t1
			t0 += 8
		end
		mem32[e + bt.ProgramEntry.isa_id] = isa:32
		mem32[e + bt.ProgramEntry.prog + bt.Program.kind] = k:32
		mem32[e + bt.ProgramEntry.prog + bt.Program.isa_id] = isa:32
		mem64[e + bt.ProgramEntry.prog + bt.Program.code_ptr] = cp
		t0 = 1
		mem32[e + bt.ProgramEntry.prog + bt.Program.local_x] = t0:32
		mem32[e + bt.ProgramEntry.prog + bt.Program.local_y] = t0:32
		mem32[e + bt.ProgramEntry.prog + bt.Program.local_z] = t0:32
		ret
	end

// ---- AOT stub pointer: deterministic mode must prefer SHADER_IR over these ----
align 4
_aot_noop:
	do
		ret
	end

// ============================================================================
// Section 1: Dynamic resource tables (>64 slabs, >256 bufs, >128 texs, >128 pipes)
// ============================================================================
align 4
_run_caps:
	do
		let dev @ abi.s0, i @ abi.s1, p @ abi.s2, err @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(d: bt.Device, dd: bt.DeviceDesc, bdesc: bt.BufferDesc, tdesc: bt.TextureDesc, cdesc: bt.ComputeDesc, slab: bt.Slab), align 16
			err = 0
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_dev_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			t0:32 = 1
			mem32[stack + frame.dd + bt.DeviceDesc.max_workers] = t0:32
			addr_stack @a0, frame.d
			dev := a0
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 10
				goto .fail
			end

			// 80 slabs (> initial 64 cap) allocate, then free handles across growth
			i = 0
			while i <u 80 do
				addr.near @p, g_slabs
				movi @t0, bt.Slab.SIZE
				t0 *= i
				p += t0
				a0 := dev
				movi @a1, 4096
				a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
				a3 := p
				invoke bf.alloc_slab
				if r0 ~= bt.Status.OK then
					err = 11
					goto .fail
				end
				t0 = mem64[p + bt.Slab.cpu_va]
				if t0 == 0 then
					err = 12
					goto .fail
				end
				i += 1
			end
			// Free slab #0 and #79 (proving handles stay valid after table growth)
			addr.near @p, g_slabs
			a0 := dev
			a1 := p
			invoke bf.free_slab
			if r0 ~= bt.Status.OK then
				err = 13
				goto .fail
			end
			addr.near @p, g_slabs
			movi @t0, 79 * bt.Slab.SIZE
			p += t0
			a0 := dev
			a1 := p
			invoke bf.free_slab
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end
			i = 1
			while i <u 79 do
				addr.near @p, g_slabs
				movi @t0, bt.Slab.SIZE
				t0 *= i
				p += t0
				a0 := dev
				a1 := p
				invoke bf.free_slab
				if r0 ~= bt.Status.OK then
					err = 15
					goto .fail
				end
				i += 1
			end

			// 300 buffers (> initial 256 cap) allocate & free
			addr_stack @a0, frame.bdesc
			a1 = bt.BufferDesc.SIZE
			invoke bcore._zero
			t0 = 64
			mem64[stack + frame.bdesc + bt.BufferDesc.size] = t0
			t0:32 = bt.Mem.UPLOAD
			mem32[stack + frame.bdesc + bt.BufferDesc.mem] = t0:32
			i = 0
			while i <u 300 do
				addr.near @p, g_bufs
				movi @t0, bt.Buffer.SIZE
				t0 *= i
				p += t0
				a0 := dev
				addr_stack @a1, frame.bdesc
				a2 := p
				invoke bf.new_buffer
				if r0 ~= bt.Status.OK then
					err = 20
					goto .fail
				end
				i += 1
			end
			i = 0
			while i <u 300 do
				addr.near @p, g_bufs
				movi @t0, bt.Buffer.SIZE
				t0 *= i
				p += t0
				a0 := dev
				a1 := p
				invoke bf.free_buffer
				if r0 ~= bt.Status.OK then
					err = 21
					goto .fail
				end
				i += 1
			end

			// 160 textures (> initial 128 cap) allocate, free boundary handles across growth
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			t0:32 = 4
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			i = 0
			while i <u 160 do
				addr.near @p, g_texs
				movi @t0, bt.Texture.SIZE
				t0 *= i
				p += t0
				a0 := dev
				addr_stack @a1, frame.tdesc
				a2 := p
				invoke bf.new_texture
				if r0 ~= bt.Status.OK then
					err = 30
					goto .fail
				end
				i += 1
			end
			addr.near @p, g_texs
			a0 := dev
			a1 := p
			invoke bf.free_texture
			if r0 ~= bt.Status.OK then
				err = 31
				goto .fail
			end
			addr.near @p, g_texs
			movi @t0, 159 * bt.Texture.SIZE
			p += t0
			a0 := dev
			a1 := p
			invoke bf.free_texture
			if r0 ~= bt.Status.OK then
				err = 32
				goto .fail
			end
			i = 1
			while i <u 159 do
				addr.near @p, g_texs
				movi @t0, bt.Texture.SIZE
				t0 *= i
				p += t0
				a0 := dev
				a1 := p
				invoke bf.free_texture
				if r0 ~= bt.Status.OK then
					err = 33
					goto .fail
				end
				i += 1
			end

			// 150 compute pipelines (> initial 128 cap) allocate & free
			addr_stack @a0, frame.cdesc
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_cs_ir
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_cs_ir.SIZE
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			t0:32 = 4
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
			i = 0
			while i <u 150 do
				addr.near @p, g_pipes
				movi @t0, bt.Handle.SIZE
				t0 *= i
				p += t0
				a0 := dev
				addr_stack @a1, frame.cdesc
				a2 := p
				invoke bf.new_compute
				if r0 ~= bt.Status.OK then
					err = 40
					goto .fail
				end
				i += 1
			end
			addr.near @p, g_pipes
			a0 := dev
			a1 = mem64[p]
			invoke bf.free_pipeline
			if r0 ~= bt.Status.OK then
				err = 41
				goto .fail
			end
			addr.near @p, g_pipes
			movi @t0, 149 * bt.Handle.SIZE
			p += t0
			a0 := dev
			a1 = mem64[p]
			invoke bf.free_pipeline
			if r0 ~= bt.Status.OK then
				err = 42
				goto .fail
			end
			i = 1
			while i <u 149 do
				addr.near @p, g_pipes
				movi @t0, bt.Handle.SIZE
				t0 *= i
				p += t0
				a0 := dev
				a1 = mem64[p]
				invoke bf.free_pipeline
				if r0 ~= bt.Status.OK then
					err = 43
					goto .fail
				end
				i += 1
			end

			a0 := dev
			invoke bf.close
			if r0 ~= bt.Status.OK then
				err = 49
				goto .fail
			end
			r0 = 0
			goto .done
			.fail:
			r0 := err
			.done:
		end
		ret
	end

// ============================================================================
// Section 2: Lazy pool init & max_workers=1 inline execution
// ============================================================================
align 4
_run_lazy:
	do
		let dev @ abi.s0, cdev @ abi.s1, i @ abi.s2, err @ abi.s3, p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d: bt.Device, dd: bt.DeviceDesc, slab: bt.Slab, cdesc: bt.ComputeDesc, tdesc: bt.TextureDesc, gdesc: bt.GfxDesc, cmd: bt.Cmd, disp: bt.Dispatch, fence: bt.Fence, pass: bt.Pass, dr: bt.Draw, pipe_cs: bt.Handle, pipe_gfx: bt.Handle, tex_rt: bt.Texture), align 16
			err = 0

			// 2a. Cold open+close with default workers: zero pool/lds allocation or thread spawn
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_dev_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.d
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 100
				goto .fail
			end
			cdev = mem64[stack + frame.d + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 ~= 0 then
				err = 101
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.pool_mem]
			if t0 ~= 0 then
				err = 102
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.wpool + pool.Pool.num_spawned]
			if t0:32 ~= 0 then
				err = 103
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.lds_mem]
			if t0 ~= 0 then
				err = 104
				goto .fail
			end
			addr_stack @a0, frame.d
			invoke bf.close
			if r0 ~= bt.Status.OK then
				err = 105
				goto .fail
			end

			// 2b. max_workers=1: compute + raster inline with zero worker threads
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_dev_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			t0:32 = 1
			mem32[stack + frame.dd + bt.DeviceDesc.max_workers] = t0:32
			addr_stack @a0, frame.d
			dev := a0
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 110
				goto .fail
			end
			cdev = mem64[dev + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.max_workers]
			if t0:32 ~= 1 then
				err = 111
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 ~= 0 then
				err = 112
				goto .fail
			end

			// Compute workload
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 113
				goto .fail
			end
			addr_stack @a0, frame.cdesc
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_cs_ir
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_cs_ir.SIZE
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			t0:32 = 4
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
			a0 := dev
			addr_stack @a1, frame.cdesc
			addr_stack @a2, frame.pipe_cs
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 114
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_cs]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.slab + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va] = t0
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			if r0 ~= bt.Status.OK then
				err = 115
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 116
				goto .fail
			end
			t0 = mem64[stack + frame.slab + bt.Slab.cpu_va]
			t1:32 = mem32[t0]
			if t1:32 == 0 then
				err = 117
				goto .fail
			end

			// Raster workload: RGBA8 8x8 black clear + floating fma triangle
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			t0:32 = 8
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			a0 := dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.tex_rt
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 120
				goto .fail
			end
			addr_stack @a0, frame.gdesc
			a1 = bt.GfxDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.kind] = t0:32
			addr.near @t0, sh_vs_ir
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, sh_vs_ir.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.kind] = t0:32
			addr.near @t0, sh_fs_ir
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, sh_fs_ir.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			t0:32 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			t0:32 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.Topology.TRIANGLES
			mem32[stack + frame.gdesc + bt.GfxDesc.topology] = t0:32
			t0:32 = 48
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_gfx
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 121
				goto .fail
			end
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.tex_rt + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			t0:32 = bt.Store.KEEP
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.store] = t0:32
			t0:32 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_gfx]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr.near @t0, g_tri_fma
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0:32 = 1
			mem32[stack + frame.dr + bt.Draw.instances] = t0:32
			t0:32 = 48
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			addr_stack @a0, frame.cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 122
				goto .fail
			end
			t0 = mem64[stack + frame.tex_rt + bt.Texture.cpu_va]
			i = 0
			.scan_rt:
			if i >=u 256 then
				err = 123
				goto .fail
			end
			t1:32 = mem8[t0 + i]
			if t1:32 ~= 0 then
				goto .rt_ok
			end
			i += 1
			goto .scan_rt
			.rt_ok:
			// Inline invariants
			cdev = mem64[dev + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 == 0 then
				err = 124
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.max_workers]
			if t0:32 ~= 1 then
				err = 125
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.pool_mem]
			if t0 ~= 0 then
				err = 126
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.wpool + pool.Pool.num_spawned]
			if t0:32 ~= 0 then
				err = 127
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.num_threads]
			if t0:32 ~= 1 then
				err = 128
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.lds_mem]
			if t0 == 0 then
				err = 129
				goto .fail
			end
			a0 := dev
			invoke bf.close
			if r0 ~= bt.Status.OK then
				err = 130
				goto .fail
			end

			// 2c. max_workers=2: pool lazily created on first dispatch/submit
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_dev_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			t0:32 = 2
			mem32[stack + frame.dd + bt.DeviceDesc.max_workers] = t0:32
			addr_stack @a0, frame.d
			dev := a0
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 140
				goto .fail
			end
			cdev = mem64[dev + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 ~= 0 then
				err = 141
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.pool_mem]
			if t0 ~= 0 then
				err = 142
				goto .fail
			end
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 143
				goto .fail
			end
			addr_stack @a0, frame.cdesc
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_cs_ir
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_cs_ir.SIZE
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			t0:32 = 4
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
			a0 := dev
			addr_stack @a1, frame.cdesc
			addr_stack @a2, frame.pipe_cs
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 144
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_cs]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.slab + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va] = t0
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			if r0 ~= bt.Status.OK then
				err = 145
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 146
				goto .fail
			end
			cdev = mem64[dev + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 == 0 then
				err = 147
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.pool_mem]
			if t0 == 0 then
				err = 148
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.max_workers]
			if t0:32 ~= 2 then
				err = 149
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.num_threads]
			if t0:32 == 0 then
				err = 150
				goto .fail
			end
			a0 := dev
			invoke bf.close
			if r0 ~= bt.Status.OK then
				err = 151
				goto .fail
			end
			r0 = 0
			goto .done
			.fail:
			r0 := err
			.done:
		end
		ret
	end

// ============================================================================
// Section 3: DeviceFlags.DETERMINISTIC bit-exact compute + raster workload
// ============================================================================
align 4
_run_det:
	do
		let dev @ abi.s0, cdev @ abi.s1, err @ abi.s2, p @ abi.s3, hash @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(d: bt.Device, dd: bt.DeviceDesc, slab: bt.Slab, cdesc: bt.ComputeDesc, tdesc: bt.TextureDesc, gdesc: bt.GfxDesc, cmd: bt.Cmd, disp: bt.Dispatch, fence: bt.Fence, pass: bt.Pass, dr: bt.Draw, pipe_cs: bt.Handle, pipe_gfx: bt.Handle, tex_rt: bt.Texture), align 16
			err = 0

			// Fill compute BUNDLE: 3 AOT no-op stubs + SHADER_IR (must win in deterministic mode)
			addr.near @p, g_b_cs
			a0 := p
			a1 = bt.IsaId.CPU_SSE2
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.CPU_NEON
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.CPU_AVX2
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.SHADER_IR
			a2 = bt.ProgramKind.SHADER_IR
			addr.near @a3, sh_cs_ir
			invoke _set_entry
			movi @t0, sh_cs_ir.SIZE
			mem64[p + bt.ProgramEntry.prog + bt.Program.code_bytes] = t0
			t0:32 = 4
			mem32[p + bt.ProgramEntry.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[p + bt.ProgramEntry.prog + bt.Program.num_bufs] = t0:32

			// Fill VS BUNDLE
			addr.near @p, g_b_vs
			a0 := p
			a1 = bt.IsaId.CPU_SSE2
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.CPU_NEON
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.CPU_AVX2
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.SHADER_IR
			a2 = bt.ProgramKind.SHADER_IR
			addr.near @a3, sh_vs_ir
			invoke _set_entry
			movi @t0, sh_vs_ir.SIZE
			mem64[p + bt.ProgramEntry.prog + bt.Program.code_bytes] = t0

			// Fill FS BUNDLE
			addr.near @p, g_b_fs
			a0 := p
			a1 = bt.IsaId.CPU_SSE2
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.CPU_NEON
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.CPU_AVX2
			a2 = bt.ProgramKind.NATIVE
			addr.near @a3, _aot_noop
			invoke _set_entry
			p += bt.ProgramEntry.SIZE
			a0 := p
			a1 = bt.IsaId.SHADER_IR
			a2 = bt.ProgramKind.SHADER_IR
			addr.near @a3, sh_fs_ir
			invoke _set_entry
			movi @t0, sh_fs_ir.SIZE
			mem64[p + bt.ProgramEntry.prog + bt.Program.code_bytes] = t0

			// Open deterministic CPU device (default max_workers=0)
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0:32 = bt.DeviceFlags.DETERMINISTIC
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
			addr.near @t0, g_dev_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.d
			dev := a0
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 200
				goto .fail
			end
			cdev = mem64[dev + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.deterministic]
			if t0:32 == 0 then
				err = 201
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.host_isa]
			movi @t1:32, DET_ISA
			if t0:32 ~= t1:32 then
				err = 202
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.wave_width]
			if t0:32 ~= 4 then
				err = 203
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 ~= 0 then
				err = 204
				goto .fail
			end

			// Compute dispatch via BUNDLE (deterministic must pick SHADER_IR)
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 205
				goto .fail
			end
			addr_stack @a0, frame.cdesc
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.BUNDLE
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			addr.near @t0, g_b_cs
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			t0 = 4
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			a0 := dev
			addr_stack @a1, frame.cdesc
			addr_stack @a2, frame.pipe_cs
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 206
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_cs]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.slab + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va] = t0
			t0:32 = 8
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			t0:32 = 2
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			if r0 ~= bt.Status.OK then
				err = 207
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 208
				goto .fail
			end
			// Deterministic mode executed sequentially inline with zero pool allocation
			cdev = mem64[dev + bt.Device.state]
			t0:32 = mem32[cdev + cpu_drv.CpuDev.pool_init_done]
			if t0:32 == 0 then
				err = 209
				goto .fail
			end
			t0 = mem64[cdev + cpu_drv.CpuDev.pool_mem]
			if t0 ~= 0 then
				err = 210
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.wpool + pool.Pool.num_spawned]
			if t0:32 ~= 0 then
				err = 211
				goto .fail
			end
			t0:32 = mem32[cdev + cpu_drv.CpuDev.num_threads]
			if t0:32 ~= 1 then
				err = 212
				goto .fail
			end
			// Verify SHADER_IR output was actually written (AOT no-op stubs would leave zero)
			t0 = mem64[stack + frame.slab + bt.Slab.cpu_va]
			t1:32 = mem32[t0]
			if t1:32 == 0 then
				err = 213
				goto .fail
			end
			a0 = mem64[stack + frame.slab + bt.Slab.cpu_va]
			movi @a1, 128
			invoke _fnv64
			hash := r0
			addr.near @a0, s_det_cs
			movi @a1, 7
			a2 := hash
			invoke _print_kv_hex

			// Raster: 16x16 RGBA32F clear + fma triangle (preserves exact f32 bits)
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			t0:32 = 16
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0:32 = bt.Format.RGBA32F
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Mem.UPLOAD | bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			a0 := dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.tex_rt
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 220
				goto .fail
			end
			addr_stack @a0, frame.gdesc
			a1 = bt.GfxDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.BUNDLE
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.kind] = t0:32
			addr.near @t0, g_b_vs
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			t0 = 4
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			t0:32 = bt.ProgramKind.BUNDLE
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.kind] = t0:32
			addr.near @t0, g_b_fs
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			t0 = 4
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			t0:32 = bt.Format.RGBA32F
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			t0:32 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.Topology.TRIANGLES
			mem32[stack + frame.gdesc + bt.GfxDesc.topology] = t0:32
			t0:32 = 48
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_gfx
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 221
				goto .fail
			end
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.tex_rt + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			t0:32 = bt.Store.KEEP
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.store] = t0:32
			movi @t0:32, 0x3E800000 // 0.25f
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			movi @t0:32, 0x3F000000 // 0.5f
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_g] = t0:32
			movi @t0:32, 0x3F400000 // 0.75f
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_b] = t0:32
			movi @t0:32, 0x3F800000 // 1.0f
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32
			t0:32 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			a0 := dev
			addr_stack @a1, frame.cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_gfx]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr.near @t0, g_tri_fma
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0:32 = 1
			mem32[stack + frame.dr + bt.Draw.instances] = t0:32
			t0:32 = 48
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			addr_stack @a0, frame.cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 222
				goto .fail
			end
			a0 = mem64[stack + frame.tex_rt + bt.Texture.cpu_va]
			movi @a1, 16 * 16 * 16
			invoke _fnv64
			hash := r0
			addr.near @a0, s_det_raster
			movi @a1, 11
			a2 := hash
			invoke _print_kv_hex
			a0 := dev
			invoke bf.close
			if r0 ~= bt.Status.OK then
				err = 223
				goto .fail
			end
			r0 = 0
			goto .done
			.fail:
			r0 := err
			.done:
		end
		ret
	end

// ============================================================================
// Entry Point
// ============================================================================
align 4
_start:
	do
		let err @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			invoke _run_caps
			if r0 ~= 0 then
				err := r0
				goto .fail
			end
			invoke _run_lazy
			if r0 ~= 0 then
				err := r0
				goto .fail
			end
			invoke _run_det
			if r0 ~= 0 then
				err := r0
				goto .fail
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_ok
			a2 = 10
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
			.fail:
			addr.near @a0, s_err
			a1 = 5
			a2 := err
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

align 16
sh_cs_ir:
	emit cs_fma as shader_ir
sh_cs_ir_end:
align 16
sh_vs_ir:
	emit vs_pass as shader_ir
sh_vs_ir_end:
align 16
sh_fs_ir:
	emit fs_fma as shader_ir
sh_fs_ir_end:

align 16
g_tri_fma:
	// v0: top-left-ish, warm color
	f32 -0.80,  0.80, 0.20, 1.0,  0.37, 0.71, 0.19, 1.0,  0.0, 0.0, 0.0, 0.0
	// v1: bottom-left, green-ish
	f32 -0.80, -0.80, 0.20, 1.0,  0.23, 0.59, 0.44, 1.0,  0.0, 1.0, 0.0, 0.0
	// v2: bottom-right, magenta-ish
	f32  0.80, -0.80, 0.20, 1.0,  0.83, 0.17, 0.68, 1.0,  1.0, 1.0, 0.0, 0.0

s_det_cs:     byte "DET_CS="
s_det_raster: byte "DET_RASTER="
s_err:        byte "FAIL="
s_ok:         byte "TEST218_OK\n"

align 4096
text_end:
region bss, nobits
	align 16
g_dev_arena:
	reserve u8[65536]
g_slabs:
	reserve bt.Slab[80]
g_bufs:
	reserve bt.Buffer[300]
g_texs:
	reserve bt.Texture[160]
g_pipes:
	reserve bt.Handle[150]
g_b_cs:
	reserve bt.ProgramEntry[4]
g_b_vs:
	reserve bt.ProgramEntry[4]
g_b_fs:
	reserve bt.ProgramEntry[4]
bss_end:
end
emit bss
EOF

echo "=== 2. Building dual-arch runtime test (sysv_x64 + aapcs64) ==="
"$SAP" build --target sysv_x64 "$TMP/test_218.asm" -o "$TMP/t218_x64"
"$SAP" build --target aapcs64 "$TMP/test_218.asm" -o "$TMP/t218_a64"
chmod +x "$TMP/t218_x64" "$TMP/t218_a64"

if [ "$X64_CAN_RUN" -ne 1 ] || [ "$A64_CAN_RUN" -ne 1 ]; then
	echo "SKIP: both native sysv_x64 and QEMU aapcs64 runners are required"
	exit 0
fi

echo "=== 3. Executing #218 dual-arch test ==="
OUT_X64="$(run_x64 "$TMP/t218_x64")"
OUT_A64="$(run_a64 "$TMP/t218_a64")"
echo "  sysv_x64: $(echo "$OUT_X64" | tr '\n' ' ')"
echo "  aapcs64:  $(echo "$OUT_A64" | tr '\n' ' ')"

echo "$OUT_X64" | grep -q '^TEST218_OK$'
echo "$OUT_A64" | grep -q '^TEST218_OK$'

DET_X64="$(echo "$OUT_X64" | grep '^DET_' | sort)"
DET_A64="$(echo "$OUT_A64" | grep '^DET_' | sort)"
if [ -z "$DET_X64" ] || [ -z "$DET_A64" ]; then
	echo "FAIL: missing deterministic output hashes"
	exit 1
fi
if [ "$DET_X64" != "$DET_A64" ]; then
	echo "FAIL: DETERMINISTIC output mismatch between sysv_x64 and aapcs64!"
	echo "  x64: $DET_X64"
	echo "  a64: $DET_A64"
	exit 1
fi
echo "PASS: #218 dynamic caps, lazy pool init, max_workers=1 inline, and DETERMINISTIC cross-arch bit-identical output!"
echo "ALL #218 TESTS PASSED!"
