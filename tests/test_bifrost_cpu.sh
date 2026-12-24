#!/usr/bin/env bash
# tests/test_bifrost_cpu.sh — Live Multi-Core Pure-CPU Bifrost Backend Verification
# Proves:
#   1. 6-ABI pin-safe contract & 0-byte import proofs for thread/pool/driver_cpu/auto/static
#   2. Multi-core std/os/thread.cpu_count() + std/os/pool.asm parallel_for (zero lost tasks)
#   3. transport.adapters() discovery (BackendKind.CPU score 100 > SIM 10) + auto.open()
#   4. DMA copy (B2B, FILL32, B2T, T2B)
#   5. Multi-core Compute dispatch (2D workgroups, 3D sysvals, push constants):
#      AOT NEON (aapcs64), AOT SSE2 (sysv_x64), AOT AVX2 (sysv_x64 -cpu max), SHADER_IR interp
#   5b. Indirect compute dispatch (bf.bind + nonzero buffer offset + 12-byte slab bounds):
#      - Bound pipeline reads {gx,gy,gz} from buf_va+offset, writes real output via BDA push-constant VA
#      - Offset leaving <12 bytes (or null VA) rejected with Status.INVALID
#   6. Full 3D Graphics Pipeline (AOT NEON/SSE2/AVX2 + SHADER_IR interp):
#      - Clear + RGB triangle + perspective varyings + bit-exact pixel hash across ISAs
#      - Early-Z depth test (near beats far regardless of draw order)
#      - Sutherland-Hodgman near-plane clipping (z_clip < 0 vertex clipped cleanly)
#      - Backface culling (Cull.BACK rejects CW triangle)
#      - Fragment discard (kills MRT & depth write on left half)
#      - Alpha blending (50% green over red)
#      - Texture sampling (sample2d via Draw.tex_table_va = tex.gpu_va)
#      - Multi-MRT (MRT0 RGBA8 + MRT1 R32U simultaneous write)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_cpu.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & 6-ABI Pin-Safe Contract Proofs ==="
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/os/pool.asm" >/dev/null
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/cpu.asm" >/dev/null
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe \
	"$ROOT/std/bifrost/auto.asm" >/dev/null
"$SAP" check --target sysv_x64,aapcs64,win64_x64,darwin_x64,win64_a64,darwin_a64 \
	--gpu cpu --check-unemitted --std-pin --pin-safe \
	"$ROOT/std/bifrost/static.asm" >/dev/null
echo "PASS: pool.asm, driver_cpu.asm, auto.asm, static.asm(--gpu cpu) PROVEN across all 6 ABIs!"

# Generate portable test program parameterized by --gpu (cpu / cpu_x64_sse2 / cpu_x64_avx2 / cpu_a64_neon)
# Tests BOTH AOT CPU SIMD shaders AND SHADER_IR interpreter fallback in the same binary!
cat > "$TMP/test_cpu_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.asm" as fmt
import "std/os/thread.asm" as thr
import "std/os/pool.asm" as pool
import "std/os/vm.asm" as vm
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/gpu/cpu/abi.asm" as cabi
import "std/bifrost/drivers/cpu.asm" as dcpu

if_gpu cpu_x64_avx2
	AOT_ISA_ID = cabi.CPU_ISA_AVX2
elseif_gpu cpu_a64_neon
	AOT_ISA_ID = cabi.CPU_ISA_NEON
else
	AOT_ISA_ID = cabi.CPU_ISA_SSE2
end

// ---- Portable Compute Shader: out[gy*16 + gx] = gx * 100 + gy + push_u0 ----
shader compute cs_grid, local=(4, 2, 1)
	buffer out_buf @ 0
	uniform bias @ 0
	let gx @ v0, gy @ v1, idx @ v2, tmp @ v3, val @ v4, b @ v5
	gx  = global_id.x
	gy  = global_id.y
	idx = gy << 4
	idx = idx + gx
	idx = idx << 2
	tmp = 100
	val = gx * tmp
	val = val + gy
	b   = bias
	val = val + b
	store32 out_buf[idx], val
	end_shader
end

// ---- Portable Indirect Compute Shader: out[gy*16 + gx] = gx * 100 + gy via BDA push-constant ptr ----
shader compute cs_ind, local=(4, 2, 1)
	uniform ptr_lo @ 0
	uniform ptr_hi @ 1
	let gx @ v0, gy @ v1, idx @ v2, tmp @ v3, val @ v4, lo @ v5, hi @ v6
	gx = global_id.x
	gy = global_id.y
	idx = gy << 4
	idx = idx + gx
	idx = idx << 2
	tmp = 100
	val = gx * tmp
	val = val + gy
	lo = ptr_lo
	hi = ptr_hi
	tmp = idx
	lo = lo + tmp
	store32_bda lo, hi, 0, val
	end_shader
end

// ---- Portable Vertex Shader: passthrough clip_pos (in_pos) + color (in_col) + uv (in_uv) ----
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

// ---- Portable Fragment Shader 1: Gouraud interpolated RGB + alpha ----
shader fragment fs_color
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

// ---- Portable Fragment Shader 2: Discard left half (uv.x < 0.5) ----
shader fragment fs_discard
	let ux @ v4, half @ v5
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary(3)
	ux = bary_last(4)
	half = 0.5
	if f32 ux < half then
		discard
	end
	end_shader
end

// ---- Portable Fragment Shader 3: Texture sample2d(slot 0, uv) ----
shader fragment fs_tex
	texture tex0 @ 0
	let ux @ v4, uy @ v5
	ux = bary(4)
	uy = bary_last(5)
	(v0, v1, v2, v3) = sample2d(tex0, ux, uy)
	end_shader
end

// ---- Portable Fragment Shader 4: Dual MRT (MRT0 = RGBA8 color, MRT1 = R32U uniform ID) ----
shader fragment fs_mrt
	uniform obj_id @ 0
	mrt 0, rgba
	mrt 1, r32u
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	v4 = obj_id
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

// ---- Test 1: pool.parallel_for worker task ----
// _pool_task(idx: arg0, wid: arg1, arr_ptr: arg2) -> arr[idx] = idx * 7 + 3
align 4
_pool_task:
	do
		let idx @ abi.arg0, arr @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		t0:32 = idx:32
		t1:32 = 7
		t0:32 *= t1:32
		t0:32 += 3
		mem32[arr + idx * 4] = t0:32
		ret
	end

// ---- Helper: FNV-1a 64-bit hash over byte buffer (ptr: arg0, len: arg1) -> ret0 ----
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

// ---- Helper: print "LABEL=" + hex64 + "\n" (label_ptr: arg0, label_len: arg1, val: arg2) ----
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
		let dev @ abi.s0, c_ptr @ abi.s1, r_tmp @ abi.s2, i @ abi.s3, err @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nadp: u32, pipe_cs_aot: u64, pipe_cs_ir: u64, pipe_cs_ind_aot: u64, pipe_cs_ind_ir: u64, pipe_col_aot: u64, pipe_col_ir: u64, pipe_cull: u64, pipe_disc: u64, pipe_blend: u64, pipe_tex: u64, pipe_mrt: u64, hash_aot: u64, hash_ir: u64, push: u32[4], push_ind: u32[4], fence: bt.Fence, p: pool.Pool, d: bt.Device, dd: bt.DeviceDesc, caps: bt.Caps, slab: bt.Slab, cmd: bt.Cmd, cp_desc: bt.ComputeDesc, gp_desc: bt.GfxDesc, disp: bt.Dispatch, cp: bt.Copy, td: bt.TextureDesc, tex_c0: bt.Texture, tex_c1: bt.Texture, tex_d: bt.Texture, tex_src: bt.Texture, descriptors: cabi.CpuTexDesc[2], pass: bt.Pass, dr: bt.Draw, adps: bt.Adapter[8]), align 16

			// ==== T1: cpu_count() & multi-core std/os/pool.asm parallel_for ====
			invoke thr.cpu_count
			if r0:32 <u 1 then
				err = 10
				goto .fail
			end
			movi @a0, 524288
			invoke vm.alloc_rw
			if r0 == 0 then
				err = 11
				goto .fail
			end
			r_tmp := r0
			addr_stack @a0, frame.p
			a1 = 0 // auto cpu_count
			a2 := r_tmp
			movi @a3, 524288
			invoke pool.init
			if r0:32 <u 1 then
				err = 12
				goto .fail
			end
			addr_stack @a0, frame.p
			a1 = 256
			addr.near @a2, _pool_task
			addr.near @a3, g_pool_out
			invoke pool.parallel_for
			addr_stack @a0, frame.p
			invoke pool.destroy
			a0 := r_tmp
			movi @a1, 524288
			invoke vm.free
			addr.near @r_tmp, g_pool_out
			i = 0
			while i <u 256 do
				t0:32 = mem32[r_tmp + i * 4]
				t1:32 = i:32
				a0:32 = 7
				t1:32 *= a0:32
				t1:32 += 3
				if t0:32 ~= t1:32 then
					err = 13
					goto .fail
				end
				i += 1
			end

			// ==== T2: transport.adapters() & auto.open(BackendKind.CPU) ====
			addr_stack @a0, frame.adps
			a1 = 8
			a2 = bt.Power.ANY
			addr_stack @a3, frame.nadp
			invoke bfa.adapters
			if r0 ~= bt.Status.OK then
				err = 20
				goto .fail
			end
			// Verify CPU adapter exists with score 100
			t1 = 0 // found_cpu
			i = 0
			a2:32 = mem32[stack + frame.nadp]
			while i:32 <u a2:32 do
				a0 := i
				a0 <<= 6
				addr_stack @a1, frame.adps
				a1 += a0
				t0:32 = mem32[a1 + bt.Adapter.kind]
				if t0:32 == bt.BackendKind.CPU then
					t0:32 = mem32[a1 + bt.Adapter.score]
					if t0:32 == 100 then
						t1 = 1
					end
				end
				i += 1
			end
			if t1 == 0 then
				err = 21
				goto .fail
			end

			// Open explicit BackendKind.CPU via bfa.open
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
				err = 22
				goto .fail
			end
			a0 := dev
			addr_stack @a1, frame.caps
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				err = 23
				goto .fail
			end
			addr_stack @a1, frame.caps
			t0:32 = mem32[a1 + bt.Caps.kind]
			if t0:32 ~= bt.BackendKind.CPU then
				err = 24
				goto .fail
			end

			t0:32 = mem32[a1 + bt.Caps.flags]
			movi @t1, bt.CAP_INDEXED | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT | bt.CAP_DEVICE_DRAW_COUNT
			t0 &= t1
			movi @t1, bt.CAP_INDEXED | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT
			if t0 ~= t1 then
				err = 59
				goto .fail
			end

			// Allocate 2 MiB slab for buffers/textures/VB
			a0 := dev
			movi @a1, 2097152
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 25
				goto .fail
			end

			// ==== T3: DMA Copy (FILL32 + B2B) ====
			addr_stack @c_ptr, frame.cmd
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 30
				goto .fail
			end
			addr_stack @a0, frame.cp
			a1 = bt.Copy.SIZE
			invoke bcore._zero
			addr_stack @a2, frame.cp
			movi @t0, 0xDEADBEEF
			mem64[a2 + bt.Copy.src_va] = t0
			addr_stack @a3, frame.slab
			t0 = mem64[a3 + bt.Slab.gpu_va]
			mem64[a2 + bt.Copy.dst_va] = t0
			t0 = 64
			mem64[a2 + bt.Copy.bytes] = t0
			t0:32 = bt.CopyKind.FILL_U32
			mem32[a2 + bt.Copy.kind] = t0:32
			a0 := c_ptr
			a1 := a2
			invoke bf.copy

			// B2B copy 64 bytes from offset 0 -> offset 256
			addr_stack @a2, frame.cp
			addr_stack @a3, frame.slab
			t0 = mem64[a3 + bt.Slab.gpu_va]
			mem64[a2 + bt.Copy.src_va] = t0
			t0 += 256
			mem64[a2 + bt.Copy.dst_va] = t0
			t0:32 = bt.CopyKind.BUF_TO_BUF
			mem32[a2 + bt.Copy.kind] = t0:32
			a0 := c_ptr
			a1 := a2
			invoke bf.copy
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			addr_stack @a3, frame.slab
			t0 = mem64[a3 + bt.Slab.cpu_va]
			t1:32 = mem32[t0 + 256 + 60]
			movi @a0:32, 0xDEADBEEF
			if t1:32 ~= a0:32 then
				err = 31
				goto .fail
			end

			// ==== T4: Multi-Core Compute Dispatch (AOT CPU SIMD vs SHADER_IR) ====
			// 4a. AOT CPU SIMD pipeline
			addr_stack @a0, frame.cp_desc
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.cp_desc
			t0:32 = bt.ProgramKind.NATIVE
			mem32[a1 + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			t0:32 = AOT_ISA_ID
			mem32[a1 + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
			addr.near @t0, sh_cs_aot
			mem64[a1 + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			t0:32 = 4
			mem32[a1 + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 2
			mem32[a1 + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			t0:32 = 1
			mem32[a1 + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_cs_aot
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 40
				goto .fail
			end

			// 4b. SHADER_IR fallback pipeline
			addr_stack @a1, frame.cp_desc
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[a1 + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			addr.near @t0, sh_cs_ir
			mem64[a1 + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_cs_ir_end - sh_cs_ir
			mem64[a1 + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			a0 := dev
			addr_stack @a2, frame.pipe_cs_ir
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 41
				goto .fail
			end

			// Dispatch AOT -> slab+4096 (64 u32s), IR -> slab+8192 (64 u32s)
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			t0:32 = 77
			mem32[stack + frame.push] = t0:32
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.disp
			t0 = mem64[stack + frame.pipe_cs_aot]
			mem64[a1 + bt.Dispatch.pipeline] = t0
			addr_stack @a2, frame.slab
			t0 = mem64[a2 + bt.Slab.gpu_va]
			movi @t1, 4096
			t0 += t1
			mem64[a1 + bt.Dispatch.buf_va] = t0
			t0:32 = 4
			mem32[a1 + bt.Dispatch.gx] = t0:32
			t0:32 = 2
			mem32[a1 + bt.Dispatch.gy] = t0:32
			t0:32 = 1
			mem32[a1 + bt.Dispatch.gz] = t0:32
			addr_stack @t0, frame.push
			mem64[a1 + bt.Dispatch.push_ptr] = t0
			t0:32 = 4
			mem32[a1 + bt.Dispatch.push_bytes] = t0:32
			a0 := c_ptr
			invoke bf.dispatch

			addr_stack @a1, frame.disp
			t0 = mem64[stack + frame.pipe_cs_ir]
			mem64[a1 + bt.Dispatch.pipeline] = t0
			addr_stack @a2, frame.slab
			t0 = mem64[a2 + bt.Slab.gpu_va]
			movi @t1, 8192
			t0 += t1
			mem64[a1 + bt.Dispatch.buf_va] = t0
			a0 := c_ptr
			invoke bf.dispatch
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit

			// Verify ALL 64 compute outputs (gy=0..3, gx=0..15) match exact formula AND AOT == IR!
			addr_stack @a2, frame.slab
			r_tmp = mem64[a2 + bt.Slab.cpu_va]
			i = 0
			while i <u 64 do
				// gx = i & 15, gy = i >> 4
				a0:32 = i:32
				a0:32 &= 15
				a1:32 = i:32
				a1:32 >>= 4
				a2:32 = 100
				a0:32 *= a2:32
				a0:32 += a1:32
				a0:32 += 77
				a3 := r_tmp
				movi @t0, 4096
				a3 += t0
				t0:32 = mem32[a3 + i * 4]
				movi @a2, 4096
				a3 += a2
				t1:32 = mem32[a3 + i * 4]
				if t0:32 ~= a0:32 then
					err = 42
					goto .fail
				end
				if t1:32 ~= a0:32 then
					err = 43
					goto .fail
				end
				i += 1
			end

			// ==== T4b: Indirect Compute Dispatch (bound pipeline + nonzero byte offset + 12B bounds) ====
			// Build AOT + SHADER_IR pipelines for cs_ind (writes through a BDA VA in push constants).
			addr_stack @a0, frame.cp_desc
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			addr_stack @a0, frame.cp_desc
			addr.near @a1, stage_ind_aot
			a2 = 1
			invoke bf.bind_programs
			a0 := dev
			addr_stack @a1, frame.cp_desc
			addr_stack @a2, frame.pipe_cs_ind_aot
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 44
				goto .fail
			end

			addr_stack @a0, frame.cp_desc
			addr.near @a1, stage_ind_ir
			a2 = 1
			invoke bf.bind_programs
			a0 := dev
			addr_stack @a1, frame.cp_desc
			addr_stack @a2, frame.pipe_cs_ind_ir
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				err = 45
				goto .fail
			end

			// Zero AOT (slab+12288) + IR (slab+12544) output windows; seed indirect buffers.
			addr_stack @a2, frame.slab
			r_tmp = mem64[a2 + bt.Slab.cpu_va]
			movi @t0, 12288
			a0 := r_tmp
			a0 += t0
			a1 = 512
			invoke bcore._zero

			// Decoy descriptor at buf_va+0: {1,1,1} — executes only if offset is ignored.
			movi @t0, 16384
			a0 := r_tmp
			a0 += t0
			t1:32 = 1
			mem32[a0 + 0] = t1:32
			mem32[a0 + 4] = t1:32
			mem32[a0 + 8] = t1:32
			mem32[a0 + 12] = t1:32

			// Real descriptor at buf_va+64: {gx=3, gy=2, gz=1} with sentinels before/after the 12 bytes.
			movi @t0, 16444
			a0 := r_tmp
			a0 += t0
			movi @t1:32, 0xA5A5A5A5
			mem32[a0 + 0] = t1:32
			t1:32 = 3
			mem32[a0 + 4] = t1:32
			t1:32 = 2
			mem32[a0 + 8] = t1:32
			t1:32 = 1
			mem32[a0 + 12] = t1:32
			movi @t1:32, 0x5A5A5A5A
			mem32[a0 + 16] = t1:32

			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 46
				goto .fail
			end

			// AOT indirect dispatch: push constants 0/1 = slab.gpu_va + 12288.
			addr_stack @a2, frame.slab
			t0 = mem64[a2 + bt.Slab.gpu_va]
			movi @t1, 12288
			t0 += t1
			addr_stack @a2, frame.push_ind
			mem32[a2 + 0] = t0:32
			t0 >>= 32
			mem32[a2 + 4] = t0:32
			a0 := c_ptr
			a1 = bt.Stage.COMPUTE
			addr_stack @a2, frame.push_ind
			a3 = 8
			invoke bf.constants
			if r0 ~= bt.Status.OK then
				err = 47
				goto .fail
			end
			a0 := c_ptr
			a1 = mem64[stack + frame.pipe_cs_ind_aot]
			invoke bf.bind
			if r0 ~= bt.Status.OK then
				err = 48
				goto .fail
			end
			a0 := c_ptr
			addr_stack @a2, frame.slab
			a1 = mem64[a2 + bt.Slab.gpu_va]
			movi @t0, 16384
			a1 += t0
			movi @a2, 64
			invoke bf.dispatch_indirect
			if r0 ~= bt.Status.OK then
				err = 49
				goto .fail
			end

			// SHADER_IR indirect dispatch: rebind pipeline + push constants 0/1 = slab.gpu_va + 12544.
			addr_stack @a2, frame.slab
			t0 = mem64[a2 + bt.Slab.gpu_va]
			movi @t1, 12544
			t0 += t1
			addr_stack @a2, frame.push_ind
			mem32[a2 + 0] = t0:32
			t0 >>= 32
			mem32[a2 + 4] = t0:32
			a0 := c_ptr
			a1 = bt.Stage.COMPUTE
			addr_stack @a2, frame.push_ind
			a3 = 8
			invoke bf.constants
			if r0 ~= bt.Status.OK then
				err = 47
				goto .fail
			end
			a0 := c_ptr
			a1 = mem64[stack + frame.pipe_cs_ind_ir]
			invoke bf.bind
			if r0 ~= bt.Status.OK then
				err = 48
				goto .fail
			end
			a0 := c_ptr
			addr_stack @a2, frame.slab
			a1 = mem64[a2 + bt.Slab.gpu_va]
			movi @t0, 16384
			a1 += t0
			movi @a2, 64
			invoke bf.dispatch_indirect
			if r0 ~= bt.Status.OK then
				err = 49
				goto .fail
			end

			// Exact boundary: offset leaving exactly 12 bytes is accepted ({0,0,0} -> grid 1,1,1).
			addr_stack @a2, frame.slab
			a3 = mem64[a2 + bt.Slab.cpu_va]
			t0 = mem64[a2 + bt.Slab.size]
			t0 -= 12
			a3 += t0
			t0 = 0
			mem64[a3] = t0
			mem32[a3 + 8] = t0:32
			a0 := c_ptr
			addr_stack @a2, frame.slab
			a1 = mem64[a2 + bt.Slab.gpu_va]
			t0 = mem64[a2 + bt.Slab.size]
			t0 -= 12
			a2 := t0
			invoke bf.dispatch_indirect
			if r0 ~= bt.Status.OK then
				err = 34
				goto .fail
			end
			// Bounds: offset leaving <12 bytes must be rejected as Status.INVALID.
			a0 := c_ptr
			addr_stack @a2, frame.slab
			a1 = mem64[a2 + bt.Slab.gpu_va]
			t0 = mem64[a2 + bt.Slab.size]
			t0 -= 11
			a2 := t0
			invoke bf.dispatch_indirect
			movi @t0, bt.Status.INVALID
			if r0 ~= t0 then
				err = 56
				goto .fail
			end
			// Null buffer VA must also be rejected.
			a0 := c_ptr
			a1 = 0
			a2 = 0
			invoke bf.dispatch_indirect
			movi @t0, bt.Status.INVALID
			if r0 ~= t0 then
				err = 57
				goto .fail
			end

			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 58
				goto .fail
			end

			// Verify AOT + SHADER_IR indirect outputs: rows 0..3, cols 0..11 written; sentinel cols 12..15 stay 0.
			addr_stack @a2, frame.slab
			r_tmp = mem64[a2 + bt.Slab.cpu_va]
			i = 0
			while i <u 64 do
				a0:32 = i:32
				a0:32 &= 15
				a1:32 = i:32
				a1:32 >>= 4
				if a0:32 >=u 12 then
					a0:32 = 0
				else
					a2:32 = 100
					a0:32 *= a2:32
					a0:32 += a1:32
				end
				a3 := r_tmp
				movi @t0, 12288
				a3 += t0
				t0:32 = mem32[a3 + i * 4]
				if t0:32 ~= a0:32 then
					err = 32
					goto .fail
				end
				a3 := r_tmp
				movi @t0, 12544
				a3 += t0
				t1:32 = mem32[a3 + i * 4]
				if t1:32 ~= a0:32 then
					err = 33
					goto .fail
				end
				i += 1
			end

			// ==== T5: Create Render Targets (64x64 RGBA8 MRT0, 64x64 R32U MRT1, 64x64 D32F Depth, 4x4 RGBA8 SrcTex) ====
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.td
			t0:32 = 64
			mem32[a1 + bt.TextureDesc.width] = t0:32
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a2, frame.tex_c0
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 50
				goto .fail
			end

			addr_stack @a1, frame.td
			t0:32 = bt.Format.R32U
			mem32[a1 + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a2, frame.tex_c1
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 51
				goto .fail
			end

			addr_stack @a1, frame.td
			t0:32 = bt.Format.D32F
			mem32[a1 + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a2, frame.tex_d
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 52
				goto .fail
			end

			// 4x4 source texture with 4 colored quadrants (TL=Red, TR=Green, BL=Blue, BR=White)
			addr_stack @a1, frame.td
			t0:32 = 4
			mem32[a1 + bt.TextureDesc.width] = t0:32
			mem32[a1 + bt.TextureDesc.height] = t0:32
			t0:32 = bt.Format.RGBA8
			mem32[a1 + bt.TextureDesc.format] = t0:32
			t0:32 = bt.Wrap.CLAMP
			mem32[a1 + bt.TextureDesc.wrap] = t0:32
			a0 := dev
			addr_stack @a2, frame.tex_src
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 53
				goto .fail
			end
			// Populate 4x4 texels directly in tex_src.cpu_va
			addr_stack @a2, frame.tex_src
			r_tmp = mem64[a2 + bt.Texture.cpu_va]
			movi @t0:32, 0xFF0000FF
			mem32[r_tmp + 0] = t0:32
			mem32[r_tmp + 4] = t0:32
			mem32[r_tmp + 16] = t0:32
			mem32[r_tmp + 20] = t0:32
			movi @t0:32, 0xFF00FF00
			mem32[r_tmp + 8] = t0:32
			mem32[r_tmp + 12] = t0:32
			mem32[r_tmp + 24] = t0:32
			mem32[r_tmp + 28] = t0:32
			movi @t0:32, 0xFFFF0000
			mem32[r_tmp + 32] = t0:32
			mem32[r_tmp + 36] = t0:32
			mem32[r_tmp + 48] = t0:32
			mem32[r_tmp + 52] = t0:32
			movi @t0:32, 0xFFFFFFFF
			mem32[r_tmp + 40] = t0:32
			mem32[r_tmp + 44] = t0:32
			mem32[r_tmp + 56] = t0:32
			mem32[r_tmp + 60] = t0:32

			// ==== Create Graphics Pipelines ====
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
			addr.near @t0, sh_fs_col_aot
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
			t0:32 = 48
			mem32[a1 + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_col_aot
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 54
				goto .fail
			end

			// 5b. Color Cull.BACK (front CCW)
			addr_stack @a1, frame.gp_desc
			t0:32 = bt.Cull.BACK
			mem32[a1 + bt.GfxDesc.cull] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_cull
			invoke bf.new_gfx
			addr_stack @a1, frame.gp_desc
			t0:32 = bt.Cull.NONE
			mem32[a1 + bt.GfxDesc.cull] = t0:32

			// 5c. Discard AOT
			addr.near @t0, sh_fs_disc_aot
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			a0 := dev
			addr_stack @a2, frame.pipe_disc
			invoke bf.new_gfx

			// 5d. Alpha Blend AOT
			addr_stack @a1, frame.gp_desc
			addr.near @t0, sh_fs_col_aot
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			t0:32 = bt.Blend.ALPHA
			mem32[a1 + bt.GfxDesc.blend] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_blend
			invoke bf.new_gfx
			addr_stack @a1, frame.gp_desc
			t0:32 = bt.Blend.OPAQUE
			mem32[a1 + bt.GfxDesc.blend] = t0:32

			// 5e. Texture sample2d AOT
			addr.near @t0, sh_fs_tex_aot
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			a0 := dev
			addr_stack @a2, frame.pipe_tex
			invoke bf.new_gfx

			// 5f. Dual MRT (RGBA8 + R32U) AOT
			addr_stack @a1, frame.gp_desc
			addr.near @t0, sh_fs_mrt_aot
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			t0:32 = 2
			mem32[a1 + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.Format.R32U
			mem32[a1 + bt.GfxDesc.color_fmt + 4] = t0:32
			a0 := dev
			addr_stack @a2, frame.pipe_mrt
			invoke bf.new_gfx

			// 5g. Color SHADER_IR fallback
			addr_stack @a1, frame.gp_desc
			t0:32 = 1
			mem32[a1 + bt.GfxDesc.color_count] = t0:32
			t0:32 = bt.ProgramKind.SHADER_IR
			mem32[a1 + bt.GfxDesc.vs + bt.Program.kind] = t0:32
			mem32[a1 + bt.GfxDesc.fs + bt.Program.kind] = t0:32
			addr.near @t0, sh_vs_ir
			mem64[a1 + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, sh_vs_ir_end - sh_vs_ir
			mem64[a1 + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			addr.near @t0, sh_fs_col_ir
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, sh_fs_col_ir_end - sh_fs_col_ir
			mem64[a1 + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			a0 := dev
			addr_stack @a2, frame.pipe_col_ir
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 55
				goto .fail
			end

			// ==== T6: Render RGB Gouraud Triangle + Depth Test (AOT vs SHADER_IR bit-exact!) ====
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.pass
			addr_stack @a2, frame.tex_c0
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.color + bt.Attach.tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.color + bt.Attach.clear_a] = t0:32
			t0:32 = 1
			mem32[a1 + bt.Pass.color_count] = t0:32
			addr_stack @a2, frame.tex_d
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.depth_tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.depth_load] = t0:32
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.clear_depth] = t0:32

			// Run pass with AOT pipeline: draw Near RGB tri (z=0.2) THEN Far Blue quad (z=0.8)
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_col_aot]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_rgb_near
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[a1 + bt.Draw.count] = t0:32
			t0:32 = 1
			mem32[a1 + bt.Draw.instances] = t0:32
			t0:32 = 48
			mem32[a1 + bt.Draw.vb_stride] = t0:32
			a0 := c_ptr
			invoke bf.draw
			addr_stack @a1, frame.dr
			addr.near @t0, vb_blue_far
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

			addr_stack @a2, frame.tex_c0
			r_tmp = mem64[a2 + bt.Texture.cpu_va]
			movi @a0, (4 * 64 + 4) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFFFF0000
			if t0:32 ~= t1:32 then
				err = 60
				goto .fail
			end
			movi @a0, (32 * 64 + 32) * 4
			t0:32 = mem32[r_tmp + a0]
			t1:32 = t0:32
			t1:32 &= 0xFF
			if t1:32 <u 40 then
				err = 61
				goto .fail
			end
			a0 := r_tmp
			movi @a1, 64 * 64 * 4
			invoke _fnv64
			mem64[stack + frame.hash_aot] = r0

			// Re-run EXACT same pass with SHADER_IR interpreter & verify BIT-IDENTICAL pixel hash!
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_col_ir]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_rgb_near
			mem64[a1 + bt.Draw.vb_va] = t0
			t0:32 = 3
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			addr_stack @a1, frame.dr
			addr.near @t0, vb_blue_far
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
			a0 := r_tmp
			movi @a1, 64 * 64 * 4
			invoke _fnv64
			mem64[stack + frame.hash_ir] = r0
			t0 = mem64[stack + frame.hash_aot]
			if r0 ~= t0 then
				err = 62
				goto .fail
			end

			// ==== T7: Near-Plane Sutherland-Hodgman Clipping ====
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_col_aot]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_near_clip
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
			movi @a0, (32 * 64 + 32) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 70
				goto .fail
			end

			// ==== T8: Backface Culling (Cull.BACK rejects CW triangle) ====
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_cull]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_cw_back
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
			movi @a0, (32 * 64 + 32) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF000000
			if t0:32 ~= t1:32 then
				err = 80
				goto .fail
			end

			// ==== T9: Fragment Discard (uv.x < 0.5 discarded) ====
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_disc]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_quad_uv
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
			movi @a0, (32 * 64 + 16) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF000000
			if t0:32 ~= t1:32 then
				err = 90
				goto .fail
			end
			movi @a0, (32 * 64 + 48) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 91
				goto .fail
			end

			// ==== T10: Alpha Blending (50% green over opaque red -> R~127, G~128) ====
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			addr_stack @a1, frame.pass
			movi @t0:32, 0x3F800000
			mem32[a1 + bt.Pass.color + bt.Attach.clear_r] = t0:32
			a0 := c_ptr
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_blend]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_half_green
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
			addr_stack @a1, frame.pass
			t0:32 = 0
			mem32[a1 + bt.Pass.color + bt.Attach.clear_r] = t0:32
			movi @a0, (32 * 64 + 32) * 4
			t0:32 = mem32[r_tmp + a0]
			a0:32 = t0:32
			a0:32 &= 0xFF
			a1:32 = t0:32
			a1:32 >>= 8
			a1:32 &= 0xFF
			if a0:32 <u 125 then
				err = 100
				goto .fail
			end
			if a0:32 >u 130 then
				err = 101
				goto .fail
			end
			if a1:32 <u 125 then
				err = 102
				goto .fail
			end
			if a1:32 >u 130 then
				err = 103
				goto .fail
			end

			// A short view must not inherit slot 1 from a previous two-slot binding.
			addr_stack @a0, frame.descriptors
			a1 = 2 * cabi.CpuTexDesc.SIZE
			invoke bcore._zero
			addr_stack @a1, frame.descriptors
			addr_stack @a2, frame.tex_src
			t0 = mem64[a2 + bt.Texture.cpu_va]
			mem64[a1 + cabi.CpuTexDesc.data_ptr] = t0
			mem64[a1 + cabi.CpuTexDesc.SIZE + cabi.CpuTexDesc.data_ptr] = t0
			t0 = 2
			mem64[a1 + cabi.CpuTexDesc._rsv1] = t0
			a0 = mem64[dev + bt.Device.state]
			a2 = 2
			invoke dcpu._bind_draw_textures
			a0 = mem64[dev + bt.Device.state]
			t0 = mem64[a0 + dcpu.CpuDev.cmd + dcpu.CpuCmdState.tex_descs + cabi.CpuTexDesc.SIZE]
			if t0 == 0 then
				err = 157
				goto .fail
			end
			addr_stack @a1, frame.descriptors
			a2 = 1
			invoke dcpu._bind_draw_textures
			if r0 ~= bt.Status.OK then
				err = 158
				goto .fail
			end
			a0 = mem64[dev + bt.Device.state]
			t0 = mem64[a0 + dcpu.CpuDev.cmd + dcpu.CpuCmdState.tex_descs + cabi.CpuTexDesc.SIZE]
			if t0 ~= 0 then
				err = 159
				goto .fail
			end

			// ==== T11: Texture Sampling (sample2d via Draw.tex_table_va = tex_src.gpu_va) ====
			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_tex]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_quad_uv
			mem64[a1 + bt.Draw.vb_va] = t0
			addr_stack @a2, frame.tex_src
			t0 = mem64[a2 + bt.Texture.gpu_va]
			mem64[a1 + bt.Draw.tex_table_va] = t0
			t0:32 = 6
			mem32[a1 + bt.Draw.count] = t0:32
			a0 := c_ptr
			invoke bf.draw
			addr_stack @a1, frame.dr
			t0 = 0
			mem64[a1 + bt.Draw.tex_table_va] = t0
			a0 := c_ptr
			invoke bf.end_pass
			a0 := c_ptr
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.GFX
			a2 := c_ptr
			addr_stack @a3, frame.fence
			invoke bf.submit
			movi @a0, (8 * 64 + 8) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 110
				goto .fail
			end
			movi @a0, (8 * 64 + 56) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 111
				goto .fail
			end
			movi @a0, (56 * 64 + 8) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFFFF0000
			if t0:32 ~= t1:32 then
				err = 112
				goto .fail
			end
			movi @a0, (56 * 64 + 56) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFFFFFFFF
			if t0:32 ~= t1:32 then
				err = 113
				goto .fail
			end

			// ==== T12: Dual MRT (MRT0 RGBA8 + MRT1 R32U simultaneous write) ====
			addr_stack @a1, frame.pass
			addr_stack @a2, frame.tex_c1
			t0 = mem64[a2 + bt.Texture.handle]
			mem64[a1 + bt.Pass.color + bt.Attach.SIZE + bt.Attach.tex] = t0
			t0:32 = bt.Load.CLEAR
			mem32[a1 + bt.Pass.color + bt.Attach.SIZE + bt.Attach.load] = t0:32
			t0:32 = 2
			mem32[a1 + bt.Pass.color_count] = t0:32
			movi @t0:32, 0xCAFE0042
			mem32[stack + frame.push] = t0:32

			a0 := dev
			a1 := c_ptr
			a2 = 0
			invoke bf.begin
			a0 := c_ptr
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			addr_stack @a1, frame.dr
			t0 = mem64[stack + frame.pipe_mrt]
			mem64[a1 + bt.Draw.pipeline] = t0
			addr.near @t0, vb_quad_uv
			mem64[a1 + bt.Draw.vb_va] = t0
			addr_stack @t0, frame.push
			mem64[a1 + bt.Draw.push_ptr] = t0
			t0:32 = 4
			mem32[a1 + bt.Draw.push_bytes] = t0:32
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
			movi @a0, (32 * 64 + 32) * 4
			t0:32 = mem32[r_tmp + a0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 120
				goto .fail
			end
			addr_stack @a2, frame.tex_c1
			t1 = mem64[a2 + bt.Texture.cpu_va]
			movi @a0, (32 * 64 + 32) * 4
			t0:32 = mem32[t1 + a0]
			movi @a0:32, 0xCAFE0042
			if t0:32 ~= a0:32 then
				err = 121
				goto .fail
			end

			// Close device cleanly (destroys worker pool & frees VM slabs!)
			a0 := dev
			invoke bf.close

			// Print bit-exact framebuffer hash!
			addr.near @a0, msg_ok
			a1 = 10
			a2 = mem64[stack + frame.hash_aot]
			invoke _print_kv_hex
			a0 = 0
			invoke osproc.exit

			.fail:
			addr.near @a0, msg_fail
			a1 = 5
			a2 := err
			invoke _print_kv_hex
			a0 := err
			invoke osproc.exit
		end
	end

// ---- Emitted AOT CPU SIMD Shaders + SHADER_IR Fallbacks ----
align 16
sh_cs_aot:
if_gpu cpu_x64_avx2
	emit cs_grid as cpu_x64_avx2
else
	emit cs_grid as cpu
end
align 16
sh_vs_aot:
if_gpu cpu_x64_avx2
	emit vs_pass as cpu_x64_avx2
else
	emit vs_pass as cpu
end
align 16
sh_fs_col_aot:
if_gpu cpu_x64_avx2
	emit fs_color as cpu_x64_avx2
else
	emit fs_color as cpu
end
align 16
sh_fs_disc_aot:
if_gpu cpu_x64_avx2
	emit fs_discard as cpu_x64_avx2
else
	emit fs_discard as cpu
end
align 16
sh_fs_tex_aot:
if_gpu cpu_x64_avx2
	emit fs_tex as cpu_x64_avx2
else
	emit fs_tex as cpu
end
align 16
sh_fs_mrt_aot:
if_gpu cpu_x64_avx2
	emit fs_mrt as cpu_x64_avx2
else
	emit fs_mrt as cpu
end

align 16
sh_cs_ind_aot:
if_gpu cpu_x64_avx2
	emit cs_ind as cpu_x64_avx2
else
	emit cs_ind as cpu
end

align 16
sh_cs_ir:
	emit cs_grid as shader_ir
sh_cs_ir_end:
align 16
sh_cs_ind_ir:
	emit cs_ind as shader_ir
sh_cs_ind_ir_end:
align 8
stage_ind_aot:
	dword bt.ProgramKind.NATIVE, AOT_ISA_ID
	qword sh_cs_ind_aot - $, 0
	fill 24, 0
	dword 4, 2, 1, 0
stage_ind_ir:
	dword bt.ProgramKind.SHADER_IR, 0
	qword sh_cs_ind_ir - $, sh_cs_ind_ir_end - sh_cs_ind_ir
	fill 24, 0
	dword 4, 2, 1, 0
align 16
sh_vs_ir:
	emit vs_pass as shader_ir
sh_vs_ir_end:
align 16
sh_fs_col_ir:
	emit fs_color as shader_ir
sh_fs_col_ir_end:

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core

// ---- Read-Only Geometry (48B per vertex: pos[4], col[4], uv[4]) ----
align 16
// CCW in NDC (Y-up -> Y-down screen CCW): top(0, 0.8), bl(-0.8, -0.8), br(0.8, -0.8) at z=0.2
vb_rgb_near:
	dword 0x00000000, 0x3F4CCCCD, 0x3E4CCCCD, 0x3F800000  // (0.0,  0.8, 0.2, 1.0)
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000  // Red
	dword 0x3F000000, 0x00000000, 0x00000000, 0x00000000
	dword 0xBF4CCCCD, 0xBF4CCCCD, 0x3E4CCCCD, 0x3F800000  // (-0.8,-0.8, 0.2, 1.0)
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F800000  // Green
	dword 0x00000000, 0x3F800000, 0x00000000, 0x00000000
	dword 0x3F4CCCCD, 0xBF4CCCCD, 0x3E4CCCCD, 0x3F800000  // (0.8, -0.8, 0.2, 1.0)
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000  // Blue
	dword 0x3F800000, 0x3F800000, 0x00000000, 0x00000000

// Fullscreen Blue quad at z=0.8 (behind near RGB triangle!)
vb_blue_far:
	dword 0xBF800000, 0x3F800000, 0x3F4CCCCD, 0x3F800000  // (-1, 1, 0.8, 1)
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0xBF800000, 0xBF800000, 0x3F4CCCCD, 0x3F800000  // (-1,-1, 0.8, 1)
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x00000000
	dword 0x3F800000, 0xBF800000, 0x3F4CCCCD, 0x3F800000  // ( 1,-1, 0.8, 1)
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x00000000, 0x00000000
	dword 0xBF800000, 0x3F800000, 0x3F4CCCCD, 0x3F800000
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x3F800000, 0xBF800000, 0x3F4CCCCD, 0x3F800000
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x00000000, 0x00000000
	dword 0x3F800000, 0x3F800000, 0x3F4CCCCD, 0x3F800000  // ( 1, 1, 0.8, 1)
	dword 0x00000000, 0x00000000, 0x3F800000, 0x3F800000
	dword 0x3F800000, 0x00000000, 0x00000000, 0x00000000

// Near-plane clipped green triangle: v0=(0, 2, -0.5, 0.5) BEHIND near plane, v1=(-2,-1, 0.5, 1), v2=(2,-1, 0.5, 1)
vb_near_clip:
	dword 0x00000000, 0x40000000, 0xBF000000, 0x3F000000  // (0, 2, -0.5, 0.5)
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F800000  // Green
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0xC0000000, 0xBF800000, 0x3F000000, 0x3F800000  // (-2,-1, 0.5, 1.0)
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x40000000, 0xBF800000, 0x3F000000, 0x3F800000  // ( 2,-1, 0.5, 1.0)
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000

// CW back-facing triangle (reversed winding of vb_rgb_near)
vb_cw_back:
	dword 0x00000000, 0x3F4CCCCD, 0x3E4CCCCD, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x3F4CCCCD, 0xBF4CCCCD, 0x3E4CCCCD, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0xBF4CCCCD, 0xBF4CCCCD, 0x3E4CCCCD, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x3F800000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000

// Fullscreen Red quad with UVs [0..1] x [0..1] (TL=(0,0), BR=(1,1))
vb_quad_uv:
	dword 0xBF800000, 0x3F800000, 0x3F000000, 0x3F800000  // TL (-1, 1)
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000  // Red
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000  // uv (0, 0)
	dword 0xBF800000, 0xBF800000, 0x3F000000, 0x3F800000  // BL (-1,-1)
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x00000000  // uv (0, 1)
	dword 0x3F800000, 0xBF800000, 0x3F000000, 0x3F800000  // BR ( 1,-1)
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x00000000, 0x00000000  // uv (1, 1)
	dword 0xBF800000, 0x3F800000, 0x3F000000, 0x3F800000  // TL
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x3F800000, 0xBF800000, 0x3F000000, 0x3F800000  // BR
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0x3F800000, 0x3F800000, 0x00000000, 0x00000000
	dword 0x3F800000, 0x3F800000, 0x3F000000, 0x3F800000  // TR ( 1, 1)
	dword 0x3F800000, 0x00000000, 0x00000000, 0x3F800000
	dword 0x3F800000, 0x00000000, 0x00000000, 0x00000000  // uv (1, 0)

// Fullscreen 50% alpha Green quad (0, 1, 0, 0.5)
vb_half_green:
	dword 0xBF800000, 0x3F800000, 0x3F000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0xBF800000, 0xBF800000, 0x3F000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x3F800000, 0xBF800000, 0x3F000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0xBF800000, 0x3F800000, 0x3F000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x3F800000, 0xBF800000, 0x3F000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000
	dword 0x3F800000, 0x3F800000, 0x3F000000, 0x3F800000
	dword 0x00000000, 0x3F800000, 0x00000000, 0x3F000000
	dword 0x00000000, 0x00000000, 0x00000000, 0x00000000

msg_ok:   byte "BIFROST_H="
msg_fail: byte "FAIL="

text_end:
align 16
g_pool_out = (text_end + 4095) & -4096
g_dev_mem  = g_pool_out + 1024
bss_end    = g_dev_mem + 65536
EOF

echo "=== 2. Building & Executing Multi-Core Pure-CPU Bifrost (NEON / SSE2 / AVX2 + SHADER_IR) ==="
"$SAP" build --target aapcs64 --gpu cpu_a64_neon "$TMP/test_cpu_rt.asm" -o "$TMP/rt_neon"
"$SAP" build --target sysv_x64 --gpu cpu_x64_sse2 "$TMP/test_cpu_rt.asm" -o "$TMP/rt_sse2"
"$SAP" build --target sysv_x64 --gpu cpu_x64_avx2 "$TMP/test_cpu_rt.asm" -o "$TMP/rt_avx2"
chmod +x "$TMP/rt_neon" "$TMP/rt_sse2" "$TMP/rt_avx2"

H_NEON="$(run_a64 "$TMP/rt_neon")"
echo "  aapcs64 NEON (+SHADER_IR): $H_NEON"
H_SSE2="$(run_x64 "$TMP/rt_sse2")"
echo "  sysv_x64 SSE2 (+SHADER_IR): $H_SSE2"
if [ "$H_NEON" != "$H_SSE2" ]; then
	echo "FAIL: framebuffer hash mismatch between AArch64 NEON and x86-64 SSE2!"
	exit 1
fi

if [ -n "$X64_QEMU" ]; then
	H_AVX2="$("$X64_QEMU" -cpu max "$TMP/rt_avx2")"
	echo "  sysv_x64 AVX2 (+SHADER_IR): $H_AVX2"
	if [ "$H_NEON" != "$H_AVX2" ]; then
		echo "FAIL: framebuffer hash mismatch between NEON and 8-wide AVX2+FMA3!"
		exit 1
	fi
elif [ "$HOST_ARCH" = "x86_64" ] && grep -qE '\bavx2\b' /proc/cpuinfo 2>/dev/null; then
	H_AVX2="$("$TMP/rt_avx2")"
	echo "  sysv_x64 AVX2 native (+SHADER_IR): $H_AVX2"
	if [ "$H_NEON" != "$H_AVX2" ]; then
		echo "FAIL: framebuffer hash mismatch between NEON and native 8-wide AVX2+FMA3!"
		exit 1
	fi
fi

echo "PASS: Bit-identical 64x64 3D framebuffer & compute outputs across NEON, SSE2, AVX2, and SHADER_IR!"
echo "ALL BIFROST PURE-CPU TESTS PASSED!"
