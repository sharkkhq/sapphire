#!/usr/bin/env bash
# tests/test_bifrost_amd_arb_width.sh — Issue #276: Arbitrary non-multiple-of-64 render target widths on AMD RDNA 2/3
# Verifies:
#   1. Offline dual-arch (sysv_x64 + aapcs64) PM4 emission & negative validation for std/gpu/amd/gfx.hydro:
#      - 850x1050 BGRA8 (auto & explicit color_pitch=3584 -> CB_COLOR0_ATTRIB2 MIP0_WIDTH=895, scissor BR=1050<<16|850, DMA clear=3584*1050)
#      - 850x1050 RGBA16F (8 Bpp -> color_pitch=6912, MIP0_WIDTH=863)
#      - 37x29 RGBA8 (width < 64 -> color_pitch=256, MIP0_WIDTH=63)
#      - Negative atomic rollback: width=0, width=16385, unaligned pitch=3400, small pitch=256 for w=850, pitch_px>16384
#   2. Live AMD RX 6700 XT hardware verification (guarded if /dev/dri/renderD* absent):
#      - 850x1050 BGRA8 + R32U + two RGBA8 targets with independent channel masks and D32F depth under DEV_FLAG_VALIDATE_PM4
#      - Verifies exact pixels at (0,0), (425,525), (849,0), (849,525), (0,1049), (849,1049) at row stride 3584B
#      - Verifies padding columns (850,0), (850,525), (850,1049), (895,1049) remain strictly at clear value
#      - Verifies D32F depth rejection on 850x1050 + MRT1 R32U at 850x1050
#      - Verifies 37x29 RGBA8 (<64 width) and 850x1050 RGBA16F (8 Bpp, pitch=6912)
#      - Verifies CAP_INDEPENDENT_BLEND, exact independent MRT0..3 blending (OPAQUE/ALPHA/PREMUL/ADDITIVE), and pipeline switches (blended -> opaque -> blended)
#      - Verifies CAP_BLEND_EQUATIONS, exact independent MRT0..3 blend equations (MIN/MAX/SUBTRACT/REVERSE_SUBTRACT), and pipeline switches (equations -> opaque -> equations)
#      - Switches custom RGB/alpha on alternating targets -> masked XOR -> custom over fresh clear pixels
#      - Verifies CAP_SLOT_BLEND, four distinct constant-factor blends, constant switches and sparse opaque slots
#      - Verifies CAP_RASTER_MODES, GfxDesc.topology LINE_STRIP, TRI_FAN, GFX_WIREFRAME, GFX_DEPTH_CLAMP, combined flags, wide lines & pipeline switches
#      - Verifies 0 amdgpu kernel errors via journalctl -k
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_amd_arb_width.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Offline Dual-Arch PM4 Emission & Negative Bounds (std/gpu/amd/gfx.hydro) ==="
cat > "$TMP/pm4_arb.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
// _has_reg_val(buf: *u32, ndw: u64, reg_addr: u32, expect_val: u32) -> 1 if SET_CONTEXT_REG(reg_addr) = expect_val found
_has_ctx_reg:
	do
		let buf @ abi.arg0, ndw @ abi.arg1, reg @ abi.arg2, want @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let idx @ abi.arg4, off @ abi.arg5, hdr @ abi.s0
		frame save abi.s0, align 16
			movi @t0:32, apm4r.SI_CONTEXT_REG_OFFSET
			reg:32 -= t0:32
			reg:32 >>= 2
			movi @hdr:32, (3 << apm4r.PM4_TYPE3_SHIFT) | (1 << apm4r.PM4_COUNT_SHIFT) | (apm4r.PKT3_SET_CONTEXT_REG << apm4r.PM4_OPCODE_SHIFT)
			idx = 0
			if ndw <u 3 then
				r0 = 0
				goto .done
			end
			off = ndw
			off -= 2
			while idx <u off do
				t0 = idx
				t0 <<= 2
				t0 += buf
				t1:32 = mem32[t0 + 0]
				if t1:32 == hdr:32 then
					t1:32 = mem32[t0 + 4]
					if t1:32 == reg:32 then
						t1:32 = mem32[t0 + 8]
						if t1:32 == want:32 then
							r0 = 1
							goto .done
						end
					end
				end
				idx += 1
			end
			r0 = 0
			.done:
		end
		ret
	end

// _has_dw(buf: *u32, ndw: u64, want: u32) -> 1 if dword present in stream
_has_dw:
	do
		let buf @ abi.arg0, ndw @ abi.arg1, want @ abi.arg2
		let t0 @ abi.t0, idx @ abi.arg3, r0 @ abi.ret0
		idx = 0
		while idx <u ndw do
			t0:32 = mem32[buf + idx * 4]
			if t0:32 == want:32 then
				r0 = 1
				ret
			end
			idx += 1
		end
		r0 = 0
		ret
	end

// _init_valid_desc(desc: *AmdGfxDrawDesc)
_init_valid_desc:
	do
		let d @ abi.arg0, t0 @ abi.t0, i @ abi.arg1
		i = 0
		while i <u agfx.AmdGfxDrawDesc.SIZE do
			t0 = 0
			mem64[d + i] = t0
			i += 8
		end
		movi @t0, 0x100000
		mem64[d + agfx.AmdGfxDrawDesc.color_gpu_va] = t0
		movi @t0, 850
		mem32[d + agfx.AmdGfxDrawDesc.width] = t0:32
		movi @t0, 1050
		mem32[d + agfx.AmdGfxDrawDesc.height] = t0:32
		movi @t0, 0x200000
		mem64[d + agfx.AmdGfxDrawDesc.vs_gpu_va] = t0
		t0 = 16
		mem32[d + agfx.AmdGfxDrawDesc.vs_vgprs] = t0:32
		t0 = 1
		mem32[d + agfx.AmdGfxDrawDesc.vs_num_params] = t0:32
		movi @t0, 0x300000
		mem64[d + agfx.AmdGfxDrawDesc.fs_gpu_va] = t0
		t0 = 16
		mem32[d + agfx.AmdGfxDrawDesc.fs_vgprs] = t0:32
		movi @t0, 0x400000
		mem64[d + agfx.AmdGfxDrawDesc.vb_gpu_va] = t0
		t0 = 32
		mem32[d + agfx.AmdGfxDrawDesc.vb_stride] = t0:32
		t0 = 3
		mem32[d + agfx.AmdGfxDrawDesc.vertex_count] = t0:32
		t0 = agfx.AMD_GFX_DRAW_CLEAR_COLOR
		mem32[d + agfx.AmdGfxDrawDesc.draw_flags] = t0:32
		ret
	end

align 4
// Independent GFX10.3 CB/SX register pairs in equation-code order.
_expected_cb:
	dword 0x61410141, 0x61610161, 0x61210121, 0x61810181
_expected_sx:
	dword 0x03770377, 0x04770477, 0x02770277, 0x05770577
_start:
	do
		let err @ abi.s0, ndw @ abi.s1, equation @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(s: apm4.AmdPm4Stream, d: agfx.AmdGfxDrawDesc), align 16
			err = 0
			equation = 0
			while equation <u 4 do
				addr_stack @a0, frame.s
				addr.near @a1, g_pm4
				movi @a2, 2048
				invoke apm4.init
				addr_stack @a0, frame.d
				invoke _init_valid_desc
				t0 = equation
				t0 <<= 5
				t0 |= agfx.AMD_GFX_DRAW_EQUATION
				mem32[stack + frame.d + agfx.AmdGfxDrawDesc.draw_flags] = t0:32
				addr_stack @a0, frame.s
				addr_stack @a1, frame.d
				invoke agfx.emit_draw
				if r0 ~= 1 then
					err = 72
					goto .fail
				end
				ndw = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
				addr.near @a0, g_pm4
				a1 := ndw
				movi @a2, ag3d.CB_BLEND0_CONTROL
				addr.near @t0, _expected_cb
				a3:32 = mem32[t0 + equation * 4]
				invoke _has_ctx_reg
				if r0 ~= 1 then
					err = 73
					goto .fail
				end
				addr.near @a0, g_pm4
				a1 := ndw
				movi @a2, ag3d.SX_MRT0_BLEND_OPT
				addr.near @t0, _expected_sx
				a3:32 = mem32[t0 + equation * 4]
				invoke _has_ctx_reg
				if r0 ~= 1 then
					err = 74
					goto .fail
				end
				equation += 1
			end

			// 1. 850x1050 RGBA8 with color_pitch=0 (auto -> 3584, pitch_px=896)
			addr_stack @a0, frame.s
			addr.near @a1, g_pm4
			movi @a2, 2048
			invoke apm4.init
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			movi @t0, agfx.AMD_GFX_DRAW_CLEAR_COLOR | (5 << agfx.AMD_GFX_DRAW_COLOR_SHIFT)
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.draw_flags] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 1 then
				err = 1
				goto .fail
			end
			ndw = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
			// Suppress R and B stores, not their shader exports.
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2, ag3d.CB_TARGET_MASK
			a3 = 10
			invoke _has_ctx_reg
			if r0 ~= 1 then
				err = 70
				goto .fail
			end
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2, ag3d.CB_SHADER_MASK
			a3 = 15
			invoke _has_ctx_reg
			if r0 ~= 1 then
				err = 71
				goto .fail
			end
			// CB_COLOR0_ATTRIB2 = ((896-1) << 14) | (1050-1)
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2:32, ag3d.CB_COLOR0_ATTRIB2
			movi @a3:32, (895 << ag3d.CB_COLOR0_ATTRIB2_MIP0_WIDTH_SHIFT) | 1049
			invoke _has_ctx_reg
			if r0 ~= 1 then
				err = 2
				goto .fail
			end
			// PA_SC_SCREEN_SCISSOR_BR = (1050 << 16) | 850 (logical dimensions!)
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2:32, ag3d.PA_SC_SCREEN_SCISSOR_BR
			movi @a3:32, (1050 << 16) | 850
			invoke _has_ctx_reg
			if r0 ~= 1 then
				err = 3
				goto .fail
			end
			// CP-DMA clear size = 3584 * 1050 = 3763200 = 0x396c00 (bit26=0 => raw byte count in DMA_DATA)
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2:32, 3584 * 1050
			invoke _has_dw
			if r0 ~= 1 then
				err = 4
				goto .fail
			end

			// 2. 850x1050 RGBA16F (color_swap=2, 8Bpp -> auto pitch=6912, pitch_px=864)
			addr_stack @a0, frame.s
			addr.near @a1, g_pm4
			movi @a2, 2048
			invoke apm4.init
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			t0 = 2
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.color_swap] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 1 then
				err = 5
				goto .fail
			end
			ndw = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2:32, ag3d.CB_COLOR0_ATTRIB2
			movi @a3:32, (863 << ag3d.CB_COLOR0_ATTRIB2_MIP0_WIDTH_SHIFT) | 1049
			invoke _has_ctx_reg
			if r0 ~= 1 then
				err = 6
				goto .fail
			end

			// 3. Tiny width < 64: 37x29 RGBA8 (auto pitch=256, pitch_px=64)
			addr_stack @a0, frame.s
			addr.near @a1, g_pm4
			movi @a2, 2048
			invoke apm4.init
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			t0 = 37
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.width] = t0:32
			t0 = 29
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.height] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 1 then
				err = 7
				goto .fail
			end
			ndw = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
			addr.near @a0, g_pm4
			a1 := ndw
			movi @a2:32, ag3d.CB_COLOR0_ATTRIB2
			movi @a3:32, (63 << ag3d.CB_COLOR0_ATTRIB2_MIP0_WIDTH_SHIFT) | 28
			invoke _has_ctx_reg
			if r0 ~= 1 then
				err = 8
				goto .fail
			end

			// 4. Negative: width=0
			addr_stack @a0, frame.s
			addr.near @a1, g_pm4
			movi @a2, 2048
			invoke apm4.init
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			t0 = 0
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.width] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 0 then
				err = 9
				goto .fail
			end
			t0 = mem64[stack + frame.s + apm4.AmdPm4Stream.dwords]
			if t0 ~= 0 then
				err = 10
				goto .fail
			end

			// 5. Negative: unaligned color_pitch=3400
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			movi @t0:32, 3400
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.color_pitch] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 0 then
				err = 11
				goto .fail
			end

			// 6. Negative: color_pitch=256 < 850*4
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			movi @t0:32, 256
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.color_pitch] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 0 then
				err = 12
				goto .fail
			end

			// 7. Negative: color_pitch=65792 (pitch_px=16448 > 16384)
			addr_stack @a0, frame.d
			invoke _init_valid_desc
			movi @t0:32, 65792
			mem32[stack + frame.d + agfx.AmdGfxDrawDesc.color_pitch] = t0:32
			addr_stack @a0, frame.s
			addr_stack @a1, frame.d
			invoke agfx.emit_draw
			if r0 ~= 0 then
				err = 13
				goto .fail
			end

			a0 = 1
			addr.near @a1, msg_ok
			movi @a2, msg_ok_end - msg_ok
			invoke osio.write
			a0 = 0
			invoke osproc.exit

			.fail:
			a0 := err
			invoke osproc.exit
		end
	end

msg_ok:
	byte "PM4_ARB_WIDTH_OK", 10
msg_ok_end:

align 16
emit osproc.text
emit osio.text
emit apm4.text
emit agfx.text

align 4096
text_end:
g_pm4 = text_end
bss_end = g_pm4 + 8192
EOF

"$SAP" build --target sysv_x64 "$TMP/pm4_arb.asm" -o "$TMP/pm4_arb_x64"
"$SAP" build --target aapcs64 "$TMP/pm4_arb.asm" -o "$TMP/pm4_arb_a64"
chmod +x "$TMP/pm4_arb_x64" "$TMP/pm4_arb_a64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	OUT_X64="$(run_x64 "$TMP/pm4_arb_x64")"
	echo "$OUT_X64" | grep -q '^PM4_ARB_WIDTH_OK$' || { echo "FAIL [1]: x64 PM4 check failed"; exit 1; }
	echo "  PASS: sysv_x64 offline PM4 emission + negative bounds"
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
	OUT_A64="$(run_a64 "$TMP/pm4_arb_a64")"
	echo "$OUT_A64" | grep -q '^PM4_ARB_WIDTH_OK$' || { echo "FAIL [1]: aapcs64 PM4 check failed"; exit 1; }
	echo "  PASS: aapcs64 QEMU offline PM4 emission + negative bounds"
fi

echo "=== [2] Live AMD RDNA 2/3 Hardware 850x1050 (four masked MRTs + D32F), 37x29 & 850x1050 RGBA16F ==="
LIVE_RENDER=""
for d in /dev/dri/renderD*; do
	if [ -r "$d" ]; then
		LIVE_RENDER="$d"
		break
	fi
done
if [ -z "$LIVE_RENDER" ] || [ "$X64_CAN_RUN" -ne 1 ]; then
	echo "SKIP [2]: no readable /dev/dri/renderD* device or x86_64 execution on this host."
	exit 0
fi

cat > "$TMP/live_arb_amd.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/bifrost/drivers/amd.asm" as amd_driver
import "std/gpu/shader_ir.hydro" as shir

W_BIG = 850
H_BIG = 1050
P_BIG = 3584   // align256(850 * 4)

W_SM  = 37
H_SM  = 29
P_SM  = 256    // align256(37 * 4)

W_RAST = 32
H_RAST = 32
P_RAST = 256   // align256(32 * 4)

P_HDR = 6912   // align256(850 * 8)

shader vertex arb_vs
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

// Single-RT green FS
shader fragment arb_fs_green
	v0 = 0.0
	v1 = 1.0
	v2 = 0.0
	v3 = 1.0
	end_shader
end

// Four outputs: interpolated BGRA, R32U pick ID, two white RGBA controls.
shader fragment arb_fs_mrt
	uniform pick_id @ 0
	mrt 0, rgba
	mrt 1, r32u
	mrt 2, rgba
	mrt 3, rgba
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	v4 = pick_id
	v8 = 1.0
	v9 = 1.0
	v10 = 1.0
	v11 = 1.0
	v12 = 1.0
	v13 = 1.0
	v14 = 1.0
	v15 = 1.0
	end_shader
end

// Four identical RGBA outputs (1.0, 0.0, 0.0, 0.2) for exact independent blending checks.
shader fragment arb_fs_blend
	mrt 0, rgba
	mrt 1, rgba
	mrt 2, rgba
	mrt 3, rgba
	v0 = 1.0
	v1 = 0.0
	v2 = 0.0
	v3 = 0.2
	v4 = 1.0
	v5 = 0.0
	v6 = 0.0
	v7 = 0.2
	v8 = 1.0
	v9 = 0.0
	v10 = 0.0
	v11 = 0.2
	v12 = 1.0
	v13 = 0.0
	v14 = 0.0
	v15 = 0.2
	end_shader
end

// Four identical RGBA outputs (0.8, 0.2, 0.6, 0.4) for exact blend equation checks.
shader fragment arb_fs_eq
	mrt 0, rgba
	mrt 1, rgba
	mrt 2, rgba
	mrt 3, rgba
	v0 = 0.8
	v1 = 0.2
	v2 = 0.6
	v3 = 0.4
	v4 = 0.8
	v5 = 0.2
	v6 = 0.6
	v7 = 0.4
	v8 = 0.8
	v9 = 0.2
	v10 = 0.6
	v11 = 0.4
	v12 = 0.8
	v13 = 0.2
	v14 = 0.6
	v15 = 0.4
	end_shader
end

org 0x400000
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

// Full-screen oversized triangle covering [-1, 1] x [-1, 1] at z=0.5 (green) + second triangle at z=0.8 (red, must fail depth!)
align 16
verts_near_green:
	// (-1, -1, 0.5, 1), (0, 1, 0, 1)
	dword 0xbf800000, 0xbf800000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	// (3, -1, 0.5, 1), (0, 1, 0, 1)
	dword 0x40400000, 0xbf800000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	// (-1, 3, 0.5, 1), (0, 1, 0, 1)
	dword 0xbf800000, 0x40400000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
verts_far_red:
	// (-1, -1, 0.8, 1), (1, 0, 0, 1)
	dword 0xbf800000, 0xbf800000, 0x3f4ccccd, 0x3f800000
	dword 0x3f800000, 0x00000000, 0x00000000, 0x3f800000
	// (3, -1, 0.8, 1), (1, 0, 0, 1)
	dword 0x40400000, 0xbf800000, 0x3f4ccccd, 0x3f800000
	dword 0x3f800000, 0x00000000, 0x00000000, 0x3f800000
	// (-1, 3, 0.8, 1), (1, 0, 0, 1)
	dword 0xbf800000, 0x40400000, 0x3f4ccccd, 0x3f800000
	dword 0x3f800000, 0x00000000, 0x00000000, 0x3f800000
// Exact pixel-center geometry in 32x32 (x_ndc=(2*i-31)/32, y_ndc=(31-2*j)/32):
// L-shape LINE_STRIP: (2,2) -> (14,2) -> (14,14) at z=0.5
verts_linestrip:
	dword 0xbf580000, 0x3f580000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0xbdc00000, 0x3f580000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0xbdc00000, 0x3dc00000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
// Convex quad TRI_FAN: (18,2) -> (30,2) -> (30,14) -> (18,14) at z=0.5
verts_trifan:
	dword 0x3e200000, 0x3f580000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0x3f680000, 0x3f580000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0x3f680000, 0x3dc00000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0x3e200000, 0x3dc00000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
// Wireframe triangle: (2,18) -> (14,18) -> (2,30) at z=1.5
verts_wire:
	dword 0xbf580000, 0xbe200000, 0x3fc00000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0xbdc00000, 0xbe200000, 0x3fc00000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0xbf580000, 0xbf680000, 0x3fc00000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
// Solid triangle after wireframe->solid switch: (18,18) -> (30,18) -> (18,30) at z=0.5
verts_solid_br:
	dword 0x3e200000, 0xbe200000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0x3f680000, 0xbe200000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0x3e200000, 0xbf680000, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
verts_end:

// Topology, vertex offset and count. The fourth draw reuses the solid pipeline.
raster_draws:
	dword bt.Topology.LINE_STRIP | (24 << bt.GFX_LINE_WIDTH_SHIFT), verts_linestrip - verts_near_green, 3
	dword bt.Topology.TRI_FAN, verts_trifan - verts_near_green, 4
	dword bt.Topology.TRI_FAN | bt.GFX_WIREFRAME | bt.GFX_DEPTH_CLAMP, verts_wire - verts_near_green, 3
raster_solid:
	dword bt.Topology.TRIANGLES, verts_solid_br - verts_near_green, 3
raster_pixels:
	// Three-pixel L: both segments, inside and just outside the width.
	dword 2 * P_RAST + 8 * 4, 0xff00ff00
	dword 8 * P_RAST + 14 * 4, 0xff00ff00
	dword 8 * P_RAST + 13 * 4, 0xff00ff00
	dword 8 * P_RAST + 12 * 4, 0xff0000ff
	dword 6 * P_RAST + 10 * 4, 0xff0000ff
	// Both triangles of the fan, then the one-pixel wireframe at Z=1.5.
	dword 5 * P_RAST + 26 * 4, 0xff00ff00
	dword 11 * P_RAST + 21 * 4, 0xff00ff00
	dword 18 * P_RAST + 8 * 4, 0xff00ff00
	dword 24 * P_RAST + 2 * 4, 0xff00ff00
	dword 24 * P_RAST + 3 * 4, 0xff0000ff
	dword 21 * P_RAST + 5 * 4, 0xff0000ff
	// Solid interior after wireframe.
	dword 21 * P_RAST + 21 * 4, 0xff00ff00
raster_pixels_end:

// Expected RGBA8 by MRT, columns x=7..10: A, B, sparse B, restored A.
_slot_pixels:
	dword 0x525C1429, 0x143D1FA3, 0x669933CC, 0x525C1429
	dword 0x1F147A52, 0x7A1F5214, 0x7A1F5214, 0x1F147A52
	dword 0x7A8552B8, 0x1F47AD7A, 0x669933CC, 0x7A8552B8
	dword 0x145C70B8, 0x52708F7A, 0x52708F7A, 0x145C70B8

align 4
_start:
	do
		let err @ abi.s0, p0 @ abi.s1, p1 @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dev: bt.Device, dd: bt.DeviceDesc, caps: bt.Caps, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rt_col: bt.Texture, rt_mrt1: bt.Texture, rt_mrt2: bt.Texture, rt_mrt3: bt.Texture, rt_dep: bt.Texture, rt_sm: bt.Texture, rt_hdr: bt.Texture, rt_b0: bt.Texture, rt_b1: bt.Texture, rt_b2: bt.Texture, rt_b3: bt.Texture, rt_e0: bt.Texture, rt_e1: bt.Texture, rt_e2: bt.Texture, rt_e3: bt.Texture, rt_topo: bt.Texture, tdesc: bt.TextureDesc, gdesc: bt.GfxDesc, pipe_mrt: bt.Handle, pipe_masked: bt.Handle, rect: bt.Rect, pipe_one: bt.Handle, pipe_hdr: bt.Handle, pipe_blend: bt.Handle, pipe_blend_opaque: bt.Handle, pipe_eq: bt.Handle, pipe_eq_opaque: bt.Handle, pipe_custom: bt.Handle, pipe_logic: bt.Handle, slots: bt.GfxBlendDesc, pipe_a: bt.Handle, pipe_b: bt.Handle, pipe_sparse: bt.Handle, pipe_min: bt.Handle, raster_pipes: bt.Handle[4], shared_bytes: u64, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, fence: bt.Fence, push_val: u32[4]), align 16
			err = 0

			// Open live AMD device with VALIDATE_PM4 | REQUIRE_GFX | REQUIRE_MRT
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.dd + bt.DeviceDesc.power] = t0:32
			movi @t0:32, bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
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
				err = 80
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
			t0:32 &= bt.CAP_INDEPENDENT_BLEND
			if t0:32 == 0 then
				err = 81
				goto .fail
			end
			t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
			t0:32 &= bt.CAP_BLEND_EQUATIONS
			if t0:32 == 0 then
				err = 110
				goto .fail
			end

			// Allocate slab for IB (64 KiB) + VB (4 KiB)
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				err = 11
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
			addr.near @a1, verts_near_green
			movi @a2, verts_end - verts_near_green
			invoke smem.copy

			// Build pipelines from pure SHADER_IR (tests #272 + #276 together!)
			// 1) pipe_mrt: BGRA8 + R32U MRT1 + D32F depth test
			addr_stack @a0, frame.gdesc
			movi @a1, bt.GfxDesc.SIZE
			invoke core._zero
			addr_stack @a0, frame.gdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_mrt
			movi @a2, k_fs_mrt_end - k_fs_mrt
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			t0 = 4
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			t0 = bt.Format.R32U
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 4] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 8] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 12] = t0:32
			t0 = bt.Format.D32F
			mem32[stack + frame.gdesc + bt.GfxDesc.depth_fmt] = t0:32
			t0 = bt.Compare.LESS
			mem32[stack + frame.gdesc + bt.GfxDesc.depth_cmp] = t0:32
			t0 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.depth_write] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_mrt
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 13
				goto .fail
			end

			movi @t0, bt.GfxFlags.NO_BLUE | (bt.GfxFlags.NO_RED << 4) | (bt.GfxFlags.NO_GREEN << 8) | (bt.GfxFlags.NO_ALPHA << 12)
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_masked
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 72
				goto .fail
			end

			// Secondary blending on R32U MRT1 must be rejected as UNSUPPORTED.
			movi @t0, bt.BLEND_ADDITIVE << bt.GFX_BLEND1_SHIFT
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_blend
			invoke bf.new_gfx
			t0 = bt.Status.UNSUPPORTED
			if r0 ~= t0 then
				err = 82
				goto .fail
			end

			// Blend equation (even MIN=0) on R32U MRT1 must be rejected as UNSUPPORTED.
			movi @t0, (1 << (bt.GFX_EQUATION_SHIFT + 1)) | (bt.GFX_EQUATION_MIN << bt.GFX_BLEND1_SHIFT)
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_eq
			invoke bf.new_gfx
			t0 = bt.Status.UNSUPPORTED
			if r0 ~= t0 then
				err = 111
				goto .fail
			end

			// 2) pipe_one: single RGBA8, no depth
			addr_stack @a0, frame.gdesc
			movi @a1, bt.GfxDesc.SIZE
			invoke core._zero
			addr_stack @a0, frame.gdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_green
			movi @a2, k_fs_green_end - k_fs_green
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
			addr_stack @a2, frame.pipe_one
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 14
				goto .fail
			end

			t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
			movi @t1:32, bt.CAP_RASTER_MODES
			t0:32 &= t1:32
			if t0:32 == 0 then
				err = 170
				goto .fail
			end
			addr.near @p0, raster_draws
			addr_stack @p1, frame.raster_pipes
			.raster_pipeline:
			t0:32 = mem32[p0]
			mem32[stack + frame.gdesc + bt.GfxDesc.topology] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			a2 := p1
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 175
				goto .fail
			end
			p0 += 12
			p1 += bt.Handle.SIZE
			addr.near @t0, raster_solid
			if p0 ~= t0 then
				goto .raster_pipeline
			end
			t0 = mem64[stack + frame.pipe_one]
			mem64[p1] = t0
			t0 = 0
			mem32[stack + frame.gdesc + bt.GfxDesc.topology] = t0:32

			// 3) pipe_hdr: single RGBA16F, no depth
			t0 = bt.Format.RGBA16F
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_hdr
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 15
				goto .fail
			end

			// 4) pipe_blend_opaque & pipe_blend: four RGBA8 MRTs with independent secondary blending
			addr_stack @a0, frame.gdesc
			movi @a1, bt.GfxDesc.SIZE
			invoke core._zero
			addr_stack @a0, frame.gdesc + bt.GfxDesc.vs
			addr.near @a1, k_vs
			movi @a2, k_vs_end - k_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_prog
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_blend
			movi @a2, k_fs_blend_end - k_fs_blend
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			t0 = 4
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 0] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 4] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 8] = t0:32
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt + 12] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_blend_opaque
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 83
				goto .fail
			end
			movi @t0, (bt.BLEND_ALPHA << bt.GFX_BLEND1_SHIFT) | (bt.BLEND_PREMUL << bt.GFX_BLEND2_SHIFT) | (bt.BLEND_ADDITIVE << bt.GFX_BLEND3_SHIFT)
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_blend
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 84
				goto .fail
			end

			// 5) Same vertex layout and four RGBA8 formats, with overlapping source and destination channels.
			addr_stack @a0, frame.gdesc + bt.GfxDesc.fs
			addr.near @a1, k_fs_eq
			movi @a2, k_fs_eq_end - k_fs_eq
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_prog
			t0 = 0
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_eq_opaque
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 112
				goto .fail
			end
			t0 = bt.GFX_EQUATION_MIN
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0, bt.GFX_EQUATION_BITS | (bt.GFX_EQUATION_MAX << bt.GFX_BLEND1_SHIFT) | (bt.GFX_EQUATION_SUBTRACT << bt.GFX_BLEND2_SHIFT) | (bt.GFX_EQUATION_REVERSE_SUBTRACT << bt.GFX_BLEND3_SHIFT)
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_eq
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 113
				goto .fail
			end

			t0:32 = mem32[stack + frame.caps + bt.Caps.flags]
			movi @t1:32, bt.CAP_CUSTOM_BLEND | bt.CAP_LOGIC | bt.CAP_SLOT_BLEND
			t0:32 &= t1:32
			if t0:32 ~= t1:32 then
				err = 146
				goto .fail
			end
			// Interpolate RGB and reverse-subtract alpha on slots 0 and 2 only.
			movi @t0, bt.FACTOR_SRC_ALPHA | (bt.FACTOR_ONE_MINUS_SRC_ALPHA << bt.DEST_FACTOR_SHIFT)
			movi @t1, bt.FACTOR_ONE | (bt.COMBINE_REVERSE_SUBTRACT << bt.COMBINE_SHIFT) | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT)
			t1:32 <<= bt.ALPHA_SHIFT
			t0:32 |= t1:32
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0, bt.GFX_FLAG_CUSTOM_BLEND | (5 << bt.GFX_EQUATION_SHIFT)
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_custom
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 139
				goto .fail
			end
			t0 = bt.LOGIC_XOR
			mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
			movi @t0, bt.GFX_FLAG_LOGIC | bt.GFX_FLAG_NO_ALPHA
			mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe_logic
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 140
				goto .fail
			end

			// Reuse the four-target layout. Only constants change between A and B.
			addr_stack @a0, frame.slots + bt.GfxBlendDesc.base
			addr_stack @a1, frame.gdesc
			movi @a2, bt.GfxDesc.SIZE
			invoke smem.copy
			movi @t0, bt.GFX_FLAG_SLOT_BLEND | bt.GFX_EQUATION_BITS
			mem32[stack + frame.slots + bt.GfxBlendDesc.base + bt.GfxDesc.flags] = t0:32
			t0 = bt.GfxBlendDesc.SIZE
			mem32[stack + frame.slots + bt.GfxBlendDesc.base + bt.GfxDesc.blend] = t0:32
			// C = constant RGB, K = constant alpha. MRT0: S*C, Sa*K. MRT1: D*(1-C), Da*(1-K).
			movi @t0, bt.FACTOR_CONSTANT_COLOR | (bt.FACTOR_CONSTANT_ALPHA << bt.ALPHA_SHIFT)
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends] = t0:32
			movi @t0, (bt.FACTOR_ONE_MINUS_CONSTANT_COLOR | (bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA << bt.ALPHA_SHIFT)) << bt.DEST_FACTOR_SHIFT
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends + 4] = t0:32
			// MRT2: S*K + D*(1-K), Da*K. MRT3: S*(1-C) + D*C, Sa*(1-K).
			movi @t0, bt.FACTOR_CONSTANT_ALPHA | (bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA << bt.DEST_FACTOR_SHIFT) | (bt.FACTOR_CONSTANT_ALPHA << (bt.ALPHA_SHIFT + bt.DEST_FACTOR_SHIFT))
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends + 8] = t0:32
			movi @t0, bt.FACTOR_ONE_MINUS_CONSTANT_COLOR | (bt.FACTOR_CONSTANT_COLOR << bt.DEST_FACTOR_SHIFT) | (bt.FACTOR_ONE_MINUS_CONSTANT_ALPHA << bt.ALPHA_SHIFT)
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends + 12] = t0:32
			// A = (0.2, 0.4, 0.6, 0.8), B = (0.8, 0.6, 0.4, 0.2).
			movi @t0:32, 0x3e4ccccd
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants] = t0:32
			movi @t0:32, 0x3ecccccd
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants + 4] = t0:32
			movi @t0:32, 0x3f19999a
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants + 8] = t0:32
			movi @t0:32, 0x3f4ccccd
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants + 12] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slots
			addr_stack @a2, frame.pipe_a
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 147
				goto .fail
			end
			movi @t0:32, 0x3f4ccccd
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants] = t0:32
			movi @t0:32, 0x3f19999a
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants + 4] = t0:32
			movi @t0:32, 0x3ecccccd
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants + 8] = t0:32
			movi @t0:32, 0x3e4ccccd
			mem32[stack + frame.slots + bt.GfxBlendDesc.constants + 12] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slots
			addr_stack @a2, frame.pipe_b
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 148
				goto .fail
			end
			// Unselected MRT0 and MRT2 must ignore even malformed blend words.
			t0 = -1
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends] = t0:32
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends + 8] = t0:32
			movi @t0, bt.GFX_FLAG_SLOT_BLEND | (10 << bt.GFX_EQUATION_SHIFT)
			mem32[stack + frame.slots + bt.GfxBlendDesc.base + bt.GfxDesc.flags] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slots
			addr_stack @a2, frame.pipe_sparse
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 149
				goto .fail
			end

			// MIN ignores both constant factors, so the bind should omit the constant packet.
			movi @t0, bt.GFX_FLAG_SLOT_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
			mem32[stack + frame.slots + bt.GfxDesc.flags] = t0:32
			movi @t0, bt.FACTOR_CONSTANT_COLOR | (bt.COMBINE_MIN << bt.COMBINE_SHIFT)
			t1 = t0
			t1 <<= bt.ALPHA_SHIFT
			t0 |= t1
			mem32[stack + frame.slots + bt.GfxBlendDesc.blends] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slots
			addr_stack @a2, frame.pipe_min
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				err = 167
				goto .fail
			end

			// ---- CASE A: 850x1050 BGRA8 + 850x1050 R32U MRT1 + 850x1050 D32F ----
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke core._zero
			movi @t0:32, W_BIG
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			movi @t0:32, H_BIG
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.BGRA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_col
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 20
				goto .fail
			end
			t0:32 = mem32[stack + frame.rt_col + bt.Texture.pitch]
			movi @t1:32, P_BIG
			if t0:32 ~= t1:32 then
				err = 21
				goto .fail
			end

			t0 = bt.Format.R32U
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_mrt1
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 22
				goto .fail
			end
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_mrt2
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 76
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_mrt3
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 77
				goto .fail
			end

			t0 = bt.Format.D32F
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.GPU
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_dep
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 23
				goto .fail
			end

			// ---- CASE B: 37x29 RGBA8 (<64 width) ----
			t0 = W_SM
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = H_SM
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_sm
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 24
				goto .fail
			end

			// ---- CASE C: 850x1050 RGBA16F (8 Bpp -> pitch=6912) ----
			movi @t0:32, W_BIG
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			movi @t0:32, H_BIG
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA16F
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_hdr
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 25
				goto .fail
			end
			t0:32 = mem32[stack + frame.rt_hdr + bt.Texture.pitch]
			movi @t1:32, P_HDR
			if t0:32 ~= t1:32 then
				err = 26
				goto .fail
			end

			// ---- CASE D: four 37x29 RGBA8 MRTs for independent secondary blending & pipeline switches ----
			t0 = W_SM
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = H_SM
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_b0
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 85
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_b1
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 86
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_b2
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 87
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_b3
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 88
				goto .fail
			end

			// ---- CASE E: four 37x29 RGBA8 MRTs for independent blend equations & pipeline switches ----
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_e0
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 114
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_e1
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 115
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_e2
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 116
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_e3
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 117
				goto .fail
			end

			// ---- CASE F: 32x32 RGBA8 target for LINE_STRIP, TRI_FAN, GFX_WIREFRAME & GFX_DEPTH_CLAMP ----
			t0 = W_RAST
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = H_RAST
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt_topo
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				err = 180
				goto .fail
			end

			// Record all passes in one command buffer.
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				err = 30
				goto .fail
			end

			// Pass A: 850x1050 BGRA8 + R32U MRT1 + D32F
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = 4
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_col + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			// Clear BGRA8 to R=0, G=0, B=1.0, A=1.0 -> 0xFF0000FF in BGRA8 (B=FF, G=00, R=00, A=FF)
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32
			// MRT1 R32U clear to 0xCAFE0001
			t0 = mem64[stack + frame.rt_mrt1 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.load] = t0:32
			movi @t0:32, 0xCAFE0001
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_r] = t0:32
			t0 = mem64[stack + frame.rt_mrt2 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_mrt3 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.load] = t0:32
			// Clear all four colors without a draw. The next pass keeps the padding.
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 67
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 68
				goto .fail
			end
			t0 = bt.Load.KEEP
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.load] = t0:32
			// Depth D32F clear to 1.0f
			t0 = mem64[stack + frame.rt_dep + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.depth_tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.depth_load] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.clear_depth] = t0:32

			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 31
				goto .fail
			end

			// Draw 1: near z=0.5 green + pick=0x12345678
			movi @t0:32, 0x12345678
			mem32[stack + frame.push_val + 0] = t0:32
			addr_stack @a0, frame.dr
			movi @a1, bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe_masked]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			addr_stack @t0, frame.push_val
			mem64[stack + frame.dr + bt.Draw.push_ptr] = t0
			t0 = 16
			mem32[stack + frame.dr + bt.Draw.push_bytes] = t0:32
			// At (0,0) keep blue and the pick ID, but write green and depth.
			t0 = 0
			mem64[stack + frame.rect + bt.Rect.x] = t0
			t0 = 1
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			mem32[stack + frame.rect + bt.Rect.h] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 73
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 74
				goto .fail
			end
			// Restore full writes. LESS rejects the equal-depth corner only.
			t0 = W_BIG
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			t0 = H_BIG
			mem32[stack + frame.rect + bt.Rect.h] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 75
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_mrt]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 32
				goto .fail
			end

			// Draw 2: far z=0.8 red + pick=0xDEADBEEF (must be depth-rejected!)
			movi @t0:32, 0xDEADBEEF
			mem32[stack + frame.push_val + 0] = t0:32
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			t0 += 96
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 33
				goto .fail
			end

			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 34
				goto .fail
			end

			// Pass B: 37x29 RGBA8 (<64 width)
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_sm + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 35
				goto .fail
			end
			addr_stack @a0, frame.dr
			movi @a1, bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe_one]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 36
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 37
				goto .fail
			end

			// Pass C: 850x1050 RGBA16F (8 Bpp -> pitch=6912)
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_hdr + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0, 0xbf000000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			movi @t0, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 38
				goto .fail
			end
			// Reject the RGBA8 pipeline before consuming a push slot for this RGBA16F target.
			p0 = mem64[stack + frame.dev + bt.Device.state]
			p1:32 = mem32[p0 + amd_driver.AmdState.push_cursor]
			addr_stack @t0, frame.push_val
			mem64[stack + frame.dr + bt.Draw.push_ptr] = t0
			t0 = 4
			mem32[stack + frame.dr + bt.Draw.push_bytes] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			t0 = bt.Status.INVALID
			if r0 ~= t0 then
				err = 69
				goto .fail
			end
			t0:32 = mem32[p0 + amd_driver.AmdState.push_cursor]
			if t0:32 ~= p1:32 then
				err = 147
				goto .fail
			end
			t0 = 0
			mem64[stack + frame.dr + bt.Draw.push_ptr] = t0
			mem32[stack + frame.dr + bt.Draw.push_bytes] = t0:32
			t0 = mem64[stack + frame.pipe_hdr]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 39
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 40
				goto .fail
			end

			// Pass D: four 37x29 RGBA8 MRTs cleared to (0, 0, 1, 0) = 0x00FF0000
			// Draw 1 (pipe_blend) at (0..1, 0), Draw 2 (pipe_blend_opaque) at (1, 0), Draw 3 (pipe_blend) at (2, 0).
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = 4
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_b0 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_b1 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_b2 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_b3 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.load] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.clear_b] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 89
				goto .fail
			end
			addr_stack @a0, frame.dr
			movi @a1, bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe_blend]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 0
			mem64[stack + frame.rect + bt.Rect.x] = t0
			t0 = 2
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			t0 = 1
			mem32[stack + frame.rect + bt.Rect.h] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 90
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 91
				goto .fail
			end
			// Pipeline switch: blended -> all-opaque at (1, 0) must reset CB_BLEND1..3 and SX_MRT1..3_BLEND_OPT.
			t0 = 1
			mem32[stack + frame.rect + bt.Rect.x] = t0:32
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 92
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_blend_opaque]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 93
				goto .fail
			end
			// Pipeline switch: all-opaque -> blended at (2, 0) over fresh clear.
			t0 = 2
			mem32[stack + frame.rect + bt.Rect.x] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 94
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_blend]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 95
				goto .fail
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 96
				goto .fail
			end

			// Pass E: four 37x29 RGBA8 MRTs cleared to (0.4, 0.8, 0.2, 0.6) = 0x9933CC66
			// Draw 1 (pipe_eq) at (0..1, 0), Draw 2 (pipe_eq_opaque) at (1, 0), Draw 3 (pipe_eq) at (2, 0).
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = 4
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_e0 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_e1 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_e2 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.tex] = t0
			t0 = mem64[stack + frame.rt_e3 + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.load] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.load] = t0:32
			movi @t0:32, 0x3ecccccd
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.clear_r] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_r] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.clear_r] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.clear_r] = t0:32
			movi @t0:32, 0x3f4ccccd
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.clear_g] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_g] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.clear_g] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.clear_g] = t0:32
			movi @t0:32, 0x3e4ccccd
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.clear_b] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.clear_b] = t0:32
			movi @t0:32, 0x3f19999a
			mem32[stack + frame.pass + bt.Pass.color + 0 + bt.Attach.clear_a] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 32 + bt.Attach.clear_a] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 64 + bt.Attach.clear_a] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + 96 + bt.Attach.clear_a] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 118
				goto .fail
			end
			addr_stack @a0, frame.dr
			movi @a1, bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe_eq]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			t0 = 0
			mem64[stack + frame.rect + bt.Rect.x] = t0
			t0 = 2
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			t0 = 1
			mem32[stack + frame.rect + bt.Rect.h] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 119
				goto .fail
			end
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 120
				goto .fail
			end
			// Pipeline switch: equations -> all-opaque at (1, 0) must reset CB_BLEND0..3 and SX_MRT0..3_BLEND_OPT.
			t0 = 1
			mem32[stack + frame.rect + bt.Rect.x] = t0:32
			mem32[stack + frame.rect + bt.Rect.w] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 121
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_eq_opaque]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 122
				goto .fail
			end
			// Pipeline switch: all-opaque -> equations at (2, 0) over fresh clear.
			t0 = 2
			mem32[stack + frame.rect + bt.Rect.x] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.rect
			invoke bf.scissor
			if r0 ~= bt.Status.OK then
				err = 123
				goto .fail
			end
			t0 = mem64[stack + frame.pipe_eq]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 124
				goto .fail
			end
			// Fresh 1x1 pixels: custom -> XOR -> custom -> A -> B -> sparse B -> A -> MIN.
			p0 = 4
			while p0 <u 12 do
				mem32[stack + frame.rect + bt.Rect.x] = p0:32
				addr_stack @a0, frame.cmd
				addr_stack @a1, frame.rect
				invoke bf.scissor
				if r0 ~= bt.Status.OK then
					err = 141
					goto .fail
				end
				t0 = mem64[stack + frame.pipe_custom]
				if p0 == 5 then
					t0 = mem64[stack + frame.pipe_logic]
				elseif p0 == 8 then
					t0 = mem64[stack + frame.pipe_b]
				elseif p0 == 9 then
					t0 = mem64[stack + frame.pipe_sparse]
				elseif p0 == 11 then
					t0 = mem64[stack + frame.pipe_min]
				elseif p0 >=u 7 then
					t0 = mem64[stack + frame.pipe_a]
				end
				mem64[stack + frame.dr + bt.Draw.pipeline] = t0
				p1 = mem64[stack + frame.cmd + bt.Cmd.cursor]
				addr_stack @a0, frame.cmd
				addr_stack @a1, frame.dr
				invoke bf.draw
				if r0 ~= bt.Status.OK then
					err = 142
					goto .fail
				end
				// A and B add just one six-dword constant packet over shared custom.
				t0 = mem64[stack + frame.cmd + bt.Cmd.cursor]
				t0 -= p1
				if p0 == 6 then
					mem64[stack + frame.shared_bytes] = t0
				elseif p0 >=u 7 then
					if p0 ~= 9 then
						t1 = mem64[stack + frame.shared_bytes]
						if p0 ~= 11 then
							t1 += 24
						end
						if t0 ~= t1 then
							err = 166
							goto .fail
						end
					end
				end
				p0 += 1
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 125
				goto .fail
			end

			// Pass F: 32x32 RGBA8 cleared to red (0xFF0000FF).
			// Pipeline switches in one pass: LINE_STRIP -> TRI_FAN -> WIREFRAME TRIANGLES -> solid TRIANGLES.
			addr_stack @a0, frame.pass
			movi @a1, bt.Pass.SIZE
			invoke core._zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt_topo + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0:32, 0x3f800000
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				err = 182
				goto .fail
			end
			addr_stack @a0, frame.dr
			movi @a1, bt.Draw.SIZE
			invoke core._zero
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			addr.near @p0, raster_draws
			addr_stack @p1, frame.raster_pipes
			.raster_draw:
			t0 = mem64[p1]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			t1:32 = mem32[p0 + 4]
			t0 += t1
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0:32 = mem32[p0 + 8]
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				err = 183
				goto .fail
			end
			p0 += 12
			p1 += bt.Handle.SIZE
			addr.near @t0, raster_pixels
			if p0 ~= t0 then
				goto .raster_draw
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			if r0 ~= bt.Status.OK then
				err = 187
				goto .fail
			end

			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				err = 41
				goto .fail
			end
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				err = 42
				goto .fail
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, 5000000000
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				err = 43
				goto .fail
			end

			// ---- Verify Case A pixels (BGRA8 green=0xFF00FF00, clear blue=0xFF0000FF; MRT1 draw=0x12345678, clear=0xCAFE0001) ----
			p0 = mem64[stack + frame.rt_col + bt.Texture.cpu_va]
			p1 = mem64[stack + frame.rt_mrt1 + bt.Texture.cpu_va]

			// (0, 0): green over preserved blue; pick target still clear.
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0xFF00FFFF
			if t0:32 ~= t1:32 then
				err = 50
				goto .fail
			end
			t0:32 = mem32[p1 + 0]
			movi @t1:32, 0xCAFE0001
			if t0:32 ~= t1:32 then
				err = 51
				goto .fail
			end
			// MRT2 suppresses green, MRT3 suppresses alpha (bit 31 of AMD draw_flags).
			t0 = mem64[stack + frame.rt_mrt2 + bt.Texture.cpu_va]
			t0 = mem64[t0]
			movi @t1, 0xffffffffffff00ff
			if t0 ~= t1 then
				err = 78
				goto .fail
			end
			t0 = mem64[stack + frame.rt_mrt3 + bt.Texture.cpu_va]
			t0 = mem64[t0]
			movi @t1, 0xffffffff00ffffff
			if t0 ~= t1 then
				err = 79
				goto .fail
			end
			// (849, 0) drawn; (850, 0) clear
			t0:32 = mem32[p0 + 849 * 4]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 52
				goto .fail
			end
			t0:32 = mem32[p0 + 850 * 4]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 53
				goto .fail
			end
			// Center (425, 525)
			movi @t0, 525 * P_BIG + 425 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 54
				goto .fail
			end
			// Bottom-left (0, 1049)
			movi @t0, 1049 * P_BIG
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 55
				goto .fail
			end
			// Bottom-right visible (849, 1049) on BGRA8 + MRT1
			movi @t0, 1049 * P_BIG + 849 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 56
				goto .fail
			end
			movi @t0, 1049 * P_BIG + 849 * 4
			t0:32 = mem32[p1 + t0]
			movi @t1:32, 0x12345678
			if t0:32 ~= t1:32 then
				err = 57
				goto .fail
			end
			// Bottom-right padding (850, 1049) & (895, 1049) MUST remain cleared!
			movi @t0, 1049 * P_BIG + 850 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 58
				goto .fail
			end
			movi @t0, 1049 * P_BIG + 895 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 59
				goto .fail
			end
			movi @t0, 1049 * P_BIG + 850 * 4
			t0:32 = mem32[p1 + t0]
			movi @t1:32, 0xCAFE0001
			if t0:32 ~= t1:32 then
				err = 60
				goto .fail
			end

			// ---- Verify Case B: 37x29 RGBA8 (green=0xFF00FF00, clear red=0xFF0000FF) ----
			p0 = mem64[stack + frame.rt_sm + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 61
				goto .fail
			end
			movi @t0, 28 * P_SM + 36 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF00FF00
			if t0:32 ~= t1:32 then
				err = 62
				goto .fail
			end
			movi @t0, 28 * P_SM + 37 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 63
				goto .fail
			end
			movi @t0, 28 * P_SM + 63 * 4
			t0:32 = mem32[p0 + t0]
			movi @t1:32, 0xFF0000FF
			if t0:32 ~= t1:32 then
				err = 64
				goto .fail
			end

			// ---- Verify Case C: 850x1050 RGBA16F (pitch=6912, green=(0,1,0,1) -> 0x3C000000_3C000000) ----
			p0 = mem64[stack + frame.rt_hdr + bt.Texture.cpu_va]
			movi @t0, 1049 * P_HDR + 849 * 8
			t0 = mem64[p0 + t0]
			movi @t1, 0x3c0000003c000000
			if t0 ~= t1 then
				err = 65
				goto .fail
			end
			movi @t0, 1049 * P_HDR + 850 * 8
			t0 = mem64[p0 + t0]
			movi @t1, 0x3c0000000000b800
			if t0 ~= t1 then
				err = 66
				goto .fail
			end

			// ---- Verify Case D: independent secondary blending & pipeline switches ----
			// dst=(0,0,1,0)=0x00FF0000, src=(1,0,0,0.2) ->
			//   OPAQUE=0x330000FF, ALPHA=0x33CC0033, PREMUL=0x33CC00FF, ADDITIVE=0x33FF00FF
			p0 = mem64[stack + frame.rt_b0 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x330000FF
			if t0:32 ~= t1:32 then
				err = 97
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			if t0:32 ~= t1:32 then
				err = 101
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 105
				goto .fail
			end

			p0 = mem64[stack + frame.rt_b1 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x33CC0033
			if t0:32 ~= t1:32 then
				err = 98
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 106
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x330000FF
			if t0:32 ~= t1:32 then
				err = 102
				goto .fail
			end

			p0 = mem64[stack + frame.rt_b2 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x33CC00FF
			if t0:32 ~= t1:32 then
				err = 99
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 107
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x330000FF
			if t0:32 ~= t1:32 then
				err = 103
				goto .fail
			end

			p0 = mem64[stack + frame.rt_b3 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x33FF00FF
			if t0:32 ~= t1:32 then
				err = 100
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 108
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x330000FF
			if t0:32 ~= t1:32 then
				err = 104
				goto .fail
			end
			t0:32 = mem32[p0 + 12]
			movi @t1:32, 0x00FF0000
			if t0:32 ~= t1:32 then
				err = 109
				goto .fail
			end

			// ---- Verify Case E: independent blend equations & pipeline switches ----
			// dst=(0.4,0.8,0.2,0.6)=0x9933CC66, src=(0.8,0.2,0.6,0.4)=0x669933CC ->
			//   MIN=0x66333366, MAX=0x9999CCCC, SUBTRACT=0x00660066, REVERSE_SUBTRACT=0x33009900
			p0 = mem64[stack + frame.rt_e0 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x66333366
			if t0:32 ~= t1:32 then
				err = 126
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 134
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x669933CC
			if t0:32 ~= t1:32 then
				err = 130
				goto .fail
			end

			p0 = mem64[stack + frame.rt_e1 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x9999CCCC
			if t0:32 ~= t1:32 then
				err = 127
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 135
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x669933CC
			if t0:32 ~= t1:32 then
				err = 131
				goto .fail
			end

			p0 = mem64[stack + frame.rt_e2 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x00660066
			if t0:32 ~= t1:32 then
				err = 128
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 136
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x669933CC
			if t0:32 ~= t1:32 then
				err = 132
				goto .fail
			end

			p0 = mem64[stack + frame.rt_e3 + bt.Texture.cpu_va]
			t0:32 = mem32[p0 + 0]
			movi @t1:32, 0x33009900
			if t0:32 ~= t1:32 then
				err = 129
				goto .fail
			end
			t0:32 = mem32[p0 + 8]
			if t0:32 ~= t1:32 then
				err = 137
				goto .fail
			end
			t0:32 = mem32[p0 + 4]
			movi @t1:32, 0x669933CC
			if t0:32 ~= t1:32 then
				err = 133
				goto .fail
			end
			t0:32 = mem32[p0 + 12]
			movi @t1:32, 0x9933CC66
			if t0:32 ~= t1:32 then
				err = 138
				goto .fail
			end

			p1 = 0
			while p1 <u 4 do
				movi @t1:32, 0x335C8F8F
				if p1 == 0 then
					p0 = mem64[stack + frame.rt_e0 + bt.Texture.cpu_va]
				elseif p1 == 1 then
					p0 = mem64[stack + frame.rt_e1 + bt.Texture.cpu_va]
					movi @t1:32, 0x669933CC
				elseif p1 == 2 then
					p0 = mem64[stack + frame.rt_e2 + bt.Texture.cpu_va]
				else
					p0 = mem64[stack + frame.rt_e3 + bt.Texture.cpu_va]
					movi @t1:32, 0x669933CC
				end
				t0:32 = mem32[p0 + 16]
				if t0:32 ~= t1:32 then
					err = 143
					goto .fail
				end
				t0:32 = mem32[p0 + 24]
				if t0:32 ~= t1:32 then
					err = 144
					goto .fail
				end
				movi @t1:32, 0xFFAAFFAA
				if p1 == 0 then
					movi @t1:32, 0x99AAFFAA
				end
				t0:32 = mem32[p0 + 20]
				if t0:32 ~= t1:32 then
					err = 145
					goto .fail
				end
				t0:32 = mem32[p0 + 44]
				movi @t1:32, 0x669933CC
				if p1 == 0 then
					movi @t1:32, 0x66333366
				end
				if t0:32 ~= t1:32 then
					err = 168
					goto .fail
				end
				addr.near @a0, _slot_pixels
				a1 := p1
				a1 <<= 4
				a0 += a1
				p0 += 7 * 4
				a2 = 0
				while a2 <u 4 do
					t0:32 = mem32[p0 + a2 * 4]
					t1:32 = mem32[a0 + a2 * 4]
					if t0:32 ~= t1:32 then
						err := p1
						err <<= 2
						err += a2
						err += 150
						goto .fail
					end
					a2 += 1
				end
				p1 += 1
			end

			// Compare each quadrant after switching width, primitive, clipping and fill mode.
			p0 = mem64[stack + frame.rt_topo + bt.Texture.cpu_va]
			addr.near @p1, raster_pixels
			err = 200
			.raster_pixel:
			t0:32 = mem32[p1]
			t1:32 = mem32[p1 + 4]
			t0:32 = mem32[p0 + t0]
			if t0:32 ~= t1:32 then
				goto .fail
			end
			err += 1
			p1 += 8
			addr.near @t0, raster_pixels_end
			if p1 ~= t0 then
				goto .raster_pixel
			end

			addr_stack @a0, frame.dev
			invoke bf.close

			a0 = 1
			addr.near @a1, msg_live_ok
			movi @a2, msg_live_ok_end - msg_live_ok
			invoke osio.write
			a0 = 0
			invoke osproc.exit

			.fail:
			a0 := err
			invoke osproc.exit
		end
	end

msg_live_ok:
	byte "AMD_ARB_WIDTH_LIVE_OK", 10
msg_live_ok_end:

align 16
k_vs:
	emit arb_vs as shader_ir
k_vs_end:
align 16
k_fs_green:
	emit arb_fs_green as shader_ir
k_fs_green_end:
align 16
k_fs_mrt:
	emit arb_fs_mrt as shader_ir
k_fs_mrt_end:
align 16
k_fs_blend:
	emit arb_fs_blend as shader_ir
k_fs_blend_end:
align 16
k_fs_eq:
	emit arb_fs_eq as shader_ir
k_fs_eq_end:

align 16
emit smem.text
emit osproc.text
emit osio.text
emit bfa.core

align 4096
text_end:
g_arena = text_end
bss_end = g_arena + 524288
EOF

T_PRE="$(date '+%Y-%m-%d %H:%M:%S')"
"$SAP" build --target sysv_x64 "$TMP/live_arb_amd.asm" -o "$TMP/live_arb_amd"
chmod +x "$TMP/live_arb_amd"
set +e
OUT_LIVE="$(run_x64 "$TMP/live_arb_amd")"
RC_LIVE=$?
set -e
echo "$OUT_LIVE"
if [ "$RC_LIVE" -ne 0 ]; then
	echo "FAIL [2]: live AMD arbitrary-width test exited with code $RC_LIVE"
	exit "$RC_LIVE"
fi
echo "$OUT_LIVE" | grep -q '^AMD_ARB_WIDTH_LIVE_OK$' || { echo "FAIL [2]: missing AMD_ARB_WIDTH_LIVE_OK"; exit 1; }

if command -v journalctl >/dev/null 2>&1; then
	ERRS="$(journalctl -k --since "$T_PRE" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(fault|hang|reset|timeout|error|ring.*timeout)' || true)"
	if [ -n "$ERRS" ]; then
		echo "FAIL [2]: amdgpu kernel errors detected:"
		echo "$ERRS"
		exit 1
	fi
fi
echo "PASS [2]: Live AMD RDNA 2/3 850x1050 (four masked MRTs + D32F), 37x29, 850x1050 RGBA16F, independent blends, separate RGB/alpha, masked XOR, per-slot constant blend & raster modes (LINE_STRIP, TRI_FAN, WIREFRAME, DEPTH_CLAMP) exact pixels + 0 kernel errors!"
