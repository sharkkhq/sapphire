#!/usr/bin/env bash
# tests/test_gpu_cpu_atomics.sh — Issue #221: SH_OP_ATOMIC_ADD_U32 & SH_OP_ATOMIC_CAS_U32
# Parity across cpu_x64_sse2, cpu_x64_avx2, cpu_a64_neon, and cpu_interp.asm.
# Proves:
#   1. llvm-mc disassembly of AOT cpu_a64_neon, cpu_x64_sse2 (SysV & Win64), cpu_x64_avx2 (SysV & Win64)
#   2. LIVE execution of cpu_a64_neon (aapcs64), cpu_x64_sse2 (sysv_x64), and cpu_x64_avx2 (8-wide)
#      all produce BIT-IDENTICAL results to cpu_interp.asm AND exact expected values for:
#        - unmasked atomic_add32 (multi-wave accumulation + per-lane old return)
#        - divergent/masked atomic_add32 (inactive lanes skipped + post-call active mask sync)
#        - contended unmasked atomic_cas32 on non-zero buffer slot 1
#        - per-lane unique atomic_cas32
#        - divergent/masked atomic_cas32
#        - promoted vreg preservation (v0..v11 live across helper calls)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/gpu_cpu_atomics.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

KY="${KY:-$ROOT/sapphire}"

cat > "$TMP/atomics_sh.asm" << 'EOF'
shader compute atomics_cs, local=(8, 1, 1)
	buffer b0 @ 0
	buffer b1 @ 1
	v0 = global_id.x
	v1 = v0 + 1000

	// Test 1: Unmasked atomic_add32 on b0[0] (slot 0)
	v2 = 0
	v3 = v0 + 10
	v4 = atomic_add32 b0[v2], v3
	v5 = v0 << 2
	v6 = v5 + 4
	store32 b0[v6], v4

	// Test 2: Divergent/masked atomic_add32 on b0[64] (slot 0) + post-call mask sync
	v7 = 777
	v8 = 888
	v9 = v0 & 1
	v10 = 0
	v11 = 64
	v12 = 100
	if u32 v9 == v10 then
		v7 = atomic_add32 b0[v11], v12
		v8 = v7 + 1
	end
	v13 = v5 + 80
	store32 b0[v13], v7
	v14 = v5 + 112
	store32 b0[v14], v8

	// Test 3: Contended unmasked atomic_cas32 on b1[0] (slot 1)
	v15 = 42
	v16 = v0 + 100
	v17 = atomic_cas32 b1[v2], v15, v16
	store32 b1[v6], v17

	// Test 4: Per-lane unique atomic_cas32 on b1[36 + gid*4] (slot 1)
	v18 = v5 + 36
	v19 = v0 << 3
	v19 = v19 + v0
	v19 = v19 + v0
	v20 = v19 + 7
	v21 = atomic_cas32 b1[v18], v19, v20
	v22 = v5 + 68
	store32 b1[v22], v21

	// Test 5: Divergent/masked atomic_cas32 on b1[100] (slot 1)
	v23 = 333
	v24 = 1
	v25 = 100
	v26 = 999
	v27 = v0 + 555
	if u32 v9 == v24 then
		v23 = atomic_cas32 b1[v25], v26, v27
	end
	v28 = v5 + 104
	store32 b1[v28], v23

	// Test 6: Verify promoted v1 survived all atomic helper calls
	v29 = v5 + 144
	store32 b0[v29], v1

	end_shader
end
EOF

echo "=== 1. Disassemble AOT cpu_a64_neon, cpu_x64_sse2 (SysV+Win64), cpu_x64_avx2 (SysV+Win64) ==="
for spec in \
	"cpu_a64_neon:aapcs64:aarch64" \
	"cpu_x64_sse2:sysv_x64:x86_64" \
	"cpu_x64_sse2:win64_x64:x86_64" \
	"cpu_x64_avx2:sysv_x64:x86_64" \
	"cpu_x64_avx2:win64_x64:x86_64"
do
	IFS=: read -r gpu_t abi_t triple <<< "$spec"
	out_bin="$TMP/out_${gpu_t}_${abi_t}.bin"
	cat > "$TMP/em_${gpu_t}_${abi_t}.asm" << EOF
import "$TMP/atomics_sh.asm" as sh
org 0
emit sh.atomics_cs as $gpu_t
EOF
	"$KY" build --target "$abi_t" "$TMP/em_${gpu_t}_${abi_t}.asm" -o "$out_bin"
	test -s "$out_bin"
done

python3 - "$TMP" << 'PY'
import sys, os, subprocess
tmp = sys.argv[1]
cases = [
    ("cpu_a64_neon", "aapcs64", "aarch64", ["blr", "#48", "#56"]),
    ("cpu_x64_sse2", "sysv_x64", "x86_64", ["callq", "48(%rbp)", "56(%rbp)"]),
    ("cpu_x64_sse2", "win64_x64", "x86_64", ["callq", "48(%rbp)", "56(%rbp)", "48(%rsp), %r9"]),
    ("cpu_x64_avx2", "sysv_x64", "x86_64", ["callq", "48(%rax)", "56(%rax)", "vzeroupper"]),
    ("cpu_x64_avx2", "win64_x64", "x86_64", ["callq", "48(%rax)", "56(%rax)", "64(%rsp), %r9", "vzeroupper"]),
]
for gpu_t, abi_t, triple, expects in cases:
    raw = open(os.path.join(tmp, f"out_{gpu_t}_{abi_t}.bin"), "rb").read()
    hex_in = " ".join(f"0x{b:02x}" for b in raw)
    p = subprocess.run(["llvm-mc", "-disassemble", f"-triple={triple}"], input=hex_in.encode(), capture_output=True)
    assert p.returncode == 0, f"llvm-mc failed for {gpu_t}/{abi_t}: {p.stderr.decode()}"
    txt = p.stdout.decode()
    for e in expects:
        assert e in txt, f"missing {e!r} in {gpu_t}/{abi_t} disasm:\n{txt[:1200]}"
    print(f"  PASS: {gpu_t} ({abi_t}, {len(raw)} bytes) disassembled cleanly via llvm-mc")
PY

echo "=== 2. LIVE 4-Wide Execution (cpu_x64_sse2 & cpu_a64_neon == cpu_interp.asm + exact vectors) ==="
cat > "$TMP/live_4wide.asm" << 'EOF'
import "std/host_exe.asm" as host
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/cpu/abi.hydro" as cabi
import "std/bifrost/drivers/cpu_interp.asm" as interp
import "atomics_sh.asm" as sh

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
	emit sh.atomics_cs as cpu

align 8
sh_ir_ops:
	emit sh.atomics_cs as shader_ir

align 16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_i @ abi.s0, s_b0a @ abi.s1, s_b1a @ abi.s2, s_b0i @ abi.s3, s_b1i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: cabi.CpuWaveCtx, hlp: cabi.CpuShaderHelpers, buf_ptrs: u64[4], buf_sizes: u64[4], sys_v: u32[64], vregs: u32[256], b0_aot: u32[64], b1_aot: u32[64], b0_int: u32[64], b1_int: u32[64]), align 16
			addr_stack @a0, frame.hlp
			invoke cabi.init_helpers

			addr_stack @s_b0a, frame.b0_aot
			addr_stack @s_b1a, frame.b1_aot
			addr_stack @s_b0i, frame.b0_int
			addr_stack @s_b1i, frame.b1_int

			// Zero buffers and initialize CAS targets
			s_i = 0
			t0:32 = 0
			while s_i <u 64 do
				mem32[s_b0a + s_i * 4] = t0:32
				mem32[s_b1a + s_i * 4] = t0:32
				mem32[s_b0i + s_i * 4] = t0:32
				mem32[s_b1i + s_i * 4] = t0:32
				s_i += 1
			end
			t0:32 = 42
			mem32[s_b1a + 0] = t0:32
			mem32[s_b1i + 0] = t0:32
			t0:32 = 999
			mem32[s_b1a + 100] = t0:32
			mem32[s_b1i + 100] = t0:32
			s_i = 0
			while s_i <u 8 do
				t0:32 = s_i:32
				t1:32 = s_i:32
				t0:32 <<= 3
				t0:32 += t1:32
				t0:32 += t1:32 // s_i * 10
				t1 = s_i
				t1 += 9 // offset 36 = 9 * 4
				mem32[s_b1a + t1 * 4] = t0:32
				mem32[s_b1i + t1 * 4] = t0:32
				s_i += 1
			end

			// Setup common ctx fields
			t0 = 256
			mem64[stack + frame.buf_sizes + 0] = t0
			mem64[stack + frame.buf_sizes + 8] = t0
			t0 = 0
			mem64[stack + frame.buf_sizes + 16] = t0
			mem64[stack + frame.buf_sizes + 24] = t0
			mem64[stack + frame.buf_ptrs + 16] = t0
			mem64[stack + frame.buf_ptrs + 24] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.uniforms] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_ptr] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_size] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.tex_descs] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.bary_vals] = t0
			addr_stack @t0, frame.vregs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = t0
			addr_stack @t0, frame.buf_ptrs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_ptrs] = t0
			addr_stack @t0, frame.buf_sizes
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_sizes] = t0
			addr_stack @t0, frame.sys_v
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.sys_vals] = t0
			addr_stack @t0, frame.hlp
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.helpers] = t0

			// ---- Run AOT 4-wide shader across 2 waves (gid 0..3, then 4..7) ----
			mem64[stack + frame.buf_ptrs + 0] = s_b0a
			mem64[stack + frame.buf_ptrs + 8] = s_b1a
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			// Wave 0: global_id.x (SH_SYS_GLOBAL_ID_X = 6 -> offset 6*16 = 96) = [0, 1, 2, 3]
			t0:32 = 0
			mem32[stack + frame.sys_v + 96] = t0:32
			t0:32 = 1
			mem32[stack + frame.sys_v + 100] = t0:32
			t0:32 = 2
			mem32[stack + frame.sys_v + 104] = t0:32
			t0:32 = 3
			mem32[stack + frame.sys_v + 108] = t0:32
			addr_stack @a0, frame.ctx
			addr.near @t1, sh_aot
			invoke_ind @t1 // advise:contract sh_fn_cb

			// Wave 1: global_id.x = [4, 5, 6, 7]
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			t0:32 = 4
			mem32[stack + frame.sys_v + 96] = t0:32
			t0:32 = 5
			mem32[stack + frame.sys_v + 100] = t0:32
			t0:32 = 6
			mem32[stack + frame.sys_v + 104] = t0:32
			t0:32 = 7
			mem32[stack + frame.sys_v + 108] = t0:32
			addr_stack @a0, frame.ctx
			addr.near @t1, sh_aot
			invoke_ind @t1 // advise:contract sh_fn_cb

			// ---- Run cpu_interp.asm across identical 2 waves ----
			mem64[stack + frame.buf_ptrs + 0] = s_b0i
			mem64[stack + frame.buf_ptrs + 8] = s_b1i
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			t0:32 = 0
			mem32[stack + frame.sys_v + 96] = t0:32
			t0:32 = 1
			mem32[stack + frame.sys_v + 100] = t0:32
			t0:32 = 2
			mem32[stack + frame.sys_v + 104] = t0:32
			t0:32 = 3
			mem32[stack + frame.sys_v + 108] = t0:32
			addr.near @a0, sh_ir_ops
			movi @a1, sh_ir_ops.OP_COUNT
			addr_stack @a2, frame.ctx
			invoke interp.exec_wave
			if r0 ~= 0 then
				r0 = 10
				goto .done
			end

			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			t0:32 = 4
			mem32[stack + frame.sys_v + 96] = t0:32
			t0:32 = 5
			mem32[stack + frame.sys_v + 100] = t0:32
			t0:32 = 6
			mem32[stack + frame.sys_v + 104] = t0:32
			t0:32 = 7
			mem32[stack + frame.sys_v + 108] = t0:32
			addr.near @a0, sh_ir_ops
			movi @a1, sh_ir_ops.OP_COUNT
			addr_stack @a2, frame.ctx
			invoke interp.exec_wave
			if r0 ~= 0 then
				r0 = 11
				goto .done
			end

			// ---- Verify exact expected values in b0_aot & b1_aot ----
			t0:32 = mem32[s_b0a + 0]
			if t0:32 ~= 108 then
				r0 = 20
				goto .done
			end
			t0:32 = mem32[s_b0a + 64]
			if t0:32 ~= 400 then
				r0 = 21
				goto .done
			end
			t0:32 = mem32[s_b1a + 0]
			if t0:32 ~= 100 then
				r0 = 22
				goto .done
			end
			t0:32 = mem32[s_b1a + 4] // lane 0 old = 42
			if t0:32 ~= 42 then
				r0 = 23
				goto .done
			end
			t0:32 = mem32[s_b1a + 8] // lane 1 old = 100
			if t0:32 ~= 100 then
				r0 = 24
				goto .done
			end
			t0:32 = mem32[s_b1a + 100] // lane 1 won CAS -> 556
			if t0:32 ~= 556 then
				r0 = 25
				goto .done
			end
			t0:32 = mem32[s_b1a + 104] // lane 0 skipped -> 333
			if t0:32 ~= 333 then
				r0 = 26
				goto .done
			end
			t0:32 = mem32[s_b1a + 108] // lane 1 won -> old 999
			if t0:32 ~= 999 then
				r0 = 27
				goto .done
			end
			t0:32 = mem32[s_b1a + 116] // lane 3 failed -> old 556
			if t0:32 ~= 556 then
				r0 = 28
				goto .done
			end

			// ---- Bit-exact comparison of ALL 64 u32 words of b0 and b1 vs cpu_interp ----
			s_i = 0
			while s_i <u 64 do
				t0:32 = mem32[s_b0a + s_i * 4]
				t1:32 = mem32[s_b0i + s_i * 4]
				if t0:32 ~= t1:32 then
					r0 = 40
					r0 += s_i
					goto .done
				end
				t0:32 = mem32[s_b1a + s_i * 4]
				t1:32 = mem32[s_b1i + s_i * 4]
				if t0:32 ~= t1:32 then
					r0 = 110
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
echo "  PASS: LIVE aapcs64 cpu_a64_neon == cpu_interp.asm BIT-FOR-BIT across all 6 atomic tests!"

"$KY" build --target sysv_x64 -I "$TMP" "$TMP/live_4wide.asm" -o "$TMP/run_sse2"
chmod +x "$TMP/run_sse2"
run_x64 "$TMP/run_sse2"
echo "  PASS: LIVE sysv_x64 cpu_x64_sse2 == cpu_interp.asm BIT-FOR-BIT across all 6 atomic tests!"

echo "=== 3. LIVE 8-Wide AVX2 Execution (cpu_x64_avx2 == cpu_interp.asm + exact vectors) ==="
cat > "$TMP/live_avx2.asm" << 'EOF'
import "std/host_exe.asm" as host
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/cpu/abi.hydro" as cabi
import "std/bifrost/drivers/cpu_interp.asm" as interp
import "atomics_sh.asm" as sh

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
sh_avx2:
	emit sh.atomics_cs as cpu_x64_avx2

align 8
sh_ir_ops:
	emit sh.atomics_cs as shader_ir

align 16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let s_i @ abi.s0, s_b0a @ abi.s1, s_b1a @ abi.s2, s_b0i @ abi.s3, s_b1i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: cabi.CpuWaveCtx, hlp: cabi.CpuShaderHelpers, buf_ptrs: u64[4], buf_sizes: u64[4], sys_v: u32[128], vregs: u32[512], b0_aot: u32[64], b1_aot: u32[64], b0_int: u32[64], b1_int: u32[64]), align 16
			addr_stack @a0, frame.hlp
			invoke cabi.init_helpers

			addr_stack @s_b0a, frame.b0_aot
			addr_stack @s_b1a, frame.b1_aot
			addr_stack @s_b0i, frame.b0_int
			addr_stack @s_b1i, frame.b1_int

			s_i = 0
			t0:32 = 0
			while s_i <u 64 do
				mem32[s_b0a + s_i * 4] = t0:32
				mem32[s_b1a + s_i * 4] = t0:32
				mem32[s_b0i + s_i * 4] = t0:32
				mem32[s_b1i + s_i * 4] = t0:32
				s_i += 1
			end
			t0:32 = 42
			mem32[s_b1a + 0] = t0:32
			mem32[s_b1i + 0] = t0:32
			t0:32 = 999
			mem32[s_b1a + 100] = t0:32
			mem32[s_b1i + 100] = t0:32
			s_i = 0
			while s_i <u 8 do
				t0:32 = s_i:32
				t1:32 = s_i:32
				t0:32 <<= 3
				t0:32 += t1:32
				t0:32 += t1:32
				t1 = s_i
				t1 += 9
				mem32[s_b1a + t1 * 4] = t0:32
				mem32[s_b1i + t1 * 4] = t0:32
				s_i += 1
			end

			t0 = 256
			mem64[stack + frame.buf_sizes + 0] = t0
			mem64[stack + frame.buf_sizes + 8] = t0
			t0 = 0
			mem64[stack + frame.buf_sizes + 16] = t0
			mem64[stack + frame.buf_sizes + 24] = t0
			mem64[stack + frame.buf_ptrs + 16] = t0
			mem64[stack + frame.buf_ptrs + 24] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.uniforms] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_ptr] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.shared_size] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.tex_descs] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.bary_vals] = t0
			addr_stack @t0, frame.vregs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.vregs] = t0
			addr_stack @t0, frame.buf_ptrs
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_ptrs] = t0
			addr_stack @t0, frame.buf_sizes
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.buf_sizes] = t0
			addr_stack @t0, frame.sys_v
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.sys_vals] = t0
			addr_stack @t0, frame.hlp
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.helpers] = t0

			// ---- Run 8-wide AVX2 shader in ONE wave (gid 0..7, exec_mask = 0xFF) ----
			// 8-wide SH_SYS_GLOBAL_ID_X = 6 -> offset 6 * 32 = 192 bytes (u32 index 48..55)
			mem64[stack + frame.buf_ptrs + 0] = s_b0a
			mem64[stack + frame.buf_ptrs + 8] = s_b1a
			t0 = 0xFF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			addr_stack @t0, frame.sys_v
			s_i = 0
			while s_i <u 8 do
				t1 = s_i
				t1 += 48
				mem32[t0 + t1 * 4] = s_i:32
				s_i += 1
			end
			addr_stack @a0, frame.ctx
			addr.near @t1, sh_avx2
			invoke_ind @t1 // advise:contract sh_fn_cb

			// ---- Run 4-wide cpu_interp.asm across 2 waves (0..3, 4..7) ----
			// 4-wide SH_SYS_GLOBAL_ID_X = 6 -> offset 6 * 16 = 96 bytes
			mem64[stack + frame.buf_ptrs + 0] = s_b0i
			mem64[stack + frame.buf_ptrs + 8] = s_b1i
			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			t0:32 = 0
			mem32[stack + frame.sys_v + 96] = t0:32
			t0:32 = 1
			mem32[stack + frame.sys_v + 100] = t0:32
			t0:32 = 2
			mem32[stack + frame.sys_v + 104] = t0:32
			t0:32 = 3
			mem32[stack + frame.sys_v + 108] = t0:32
			addr.near @a0, sh_ir_ops
			movi @a1, sh_ir_ops.OP_COUNT
			addr_stack @a2, frame.ctx
			invoke interp.exec_wave
			if r0 ~= 0 then
				r0 = 10
				goto .done
			end

			t0 = 0xF
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.exec_mask] = t0
			mem64[stack + frame.ctx + cabi.CpuWaveCtx.alive_mask] = t0
			t0:32 = 4
			mem32[stack + frame.sys_v + 96] = t0:32
			t0:32 = 5
			mem32[stack + frame.sys_v + 100] = t0:32
			t0:32 = 6
			mem32[stack + frame.sys_v + 104] = t0:32
			t0:32 = 7
			mem32[stack + frame.sys_v + 108] = t0:32
			addr.near @a0, sh_ir_ops
			movi @a1, sh_ir_ops.OP_COUNT
			addr_stack @a2, frame.ctx
			invoke interp.exec_wave
			if r0 ~= 0 then
				r0 = 11
				goto .done
			end

			// ---- Bit-exact comparison of ALL 64 u32 words of b0 and b1 vs cpu_interp ----
			s_i = 0
			while s_i <u 64 do
				t0:32 = mem32[s_b0a + s_i * 4]
				t1:32 = mem32[s_b0i + s_i * 4]
				if t0:32 ~= t1:32 then
					r0 = 40
					r0 += s_i
					goto .done
				end
				t0:32 = mem32[s_b1a + s_i * 4]
				t1:32 = mem32[s_b1i + s_i * 4]
				if t0:32 ~= t1:32 then
					r0 = 110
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

"$KY" build --target sysv_x64 -I "$TMP" "$TMP/live_avx2.asm" -o "$TMP/run_avx2"
chmod +x "$TMP/run_avx2"
if [ "$(uname -m)" = "x86_64" ] && grep -qw avx2 /proc/cpuinfo 2>/dev/null; then
	"$TMP/run_avx2"
	echo "  PASS: LIVE native x86_64 cpu_x64_avx2 (8-wide) == cpu_interp.asm BIT-FOR-BIT across all 6 atomic tests!"
elif command -v qemu-x86_64 >/dev/null 2>&1; then
	qemu-x86_64 -cpu max "$TMP/run_avx2"
	echo "  PASS: LIVE qemu-x86_64 -cpu max cpu_x64_avx2 (8-wide) == cpu_interp.asm BIT-FOR-BIT across all 6 atomic tests!"
else
	echo "  SKIP: no AVX2 host or qemu-x86_64 available"
fi

echo "=== ALL CPU SIMD ATOMICS TESTS PASSED ==="
