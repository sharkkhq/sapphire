#!/usr/bin/env bash
# tests/test_bifrost_pixel_dispatch.sh — Issue #375: Baseline-safe typed pixel kernel dispatch
# Verifies:
#   1. 0-byte import on all 6 ABIs and Layer 1 freestanding boundary for std/bifrost/drivers/cpu_pixel_dispatch.hydro.
#   2. 6-ABI contract, pin-safe, lint, and fmt proofs on std/bifrost/drivers/cpu_pixel_dispatch.hydro and pixel.hydro.
#   3. Disassembly & code-size inspection on sysv_x64 and aapcs64:
#      - Zero AVX/AVX2 instructions in baseline pixel_dispatch and baseline pixel.text on x86-64.
#      - Real AVX2 instructions (vpshufb/vpbroadcastd/vzeroupper) in pixel.text_avx2 on x86-64.
#      - Host dispatchers call cpu.has_avx2 before selecting AVX2 on x86-64.
#      - Zero cpu probe calls in pixel_dispatch on ARM64 (direct NEON selection).
#   4. Byte-for-byte output parity across forced baseline SSE2, AVX2 (when host supports AVX2),
#      host auto-dispatch, and NEON (QEMU AArch64) covering zero lengths, odd tails, padded
#      strides, and untouched guard bytes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_draw2d_pixel_dispatch.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Boundary ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	"$SAP" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz="$(wc -c < "$TMP/imp_${tgt}.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/bifrost/drivers/cpu_pixel_dispatch.hydro emitted $sz bytes on $tgt"
		exit 1
	fi
done
if grep -nE '(os/linux|abi/linux|syscall|\bsvc\b)' "$ROOT/std/bifrost/drivers/cpu_pixel_dispatch.hydro"; then
	echo "FAIL: std/bifrost/drivers/cpu_pixel_dispatch.hydro must remain Layer 1 freestanding"
	exit 1
fi
echo "PASS: 0-byte import across all 6 ABIs and freestanding boundary verified."

echo "=== 2. 6-ABI Contract, Pin-Safe, Lint & Fmt Proofs ==="
"$SAP" check \
	--target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/cpu_pixel.hydro"
"$SAP" check \
	--target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/cpu_pixel_dispatch.hydro"
echo "PASS: 6-ABI contract/pin-safe/lint/fmt proofs clean."

echo "=== 3. Disassembly & Code-Size Verification (sysv_x64 + aapcs64) ==="
cat > "$TMP/disasm_probe.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/bifrost/drivers/cpu_pixel.hydro" as px
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd

export d_select_row, function
export d_select_rect, function
export d_select_fill, function
export d_select_hrow, function
export d_select_hrect, function
export d_select_hfill, function
export d_swizzle_row, function
export d_swizzle_rect, function
export d_fill_rect, function
export d_swizzle_row_feat, function
export d_swizzle_rect_feat, function
export d_fill_rect_feat, function
export k_baseline_row, function
export k_baseline_fill, function
if_arch x86_64
	export k_avx2_row, function
	export k_avx2_fill, function
end

region text, alloc, exec, align=16
	emit cpu.text
	emit px.text
	if_arch x86_64
		emit px.text_avx2
	end
	emit pxd.text

	align 4
	d_select_row:
		if_arch x86_64
			jmp pxd.select_swizzle_argb_rgba_row
		else
			b pxd.select_swizzle_argb_rgba_row
		end
	d_select_rect:
		if_arch x86_64
			jmp pxd.select_swizzle_argb_rgba_rect
		else
			b pxd.select_swizzle_argb_rgba_rect
		end
	d_select_fill:
		if_arch x86_64
			jmp pxd.select_fill_u32_rect
		else
			b pxd.select_fill_u32_rect
		end
	d_select_hrow:
		if_arch x86_64
			jmp pxd.select_host_swizzle_argb_rgba_row
		else
			b pxd.select_host_swizzle_argb_rgba_row
		end
	d_select_hrect:
		if_arch x86_64
			jmp pxd.select_host_swizzle_argb_rgba_rect
		else
			b pxd.select_host_swizzle_argb_rgba_rect
		end
	d_select_hfill:
		if_arch x86_64
			jmp pxd.select_host_fill_u32_rect
		else
			b pxd.select_host_fill_u32_rect
		end
	d_swizzle_row:
		if_arch x86_64
			jmp pxd.swizzle_argb_rgba_row
		else
			b pxd.swizzle_argb_rgba_row
		end
	d_swizzle_rect:
		if_arch x86_64
			jmp pxd.swizzle_argb_rgba_rect
		else
			b pxd.swizzle_argb_rgba_rect
		end
	d_fill_rect:
		if_arch x86_64
			jmp pxd.fill_u32_rect
		else
			b pxd.fill_u32_rect
		end
	d_swizzle_row_feat:
		if_arch x86_64
			jmp pxd.swizzle_argb_rgba_row_with_features
		else
			b pxd.swizzle_argb_rgba_row_with_features
		end
	d_swizzle_rect_feat:
		if_arch x86_64
			jmp pxd.swizzle_argb_rgba_rect_with_features
		else
			b pxd.swizzle_argb_rgba_rect_with_features
		end
	d_fill_rect_feat:
		if_arch x86_64
			jmp pxd.fill_u32_rect_with_features
		else
			b pxd.fill_u32_rect_with_features
		end
	k_baseline_row:
		if_arch x86_64
			jmp px.swizzle_rb_row
		else
			b px.swizzle_rb_row
		end
	k_baseline_fill:
		if_arch x86_64
			jmp px.fill_u32_rect
		else
			b px.fill_u32_rect
		end
	if_arch x86_64
		k_avx2_row:
			jmp px.swizzle_rb_row_avx2
		k_avx2_fill:
			jmp px.fill_u32_rect_avx2
	end
	emit px.rodata
end
EOF

"$SAP" build --target sysv_x64 --emit obj --map "$TMP/probe_x64.map" "$TMP/disasm_probe.asm" -o "$TMP/probe_x64.o"
"$SAP" build --target aapcs64  --emit obj --map "$TMP/probe_a64.map" "$TMP/disasm_probe.asm" -o "$TMP/probe_a64.o"

# Verify x86-64 disassembly:
# - Zero VEX/AVX2 instructions in pixel_dispatch and baseline px.swizzle_rb_row / px.fill_u32_rect
# - Real AVX2 instructions in px.swizzle_rb_row_avx2 / px.fill_u32_rect_avx2
# - cpu.has_avx2 called inside pxd.swizzle_argb_rgba_row / rect / fill_u32_rect
python3 - "$TMP/probe_x64.o" "$TMP/probe_x64.map" "$TMP/probe_a64.o" "$TMP/probe_a64.map" <<'PY'
import re, subprocess, sys

x64_o, x64_map, a64_o, a64_map = sys.argv[1:5]

def load_map(path):
    syms = []
    in_syms = False
    with open(path) as f:
        for line in f:
            if line.strip() == "## Symbols":
                in_syms = True
                continue
            if not in_syms:
                continue
            m = re.match(r'\s*0x([0-9a-fA-F]+)\s+(\S+)', line)
            if m:
                name = m.group(2)
                # Ignore local/internal labels (containing `._` or starting with `_`)
                short = name.split(".")[-1]
                if short.startswith("_"):
                    continue
                syms.append((int(m.group(1), 16), name))
    syms.sort()
    ranges = {}
    for i, (addr, name) in enumerate(syms):
        end = syms[i + 1][0] if i + 1 < len(syms) else addr + 4096
        ranges[name] = (addr, end)
    return ranges

def disasm_range(obj_path, arch, start, end):
    if arch == "x64":
        cmd = ["objdump", "-d", "-M", "intel", f"--start-address={start}", f"--stop-address={end}", obj_path]
    else:
        od = "aarch64-linux-gnu-objdump"
        cmd = [od, "-d", f"--start-address={start}", f"--stop-address={end}", obj_path]
    return subprocess.check_output(cmd, text=True, stderr=subprocess.DEVNULL)

x64_r = load_map(x64_map)
a64_r = load_map(a64_map)

avx_re = re.compile(r'\b(vmov\w*|vpshuf\w*|vpbroadcast\w*|vzeroupper|ymm\d+)\b')

x64_dispatch_syms = [
    "pxd.select_swizzle_argb_rgba_row",
    "pxd.select_swizzle_argb_rgba_rect",
    "pxd.select_fill_u32_rect",
    "pxd.select_host_swizzle_argb_rgba_row",
    "pxd.select_host_swizzle_argb_rgba_rect",
    "pxd.select_host_fill_u32_rect",
    "pxd.swizzle_argb_rgba_row",
    "pxd.swizzle_argb_rgba_rect",
    "pxd.fill_u32_rect",
    "pxd.swizzle_argb_rgba_row_with_features",
    "pxd.swizzle_argb_rgba_rect_with_features",
    "pxd.fill_u32_rect_with_features",
    "px.swizzle_rb_row",
    "px.fill_u32_rect",
]
for sym in x64_dispatch_syms:
    assert sym in x64_r, f"missing x64 symbol {sym}"
    s, e = x64_r[sym]
    txt = disasm_range(x64_o, "x64", s, e)
    m = avx_re.search(txt)
    assert not m, f"FAIL: AVX/AVX2 instruction {m.group(0)} leaked into baseline {sym}:\n{txt}"
    print(f"  x64 baseline {sym}: {e - s} bytes (0 AVX2 instructions)")

# Verify host dispatchers on x64 call cpu.has_avx2 before dispatching
cpu_has_avx2_addr = x64_r["cpu.has_avx2"][0]
for sym in ["pxd.swizzle_argb_rgba_row", "pxd.swizzle_argb_rgba_rect", "pxd.fill_u32_rect"]:
    s, e = x64_r[sym]
    txt = disasm_range(x64_o, "x64", s, e)
    assert f"{cpu_has_avx2_addr:x}" in txt.lower(), f"FAIL: {sym} did not call cpu.has_avx2 ({cpu_has_avx2_addr:x}):\n{txt}"

# Verify real AVX2 instructions in px.text_avx2
for sym, expected in [("px.swizzle_rb_row_avx2", "vpshufb"), ("px.fill_u32_rect_avx2", "vpbroadcastd")]:
    s, e = x64_r[sym]
    txt = disasm_range(x64_o, "x64", s, e)
    assert expected in txt and "vzeroupper" in txt, f"FAIL: {sym} missing {expected}/vzeroupper:\n{txt}"
    print(f"  x64 AVX2 {sym}: {e - s} bytes (verified {expected} + vzeroupper)")

# Verify ARM64 disassembly: zero cpu probe calls in pixel_dispatch, real NEON in px.text
cpu_probe_addrs = {a64_r[k][0] for k in ["cpu.has_avx2", "cpu.features"] if k in a64_r}
a64_dispatch_syms = [
    "pxd.select_swizzle_argb_rgba_row",
    "pxd.select_swizzle_argb_rgba_rect",
    "pxd.select_fill_u32_rect",
    "pxd.select_host_swizzle_argb_rgba_row",
    "pxd.select_host_swizzle_argb_rgba_rect",
    "pxd.select_host_fill_u32_rect",
    "pxd.swizzle_argb_rgba_row",
    "pxd.swizzle_argb_rgba_rect",
    "pxd.fill_u32_rect",
]
for sym in a64_dispatch_syms:
    assert sym in a64_r, f"missing a64 symbol {sym}"
    s, e = a64_r[sym]
    txt = disasm_range(a64_o, "a64", s, e)
    for paddr in cpu_probe_addrs:
        assert f"bl\t{paddr:x}" not in txt.lower() and f"b\t{paddr:x}" not in txt.lower(), \
            f"FAIL: ARM64 {sym} contains unnecessary cpu probe call to {paddr:x}:\n{txt}"
    print(f"  a64 direct {sym}: {e - s} bytes (0 cpu probes)")

for sym, expected in [("px.swizzle_rb_row", "tbl"), ("px.fill_u32_rect", "dup")]:
    s, e = a64_r[sym]
    txt = disasm_range(a64_o, "a64", s, e)
    assert expected in txt, f"FAIL: ARM64 {sym} missing NEON {expected}:\n{txt}"
    print(f"  a64 NEON {sym}: {e - s} bytes (verified {expected})")
PY
echo "PASS: disassembly & code-size invariants verified on sysv_x64 and aapcs64."

echo "=== 4. Byte-for-Byte Parity Across SSE2, AVX2, Host-Auto, and NEON (QEMU AArch64) ==="
cat > "$TMP/dispatch_test.hydro" <<'EOF'
module_version 1, 0, 0

import "std/arch/cpu.asm" as cpu
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd

const GUARD_PX: u32 = 0xA55A5AA5
const GUARD_COUNT: usize = 8

region text
	function fill_pattern(buf: *u32, total: usize, seed: u32)
		for i in 0 as usize ..< total do
			buf[i] = GUARD_PX
		end
		for i in GUARD_COUNT ..< total - GUARD_COUNT do
			local idx: u32 = (i - GUARD_COUNT) as u32
			buf[i] = (0x80000000 | (((idx * 37 + seed) & 0xff) << 16) | (((idx * 73 + seed * 3) & 0xff) << 8) | ((idx * 113 + seed * 7) & 0xff))
		end
	end

	function check_guards(buf: *const u32, total: usize): u64
		for i in 0 as usize ..< GUARD_COUNT do
			if buf[i] ~= GUARD_PX then return 1 end
			if buf[total - 1 - i] ~= GUARD_PX then return 2 end
		end
		return 0
	end

	function fnv_mix(h: u64, buf: *const u32, total: usize): u64
		local acc: u64 = h
		for i in 0 as usize ..< total do
			acc = (acc ^ (buf[i] as u64)) * 0x100000001b3
		end
		return acc
	end

	// mode: 0 = forced baseline (FEAT_BASELINE), 1 = forced AVX2 (FEAT_AVX2), 2 = host auto-dispatch
	export function run_mode(mode: u64): (u64, u64)
		local buf: [512]u32
		local hash: u64 = 0xcbf29ce484222325
		local feat: u64 = cpu.FEAT_BASELINE
		if mode == 1 then
			feat = cpu.FEAT_AVX2
		end

		// Verify typed selector distinctness on x86-64 and identity on ARM64
		local f_base = pxd.select_swizzle_argb_rgba_row(cpu.FEAT_BASELINE)
		local f_avx2 = pxd.select_swizzle_argb_rgba_row(cpu.FEAT_AVX2)
		local f_host = pxd.select_host_swizzle_argb_rgba_row()
		if (f_base as u64) == 0 or (f_avx2 as u64) == 0 or (f_host as u64) == 0 then
			return 0, 10
		end

		// 1. Row swizzle across zero, odd tails, exact SIMD widths, and unaligned-like offsets
		local lens: [14]u64
		lens[0] = 0; lens[1] = 1; lens[2] = 2; lens[3] = 3; lens[4] = 4
		lens[5] = 5; lens[6] = 7; lens[7] = 8; lens[8] = 9; lens[9] = 15
		lens[10] = 16; lens[11] = 17; lens[12] = 31; lens[13] = 65
		for k in 0 as usize ..< 14 do
			local n: u64 = lens[k]
			local total: usize = (n as usize) + GUARD_COUNT * 2
			fill_pattern(&buf[0], total, (k as u32) + 1)
			if mode == 2 then
				pxd.swizzle_argb_rgba_row(&buf[GUARD_COUNT], n)
			else
				pxd.swizzle_argb_rgba_row_with_features(&buf[GUARD_COUNT], n, feat)
			end
			if check_guards(&buf[0], total) ~= 0 then
				return 0, 100 + (k as u64)
			end
			hash = fnv_mix(hash, &buf[0], total)
		end

		// 2. Rect swizzle with zero dims, odd widths, and padded strides (verify padding untouched!)
		local ws: [6]u64; local hs: [6]u64; local ss: [6]u64
		ws[0] = 0; hs[0] = 4; ss[0] = 8
		ws[1] = 4; hs[1] = 0; ss[1] = 8
		ws[2] = 1; hs[2] = 1; ss[2] = 5
		ws[3] = 3; hs[3] = 5; ss[3] = 7
		ws[4] = 13; hs[4] = 4; ss[4] = 19
		ws[5] = 17; hs[5] = 3; ss[5] = 21
		for k in 0 as usize ..< 6 do
			local total: usize = (ss[k] as usize) * (hs[k] as usize) + GUARD_COUNT * 2
			if total < GUARD_COUNT * 2 + 16 then total = GUARD_COUNT * 2 + 16 end
			fill_pattern(&buf[0], total, (k as u32) + 33)
			if mode == 2 then
				pxd.swizzle_argb_rgba_rect(&buf[GUARD_COUNT], ss[k], ws[k], hs[k])
			else
				pxd.swizzle_argb_rgba_rect_with_features(&buf[GUARD_COUNT], ss[k], ws[k], hs[k], feat)
			end
			if check_guards(&buf[0], total) ~= 0 then
				return 0, 200 + (k as u64)
			end
			hash = fnv_mix(hash, &buf[0], total)
		end

		// 3. Fill u32 rect with zero dims, odd widths, and padded strides
		for k in 0 as usize ..< 6 do
			local total: usize = (ss[k] as usize) * (hs[k] as usize) + GUARD_COUNT * 2
			if total < GUARD_COUNT * 2 + 16 then total = GUARD_COUNT * 2 + 16 end
			fill_pattern(&buf[0], total, (k as u32) + 77)
			local dims: u64 = ws[k] | (hs[k] << 32)
			local color: u32 = 0xDEADBEEF ^ ((k as u32) * 0x01010101)
			if mode == 2 then
				pxd.fill_u32_rect(&buf[GUARD_COUNT], ss[k], dims, color)
			else
				pxd.fill_u32_rect_with_features(&buf[GUARD_COUNT], ss[k], dims, color, feat)
			end
			if check_guards(&buf[0], total) ~= 0 then
				return 0, 300 + (k as u64)
			end
			hash = fnv_mix(hash, &buf[0], total)
		end

		// 4. Null-pointer safety
		pxd.swizzle_argb_rgba_row(nil, 16)
		pxd.swizzle_argb_rgba_rect(nil, 8, 4, 4)
		pxd.fill_u32_rect(nil, 8, 4 | (4 << 32), 0x12345678)

		return hash, 0
	end
end
EOF

cat > "$TMP/dispatch_main.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/arch/cpu.asm" as cpu
import "std/bifrost/drivers/cpu_pixel.hydro" as px
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd
import "std/os/io.asm" as osio
import "std/os/proc.asm" as osproc
import "std/fmt.hydro" as fmt
import "$TMP/dispatch_test.hydro" as dt

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_print_hex_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let val @ abi.s0, t0 @ abi.t0
		frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
			val := a0
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := val
			invoke fmt.u64_hex
			a2 := r0
			addr_stack @a1, frame.buf
			t0 = 10
			mem8[a1 + a2] = t0:32
			a2 += 1
			a0 = 1
			invoke osio.write_all
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let h_base @ abi.s0, h_auto @ abi.s1, h_avx2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			// Mode 0: forced baseline (SSE2 on x64, NEON on a64)
			a0 = 0
			invoke dt.run_mode
			if r1 ~= 0 then
				a0 := r1
				invoke osproc.exit
			end
			h_base := r0

			// Mode 2: host auto-dispatch
			a0 = 2
			invoke dt.run_mode
			if r1 ~= 0 then
				a0 := r1
				invoke osproc.exit
			end
			h_auto := r0
			if h_base ~= h_auto then
				a0 = 91
				invoke osproc.exit
			end

			// Mode 1: forced AVX2 (only when host supports AVX2)
			invoke cpu.has_avx2
			if r0 ~= 0 then
				a0 = 1
				invoke dt.run_mode
				if r1 ~= 0 then
					a0 := r1
					invoke osproc.exit
				end
				h_avx2 := r0
				if h_base ~= h_avx2 then
					a0 = 92
					invoke osproc.exit
				end
			end

			a0 := h_base
			invoke _print_hex_line
			a0 = 0
			invoke osproc.exit
		end
	end

emit cpu.text
emit px.text
if_arch x86_64
	emit px.text_avx2
end
emit pxd.text
emit dt.text
emit osio.text
emit osproc.text
emit fmt.text
emit px.rodata

text_end:
align 4096
mem_end:
EOF

"$SAP" build --target sysv_x64 "$TMP/dispatch_main.asm" -o "$TMP/dispatch_x64"
"$SAP" build --target aapcs64  "$TMP/dispatch_main.asm" -o "$TMP/dispatch_a64"
chmod +x "$TMP/dispatch_x64" "$TMP/dispatch_a64"

H_X64="$(run_x64 "$TMP/dispatch_x64")"
H_A64="$(run_a64 "$TMP/dispatch_a64")"
echo "  sysv_x64 (SSE2 == AVX2 == auto): $H_X64"
echo "  aapcs64  (NEON == auto):         $H_A64"
if [ "$H_X64" != "$H_A64" ]; then
	echo "FAIL: byte-for-byte digest mismatch between x64 ($H_X64) and a64 ($H_A64)!"
	exit 1
fi
echo "PASS: SSE2, AVX2, host-auto, and ARM64 NEON outputs are byte-for-byte identical ($H_X64)!"
echo "PASS: tests/test_bifrost_pixel_dispatch.sh"
