#!/usr/bin/env bash
# tests/test_bifrost_shader_ir_auto.sh — Issue #272 Milestone I4B Verification:
#   (a) 6-ABI / dual-arch contract + pin-safe + fmt proofs on shader_lower.asm and all
#       5 hardware drivers (driver_amd, driver_adreno, driver_metal, driver_intel, driver_nvidia).
#   (b) Pure ProgramKind.SHADER_IR VS + FS lowering via shader_lower.resolve_program to
#       amd_rdna2, amd_rdna3, adreno_a7xx, apple_msl, intel_xe, nvidia_sm80, and dxil.
#   (c) Complex 44-vreg (v0..v43) Adreno A7xx fragment shader lowers cleanly with full_regs <= 48.
#   (d) Live AMD RX 6700 XT (guarded if /dev/dri/renderD* absent): 3D pipeline built from a PURE
#       ProgramKind.SHADER_IR bundle (zero pre-baked amd_rdna2 bytes), exact green triangle pixel,
#       and 0 amdgpu kernel errors.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bifrost_shader_ir_auto.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== [a] 6-ABI / Dual-Arch Contract + Pin-Safe + Fmt Proofs ==="
for f in \
	std/bifrost/drivers/shader_lower.asm \
	std/bifrost/drivers/amd.asm \
	std/bifrost/drivers/adreno.asm \
	std/bifrost/drivers/metal.asm \
	std/bifrost/drivers/intel.asm \
	std/bifrost/drivers/nvidia.asm; do
	"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null \
		|| { echo "FAIL: $f failed 6-ABI proof/lint/fmt"; exit 1; }
	echo "  PASS: $f (all 6 ABIs PROVEN, 0 findings)"
done
echo "PASS [a]: shader_lower + all 5 hardware drivers PROVEN (6 ABIs, 0 findings)."

echo "=== [b+c] Pure SHADER_IR VS/FS 7-Target Lowering + 44-vreg Adreno FS ==="
cat > "$TMP/auto_lower.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/shader_lower.asm" as shl
import "std/gpu/shader_ir.hydro" as shir

SCR_BYTES = 262144

shader vertex ir_auto_vs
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

shader fragment ir_auto_fs
	let r @ v4, g @ v5, b @ v6, a @ v7
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	r = v0
	g = v1
	b = v2
	a = v3
	v0 = r
	v1 = g
	v2 = b
	v3 = a
	end_shader
end

shader fragment ir_auto_fs44
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	v4 = 1.0
	v5 = 1.0
	v6 = 1.0
	v7 = 1.0
	v8 = 1.0
	v9 = 1.0
	v10 = 1.0
	v11 = 1.0
	v12 = 1.0
	v13 = 1.0
	v14 = 1.0
	v15 = 1.0
	v16 = 1.0
	v17 = 1.0
	v18 = 1.0
	v19 = 1.0
	v20 = 1.0
	v21 = 1.0
	v22 = 1.0
	v23 = 1.0
	v24 = 1.0
	v25 = 1.0
	v26 = 1.0
	v27 = 1.0
	v28 = 1.0
	v29 = 1.0
	v30 = 1.0
	v31 = 1.0
	v32 = 1.0
	v33 = 1.0
	v34 = 1.0
	v35 = 1.0
	v36 = 1.0
	v37 = 1.0
	v38 = 1.0
	v39 = 1.0
	v40 = 1.0
	v41 = 1.0
	v42 = 1.0
	v43 = 1.0
	v0 = v43
	v1 = v42
	v2 = v41
	v3 = v40
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
// _make_prog(prog: *bt.Program, ops: u64, bytes: u64, stage: u32)
_make_prog:
	do
		let prog @ abi.s0, ops @ abi.s1, nb @ abi.s2, stage_v @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			prog := a0
			ops := a1
			nb := a2
			stage_v:32 = a3:32
			a0 := prog
			a1 = bt.Program.SIZE
			invoke core._zero
			t0 = bt.ProgramKind.SHADER_IR
			mem32[prog + bt.Program.kind] = t0:32
			t0 = bt.IsaId.SHADER_IR
			mem32[prog + bt.Program.isa_id] = t0:32
			mem64[prog + bt.Program.code_ptr] = ops
			mem64[prog + bt.Program.code_bytes] = nb
			t0 = 1
			mem32[prog + bt.Program.local_x] = t0:32
			mem32[prog + bt.Program.local_y] = t0:32
			mem32[prog + bt.Program.local_z] = t0:32
			t1:32 = stage_v:32
			t1:32 <<= 8
			mem32[prog + bt.Program.num_bufs] = t1:32
		end
		ret
	end

align 4
// _check_target(prog: *const bt.Program, tkind: u32, sub: u32, err_base: u32) -> 0 ok
_check_target:
	do
		let prog @ abi.s0, tkind @ abi.s1, sub @ abi.s2, err_base @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(rdesc: shl.ResolveDesc, out_p: bt.Program), align 16
			if a0 == 0 then
				r0 = 1
				goto .done
			end
			prog := a0
			tkind:32 = a1:32
			sub:32 = a2:32
			err_base:32 = a3:32
			addr_stack @a0, frame.rdesc
			a1 = shl.ResolveDesc.SIZE
			invoke core._zero
			mem64[stack + frame.rdesc + shl.ResolveDesc.prog] = prog
			addr.near @t0, g_scratch
			mem64[stack + frame.rdesc + shl.ResolveDesc.scratch_code] = t0
			movi @t0, SCR_BYTES
			mem64[stack + frame.rdesc + shl.ResolveDesc.scratch_cap] = t0
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_kind] = tkind:32
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_subrev] = sub:32
			t0:32 = mem32[prog + bt.Program.num_bufs]
			t0:32 >>= 8
			t0:32 &= 0xff
			mem32[stack + frame.rdesc + shl.ResolveDesc.stage] = t0:32
			addr_stack @a0, frame.rdesc
			addr_stack @a1, frame.out_p
			invoke shl.resolve_program
			if r0 ~= bt.Status.OK then
				r0:32 = err_base:32
				r0:32 += 1
				goto .done
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_bytes]
			if t0 == 0 then
				r0:32 = err_base:32
				r0:32 += 2
				goto .done
			end
			t0:32 = mem32[stack + frame.out_p + bt.Program.kind]
			if t0:32 ~= bt.ProgramKind.NATIVE then
				r0:32 = err_base:32
				r0:32 += 3
				goto .done
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_ptr]
			if t0 == 0 then
				r0:32 = err_base:32
				r0:32 += 4
				goto .done
			end
			t0:32 = mem32[stack + frame.out_p + bt.Program.num_bufs]
			t0:32 &= 0xff
			t1:32 = mem32[prog + bt.Program.num_bufs]
			t1:32 &= 0xff
			if t0:32 ~= t1:32 then
				r0:32 = err_base:32
				r0:32 += 5
				goto .done
			end
			if tkind:32 == bt.BackendKind.METAL then
				// MSL source must be NUL-terminated UTF-8 text
				t0 = mem64[stack + frame.out_p + bt.Program.code_ptr]
				t1 = mem64[stack + frame.out_p + bt.Program.code_bytes]
				a0 = mem8[t0 + t1]
				if a0:32 ~= 0 then
					r0:32 = err_base:32
					r0:32 += 6
					goto .done
				end
			end
			r0 = 0
			.done:
		end
		ret
	end

align 4
_start:
	do
		let prog @ abi.s0, i @ abi.s1, err @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(prog: bt.Program, rdesc: shl.ResolveDesc, out_p: bt.Program), align 16
			err = 0
			// ---- Stage loop: VS then FS ----
			i = 0
			while i <u 2 do
				if i == 0 then
					addr.near @a1, k_ir_vs
					movi @a2, k_ir_vs_end - k_ir_vs
					a3 = shir.SH_STAGE_VERTEX
				else
					addr.near @a1, k_ir_fs
					movi @a2, k_ir_fs_end - k_ir_fs
					a3 = shir.SH_STAGE_FRAGMENT
				end
				addr_stack @a0, frame.prog
				invoke _make_prog
				// amd_rdna2
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.AMD
				a2 = 0
				a3 = 20
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				// amd_rdna3
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.AMD
				a2 = 3
				a3 = 30
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				// adreno_a7xx
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.ADRENO
				a2 = 0
				a3 = 40
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				// apple_msl
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.METAL
				a2 = 0
				a3 = 50
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				// intel_xe (target_subrev 3 -> eu ISA_XE)
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.INTEL
				a2 = 3
				a3 = 60
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				// nvidia_sm80
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.NVIDIA
				a2 = 0
				a3 = 70
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				// dxil (subrev 12 selects DXIL when target_kind is not a hardware kind)
				addr_stack @a0, frame.prog
				a1 = bt.BackendKind.AUTO
				a2 = 12
				a3 = 80
				invoke _check_target
				if r0 ~= 0 then
					err = r0
					goto .fail
				end
				i += 1
			end

			// ---- Complex 44-vreg (v0..v43) Adreno A7xx fragment shader ----
			addr_stack @a0, frame.prog
			addr.near @a1, k_ir_fs44
			movi @a2, k_ir_fs44_end - k_ir_fs44
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _make_prog
			addr_stack @a0, frame.rdesc
			a1 = shl.ResolveDesc.SIZE
			invoke core._zero
			addr_stack @t0, frame.prog
			mem64[stack + frame.rdesc + shl.ResolveDesc.prog] = t0
			addr.near @t0, g_scratch
			mem64[stack + frame.rdesc + shl.ResolveDesc.scratch_code] = t0
			movi @t0, SCR_BYTES
			mem64[stack + frame.rdesc + shl.ResolveDesc.scratch_cap] = t0
			t0 = bt.BackendKind.ADRENO
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_kind] = t0:32
			t0 = 0
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_subrev] = t0:32
			t0 = shir.SH_STAGE_FRAGMENT
			mem32[stack + frame.rdesc + shl.ResolveDesc.stage] = t0:32
			addr_stack @a0, frame.rdesc
			addr_stack @a1, frame.out_p
			invoke shl.resolve_program
			if r0 ~= bt.Status.OK then
				err = 104
				goto .fail
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_bytes]
			if t0 == 0 then
				err = 105
				goto .fail
			end
			t0:32 = mem32[stack + frame.out_p + bt.Program.full_regs]
			if t0:32 == 0 then
				err = 106
				goto .fail
			end
			if t0:32 >u 48 then
				err = 107
				goto .fail
			end

			a0 = osio.STDOUT_FD
			addr.near @a1, s_auto_ok
			a2 = 28
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
			.fail:
			a0 = osio.STDOUT_FD
			addr.near @a1, s_auto_err
			a2 = 5
			invoke osio.write_all
			a0 := err
			invoke osproc.exit
		end
	end

s_auto_ok:  byte "AUTO_SHADER_IR_DOWNLEVEL_OK\n"
s_auto_err: byte "FAIL="

emit smem.text
emit core.text
emit osproc.text
emit osio.text
emit fmt.text
emit shl.all_lowerers

align 16
k_ir_vs:
	emit ir_auto_vs as shader_ir
k_ir_vs_end:
align 16
k_ir_fs:
	emit ir_auto_fs as shader_ir
k_ir_fs_end:
align 16
k_ir_fs44:
	emit ir_auto_fs44 as shader_ir
k_ir_fs44_end:

text_end:
align 4096
g_scratch:
bss_end = g_scratch + SCR_BYTES
EOF

"$SAP" build --target sysv_x64 "$TMP/auto_lower.asm" -o "$TMP/auto_lower"
chmod +x "$TMP/auto_lower"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	set +e
	OUT_AUTO="$(run_x64 "$TMP/auto_lower")"
	RC_AUTO=$?
	set -e
	echo "$OUT_AUTO"
	if [ "$RC_AUTO" -ne 0 ]; then
		echo "FAIL [b+c]: 7-target SHADER_IR lowering exited with code $RC_AUTO"
		exit "$RC_AUTO"
	fi
	echo "$OUT_AUTO" | grep -q '^AUTO_SHADER_IR_DOWNLEVEL_OK$' || { echo "FAIL [b+c]: missing success marker"; exit 1; }
	echo "PASS [b+c]: VS+FS pure SHADER_IR -> all 7 targets; 44-vreg Adreno FS full_regs <= 48."
else
	echo "SKIP [b+c]: x86_64 execution unavailable on this host."
fi

echo "=== [d] Live AMD RX 6700 XT Pure-SHADER_IR-Bundle 3D Pipeline ==="
LIVE_RENDER=""
for d in /dev/dri/renderD*; do
	if [ -r "$d" ]; then
		LIVE_RENDER="$d"
		break
	fi
done
if [ -z "$LIVE_RENDER" ]; then
	echo "SKIP [d]: no readable /dev/dri/renderD* device on this host."
else
	cat > "$TMP/live_ir_amd.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa
import "std/gpu/shader_ir.hydro" as shir

IMG_W    = 64
IMG_H    = 64
FB_BYTES = IMG_W * IMG_H * 4
BG_RGBA  = 0xff1e1410

shader vertex ir_live_vs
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

shader fragment ir_live_fs
	v0 = 0.0
	v1 = 1.0
	v2 = 0.0
	v3 = 1.0
	end_shader
end

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 4
// _init_ir_entry(e: *bt.ProgramEntry, ops: u64, nb: u64, stage: u32)
_init_ir_entry:
	do
		let e @ abi.s0, ops @ abi.s1, nb @ abi.s2, stage_v @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			e := a0
			ops := a1
			nb := a2
			stage_v:32 = a3:32
			a0 := e
			movi @a1, bt.ProgramEntry.SIZE
			invoke core._zero
			t0 = bt.IsaId.SHADER_IR
			mem32[e + bt.ProgramEntry.isa_id] = t0:32
			t0 = bt.ProgramKind.SHADER_IR
			mem32[e + bt.ProgramEntry.prog + bt.Program.kind] = t0:32
			t0 = bt.IsaId.SHADER_IR
			mem32[e + bt.ProgramEntry.prog + bt.Program.isa_id] = t0:32
			mem64[e + bt.ProgramEntry.prog + bt.Program.code_ptr] = ops
			mem64[e + bt.ProgramEntry.prog + bt.Program.code_bytes] = nb
			t0 = 1
			mem32[e + bt.ProgramEntry.prog + bt.Program.local_x] = t0:32
			mem32[e + bt.ProgramEntry.prog + bt.Program.local_y] = t0:32
			mem32[e + bt.ProgramEntry.prog + bt.Program.local_z] = t0:32
			t1:32 = stage_v:32
			t1:32 <<= 8
			mem32[e + bt.ProgramEntry.prog + bt.Program.num_bufs] = t1:32
		end
		ret
	end

// 3 vertices (pos vec4 + col vec4 = 32B/vert)
align 16
tri_verts:
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000

align 4
_start:
	do
		let res @ abi.s0, fb_cpu @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, locals(dev: bt.Device, dd: bt.DeviceDesc, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rt: bt.Texture, tdesc: bt.TextureDesc, gdesc: bt.GfxDesc, pipe: bt.Handle, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, fence: bt.Fence, b_vs: bt.ProgramEntry, b_fs: bt.ProgramEntry), align 16
			addr_stack @a0, frame.dd
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.dd + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.dd + bt.DeviceDesc.power] = t0:32
			t0 = bt.DeviceFlags.VALIDATE_PM4 | bt.DeviceFlags.REQUIRE_GFX | bt.DeviceFlags.REQUIRE_MRT
			mem32[stack + frame.dd + bt.DeviceDesc.flags] = t0:32
			addr.near @t0, g_arena_amd
			mem64[stack + frame.dd + bt.DeviceDesc.mem] = t0
			movi @t0, 524288
			mem64[stack + frame.dd + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.dd
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				r0 = 10
				goto .done
			end

			// Allocate slab for IB + VB
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				r0 = 11
				goto .done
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
			addr.near @a1, tri_verts
			movi @a2, 96
			invoke core._copy

			// 64x64 RGBA8 render target
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke core._zero
			t0 = IMG_W
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = IMG_H
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.GPU | bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				r0 = 12
				goto .cleanup
			end

			// Pure ProgramKind.SHADER_IR 1-entry bundles (ZERO pre-baked RDNA bytes!)
			addr_stack @a0, frame.b_vs
			addr.near @a1, k_ir_live_vs
			movi @a2, k_ir_live_vs_end - k_ir_live_vs
			a3 = shir.SH_STAGE_VERTEX
			invoke _init_ir_entry
			addr_stack @a0, frame.b_fs
			addr.near @a1, k_ir_live_fs
			movi @a2, k_ir_live_fs_end - k_ir_live_fs
			a3 = shir.SH_STAGE_FRAGMENT
			invoke _init_ir_entry

			addr_stack @a0, frame.gdesc
			a1 = bt.GfxDesc.SIZE
			invoke core._zero
			t0 = bt.ProgramKind.BUNDLE
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.kind] = t0:32
			addr_stack @t0, frame.b_vs
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			t0 = 1
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			t0 = bt.ProgramKind.BUNDLE
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.kind] = t0:32
			addr_stack @t0, frame.b_fs
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			t0 = 1
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			t0 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt] = t0:32
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				r0 = 13
				goto .cleanup
			end

			// Record clear + draw triangle + submit/wait
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				r0 = 14
				goto .cleanup
			end
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke core._zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0, BG_RGBA
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				r0 = 15
				goto .cleanup
			end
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
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				r0 = 16
				goto .cleanup
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				r0 = 17
				goto .cleanup
			end
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				r0 = 18
				goto .cleanup
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				r0 = 19
				goto .cleanup
			end

			fb_cpu = mem64[stack + frame.rt + bt.Texture.cpu_va]
			t0:32 = mem32[fb_cpu]
			movi @t1, BG_RGBA
			if t0:32 ~= t1:32 then
				r0 = 20
				goto .cleanup
			end
			movi @t0, (32 * IMG_W + 32) * 4
			t0:32 = mem32[fb_cpu + t0]
			movi @t1, 0xff00ff00
			if t0:32 ~= t1:32 then
				r0 = 21
				goto .cleanup
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_live_ok
			movi @a2, 23
			invoke osio.write_all
			r0 = 0

			.cleanup:
			res := r0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.rt
			invoke bf.free_texture
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			addr_stack @a0, frame.dev
			invoke bf.close
			r0 := res
			.done:
			a0 := r0
			invoke osproc.exit
		end
	end

s_live_ok: byte "SHADER_IR_AUTO_LIVE_OK\n"

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core

align 16
k_ir_live_vs:
	emit ir_live_vs as shader_ir
k_ir_live_vs_end:
align 16
k_ir_live_fs:
	emit ir_live_fs as shader_ir
k_ir_live_fs_end:

text_end:
align 4096
g_arena_amd:
bss_end = g_arena_amd + 524288
EOF

	if grep -qE 'amd_rdna[23]' "$TMP/live_ir_amd.asm"; then
		echo "FAIL [d]: live test must contain ZERO pre-baked amd_rdna2/3 bytes"
		exit 1
	fi
	"$SAP" build --target sysv_x64 "$TMP/live_ir_amd.asm" -o "$TMP/live_ir_amd"
	chmod +x "$TMP/live_ir_amd"
	echo "PASS: compiled pure SHADER_IR-bundle live AMD ELF64 ($(wc -c < "$TMP/live_ir_amd") bytes, zero pre-baked RDNA bytes)."

	T_LIVE="$(date '+%Y-%m-%d %H:%M:%S')"
	set +e
	OUT_LIVE="$(run_x64 "$TMP/live_ir_amd")"
	RC_LIVE=$?
	set -e
	echo "$OUT_LIVE"
	if [ "$RC_LIVE" -ne 0 ]; then
		echo "FAIL [d]: live AMD pure-SHADER_IR 3D test exited with code $RC_LIVE"
		exit "$RC_LIVE"
	fi
	AMDGPU_ERRS="$(journalctl -k --since "$T_LIVE" --no-pager 2>/dev/null | grep -iE 'amdgpu.*(error|fault|hang|reset|ring.*timeout|gpu reset|vm_fault)' || true)"
	if [ -n "$AMDGPU_ERRS" ]; then
		echo "FAIL [d]: amdgpu kernel errors detected during live SHADER_IR 3D test:"
		echo "$AMDGPU_ERRS"
		exit 1
	fi
	echo "$OUT_LIVE" | grep -q '^SHADER_IR_AUTO_LIVE_OK$' || { echo "FAIL [d]: missing success marker"; exit 1; }
	echo "PASS [d]: Live AMD RX 6700 XT pure SHADER_IR-bundle 3D triangle exact pixel + 0 amdgpu kernel errors."
fi
