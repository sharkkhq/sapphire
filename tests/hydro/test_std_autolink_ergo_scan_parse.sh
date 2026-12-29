#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

# 1. Direct sapphire check link-plan verification for #349 and #347 on both targets
for target in sysv_x64 aapcs64; do
	for pair in \
		'std/scan.hydro find_byte' \
		'std/parse.hydro scan_f64' \
		'std/scene/mex.hydro mex_lattice_decode_pos' \
		'std/scene/mex_filter.hydro mex_filter_decode' \
		'std/storage/sidx.hydro sidx_validate' \
		'std/image/tex.hydro decode_mip' \
		'std/image/tex_codec.hydro decode_bc1'; do
		set -- $pair
		printf 'import "%s" as m\nlink m.%s as image\nemit image.text\nemit image.rodata\n' "$1" "$2" \
			| "$root/sapphire" check -t "$target" /dev/stdin >"$tmp/check.log" 2>&1 \
			|| { cat "$tmp/check.log" >&2; fail "check $target $1:$2"; }
		grep -Fq '0 violated, 0 unproven' "$tmp/check.log" \
			|| { cat "$tmp/check.log" >&2; fail "unexpected check summary for $target $1:$2"; }
	done
done

# 2. #349: Generated Hydro host exercising scan.find_byte and parse.scan_f64_bits
cat >"$tmp/scan_parse_app.hydro" <<'HYDRO'
import "std/scan.hydro" as scan
import "std/parse.hydro" as prs

region text
	export function app_main(argc: u64, argv: **const u8, envp: **const u8): i64
		local hay: *const u8 = "hello-world"
		local pos, found = scan.find_byte(hay, 11, 45)
		if not found or pos ~= 5 then return 1 end
		local _, miss = scan.find_byte(hay, 11, 90)
		if miss then return 2 end

		local cur: *const u8 = "42.5"
		local stop = ((cur as u64) + 4) as *const u8
		local next_p, bits = prs.scan_f64_bits(cur, stop)
		if (next_p as u64) ~= (stop as u64) then return 3 end
		// IEEE-754 f64 bits for 42.5 = 0x4045400000000000
		if bits ~= 0x4045400000000000 then return 4 end

		local bcur: *const u8 = "xyz"
		local bstop = ((bcur as u64) + 3) as *const u8
		local bnext, _ = prs.scan_f64_bits(bcur, bstop)
		if (bnext as u64) ~= 0 then return 5 end
		return 0
	end
end
HYDRO

# 3. #347: Generated Hydro host linking geometry (MEX), index (SIDX), and texture (TEX/TEX_CODEC)
#    without any manual ergo.pack_deps bundle; exercises valid decode + malformed input.
cat >"$tmp/ergo_decode_app.hydro" <<'HYDRO'
import "std/scene/mex_filter.hydro" as mflt
import "std/storage/sidx.hydro" as sidx
import "std/image/tex.hydro" as tex
import "std/image/tex_codec.hydro" as tcodec

region text
	export function app_main(argc: u64, argv: **const u8, envp: **const u8): i64
		// Solid pure-red BC1 4x4 block: c0 = 0xF800 (LE: 0x00, 0xF8), c1 = 0x0000, all indices = 0
		local bc1: [8]u8
		bc1[0] = 0x00
		bc1[1] = 0xf8
		bc1[2] = 0x00
		bc1[3] = 0x00
		bc1[4] = 0x00
		bc1[5] = 0x00
		bc1[6] = 0x00
		bc1[7] = 0x00
		local rgba: [64]u8
		local rc = tcodec.decode_bc1(&bc1[0], 8, 4, 4, &rgba[0], 64)
		if rc ~= 0 then return 1 end
		if rgba[0] ~= 255 or rgba[1] ~= 0 or rgba[2] ~= 0 or rgba[3] ~= 255 then return 2 end

		// Malformed BC1 input (truncated block)
		local rc_bad_bc1 = tcodec.decode_bc1(&bc1[0], 4, 4, 4, &rgba[0], 64)
		if rc_bad_bc1 >= 0 then return 3 end

		// Valid MEX filter decode (stream_kind 0 = raw copy, 4 bytes)
		local flt_in: [4]u8
		flt_in[0] = 10
		flt_in[1] = 20
		flt_in[2] = 5
		flt_in[3] = 3
		local flt_out: [4]u8
		local out_len, rc_flt = mflt.mex_filter_decode(0, &flt_in[0], 4, &flt_out[0], 4)
		if rc_flt ~= 0 or out_len ~= 4 then return 4 end
		if flt_out[0] ~= 10 or flt_out[1] ~= 20 or flt_out[2] ~= 5 or flt_out[3] ~= 3 then return 5 end

		// Malformed TEX1 header
		local bad: [8]u8
		bad[0] = 0xde
		bad[1] = 0xad
		bad[2] = 0xbe
		bad[3] = 0xef
		bad[4] = 0
		bad[5] = 0
		bad[6] = 0
		bad[7] = 0
		local thdr: tex.TexHeader
		local rc_tex = tex.open_header(&bad[0], 8, &thdr)
		if rc_tex >= 0 then return 6 end

		// Malformed SIDX buffer
		local idx: sidx.SidxIndex
		local scratch: [64]u8
		local rc_sidx = sidx.sidx_validate(&bad[0], 8, &idx, &scratch[0], 64)
		if rc_sidx >= 0 then return 7 end

		return 0
	end
end
HYDRO

for target in sysv_x64 aapcs64; do
	runner=()
	case $(uname -m):$target in
		x86_64:aapcs64) runner=(qemu-aarch64) ;;
		aarch64:sysv_x64) runner=(qemu-x86_64) ;;
	esac

	# Build & run #349 host
	"$root/hydro" build "$tmp/scan_parse_app.hydro" --entry app_main -t "$target" \
		--out-dir "$tmp/sp_$target" --link-report "$tmp/sp_$target.report" --prune \
		-o "$tmp/sp_$target.bin"
	"${runner[@]}" "$tmp/sp_$target.bin" || fail "#349 $target runtime failed (rc=$?)"
	# Unrelated AVX2 / SSE4.1 regions must remain optional (omitted when unused)
	if grep -Eq 'scan\.(text_avx2|text_sse41)' "$tmp/sp_$target.report"; then
		cat "$tmp/sp_$target.report" >&2
		fail "#349 $target emitted unrelated scan region"
	fi

	# Build & run #347 host
	"$root/hydro" build "$tmp/ergo_decode_app.hydro" --entry app_main -t "$target" \
		--out-dir "$tmp/ergo_$target" --link-report "$tmp/ergo_$target.report" --prune \
		-o "$tmp/ergo_$target.bin"
	"${runner[@]}" "$tmp/ergo_$target.bin" || fail "#347 $target runtime failed (rc=$?)"
	# Unused encoders must be omitted
	if grep -Eq '(mflt|sidx|tex|tcodec|mex)\.encode' "$tmp/ergo_$target.report"; then
		cat "$tmp/ergo_$target.report" >&2
		fail "#347 $target emitted unused encoder region"
	fi

	# Explicit placement check (#349): explicit emit alongside scan/parse without duplicate emission
	cat >"$tmp/explicit_$target.asm" <<'ASM'
import "std/scan.hydro" as s
import "std/parse.hydro" as p
region text
_start:
	emit s.text_simd
	emit p.text_fp
end
region rodata
	emit s.rodata
end
ASM
	"$root/sapphire" check -t "$target" "$tmp/explicit_$target.asm" >"$tmp/exp_$target.log" 2>&1 \
		|| { cat "$tmp/exp_$target.log" >&2; fail "#349 explicit emit failed on $target"; }

	# Explicit ergo.pack_deps bundle still works without duplicate emission (#347)
	cat >"$tmp/bundle_$target.asm" <<'ASM'
import "std/mem.hydro" as mem
import "std/bifrost/ergo.asm" as ergo
region text
	emit mem.text
	emit ergo.pack_deps
end
ASM
	"$root/sapphire" build -t "$target" --emit obj -o "$tmp/bundle_$target.o" "$tmp/bundle_$target.asm" >"$tmp/bun_$target.log" 2>&1 \
		|| { cat "$tmp/bun_$target.log" >&2; fail "#347 explicit ergo.pack_deps failed on $target"; }
done

echo "PASS #347 #349: automatic linking for scan/parse and Ergo decoders (sysv_x64, aapcs64)"
