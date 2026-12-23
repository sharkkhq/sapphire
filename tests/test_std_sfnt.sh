#!/usr/bin/env bash
# tests/test_std_sfnt.sh — Dual-Arch Verification Suite for std/font/sfnt.{hydro,asm}
# Covers: 0-byte import (6 ABIs), 6-ABI standalone proofs (0 violated / 0 unproven / 0 findings),
# Hydro/asm reproducible parity, synthetic SFNT/TTC fixtures, negative/bounds cases, and a real
# host font when one is available.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh
SAP="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_std_sfnt.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export PYTHONDONTWRITEBYTECODE=1

ABIS="sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_a64 win64_x64"

echo "=== 1. Zero-Byte Import (all 6 ABIs) ==="
printf 'import "std/font/sfnt.asm" as sfnt\n' > "$TMP/import.asm"
for abi in $ABIS; do
	"$SAP" build --target "$abi" "$TMP/import.asm" -o "$TMP/imp_${abi}.bin"
	[ "$(wc -c < "$TMP/imp_${abi}.bin")" -eq 0 ] || { echo "FAIL: sfnt.asm emitted bytes on $abi"; exit 1; }
done
echo "  PASS: 0 bytes emitted on import across $ABIS"

echo "=== 2. 6-ABI Standalone Proofs (--check-unemitted --std-pin --pin-safe --no-simd --lint --fmt) ==="
out="$("$SAP" check --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_a64,win64_x64 \
	--check-unemitted --std-pin --pin-safe --no-simd --lint --fmt std/font/sfnt.asm 2>&1)"
printf '%s\n' "$out"
[ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -eq 6 ] || { echo "FAIL: 6-ABI check"; exit 1; }
echo "  PASS: 6/6 ABIs proved with 0 findings"

echo "=== 3. Hydro Reproducible Parity & Freshness ==="
"$HYDRO" check std/font/sfnt.hydro
"$HYDRO" compile --reproducible std/font/sfnt.hydro -o "$TMP/sfnt_repro.asm"
compare_hydro_assembly "$SAP" std/font/sfnt.asm "$TMP/sfnt_repro.asm" || { echo "FAIL: reproducible mismatch"; exit 1; }
python3 tools/sync_hydro_std.py --check
echo "  PASS: Hydro source and compiled .asm are fresh and reproducible"

echo "=== 4. Generate Synthetic SFNT/TTC Fixtures ==="
python3 - "$TMP" <<'PYEOF'
import struct, sys
tmp = sys.argv[1]

def build_sfnt(sig, tables):
    n = len(tables)
    entry_sel = n.bit_length() - 1
    search_range = (1 << entry_sel) * 16
    range_shift = n * 16 - search_range
    hdr = struct.pack(">IHHHH", sig, n, search_range, entry_sel, range_shift)
    body_off = 12 + n * 16
    records = []
    body = b""
    for tag, data in tables:
        records.append(struct.pack(">4sIII", tag, 0, body_off + len(body), len(data)))
        body += data
    return hdr + b"".join(records) + body

def build_ttc(faces, major):
    n = len(faces)
    hdr_len = 12 + 4 * n + (12 if major == 2 else 0)
    dirs = []
    cursor = hdr_len
    for sig, tables in faces:
        dirs.append(cursor)
        cursor += 12 + 16 * len(tables)
    face_blobs = []
    data_blob = b""
    for (sig, tables), off in zip(faces, dirs):
        nt = len(tables)
        entry_sel = nt.bit_length() - 1
        search_range = (1 << entry_sel) * 16
        range_shift = nt * 16 - search_range
        records = []
        for tag, data in tables:
            abs_off = cursor + len(data_blob)
            records.append(struct.pack(">4sIII", tag, 0, abs_off, len(data)))
            data_blob += data
        hdr = struct.pack(">IHHHH", sig, nt, search_range, entry_sel, range_shift)
        face_blobs.append(hdr + b"".join(records))
    header = struct.pack(">4sHHI", b"ttcf", major, 0, n)
    offsets = b"".join(struct.pack(">I", d) for d in dirs)
    if major == 2:
        offsets += struct.pack(">III", 0, 0, 0)
    return header + offsets + b"".join(face_blobs) + data_blob

head = struct.pack(">IIII", 0x00010000, 0x00010000, 0x5F0F3CF5, 50)
hhea = struct.pack(">I", 0x00010000) * 9
maxp = struct.pack(">IH", 0x00005000, 4)
cmap = struct.pack(">HHHHI", 0, 1, 3, 1, 12)
glyf = b"\x00" * 16
ttf = build_sfnt(0x00010000, [(b"head", head), (b"hhea", hhea),
                                (b"maxp", maxp), (b"cmap", cmap),
                                (b"glyf", glyf)])
open(f"{tmp}/face.ttf", "wb").write(ttf)
otf = build_sfnt(0x4F54544F, [(b"head", head), (b"CFF ", b"cff-payload")])
open(f"{tmp}/face.otf", "wb").write(otf)

# TTC v1 with 3 faces: TrueType, OTTO, and Apple 'true'
ttc = build_ttc([
    (0x00010000, [(b"head", head), (b"maxp", maxp)]),
    (0x4F54544F, [(b"head", head)]),
    (0x74727565, [(b"name", b"\x00\x01\x00\x00")]),
], 1)
open(f"{tmp}/collection.ttc", "wb").write(ttc)

# TTC v2 with 1 face plus DSIG fields
ttc2 = build_ttc([
    (0x00010000, [(b"head", head)]),
], 2)
open(f"{tmp}/collection_v2.ttc", "wb").write(ttc2)

print(f"ttf={len(ttf)} otf={len(otf)} ttc={len(ttc)} ttc2={len(ttc2)}")
PYEOF

echo "=== 5. Build Runtime Harness (sysv_x64 + aapcs64) ==="
cat > "$TMP/driver.hydro" <<'EOF'
import "std/font/sfnt.asm" as sfnt

export struct Fixtures
	ttf: *const u8
	ttf_len: usize
	otf: *const u8
	otf_len: usize
	ttc: *const u8
	ttc_len: usize
	ttc2: *const u8
	ttc2_len: usize
end
const assert(sizeof(Fixtures) == 64)

region text
	export function run(x: *const Fixtures): u64
		local ttf = x.ttf
		local ttf_len = x.ttf_len
		local otf = x.otf
		local otf_len = x.otf_len
		local ttc = x.ttc
		local ttc_len = x.ttc_len
		local ttc2 = x.ttc2
		local ttc2_len = x.ttc2_len
		local c: sfnt.Container
		local f: sfnt.Face
		local t: sfnt.Table

		// Standalone TrueType
		if sfnt.open(&c, ttf, ttf_len) ~= sfnt.OK then return 1 end
		if sfnt.face_count(&c) ~= 1 or c.is_collection ~= 0 or c.version ~= 0 then return 2 end
		if sfnt.select_face(&f, &c, 0) ~= sfnt.OK then return 3 end
		if f.index ~= 0 or f.version ~= sfnt.TRUETYPE or f.table_count ~= 5 then return 4 end
		if f.offset ~= 0 then return 5 end
		if sfnt.find_table(&f, sfnt.TAG_HEAD, &t) ~= sfnt.OK then return 7 end
		if t.tag ~= sfnt.TAG_HEAD or t.length ~= 16 or t.data == nil then return 8 end
		if t.data[0] ~= 0 or t.data[7] ~= 0 or t.data[15] ~= 50 then return 9 end
		if sfnt.find_table(&f, sfnt.TAG_CMAP, &t) ~= sfnt.OK then return 10 end
		if t.length ~= 12 then return 11 end
		if sfnt.find_table(&f, sfnt.TAG_CFF, &t) ~= sfnt.ERR_NOT_FOUND then return 12 end
		if t.data ~= nil or t.length ~= 0 then return 13 end
		if sfnt.select_face(&f, &c, 1) ~= sfnt.ERR_FACE then return 6 end

		// Standalone CFF/OTTO
		if sfnt.open(&c, otf, otf_len) ~= sfnt.OK then return 14 end
		if sfnt.face_count(&c) ~= 1 then return 15 end
		if sfnt.select_face(&f, &c, 0) ~= sfnt.OK then return 16 end
		if f.version ~= sfnt.OTTO or f.table_count ~= 2 then return 17 end
		if sfnt.find_table(&f, sfnt.TAG_CFF, &t) ~= sfnt.OK then return 18 end
		if t.length ~= 11 or t.data[0] ~= 0x63 then return 19 end
		if sfnt.find_table(&f, sfnt.TAG_GLYF, &t) ~= sfnt.ERR_NOT_FOUND then return 20 end

		// TTC v1 (3 faces: TrueType, OTTO, 'true')
		if sfnt.open(&c, ttc, ttc_len) ~= sfnt.OK then return 21 end
		if sfnt.face_count(&c) ~= 3 or c.is_collection ~= 1 then return 22 end
		if c.version ~= 0x00000001 then return 23 end
		if sfnt.select_face(&f, &c, 0) ~= sfnt.OK then return 24 end
		if f.version ~= sfnt.TRUETYPE or f.index ~= 0 or f.offset ~= 24 then return 25 end
		if f.table_count ~= 2 then return 26 end
		if sfnt.find_table(&f, sfnt.TAG_MAXP, &t) ~= sfnt.OK then return 27 end
		if t.length ~= 6 then return 28 end
		if sfnt.select_face(&f, &c, 1) ~= sfnt.OK then return 29 end
		if f.version ~= sfnt.OTTO or f.index ~= 1 or f.table_count ~= 1 then return 30 end
		if sfnt.find_table(&f, sfnt.TAG_HEAD, &t) ~= sfnt.OK then return 31 end
		if sfnt.select_face(&f, &c, 2) ~= sfnt.OK then return 32 end
		if f.version ~= sfnt.TRUE or f.index ~= 2 then return 33 end
		if sfnt.find_table(&f, sfnt.TAG_NAME, &t) ~= sfnt.OK then return 34 end
		if t.length ~= 4 or t.data[3] ~= 0 then return 35 end
		if sfnt.find_table(&f, sfnt.TAG_HEAD, &t) ~= sfnt.ERR_NOT_FOUND then return 36 end
		if sfnt.select_face(&f, &c, 3) ~= sfnt.ERR_FACE then return 37 end

		// TTC v2
		if sfnt.open(&c, ttc2, ttc2_len) ~= sfnt.OK then return 38 end
		if sfnt.face_count(&c) ~= 1 or c.version ~= 0x00000002 then return 39 end
		if sfnt.select_face(&f, &c, 0) ~= sfnt.OK then return 40 end
		if f.offset ~= 28 then return 65 end
		if f.version ~= sfnt.TRUETYPE then return 41 end
		if sfnt.find_table(&f, sfnt.TAG_HEAD, &t) ~= sfnt.OK then return 42 end

		// Negative: nil / truncated / out-of-range selection
		if sfnt.open(nil, ttf, ttf_len) ~= sfnt.ERR_INVALID then return 43 end
		if sfnt.open(&c, nil, ttf_len) ~= sfnt.ERR_INVALID then return 44 end
		if sfnt.open(&c, ttf, 8) ~= sfnt.ERR_TRUNCATED then return 45 end
		if sfnt.open(&c, ttf, 12 + 5 * 16 - 1) ~= sfnt.ERR_TRUNCATED then return 46 end
		if sfnt.open(&c, otf, 3) ~= sfnt.ERR_TRUNCATED then return 47 end
		if sfnt.open(&c, ttc, 20) ~= sfnt.ERR_TRUNCATED then return 48 end
		if sfnt.open(&c, ttc2, 30) ~= sfnt.ERR_TRUNCATED then return 49 end
		if sfnt.face_count(nil) ~= 0 then return 50 end
		if sfnt.select_face(nil, &c, 0) ~= sfnt.ERR_INVALID then return 51 end
		if sfnt.find_table(nil, sfnt.TAG_HEAD, &t) ~= sfnt.ERR_INVALID then return 52 end
		if sfnt.find_table(&f, sfnt.TAG_HEAD, nil) ~= sfnt.ERR_INVALID then return 53 end

		// Corrupt signature
		local bad: [256]u8
		local i: usize = 0
		while i < ttc2_len do bad[i] = ttc2[i] i += 1 end
		bad[23] = 1
		if sfnt.open(&c, &bad[0], ttc2_len) ~= sfnt.ERR_CORRUPT then return 66 end
		i = 0
		while i < ttf_len do bad[i] = ttf[i] i += 1 end
		bad[0] = 0xDE
		if sfnt.open(&c, &bad[0], ttf_len) ~= sfnt.ERR_CORRUPT then return 54 end

		// Corrupt numTables == 0
		i = 0
		while i < ttf_len do bad[i] = ttf[i] i += 1 end
		bad[4] = 0
		bad[5] = 0
		if sfnt.open(&c, &bad[0], ttf_len) ~= sfnt.ERR_CORRUPT then return 55 end

		// Corrupt first table record length out of range
		local bad2: [256]u8
		i = 0
		while i < ttf_len do bad2[i] = ttf[i] i += 1 end
		bad2[12 + 14] = 0xFF
		bad2[12 + 15] = 0xFF
		if sfnt.open(&c, &bad2[0], ttf_len) ~= sfnt.ERR_CORRUPT then return 56 end

		// Corrupt first table record offset to 0xFFFFFFFF
		i = 0
		while i < ttf_len do bad2[i] = ttf[i] i += 1 end
		bad2[12 + 8] = 0xFF
		bad2[12 + 9] = 0xFF
		bad2[12 + 10] = 0xFF
		bad2[12 + 11] = 0xFF
		if sfnt.open(&c, &bad2[0], ttf_len) ~= sfnt.ERR_CORRUPT then return 57 end

		// Corrupt TTC numFonts == 0
		local bad3: [512]u8
		i = 0
		while i < ttc_len do bad3[i] = ttc[i] i += 1 end
		bad3[8] = 0
		bad3[9] = 0
		bad3[10] = 0
		bad3[11] = 0
		if sfnt.open(&c, &bad3[0], ttc_len) ~= sfnt.ERR_CORRUPT then return 58 end

		// Corrupt TTC major version = 3
		i = 0
		while i < ttc_len do bad3[i] = ttc[i] i += 1 end
		bad3[4] = 0
		bad3[5] = 3
		if sfnt.open(&c, &bad3[0], ttc_len) ~= sfnt.ERR_CORRUPT then return 59 end

		// Corrupt TTC face offset beyond EOF
		i = 0
		while i < ttc_len do bad3[i] = ttc[i] i += 1 end
		bad3[16] = 0xFF
		bad3[17] = 0xFF
		bad3[18] = 0xFF
		bad3[19] = 0xFF
		if sfnt.open(&c, &bad3[0], ttc_len) ~= sfnt.ERR_CORRUPT then return 60 end

		// tag() helper
		if sfnt.tag(99, 109, 97, 112) ~= sfnt.TAG_CMAP then return 61 end
		if sfnt.tag(79, 84, 84, 79) ~= sfnt.OTTO then return 62 end

		// Hand-built collection whose face offset is beyond EOF
		local fake: sfnt.Container
		fake.src = ttf
		fake.src_len = ttf_len
		fake.face_count = 1
		fake.is_collection = 1
		fake.version = 1
		if sfnt.select_face(&f, &fake, 0) ~= sfnt.ERR_CORRUPT then return 63 end

		// Truncated container: face-offset entry itself lies past EOF
		fake.src_len = 4
		if sfnt.select_face(&f, &fake, 0) ~= sfnt.ERR_TRUNCATED then return 64 end

		return 0
	end
end
EOF
"$HYDRO" compile --reproducible "$TMP/driver.hydro" -o "$TMP/driver.asm"

cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "std/font/sfnt.asm" as sfnt
import "./driver.asm" as drv
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, result @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, fixtures
			invoke drv.run
			a0 := result
		end
		ret
	end
emit mem.text
emit sfnt.text
emit drv.text
text_end:
align host.PAGE_SIZE
data_start:
fixtures:
	qword ttf_start, otf_start - ttf_start
	qword otf_start, ttc_start - otf_start
	qword ttc_start, ttc2_start - ttc_start
	qword ttc2_start, data_end - ttc2_start
ttf_start:
	incbin "./face.ttf"
otf_start:
	incbin "./face.otf"
ttc_start:
	incbin "./collection.ttc"
ttc2_start:
	incbin "./collection_v2.ttc"
data_end:
EOF

for target in sysv_x64 aapcs64; do
	"$SAP" build --target "$target" "$TMP/main.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/sysv_x64"
	echo "  PASS: sysv_x64 runtime tests"
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/aapcs64"
	echo "  PASS: aapcs64 runtime tests"
fi

echo "=== 6. Real Host Font Inspection (optional) ==="
HOST_FONT=""
for cand in /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf /usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf /usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf; do
	if [ -r "$cand" ]; then HOST_FONT="$cand"; break; fi
done
if [ -n "$HOST_FONT" ]; then
	cp "$HOST_FONT" "$TMP/host_font.ttf"
	cat > "$TMP/host_driver.hydro" <<'EOF'
import "std/font/sfnt.asm" as sfnt

region text
	export function run(src: *const u8, src_len: usize): u64
		local c: sfnt.Container
		local f: sfnt.Face
		local t: sfnt.Table
		if sfnt.open(&c, src, src_len) ~= sfnt.OK then return 1 end
		if sfnt.face_count(&c) ~= 1 then return 2 end
		if sfnt.select_face(&f, &c, 0) ~= sfnt.OK then return 3 end
		if f.table_count == 0 then return 4 end
		if sfnt.find_table(&f, sfnt.TAG_HEAD, &t) ~= sfnt.OK then return 5 end
		if t.length ~= 54 then return 6 end
		if sfnt.find_table(&f, sfnt.TAG_MAXP, &t) ~= sfnt.OK then return 7 end
		if sfnt.find_table(&f, sfnt.TAG_CMAP, &t) ~= sfnt.OK then return 8 end
		if sfnt.find_table(&f, sfnt.TAG_GLYF, &t) ~= sfnt.OK then return 9 end
		return 0
	end
end
EOF
	"$HYDRO" compile --reproducible "$TMP/host_driver.hydro" -o "$TMP/host_driver.asm"
	cat > "$TMP/host_main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "std/font/sfnt.asm" as sfnt
import "./host_driver.asm" as drv
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, font_start
			movi @a1, font_end - font_start
			invoke drv.run
			a0 := result
		end
		ret
	end
emit mem.text
emit sfnt.text
emit drv.text
text_end:
align host.PAGE_SIZE
data_start:
font_start:
	incbin "./host_font.ttf"
font_end:
data_end:
EOF
	for target in sysv_x64 aapcs64; do
		"$SAP" build --target "$target" "$TMP/host_main.asm" -o "$TMP/host_$target"
		chmod +x "$TMP/host_$target"
	done
	if [ "$X64_CAN_RUN" -eq 1 ]; then
		run_x64 "$TMP/host_sysv_x64"
		echo "  PASS: real host font ($HOST_FONT) sysv_x64"
	fi
	if [ "$A64_CAN_RUN" -eq 1 ]; then
		run_a64 "$TMP/host_aapcs64"
		echo "  PASS: real host font ($HOST_FONT) aapcs64"
	fi
else
	echo "  SKIP: no real host font found"
fi

echo "=== 7. Real Host TTC Face Selection (optional) ==="
HOST_TTC=""
for cand in /usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc /usr/share/fonts/noto-cjk/NotoSerifCJK-Regular.ttc; do
	if [ -r "$cand" ]; then HOST_TTC="$cand"; break; fi
done
if [ -n "$HOST_TTC" ]; then
	cp "$HOST_TTC" "$TMP/host_font.ttc"
	cat > "$TMP/ttc_driver.hydro" <<'TTCDRV'
import "std/font/sfnt.asm" as sfnt

region text
	export function run(src: *const u8, src_len: usize): u64
		local c: sfnt.Container
		local f: sfnt.Face
		local t: sfnt.Table
		if sfnt.open(&c, src, src_len) ~= sfnt.OK then return 1 end
		local n: u32 = sfnt.face_count(&c)
		if n < 2 then return 2 end
		if c.is_collection ~= 1 then return 3 end
		local i: u32 = 0
		while i < n do
			if sfnt.select_face(&f, &c, i) ~= sfnt.OK then return 4 end
			if f.index ~= i or f.offset < 12 then return 5 end
			if sfnt.find_table(&f, sfnt.TAG_HEAD, &t) ~= sfnt.OK then return 6 end
			if t.length ~= 54 or t.tag ~= sfnt.TAG_HEAD then return 7 end
			if sfnt.find_table(&f, sfnt.TAG_CMAP, &t) ~= sfnt.OK then return 8 end
			if sfnt.find_table(&f, sfnt.TAG_CFF, &t) ~= sfnt.OK then return 9 end
			if sfnt.find_table(&f, sfnt.tag(0x20, 0x20, 0x20, 0x20), &t) ~= sfnt.ERR_NOT_FOUND then return 10 end
			i += 1
		end
		if sfnt.select_face(&f, &c, n) ~= sfnt.ERR_FACE then return 11 end
		return 0
	end
end
TTCDRV
	"$HYDRO" compile --reproducible "$TMP/ttc_driver.hydro" -o "$TMP/ttc_driver.asm"
	cat > "$TMP/ttc_main.asm" <<'TTCMAIN'
import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "std/font/sfnt.asm" as sfnt
import "./ttc_driver.asm" as drv
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		frame save abi.lr, align 16
			addr @a0, font_start
			movi @a1, font_end - font_start
			invoke drv.run
			a0 := result
		end
		ret
	end
emit mem.text
emit sfnt.text
emit drv.text
text_end:
align host.PAGE_SIZE
data_start:
font_start:
	incbin "./host_font.ttc"
font_end:
data_end:
TTCMAIN
	for target in sysv_x64 aapcs64; do
		"$SAP" build --target "$target" "$TMP/ttc_main.asm" -o "$TMP/ttc_$target"
		chmod +x "$TMP/ttc_$target"
	done
	if [ "$X64_CAN_RUN" -eq 1 ]; then
		run_x64 "$TMP/ttc_sysv_x64"
		echo "  PASS: real host TTC ($HOST_TTC) sysv_x64"
	fi
	if [ "$A64_CAN_RUN" -eq 1 ]; then
		run_a64 "$TMP/ttc_aapcs64"
		echo "  PASS: real host TTC ($HOST_TTC) aapcs64"
	fi
else
	echo "  SKIP: no real host TTC found"
fi

echo "ALL TESTS PASSED: test_std_sfnt.sh"
