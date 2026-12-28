#!/usr/bin/env bash
# Comprehensive 6-ABI & Dual-Arch Verification Suite for std/storage/spk.hydro & std/storage/sidx.hydro
# Verifies:
#   1. Zero-byte-on-import & Layer-1 freestanding (0 syscalls, 0 std/os/, 0 pin-clobbers) across all 6 ABIs
#   2. Strict 6-ABI --check-unemitted --std-pin --pin-safe --fmt proofs (0 violated, 0 unproven, 0 findings)
#   3. Reproducible Hydro compilation parity (std/storage/{spk,sidx}.hydro -> std/storage/{spk,sidx}.asm)
#   4. Standalone C-ABI object library export (--emit obj) across all 6 ABIs with llvm-readobj verification
#   5. Dual-arch (sysv_x64 native + aapcs64 QEMU) runtime test suite:
#      - Round-trip build/validate/find/slice_raw/read_range (NONE page-aligned, LZ4, ZSTD, tail BLAKE3)
#      - Content-addressed BLAKE3 dedup + spk_find_blob_by_blake3 (hit, miss, invalid args)
#      - Partial mid-blob spk_read_range across 64 KiB chunk boundary
#      - 3-pack SIDX overlay merge (tier 0 base, tier 1 override, tier 3 tombstone) + order determinism
#      - Unaligned +3 byte buffer parse (SPK1 + SIDX + spk_find_blob_by_blake3)
#      - Adversarial & tamper matrix (truncated, unknown flags, bad CRCs, bad tail BLAKE3, overlap, sort, paths)
#      - Audit fixes (600B path, unnormalized/bad-hash validation, dedup codec/align, atomic rollback)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"

TMP="$(mktemp -d /tmp/opencode/test_std_spk.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
ALL6_ARR=(sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64)

echo "=== 1. Zero-Byte-On-Import, Layer-1 Freestanding & Pin-Safety Gate (All 6 ABIs) ==="
cat > "$TMP/imp_spk.asm" <<'EOF'
import "std/storage/spk.hydro" as spk
EOF
cat > "$TMP/imp_sidx.asm" <<'EOF'
import "std/storage/sidx.hydro" as sidx
EOF

for tgt in "${ALL6_ARR[@]}"; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_spk.asm" -o "$TMP/imp_spk_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_spk_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/storage/spk.hydro import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_sidx.asm" -o "$TMP/imp_sidx_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_sidx_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/storage/sidx.hydro import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: spk.asm & sidx.asm emit 0 bytes on import across all 6 ABIs."

python3 - "$ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
pin_pat = re.compile(r'\b(abi\.s5|r15[dwb]?|[xw]28|[xw]18)\b')
sys_pat = re.compile(r'\b(sys_trap|syscall|svc)\b|std/os/')
for rel in ("std/storage/spk.hydro", "std/storage/sidx.hydro"):
    p = os.path.join(root, rel)
    with open(p) as f:
        for i, line in enumerate(f, 1):
            code = line.split("//")[0]
            if pin_pat.search(code):
                print(f"FAIL [pin-safety]: {rel}:{i}: {code.strip()}")
                sys.exit(1)
            if sys_pat.search(code):
                print(f"FAIL [freestanding]: {rel}:{i}: {code.strip()}")
                sys.exit(1)
PY
echo "PASS: Layer-1 freestanding (0 syscalls, 0 std/os/) and pin-safe (0 abi.s5/r15/x28/x18)."

echo "=== 2. 6-ABI --check-unemitted --std-pin --pin-safe --fmt Proofs ==="
for mod in std/storage/spk.hydro std/storage/sidx.hydro; do
	echo "--- $mod ---"
	out=$("$SAPPHIRE" check --target "$ALL6" --check-unemitted --std-pin --pin-safe --fmt "$ROOT/$mod" 2>&1)
	printf '%s\n' "$out"
	if printf '%s\n' "$out" | grep -qE '([1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings|error:)'; then
		echo "FAIL: 6-ABI check failed for $mod"
		exit 1
	fi
done

"$HYDRO" check "$ROOT/std/storage/spk.hydro" >/dev/null
"$HYDRO" check "$ROOT/std/storage/sidx.hydro" >/dev/null
echo "PASS: 0 violated, 0 unproven, 0 findings across all 6 ABIs + hydro check ok."

echo "=== 3. Reproducible Hydro Compilation Parity ==="
"$HYDRO" compile --reproducible "$ROOT/std/storage/spk.hydro" -o "$TMP/spk_repro.asm"
"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/spk_repro.asm" >/dev/null
cmp "$ROOT/std/storage/spk.hydro" "$TMP/spk_repro.asm"
"$HYDRO" compile --reproducible "$ROOT/std/storage/sidx.hydro" -o "$TMP/sidx_repro.asm"
"$SAPPHIRE" advise --target sysv_x64 --fmt --fix "$TMP/sidx_repro.asm" >/dev/null
cmp "$ROOT/std/storage/sidx.hydro" "$TMP/sidx_repro.asm"
echo "PASS: Reproducible Hydro compilation matches std/storage/{spk,sidx}.asm byte-for-byte."

echo "=== 4. Standalone C-ABI Object Library Export (--emit obj across all 6 ABIs) ==="
cat > "$TMP/spk_cabi_lib.asm" <<'EOF'
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/storage/spk.hydro" as spk
import "std/storage/sidx.hydro" as sidx

export spk_corphish_qlog_for_chunk, function
export spk_corphish_dec_scratch, function
export spk_corphish_enc_scratch, function
export spk_normalize_path, function
export spk_path_is_normalized, function
export spk_norm_hash64, function
export spk_path_eq_norm, function
export spk_path_hash64_ctx, function
export spk_path_hash64, function
export spk_validate, function
export spk_get_dir, function
export spk_get_blob, function
export spk_find, function
export spk_find_blob_by_blake3, function
export spk_slice_raw, function
export spk_read_range, function
export spk_build_init, function
export spk_build_add, function
export spk_build_add_tombstone, function
export spk_build_finish, function
export sidx_merge, function
export sidx_validate, function
export sidx_find, function

alias spk_corphish_qlog_for_chunk = spk.spk_corphish_qlog_for_chunk
alias spk_corphish_dec_scratch    = spk.spk_corphish_dec_scratch
alias spk_corphish_enc_scratch    = spk.spk_corphish_enc_scratch
alias spk_normalize_path          = spk.spk_normalize_path
alias spk_path_is_normalized  = spk.spk_path_is_normalized
alias spk_norm_hash64         = spk.spk_norm_hash64
alias spk_path_eq_norm        = spk.spk_path_eq_norm
alias spk_path_hash64_ctx     = spk.spk_path_hash64_ctx
alias spk_path_hash64         = spk.spk_path_hash64
alias spk_validate            = spk.spk_validate
alias spk_get_dir             = spk.spk_get_dir
alias spk_get_blob            = spk.spk_get_blob
alias spk_find                = spk.spk_find
alias spk_find_blob_by_blake3 = spk.spk_find_blob_by_blake3
alias spk_slice_raw           = spk.spk_slice_raw
alias spk_read_range          = spk.spk_read_range
alias spk_build_init          = spk.spk_build_init
alias spk_build_add           = spk.spk_build_add
alias spk_build_add_tombstone = spk.spk_build_add_tombstone
alias spk_build_finish        = spk.spk_build_finish
alias sidx_merge              = sidx.sidx_merge
alias sidx_validate           = sidx.sidx_validate
alias sidx_find               = sidx.sidx_find

region text, exec, align=16
	emit_once smem.text
	emit_once crc32c.text
	emit_once blake3.text
	emit_once lz4.text
	emit_once zstd.text
	emit_once crph.text
	emit_once spk.text
	emit_once sidx.text
	align 16
	emit_once crph.rodata
	emit_once crc32c.rodata
end
EOF

for tgt in "${ALL6_ARR[@]}"; do
	case "$tgt" in
		win64_*) ext="obj" ;;
		*)       ext="o" ;;
	esac
	out_obj="$TMP/libspk_${tgt}.${ext}"
	"$SAPPHIRE" build --target "$tgt" --emit obj "$TMP/spk_cabi_lib.asm" -o "$out_obj"
	sz=$(wc -c < "$out_obj")
	if command -v llvm-readobj >/dev/null 2>&1; then
		llvm-readobj --file-header --sections --symbols "$out_obj" > "$TMP/readobj_${tgt}.txt"
		case "$tgt" in
			sysv_x64)
				grep -q "Format: elf64-x86-64" "$TMP/readobj_${tgt}.txt"
				grep -q "Type: Relocatable" "$TMP/readobj_${tgt}.txt"
				sym_pfx=""
				;;
			aapcs64)
				grep -q "Format: elf64-littleaarch64" "$TMP/readobj_${tgt}.txt"
				grep -q "Type: Relocatable" "$TMP/readobj_${tgt}.txt"
				sym_pfx=""
				;;
			darwin_a64)
				grep -q "Format: Mach-O arm64" "$TMP/readobj_${tgt}.txt"
				grep -q "FileType: Relocatable" "$TMP/readobj_${tgt}.txt"
				sym_pfx="_"
				;;
			darwin_x64)
				grep -q "Format: Mach-O 64-bit x86-64" "$TMP/readobj_${tgt}.txt"
				grep -q "FileType: Relocatable" "$TMP/readobj_${tgt}.txt"
				sym_pfx="_"
				;;
			win64_x64)
				grep -q "Format: COFF-x86-64" "$TMP/readobj_${tgt}.txt"
				sym_pfx=""
				;;
			win64_a64)
				grep -q "Format: COFF-ARM64" "$TMP/readobj_${tgt}.txt"
				sym_pfx=""
				;;
		esac
		for sym in spk_corphish_qlog_for_chunk spk_corphish_dec_scratch spk_corphish_enc_scratch spk_validate spk_find spk_find_blob_by_blake3 spk_slice_raw spk_read_range spk_build_init spk_build_add spk_build_finish sidx_merge sidx_validate sidx_find; do
			if ! grep -q "Name: ${sym_pfx}${sym}" "$TMP/readobj_${tgt}.txt"; then
				echo "FAIL: missing exported symbol ${sym_pfx}${sym} in $out_obj"
				exit 1
			fi
		done
		printf "  [PASS] %-11s -> %7d bytes (verified via llvm-readobj)\n" "$tgt" "$sz"
	else
		printf "  [PASS] %-11s -> %7d bytes (llvm-readobj not installed)\n" "$tgt" "$sz"
	fi
done

echo "=== 5. Dual-Arch Runtime Suite (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/test_spk_core.hydro" <<'EOF'
// Dual-arch SPK1 + SIDX Runtime Verification Suite
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/storage/spk.hydro" as spk
import "std/storage/sidx.hydro" as sidx

export struct TestArena
    crph_vg_stored:    u64
    crph_wg_stored:    u64
    crph_seek_stored:  u64
    pack_a:            [262144]u8  // 256 KiB
    pack_b:            [65536]u8   // 64 KiB
    pack_c:            [65536]u8   // 64 KiB
    pack_mut:          [262144]u8  // 256 KiB (+3 unaligned & tamper buffer)
    pack_crph:         [524288]u8  // 512 KiB Corphish archive buffer
    sidx_a:            [65536]u8   // 64 KiB
    sidx_b:            [65536]u8   // 64 KiB
    work:              [2097152]u8 // 2 MiB builder/merge/codec scratch (covers Endeavor)
    scratch:           [524288]u8  // 512 KiB decompress/validate scratch
    src_big:           [81920]u8   // 80 KiB (> 64 KiB multi-chunk test payload)
    src_zstd:          [16384]u8   // 16 KiB ZSTD test payload
    src_raw:           [1024]u8    // 1 KiB NONE page-aligned payload
    src_crph:          [163840]u8  // 160 KiB (> 128 KiB, 3 quanta @ 64 KiB)
    out_buf:           [81920]u8   // 80 KiB readback buffer
    out_crph:          [163840]u8  // 160 KiB Corphish readback buffer
end

region text

function fill_pattern(dst: *u8, len: usize, seed: u32)
    local i: usize = 0
    while i < len do
        local blk: u32 = ((i >> 4) as u32) + seed
        local lane: u32 = (i & 15) as u32
        local v: u8 = ((blk & 0x3F) + (lane * 3)) as u8
        if (i & 63) == 0 then
            v = ((i >> 8) as u8) ^ ((seed & 0xFF) as u8)
        end
        dst[i] = v
        i = i + 1
    end
end

function fill_str4(dst: *u8, a0: u8, a1: u8, a2: u8, a3: u8)
    dst[0] = a0
    dst[1] = a1
    dst[2] = a2
    dst[3] = a3
end

function build_main_pack(a: *TestArena, out_len: *usize): i32
    fill_pattern((&a.src_raw[0]) as *u8, 1024, 11)
    fill_pattern((&a.src_big[0]) as *u8, 81920, 29)
    fill_pattern((&a.src_zstd[0]) as *u8, 16384, 53)

    local cfg: spk.SpkBuildConfig
    local _z = smem.zero((&cfg) as *u8, sizeof(spk.SpkBuildConfig))
    cfg.out_buf = (&a.pack_a[0]) as *u8
    cfg.out_cap = 262144
    cfg.work_buf = (&a.work[0]) as *u8
    cfg.work_cap = 262144
    cfg.max_entries = 16
    cfg.max_blobs = 16
    cfg.max_chunks = 32
    cfg.strings_cap = 1024
    cfg.flags = spk.SPK_F_CONTENT_DEDUP | spk.SPK_F_MMAP_ALIGNED | spk.SPK_F_HAS_TAIL_DIGEST
    cfg.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg.pack_tier = 0
    cfg.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg.default_codec = spk.SPK_COMP_LZ4

    local b: spk.SpkBuilder
    local err: i32 = spk.spk_build_init(&b, &cfg)
    if err ~= spk.SPK_OK then
        return 101
    end

    // Entry 1: "data/raw.bin" (NONE, page-aligned)
    local p1: [12]u8
    p1[0] = 100; p1[1] = 97; p1[2] = 116; p1[3] = 97; p1[4] = 47
    p1[5] = 114; p1[6] = 97; p1[7] = 119; p1[8] = 46; p1[9] = 98; p1[10] = 105; p1[11] = 110
    local r1: spk.SpkBuildAddReq
    _z = smem.zero((&r1) as *u8, sizeof(spk.SpkBuildAddReq))
    r1.path = (&p1[0]) as *const u8
    r1.path_len = 12
    r1.payload = (&a.src_raw[0]) as *const u8
    r1.payload_len = 1024
    r1.asset_magic_kind = 1
    r1.codec = spk.SPK_COMP_NONE
    r1.align_page = 1
    err = spk.spk_build_add(&b, &r1)
    if err ~= spk.SPK_OK then
        return 102
    end

    // Entry 2: "DATA\\DUP.BIN" (exact duplicate of src_raw -> must deduplicate to same SpkBlobEntry)
    local p2: [12]u8
    p2[0] = 68; p2[1] = 65; p2[2] = 84; p2[3] = 65; p2[4] = 92
    p2[5] = 68; p2[6] = 85; p2[7] = 80; p2[8] = 46; p2[9] = 66; p2[10] = 73; p2[11] = 78
    local r2: spk.SpkBuildAddReq
    _z = smem.zero((&r2) as *u8, sizeof(spk.SpkBuildAddReq))
    r2.path = (&p2[0]) as *const u8
    r2.path_len = 12
    r2.payload = (&a.src_raw[0]) as *const u8
    r2.payload_len = 1024
    r2.asset_magic_kind = 1
    r2.codec = spk.SPK_COMP_NONE
    r2.align_page = 1
    err = spk.spk_build_add(&b, &r2)
    if err ~= spk.SPK_OK then
        return 103
    end

    // Entry 3: "mesh/big.lz4" (80 KiB multi-chunk LZ4)
    local p3: [12]u8
    p3[0] = 109; p3[1] = 101; p3[2] = 115; p3[3] = 104; p3[4] = 47
    p3[5] = 98; p3[6] = 105; p3[7] = 103; p3[8] = 46; p3[9] = 108; p3[10] = 122; p3[11] = 52
    local r3: spk.SpkBuildAddReq
    _z = smem.zero((&r3) as *u8, sizeof(spk.SpkBuildAddReq))
    r3.path = (&p3[0]) as *const u8
    r3.path_len = 12
    r3.payload = (&a.src_big[0]) as *const u8
    r3.payload_len = 81920
    r3.asset_magic_kind = 2
    r3.codec = spk.SPK_COMP_LZ4
    r3.align_page = 0
    err = spk.spk_build_add(&b, &r3)
    if err ~= spk.SPK_OK then
        return 104
    end

    // Entry 4: "tex/a.zst" (16 KiB ZSTD)
    local p4: [9]u8
    p4[0] = 116; p4[1] = 101; p4[2] = 120; p4[3] = 47
    p4[4] = 97; p4[5] = 46; p4[6] = 122; p4[7] = 115; p4[8] = 116
    local r4: spk.SpkBuildAddReq
    _z = smem.zero((&r4) as *u8, sizeof(spk.SpkBuildAddReq))
    r4.path = (&p4[0]) as *const u8
    r4.path_len = 9
    r4.payload = (&a.src_zstd[0]) as *const u8
    r4.payload_len = 16384
    r4.asset_magic_kind = 3
    r4.codec = spk.SPK_COMP_ZSTD
    r4.align_page = 0
    err = spk.spk_build_add(&b, &r4)
    if err ~= spk.SPK_OK then
        return 105
    end

    err = spk.spk_build_finish(&b, out_len)
    if err ~= spk.SPK_OK then
        return 106
    end
    return 0
end

// ---- Test 1: Multi-entry round-trip + BLAKE3 deduplication + spk_find_blob_by_blake3 + zero-copy raw slice ----
export function test_roundtrip_and_dedup(a: *TestArena): i32
    local pack_len: usize = 0
    local berr: i32 = build_main_pack(a, &pack_len)
    if berr ~= 0 then
        return berr
    end

    local arch: spk.SpkArchive
    local err: i32 = spk.spk_validate((&a.pack_a[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144)
    if err ~= spk.SPK_OK then
        return 110
    end

    if arch.hdr.dir_count ~= 4 or arch.meta.blob_count ~= 3 then
        return 111
    end

    local p_raw: [12]u8
    p_raw[0] = 100; p_raw[1] = 97; p_raw[2] = 116; p_raw[3] = 97; p_raw[4] = 47
    p_raw[5] = 114; p_raw[6] = 97; p_raw[7] = 119; p_raw[8] = 46; p_raw[9] = 98; p_raw[10] = 105; p_raw[11] = 110
    local p_dup: [12]u8
    p_dup[0] = 100; p_dup[1] = 97; p_dup[2] = 116; p_dup[3] = 97; p_dup[4] = 47
    p_dup[5] = 100; p_dup[6] = 117; p_dup[7] = 112; p_dup[8] = 46; p_dup[9] = 98; p_dup[10] = 105; p_dup[11] = 110

    local idx_raw: u32 = 0
    local idx_dup: u32 = 0
    if spk.spk_find(&arch, (&p_raw[0]) as *const u8, 12, &idx_raw) ~= spk.SPK_OK then
        return 112
    end
    if spk.spk_find(&arch, (&p_dup[0]) as *const u8, 12, &idx_dup) ~= spk.SPK_OK then
        return 113
    end

    local d_raw: spk.SpkDirEntry
    local d_dup: spk.SpkDirEntry
    if spk.spk_get_dir(&arch, idx_raw, &d_raw) ~= spk.SPK_OK then
        return 114
    end
    if spk.spk_get_dir(&arch, idx_dup, &d_dup) ~= spk.SPK_OK then
        return 115
    end
    if d_raw.blob_index ~= d_dup.blob_index then
        return 116
    end

    // Zero-copy raw slice on NONE entry
    local slice_ptr: *const u8 = nil
    local slice_len: usize = 0
    if spk.spk_slice_raw(&arch, idx_raw, &slice_ptr, &slice_len) ~= spk.SPK_OK then
        return 117
    end
    if slice_len ~= 1024 or not smem.eq(slice_ptr, (&a.src_raw[0]) as *const u8, 1024) then
        return 118
    end

    // Verify page-aligned flag & offset
    local b_raw: spk.SpkBlobEntry
    if spk.spk_get_blob(&arch, d_raw.blob_index, &b_raw) ~= spk.SPK_OK then
        return 119
    end
    if (b_raw.flags & spk.SPK_BLOB_F_PAGE_ALIGNED) == 0 or (b_raw.payload_off & 4095) ~= 0 then
        return 120
    end

    // Verify full ZSTD entry readback & that spk_slice_raw rejects compressed blob
    local p_zst: [9]u8
    p_zst[0] = 116; p_zst[1] = 101; p_zst[2] = 120; p_zst[3] = 47
    p_zst[4] = 97; p_zst[5] = 46; p_zst[6] = 122; p_zst[7] = 115; p_zst[8] = 116
    local idx_zst: u32 = 0
    if spk.spk_find(&arch, (&p_zst[0]) as *const u8, 9, &idx_zst) ~= spk.SPK_OK then
        return 121
    end
    if spk.spk_slice_raw(&arch, idx_zst, &slice_ptr, &slice_len) ~= spk.SPK_ERR_UNSUPPORTED then
        return 122
    end
    local rreq: spk.SpkReadRange
    rreq.dir_idx = idx_zst
    rreq._pad0 = 0
    rreq.off = 0
    rreq.dst = (&a.out_buf[0]) as *u8
    rreq.len = 16384
    rreq.scratch = (&a.scratch[0]) as *u8
    rreq.scratch_cap = 262144
    if spk.spk_read_range(&arch, &rreq) ~= spk.SPK_OK then
        return 123
    end
    if not smem.eq((&a.out_buf[0]) as *const u8, (&a.src_zstd[0]) as *const u8, 16384) then
        return 124
    end

    // Content-addressed BLAKE3-256 lookup via spk_find_blob_by_blake3
    local h_raw: [32]u8
    local h_zst: [32]u8
    local h_miss: [32]u8
    blake3.hash((&a.src_raw[0]) as *const u8, 1024, (&h_raw[0]) as *u8, 32)
    blake3.hash((&a.src_zstd[0]) as *const u8, 16384, (&h_zst[0]) as *u8, 32)
    local _z = smem.copy((&h_miss[0]) as *u8, (&h_raw[0]) as *const u8, 32)
    h_miss[0] = h_miss[0] ^ 0xFF

    local found_bi: u32 = 99
    if spk.spk_find_blob_by_blake3(&arch, (&h_raw[0]) as *const u8, &found_bi) ~= spk.SPK_OK then
        return 125
    end
    if found_bi ~= d_raw.blob_index then
        return 126
    end

    local d_zst: spk.SpkDirEntry
    if spk.spk_get_dir(&arch, idx_zst, &d_zst) ~= spk.SPK_OK then
        return 127
    end
    if spk.spk_find_blob_by_blake3(&arch, (&h_zst[0]) as *const u8, &found_bi) ~= spk.SPK_OK then
        return 128
    end
    if found_bi ~= d_zst.blob_index then
        return 129
    end

    if spk.spk_find_blob_by_blake3(&arch, (&h_miss[0]) as *const u8, &found_bi) ~= spk.SPK_ERR_NOT_FOUND then
        return 130
    end
    if spk.spk_find_blob_by_blake3(nil, (&h_raw[0]) as *const u8, &found_bi) ~= spk.SPK_ERR_INVAL then
        return 131
    end
    if spk.spk_find_blob_by_blake3(&arch, nil, &found_bi) ~= spk.SPK_ERR_INVAL then
        return 132
    end
    if spk.spk_find_blob_by_blake3(&arch, (&h_raw[0]) as *const u8, nil) ~= spk.SPK_ERR_INVAL then
        return 133
    end

    return 0
end

// ---- Test 2: Partial mid-blob spk_read_range spanning 64 KiB chunk boundary (off=65500, len=128) ----
export function test_chunk_boundary_range(a: *TestArena): i32
    local pack_len: usize = 0
    local berr: i32 = build_main_pack(a, &pack_len)
    if berr ~= 0 then
        return berr
    end

    local arch: spk.SpkArchive
    if spk.spk_validate((&a.pack_a[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 201
    end

    local p_big: [12]u8
    p_big[0] = 109; p_big[1] = 101; p_big[2] = 115; p_big[3] = 104; p_big[4] = 47
    p_big[5] = 98; p_big[6] = 105; p_big[7] = 103; p_big[8] = 46; p_big[9] = 108; p_big[10] = 122; p_big[11] = 52
    local idx_big: u32 = 0
    if spk.spk_find(&arch, (&p_big[0]) as *const u8, 12, &idx_big) ~= spk.SPK_OK then
        return 202
    end

    local d_big: spk.SpkDirEntry
    local b_big: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_big, &d_big) ~= spk.SPK_OK then
        return 203
    end
    if spk.spk_get_blob(&arch, d_big.blob_index, &b_big) ~= spk.SPK_OK then
        return 204
    end
    if b_big.chunk_count ~= 2 then
        return 205
    end

    local req: spk.SpkReadRange
    req.dir_idx = idx_big
    req._pad0 = 0
    req.off = 65500
    req.dst = (&a.out_buf[0]) as *u8
    req.len = 128
    req.scratch = (&a.scratch[0]) as *u8
    req.scratch_cap = 262144
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then
        return 206
    end
    local exp_p: *const u8 = ((&a.src_big[0]) as usize + 65500) as *const u8
    if not smem.eq((&a.out_buf[0]) as *const u8, exp_p, 128) then
        return 207
    end

    req.off = 0
    req.len = 81920
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then
        return 208
    end
    if not smem.eq((&a.out_buf[0]) as *const u8, (&a.src_big[0]) as *const u8, 81920) then
        return 209
    end

    return 0
end

// ---- Test 3: 3-pack SIDX overlay merge (tier 0 base, tier 1 override, tier 3 tombstone) ----
export function test_sidx_overlay_merge(a: *TestArena): i32
    local p_base: [8]u8
    local p_over: [8]u8
    local p_kill: [8]u8
    local p_mod3: [8]u8
    fill_str4((&p_base[0]) as *u8, 97, 47, 98, 97);   fill_str4((&p_base[4]) as *u8, 115, 101, 46, 120)
    fill_str4((&p_over[0]) as *u8, 97, 47, 111, 118); fill_str4((&p_over[4]) as *u8, 101, 114, 46, 120)
    fill_str4((&p_kill[0]) as *u8, 97, 47, 107, 105); fill_str4((&p_kill[4]) as *u8, 108, 108, 46, 120)
    fill_str4((&p_mod3[0]) as *u8, 97, 47, 109, 111); fill_str4((&p_mod3[4]) as *u8, 100, 51, 46, 120)

    local v_base: [8]u8
    local v_over0: [8]u8
    local v_over1: [8]u8
    local v_kill0: [8]u8
    local v_mod3: [8]u8
    fill_str4((&v_base[0]) as *u8,  66, 65, 83, 69); fill_str4((&v_base[4]) as *u8,  95, 48, 48, 48)
    fill_str4((&v_over0[0]) as *u8, 79, 86, 69, 82); fill_str4((&v_over0[4]) as *u8, 95, 84, 48, 33)
    fill_str4((&v_over1[0]) as *u8, 79, 86, 69, 82); fill_str4((&v_over1[4]) as *u8, 95, 84, 49, 33)
    fill_str4((&v_kill0[0]) as *u8, 75, 73, 76, 76); fill_str4((&v_kill0[4]) as *u8, 95, 77, 69, 33)
    fill_str4((&v_mod3[0]) as *u8,  77, 79, 68, 95); fill_str4((&v_mod3[4]) as *u8,  84, 51, 33, 33)

    local cfg: spk.SpkBuildConfig
    local _z = smem.zero((&cfg) as *u8, sizeof(spk.SpkBuildConfig))
    cfg.out_buf = (&a.pack_a[0]) as *u8
    cfg.out_cap = 262144
    cfg.work_buf = (&a.work[0]) as *u8
    cfg.work_cap = 262144
    cfg.max_entries = 8
    cfg.max_blobs = 8
    cfg.max_chunks = 8
    cfg.strings_cap = 256
    cfg.flags = spk.SPK_F_CONTENT_DEDUP
    cfg.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg.pack_tier = 0
    cfg.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg.default_codec = spk.SPK_COMP_NONE

    local b0: spk.SpkBuilder
    if spk.spk_build_init(&b0, &cfg) ~= spk.SPK_OK then return 301 end
    local r: spk.SpkBuildAddReq
    _z = smem.zero((&r) as *u8, sizeof(spk.SpkBuildAddReq))
    r.path = (&p_base[0]) as *const u8; r.path_len = 8; r.payload = (&v_base[0]) as *const u8; r.payload_len = 8
    if spk.spk_build_add(&b0, &r) ~= spk.SPK_OK then return 302 end
    r.path = (&p_over[0]) as *const u8; r.payload = (&v_over0[0]) as *const u8
    if spk.spk_build_add(&b0, &r) ~= spk.SPK_OK then return 303 end
    r.path = (&p_kill[0]) as *const u8; r.payload = (&v_kill0[0]) as *const u8
    if spk.spk_build_add(&b0, &r) ~= spk.SPK_OK then return 304 end
    local len0: usize = 0
    if spk.spk_build_finish(&b0, &len0) ~= spk.SPK_OK then return 305 end

    cfg.out_buf = (&a.pack_b[0]) as *u8
    cfg.out_cap = 65536
    cfg.pack_tier = 1
    local b1: spk.SpkBuilder
    if spk.spk_build_init(&b1, &cfg) ~= spk.SPK_OK then return 306 end
    r.path = (&p_over[0]) as *const u8; r.payload = (&v_over1[0]) as *const u8
    if spk.spk_build_add(&b1, &r) ~= spk.SPK_OK then return 307 end
    local len1: usize = 0
    if spk.spk_build_finish(&b1, &len1) ~= spk.SPK_OK then return 308 end

    cfg.out_buf = (&a.pack_c[0]) as *u8
    cfg.out_cap = 65536
    cfg.pack_tier = 3
    local b2: spk.SpkBuilder
    if spk.spk_build_init(&b2, &cfg) ~= spk.SPK_OK then return 309 end
    if spk.spk_build_add_tombstone(&b2, (&p_kill[0]) as *const u8, 8) ~= spk.SPK_OK then return 310 end
    r.path = (&p_mod3[0]) as *const u8; r.payload = (&v_mod3[0]) as *const u8
    if spk.spk_build_add(&b2, &r) ~= spk.SPK_OK then return 311 end
    local len2: usize = 0
    if spk.spk_build_finish(&b2, &len2) ~= spk.SPK_OK then return 312 end

    local arch0: spk.SpkArchive
    local arch1: spk.SpkArchive
    local arch2: spk.SpkArchive
    if spk.spk_validate((&a.pack_a[0]) as *const u8, len0, &arch0, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then return 313 end
    if spk.spk_validate((&a.pack_b[0]) as *const u8, len1, &arch1, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then return 314 end
    if spk.spk_validate((&a.pack_c[0]) as *const u8, len2, &arch2, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then return 315 end

    local n0: [8]u8; fill_str4((&n0[0]) as *u8, 98, 97, 115, 101);  fill_str4((&n0[4]) as *u8, 46, 115, 112, 107)
    local n1: [8]u8; fill_str4((&n1[0]) as *u8, 111, 118, 101, 114); fill_str4((&n1[4]) as *u8, 46, 115, 112, 107)
    local n2: [8]u8; fill_str4((&n2[0]) as *u8, 109, 111, 100, 51);  fill_str4((&n2[4]) as *u8, 46, 115, 112, 107)

    local inputs: [3]sidx.SidxPackInput
    _z = smem.zero((&inputs[0]) as *u8, sizeof(sidx.SidxPackInput) * 3)
    inputs[0].arch = &arch2; inputs[0].name_ptr = (&n2[0]) as *const u8; inputs[0].name_len = 8; inputs[0].priority_tier = 3; inputs[0].sub_order = 0
    inputs[1].arch = &arch0; inputs[1].name_ptr = (&n0[0]) as *const u8; inputs[1].name_len = 8; inputs[1].priority_tier = 0; inputs[1].sub_order = 0
    inputs[2].arch = &arch1; inputs[2].name_ptr = (&n1[0]) as *const u8; inputs[2].name_len = 8; inputs[2].priority_tier = 1; inputs[2].sub_order = 0

    local mreq: sidx.SidxMergeReq
    _z = smem.zero((&mreq) as *u8, sizeof(sidx.SidxMergeReq))
    mreq.packs = (&inputs[0]) as *const sidx.SidxPackInput
    mreq.pack_count = 3
    mreq.flags = sidx.SIDX_F_ALLOW_MODS | sidx.SIDX_F_VERIFY_PACKS
    mreq.max_entries = 16
    mreq.strings_cap = 1024
    mreq.page_shift = spk.SPK_PAGE_SHIFT_MIN
    mreq.out_buf = (&a.sidx_a[0]) as *u8
    mreq.out_cap = 65536
    mreq.work_buf = (&a.work[0]) as *u8
    mreq.work_cap = 262144

    local sidx_len: usize = 0
    if sidx.sidx_merge(&mreq, &sidx_len) ~= spk.SPK_OK then return 316 end

    local idx: sidx.SidxIndex
    if sidx.sidx_validate((&a.sidx_a[0]) as *const u8, sidx_len, &idx, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then return 317 end

    if idx.hdr.pack_count ~= 3 or idx.hdr.entry_count ~= 3 then return 318 end

    local se: sidx.SidxEntry
    if sidx.sidx_find(&idx, (&p_kill[0]) as *const u8, 8, &se) ~= spk.SPK_ERR_NOT_FOUND then return 319 end

    if sidx.sidx_find(&idx, (&p_base[0]) as *const u8, 8, &se) ~= spk.SPK_OK then return 320 end
    if se.pack_index ~= 0 then return 321 end

    if sidx.sidx_find(&idx, (&p_over[0]) as *const u8, 8, &se) ~= spk.SPK_OK then return 322 end
    if se.pack_index ~= 1 then return 323 end
    local sp: *const u8 = nil
    local sl: usize = 0
    if spk.spk_slice_raw(&arch1, se.dir_index, &sp, &sl) ~= spk.SPK_OK then return 324 end
    if sl ~= 8 or not smem.eq(sp, (&v_over1[0]) as *const u8, 8) then return 325 end

    if sidx.sidx_find(&idx, (&p_mod3[0]) as *const u8, 8, &se) ~= spk.SPK_OK then return 326 end
    if se.pack_index ~= 2 then return 327 end

    inputs[0].arch = &arch0; inputs[0].name_ptr = (&n0[0]) as *const u8; inputs[0].priority_tier = 0
    inputs[1].arch = &arch1; inputs[1].name_ptr = (&n1[0]) as *const u8; inputs[1].priority_tier = 1
    inputs[2].arch = &arch2; inputs[2].name_ptr = (&n2[0]) as *const u8; inputs[2].priority_tier = 3
    mreq.out_buf = (&a.sidx_b[0]) as *u8
    local sidx_len2: usize = 0
    if sidx.sidx_merge(&mreq, &sidx_len2) ~= spk.SPK_OK then return 328 end
    if sidx_len2 ~= sidx_len or not smem.eq((&a.sidx_a[0]) as *const u8, (&a.sidx_b[0]) as *const u8, sidx_len) then
        return 329
    end

    return 0
end

// ---- Test 4: Unaligned +3 byte buffer parse for both SPK1 and SIDX + spk_find_blob_by_blake3 ----
export function test_unaligned_plus3(a: *TestArena): i32
    local pack_len: usize = 0
    local berr: i32 = build_main_pack(a, &pack_len)
    if berr ~= 0 then return berr end

    local unaligned_spk: *u8 = ((&a.pack_mut[0]) as usize + 3) as *u8
    local _c = smem.copy(unaligned_spk, (&a.pack_a[0]) as *const u8, pack_len)

    local arch: spk.SpkArchive
    if spk.spk_validate(unaligned_spk as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 401
    end

    local p_big: [12]u8
    p_big[0] = 109; p_big[1] = 101; p_big[2] = 115; p_big[3] = 104; p_big[4] = 47
    p_big[5] = 98; p_big[6] = 105; p_big[7] = 103; p_big[8] = 46; p_big[9] = 108; p_big[10] = 122; p_big[11] = 52
    local idx_big: u32 = 0
    if spk.spk_find(&arch, (&p_big[0]) as *const u8, 12, &idx_big) ~= spk.SPK_OK then
        return 402
    end

    local req: spk.SpkReadRange
    req.dir_idx = idx_big
    req._pad0 = 0
    req.off = 65500
    req.dst = (&a.out_buf[0]) as *u8
    req.len = 128
    req.scratch = (&a.scratch[0]) as *u8
    req.scratch_cap = 262144
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then
        return 403
    end
    local exp_p: *const u8 = ((&a.src_big[0]) as usize + 65500) as *const u8
    if not smem.eq((&a.out_buf[0]) as *const u8, exp_p, 128) then
        return 404
    end

    // spk_find_blob_by_blake3 on unaligned +3 archive
    local h_big: [32]u8
    blake3.hash((&a.src_big[0]) as *const u8, 81920, (&h_big[0]) as *u8, 32)
    local d_big: spk.SpkDirEntry
    if spk.spk_get_dir(&arch, idx_big, &d_big) ~= spk.SPK_OK then return 408 end
    local bi_big: u32 = 99
    if spk.spk_find_blob_by_blake3(&arch, (&h_big[0]) as *const u8, &bi_big) ~= spk.SPK_OK then return 409 end
    if bi_big ~= d_big.blob_index then return 410 end

    local n0: [8]u8; fill_str4((&n0[0]) as *u8, 109, 97, 105, 110); fill_str4((&n0[4]) as *u8, 46, 115, 112, 107)
    local pin0: sidx.SidxPackInput
    _c = smem.zero((&pin0) as *u8, sizeof(sidx.SidxPackInput))
    pin0.arch = &arch; pin0.name_ptr = (&n0[0]) as *const u8; pin0.name_len = 8; pin0.priority_tier = 0
    local mreq: sidx.SidxMergeReq
    _c = smem.zero((&mreq) as *u8, sizeof(sidx.SidxMergeReq))
    mreq.packs = &pin0
    mreq.pack_count = 1
    mreq.max_entries = 16
    mreq.strings_cap = 1024
    mreq.page_shift = spk.SPK_PAGE_SHIFT_MIN
    mreq.out_buf = (&a.sidx_a[0]) as *u8
    mreq.out_cap = 65536
    mreq.work_buf = (&a.work[0]) as *u8
    mreq.work_cap = 262144
    local slen: usize = 0
    if sidx.sidx_merge(&mreq, &slen) ~= spk.SPK_OK then return 405 end

    local unaligned_sidx: *u8 = ((&a.sidx_b[0]) as usize + 3) as *u8
    _c = smem.copy(unaligned_sidx, (&a.sidx_a[0]) as *const u8, slen)
    local idx: sidx.SidxIndex
    if sidx.sidx_validate(unaligned_sidx as *const u8, slen, &idx, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 406
    end
    local se: sidx.SidxEntry
    if sidx.sidx_find(&idx, (&p_big[0]) as *const u8, 12, &se) ~= spk.SPK_OK then
        return 407
    end

    return 0
end

// ---- Test 5: Adversarial & Tamper Matrix ----
export function test_adversarial_matrix(a: *TestArena): i32
    local pack_len: usize = 0
    local berr: i32 = build_main_pack(a, &pack_len)
    if berr ~= 0 then return berr end

    local arch: spk.SpkArchive

    // 5z: Truncated buffer (< SpkHeader and len < file_bytes) -> SPK_ERR_INVAL
    if spk.spk_validate((&a.pack_a[0]) as *const u8, 32, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 500
    end
    if spk.spk_validate((&a.pack_a[0]) as *const u8, pack_len - 1, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 521
    end

    // 5a: Unknown SpkHeader.flags bit -> SPK_ERR_INVAL
    local _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    a.pack_mut[8] = a.pack_mut[8] | 0x80
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 501
    end

    // 5b: Bad header_crc32c -> SPK_ERR_CORRUPT
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    a.pack_mut[60] = a.pack_mut[60] ^ 0x01
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_CORRUPT then
        return 502
    end

    // 5c: Bad meta_crc32c -> SPK_ERR_CORRUPT
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    local hdr: spk.SpkHeader
    _c = smem.copy((&hdr) as *u8, (&a.pack_mut[0]) as *const u8, sizeof(spk.SpkHeader))
    local mcrc_off: usize = (hdr.meta_off as usize) + 56
    a.pack_mut[mcrc_off] = a.pack_mut[mcrc_off] ^ 0xFF
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_CORRUPT then
        return 503
    end

    // 5d: Bad tail BLAKE3 -> SPK_ERR_CORRUPT
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    a.pack_mut[pack_len - 1] = a.pack_mut[pack_len - 1] ^ 0x01
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_CORRUPT then
        return 504
    end

    // 5e: Bad chunk_crc32c -> SPK_ERR_CORRUPT on spk_read_range
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    local hdr_e: spk.SpkHeader
    _c = smem.copy((&hdr_e) as *u8, (&a.pack_mut[0]) as *const u8, sizeof(spk.SpkHeader))
    hdr_e.flags = hdr_e.flags & (~spk.SPK_F_HAS_TAIL_DIGEST)
    hdr_e.file_bytes = (pack_len - 32) as u64
    hdr_e.header_crc32c = crc32c.hash((&hdr_e) as *const u8, 60)
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&hdr_e) as *const u8, sizeof(spk.SpkHeader))
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len - 32, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 505
    end
    local p_big: [12]u8
    p_big[0] = 109; p_big[1] = 101; p_big[2] = 115; p_big[3] = 104; p_big[4] = 47
    p_big[5] = 98; p_big[6] = 105; p_big[7] = 103; p_big[8] = 46; p_big[9] = 108; p_big[10] = 122; p_big[11] = 52
    local idx_big: u32 = 0
    if spk.spk_find(&arch, (&p_big[0]) as *const u8, 12, &idx_big) ~= spk.SPK_OK then return 506 end
    local d_big: spk.SpkDirEntry
    local b_big: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_big, &d_big) ~= spk.SPK_OK then return 507 end
    if spk.spk_get_blob(&arch, d_big.blob_index, &b_big) ~= spk.SPK_OK then return 508 end
    a.pack_mut[b_big.payload_off as usize] = a.pack_mut[b_big.payload_off as usize] ^ 0x55
    local rreq: spk.SpkReadRange
    rreq.dir_idx = idx_big; rreq._pad0 = 0; rreq.off = 0; rreq.dst = (&a.out_buf[0]) as *u8
    rreq.len = 64; rreq.scratch = (&a.scratch[0]) as *u8; rreq.scratch_cap = 262144
    if spk.spk_read_range(&arch, &rreq) ~= spk.SPK_ERR_CORRUPT then
        return 509
    end

    // 5f: Overlapping meta / payload bounds -> SPK_ERR_INVAL
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    local hdr_f: spk.SpkHeader
    _c = smem.copy((&hdr_f) as *u8, (&a.pack_mut[0]) as *const u8, sizeof(spk.SpkHeader))
    hdr_f.payload_bytes = (hdr_f.meta_off - hdr_f.payload_off) + 16
    hdr_f.header_crc32c = crc32c.hash((&hdr_f) as *const u8, 60)
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&hdr_f) as *const u8, sizeof(spk.SpkHeader))
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 510
    end

    // 5g: Unsorted path_hash64 directory -> SPK_ERR_INVAL
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    local hdr_g: spk.SpkHeader
    _c = smem.copy((&hdr_g) as *u8, (&a.pack_mut[0]) as *const u8, sizeof(spk.SpkHeader))
    hdr_g.flags = hdr_g.flags & (~spk.SPK_F_HAS_TAIL_DIGEST)
    hdr_g.file_bytes = (pack_len - 32) as u64
    hdr_g.header_crc32c = crc32c.hash((&hdr_g) as *const u8, 60)
    _c = smem.copy((&a.pack_mut[0]) as *u8, (&hdr_g) as *const u8, sizeof(spk.SpkHeader))

    local meta_g: spk.SpkMetaHeader
    local mp_g: *u8 = ((&a.pack_mut[0]) as usize + (hdr_g.meta_off as usize)) as *u8
    _c = smem.copy((&meta_g) as *u8, mp_g as *const u8, sizeof(spk.SpkMetaHeader))
    local d0_p: *u8 = ((&a.pack_mut[0]) as usize + (meta_g.dir_off as usize)) as *u8
    local d1_p: *u8 = ((d0_p as usize) + sizeof(spk.SpkDirEntry)) as *u8
    local tmp_d0: spk.SpkDirEntry
    local tmp_d1: spk.SpkDirEntry
    _c = smem.copy((&tmp_d0) as *u8, d0_p as *const u8, sizeof(spk.SpkDirEntry))
    _c = smem.copy((&tmp_d1) as *u8, d1_p as *const u8, sizeof(spk.SpkDirEntry))
    _c = smem.copy(d0_p, (&tmp_d1) as *const u8, sizeof(spk.SpkDirEntry))
    _c = smem.copy(d1_p, (&tmp_d0) as *const u8, sizeof(spk.SpkDirEntry))

    local z4: u32 = 0
    local mc: u32 = crc32c.update(0, (&meta_g) as *const u8, 56)
    mc = crc32c.update(mc, (&z4) as *const u8, 4)
    mc = crc32c.update(mc, (((&meta_g) as usize) + 60) as *const u8, 4)
    mc = crc32c.update(mc, ((mp_g as usize) + 64) as *const u8, (hdr_g.meta_bytes - 64) as usize)
    meta_g.meta_crc32c = mc
    _c = smem.copy(mp_g, (&meta_g) as *const u8, sizeof(spk.SpkMetaHeader))
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len - 32, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 511
    end

    // 5h: Path traversal & invalid path rejections
    local norm_out: [64]u8
    local bad: [8]u8

    local _0, e0 = spk.spk_normalize_path((&bad[0]) as *const u8, 0, (&norm_out[0]) as *u8, 64)
    if e0 ~= spk.SPK_ERR_INVAL then return 512 end

    bad[0] = 47; bad[1] = 97; bad[2] = 47; bad[3] = 98
    local _1, e1 = spk.spk_normalize_path((&bad[0]) as *const u8, 4, (&norm_out[0]) as *u8, 64)
    if e1 ~= spk.SPK_ERR_INVAL then return 513 end

    bad[0] = 97; bad[1] = 47; bad[2] = 98; bad[3] = 47
    local _2, e2 = spk.spk_normalize_path((&bad[0]) as *const u8, 4, (&norm_out[0]) as *u8, 64)
    if e2 ~= spk.SPK_ERR_INVAL then return 514 end

    bad[0] = 97; bad[1] = 47; bad[2] = 47; bad[3] = 98
    local _3, e3 = spk.spk_normalize_path((&bad[0]) as *const u8, 4, (&norm_out[0]) as *u8, 64)
    if e3 ~= spk.SPK_ERR_INVAL then return 515 end

    bad[0] = 97; bad[1] = 47; bad[2] = 46; bad[3] = 47; bad[4] = 98
    local _4, e4 = spk.spk_normalize_path((&bad[0]) as *const u8, 5, (&norm_out[0]) as *u8, 64)
    if e4 ~= spk.SPK_ERR_INVAL then return 516 end

    bad[0] = 97; bad[1] = 47; bad[2] = 46; bad[3] = 46; bad[4] = 47; bad[5] = 98
    local _5, e5 = spk.spk_normalize_path((&bad[0]) as *const u8, 6, (&norm_out[0]) as *u8, 64)
    if e5 ~= spk.SPK_ERR_INVAL then return 517 end

    bad[0] = 97; bad[1] = 0; bad[2] = 98
    local _6, e6 = spk.spk_normalize_path((&bad[0]) as *const u8, 3, (&norm_out[0]) as *u8, 64)
    if e6 ~= spk.SPK_ERR_INVAL then return 518 end

    bad[0] = 65; bad[1] = 92; bad[2] = 66; bad[3] = 46; bad[4] = 88
    local nlen, e7 = spk.spk_normalize_path((&bad[0]) as *const u8, 5, (&norm_out[0]) as *u8, 64)
    if e7 ~= spk.SPK_OK or nlen ~= 5 then return 519 end
    if norm_out[0] ~= 97 or norm_out[1] ~= 47 or norm_out[2] ~= 98 or norm_out[3] ~= 46 or norm_out[4] ~= 120 then
        return 520
    end

    return 0
end

// ---- Test 6: Audit Fixes (600B path, unnormalized/bad-hash validation, dedup codec/align, atomic rollback) ----
export function test_audit_fixes(a: *TestArena): i32
    local long_path: *u8 = (&a.out_buf[0]) as *u8
    local li: usize = 0
    while li < 600 do
        local m: usize = li - ((li / 5) * 5)
        if m == 0 then
            long_path[li] = 83
        elseif m == 1 then
            long_path[li] = 101
        elseif m == 2 then
            long_path[li] = 103
        elseif m == 3 then
            long_path[li] = 120
        else
            if li == 599 then
                long_path[li] = 97
            else
                long_path[li] = 92
            end
        end
        li = li + 1
    end

    fill_pattern((&a.src_zstd[0]) as *u8, 16384, 77)

    local cfg: spk.SpkBuildConfig
    local _z = smem.zero((&cfg) as *u8, sizeof(spk.SpkBuildConfig))
    cfg.out_buf = (&a.pack_a[0]) as *u8
    cfg.out_cap = 262144
    cfg.work_buf = (&a.work[0]) as *u8
    cfg.work_cap = 262144
    cfg.max_entries = 8
    cfg.max_blobs = 8
    cfg.max_chunks = 16
    cfg.strings_cap = 2048
    cfg.flags = spk.SPK_F_CONTENT_DEDUP | spk.SPK_F_MMAP_ALIGNED
    cfg.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg.pack_tier = 0
    cfg.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg.default_codec = spk.SPK_COMP_ZSTD

    local b: spk.SpkBuilder
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_OK then return 601 end

    local r1: spk.SpkBuildAddReq
    _z = smem.zero((&r1) as *u8, sizeof(spk.SpkBuildAddReq))
    r1.path = long_path as *const u8
    r1.path_len = 600
    r1.payload = (&a.src_zstd[0]) as *const u8
    r1.payload_len = 16384
    r1.codec = spk.SPK_COMP_ZSTD
    r1.align_page = 0
    if spk.spk_build_add(&b, &r1) ~= spk.SPK_OK then return 602 end

    local p_raw: [8]u8
    fill_str4((&p_raw[0]) as *u8, 114, 97, 119, 47); fill_str4((&p_raw[4]) as *u8, 100, 117, 112, 49)
    local r2: spk.SpkBuildAddReq
    _z = smem.zero((&r2) as *u8, sizeof(spk.SpkBuildAddReq))
    r2.path = (&p_raw[0]) as *const u8
    r2.path_len = 8
    r2.payload = (&a.src_zstd[0]) as *const u8
    r2.payload_len = 16384
    r2.codec = spk.SPK_COMP_NONE
    r2.align_page = 1
    if spk.spk_build_add(&b, &r2) ~= spk.SPK_OK then return 603 end

    local p_raw2: [8]u8
    fill_str4((&p_raw2[0]) as *u8, 114, 97, 119, 47); fill_str4((&p_raw2[4]) as *u8, 100, 117, 112, 50)
    r2.path = (&p_raw2[0]) as *const u8
    if spk.spk_build_add(&b, &r2) ~= spk.SPK_OK then return 604 end

    local pack_len: usize = 0
    if spk.spk_build_finish(&b, &pack_len) ~= spk.SPK_OK then return 605 end

    local arch: spk.SpkArchive
    if spk.spk_validate((&a.pack_a[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 606
    end
    if arch.hdr.dir_count ~= 3 or arch.meta.blob_count ~= 2 then
        return 607
    end

    local idx_long: u32 = 0
    if spk.spk_find(&arch, long_path as *const u8, 600, &idx_long) ~= spk.SPK_OK then
        return 608
    end

    local idx_r1: u32 = 0
    if spk.spk_find(&arch, (&p_raw[0]) as *const u8, 8, &idx_r1) ~= spk.SPK_OK then return 609 end
    local sl_p: *const u8 = nil
    local sl_l: usize = 0
    if spk.spk_slice_raw(&arch, idx_r1, &sl_p, &sl_l) ~= spk.SPK_OK then return 610 end
    if sl_l ~= 16384 or not smem.eq(sl_p, (&a.src_zstd[0]) as *const u8, 16384) then return 611 end

    local n0: [8]u8
    fill_str4((&n0[0]) as *u8, 108, 111, 110, 103); fill_str4((&n0[4]) as *u8, 46, 115, 112, 107)
    local pin0: sidx.SidxPackInput
    _z = smem.zero((&pin0) as *u8, sizeof(sidx.SidxPackInput))
    pin0.arch = &arch; pin0.name_ptr = (&n0[0]) as *const u8; pin0.name_len = 8; pin0.priority_tier = 0
    local mreq: sidx.SidxMergeReq
    _z = smem.zero((&mreq) as *u8, sizeof(sidx.SidxMergeReq))
    mreq.packs = &pin0; mreq.pack_count = 1; mreq.max_entries = 8; mreq.strings_cap = 2048
    mreq.page_shift = spk.SPK_PAGE_SHIFT_MIN
    mreq.out_buf = (&a.sidx_a[0]) as *u8; mreq.out_cap = 65536
    mreq.work_buf = (&a.work[0]) as *u8; mreq.work_cap = 262144
    local slen: usize = 0
    if sidx.sidx_merge(&mreq, &slen) ~= spk.SPK_OK then return 612 end
    local idx: sidx.SidxIndex
    if sidx.sidx_validate((&a.sidx_a[0]) as *const u8, slen, &idx, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 613
    end
    local se: sidx.SidxEntry
    if sidx.sidx_find(&idx, long_path as *const u8, 600, &se) ~= spk.SPK_OK then
        return 614
    end
    if se.dir_index ~= idx_long then
        return 615
    end

    _z = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    local hdr_u: spk.SpkHeader
    _z = smem.copy((&hdr_u) as *u8, (&a.pack_mut[0]) as *const u8, sizeof(spk.SpkHeader))
    local meta_u: spk.SpkMetaHeader
    local mp_u: *u8 = ((&a.pack_mut[0]) as usize + (hdr_u.meta_off as usize)) as *u8
    _z = smem.copy((&meta_u) as *u8, mp_u as *const u8, sizeof(spk.SpkMetaHeader))
    local s0_off: usize = meta_u.strings_off as usize
    a.pack_mut[s0_off] = a.pack_mut[s0_off] - 32
    local z4: u32 = 0
    local mc: u32 = crc32c.update(0, (&meta_u) as *const u8, 56)
    mc = crc32c.update(mc, (&z4) as *const u8, 4)
    mc = crc32c.update(mc, (((&meta_u) as usize) + 60) as *const u8, 4)
    mc = crc32c.update(mc, ((mp_u as usize) + 64) as *const u8, (hdr_u.meta_bytes - 64) as usize)
    meta_u.meta_crc32c = mc
    _z = smem.copy(mp_u, (&meta_u) as *const u8, sizeof(spk.SpkMetaHeader))
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 616
    end

    _z = smem.copy((&a.pack_mut[0]) as *u8, (&a.pack_a[0]) as *const u8, pack_len)
    _z = smem.copy((&meta_u) as *u8, mp_u as *const u8, sizeof(spk.SpkMetaHeader))
    local d0_off: usize = meta_u.dir_off as usize
    a.pack_mut[d0_off] = a.pack_mut[d0_off] ^ 0x01
    mc = crc32c.update(0, (&meta_u) as *const u8, 56)
    mc = crc32c.update(mc, (&z4) as *const u8, 4)
    mc = crc32c.update(mc, (((&meta_u) as usize) + 60) as *const u8, 4)
    mc = crc32c.update(mc, ((mp_u as usize) + 64) as *const u8, (hdr_u.meta_bytes - 64) as usize)
    meta_u.meta_crc32c = mc
    _z = smem.copy(mp_u, (&meta_u) as *const u8, sizeof(spk.SpkMetaHeader))
    if spk.spk_validate((&a.pack_mut[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_ERR_INVAL then
        return 617
    end

    local cfg_s: spk.SpkBuildConfig
    _z = smem.zero((&cfg_s) as *u8, sizeof(spk.SpkBuildConfig))
    cfg_s.out_buf = (&a.pack_b[0]) as *u8
    cfg_s.out_cap = 16384
    cfg_s.work_buf = (&a.work[0]) as *u8
    cfg_s.work_cap = 262144
    cfg_s.max_entries = 8
    cfg_s.max_blobs = 8
    cfg_s.max_chunks = 8
    cfg_s.strings_cap = 256
    cfg_s.flags = spk.SPK_F_CONTENT_DEDUP
    cfg_s.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg_s.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg_s.default_codec = spk.SPK_COMP_NONE

    local bs: spk.SpkBuilder
    if spk.spk_build_init(&bs, &cfg_s) ~= spk.SPK_OK then return 618 end

    local r_ok: spk.SpkBuildAddReq
    _z = smem.zero((&r_ok) as *u8, sizeof(spk.SpkBuildAddReq))
    r_ok.path = (&p_raw[0]) as *const u8; r_ok.path_len = 8
    r_ok.payload = (&a.src_raw[0]) as *const u8; r_ok.payload_len = 1024
    r_ok.codec = spk.SPK_COMP_NONE
    if spk.spk_build_add(&bs, &r_ok) ~= spk.SPK_OK then return 619 end

    local saved_cur: u64 = bs.payload_cur
    local saved_blobs: u32 = bs.blob_count
    local saved_chunks: u32 = bs.chunk_count
    local saved_dirs: u32 = bs.dir_count
    local saved_strs: u32 = bs.strings_len

    local r_big: spk.SpkBuildAddReq
    _z = smem.zero((&r_big) as *u8, sizeof(spk.SpkBuildAddReq))
    r_big.path = (&p_raw2[0]) as *const u8; r_big.path_len = 8
    r_big.payload = (&a.src_big[0]) as *const u8; r_big.payload_len = 81920
    r_big.codec = spk.SPK_COMP_LZ4
    if spk.spk_build_add(&bs, &r_big) ~= spk.SPK_ERR_NO_SPACE then return 620 end
    if bs.payload_cur ~= saved_cur or bs.blob_count ~= saved_blobs or bs.chunk_count ~= saved_chunks or bs.dir_count ~= saved_dirs or bs.strings_len ~= saved_strs then
        return 621
    end

    local slen_s: usize = 0
    if spk.spk_build_finish(&bs, &slen_s) ~= spk.SPK_OK then return 622 end
    if spk.spk_validate((&a.pack_b[0]) as *const u8, slen_s, &arch, (&a.scratch[0]) as *u8, 262144) ~= spk.SPK_OK then
        return 623
    end

    return 0
end

// ---- Test 7: Chunked SPK_COMP_CORPHISH (TIER_VICE_GRIP + TIER_WATER_GUN) round-trip & cross-chunk range ----
export function test_corphish_chunked(a: *TestArena): i32
    // Verify scratch sizing helpers
    if spk.spk_corphish_qlog_for_chunk(32768) ~= 15 then return 700 end
    if spk.spk_corphish_qlog_for_chunk(65536) ~= 16 then return 701 end
    if spk.spk_corphish_qlog_for_chunk(131072) ~= 17 then return 702 end
    if spk.spk_corphish_qlog_for_chunk(1048576) ~= 20 then return 703 end
    if spk.spk_corphish_dec_scratch(65536) ~= spk.SPK_CORPHISH_DEC_SCRATCH_64K then return 704 end
    if spk.spk_corphish_dec_scratch(131072) ~= spk.SPK_CORPHISH_DEC_SCRATCH_BYTES then return 705 end
    if spk.spk_corphish_enc_scratch(0, 65536) == 0 then return 706 end

    fill_pattern((&a.src_big[0]) as *u8, 81920, 91)

    local cfg: spk.SpkBuildConfig
    local _z = smem.zero((&cfg) as *u8, sizeof(spk.SpkBuildConfig))
    cfg.out_buf = (&a.pack_crph[0]) as *u8
    cfg.out_cap = 524288
    cfg.work_buf = (&a.work[0]) as *u8
    cfg.work_cap = 2097152
    cfg.max_entries = 8
    cfg.max_blobs = 8
    cfg.max_chunks = 32
    cfg.strings_cap = 512
    cfg.flags = spk.SPK_F_HAS_TAIL_DIGEST
    cfg.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg.pack_tier = 0
    cfg.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg.default_codec = spk.SPK_COMP_CORPHISH

    local b: spk.SpkBuilder
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_OK then return 707 end

    // Entry 1: "crph/vg1" (80 KiB, TIER_VICE_GRIP = 4)
    local p_vg: [8]u8
    fill_str4((&p_vg[0]) as *u8, 99, 114, 112, 104); fill_str4((&p_vg[4]) as *u8, 47, 118, 103, 49)
    local r_vg: spk.SpkBuildAddReq
    _z = smem.zero((&r_vg) as *u8, sizeof(spk.SpkBuildAddReq))
    r_vg.path = (&p_vg[0]) as *const u8
    r_vg.path_len = 8
    r_vg.payload = (&a.src_big[0]) as *const u8
    r_vg.payload_len = 81920
    r_vg.codec = spk.SPK_COMP_CORPHISH
    r_vg.corphish_tier = 4
    if spk.spk_build_add(&b, &r_vg) ~= spk.SPK_OK then return 708 end

    // Entry 2: "crph/wg1" (80 KiB, TIER_WATER_GUN = 3)
    local p_wg: [8]u8
    fill_str4((&p_wg[0]) as *u8, 99, 114, 112, 104); fill_str4((&p_wg[4]) as *u8, 47, 119, 103, 49)
    local r_wg: spk.SpkBuildAddReq
    _z = smem.zero((&r_wg) as *u8, sizeof(spk.SpkBuildAddReq))
    r_wg.path = (&p_wg[0]) as *const u8
    r_wg.path_len = 8
    r_wg.payload = (&a.src_big[0]) as *const u8
    r_wg.payload_len = 81920
    r_wg.codec = spk.SPK_COMP_CORPHISH
    r_wg.corphish_tier = 3
    if spk.spk_build_add(&b, &r_wg) ~= spk.SPK_OK then return 709 end

    local pack_len: usize = 0
    if spk.spk_build_finish(&b, &pack_len) ~= spk.SPK_OK then return 710 end

    local arch: spk.SpkArchive
    if spk.spk_validate((&a.pack_crph[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_OK then
        return 711
    end

    // Verify VG blob compressed & round-trips (full + cross-chunk partial)
    local idx_vg: u32 = 0
    if spk.spk_find(&arch, (&p_vg[0]) as *const u8, 8, &idx_vg) ~= spk.SPK_OK then return 712 end
    local d_vg: spk.SpkDirEntry
    local b_vg: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_vg, &d_vg) ~= spk.SPK_OK then return 713 end
    if spk.spk_get_blob(&arch, d_vg.blob_index, &b_vg) ~= spk.SPK_OK then return 714 end
    if b_vg.codec ~= spk.SPK_COMP_CORPHISH or b_vg.chunk_count ~= 2 then return 715 end
    if b_vg.stored_bytes >= 81920 then return 716 end
    a.crph_vg_stored = b_vg.stored_bytes

    local req: spk.SpkReadRange
    req.dir_idx = idx_vg
    req._pad0 = 0
    req.off = 65500
    req.dst = (&a.out_buf[0]) as *u8
    req.len = 128
    req.scratch = (&a.scratch[0]) as *u8
    req.scratch_cap = 65536 + spk.spk_corphish_dec_scratch(65536)
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 717 end
    local exp_mid: *const u8 = ((&a.src_big[0]) as usize + 65500) as *const u8
    if not smem.eq((&a.out_buf[0]) as *const u8, exp_mid, 128) then return 718 end

    req.off = 0
    req.len = 81920
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 719 end
    if not smem.eq((&a.out_buf[0]) as *const u8, (&a.src_big[0]) as *const u8, 81920) then return 720 end

    // Verify WG blob compressed & round-trips (full + cross-chunk partial)
    local idx_wg: u32 = 0
    if spk.spk_find(&arch, (&p_wg[0]) as *const u8, 8, &idx_wg) ~= spk.SPK_OK then return 721 end
    local d_wg: spk.SpkDirEntry
    local b_wg: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_wg, &d_wg) ~= spk.SPK_OK then return 722 end
    if spk.spk_get_blob(&arch, d_wg.blob_index, &b_wg) ~= spk.SPK_OK then return 723 end
    if b_wg.codec ~= spk.SPK_COMP_CORPHISH or b_wg.chunk_count ~= 2 then return 724 end
    if b_wg.stored_bytes >= 81920 then return 725 end
    a.crph_wg_stored = b_wg.stored_bytes

    req.dir_idx = idx_wg
    req.off = 65500
    req.len = 128
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 726 end
    if not smem.eq((&a.out_buf[0]) as *const u8, exp_mid, 128) then return 727 end

    req.off = 0
    req.len = 81920
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 728 end
    if not smem.eq((&a.out_buf[0]) as *const u8, (&a.src_big[0]) as *const u8, 81920) then return 729 end

    return 0
end

// ---- Test 8: Single-frame seekable SPK_COMP_CORPHISH (SPK_BLOB_F_SEEKABLE_FRAME + TIER_ENDEAVOR + FACADE_AUTO) ----
export function test_corphish_seekable(a: *TestArena): i32
    fill_pattern((&a.src_crph[0]) as *u8, 163840, 137)

    local cfg: spk.SpkBuildConfig
    local _z = smem.zero((&cfg) as *u8, sizeof(spk.SpkBuildConfig))
    cfg.out_buf = (&a.pack_crph[0]) as *u8
    cfg.out_cap = 524288
    cfg.work_buf = (&a.work[0]) as *u8
    cfg.work_cap = 2097152
    cfg.max_entries = 8
    cfg.max_blobs = 8
    cfg.max_chunks = 32
    cfg.strings_cap = 512
    cfg.flags = spk.SPK_F_CONTENT_DEDUP | spk.SPK_F_HAS_TAIL_DIGEST
    cfg.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg.pack_tier = 0
    cfg.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg.default_codec = spk.SPK_COMP_CORPHISH
    cfg.corphish_tier = 6
    cfg.corphish_facade = 255

    local b: spk.SpkBuilder
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_OK then return 801 end

    // Entry 1: "crph/sk1" (160 KiB > 128 KiB -> 3 quanta @ 64 KiB, single-frame seekable CRPH)
    local p_sk: [8]u8
    fill_str4((&p_sk[0]) as *u8, 99, 114, 112, 104); fill_str4((&p_sk[4]) as *u8, 47, 115, 107, 49)
    local r_sk: spk.SpkBuildAddReq
    _z = smem.zero((&r_sk) as *u8, sizeof(spk.SpkBuildAddReq))
    r_sk.path = (&p_sk[0]) as *const u8
    r_sk.path_len = 8
    r_sk.payload = (&a.src_crph[0]) as *const u8
    r_sk.payload_len = 163840
    r_sk.codec = spk.SPK_COMP_CORPHISH
    r_sk.corphish_tier = 6
    r_sk.corphish_facade = 255
    r_sk.blob_flags = spk.SPK_BLOB_F_SEEKABLE_FRAME
    if spk.spk_build_add(&b, &r_sk) ~= spk.SPK_OK then return 802 end

    // Entry 2: "crph/ch1" (same payload, chunked -> must NOT alias seekable blob in dedup)
    local p_ch: [8]u8
    fill_str4((&p_ch[0]) as *u8, 99, 114, 112, 104); fill_str4((&p_ch[4]) as *u8, 47, 99, 104, 49)
    local r_ch: spk.SpkBuildAddReq
    _z = smem.zero((&r_ch) as *u8, sizeof(spk.SpkBuildAddReq))
    r_ch.path = (&p_ch[0]) as *const u8
    r_ch.path_len = 8
    r_ch.payload = (&a.src_crph[0]) as *const u8
    r_ch.payload_len = 163840
    r_ch.codec = spk.SPK_COMP_CORPHISH
    r_ch.corphish_tier = 4
    r_ch.corphish_facade = 0
    r_ch.blob_flags = 0
    if spk.spk_build_add(&b, &r_ch) ~= spk.SPK_OK then return 803 end

    local pack_len: usize = 0
    if spk.spk_build_finish(&b, &pack_len) ~= spk.SPK_OK then return 804 end

    local arch: spk.SpkArchive
    if spk.spk_validate((&a.pack_crph[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_OK then
        return 805
    end
    if arch.hdr.dir_count ~= 2 or arch.meta.blob_count ~= 2 then return 806 end

    local idx_sk: u32 = 0
    if spk.spk_find(&arch, (&p_sk[0]) as *const u8, 8, &idx_sk) ~= spk.SPK_OK then return 807 end
    local d_sk: spk.SpkDirEntry
    local b_sk: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_sk, &d_sk) ~= spk.SPK_OK then return 808 end
    if spk.spk_get_blob(&arch, d_sk.blob_index, &b_sk) ~= spk.SPK_OK then return 809 end
    if b_sk.codec ~= spk.SPK_COMP_CORPHISH or b_sk.chunk_count ~= 1 then return 810 end
    if (b_sk.flags & spk.SPK_BLOB_F_SEEKABLE_FRAME) == 0 then return 811 end
    if b_sk.stored_bytes >= 163840 then return 812 end
    a.crph_seek_stored = b_sk.stored_bytes

    local req: spk.SpkReadRange
    req.dir_idx = idx_sk
    req._pad0 = 0
    req.dst = (&a.out_crph[0]) as *u8
    req.scratch = (&a.scratch[0]) as *u8
    req.scratch_cap = 65536 + spk.spk_corphish_dec_scratch(65536)

    // 1. Cross quantum 0 -> 1 boundary (off=65500, len=128)
    req.off = 65500
    req.len = 128
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 813 end
    if not smem.eq((&a.out_crph[0]) as *const u8, ((&a.src_crph[0]) as usize + 65500) as *const u8, 128) then return 814 end

    // 2. Cross quantum 1 -> 2 boundary (off=131000, len=256)
    req.off = 131000
    req.len = 256
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 815 end
    if not smem.eq((&a.out_crph[0]) as *const u8, ((&a.src_crph[0]) as usize + 131000) as *const u8, 256) then return 816 end

    // 3. Pure quantum 2 tail (off=160000, len=3840)
    req.off = 160000
    req.len = 3840
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 817 end
    if not smem.eq((&a.out_crph[0]) as *const u8, ((&a.src_crph[0]) as usize + 160000) as *const u8, 3840) then return 818 end

    // 4. Full 160 KiB readback
    req.off = 0
    req.len = 163840
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 819 end
    if not smem.eq((&a.out_crph[0]) as *const u8, (&a.src_crph[0]) as *const u8, 163840) then return 820 end

    // 5. Verify chunked sibling "crph/ch1" actually compressed (did not inherit FACADE_AUTO) and decodes bit-exact
    local idx_ch: u32 = 0
    if spk.spk_find(&arch, (&p_ch[0]) as *const u8, 8, &idx_ch) ~= spk.SPK_OK then return 821 end
    local d_ch: spk.SpkDirEntry
    local b_ch: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_ch, &d_ch) ~= spk.SPK_OK then return 822 end
    if spk.spk_get_blob(&arch, d_ch.blob_index, &b_ch) ~= spk.SPK_OK then return 823 end
    if b_ch.codec ~= spk.SPK_COMP_CORPHISH or b_ch.chunk_count ~= 3 or b_ch.stored_bytes >= 163840 then return 824 end
    req.dir_idx = idx_ch
    req.off = 65500
    req.len = 256
    if spk.spk_read_range(&arch, &req) ~= spk.SPK_OK then return 825 end
    if not smem.eq((&a.out_crph[0]) as *const u8, ((&a.src_crph[0]) as usize + 65500) as *const u8, 256) then return 826 end

    return 0
end

// ---- Test 9: Corphish negative checks (undersized scratch, flipped payload, invalid flags/tier/facade) ----
export function test_corphish_negative(a: *TestArena): i32
    fill_pattern((&a.src_big[0]) as *u8, 81920, 211)

    local cfg: spk.SpkBuildConfig
    local _z = smem.zero((&cfg) as *u8, sizeof(spk.SpkBuildConfig))
    cfg.out_buf = (&a.pack_crph[0]) as *u8
    cfg.out_cap = 524288
    cfg.work_buf = (&a.work[0]) as *u8
    cfg.work_cap = 2097152
    cfg.max_entries = 8
    cfg.max_blobs = 8
    cfg.max_chunks = 32
    cfg.strings_cap = 512
    cfg.flags = 0
    cfg.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg.default_codec = spk.SPK_COMP_CORPHISH

    // 9a: Invalid tier / facade combinations in spk_build_init -> SPK_ERR_INVAL
    local b: spk.SpkBuilder
    cfg.corphish_tier = 7
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_ERR_INVAL then return 901 end
    cfg.corphish_tier = 0
    cfg.corphish_facade = 11
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_ERR_INVAL then return 902 end
    cfg.corphish_tier = 1
    cfg.corphish_facade = 5
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_ERR_INVAL then return 921 end
    cfg.corphish_tier = 4
    cfg.corphish_facade = 255
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_ERR_INVAL then return 922 end
    cfg.corphish_tier = 0
    cfg.corphish_facade = 0
    if spk.spk_build_init(&b, &cfg) ~= spk.SPK_OK then return 903 end

    local p1: [8]u8; fill_str4((&p1[0]) as *u8, 110, 101, 103, 47); fill_str4((&p1[4]) as *u8, 99, 104, 107, 49)
    local p2: [8]u8; fill_str4((&p2[0]) as *u8, 110, 101, 103, 47); fill_str4((&p2[4]) as *u8, 115, 107, 102, 49)
    local p3: [8]u8; fill_str4((&p3[0]) as *u8, 110, 101, 103, 47); fill_str4((&p3[4]) as *u8, 108, 122, 52, 49)

    // 9b: SPK_BLOB_F_SEEKABLE_FRAME with SPK_COMP_LZ4 -> SPK_ERR_INVAL
    local req_bad: spk.SpkBuildAddReq
    _z = smem.zero((&req_bad) as *u8, sizeof(spk.SpkBuildAddReq))
    req_bad.path = (&p3[0]) as *const u8
    req_bad.path_len = 8
    req_bad.payload = (&a.src_big[0]) as *const u8
    req_bad.payload_len = 81920
    req_bad.codec = spk.SPK_COMP_LZ4
    req_bad.blob_flags = spk.SPK_BLOB_F_SEEKABLE_FRAME
    if spk.spk_build_add(&b, &req_bad) ~= spk.SPK_ERR_INVAL then return 904 end

    // 9c: Invalid tier / facade combinations in spk_build_add -> SPK_ERR_INVAL
    req_bad.codec = spk.SPK_COMP_CORPHISH
    req_bad.blob_flags = 0
    req_bad.corphish_tier = 7
    if spk.spk_build_add(&b, &req_bad) ~= spk.SPK_ERR_INVAL then return 905 end
    req_bad.corphish_tier = 4
    req_bad.corphish_facade = 11
    if spk.spk_build_add(&b, &req_bad) ~= spk.SPK_ERR_INVAL then return 906 end
    req_bad.corphish_tier = 1
    req_bad.corphish_facade = 5
    if spk.spk_build_add(&b, &req_bad) ~= spk.SPK_ERR_INVAL then return 923 end
    req_bad.corphish_tier = 4
    req_bad.corphish_facade = 255
    if spk.spk_build_add(&b, &req_bad) ~= spk.SPK_ERR_INVAL then return 924 end

    // Add valid chunked Corphish, valid seekable Corphish, and valid LZ4
    local r1: spk.SpkBuildAddReq
    _z = smem.zero((&r1) as *u8, sizeof(spk.SpkBuildAddReq))
    r1.path = (&p1[0]) as *const u8; r1.path_len = 8
    r1.payload = (&a.src_big[0]) as *const u8; r1.payload_len = 81920
    r1.codec = spk.SPK_COMP_CORPHISH; r1.corphish_tier = 4
    if spk.spk_build_add(&b, &r1) ~= spk.SPK_OK then return 907 end

    local r2: spk.SpkBuildAddReq
    _z = smem.zero((&r2) as *u8, sizeof(spk.SpkBuildAddReq))
    r2.path = (&p2[0]) as *const u8; r2.path_len = 8
    r2.payload = (&a.src_big[0]) as *const u8; r2.payload_len = 81920
    r2.codec = spk.SPK_COMP_CORPHISH; r2.corphish_tier = 4
    r2.blob_flags = spk.SPK_BLOB_F_SEEKABLE_FRAME
    if spk.spk_build_add(&b, &r2) ~= spk.SPK_OK then return 908 end

    local r3: spk.SpkBuildAddReq
    _z = smem.zero((&r3) as *u8, sizeof(spk.SpkBuildAddReq))
    r3.path = (&p3[0]) as *const u8; r3.path_len = 8
    r3.payload = (&a.src_big[0]) as *const u8; r3.payload_len = 16384
    r3.codec = spk.SPK_COMP_LZ4
    if spk.spk_build_add(&b, &r3) ~= spk.SPK_OK then return 909 end

    local pack_len: usize = 0
    if spk.spk_build_finish(&b, &pack_len) ~= spk.SPK_OK then return 910 end

    local arch: spk.SpkArchive
    if spk.spk_validate((&a.pack_crph[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_OK then
        return 911
    end

    local idx_chk: u32 = 0
    local idx_sk: u32 = 0
    if spk.spk_find(&arch, (&p1[0]) as *const u8, 8, &idx_chk) ~= spk.SPK_OK then return 912 end
    if spk.spk_find(&arch, (&p2[0]) as *const u8, 8, &idx_sk) ~= spk.SPK_OK then return 913 end

    // 9d: Undersized decode scratch -> SPK_ERR_NO_SPACE on both chunked and seekable
    local exact_need: usize = 65536 + spk.spk_corphish_dec_scratch(65536)
    local rr: spk.SpkReadRange
    rr.dir_idx = idx_chk; rr._pad0 = 0; rr.off = 0
    rr.dst = (&a.out_buf[0]) as *u8; rr.len = 64
    rr.scratch = (&a.scratch[0]) as *u8; rr.scratch_cap = exact_need - 1
    if spk.spk_read_range(&arch, &rr) ~= spk.SPK_ERR_NO_SPACE then return 914 end

    rr.dir_idx = idx_sk
    if spk.spk_read_range(&arch, &rr) ~= spk.SPK_ERR_NO_SPACE then return 915 end

    // 9e: Flipped payload byte -> SPK_ERR_CORRUPT on both chunked and seekable
    local d_chk: spk.SpkDirEntry
    local b_chk: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_chk, &d_chk) ~= spk.SPK_OK then return 916 end
    if spk.spk_get_blob(&arch, d_chk.blob_index, &b_chk) ~= spk.SPK_OK then return 917 end
    a.pack_crph[(b_chk.payload_off as usize) + 8] = a.pack_crph[(b_chk.payload_off as usize) + 8] ^ 0xFF
    rr.dir_idx = idx_chk; rr.scratch_cap = exact_need
    if spk.spk_read_range(&arch, &rr) ~= spk.SPK_ERR_CORRUPT then return 918 end

    local d_sk: spk.SpkDirEntry
    local b_sk: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch, idx_sk, &d_sk) ~= spk.SPK_OK then return 919 end
    if spk.spk_get_blob(&arch, d_sk.blob_index, &b_sk) ~= spk.SPK_OK then return 920 end
    a.pack_crph[(b_sk.payload_off as usize) + 8] = a.pack_crph[(b_sk.payload_off as usize) + 8] ^ 0xFF
    rr.dir_idx = idx_sk
    if spk.spk_read_range(&arch, &rr) ~= spk.SPK_ERR_CORRUPT then return 921 end

    // 9f: Tamper LZ4 blob flags to set SPK_BLOB_F_SEEKABLE_FRAME -> spk_validate returns SPK_ERR_INVAL
    local idx_lz4: u32 = 0
    if spk.spk_find(&arch, (&p3[0]) as *const u8, 8, &idx_lz4) ~= spk.SPK_OK then return 922 end
    local d_lz4: spk.SpkDirEntry
    if spk.spk_get_dir(&arch, idx_lz4, &d_lz4) ~= spk.SPK_OK then return 923 end
    local blob_flags_off: usize = (arch.meta.blobs_off as usize) + ((d_lz4.blob_index as usize) * sizeof(spk.SpkBlobEntry)) + 65
    a.pack_crph[blob_flags_off] = a.pack_crph[blob_flags_off] | spk.SPK_BLOB_F_SEEKABLE_FRAME

    local meta_m: spk.SpkMetaHeader
    local mp_m: *u8 = ((&a.pack_crph[0]) as usize + (arch.hdr.meta_off as usize)) as *u8
    _z = smem.copy((&meta_m) as *u8, mp_m as *const u8, sizeof(spk.SpkMetaHeader))
    local z4: u32 = 0
    local mc: u32 = crc32c.update(0, (&meta_m) as *const u8, 56)
    mc = crc32c.update(mc, (&z4) as *const u8, 4)
    mc = crc32c.update(mc, (((&meta_m) as usize) + 60) as *const u8, 4)
    mc = crc32c.update(mc, ((mp_m as usize) + 64) as *const u8, (arch.hdr.meta_bytes - 64) as usize)
    meta_m.meta_crc32c = mc
    _z = smem.copy(mp_m, (&meta_m) as *const u8, sizeof(spk.SpkMetaHeader))
    if spk.spk_validate((&a.pack_crph[0]) as *const u8, pack_len, &arch, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_ERR_INVAL then
        return 924
    end

    return 0
end

// ---- Test 10: Cross-Pack Content-Addressed External BLAKE3 References ----
export function test_external_cas_refs(a: *TestArena): i32
    fill_pattern((&a.src_big[0]) as *u8, 81920, 73)

    // 1. Build shared CAS pack (pack_a) storing Corphish-compressed immutable asset
    local cfg_sh: spk.SpkBuildConfig
    local _z = smem.zero((&cfg_sh) as *u8, sizeof(spk.SpkBuildConfig))
    cfg_sh.out_buf = (&a.pack_a[0]) as *u8
    cfg_sh.out_cap = 524288
    cfg_sh.work_buf = (&a.work[0]) as *u8
    cfg_sh.work_cap = 2097152
    cfg_sh.max_entries = 8
    cfg_sh.max_blobs = 8
    cfg_sh.max_chunks = 32
    cfg_sh.strings_cap = 512
    cfg_sh.flags = spk.SPK_F_CONTENT_DEDUP
    cfg_sh.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg_sh.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg_sh.default_codec = spk.SPK_COMP_CORPHISH

    local bsh: spk.SpkBuilder
    if spk.spk_build_init(&bsh, &cfg_sh) ~= spk.SPK_OK then return 1001 end
    local p_sh: [8]u8
    fill_str4((&p_sh[0]) as *u8, 99, 97, 115, 47); fill_str4((&p_sh[4]) as *u8, 115, 116, 111, 110) // "cas/ston"
    local req_sh: spk.SpkBuildAddReq
    _z = smem.zero((&req_sh) as *u8, sizeof(spk.SpkBuildAddReq))
    req_sh.path = (&p_sh[0]) as *const u8
    req_sh.path_len = 8
    req_sh.payload = (&a.src_big[0]) as *const u8
    req_sh.payload_len = 81920
    req_sh.codec = spk.SPK_COMP_CORPHISH
    if spk.spk_build_add(&bsh, &req_sh) ~= spk.SPK_OK then return 1002 end
    local sh_len: usize = 0
    if spk.spk_build_finish(&bsh, &sh_len) ~= spk.SPK_OK then return 1003 end

    local arch_sh: spk.SpkArchive
    if spk.spk_validate((&a.pack_a[0]) as *const u8, sh_len, &arch_sh, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_OK then return 1004 end
    local be_sh: spk.SpkBlobEntry
    if spk.spk_get_blob(&arch_sh, 0, &be_sh) ~= spk.SPK_OK then return 1005 end

    // 2. Build thin zone pack (pack_b) with TWO external BLAKE3 refs -> deduplicates to 1 external blob, 0 payload bytes!
    local cfg_z: spk.SpkBuildConfig
    _z = smem.zero((&cfg_z) as *u8, sizeof(spk.SpkBuildConfig))
    cfg_z.out_buf = (&a.pack_b[0]) as *u8
    cfg_z.out_cap = 65536
    cfg_z.work_buf = (&a.work[0]) as *u8
    cfg_z.work_cap = 262144
    cfg_z.max_entries = 8
    cfg_z.max_blobs = 8
    cfg_z.max_chunks = 8
    cfg_z.strings_cap = 512
    cfg_z.flags = spk.SPK_F_CONTENT_DEDUP
    cfg_z.chunk_bytes = spk.SPK_CHUNK_BYTES_DEFAULT
    cfg_z.page_shift = spk.SPK_PAGE_SHIFT_MIN
    cfg_z.default_codec = spk.SPK_COMP_NONE

    local bz: spk.SpkBuilder
    if spk.spk_build_init(&bz, &cfg_z) ~= spk.SPK_OK then return 1006 end
    local pz0: [8]u8
    local pz1: [8]u8
    fill_str4((&pz0[0]) as *u8, 122, 111, 110, 47); fill_str4((&pz0[4]) as *u8, 116, 101, 120, 48) // "zon/tex0"
    fill_str4((&pz1[0]) as *u8, 122, 111, 110, 47); fill_str4((&pz1[4]) as *u8, 116, 101, 120, 49) // "zon/tex1"

    local ereq: spk.SpkBuildExtReq
    _z = smem.zero((&ereq) as *u8, sizeof(spk.SpkBuildExtReq))
    ereq.path = (&pz0[0]) as *const u8; ereq.path_len = 8
    ereq.blake3_256 = (&be_sh.blake3_256[0]) as *const u8
    ereq.logical_bytes = 81920
    if spk.spk_build_add_external(&bz, &ereq) ~= spk.SPK_OK then return 1007 end
    ereq.path = (&pz1[0]) as *const u8
    if spk.spk_build_add_external(&bz, &ereq) ~= spk.SPK_OK then return 1008 end
    local z_len: usize = 0
    if spk.spk_build_finish(&bz, &z_len) ~= spk.SPK_OK then return 1009 end

    local arch_z: spk.SpkArchive
    if spk.spk_validate((&a.pack_b[0]) as *const u8, z_len, &arch_z, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_OK then return 1010 end
    if (arch_z.hdr.flags & spk.SPK_F_HAS_EXTERNAL_REFS) == 0 then return 1011 end
    if arch_z.hdr.dir_count ~= 2 or arch_z.meta.blob_count ~= 1 or arch_z.hdr.payload_bytes ~= 0 then return 1012 end

    // 3. Single-pack reads on external blob return SPK_ERR_EXTERNAL; spk_find_blob_by_blake3 skips external stubs
    local dir_z: u32 = 0
    if spk.spk_find(&arch_z, (&pz0[0]) as *const u8, 8, &dir_z) ~= spk.SPK_OK then return 1013 end
    local slp: *const u8 = nil; local sll: usize = 0
    if spk.spk_slice_raw(&arch_z, dir_z, &slp, &sll) ~= spk.SPK_ERR_EXTERNAL then return 1014 end
    local rr: spk.SpkReadRange
    _z = smem.zero((&rr) as *u8, sizeof(spk.SpkReadRange))
    rr.dir_idx = dir_z; rr.off = 0; rr.len = 64
    rr.dst = (&a.out_crph[0]) as *u8; rr.scratch = (&a.scratch[0]) as *u8; rr.scratch_cap = 524288
    if spk.spk_read_range(&arch_z, &rr) ~= spk.SPK_ERR_EXTERNAL then return 1015 end
    local dummy_bi: u32 = 0
    if spk.spk_find_blob_by_blake3(&arch_z, (&be_sh.blake3_256[0]) as *const u8, &dummy_bi) ~= spk.SPK_ERR_NOT_FOUND then return 1016 end

    // 4. Cross-pack resolution: zone DirEntry -> external blake3_256 -> shared CAS pack -> O(1) spk_read_blob_range!
    local de_z: spk.SpkDirEntry
    local be_z: spk.SpkBlobEntry
    if spk.spk_get_dir(&arch_z, dir_z, &de_z) ~= spk.SPK_OK then return 1017 end
    if spk.spk_get_blob(&arch_z, de_z.blob_index, &be_z) ~= spk.SPK_OK then return 1018 end
    local res_bi: u32 = 0
    if spk.spk_find_blob_by_blake3(&arch_sh, (&be_z.blake3_256[0]) as *const u8, &res_bi) ~= spk.SPK_OK then return 1019 end
    rr.off = 65500; rr.len = 128
    if spk.spk_read_blob_range(&arch_sh, res_bi, &rr) ~= spk.SPK_OK then return 1020 end
    if not smem.eq((&a.out_crph[0]) as *const u8, ((&a.src_big[0]) as usize + 65500) as *const u8, 128) then return 1021 end

    // 5. Adversarial tamper: strip SPK_F_HAS_EXTERNAL_REFS from header -> spk_validate MUST reject!
    local hdr_m: spk.SpkHeader
    _z = smem.copy((&hdr_m) as *u8, (&a.pack_b[0]) as *const u8, sizeof(spk.SpkHeader))
    hdr_m.flags = hdr_m.flags & (~spk.SPK_F_HAS_EXTERNAL_REFS)
    hdr_m.header_crc32c = crc32c.hash((&hdr_m) as *const u8, 60)
    _z = smem.copy((&a.pack_b[0]) as *u8, (&hdr_m) as *const u8, sizeof(spk.SpkHeader))
    if spk.spk_validate((&a.pack_b[0]) as *const u8, z_len, &arch_z, (&a.scratch[0]) as *u8, 524288) ~= spk.SPK_ERR_INVAL then return 1022 end

    return 0
end

end
EOF

"$HYDRO" compile --reproducible "$TMP/test_spk_core.hydro" -o "$TMP/test_spk_core.asm"

cat > "$TMP/spk_rt_driver.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/os/io.asm" as osio
import "std/mem.hydro" as smem
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/compress/lz4.hydro" as lz4
import "std/compress/zstd.hydro" as zstd
import "std/compress/corphish.hydro" as crph
import "std/storage/spk.hydro" as spk
import "std/storage/sidx.hydro" as sidx
import "$TMP/test_spk_core.asm" as tcore

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)

contract print_str
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract print_i32
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract report_result
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract host_main
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 16
_start:
if_arch aarch64
	bl host_main
	mov x8, lsys.SYS_EXIT_GROUP
	svc 0
	brk 0
else
	and rsp, -16
	call host_main
	mov rdi, rax
	mov eax, lsys.SYS_EXIT_GROUP
	syscall
	ud2
end

align 16
print_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := a1
			a1 := a0
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

align 16
print_i32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_val @ abi.s0, s_pos @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_val = 0
			s_val:32 := a0:32
			s_pos = 16
			if s_val == 0 then
				s_pos -= 1
				addr @a1, rc_buf
				a1 += s_pos
				t0 = '0'
				mem8[a1] = t0
			else
				while s_val >u 0 do
					t0 = s_val
					t1 = 0
					while t0 >=u 10 do
						t0 -= 10
						t1 += 1
					end
					s_val := t1
					t0 += '0'
					s_pos -= 1
					addr @a1, rc_buf
					a1 += s_pos
					mem8[a1] = t0
				end
			end
			addr @a0, rc_buf
			a0 += s_pos
			a1 = 16
			a1 -= s_pos
			invoke print_str
		end
		ret
	end

align 16
report_result:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let s_name @ abi.s0, s_nlen @ abi.s1, s_rc @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_name := a0
			s_nlen := a1
			s_rc   := a2
			if s_rc:32 == 0 then
				addr @a0, s_pass
				a1 = 7
				invoke print_str
				a0 := s_name
				a1 := s_nlen
				invoke print_str
				addr @a0, s_nl
				a1 = 1
				invoke print_str
			else
				addr @a0, s_fail
				a1 = 7
				invoke print_str
				a0 := s_name
				a1 := s_nlen
				invoke print_str
				addr @a0, s_rc_lbl
				a1 = 6
				invoke print_str
				a0 := s_rc
				invoke print_i32
				addr @a0, s_nl
				a1 = 1
				invoke print_str
				addr @t0, n_fail
				t1 = mem64[t0]
				t1 += 1
				mem64[t0] = t1
			end
		end
		ret
	end

align 16
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			addr @a0, test_arena
			invoke tcore.test_roundtrip_and_dedup
			a2 := r0
			addr @a0, tn_1
			movi @a1, tn_1_e - tn_1
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_chunk_boundary_range
			a2 := r0
			addr @a0, tn_2
			movi @a1, tn_2_e - tn_2
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_sidx_overlay_merge
			a2 := r0
			addr @a0, tn_3
			movi @a1, tn_3_e - tn_3
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_unaligned_plus3
			a2 := r0
			addr @a0, tn_4
			movi @a1, tn_4_e - tn_4
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_adversarial_matrix
			a2 := r0
			addr @a0, tn_5
			movi @a1, tn_5_e - tn_5
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_audit_fixes
			a2 := r0
			addr @a0, tn_6
			movi @a1, tn_6_e - tn_6
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_corphish_chunked
			a2 := r0
			addr @a0, tn_7
			movi @a1, tn_7_e - tn_7
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_corphish_seekable
			a2 := r0
			addr @a0, tn_8
			movi @a1, tn_8_e - tn_8
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_corphish_negative
			a2 := r0
			addr @a0, tn_9
			movi @a1, tn_9_e - tn_9
			invoke report_result

			addr @a0, test_arena
			invoke tcore.test_external_cas_refs
			a2 := r0
			addr @a0, tn_10
			movi @a1, tn_10_e - tn_10
			invoke report_result

			addr @a0, s_ratio_1
			movi @a1, s_ratio_1_e - s_ratio_1
			invoke print_str
			addr @t0, test_arena
			a0 = mem64[t0 + tcore.TestArena.crph_vg_stored]
			invoke print_i32
			addr @a0, s_ratio_2
			movi @a1, s_ratio_2_e - s_ratio_2
			invoke print_str
			addr @t0, test_arena
			a0 = mem64[t0 + tcore.TestArena.crph_wg_stored]
			invoke print_i32
			addr @a0, s_ratio_3
			movi @a1, s_ratio_3_e - s_ratio_3
			invoke print_str
			addr @t0, test_arena
			a0 = mem64[t0 + tcore.TestArena.crph_seek_stored]
			invoke print_i32
			addr @a0, s_ratio_4
			movi @a1, s_ratio_4_e - s_ratio_4
			invoke print_str

			addr @t0, n_fail
			t1 = mem64[t0]
			if t1 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
		end
		ret
	end

emit_once osio.text
emit_once smem.text
emit_once crc32c.text
emit_once blake3.text
emit_once lz4.text
emit_once zstd.text
emit_once crph.text
emit_once spk.text
emit_once sidx.text
emit_once tcore.text
emit_once crph.rodata
emit_once crc32c.rodata

s_pass:   byte "[PASS] "
s_fail:   byte "[FAIL] "
s_rc_lbl: byte " | rc="
s_nl:     byte "\n"

tn_1: byte "1. SPK1 round-trip (NONE, LZ4, ZSTD, tail BLAKE3) + dedup + spk_find_blob_by_blake3"
tn_1_e:
tn_2: byte "2. Partial mid-blob spk_read_range across 64 KiB chunk boundary"
tn_2_e:
tn_3: byte "3. 3-pack SIDX overlay merge (tier 0/1/3, tombstones, order determinism)"
tn_3_e:
tn_4: byte "4. Unaligned +3 byte buffer parse (SPK1 + SIDX + spk_find_blob_by_blake3)"
tn_4_e:
tn_5: byte "5. Adversarial & tamper matrix (truncated, flags, CRCs, tail BLAKE3, overlap, sort, paths)"
tn_5_e:
tn_6: byte "6. Audit fixes (600B path, norm/hash validate, dedup codec/align, atomic rollback)"
tn_6_e:
tn_7: byte "7. Chunked SPK_COMP_CORPHISH (VICE_GRIP + WATER_GUN) round-trip & cross-chunk range"
tn_7_e:
tn_8: byte "8. Single-frame seekable SPK_COMP_CORPHISH (ENDEAVOR + FACADE_AUTO) O(1) multi-quantum range"
tn_8_e:
tn_9: byte "9. Corphish negative matrix (undersized scratch, tampered payload, invalid flags/tier/facade)"
tn_9_e:
tn_10: byte "10. Cross-pack external BLAKE3 CAS refs (spk_build_add_external, SPK_ERR_EXTERNAL, spk_read_blob_range)"
tn_10_e:
s_ratio_1: byte "  [INFO] Corphish stored bytes: chunked VG (81920B) = "
s_ratio_1_e:
s_ratio_2: byte "B, chunked WG (81920B) = "
s_ratio_2_e:
s_ratio_3: byte "B, seekable Endeavor+Auto (163840B) = "
s_ratio_3_e:
s_ratio_4: byte "B\n"
s_ratio_4_e:

align 0x1000
text_end:

region bss, address=text_end
bss_start:
	test_arena: reserve u8[tcore.TestArena.SIZE], align=16
	rc_buf:     reserve u8[16], align=16
	n_fail:     reserve u64, align=8
bss_end:
end
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/spk_rt_driver.asm" -o "$TMP/spk_rt_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/spk_rt_driver.asm" -o "$TMP/spk_rt_a64"
chmod +x "$TMP/spk_rt_x64" "$TMP/spk_rt_a64"

if [ "$X64_CAN_RUN" -eq 1 ]; then
	echo "--- sysv_x64 ---"
	run_x64 "$TMP/spk_rt_x64"
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
	echo "--- aapcs64 ---"
	run_a64 "$TMP/spk_rt_a64"
fi

echo "=== ALL STD/STORAGE SPK1 + SIDX TESTS PASSED ==="
