#!/usr/bin/env bash
# tests/test_std_gpu_nvidia_legacy.sh — K4 End-to-End Kepler (SM30/SM35), Maxwell (SM50/52) &
# Pascal (SM60/61) Unified Backend, Chipset Matrix, 40-bit VA Guard & 64-Lane Warp Execution Suite
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/nv_legacy.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import & auto-selectors under --gpu nvidia_sm{30,35,50} ==="
for g in nvidia_sm30 nvidia_sm35 nvidia_sm50; do
	cat > "$TMP/zb_${g}.asm" <<'EOF'
import "std/gpu/backend.asm" as gpu
EOF
	for tgt in sysv_x64 aapcs64; do
		"$SAPPHIRE" build --target "$tgt" --gpu "$g" "$TMP/zb_${g}.asm" -o "$TMP/zb_${g}_${tgt}.bin"
		sz="$(wc -c < "$TMP/zb_${g}_${tgt}.bin")"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: backend_gpu${g} emitted $sz bytes on $tgt" >&2
			exit 1
		fi
	done
done
echo "PASS: backend_gpunvidia_sm{30,35,50}.asm emit 0 bytes on x64 & a64"

echo "=== [2] Chipset matrix (Kepler..Ada + reject Fermi) & 40-bit NV_VA_LIMIT guard ==="
cat > "$TMP/chipset_test.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/gpu/types.asm" as gt
import "std/gpu/nvidia/regs.asm" as nvr
import "std/gpu/backend/nvidia_drm.asm" as nvdrm

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, ta @ abi.t0
		frame save locals(cs: u32, g3: u32, qv: u32, dev: u8[160]), align 16
			// GK104 (0x0e4) -> SM30, 0xa0c0, QMD v0.6 (0)
			a0 = 0x0e4
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_KEPLER_30 then
				goto .fail
			end
			ta = mem32[stack + frame.cs]
			movi @a0, nvr.CLS_KEPLER_COMPUTE_A
			if ta ~= a0 then
				goto .fail
			end
			ta = mem32[stack + frame.qv]
			if ta ~= nvr.QMD_VER_06 then
				goto .fail
			end

			// GK20A (0x0ea) -> SM32, 0xa0c0, 0xa297, QMD v0.6
			a0 = 0x0ea
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_KEPLER_32 then
				goto .fail
			end
			ta = mem32[stack + frame.g3]
			movi @a0, nvr.CLS_KEPLER_3D_C
			if ta ~= a0 then
				goto .fail
			end

			// GK110 (0x0f0) -> SM35, 0xa1c0, QMD v1.7 (1)
			a0 = 0x0f0
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_KEPLER_35 then
				goto .fail
			end
			ta = mem32[stack + frame.cs]
			movi @a0, nvr.CLS_KEPLER_COMPUTE_B
			if ta ~= a0 then
				goto .fail
			end
			ta = mem32[stack + frame.qv]
			if ta ~= nvr.QMD_VER_17 then
				goto .fail
			end

			// GM107 (0x117) -> SM50, 0xb0c0, QMD v1.7
			a0 = 0x117
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_MAXWELL_50 then
				goto .fail
			end
			ta = mem32[stack + frame.cs]
			movi @a0, nvr.CLS_MAXWELL_COMPUTE_A
			if ta ~= a0 then
				goto .fail
			end

			// GM204 (0x124) -> SM52, 0xb1c0, QMD v1.7
			a0 = 0x124
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_MAXWELL_52 then
				goto .fail
			end
			ta = mem32[stack + frame.cs]
			movi @a0, nvr.CLS_MAXWELL_COMPUTE_B
			if ta ~= a0 then
				goto .fail
			end

			// GP100 (0x130) -> SM60, 0xc0c0, QMD v2.1 (21)
			a0 = 0x130
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_PASCAL_60 then
				goto .fail
			end
			ta = mem32[stack + frame.cs]
			movi @a0, nvr.CLS_PASCAL_COMPUTE_A
			if ta ~= a0 then
				goto .fail
			end
			ta = mem32[stack + frame.qv]
			if ta ~= nvr.QMD_VER_21 then
				goto .fail
			end

			// GP104 (0x134) -> SM61, 0xc1c0, QMD v2.1 (21)
			a0 = 0x134
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			if rv ~= nvr.SM_PASCAL_61 then
				goto .fail
			end
			ta = mem32[stack + frame.cs]
			movi @a0, nvr.CLS_PASCAL_COMPUTE_B
			if ta ~= a0 then
				goto .fail
			end

			// Fermi GF100 (0x0c0) -> GPU_ERR_UNSUPPORTED
			a0 = 0x0c0
			addr_stack @a1, frame.cs
			addr_stack @a2, frame.g3
			addr_stack @a3, frame.qv
			invoke nvdrm.chipset_classes
			movi @ta, gt.GPU_ERR_UNSUPPORTED
			if rv ~= ta then
				goto .fail
			end

			// va_bump 40-bit NV_VA_LIMIT (512 GiB) rejection guard
			addr_stack @a0, frame.dev
			movi @ta, 0x7fffff0000
			mem64[a0 + nvdrm.GpuDevice.va_cursor] = ta
			movi @a1, 0x20000 // exceeds 0x80_0000_0000!
			invoke nvdrm.va_bump
			if rv ~= 0 then
				goto .fail
			end

			a0 = 0
			sys_trap sys.SYS_EXIT_GROUP
.fail:
			a0 = 1
			sys_trap sys.SYS_EXIT_GROUP
		end
	end
end

region bss, align=16, nobits
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit text
emit nvdrm.core
align 4096
text_end:
emit bss
ASMEOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/chipset_test.asm" -o "$TMP/cs_x64"
chmod +x "$TMP/cs_x64"
"$TMP/cs_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/chipset_test.asm" -o "$TMP/cs_a64"
chmod +x "$TMP/cs_a64"
run_a64 "$TMP/cs_a64"
echo "PASS: Kepler/Maxwell/Pascal chipset matrix & 40-bit NV_VA_LIMIT guard verified on x64 & a64"

echo "=== [3] Full E2E Portable Shader -> Unified Backend Dispatch -> 64-Lane Warp Execution (SM30, SM35, SM50, Pascal SM61) ==="
cat > "$TMP/legacy_e2e.asm" <<'ASMEOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/gpu/types.asm" as gt
import "std/gpu/backend.asm" as gpu

// Portable compute shader lowered automatically via --gpu nvidia_sm30 / sm35 / sm50!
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

region rodata, align=128
sh_mix:
	emit vec_mix as gpu.target
end

region text, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, ta @ abi.t0
		frame save locals(ib: u8[40], cb: u8[56], pipe: u8[96], disp: u8[104], hdr: u8[16]), align 16
			// Build ib_buf (4096 B) with optional Pascal class override passed via -D CLS_OVERRIDE=...
			addr_stack @a1, frame.ib
			movi @ta, 0x04_5000_0000 // > 4 GiB IB VA (tests 40-bit addressing!)
			mem64[a1 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, bss_ib
			mem64[a1 + gt.GpuBuffer.cpu_va] = ta
			ta = 4096
			mem64[a1 + gt.GpuBuffer.size] = ta
			ta = 0
			mem64[a1 + gt.GpuBuffer.offset] = ta
			movi @ta, CLS_OVERRIDE << 16
			mem32[a1 + gt.GpuBuffer.flags] = ta

			addr_stack @a0, frame.cb
			invoke gpu.cmd_begin
			if rv ~= 0 then
				goto .fail
			end

			// Populate GpuPipeline directly with >4 GiB shader VA (proves SET_PROGRAM_REGION_A/B!)
			addr_stack @a0, frame.pipe
			movi @ta, 0x05_4000_1000
			mem64[a0 + gt.GpuBuffer.gpu_va] = ta
			addr.near @ta, sh_mix
			mem64[a0 + gt.GpuBuffer.cpu_va] = ta
			ta = sh_mix.SIZE
			mem64[a0 + gt.GpuBuffer.size] = ta
			ta = sh_mix.FULLREGS
			mem32[a0 + gt.GpuPipeline.full_regs] = ta
			ta = 32
			mem32[a0 + gt.GpuPipeline.local_x] = ta
			ta = 1
			mem32[a0 + gt.GpuPipeline.local_y] = ta
			mem32[a0 + gt.GpuPipeline.local_z] = ta
			ta = 2
			mem32[a0 + gt.GpuPipeline.num_bufs] = ta
			movi @ta, sh_mix.BRANCHSTACK
			mem32[a0 + gt.GpuPipeline.branchstack] = ta

			// Dispatch 2 CTAs x 32 lanes = 64 lanes with >4 GiB buffer VAs!
			addr_stack @a1, frame.disp
			ta = 0
			a2 = 0
			while ta <u gt.GpuDispatch.SIZE do
				mem64[a1 + ta] = a2
				ta = ta + 8
			end
			addr_stack @ta, frame.pipe
			mem64[a1 + gt.GpuDispatch.pipeline_ptr] = ta
			ta = 2
			mem32[a1 + gt.GpuDispatch.grid_x] = ta
			ta = 1
			mem32[a1 + gt.GpuDispatch.grid_y] = ta
			mem32[a1 + gt.GpuDispatch.grid_z] = ta
			movi @ta, 0x06_3000_0000
			mem64[a1 + gt.GpuDispatch.buf_va] = ta
			movi @ta, 0x06_3001_0000
			mem64[a1 + gt.GpuDispatch.buf_va + 8] = ta
			ta = 1
			mem32[a1 + gt.GpuDispatch.num_uniforms] = ta
			movi @ta, 0x11223344
			mem32[a1 + gt.GpuDispatch.uniforms] = ta

			addr_stack @a0, frame.cb
			invoke gpu.cmd_dispatch
			if rv ~= 0 then
				goto .fail
			end

			// Dump [sh_size, pb_bytes, qmd_off, cb0_off] + 4096B IB + shader blob
			addr_stack @a1, frame.hdr
			ta = sh_mix.SIZE
			mem32[a1] = ta
			addr_stack @a0, frame.cb
			ta = mem64[a0 + gt.GpuCmdBuf.cursor_bytes]
			mem32[a1 + 4] = ta
			ta = 3072
			mem32[a1 + 8] = ta
			ta = 3328
			mem32[a1 + 12] = ta

			a0 = 1
			a2 = 16
			sys_trap sys.SYS_WRITE
			a0 = 1
			addr.near @a1, bss_ib
			a2 = 4096
			sys_trap sys.SYS_WRITE
			a0 = 1
			addr.near @a1, sh_mix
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

region bss, align=256, nobits
bss_ib: reserve u8[4096]
mem_end:
end

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit rodata
emit text
emit gpu.core
emit gpu.compute
emit gpu.text
align 4096
text_end:
emit bss
ASMEOF

# Run 4 full hardware configurations:
#   1. Kepler A (nvidia_sm30, cls=0xa0c0 inferred, QMD v0.6)
#   2. Kepler B (nvidia_sm35, cls=0xa1c0 inferred, QMD v1.7)
#   3. Maxwell  (nvidia_sm50, cls=0xb1c0 inferred, QMD v1.7)
#   4. Pascal   (nvidia_sm50 binary on Pascal GP104 cls=0xc1c0 device, QMD v2.1)
for cfg in "nvidia_sm30:0:30:0xa0c0:06" "nvidia_sm35:0:35:0xa1c0:17" "nvidia_sm50:0:50:0xb1c0:17" "nvidia_sm50:0xc1c0:61:0xc1c0:21"; do
	IFS=: read -r g_tgt cls_ovr sm_run exp_cls exp_qmd <<< "$cfg"
	tag="${g_tgt}_${exp_cls}"
	"$SAPPHIRE" build --target sysv_x64 --gpu "$g_tgt" -D "CLS_OVERRIDE=${cls_ovr}" "$TMP/legacy_e2e.asm" -o "$TMP/e2e_${tag}_x64"
	chmod +x "$TMP/e2e_${tag}_x64"
	"$TMP/e2e_${tag}_x64" > "$TMP/out_${tag}_x64.bin"

	"$SAPPHIRE" build --target aapcs64 --gpu "$g_tgt" -D "CLS_OVERRIDE=${cls_ovr}" "$TMP/legacy_e2e.asm" -o "$TMP/e2e_${tag}_a64"
	chmod +x "$TMP/e2e_${tag}_a64"
	run_a64 "$TMP/e2e_${tag}_a64" > "$TMP/out_${tag}_a64.bin"

	cmp "$TMP/out_${tag}_x64.bin" "$TMP/out_${tag}_a64.bin"

	python3 - "$ROOT/tests/nvidia_legacy_emu.py" "$TMP/out_${tag}_x64.bin" "$sm_run" "$exp_cls" "$exp_qmd" <<'PYEOF'
import importlib.util, struct, sys

spec = importlib.util.spec_from_file_location("emu", sys.argv[1])
emu = importlib.util.module_from_spec(spec)
spec.loader.exec_module(emu)

raw = open(sys.argv[2], "rb").read()
sm = int(sys.argv[3])
exp_cls = int(sys.argv[4], 16)
exp_qmd = sys.argv[5]

sh_sz, pb_bytes, qmd_off, cb0_off = struct.unpack_from("<4I", raw, 0)
ib = raw[16:16 + 4096]
sh = raw[16 + 4096:16 + 4096 + sh_sz]
assert len(sh) == sh_sz and sh_sz % 128 == 0

pb = struct.unpack_from(f"<{pb_bytes // 4}I", ib, 0)
assert pb[0] == 0x20012000 and pb[1] == exp_cls, f"SET_OBJECT mismatch: {pb[:2]}"
# Verify SET_PROGRAM_REGION_A/B = (0x05, 0x00) present before SEND_PCAS_A!
found_pr = False
for i in range(len(pb) - 2):
    if pb[i] == 0x20022582 and pb[i + 1] == 5 and pb[i + 2] == 0:
        found_pr = True
assert found_pr, f"Missing SET_PROGRAM_REGION_A/B=(5,0) for SM{sm} cls=0x{exp_cls:x}: {[hex(x) for x in pb]}"
# Verify SEND_PCAS_A + SEND_SIGNALING_PCAS_B (0x02bc >> 2 = 0xaf) at tail
assert pb[-4] == 0x200120AD and pb[-3] == ((0x04_5000_0000 + qmd_off) >> 8)
assert pb[-2] == 0x200120AF and pb[-1] == 3

qmd = struct.unpack_from("<64I", ib, qmd_off)
cb0 = ib[cb0_off:cb0_off + 512]
# Verify QMD version, PROGRAM_OFFSET, grid, block, and CB0!
ver_byte = qmd[18] & 0xFF
exp_ver = {"06": 0x06, "17": 0x17, "21": 0x21}[exp_qmd]
assert ver_byte == exp_ver, f"QMD version mismatch: got 0x{ver_byte:02x} exp 0x{exp_ver:02x}"
assert qmd[8] == 0x40001000, f"PROGRAM_OFFSET mismatch: 0x{qmd[8]:x}"
assert qmd[12] == 2 and (qmd[18] >> 16) == 32
if exp_qmd in ("06", "17"):
    assert qmd[13] == (1 | (1 << 16)), "QMD v0.6/v1.7 grid_y/grid_z packing mismatch"
    assert (qmd[47] >> 24) == 0x30, "QMD v0.6/v1.7 missing SASS_VERSION=0x30"
else:
    assert qmd[13] == 1 and qmd[14] == 1
    assert (qmd[30] >> 24) >= 4, "QMD v2.1 missing REGISTER_COUNT"

# Execute dispatched shader on 64 lanes across 2 CTAs with >4 GiB buffer VAs!
base = 0x06_3000_0000
gbuf = bytearray(0x20000)
for i in range(64):
    struct.pack_into("<I", gbuf, i * 4, 0x100 + i * 31)
gmem = {"base": base, "buf": gbuf}
emu.run_cta(sh, sm, (32, 1, 1), (0, 0, 0), cb0, gmem)
emu.run_cta(sh, sm, (32, 1, 1), (1, 0, 0), cb0, gmem)
for i in range(64):
    got = struct.unpack_from("<I", gbuf, 0x10000 + i * 4)[0]
    exp = (((0x100 + i * 31) + 0x11223344) ^ i) & 0xFFFFFFFF
    assert got == exp, f"SM{sm} lane {i}: got 0x{got:x} exp 0x{exp:x}"
print(f"  PASS: E2E SM{sm} (cls=0x{exp_cls:x}, QMD v{exp_qmd[0]}.{exp_qmd[1]}, {sh_sz}B SASS, {pb_bytes}B PB) -> 64/64 lanes bit-exact!")
PYEOF
done

echo "PASS: test_std_gpu_nvidia_legacy.sh"
