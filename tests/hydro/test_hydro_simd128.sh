#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source tests/test_common.sh
ky=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/hydro-simd128.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/lanes.hydro" <<'EOF'
const assert(sizeof(i16x8) == 16)
const assert(sizeof(u16x8) == 16)
const assert(sizeof(i64x2) == 16)
const assert(sizeof(f64x2) == 16)
const assert(alignof(i16x8) == 16)
const assert(alignof(u16x8) == 16)
const assert(alignof(i64x2) == 16)
const assert(alignof(f64x2) == 16)

region text
	noinline function halves(src: *const i16x8, dst: *i16x8)
		local a = (src[0] + i16x8(2) - i16x8(1)) * i16x8(3)
		dst[1] = max(min(a, i16x8(5)), i16x8(-5))
		dst[2] = ((a & i16x8(7)) | i16x8(8)) ^ i16x8(3)
		dst[3] = src[0] == i16x8(-1)
	end

	noinline function unsigned_halves(src: *const u16x8, dst: *u16x8)
		local b = (src[0] - u16x8(1) + u16x8(2)) * u16x8(3)
		dst[1] = min(b, u16x8(32768))
		dst[2] = max(b, u16x8(32768))
		dst[3] = ((b ^ u16x8(3)) & u16x8(7)) | u16x8(8)
		dst[4] = b == u16x8(0)
	end

	noinline function adjust(v: i64x2): i64x2
		return v + i64x2(4294967296) - i64x2(1, 2)
	end

	noinline function wide(src: *const i64x2, dst: *i64x2)
		local a = adjust(src[0])
		dst[1] = ((a & i64x2(-1)) | i64x2(8)) ^ i64x2(2)
		dst[2] = src[0] == i64x2(1, 2)
		dst[3] = src[0] == i64x2(4294967297, 3)
	end

	noinline function doubles(src: *const f64x2, dst: *f64x2)
		local a = (src[0] + f64x2(1.5) - f64x2(0.5)) * f64x2(3.0, 4.0) / f64x2(2.0)
		dst[1] = min(a, f64x2(6.0))
		dst[2] = max(a, f64x2(0.0))
	end

	export function main(): i64
		local h: [40]i16
		for i in 0 ..< 8 do h[i] = (i as i16) - 4 end
		halves(&h as *const i16x8, &h as *i16x8)
		for i in 0 ..< 8 do
			local a = (h[i] + 1) * 3
			local c = a
			if c > 5 then c = 5 end
			if c < -5 then c = -5 end
			if h[i + 8] ~= c then return 1 end
			if h[i + 16] ~= (((a & 7) | 8) ^ 3) then return 2 end
			local mask: i16 = 0
			if i == 3 then mask = -1 end
			if h[i + 24] ~= mask then return 3 end
		end
		local u = &h as *u16
		unsigned_halves(&h as *const u16x8, &h as *u16x8)
		for i in 0 ..< 8 do
			local b = ((u[i] as u32 + 1) * 3) as u16
			if b > 32768 then
				if u[i + 8] ~= 32768 or u[i + 16] ~= b then return 4 end
			else
				if u[i + 8] ~= b or u[i + 16] ~= 32768 then return 5 end
			end
			if u[i + 24] ~= (((b ^ 3) & 7) | 8) then return 6 end
			local mask: u16 = 0
			if b == 0 then mask = 65535 end
			if u[i + 32] ~= mask then return 7 end
		end
		local q: [8]i64
		local qp = &q as *i64x2
		qp[0] = i64x2(4294967297, 2)
		wide(&q as *const i64x2, qp)
		if q[2] ~= 8589934602 or q[3] ~= 4294967306 then return 8 end
		if q[4] ~= 0 or q[5] ~= -1 or q[6] ~= -1 or q[7] ~= 0 then return 9 end
		local d: [6]f64
		local dp = &d as *f64x2
		dp[0] = f64x2(-3.0, 3.0)
		doubles(&d as *const f64x2, dp)
		if d[2] ~= -3.0 or d[3] ~= 6.0 or d[4] ~= 0.0 or d[5] ~= 8.0 then return 10 end
		local bytes: [16]u8
		local bp = &bytes as *u8x16
		bp[0] = min(u8x16(255), u8x16(128)) + max(u8x16(1), u8x16(129)) - u8x16(2)
		for i in 0 ..< 16 do if bytes[i] ~= 255 then return 11 end end
		local words: [4]i32
		local wp = &words as *i32x4
		wp[0] = (((i32x4(5) & i32x4(7)) | i32x4(8)) ^ i32x4(3)) == i32x4(14, 13, 14, 15)
		if words[0] ~= -1 or words[1] ~= 0 or words[2] ~= -1 or words[3] ~= 0 then return 12 end
		local up = &words as *u32x4
		up[0] = (((u32x4(5) & u32x4(7)) | u32x4(8)) ^ u32x4(3)) == u32x4(13, 14, 15, 14)
		if words[0] ~= 0 or words[1] ~= -1 or words[2] ~= 0 or words[3] ~= -1 then return 13 end
		local fp = &words as *f32x4
		fp[0] = f32x4(1.0)
		if words[3] ~= 1065353216 then return 14 end
		return 0
	end
end
EOF

for target in aapcs64 sysv_x64; do
	"$ky" build -t "$target" tools/hydro/hydro.asm -o "$tmp/hydro-$target"
	chmod +x "$tmp/hydro-$target"
done
run_a64 "$tmp/hydro-aapcs64" compile --reproducible "$tmp/lanes.hydro" -o "$tmp/generated.asm"
run_x64 "$tmp/hydro-sysv_x64" compile --reproducible "$tmp/lanes.hydro" -o "$tmp/x64.asm"
cmp "$tmp/generated.asm" "$tmp/x64.asm"
"$ky" check --check-unemitted --contracts --failures-only -t aapcs64,sysv_x64 "$tmp/generated.asm"
for expr in 'i16x8(1, 2)' 'i64x2(1) * i64x2(2)' 'min(i64x2(1), i64x2(2))' \
	'u16x8(1) / u16x8(2)' 'f64x2(1.0) & f64x2(2.0)' 'i16x8(1) == u16x8(1)'; do
	if echo "region text function bad() local v = $expr end end" | run_a64 "$tmp/hydro-aapcs64" check - >"$tmp/error" 2>&1; then
		echo "unexpectedly accepted: $expr" >&2
		exit 1
	fi
	grep -q 'error:' "$tmp/error"
done

for mode in generated.asm lanes.hydro; do
	cat > "$tmp/main.asm" <<EOF
import "std/host_exe.asm" as host
import "$mode" as lanes
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=lanes.main)
emit lanes.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
	for target in aapcs64 sysv_x64; do
		echo "SIMD128: $mode $target"
		"$ky" build --no-cache --no-legacy-hydro-text -t "$target" -I "$tmp" "$tmp/main.asm" -o "$tmp/run"
		chmod +x "$tmp/run"
		if [[ $target == aapcs64 ]]; then run_a64 "$tmp/run"; else run_x64 "$tmp/run"; fi
	done
done
