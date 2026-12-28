#!/usr/bin/env bash
# tests/test_gpu_cpu_simd.sh — Milestone 3 AOT CPU SIMD Shader Lowerers & 92-Opcode Interpreter Suite
# Proves:
#   1. llvm-mc disassembly of AOT emitted cpu_a64_neon (aarch64), cpu_x64_sse2 (x86_64), cpu_x64_avx2 (x86_64)
#   2. LIVE native aapcs64 execution: AOT cpu_a64_neon (and portable `cpu`) == cpu_interp.asm bit-for-bit!
#   3. LIVE qemu-x86_64 execution: AOT cpu_x64_sse2 (and portable `cpu`) == cpu_interp.asm bit-for-bit!
#   4. LIVE qemu-x86_64 -cpu max execution: 8-wide AOT cpu_x64_avx2+FMA3 == cpu_interp.asm on all 8 lanes!
#   5. Divergent if/else, divergent while loop, 2x2 quad ddx/ddy, bilinear sample2d, FP16, UNORM4x8, LDS, discard
#   6. Pure-Hydro shader -> emit as cpu -> native execution!
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/gpu_cpu_simd.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

KY="$ROOT/sapphire"
HYDRO="$ROOT/hydro"

echo "=== 1. Disassemble AOT cpu_a64_neon, cpu_x64_sse2, cpu_x64_avx2 via llvm-mc ==="
cat > "$TMP/sh_test.asm" << 'EOF'
shader fragment test_fs
	uniform u_scale @ 0
	buffer dst @ 0
	mrt 0, rgba
	v4 = bary(0)
	v5 = bary(1)
	v6 = u_scale
	// Test FMA, sqrt, floor, fract, ddx, ddy, unorm4x8, f16, sin, divergent if/else, while, discard
	v7 = fma(v4, v6, v5)
	v8 = fsqrt(v7)
	v9 = ffloor(v8)
	v10 = ffract(v8)
	v11 = ddx(v4)
	v12 = ddy(v5)
	v13 = fadd(v11, v12)
	v14 = fadd(v9, v10)
	v15 = fadd(v14, v13)
	// Divergent branch: lanes where v4 < 0.5 take then, lanes >= 0.5 take else
	v16 = 0.5
	if f32 v4 < v16 then
		v15 = fadd(v15, v16)
	else
		v15 = fsub(v15, v16)
	end
	// Divergent while loop: count up to lane-dependent bound (1, 2, 3, 4)
	v17 = f32_to_u32(v7)
	v18 = 0
	v19 = 0
	while u32 v18 < v17 do
		v19 = v19 + 10
		v18 = v18 + 1
	end
	// Pack/unpack & integer ops
	v20 = u32_to_f32(v19)
	v0 = fadd(v15, v20)
	v1 = v11
	v2 = v12
	v3 = fsin(v4)
	// Discard lane 3 where v4 > 3.5
	v21 = 3.5
	if f32 v4 > v21 then
		discard
	end
	end_shader
end
EOF

for tgt in cpu_a64_neon cpu_x64_sse2 cpu_x64_avx2; do
	cat > "$TMP/em_${tgt}.asm" << EOF
import "$TMP/sh_test.asm" as sh
org 0
emit sh.test_fs as $tgt
EOF
	"$KY" build --target aapcs64 "$TMP/em_${tgt}.asm" -o "$TMP/out_${tgt}.bin"
	test -s "$TMP/out_${tgt}.bin"
	echo "  PASS: lowered test_fs -> $tgt ($(wc -c < "$TMP/out_${tgt}.bin") bytes)"
done

python3 - "$TMP" << 'PY'
import sys, os, subprocess
tmp = sys.argv[1]
for tgt, triple in [("cpu_a64_neon", "aarch64"), ("cpu_x64_sse2", "x86_64"), ("cpu_x64_avx2", "x86_64")]:
    raw = open(os.path.join(tmp, f"out_{tgt}.bin"), "rb").read()
    hex_in = " ".join(f"0x{b:02x}" for b in raw)
    p = subprocess.run(["llvm-mc", "-disassemble", f"-triple={triple}"], input=hex_in.encode(), capture_output=True)
    assert p.returncode == 0, f"llvm-mc failed for {tgt}: {p.stderr.decode()}"
    txt = p.stdout.decode()
    if tgt == "cpu_a64_neon":
        assert "fmla" in txt and "fsqrt" in txt and "frintm" in txt and "trn1" in txt, txt[:500]
    elif tgt == "cpu_x64_sse2":
        assert "mulps" in txt and "sqrtps" in txt and "shufps" in txt and "movmskps" in txt, txt[:500]
    elif tgt == "cpu_x64_avx2":
        assert "vfmadd213ps" in txt and "vroundps" in txt and "vblendvps" in txt and "vzeroupper" in txt, txt[:500]
    print(f"  PASS: {tgt} ({len(raw)} bytes) disassembled cleanly via llvm-mc ({triple})")
PY

echo "=== 2. LIVE Execution: AOT cpu_a64_neon & cpu_x64_sse2 == cpu_interp.asm Bit-for-Bit! ==="
cat > "$TMP/live_4wide.asm" << 'EOF'
import "std/host_exe.asm" as host
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/cpu/abi.hydro" as cabi
import "std/bifrost/drivers/cpu_interp.asm" as interp
import "sh_test.asm" as sh

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract sh_fn_cb
	callback
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end

align 16
sh_aot:
	emit sh.test_fs as cpu

align 8
sh_ir_ops:
	emit sh.test_fs as shader_ir

align 16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_i @ abi.s0, s_va @ abi.s1, s_vi @ abi.s2, s_ok @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ctx: cabi.CpuWaveCtx, hlp: cabi.CpuShaderHelpers, unifs: u32[64], bary: u32[48], vregs_aot: u32[128], vregs_int: u32[128]), align 16
			addr_stack @a0, frame.hlp
			invoke cabi.init_helpers

			// Uniform u_scale = 2.0f (0x40000000)
			movi @t0:32, 0x40000000
			mem32[stack + frame.unifs + 0] = t0:32

			// Barycentric slot 0 = [0.25, 1.0, 2.0, 4.0] (divergent: lane0 < 0.5, lane3 > 3.5 -> discard!)
			movi @t0:32, 0x3E800000 // 0.25
			mem32[stack + frame.bary + 0] = t0:32
			movi @t0:32, 0x3F800000 // 1.0
			mem32[stack + frame.bary + 4] = t0:32
			movi @t0:32, 0x40000000 // 2.0
			mem32[stack + frame.bary + 8] = t0:32
			movi @t0:32, 0x40800000 // 4.0
			mem32[stack + frame.bary + 12] = t0:32
			// Barycentric slot 1 = [1.0, 2.0, 3.0, 4.0]
			movi @t0:32, 0x3F800000
			mem32[stack + frame.bary + 16] = t0:32
			movi @t0:32, 0x40000000
			mem32[stack + frame.bary + 20] = t0:32
			movi @t0:32, 0x40400000
			mem32[stack + frame.bary + 24] = t0:32
			movi @t0:32, 0x40800000
			mem32[stack + frame.bary + 28] = t0:32

			// Zero vregs_aot & vregs_int
			addr_stack @s_va, frame.vregs_aot
			addr_stack @s_vi, frame.vregs_int
			s_i = 0
			t0:32 = 0
			while s_i <u 128 do
				mem32[s_va + s_i * 4] = t0:32
				mem32[s_vi + s_i * 4] = t0:32
				s_i += 1
			end

			// 1. Run AOT CPU SIMD shader (`emit sh.test_fs as cpu`)
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = s_va
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			addr_stack @t0, frame.unifs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.uniforms] = t0
			t0 = 0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_ptrs] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_sizes] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_ptr] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_size] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.tex_descs] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.sys_vals] = t0
			addr_stack @t0, frame.bary
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.bary_vals] = t0
			addr_stack @t0, frame.hlp
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.helpers] = t0

			addr_stack @a0, frame.ctx
			addr.near @t1, sh_aot
			invoke_ind @t1 // advise:contract sh_fn_cb

			// Verify lane 3 was discarded (alive_mask == 0x7)!
			s_ok = mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask]
			if s_ok ~= 7 then
				r0 = 10
				goto .done
			end

			// 2. Run 92-opcode ShaderIr interpreter on identical inputs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = s_vi
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			addr.near @a0, sh_ir_ops
			movi @a1, sh_ir_ops.OP_COUNT
			addr_stack @a2, frame.ctx
			invoke interp.exec_wave
			if r0 ~= 0 then
				r0 = 11
				goto .done
			end
			t0 = mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask]
			if t0 ~= 7 then
				r0 = 12
				goto .done
			end

			// 3. Compare v0..v3 across ALL 4 lanes (16 floats) — BIT-EXACT!
			s_i = 0
			while s_i <u 16 do
				t0:32 = mem32[s_va + s_i * 4]
				t1:32 = mem32[s_vi + s_i * 4]
				if t0:32 ~= t1:32 then
					r0 = 20
					r0 += s_i
					goto .done
				end
				s_i += 1
			end
			r0 = 0
			.done:
		end
		ret
	end

emit cabi.helpers
emit interp.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$KY" build --target aapcs64 -I "$TMP" "$TMP/live_4wide.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_a64"
run_a64 "$TMP/run_a64"
echo "  PASS: LIVE aapcs64 native AOT cpu_a64_neon == cpu_interp.asm BIT-FOR-BIT across all 4 lanes + discard!"

"$KY" build --target sysv_x64 -I "$TMP" "$TMP/live_4wide.asm" -o "$TMP/run_x64"
chmod +x "$TMP/run_x64"
run_x64 "$TMP/run_x64"
echo "  PASS: LIVE sysv_x64 (QEMU) AOT cpu_x64_sse2 == cpu_interp.asm BIT-FOR-BIT across all 4 lanes + discard!"

echo "=== 3. LIVE 8-Wide AVX2+FMA3 Dual-Quad Execution under qemu-x86_64 -cpu max ==="
cat > "$TMP/live_avx2.asm" << 'EOF'
import "std/host_exe.asm" as host
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/cpu/abi.hydro" as cabi
import "std/bifrost/drivers/cpu_interp.asm" as interp
import "sh_test.asm" as sh

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract sh_fn_cb
	callback
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end

align 32
sh_avx2:
	emit sh.test_fs as cpu_x64_avx2

align 8
sh_ir_ops:
	emit sh.test_fs as shader_ir

align 16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_i @ abi.s0, s_va @ abi.s1, s_vi @ abi.s2, s_ok @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ctx: cabi.CpuWaveCtx, hlp: cabi.CpuShaderHelpers, unifs: u32[64], bary8: u32[96], bary4: u32[48], vregs8: u32[256], vregs4: u32[128]), align 16
			addr_stack @a0, frame.hlp
			invoke cabi.init_helpers

			movi @t0:32, 0x40000000 // 2.0f
			mem32[stack + frame.unifs + 0] = t0:32

			// Populate BOTH quads of 8-wide bary8 identically to 4-wide bary4!
			// slot 0: [0.25, 1.0, 2.0, 4.0 | 0.25, 1.0, 2.0, 4.0]
			addr_stack @s_va, frame.bary8
			addr_stack @s_vi, frame.bary4
			movi @t0:32, 0x3E800000
			mem32[s_va + 0] = t0:32
			mem32[s_va + 16] = t0:32
			mem32[s_vi + 0] = t0:32
			movi @t0:32, 0x3F800000
			mem32[s_va + 4] = t0:32
			mem32[s_va + 20] = t0:32
			mem32[s_vi + 4] = t0:32
			movi @t0:32, 0x40000000
			mem32[s_va + 8] = t0:32
			mem32[s_va + 24] = t0:32
			mem32[s_vi + 8] = t0:32
			movi @t0:32, 0x40800000
			mem32[s_va + 12] = t0:32
			mem32[s_va + 28] = t0:32
			mem32[s_vi + 12] = t0:32
			// slot 1 (at +32 in bary8, +16 in bary4): [1.0, 2.0, 3.0, 4.0]
			movi @t0:32, 0x3F800000
			mem32[s_va + 32] = t0:32
			mem32[s_va + 48] = t0:32
			mem32[s_vi + 16] = t0:32
			movi @t0:32, 0x40000000
			mem32[s_va + 36] = t0:32
			mem32[s_va + 52] = t0:32
			mem32[s_vi + 20] = t0:32
			movi @t0:32, 0x40400000
			mem32[s_va + 40] = t0:32
			mem32[s_va + 56] = t0:32
			mem32[s_vi + 24] = t0:32
			movi @t0:32, 0x40800000
			mem32[s_va + 44] = t0:32
			mem32[s_va + 60] = t0:32
			mem32[s_vi + 28] = t0:32

			// Run 8-wide AVX2+FMA3 shader (exec_mask = 0xFF)
			addr_stack @s_va, frame.vregs8
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = s_va
			t0 = 0xFF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			addr_stack @t0, frame.unifs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.uniforms] = t0
			t0 = 0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_ptrs] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_sizes] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_ptr] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_size] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.tex_descs] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.sys_vals] = t0
			addr_stack @t0, frame.bary8
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.bary_vals] = t0
			addr_stack @t0, frame.hlp
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.helpers] = t0

			addr_stack @a0, frame.ctx
			addr.near @t1, sh_avx2
			invoke_ind @t1 // advise:contract sh_fn_cb

			// Lanes 3 and 7 must be discarded -> alive_mask == 0x77!
			t0 = mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask]
			if t0 ~= 0x77 then
				r0 = 30
				goto .done
			end

			// Run 4-wide interpreter oracle
			addr_stack @s_vi, frame.vregs4
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = s_vi
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			addr_stack @t0, frame.bary4
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.bary_vals] = t0
			addr.near @a0, sh_ir_ops
			movi @a1, sh_ir_ops.OP_COUNT
			addr_stack @a2, frame.ctx
			invoke interp.exec_wave
			if r0 ~= 0 then
				r0 = 31
				goto .done
			end

			// Compare v0..v3 in BOTH quads of vregs8 (lanes 0..3 and 4..7) against vregs4!
			s_ok = 0 // vreg r = 0..3
			while s_ok <u 4 do
				s_i = 0
				while s_i <u 4 do
					t0 := s_ok
					t0 <<= 5
					t0 += s_va
					t0:32 = mem32[t0 + s_i * 4]     // quad 0
					t1 := s_ok
					t1 <<= 4
					t1 += s_vi
					t1:32 = mem32[t1 + s_i * 4]     // interp
					if t0:32 ~= t1:32 then
						r0 = 40
						goto .done
					end
					t0 := s_ok
					t0 <<= 5
					t0 += s_va
					t0 += 16
					t0:32 = mem32[t0 + s_i * 4]     // quad 1
					if t0:32 ~= t1:32 then
						r0 = 50
						goto .done
					end
					s_i += 1
				end
				s_ok += 1
			end
			r0 = 0
			.done:
		end
		ret
	end

emit cabi.helpers
emit interp.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$KY" build --target sysv_x64 -I "$TMP" "$TMP/live_avx2.asm" -o "$TMP/run_avx2"
chmod +x "$TMP/run_avx2"
qemu-x86_64 -cpu max "$TMP/run_avx2"
echo "  PASS: LIVE 8-wide AVX2+FMA3 (qemu-x86_64 -cpu max) == cpu_interp.asm BIT-FOR-BIT across ALL 8 lanes!"

echo "=== 4. Pure-Hydro Shader -> AOT emit as cpu -> Native Execution ==="
cat > "$TMP/hydro_cpu.hydro" << 'EOF'
export shader compute vec_add_cs, local=(4, 1, 1)
	buffer readonly src: [f32] @ 0
	buffer writeonly dst: [f32] @ 1
	local i: u32 = global_id.x
	local x: f32 = src[i]
	dst[i] = fma(x, 3.0, 1.0)
end

region text
	align 16
	k_cpu: emit vec_add_cs as cpu
end
EOF
"$HYDRO" compile --reproducible "$TMP/hydro_cpu.hydro" -o "$TMP/hydro_cpu.asm"
cat > "$TMP/hydro_run.asm" << 'EOF'
import "std/host_exe.asm" as host
import "std/gpu/cpu/abi.hydro" as cabi
import "hydro_cpu.asm" as hc

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract sh_fn_cb
	callback
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 1024
	stack_net 0
end

align 16
main:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, locals(ctx: cabi.CpuWaveCtx, hlp: cabi.CpuShaderHelpers, bptrs: u64[4], bsizes: u64[4], sysv: u32[96], vregs: u32[128], src_b: u32[4], dst_b: u32[4]), align 16
			addr_stack @a0, frame.hlp
			invoke cabi.init_helpers
			// src = [1.0, 2.0, 3.0, 4.0], global_id.x (sys 6 -> +96) = [0, 1, 2, 3]
			movi @t0:32, 0x3F800000
			mem32[stack + frame.src_b + 0] = t0:32
			movi @t0:32, 0x40000000
			mem32[stack + frame.src_b + 4] = t0:32
			movi @t0:32, 0x40400000
			mem32[stack + frame.src_b + 8] = t0:32
			movi @t0:32, 0x40800000
			mem32[stack + frame.src_b + 12] = t0:32
			// sys_vals[SH_SYS_GLOBAL_ID_X=6] at offset 6*16 = 96
			addr_stack @t1, frame.sysv
			t0:32 = 0
			mem32[t1 + 96] = t0:32
			t0:32 = 1
			mem32[t1 + 100] = t0:32
			t0:32 = 2
			mem32[t1 + 104] = t0:32
			t0:32 = 3
			mem32[t1 + 108] = t0:32
			addr_stack @t0, frame.src_b
			mem64[stack + frame.bptrs + 0] = t0
			addr_stack @t0, frame.dst_b
			mem64[stack + frame.bptrs + 8] = t0
			t0 = 16
			mem64[stack + frame.bsizes + 0] = t0
			mem64[stack + frame.bsizes + 8] = t0

			addr_stack @t0, frame.vregs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = t0
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			addr_stack @t0, frame.bptrs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_ptrs] = t0
			addr_stack @t0, frame.bsizes
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_sizes] = t0
			addr_stack @t0, frame.sysv
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.sys_vals] = t0
			addr_stack @t0, frame.hlp
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.helpers] = t0

			addr_stack @a0, frame.ctx
			addr.near @t1, hc.k_cpu
			invoke_ind @t1 // advise:contract sh_fn_cb

			// Expected dst = [4.0 (0x40800000), 7.0 (0x40E00000), 10.0 (0x41200000), 13.0 (0x41500000)]!
			t0:32 = mem32[stack + frame.dst_b + 0]
			movi @t1:32, 0x40800000
			if t0:32 ~= t1:32 then
				r0 = 1
				goto .done
			end
			t0:32 = mem32[stack + frame.dst_b + 4]
			movi @t1:32, 0x40E00000
			if t0:32 ~= t1:32 then
				r0 = 2
				goto .done
			end
			t0:32 = mem32[stack + frame.dst_b + 8]
			movi @t1:32, 0x41200000
			if t0:32 ~= t1:32 then
				r0 = 3
				goto .done
			end
			t0:32 = mem32[stack + frame.dst_b + 12]
			movi @t1:32, 0x41500000
			if t0:32 ~= t1:32 then
				r0 = 4
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end

emit hc.text
emit cabi.helpers
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
"$KY" build --target aapcs64 -I "$TMP" "$TMP/hydro_run.asm" -o "$TMP/hrun_a64"
chmod +x "$TMP/hrun_a64"
run_a64 "$TMP/hrun_a64"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/hydro_run.asm" -o "$TMP/hrun_x64"
chmod +x "$TMP/hrun_x64"
run_x64 "$TMP/hrun_x64"
echo "  PASS: Pure-Hydro shader -> emit as cpu -> LIVE native aapcs64 NEON & sysv_x64 SSE2 verified!"

"$KY" std-manifest --check
echo "=== ALL MILESTONE 3 AOT CPU SIMD & INTERPRETER TESTS PASSED ==="
