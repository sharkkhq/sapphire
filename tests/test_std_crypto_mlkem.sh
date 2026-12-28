#!/usr/bin/env bash
# tests/test_std_crypto_mlkem.sh — Dual-Arch Verification Suite for FIPS 203 ML-KEM
# Module: std/crypto/mlkem.hydro (ML-KEM-512, ML-KEM-768, ML-KEM-1024)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_crypto_mlkem.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_crypto_mlkem.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/mlkem.hydro" as mlkem
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' std/crypto/mlkem.hydro | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/crypto/mlkem.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/crypto/mlkem.hydro | grep -q 'abi\.s5'; then
	echo "FAIL: std/crypto/mlkem.hydro touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; Layer 1 freestanding & pin-safe."

echo "=== 2. Direct --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt std/crypto/mlkem.hydro 2>&1)
echo "$out"
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: direct check failed on std/crypto/mlkem.hydro"
	exit 1
fi
echo "PASS: std/crypto/mlkem.hydro passed direct check with 0 violated, 0 unproven, 0 findings on all 4 ABIs."

echo "=== 3. Combined Pin-Safe Contract Proofs (ct + sha3 + mlkem) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/crypto/ct.hydro" as ct
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/mlkem.hydro" as mlkem

org 0x400000

emit ct.text
emit sha3.text
emit mlkem.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '55 proven, 0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	echo "FAIL: expected '55 proven, 0 violated, 0 unproven, 0 findings' on all 4 targets"
	exit 1
fi
echo "PASS: 55/55 contracts PROVEN (220/220 across 4 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing std/crypto/mlkem.hydro ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/crypto/mlkem.hydro" as mlkem

region text
export function check_mlkem_ffi(p: *const mlkem.MlkemParams): bool
	local ek_sz: usize = mlkem.ek_size(768)
	local dk_sz: usize = mlkem.dk_size(768)
	local ct_sz: usize = mlkem.ct_size(768)
	local sc_sz: usize = mlkem.scratch_size(768)
	local ok1: bool = mlkem.keygen_derand(p)
	local ok2: bool = mlkem.encaps_derand(p)
	local ok3: bool = mlkem.decaps(p)
	return (ek_sz == 1184) and (dk_sz == 2400) and (ct_sz == 1088) and (sc_sz == 8192) and ok1 and ok2 and ok3
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "$hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "FAIL: ./hydro check did not return ok"
		exit 1
	fi
	echo "PASS: ./hydro check importing std/crypto/mlkem.hydro returned ok!"
else
	echo "SKIP: $HYDRO not present"
fi

echo "=== 5. Generating FIPS 203 Reference Oracle Vectors (ML-KEM-512 / 768 / 1024) ==="
python3 - "$TMP/vectors.inc" <<'PYEOF'
import sys, hashlib

Q = 3329
N = 256

def br7(x):
    return int(f"{x:07b}"[::-1], 2)

ZETAS = [pow(17, br7(i), Q) for i in range(128)]
GAMMAS = [pow(17, 2 * br7(i) + 1, Q) for i in range(128)]

def H(s): return hashlib.sha3_256(s).digest()
def G(c): return hashlib.sha3_512(c).digest()
def J(s): return hashlib.shake_256(s).digest(32)
def PRF(eta, s, b): return hashlib.shake_256(s + bytes([b])).digest(64 * eta)

def ntt(f_in):
    f = list(f_in)
    i = 1
    length = 128
    while length >= 2:
        start = 0
        while start < 256:
            zeta = ZETAS[i]
            i += 1
            for j in range(start, start + length):
                t = (zeta * f[j + length]) % Q
                f[j + length] = (f[j] - t) % Q
                f[j] = (f[j] + t) % Q
            start += 2 * length
        length >>= 1
    return f

def intt(f_in):
    f = list(f_in)
    i = 127
    length = 2
    while length <= 128:
        start = 0
        while start < 256:
            zeta = ZETAS[i]
            i -= 1
            for j in range(start, start + length):
                t = f[j]
                f[j] = (t + f[j + length]) % Q
                f[j + length] = (zeta * (f[j + length] - t)) % Q
            start += 2 * length
        length <<= 1
    return [(x * 3303) % Q for x in f]

def mul_ntts(f, g):
    h = [0] * 256
    for i in range(128):
        a0, a1 = f[2*i], f[2*i + 1]
        b0, b1 = g[2*i], g[2*i + 1]
        gam = GAMMAS[i]
        h[2*i] = (a0 * b0 + a1 * b1 * gam) % Q
        h[2*i + 1] = (a0 * b1 + a1 * b0) % Q
    return h

def poly_add(a, b): return [(x + y) % Q for x, y in zip(a, b)]
def poly_sub(a, b): return [(x - y) % Q for x, y in zip(a, b)]

def byte_encode(F, d):
    bits = []
    for a in F:
        for j in range(d):
            bits.append((a >> j) & 1)
    out = bytearray(32 * d)
    for i, bit in enumerate(bits):
        out[i >> 3] |= bit << (i & 7)
    return bytes(out)

def byte_decode(B, d):
    bits = [(B[i >> 3] >> (i & 7)) & 1 for i in range(256 * d)]
    m = Q if d == 12 else (1 << d)
    F = []
    for i in range(256):
        v = sum(bits[i * d + j] << j for j in range(d))
        F.append(v % m)
    return F

def compress(F, d):
    mask = (1 << d) - 1
    return [(((x << d) + 1664) // Q) & mask for x in F]

def decompress(F, d):
    half = 1 << (d - 1)
    return [((y * Q + half) >> d) for y in F]

def sample_ntt(rho, b0, b1):
    stream = hashlib.shake_128(rho + bytes([b0, b1])).digest(840)
    a = []
    pos = 0
    while len(a) < 256:
        d1 = stream[pos] + 256 * (stream[pos + 1] & 0x0F)
        d2 = (stream[pos + 1] >> 4) + 16 * stream[pos + 2]
        pos += 3
        if d1 < Q:
            a.append(d1)
        if d2 < Q and len(a) < 256:
            a.append(d2)
    return a

def sample_cbd(B, eta):
    bits = [(B[i >> 3] >> (i & 7)) & 1 for i in range(len(B) * 8)]
    f = []
    for i in range(256):
        x = sum(bits[2 * i * eta + j] for j in range(eta))
        y = sum(bits[2 * i * eta + eta + j] for j in range(eta))
        f.append((x - y) % Q)
    return f

PARAMS = {
    512:  (2, 3, 2, 10, 4),
    768:  (3, 2, 2, 10, 4),
    1024: (4, 2, 2, 11, 5),
}

def kpke_keygen(level, d):
    k, eta1, eta2, du, dv = PARAMS[level]
    gs = G(d + bytes([k]))
    rho, sigma = gs[:32], gs[32:]
    A = [[sample_ntt(rho, j, i) for j in range(k)] for i in range(k)]
    N_cnt = 0
    s = []
    for _ in range(k):
        s.append(ntt(sample_cbd(PRF(eta1, sigma, N_cnt), eta1)))
        N_cnt += 1
    e = []
    for _ in range(k):
        e.append(ntt(sample_cbd(PRF(eta1, sigma, N_cnt), eta1)))
        N_cnt += 1
    t = []
    for i in range(k):
        acc = list(e[i])
        for j in range(k):
            acc = poly_add(acc, mul_ntts(A[i][j], s[j]))
        t.append(acc)
    ek = b"".join(byte_encode(ti, 12) for ti in t) + rho
    dk = b"".join(byte_encode(si, 12) for si in s)
    return ek, dk

def kpke_encrypt(level, ek, m, r):
    k, eta1, eta2, du, dv = PARAMS[level]
    t = [byte_decode(ek[384*i:384*(i+1)], 12) for i in range(k)]
    rho = ek[384*k:384*k+32]
    AT = [[sample_ntt(rho, i, j) for j in range(k)] for i in range(k)]
    N_cnt = 0
    y = []
    for _ in range(k):
        y.append(ntt(sample_cbd(PRF(eta1, r, N_cnt), eta1)))
        N_cnt += 1
    e1 = []
    for _ in range(k):
        e1.append(sample_cbd(PRF(eta2, r, N_cnt), eta2))
        N_cnt += 1
    e2 = sample_cbd(PRF(eta2, r, N_cnt), eta2)
    c1 = bytearray()
    for i in range(k):
        acc = [0] * 256
        for j in range(k):
            acc = poly_add(acc, mul_ntts(AT[i][j], y[j]))
        u_i = poly_add(intt(acc), e1[i])
        c1 += byte_encode(compress(u_i, du), du)
    acc = [0] * 256
    for j in range(k):
        acc = poly_add(acc, mul_ntts(t[j], y[j]))
    mu = decompress(byte_decode(m, 1), 1)
    v = poly_add(poly_add(intt(acc), e2), mu)
    c2 = byte_encode(compress(v, dv), dv)
    return bytes(c1) + c2

def mlkem_keygen(level, d, z):
    ek, dk_pke = kpke_keygen(level, d)
    dk = dk_pke + ek + H(ek) + z
    return ek, dk

def mlkem_encaps(level, ek, m):
    kr = G(m + H(ek))
    K, r = kr[:32], kr[32:]
    ct = kpke_encrypt(level, ek, m, r)
    return ct, K

def fmt_bytes(label, data: bytes) -> str:
    lines = [f"{label}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    return "\n".join(lines) + "\n"

out = []
for lvl in (512, 768, 1024):
    # Deterministic non-trivial seeds for each parameter set
    d = hashlib.sha3_256(f"mlkem-{lvl}-d".encode()).digest()
    z = hashlib.sha3_256(f"mlkem-{lvl}-z".encode()).digest()
    m = hashlib.sha3_256(f"mlkem-{lvl}-m".encode()).digest()
    ek, dk = mlkem_keygen(lvl, d, z)
    ct, ss = mlkem_encaps(lvl, ek, m)
    # Tampered ciphertext (flip bit 0 of byte 0) -> implicit rejection key J(z || ct_bad)
    ct_bad = bytearray(ct)
    ct_bad[0] ^= 0x01
    ss_rej = J(z + bytes(ct_bad))
    assert ss_rej != ss

    out.append(fmt_bytes(f"v{lvl}_dz", d + z))
    out.append(fmt_bytes(f"v{lvl}_m", m))
    out.append(fmt_bytes(f"v{lvl}_ek", ek))
    out.append(fmt_bytes(f"v{lvl}_dk", dk))
    out.append(fmt_bytes(f"v{lvl}_ct", ct))
    out.append(fmt_bytes(f"v{lvl}_ss", ss))
    out.append(fmt_bytes(f"v{lvl}_ss_rej", ss_rej))

with open(sys.argv[1], "w") as f:
    f.write("\n".join(out))
print("Generated FIPS 203 reference oracle vectors for ML-KEM-512, 768, 1024.")
PYEOF

echo "=== 6. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/test_runtime.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/crypto/ct.hydro" as ct
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/mlkem.hydro" as mlkem

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

// _memeq(a, b, n) -> 1 if equal, 0 otherwise
_memeq:
	do
		let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
		let rv @ abi.ret0, idx @ abi.arg3, ba @ abi.t0, bb @ abi.t1
		idx = 0
		while idx <u n do
			ba = mem8[pa + idx]
			bb = mem8[pb + idx]
			if ba ~= bb then
				rv = 0
				ret
			end
			idx += 1
		end
		rv = 1
		ret
	end

// _run_level(arg0=level, arg1=dz_ptr, arg2=m_ptr, arg3=exp_tbl)
// exp_tbl holds 5 qword pointers: [ek, dk, ct, ss, ss_rej]
_run_level:
	do
		let lvl_in @ abi.arg0, dz_in @ abi.arg1, m_in @ abi.arg2, tbl_in @ abi.arg3
		let lvl @ abi.s0, dz_p @ abi.s1, m_p @ abi.s2, tbl_p @ abi.s3, p_buf @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rv @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ek_sz: u64, dk_sz: u64, ct_sz: u64), align 16
			lvl := lvl_in
			dz_p := dz_in
			m_p := m_in
			tbl_p := tbl_in

			a0 := lvl
			invoke mlkem.ek_size
			mem64[stack + frame.ek_sz] = rv

			a0 := lvl
			invoke mlkem.dk_size
			mem64[stack + frame.dk_sz] = rv

			a0 := lvl
			invoke mlkem.ct_size
			mem64[stack + frame.ct_sz] = rv

			addr.near @p_buf, g_params
			mem32[p_buf + mlkem.MlkemParams.level] = lvl
			t0 = 0
			mem32[p_buf + mlkem.MlkemParams._pad] = t0
			addr.near @t0, g_ek
			mem64[p_buf + mlkem.MlkemParams.ek] = t0
			addr.near @t0, g_dk
			mem64[p_buf + mlkem.MlkemParams.dk] = t0
			addr.near @t0, g_ct
			mem64[p_buf + mlkem.MlkemParams.ct_buf] = t0
			addr.near @t0, g_ss
			mem64[p_buf + mlkem.MlkemParams.ss] = t0
			mem64[p_buf + mlkem.MlkemParams.seed] = dz_p
			addr.near @t0, g_scratch
			mem64[p_buf + mlkem.MlkemParams.scratch] = t0
			t0 = mlkem.SCRATCH_SIZE
			mem64[p_buf + mlkem.MlkemParams.scratch_len] = t0

			// 1. KeyGen_derand
			a0 := p_buf
			invoke mlkem.keygen_derand
			if rv ~= 1 then
				a0 = 10
				invoke _exit_code
			end

			// Verify ek matches FIPS 203 oracle byte-for-byte
			addr.near @a0, g_ek
			a1 = mem64[tbl_p + 0]
			a2 = mem64[stack + frame.ek_sz]
			invoke _memeq
			if rv ~= 1 then
				a0 = 11
				invoke _exit_code
			end

			// Verify dk matches FIPS 203 oracle byte-for-byte
			addr.near @a0, g_dk
			a1 = mem64[tbl_p + 8]
			a2 = mem64[stack + frame.dk_sz]
			invoke _memeq
			if rv ~= 1 then
				a0 = 12
				invoke _exit_code
			end

			// 2. Encaps_derand
			mem64[p_buf + mlkem.MlkemParams.seed] = m_p
			a0 := p_buf
			invoke mlkem.encaps_derand
			if rv ~= 1 then
				a0 = 13
				invoke _exit_code
			end

			// Verify ct matches FIPS 203 oracle byte-for-byte
			addr.near @a0, g_ct
			a1 = mem64[tbl_p + 16]
			a2 = mem64[stack + frame.ct_sz]
			invoke _memeq
			if rv ~= 1 then
				a0 = 14
				invoke _exit_code
			end

			// Verify ss matches FIPS 203 oracle byte-for-byte
			addr.near @a0, g_ss
			a1 = mem64[tbl_p + 24]
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 15
				invoke _exit_code
			end

			// 3. Decaps (valid ciphertext -> ss_dec == ss)
			addr.near @t0, g_ss2
			mem64[p_buf + mlkem.MlkemParams.ss] = t0
			a0 := p_buf
			invoke mlkem.decaps
			if rv ~= 1 then
				a0 = 16
				invoke _exit_code
			end

			addr.near @a0, g_ss2
			a1 = mem64[tbl_p + 24]
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 17
				invoke _exit_code
			end

			// 4. Implicit rejection on 1-bit flipped ciphertext (ct[0] ^= 1)
			addr.near @t0, g_ct
			t1 = mem8[t0]
			t1 ^= 1
			mem8[t0] = t1

			a0 := p_buf
			invoke mlkem.decaps
			if rv ~= 1 then
				a0 = 18
				invoke _exit_code
			end

			// Must NOT equal good ss
			addr.near @a0, g_ss2
			a1 = mem64[tbl_p + 24]
			a2 = 32
			invoke _memeq
			if rv ~= 0 then
				a0 = 19
				invoke _exit_code
			end

			// Must equal SHAKE256(z || ct_bad, 32)
			addr.near @a0, g_ss2
			a1 = mem64[tbl_p + 32]
			a2 = 32
			invoke _memeq
			if rv ~= 1 then
				a0 = 20
				invoke _exit_code
			end

			// 5. Invalid ek modulus check: set coeff 0 to 3329 (0xD01) -> encaps_derand must return false
			addr.near @t0, g_ek
			t1 = 0x01
			mem8[t0] = t1
			t1 = mem8[t0 + 1]
			t1 &= 0xF0
			a0 = 0x0D
			t1 |= a0
			mem8[t0 + 1] = t1

			addr.near @t0, g_ss
			mem64[p_buf + mlkem.MlkemParams.ss] = t0
			a0 := p_buf
			invoke mlkem.encaps_derand
			if rv ~= 0 then
				a0 = 21
				invoke _exit_code
			end

			// 6. Invalid dk hash check: flip 1 bit in stored H(ek) at dk[dk_sz - 64] -> decaps must return false
			addr.near @t0, g_dk
			a0 = mem64[stack + frame.dk_sz]
			a0 -= 64
			t1 = mem8[t0 + a0]
			t1 ^= 1
			mem8[t0 + a0] = t1

			a0 := p_buf
			invoke mlkem.decaps
			if rv ~= 0 then
				a0 = 22
				invoke _exit_code
			end
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0

		// Check size getters (valid + invalid levels)
		a0 = 512
		invoke mlkem.ek_size
		if rv ~= 800 then
			a0 = 1
			invoke _exit_code
		end
		a0 = 768
		invoke mlkem.dk_size
		if rv ~= 2400 then
			a0 = 2
			invoke _exit_code
		end
		a0 = 1024
		invoke mlkem.ct_size
		if rv ~= 1568 then
			a0 = 3
			invoke _exit_code
		end
		a0 = 768
		invoke mlkem.scratch_size
		t0 = mlkem.SCRATCH_SIZE
		if rv ~= t0 then
			a0 = 4
			invoke _exit_code
		end
		a0 = 256
		invoke mlkem.ek_size
		if rv ~= 0 then
			a0 = 5
			invoke _exit_code
		end

		// Null pointer & small scratch rejection
		a0 = 0
		invoke mlkem.keygen_derand
		if rv ~= 0 then
			a0 = 6
			invoke _exit_code
		end

		// Run full FIPS 203 oracle + negative tests for ML-KEM-512, 768, 1024
		a0 = 512
		addr.near @a1, v512_dz
		addr.near @a2, v512_m
		addr.near @a3, tbl_512
		invoke _run_level

		a0 = 768
		addr.near @a1, v768_dz
		addr.near @a2, v768_m
		addr.near @a3, tbl_768
		invoke _run_level

		a0 = 1024
		addr.near @a1, v1024_dz
		addr.near @a2, v1024_m
		addr.near @a3, tbl_1024
		invoke _run_level

		a0 = 0
		invoke _exit_code
	end

emit ct.text
emit sha3.text
emit mlkem.text

align 8
tbl_512:
	qword v512_ek, v512_dk, v512_ct, v512_ss, v512_ss_rej
tbl_768:
	qword v768_ek, v768_dk, v768_ct, v768_ss, v768_ss_rej
tbl_1024:
	qword v1024_ek, v1024_dk, v1024_ct, v1024_ss, v1024_ss_rej
EOF

cat "$TMP/vectors.inc" >> "$TMP/test_runtime.asm"

cat >> "$TMP/test_runtime.asm" <<'EOF'
_text_end:

align 0x1000
g_params:
	fill mlkem.MlkemParams.SIZE, 0
align 16
g_ek:
	fill 1600, 0
align 16
g_dk:
	fill 3200, 0
align 16
g_ct:
	fill 1600, 0
align 16
g_ss:
	fill 32, 0
align 16
g_ss2:
	fill 32, 0
align 16
g_scratch:
	fill mlkem.SCRATCH_SIZE, 0
_bss_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_runtime.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$TMP/test_x64"
echo "PASS: sysv_x64 runtime FIPS 203 ML-KEM-512/768/1024 + implicit rejection + negative tests PASSED!"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_runtime.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (QEMU) runtime FIPS 203 ML-KEM-512/768/1024 + implicit rejection + negative tests PASSED!"

echo "ALL TESTS PASSED!"
