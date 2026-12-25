#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source tests/test_common.sh
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. Verify 0-byte import for all new silicon-bridge modules across x86-64 and AArch64
for mod in std/bifrost/drivers/silicon.asm std/bifrost/drivers/profiles.asm std/bifrost/drivers/mali.asm std/bifrost/drivers/videocore.asm; do
	printf 'import "%s" as m\n' "$mod" > "$TMP/imp.asm"
	for abi in sysv_x64 aapcs64; do
		"$SAP" build -t "$abi" "$TMP/imp.asm" -o "$TMP/imp.bin"
		test ! -s "$TMP/imp.bin"
	done
done

# 2. Functional probe in Hydro: all 9 families, subset invariant, live CPU/SIM ops,
#    custom pluggable driver with custom stride=64 & SiliconOps.encode_tex_desc,
#    and honest ERR_UNSUPPORTED for unwired Mali/VideoCore open.
cat > "$TMP/probe.hydro" <<'EOF'
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/bifrost/drivers/silicon.asm" as hw
import "std/bifrost/core.asm" as core
import "std/bifrost/auto.asm" as auto_bf

region text

function _custom_profile(dev: *const bt.Device, out: *hw.SiliconProfile): i32
	if dev == nil or out == nil then return bt.ERR_INVALID end
	out.* = { ..0 }
	out.family = 99
	out.gen_id = 777
	out.exec_mode = bt.EXEC_NATIVE
	out.tex_table_stride = 64
	out.pitch_align = 128
	out.ubo_align = 64
	out.ssbo_align = 16
	out.max_color_attachments = 4
	out.max_bindings = 16
	out.max_samplers = 16
	out.color_sample_counts = 1
	out.depth_sample_counts = 1
	out.max_viewports = 1
	out.max_vertex_attribs = 16
	return bt.OK
end

function _custom_encode_tex(bind: *const bt.TexBinding, dst: *u8): i32
	if bind == nil or dst == nil or bind.tex == 0 then return bt.ERR_INVALID end
	local t = bind.tex as *const bt.Texture
	local p = dst as *u64
	p[0] = 0x53494C49434F4E21
	p[1] = t.width as u64
	p[2] = t.height as u64
	p[7] = 0xCAFEBABE12345678
	return bt.OK
end

function _custom_sops(dev: *const bt.Device, out: *hw.SiliconOps): i32
	if dev == nil or out == nil then return bt.ERR_INVALID end
	out.encode_tex_desc = _custom_encode_tex as u64
	return bt.OK
end

function _check_subset(p: *const hw.SiliconProfile): i32
	if p.exec_mode == bt.EXEC_MODEL then
		if p.exec_caps ~= 0 or p.gfx_caps ~= 0 or p.tex_caps ~= 0 or p.sync_caps ~= 0 then return 5 end
		return 0
	end
	if (p.wired_exec & ~p.exec_caps) ~= 0 then return 1 end
	if (p.wired_gfx & ~p.gfx_caps) ~= 0 then return 2 end
	if (p.wired_tex & ~p.tex_caps) ~= 0 then return 3 end
	if (p.wired_sync & ~p.sync_caps) ~= 0 then return 4 end
	return 0
end

export function run_bridge_tests(mem_base: *u8, mem_bytes: u64): i32
	// A. Probe all 9 families via core.silicon_profile_caps
	local kinds: [9]u32
	kinds[0] = bt.BACKEND_SIM
	kinds[1] = bt.BACKEND_AMD
	kinds[2] = bt.BACKEND_INTEL
	kinds[3] = bt.BACKEND_NVIDIA
	kinds[4] = bt.BACKEND_ADRENO
	kinds[5] = bt.BACKEND_METAL
	kinds[6] = bt.BACKEND_CPU
	kinds[7] = bt.BACKEND_MALI
	kinds[8] = bt.BACKEND_VIDEOCORE
	local i: u32 = 0
	while i < 9 do
		local c: bt.Caps = { kind = kinds[i], ..0 }
		local p: hw.SiliconProfile
		if core.silicon_profile_caps(&c, &p) ~= bt.OK then return 10 + (i as i32) end
		if p.family == 0 or p.gen_id == 0 then return 20 + (i as i32) end
		if _check_subset(&p) ~= 0 then return 30 + (i as i32) end
		if kinds[i] == bt.BACKEND_ADRENO then
			if p.tex_table_stride ~= 32 or p.pitch_align ~= 64 then return 40 end
		else
			if p.tex_table_stride ~= 48 then return 41 end
		end
		if kinds[i] == bt.BACKEND_MALI or kinds[i] == bt.BACKEND_VIDEOCORE then
			if p.exec_caps == 0 or p.gfx_caps == 0 or p.tex_caps == 0 then return 42 end
			if p.wired_exec ~= 0 or p.wired_gfx ~= 0 or p.wired_tex ~= 0 or p.wired_sync ~= 0 then return 43 end
		end
		i = i + 1
	end

	// B. AUTO must fail honestly
	local auto_c: bt.Caps = { kind = bt.BACKEND_AUTO, ..0 }
	local auto_p: hw.SiliconProfile
	if core.silicon_profile_caps(&auto_c, &auto_p) ~= bt.ERR_UNSUPPORTED then return 50 end

	// C. Open SIM and CPU via auto.open and verify live DriverOps.silicon_profile
	local dev: bt.Device
	local desc: bt.DeviceDesc = { kind = bt.BACKEND_SIM, mem = mem_base as u64, mem_bytes = mem_bytes, ..0 }
	if auto_bf.open(&dev, &desc) ~= bt.OK then return 51 end
	local live_p: hw.SiliconProfile
	if core.silicon_profile(&dev, &live_p) ~= bt.OK then return 52 end
	if live_p.exec_mode ~= bt.EXEC_MODEL or core.binding_stride(&dev) ~= 48 then return 53 end
	core.close(&dev)

	desc = { kind = bt.BACKEND_CPU, mem = mem_base as u64, mem_bytes = mem_bytes, ..0 }
	if auto_bf.open(&dev, &desc) ~= bt.OK then return 54 end
	if core.silicon_profile(&dev, &live_p) ~= bt.OK then return 55 end
	if live_p.exec_mode ~= bt.EXEC_HOST_EMULATION or core.binding_stride(&dev) ~= 48 then return 56 end
	core.close(&dev)

	// D. Explicit MALI / VIDEOCORE open must return ERR_UNSUPPORTED (no silent fallback)
	desc = { kind = bt.BACKEND_MALI, mem = mem_base as u64, mem_bytes = mem_bytes, ..0 }
	if auto_bf.open(&dev, &desc) ~= bt.ERR_UNSUPPORTED then return 57 end
	desc = { kind = bt.BACKEND_VIDEOCORE, mem = mem_base as u64, mem_bytes = mem_bytes, ..0 }
	if auto_bf.open(&dev, &desc) ~= bt.ERR_UNSUPPORTED then return 58 end

	// E. Custom pluggable driver with custom stride=64 & SiliconOps.encode_tex_desc
	local ops: bt.DriverOps = { ..0 }
	ops.silicon_profile = _custom_profile as u64
	ops.silicon_ops = _custom_sops as u64
	local cdev: bt.Device = { ops = (&ops) as u64, kind = bt.BACKEND_CUSTOM, ..0 }
	local cp: hw.SiliconProfile
	if core.silicon_profile(&cdev, &cp) ~= bt.OK then return 60 end
	if cp.family ~= 99 or cp.gen_id ~= 777 or cp.tex_table_stride ~= 64 or cp.pitch_align ~= 128 then return 61 end
	if core.binding_stride(&cdev) ~= 64 then return 62 end

	local slot_mem: [16]u64
	slot_mem[0] = 0
	slot_mem[7] = 0
	local tex: bt.Texture = { width = 320, height = 240, format = bt.FMT_RGBA8, mip_levels = 1, ..0 }
	local bind: bt.TexBinding = { tex = (&tex) as u64, ..0 }
	local small_buf: bt.Buffer = { cpu_va = (&slot_mem[0]) as u64, size = 48, ..0 }
	if core.write_tex_table(&cdev, &small_buf, &bind, 1) ~= bt.ERR_OVERFLOW then return 63 end
	local ok_buf: bt.Buffer = { cpu_va = (&slot_mem[0]) as u64, size = 64, ..0 }
	if core.write_tex_table(&cdev, &ok_buf, &bind, 1) ~= bt.OK then return 64 end
	if slot_mem[0] ~= 0x53494C49434F4E21 or slot_mem[1] ~= 320 or slot_mem[2] ~= 240 or slot_mem[7] ~= 0xCAFEBABE12345678 then return 65 end

	// F. Custom driver format_usage for D32F / D32F_S8 & custom tex_pitch_align=128 in validate_texture
	local ccaps: bt.Caps = { kind = bt.BACKEND_CUSTOM, flags = bt.CAP_GFX, tex_pitch_align = 128, ..0 }
	local du = core.format_usage(&ccaps, bt.FMT_D32F)
	if (du & bt.USAGE_DEPTH) == 0 then return 66 end
	local dsu = core.format_usage(&ccaps, bt.FMT_D32F_S8)
	if (dsu & bt.USAGE_DEPTH) == 0 or (dsu & bt.USAGE_STENCIL) == 0 or (dsu & bt.USAGE_LINEAR) ~= 0 then return 67 end
	local treq: bt.TexReq = { format = bt.FMT_RGBA8, width = 16, height = 16, mip_levels = 1, ..0 }
	local mreq: bt.MemReq
	local diag: bt.ValidationDiag
	if core.validate_texture(&ccaps, &treq, &mreq, &diag) ~= bt.OK or mreq.align_bytes ~= 128 then return 68 end

	return 0
end
end
EOF

./hydro compile "$TMP/probe.hydro" -o "$TMP/probe.asm" -t portable

cat > "$TMP/main.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/bifrost/auto.asm" as auto_bf
import "probe.asm" as probe

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=text_end + 65536)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		addr.near @a0, text_end
		movi @a1, 65536
		invoke probe.run_bridge_tests
		a0 := r0
		invoke osproc.exit
	end
emit_once osproc.text
emit_once auto_bf.core
emit_once probe.text
align 4096
text_end:
EOF

for target in sysv_x64 aapcs64; do
	"$SAP" build -t "$target" "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
if (( X64_CAN_RUN )); then run_x64 "$TMP/sysv_x64"; fi
if (( A64_CAN_RUN )); then run_a64 "$TMP/aapcs64"; fi
echo "PASS: test_bifrost_silicon_bridge (sysv_x64 + aapcs64)"
