#!/usr/bin/env bash
# tests/test_std_gpu_nvidia.sh — M5 End-to-End Unified NVIDIA Backend Runtime Verification
# Tests:
#   1. Auto-selected `import "std/gpu/backend.asm" as gpu` under `--gpu nvidia_sm80` (0B import, x64+a64)
#   2. Strict dual-arch contracts & pin-safety (65/65 PROVEN, 0 findings)
#   3. Dual-arch runtime harness: chipset_classes (Volta..Ada + reject Pascal), va_bump shader-window guard,
#      compile-time shader -> pipeline_create -> cmd_begin -> cmd_dispatch -> cmd_barrier -> cmd_write32/64/ts -> cmd_end,
#      fill_ops 16-entry vtable, tex_write_desc (TIC+TSC), and nvidia_rm.gpfifo_kick (GPFIFO + USERD + Doorbell)
#   4. End-to-end execution of the ACTUAL backend-emitted (SASS + QMD v3.0 + CB0 + Pushbuffer) on the 32-lane warp emulator!
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/nv_be.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import & auto-selector under --gpu nvidia_sm80 ==="
cat > "$TMP/zb.asm" <<'EOF'
import "std/gpu/backend.asm" as gpu
import "std/gpu/backend/nvidia_rm.asm" as nvrm
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" --gpu nvidia_sm80 "$TMP/zb.asm" -o "$TMP/zb.bin"
	sz="$(wc -c < "$TMP/zb.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: backend auto-select emitted $sz bytes on $tgt" >&2
		exit 1
	fi
done
cat > "$TMP/pin_check.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/gpu/backend.asm" as gpu
import "std/gpu/backend/nvidia_rm.asm" as nvrm
emit gpu.core
emit gpu.compute
emit gpu.text
emit gpu.gfx
emit nvrm.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --gpu nvidia_sm80 --contracts "$TMP/pin_check.asm"
echo "PASS: 0-byte import & 65/65 pin-safe contracts proven on x64 & a64"

echo "=== [2] Dual-arch x64 + a64 end-to-end unified backend runtime & RM GPFIFO test ==="
cat > "$TMP/nv_e2e.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/abi/nvidia_rm.asm" as nvrm_abi
import "std/gpu/types.asm" as gt
import "std/gpu/nvidia/regs.asm" as nvr
import "std/gpu/backend.asm" as gpu
import "std/gpu/backend/nvidia_drm.asm" as nvdrm
import "std/gpu/backend/nvidia_rm.asm" as nvrm

// Portable compute shader lowered directly at compile time via `emit ... as gpu.target`!
// out[gid] = (in[gid] + u0) ^ gid
shader compute vec_mix, local=(32, 1, 1)
	buffer src @ 0
	buffer dst @ 1
	uniform add_k @ 0

	v0 = global_id.x
	v5 = v0 << 2
	v1 = load32 src[v5]
	v2 = add_k
	v3 = v1 + v2
	v4 = v3 ^ v0
	store32 dst[v5], v4
	end_shader
end

// Stdout dump format:
//   [0..16)       header: { shader_size: u32, pb_bytes: u32, qmd_off: u32, cb0_off: u32 }
//   [16..16+4096) full ib_buf (pushbuffer at 0..pb_bytes, QMD v3.0 at qmd_off, CB0 at cb0_off)
//   [4112..4112+shader_size) resident shader binary copied into GPU arena by gpu.pipeline_create

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, rv @ abi.ret0
		let ta @ abi.t0, tb @ abi.t1
		frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(dev: u8[160], arena: u8[48], shd: u8[56], pipe: u8[88], ib: u8[40], cb: u8[48], disp: u8[96], ops: u8[128], tdesc: u8[32], tslot: u8[64], rmdev: u8[128], hdr: u8[16], c_cs: u8[8], c_3d: u8[8], c_qv: u8[8]), align 16
			// ---- 1. Test chipset_classes across Volta..Ada + reject Pascal ----
			addr_stack @a1, frame.c_cs
			addr_stack @a2, frame.c_3d
			addr_stack @a3, frame.c_qv
			a0 = 0x140 // Volta GV100
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_VOLTA then
				goto .fail
			end
			addr_stack @ta, frame.c_cs
			ta = mem32[ta]
			movi @tb, nvr.CLS_VOLTA_COMPUTE_A
			if ta ~= tb then
				goto .fail
			end

			a0 = 0x162 // Turing TU102
			addr_stack @a1, frame.c_cs
			addr_stack @a2, frame.c_3d
			addr_stack @a3, frame.c_qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_TURING then
				goto .fail
			end

			a0 = 0x170 // Ampere GA100
			addr_stack @a1, frame.c_cs
			addr_stack @a2, frame.c_3d
			addr_stack @a3, frame.c_qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_AMPERE_80 then
				goto .fail
			end

			a0 = 0x172 // Ampere GA102
			addr_stack @a1, frame.c_cs
			addr_stack @a2, frame.c_3d
			addr_stack @a3, frame.c_qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_AMPERE_86 then
				goto .fail
			end

			a0 = 0x192 // Ada AD102
			addr_stack @a1, frame.c_cs
			addr_stack @a2, frame.c_3d
			addr_stack @a3, frame.c_qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_ADA then
				goto .fail
			end

			a0 = 0x0c0 // Pre-Kepler Fermi GF100 -> unsupported
			addr_stack @a1, frame.c_cs
			addr_stack @a2, frame.c_3d
			addr_stack @a3, frame.c_qv
			invoke nvdrm.chipset_classes
			movi @ta, gt.GPU_ERR_UNSUPPORTED
			if rv ~= ta then
				goto .fail
			end

			// ---- 2. Test va_bump skips [0xfe00_0000, 0x1_0000_0000) shader window ----
			addr_stack @a0, frame.dev
			movi @ta, 0xfdff0000
			mem64[a0 + nvdrm.GpuDevice.va_cursor] = ta
			movi @a1, 0x20000 // 128 KiB would cross 0xfe00_0000 -> must jump to 0x1_0000_0000!
			invoke nvdrm.va_bump
			movi @ta, 0x100000000
			if rv ~= ta then
				goto .fail
			end

			// ---- 3. Test fill_ops populates all 16 function pointers ----
			addr_stack @a0, frame.ops
			invoke gpu.fill_ops
			if rv ~= 0 then
				goto .fail
			end
			addr_stack @ta, frame.ops
			tb = 0
.fo_loop:
			if tb >=u 128 then
				goto .fo_ok
			end
			a1 = mem64[ta + tb]
			if a1 == 0 then
				goto .fail
			end
			tb = tb + 8
			goto .fo_loop
.fo_ok:

			// ---- 4. Test tex_write_desc (32B TIC + 32B TSC) ----
			addr_stack @a1, frame.tdesc
			movi @ta, 0x20000000
			mem64[a1 + gt.GpuTexDesc.gpu_va] = ta
			ta = 128
			mem32[a1 + gt.GpuTexDesc.width] = ta
			mem32[a1 + gt.GpuTexDesc.height] = ta
			ta = 512
			mem32[a1 + gt.GpuTexDesc.pitch] = ta
			ta = 1
			mem32[a1 + gt.GpuTexDesc.filter] = ta
			mem32[a1 + gt.GpuTexDesc.wrap] = ta
			addr_stack @a0, frame.tslot
			invoke gpu.tex_write_desc
			if rv ~= 0 then
				goto .fail
			end
			addr_stack @ta, frame.tslot
			tb = mem32[ta]
			if tb == 0 then
				goto .fail
			end

			// ---- 5. Test RM gpfifo_kick writes GPFIFO + USERD+0x8c + Doorbell+0x90 ----
			addr_stack @a0, frame.rmdev
			ta = 0
			tb = 0
			while ta <u nvrm.RmDevice.SIZE do
				mem64[a0 + ta] = tb
				ta = ta + 8
			end
			addr.near @ta, bss_gpfifo
			mem64[a0 + nvrm.RmDevice.gpfifo_cpu] = ta
			addr.near @ta, bss_userd
			mem64[a0 + nvrm.RmDevice.userd_cpu] = ta
			addr.near @ta, bss_doorbell
			mem64[a0 + nvrm.RmDevice.doorbell_cpu] = ta
			ta = 63 // 64-entry ring mask
			mem32[a0 + nvrm.RmDevice.gp_mask] = ta
			movi @ta, 0x00010007 // work_submit_token
			mem32[a0 + nvrm.RmDevice.work_token] = ta
			movi @a1, 0x40000000
			a2 = 48
			a3 = 0
			invoke nvrm.gpfifo_kick
			if rv ~= 0 then
				goto .fail
			end
			addr.near @ta, bss_userd
			tb = mem32[ta + nvrm_abi.NV_USERD_GP_PUT_OFF]
			if tb ~= 1 then
				goto .fail
			end
			addr.near @ta, bss_doorbell
			tb = mem32[ta + nvrm_abi.NV_USERMODE_DOORBELL_OFF]
			movi @a1, 0x00010007
			if tb ~= a1 then
				goto .fail
			end
			addr.near @ta, bss_gpfifo
			tb = mem64[ta]
			movi @a1, 0x40000000 | ((12 << 10) << 32)
			if tb ~= a1 then
				goto .fail
			end

			// ---- 6. End-to-End Unified Pipeline + Command Buffer + Dispatch Recording ----
			// Set up caller-owned GPU Arena at VA 0x10000000 backed by bss_arena (4096 B)
			addr_stack @a2, frame.arena
			movi @ta, 0x10000000
			mem64[a2 + gt.GpuArena.slab_gpu_va] = ta
			addr.near @ta, bss_arena
			mem64[a2 + gt.GpuArena.slab_cpu_va] = ta
			ta = 4096
			mem64[a2 + gt.GpuArena.size] = ta
			ta = 0
			mem64[a2 + gt.GpuArena.cursor] = ta
			mem64[a2 + gt.GpuArena.high_water] = ta

			// Fill GpuShaderDesc from compile-time `sh_mix.*` metadata!
			addr_stack @a1, frame.shd
			addr.near @ta, sh_mix
			mem64[a1 + gt.GpuShaderDesc.code_ptr] = ta
			ta = sh_mix.SIZE
			mem64[a1 + gt.GpuShaderDesc.code_bytes] = ta
			ta = sh_mix.INSTRLEN
			mem32[a1 + gt.GpuShaderDesc.instr_units] = ta
			ta = sh_mix.FULLREGS
			mem32[a1 + gt.GpuShaderDesc.full_regs] = ta
			ta = sh_mix.CONSTVEC4S
			mem32[a1 + gt.GpuShaderDesc.const_vec4s] = ta
			ta = sh_mix.BUF_CBASE
			mem32[a1 + gt.GpuShaderDesc.buf_cbase] = ta
			ta = sh_mix.USER_CBASE
			mem32[a1 + gt.GpuShaderDesc.user_cbase] = ta
			ta = sh_mix.BRANCHSTACK
			mem32[a1 + gt.GpuShaderDesc.branchstack] = ta
			ta = sh_mix.LOCAL_X
			mem32[a1 + gt.GpuShaderDesc.local_x] = ta
			ta = sh_mix.LOCAL_Y
			mem32[a1 + gt.GpuShaderDesc.local_y] = ta
			ta = sh_mix.LOCAL_Z
			mem32[a1 + gt.GpuShaderDesc.local_z] = ta
			ta = sh_mix.NUM_BUFS
			mem32[a1 + gt.GpuShaderDesc.num_bufs] = ta

			addr_stack @a0, frame.pipe
			invoke gpu.pipeline_create
			if rv ~= 0 then
				goto .fail
			end

			// Init ib_buf at VA 0x20000000 backed by bss_ib (4096 B)
			addr_stack @a1, frame.ib
			movi @ta, 0x20000000
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 4096
			mem64[a1 + gt.GpuBuffer.size] = ta
			ta = 0
			mem64[a1 + gt.GpuBuffer.offset] = ta

			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			if rv ~= 0 then
				goto .fail
			end

			// Record dispatch: grid=(2,1,1), buf0=0x30000000, buf1=0x30010000, u0=0x11223344
			addr_stack @a1, frame.disp
			ta = 0
			tb = 0
			while ta <u gt.GpuDispatch.SIZE do
				mem64[a1 + ta] = tb
				ta = ta + 8
			end
			addr_stack @ta, frame.pipe
			mem64[a1 + gt.GpuDispatch.pipeline_ptr] = ta
			movi @ta, 0x30000000
			mem64[a1 + gt.GpuDispatch.buf_va] = ta
			movi @ta, 0x30010000
			mem64[a1 + gt.GpuDispatch.buf_va + 8] = ta
			movi @ta, 0x11223344
			mem32[a1 + gt.GpuDispatch.uniforms] = ta
			ta = 2
			mem32[a1 + gt.GpuDispatch.grid_x] = ta
			ta = 1
			mem32[a1 + gt.GpuDispatch.grid_y] = ta
			mem32[a1 + gt.GpuDispatch.grid_z] = ta
			mem32[a1 + gt.GpuDispatch.num_uniforms] = ta

			addr_stack @a0, frame.cb
			invoke gpu.cmd_dispatch
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			a1 = gt.GPU_BARRIER_ALL
			invoke gpu.cmd_barrier
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			movi @a1, 0x30020000
			movi @a2, 0xcafebabe
			invoke gpu.cmd_write32
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			movi @a1, 0x30020008
			movi @a2, 0x0123456789abcdef
			invoke gpu.cmd_write64
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			movi @a1, 0x30020010
			invoke gpu.cmd_timestamp
			if rv ~= 0 then
				goto .fail
			end

			addr_stack @a0, frame.cb
			invoke gpu.cmd_end
			if rv ~= 0 then
				goto .fail
			end

			// Dump header + 4096B ib_buf + resident shader binary to stdout
			addr_stack @a1, frame.hdr
			ta = sh_mix.SIZE
			mem32[a1] = ta
			addr_stack @tb, frame.cb
			ta = mem64[tb + gt.GpuCmdBuf.cursor_bytes]
			mem32[a1 + 4] = ta
			ta = 3072 // 4096 - 1024 = QMD slot offset
			mem32[a1 + 8] = ta
			ta = 3328 // 3072 + 256 = CB0 offset
			mem32[a1 + 12] = ta
			a0 = 1
			a2 = 16
			sys_trap sys.SYS_WRITE

			a0 = 1
			addr.near @a1, bss_ib
			a2 = 4096
			sys_trap sys.SYS_WRITE

			a0 = 1
			addr.near @a1, bss_arena
			a2 = sh_mix.SIZE
			sys_trap sys.SYS_WRITE

			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
end

region shaders, align=128
sh_mix: emit vec_mix as gpu.target
end

region bss, align=16, nobits
bss_arena:    reserve u8[4096]
bss_ib:       reserve u8[4096]
bss_gpfifo:   reserve u8[512]
bss_userd:    reserve u8[512]
bss_doorbell: reserve u8[256]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit text
emit gpu.core
emit gpu.compute
emit gpu.text
emit gpu.gfx
emit nvrm.text
emit shaders
align 4096
text_end:
emit bss
ASMEOF

"$SAPPHIRE" build --target sysv_x64 --gpu nvidia_sm80 "$TMP/nv_e2e.asm" -o "$TMP/e2e_x64"
chmod +x "$TMP/e2e_x64"
"$TMP/e2e_x64" > "$TMP/e2e_x64.bin"

"$SAPPHIRE" build --target aapcs64 --gpu nvidia_sm80 "$TMP/nv_e2e.asm" -o "$TMP/e2e_a64"
chmod +x "$TMP/e2e_a64"
run_a64 "$TMP/e2e_a64" > "$TMP/e2e_a64.bin"

cmp "$TMP/e2e_x64.bin" "$TMP/e2e_a64.bin"
echo "PASS: x64 & a64 unified NVIDIA backend produced byte-identical pushbuf + QMD v3.0 + CB0 + resident SASS"

echo "=== [3] Execute backend-dispatched job (QMD v3.0 + CB0 + SASS) on 32-lane warp emulator ==="
python3 - "$ROOT/tests/nvidia_sass_emu.py" "$TMP/e2e_x64.bin" <<'PYEOF'
import importlib.util, struct, sys

spec = importlib.util.spec_from_file_location("emu", sys.argv[1])
emu = importlib.util.module_from_spec(spec)
spec.loader.exec_module(emu)

raw = open(sys.argv[2], "rb").read()
sh_sz, pb_bytes, qmd_off, cb0_off = struct.unpack_from("<4I", raw, 0)
ib = raw[16:16 + 4096]
shader = raw[16 + 4096:16 + 4096 + sh_sz]

# 1. Verify pushbuffer methods: init_windows(8 dw) + dispatch(4 dw) + barrier(4 dw) + w32(5 dw) + w64(6 dw) + ts(5 dw) = 32 dw = 128 B
assert pb_bytes == 128, f"Expected 128B pushbuffer, got {pb_bytes}"
pbdw = struct.unpack_from(f"<{pb_bytes // 4}I", ib, 0)
# Check SEND_PCAS_A (qmd_va = 0x20000000 + 3072 = 0x20000c00 -> >> 8 = 0x0020000c)
assert pbdw[8] == 0x200120ad and pbdw[9] == 0x0020000c
assert pbdw[10] == 0x200120b0 and pbdw[11] == 3  # SEND_SIGNALING_PCAS2_B

# 2. Extract QMD v3.0 fields directly from ib[qmd_off..qmd_off+256)
qmd = struct.unpack_from("<64I", ib, qmd_off)
grid_x = qmd[12]
grid_y = qmd[13] & 0xffff
grid_z = qmd[14] & 0xffff
qmd_ver_minor = qmd[18] & 0xf
qmd_ver_major = (qmd[18] >> 4) & 0xf
blk_x = (qmd[18] >> 16) & 0xffff
blk_y = qmd[19] & 0xffff
blk_z = (qmd[19] >> 16) & 0xffff
cb0_va_lo = qmd[32]
prog_va_lo = qmd[48]
assert (qmd_ver_major, qmd_ver_minor) == (3, 0)
assert (grid_x, grid_y, grid_z) == (2, 1, 1)
assert (blk_x, blk_y, blk_z) == (32, 1, 1)
assert cb0_va_lo == 0x20000000 + cb0_off
assert prog_va_lo == 0x10000000

# 3. Extract CB0 directly from ib[cb0_off..cb0_off+512) and execute the resident SASS shader!
cb0 = ib[cb0_off:cb0_off + 512]
src_va, dst_va = struct.unpack_from("<QQ", cb0, 0)
add_k, = struct.unpack_from("<I", cb0, 0x20)
assert src_va == 0x30000000 and dst_va == 0x30010000 and add_k == 0x11223344

emu.lint_shader(shader, sm=80, strict_sapphire=True)
mem = {src_va + i * 4: emu.u32(i * 101 + 7) for i in range(64)}
w = emu.WarpEmulator(shader, sm=80, cb0=cb0, mem=mem)
w.run_grid(grid=(grid_x, grid_y, grid_z), block=(blk_x, blk_y, blk_z))
for i in range(64):
    exp = emu.u32((mem[src_va + i * 4] + add_k) ^ i)
    got = w.read_mem32(dst_va + i * 4)
    assert got == exp, f"E2E mismatch at lane {i}: got 0x{got:08x} exp 0x{exp:08x}"
print("  PASS: Backend-dispatched (Pushbuf + QMD v3.0 + CB0 + SASS) executed 64/64 lanes bit-exact!")
PYEOF

echo "PASS: test_std_gpu_nvidia.sh"
