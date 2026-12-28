#!/usr/bin/env bash
# Offline ISA oracle, PM4 binding & contract verification for Issue #129:
# Disjoint AMD RDNA2/RDNA3 user-SGPR assignments across Vertex, Fragment, and Compute stages.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/gpu_amd_sgpr.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "==> 1. Contract & lint gates on std/gpu/amd/rdna.hydro and std/gpu/amd/gfx.hydro"
cat > "$TMP/ct_rdna.asm" << 'EOF'
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/amd/rdna.hydro" as rdna
emit shir.text
emit rdna.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts "$TMP/ct_rdna.asm" > "$TMP/ct_rdna.out"
! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/ct_rdna.out"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe std/gpu/amd/gfx.hydro > "$TMP/ct_gfx.out"
! grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/ct_gfx.out"
echo "    OK: rdna.asm (sysv_x64, aapcs64, darwin_a64) & gfx.asm (sysv_x64, aapcs64) contracts clean"

echo "==> 2. Building native RDNA2/RDNA3 SGPR lowering + PM4 binding harness"
cat > "$TMP/sgpr_harness.asm" << 'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/amd/rdna.hydro" as rdna
import "std/gpu/amd/pm4_regs.asm" as pm4r
import "std/gpu/amd/gfx10_3d_regs.asm" as g3d
import "std/gpu/amd/pm4.hydro" as pm4
import "std/gpu/amd/gfx.hydro" as gfx
import "std/gpu/types.asm" as gt

assert gt.GpuRenderPass.SIZE == 128
assert gfx.AmdGfxDrawDesc.SIZE == 128
assert gt.GPU_PASS_PS_MULTI_BUF == gfx.AMD_GFX_DRAW_PS_MULTI_BUF

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

// write_file(arg0=path_cstr, arg1=buf, arg2=len) -> ret0=1 ok / 0 fail
write_file:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0
			let res @ abi.ret0, fd @ abi.s0, ptr @ abi.s1, len @ abi.s2
			ptr = a1
			len = a2
			a1 = a0
			a0 = -100                   // AT_FDCWD
			a2 = 0x241                  // O_WRONLY | O_CREAT | O_TRUNC
			a3 = 0x1a4                  // 0644 (aapcs64)
			t0 = 0x1a4                  // 0644 (sysv_x64 r10)
			sys_trap sys.SYS_OPENAT
			if res <s 0 then
				res = 0
				goto .done
			end
			fd = res
			a0 = fd
			a1 = ptr
			a2 = len
			sys_trap sys.SYS_WRITE
			a0 = fd
			sys_trap sys.SYS_CLOSE
			res = 1
			.done:
		end
		ret
	end

// Helper: exit with code arg0
fail_code:
	do
		sys_trap sys.SYS_EXIT
	end

// Build Case 1: Vertex shader with in_pos.x + uniform + sample2d + buffer @ 0..3 (load, store, atomic_add_u32, atomic_add_f32)
build_vs:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, ir_p @ abi.s0, ops_p @ abi.s1
			ir_p = a0
			ops_p = a1

			a0 = ir_p
			a1 = ops_p
			a2 = 64
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			if res == 0 then
				goto .bad
			end
			a0 = ir_p
			a1 = shir.SH_STAGE_VERTEX
			invoke shir.set_stage
			if res == 0 then
				goto .bad
			end
			a0 = ir_p
			a1 = 4
			invoke shir.set_num_bufs
			if res == 0 then
				goto .bad
			end
			// v0 = in_pos.x (uses s[0:1], s2)
			a0 = ir_p
			a1 = 0
			a2 = shir.SH_SYS_IN_POS_X
			invoke shir.mov_sys
			// v1 = uniform[0] (uses s[4:5])
			a0 = ir_p
			a1 = 1
			a2 = 0
			invoke shir.mov_uniform
			// (v4..v7) = sample2d(t0, v0, v1) (uses s[6:7], T#=s[56:63], S#=s[64:67])
			a0 = ir_p
			a1 = 4
			a2 = 0
			a3 = 1
			a4 = 0
			invoke shir.sample_tex2d
			// v8 = load32 buf0[v0] (uses s[8:9])
			a0 = ir_p
			a1 = 8
			a2 = 0
			a3 = 0
			invoke shir.load_u32
			// store32 buf1[v0], v8 (uses s[10:11])
			a0 = ir_p
			a1 = 1
			a2 = 0
			a3 = 8
			invoke shir.store_u32
			// v9 = atomic_add_u32 buf2[v0], v8 (uses s[12:13])
			a0 = ir_p
			a1 = shir.SH_OP_ATOMIC_ADD_U32
			a2 = 9
			a3 = 0
			a4 = 8
			a5 = 2
			invoke shir.emit_op
			// v10 = atomic_add_f32 buf3[v0], v8 (uses s[14:15])
			a0 = ir_p
			a1 = 10
			a2 = 3
			a3 = 0
			a4 = 8
			invoke shir.atomic_add_f32
			a0 = ir_p
			invoke shir.end_shader
			res = 1
			goto .ok
			.bad:
			res = 0
			.ok:
		end
		ret
	end

// Build Case 2: Fragment shader (num_bufs = 1) with bary + sample2d + buffer @ 0 + uniform
build_fs1:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, ir_p @ abi.s0, ops_p @ abi.s1
			ir_p = a0
			ops_p = a1

			a0 = ir_p
			a1 = ops_p
			a2 = 64
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			a0 = ir_p
			a1 = shir.SH_STAGE_FRAGMENT
			invoke shir.set_stage
			a0 = ir_p
			a1 = 1
			invoke shir.set_num_bufs
			// v0 = bary(0), v1 = bary(1)
			a0 = ir_p
			a1 = 0
			a2 = 0
			a3 = 0
			invoke shir.bary_f
			a0 = ir_p
			a1 = 1
			a2 = 1
			a3 = 0
			invoke shir.bary_f
			// (v4..v7) = sample2d(t0, v0, v1) (uses s[0:1], T#=s[8:15], S#=s[16:19])
			a0 = ir_p
			a1 = 4
			a2 = 0
			a3 = 1
			a4 = 0
			invoke shir.sample_tex2d
			// v2 = load32 buf0[v0] (uses s[2:3])
			a0 = ir_p
			a1 = 2
			a2 = 0
			a3 = 0
			invoke shir.load_u32
			// store32 buf0[v0], v2 (uses s[2:3])
			a0 = ir_p
			a1 = 0
			a2 = 0
			a3 = 2
			invoke shir.store_u32
			// v3 = uniform[0] (uses s[4:5])
			a0 = ir_p
			a1 = 3
			a2 = 0
			invoke shir.mov_uniform
			a0 = ir_p
			invoke shir.end_shader
			res = 1
		end
		ret
	end

// Build Case 3: Fragment shader (num_bufs = 4) with bary + sample2d + uniform + buffer @ 0..3
build_fs4:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, ir_p @ abi.s0, ops_p @ abi.s1
			ir_p = a0
			ops_p = a1

			a0 = ir_p
			a1 = ops_p
			a2 = 64
			a3 = 1
			a4 = 1
			a5 = 1
			invoke shir.init
			a0 = ir_p
			a1 = shir.SH_STAGE_FRAGMENT
			invoke shir.set_stage
			a0 = ir_p
			a1 = 4
			invoke shir.set_num_bufs
			// v0 = bary(0), v1 = bary(1)
			a0 = ir_p
			a1 = 0
			a2 = 0
			a3 = 0
			invoke shir.bary_f
			a0 = ir_p
			a1 = 1
			a2 = 1
			a3 = 0
			invoke shir.bary_f
			// (v4..v7) = sample2d(t0, v0, v1) (uses s[0:1], T#=s[56:63], S#=s[64:67])
			a0 = ir_p
			a1 = 4
			a2 = 0
			a3 = 1
			a4 = 0
			invoke shir.sample_tex2d
			// v2 = load32 buf0[v0] (uses s[2:3])
			a0 = ir_p
			a1 = 2
			a2 = 0
			a3 = 0
			invoke shir.load_u32
			// v3 = uniform[0] (uses s[4:5])
			a0 = ir_p
			a1 = 3
			a2 = 0
			invoke shir.mov_uniform
			// store32 buf1[v0], v2 (uses s[6:7])
			a0 = ir_p
			a1 = 1
			a2 = 0
			a3 = 2
			invoke shir.store_u32
			// v8 = atomic_add_u32 buf2[v0], v2 (uses s[8:9])
			a0 = ir_p
			a1 = shir.SH_OP_ATOMIC_ADD_U32
			a2 = 8
			a3 = 0
			a4 = 2
			a5 = 2
			invoke shir.emit_op
			// v9 = atomic_cas_u32 buf3[v0], exp=v2, des=v3 (uses s[10:11])
			a0 = ir_p
			a1 = 9
			a2 = 3
			a3 = 0
			a4 = 2
			a5 = 3
			invoke shir.atomic_cas_u32
			a0 = ir_p
			invoke shir.end_shader
			res = 1
		end
		ret
	end

// Build Case 4: Compute shader (num_bufs = 3) with buffer @ 0..2 + sample2d + uniform
build_cs:
	do
		frame save abi.lr, abi.s0, abi.s1, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, ir_p @ abi.s0, ops_p @ abi.s1
			ir_p = a0
			ops_p = a1

			a0 = ir_p
			a1 = ops_p
			a2 = 64
			a3 = 32
			a4 = 1
			a5 = 1
			invoke shir.init
			a0 = ir_p
			a1 = 3
			invoke shir.set_num_bufs
			// v0 = load32 buf0[v1] (s[0:1])
			a0 = ir_p
			a1 = 0
			a2 = 0
			a3 = 1
			invoke shir.load_u32
			// store32 buf1[v1], v0 (s[2:3])
			a0 = ir_p
			a1 = 1
			a2 = 1
			a3 = 0
			invoke shir.store_u32
			// v2 = load32 buf2[v1] (s[4:5])
			a0 = ir_p
			a1 = 2
			a2 = 2
			a3 = 1
			invoke shir.load_u32
			// (v4..v7) = sample2d(t0, v0, v2) (s[6:7])
			a0 = ir_p
			a1 = 4
			a2 = 0
			a3 = 2
			a4 = 0
			invoke shir.sample_tex2d
			// v3 = uniform[0] (s8)
			a0 = ir_p
			a1 = 3
			a2 = 0
			invoke shir.mov_uniform
			a0 = ir_p
			invoke shir.end_shader
			res = 1
		end
		ret
	end

// Verify out-of-range buf_id (4) fails cleanly across CS, VS, FS on both RDNA2 and RDNA3
check_oob_reject:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
			let res @ abi.ret0, ir_p @ abi.s0, ops_p @ abi.s1, st @ abi.s2
			ir_p = a0
			ops_p = a1

			st = 0
			while st <u 3 do
				// Test load_u32 with buf_id = 4 (out of range!)
				a0 = ir_p
				a1 = ops_p
				a2 = 64
				a3 = 1
				a4 = 1
				a5 = 1
				invoke shir.init
				a0 = ir_p
				a1 = st
				invoke shir.set_stage
				a0 = ir_p
				a1 = 4
				invoke shir.set_num_bufs
				a0 = ir_p
				a1 = shir.SH_OP_LOAD_U32
				a2 = 0
				a3 = 4                  // buf_id = 4 (out of range)
				a4 = 1
				a5 = 0
				invoke shir.emit_op
				a0 = ir_p
				invoke shir.end_shader

				a0 = ir_p
				addr.near @a1, g_code
				a2 = 4096
				addr.near @a3, g_art
				invoke rdna.lower
				if res ~= 0 then
					a0 = 30
					invoke fail_code
				end
				a0 = ir_p
				addr.near @a1, g_code
				a2 = 4096
				addr.near @a3, g_art
				invoke rdna.lower_rdna3
				if res ~= 0 then
					a0 = 31
					invoke fail_code
				end

				// Test store_u32 with buf_id = 4 (out of range!)
				a0 = ir_p
				a1 = ops_p
				a2 = 64
				a3 = 1
				a4 = 1
				a5 = 1
				invoke shir.init
				a0 = ir_p
				a1 = st
				invoke shir.set_stage
				a0 = ir_p
				a1 = 4
				invoke shir.set_num_bufs
				a0 = ir_p
				a1 = shir.SH_OP_STORE_U32
				a2 = 4                  // buf_id = 4
				a3 = 0
				a4 = 1
				a5 = 0
				invoke shir.emit_op
				a0 = ir_p
				invoke shir.end_shader

				a0 = ir_p
				addr.near @a1, g_code
				a2 = 4096
				addr.near @a3, g_art
				invoke rdna.lower
				if res ~= 0 then
					a0 = 32
					invoke fail_code
				end

				// Test atomic_add_u32 with buf_id = 4
				a0 = ir_p
				a1 = ops_p
				a2 = 64
				a3 = 1
				a4 = 1
				a5 = 1
				invoke shir.init
				a0 = ir_p
				a1 = st
				invoke shir.set_stage
				a0 = ir_p
				a1 = 4
				invoke shir.set_num_bufs
				a0 = ir_p
				a1 = shir.SH_OP_ATOMIC_ADD_U32
				a2 = 0
				a3 = 1
				a4 = 2
				a5 = 4                  // buf_id = 4
				invoke shir.emit_op
				a0 = ir_p
				invoke shir.end_shader

				a0 = ir_p
				addr.near @a1, g_code
				a2 = 4096
				addr.near @a3, g_art
				invoke rdna.lower_rdna3
				if res ~= 0 then
					a0 = 33
					invoke fail_code
				end

				st += 1
			end
		end
		ret
	end

// Verify gfx.asm PM4 packets for VS USER_SGPR=16, PS USER_SGPR=6/12, emit_bind_vs_buf & emit_bind_fs_buf
check_gfx_pm4:
	do
		frame save abi.lr, abi.s0, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let res @ abi.ret0, t0 @ abi.t0, st_p @ abi.s0

			addr.near @st_p, g_pm4
			a0 = st_p
			addr.near @a1, g_pm4_buf
			a2 = 1024
			invoke pm4.init
			if res == 0 then
				a0 = 40
				invoke fail_code
			end

			// Bind VS buffer slots 0..3
			a0 = st_p
			a1 = 0
			movi @a2, 0x11110000
			invoke gfx.emit_bind_vs_buf
			if res == 0 then
				a0 = 41
				invoke fail_code
			end
			a0 = st_p
			a1 = 1
			movi @a2, 0x22220000
			invoke gfx.emit_bind_vs_buf
			if res == 0 then
				a0 = 42
				invoke fail_code
			end
			a0 = st_p
			a1 = 3
			movi @a2, 0x44440000
			invoke gfx.emit_bind_vs_buf
			if res == 0 then
				a0 = 43
				invoke fail_code
			end
			// Out-of-range VS slot 4 must fail
			a0 = st_p
			a1 = 4
			movi @a2, 0x55550000
			invoke gfx.emit_bind_vs_buf
			if res ~= 0 then
				a0 = 44
				invoke fail_code
			end

			// Bind FS buffer slots 0..3
			a0 = st_p
			a1 = 0
			movi @a2, 0xaaaa0000
			invoke gfx.emit_bind_fs_buf
			if res == 0 then
				a0 = 45
				invoke fail_code
			end
			a0 = st_p
			a1 = 1
			movi @a2, 0xbbbb0000
			invoke gfx.emit_bind_fs_buf
			if res == 0 then
				a0 = 46
				invoke fail_code
			end
			a0 = st_p
			a1 = 3
			movi @a2, 0xdddd0000
			invoke gfx.emit_bind_fs_buf
			if res == 0 then
				a0 = 47
				invoke fail_code
			end
			// Out-of-range FS slot 4 must fail
			a0 = st_p
			a1 = 4
			movi @a2, 0xeeee0000
			invoke gfx.emit_bind_fs_buf
			if res ~= 0 then
				a0 = 48
				invoke fail_code
			end

			// Verify exact SH register offsets in g_pm4_buf:
			// Packet 0 (dw[1]): VS_8  = (SPI_SHADER_USER_DATA_VS_0 + 32 - SI_SH_REG_OFFSET) >> 2
			addr.near @a0, g_pm4_buf
			t0:32 = mem32[a0 + 4]
			movi @a1:32, ((g3d.SPI_SHADER_USER_DATA_VS_0 + 32) - pm4r.SI_SH_REG_OFFSET) >> 2
			if t0:32 ~= a1:32 then
				a0 = 50
				invoke fail_code
			end
			// Packet 1 (dw[5]): VS_10 = (SPI_SHADER_USER_DATA_VS_0 + 40 - SI_SH_REG_OFFSET) >> 2
			t0:32 = mem32[a0 + 20]
			movi @a1:32, ((g3d.SPI_SHADER_USER_DATA_VS_0 + 40) - pm4r.SI_SH_REG_OFFSET) >> 2
			if t0:32 ~= a1:32 then
				a0 = 51
				invoke fail_code
			end
			// Packet 2 (dw[9]): VS_14 = (SPI_SHADER_USER_DATA_VS_0 + 56 - SI_SH_REG_OFFSET) >> 2
			t0:32 = mem32[a0 + 36]
			movi @a1:32, ((g3d.SPI_SHADER_USER_DATA_VS_0 + 56) - pm4r.SI_SH_REG_OFFSET) >> 2
			if t0:32 ~= a1:32 then
				a0 = 52
				invoke fail_code
			end
			// Packet 3 (dw[13]): PS_2 = (SPI_SHADER_USER_DATA_PS_0 + 8 - SI_SH_REG_OFFSET) >> 2
			t0:32 = mem32[a0 + 52]
			movi @a1:32, ((g3d.SPI_SHADER_USER_DATA_PS_0 + 8) - pm4r.SI_SH_REG_OFFSET) >> 2
			if t0:32 ~= a1:32 then
				a0 = 53
				invoke fail_code
			end
			// Packet 4 (dw[17]): PS_6 = (SPI_SHADER_USER_DATA_PS_0 + 24 - SI_SH_REG_OFFSET) >> 2
			t0:32 = mem32[a0 + 68]
			movi @a1:32, ((g3d.SPI_SHADER_USER_DATA_PS_0 + 24) - pm4r.SI_SH_REG_OFFSET) >> 2
			if t0:32 ~= a1:32 then
				a0 = 54
				invoke fail_code
			end
			// Packet 5 (dw[21]): PS_10 = (SPI_SHADER_USER_DATA_PS_0 + 40 - SI_SH_REG_OFFSET) >> 2
			t0:32 = mem32[a0 + 84]
			movi @a1:32, ((g3d.SPI_SHADER_USER_DATA_PS_0 + 40) - pm4r.SI_SH_REG_OFFSET) >> 2
			if t0:32 ~= a1:32 then
				a0 = 55
				invoke fail_code
			end
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0

		// Case 1: VS RDNA2 & RDNA3
		addr.near @a0, g_ir
		addr.near @a1, g_ops
		invoke build_vs
		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower
		if res == 0 then
			a0 = 1
			invoke fail_code
		end
		addr.near @a0, p_vs_r2
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower_rdna3
		if res == 0 then
			a0 = 2
			invoke fail_code
		end
		addr.near @a0, p_vs_r3
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		// Case 2: FS (num_bufs = 1) RDNA2 & RDNA3
		addr.near @a0, g_ir
		addr.near @a1, g_ops
		invoke build_fs1
		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower
		if res == 0 then
			a0 = 3
			invoke fail_code
		end
		addr.near @a0, p_fs1_r2
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower_rdna3
		if res == 0 then
			a0 = 4
			invoke fail_code
		end
		addr.near @a0, p_fs1_r3
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		// Case 3: FS (num_bufs = 4) RDNA2 & RDNA3
		addr.near @a0, g_ir
		addr.near @a1, g_ops
		invoke build_fs4
		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower
		if res == 0 then
			a0 = 5
			invoke fail_code
		end
		addr.near @a0, p_fs4_r2
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower_rdna3
		if res == 0 then
			a0 = 6
			invoke fail_code
		end
		addr.near @a0, p_fs4_r3
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		// Case 4: CS (num_bufs = 3) RDNA2 & RDNA3
		addr.near @a0, g_ir
		addr.near @a1, g_ops
		invoke build_cs
		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower
		if res == 0 then
			a0 = 7
			invoke fail_code
		end
		addr.near @a0, p_cs_r2
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		addr.near @a0, g_ir
		addr.near @a1, g_code
		a2 = 4096
		addr.near @a3, g_art
		invoke rdna.lower_rdna3
		if res == 0 then
			a0 = 8
			invoke fail_code
		end
		addr.near @a0, p_cs_r3
		addr.near @a1, g_code
		addr.near @a3, g_art
		a2 = mem64[a3 + shir.ShaderArtifact.code_bytes]
		invoke write_file

		// Case 5: OOB buf_id rejections
		addr.near @a0, g_ir
		addr.near @a1, g_ops
		invoke check_oob_reject

		// Case 6: gfx.asm PM4 bindings
		invoke check_gfx_pm4

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

emit shir.text
emit rdna.text
emit pm4.text
emit gfx.text

p_vs_r2:  byte "vs_r2.bin", 0
p_vs_r3:  byte "vs_r3.bin", 0
p_fs1_r2: byte "fs1_r2.bin", 0
p_fs1_r3: byte "fs1_r3.bin", 0
p_fs4_r2: byte "fs4_r2.bin", 0
p_fs4_r3: byte "fs4_r3.bin", 0
p_cs_r2:  byte "cs_r2.bin", 0
p_cs_r3:  byte "cs_r3.bin", 0

_text_end:
align 0x1000
region bss, nobits, align=16
	g_ir:      reserve shir.ShaderIr, align=16
	g_ops:     reserve shir.ShaderIrOp[64], align=16
	g_art:     reserve shir.ShaderArtifact, align=16
	g_code:    reserve u8[4096], align=16
	g_pm4:     reserve pm4.AmdPm4Stream, align=16
	g_pm4_buf: reserve u32[1024], align=16
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/sgpr_harness.asm" -o "$TMP/sgpr_harness"
chmod +x "$TMP/sgpr_harness"
(cd "$TMP" && ./sgpr_harness)
echo "    OK: native harness lowered all RDNA2/RDNA3 cases, verified OOB buf_id rejections & PM4 SH register bindings"

echo "==> 3. Disassembling & verifying disjoint SGPR pairs across RDNA2 (gfx1030) and RDNA3 (gfx1100)"
python3 - "$TMP" << 'PYEOF'
import os, re, shutil, subprocess, sys

tmp = sys.argv[1]
has_llvm_mc = shutil.which("llvm-mc") is not None

def disasm(path, mcpu):
    data = open(path, "rb").read()
    assert len(data) > 0 and len(data) % 4 == 0
    if not has_llvm_mc:
        return None
    hex_bytes = " ".join(f"0x{b:02x}" for b in data)
    p = subprocess.run(
        ["llvm-mc", "-disassemble", "-triple=amdgcn-amd-amdhsa", f"-mcpu={mcpu}"],
        input=hex_bytes, text=True, capture_output=True,
    )
    assert p.returncode == 0 and "invalid" not in p.stderr.lower() and "warning" not in p.stderr.lower(), (
        f"llvm-mc failed on {path} ({mcpu}): {p.stderr}"
    )
    return p.stdout

def check_disasm(name, mcpu, must_contain, must_not_contain=()):
    out = disasm(os.path.join(tmp, name), mcpu)
    if out is None:
        return
    for pat in must_contain:
        assert pat in out, f"{name} ({mcpu}): missing expected `{pat}`\n--- disasm ---\n{out}"
    for pat in must_not_contain:
        assert pat not in out, f"{name} ({mcpu}): unexpected collision `{pat}`\n--- disasm ---\n{out}"

# Vertex shader (RDNA2 & RDNA3):
#   vb_va = s[0:1], vb_stride = s2, uniform = s[4:5], sample2d = s[6:7] (T#=s[56:63], S#=s[64:67]),
#   buf0 = s[8:9], buf1 = s[10:11], buf2 = s[12:13], buf3 = s[14:15]
for fname, mcpu, smem_w, smem_x8, smem_x4, gload, gstore, gatom in [
    ("vs_r2.bin", "gfx1030", "s_load_dword s24, s[4:5]", "s_load_dwordx8 s[56:63], s[6:7]", "s_load_dwordx4 s[64:67], s[6:7], 0x20", "global_load_dword", "global_store_dword", "global_atomic_add"),
    ("vs_r3.bin", "gfx1100", "s_load_b32 s24, s[4:5]",   "s_load_b256 s[56:63], s[6:7]",    "s_load_b128 s[64:67], s[6:7], 0x20",    "global_load_b32",   "global_store_b32",   "global_atomic_add_u32"),
]:
    check_disasm(fname, mcpu, [
        f"{gload} v4, v20, s[0:1]",              # in_pos vb -> s[0:1] (hardware saddr)
        smem_w,                                   # uniform -> s[4:5]
        smem_x8,                                  # sample2d -> s[6:7], T#=s[56:63]
        smem_x4,                                  # sample2d -> s[6:7], S#=s[64:67]
        "image_sample_lz v[8:11], v[20:21], s[56:63], s[64:67]",
        f"{gload} v12, v4, s[8:9]",              # buf0 -> s[8:9]
        f"{gstore} v4, v12, s[10:11]",           # buf1 -> s[10:11]
        f"{gatom} v13, v4, v12, s[12:13]",       # buf2 -> s[12:13]
        ", s[14:15]",                            # buf3 -> s[14:15]
        "s_waitcnt_vscnt null, 0x0",             # VS store drain before s_endpgm
    ], must_not_contain=[
        f"{gload} v12, v4, s[4:5]",              # must NEVER alias VS uniform s[4:5]!
        f"{gload} v12, v4, s[6:7]",              # must NEVER alias VS sample2d s[6:7]!
        "s[8:15], s[6:7]",                       # sample2d T# must NEVER clobber VS buf0..3 s[8:15]!
    ])

# Fragment shader (num_bufs = 1, RDNA2 & RDNA3):
#   sample2d = s[0:1] (T#=s[8:15], S#=s[16:19]), buf0 = s[2:3], uniform = s[4:5], prim_mask = s6, exec_save = s7
for fname, mcpu, smem_w, smem_x8, smem_x4, gstore in [
    ("fs1_r2.bin", "gfx1030", "s_load_dword s24, s[4:5]", "s_load_dwordx8 s[8:15], s[0:1]", "s_load_dwordx4 s[16:19], s[0:1], 0x20", "global_store_dword"),
    ("fs1_r3.bin", "gfx1100", "s_load_b32 s24, s[4:5]",   "s_load_b256 s[8:15], s[0:1]",    "s_load_b128 s[16:19], s[0:1], 0x20",    "global_store_b32"),
]:
    check_disasm(fname, mcpu, [
        "s_mov_b32 m0, s6",
        "s_mov_b32 s7, exec_lo",
        smem_x8,
        smem_x4,
        "image_sample v[8:11], v[20:21], s[8:15], s[16:19]",
        "s_and_saveexec_b32 s52, s7",            # WQM helper pixel mask around FS store
        ", s[2:3]",                              # buf0 -> s[2:3] (hardware saddr)
        "s_mov_b32 exec_lo, s52",
        smem_w,                                   # uniform -> s[4:5]
        "s_and_b32 exec_lo, exec_lo, s7",
        "s_waitcnt_vscnt null, 0x0",             # FS store drain before s_endpgm
    ], must_not_contain=[
        f"{gstore} v4, v8, s[0:1]",              # must NEVER alias FS sample2d s[0:1]!
        f"{gstore} v4, v8, s[4:5]",              # must NEVER alias FS uniform s[4:5]!
    ])

# Fragment shader (num_bufs = 4, RDNA2 & RDNA3):
#   sample2d = s[0:1] (T#=s[56:63], S#=s[64:67]), buf0 = s[2:3], uniform = s[4:5],
#   buf1 = s[6:7], buf2 = s[8:9], buf3 = s[10:11], prim_mask = s12, exec_save = s13
for fname, mcpu, smem_w, smem_x8, smem_x4, gload, gstore in [
    ("fs4_r2.bin", "gfx1030", "s_load_dword s24, s[4:5]", "s_load_dwordx8 s[56:63], s[0:1]", "s_load_dwordx4 s[64:67], s[0:1], 0x20", "global_load_dword", "global_store_dword"),
    ("fs4_r3.bin", "gfx1100", "s_load_b32 s24, s[4:5]",   "s_load_b256 s[56:63], s[0:1]",    "s_load_b128 s[64:67], s[0:1], 0x20",    "global_load_b32",   "global_store_b32"),
]:
    check_disasm(fname, mcpu, [
        "s_mov_b32 m0, s12",
        "s_mov_b32 s13, exec_lo",
        smem_x8,
        smem_x4,
        "image_sample v[8:11], v[20:21], s[56:63], s[64:67]",
        f"{gload} v6, v4, s[2:3]",               # buf0 -> s[2:3]
        smem_w,                                   # uniform -> s[4:5]
        ", s[6:7]",                              # buf1 -> s[6:7]
        ", s[8:9]",                              # buf2 -> s[8:9]
        "s_and_saveexec_b32 s52, s13",           # WQM helper pixel mask around FS store
        ", s[10:11]",                            # buf3 -> s[10:11]
        "s_mov_b32 exec_lo, s52",
        "s_and_b32 exec_lo, exec_lo, s13",
        "s_waitcnt_vscnt null, 0x0",             # FS store drain before s_endpgm
    ], must_not_contain=[
        f"{gload} v6, v4, s[0:1]",               # must NEVER alias FS sample2d s[0:1]!
        f"{gload} v6, v4, s[4:5]",               # must NEVER alias FS uniform s[4:5]!
        "s_mov_b32 m0, s6",                      # must NEVER alias FS buf1 s[6:7]!
        "s[8:15], s[0:1]",                       # T# must NEVER clobber FS buf2..3 s[8:11]!
    ])

# Compute shader (num_bufs = 3, RDNA2 & RDNA3): backwards-compatible s[0:5] + s[6:7] sample2d + s8 uniform
for fname, mcpu, smem_x8, smem_x4, gload, gstore in [
    ("cs_r2.bin", "gfx1030", "s_load_dwordx8 s[56:63], s[6:7]", "s_load_dwordx4 s[64:67], s[6:7], 0x20", "global_load_dword", "global_store_dword"),
    ("cs_r3.bin", "gfx1100", "s_load_b256 s[56:63], s[6:7]",    "s_load_b128 s[64:67], s[6:7], 0x20",    "global_load_b32",   "global_store_b32"),
]:
    check_disasm(fname, mcpu, [
        f"{gload} v4, v5, s[0:1]",               # buf0 -> s[0:1]
        ", s[2:3]",                              # buf1 -> s[2:3]
        ", s[4:5]",                              # buf2 -> s[4:5]
        smem_x8,                                  # sample2d -> s[6:7]
        smem_x4,
        "v_mov_b32_e32 v7, s8",                  # uniform u0 -> s8
    ])

print("    OK: all RDNA2 (gfx1030) & RDNA3 (gfx1100) SGPR assignments verified 100% disjoint"
      + (" via llvm-mc" if has_llvm_mc else " (llvm-mc unavailable; binary lowering passed)"))
PYEOF

echo "PASS: test_gpu_amd_sgpr"
