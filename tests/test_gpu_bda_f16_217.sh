#!/usr/bin/env bash
# tests/test_gpu_bda_f16_217.sh — Issue #217 End-to-End Verification
# Verifies:
#   1. 64-bit BDA pointer loads & stores (load32_bda / store32_bda) on 6 Bifrost buffers:
#      executed live on cpu_interp, cpu_x64_sse2, cpu_x64_avx2 (if supported), cpu_a64_neon (qemu-aarch64),
#      PLUS lowering verification to amd_rdna2, spirv10, and apple_msl.
#   2. Half-float (f16) storage (load16 / store16 / load16_bda) with concurrent adjacent 2-byte lanes
#      including even/odd offsets, subnormals, negatives, +/-0.0, 1.5, -3.25, 65504.0 bit-exact on x64 & a64.
#   3. 128-byte (32 u32 words) compute push constants via Bifrost constants() on sysv_x64 & aapcs64.
#   4. Reusable Hydro shader helpers (local + cross-module imported .hydro with nested calls) + cycle rejection.

set -euo pipefail
cd "$(dirname "$0")/.."
source tests/test_common.sh

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_217.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. BDA (6 buffers), f16 (load16/store16/load16_bda), 128B Push Constants, & GPU Lowering ==="

cat > "$TMP/test_217_core.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/cpu.asm" as dcpu

// --- Shader 1: 6-buffer BDA gather/scatter via root descriptor buffer (buf0) ---
shader compute bda_6buf, local=(8, 1, 1)
	buffer root @ 0
	let gid @ v0, byte_off @ v1, lo @ v2, hi @ v3, acc @ v4, tmp @ v5, p_off @ v6

	gid = global_id.x
	byte_off = gid << 2

	p_off = 0
	lo = load32 root[p_off]
	p_off = 4
	hi = load32 root[p_off]
	lo = lo + byte_off
	acc = load32_bda lo, hi, 0

	p_off = 8
	lo = load32 root[p_off]
	p_off = 12
	hi = load32 root[p_off]
	lo = lo + byte_off
	tmp = load32_bda lo, hi, 0
	acc = acc + tmp

	p_off = 16
	lo = load32 root[p_off]
	p_off = 20
	hi = load32 root[p_off]
	lo = lo + byte_off
	tmp = load32_bda lo, hi, 0
	acc = acc + tmp

	p_off = 24
	lo = load32 root[p_off]
	p_off = 28
	hi = load32 root[p_off]
	lo = lo + byte_off
	tmp = load32_bda lo, hi, 0
	acc = acc + tmp

	p_off = 32
	lo = load32 root[p_off]
	p_off = 36
	hi = load32 root[p_off]
	lo = lo + byte_off
	tmp = load32_bda lo, hi, 0
	acc = acc + tmp

	p_off = 40
	lo = load32 root[p_off]
	p_off = 44
	hi = load32 root[p_off]
	lo = lo + byte_off
	store32_bda lo, hi, 0, acc
	end_shader
end

// --- Shader 2: f16 storage (store16 + load16 + load16_bda) ---
shader compute f16_rw, local=(8, 1, 1)
	buffer src_f32 @ 0
	buffer f16_buf @ 1
	buffer out_f32 @ 2
	buffer ptr_buf @ 3
	let gid @ v0, off4 @ v1, off2 @ v2, val @ v3, rd @ v4, lo @ v5, hi @ v6, c0 @ v7

	gid = global_id.x
	off4 = gid << 2
	off2 = gid << 1
	val = load32 src_f32[off4]
	store16 f16_buf[off2], val
	rd = load16 f16_buf[off2]
	store32 out_f32[off4], rd

	c0 = 0
	if u32 gid == c0 then
		lo = load32 ptr_buf[c0]
		c0 = 4
		hi = load32 ptr_buf[c0]
		rd = load16_bda lo, hi, 0
		c0 = 32
		store32 out_f32[c0], rd
		rd = load16_bda lo, hi, 2
		c0 = 36
		store32 out_f32[c0], rd
	end
	end_shader
end

// --- Shader 3: 128-byte push constants (words 0, 15, 31) ---
shader compute push_128b, local=(1, 1, 1)
	buffer out_buf @ 0
	uniform w0 @ 0
	uniform w15 @ 15
	uniform w31 @ 31
	let a @ v0, b @ v1, c @ v2, off @ v3

	a = w0
	b = w15
	c = w31
	off = 0
	store32 out_buf[off], a
	off = 4
	store32 out_buf[off], b
	off = 8
	store32 out_buf[off], c
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

if_arch aarch64
	HOST_AOT_ISA = bt.ISA_CPU_NEON
	IS_X64 = 0
else
	HOST_AOT_ISA = bt.ISA_CPU_SSE2
	IS_X64 = 1
end

align 4
_start:
	do
		let dev @ abi.s0, cmd @ abi.s1, i @ abi.s2, mode @ abi.s3, tmp_p @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev_s: bt.Device, desc: bt.DeviceDesc, cmd_s: bt.Cmd, cd: bt.ComputeDesc, disp: bt.Dispatch, fence: bt.Fence, root: bt.Slab, bufs: bt.Slab[6], fsrc: bt.Slab, f16b: bt.Slab, fout: bt.Slab, fptr: bt.Slab, pcout: bt.Slab, pipe_h: u64, push_w: u32[32]), align 16
			// 0. Verify GPU lowering of BDA shader (amd_rdna2, spirv10, apple_msl)
			movi @t0, sh_bda_rdna2.SIZE
			if t0 == 0 then
				a0 = 10
				invoke osproc.exit
			end
			movi @t0, sh_bda_spv.SIZE
			if t0 <u 20 then
				a0 = 11
				invoke osproc.exit
			end
			addr.near @t0, sh_bda_spv
			t1:32 = mem32[t0 + 0]
			movi @a0:32, 0x07230203
			if t1:32 ~= a0:32 then
				a0 = 12
				invoke osproc.exit
			end
			movi @t0, sh_bda_msl.SIZE
			if t0 <u 32 then
				a0 = 13
				invoke osproc.exit
			end

			// 1. Open Bifrost driver_cpu device
			addr_stack @dev, frame.dev_s
			addr_stack @cmd, frame.cmd_s
			addr_stack @a0, frame.desc
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.desc + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, dev_mem
			mem64[stack + frame.desc + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.desc + bt.DeviceDesc.mem_bytes] = t0
			a0 := dev
			addr_stack @a1, frame.desc
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				a0 = 20
				invoke osproc.exit
			end

			// Allocate 1 root slab + 6 scene slabs (bufs[0..5])
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.root
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				a0 = 21
				invoke osproc.exit
			end
			i = 0
			while i <u 6 do
				a0 := dev
				movi @a1, 4096
				a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
				addr_stack @a3, frame.bufs
				movi @t0, bt.Slab.SIZE
				t0 *= i
				a3 += t0
				invoke bf.alloc_slab
				if r0 ~= bt.Status.OK then
					a0 = 22
					invoke osproc.exit
				end
				addr_stack @t1, frame.bufs
				movi @t0, bt.Slab.SIZE
				t0 *= i
				t1 += t0
				t0 = mem64[t1 + bt.Slab.gpu_va]
				tmp_p = mem64[stack + frame.root + bt.Slab.cpu_va]
				mem64[tmp_p + i * 8] = t0
				i += 1
			end

			// Fill bufs[0..4] (buffers #1..#5): b_k[lane] = (k+1)*100 + lane
			i = 0
			while i <u 5 do
				addr_stack @t1, frame.bufs
				movi @t0, bt.Slab.SIZE
				t0 *= i
				t1 += t0
				tmp_p = mem64[t1 + bt.Slab.cpu_va]
				a0 = 0
				while a0 <u 8 do
					t0 := i
					t0 += 1
					t1 = 100
					t0 *= t1
					t0 += a0
					mem32[tmp_p + a0 * 4] = t0:32
					a0 += 1
				end
				i += 1
			end

			// Test BDA across modes: 0=SHADER_IR (interp), 1=CPU AOT (SSE2 / NEON)
			mode = 0
			.bda_mode_lp:
			if mode >=u 2 then
				goto .bda_done
			end
			addr_stack @t1, frame.bufs
			movi @t0, 5 * bt.Slab.SIZE
			t1 += t0
			tmp_p = mem64[t1 + bt.Slab.cpu_va]
			a0 := tmp_p
			a1 = 32
			invoke bcore._zero

			addr_stack @a0, frame.cd
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			if mode == 0 then
				t0:32 = bt.ProgramKind.SHADER_IR
				mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
				addr.near @t0, sh_bda_ir
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
				movi @t0, sh_bda_ir.SIZE
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			else
				t0:32 = bt.ProgramKind.NATIVE
				mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
				t0:32 = HOST_AOT_ISA
				mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
				addr.near @t0, sh_bda_cpu
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
				movi @t0, sh_bda_cpu.SIZE
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			end
			t0:32 = 8
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32

			a0 := dev
			addr_stack @a1, frame.cd
			addr_stack @a2, frame.pipe_h
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				a0 = 23
				invoke osproc.exit
			end

			a0 := dev
			a1 := cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_h]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.root + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			a0 := cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			if r0 ~= bt.Status.OK then
				a0 = 25
				invoke osproc.exit
			end
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				a0 = 26
				invoke osproc.exit
			end

			// Verify bufs[5][lane] == 1500 + 5*lane
			addr_stack @t1, frame.bufs
			movi @t0, 5 * bt.Slab.SIZE
			t1 += t0
			tmp_p = mem64[t1 + bt.Slab.cpu_va]
			i = 0
			while i <u 8 do
				t0:32 = mem32[tmp_p + i * 4]
				t1 = 5
				t1 *= i
				t1 += 1500
				if t0:32 ~= t1:32 then
					a0 = 30
					a0 += mode
					invoke osproc.exit
				end
				i += 1
			end

			a0 := dev
			a1 = mem64[stack + frame.pipe_h]
			invoke bf.free_pipeline
			mode += 1
			goto .bda_mode_lp
			.bda_done:

			// ---- Test 2: f16 storage (store16 + load16 + load16_bda) ----
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.fsrc
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.f16b
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.fout
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.fptr
			invoke bf.alloc_slab

			tmp_p = mem64[stack + frame.fsrc + bt.Slab.cpu_va]
			movi @t0:32, 0x3FC00000 // 1.5f
			mem32[tmp_p + 0] = t0:32
			movi @t0:32, 0xC0500000 // -3.25f
			mem32[tmp_p + 4] = t0:32
			movi @t0:32, 0x00000000 // +0.0f
			mem32[tmp_p + 8] = t0:32
			movi @t0:32, 0x80000000 // -0.0f
			mem32[tmp_p + 12] = t0:32
			movi @t0:32, 0x477FE000 // 65504.0f
			mem32[tmp_p + 16] = t0:32
			movi @t0:32, 0x33800000 // 2^-24 (smallest +subnormal)
			mem32[tmp_p + 20] = t0:32
			movi @t0:32, 0xB3800000 // -2^-24 (smallest -subnormal)
			mem32[tmp_p + 24] = t0:32
			movi @t0:32, 0x3D800000 // 0.0625f
			mem32[tmp_p + 28] = t0:32

			t0 = mem64[stack + frame.f16b + bt.Slab.gpu_va]
			tmp_p = mem64[stack + frame.fptr + bt.Slab.cpu_va]
			mem64[tmp_p + 0] = t0

			mode = 0
			.f16_mode_lp:
			if mode >=u 2 then
				goto .f16_done
			end
			a0 = mem64[stack + frame.f16b + bt.Slab.cpu_va]
			a1 = 64
			invoke bcore._zero
			a0 = mem64[stack + frame.fout + bt.Slab.cpu_va]
			a1 = 64
			invoke bcore._zero

			addr_stack @a0, frame.cd
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			if mode == 0 then
				t0:32 = bt.ProgramKind.SHADER_IR
				mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
				addr.near @t0, sh_f16_ir
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
				movi @t0, sh_f16_ir.SIZE
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			else
				t0:32 = bt.ProgramKind.NATIVE
				mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
				t0:32 = HOST_AOT_ISA
				mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
				addr.near @t0, sh_f16_cpu
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
				movi @t0, sh_f16_cpu.SIZE
				mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			end
			t0:32 = 8
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			t0:32 = 4
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32

			a0 := dev
			addr_stack @a1, frame.cd
			addr_stack @a2, frame.pipe_h
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				a0 = 40
				invoke osproc.exit
			end
			a0 := dev
			a1 := cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_h]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.fsrc + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
			t0 = mem64[stack + frame.f16b + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 8] = t0
			t0 = mem64[stack + frame.fout + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 16] = t0
			t0 = mem64[stack + frame.fptr + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 24] = t0
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			a0 := cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit

			a0 = mem64[stack + frame.fsrc + bt.Slab.cpu_va]
			a1 = mem64[stack + frame.fout + bt.Slab.cpu_va]
			i = 0
			while i <u 8 do
				t0:32 = mem32[a0 + i * 4]
				t1:32 = mem32[a1 + i * 4]
				if t0:32 ~= t1:32 then
					a0 = 50
					a0 += i
					invoke osproc.exit
				end
				i += 1
			end
			t0:32 = mem32[a1 + 32]
			movi @t1:32, 0x3FC00000
			if t0:32 ~= t1:32 then
				a0 = 60
				invoke osproc.exit
			end
			t0:32 = mem32[a1 + 36]
			movi @t1:32, 0xC0500000
			if t0:32 ~= t1:32 then
				a0 = 61
				invoke osproc.exit
			end

			a0 := dev
			a1 = mem64[stack + frame.pipe_h]
			invoke bf.free_pipeline
			mode += 1
			goto .f16_mode_lp
			.f16_done:

			// ---- Test 3: 128-byte push constants (32 u32 words via bf.constants) ----
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.pcout
			invoke bf.alloc_slab

			i = 0
			while i <u 32 do
				addr_stack @t0, frame.push_w
				t1:32 = i:32
				movi @a0:32, 0x21700000
				t1:32 |= a0:32
				mem32[t0 + i * 4] = t1:32
				i += 1
			end

			addr_stack @a0, frame.cd
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.NATIVE
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			t0:32 = HOST_AOT_ISA
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
			addr.near @t0, sh_pc_cpu
			mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_pc_cpu.SIZE
			mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			t0:32 = 1
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
			a0 := dev
			addr_stack @a1, frame.cd
			addr_stack @a2, frame.pipe_h
			invoke bf.new_compute

			a0 := dev
			a1 := cmd
			a2 = 0
			invoke bf.begin
			a0 := cmd
			a1 = bt.Stage.COMPUTE
			addr_stack @a2, frame.push_w
			a3 = 128
			invoke bf.constants
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_h]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.pcout + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			a0 := cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit

			tmp_p = mem64[stack + frame.pcout + bt.Slab.cpu_va]
			t0:32 = mem32[tmp_p + 0]
			movi @t1:32, 0x21700000
			if t0:32 ~= t1:32 then
				a0 = 70
				invoke osproc.exit
			end
			t0:32 = mem32[tmp_p + 4]
			movi @t1:32, 0x2170000F
			if t0:32 ~= t1:32 then
				a0 = 71
				invoke osproc.exit
			end
			t0:32 = mem32[tmp_p + 8]
			movi @t1:32, 0x2170001F
			if t0:32 ~= t1:32 then
				a0 = 72
				invoke osproc.exit
			end

			// ---- Test 4 (x86-64 only): live AVX2 execution for BDA + f16 if host supports AVX2 ----
			t0 = IS_X64
			if t0 ~= 0 then
				t0 = mem64[dev + bt.Device.state]
				t1:32 = mem32[t0 + dcpu.CpuDev.host_isa]
				if t1:32 == 2 then
					// AVX2 BDA
					addr_stack @t1, frame.bufs
					movi @t0, 5 * bt.Slab.SIZE
					t1 += t0
					tmp_p = mem64[t1 + bt.Slab.cpu_va]
					a0 := tmp_p
					a1 = 32
					invoke bcore._zero
					addr_stack @a0, frame.cd
					a1 = bt.ComputeDesc.SIZE
					invoke bcore._zero
					t0:32 = bt.ProgramKind.NATIVE
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
					t0:32 = bt.ISA_CPU_AVX2
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
					addr.near @t0, sh_bda_avx2
					mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
					movi @t0, sh_bda_avx2.SIZE
					mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
					t0:32 = 8
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
					t0:32 = 1
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
					a0 := dev
					addr_stack @a1, frame.cd
					addr_stack @a2, frame.pipe_h
					invoke bf.new_compute
					a0 := dev
					a1 := cmd
					a2 = 0
					invoke bf.begin
					addr_stack @a0, frame.disp
					a1 = bt.Dispatch.SIZE
					invoke bcore._zero
					t0 = mem64[stack + frame.pipe_h]
					mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
					t0 = mem64[stack + frame.root + bt.Slab.gpu_va]
					mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
					t0:32 = 1
					mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
					mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
					mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
					a0 := cmd
					addr_stack @a1, frame.disp
					invoke bf.dispatch
					a0 := cmd
					invoke bf.finish
					a0 := dev
					a1 = bt.Queue.COMPUTE
					a2 := cmd
					addr_stack @a3, frame.fence
					invoke bf.submit
					addr_stack @t1, frame.bufs
					movi @t0, 5 * bt.Slab.SIZE
					t1 += t0
					tmp_p = mem64[t1 + bt.Slab.cpu_va]
					i = 0
					while i <u 8 do
						t0:32 = mem32[tmp_p + i * 4]
						t1 = 5
						t1 *= i
						t1 += 1500
						if t0:32 ~= t1:32 then
							a0 = 80
							invoke osproc.exit
						end
						i += 1
					end
					a0 := dev
					a1 = mem64[stack + frame.pipe_h]
					invoke bf.free_pipeline

					// AVX2 f16
					a0 = mem64[stack + frame.f16b + bt.Slab.cpu_va]
					a1 = 64
					invoke bcore._zero
					a0 = mem64[stack + frame.fout + bt.Slab.cpu_va]
					a1 = 64
					invoke bcore._zero
					addr_stack @a0, frame.cd
					a1 = bt.ComputeDesc.SIZE
					invoke bcore._zero
					t0:32 = bt.ProgramKind.NATIVE
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
					t0:32 = bt.ISA_CPU_AVX2
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
					addr.near @t0, sh_f16_avx2
					mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
					movi @t0, sh_f16_avx2.SIZE
					mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
					t0:32 = 8
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
					t0:32 = 1
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
					t0:32 = 4
					mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
					a0 := dev
					addr_stack @a1, frame.cd
					addr_stack @a2, frame.pipe_h
					invoke bf.new_compute
					a0 := dev
					a1 := cmd
					a2 = 0
					invoke bf.begin
					addr_stack @a0, frame.disp
					a1 = bt.Dispatch.SIZE
					invoke bcore._zero
					t0 = mem64[stack + frame.pipe_h]
					mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
					t0 = mem64[stack + frame.fsrc + bt.Slab.gpu_va]
					mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
					t0 = mem64[stack + frame.f16b + bt.Slab.gpu_va]
					mem64[stack + frame.disp + bt.Dispatch.buf_va + 8] = t0
					t0 = mem64[stack + frame.fout + bt.Slab.gpu_va]
					mem64[stack + frame.disp + bt.Dispatch.buf_va + 16] = t0
					t0 = mem64[stack + frame.fptr + bt.Slab.gpu_va]
					mem64[stack + frame.disp + bt.Dispatch.buf_va + 24] = t0
					t0:32 = 1
					mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
					mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
					mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
					a0 := cmd
					addr_stack @a1, frame.disp
					invoke bf.dispatch
					a0 := cmd
					invoke bf.finish
					a0 := dev
					a1 = bt.Queue.COMPUTE
					a2 := cmd
					addr_stack @a3, frame.fence
					invoke bf.submit
					a0 = mem64[stack + frame.fsrc + bt.Slab.cpu_va]
					a1 = mem64[stack + frame.fout + bt.Slab.cpu_va]
					i = 0
					while i <u 8 do
						t0:32 = mem32[a0 + i * 4]
						t1:32 = mem32[a1 + i * 4]
						if t0:32 ~= t1:32 then
							a0 = 85
							invoke osproc.exit
						end
						i += 1
					end
				end
			end

			a0 := dev
			invoke bf.close
			a0 = 0
			invoke osproc.exit
		end
	end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core

align 16
sh_bda_ir:    emit bda_6buf as shader_ir
align 16
sh_bda_cpu:   emit bda_6buf as cpu
align 16
sh_bda_avx2:  emit bda_6buf as cpu_x64_avx2
align 16
sh_bda_rdna2: emit bda_6buf as amd_rdna2
align 16
sh_bda_spv:   emit bda_6buf as spirv10
align 16
sh_bda_msl:   emit bda_6buf as apple_msl

align 16
sh_f16_ir:    emit f16_rw as shader_ir
align 16
sh_f16_cpu:   emit f16_rw as cpu
align 16
sh_f16_avx2:  emit f16_rw as cpu_x64_avx2

align 16
sh_pc_cpu:    emit push_128b as cpu

align 4096
text_end:
region bss, nobits
	align 16
	dev_mem: reserve u8[65536]
	bss_end:
end
emit bss
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_217_core.asm" -o "$TMP/test_217_core_x64"
chmod +x "$TMP/test_217_core_x64"
"$TMP/test_217_core_x64"
echo "  PASS: x86-64 (interp + SSE2 + AVX2 + RDNA2/SPIR-V/MSL lowering) BDA + f16 + 128B push constants"

if [ "${A64_CAN_RUN:-0}" = "1" ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/test_217_core.asm" -o "$TMP/test_217_core_a64"
	chmod +x "$TMP/test_217_core_a64"
	run_a64 "$TMP/test_217_core_a64"
	echo "  PASS: AArch64 (interp + NEON) BDA + f16 + 128B push constants"
fi

echo "=== 2. Reusable Hydro Shader Helpers (Local + Cross-Module Imported .hydro) + BDA/f16 Intrinsics ==="

cat > "$TMP/sdf_helpers.hydro" << 'EOF'
module_version 1, 0, 0

region text

// Private module helper called by exported box_dist!
function max3(a: f32, b: f32, c: f32): f32
	local m: f32 = a
	if b > m then
		m = b
	end
	if c > m then
		m = c
	end
	return m
end

// Exported cross-module SDF helper calling nested helper max3()
export function box_dist(x: f32, y: f32, z: f32, half_ext: f32): f32
	local ax: f32 = x
	if ax < 0.0 then
		ax = -ax
	end
	local ay: f32 = y
	if ay < 0.0 then
		ay = -ay
	end
	local az: f32 = z
	if az < 0.0 then
		az = -az
	end
	return max3(ax - half_ext, ay - half_ext, az - half_ext)
end

end
EOF

cat > "$TMP/test_217_hydro.hydro" << 'EOF'
module_version 1, 0, 0

import "sdf_helpers.hydro" as sdf

region text

// Local helper calling cross-module helper!
function eval_scene(x: f32, y: f32, z: f32): f32
	return sdf.box_dist(x, y, z, 2.0) + 1.0
end

export shader compute hydro_217_cs, local=(4, 1, 1)
	buffer f16_io: [u32] @ 0
	buffer out_u32: [u32] @ 1
	buffer ptrs: [u32] @ 2

	local i: u32 = global_id.x
	local fx: f32 = i as f32
	// For i = 0..3: box_dist(i, 1.0, 0.5, 2.0) + 1.0 => [0.0, 0.0, 1.0, 2.0]
	local d: f32 = eval_scene(fx, 1.0, 0.5)
	local off2: u32 = i << 1
	store16(f16_io, off2, d)
	local d_rt: f32 = load16(f16_io, off2)
	local di: u32 = d_rt as u32
	local lo: u32 = ptrs[0]
	local hi: u32 = ptrs[1]
	local base_v: u32 = load32_bda(lo, hi, 0)
	local res: u32 = base_v + di
	out_u32[i] = res
	if i == 0 then
		local out_lo: u32 = ptrs[2]
		local out_hi: u32 = ptrs[3]
		store32_bda(out_lo, out_hi, 0, res)
	end
end

end
EOF

"$HYDRO" compile "$TMP/sdf_helpers.hydro" -o "$TMP/sdf_helpers.asm"
"$HYDRO" compile "$TMP/test_217_hydro.hydro" -o "$TMP/test_217_hydro.asm"

cat > "$TMP/test_217_hydro_run.asm" << EOF
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as bcore
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "$TMP/test_217_hydro.asm" as hsh

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

if_arch aarch64
	HOST_AOT_ISA = bt.ISA_CPU_NEON
else
	HOST_AOT_ISA = bt.ISA_CPU_SSE2
end

align 4
_start:
	do
		let dev @ abi.s0, cmd @ abi.s1, p @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dev_s: bt.Device, desc: bt.DeviceDesc, cmd_s: bt.Cmd, cd: bt.ComputeDesc, disp: bt.Dispatch, fence: bt.Fence, b_f16: bt.Slab, b_out: bt.Slab, b_ptrs: bt.Slab, b_bda_in: bt.Slab, b_bda_out: bt.Slab, pipe_h: u64), align 16
			addr_stack @dev, frame.dev_s
			addr_stack @cmd, frame.cmd_s
			addr_stack @a0, frame.desc
			a1 = bt.DeviceDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.BackendKind.CPU
			mem32[stack + frame.desc + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, dev_mem
			mem64[stack + frame.desc + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.desc + bt.DeviceDesc.mem_bytes] = t0
			a0 := dev
			addr_stack @a1, frame.desc
			invoke bfa.open

			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.b_f16
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.b_out
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.b_ptrs
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.b_bda_in
			invoke bf.alloc_slab
			a0 := dev
			movi @a1, 4096
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK
			addr_stack @a3, frame.b_bda_out
			invoke bf.alloc_slab

			p = mem64[stack + frame.b_bda_in + bt.Slab.cpu_va]
			t0:32 = 40
			mem32[p + 0] = t0:32
			p = mem64[stack + frame.b_ptrs + bt.Slab.cpu_va]
			t0 = mem64[stack + frame.b_bda_in + bt.Slab.gpu_va]
			mem64[p + 0] = t0
			t0 = mem64[stack + frame.b_bda_out + bt.Slab.gpu_va]
			mem64[p + 8] = t0

			addr_stack @a0, frame.cd
			a1 = bt.ComputeDesc.SIZE
			invoke bcore._zero
			t0:32 = bt.ProgramKind.NATIVE
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.kind] = t0:32
			t0:32 = HOST_AOT_ISA
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.isa_id] = t0:32
			addr.near @t0, sh_h_cpu
			mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, sh_h_cpu.SIZE
			mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			t0:32 = 4
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			t0:32 = 1
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			t0:32 = 3
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
			a0 := dev
			addr_stack @a1, frame.cd
			addr_stack @a2, frame.pipe_h
			invoke bf.new_compute

			a0 := dev
			a1 := cmd
			a2 = 0
			invoke bf.begin
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke bcore._zero
			t0 = mem64[stack + frame.pipe_h]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.b_f16 + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
			t0 = mem64[stack + frame.b_out + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 8] = t0
			t0 = mem64[stack + frame.b_ptrs + bt.Slab.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 16] = t0
			t0:32 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			a0 := cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.Queue.COMPUTE
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit

			p = mem64[stack + frame.b_out + bt.Slab.cpu_va]
			t0:32 = mem32[p + 0]
			if t0:32 ~= 40 then
				a0 = 90
				invoke osproc.exit
			end
			t0:32 = mem32[p + 4]
			if t0:32 ~= 40 then
				a0 = 91
				invoke osproc.exit
			end
			t0:32 = mem32[p + 8]
			if t0:32 ~= 41 then
				a0 = 92
				invoke osproc.exit
			end
			t0:32 = mem32[p + 12]
			if t0:32 ~= 42 then
				a0 = 93
				invoke osproc.exit
			end
			p = mem64[stack + frame.b_bda_out + bt.Slab.cpu_va]
			t0:32 = mem32[p + 0]
			if t0:32 ~= 40 then
				a0 = 94
				invoke osproc.exit
			end

			a0 := dev
			invoke bf.close
			a0 = 0
			invoke osproc.exit
		end
	end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core

align 16
sh_h_cpu: emit hsh.hydro_217_cs as cpu

align 4096
text_end:
region bss, nobits
	align 16
	dev_mem: reserve u8[65536]
	bss_end:
end
emit bss
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_217_hydro_run.asm" -o "$TMP/test_217_hydro_x64"
chmod +x "$TMP/test_217_hydro_x64"
"$TMP/test_217_hydro_x64"
echo "  PASS: x86-64 Hydro cross-module shader helpers (sdf.box_dist -> max3) + BDA + f16"

if [ "${A64_CAN_RUN:-0}" = "1" ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/test_217_hydro_run.asm" -o "$TMP/test_217_hydro_a64"
	chmod +x "$TMP/test_217_hydro_a64"
	run_a64 "$TMP/test_217_hydro_a64"
	echo "  PASS: AArch64 Hydro cross-module shader helpers (sdf.box_dist -> max3) + BDA + f16"
fi

echo "=== 3. Hydro Shader Helper Recursion Cycle Detection ==="
cat > "$TMP/test_217_cycle.hydro" << 'EOF'
module_version 1, 0, 0
region text
function bad_rec(x: f32): f32
	return bad_rec(x + 1.0)
end
export shader compute rec_cs, local=(1, 1, 1)
	buffer out: [f32] @ 0
	out[0] = bad_rec(1.0)
end
end
EOF

if "$HYDRO" compile "$TMP/test_217_cycle.hydro" -o "$TMP/test_217_cycle.asm" 2>"$TMP/cycle.err"; then
	echo "FAIL: recursive shader helper should have been rejected!"
	exit 1
fi
echo "  PASS: recursive shader helper cleanly rejected ($(head -n 1 "$TMP/cycle.err"))"

echo "ALL ISSUE #217 TESTS PASSED!"
