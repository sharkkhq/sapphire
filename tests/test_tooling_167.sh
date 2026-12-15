#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
DEFOG="${DEFOGGER:-$ROOT/defogger}"
TMP="$(mktemp -d /tmp/opencode/tooling_167.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. --fuzz-cov 64 KiB Edge Bitmap Instrumentation (sysv_x64 + aapcs64) ==="
cat > "$TMP/fcov_test.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc

org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)

branchy:
	do
		let x @ abi.arg0, r @ abi.ret0
		if x == 1 then
			r = 10
		elseif x == 2 then
			r = 20
		else
			r = 30
		end
		ret
	end

count_edges:
	do
		let p @ abi.t0, i @ abi.t1, c @ abi.ret0, v @ abi.arg1, b @ abi.arg2
		addr.near @p, __fuzz_cov_map
		c = 0
		i = 0
		movi @v, 65536
		while i <u v do
			b = mem8[p + i]
			if b ~= 0 then
				c += 1
			end
			i += 1
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv0 @ abi.s0, sv1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			a0 = 1
			invoke branchy
			if r0 ~= 10 then
				a0 = 1
				invoke osproc.exit
			end
			invoke count_edges
			sv0 := r0
			a0 = 2
			invoke branchy
			if r0 ~= 20 then
				a0 = 2
				invoke osproc.exit
			end
			invoke count_edges
			sv1 := r0
			if sv0 == 0 then
				a0 = 3
				invoke osproc.exit
			end
			if sv1 <=u sv0 then
				a0 = 4
				invoke osproc.exit
			end
			a0 = 42
			invoke osproc.exit
		end
	end

emit osproc.text
align 4096
text_end:
align 8
__fuzz_cov_prev:
	qword 0
__fuzz_cov_map:
	fill 65536, 0
file_end:
EOF

"$KY" build --fuzz-cov --target sysv_x64 "$TMP/fcov_test.asm" -o "$TMP/fcov_x64"
"$KY" build --fuzz-cov --target aapcs64 "$TMP/fcov_test.asm" -o "$TMP/fcov_a64"
chmod +x "$TMP/fcov_x64" "$TMP/fcov_a64"
set +e
run_x64 "$TMP/fcov_x64"; rc_x64=$?
run_a64 "$TMP/fcov_a64"; rc_a64=$?
set -e
if [ "$rc_x64" -ne 42 ] || [ "$rc_a64" -ne 42 ]; then
	echo "FAIL: --fuzz-cov dual-arch runtime failed (x64=$rc_x64, a64=$rc_a64)"
	exit 1
fi

# Build sapphire_fuzz with --fuzz-cov and verify real coverage + corpus minimization
"$KY" build --fuzz-cov --target sysv_x64 "$ROOT/tools/sapphire_fuzz/main.asm" -o "$TMP/fuzz_x64"
chmod +x "$TMP/fuzz_x64"
FUZZ_OUT="$("$TMP/fuzz_x64" --fuzz-cov --minimize --target parse --seed 42 --ops 250)"
echo "$FUZZ_OUT" | grep -q 'cov_edges=[1-9]' || { echo "FAIL: sapphire_fuzz reported 0 cov_edges: $FUZZ_OUT"; exit 1; }
echo "$FUZZ_OUT" | grep -q 'min_corpus=[1-9]' || { echo "FAIL: sapphire_fuzz missing min_corpus: $FUZZ_OUT"; exit 1; }
echo "  PASS: --fuzz-cov & sapphire_fuzz corpus minimization ($FUZZ_OUT)"

echo "=== 2. DFG_TBL_HYDRO_LOCALS = 15 & // @loc Provenance End-to-End ==="
cat > "$TMP/hydro_prov_sample.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// @hydro-local compute_sum acc u64 app/math.hydro 12 1 0 0 8 6
// @hydro-local compute_sum limit u64 app/math.hydro 10 2 0 0 8 1
// @hydro-local compute_sum scratch [4]u64 app/math.hydro 13 0 0 16 32 2
// @loc app/math.hydro:10
compute_sum:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		// @loc app/math.hydro:14
		r0 := a0
		r0 += 1
		ret
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 41
		invoke compute_sum
		a0 := r0
		invoke osproc.exit
	end

emit osproc.text
text_end:
align 4096
mem_end:
EOF

"$KY" build --target sysv_x64 --defogger "$TMP/sample.defogger" "$TMP/hydro_prov_sample.asm" -o "$TMP/sample_x64"
python3 - "$TMP/sample.defogger" << 'PY'
import struct, sys

raw = open(sys.argv[1], "rb").read()
magic, ver, hdr_sz, flags, tbl_cnt = struct.unpack_from("<IHHII", raw, 0)
assert magic == 0x52474644 and ver == 1 and hdr_sz == 80, (hex(magic), ver, hdr_sz)
assert (flags & 64) != 0, f"missing DFG_FLG_HAS_HYDRO_LOCALS in flags={hex(flags)}"

tables = {}
for i in range(tbl_cnt):
    kind, tflg, off, sz, cnt, esz = struct.unpack_from("<IIQQII", raw, 80 + i * 32)
    tables[kind] = (off, sz, cnt, esz)

assert 15 in tables, f"missing DFG_TBL_HYDRO_LOCALS=15 in {sorted(tables)}"
off, sz, cnt, esz = tables[15]
assert cnt == 3 and esz == 40 and sz == 120, (off, sz, cnt, esz)

# Read string table
str_off, str_sz, _, _ = tables[1]
def get_str(o):
    end = raw.index(0, str_off + o)
    return raw[str_off + o:end].decode()

# Read files table and verify app/math.hydro was registered
f_off, f_sz, f_cnt, f_esz = tables[2]
files = []
for i in range(f_cnt):
    poff = struct.unpack_from("<I", raw, f_off + i * f_esz)[0]
    files.append(get_str(poff))
assert any("app/math.hydro" in f for f in files), files

# Verify all 3 Hydro locals
rows = []
for i in range(cnt):
    sym_id, n_off, t_off, fid, ln, lkind, rslot, foff, bsz, lflg = struct.unpack_from("<IIIIIHHqII", raw, off + i * 40)
    rows.append((sym_id, get_str(n_off), get_str(t_off), files[fid], ln, lkind, rslot, foff, bsz, lflg))
assert rows[0][1:3] == ("acc", "u64") and rows[0][4:] == (12, 1, 0, 0, 8, 6), rows[0]
assert rows[1][1:3] == ("limit", "u64") and rows[1][4:] == (10, 2, 0, 0, 8, 1), rows[1]
assert rows[2][1:3] == ("scratch", "[4]u64") and rows[2][4:] == (13, 0, 0, 16, 32, 2), rows[2]
assert rows[0][0] != 0xFFFFFFFF, "compute_sum sym_id not resolved!"
print(f"  PASS: DFG_TBL_HYDRO_LOCALS=15 verified (3 rows, sym_id={rows[0][0]}, @loc file={rows[0][3]})")
PY

if [ -x "$DEFOG" ]; then
	LOC_OUT="$("$DEFOG" -g "$TMP/sample.defogger" -e "locals compute_sum" -e "quit" 2>&1 || true)"
	echo "$LOC_OUT" | grep -q 'acc: u64 \[mut\] \[promoted\] @ abi.s0 (app/math.hydro:12)' || { echo "FAIL: defogger locals did not show 'acc': $LOC_OUT"; exit 1; }
	echo "$LOC_OUT" | grep -q 'limit: u64 \[param\] @ abi.arg0 (app/math.hydro:10)' || { echo "FAIL: defogger locals did not show 'limit': $LOC_OUT"; exit 1; }
	echo "$LOC_OUT" | grep -q 'scratch: \[4\]u64 \[mut\] @ \[sp+16\] (app/math.hydro:13)' || { echo "FAIL: defogger locals did not show 'scratch': $LOC_OUT"; exit 1; }
	echo "  PASS: defogger CLI locals compute_sum displays all 3 Hydro locals from real sapphire sidecar"
fi

echo "=== 3. Portable sapphire test Runner (sysv_x64 native + aapcs64 QEMU) ==="
mkdir -p "$TMP/tproj/sub"
cat > "$TMP/tproj/test_pass.asm" << 'EOF'
import "std/host_exe.asm" as host
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

cat > "$TMP/tproj/sub/math_test.asm" << 'EOF'
import "std/host_exe.asm" as host
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

cat > "$TMP/tproj/helper.asm" << 'EOF'
// Not named test_*.asm or *_test.asm — must be ignored by discovery!
invalid_syntax_that_must_not_be_built
EOF

TEST_OUT="$("$KY" test --target sysv_x64,aapcs64 "$TMP/tproj")"
echo "$TEST_OUT"
echo "$TEST_OUT" | grep -q '# test summary: 4 passed, 0 failed, 0 skipped' \
	|| { echo "FAIL: unexpected sapphire test summary"; exit 1; }

# Verify --filter selects only matching test
FLT_OUT="$("$KY" test --target sysv_x64 --filter math_test "$TMP/tproj")"
echo "$FLT_OUT" | grep -q '# test summary: 1 passed, 0 failed, 0 skipped' \
	|| { echo "FAIL: --filter mismatch: $FLT_OUT"; exit 1; }
echo "  PASS: sapphire test discovered, built, and ran dual-arch (sysv_x64 native + aapcs64 QEMU) + --filter"
echo "=== ALL ISSUE #167 TOOLING TESTS PASSED ==="
