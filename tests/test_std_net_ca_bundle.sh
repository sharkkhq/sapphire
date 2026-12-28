#!/usr/bin/env bash
# tests/test_std_net_ca_bundle.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/net/ca_bundle
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_net_ca_bundle.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (sysv_x64 & aapcs64) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/net/ca_bundle.hydro" as ca
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified on sysv_x64 & aapcs64."

echo "=== 2. Strict Contract + Pin-Safe + Fmt Proof (0 findings) ==="
OUT=$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt std/net/ca_bundle.hydro)
echo "$OUT"
SUM_COUNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$SUM_COUNT" -ne 2 ]; then
	echo "FAIL: expected clean 0-finding summaries for both targets (got $SUM_COUNT)"
	exit 1
fi
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)|findings' && printf '%s\n' "$OUT" | grep -qvE '^# (target|check summary):|^$'; then
	echo "FAIL: unexpected findings in check output"
	exit 1
fi
echo "PASS: contracts pin-safe and format-clean (0 findings on sysv_x64 & aapcs64)."

echo "=== 3. Freshness: Reproducible Recompile Matches Checked-In .asm ==="
"$HYDRO" compile --reproducible std/net/ca_bundle.hydro -o "$TMP/recompiled.asm"
if ! cmp -s "$TMP/recompiled.asm" std/net/ca_bundle.hydro; then
	echo "FAIL: std/net/ca_bundle.hydro is stale relative to std/net/ca_bundle.hydro"
	diff -u std/net/ca_bundle.hydro "$TMP/recompiled.asm" | head -40 || true
	exit 1
fi
echo "PASS: std/net/ca_bundle.hydro matches reproducible hydro compile."

echo "=== 4. Generate Real PEM Certificates & Bundle via openssl ==="
mkdir -p "$TMP/certs"
openssl req -x509 -newkey rsa:2048 -nodes -sha256 \
	-keyout "$TMP/certs/key1.pem" -out "$TMP/certs/cert1.pem" \
	-days 365 -subj "/CN=Sapphire CA One" >/dev/null 2>&1
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -sha256 \
	-keyout "$TMP/certs/key2.pem" -out "$TMP/certs/cert2.pem" \
	-days 365 -subj "/CN=Sapphire CA Two" >/dev/null 2>&1
cat "$TMP/certs/cert1.pem" "$TMP/certs/cert2.pem" > "$TMP/bundle.pem"
test -s "$TMP/certs/cert1.pem"
test -s "$TMP/certs/cert2.pem"
test -s "$TMP/bundle.pem"

SYSTEM_PRESENT=0
for p in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt \
	/etc/ssl/ca-bundle.pem /etc/ssl/cert.pem /usr/local/share/certs/ca-root-nss.crt; do
	if [ -r "$p" ]; then
		SYSTEM_PRESENT=1
		break
	fi
done

python3 - "$TMP/certs/cert1.pem" "$TMP/certs/cert2.pem" "$TMP/bundle.pem" \
	"$TMP/missing_ca_bundle.pem" "$TMP/certs_inc.asm" <<'PYEOF'
import sys

def emit_bytes(name, data):
    lines = [f"{name}:"]
    for i in range(0, len(data), 16):
        chunk = data[i:i+16]
        lines.append("\tbyte " + ", ".join(f"0x{b:02x}" for b in chunk))
    lines.append(f"{name}_LEN = {len(data)}")
    return "\n".join(lines)

def cstr(path):
    esc = path.replace("\\", "\\\\").replace('"', '\\"')
    return f'\tbyte "{esc}", 0'

with open(sys.argv[1], "rb") as f:
    pem1 = f.read()
with open(sys.argv[2], "rb") as f:
    pem2 = f.read()
bundle_path = sys.argv[3]
missing_path = sys.argv[4]

out = []
out.append(emit_bytes("PEM1_DATA", pem1))
out.append(emit_bytes("PEM2_DATA", pem2))
out.append("BUNDLE_PATH:\n" + cstr(bundle_path))
out.append("MISSING_PATH:\n" + cstr(missing_path))
with open(sys.argv[5], "w") as f:
    f.write("\n".join(out) + "\n")
PYEOF

echo "=== 5. Compile Dual-Arch Hydro Test Module ==="
cat > "$TMP/test_ca_bundle.hydro" <<'EOF'
import "std/net/ca_bundle.hydro" as ca
import "std/crypto/x509.hydro" as x509

region text

function _check_bundle(b: *const ca.CaBundle, expect_count: usize, parse_count: usize): i64
	if ca.count(b) ~= expect_count then
		return 11
	end
	local ders = b.ders
	local lens = b.lens
	local n = parse_count
	if n > expect_count then
		n = expect_count
	end
	local c: x509.X509Cert
	local i: usize = 0
	while i < n do
		local dl = lens[i] as usize
		if dl == 0 then
			return 12
		end
		local dp = ders[i] as *const u8
		if not x509.parse(dp, dl, &c) then
			return 13
		end
		i = i + 1
	end
	return 0
end

export function run_pem_tests(pem1: *const u8, pem1_len: usize, pem2: *const u8, pem2_len: usize): i64
	local der_buf: [65536]u8
	local ders_arr: [64]u64
	local lens_arr: [64]u64
	local b: ca.CaBundle
	local null_bundle = 0 as *ca.CaBundle
	local null_cbundle = 0 as *const ca.CaBundle
	local null_u8 = 0 as *u8
	local null_cu8 = 0 as *const u8
	local null_u64p = 0 as *u64

	if ca.init(null_bundle, &der_buf[0], 65536, &ders_arr[0], &lens_arr[0], 64) then return 1 end
	if ca.init(&b, null_u8, 65536, &ders_arr[0], &lens_arr[0], 64) then return 2 end
	if ca.init(&b, &der_buf[0], 65536, null_u64p, &lens_arr[0], 64) then return 3 end
	if ca.init(&b, &der_buf[0], 65536, &ders_arr[0], null_u64p, 64) then return 4 end
	if ca.init(&b, &der_buf[0], 0, &ders_arr[0], &lens_arr[0], 64) then return 5 end
	if ca.init(&b, &der_buf[0], 65536, &ders_arr[0], &lens_arr[0], 0) then return 6 end
	if not ca.init(&b, &der_buf[0], 65536, &ders_arr[0], &lens_arr[0], 64) then return 7 end
	if ca.count(null_cbundle) ~= 0 then return 8 end
	if ca.count(&b) ~= 0 then return 9 end
	ca.clear(null_bundle)

	if ca.load_pem(null_bundle, pem1, pem1_len) ~= ca.ERR_INVALID then return 10 end
	if ca.load_pem(&b, null_cu8, pem1_len) ~= ca.ERR_INVALID then return 11 end
	if ca.load_pem(&b, pem1, 0) ~= 0 then return 12 end
	if ca.count(&b) ~= 0 then return 13 end

	// Incremental load_pem: append cert1 then cert2
	local n1 = ca.load_pem(&b, pem1, pem1_len)
	if n1 ~= 1 then return 14 end
	if ca.count(&b) ~= 1 then return 15 end
	if b.der_used == 0 then return 16 end
	local used1 = b.der_used
	local n2 = ca.load_pem(&b, pem2, pem2_len)
	if n2 ~= 1 then return 17 end
	if ca.count(&b) ~= 2 then return 18 end
	if b.der_used <= used1 then return 19 end
	local r = _check_bundle(&b, 2, 2)
	if r ~= 0 then return 20 + r end
	if ders_arr[0] ~= (b.der_buf as u64) then return 20 end
	if ders_arr[1] ~= ((b.der_buf as u64) + lens_arr[0]) then return 21 end

	// clear resets logical state; buffers remain reusable
	ca.clear(&b)
	if ca.count(&b) ~= 0 then return 22 end
	if b.der_used ~= 0 then return 23 end
	if ca.load_pem(&b, pem1, pem1_len) ~= 1 then return 24 end
	if ca.load_pem(&b, pem2, pem2_len) ~= 1 then return 25 end
	if ca.count(&b) ~= 2 then return 26 end
	r = _check_bundle(&b, 2, 2)
	if r ~= 0 then return 30 + r end

	// max_certs capacity enforcement
	local b2: ca.CaBundle
	if not ca.init(&b2, &der_buf[0], 65536, &ders_arr[0], &lens_arr[0], 1) then return 27 end
	if ca.load_pem(&b2, pem1, pem1_len) ~= 1 then return 28 end
	if ca.load_pem(&b2, pem2, pem2_len) ~= ca.ERR_BUFFER then return 29 end
	return 0
end

export function run_file_tests(bundle_path: *const u8, missing_path: *const u8, pem1: *const u8, pem1_len: usize): i64
	local der_buf: [65536]u8
	local scratch: [65536]u8
	local ders_arr: [64]u64
	local lens_arr: [64]u64
	local b: ca.CaBundle
	local null_bundle = 0 as *ca.CaBundle
	local null_u8 = 0 as *u8
	local null_cu8 = 0 as *const u8

	if not ca.init(&b, &der_buf[0], 65536, &ders_arr[0], &lens_arr[0], 64) then return 1 end
	if ca.load_file(null_bundle, bundle_path, &scratch[0], 65536) ~= ca.ERR_INVALID then return 2 end
	if ca.load_file(&b, null_cu8, &scratch[0], 65536) ~= ca.ERR_INVALID then return 3 end
	if ca.load_file(&b, bundle_path, null_u8, 65536) ~= ca.ERR_INVALID then return 4 end
	if ca.load_file(&b, bundle_path, &scratch[0], 0) ~= ca.ERR_INVALID then return 5 end

	// Missing file -> ERR_NOT_FOUND
	if ca.load_file(&b, missing_path, &scratch[0], 65536) ~= ca.ERR_NOT_FOUND then return 6 end
	// Scratch buffer too small -> ERR_BUFFER (no partial append)
	if ca.load_file(&b, bundle_path, &scratch[0], 64) ~= ca.ERR_BUFFER then return 7 end
	if ca.count(&b) ~= 0 then return 8 end

	// Real PEM bundle file with two certificates
	local n = ca.load_file(&b, bundle_path, &scratch[0], 65536)
	if n ~= 2 then return 9 end
	if ca.count(&b) ~= 2 then return 10 end
	local r = _check_bundle(&b, 2, 2)
	if r ~= 0 then return 20 + r end

	// Incremental: system/file bundle plus appended custom local CA
	ca.clear(&b)
	if ca.load_file(&b, bundle_path, &scratch[0], 65536) ~= 2 then return 11 end
	if ca.load_pem(&b, pem1, pem1_len) ~= 1 then return 12 end
	if ca.count(&b) ~= 3 then return 13 end
	r = _check_bundle(&b, 3, 3)
	if r ~= 0 then return 30 + r end
	return 0
end

export function run_system_tests(expect_present: u64): i64
	local der_buf: [262144]u8
	local ders_arr: [256]u64
	local lens_arr: [256]u64
	local scratch: [262144]u8
	local b: ca.CaBundle
	local null_bundle = 0 as *ca.CaBundle
	local null_u8 = 0 as *u8

	if not ca.init(&b, &der_buf[0], 262144, &ders_arr[0], &lens_arr[0], 256) then return 1 end
	if ca.load_system(null_bundle, &scratch[0], 262144) ~= ca.ERR_INVALID then return 2 end
	if ca.load_system(&b, null_u8, 262144) ~= ca.ERR_INVALID then return 3 end
	if ca.load_system(&b, &scratch[0], 0) ~= ca.ERR_INVALID then return 4 end

	local r = ca.load_system(&b, &scratch[0], 262144)
	if expect_present == 0 then
		if r == ca.ERR_NOT_FOUND then return 0 end
	end
	if r < 0 then return 5 end
	local c = ca.count(&b)
	if c < 50 then return 6 end
	local xr = _check_bundle(&b, c, 10)
	if xr ~= 0 then return 20 + xr end
	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_ca_bundle.hydro" -o "$TMP/test_ca_bundle.asm"

echo "=== 6. Build & Run Dual-Arch Runtime Tests ==="
cat > "$TMP/harness.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/enc/codec.hydro" as codec
import "std/parse/pem.hydro" as pem
import "std/os/fs.asm" as osfs
import "std/parse/asn1.hydro" as asn1
import "std/crypto/sha256.hydro" as sha256
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/rsa_verify.hydro" as rsa
import "std/crypto/x509.hydro" as x509
import "std/net/ca_bundle.hydro" as ca
import "$TMP/test_ca_bundle.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit codec.rodata
emit sha512.rodata
emit p256.rodata
emit p384.rodata
emit ed25519.rodata
emit rsa.rodata
emit x509.rodata
emit ca.rodata

emit codec.text
emit pem.text
emit osfs.text
emit asn1.text
emit sha256.text
emit sha512.text
emit fe.text
emit p256.text
emit p384.text
emit ed25519.text
emit rsa.text
emit x509.text
emit ca.text
emit tv.text

contract sys_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

sys_exit:
	do
		let a0 @ abi.arg0
		sys_trap lsys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r @ abi.s0
		let rv0 @ abi.ret0

		frame save abi.lr, abi.s0, align 16
			addr.near @a0, PEM1_DATA
			a1 = PEM1_DATA_LEN
			addr.near @a2, PEM2_DATA
			a3 = PEM2_DATA_LEN
			invoke tv.run_pem_tests
			r = rv0
			if r ~= 0 then
				a0 = 1
				invoke sys_exit
			end

			addr.near @a0, BUNDLE_PATH
			addr.near @a1, MISSING_PATH
			addr.near @a2, PEM1_DATA
			a3 = PEM1_DATA_LEN
			invoke tv.run_file_tests
			r = rv0
			if r ~= 0 then
				a0 = 2
				invoke sys_exit
			end

			a0 = $SYSTEM_PRESENT
			invoke tv.run_system_tests
			r = rv0
			if r ~= 0 then
				a0 = 3
				invoke sys_exit
			end

			a0 = 0
			invoke sys_exit
		end
	end

EOF
cat "$TMP/certs_inc.asm" >> "$TMP/harness.asm"
cat >> "$TMP/harness.asm" <<'EOF'

align 0x1000
text_end:
rw_start:
	qword 0
file_end:
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/test_x64"
"$KY" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"

if run_x64 "$TMP/test_x64"; then
	echo "PASS: sysv_x64 runtime tests passed (incremental load_pem, load_file, negatives, load_system)."
else
	echo "FAIL: sysv_x64 runtime tests failed"
	exit 1
fi
if run_a64 "$TMP/test_a64"; then
	echo "PASS: aapcs64 runtime tests passed (incremental load_pem, load_file, negatives, load_system)."
else
	echo "FAIL: aapcs64 runtime tests failed"
	exit 1
fi
if [ "$SYSTEM_PRESENT" -eq 1 ]; then
	echo "PASS: system CA bundle verified (>=50 roots, first 10 parse cleanly via x509.parse)."
else
	echo "SKIP: no system CA bundle present on host (load_system returned ERR_NOT_FOUND guard)."
fi

echo "=== ALL CA BUNDLE TESTS PASSED (sysv_x64 + aapcs64) ==="
