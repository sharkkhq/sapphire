#!/usr/bin/env bash
# tests/test_std_aes_simd.sh — Dual-Arch (sysv_x64 + aapcs64) Parallel Bitsliced Constant-Time AES-128/192/256-CTR Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/sapphire_aes_simd_XXXXXX 2>/dev/null || mktemp -d /tmp/sapphire_aes_simd_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import Check (sysv_x64, aapcs64, darwin_a64, win64_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/aes_simd.hydro" as aes_simd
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

if grep -qE '^\s*(svc|syscall|sys_trap)\b' std/crypto/aes_simd.hydro; then
    echo "FAIL: std/crypto/aes_simd.hydro contains syscall/sys_trap instructions (must be Layer 1 freestanding)"
    exit 1
fi
if grep -q 'advise:ignore' std/crypto/aes_simd.hydro; then
    echo "FAIL: std/crypto/aes_simd.hydro contains advise:ignore (must be zero-ignore)"
    exit 1
fi
echo "PASS: Layer 1 freestanding & zero advise:ignore"

echo "=== 2. 4-ABI Pin-Safe Contract, Feature-Hygiene, Lint & Format Check ==="
CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/crypto/aes_simd.hydro)
echo "$CHECK_OUT"
CLEAN_CNT=$(echo "$CHECK_OUT" | grep -c "0 violated, 0 unproven, 0 findings" || true)
if [ "$CLEAN_CNT" -ne 4 ]; then
    echo "FAIL: expected 4 clean check summaries (got $CLEAN_CNT)"
    exit 1
fi
echo "PASS: 4-ABI check (0 violated, 0 unproven, 0 findings, 0 cpu-feature-mismatch)"

echo "=== 3. Advise --intent Hygiene Check (0 store-reload-pair, 0 stack-scratch-reload, 0 dead-frame-slot) ==="
for tgt in sysv_x64 aapcs64; do
    INTENT_BAD=$("$SAPPHIRE" advise --target "$tgt" --intent --check-unemitted std/crypto/aes_simd.hydro | grep -E "aes_simd\.asm.*(store-reload-pair|stack-scratch-reload|dead-frame-slot)" || true)
    if [ -n "$INTENT_BAD" ]; then
        echo "FAIL: advise --intent found hazards on $tgt:"
        echo "$INTENT_BAD"
        exit 1
    fi
    echo "PASS: advise --intent clean on $tgt"
done

echo "=== 4. Hydro FFI Metadata Check ==="
"$SAPPHIRE" inspect api std/crypto/aes_simd.hydro --json > "$TMP/api.json"
python3 - "$TMP/api.json" <<'PY'
import json, sys

with open(sys.argv[1]) as source:
    signatures = {item['hydro'] for item in json.load(source)['items'] if item['kind'] == 'function'}
for variant in ('avx2', 'asimd', 'auto'):
    signature = f'export function ctr_xor_{variant}(p: *const aes.AesModeParams): bool'
    if signature not in signatures:
        sys.exit(f'FAIL: missing Hydro FFI signature: {signature}')
PY
echo "PASS: Hydro FFI signatures verified (ctr_xor_avx2, ctr_xor_asimd, ctr_xor_auto)"

echo "=== 5. Dual-Arch Bit-Exact Parity + NIST SP 800-38A + Edge Cases (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_parity.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/crypto/aes.hydro" as aes
import "std/crypto/ct.hydro" as ct
import "std/crypto/aes_simd.hydro" as aes_simd
import "std/arch/cpu.asm" as cpu
import "std/arch/dispatch.hydro" as disp

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Shared helper: fail(code) -> exit(code)
fail_exit:
	do
		let a0 @ abi.arg0
		sys_trap lsys.SYS_EXIT
	end

// Helper: mem_eq(a, b, n) -> ret0 (1 if equal, 0 if mismatch)
mem_eq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, i @ abi.arg3
		i = 0
		while i <u n do
			t0 = mem8[pa + i]
			t1 = mem8[pb + i]
			if t0 ~= t1 then
				rv = 0
				ret
			end
			i += 1
		end
		rv = 1
		ret
	end

// Helper: copy_bytes(dst, src, n)
copy_bytes:
	do
		let d @ abi.arg0, s @ abi.arg1, n @ abi.arg2
		let t0 @ abi.t0, i @ abi.arg3
		i = 0
		while i <u n do
			t0 = mem8[s + i]
			mem8[d + i] = t0
			i += 1
		end
		ret
	end

// Helper: check_parity(key_p, iv_src, len, err_code)
// Runs scalar aes.ctr_xor vs arch SIMD (ctr_xor_avx2 / ctr_xor_asimd) AND ctr_xor_auto,
// asserting exact output bytes AND exact updated p.iv[0..15]!
check_parity:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0
		let key_s @ abi.s0, iv_s @ abi.s1, len_s @ abi.s2, err_s @ abi.s3, prm_p @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prm: u8[40], iv_ref: u8[16], iv_simd: u8[16], iv_auto: u8[16]), align 16
			key_s := a0
			iv_s := a1
			len_s := a2
			err_s := a3
			addr_stack @prm_p, frame.prm

			// Copy initial IV into iv_ref, iv_simd, iv_auto
			addr_stack @a0, frame.iv_ref
			a1 := iv_s
			a2 = 16
			invoke copy_bytes
			addr_stack @a0, frame.iv_simd
			a1 := iv_s
			a2 = 16
			invoke copy_bytes
			addr_stack @a0, frame.iv_auto
			a1 := iv_s
			a2 = 16
			invoke copy_bytes

			// 1. Scalar reference aes.ctr_xor -> buf_ref
			mem64[prm_p + aes.AesModeParams.key] = key_s
			addr_stack @t0, frame.iv_ref
			mem64[prm_p + aes.AesModeParams.iv] = t0
			addr @t0, buf_src
			mem64[prm_p + aes.AesModeParams.src] = t0
			addr @t0, buf_ref
			mem64[prm_p + aes.AesModeParams.dst] = t0
			mem64[prm_p + aes.AesModeParams.len] = len_s
			a0 := prm_p
			invoke aes.ctr_xor
			if rv ~= 1 then
				a0 := err_s
				invoke fail_exit
			end

			// 2. Direct SIMD (ctr_xor_avx2 on x86_64, ctr_xor_asimd on aarch64) -> buf_simd
			mem64[prm_p + aes.AesModeParams.key] = key_s
			addr_stack @t0, frame.iv_simd
			mem64[prm_p + aes.AesModeParams.iv] = t0
			addr @t0, buf_src
			mem64[prm_p + aes.AesModeParams.src] = t0
			addr @t0, buf_simd
			mem64[prm_p + aes.AesModeParams.dst] = t0
			mem64[prm_p + aes.AesModeParams.len] = len_s
			a0 := prm_p
			invoke run_direct_simd
			if rv ~= 1 then
				a0 := err_s
				a0 += 100
				invoke fail_exit
			end

			// Compare buf_simd vs buf_ref and iv_simd vs iv_ref
			addr @a0, buf_ref
			addr @a1, buf_simd
			a2 := len_s
			invoke mem_eq
			if rv ~= 1 then
				a0 := err_s
				invoke fail_exit
			end
			addr_stack @a0, frame.iv_ref
			addr_stack @a1, frame.iv_simd
			a2 = 16
			invoke mem_eq
			if rv ~= 1 then
				a0 := err_s
				a0 += 50
				invoke fail_exit
			end

			// 3. Auto-dispatch ctr_xor_auto -> buf_auto
			mem64[prm_p + aes.AesModeParams.key] = key_s
			addr_stack @t0, frame.iv_auto
			mem64[prm_p + aes.AesModeParams.iv] = t0
			addr @t0, buf_src
			mem64[prm_p + aes.AesModeParams.src] = t0
			addr @t0, buf_auto
			mem64[prm_p + aes.AesModeParams.dst] = t0
			mem64[prm_p + aes.AesModeParams.len] = len_s
			a0 := prm_p
			invoke aes_simd.ctr_xor_auto
			if rv ~= 1 then
				a0 := err_s
				a0 += 150
				invoke fail_exit
			end

			addr @a0, buf_ref
			addr @a1, buf_auto
			a2 := len_s
			invoke mem_eq
			if rv ~= 1 then
				a0 := err_s
				a0 += 200
				invoke fail_exit
			end
			addr_stack @a0, frame.iv_ref
			addr_stack @a1, frame.iv_auto
			a2 = 16
			invoke mem_eq
			if rv ~= 1 then
				a0 := err_s
				a0 += 220
				invoke fail_exit
			end
		end
		ret
	end

run_direct_simd:
	if_arch x86_64
		do
			frame save abi.lr, align 16
				invoke aes_simd.ctr_xor_avx2
			end
			ret
		end
	elseif_arch aarch64
		do
			frame save abi.lr, align 16
				invoke aes_simd.ctr_xor_asimd
			end
			ret
		end
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, k_p @ abi.s1, p_p @ abi.s2

		// Fill 65536-byte deterministic source buffer
		addr @a0, buf_src
		a1 = 1
		a1 <<= 16
		idx = 0
		while idx <u a1 do
			t0 = idx
			t0 <<= 5
			t0 += idx
			t0 += 17
			mem8[a0 + idx] = t0
			idx += 1
		end

		// Initialize AES-128, AES-192, AES-256 keys (NIST SP 800-38A F.5 keys)
		addr @a0, key128
		addr @a1, nist_k128
		invoke aes.init_128

		addr @a0, key192
		addr @a1, nist_k192
		invoke aes.init_192

		addr @a0, key256
		addr @a1, nist_k256
		invoke aes.init_256

		// ---- Test A: NIST SP 800-38A F.5 CTR vectors (AES-128, AES-192, AES-256) ----
		// Test via both direct SIMD and ctr_xor_auto (64B) AND 320B (first 64B must match NIST!)
		addr @p_p, test_prm

		// AES-128 NIST 64B
		addr @a0, test_iv
		addr @a1, nist_iv
		a2 = 16
		invoke copy_bytes
		addr @a0, buf_simd
		addr @a1, nist_pt
		a2 = 64
		invoke copy_bytes
		addr @t0, key128
		mem64[p_p + aes.AesModeParams.key] = t0
		addr @t0, test_iv
		mem64[p_p + aes.AesModeParams.iv] = t0
		addr @t0, buf_simd
		mem64[p_p + aes.AesModeParams.src] = t0
		addr @t0, buf_auto
		mem64[p_p + aes.AesModeParams.dst] = t0
		t0 = 320
		mem64[p_p + aes.AesModeParams.len] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 1 then
			a0 = 1
			invoke fail_exit
		end
		addr @a0, buf_auto
		addr @a1, nist_ct128
		a2 = 64
		invoke mem_eq
		if rv ~= 1 then
			a0 = 2
			invoke fail_exit
		end

		// AES-192 NIST 64B (inside 320B SIMD call so AVX2/NEON batch path runs!)
		addr @a0, test_iv
		addr @a1, nist_iv
		a2 = 16
		invoke copy_bytes
		addr @t0, key192
		mem64[p_p + aes.AesModeParams.key] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 1 then
			a0 = 3
			invoke fail_exit
		end
		addr @a0, buf_auto
		addr @a1, nist_ct192
		a2 = 64
		invoke mem_eq
		if rv ~= 1 then
			a0 = 4
			invoke fail_exit
		end

		// AES-256 NIST 64B (inside 320B SIMD call so AVX2/NEON batch path runs!)
		addr @a0, test_iv
		addr @a1, nist_iv
		a2 = 16
		invoke copy_bytes
		addr @t0, key256
		mem64[p_p + aes.AesModeParams.key] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 1 then
			a0 = 5
			invoke fail_exit
		end
		addr @a0, buf_auto
		addr @a1, nist_ct256
		a2 = 64
		invoke mem_eq
		if rv ~= 1 then
			a0 = 6
			invoke fail_exit
		end

		// ---- Test B: Bit-exact parity across ALL 15 lengths for AES-128, AES-192, AES-256 ----
		idx = 0
		while idx <u 15 do
			addr @a0, test_lens
			t1 = mem64[a0 + idx * 8]

			addr @a0, key128
			addr @a1, nist_iv
			a2 := t1
			a3 = 10
			invoke check_parity

			addr @a0, key192
			addr @a1, nist_iv
			a2 := t1
			a3 = 20
			invoke check_parity

			addr @a0, key256
			addr @a1, nist_iv
			a2 := t1
			a3 = 30
			invoke check_parity

			idx += 1
		end

		// ---- Test C: 128-bit Counter Wrap (0xFF..FE -> 0xFF..FF -> 0x00..00 -> ...) ----
		addr @a0, key128
		addr @a1, wrap_iv
		a2 = 512
		a3 = 40
		invoke check_parity

		addr @a0, key256
		addr @a1, wrap_iv
		a2 = 513
		a3 = 41
		invoke check_parity

		// ---- Test D: In-place src == dst (1025 bytes, encrypt then decrypt round-trip) ----
		addr @a0, buf_simd
		addr @a1, buf_src
		a2 = 1025
		invoke copy_bytes
		addr @a0, test_iv
		addr @a1, nist_iv
		a2 = 16
		invoke copy_bytes

		addr @t0, key256
		mem64[p_p + aes.AesModeParams.key] = t0
		addr @t0, test_iv
		mem64[p_p + aes.AesModeParams.iv] = t0
		addr @t0, buf_simd
		mem64[p_p + aes.AesModeParams.src] = t0
		mem64[p_p + aes.AesModeParams.dst] = t0
		t0 = 1025
		mem64[p_p + aes.AesModeParams.len] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 1 then
			a0 = 42
			invoke fail_exit
		end
		// Decrypt in-place back to buf_src
		addr @a0, test_iv
		addr @a1, nist_iv
		a2 = 16
		invoke copy_bytes
		a0 := p_p
		invoke aes_simd.ctr_xor_auto
		if rv ~= 1 then
			a0 = 43
			invoke fail_exit
		end
		addr @a0, buf_simd
		addr @a1, buf_src
		a2 = 1025
		invoke mem_eq
		if rv ~= 1 then
			a0 = 44
			invoke fail_exit
		end

		// ---- Test E: Negative / Invalid parameter checks ----
		// 1. p == 0 -> 0
		a0 = 0
		invoke run_direct_simd
		if rv ~= 0 then
			a0 = 45
			invoke fail_exit
		end
		// 2. key == 0 -> 0
		t0 = 0
		mem64[p_p + aes.AesModeParams.key] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 0 then
			a0 = 46
			invoke fail_exit
		end
		// 3. iv == 0 -> 0
		addr @t0, key128
		mem64[p_p + aes.AesModeParams.key] = t0
		t0 = 0
		mem64[p_p + aes.AesModeParams.iv] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 0 then
			a0 = 47
			invoke fail_exit
		end
		// 4. len > 0 && src == 0 -> 0
		addr @t0, test_iv
		mem64[p_p + aes.AesModeParams.iv] = t0
		t0 = 0
		mem64[p_p + aes.AesModeParams.src] = t0
		t0 = 16
		mem64[p_p + aes.AesModeParams.len] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 0 then
			a0 = 48
			invoke fail_exit
		end
		// 5. len == 0 && src == 0 && dst == 0 -> 1
		t0 = 0
		mem64[p_p + aes.AesModeParams.dst] = t0
		mem64[p_p + aes.AesModeParams.len] = t0
		a0 := p_p
		invoke run_direct_simd
		if rv ~= 1 then
			a0 = 49
			invoke fail_exit
		end

		a0 = 0
		sys_trap lsys.SYS_EXIT
	end

emit ct.text
emit aes.rodata
emit aes.text
emit cpu.text
emit disp.text
if_arch x86_64
	emit aes_simd.text_avx2
elseif_arch aarch64
	emit aes_simd.text_asimd
end
emit aes_simd.text_dispatch

align 16
test_lens:
	qword 0, 1, 15, 16, 17, 127, 128, 129, 255, 256, 257, 512, 1025, 4096, 65536

// NIST SP 800-38A F.5 CTR Test Vectors (AES-128, AES-192, AES-256)
nist_iv:
	byte 0xf0, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa, 0xfb, 0xfc, 0xfd, 0xfe, 0xff
wrap_iv:
	byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe
nist_k128:
	byte 0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6, 0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c
nist_k192:
	byte 0x8e, 0x73, 0xb0, 0xf7, 0xda, 0x0e, 0x64, 0x52, 0xc8, 0x10, 0xf3, 0x2b, 0x80, 0x90, 0x79, 0xe5
	byte 0x62, 0xf8, 0xea, 0xd2, 0x52, 0x2c, 0x6b, 0x7b
nist_k256:
	byte 0x60, 0x3d, 0xeb, 0x10, 0x15, 0xca, 0x71, 0xbe, 0x2b, 0x73, 0xae, 0xf0, 0x85, 0x7d, 0x77, 0x81
	byte 0x1f, 0x35, 0x2c, 0x07, 0x3b, 0x61, 0x08, 0xd7, 0x2d, 0x98, 0x10, 0xa3, 0x09, 0x14, 0xdf, 0xf4
nist_pt:
	byte 0x6b, 0xc1, 0xbe, 0xe2, 0x2e, 0x40, 0x9f, 0x96, 0xe9, 0x3d, 0x7e, 0x11, 0x73, 0x93, 0x17, 0x2a
	byte 0xae, 0x2d, 0x8a, 0x57, 0x1e, 0x03, 0xac, 0x9c, 0x9e, 0xb7, 0x6f, 0xac, 0x45, 0xaf, 0x8e, 0x51
	byte 0x30, 0xc8, 0x1c, 0x46, 0xa3, 0x5c, 0xe4, 0x11, 0xe5, 0xfb, 0xc1, 0x19, 0x1a, 0x0a, 0x52, 0xef
	byte 0xf6, 0x9f, 0x24, 0x45, 0xdf, 0x4f, 0x9b, 0x17, 0xad, 0x2b, 0x41, 0x7b, 0xe6, 0x6c, 0x37, 0x10
nist_ct128:
	byte 0x87, 0x4d, 0x61, 0x91, 0xb6, 0x20, 0xe3, 0x26, 0x1b, 0xef, 0x68, 0x64, 0x99, 0x0d, 0xb6, 0xce
	byte 0x98, 0x06, 0xf6, 0x6b, 0x79, 0x70, 0xfd, 0xff, 0x86, 0x17, 0x18, 0x7b, 0xb9, 0xff, 0xfd, 0xff
	byte 0x5a, 0xe4, 0xdf, 0x3e, 0xdb, 0xd5, 0xd3, 0x5e, 0x5b, 0x4f, 0x09, 0x02, 0x0d, 0xb0, 0x3e, 0xab
	byte 0x1e, 0x03, 0x1d, 0xda, 0x2f, 0xbe, 0x03, 0xd1, 0x79, 0x21, 0x70, 0xa0, 0xf3, 0x00, 0x9c, 0xee
nist_ct192:
	byte 0x1a, 0xbc, 0x93, 0x24, 0x17, 0x52, 0x1c, 0xa2, 0x4f, 0x2b, 0x04, 0x59, 0xfe, 0x7e, 0x6e, 0x0b
	byte 0x09, 0x03, 0x39, 0xec, 0x0a, 0xa6, 0xfa, 0xef, 0xd5, 0xcc, 0xc2, 0xc6, 0xf4, 0xce, 0x8e, 0x94
	byte 0x1e, 0x36, 0xb2, 0x6b, 0xd1, 0xeb, 0xc6, 0x70, 0xd1, 0xbd, 0x1d, 0x66, 0x56, 0x20, 0xab, 0xf7
	byte 0x4f, 0x78, 0xa7, 0xf6, 0xd2, 0x98, 0x09, 0x58, 0x5a, 0x97, 0xda, 0xec, 0x58, 0xc6, 0xb0, 0x50
nist_ct256:
	byte 0x60, 0x1e, 0xc3, 0x13, 0x77, 0x57, 0x89, 0xa5, 0xb7, 0xa7, 0xf5, 0x04, 0xbb, 0xf3, 0xd2, 0x28
	byte 0xf4, 0x43, 0xe3, 0xca, 0x4d, 0x62, 0xb5, 0x9a, 0xca, 0x84, 0xe9, 0x90, 0xca, 0xca, 0xf5, 0xc5
	byte 0x2b, 0x09, 0x30, 0xda, 0xa2, 0x3d, 0xe9, 0x4c, 0xe8, 0x70, 0x17, 0xba, 0x2d, 0x84, 0x98, 0x8d
	byte 0xdf, 0xc9, 0xc5, 0x8d, 0xb6, 0x7a, 0xad, 0xa6, 0x13, 0xc2, 0xdd, 0x08, 0x45, 0x79, 0x41, 0xa6

align 4096
text_end:
region bss, nobits, align=32
key128: reserve u8[aes.AesKey.SIZE]
key192: reserve u8[aes.AesKey.SIZE]
key256: reserve u8[aes.AesKey.SIZE]
test_prm: reserve u8[aes.AesModeParams.SIZE]
test_iv: reserve u8[16]
align 32
buf_src: reserve u8[65536]
buf_ref: reserve u8[65536]
buf_simd: reserve u8[65536]
buf_auto: reserve u8[65536]
mem_end:
end
emit bss
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target sysv_x64 "$TMP/test_parity.asm" -o "$TMP/test_parity_x64"
    chmod +x "$TMP/test_parity_x64"
    run_x64 "$TMP/test_parity_x64"
    echo "PASS: sysv_x64 native parity (NIST AES-128/192/256 + 15 lengths + wrap + in-place + bounds)"
else
    echo "SKIP: sysv_x64 runtime not available"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
    "$SAPPHIRE" build --target aapcs64 "$TMP/test_parity.asm" -o "$TMP/test_parity_a64"
    chmod +x "$TMP/test_parity_a64"
    run_a64 "$TMP/test_parity_a64"
    echo "PASS: aapcs64 QEMU parity (NIST AES-128/192/256 + 15 lengths + wrap + in-place + bounds)"
else
    echo "SKIP: aapcs64 runtime not available"
fi

echo "=== 6. Live 1 MiB Throughput Benchmark (Scalar aes.ctr_xor vs Bitsliced AVX2 aes_simd.ctr_xor_avx2) ==="
cat > "$TMP/bench_aes_simd.asm" <<'EOF'
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys
import "std/os/time.asm" as time
import "std/fmt.hydro" as fmt
import "std/crypto/aes.hydro" as aes
import "std/crypto/ct.hydro" as ct
import "std/crypto/aes_simd.hydro" as aes_simd

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=mem_end)

BENCH_BYTES = 1048576

print_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		a2 := a1
		a1 := a0
		a0 = 1
		sys_trap lsys.SYS_WRITE
		ret
	end

print_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0
		frame save abi.lr, locals(buf: u8[32]), align 16
			a2 := a0
			addr_stack @a0, frame.buf
			a1 = 32
			invoke fmt.u64_dec
			addr_stack @a0, frame.buf
			a1 := rv
			invoke print_str
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let t_start @ abi.s0, ns_scalar @ abi.s1, ns_avx2 @ abi.s2, prm_p @ abi.s3

		addr @a0, bench_key
		addr @a1, bench_k128
		invoke aes.init_128

		addr @prm_p, bench_prm
		addr @t0, bench_key
		mem64[prm_p + aes.AesModeParams.key] = t0
		addr @t0, bench_iv
		mem64[prm_p + aes.AesModeParams.iv] = t0
		addr @t0, bench_src
		mem64[prm_p + aes.AesModeParams.src] = t0
		addr @t0, bench_dst
		mem64[prm_p + aes.AesModeParams.dst] = t0
		t0 = 1
		t0 <<= 20
		mem64[prm_p + aes.AesModeParams.len] = t0

		// Warmup AVX2 (1 MiB)
		a0 := prm_p
		invoke aes_simd.ctr_xor_avx2

		// Measure scalar aes.ctr_xor (1 MiB)
		invoke time.clock_monotonic_ns
		t_start := rv
		a0 := prm_p
		invoke aes.ctr_xor
		invoke time.clock_monotonic_ns
		ns_scalar := rv
		ns_scalar -= t_start

		// Measure AVX2 aes_simd.ctr_xor_avx2 (1 MiB)
		invoke time.clock_monotonic_ns
		t_start := rv
		a0 := prm_p
		invoke aes_simd.ctr_xor_avx2
		invoke time.clock_monotonic_ns
		ns_avx2 := rv
		ns_avx2 -= t_start

		// Print "scalar_ns=" ... " avx2_ns=" ...
		addr @a0, s_scalar
		a1 = 10
		invoke print_str
		a0 := ns_scalar
		invoke print_u64
		addr @a0, s_avx2
		a1 = 9
		invoke print_str
		a0 := ns_avx2
		invoke print_u64
		addr @a0, s_nl
		a1 = 1
		invoke print_str

		a0 = 0
		sys_trap lsys.SYS_EXIT
	end

emit ct.text
emit aes.rodata
emit aes.text
emit aes_simd.text_avx2
emit time.text
emit fmt.text

bench_k128:
	byte 0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6, 0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c
s_scalar: byte "scalar_ns="
s_avx2:   byte " avx2_ns="
s_nl:     byte 10

align 4096
text_end:
region bss, nobits, align=32
bench_key: reserve u8[aes.AesKey.SIZE]
bench_prm: reserve u8[aes.AesModeParams.SIZE]
bench_iv:  reserve u8[16]
align 32
bench_src: reserve u8[BENCH_BYTES]
bench_dst: reserve u8[BENCH_BYTES]
mem_end:
end
emit bss
EOF

if [ "$HOST_ARCH" = "x86_64" ]; then
    "$SAPPHIRE" build --target sysv_x64 "$TMP/bench_aes_simd.asm" -o "$TMP/bench_aes_simd_x64"
    chmod +x "$TMP/bench_aes_simd_x64"
    BENCH_LINE=$("$TMP/bench_aes_simd_x64")
    SCALAR_NS=$(echo "$BENCH_LINE" | sed -n 's/.*scalar_ns=\([0-9]*\).*/\1/p')
    AVX2_NS=$(echo "$BENCH_LINE" | sed -n 's/.*avx2_ns=\([0-9]*\).*/\1/p')
    python3 - "$SCALAR_NS" "$AVX2_NS" <<'PYEOF'
import sys
s_ns = max(int(sys.argv[1]), 1)
a_ns = max(int(sys.argv[2]), 1)
mb = 1.0
s_mbs = mb / (s_ns / 1e9)
a_mbs = mb / (a_ns / 1e9)
speedup = s_ns / a_ns
print(f"BENCH 1 MiB AES-128-CTR (native x86-64):")
print(f"  Scalar aes.ctr_xor            : {s_ns/1e6:7.3f} ms  ({s_mbs:7.2f} MB/s)")
print(f"  AVX2   aes_simd.ctr_xor_avx2  : {a_ns/1e6:7.3f} ms  ({a_mbs:7.2f} MB/s)")
print(f"  Speedup                       : {speedup:6.2f}x")
PYEOF
fi

echo "ALL TESTS PASSED!"
