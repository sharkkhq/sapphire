#!/usr/bin/env bash
# tests/test_amd_mrt8_dual_src.sh — Milestone 2: Eight MRT slots + Dual-Source Blending on AMD RDNA 2/3
# Default (offline): generates, contract-checks, and builds all test and benchmark binaries.
# --run: executes Test A (8 MRTs + negative checks), Test B (Dual-Source Blending + pipeline switch +
#        negative checks), and paired 256x256 benchmarks on the selected AMD GPU.
# --run --all-gpus: runs the full suite on every readable /dev/dri/renderD* node (e.g. renderD128, renderD129).
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 - "$ROOT" "$@" <<'PY'
import argparse
import os
import platform
import statistics
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(sys.argv.pop(1))
parser = argparse.ArgumentParser(
    prog='tests/test_amd_mrt8_dual_src.sh',
    allow_abbrev=False,
    description='Build and optionally run AMD RDNA 2/3 8-MRT + Dual-Source Blend verification and benchmarks.',
)
parser.add_argument('--run', action='store_true', help='execute live GPU verification and benchmarks')
parser.add_argument('--all-gpus', action='store_true',
                    help='with --run, test every readable /dev/dri/renderD* node')
parser.add_argument('--render-node', default='',
                    help='explicit DRM render node path (overrides AMDGPU_RENDER_NODE)')
parser.add_argument('--warmup', type=int, default=10, help='untimed benchmark frames per round (default 10)')
parser.add_argument('--iterations', type=int, default=100, help='timed benchmark frames per round (default 100)')
parser.add_argument('--rounds', type=int, default=5, help='paired benchmark rounds per pair (default 5)')
parser.add_argument('--no-bench', action='store_true', help='skip benchmarks in --run mode')
args = parser.parse_args()

if args.warmup < 0 or args.iterations < 1 or args.rounds < 1:
    parser.error('warmup must be >= 0; iterations and rounds must be >= 1')
if args.run and (platform.system(), platform.machine()) != ('Linux', 'x86_64'):
    parser.error('--run requires Linux x86_64')

compiler = os.environ.get('SAP') or os.environ.get('SAPPHIRE') or str(root / 'sapphire')

COMMON_PRELUDE = '''import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/os/time.asm" as ostime
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/amd.asm" as amd_driver
import "std/gpu/shader_ir.hydro" as shir

shader vertex full_vs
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
'''

COMMON_HELPERS = '''org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
_init_ir_prog:
	do
		let p @ abi.s0, ops @ abi.s1, nb @ abi.s2, stg @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			p := a0
			ops := a1
			nb := a2
			stg:32 = a3:32
			a0 := p
			movi @a1, bt.Program.SIZE
			invoke core._zero
			t0 = bt.ProgramKind.SHADER_IR
			mem32[p + bt.Program.kind] = t0:32
			t0 = bt.IsaId.SHADER_IR
			mem32[p + bt.Program.isa_id] = t0:32
			mem64[p + bt.Program.code_ptr] = ops
			mem64[p + bt.Program.code_bytes] = nb
			t0 = 1
			mem32[p + bt.Program.local_x] = t0:32
			mem32[p + bt.Program.local_y] = t0:32
			mem32[p + bt.Program.local_z] = t0:32
			t0:32 = stg:32
			t0:32 <<= 8
			mem32[p + bt.Program.num_bufs] = t0:32
		end
		ret
	end

align 16
verts_full:
	// (-1, -1, 0.5, 1), (1, 1, 1, 1)
	dword 0xbf800000, 0xbf800000, 0x3f000000, 0x3f800000
	dword 0x3f800000, 0x3f800000, 0x3f800000, 0x3f800000
	// (3, -1, 0.5, 1), (1, 1, 1, 1)
	dword 0x40400000, 0xbf800000, 0x3f000000, 0x3f800000
	dword 0x3f800000, 0x3f800000, 0x3f800000, 0x3f800000
	// (-1, 3, 0.5, 1), (1, 1, 1, 1)
	dword 0xbf800000, 0x40400000, 0x3f000000, 0x3f800000
	dword 0x3f800000, 0x3f800000, 0x3f800000, 0x3f800000
verts_end:

align 4
_start:
	if_arch x86
		mov rax, [rsp]
		xor edi, edi
		cmp rax, 2
		jb .no_arg
		mov rdi, [rsp + 16]
		.no_arg:
	end
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke _main
		a0 := r0
		invoke osproc.exit
	end
'''

COMMON_TAIL = '''align 16
emit smem.text
emit osproc.text
emit osio.text
emit ostime.text
emit bfa.core

align 4096
text_end:
g_arena = text_end
bss_end = g_arena + 524288
'''


def f32_hex(val: float) -> str:
    bits, = struct.unpack('<I', struct.pack('<f', val))
    return f'{bits:#010x}'


def pack_rgba8(r: int, g: int, b: int, a: int) -> int:
    return (r & 0xff) | ((g & 0xff) << 8) | ((b & 0xff) << 16) | ((a & 0xff) << 24)


def unpack_rgba8(word: int) -> tuple[int, int, int, int]:
    return (word & 0xff, (word >> 8) & 0xff, (word >> 16) & 0xff, (word >> 24) & 0xff)


# ---- Test A: 8 MRTs (64x64 RGBA8) + Independent Blend & Write Masks on MRT4..7 + Negative Cases ----
# Clear dst on all 8 MRTs: (0.2, 0.4, 0.6, 0.8) -> RGBA8 (51, 102, 153, 204) = 0xCC996633
MRT8_EXPECTED = [
    (255, 0, 0, 255),      # MRT0: opaque (1.0, 0.0, 0.0, 1.0)
    (0, 255, 0, 255),      # MRT1: opaque (0.0, 1.0, 0.0, 1.0)
    (0, 0, 255, 255),      # MRT2: opaque (0.0, 0.0, 1.0, 1.0)
    (204, 153, 102, 51),   # MRT3: opaque (0.8, 0.6, 0.4, 0.2)
    (204, 153, 153, 255),  # MRT4: ADD(src=(153,51,102,51), dst=(51,102,153,204)), mask NO_BLUE (B stays 153)
    (51, 0, 51, 0),        # MRT5: SUB(src=(204,51,204,102), dst=(51,102,153,204)), mask NO_RED (R stays 51)
    (51, 102, 51, 255),    # MRT6: MIN_RGB/MAX_A(src=(102,0,51,255), dst=(51,102,153,204)), mask NO_GREEN (G stays 102)
    (51, 51, 102, 204),    # MRT7: RSUB(src=(0,51,51,102), dst=(51,102,153,204)), mask NO_ALPHA (A stays 204)
]

TEST_MRT8_ASM = COMMON_PRELUDE + f'''
W_MRT = 64
H_MRT = 64
P_MRT = 256

UNIT_ONE = bt.FACTOR_ONE | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT)
BLEND_ADD = UNIT_ONE | (UNIT_ONE << bt.ALPHA_SHIFT)
BLEND_SUB = (UNIT_ONE | (bt.COMBINE_SUBTRACT << bt.COMBINE_SHIFT)) | ((UNIT_ONE | (bt.COMBINE_SUBTRACT << bt.COMBINE_SHIFT)) << bt.ALPHA_SHIFT)
BLEND_MIN_MAX = (UNIT_ONE | (bt.COMBINE_MIN << bt.COMBINE_SHIFT)) | ((UNIT_ONE | (bt.COMBINE_MAX << bt.COMBINE_SHIFT)) << bt.ALPHA_SHIFT)
BLEND_RSUB = (UNIT_ONE | (bt.COMBINE_REVERSE_SUBTRACT << bt.COMBINE_SHIFT)) | ((UNIT_ONE | (bt.COMBINE_REVERSE_SUBTRACT << bt.COMBINE_SHIFT)) << bt.ALPHA_SHIFT)

shader fragment fs_mrt8
	mrt 0, rgba
	mrt 1, rgba
	mrt 2, rgba
	mrt 3, rgba
	mrt 4, rgba
	mrt 5, rgba
	mrt 6, rgba
	mrt 7, rgba
	v0 = 1.0
	v1 = 0.0
	v2 = 0.0
	v3 = 1.0
	v4 = 0.0
	v5 = 1.0
	v6 = 0.0
	v7 = 1.0
	v8 = 0.0
	v9 = 0.0
	v10 = 1.0
	v11 = 1.0
	v12 = 0.8
	v13 = 0.6
	v14 = 0.4
	v15 = 0.2
	v16 = 0.6
	v17 = 0.2
	v18 = 0.4
	v19 = 0.2
	v20 = 0.8
	v21 = 0.2
	v22 = 0.8
	v23 = 0.4
	v24 = 0.4
	v25 = 0.0
	v26 = 0.2
	v27 = 1.0
	v28 = 0.0
	v29 = 0.2
	v30 = 0.2
	v31 = 0.4
	end_shader
end
''' + COMMON_HELPERS + f'''
align 4
_main:
	do
		let path_arg @ abi.s0, err @ abi.s1, idx @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dev: bt.Device, dd: bt.DeviceDesc, caps: bt.Caps, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rts: bt.Texture[8], tdesc: bt.TextureDesc, gdesc: bt.GfxMrt8Desc, pipe_mrt8: bt.Handle, cmd: bt.Cmd, pass: bt.PassMrt8, dr: bt.Draw, fence: bt.Fence, out_buf: u32[9]), align 16
			path_arg := a0
			err = 0

			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.dd + bt.DeviceDesc.power] = t0:32
			movi @t0:32, bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
			mem64[stack + frame.dd + bt.DeviceDesc.path_cstr] = path_arg
			addr.near @t0, g_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 524288
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 10
				goto .fail
			end

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.caps
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				err = 11
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
			movi @t1:32, bt.CAP_MRT8 | bt.CAP_SLOT_BLEND
			t0:32 &= t1:32
			if t0:32 ~= t1:32 then
				err = 12
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.max_mrts]
			if t0:32 <u 8 then
				err = 13
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.device_id]
			mem32[stack + frame.out_buf + 0] = t0:32

			// Allocate IB + VB slab
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, 4096
			addr_stack @a3, frame.vb
			invoke bf.slice_buffer
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, verts_full
			movi @a2, verts_end - verts_full
			invoke smem.copy

			// Create 8 RGBA8 64x64 READBACK render targets
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke core._zero
			t0 = W_MRT
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = H_MRT
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			idx = 0
			while idx <u 8 do
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.tdesc
				t0 = idx
				t0 <<= 4
				t1 := t0
				t0 <<= 1
				t0 += t1
				addr_stack @a2, frame.rts
				a2 += t0
				invoke bf.new_texture
				if r0 ~= bt.Status.OK then
					err = 15
					goto .fail
				end
				idx += 1
			end

			// Build 8-MRT pipeline with GfxMrt8Desc (independent blends + write masks on MRT4..7)
			addr_stack @a0, frame.gdesc
			movi @a1, bt.GfxMrt8Desc.SIZE
			invoke core._zero
			addr_stack @a0, frame.gdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_mrt8
			movi @a2, k_fs_mrt8_end - k_fs_mrt8
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			t0 = 8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 4] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 8] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 12] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 0] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 4] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 8] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 12] = t0:32
			movi @t0:32, bt.GfxMrt8Desc.SIZE
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0:32, bt.GFX_FLAG_SLOT_BLEND
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			movi @t0:32, BLEND_ADD
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_blends + 0] = t0:32
			movi @t0:32, BLEND_SUB
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_blends + 4] = t0:32
			movi @t0:32, BLEND_MIN_MAX
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_blends + 8] = t0:32
			movi @t0:32, BLEND_RSUB
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_blends + 12] = t0:32
			// Write-disable nibbles: MRT4=NO_BLUE(4), MRT5=NO_RED(1), MRT6=NO_GREEN(2), MRT7=NO_ALPHA(8)
			movi @t0:32, 0x8214
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_write_masks] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_mrt8
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 16
				goto .fail
			end

			// Begin command buffer
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 20
				goto .fail
			end

			// Populate PassMrt8 with all 8 attachments cleared to (0.2, 0.4, 0.6, 0.8)
			addr_stack @a0, frame.pass
			movi @a1, bt.PassMrt8.SIZE
			invoke core._zero
			idx = 0
			while idx <u 8 do
				t0 = idx
				t0 <<= 4
				t1 := t0
				t0 <<= 1
				t0 += t1
				addr_stack @a0, frame.rts
				a0 += t0
				t1 = mem64[a0 + bt.Texture.handle]
				if idx <u 4 then
					a1 = idx
					a1 <<= 5
					addr_stack @a2, frame.pass + bt.Pass.color
					a2 += a1
				else
					a1 = idx
					a1 -= 4
					a1 <<= 5
					addr_stack @a2, frame.pass + bt.PassMrt8.extra_color
					a2 += a1
				end
				mem64[a2 + bt.Attach.tex] = t1
				t0 = bt.Load.CLEAR
				mem32[a2 + bt.Attach.load] = t0:32
				t0 = bt.Store.KEEP
				mem32[a2 + bt.Attach.store] = t0:32
				movi @t0:32, {f32_hex(0.2)}
				mem32[a2 + bt.Attach.clear_r] = t0:32
				movi @t0:32, {f32_hex(0.4)}
				mem32[a2 + bt.Attach.clear_g] = t0:32
				movi @t0:32, {f32_hex(0.6)}
				mem32[a2 + bt.Attach.clear_b] = t0:32
				movi @t0:32, {f32_hex(0.8)}
				mem32[a2 + bt.Attach.clear_a] = t0:32
				idx += 1
			end

			// Negative case 1: color_count = 5 without PASS_FLAG_MRT8 -> INVALID
			t0 = 5
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = 0
			mem32[stack + frame.pass + bt.Pass.flags] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			movi @t0, bt.Status.INVALID
			if r0 ~= t0 then
				err = 21
				goto .fail
			end

			// Negative case 2: color_count = 9 with PASS_FLAG_MRT8 -> INVALID
			t0 = 9
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = bt.PASS_FLAG_MRT8
			mem32[stack + frame.pass + bt.Pass.flags] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			movi @t0, bt.Status.INVALID
			if r0 ~= t0 then
				err = 22
				goto .fail
			end

			// Positive case: color_count = 8 with PASS_FLAG_MRT8
			t0 = 8
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = bt.PASS_FLAG_MRT8
			mem32[stack + frame.pass + bt.Pass.flags] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 23
				goto .fail
			end

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe_mrt8]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 1
			mem32[stack + frame.dr + bt.Draw.instances] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 24
				goto .fail
			end

			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 25
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				err = 26
				goto .fail
			end
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 27
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, 5000000000
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				err = 28
				goto .fail
			end

			// Verify pixel consistency at (0,0), (31,31), (63,63) on all 8 MRTs and emit out_buf
			idx = 0
			while idx <u 8 do
				t0 = idx
				t0 <<= 4
				t1 := t0
				t0 <<= 1
				t0 += t1
				addr_stack @a0, frame.rts
				a0 += t0
				a1 = mem64[a0 + bt.Texture.cpu_va]
				if a1 == 0 then
					err = 30
					goto .fail
				end
				t0:32 = mem32[a1 + 0]
				movi @a2, 31 * P_MRT + 31 * 4
				t1:32 = mem32[a1 + a2]
				if t1:32 ~= t0:32 then
					err = 31
					goto .fail
				end
				movi @a2, 63 * P_MRT + 63 * 4
				t1:32 = mem32[a1 + a2]
				if t1:32 ~= t0:32 then
					err = 32
					goto .fail
				end
				addr_stack @a2, frame.out_buf + 4
				mem32[a2 + idx * 4] = t0:32
				idx += 1
			end

			addr_stack @a0, frame.dev
			invoke bf.close
			a0 = 1
			addr_stack @a1, frame.out_buf
			a2 = 36
			invoke osio.write
			r0 = 0
			goto .ret_ok

			.fail:
			r0 := err
			.ret_ok:
		end
		ret
	end

align 16
k_vs:
	emit full_vs as shader_ir
k_vs_end:
align 16
k_fs_mrt8:
	emit fs_mrt8 as shader_ir
k_fs_mrt8_end:
''' + COMMON_TAIL


# ---- Test B: Dual-Source Blending (64x64 RGBA8) + Pipeline Switch + Negative Case ----
# dst = (0.5, 0.25, 0.75, 1.0)
# src0 = (0.25, 0.5, 0.125, 0.5), src1 = (0.5, 0.25, 0.75, 0.5)
# Mode 1: src = ONE, dst = ONE_MINUS_SRC1_COLOR (alpha: ONE, ONE_MINUS_SRC1_ALPHA)
#   out = (0.25 + 0.5*0.5, 0.5 + 0.25*0.75, 0.125 + 0.75*0.25, 0.5 + 1.0*0.5) = (0.5, 0.6875, 0.3125, 1.0) -> (128, 175, 80, 255)
# Mode 2: src = SRC1_COLOR, dst = ONE_MINUS_SRC1_ALPHA (alpha: SRC1_ALPHA, ONE_MINUS_SRC1_ALPHA)
#   out = (0.25*0.5 + 0.5*0.5, 0.5*0.25 + 0.25*0.5, 0.125*0.75 + 0.75*0.5, 0.5*0.5 + 1.0*0.5) = (0.375, 0.25, 0.46875, 0.75) -> (96, 64, 120, 191)
DUAL_SRC_MODE1_REF = (128, 175, 80, 255)
DUAL_SRC_MODE2_REF = (96, 64, 120, 191)
DUAL_SRC_OPAQUE_REF = (0, 255, 0, 255)

TEST_DUAL_SRC_ASM = COMMON_PRELUDE + f'''
W_DS = 64
H_DS = 64
P_DS = 256

BLEND_DS1 = (bt.FACTOR_ONE | (bt.FACTOR_ONE_MINUS_SRC1_COLOR << bt.DEST_FACTOR_SHIFT)) | ((bt.FACTOR_ONE | (bt.FACTOR_ONE_MINUS_SRC1_ALPHA << bt.DEST_FACTOR_SHIFT)) << bt.ALPHA_SHIFT)
BLEND_DS2 = (bt.FACTOR_SRC1_COLOR | (bt.FACTOR_ONE_MINUS_SRC1_ALPHA << bt.DEST_FACTOR_SHIFT)) | ((bt.FACTOR_SRC1_ALPHA | (bt.FACTOR_ONE_MINUS_SRC1_ALPHA << bt.DEST_FACTOR_SHIFT)) << bt.ALPHA_SHIFT)

shader fragment fs_dual_src
	mrt 0, rgba
	mrt 1, rgba
	v0 = 0.25
	v1 = 0.5
	v2 = 0.125
	v3 = 0.5
	v4 = 0.5
	v5 = 0.25
	v6 = 0.75
	v7 = 0.5
	end_shader
end

shader fragment fs_opaque_green
	mrt 0, rgba
	v0 = 0.0
	v1 = 1.0
	v2 = 0.0
	v3 = 1.0
	end_shader
end
''' + COMMON_HELPERS + f'''
align 4
_main:
	do
		let path_arg @ abi.s0, err @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(dev: bt.Device, dd: bt.DeviceDesc, caps: bt.Caps, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rt: bt.Texture, tdesc: bt.TextureDesc, bdesc: bt.GfxBlendDesc, gdesc: bt.GfxDesc, pipe_ds1: bt.Handle, pipe_ds2: bt.Handle, pipe_op: bt.Handle, pipe_bad: bt.Handle, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, rect: bt.Rect, fence: bt.Fence, out_buf: u32[5]), align 16
			path_arg := a0
			err = 0

			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.dd + bt.DeviceDesc.power] = t0:32
			movi @t0:32, bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
			mem64[stack + frame.dd + bt.DeviceDesc.path_cstr] = path_arg
			addr.near @t0, g_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 524288
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 10
				goto .fail
			end

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.caps
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				err = 11
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
			movi @t1:32, bt.CAP_DUAL_SOURCE_BLEND | bt.CAP_SLOT_BLEND
			t0:32 &= t1:32
			if t0:32 ~= t1:32 then
				err = 12
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.device_id]
			mem32[stack + frame.out_buf + 0] = t0:32

			// Allocate IB + VB slab
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, 4096
			addr_stack @a3, frame.vb
			invoke bf.slice_buffer
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, verts_full
			movi @a2, verts_end - verts_full
			invoke smem.copy

			// Create 1 RGBA8 64x64 READBACK render target
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke core._zero
			t0 = W_DS
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = H_DS
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 15
				goto .fail
			end

			// Negative case: FACTOR_SRC1_COLOR with color_count = 2 -> INVALID
			addr_stack @a0, frame.bdesc
			movi @a1, bt.GfxBlendDesc.SIZE
			invoke core._zero
			addr_stack @a0, frame.bdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.bdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_ds
			movi @a2, k_fs_ds_end - k_fs_ds
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 32
			mem32[stack + frame.bdesc + bt.GfxDesc.vb_stride] = t0:32
			t0 = 2
			mem32[stack + frame.bdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.bdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			mem32[stack + frame.bdesc + bt.GfxDesc.color_fmt + 4] = t0:32
			movi @t0:32, bt.GfxBlendDesc.SIZE
			mem32[stack + frame.bdesc + bt.GfxDesc.blend] = t0:32
			movi @t0:32, bt.GFX_FLAG_SLOT_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
			mem32[stack + frame.bdesc + bt.GfxDesc.flags] = t0:32
			movi @t0:32, BLEND_DS2
			mem32[stack + frame.bdesc + bt.GfxBlendDesc.blends + 0] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.pipe_bad
			invoke bf.new_gfx
			movi @t0, bt.Status.INVALID
			if r0 ~= t0 then
				err = 16
				goto .fail
			end

			// Mode 1 pipeline: src = ONE, dst = ONE_MINUS_SRC1_COLOR
			t0 = 1
			mem32[stack + frame.bdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.NONE
			mem32[stack + frame.bdesc + bt.GfxDesc.color_fmt + 4] = t0:32
			movi @t0:32, BLEND_DS1
			mem32[stack + frame.bdesc + bt.GfxBlendDesc.blends + 0] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.pipe_ds1
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 17
				goto .fail
			end

			// Mode 2 pipeline: src = SRC1_COLOR, dst = ONE_MINUS_SRC1_ALPHA
			movi @t0:32, BLEND_DS2
			mem32[stack + frame.bdesc + bt.GfxBlendDesc.blends + 0] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.bdesc
			addr_stack @a2, frame.pipe_ds2
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 18
				goto .fail
			end

			// Normal opaque pipeline (for pipeline-switch check)
			addr_stack @a0, frame.gdesc
			movi @a1, bt.GfxDesc.SIZE
			invoke core._zero
			addr_stack @a0, frame.gdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_op
			movi @a2, k_fs_op_end - k_fs_op
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			t0 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_op
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 19
				goto .fail
			end

			// Prepare reusable Pass clearing rt to dst = (0.5, 0.25, 0.75, 1.0)
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.rt + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			t0 = bt.Store.KEEP
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.store] = t0:32
			movi @t0:32, {f32_hex(0.5)}
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			movi @t0:32, {f32_hex(0.25)}
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_g] = t0:32
			movi @t0:32, {f32_hex(0.75)}
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_b] = t0:32
			movi @t0:32, {f32_hex(1.0)}
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32

			// Prepare reusable Draw
			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 1
			mem32[stack + frame.dr + bt.Draw.instances] = t0:32

			// ---- Pass 1: Mode 1 dual-source blend (full) -> switch to opaque (right half) ----
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 20
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 21
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_ds1]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 22
				goto .fail
			end
			t0 = 32
			mem32[stack + frame.rect + bt.Rect.x] = t0:32
			t0 = 0
			mem32[stack + frame.rect + bt.Rect.y] = t0:32
			t0 = 32
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			t0 = 64
			mem32[stack + frame.rect + bt.Rect.h] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 23
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_op]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 24
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 25
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				err = 26
				goto .fail
			end
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 27
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, 5000000000
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				err = 28
				goto .fail
			end
			a1 = mem64[stack + frame.rt + bt.Texture.cpu_va]
			if a1 == 0 then
				err = 29
				goto .fail
			end
			movi @a2, 32 * P_DS + 16 * 4
			t0:32 = mem32[a1 + a2]
			mem32[stack + frame.out_buf + 4] = t0:32
			movi @a2, 32 * P_DS + 48 * 4
			t0:32 = mem32[a1 + a2]
			mem32[stack + frame.out_buf + 8] = t0:32

			// ---- Pass 2: Mode 2 dual-source blend (full) -> switch to opaque (right half) ----
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 30
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 31
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_ds2]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 32
				goto .fail
			end
			t0 = 32
			mem32[stack + frame.rect + bt.Rect.x] = t0:32
			t0 = 0
			mem32[stack + frame.rect + bt.Rect.y] = t0:32
			t0 = 32
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			t0 = 64
			mem32[stack + frame.rect + bt.Rect.h] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 33
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_op]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 34
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 35
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				err = 36
				goto .fail
			end
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 37
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, 5000000000
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				err = 38
				goto .fail
			end
			a1 = mem64[stack + frame.rt + bt.Texture.cpu_va]
			movi @a2, 32 * P_DS + 16 * 4
			t0:32 = mem32[a1 + a2]
			mem32[stack + frame.out_buf + 12] = t0:32
			movi @a2, 32 * P_DS + 48 * 4
			t0:32 = mem32[a1 + a2]
			mem32[stack + frame.out_buf + 16] = t0:32

			addr_stack @a0, frame.dev
			invoke bf.close
			a0 = 1
			addr_stack @a1, frame.out_buf
			a2 = 20
			invoke osio.write
			r0 = 0
			goto .ret_ok

			.fail:
			r0 := err
			.ret_ok:
		end
		ret
	end

align 16
k_vs:
	emit full_vs as shader_ir
k_vs_end:
align 16
k_fs_ds:
	emit fs_dual_src as shader_ir
k_fs_ds_end:
align 16
k_fs_op:
	emit fs_opaque_green as shader_ir
k_fs_op_end:
''' + COMMON_TAIL


def make_bench_asm(mode: str, warmup: int, iterations: int) -> str:
    total = warmup + iterations
    if mode in ('mrt8', 'mrt4'):
        n_rt = 8 if mode == 'mrt8' else 4
        mrts_decl = '\n'.join(f'\tmrt {i}, rgba' for i in range(n_rt))
        writes = []
        for i in range(n_rt):
            r = 0.2 * ((i % 4) + 1)
            g = 0.2 * (((i + 1) % 4) + 1)
            b = 0.2 * (((i + 2) % 4) + 1)
            writes.append(f'\tv{4*i} = {r:.1f}\n\tv{4*i+1} = {g:.1f}\n\tv{4*i+2} = {b:.1f}\n\tv{4*i+3} = 1.0')
        fs_body = f'shader fragment fs_bench\n{mrts_decl}\n' + '\n'.join(writes) + '\n\tend_shader\nend\n'
        gdesc_type = 'bt.GfxMrt8Desc' if n_rt == 8 else 'bt.GfxDesc'
        pass_type = 'bt.PassMrt8' if n_rt == 8 else 'bt.Pass'
        extra_gdesc = ''
        if n_rt == 8:
            extra_gdesc = '''			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 0] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 4] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 8] = t0:32
			mem32[stack + frame.gdesc + bt.GfxMrt8Desc.extra_color_fmt + 12] = t0:32
			movi @t0:32, bt.GfxMrt8Desc.SIZE
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0:32, bt.GFX_FLAG_SLOT_BLEND
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32'''
        pass_flags = 'bt.PASS_FLAG_MRT8' if n_rt == 8 else '0'
        extra_pass_loop = '''				if idx <u 4 then
					a1 = idx
					a1 <<= 5
					addr_stack @a2, frame.pass + bt.Pass.color
					a2 += a1
				else
					a1 = idx
					a1 -= 4
					a1 <<= 5
					addr_stack @a2, frame.pass + bt.PassMrt8.extra_color
					a2 += a1
				end''' if n_rt == 8 else '''				a1 = idx
				a1 <<= 5
				addr_stack @a2, frame.pass + bt.Pass.color
				a2 += a1'''
    elif mode in ('dual_src', 'std_alpha'):
        n_rt = 1
        gdesc_type = 'bt.GfxBlendDesc' if mode == 'dual_src' else 'bt.GfxDesc'
        pass_type = 'bt.Pass'
        pass_flags = '0'
        if mode == 'dual_src':
            fs_body = '''shader fragment fs_bench
	mrt 0, rgba
	mrt 1, rgba
	v0 = 0.25
	v1 = 0.5
	v2 = 0.125
	v3 = 0.5
	v4 = 0.5
	v5 = 0.25
	v6 = 0.75
	v7 = 0.5
	end_shader
end
'''
            extra_gdesc = '''			movi @t0:32, bt.GfxBlendDesc.SIZE
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0:32, bt.GFX_FLAG_SLOT_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			movi @t0:32, (bt.FACTOR_ONE | (bt.FACTOR_ONE_MINUS_SRC1_COLOR << bt.DEST_FACTOR_SHIFT)) | ((bt.FACTOR_ONE | (bt.FACTOR_ONE_MINUS_SRC1_ALPHA << bt.DEST_FACTOR_SHIFT)) << bt.ALPHA_SHIFT)
			mem32[stack + frame.gdesc + bt.GfxBlendDesc.blends + 0] = t0:32'''
        else:
            fs_body = '''shader fragment fs_bench
	mrt 0, rgba
	v0 = 0.25
	v1 = 0.5
	v2 = 0.125
	v3 = 0.5
	end_shader
end
'''
            extra_gdesc = '''			t0 = bt.Blend.ALPHA
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32'''
        extra_pass_loop = '''				addr_stack @a2, frame.pass + bt.Pass.color'''
    else:
        raise ValueError(mode)

    color_fmts = '\n'.join(
        f'\t\t\tmem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + {4*i}] = t0:32'
        for i in range(min(n_rt, 4))
    )
    return COMMON_PRELUDE + '\n' + fs_body + COMMON_HELPERS + f'''
align 4
_main:
	do
		let path_arg @ abi.s0, err @ abi.s1, idx @ abi.s2, tstart @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dev: bt.Device, dd: bt.DeviceDesc, caps: bt.Caps, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rts: bt.Texture[{n_rt}], tdesc: bt.TextureDesc, gdesc: {gdesc_type}, pipe: bt.Handle, cmd: bt.Cmd, pass: {pass_type}, dr: bt.Draw, fence: bt.Fence, out_buf: u64[2]), align 16
			path_arg := a0
			err = 0

			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.dd + bt.DeviceDesc.power] = t0:32
			movi @t0:32, bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
			mem64[stack + frame.dd + bt.DeviceDesc.path_cstr] = path_arg
			addr.near @t0, g_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 524288
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				err = 10
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.caps
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				err = 11
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.device_id]
			mem32[stack + frame.out_buf + 8] = t0:32

			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, 4096
			addr_stack @a3, frame.vb
			invoke bf.slice_buffer
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, verts_full
			movi @a2, verts_end - verts_full
			invoke smem.copy

			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke core._zero
			movi @t0:32, 256
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.GPU
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			idx = 0
			while idx <u {n_rt} do
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.tdesc
				t0 = idx
				t0 <<= 4
				t1 := t0
				t0 <<= 1
				t0 += t1
				addr_stack @a2, frame.rts
				a2 += t0
				invoke bf.new_texture
				if r0 ~= bt.Status.OK then
					err = 15
					goto .fail
				end
				idx += 1
			end

			addr_stack @a0, frame.gdesc
			movi @a1, {gdesc_type}.SIZE
			invoke core._zero
			addr_stack @a0, frame.gdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs
			movi @a2, k_fs_end - k_fs
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			t0 = {n_rt}
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
{color_fmts}
{extra_gdesc}
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 16
				goto .fail
			end

			addr_stack @a0, frame.pass
			movi @a1, {pass_type}.SIZE
			invoke core._zero
			idx = 0
			while idx <u {n_rt} do
				t0 = idx
				t0 <<= 4
				t1 := t0
				t0 <<= 1
				t0 += t1
				addr_stack @a0, frame.rts
				a0 += t0
				t1 = mem64[a0 + bt.Texture.handle]
{extra_pass_loop}
				mem64[a2 + bt.Attach.tex] = t1
				t0 = bt.Load.CLEAR
				mem32[a2 + bt.Attach.load] = t0:32
				t0 = bt.Store.KEEP
				mem32[a2 + bt.Attach.store] = t0:32
				movi @t0:32, {f32_hex(0.5)}
				mem32[a2 + bt.Attach.clear_r] = t0:32
				movi @t0:32, {f32_hex(0.25)}
				mem32[a2 + bt.Attach.clear_g] = t0:32
				movi @t0:32, {f32_hex(0.75)}
				mem32[a2 + bt.Attach.clear_b] = t0:32
				movi @t0:32, {f32_hex(1.0)}
				mem32[a2 + bt.Attach.clear_a] = t0:32
				idx += 1
			end
			t0 = {n_rt}
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = {pass_flags}
			mem32[stack + frame.pass + bt.Pass.flags] = t0:32

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 1
			mem32[stack + frame.dr + bt.Draw.instances] = t0:32

			movi @idx, {total}
			tstart = 0
			.loop:
			movi @t0, {iterations}
			if idx == t0 then
				invoke ostime.clock_monotonic_ns
				tstart := r0
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 20
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 21
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 22
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 23
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				err = 24
				goto .fail
			end
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 25
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, 5000000000
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				err = 26
				goto .fail
			end
			idx -= 1
			if idx ~= 0 then
				goto .loop
			end

			invoke ostime.clock_monotonic_ns
			r0 -= tstart
			mem64[stack + frame.out_buf + 0] = r0
			t0 = 0
			mem32[stack + frame.out_buf + 12] = t0:32

			addr_stack @a0, frame.dev
			invoke bf.close
			a0 = 1
			addr_stack @a1, frame.out_buf
			a2 = 16
			invoke osio.write
			r0 = 0
			goto .ret_ok

			.fail:
			r0 := err
			.ret_ok:
		end
		ret
	end

align 16
k_vs:
	emit full_vs as shader_ir
k_vs_end:
align 16
k_fs:
	emit fs_bench as shader_ir
k_fs_end:
''' + COMMON_TAIL


def build_and_check(directory: Path, name: str, source: str) -> Path:
    asm = directory / f'{name}.asm'
    binary = directory / name
    asm.write_text(source)
    chk = subprocess.run([compiler, 'check', '--target', 'sysv_x64', '--profile', 'fast', str(asm)],
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if chk.returncode != 0:
        sys.stderr.write(chk.stdout)
        sys.exit(f'{name}: sapphire check failed ({chk.returncode})')
    bld = subprocess.run([compiler, 'build', '--target', 'sysv_x64', str(asm), '-o', str(binary)],
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if bld.returncode != 0:
        sys.stderr.write(bld.stdout)
        sys.exit(f'{name}: sapphire build failed ({bld.returncode})')
    binary.chmod(0o700)
    print(f'  BUILT & CHECKED: {name}')
    return binary


def select_gpus() -> list[str]:
    if args.all_gpus:
        nodes = sorted(
            str(p) for p in Path('/dev/dri').glob('renderD*')
            if os.access(p, os.R_OK)
        )
        if not nodes:
            sys.exit('FAIL: --all-gpus requested but no readable /dev/dri/renderD* nodes found')
        return nodes
    explicit = args.render_node or os.environ.get('AMDGPU_RENDER_NODE', '')
    return [explicit]


def run_test_a(binary: Path, node: str) -> int:
    cmd = [str(binary)] + ([node] if node else [])
    res = subprocess.run(cmd, stdout=subprocess.PIPE)
    if res.returncode != 0 or len(res.stdout) != 36:
        sys.exit(f'FAIL [Test A / 8-MRT] ({node or "default"}): exit={res.returncode}, bytes={len(res.stdout)}/36')
    dev_id, *pixels = struct.unpack('<I8I', res.stdout)
    for slot, (got_word, want) in enumerate(zip(pixels, MRT8_EXPECTED)):
        got = unpack_rgba8(got_word)
        if got != want:
            sys.exit(
                f'FAIL [Test A / 8-MRT] (AMD {dev_id:#06x} {node or "default"}): '
                f'MRT{slot} expected RGBA={want} ({pack_rgba8(*want):#010x}), '
                f'got RGBA={got} ({got_word:#010x})'
            )
    print(f'  PASS [Test A / 8-MRT]: AMD {dev_id:#06x} — all 8 MRTs bit-exact (MRT0..3 opaque, '
          f'MRT4..7 ADD/SUB/MIN-MAX/RSUB + NO_B/NO_R/NO_G/NO_A masks, negative color_count=5/9 -> INVALID)')
    return dev_id


def run_test_b(binary: Path, node: str) -> int:
    cmd = [str(binary)] + ([node] if node else [])
    res = subprocess.run(cmd, stdout=subprocess.PIPE)
    if res.returncode != 0 or len(res.stdout) != 20:
        sys.exit(f'FAIL [Test B / Dual-Source] ({node or "default"}): exit={res.returncode}, bytes={len(res.stdout)}/20')
    dev_id, ds1_w, op1_w, ds2_w, op2_w = struct.unpack('<5I', res.stdout)
    checks = [
        ('Mode 1 (ONE, ONE_MINUS_SRC1_COLOR)', ds1_w, DUAL_SRC_MODE1_REF, 1),
        ('Mode 1 -> opaque switch', op1_w, DUAL_SRC_OPAQUE_REF, 0),
        ('Mode 2 (SRC1_COLOR, ONE_MINUS_SRC1_ALPHA)', ds2_w, DUAL_SRC_MODE2_REF, 1),
        ('Mode 2 -> opaque switch', op2_w, DUAL_SRC_OPAQUE_REF, 0),
    ]
    for label, got_w, want, tol in checks:
        got = unpack_rgba8(got_w)
        if any(abs(a - b) > tol for a, b in zip(got, want)):
            sys.exit(
                f'FAIL [Test B / Dual-Source] (AMD {dev_id:#06x} {node or "default"}): '
                f'{label} expected RGBA={want} (±{tol}), got RGBA={got} ({got_w:#010x}) '
                f'[all: ds1={unpack_rgba8(ds1_w)}, op1={unpack_rgba8(op1_w)}, '
                f'ds2={unpack_rgba8(ds2_w)}, op2={unpack_rgba8(op2_w)}]'
            )
    print(f'  PASS [Test B / Dual-Source]: AMD {dev_id:#06x} — Mode 1={unpack_rgba8(ds1_w)}, '
          f'Mode 2={unpack_rgba8(ds2_w)}, opaque switch exact, negative color_count=2 -> INVALID')
    return dev_id


def run_bench_pair(name_a: str, bin_a: Path, name_b: str, bin_b: Path, node: str, dev_id: int) -> None:
    times_a: list[float] = []
    times_b: list[float] = []
    for r in range(args.rounds):
        order = [(name_a, bin_a, times_a), (name_b, bin_b, times_b)]
        if r % 2 == 1:
            order.reverse()
        for label, binary, sink in order:
            cmd = [str(binary)] + ([node] if node else [])
            res = subprocess.run(cmd, stdout=subprocess.PIPE)
            if res.returncode != 0 or len(res.stdout) != 16:
                sys.exit(f'FAIL [Bench {label}] ({node or "default"}): exit={res.returncode}, bytes={len(res.stdout)}/16')
            elapsed_ns, cur_dev, _ = struct.unpack('<QII', res.stdout)
            if cur_dev != dev_id:
                sys.exit(f'FAIL [Bench {label}]: adapter changed {dev_id:#06x} -> {cur_dev:#06x}')
            sink.append(elapsed_ns / args.iterations / 1000.0)
    med_a = statistics.median(times_a)
    med_b = statistics.median(times_b)
    ratio = statistics.median(a / b for a, b in zip(times_a, times_b))
    print(f'  BENCH (AMD {dev_id:#06x}, 256x256, {args.warmup}w+{args.iterations}i x {args.rounds} paired rounds):')
    print(f'    {name_a:16s}: median = {med_a:7.2f} us/frame ({med_a / 1000.0:.4f} ms/frame)')
    print(f'    {name_b:16s}: median = {med_b:7.2f} us/frame ({med_b / 1000.0:.4f} ms/frame)')
    print(f'    paired ratio ({name_a} / {name_b}): {ratio:.3f}x')


with tempfile.TemporaryDirectory(prefix='test_amd_mrt8_dual_src.') as tmp:
    tmp_dir = Path(tmp)
    print('=== [1] Offline Build & Contract Check (sysv_x64, SHADER_IR mrt 0..7) ===')
    bin_mrt8 = build_and_check(tmp_dir, 'test_mrt8', TEST_MRT8_ASM)
    bin_dual = build_and_check(tmp_dir, 'test_dual_src', TEST_DUAL_SRC_ASM)
    bin_b_mrt8 = build_and_check(tmp_dir, 'bench_mrt8', make_bench_asm('mrt8', args.warmup, args.iterations))
    bin_b_mrt4 = build_and_check(tmp_dir, 'bench_mrt4', make_bench_asm('mrt4', args.warmup, args.iterations))
    bin_b_ds = build_and_check(tmp_dir, 'bench_dual_src', make_bench_asm('dual_src', args.warmup, args.iterations))
    bin_b_alpha = build_and_check(tmp_dir, 'bench_std_alpha', make_bench_asm('std_alpha', args.warmup, args.iterations))

    if not args.run:
        print('OFFLINE_BUILD_OK (pass --run to execute on live AMD GPU, --run --all-gpus for all render nodes)')
        sys.exit(0)

    gpus = select_gpus()
    for node in gpus:
        label = node if node else 'default AMD adapter'
        print(f'=== [2] Live AMD Execution: {label} ===')
        dev_a = run_test_a(bin_mrt8, node)
        dev_b = run_test_b(bin_dual, node)
        if dev_a != dev_b:
            sys.exit(f'FAIL: adapter mismatch between Test A ({dev_a:#06x}) and Test B ({dev_b:#06x})')
        if not args.no_bench:
            run_bench_pair('8-MRT opaque', bin_b_mrt8, '4-MRT opaque', bin_b_mrt4, node, dev_a)
            run_bench_pair('dual-src blend', bin_b_ds, 'std alpha blend', bin_b_alpha, node, dev_a)

    print('AMD_MRT8_DUAL_SRC_ALL_OK')
PY
