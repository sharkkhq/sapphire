#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

python3 tools/check_bifrost_caps.py

printf 'import "std/bifrost/caps.asm" as caps\n' > "$TMP/import.asm"
"$SAP" build -t sysv_x64 "$TMP/import.asm" -o "$TMP/import.bin"
test ! -s "$TMP/import.bin"

# Verify static & dynamic Core alias parity (0-byte import)
for target_gpu in amd_rdna2 cpu shader_ir; do
	printf 'import "std/bifrost/static.asm" as bf\n' > "$TMP/static_imp.asm"
	"$SAP" build -t sysv_x64 --gpu "$target_gpu" "$TMP/static_imp.asm" -o "$TMP/static_imp.bin"
	test ! -s "$TMP/static_imp.bin"
done

cat > "$TMP/probe.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/caps.asm" as caps
region text
export function probe(amd_flags: u32, cpu_flags: u32, sim_flags: u32, adreno_flags: u32): i32
	local device: bt.Caps = { kind = bt.BACKEND_AMD, flags = amd_flags, clock_hz = 250000000, ..0 }
	local lim: bt.Limits
	if caps.limits(&device, &lim) ~= bt.OK or lim.timestamp_period_ns ~= 4 or lim.max_tex_mips ~= 15 then return 1 end
	if lim.max_wg_shared_bytes ~= 32768 or (lim.shader_ops & bt.SHADER_OP_IMAGE_STORE_VEC4) == 0 then return 2 end
	local families: [2]bt.QueueFamily
	local modes: [3]u32
	local count: u32 = 0
	families[0].count = 99
	if caps.query_queues(&device, nil, 0, &count) ~= bt.OK or count ~= 2 then return 3 end
	if caps.query_queues(&device, &families[0], 1, &count) ~= bt.ERR_OVERFLOW or families[0].count ~= 99 then return 4 end
	if caps.query_queues(&device, &families[0], 2, &count) ~= bt.OK or families[0].kind ~= bt.QUEUE_GFX or families[1].kind ~= bt.QUEUE_COMPUTE then return 5 end
	modes[0] = 99
	if caps.query_surface_modes(&device, &modes[0], 2, &count) ~= bt.ERR_OVERFLOW or count ~= 3 or modes[0] ~= 99 then return 6 end
	if caps.query_surface_modes(&device, &modes[0], 3, &count) ~= bt.OK or modes[0] ~= bt.PRESENT_FIFO or modes[1] ~= bt.PRESENT_MAILBOX or modes[2] ~= bt.PRESENT_IMMEDIATE then return 7 end
	local req: bt.TexReq = { format = bt.FMT_RGBA8, width = 8, height = 4, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
	local result: bt.MemReq
	local diag: bt.ValidationDiag
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.OK or result.size_bytes ~= 4096 or result.mip_levels ~= 4 or result.tiling ~= bt.MIP_LAYOUT_AMD_SW4KB_S then return 8 end
	req.usage = bt.USAGE_STORAGE
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.ERR_UNSUPPORTED or diag.field ~= bt.DIAG_USAGE or result.size_bytes ~= 0 or result.mip_levels ~= 0 then return 9 end
	// USAGE_LINEAR without USAGE_SAMPLE must fail
	req = { format = bt.FMT_RGBA8, width = 8, height = 4, usage = bt.USAGE_LINEAR, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.ERR_UNSUPPORTED or diag.field ~= bt.DIAG_USAGE then return 18 end
	// sRGB + USAGE_STORAGE must fail
	req = { format = bt.FMT_RGBA8_SRGB, width = 8, height = 4, usage = bt.USAGE_STORAGE, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.ERR_UNSUPPORTED or diag.field ~= bt.DIAG_USAGE then return 19 end
	// USAGE_STORAGE | USAGE_MIP_WRITE must fail
	req = { format = bt.FMT_RGBA8, width = 8, height = 4, usage = bt.USAGE_STORAGE | bt.USAGE_MIP_WRITE, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.ERR_UNSUPPORTED or diag.field ~= bt.DIAG_USAGE then return 20 end
	// mip_levels > possible must report ERR_INVALID / DIAG_MIP_LEVELS even with USAGE_STORAGE
	req = { format = bt.FMT_RGBA8, width = 8, height = 4, mip_levels = 99, usage = bt.USAGE_STORAGE, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.ERR_INVALID or diag.field ~= bt.DIAG_MIP_LEVELS then return 21 end
	// Non-canonical tex_pitch_align must fail with DIAG_ALIGN
	device.tex_pitch_align = 512
	req = { format = bt.FMT_RGBA8, width = 8, height = 4, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.ERR_INVALID or diag.field ~= bt.DIAG_ALIGN then return 22 end
	device.tex_pitch_align = 0

	// CPU backend checks (1 combined queue, host_emulation, BC1/BC1_SRGB view)
	device = { kind = bt.BACKEND_CPU, flags = cpu_flags, ..0 }
	if caps.limits(&device, &lim) ~= bt.OK or lim.exec_mode ~= bt.EXEC_HOST_EMULATION or lim.queue_family_count ~= 1 then return 23 end
	if (lim.shader_ops & bt.SHADER_OP_WORKGROUP_SHARED) ~= 0 or (lim.shader_ops & bt.SHADER_OP_IMAGE_STORE) == 0 or (lim.shader_ops & bt.SHADER_OP_IMAGE_STORE_VEC4) == 0 then return 24 end
	if lim.max_compute_bufs ~= 8 or lim.max_storage_images ~= 16 or (lim.binding_caps & bt.BCAP_COMPUTE_TABLE) == 0 then return 24 end
	if caps.query_queues(&device, &families[0], 2, &count) ~= bt.OK or count ~= 1 or families[0].kind ~= bt.QUEUE_GFX then return 25 end
	req = { format = bt.FMT_BC1, view_format = bt.FMT_BC1_SRGB, width = 9, height = 5, mip_levels = bt.MIP_LEVELS_AUTO, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.OK or diag.status ~= bt.OK then return 10 end
	if result.row_pitch ~= 32 or result.slice_pitch ~= 64 or result.size_bytes ~= 112 then return 11 end
	req.view_format = bt.FMT_BC4
	if caps.validate_texture(&device, &req, nil, &diag) ~= bt.ERR_UNSUPPORTED or diag.field ~= bt.DIAG_VIEW_FORMAT then return 12 end
	req.samples = 3
	if caps.validate_texture(&device, &req, nil, &diag) ~= bt.ERR_INVALID or diag.field ~= bt.DIAG_SAMPLES or diag.requested ~= 3 then return 13 end
	local desc: bt.BufferDesc = { size = 17, ..0 }
	if caps.validate_buffer(&device, &desc, &result, nil) ~= bt.OK or result.size_bytes ~= 32 or result.mem_mask ~= bt.MEM_GPU then return 14 end
	desc.align = 4
	if caps.validate_buffer(&device, &desc, &result, nil) ~= bt.OK or result.align_bytes ~= 16 or result.size_bytes ~= 32 then return 26 end
	device.vram_bytes = 0xFFFFFFFFFFFFFFFF
	desc.size = device.vram_bytes
	desc.align = 0
	if caps.validate_buffer(&device, &desc, &result, &diag) ~= bt.ERR_OVERFLOW or result.size_bytes ~= 0 or result.mem_mask ~= 0 or diag.field ~= bt.DIAG_SIZE then return 15 end

	// SIM backend checks (model, 0 shader_ops, 1 QUEUE_COMPUTE, 0 surface modes)
	device = { kind = bt.BACKEND_SIM, flags = sim_flags, ..0 }
	if caps.limits(&device, &lim) ~= bt.OK or lim.exec_mode ~= bt.EXEC_MODEL or lim.shader_ops ~= 0 or lim.queue_family_count ~= 1 then return 27 end
	if caps.query_queues(&device, &families[0], 2, &count) ~= bt.OK or count ~= 1 or families[0].kind ~= bt.QUEUE_COMPUTE then return 28 end
	if caps.query_surface_modes(&device, nil, 0, &count) ~= bt.OK or count ~= 0 then return 16 end

	// ADRENO backend checks (native, 32-byte descriptors, 64-byte pitch, MIP_LAYOUT_ADRENO_LIN)
	device = { kind = bt.BACKEND_ADRENO, flags = adreno_flags, ..0 }
	if caps.limits(&device, &lim) ~= bt.OK or lim.exec_mode ~= bt.EXEC_NATIVE or lim.tex_descriptor_bytes ~= 32 or lim.tex_pitch_align ~= 64 or lim.shader_ops ~= bt.SHADER_OP_DERIVATIVES then return 29 end
	req = { format = bt.FMT_RGBA8, width = 8, height = 4, ..0 }
	if caps.validate_texture(&device, &req, &result, &diag) ~= bt.OK or result.tiling ~= bt.MIP_LAYOUT_ADRENO_LIN or result.row_pitch ~= 64 then return 30 end

	device.kind = bt.BACKEND_AUTO
	if caps.limits(&device, &lim) ~= bt.ERR_UNSUPPORTED or lim.max_tex_mips ~= 0 then return 17 end
	if caps.query_queues(&device, nil, 0, &count) ~= bt.ERR_UNSUPPORTED or count ~= 0 then return 31 end
	if caps.query_surface_modes(&device, nil, 0, &count) ~= bt.ERR_UNSUPPORTED or count ~= 0 then return 32 end
	return 0
end
end
EOF
"${HYDRO:-$ROOT/hydro}" compile "$TMP/probe.hydro" -o "$TMP/probe.asm"
cat > "$TMP/main.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/drivers/features.asm" as features
import "std/bifrost/resources.asm" as resources
import "std/bifrost/drivers/amd_layout.asm" as tiled
import "std/bifrost/drivers/textures.asm" as textures
import "std/bifrost/caps.asm" as caps
import "probe.asm" as probe
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=text_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		movi @a0, features.AMD
		movi @a1, features.CPU
		movi @a2, features.SIM
		movi @a3, features.ADRENO
		invoke probe.probe
		a0 := result
		invoke osproc.exit
	end
emit osproc.text
emit resources.text
emit tiled.text
emit textures.text
emit caps.text
emit probe.text
align 4096
text_end:
EOF
for target in sysv_x64 aapcs64; do
	"$SAP" build -t "$target" "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
if (( X64_CAN_RUN )); then run_x64 "$TMP/sysv_x64"; fi
if (( A64_CAN_RUN )); then run_a64 "$TMP/aapcs64"; fi
