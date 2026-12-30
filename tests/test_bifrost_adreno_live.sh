#!/usr/bin/env bash
# tests/test_bifrost_adreno_live.sh — Live Bare-Metal Bifrost Compute + Multi-Draw 3D Hardware Raster & Perf Suite on Adreno A7xx (/dev/dxg)
# Verifies:
#   1. 0-byte import & 6-ABI pin-safe contract proofs for driver_adreno.asm + static.asm(--gpu adreno_a7xx)
#   2. LIVE Bifrost Compute on Adreno X1-85: 65,536-px bit-exact verify + 100-iter sync round-trip latency + 1080p 4-in-flight throughput
#   3. LIVE Bifrost 3D Hardware Raster on Adreno X1-85: RGBA8 + TILE6_3 D32F + 100-draw single-pass emit_draw_fast (IB1 bytes/draw + GPU ticks + pixel verify!)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_adreno_live.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & 6-ABI Pin-Safe Proofs (driver_adreno + static --gpu adreno_a7xx) ==="
"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/bifrost/drivers/adreno.asm" >/dev/null
"$SAP" check --target sysv_x64,aapcs64,win64_a64 --gpu adreno_a7xx \
	--check-unemitted --std-pin --pin-safe "$ROOT/std/bifrost/static.asm" >/dev/null

cat > "$TMP/imp.asm" <<'EOF'
import "std/bifrost/static.asm" as bfs
EOF
"$SAP" build --target aapcs64 --gpu adreno_a7xx "$TMP/imp.asm" -o "$TMP/imp_a64.bin"
"$SAP" build --target win64_a64 --gpu adreno_a7xx "$TMP/imp.asm" -o "$TMP/imp_w64.bin"
if [ "$(wc -c < "$TMP/imp_a64.bin")" -ne 0 ] || [ "$(wc -c < "$TMP/imp_w64.bin")" -ne 0 ]; then
	echo "FAIL: static.asm (--gpu adreno_a7xx) emitted non-zero bytes on import!"
	exit 1
fi
echo "PASS: driver_adreno.asm & static.asm(--gpu adreno_a7xx) 0-byte import & 6-ABI PROVEN!"

echo "=== 2. Build Live Bare-Metal Adreno A7xx Bifrost Compute + 100-Draw 3D Hardware Benchmark ==="
cat > "$TMP/adreno_bf_live.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/os/time.asm" as ostime
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/static.asm" as bf

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

IMG_W    = 256
IMG_H    = 256
FB_BYTES = IMG_W * IMG_H * 4
HD_W     = 1920
HD_H     = 1080
HD_BYTES = HD_W * HD_H * 4

shader compute xor_cs, local=(8, 8, 1)
	buffer fb @ 0
	uniform width @ 0
	let gx @ v0, gy @ v1, w @ v2, off @ v3, x @ v4, g8 @ v5, b16 @ v6, px @ v7
	gx  = global_id.x
	gy  = global_id.y
	w   = width
	off = gy * w
	off = off + gx
	off = off << 2
	x   = gx ^ gy
	g8  = gy << 8
	px  = gx | g8
	b16 = x << 16
	px  = px | b16
	px  = px | 0xff000000
	store32 fb[off], px
	end_shader
end

shader vertex tri_vs
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	cr = in_col.x
	cg = in_col.y
	cb = in_col.z
	ca = in_col.w
	ox = in_pos.x
	oy = in_pos.y
	oz = in_pos.z
	ow = in_pos.w
	end_shader
end

shader fragment tri_fs
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

shader fragment mrt2_fs
	uniform pick_id @ 0
	mrt 0, rgba
	mrt 1, r32u
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	v4 = pick_id
	end_shader
end

shader fragment r32u_fs
	uniform val_id @ 0
	mrt 0, r32u
	v4 = bary_last(0)
	v0 = val_id
	end_shader
end

print_str:
	do
		let p @ abi.arg0, n @ abi.arg1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := n
			a1 := p
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

print_u64:
	do
		let v @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, locals(buf: u8[32]), align 16
			a2 := v
			addr_stack @a0, frame.buf
			a1 = 32
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
		end
		ret
	end

// Check every XOR pixel in sequential or scattered order. An odd stride
// visits every 16-bit index once. Report ns/pass over 16 passes.
time_reads:
	frame save x30, x19..x21 align 16
		mov x19, x0
		mov x20, x1
		bl ostime.clock_monotonic_ns
		mov x21, x0
		mov w9, 0
		movi w10, 16 * IMG_W * IMG_H
	.loop:
		ldr w11, [x19, x9, lsl 2]
		lsr w12, w9, 8
		eor w12, w12, w9
		orr w12, w9, w12, lsl 16
		orr w12, w12, 0xff000000
		cmp w11, w12
		b.ne .mismatch
		add w9, w9, w20
		and w9, w9, 0xffff
		subs w10, w10, 1
		b.ne .loop
		bl ostime.clock_monotonic_ns
		sub x0, x0, x21
		lsr x0, x0, 4
		bl print_u64
		addr x0, s_space
		mov x1, 1
		bl print_str
		b .done
	.mismatch:
		mov x0, 18
		bl osproc.exit
	.done:
	end
	ret

align 4
_start:
	b _main

align 4
_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let dev @ abi.s0, cmd @ abi.s1, sl @ abi.s2, it @ abi.s3, t_start @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(readback: bt.Slab, dd: bt.DeviceDesc, cd: bt.ComputeDesc, gd: bt.GfxDesc, td: bt.TextureDesc, cs_pipe: bt.Handle, gfx_pipe: bt.Handle, mrt2_pipe: bt.Handle, r32u_pipe: bt.Handle, rt_tex: bt.Texture, bgra_tex: bt.Texture, r32_tex: bt.Texture, d_tex: bt.Texture, fb_buf: bt.Buffer, vb_buf: bt.Buffer, ts_buf: bt.Buffer, pick_buf: bt.Buffer, disp: bt.Dispatch, pass: bt.Pass, dr: bt.Draw, cp: bt.Copy, fence: bt.Fence, fences: bt.Fence[4], ibs: bt.Buffer[4], unif: u32[4], rt_us: u64, hd_ticks: u64, hd_us: u64, gfx_ticks: u64, gfx_ib: u64, gfx_px: u64), align 16
			// 1. Open live Adreno A7xx device via Bifrost static selector
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke smem.zero
			t0 = bt.BACKEND_ADRENO
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			addr.near @t0, g_bf_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr.near @dev, g_dev
			a0 := dev
			addr_stack @a1, frame.dd
			invoke bf.open
			if r0 ~= bt.OK then
				a0 = 10
				invoke osproc.exit
			end

			// 2. Allocate 10 MiB upload+readback+cmd slab (4x 64KiB IB + 1080p FB + VB + TS)
			addr.near @sl, g_slab
			a0 := dev
			movi @a1, 10485760
			movi @a2, bt.MEM_UPLOAD | bt.MEM_READBACK | bt.MEM_CMD
			a3 := sl
			invoke bf.alloc_slab
			if r0 ~= bt.OK then
				a0 = 11
				invoke osproc.exit
			end

			// Slice 4 IBs (64 KiB each), FB (at +256 KiB), VB (at +9 MiB), TS (at +9.5 MiB)
			it = 0
			while it <u 4 do
				a0 := sl
				a1 := it
				a1 <<= 16
				movi @a2, 65536
				addr_stack @a3, frame.ibs
				t0 := it
				movi @t1, bt.Buffer.SIZE
				t0 *= t1
				a3 += t0
				invoke bf.slice_buffer
				it += 1
			end
			a0 := sl
			movi @a1, 262144
			movi @a2, HD_BYTES
			addr_stack @a3, frame.fb_buf
			invoke bf.slice_buffer
			a0 := sl
			movi @a1, 9437184
			movi @a2, 4096
			addr_stack @a3, frame.vb_buf
			invoke bf.slice_buffer
			a0 := sl
			movi @a1, 9961472
			movi @a2, 4096
			addr_stack @a3, frame.ts_buf
			invoke bf.slice_buffer
			a0 := sl
			movi @a1, 10092544
			movi @a2, FB_BYTES
			addr_stack @a3, frame.pick_buf
			invoke bf.slice_buffer

			// 3. Create Adreno compute pipeline from compile-time `emit xor_cs as adreno_a7xx`
			addr_stack @a0, frame.cd
			a1 = bt.ComputeDesc.SIZE
			invoke smem.zero
			addr.near @t0, k_xor_cs
			mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, k_xor_cs.SIZE
			mem64[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			movi @t0:32, k_xor_cs.INSTRLEN
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.instr_units] = t0:32
			movi @t0:32, k_xor_cs.FULLREGS
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.full_regs] = t0:32
			movi @t0:32, k_xor_cs.CONSTVEC4S
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.const_vec4s] = t0:32
			t0 = 0
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.buf_cbase] = t0:32
			t0 = 2
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.user_cbase] = t0:32
			movi @t0:32, k_xor_cs.BRANCHSTACK
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.branchstack] = t0:32
			t0 = 8
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			t0 = 1
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			mem32[stack + frame.cd + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32
			a0 := dev
			addr_stack @a1, frame.cd
			addr_stack @a2, frame.cs_pipe
			invoke bf.new_compute
			if r0 ~= bt.OK then
				a0 = 12
				invoke osproc.exit
			end

			// 4. Compare a dedicated readback slab with the mixed WC mapping and its WB shadow.
			a0 := dev
			movi @a1, FB_BYTES
			a2 = bt.MEM_READBACK
			addr_stack @a3, frame.readback
			invoke bf.alloc_slab
			if r0 ~= bt.OK then
				a0 = 19
				invoke osproc.exit
			end
			addr.near @a0, s_reads
			movi @a1, s_space - s_reads
			invoke print_str
			addr_stack @it, frame.readback
			t_start = 0
			.readback_pass:
			// Populate host cache lines with a different value before the GPU writes.
			a0 = mem64[it + bt.Slab.cpu_va]
			a0 += t_start
			movi @a1, FB_BYTES
			invoke smem.zero
			addr.near @cmd, g_cmd
			a0 := dev
			a1 := cmd
			addr_stack @a2, frame.ibs
			invoke bf.begin
			if r0 ~= bt.OK then
				a0 = 13
				invoke osproc.exit
			end
			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke smem.zero
			t0 = mem64[stack + frame.cs_pipe]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[it + bt.Slab.gpu_va]
			t0 += t_start
			mem64[stack + frame.disp + bt.Dispatch.buf_va + 0] = t0
			t0 = 32
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			t0 = 1
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			t0 = IMG_W
			mem32[stack + frame.unif + 0] = t0:32
			addr_stack @t0, frame.unif
			mem64[stack + frame.disp + bt.Dispatch.push_ptr] = t0
			t0 = 4
			mem32[stack + frame.disp + bt.Dispatch.push_bytes] = t0:32
			a0 := cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			if r0 ~= bt.OK then
				a0 = 14
				invoke osproc.exit
			end
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.QUEUE_COMPUTE
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.OK then
				a0 = 15
				invoke osproc.exit
			end
			a0 := dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.OK then
				a0 = 16
				invoke osproc.exit
			end
			a0 := dev
			a1 := it
			a2 := t_start
			movi @a3, FB_BYTES
			invoke bf.sync_host
			if r0 ~= bt.OK then
				a0 = 17
				invoke osproc.exit
			end
			a0 = mem64[it + bt.Slab.cpu_va]
			a0 += t_start
			a1 = 1
			invoke time_reads
			a0 = mem64[it + bt.Slab.cpu_va]
			a0 += t_start
			movi @a1, 40503
			invoke time_reads
			if it ~= sl then
				a0 := dev
				a1 := it
				invoke bf.free_slab
				if r0 ~= bt.OK then
					a0 = 19
					invoke osproc.exit
				end
				it := sl
				movi @t_start, 262144
				goto .readback_pass
			end
			addr.near @a0, g_shadow
			a1 = mem64[stack + frame.fb_buf + bt.Buffer.cpu_va]
			movi @a2, FB_BYTES
			invoke bf.copy_wc_to_wb
			addr.near @a0, g_shadow
			a1 = 1
			invoke time_reads
			addr.near @a0, g_shadow
			movi @a1, 40503
			invoke time_reads
			addr.near @a0, s_newline
			a1 = 1
			invoke print_str

			// 5. Bench 1: 100-iter Sync Round-Trip Latency (1-WG compute)
			t0 = 1
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			invoke ostime.clock_monotonic_ns
			t_start := r0
			it = 0
			while it <u 100 do
				a0 := dev
				a1 := cmd
				addr_stack @a2, frame.ibs
				invoke bf.begin
				a0 := cmd
				addr_stack @a1, frame.disp
				invoke bf.dispatch
				a0 := cmd
				invoke bf.finish
				a0 := dev
				a1 = bt.QUEUE_COMPUTE
				a2 := cmd
				addr_stack @a3, frame.fence
				invoke bf.submit
				a0 := dev
				addr_stack @a1, frame.fence
				movi @a2, -1
				invoke bf.wait
				it += 1
			end
			invoke ostime.clock_monotonic_ns
			r0 -= t_start
			// ns / (100 * 1000) -> avg us/submit
			movi @t0, 100000
			if_arch aarch64
				udiv @r0, @r0, @t0
			else
				mov @r0, 0
			end
			mem64[stack + frame.rt_us] = r0

			// 6. Bench 2: 1920x1080 Compute (20 iters, 4-in-flight pipelined + ALWAYSON GPU ticks!)
			t0 = HD_W
			mem32[stack + frame.unif + 0] = t0:32
			t0 = 240                    // 1920 / 8
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			t0 = 135                    // 1080 / 8
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			// Single timed 1080p pass for exact ALWAYSON GPU ticks
			a0 := dev
			a1 := cmd
			addr_stack @a2, frame.ibs
			invoke bf.begin
			a0 := cmd
			a1 = mem64[stack + frame.ts_buf + bt.Buffer.gpu_va]
			invoke bf.timestamp
			a0 := cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			a0 := cmd
			a1 = mem64[stack + frame.ts_buf + bt.Buffer.gpu_va]
			a1 += 8
			invoke bf.timestamp
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.QUEUE_COMPUTE
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			a0 := dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			a0 := dev
			a1 := sl
			movi @a2, 9961472
			movi @a3, 64
			invoke bf.sync_host
			t0 = mem64[stack + frame.ts_buf + bt.Buffer.cpu_va]
			a0 = mem64[t0 + 0]
			a1 = mem64[t0 + 8]
			a1 -= a0
			mem64[stack + frame.hd_ticks] = a1

			// 20-iter 4-in-flight pipelined 1080p wall time
			invoke ostime.clock_monotonic_ns
			t_start := r0
			it = 0
			while it <u 20 do
				if it >=u 4 then
					a0 := dev
					addr_stack @a1, frame.fences
					t0 := it
					t0 &= 3
					movi @t1, bt.Fence.SIZE
					t0 *= t1
					a1 += t0
					movi @a2, -1
					invoke bf.wait
				end
				a0 := dev
				a1 := cmd
				addr_stack @a2, frame.ibs
				t0 := it
				t0 &= 3
				movi @t1, bt.Buffer.SIZE
				t0 *= t1
				a2 += t0
				invoke bf.begin
				a0 := cmd
				addr_stack @a1, frame.disp
				invoke bf.dispatch
				a0 := cmd
				invoke bf.finish
				a0 := dev
				a1 = bt.QUEUE_COMPUTE
				a2 := cmd
				addr_stack @a3, frame.fences
				t0 := it
				t0 &= 3
				movi @t1, bt.Fence.SIZE
				t0 *= t1
				a3 += t0
				invoke bf.submit
				it += 1
			end
			// Drain last 4 fences
			it = 0
			while it <u 4 do
				a0 := dev
				addr_stack @a1, frame.fences
				t0 := it
				movi @t1, bt.Fence.SIZE
				t0 *= t1
				a1 += t0
				movi @a2, -1
				invoke bf.wait
				it += 1
			end
			invoke ostime.clock_monotonic_ns
			r0 -= t_start
			movi @t0, 20000
			if_arch aarch64
				udiv @r0, @r0, @t0
			else
				mov @r0, 0
			end
			mem64[stack + frame.hd_us] = r0

			// 7. LIVE Bifrost 3D Hardware Rasterization on Adreno X1-85 (RGBA8 + TILE6_3 D32F + 100-Draw emit_draw_fast!)
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke smem.zero
			t0 = IMG_W
			mem32[stack + frame.td + bt.TextureDesc.width] = t0:32
			t0 = IMG_H
			mem32[stack + frame.td + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.td + bt.TextureDesc.format] = t0:32
			t0 = bt.MEM_GPU | bt.MEM_READBACK
			mem32[stack + frame.td + bt.TextureDesc.mem] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.rt_tex
			invoke bf.new_texture
			if r0 ~= bt.OK then
				a0 = 20
				invoke osproc.exit
			end
			t0 = bt.Format.D32F
			mem32[stack + frame.td + bt.TextureDesc.format] = t0:32
			t0 = bt.MEM_GPU
			mem32[stack + frame.td + bt.TextureDesc.mem] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.d_tex
			invoke bf.new_texture
			if r0 ~= bt.OK then
				a0 = 21
				invoke osproc.exit
			end

			// Upload 3-vertex triangle VB (3 x 32B = 96B)
			a0 = mem64[stack + frame.vb_buf + bt.Buffer.cpu_va]
			addr.near @a1, tri_verts
			a2 = 96
			invoke smem.copy

			// Create Adreno 3D Gfx Pipeline
			addr_stack @a0, frame.gd
			a1 = bt.GfxDesc.SIZE
			invoke smem.zero
			addr.near @t0, k_tri_vs
			mem64[stack + frame.gd + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, k_tri_vs.SIZE
			mem64[stack + frame.gd + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_tri_vs.INSTRLEN
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_tri_vs.FULLREGS
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_tri_vs.CONSTVEC4S
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_tri_fs
			mem64[stack + frame.gd + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, k_tri_fs.SIZE
			mem64[stack + frame.gd + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_tri_fs.INSTRLEN
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_tri_fs.FULLREGS
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_tri_fs.CONSTVEC4S
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.const_vec4s] = t0:32
			t0 = 1
			mem32[stack + frame.gd + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gd + bt.GfxDesc.color_fmt + 0] = t0:32
			t0 = bt.Format.D32F
			mem32[stack + frame.gd + bt.GfxDesc.depth_fmt] = t0:32
			t0 = 32
			mem32[stack + frame.gd + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.gfx_pipe
			invoke bf.new_gfx
			if r0 ~= bt.OK then
				a0 = 22
				invoke osproc.exit
			end

			// Record ONE render pass with 100 consecutive draws (draw 0 full setup, draws 1..99 via emit_draw_fast!)
			a0 := dev
			a1 := cmd
			addr_stack @a2, frame.ibs
			invoke bf.begin
			a0 := cmd
			a1 = mem64[stack + frame.ts_buf + bt.Buffer.gpu_va]
			a1 += 16
			invoke bf.timestamp

			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke smem.zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_tex + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			t0 = mem64[stack + frame.d_tex + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.depth_tex] = t0
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.depth_load] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.clear_depth] = t0:32
			a0 := cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.OK then
				a0 = 23
				invoke osproc.exit
			end

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke smem.zero
			t0 = mem64[stack + frame.gfx_pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb_buf + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			it = 0
			while it <u 100 do
				a0 := cmd
				addr_stack @a1, frame.dr
				invoke bf.draw
				if r0 ~= bt.OK then
					a0 = 24
					invoke osproc.exit
				end
				it += 1
			end

			a0 := cmd
			invoke bf.end_pass
			if r0 ~= bt.OK then
				a0 = 25
				invoke osproc.exit
			end
			a0 := cmd
			a1 = mem64[stack + frame.ts_buf + bt.Buffer.gpu_va]
			a1 += 24
			invoke bf.timestamp
			a0 := cmd
			invoke bf.finish
			t0 = mem64[cmd + bt.Cmd.cursor]
			mem64[stack + frame.gfx_ib] = t0

			a0 := dev
			a1 = bt.QUEUE_GFX
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.OK then
				a0 = 26
				invoke osproc.exit
			end
			a0 := dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.OK then
				a0 = 27
				invoke osproc.exit
			end

			// Sync timestamps & readback color pixels
			a0 := dev
			a1 := sl
			movi @a2, 9961472
			movi @a3, 64
			invoke bf.sync_host
			t0 = mem64[stack + frame.ts_buf + bt.Buffer.cpu_va]
			a0 = mem64[t0 + 16]
			a1 = mem64[t0 + 24]
			a1 -= a0
			mem64[stack + frame.gfx_ticks] = a1

			// Count non-zero rendered pixels in rt_tex (256x256 RGBA8)
			t0 = mem64[stack + frame.rt_tex + bt.Texture.cpu_va]
			a0 = 0                      // px_cnt
			it = 0
			movi @a1, FB_BYTES
			while it <u a1 do
				a2:32 = mem32[t0 + it]
				if a2:32 ~= 0 then
					a0 += 1
				end
				it += 4
			end
			mem64[stack + frame.gfx_px] = a0
			movi @t1, 10000
			if a0 <u t1 then
				a0 = 28
				invoke osproc.exit
			end

			// 8. LIVE 2-MRT (BGRA8 + R32U + D32F) + Same-CmdBuf TEX_TO_BUF Readback (#243)
			addr_stack @a0, frame.td
			a1 = bt.TextureDesc.SIZE
			invoke smem.zero
			t0 = IMG_W
			mem32[stack + frame.td + bt.TextureDesc.width] = t0:32
			t0 = IMG_H
			mem32[stack + frame.td + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.td + bt.TextureDesc.format] = t0:32
			t0 = bt.MEM_GPU | bt.MEM_READBACK
			mem32[stack + frame.td + bt.TextureDesc.mem] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.bgra_tex
			invoke bf.new_texture
			if r0 ~= bt.OK then
				a0 = 30
				invoke osproc.exit
			end
			t0 = bt.Format.R32U
			mem32[stack + frame.td + bt.TextureDesc.format] = t0:32
			a0 := dev
			addr_stack @a1, frame.td
			addr_stack @a2, frame.r32_tex
			invoke bf.new_texture
			if r0 ~= bt.OK then
				a0 = 31
				invoke osproc.exit
			end

			// Create 2-MRT (BGRA8 + R32U) pipeline
			addr_stack @a0, frame.gd
			a1 = bt.GfxDesc.SIZE
			invoke smem.zero
			addr.near @t0, k_tri_vs
			mem64[stack + frame.gd + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, k_tri_vs.SIZE
			mem64[stack + frame.gd + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_tri_vs.INSTRLEN
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_tri_vs.FULLREGS
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_tri_vs.CONSTVEC4S
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_mrt2_fs
			mem64[stack + frame.gd + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, k_mrt2_fs.SIZE
			mem64[stack + frame.gd + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_mrt2_fs.INSTRLEN
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_mrt2_fs.FULLREGS
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_mrt2_fs.CONSTVEC4S
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.const_vec4s] = t0:32
			t0 = 2
			mem32[stack + frame.gd + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.gd + bt.GfxDesc.color_fmt + 0] = t0:32
			t0 = bt.Format.R32U
			mem32[stack + frame.gd + bt.GfxDesc.color_fmt + 4] = t0:32
			t0 = bt.Format.D32F
			mem32[stack + frame.gd + bt.GfxDesc.depth_fmt] = t0:32
			t0 = 32
			mem32[stack + frame.gd + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.mrt2_pipe
			invoke bf.new_gfx
			if r0 ~= bt.OK then
				a0 = 32
				invoke osproc.exit
			end

			// Poison pick_buf with 0x55555555 so only a real GPU TEX_TO_BUF after end_pass can overwrite it
			a0 = mem64[stack + frame.pick_buf + bt.Buffer.cpu_va]
			a1 = 0x55
			movi @a2, FB_BYTES
			invoke smem.set

			a0 := dev
			a1 := cmd
			addr_stack @a2, frame.ibs
			invoke bf.begin
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke smem.zero
			t0 = 2
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.bgra_tex + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			t0 = mem64[stack + frame.r32_tex + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.SIZE + bt.Attach.tex] = t0
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.SIZE + bt.Attach.load] = t0:32
			t0 = mem64[stack + frame.d_tex + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.depth_tex] = t0
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.depth_load] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.clear_depth] = t0:32
			a0 := cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.OK then
				a0 = 33
				invoke osproc.exit
			end

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke smem.zero
			t0 = mem64[stack + frame.mrt2_pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb_buf + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			movi @t0:32, 0x12345678
			mem32[stack + frame.unif + 0] = t0:32
			addr_stack @t0, frame.unif
			mem64[stack + frame.dr + bt.Draw.push_ptr] = t0
			t0 = 16
			mem32[stack + frame.dr + bt.Draw.push_bytes] = t0:32
			a0 := cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.OK then
				a0 = 34
				invoke osproc.exit
			end
			a0 := cmd
			invoke bf.end_pass
			if r0 ~= bt.OK then
				a0 = 35
				invoke osproc.exit
			end

			// Same-command-buffer bf.copy(TEX_TO_BUF) of MRT1 -> pick_buf (must run on GPU after end_pass!)
			addr_stack @a0, frame.cp
			a1 = bt.Copy.SIZE
			invoke smem.zero
			t0 = mem64[stack + frame.r32_tex + bt.Texture.gpu_va]
			mem64[stack + frame.cp + bt.Copy.src_va] = t0
			t0 = mem64[stack + frame.pick_buf + bt.Buffer.gpu_va]
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			t0:32 = mem32[stack + frame.r32_tex + bt.Texture.pitch]
			mem32[stack + frame.cp + bt.Copy.src_pitch] = t0:32
			movi @t0:32, IMG_W * 4
			mem32[stack + frame.cp + bt.Copy.dst_pitch] = t0:32
			mem32[stack + frame.cp + bt.Copy.width] = t0:32
			t0 = IMG_H
			mem32[stack + frame.cp + bt.Copy.height] = t0:32
			t0 = bt.CopyKind.TEX_TO_BUF
			mem32[stack + frame.cp + bt.Copy.kind] = t0:32
			a0 := cmd
			addr_stack @a1, frame.cp
			invoke bf.copy
			if r0 ~= bt.OK then
				a0 = 36
				invoke osproc.exit
			end

			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.QUEUE_GFX
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.OK then
				a0 = 37
				invoke osproc.exit
			end
			a0 := dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.OK then
				a0 = 38
				invoke osproc.exit
			end
			a0 := dev
			a1 := sl
			movi @a2, 10092544
			movi @a3, FB_BYTES
			invoke bf.sync_host

			// Verify MRT0 (BGRA8) center pixel (128,128) is non-zero
			t0 = mem64[stack + frame.bgra_tex + bt.Texture.cpu_va]
			movi @a1, (128 * 256 + 128) * 4
			a0:32 = mem32[t0 + a1]
			if a0:32 == 0 then
				a0 = 39
				invoke osproc.exit
			end
			// Verify MRT1 (R32U) direct cpu_va readback: (128,128) == 0x12345678, (0,0) == 0
			t0 = mem64[stack + frame.r32_tex + bt.Texture.cpu_va]
			a0:32 = mem32[t0 + 0]
			if a0:32 ~= 0 then
				a0 = 40
				invoke osproc.exit
			end
			a0:32 = mem32[t0 + a1]
			movi @t1:32, 0x12345678
			if a0:32 ~= t1:32 then
				a0 = 41
				invoke osproc.exit
			end
			// Verify same-cmdbuf bf.copy(TEX_TO_BUF) pick_buf readback: (128,128) == 0x12345678, (0,0) == 0
			t0 = mem64[stack + frame.pick_buf + bt.Buffer.cpu_va]
			a0:32 = mem32[t0 + 0]
			if a0:32 ~= 0 then
				a0 = 42
				invoke osproc.exit
			end
			a0:32 = mem32[t0 + a1]
			movi @t1:32, 0x12345678
			if a0:32 ~= t1:32 then
				a0 = 43
				invoke osproc.exit
			end

			// 9. LIVE 1-MRT (R32U) test (0xdeadbeef) (#243)
			addr_stack @a0, frame.gd
			a1 = bt.GfxDesc.SIZE
			invoke smem.zero
			addr.near @t0, k_tri_vs
			mem64[stack + frame.gd + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, k_tri_vs.SIZE
			mem64[stack + frame.gd + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_tri_vs.INSTRLEN
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_tri_vs.FULLREGS
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_tri_vs.CONSTVEC4S
			mem32[stack + frame.gd + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_r32u_fs
			mem64[stack + frame.gd + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, k_r32u_fs.SIZE
			mem64[stack + frame.gd + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_r32u_fs.INSTRLEN
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.instr_units] = t0:32
			movi @t0:32, k_r32u_fs.FULLREGS
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_r32u_fs.CONSTVEC4S
			mem32[stack + frame.gd + bt.GfxDesc.fs + bt.Program.const_vec4s] = t0:32
			t0 = 1
			mem32[stack + frame.gd + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.R32U
			mem32[stack + frame.gd + bt.GfxDesc.color_fmt + 0] = t0:32
			t0 = 32
			mem32[stack + frame.gd + bt.GfxDesc.vb_stride] = t0:32
			a0 := dev
			addr_stack @a1, frame.gd
			addr_stack @a2, frame.r32u_pipe
			invoke bf.new_gfx
			if r0 ~= bt.OK then
				a0 = 44
				invoke osproc.exit
			end

			a0 := dev
			a1 := cmd
			addr_stack @a2, frame.ibs
			invoke bf.begin
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke smem.zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.r32_tex + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.LOAD_CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			a0 := cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.OK then
				a0 = 45
				invoke osproc.exit
			end
			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke smem.zero
			t0 = mem64[stack + frame.r32u_pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb_buf + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			movi @t0:32, 0xdeadbeef
			mem32[stack + frame.unif + 0] = t0:32
			addr_stack @t0, frame.unif
			mem64[stack + frame.dr + bt.Draw.push_ptr] = t0
			t0 = 16
			mem32[stack + frame.dr + bt.Draw.push_bytes] = t0:32
			a0 := cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.OK then
				a0 = 46
				invoke osproc.exit
			end
			a0 := cmd
			invoke bf.end_pass
			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.QUEUE_GFX
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.OK then
				a0 = 47
				invoke osproc.exit
			end
			a0 := dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.OK then
				a0 = 48
				invoke osproc.exit
			end
			t0 = mem64[stack + frame.r32_tex + bt.Texture.cpu_va]
			a0:32 = mem32[t0 + 0]
			if a0:32 ~= 0 then
				a0 = 49
				invoke osproc.exit
			end
			movi @a1, (128 * 256 + 128) * 4
			a0:32 = mem32[t0 + a1]
			movi @t1:32, 0xdeadbeef
			if a0:32 ~= t1:32 then
				a0 = 50
				invoke osproc.exit
			end

			// 10. LIVE COPY_FILL_U32 after prior draw (cmd.cursor != 0) on > 256 KiB (320x240 = 307,200 B) (#249)
			a0 = mem64[stack + frame.fb_buf + bt.Buffer.cpu_va]
			a1 = 0x11
			movi @a2, 307200
			invoke smem.set

			a0 := dev
			a1 := cmd
			addr_stack @a2, frame.ibs
			invoke bf.begin
			a0 := cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			a0 := cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			a0 := cmd
			invoke bf.end_pass

			t_start = mem64[cmd + bt.Cmd.cursor]
			addr_stack @a0, frame.cp
			a1 = bt.Copy.SIZE
			invoke smem.zero
			t0 = bt.CopyKind.FILL_U32
			mem32[stack + frame.cp + bt.Copy.kind] = t0:32
			t0 = mem64[stack + frame.fb_buf + bt.Buffer.gpu_va]
			mem64[stack + frame.cp + bt.Copy.dst_va] = t0
			movi @t0:32, 0xfeedface
			mem32[stack + frame.cp + bt.Copy.src_va] = t0:32
			movi @t0, 307200
			mem64[stack + frame.cp + bt.Copy.bytes] = t0
			a0 := cmd
			addr_stack @a1, frame.cp
			invoke bf.copy
			if r0 ~= bt.OK then
				a0 = 51
				invoke osproc.exit
			end
			t0 = mem64[cmd + bt.Cmd.cursor]
			t0 -= t_start
			movi @t1, 2048
			if t0 >=u t1 then
				a0 = 52
				invoke osproc.exit
			end

			a0 := cmd
			invoke bf.finish
			a0 := dev
			a1 = bt.QUEUE_GFX
			a2 := cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.OK then
				a0 = 53
				invoke osproc.exit
			end
			a0 := dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.OK then
				a0 = 54
				invoke osproc.exit
			end
			a0 := dev
			a1 := sl
			movi @a2, 262144
			movi @a3, 307200
			invoke bf.sync_host

			t0 = mem64[stack + frame.fb_buf + bt.Buffer.cpu_va]
			movi @t1:32, 0xfeedface
			it = 0
			movi @a1, 307200
			while it <u a1 do
				a0:32 = mem32[t0 + it]
				if a0:32 ~= t1:32 then
					a0 = 55
					invoke osproc.exit
				end
				it += 4
			end

			// Clean teardown (0 leaks!)
			a0 := dev
			a1 = mem64[stack + frame.r32u_pipe]
			invoke bf.free_pipeline
			a0 := dev
			a1 = mem64[stack + frame.mrt2_pipe]
			invoke bf.free_pipeline
			a0 := dev
			a1 = mem64[stack + frame.gfx_pipe]
			invoke bf.free_pipeline
			a0 := dev
			a1 = mem64[stack + frame.cs_pipe]
			invoke bf.free_pipeline
			a0 := dev
			addr_stack @a1, frame.bgra_tex
			invoke bf.free_texture
			a0 := dev
			addr_stack @a1, frame.r32_tex
			invoke bf.free_texture
			a0 := dev
			addr_stack @a1, frame.rt_tex
			invoke bf.free_texture
			a0 := dev
			addr_stack @a1, frame.d_tex
			invoke bf.free_texture
			a0 := dev
			a1 := sl
			invoke bf.free_slab
			a0 := dev
			invoke bf.close

			// Print live hardware results
			addr.near @a0, s_hdr
			movi @a1, s_hdr_end - s_hdr
			invoke print_str
			a0 = mem64[stack + frame.rt_us]
			invoke print_u64
			addr.near @a0, s_hd
			movi @a1, s_hd_end - s_hd
			invoke print_str
			a0 = mem64[stack + frame.hd_ticks]
			invoke print_u64
			addr.near @a0, s_hd2
			movi @a1, s_hd2_end - s_hd2
			invoke print_str
			a0 = mem64[stack + frame.hd_us]
			invoke print_u64
			addr.near @a0, s_gfx
			movi @a1, s_gfx_end - s_gfx
			invoke print_str
			a0 = mem64[stack + frame.gfx_px]
			invoke print_u64
			addr.near @a0, s_gfx2
			movi @a1, s_gfx2_end - s_gfx2
			invoke print_str
			a0 = mem64[stack + frame.gfx_ib]
			invoke print_u64
			addr.near @a0, s_gfx3
			movi @a1, s_gfx3_end - s_gfx3
			invoke print_str
			a0 = mem64[stack + frame.gfx_ticks]
			invoke print_u64
			addr.near @a0, s_end
			movi @a1, s_end_end - s_end
			invoke print_str

			a0 = 0
			invoke osproc.exit
		end
	end

emit smem.text
emit osproc.text
emit osio.text
emit ostime.text
emit fmt.text
emit bf.core

align 128
k_xor_cs: emit xor_cs as adreno_a7xx
k_xor_cs_end:
align 128
k_tri_vs: emit tri_vs as adreno_a7xx
k_tri_vs_end:
align 128
k_tri_fs: emit tri_fs as adreno_a7xx
k_tri_fs_end:
align 128
k_mrt2_fs: emit mrt2_fs as adreno_a7xx
k_mrt2_fs_end:
align 128
k_r32u_fs: emit r32u_fs as adreno_a7xx
k_r32u_fs_end:

align 16
tri_verts:
	// v0: (0.0, 0.8, 0.5, 1.0), color (1.0, 0.25, 0.25, 1.0)
	dword 0x00000000, 0x3f4ccccd, 0x3f000000, 0x3f800000
	dword 0x3f800000, 0x3e800000, 0x3e800000, 0x3f800000
	// v1: (-0.8, -0.8, 0.5, 1.0), color (0.25, 1.0, 0.25, 1.0)
	dword 0xbf4ccccd, 0xbf4ccccd, 0x3f000000, 0x3f800000
	dword 0x3e800000, 0x3f800000, 0x3e800000, 0x3f800000
	// v2: (0.8, -0.8, 0.5, 1.0), color (0.25, 0.25, 1.0, 1.0)
	dword 0x3f4ccccd, 0xbf4ccccd, 0x3f000000, 0x3f800000
	dword 0x3e800000, 0x3e800000, 0x3f800000, 0x3f800000

s_reads: byte "READBACK ns/256KiB (sequential scattered): dedicated, mixed, staged: "
s_space: byte 32
s_newline: byte 10
s_hdr:  byte "ADRENO_BIFROST_LIVE: sync_rt_us="
s_hdr_end:
s_hd:   byte " cs1080p_ticks="
s_hd_end:
s_hd2:  byte " cs1080p_pipe4_us="
s_hd2_end:
s_gfx:  byte " gfx100_px="
s_gfx_end:
s_gfx2: byte " gfx100_ib_bytes="
s_gfx2_end:
s_gfx3: byte " gfx100_ticks="
s_gfx3_end:
s_end:  byte " PASS", 10
s_end_end:

text_end:
align 4096
g_bf_arena:
g_dev  = g_bf_arena + 65536
g_slab = g_dev + 256
g_cmd  = g_slab + 256
g_shadow = g_cmd + 256
bss_end = g_shadow + FB_BYTES
EOF

"$SAP" build --target aapcs64 --gpu adreno_a7xx "$TMP/adreno_bf_live.asm" -o "$TMP/adreno_bf_live"
chmod +x "$TMP/adreno_bf_live"
echo "PASS: compiled bare-metal Adreno A7xx Bifrost ELF64 ($(wc -c < "$TMP/adreno_bf_live") bytes, zero libc/Vulkan/D3D12/Mesa)!"

if [ "$(uname -m)" = "aarch64" ] && [ -e /dev/dxg ] && [ -r /dev/dxg ] && [ -w /dev/dxg ]; then
	echo "=== 3. Executing LIVE on Snapdragon Adreno X1-85 Silicon (/dev/dxg) ==="
	"$TMP/adreno_bf_live"
else
	echo "SKIP: live Adreno /dev/dxg not present on this host (compile + 6-ABI contract proofs passed)."
fi
