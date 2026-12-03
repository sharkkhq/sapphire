#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
KYOGRE="${KYOGRE:-$ROOT/kyogre}"
case "$KYOGRE" in
    /*) ;;
    *) KYOGRE="$(cd "$(dirname "$KYOGRE")" && pwd)/$(basename "$KYOGRE")" ;;
esac
FIX="$ROOT/tests/defogger/fixtures/provenance"
SCRATCH="$ROOT/.defogger_prov_test_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== 1. Raw multi-module fixture (--gc, scoped constructs, frame, relaxation, region params) ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc --kdbg "$SCRATCH/main.kdbg" --list "$SCRATCH/main.list" "$FIX/main.asm" -o "$SCRATCH/main.bin"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc "$FIX/main.asm" -o "$SCRATCH/main_nokdbg.bin"
cmp "$SCRATCH/main.bin" "$SCRATCH/main_nokdbg.bin"
echo "PASS: --kdbg does not alter emitted raw binary bytes"

# Determinism: second run must produce byte-identical .kdbg
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc --kdbg "$SCRATCH/main2.kdbg" "$FIX/main.asm" -o "$SCRATCH/main2.bin"
cmp "$SCRATCH/main.kdbg" "$SCRATCH/main2.kdbg"
echo "PASS: raw .kdbg output is deterministic (byte-identical across runs)"

# Run advise --contracts on the same fixture
nice -n 10 "$KYOGRE" advise --abi sysv_x64 --gc --contracts "$FIX/main.asm" > "$SCRATCH/advise.txt"

echo "=== 2. ELF64 relocatable object fixture (--format elf64-obj --kdbg) ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 --format elf64-obj --kdbg "$SCRATCH/obj.kdbg" "$FIX/obj_mod.asm" -o "$SCRATCH/obj.o"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --format elf64-obj "$FIX/obj_mod.asm" -o "$SCRATCH/obj_nokdbg.o"
cmp "$SCRATCH/obj.o" "$SCRATCH/obj_nokdbg.o"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --format elf64-obj --kdbg "$SCRATCH/obj2.kdbg" "$FIX/obj_mod.asm" -o "$SCRATCH/obj2.o"
cmp "$SCRATCH/obj.kdbg" "$SCRATCH/obj2.kdbg"
echo "PASS: elf64-obj --kdbg preserves bytes and is deterministic"

echo "=== 3. Cross-check KDBG tables vs --list, SHA-256, coverage, expansions, frames, advise --contracts ==="
python3 - "$SCRATCH/main.kdbg" "$SCRATCH/main.bin" "$SCRATCH/main.list" "$SCRATCH/advise.txt" "$SCRATCH/obj.kdbg" "$SCRATCH/obj.o" <<'PY'
import sys, re, struct, hashlib

kdbg_path, bin_path, list_path, adv_path, okdbg_path, obin_path = sys.argv[1:7]

def parse_kdbg(path, bpath):
    data = open(path, "rb").read()
    bdata = open(bpath, "rb").read()
    assert len(data) >= 80 and data[0:4] == b"KDBG"
    ver, hsz, flags, tcnt, arch, bits, abi, fmt, res0, org, isz, tsz = struct.unpack_from("<HHIIBBBBIQQQ", data, 4)
    assert ver == 1 and hsz == 80 and res0 == 0 and tsz == len(data) and isz == len(bdata)
    assert data[0x30:0x50] == hashlib.sha256(bdata).digest(), "image_hash mismatch"
    tables = {}
    for i in range(tcnt):
        kind, flg, off, sz, cnt, esz = struct.unpack_from("<IIQQII", data, hsz + i*32)
        assert off + sz <= len(data)
        tables[kind] = (off, sz, cnt, esz)
    s_off, s_sz, _, _ = tables[1]
    sblob = data[s_off:s_off+s_sz]
    assert sblob[0] == 0 and sblob[-1] == 0
    def gstr(o): return sblob[o:sblob.index(0, o)].decode()
    return data, bdata, (flags, arch, bits, abi, fmt, org, isz), tables, gstr

# --- Raw fixture checks ---
data, bdata, hdr, tbl, gstr = parse_kdbg(kdbg_path, bin_path)
flags, arch, bits, abi, fmt, org, isz = hdr
assert fmt == 0 and (flags & 2), "expected raw + GC_ENABLED"

# Files + content hashes
f_off, _, f_cnt, f_esz = tbl[2]
files = []
for i in range(f_cnt):
    p, n, m, ssz = struct.unpack_from("<IIII", data, f_off + i*f_esz)
    fh = data[f_off + i*f_esz + 16 : f_off + i*f_esz + 48]
    path = gstr(p)
    assert fh == hashlib.sha256(open(path, "rb").read()).digest(), f"content_hash mismatch: {path}"
    files.append(path)
assert len(files) == 2

# 100% physical byte coverage
r_off, _, r_cnt, r_esz = tbl[5]
cur = 0
addr_to_loc = {}
ranges = []
for i in range(r_cnt):
    rec = struct.unpack_from("<QQIIIIHHIIIIBBH", data, r_off + i*r_esz)
    addr, foff, sz, sec, fid, line, col, ecol, mid, rid, eid, scid, sk, ib, flg = rec
    assert foff == cur and sz > 0 and addr == org + foff
    cur += sz
    ranges.append(rec)
    if sk == 1: # INSN
        addr_to_loc[addr] = (files[fid], line)
assert cur == isz, f"raw coverage mismatch: {cur} vs {isz}"

# Cross-check EVERY instruction in --list against KDBG ranges
list_insns = 0
for ln in open(list_path, "r"):
    m = re.match(r"^([0-9a-f]{16})\s+[0-9a-f]{2}\s+.*\(([^:]+):(\d+)\)\s*$", ln)
    if not m:
        continue
    if "; [data]" in ln or "; [pad]" in ln or "; [fill]" in ln:
        continue
    laddr = int(m.group(1), 16)
    lfile = m.group(2)
    lline = int(m.group(3))
    assert laddr in addr_to_loc, f"list insn {laddr:#x} missing from KDBG ranges"
    kfile, kline = addr_to_loc[laddr]
    assert kfile == lfile and kline == lline, f"mismatch at {laddr:#x}: list=({lfile}:{lline}) vs kdbg=({kfile}:{kline})"
    list_insns += 1
assert list_insns >= 15, f"expected >= 15 instructions in listing, got {list_insns}"

# Expansion chains: acyclic + all expected kinds present
e_off, _, e_cnt, e_esz = tbl[4]
exp_kinds = set()
for i in range(e_cnt):
    par, kind, col, fid, line, nstr, ecol, flg, det = struct.unpack_from("<IHHIIIHHQ", data, e_off + i*e_esz)
    if i == 0:
        assert par == 0 and kind == 0
    else:
        assert par < i, f"cyclic/non-monotone parent at exp[{i}]: parent={par}"
    exp_kinds.add(kind)
for req_k, name in [(1,"INCLUDE"), (2,"REGION_EMIT"), (3,"SCOPED_DO"), (4,"SCOPED_LET"),
                    (5,"SCOPED_IF"), (6,"SCOPED_WHILE"), (9,"FRAME"), (11,"REGION_PARAM")]:
    assert req_k in exp_kinds, f"missing expansion kind {name} ({req_k}) in {sorted(exp_kinds)}"

# Frames table
assert 9 in tbl, "missing FRAMES table"
fr_off, _, fr_cnt, fr_esz = tbl[9]
assert fr_cnt == 1
fid, flid, oline, sid, frsz, locsz, sarea, sbase, gpm, vecm = struct.unpack_from("<IIIIIIIIQQ", data, fr_off)
assert locsz >= 8 and (gpm & (1 << 3)) != 0, f"expected rbx saved in frame: gpm={gpm:#x}"

# Virtual-only reservation (scratch: reserve u8[32])
assert 6 in tbl, "missing RESERVATIONS table"
rv_off, _, rv_cnt, rv_esz = tbl[6]
assert rv_cnt >= 1
va, rsz, rsec, rfid, rline, rcol, recol, rmid, rrid, reid, rflg = struct.unpack_from("<QQIIIHHIIII", data, rv_off)
assert rsz == 32

# Contracts cross-check vs `advise --contracts`
adv_txt = open(adv_path, "r").read()
assert "[PROVEN  ] lib.add_scaled" in adv_txt, f"expected PROVEN lib.add_scaled in advise:\n{adv_txt}"
ct_off, _, ct_cnt, ct_esz = tbl[8]
found_add_scaled = False
for i in range(ct_cnt):
    sid, mid, ns, fid, line, flg, ig, iv, og, ov, cg, cv, smax, snet, tier = struct.unpack_from("<IIIIIIQQQQQQqqQ", data, ct_off + i*ct_esz)
    if gstr(ns) == "add_scaled":
        found_add_scaled = True
        assert sid != 0xFFFFFFFF
        assert ig == ((1<<7) | (1<<6))  # rdi, rsi
        assert og == (1<<0)             # rax
        assert cg == (1<<1)             # rcx
        assert (flg & 7) == 7           # CLOB_FLAGS | HAS_SMAX | HAS_SNET
        assert smax == 0 and snet == 0
assert found_add_scaled, "add_scaled contract missing from KDBG"

# --- ELF64-obj fixture checks ---
odata, obdata, ohdr, otbl, ogstr = parse_kdbg(okdbg_path, obin_path)
assert ohdr[4] == 1 and (ohdr[0] & 1) and (ohdr[0] & 16), "expected ELF_SECTIONS + HAS_RELOCS"
or_off, _, or_cnt, or_esz = otbl[5]
ocur = 0
for i in range(or_cnt):
    addr, foff, sz, sec, fid, line, col, ecol, mid, rid, eid, scid, sk, ib, flg = struct.unpack_from("<QQIIIIHHIIIIBBH", odata, or_off + i*or_esz)
    assert foff == ocur and sz > 0
    ocur += sz
assert ocur == ohdr[6], f"ELF coverage mismatch: {ocur} vs {ohdr[6]}"
sc_off, _, sc_cnt, sc_esz = otbl[10]
text_relocs = 0
for i in range(sc_cnt):
    shndx, ns, sht, rid, shf, foff, sz, rcnt, res = struct.unpack_from("<IIIIQQQII", odata, sc_off + i*sc_esz)
    if ogstr(ns) == ".text":
        text_relocs = rcnt
assert text_relocs == 1, f"expected 1 reloc in .text, got {text_relocs}"
assert 6 in otbl, "missing RESERVATIONS for .bss in elf64-obj"

print(f"PASS: Python verifier checked {list_insns} instructions, {e_cnt} expansion nodes, {fr_cnt} frame, {ct_cnt} contracts, and 100% raw+ELF byte coverage")
PY

echo "=== 4. Advise contract check on tools/defogger/provenance/kdbg.asm ==="
cat > "$SCRATCH/adv_kdbg.asm" <<EOF
bits 64
import "$ROOT/tools/defogger/provenance/kdbg.asm" as kdbg
emit kdbg.text
EOF
nice -n 10 "$KYOGRE" advise --abi sysv_x64 --contracts "$SCRATCH/adv_kdbg.asm" > "$SCRATCH/adv_kdbg.txt"
if grep -qE "VIOLATED|UNPROVEN|\[.*\]$" "$SCRATCH/adv_kdbg.txt"; then
    cat "$SCRATCH/adv_kdbg.txt"
    echo "FAIL: advise --contracts reported findings on kdbg.asm"
    exit 1
fi
echo "PASS: all kdbg.asm contracts PROVEN with zero advise findings"

echo "=== 5. Native x86-64 reader driver (valid queries + 9 malformed/truncated rejections) ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 "$FIX/reader_driver.asm" -o "$SCRATCH/reader_driver"
chmod +x "$SCRATCH/reader_driver"
nice -n 10 "$SCRATCH/reader_driver" "$SCRATCH/main.kdbg" "$SCRATCH/obj.kdbg"
echo "PASS: native x86-64 kdbg reader driver passed all positive and negative tests"

echo "=== 6. Reproducible paths across directories (--path-prefix-map + relative invocation) ==="
DIR_A="$SCRATCH/checkout_alpha/proj"
DIR_B="$SCRATCH/checkout_beta_much_longer_name/proj"
mkdir -p "$DIR_A" "$DIR_B"
cp "$FIX/main.asm" "$FIX/lib.asm" "$DIR_A/"
cp "$FIX/main.asm" "$FIX/lib.asm" "$DIR_B/"

# 6a. Relative invocation from two different directories -> byte-identical .kdbg/.map/.list
(cd "$DIR_A" && nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc \
    --kdbg "$SCRATCH/rel_a.kdbg" --map "$SCRATCH/rel_a.map" --list "$SCRATCH/rel_a.list" \
    main.asm -o "$SCRATCH/rel_a.bin")
(cd "$DIR_B" && nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc \
    --kdbg "$SCRATCH/rel_b.kdbg" --map "$SCRATCH/rel_b.map" --list "$SCRATCH/rel_b.list" \
    main.asm -o "$SCRATCH/rel_b.bin")
cmp "$SCRATCH/rel_a.kdbg" "$SCRATCH/rel_b.kdbg"
cmp "$SCRATCH/rel_a.map"  "$SCRATCH/rel_b.map"
cmp "$SCRATCH/rel_a.list" "$SCRATCH/rel_b.list"
if grep -qF "$SCRATCH" "$SCRATCH/rel_a.kdbg" "$SCRATCH/rel_a.map" "$SCRATCH/rel_a.list"; then
    echo "FAIL: relative invocation leaked absolute checkout path"
    exit 1
fi
echo "PASS: relative invocation from two directories produces byte-identical .kdbg, --map, --list"

# 6b. Absolute invocation with --path-prefix-map OLD=NEW (both forms) -> byte-identical to relative build
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc \
    --path-prefix-map "$DIR_A/=" \
    --kdbg "$SCRATCH/pmap_a.kdbg" --map "$SCRATCH/pmap_a.map" --list "$SCRATCH/pmap_a.list" \
    "$DIR_A/main.asm" -o "$SCRATCH/pmap_a.bin"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc \
    --path-prefix-map="$DIR_B/=" \
    --kdbg "$SCRATCH/pmap_b.kdbg" --map "$SCRATCH/pmap_b.map" --list "$SCRATCH/pmap_b.list" \
    "$DIR_B/main.asm" -o "$SCRATCH/pmap_b.bin"
cmp "$SCRATCH/pmap_a.kdbg" "$SCRATCH/pmap_b.kdbg"
cmp "$SCRATCH/pmap_a.kdbg" "$SCRATCH/rel_a.kdbg"
cmp "$SCRATCH/pmap_a.map"  "$SCRATCH/pmap_b.map"
cmp "$SCRATCH/pmap_a.list" "$SCRATCH/pmap_b.list"
cmp "$SCRATCH/pmap_a.bin"  "$SCRATCH/rel_a.bin"
echo "PASS: --path-prefix-map produces byte-identical .kdbg/.map/.list across different absolute dirs"

# 6c. Repeatable --path-prefix-map (last match wins + directory boundary check)
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc \
    --path-prefix-map "$SCRATCH/checkout_alpha=wrong" \
    --path-prefix-map "$SCRATCH/checkout_alpha/proj=src" \
    --path-prefix-map "$SCRATCH/checkout_alpha/pr=badboundary" \
    --kdbg "$SCRATCH/pmap_multi.kdbg" --map "$SCRATCH/pmap_multi.map" --list "$SCRATCH/pmap_multi.list" \
    "$DIR_A/main.asm" -o "$SCRATCH/pmap_multi.bin"
kdb_assert_grep_file "$SCRATCH/pmap_multi.map" "src/main.asm"
kdb_assert_grep_file "$SCRATCH/pmap_multi.map" "src/lib.asm"
kdb_assert_grep_file "$SCRATCH/pmap_multi.list" "src/main.asm"
if grep -qE "wrong|badboundary|$SCRATCH" "$SCRATCH/pmap_multi.map" "$SCRATCH/pmap_multi.list" "$SCRATCH/pmap_multi.kdbg"; then
    echo "FAIL: repeatable --path-prefix-map precedence or boundary check failed"
    exit 1
fi
echo "PASS: repeatable --path-prefix-map (last match wins + directory boundary)"

echo "=== 7. Defogger source search path (-d, dir, .kdbg dir, CWD) & content_hash verification ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 --gc -I "$ROOT" "$ROOT/tools/defogger/main.asm" -o "$SCRATCH/defogger"
chmod +x "$SCRATCH/defogger"

EMPTY_CWD="$SCRATCH/empty_cwd"
RUN_DIR="$SCRATCH/run_dir"
KDBG_DIR="$SCRATCH/defoggerg_dir_test"
BAD_DIR="$SCRATCH/bad_src_dir"
mkdir -p "$EMPTY_CWD" "$RUN_DIR" "$KDBG_DIR" "$BAD_DIR"
cp "$SCRATCH/pmap_a.kdbg" "$RUN_DIR/app.kdbg"
cp "$SCRATCH/pmap_a.kdbg" "$KDBG_DIR/app.kdbg"
cp "$DIR_A/main.asm" "$KDBG_DIR/main.asm"

# 7a. Resolve via -d <dir>
OUT_D="$(cd "$EMPTY_CWD" && nice -n 10 "$SCRATCH/defogger" -g "$RUN_DIR/app.kdbg" -d "$DIR_A" -ex "list main.asm:1" -ex "quit")"
echo "$OUT_D" | grep -q "1 |" || { echo "FAIL: -d <dir> failed to list main.asm"; echo "$OUT_D"; exit 1; }

# 7b. Resolve via REPL 'dir <dir>' command
OUT_DIRCMD="$(cd "$EMPTY_CWD" && nice -n 10 "$SCRATCH/defogger" -g "$RUN_DIR/app.kdbg" -ex "dir $DIR_A" -ex "dir" -ex "list lib.asm:1" -ex "quit")"
echo "$OUT_DIRCMD" | grep -q "source dir: $DIR_A" || { echo "FAIL: dir command output missing"; echo "$OUT_DIRCMD"; exit 1; }
echo "$OUT_DIRCMD" | grep -q "1 |" || { echo "FAIL: dir command failed to resolve lib.asm"; echo "$OUT_DIRCMD"; exit 1; }

# 7c. Resolve via .kdbg directory (no -d, empty CWD)
OUT_KDIR="$(cd "$EMPTY_CWD" && nice -n 10 "$SCRATCH/defogger" -g "$KDBG_DIR/app.kdbg" -ex "list main.asm:1" -ex "quit")"
echo "$OUT_KDIR" | grep -q "1 |" || { echo "FAIL: .kdbg dir resolution failed"; echo "$OUT_KDIR"; exit 1; }

# 7d. Resolve via CWD (no -d, .kdbg in separate dir)
OUT_CWD="$(cd "$DIR_A" && nice -n 10 "$SCRATCH/defogger" -g "$RUN_DIR/app.kdbg" -ex "list main.asm:1" -ex "quit")"
echo "$OUT_CWD" | grep -q "1 |" || { echo "FAIL: CWD resolution failed"; echo "$OUT_CWD"; exit 1; }

# 7e. Content-hash mismatch -> explicit warning, never silently show wrong source
printf '; TAMPERED_WRONG_SOURCE\n' > "$BAD_DIR/main.asm"
OUT_BAD="$(cd "$EMPTY_CWD" && nice -n 10 "$SCRATCH/defogger" -g "$RUN_DIR/app.kdbg" -d "$BAD_DIR" -ex "list main.asm:1" -ex "quit")"
echo "$OUT_BAD" | grep -q "warning: source content_hash mismatch" || { echo "FAIL: missing content_hash mismatch warning"; echo "$OUT_BAD"; exit 1; }
if echo "$OUT_BAD" | grep -q "TAMPERED_WRONG_SOURCE"; then
    echo "FAIL: defogger displayed tampered source despite content_hash mismatch"
    echo "$OUT_BAD"
    exit 1
fi

# 7f. Mismatched first dir falls through to hash-verified second dir
OUT_FALLBACK="$(cd "$EMPTY_CWD" && nice -n 10 "$SCRATCH/defogger" -g "$RUN_DIR/app.kdbg" -d "$BAD_DIR" -d "$DIR_A" -ex "list main.asm:1" -ex "quit")"
echo "$OUT_FALLBACK" | grep -q "1 |" || { echo "FAIL: fallback to second -d dir failed"; echo "$OUT_FALLBACK"; exit 1; }
if echo "$OUT_FALLBACK" | grep -q "TAMPERED_WRONG_SOURCE"; then
    echo "FAIL: defogger displayed tampered source on fallback"
    exit 1
fi
echo "PASS: defogger source search path (-d, dir, .kdbg dir, CWD) and content_hash mismatch warning verified"
