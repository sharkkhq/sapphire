#!/usr/bin/env bash
# tests/test_std_cbor.sh — Dual-Arch (sysv_x64 + aapcs64) Bounded CBOR Codec Suite
# Verifies std/enc/cbor.hydro + generated std/enc/cbor.hydro:
#   1. Hydro freshness/parity and freestanding Layer 1 purity.
#   2. 0-byte import and 6-ABI clean check (contracts, lint, fmt, std-pin, pin-safe).
#   3. Runtime vectors on sysv_x64 (native) + aapcs64 (QEMU):
#      RFC 8949 Appendix A valid items, Appendix F.1 malformed items,
#      canonical encoder vectors, typed reads, bounded depth/trailing, UTF-8.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_cbor.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_cbor.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Hydro Freshness, Source Parity & Layer 1 Purity ==="
"$HYDRO" check std/enc/cbor.hydro >/dev/null
"$HYDRO" compile --reproducible std/enc/cbor.hydro -o "$TMP/cbor_repro.asm"
compare_hydro_assembly "$SAPPHIRE" std/enc/cbor.hydro "$TMP/cbor_repro.asm"
if grep -vE '^[[:space:]]*//' std/enc/cbor.hydro | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/enc/cbor.hydro contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' std/enc/cbor.hydro | grep -q 'abi\.s5'; then
	echo "FAIL: std/enc/cbor.hydro touches abi.s5 (violates pin-safety)"
	exit 1
fi
if grep -E '^[[:space:]]*import[[:space:]]' std/enc/cbor.hydro | grep -Fvx 'import "std/unicode/utf.hydro" as utf'; then
	echo "FAIL: std/enc/cbor.hydro may only import std/unicode/utf.hydro"
	exit 1
fi
echo "PASS: Hydro source matches generated asm and module is Layer 1 freestanding."

echo "=== 2. Zero-Byte Import Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/enc/cbor.hydro" as cbor
EOF
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import on all 6 ABIs."

echo "=== 3. Six-ABI Contract, Lint, Format & Pin-Safe Proofs ==="
check_out=$("$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/enc/cbor.hydro 2>&1)
printf '%s\n' "$check_out"
if printf '%s\n' "$check_out" | grep -qE 'VIOLATED|UNPROVEN|error:'; then
	echo "FAIL: check reported violations or errors"
	exit 1
fi
clean=$(printf '%s\n' "$check_out" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$clean" -ne 6 ]; then
	echo "FAIL: expected 6 clean target summaries (got $clean)"
	exit 1
fi
echo "PASS: 6-ABI contracts, lint, fmt and pin-safety all clean."

echo "=== 4. Generate & Compile Dual-Arch Runtime Suite from Fixtures ==="
python3 - "$TMP/cbor_test.hydro" <<'PY'
import sys
from pathlib import Path

out_path = Path(sys.argv[1])
root = Path('.')
fix = root / 'tests' / 'fixtures' / 'cbor'

def load_tsv(name, cols):
    rows = []
    for raw in (fix / name).read_text().splitlines():
        line = raw.strip('\n')
        if not line or line.startswith('#'):
            continue
        parts = line.split('\t')
        if len(parts) != cols:
            raise SystemExit(f"bad fixture row in {name}: {raw!r}")
        rows.append(parts)
    return rows

def hexbytes(h):
    return bytes.fromhex(h)

def emit_load(lines, name, data, indent='    '):
    for i, b in enumerate(data):
        lines.append(f"{indent}{name}[{i}] = 0x{b:02x}")

valid = load_tsv('rfc8949_valid.tsv', 2)
invalid = load_tsv('invalid.tsv', 3)
enc = load_tsv('encode.tsv', 3)

lines = []
lines.append('import "std/enc/cbor.hydro" as cbor')
lines.append('')
lines.append('region text')
lines.append('')
lines.append('function _eq(a: *const u8, b: *const u8, n: usize): bool')
lines.append('    local i: usize = 0')
lines.append('    while i < n do')
lines.append('        if a[i] ~= b[i] then return false end')
lines.append('        i += 1')
lines.append('    end')
lines.append('    return true')
lines.append('end')
lines.append('')
lines.append('function _f64_bits(v: f64): u64')
lines.append('    local tmp: f64 = v')
lines.append('    local p: *const u64 = (&tmp as *const u8) as *const u64')
lines.append('    return p.*')
lines.append('end')
lines.append('')

# ---- valid vectors ----
lines.append('function _test_valid(): i64')
lines.append('    local buf: [512]u8')
lines.append('    local scan: [64]cbor.ScanFrame')
lines.append('    local rd: cbor.Reader')
for idx, (name, hx) in enumerate(valid):
    data = hexbytes(hx)
    lines.append(f'    // valid {idx}: {name}')
    emit_load(lines, 'buf', data)
    code = idx + 1
    lines.append(f'    if cbor.validate(&buf[0], {len(data)}, &scan[0], 64) ~= cbor.OK then return {code} end')
    lines.append(f'    if cbor.reader_init(&rd, &buf[0], {len(data)}) ~= cbor.OK then return {code} end')
    lines.append(f'    if cbor.skip(&rd, &scan[0], 64) ~= cbor.OK then return {code} end')
    lines.append(f'    if cbor.reader_pos(&rd) ~= {len(data)} then return {code} end')
    lines.append(f'    if cbor.reader_remaining(&rd) ~= 0 then return {code} end')
lines.append('    return 0')
lines.append('end')
lines.append('')

# ---- invalid vectors ----
err_sym = {
    'truncated': 'cbor.ERR_TRUNCATED',
    'invalid': 'cbor.ERR_INVALID',
    'utf8': 'cbor.ERR_UTF8',
    'trailing': 'cbor.ERR_TRAILING',
}
lines.append('function _test_invalid(): i64')
lines.append('    local buf: [512]u8')
lines.append('    local scan: [64]cbor.ScanFrame')
lines.append('    local st: i64 = 0')
for idx, (name, hx, err) in enumerate(invalid):
    data = hexbytes(hx)
    if err not in err_sym:
        raise SystemExit(f'unknown error token {err}')
    lines.append(f'    // invalid {idx}: {name} -> {err}')
    emit_load(lines, 'buf', data)
    code = 101 + idx
    lines.append(f'    st = cbor.validate(&buf[0], {len(data)}, &scan[0], 64)')
    lines.append(f'    if st ~= {err_sym[err]} then return {code} end')
lines.append('    return 0')
lines.append('end')
lines.append('')

# ---- encoder vectors ----
def emit_enc_case(idx, op, val, exp_hex):
    c = idx + 1
    exp = hexbytes(exp_hex)
    b = []
    if op == 'uint':
        b.append(f'    n = cbor.encode_uint(&out_buf[0], 512, {int(val)} as u64)')
    elif op == 'nint':
        b.append(f'    n = cbor.encode_nint(&out_buf[0], 512, {int(val)} as u64)')
    elif op == 'int':
        iv = int(val)
        twos = iv & ((1 << 64) - 1)
        b.append(f'    n = cbor.encode_int(&out_buf[0], 512, 0x{twos:x} as i64)')
    elif op == 'bytes':
        data = b'' if val == '-' else hexbytes(val)
        emit_load(b, 'src_buf', data)
        b.append(f'    n = cbor.encode_bytes(&out_buf[0], 512, &src_buf[0], {len(data)})')
    elif op == 'text':
        data = b'' if val == '-' else hexbytes(val)
        emit_load(b, 'src_buf', data)
        b.append(f'    n = cbor.encode_text(&out_buf[0], 512, &src_buf[0], {len(data)})')
    elif op == 'array_header':
        b.append(f'    n = cbor.encode_array_header(&out_buf[0], 512, {int(val)} as u64)')
    elif op == 'map_header':
        b.append(f'    n = cbor.encode_map_header(&out_buf[0], 512, {int(val)} as u64)')
    elif op == 'tag':
        b.append(f'    n = cbor.encode_tag(&out_buf[0], 512, {int(val)} as u64)')
    elif op == 'bool':
        lit = 'true' if val == 'true' else 'false'
        b.append(f'    n = cbor.encode_bool(&out_buf[0], 512, {lit})')
    elif op == 'null':
        b.append('    n = cbor.encode_null(&out_buf[0], 512)')
    elif op == 'undefined':
        b.append('    n = cbor.encode_undefined(&out_buf[0], 512)')
    elif op == 'simple':
        b.append(f'    n = cbor.encode_simple(&out_buf[0], 512, {int(val)} as u8)')
    elif op == 'float32':
        b.append(f'    n = cbor.encode_float32(&out_buf[0], 512, ({val} as f32))')
    elif op == 'float64':
        b.append(f'    n = cbor.encode_float64(&out_buf[0], 512, ({val} as f64))')
    else:
        raise SystemExit(f'unknown encode op {op}')
    b.append(f'    if n ~= {len(exp)} then return {c} end')
    emit_load(b, 'exp_buf', exp)
    b.append(f'    if not _eq(&out_buf[0], &exp_buf[0], {len(exp)}) then return {c} end')
    return b

lines.append('function _test_encode(): i64')
lines.append('    local out_buf: [512]u8')
lines.append('    local src_buf: [512]u8')
lines.append('    local exp_buf: [512]u8')
lines.append('    local n: i64 = 0')
for idx, (op, val, hx) in enumerate(enc):
    lines.append(f'    // encode {idx}: {op} {val} -> {hx}')
    lines.extend(emit_enc_case(idx, op, val, hx))
lines.append('    return 0')
lines.append('end')
lines.append('')

typed = r'''
function _test_typed(): i64
    local rd: cbor.Reader
    local buf: [64]u8
    local out: [64]u8
    local scan: [64]cbor.ScanFrame
    local val: u64 = 0
    local sval: i64 = 0
    local flag: bool = false
    local simple_v: u8 = 0
    local fv: f64 = 0.0
    local sl: cbor.Slice
    local cnt: u64 = 0
    local ind: bool = false
    local tagv: u64 = 0
    local out_len: usize = 0
    local st: i64 = 0

    // --- reader init bounds ---
    if cbor.reader_init(0 as *cbor.Reader, &buf[0], 0) ~= cbor.ERR_ARG then return 11 end
    if cbor.reader_init(&rd, 0 as *const u8, 1) ~= cbor.ERR_ARG then return 12 end
    if cbor.reader_init(&rd, 0 as *const u8, 0) ~= cbor.OK then return 13 end
    if cbor.reader_pos(&rd) ~= 0 then return 14 end
    if cbor.reader_remaining(&rd) ~= 0 then return 15 end

    // --- read_uint ---
    buf[0] = 0x1b
    buf[1] = 0xff; buf[2] = 0xff; buf[3] = 0xff; buf[4] = 0xff
    buf[5] = 0xff; buf[6] = 0xff; buf[7] = 0xff; buf[8] = 0xff
    if cbor.reader_init(&rd, &buf[0], 9) ~= cbor.OK then return 16 end
    if cbor.read_uint(&rd, &val) ~= cbor.OK then return 17 end
    if val ~= 0xffffffffffffffff then return 18 end
    if cbor.reader_pos(&rd) ~= 9 then return 19 end

    buf[0] = 0x18; buf[1] = 0x17
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 20 end
    if cbor.read_uint(&rd, &val) ~= cbor.OK then return 21 end
    if val ~= 23 then return 22 end
    if cbor.reader_pos(&rd) ~= 2 then return 23 end

    buf[0] = 0xf6
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 24 end
    if cbor.read_uint(&rd, &val) ~= cbor.ERR_TYPE then return 25 end
    if cbor.reader_pos(&rd) ~= 0 then return 26 end

    buf[0] = 0x18
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 27 end
    if cbor.read_uint(&rd, &val) ~= cbor.ERR_TRUNCATED then return 28 end
    if cbor.reader_pos(&rd) ~= 0 then return 29 end

    // --- read_nint / read_int ---
    buf[0] = 0x20
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 30 end
    if cbor.read_nint(&rd, &sval) ~= cbor.OK then return 31 end
    if sval ~= -1 then return 32 end

    buf[0] = 0x39; buf[1] = 0x03; buf[2] = 0xe7
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 33 end
    if cbor.read_int(&rd, &sval) ~= cbor.OK then return 34 end
    if sval ~= -1000 then return 35 end

    buf[0] = 0x3b
    buf[1] = 0xff; buf[2] = 0xff; buf[3] = 0xff; buf[4] = 0xff
    buf[5] = 0xff; buf[6] = 0xff; buf[7] = 0xff; buf[8] = 0xff
    if cbor.reader_init(&rd, &buf[0], 9) ~= cbor.OK then return 36 end
    if cbor.read_nint(&rd, &sval) ~= cbor.ERR_OVERFLOW then return 37 end
    if cbor.reader_pos(&rd) ~= 0 then return 38 end
    if cbor.read_int(&rd, &sval) ~= cbor.ERR_OVERFLOW then return 39 end
    if cbor.reader_pos(&rd) ~= 0 then return 40 end

    buf[0] = 0x3b
    buf[1] = 0x7f; buf[2] = 0xff; buf[3] = 0xff; buf[4] = 0xff
    buf[5] = 0xff; buf[6] = 0xff; buf[7] = 0xff; buf[8] = 0xff
    if cbor.reader_init(&rd, &buf[0], 9) ~= cbor.OK then return 41 end
    if cbor.read_int(&rd, &sval) ~= cbor.OK then return 42 end
    if sval ~= (0x8000000000000000 as i64) then return 43 end

    buf[0] = 0x1b
    buf[1] = 0x80; buf[2] = 0x00; buf[3] = 0x00; buf[4] = 0x00
    buf[5] = 0x00; buf[6] = 0x00; buf[7] = 0x00; buf[8] = 0x00
    if cbor.reader_init(&rd, &buf[0], 9) ~= cbor.OK then return 44 end
    if cbor.read_int(&rd, &sval) ~= cbor.ERR_OVERFLOW then return 45 end
    if cbor.reader_pos(&rd) ~= 0 then return 46 end

    // --- bool / simple ---
    buf[0] = 0xf5
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 47 end
    if cbor.read_bool(&rd, &flag) ~= cbor.OK then return 48 end
    if not flag then return 49 end
    buf[0] = 0xf4
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 50 end
    if cbor.read_bool(&rd, &flag) ~= cbor.OK then return 51 end
    if flag then return 52 end
    buf[0] = 0xf6
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 53 end
    if cbor.read_bool(&rd, &flag) ~= cbor.ERR_TYPE then return 54 end
    if cbor.reader_pos(&rd) ~= 0 then return 55 end

    buf[0] = 0xf0
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 56 end
    if cbor.read_simple(&rd, &simple_v) ~= cbor.OK or simple_v ~= 16 then return 57 end
    buf[0] = 0xf8; buf[1] = 0xff
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 58 end
    if cbor.read_simple(&rd, &simple_v) ~= cbor.OK or simple_v ~= 255 then return 59 end
    buf[0] = 0xf9; buf[1] = 0x3c; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 60 end
    if cbor.read_simple(&rd, &simple_v) ~= cbor.ERR_TYPE then return 61 end
    if cbor.reader_pos(&rd) ~= 0 then return 62 end

    // --- floats: half, single, double, signed zero, infinities, NaN ---
    buf[0] = 0xf9; buf[1] = 0x3c; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 63 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 64 end
    if _f64_bits(fv) ~= 0x3ff0000000000000 then return 65 end

    buf[0] = 0xf9; buf[1] = 0x7b; buf[2] = 0xff
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 66 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 67 end
    if _f64_bits(fv) ~= 0x40effc0000000000 then return 68 end

    buf[0] = 0xf9; buf[1] = 0x00; buf[2] = 0x01
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 69 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 70 end
    if _f64_bits(fv) ~= 0x3e70000000000000 then return 71 end

    buf[0] = 0xf9; buf[1] = 0x04; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 72 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 73 end
    if _f64_bits(fv) ~= 0x3f10000000000000 then return 74 end

    buf[0] = 0xf9; buf[1] = 0xc4; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 75 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 76 end
    if _f64_bits(fv) ~= 0xc010000000000000 then return 77 end

    buf[0] = 0xf9; buf[1] = 0x80; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 78 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 79 end
    if _f64_bits(fv) ~= 0x8000000000000000 then return 80 end

    buf[0] = 0xf9; buf[1] = 0x7c; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 81 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 82 end
    if _f64_bits(fv) ~= 0x7ff0000000000000 then return 83 end

    buf[0] = 0xf9; buf[1] = 0xfc; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 84 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 85 end
    if _f64_bits(fv) ~= 0xfff0000000000000 then return 86 end

    buf[0] = 0xf9; buf[1] = 0x7e; buf[2] = 0x00
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 87 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 88 end
    if _f64_bits(fv) ~= 0x7ff8000000000000 then return 89 end

    buf[0] = 0xfa; buf[1] = 0x47; buf[2] = 0xc3; buf[3] = 0x50; buf[4] = 0x00
    if cbor.reader_init(&rd, &buf[0], 5) ~= cbor.OK then return 90 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 91 end
    if _f64_bits(fv) ~= 0x40f86a0000000000 then return 92 end

    buf[0] = 0xfb; buf[1] = 0x3f; buf[2] = 0xf1; buf[3] = 0x99
    buf[4] = 0x99; buf[5] = 0x99; buf[6] = 0x99; buf[7] = 0x99; buf[8] = 0x9a
    if cbor.reader_init(&rd, &buf[0], 9) ~= cbor.OK then return 93 end
    if cbor.read_float(&rd, &fv) ~= cbor.OK then return 94 end
    if _f64_bits(fv) ~= 0x3ff199999999999a then return 95 end

    buf[0] = 0xf4
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 96 end
    if cbor.read_float(&rd, &fv) ~= cbor.ERR_TYPE then return 97 end
    if cbor.reader_pos(&rd) ~= 0 then return 98 end

    // --- read_bytes / read_text and copy variants ---
    buf[0] = 0x44; buf[1] = 0x01; buf[2] = 0x02; buf[3] = 0x03; buf[4] = 0x04
    if cbor.reader_init(&rd, &buf[0], 5) ~= cbor.OK then return 99 end
    if cbor.read_bytes(&rd, &sl) ~= cbor.OK then return 100 end
    if sl.len ~= 4 then return 101 end
    if sl.ptr[0] ~= 1 or sl.ptr[3] ~= 4 then return 102 end
    if cbor.reader_pos(&rd) ~= 5 then return 103 end

    // indefinite byte string: zero-copy rejects, copy concatenates and bounds-checks
    buf[0] = 0x5f
    buf[1] = 0x42; buf[2] = 0x01; buf[3] = 0x02
    buf[4] = 0x43; buf[5] = 0x03; buf[6] = 0x04; buf[7] = 0x05
    buf[8] = 0xff
    if cbor.reader_init(&rd, &buf[0], 9) ~= cbor.OK then return 104 end
    if cbor.read_bytes(&rd, &sl) ~= cbor.ERR_INDEFINITE then return 105 end
    if cbor.reader_pos(&rd) ~= 0 then return 106 end
    if cbor.read_bytes_copy(&rd, &out[0], 4, &out_len) ~= cbor.ERR_BUFFER then return 107 end
    if cbor.reader_pos(&rd) ~= 0 then return 108 end
    if cbor.read_bytes_copy(&rd, 0 as *u8, 5, &out_len) ~= cbor.ERR_ARG then return 109 end
    if cbor.read_bytes_copy(&rd, &out[0], 5, &out_len) ~= cbor.OK then return 110 end
    if out_len ~= 5 then return 111 end
    if out[0] ~= 1 or out[2] ~= 3 or out[4] ~= 5 then return 112 end
    if cbor.reader_pos(&rd) ~= 9 then return 113 end

    // invalid UTF-8 definite text
    buf[0] = 0x62; buf[1] = 0xc3; buf[2] = 0x28
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 114 end
    if cbor.read_text(&rd, &sl) ~= cbor.ERR_UTF8 then return 115 end
    if cbor.reader_pos(&rd) ~= 0 then return 116 end

    // valid UTF-8 definite text (U+00FC)
    buf[0] = 0x62; buf[1] = 0xc3; buf[2] = 0xbc
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 117 end
    if cbor.read_text(&rd, &sl) ~= cbor.OK then return 118 end
    if sl.len ~= 2 or sl.ptr[0] ~= 0xc3 or sl.ptr[1] ~= 0xbc then return 119 end

    // indefinite text "streaming" via copy variant
    buf[0] = 0x7f
    buf[1] = 0x65; buf[2] = 0x73; buf[3] = 0x74; buf[4] = 0x72; buf[5] = 0x65; buf[6] = 0x61
    buf[7] = 0x64; buf[8] = 0x6d; buf[9] = 0x69; buf[10] = 0x6e; buf[11] = 0x67
    buf[12] = 0xff
    if cbor.reader_init(&rd, &buf[0], 13) ~= cbor.OK then return 120 end
    if cbor.read_text(&rd, &sl) ~= cbor.ERR_INDEFINITE then return 121 end
    if cbor.read_text_copy(&rd, &out[0], 8, &out_len) ~= cbor.ERR_BUFFER then return 122 end
    if cbor.reader_pos(&rd) ~= 0 then return 123 end
    if cbor.read_text_copy(&rd, &out[0], 9, &out_len) ~= cbor.OK then return 124 end
    if out_len ~= 9 then return 125 end
    if out[0] ~= 0x73 or out[8] ~= 0x67 then return 126 end
    if cbor.reader_pos(&rd) ~= 13 then return 127 end

    // array/map/tag header readers
    buf[0] = 0x83; buf[1] = 0x01; buf[2] = 0x02; buf[3] = 0x03
    if cbor.reader_init(&rd, &buf[0], 4) ~= cbor.OK then return 128 end
    if cbor.read_array_header(&rd, &cnt, &ind) ~= cbor.OK then return 129 end
    if cnt ~= 3 or ind then return 130 end
    if cbor.reader_pos(&rd) ~= 1 then return 131 end

    buf[0] = 0x9f; buf[1] = 0xff
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 132 end
    if cbor.read_array_header(&rd, &cnt, &ind) ~= cbor.OK then return 133 end
    if cnt ~= 0 or not ind then return 134 end

    buf[0] = 0xa2; buf[1] = 0x01; buf[2] = 0x02; buf[3] = 0x03; buf[4] = 0x04
    if cbor.reader_init(&rd, &buf[0], 5) ~= cbor.OK then return 135 end
    if cbor.read_map_header(&rd, &cnt, &ind) ~= cbor.OK then return 136 end
    if cnt ~= 2 or ind then return 137 end

    buf[0] = 0xbf; buf[1] = 0xff
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 138 end
    if cbor.read_map_header(&rd, &cnt, &ind) ~= cbor.OK then return 139 end
    if cnt ~= 0 or not ind then return 140 end

    buf[0] = 0xd7; buf[1] = 0x44; buf[2] = 0x01; buf[3] = 0x02; buf[4] = 0x03; buf[5] = 0x04
    if cbor.reader_init(&rd, &buf[0], 6) ~= cbor.OK then return 141 end
    if cbor.read_tag(&rd, &tagv) ~= cbor.OK then return 142 end
    if tagv ~= 23 then return 143 end
    if cbor.reader_pos(&rd) ~= 1 then return 144 end
    buf[0] = 0xc0
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 145 end
    if cbor.read_tag(&rd, &tagv) ~= cbor.OK or tagv ~= 0 then return 146 end
    buf[0] = 0x80
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 147 end
    if cbor.read_map_header(&rd, &cnt, &ind) ~= cbor.ERR_TYPE then return 148 end
    if cbor.reader_pos(&rd) ~= 0 then return 149 end

    // --- bounded nesting, skip transactionality, trailing, decode_head errors ---
    buf[0] = 0x81; buf[1] = 0x81; buf[2] = 0x00
    if cbor.validate(&buf[0], 3, 0 as *cbor.ScanFrame, 0) ~= cbor.ERR_DEPTH then return 150 end
    local f1: [1]cbor.ScanFrame
    local f2: [2]cbor.ScanFrame
    if cbor.validate(&buf[0], 3, &f1[0], 1) ~= cbor.ERR_DEPTH then return 151 end
    if cbor.validate(&buf[0], 3, &f2[0], 2) ~= cbor.OK then return 152 end
    if cbor.validate(&buf[0], 3, 0 as *cbor.ScanFrame, 1) ~= cbor.ERR_ARG then return 153 end
    if cbor.validate(&buf[0], 3, &f2[0], 2) ~= cbor.OK then return 154 end
    buf[0] = 0x00
    if cbor.validate(&buf[0], 1, 0 as *cbor.ScanFrame, 0) ~= cbor.OK then return 155 end
    if cbor.validate(0 as *const u8, 1, 0 as *cbor.ScanFrame, 0) ~= cbor.ERR_ARG then return 156 end
    if cbor.validate(&buf[0], 0, 0 as *cbor.ScanFrame, 0) ~= cbor.ERR_TRUNCATED then return 157 end

    buf[0] = 0x82; buf[1] = 0x00; buf[2] = 0xff
    if cbor.reader_init(&rd, &buf[0], 3) ~= cbor.OK then return 158 end
    if cbor.skip(&rd, &f2[0], 2) ~= cbor.ERR_INVALID then return 159 end
    if cbor.reader_pos(&rd) ~= 0 then return 160 end

    buf[0] = 0x00; buf[1] = 0x00
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 161 end
    if cbor.skip(&rd, 0 as *cbor.ScanFrame, 0) ~= cbor.OK then return 162 end
    if cbor.reader_pos(&rd) ~= 1 then return 163 end
    if cbor.skip(&rd, 0 as *cbor.ScanFrame, 0) ~= cbor.OK then return 164 end
    if cbor.reader_pos(&rd) ~= 2 then return 165 end
    if cbor.skip(&rd, 0 as *cbor.ScanFrame, 0) ~= cbor.ERR_TRUNCATED then return 166 end
    if cbor.reader_pos(&rd) ~= 2 then return 167 end
    if cbor.validate(&buf[0], 2, 0 as *cbor.ScanFrame, 0) ~= cbor.ERR_TRAILING then return 168 end

    // decode_head details and malformed heads
    buf[0] = 0x1c
    if cbor.reader_init(&rd, &buf[0], 1) ~= cbor.OK then return 169 end
    local head: cbor.Head
    if cbor.decode_head(&rd, &head) ~= cbor.ERR_INVALID then return 170 end
    if cbor.reader_pos(&rd) ~= 0 then return 171 end
    buf[0] = 0xf8; buf[1] = 0x00
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 172 end
    if cbor.decode_head(&rd, &head) ~= cbor.ERR_INVALID then return 173 end
    buf[0] = 0xf8; buf[1] = 0xff
    if cbor.reader_init(&rd, &buf[0], 2) ~= cbor.OK then return 174 end
    if cbor.decode_head(&rd, &head) ~= cbor.OK then return 175 end
    if head.major ~= (cbor.Major.Simple as u8) or head.ai ~= 24 or head.arg ~= 255 or head.head_len ~= 2 then return 176 end
    if cbor.reader_pos(&rd) ~= 2 then return 177 end

    // --- encoder argument, buffer, UTF-8 and no-partial-write checks ---
    out[0] = 0xaa
    if cbor.encode_uint(0 as *u8, 8, 0) ~= cbor.ERR_ARG then return 180 end
    if cbor.encode_uint(&out[0], 0, 0) ~= cbor.ERR_BUFFER then return 181 end
    if out[0] ~= 0xaa then return 182 end
    if cbor.encode_text(&out[0], 8, 0 as *const u8, 1) ~= cbor.ERR_ARG then return 183 end
    buf[0] = 0xc3; buf[1] = 0x28
    if cbor.encode_text(&out[0], 8, &buf[0], 2) ~= cbor.ERR_UTF8 then return 184 end
    if out[0] ~= 0xaa then return 185 end
    buf[0] = 1; buf[1] = 2; buf[2] = 3; buf[3] = 4
    if cbor.encode_bytes(&out[0], 4, &buf[0], 4) ~= cbor.ERR_BUFFER then return 186 end
    if out[0] ~= 0xaa then return 187 end
    if cbor.encode_bytes(&out[0], 8, 0 as *const u8, 0) ~= 1 then return 188 end
    if out[0] ~= 0x40 then return 189 end
    if cbor.encode_simple(&out[0], 8, 24) ~= cbor.ERR_ARG then return 190 end
    if cbor.encode_simple(&out[0], 8, 31) ~= cbor.ERR_ARG then return 191 end
    if cbor.encode_simple(&out[0], 1, 32) ~= cbor.ERR_BUFFER then return 192 end
    if cbor.encode_simple(&out[0], 2, 32) ~= 2 then return 193 end
    if out[0] ~= 0xf8 or out[1] ~= 0x20 then return 194 end
    if cbor.encode_bool(&out[0], 0, true) ~= cbor.ERR_BUFFER then return 195 end
    if cbor.encode_null(0 as *u8, 1) ~= cbor.ERR_ARG then return 196 end
    if cbor.encode_null(&out[0], 0) ~= cbor.ERR_BUFFER then return 197 end
    if cbor.encode_float32(&out[0], 4, (1.5 as f32)) ~= cbor.ERR_BUFFER then return 198 end
    if cbor.encode_float64(&out[0], 8, (1.5 as f64)) ~= cbor.ERR_BUFFER then return 199 end
    if cbor.encode_float32(0 as *u8, 8, (1.5 as f32)) ~= cbor.ERR_ARG then return 200 end
    if cbor.encode_undefined(&out[0], 0) ~= cbor.ERR_BUFFER then return 201 end

    return 0
end

export function run_tests(): i64
    local rc: i64 = 0
    rc = _test_valid()
    if rc ~= 0 then return rc end
    rc = _test_invalid()
    if rc ~= 0 then return rc end
    rc = _test_encode()
    if rc ~= 0 then return rc end
    rc = _test_typed()
    if rc ~= 0 then return rc end
    return 0
end

end
'''

lines.append(typed)
out_path.write_text('\n'.join(lines))
print(f"generated {len(valid)} valid, {len(invalid)} invalid, {len(enc)} encode cases -> {out_path}")
PY

"$HYDRO" check "$TMP/cbor_test.hydro"
"$HYDRO" compile --reproducible "$TMP/cbor_test.hydro" -o "$TMP/cbor_test.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/enc/cbor.hydro" as cbor
import "$TMP/cbor_test.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke tv.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit cbor.text
emit tv.text
EOF
if grep -q '^region rodata' "$TMP/cbor_test.asm"; then
	echo 'emit tv.rodata' >> "$TMP/harness.asm"
fi
cat >> "$TMP/harness.asm" <<'EOF'

align 4096
text_end:
mem_end = text_end + 0x1000
EOF

if grep -q '^region rodata' std/enc/cbor.hydro; then
	echo "NOTE: cbor.asm unexpectedly has rodata"
fi

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm"
"$SAPPHIRE" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/cbor_x64"
"$SAPPHIRE" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/cbor_a64"
chmod +x "$TMP/cbor_x64" "$TMP/cbor_a64"

echo "=== 5. Execute Dual-Arch Runtime Suite (sysv_x64 + aapcs64) ==="
set +e
run_x64 "$TMP/cbor_x64"
rc_x64=$?
run_a64 "$TMP/cbor_a64"
rc_a64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 CBOR suite exited $rc_x64"
	exit 1
fi
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 CBOR suite exited $rc_a64"
	exit 1
fi
echo "PASS: sysv_x64 and aapcs64 CBOR suites passed all fixture and API tests."
