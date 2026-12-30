#!/usr/bin/env bash
# tests/defogger/test_shaderprov.sh — End-to-end GPU shader provenance test suite
# Verifies:
#   1. All 5 GPU targets (amd_rdna2, amd_rdna3, adreno_a7xx, spirv10, shader_ir)
#      decode 100% of emitted instructions via tools/defogger/arch/gpu decoders and
#      map every instruction to an exact (byte_off, byte_len) valid origin or GENERATED.
#   2. Spot-checks known shader source lines, columns, expansion chains, and regalloc aliases.
#   3. Validates emitted SPIR-V modules with spirv-val (when installed).
#   4. Verifies byte-identical output with and without --defogger across examples/gpu/*
#      and aquarium (all 36 shaders, 100k+ GPU instructions).
#   5. Verifies deterministic .defogger output and strict rejection of corrupt GPU tables.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
SCRATCH="$ROOT/build/defogger/shaderprov_$$"

cleanup() {
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$SAPPHIRE" ]; then
    echo "ERROR: sapphire not found at $SAPPHIRE" >&2
    exit 1
fi

echo "=== [1/6] Build pure-assembly GPU shader provenance verifier ==="
HARNESS="$SCRATCH/harness"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 \
    "$ROOT/tests/defogger/fixtures/shaderprov/harness.asm" -o "$HARNESS"
chmod +x "$HARNESS"

echo "=== [2/6] Multi-target shader provenance fixture (RDNA2, RDNA3, ir3, SPIR-V, shader_ir) ==="
cat > "$SCRATCH/sh_lib.asm" <<'EOF'
shader compute test_cs, local=(8, 8, 1), shared=256
    buffer  fb    @ 0
    uniform scale @ 0
    let gx @ v0, gy @ v1, val @ v2, acc @ v3, off @ v4
    gx  = global_id.x
    gy  = global_id.y
    val = u32_to_f32(gx)
    acc = u32_to_f32(gy)
    acc = fma(val, acc, val)
    if u32 gx < gy then
        acc = fadd(acc, 1.5)
    else
        acc = fmul(acc, 2.0)
    end
    off = gx << 2
    store_shared32 [off], gx
    barrier
    val = load_shared32 [off]
    store32 fb[off], val
    end_shader
end

shader fragment test_fs
    texture tex0 @ 0
    let u @ v4, v @ v5
    u = bary(0)
    v = bary_last(1)
    (v0, v1, v2, v3) = sample2d(tex0, u, v)
    end_shader
end
EOF

cat > "$SCRATCH/multi_host.asm" <<'EOF'
bits 64
org 0x1000
import "sh_lib.asm" as sh

sh_cs_r2:
    emit sh.test_cs as amd_rdna2
sh_cs_r3:
    emit sh.test_cs as amd_rdna3
sh_cs_ir3:
    emit sh.test_cs as adreno_a7xx
sh_cs_spv:
    emit sh.test_cs as spirv10
sh_cs_ir:
    emit sh.test_cs as shader_ir
sh_fs_r2:
    emit sh.test_fs as amd_rdna2
sh_fs_r3:
    emit sh.test_fs as amd_rdna3
sh_fs_ir3:
    emit sh.test_fs as adreno_a7xx
sh_fs_spv:
    emit sh.test_fs as spirv10
EOF

nice -n 10 "$SAPPHIRE" build --target x86 -I "$SCRATCH" "$SCRATCH/multi_host.asm" -o "$SCRATCH/multi_plain.bin"
nice -n 10 "$SAPPHIRE" build --target x86 -I "$SCRATCH" --defogger "$SCRATCH/multi1.defogger" "$SCRATCH/multi_host.asm" -o "$SCRATCH/multi_defogger.bin"
nice -n 10 "$SAPPHIRE" build --target x86 -I "$SCRATCH" --defogger "$SCRATCH/multi2.defogger" "$SCRATCH/multi_host.asm" -o "$SCRATCH/multi_defogger2.bin"

cmp "$SCRATCH/multi_plain.bin" "$SCRATCH/multi_defogger.bin"
cmp "$SCRATCH/multi1.defogger" "$SCRATCH/multi2.defogger"
echo "  multi_host: byte-identical binary & deterministic .defogger"

OUT="$("$HARNESS" "$SCRATCH/multi_defogger.bin" "$SCRATCH/multi1.defogger")"
echo "  harness: $OUT"
kdb_assert_grep "$OUT" "OK shaders=9 "

echo "=== [3/6] Spot-check known lines, expansion chains, regalloc aliases, & spirv-val ==="
python3 - "$SCRATCH/multi_defogger.bin" "$SCRATCH/multi1.defogger" "$SCRATCH" <<'PYEOF'
import struct, subprocess, shutil, sys, os

bin_path, defogger_path, scratch = sys.argv[1], sys.argv[2], sys.argv[3]
bin_data = open(bin_path, "rb").read()
defogger_data = open(defogger_path, "rb").read()

magic, ver, hsz, flags, tcnt = struct.unpack_from("<4sHHII", defogger_data, 0)
assert magic == b"DFGR" and ver == 1 and hsz == 80
assert (flags & 32) != 0, "DFG_FLG_HAS_SHADERS not set"

tables = {}
for i in range(tcnt):
    kind, tflg, off, sz, cnt, esz = struct.unpack_from("<IIQQII", defogger_data, 80 + i * 32)
    tables[kind] = (off, sz, cnt, esz)

assert 11 in tables and 12 in tables and 13 in tables
s_off, s_sz, _, _ = tables[1]
strings = defogger_data[s_off:s_off + s_sz]
def get_str(off):
    end = strings.index(b"\0", off)
    return strings[off:end].decode("utf-8")

# Parse FILES
f_off, _, f_cnt, f_esz = tables[2]
files = []
for i in range(f_cnt):
    pstr, nstr, mstr, ssz = struct.unpack_from("<IIII", defogger_data, f_off + i * f_esz)
    files.append((get_str(pstr), get_str(mstr)))

# Parse EXPANSIONS
e_off, _, e_cnt, e_esz = tables[4]
exps = []
for i in range(e_cnt):
    par, kind, col, fid, line, nstr, ecol, eflg, det = struct.unpack_from("<IHHIIIHHQ", defogger_data, e_off + i * e_esz)
    exps.append((par, kind, fid, line, get_str(nstr)))

# Parse RANGES
r_off, _, r_cnt, r_esz = tables[5]
def get_host_range(idx):
    return struct.unpack_from("<QQIIIIII", defogger_data, r_off + idx * r_esz)

# Parse SHADERS (80B)
sh_off, _, sh_cnt, sh_esz = tables[11]
assert sh_cnt == 9 and sh_esz == 80
sr_off, _, sr_cnt, sr_esz = tables[12]
assert sr_esz == 48
rg_off, _, rg_cnt, rg_esz = tables[13]
assert rg_esz == 32

spirv_val = shutil.which("spirv-val")
spv_checked = 0

for sid in range(sh_cnt):
    rec = struct.unpack_from("<IIIIIIIBBHIIIIIIIIIIII", defogger_data, sh_off + sid * sh_esz)
    (s_id, name_s, mod_id, efid, eline, eexp, hrng, stage, tgt, sflg,
     csz, opcnt, fregs, cv4, lx, ly, lz, rng_st, rng_cnt, reg_st, reg_cnt, bstack) = rec
    name = get_str(name_s)
    assert s_id == sid

    # Collect mapped lines for this shader
    lines_seen = set()
    exps_seen = set()
    for j in range(rng_st, rng_st + rng_cnt):
        rrec = struct.unpack_from("<IIIIIIHHIIIII", defogger_data, sr_off + j * sr_esz)
        r_sid, boff, blen, irop, fid, line, col, ecol, exp_id, rflg, ost, ocnt, _ = rrec
        assert r_sid == sid
        if (rflg & 1) == 0:
            lines_seen.add(line)
            exps_seen.add(exp_id)
            assert files[fid][1] == "sh"
            assert col > 0 and ecol >= col

    # Spot-check known lines in sh_lib.asm:
    # test_cs: line 5 (gx = global_id.x), line 9 (fma), line 10 (if), line 16 (store_shared32), line 17 (barrier), line 19 (store32), line 20 (end_shader)
    # test_fs: line 26 (u = bary(0)), line 27 (v = bary_last(1)), line 28 (sample2d), line 29 (end_shader)
    if name == "sh.test_cs":
        for expected_line in (5, 6, 9, 10, 16, 17, 19, 20):
            assert expected_line in lines_seen, f"{name} tgt={tgt} missing line {expected_line} (got {sorted(lines_seen)})"
    elif name == "sh.test_fs":
        for expected_line in (26, 27, 28, 29):
            assert expected_line in lines_seen, f"{name} tgt={tgt} missing line {expected_line} (got {sorted(lines_seen)})"

    # Expansion chain check: shader declared inside imported sh_lib.asm must have EXP_INCLUDE (kind=1)
    assert any(exps[e][1] == 1 for e in exps_seen if e < len(exps)), f"{name}: missing EXP_INCLUDE chain"

    # Register allocation & let-alias check (non-shader_ir targets)
    if tgt in (2, 3, 4, 5):
        aliases = {}
        for k in range(reg_st, reg_st + reg_cnt):
            grec = struct.unpack_from("<IIIHBBIIII", defogger_data, rg_off + k * rg_esz)
            g_sid, soff, eoff, vreg, hw_cls, gflg, hw_reg, astr, _, _ = grec
            assert g_sid == sid and eoff > soff
            if vreg != 0xFFFF and astr != 0:
                aliases[vreg] = (get_str(astr), hw_cls, hw_reg)
        if name == "sh.test_cs":
            assert 0 in aliases and aliases[0][0] == "gx", f"{name} tgt={tgt}: missing alias gx for v0"
            assert 3 in aliases and aliases[3][0] == "acc", f"{name} tgt={tgt}: missing alias acc for v3"
            if tgt in (3, 4):  # RDNA2/3: v0 -> VGPR 4
                assert aliases[0][1] == 0 and aliases[0][2] == 4
            elif tgt == 2:     # ir3: v0 -> IR3_FULL 4 (r1.x)
                assert aliases[0][1] == 2 and aliases[0][2] == 4
            elif tgt == 5:     # SPIR-V: v0 -> SPV_VAR
                assert aliases[0][1] == 4 and aliases[0][2] >= 60

    # Validate SPIR-V binary with spirv-val if installed
    if tgt == 5 and spirv_val:
        h_addr, h_foff, h_sz, *_ = get_host_range(hrng)
        assert h_sz == csz
        spv_path = os.path.join(scratch, f"shader_{sid}.spv")
        with open(spv_path, "wb") as f:
            f.write(bin_data[h_foff:h_foff + csz])
        res = subprocess.run([spirv_val, spv_path], capture_output=True, text=True)
        assert res.returncode == 0, f"spirv-val failed for {name}: {res.stderr}"
        spv_checked += 1

print(f"  spot-checks PASS (9 shaders, aliases + EXP_INCLUDE verified, spirv-val checked={spv_checked})")
PYEOF

echo "=== [4/6] ELF64 object mode (--emit obj) with embedded GPU shader ==="
cat > "$SCRATCH/obj_shader.asm" <<'EOF'
bits 64
import "sh_lib.asm" as sh
region rodata, alloc, align=16
export sh_blob
sh_blob:
    emit sh.test_cs as amd_rdna3
end
EOF
nice -n 10 "$SAPPHIRE" build --target x86 --emit obj -I "$SCRATCH" "$SCRATCH/obj_shader.asm" -o "$SCRATCH/obj_plain.o"
nice -n 10 "$SAPPHIRE" build --target x86 --emit obj -I "$SCRATCH" --defogger "$SCRATCH/obj.defogger" "$SCRATCH/obj_shader.asm" -o "$SCRATCH/obj_defogger.o"
cmp "$SCRATCH/obj_plain.o" "$SCRATCH/obj_defogger.o"
OUT="$("$HARNESS" "$SCRATCH/obj_defogger.o" "$SCRATCH/obj.defogger")"
echo "  elf64-obj harness: $OUT"
kdb_assert_grep "$OUT" "OK shaders=1 "

echo "=== [5/6] Byte-identity & full GPU decode verification across examples/gpu/* and aquarium ==="
# AMD RDNA2/RDNA3 examples (x86-64)
for ex in \
    examples/gpu/amd_compute_ppm.asm \
    examples/gpu/amd_3d_raytrace.asm \
    examples/gpu/amd_hw_3d_cube.asm \
    examples/gpu/amd_hw_tex_pbr.asm \
    examples/gpu/amd_pbr_viewer.asm \
    examples/gpu/amd_sgemm_atomic.asm; do
    base="$(basename "$ex" .asm)"
    for tgt in amd_rdna2 amd_rdna3; do
        nice -n 10 "$SAPPHIRE" build --target sysv_x64 --gpu "$tgt" "$ROOT/$ex" -o "$SCRATCH/${base}_${tgt}.bin"
        nice -n 10 "$SAPPHIRE" build --target sysv_x64 --gpu "$tgt" --defogger "$SCRATCH/${base}_${tgt}.defogger" "$ROOT/$ex" -o "$SCRATCH/${base}_${tgt}_k.bin"
        cmp "$SCRATCH/${base}_${tgt}.bin" "$SCRATCH/${base}_${tgt}_k.bin"
        out="$("$HARNESS" "$SCRATCH/${base}_${tgt}_k.bin" "$SCRATCH/${base}_${tgt}.defogger")"
        echo "  $base ($tgt): $out"
    done
done

# Adreno A7xx examples (AArch64)
for ex in \
    examples/gpu/adreno_shader_lang.asm \
    examples/gpu/adreno_hw_3d_cube.asm \
    examples/gpu/adreno_hw_tex_pbr.asm; do
    base="$(basename "$ex" .asm)"
    nice -n 10 "$SAPPHIRE" build --target aapcs64 --gpu adreno_a7xx "$ROOT/$ex" -o "$SCRATCH/${base}.bin"
    nice -n 10 "$SAPPHIRE" build --target aapcs64 --gpu adreno_a7xx --defogger "$SCRATCH/${base}.defogger" "$ROOT/$ex" -o "$SCRATCH/${base}_k.bin"
    cmp "$SCRATCH/${base}.bin" "$SCRATCH/${base}_k.bin"
    out="$("$HARNESS" "$SCRATCH/${base}_k.bin" "$SCRATCH/${base}.defogger")"
    echo "  $base (adreno_a7xx): $out"
done

# Aquarium (all VFX presets, built in scratch dir, never touching root aquarium).
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --gpu amd_rdna2 --prune --cache-dir "$SCRATCH/aq_cache" -I "$ROOT/examples/gpu/aquarium_shaders" \
    "$ROOT/examples/gpu/aquarium.asm" -o "$SCRATCH/aquarium_cold"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --gpu amd_rdna2 --prune --cache-dir "$SCRATCH/aq_cache" -I "$ROOT/examples/gpu/aquarium_shaders" \
    "$ROOT/examples/gpu/aquarium.asm" -o "$SCRATCH/aquarium_plain"
nice -n 10 "$SAPPHIRE" build --target sysv_x64 --gpu amd_rdna2 --prune --cache-dir "$SCRATCH/aq_cache" -I "$ROOT/examples/gpu/aquarium_shaders" \
    --defogger "$SCRATCH/aquarium.defogger" "$ROOT/examples/gpu/aquarium.asm" -o "$SCRATCH/aquarium_defogger"
cmp "$SCRATCH/aquarium_cold" "$SCRATCH/aquarium_plain"
cmp "$SCRATCH/aquarium_plain" "$SCRATCH/aquarium_defogger"
out="$("$HARNESS" "$SCRATCH/aquarium_defogger" "$SCRATCH/aquarium.defogger")"
echo "  aquarium (amd_rdna2, --prune): $out"

echo "=== [6/6] Corrupt GPU table rejection tests ==="
python3 - "$SCRATCH/multi1.defogger" "$SCRATCH" <<'PYEOF'
import struct, sys, os

src = open(sys.argv[1], "rb").read()
scratch = sys.argv[2]
_, _, _, _, tcnt = struct.unpack_from("<4sHHII", src, 0)
tables = {}
for i in range(tcnt):
    kind, tflg, off, sz, cnt, esz = struct.unpack_from("<IIQQII", src, 80 + i * 32)
    tables[kind] = (i, off, sz, cnt, esz)

# 1. Corrupt shader_id != i
b1 = bytearray(src)
sh_off = tables[11][1]
struct.pack_into("<I", b1, sh_off, 99)
open(os.path.join(scratch, "bad_sid.defogger"), "wb").write(b1)

# 2. Corrupt SHADER_RANGES byte_len = 0
b2 = bytearray(src)
sr_off = tables[12][1]
struct.pack_into("<I", b2, sr_off + 8, 0)
open(os.path.join(scratch, "bad_len0.defogger"), "wb").write(b2)

# 3. Corrupt SHADER_RANGES overlapping byte_off
b3 = bytearray(src)
struct.pack_into("<I", b3, sr_off + 48 + 4, 0)
open(os.path.join(scratch, "bad_overlap.defogger"), "wb").write(b3)

# 4. Corrupt SHADERS range_count out of bounds
b4 = bytearray(src)
struct.pack_into("<I", b4, sh_off + 0x40, 999999)
open(os.path.join(scratch, "bad_rcnt.defogger"), "wb").write(b4)
PYEOF

for bad in bad_sid.defogger bad_len0.defogger bad_overlap.defogger bad_rcnt.defogger; do
    REJ_OUT="$("$HARNESS" --check-reject "$SCRATCH/$bad")"
    kdb_assert_grep "$REJ_OUT" "REJECTED_OK" "check-reject $bad"
done
echo "  all 4 corrupt GPU table cases rejected cleanly"

echo "[PASS] ALL GPU SHADER PROVENANCE TESTS PASSED"
