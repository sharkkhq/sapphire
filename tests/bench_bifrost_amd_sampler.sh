#!/usr/bin/env bash
# Default: generate and build only. Use --run on a Linux x86-64 AMD RDNA host.
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec python3 - "$ROOT" "$@" <<'PY'
import argparse
import itertools
import math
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
    prog='tests/bench_bifrost_amd_sampler.sh',
    allow_abbrev=False,
    description='Build matched AMD live sampling variants offline; only --run executes GPU work.',
)
mode = parser.add_mutually_exclusive_group()
mode.add_argument('--compare', action='store_true', help='verify comparison functions and compare filtered shadows against four taps')
mode.add_argument('--gather', action='store_true', help='compare gather, four point samples and explicit LOD zero')
parser.add_argument('--run', action='store_true', help='time record + clear + draw + submit + fence wait')
parser.add_argument('--memory', choices=('readback', 'mapped-gpu'), default='readback')
parser.add_argument('--power', choices=('low', 'high'), default='high')
parser.add_argument('--instances', type=int, default=1, help='overlapping fullscreen instances per draw (default 1)')
parser.add_argument('--warmup', type=int, default=10, help='untimed frames per batch (default 10)')
parser.add_argument('--iterations', type=int, default=100, help='timed frames per batch (default 100)')
parser.add_argument('--rounds', type=int, default=10, help='batches per variant (default 10)')
args = parser.parse_args()

if not 1 <= args.instances < (1 << 32):
    parser.error('--instances must be a positive u32')
if args.warmup < 0 or args.iterations < 1 or args.rounds < 1:
    parser.error('warmup must be nonnegative; iterations and rounds must be positive')
if args.warmup + args.iterations >= (1 << 64):
    parser.error('frame count must fit a u64')
if args.run and (platform.system(), platform.machine()) != ('Linux', 'x86_64'):
    parser.error('--run requires Linux x86-64')

RT_W = 1024
RT_H = 1024
TEX_W = 512
TEX_H = 512
# Fullscreen quad covering [-1,1]^2 with UV in [-2, 6]^2 (span = 8.0).
# On a 1024x1024 RT sampling a 512x512 10-mip texture, du/dx = dv/dy = 8/1024 = 1/128,
# so texels/pixel = 512/128 = 4.0 and raw LOD = log2(4.0) = 2.0 everywhere.
QUAD_VERTS = [
    (-1.0,  1.0, -2.0, -2.0),
    ( 1.0,  1.0,  6.0, -2.0),
    ( 1.0, -1.0,  6.0,  6.0),
    (-1.0,  1.0, -2.0, -2.0),
    ( 1.0, -1.0,  6.0,  6.0),
    (-1.0, -1.0, -2.0,  6.0),
]
QUAD_ASM = '\n'.join(
    '\tdword ' + ', '.join(hex(w) for w in struct.unpack('<4I', struct.pack('<4f', *v)))
    for v in QUAD_VERTS
)

# Four verification points well inside quadrant centers (raw LOD = 2.0):
#   P0 (288, 288): u =  0.2539, v =  0.2539 (in-bounds TL quadrant)
#   P1 (416, 288): u =  1.2539, v =  0.2539 (U > 1 out-of-bounds, V in-bounds)
#   P2 (288, 416): u =  0.2539, v =  1.2539 (U in-bounds, V > 1 out-of-bounds)
#   P3 (224, 224): u = -0.2461, v = -0.2461 (U < 0 and V < 0 out-of-bounds)
PROBE_COORDS = ((288, 288), (416, 288), (288, 416), (224, 224))


def mip_px(mip, g, b):
    return (32 + 24 * mip, g, b, 255)


# Each variant specifies (filter_expr, wrap_expr, [expected (R,G,B,A) at P0..P3]).
CASES = {
    'default': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT',
        [mip_px(2, 64, 64), mip_px(2, 64, 64), mip_px(2, 64, 64), mip_px(2, 192, 192)],
    ),
    'split_uv': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT | ((bt.WRAP_CLAMP + 1) << bt.WRAP_V_SHIFT)',
        [mip_px(2, 64, 64), mip_px(2, 64, 64), mip_px(2, 64, 192), mip_px(2, 192, 64)],
    ),
    'border_trans': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT | ((bt.WRAP_BORDER + 1) << bt.WRAP_V_SHIFT) | (bt.BORDER_TRANSPARENT_BLACK << bt.WRAP_BORDER_SHIFT)',
        [mip_px(2, 64, 64), mip_px(2, 64, 64), (0, 0, 0, 0), (0, 0, 0, 0)],
    ),
    'border_black': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT | ((bt.WRAP_BORDER + 1) << bt.WRAP_V_SHIFT) | (bt.BORDER_OPAQUE_BLACK << bt.WRAP_BORDER_SHIFT)',
        [mip_px(2, 64, 64), mip_px(2, 64, 64), (0, 0, 0, 255), (0, 0, 0, 255)],
    ),
    'border_white': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT | ((bt.WRAP_BORDER + 1) << bt.WRAP_V_SHIFT) | (bt.BORDER_OPAQUE_WHITE << bt.WRAP_BORDER_SHIFT)',
        [mip_px(2, 64, 64), mip_px(2, 64, 64), (255, 255, 255, 255), (255, 255, 255, 255)],
    ),
    'lod_clamp': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT | bt.WRAP_LOD_RANGE | ((3 << 8) << bt.WRAP_MIN_LOD_SHIFT) | ((4 << 8) << bt.WRAP_MAX_LOD_SHIFT)',
        [mip_px(3, 64, 64), mip_px(3, 64, 64), mip_px(3, 64, 64), mip_px(3, 192, 192)],
    ),
    'lod_bias_pos': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR | (512 << bt.FILTER_LOD_BIAS_SHIFT)',
        'bt.WRAP_REPEAT',
        [mip_px(4, 64, 64), mip_px(4, 64, 64), mip_px(4, 64, 64), mip_px(4, 192, 192)],
    ),
    'lod_bias_neg': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR | (0x3e00 << bt.FILTER_LOD_BIAS_SHIFT)',
        'bt.WRAP_REPEAT',
        [mip_px(0, 64, 64), mip_px(0, 64, 64), mip_px(0, 64, 64), mip_px(0, 192, 192)],
    ),
    # Same sampled level as -2 bias, without bias arithmetic.
    'lod_zero': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR',
        'bt.WRAP_REPEAT | bt.WRAP_LOD_RANGE',
        [mip_px(0, 64, 64), mip_px(0, 64, 64), mip_px(0, 64, 64), mip_px(0, 192, 192)],
    ),
    'combined': (
        'bt.FILTER_LINEAR_MIPMAP_LINEAR | (512 << bt.FILTER_LOD_BIAS_SHIFT)',
        'bt.WRAP_MIRROR | ((bt.WRAP_BORDER + 1) << bt.WRAP_V_SHIFT) | (bt.BORDER_OPAQUE_WHITE << bt.WRAP_BORDER_SHIFT) | bt.WRAP_LOD_RANGE | ((1 << 8) << bt.WRAP_MIN_LOD_SHIFT) | ((3 << 8) << bt.WRAP_MAX_LOD_SHIFT)',
        [mip_px(3, 64, 64), mip_px(3, 192, 64), (255, 255, 255, 255), (255, 255, 255, 255)],
    ),
}

sample = '(v0, v1, v2, v3) = sample2d(tex0, v4, v5)'
shaders = {}
if args.gather or args.compare:
    # XOR the low bits of every channel with x/y parity so permutations cannot pass.
    # At mip 0 all probes are at even integer texel boundaries. At mip 2
    # they are at the centers of even texels. Gather order is BL, BR, TR, TL.
    def probes(level, channel=None):
        pixels = [mip_px(level, q, q + 32) for q in (64, 64, 64, 192)]
        if channel is None:
            return pixels
        parity = (1, 0, 2, 3) if level == 0 else (2, 3, 1, 0)
        return [tuple(pixel[channel] ^ p for p in parity) for pixel in pixels]

    point = 'bt.FILTER_NEAREST_MIPMAP_NEAREST'
    CASES = {'default': (point, 'bt.WRAP_REPEAT', probes(2)),
             'sample_lz': (point, 'bt.WRAP_REPEAT', probes(0)),
             'sample_clamp': (point, 'bt.WRAP_LOD_RANGE', probes(0))}
    shaders['sample_lz'] = sample.replace('sample2d', 'sample2d_lz')
    for level, op in ((0, 'gather2d_lz'), (2, 'gather2d')):
        for component, channel in enumerate('rgba'):
            name = f'{op}_{channel}'
            CASES[name] = (point, 'bt.WRAP_REPEAT', probes(level, component))
            shaders[name] = f'(v0, v1, v2, v3) = {op}(tex0, v4, v5, {component})'
    CASES['border'] = (point, 'bt.WRAP_BORDER | (bt.BORDER_OPAQUE_WHITE << bt.WRAP_BORDER_SHIFT)',
                       [probes(0, 0)[0]] + [(255,) * 4] * 3)
    shaders['border'] = shaders['gather2d_lz_r']
    # Consume the fourth gathered component before overwriting both coordinates.
    CASES['mixed'] = (point, 'bt.WRAP_REPEAT', [(35, 80, 34, 81)] * 4)
    shaders['mixed'] = '''(v8, v9, v10, v11) = gather2d_lz(tex0, v4, v5, 0)
	v0 = v11
	(v4, v5, v6, v7) = gather2d(tex0, v4, v5, 0)
	v1 = v7
	v2 = v10
	v3 = v6'''
    CASES['four_points'] = CASES['gather2d_lz_r']
    # +/- half a base-level texel (1/1024) lands on the four texel centers.
    four_points = '''v6 = 981467136
	v7 = fsub(v4, v6)
	v8 = fadd(v4, v6)
	v9 = fsub(v5, v6)
	v10 = fadd(v5, v6)
	(v0, v1, v2, v3) = {op}(tex0, v7, v10{ref})
	(v12, v13, v14, v15) = {op}(tex0, v8, v10{ref})
	(v16, v17, v18, v19) = {op}(tex0, v8, v9{ref})
	(v20, v21, v22, v23) = {op}(tex0, v7, v9{ref})
	v1 = v12
	v2 = v16
	v3 = v20'''
    shaders['four_points'] = four_points.format(op='sample2d_lz', ref='')

if args.compare:
    # Mip zero stores parity / 4 as R32F, higher mips store 1.0. In gather
    # order a reference of 0.25 encounters equal, smaller and larger depths.
    taps = four_points.format(op='sample2d_c_lz', ref=', v24')
    CASES, shaders = {}, {}
    def shadow(name, comparison, body, expected, filtering=point, reference=0):
        CASES[name] = (f'{filtering} | bt.FILTER_COMPARE_{comparison.upper()}',
                       'bt.WRAP_REPEAT', [expected] * 4)
        shaders[name] = f'v24 = {reference}\n\t' + body

    gather = '(v0, v1, v2, v3) = gather2d_c_lz(tex0, v4, v5, v24)'
    hits = (255, 0, 255, 255)
    shadow('default', 'less', taps, hits)
    for name, equal, greater, less in (('never', 0, 0, 0), ('less', 0, 0, 1), ('equal', 1, 0, 0),
            ('lequal', 1, 0, 1), ('greater', 0, 1, 0), ('not_equal', 0, 1, 1), ('gequal', 1, 1, 0), ('always', 1, 1, 1)):
        shadow(name, name, gather, tuple(255 * value for value in (equal, greater, less, less)), reference=1048576000)
    shadow('implicit_gather', 'less', gather.replace('_lz', ''), (255,) * 4)
    shadow('gather_four', 'less', gather, hits)
    # The reference alone must trigger a VM wait. Separately alias it with the result.
    shaders['less'] = shaders['less'].replace('v24', 'v0')
    CASES['dependent'] = CASES['gather_four']
    shaders['dependent'] = '(v8, v9, v10, v11) = sample2d_lz(tex0, v4, v5)\n\t' + gather.replace('v24', 'v8')
    splat = '\n\tv1 = v0\n\tv2 = v0\n\tv3 = v0'
    average = '''
	v0 = fadd(v0, v1)
	v2 = fadd(v2, v3)
	v0 = fadd(v0, v2)
	v6 = 1048576000
	v0 = fmul(v0, v6)''' + splat
    shadow('four_tap_pcf', 'less', taps + average, (191,) * 4)
    shadow('gather_pcf', 'less', gather + average, (191,) * 4)
    filtered = gather.replace('gather2d', 'sample2d') + splat
    shadow('hardware_pcf', 'less', filtered, (191,) * 4, 'bt.FILTER_LINEAR_MIPMAP_NEAREST')
    shadow('implicit_pcf', 'less', filtered.replace('_lz', ''), (255,) * 4, 'bt.FILTER_LINEAR_MIPMAP_NEAREST')

RT_MEM_EXPR = 'bt.Mem.GPU | bt.Mem.UPLOAD' if args.memory == 'mapped-gpu' else 'bt.Mem.GPU | bt.Mem.READBACK'
POWER_EXPR = 'bt.Power.' + args.power.upper()

ASM_TEMPLATE = '''import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/os/time.asm" as ostime
import "std/bifrost/types.asm" as bt
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

shader vertex samp_vs
	v8 = in_pos.z
	v9 = in_pos.w
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = 0
	v7 = 1065353216
	end_shader
end

shader fragment samp_fs
	texture tex0 @ 0
	v4 = bary(0)
	v5 = bary_last(1)
	(v0, v1, v2, v3) = sample2d(tex0, v4, v5)
	end_shader
end

align 4
quad_verts:
QUAD_ASM
DEPTH_VALUES

// Fill w*h RGBA8 pixels encoding mip level in R and 2x2 UV quadrants in G (U) and B (V).
// a0 = dst, a1 = w, a2 = h, a3 = mip
align 4
_fill_mip:
	do
		let dst @ abi.s0, w @ abi.s1, h @ abi.s2, y @ abi.s3, x @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(r_base: u32, half_w: u32, half_h: u32, row_base: u32), align 16
			dst := a0
			w := a1
			h := a2
			// r_base = (32 + mip * 24) | 0xFF000000
			t0:32 = a3:32
			t1:32 = t0:32
			t0:32 <<= 4
			t1:32 <<= 3
			t0:32 += t1:32
			t0:32 += 32
			movi @t1:32, 0xFF000000
			t0:32 |= t1:32
			mem32[stack + frame.r_base] = t0:32
			t0:32 = w:32
			t0:32 >>= 1
			mem32[stack + frame.half_w] = t0:32
			t0:32 = h:32
			t0:32 >>= 1
			mem32[stack + frame.half_h] = t0:32
			y = 0
			.row:
			if y:32 >=u h:32 then
				goto .done
			end
			t0:32 = mem32[stack + frame.r_base]
			t1:32 = mem32[stack + frame.half_h]
			if y:32 <u t1:32 then
				movi @t1:32, 64 << 16
			else
				movi @t1:32, 192 << 16
			end
			t0:32 |= t1:32
			mem32[stack + frame.row_base] = t0:32
			x = 0
			.col:
			if x:32 >=u w:32 then
				goto .next_row
			end
			t0:32 = mem32[stack + frame.row_base]
			t1:32 = mem32[stack + frame.half_w]
			if x:32 <u t1:32 then
				movi @t1:32, 64 << 8
			else
				movi @t1:32, 192 << 8
			end
			t0:32 |= t1:32
			TEXEL_PARITY
			mem32[dst] = t0:32
			dst += 4
			x += 1
			goto .col
			.next_row:
			y += 1
			goto .row
			.done:
		end
		ret
	end

align 4
_start:
	do
		let err @ abi.s0, p0 @ abi.s1, p1 @ abi.s2, mip @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(dev: bt.Device, dd: bt.DeviceDesc, caps: bt.Caps, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, tbl: bt.Buffer, rt: bt.Texture, tex: bt.Texture, tdesc: bt.TextureDesc, lay: bt.MipLayout, up: bt.TexMipUpload, bind: bt.TexBinding, gdesc: bt.GfxDesc, pipe: bt.Handle, cmd: bt.Cmd, pass: bt.Pass, vp: bt.Viewport, dr: bt.Draw, fence: bt.Fence, result: u64[4]), align 16
			err = 0

			addr_stack @a0, frame.dd
			a1 = 0
			movi @a2, bt.DeviceDesc.SIZE
			invoke smem.set
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0 = POWER_EXPR
			mem32[stack + frame.dd + bt.DeviceDesc.power] = t0:32
			movi @t0:32, bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
			addr.near @t0, g_arena
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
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
			movi @t1:32, bt.CAP_SAMPLER_STATE
			t0:32 &= t1:32
			if t0:32 == 0 then
				err = 110
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.device_id]
			mem32[stack + frame.result + 24] = t0:32

			// Allocate slab for IB (64 KiB) + VB (4 KiB) + tex descriptor table (4 KiB)
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.GPU
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 12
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
			addr_stack @a0, frame.slab
			movi @a1, 73728
			movi @a2, 4096
			addr_stack @a3, frame.tbl
			invoke bf.slice_buffer
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, quad_verts
			a2 = 96
			invoke smem.copy

			// Create 1024x1024 BGRA8 render target
			addr_stack @a0, frame.tdesc
			a1 = 0
			movi @a2, bt.TextureDesc.SIZE
			invoke smem.set
			movi @t0:32, RT_W
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			movi @t0:32, RT_H
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = RT_MEM_EXPR
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			t0 = 1
			mem32[stack + frame.tdesc + bt.TextureDesc.mip_levels] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 13
				goto .fail
			end

			// Create 512x512 SOURCE_FORMAT 10-mip texture
			addr_stack @a0, frame.tdesc
			a1 = 0
			movi @a2, bt.TextureDesc.SIZE
			invoke smem.set
			movi @t0:32, TEX_W
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			movi @t0:32, TEX_H
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.SOURCE_FORMAT
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.UPLOAD | bt.Mem.GPU
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			movi @t0:32, bt.MIP_LEVELS_AUTO
			mem32[stack + frame.tdesc + bt.TextureDesc.mip_levels] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.tex
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end

			// Upload all mip levels
			mip = 0
			.upload_mip:
			t0:32 = mem32[stack + frame.tex + bt.Texture.mip_levels]
			if mip:32 >=u t0:32 then
				goto .mips_done
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tex
			a2 := mip
			addr_stack @a3, frame.lay
			invoke bf.tex_mip_layout
			if r0 ~= bt.Status.OK then
				err = 15
				goto .fail
			end
			addr.near @a0, g_scratch
			a1:32 = mem32[stack + frame.lay + bt.MipLayout.width]
			a2:32 = mem32[stack + frame.lay + bt.MipLayout.height]
			a3 := mip
			invoke _fill_mip
			addr.near @t0, g_scratch
			mem64[stack + frame.up + bt.TexMipUpload.src_ptr] = t0
			t0:32 = mem32[stack + frame.lay + bt.MipLayout.width]
			t0:32 <<= 2
			mem32[stack + frame.up + bt.TexMipUpload.src_pitch] = t0:32
			mem32[stack + frame.up + bt.TexMipUpload.mip_level] = mip:32
			t0 = 0
			mem64[stack + frame.up + bt.TexMipUpload.dst_override] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tex
			addr_stack @a2, frame.up
			invoke bf.upload_tex_mip
			if r0 ~= bt.Status.OK then
				err = 16
				goto .fail
			end
			mip += 1
			goto .upload_mip
			.mips_done:

			// Write single texture + sampler descriptor table for this variant
			addr_stack @t0, frame.tex
			mem64[stack + frame.bind + bt.TexBinding.tex] = t0
			movi @t0:32, FILTER_EXPR
			mem32[stack + frame.bind + bt.TexBinding.filter] = t0:32
			movi @t0:32, WRAP_EXPR
			mem32[stack + frame.bind + bt.TexBinding.wrap] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tbl
			addr_stack @a2, frame.bind
			a3 = 1
			invoke bf.write_tex_table
			if r0 ~= bt.Status.OK then
				err = 17
				goto .fail
			end

			// Build graphics pipeline (vb_stride = 16: x, y, u, v)
			addr_stack @a0, frame.gdesc
			a1 = 0
			movi @a2, bt.GfxDesc.SIZE
			invoke smem.set
			addr.near @t0, k_vs
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, k_vs.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			movi @t0:32, k_vs.FULLREGS
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_vs.CONSTVEC4S
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_fs
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, k_fs.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			movi @t0:32, k_fs.FULLREGS
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
			movi @t0:32, k_fs.CONSTVEC4S
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.const_vec4s] = t0:32
			t0 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt] = t0:32
			t0 = bt.Cull.NONE
			mem32[stack + frame.gdesc + bt.GfxDesc.cull] = t0:32
			t0 = 16
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 18
				goto .fail
			end

			// Prepare reusable pass, viewport, and draw descriptors
			addr_stack @a0, frame.pass
			a1 = 0
			movi @a2, bt.Pass.SIZE
			invoke smem.set
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			// Non-black sentinel clear color (0.5, 0.25, 0.75, 1.0) so border black/trans is distinct
			movi @t0:32, 0x3f000000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			movi @t0:32, 0x3e800000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_g] = t0:32
			movi @t0:32, 0x3f400000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_b] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32

			t0 = 0
			mem32[stack + frame.vp + bt.Viewport.x] = t0:32
			mem32[stack + frame.vp + bt.Viewport.y] = t0:32
			movi @t0:32, RT_W
			mem32[stack + frame.vp + bt.Viewport.w] = t0:32
			movi @t0:32, RT_H
			mem32[stack + frame.vp + bt.Viewport.h] = t0:32

			addr_stack @a0, frame.dr
			a1 = 0
			movi @a2, bt.Draw.SIZE
			invoke smem.set
			t0 = mem64[stack + frame.pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 16
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 6
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			movi @t0:32, INSTANCES_EXPR
			mem32[stack + frame.dr + bt.Draw.instances] = t0:32
			t0 = mem64[stack + frame.tbl + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.tex_table_va] = t0

			// Timed frame loop: record + clear + draw + submit + fence wait
			movi @p0, TOTAL_FRAMES
			.next_frame:
			movi @t0, TIMED_FRAMES
			if p0 == t0 then
				invoke ostime.clock_monotonic_ns
				p1 := r0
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
			a1 = mem64[stack + frame.pipe]
			invoke bf.bind
			if r0 ~= bt.Status.OK then
				err = 22
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.vp
			invoke bf.viewport
			if r0 ~= bt.Status.OK then
				err = 23
				goto .fail
			end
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
			a1 = bt.BARRIER_TO_HOST
			invoke bf.barrier
			if r0 ~= bt.Status.OK then
				err = 29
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
			p0 -= 1
			if p0 ~= 0 then
				goto .next_frame
			end

			invoke ostime.clock_monotonic_ns
			r0 -= p1
			mem64[stack + frame.result] = r0

			// Read back the four probe pixels from the rendered surface
			p0 = mem64[stack + frame.rt + bt.Texture.cpu_va]
			if p0 == 0 then
				err = 30
				goto .fail
			end
			p1:32 = mem32[stack + frame.rt + bt.Texture.pitch]
			// P0: (288, 288)
			movi @t0, 288
			t0 *= p1
			movi @t1, 288 * 4
			t0 += t1
			t0:32 = mem32[p0 + t0]
			mem32[stack + frame.result + 8] = t0:32
			// P1: (416, 288)
			movi @t0, 288
			t0 *= p1
			movi @t1, 416 * 4
			t0 += t1
			t0:32 = mem32[p0 + t0]
			mem32[stack + frame.result + 12] = t0:32
			// P2: (288, 416)
			movi @t0, 416
			t0 *= p1
			movi @t1, 288 * 4
			t0 += t1
			t0:32 = mem32[p0 + t0]
			mem32[stack + frame.result + 16] = t0:32
			// P3: (224, 224)
			movi @t0, 224
			t0 *= p1
			movi @t1, 224 * 4
			t0 += t1
			t0:32 = mem32[p0 + t0]
			mem32[stack + frame.result + 20] = t0:32

			err = 31
			addr_stack @a0, frame.dev
			a1 = mem64[stack + frame.pipe]
			invoke bf.free_pipeline
			if r0 ~= bt.Status.OK then
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tex
			invoke bf.free_texture
			if r0 ~= bt.Status.OK then
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.rt
			invoke bf.free_texture
			if r0 ~= bt.Status.OK then
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			if r0 ~= bt.Status.OK then
				goto .fail
			end
			t0:32 = mem32[stack + frame.dev + bt.Device.res_alive]
			if t0:32 ~= 0 then
				goto .fail
			end
			addr_stack @a0, frame.dev
			invoke bf.close
			if r0 ~= bt.Status.OK then
				goto .fail
			end
			a0 = 1
			addr_stack @a1, frame.result
			a2 = 28
			invoke osio.write
			a0 = 0
			invoke osproc.exit

			.fail:
			a0 := err
			invoke osproc.exit
		end
	end

align 256
k_vs: emit samp_vs as amd_rdna2

align 256
k_fs: emit samp_fs as amd_rdna2

emit smem.text
emit osio.text
emit ostime.text
emit osproc.text
emit bfa.core

text_end:

align 4096
g_arena:
g_scratch = g_arena + 0x10000
bss_end = g_scratch + 0x100000
'''

source_format = 'R32F' if args.compare else 'RGBA8'
parity = '''t1:32 = y:32
			t1:32 &= 1
			t1:32 <<= 1
			a0:32 = x:32
			a0:32 &= 1
			t1:32 |= a0:32'''
if args.compare:
    parity += '''
			addr.near @a0, depth_values
			t0:32 = mem32[a0 + t1 * 4]
			if a3:32 ~= 0 then
				movi @t0:32, 0x3f800000
			end'''
elif args.gather:
    parity += '''
			movi @a0:32, 0x01010101
			t1:32 *= a0:32
			t1:32 |= 0x00200000
			t0:32 ^= t1:32'''

with tempfile.TemporaryDirectory(prefix='bench_bifrost_amd_sampler.') as directory:
    binaries = {}
    compiler = os.environ.get('SAP') or os.environ.get('SAPPHIRE') or str(root / 'sapphire')
    for name, (flt_expr, wrp_expr, _) in CASES.items():
        binary = Path(directory) / name
        asm = binary.with_suffix('.asm')
        text = (
            ASM_TEMPLATE
            .replace(sample, shaders.get(name, sample))
            .replace('TEXEL_PARITY', parity if args.gather or args.compare else '')
            .replace('SOURCE_FORMAT', source_format)
            .replace('DEPTH_VALUES', 'depth_values: dword 0, 0x3e800000, 0x3f000000, 0x3f400000' if args.compare else '')
            .replace('QUAD_ASM', QUAD_ASM)
            .replace('RT_W', str(RT_W))
            .replace('RT_H', str(RT_H))
            .replace('TEX_W', str(TEX_W))
            .replace('TEX_H', str(TEX_H))
            .replace('POWER_EXPR', POWER_EXPR)
            .replace('RT_MEM_EXPR', RT_MEM_EXPR)
            .replace('FILTER_EXPR', flt_expr)
            .replace('WRAP_EXPR', wrp_expr)
            .replace('INSTANCES_EXPR', str(args.instances))
            .replace('TOTAL_FRAMES', str(args.warmup + args.iterations))
            .replace('TIMED_FRAMES', str(args.iterations))
        )
        asm.write_text(text)
        build = subprocess.run([compiler, 'build', '--target', 'sysv_x64', '--gpu', 'amd_rdna2', str(asm), '-o', str(binary)])
        if build.returncode:
            sys.exit(f'{name}: Sapphire build failed ({build.returncode})')
        binary.chmod(0o700)
        binaries[name] = binary
        print(f'{name}: filter={flt_expr}, wrap={wrp_expr}')

    if not args.run:
        sys.exit(0)

    # Williams balanced design across all variants to cancel position and neighbor order effects.
    names = list(CASES)
    count = len(names)
    offsets = [(i + 1) // 2 if i % 2 else -(i // 2) for i in range(count)]
    rows = [[names[(i + j) % count] for j in offsets] for i in range(count)]
    if count % 2:
        rows += [row[::-1] for row in rows]
    orders = itertools.cycle(rows)

    samples = {name: [] for name in CASES}
    device = None
    for _ in range(args.rounds):
        for name in next(orders):
            run = subprocess.run([str(binaries[name])], stdout=subprocess.PIPE)
            if run.returncode == 110:
                sys.exit(f'{name}: adapter lacks CAP_SAMPLER_STATE')
            if run.returncode or len(run.stdout) != 28:
                sys.exit(f'{name}: fixture exit {run.returncode}, got {len(run.stdout)} of 28 bytes')
            elapsed, p0, p1, p2, p3, current = struct.unpack('<Q4s4s4s4sI', run.stdout)
            if device is not None and current != device:
                sys.exit('adapter changed between samples')
            device = current
            if not elapsed:
                sys.exit(f'{name}: elapsed={elapsed} ns')
            _, _, expected = CASES[name]
            for idx, (bgra, want_rgba) in enumerate(zip((p0, p1, p2, p3), expected)):
                got_rgba = (bgra[2], bgra[1], bgra[0], bgra[3])
                if got_rgba != want_rgba:
                    sys.exit(
                        f'{name}: probe P{idx} {PROBE_COORDS[idx]} expected RGBA={want_rgba}, got {got_rgba}'
                    )
            samples[name].append(elapsed / args.iterations / 1000.0)

    print(
        f'AMD {device:#06x}, {args.memory}, {RT_W}x{RT_H} BGRA8 sampling {TEX_W}x{TEX_H} 10-mip {source_format}, '
        f'PM4 validation, wall us/frame (record through wait); '
        f'{args.instances} instance(s), {args.warmup} warmup + {args.iterations} timed per round'
    )
    for name, values in samples.items():
        reference = 'default'
        if args.compare and name in ('hardware_pcf', 'gather_pcf'):
            reference = 'four_tap_pcf'
        if args.gather:
            if name == 'gather2d_lz_r':
                reference = 'four_points'
            elif name.startswith('gather2d_lz_') or name in ('border', 'four_points'):
                reference = 'gather2d_lz_r'
            elif name in ('sample_lz', 'sample_clamp'):
                reference = 'sample_clamp'
            elif name == 'mixed':
                reference = 'gather2d_r'
        baseline = samples[reference]
        median = statistics.median(values)
        p95 = sorted(values)[math.ceil(len(values) * 0.95) - 1]
        ratio = statistics.median(v / b for v, b in zip(values, baseline))
        print(
            f'{name}: median={median:.3f} batch-p95={p95:.3f} us/frame '
            f'({ratio:.3f}x {reference}, median paired ratio) rounds:',
            *(f'{v:.3f}' for v in values),
        )
PY
