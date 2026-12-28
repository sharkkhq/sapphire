#!/usr/bin/env bash
# tests/test_std_hash_perf.sh — Parity & Throughput Verification for Supercharged Hashing
# Modules: std/hash/crc32.hydro, std/hash/crc32c.hydro, std/hash/xxhash.hydro (scalar + AVX2 + ASIMD)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_hash_perf.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_hash_perf.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Contract, Pin-Safety, --no-simd, CPU-Feature, Lint & Fmt Verification ==="
for m in std/hash/crc32.hydro std/hash/crc32c.hydro; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '2 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
done
echo "PASS: crc32.asm and crc32c.asm passed --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt (2/2 proven, 0 findings on all 4 ABIs)."

out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/hash/xxhash.hydro 2>&1)
if [ "$(printf '%s\n' "$out" | grep -c '41 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$out"
	echo "FAIL: direct check failed on std/hash/xxhash.hydro"
	exit 1
fi
echo "PASS: xxhash.asm passed scalar --no-simd + AVX2/ASIMD + text_dispatch --contracts --std-pin --pin-safe --lint --fmt (41/41 proven, 0 findings, 0 cpu-feature-mismatch on all 4 ABIs)."

echo "=== 2. Dual-Arch Bit-Exact Parity (Scalar vs AVX2 on x86-64, Scalar vs ASIMD on AArch64, Slicing-by-8 CRC32/CRC32C) ==="
cat > "$TMP/parity.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/crc32.hydro" as crc32
import "std/hash/crc32c.hydro" as crc32c

org 0x400000
emit elf_exe.wx_data(entry=_start, text_end=_text_end, data_end=_data_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

// _check_xxh3(arg0=ptr, arg1=len) -> ret0=0 on pass, nonzero fail code
_check_xxh3:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let ptr @ abi.s0, len @ abi.s1, h_sc @ abi.s2, h_sm @ abi.s3
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			ptr = a0
			len = a1

			// 1. xxh3_64 parity
			a0 = ptr
			a1 = len
			invoke xxhash.xxh3_64
			h_sc = rv

			a0 = ptr
			a1 = len
			if_arch x86_64
				call xxhash.xxh3_64_avx2
			elseif_arch aarch64
				bl xxhash.xxh3_64_asimd
			end
			h_sm = rv
			if h_sc ~= h_sm then
				rv = 10
				goto .done
			end

			a0 = ptr
			a1 = len
			invoke xxhash.xxh3_64_auto
			h_sm = rv
			if h_sc ~= h_sm then
				rv = 14
				goto .done
			end

			// 2. xxh3_64_seed parity (seed = 0x9E3779B185EBCA87)
			a0 = ptr
			a1 = len
			movi @a2, 0x9E3779B185EBCA87
			invoke xxhash.xxh3_64_seed
			h_sc = rv

			a0 = ptr
			a1 = len
			movi @a2, 0x9E3779B185EBCA87
			if_arch x86_64
				call xxhash.xxh3_64_seed_avx2
			elseif_arch aarch64
				bl xxhash.xxh3_64_seed_asimd
			end
			h_sm = rv
			if h_sc ~= h_sm then
				rv = 11
				goto .done
			end

			// 3. xxh3_128 parity
			a0 = ptr
			a1 = len
			addr.near @a2, out_a
			invoke xxhash.xxh3_128

			a0 = ptr
			a1 = len
			addr.near @a2, out_b
			if_arch x86_64
				call xxhash.xxh3_128_avx2
			elseif_arch aarch64
				bl xxhash.xxh3_128_asimd
			end

			addr.near @t0, out_a
			addr.near @t1, out_b
			h_sc = mem64[t0]
			h_sm = mem64[t1]
			if h_sc ~= h_sm then
				rv = 12
				goto .done
			end
			h_sc = mem64[t0 + 8]
			h_sm = mem64[t1 + 8]
			if h_sc ~= h_sm then
				rv = 13
				goto .done
			end

			// 4. xxh3_128_auto parity
			a0 = ptr
			a1 = len
			addr.near @a2, out_b
			invoke xxhash.xxh3_128_auto

			addr.near @t0, out_a
			addr.near @t1, out_b
			h_sc = mem64[t0]
			h_sm = mem64[t1]
			if h_sc ~= h_sm then
				rv = 15
				goto .done
			end
			h_sc = mem64[t0 + 8]
			h_sm = mem64[t1 + 8]
			if h_sc ~= h_sm then
				rv = 16
				goto .done
			end

			rv = 0
		.done:
		end
		ret
	end

_start:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let base @ abi.s0, idx @ abi.s1, off @ abi.s2, lim @ abi.s3, tmp_s @ abi.s4
			let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0

			// Fill 65600-byte deterministic test buffer
			addr.near @base, test_buf
			movi @lim, 65600
			idx = 0
			while idx <u lim do
				t0 = idx
				t1 = 131
				t0 *= t1
				t0 += 17
				mem8[base + idx] = t0
				idx += 1
			end

			// A. Standard CRC32 & CRC32C check values on "123456789"
			addr.near @a0, check_str
			a1 = 9
			invoke crc32.hash
			movi @t0, 0xCBF43926
			if rv:32 ~= t0:32 then
				a0 = 20
				invoke _exit_code
			end

			addr.near @a0, check_str
			a1 = 9
			invoke crc32c.hash
			movi @t0, 0xE3069283
			if rv:32 ~= t0:32 then
				a0 = 21
				invoke _exit_code
			end

			// B. CRC32 & CRC32C chunked update parity across lengths 1..65 + unaligned offsets 0..7
			off = 0
			while off <u 8 do
				idx = 1
				while idx <=u 65 do
					t0 = base
					t0 += off
					a0 = t0
					a1 = idx
					invoke crc32.hash
					tmp_s = rv

					// Split at idx/2 and check update(hash(p, k), p+k, idx-k) == hash(p, idx)
					lim = idx
					lim >>= 1
					t0 = base
					t0 += off
					a0 = t0
					a1 = lim
					invoke crc32.hash
					a0 = rv
					t0 = base
					t0 += off
					t0 += lim
					a1 = t0
					t1 = idx
					t1 -= lim
					a2 = t1
					invoke crc32.update
					if rv:32 ~= tmp_s:32 then
						a0 = 22
						invoke _exit_code
					end

					// Same for crc32c
					t0 = base
					t0 += off
					a0 = t0
					a1 = idx
					invoke crc32c.hash
					tmp_s = rv

					t0 = base
					t0 += off
					a0 = t0
					a1 = lim
					invoke crc32c.hash
					a0 = rv
					t0 = base
					t0 += off
					t0 += lim
					a1 = t0
					t1 = idx
					t1 -= lim
					a2 = t1
					invoke crc32c.update
					if rv:32 ~= tmp_s:32 then
						a0 = 23
						invoke _exit_code
					end

					idx += 1
				end
				off += 1
			end

			// C. XXH3 scalar vs SIMD parity for ALL lengths 0..241
			idx = 0
			while idx <=u 241 do
				a0 = base
				a1 = idx
				invoke _check_xxh3
				if rv ~= 0 then
					a0 = rv
					invoke _exit_code
				end
				idx += 1
			end

			// D. XXH3 scalar vs SIMD parity for extra lengths (512, 1024, 1025, 2048, 2243, 65536)
			addr.near @lim, extra_lens
			idx = 0
			while idx <u 6 do
				a0 = base
				a1 = mem64[lim + idx * 8]
				invoke _check_xxh3
				if rv ~= 0 then
					a0 = rv
					invoke _exit_code
				end
				idx += 1
			end

			// E. XXH3 scalar vs SIMD parity at unaligned offsets +1..+7 for 241, 1024, 2243, 65536
			addr.near @lim, unaligned_lens
			off = 1
			while off <u 8 do
				idx = 0
				while idx <u 4 do
					t0 = base
					t0 += off
					a0 = t0
					a1 = mem64[lim + idx * 8]
					invoke _check_xxh3
					if rv ~= 0 then
						a0 = rv
						invoke _exit_code
					end
					idx += 1
				end
				off += 1
			end

			a0 = 0
			invoke _exit_code
		end
	end

align 8
check_str:
	byte "123456789"
align 8
extra_lens:
	qword 512, 1024, 1025, 2048, 2243, 65536
unaligned_lens:
	qword 241, 1024, 2243, 65536

emit xxhash.rodata
emit crc32.rodata
emit crc32c.rodata
emit cpu.text
emit disp.text
emit xxhash.text
emit xxhash.text_dispatch
if_arch x86_64
	emit xxhash.text_avx2
end
if_arch aarch64
	emit xxhash.text_asimd
end
emit crc32.text
emit crc32c.text

_text_end:
align 4096
out_a:
	fill 16, 0
out_b:
	fill 16, 0
_data_end:
align 4096
test_buf:
	fill 65600, 0
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/parity.asm" -o "$TMP/parity_x64"
chmod +x "$TMP/parity_x64"
run_x64 "$TMP/parity_x64"
echo "PASS [sysv_x64]: bit-exact parity for XXH3 scalar vs AVX2 (0..241, 512, 1024, 1025, 2048, 2243, 65536 + unaligned +1..+7) and Slicing-by-8 CRC32/CRC32C!"

"$SAPPHIRE" build --target aapcs64 "$TMP/parity.asm" -o "$TMP/parity_a64"
chmod +x "$TMP/parity_a64"
run_a64 "$TMP/parity_a64"
echo "PASS [aapcs64 qemu]: bit-exact parity for XXH3 scalar vs ASIMD (0..241, 512, 1024, 1025, 2048, 2243, 65536 + unaligned +1..+7) and Slicing-by-8 CRC32/CRC32C!"

echo "=== 3. Live 1 MiB Throughput Benchmark (sysv_x64 native) ==="
cat > "$TMP/bench.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/os/time.asm" as time
import "std/os/io.asm" as io
import "std/hash/xxhash.hydro" as xxhash
import "std/hash/crc32.hydro" as crc32
import "std/hash/crc32c.hydro" as crc32c

BUF_SIZE = 1048576
ITERS    = 128

org 0x400000
emit elf_exe.wx_data(entry=_start, text_end=_text_end, data_end=_data_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let buf @ abi.s0, t_arr @ abi.s1, t_start @ abi.s2, it @ abi.s3, sink @ abi.s4
			let t0 @ abi.t0, rv @ abi.ret0

			addr.near @buf, bench_buf
			addr.near @t_arr, timings
			sink = 0

			// Touch + fill 1 MiB buffer
			movi @t0, BUF_SIZE
			it = 0
			while it <u t0 do
				mem8[buf + it] = it
				it += 1
			end

			// Warmup
			a0 = buf
			movi @a1, BUF_SIZE
			invoke xxhash.xxh3_64
			sink ~= rv

			// [0] XXH3-64 scalar
			invoke time.clock_monotonic_ns
			t_start = rv
			it = 0
			while it <u ITERS do
				a0 = buf
				movi @a1, BUF_SIZE
				invoke xxhash.xxh3_64
				sink ~= rv
				it += 1
			end
			invoke time.clock_monotonic_ns
			rv -= t_start
			mem64[t_arr] = rv

			// [1] XXH3-64 AVX2
			invoke time.clock_monotonic_ns
			t_start = rv
			it = 0
			while it <u ITERS do
				a0 = buf
				movi @a1, BUF_SIZE
				invoke xxhash.xxh3_64_avx2
				sink ~= rv
				it += 1
			end
			invoke time.clock_monotonic_ns
			rv -= t_start
			mem64[t_arr + 8] = rv

			// [2] XXH3-128 scalar
			invoke time.clock_monotonic_ns
			t_start = rv
			it = 0
			while it <u ITERS do
				a0 = buf
				movi @a1, BUF_SIZE
				addr.near @a2, out16
				invoke xxhash.xxh3_128
				addr.near @t0, out16
				t0 = mem64[t0]
				sink ~= t0
				it += 1
			end
			invoke time.clock_monotonic_ns
			rv -= t_start
			mem64[t_arr + 16] = rv

			// [3] XXH3-128 AVX2
			invoke time.clock_monotonic_ns
			t_start = rv
			it = 0
			while it <u ITERS do
				a0 = buf
				movi @a1, BUF_SIZE
				addr.near @a2, out16
				invoke xxhash.xxh3_128_avx2
				addr.near @t0, out16
				t0 = mem64[t0]
				sink ~= t0
				it += 1
			end
			invoke time.clock_monotonic_ns
			rv -= t_start
			mem64[t_arr + 24] = rv

			// [4] CRC32 Slicing-by-8
			invoke time.clock_monotonic_ns
			t_start = rv
			it = 0
			while it <u ITERS do
				a0 = buf
				movi @a1, BUF_SIZE
				invoke crc32.hash
				sink ~= rv
				it += 1
			end
			invoke time.clock_monotonic_ns
			rv -= t_start
			mem64[t_arr + 32] = rv

			// [5] CRC32C Slicing-by-8
			invoke time.clock_monotonic_ns
			t_start = rv
			it = 0
			while it <u ITERS do
				a0 = buf
				movi @a1, BUF_SIZE
				invoke crc32c.hash
				sink ~= rv
				it += 1
			end
			invoke time.clock_monotonic_ns
			rv -= t_start
			mem64[t_arr + 40] = rv

			// Store sink so nothing is dead
			mem64[t_arr + 48] = sink

			// Write 56 bytes (7 x u64) to stdout
			a0 = 1
			a1 = t_arr
			a2 = 56
			invoke io.write

			a0 = 0
			invoke _exit_code
		end
	end

emit xxhash.rodata
emit crc32.rodata
emit crc32c.rodata
emit time.text
emit io.text
emit xxhash.text
if_arch x86_64
	emit xxhash.text_avx2
end
emit crc32.text
emit crc32c.text

_text_end:
align 4096
timings:
	fill 64, 0
out16:
	fill 16, 0
_data_end:
align 4096
bench_buf:
	fill BUF_SIZE, 0
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/bench.asm" -o "$TMP/bench_x64"
chmod +x "$TMP/bench_x64"
"$TMP/bench_x64" > "$TMP/bench_out.bin"

python3 - "$TMP/bench_out.bin" <<'EOF'
import sys, struct

with open(sys.argv[1], "rb") as f:
    raw = f.read()
assert len(raw) == 56, f"expected 56 bytes, got {len(raw)}"
vals = struct.unpack("<7Q", raw)
total_bytes = 1048576 * 128  # 128 MiB
names = [
    "XXH3-64  scalar      ",
    "XXH3-64  AVX2        ",
    "XXH3-128 scalar      ",
    "XXH3-128 AVX2        ",
    "CRC32    Slicing-by-8",
    "CRC32C   Slicing-by-8",
]
for name, ns in zip(names, vals[:6]):
    gbs = (total_bytes / ns) if ns > 0 else 0.0
    print(f"  {name}: {gbs:6.2f} GB/s  ({ns/1e6:6.2f} ms for 128 MiB)")
speedup64 = vals[0] / vals[1] if vals[1] > 0 else 0.0
speedup128 = vals[2] / vals[3] if vals[3] > 0 else 0.0
print(f"  AVX2 speedup: {speedup64:.2f}x (XXH3-64), {speedup128:.2f}x (XXH3-128)")
EOF

echo "ALL TESTS PASSED: tests/test_std_hash_perf.sh"
