#!/usr/bin/env bash
# tests/test_std_crypto_simd.sh — Dual-Arch (sysv_x64 AVX2 + aapcs64 ASIMD) SIMD ChaCha20
# Parity, Counter-Wrap, In-Place/Unaligned Safety, Static Proof & 1 MiB Throughput Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_crypto_simd_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_crypto_simd_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import Check (sysv_x64, aapcs64, darwin_a64, win64_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/chacha20_poly1305.hydro" as cc
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 win64_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

echo "=== 2. Zero advise:ignore & Direct 4-ABI --no-simd --pin-safe --lint --fmt Check ==="
if grep -q "advise:ignore" std/crypto/chacha20_poly1305.hydro; then
    echo "FAIL: std/crypto/chacha20_poly1305.hydro contains advise:ignore"
    exit 1
fi

OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/crypto/chacha20_poly1305.hydro)
echo "$OUT"
if echo "$OUT" | grep -qE "VIOLATED|UNPROVEN|cpu-feature-mismatch"; then
    echo "FAIL: static check found violation, unproven contract, or cpu-feature-mismatch"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c "0 violated, 0 unproven, 0 findings" || true)
if [ "$SUM_COUNT" -ne 4 ]; then
    echo "FAIL: expected 4 clean summaries across all 4 ABIs (got $SUM_COUNT)"
    exit 1
fi
echo "PASS: 4-ABI direct check clean (0 violated, 0 unproven, 0 findings, 0 cpu-feature-mismatch)"

echo "=== 3. Advise --intent Hygiene Check (0 store-reload-pair, 0 dead-frame-slot) ==="
for tgt in sysv_x64 aapcs64 darwin_a64 win64_x64; do
    IOUT=$("$SAPPHIRE" advise --target "$tgt" --check-unemitted --intent std/crypto/chacha20_poly1305.hydro || true)
    if echo "$IOUT" | grep -qE "store-reload-pair|dead-frame-slot"; then
        echo "FAIL: intent found store-reload-pair or dead-frame-slot on $tgt"
        echo "$IOUT" | grep -E "store-reload-pair|dead-frame-slot"
        exit 1
    fi
done
echo "PASS: 0 store-reload-pair, 0 dead-frame-slot across all 4 ABIs"

echo "=== 4. Full Emitted Dispatch Harness Contract Proof (sysv_x64, aapcs64, darwin_a64, win64_x64) ==="
cat > "$TMP/check_dispatch.asm" <<'EOF'
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp
import "std/crypto/chacha20_poly1305.hydro" as cc
emit cpu.text
emit disp.text
emit cc.text
if_arch x86_64
	emit cc.text_avx2
elseif_arch aarch64
	emit cc.text_asimd
end
emit cc.text_dispatch
EOF
DOUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --std-pin --pin-safe --lint "$TMP/check_dispatch.asm")
if echo "$DOUT" | grep -qE "VIOLATED|UNPROVEN|cpu-feature-mismatch"; then
    echo "$DOUT"
    echo "FAIL: emitted dispatch harness check failed"
    exit 1
fi
DSUM=$(echo "$DOUT" | grep -c "0 violated, 0 unproven, 0 findings" || true)
if [ "$DSUM" -ne 4 ]; then
    echo "$DOUT"
    echo "FAIL: expected 4 clean emitted harness summaries (got $DSUM)"
    exit 1
fi
echo "PASS: emitted dispatch harness 100% PROVEN with 0 findings on all 4 ABIs"

echo "=== 5. Dual-Arch Runtime Bit-Exact Parity (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_chacha20_simd_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp
import "std/crypto/chacha20_poly1305.hydro" as cc

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

contract exit_code
	inputs    abi.arg0
	clobbers  abi.syscall_clobbers
	noreturn
end

contract mem_eq
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract mem_copy
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg3, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract mem_fill_pattern
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract run_one_case
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

align 4
exit_code:
	do
		let code @ abi.arg0
		if_arch aarch64
			mov x8, linux.SYS_EXIT_GROUP
			svc 0
		elseif_arch x86
			mov eax, linux.SYS_EXIT_GROUP
			syscall
		end
	end

align 4
mem_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let i @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
		i = 0
		while i <u n do
			ba = mem8[pa + i]
			bb = mem8[pb + i]
			if ba ~= bb then
				rv = 0
				ret
			end
			i += 1
		end
		rv = 1
		ret
	end

align 4
mem_copy:
	do
		let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
		let i @ abi.arg3, b @ abi.t0
		i = 0
		while i <u n do
			b = mem8[src + i]
			mem8[dst + i] = b
			i += 1
		end
		ret
	end

align 4
mem_fill_pattern:
	do
		let dst @ abi.arg0, n @ abi.arg1
		let i @ abi.arg2, v @ abi.t0, t @ abi.t1
		i = 0
		while i <u n do
			v = i
			v <<= 7
			v += i
			t = i
			t >>= 8
			v += t
			v += 0x5A
			mem8[dst + i] = v
			i += 1
		end
		ret
	end

// run_one_case(len=arg0, ctr=arg1, src_off=arg2, dst_off=arg3) -> ret0 (1=pass, 0=fail)
// Tests:
//   1. Out-of-place: stream_xor vs stream_xor_simd vs stream_xor_auto (with sentinel guards!)
//   2. In-place (src == dst): stream_xor_simd and stream_xor_auto match reference
align 4
run_one_case:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let len_s @ abi.s0, ctr_s @ abi.s1, src_p @ abi.s2, dst_ref @ abi.s3, dst_simd @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sxp: cc.StreamXorParams, dst_off_s: u64), align 16
			len_s := a0
			ctr_s := a1
			mem64[stack + frame.dst_off_s] = a3

			addr @src_p, buf_src
			src_p += a2
			addr @dst_ref, buf_ref
			dst_ref += a3
			addr @dst_simd, buf_simd
			dst_simd += a3

			// Fill source pattern
			a0 := src_p
			a1 := len_s
			invoke mem_fill_pattern

			// Place sentinel bytes before/after dst_simd (offset 16..16+len_s)
			t0 = 0xA5
			t1 = dst_simd
			t1 -= 1
			mem8[t1] = t0
			mem8[dst_simd + len_s] = t0

			// 1. Scalar reference: stream_xor(src_p -> dst_ref)
			addr_stack @a0, frame.sxp
			addr @t0, test_key
			mem64[a0 + cc.StreamXorParams.key] = t0
			addr @t0, test_nonce
			mem64[a0 + cc.StreamXorParams.nonce] = t0
			mem64[a0 + cc.StreamXorParams.src] = src_p
			mem64[a0 + cc.StreamXorParams.dst] = dst_ref
			mem64[a0 + cc.StreamXorParams.len] = len_s
			mem32[a0 + cc.StreamXorParams.counter] = ctr_s:32
			t0 = 0
			mem32[a0 + cc.StreamXorParams.pad0] = t0:32
			invoke cc.stream_xor

			// 2. Direct SIMD: stream_xor_avx2 (x64) / stream_xor_asimd (a64)
			addr_stack @a0, frame.sxp
			mem64[a0 + cc.StreamXorParams.src] = src_p
			mem64[a0 + cc.StreamXorParams.dst] = dst_simd
			if_arch x86_64
				call cc.stream_xor_avx2
			elseif_arch aarch64
				bl cc.stream_xor_asimd
			end

			// Check sentinels untouched
			t1 = dst_simd
			t1 -= 1
			t0 = mem8[t1]
			if t0 ~= 0xA5 then
				rv = 0
				goto .case_ret
			end
			t0 = mem8[dst_simd + len_s]
			if t0 ~= 0xA5 then
				rv = 0
				goto .case_ret
			end

			// Compare dst_simd == dst_ref
			a0 := dst_simd
			a1 := dst_ref
			a2 := len_s
			invoke mem_eq
			if rv == 0 then
				goto .case_ret
			end

			// 3. Auto-dispatch out-of-place: stream_xor_auto(src_p -> dst_simd)
			addr_stack @a0, frame.sxp
			mem64[a0 + cc.StreamXorParams.src] = src_p
			mem64[a0 + cc.StreamXorParams.dst] = dst_simd
			invoke cc.stream_xor_auto

			a0 := dst_simd
			a1 := dst_ref
			a2 := len_s
			invoke mem_eq
			if rv == 0 then
				goto .case_ret
			end

			// 4. In-place (src == dst) direct SIMD
			a0 := dst_simd
			a1 := src_p
			a2 := len_s
			invoke mem_copy

			addr_stack @a0, frame.sxp
			mem64[a0 + cc.StreamXorParams.src] = dst_simd
			mem64[a0 + cc.StreamXorParams.dst] = dst_simd
			if_arch x86_64
				call cc.stream_xor_avx2
			elseif_arch aarch64
				bl cc.stream_xor_asimd
			end

			a0 := dst_simd
			a1 := dst_ref
			a2 := len_s
			invoke mem_eq
			if rv == 0 then
				goto .case_ret
			end

			// 5. In-place (src == dst) stream_xor_auto
			a0 := dst_simd
			a1 := src_p
			a2 := len_s
			invoke mem_copy

			addr_stack @a0, frame.sxp
			mem64[a0 + cc.StreamXorParams.src] = dst_simd
			mem64[a0 + cc.StreamXorParams.dst] = dst_simd
			invoke cc.stream_xor_auto

			a0 := dst_simd
			a1 := dst_ref
			a2 := len_s
			invoke mem_eq
			if rv == 0 then
				goto .case_ret
			end

			rv = 1
		.case_ret:
		end
		ret
	end

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let idx @ abi.s0, cidx @ abi.s1, tbl_l @ abi.s2, tbl_c @ abi.s3, len_v @ abi.s4
		addr @tbl_l, test_lens
		addr @tbl_c, test_ctrs

		// Test all 15 lengths x 4 counters (0, 1, 42, 0xFFFFFFFD) with aligned & unaligned offsets
		cidx = 0
		while cidx <u 4 do
			idx = 0
			while idx <u 15 do
				t0 = idx
				t0 <<= 3
				len_v = mem64[tbl_l + t0]

				t0 = cidx
				t0 <<= 2
				a1 = mem32[tbl_c + t0]
				a0 := len_v
				a2 = 16
				a3 = 16
				invoke run_one_case
				if rv == 0 then
					a0 = 10
					a0 += idx
					invoke exit_code
				end

				// Unaligned src (+17) and dst (+19)
				t0 = cidx
				t0 <<= 2
				a1 = mem32[tbl_c + t0]
				a0 := len_v
				a2 = 17
				a3 = 19
				invoke run_one_case
				if rv == 0 then
					a0 = 40
					a0 += idx
					invoke exit_code
				end

				// Unaligned src (+23) and dst (+29)
				t0 = cidx
				t0 <<= 2
				a1 = mem32[tbl_c + t0]
				a0 := len_v
				a2 = 23
				a3 = 29
				invoke run_one_case
				if rv == 0 then
					a0 = 70
					a0 += idx
					invoke exit_code
				end

				idx += 1
			end
			cidx += 1
		end

		a0 = 0
		invoke exit_code
	end

emit cpu.text
emit disp.text
emit cc.text
if_arch x86_64
	emit cc.text_avx2
elseif_arch aarch64
	emit cc.text_asimd
end
emit cc.text_dispatch

align 8
test_key:
	byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
	byte 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
	byte 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17
	byte 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f

test_nonce:
	byte 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x4a
	byte 0x00, 0x00, 0x00, 0x00

align 8
test_lens:
	qword 0, 1, 15, 63, 64, 65, 255, 256, 257, 511, 512, 513, 1024, 4099, 65536

align 4
test_ctrs:
	dword 0, 1, 42, 0xFFFFFFFD

align 4096
text_end:

rw_start:
file_end:
buf_src  = rw_start
buf_ref  = rw_start + 65600
buf_simd = rw_start + 131200
mem_end  = rw_start + 196800
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_chacha20_simd_rt.asm" -o "$TMP/parity_x64"
chmod +x "$TMP/parity_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_x64 "$TMP/parity_x64"
    echo "PASS: sysv_x64 native parity (15 lengths x 4 counters incl 0xFFFFFFFD x aligned/unaligned x out-of-place/in-place)"
else
    echo "SKIP: sysv_x64 execution unavailable"
fi

"$SAPPHIRE" build --target aapcs64 "$TMP/test_chacha20_simd_rt.asm" -o "$TMP/parity_a64"
chmod +x "$TMP/parity_a64"
if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "$A64_QEMU" ]; then
    run_a64 "$TMP/parity_a64"
    echo "PASS: aapcs64 QEMU parity (15 lengths x 4 counters incl 0xFFFFFFFD x aligned/unaligned x out-of-place/in-place)"
else
    echo "SKIP: aapcs64 execution unavailable"
fi

echo "=== 6. Live 1 MiB Throughput Benchmark (Scalar vs AVX2 vs Auto on sysv_x64) ==="
cat > "$TMP/bench_chacha20_simd.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp
import "std/crypto/chacha20_poly1305.hydro" as cc

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

BENCH_SIZE = 1048576
SCALAR_ITERS = 32
AVX2_ITERS = 512

// clock_monotonic_ns() -> rax (u64 ns)
clock_ns:
	sub rsp, 24
	mov eax, 228          // SYS_clock_gettime (x86-64)
	mov edi, 1            // CLOCK_MONOTONIC
	mov rsi, rsp
	syscall
	mov rax, qword [rsp]
	imul rax, rax, 1000000000
	add rax, qword [rsp + 8]
	add rsp, 24
	ret

// write_u64_line(rdi = value)
write_u64_line:
	sub rsp, 40
	lea rsi, [rsp + 32]
	mov byte [rsi], 10    // '\n'
	mov rax, rdi
	mov rcx, 10
.dig_lp:
	xor edx, edx
	div rcx
	add dl, 48
	dec rsi
	mov byte [rsi], dl
	test rax, rax
	jnz .dig_lp
	lea rdx, [rsp + 33]
	sub rdx, rsi
	mov eax, 1            // SYS_write
	mov edi, 1            // stdout
	syscall
	add rsp, 40
	ret

_start:
	sub rsp, 64

	// Setup StreamXorParams at [rsp]
	lea rax, [rel bench_key]
	mov qword [rsp + cc.StreamXorParams.key], rax
	lea rax, [rel bench_nonce]
	mov qword [rsp + cc.StreamXorParams.nonce], rax
	lea rax, [rel bench_src]
	mov qword [rsp + cc.StreamXorParams.src], rax
	lea rax, [rel bench_dst]
	mov qword [rsp + cc.StreamXorParams.dst], rax
	mov rax, BENCH_SIZE
	mov qword [rsp + cc.StreamXorParams.len], rax
	mov dword [rsp + cc.StreamXorParams.counter], 1
	mov dword [rsp + cc.StreamXorParams.pad0], 0

	// Warmup
	mov rdi, rsp
	call cc.stream_xor_avx2

	// 1. Scalar benchmark (SCALAR_ITERS x 1 MiB)
	call clock_ns
	mov r12, rax
	mov r13, SCALAR_ITERS
.sc_lp:
	mov rdi, rsp
	call cc.stream_xor
	dec r13
	jnz .sc_lp
	call clock_ns
	sub rax, r12
	mov rdi, rax
	call write_u64_line

	// 2. AVX2 benchmark (AVX2_ITERS x 1 MiB)
	call clock_ns
	mov r12, rax
	mov r13, AVX2_ITERS
.avx_lp:
	mov rdi, rsp
	call cc.stream_xor_avx2
	dec r13
	jnz .avx_lp
	call clock_ns
	sub rax, r12
	mov rdi, rax
	call write_u64_line

	// 3. Auto-dispatch benchmark (AVX2_ITERS x 1 MiB)
	call clock_ns
	mov r12, rax
	mov r13, AVX2_ITERS
.auto_lp:
	mov rdi, rsp
	call cc.stream_xor_auto
	dec r13
	jnz .auto_lp
	call clock_ns
	sub rax, r12
	mov rdi, rax
	call write_u64_line

	mov eax, 231          // SYS_exit_group
	xor edi, edi
	syscall

emit cpu.text
emit disp.text
emit cc.text
emit cc.text_avx2
emit cc.text_dispatch

align 8
bench_key:
	byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
	byte 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
	byte 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17
	byte 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f

bench_nonce:
	byte 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x4a
	byte 0x00, 0x00, 0x00, 0x00

align 4096
text_end:

rw_start:
file_end:
bench_src = rw_start
bench_dst = rw_start + 1048576
mem_end   = rw_start + 2097152
EOF

if [ "$HOST_ARCH" = "x86_64" ] && grep -m1 flags /proc/cpuinfo | grep -qw avx2; then
    "$SAPPHIRE" build --target sysv_x64 "$TMP/bench_chacha20_simd.asm" -o "$TMP/bench_x64"
    chmod +x "$TMP/bench_x64"
    TIMES=$("$TMP/bench_x64")
    python3 - "$TIMES" <<'PYEOF'
import sys
lines = [int(x) for x in sys.argv[1].strip().splitlines()]
sc_ns, avx_ns, auto_ns = lines[0], lines[1], lines[2]
sc_mbs = (32 * 1048576) / (sc_ns / 1e9) / 1e6
avx_mbs = (512 * 1048576) / (avx_ns / 1e9) / 1e6
auto_mbs = (512 * 1048576) / (auto_ns / 1e9) / 1e6
print(f"  Scalar (stream_xor):       {sc_mbs:8.1f} MB/s ({sc_mbs/1000:.2f} GB/s)  [32 MiB in {sc_ns/1e6:.2f} ms]")
print(f"  AVX2   (stream_xor_avx2):  {avx_mbs:8.1f} MB/s ({avx_mbs/1000:.2f} GB/s)  [512 MiB in {avx_ns/1e6:.2f} ms]  ({avx_mbs/sc_mbs:.1f}x speedup)")
print(f"  Auto   (stream_xor_auto):  {auto_mbs:8.1f} MB/s ({auto_mbs/1000:.2f} GB/s)  [512 MiB in {auto_ns/1e6:.2f} ms]  ({auto_mbs/sc_mbs:.1f}x speedup)")
PYEOF
else
    echo "SKIP: native x86_64 AVX2 host required for live throughput benchmark"
fi

echo "ALL TESTS PASSED: tests/test_std_crypto_simd.sh"
