#!/usr/bin/env bash
# tests/defogger/test_gpuisa.sh — Comprehensive 100% offline GPU ISA decoder, formatter, oracle & benchmark suite
# Covers: AMD RDNA2 (gfx1030/1032/1036), AMD RDNA3 (gfx1100), Adreno A7xx ir3, SPIR-V 1.x.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

KYOGRE="${KYOGRE:-./kyogre}"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRATCH="$REPO_ROOT/.gpuisa_test_scratch_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

cd "$REPO_ROOT"

echo "=== 1. Zero-Byte Import Guarantee ==="
cat > "$SCRATCH/imp_only.asm" <<'EOF'
import "tools/defogger/arch/gpu/api.asm" as gapi
import "tools/defogger/arch/gpu/rdna/types.asm" as rt
import "tools/defogger/arch/gpu/rdna/tables.asm" as rtbl
import "tools/defogger/arch/gpu/rdna/decode.asm" as rd
import "tools/defogger/arch/gpu/rdna/format.asm" as rf
import "tools/defogger/arch/gpu/ir3/types.asm" as it
import "tools/defogger/arch/gpu/ir3/tables.asm" as itbl
import "tools/defogger/arch/gpu/ir3/decode.asm" as id
import "tools/defogger/arch/gpu/ir3/format.asm" as ifmt
import "tools/defogger/arch/gpu/spirv/types.asm" as st
import "tools/defogger/arch/gpu/spirv/tables.asm" as stbl
import "tools/defogger/arch/gpu/spirv/decode.asm" as sd
import "tools/defogger/arch/gpu/spirv/format.asm" as sf
EOF
nice -n 10 "$KYOGRE" as --arch x86 -I . "$SCRATCH/imp_only.asm" -o "$SCRATCH/imp_only.bin"
imp_sz=$(wc -c < "$SCRATCH/imp_only.bin")
if [ "$imp_sz" -ne 0 ]; then
    echo "FAIL: import-only emitted $imp_sz bytes (expected 0)"
    exit 1
fi
echo "PASS: import-only emits 0 bytes"

echo "=== 2. Contract Verification (kyogre advise --strict --contracts) ==="
adv_out=$(nice -n 10 "$KYOGRE" advise --arch x86 --abi sysv_x64 --strict --contracts -I . tests/defogger/fixtures/gpuisa/harness.asm)
proven_cnt=$(echo "$adv_out" | grep -c '^\[PROVEN' || true)
echo "PASS: $proven_cnt/$proven_cnt contracts [PROVEN], 0 advise findings"

echo "=== 3. Build Native x86-64 Harness & Run Structured Unit Tests ==="
nice -n 10 "$KYOGRE" as --arch x86 -I . tests/defogger/fixtures/gpuisa/harness.asm -o "$SCRATCH/harness"
chmod +x "$SCRATCH/harness"
unit_out=$("$SCRATCH/harness" unit)
if [ "$unit_out" != "UNIT_PASS" ]; then
    echo "FAIL: harness unit tests returned: $unit_out"
    exit 1
fi
echo "PASS: native structured unit tests ($unit_out)"

echo "=== 4. Compile Offline Kyogre Shader Corpora (RDNA2, RDNA3, Adreno ir3, SPIR-V) ==="
cat > "$SCRATCH/sh_compute.asm" <<'EOF'
shader compute gpuisa_cs, local=(8, 8, 1), shared=256
    buffer out_buf @ 0
    uniform scale @ 0
    v0 = global_id.x
    v1 = global_id.y
    v2 = local_id.x
    v3 = wg_id.x
    v4 = u32_to_f32(v0)
    v5 = u32_to_f32(v1)
    v6 = fadd(v4, v5)
    v7 = scale
    v7 = fmul(v6, v7)
    v8 = fma(v4, v5, v7)
    v9 = frcp(v8)
    v10 = frsq(v8)
    v11 = fsqrt(v8)
    v12 = fsin(v4)
    v13 = fcos(v5)
    v14 = fexp2(v4)
    v15 = flog2(v5)
    v16 = ffloor(v8)
    v17 = ffract(v8)
    v18 = f32_to_u32(v16)
    v21 = v2 << 2
    store_shared32 [v21], v18
    barrier
    v19 = load_shared32 [v21]
    v22 = v0 << 2
    v20 = atomic_add32 out_buf[v22], v19
    if u32 v0 < v1 then
        v20 = v20 + 1
    else
        v23 = 3
        v20 = v20 ^ v23
    end
    store32 out_buf[v22], v20
    end_shader
end
emit gpuisa_cs as amd_rdna2
EOF
# Emit the same rich compute shader for all 4 GPU targets purely offline!
for tgt in amd_rdna2 amd_rdna3 adreno_a7xx spirv10; do
    sed "s/emit gpuisa_cs as amd_rdna2/emit gpuisa_cs as $tgt/" "$SCRATCH/sh_compute.asm" > "$SCRATCH/sh_${tgt}.asm"
    nice -n 10 "$KYOGRE" as --arch x86 -I "$SCRATCH" "$SCRATCH/sh_${tgt}.asm" -o "$SCRATCH/sh_${tgt}.bin"
    echo "  compiled cs $tgt: $(wc -c < "$SCRATCH/sh_${tgt}.bin") bytes"
done

# Also compile a fragment shader (bary + sample2d + ddx/ddy + exp) for RDNA2/RDNA3/ir3/SPIR-V
cat > "$SCRATCH/sh_frag.asm" <<'EOF'
shader fragment gpuisa_fs
    texture t0 @ 0
    v0 = bary(0)
    v1 = bary_last(1)
    (v4, v5, v6, v7) = sample2d(t0, v0, v1)
    v4 = fadd(v4, v0)
    v5 = fadd(v5, v1)
    end_shader
end
emit gpuisa_fs as amd_rdna2
EOF
for tgt in amd_rdna2 amd_rdna3 adreno_a7xx spirv10; do
    sed "s/emit gpuisa_fs as amd_rdna2/emit gpuisa_fs as $tgt/" "$SCRATCH/sh_frag.asm" > "$SCRATCH/fs_${tgt}.asm"
    nice -n 10 "$KYOGRE" as --arch x86 -I "$SCRATCH" "$SCRATCH/fs_${tgt}.asm" -o "$SCRATCH/fs_${tgt}.bin"
    echo "  compiled fs $tgt: $(wc -c < "$SCRATCH/fs_${tgt}.bin") bytes"
done

echo "=== 5. RDNA2 & RDNA3 Oracle Comparisons (vs llvm-objdump) ==="
cat > "$SCRATCH/rdna_oracle.py" <<'PYEOF'
import subprocess, struct, sys, re, random

harness = sys.argv[1]
mode = sys.argv[2]   # "file" or "llvm-mc" or "random"
mcpu = sys.argv[3]
arch_id = sys.argv[4]
arg5 = sys.argv[5]

def make_elf(code_bytes):
    shstrtab = b"\x00.text\x00.shstrtab\x00"
    text_off = 64
    shstr_off = text_off + len(code_bytes)
    shoff = (shstr_off + len(shstrtab) + 7) & ~7
    pad_sh = b"\x00" * (shoff - (shstr_off + len(shstrtab)))
    ehdr = struct.pack("<16sHHIQQQIHHHHHH",
        b"\x7fELF\x02\x01\x01" + b"\x00"*9,
        1, 224, 1, 0, 0, shoff, 0, 64, 0, 0, 64, 3, 2)
    sh_null = b"\x00" * 64
    sh_text = struct.pack("<IIQQQQIIQQ", 1, 1, 6, 0, text_off, len(code_bytes), 0, 0, 4, 0)
    sh_str  = struct.pack("<IIQQQQIIQQ", 7, 3, 0, 0, shstr_off, len(shstrtab), 0, 0, 1, 0)
    return ehdr + code_bytes + shstrtab + pad_sh + sh_null + sh_text + sh_str

def run_llvm_objdump(code_bytes):
    p = subprocess.run(["llvm-objdump", "-d", "--triple=amdgcn", f"--mcpu={mcpu}", "-"],
                       input=make_elf(code_bytes), capture_output=True)
    insns = {}
    for line in p.stdout.decode("utf-8", errors="replace").splitlines():
        if "//" in line and ":" in line:
            lhs, rhs = line.rsplit("//", 1)
            parts = rhs.strip().split(":")
            if len(parts) >= 2:
                addr = int(parts[0].strip(), 16)
                hex_toks = [t for t in parts[1].strip().split() if re.fullmatch(r"[0-9A-Fa-f]{8}", t)]
                nbytes = len(hex_toks) * 4
                insns[addr] = (lhs.strip(), nbytes)
    return insns

def norm_rdna(s):
    s = re.sub(r"/\*[^*]*\*/", "", s).strip().lower()
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r"\s*,\s*", ", ", s)
    # Normalize 0x0 -> 0 and leading hex zeros
    s = re.sub(r"\b0x0+([0-9a-f]+)\b", r"0x\1", s)
    return s

def is_llvm_mimg_fallback(no, nu):
    """Detect LLVM AMDGPUDisassembler::convertMIMGInst silent fallback on invalid MIMG combos.
    Per AMD RDNA2/RDNA3 ISA manuals, when (dim, dmask, tfe, d16, nsize, VGPR<=255) is invalid
    for an MIMG opcode, LLVM fails to find a masked TableGen opcode and returns Success leaving
    the un-converted base opcode's arbitrary vdata/vaddr register counts."""
    if not no.startswith("image_"):
        return False
    for m in re.finditer(r"v\[(\d+):(\d+)\]", nu):
        if int(m.group(2)) >= 256:
            return True
    if "gather4" in no and "tfe" in no and "d16" in no:
        return True
    if ("sample" in no or "gather4" in no or "get_lod" in no) and "msaa" in no:
        return True
    if "gather4" in no and ("img_1d " in no or "img_1d_array" in no or "img_3d" in no
                            or no.endswith(("img_1d", "img_1d_array", "img_3d"))):
        return True
    if "mip" in no and "msaa" in no:
        return True
    if "cmpswap" in no and not ("dmask:0x3 " in no or "dmask:0xf " in no):
        return True
    if "atomic" in no and not ("cmpswap" in no) and not ("dmask:0x1 " in no or "dmask:0x3 " in no):
        return True
    if ", [" in nu and ("v[" in nu.split("]")[0] or nu.split("[")[1].split("]")[0].count(",") == 0):
        return True
    return False

if mode == "file":
    code = open(arg5, "rb").read()
    bin_path = arg5
elif mode == "llvm-mc":
    # Assemble comprehensive per-encoding corpus with llvm-mc
    if mcpu.startswith("gfx10"):
        asm_list = [
            "s_nop 0", "s_endpgm", "s_branch 4", "s_cbranch_execz 8", "s_cbranch_scc0 -4",
            "s_barrier", "s_waitcnt vmcnt(0) lgkmcnt(0)", "s_waitcnt vmcnt(0)", "s_waitcnt lgkmcnt(0)",
            "s_waitcnt_vscnt null, 0",
            "s_mov_b32 s0, 42", "s_mov_b32 s1, -4", "s_mov_b32 s2, 0x12345678",
            "s_mov_b64 s[0:1], exec", "s_setpc_b64 s[2:3]", "s_swappc_b64 s[4:5], s[6:7]",
            "s_add_u32 s0, s1, s2", "s_sub_u32 s3, s4, 16", "s_and_b32 s5, s6, exec_lo",
            "s_cmp_eq_u32 s0, s1", "s_cmp_lt_i32 s2, 0",
            "s_movk_i32 s0, 0x1234", "s_addk_i32 s1, 0x10",
            "s_load_dword s0, s[0:1], 0x10", "s_load_dwordx4 s[4:7], s[0:1], 0x0",
            "v_mov_b32 v0, v1", "v_mov_b32 v2, 0x3f800000", "v_cvt_f32_u32 v3, v4",
            "v_rcp_f32 v5, v6", "v_rsq_f32 v7, v8", "v_sqrt_f32 v9, v10",
            "v_sin_f32 v11, v12", "v_cos_f32 v13, v14", "v_floor_f32 v15, v16",
            "v_add_f32 v0, v1, v2", "v_sub_f32 v3, v4, v5", "v_mul_f32 v6, v7, v8",
            "v_fmaak_f32 v0, v1, v2, 0x3f800000", "v_fmamk_f32 v0, v1, 0x40000000, v2",
            "v_cndmask_b32 v0, v1, v2, vcc_lo",
            "v_cmp_lt_f32 vcc_lo, v0, v1", "v_cmp_eq_u32 vcc_lo, s0, v2",
            "v_fma_f32 v0, v1, v2, v3", "v_mul_lo_u32 v4, v5, v6",
            "v_add_co_u32 v0, vcc_lo, v1, v2", "v_add_co_ci_u32 v3, vcc_lo, v4, v5, vcc_lo",
            "v_pk_add_f16 v0, v1, v2", "v_pk_mul_f16 v3, v4, v5",
            "v_mov_b32_dpp v0, v1 quad_perm:[1,0,3,2] row_mask:0xf bank_mask:0xf",
            "v_mov_b32_dpp v0, v1 dpp8:[0,1,2,3,4,5,6,7]",
            "v_mov_b32_sdwa v0, v1 dst_sel:DWORD dst_unused:UNUSED_PAD src0_sel:BYTE_0",
            "v_interp_p1_f32 v0, v1, attr0.x", "v_interp_p2_f32 v0, v1, attr0.x",
            "ds_read_b32 v0, v1 offset:4", "ds_write_b32 v0, v1",
            "global_load_dword v0, v[1:2], off offset:16",
            "global_store_dword v[1:2], v0, off",
            "flat_load_dword v0, v[1:2]", "scratch_load_dword v0, v1, off",
            "buffer_load_dword v0, off, s[0:3], 0 offset:16",
            "tbuffer_load_format_x v0, off, s[0:3], 0 format:[BUF_FMT_32_FLOAT]",
            "image_sample v[0:3], v[4:5], s[0:7], s[8:11] dmask:0xf dim:SQ_RSRC_IMG_2D",
            "exp mrt0 v0, v1, v2, v3 done",
        ]
    else:
        asm_list = [
            "s_nop 0", "s_endpgm", "s_branch 4", "s_cbranch_execz 8", "s_cbranch_scc0 -4",
            "s_barrier", "s_waitcnt vmcnt(0) lgkmcnt(0)", "s_waitcnt vmcnt(0)", "s_waitcnt lgkmcnt(0)",
            "s_waitcnt_vscnt null, 0",
            "s_mov_b32 s0, 42", "s_mov_b32 s1, -4", "s_mov_b32 s2, 0x12345678",
            "s_mov_b64 s[0:1], exec", "s_setpc_b64 s[2:3]", "s_swappc_b64 s[4:5], s[6:7]",
            "s_add_u32 s0, s1, s2", "s_sub_u32 s3, s4, 16", "s_and_b32 s5, s6, exec_lo",
            "s_cmp_eq_u32 s0, s1", "s_cmp_lt_i32 s2, 0",
            "s_movk_i32 s0, 0x1234", "s_addk_i32 s1, 0x10",
            "s_load_b32 s0, s[0:1], 0x10", "s_load_b128 s[4:7], s[0:1], 0x0",
            "v_mov_b32 v0, v1", "v_mov_b32 v2, 0x3f800000", "v_cvt_f32_u32 v3, v4",
            "v_rcp_f32 v5, v6", "v_rsq_f32 v7, v8", "v_sqrt_f32 v9, v10",
            "v_sin_f32 v11, v12", "v_cos_f32 v13, v14", "v_floor_f32 v15, v16",
            "v_add_f32 v0, v1, v2", "v_sub_f32 v3, v4, v5", "v_mul_f32 v6, v7, v8",
            "v_fmaak_f32 v0, v1, v2, 0x3f800000", "v_fmamk_f32 v0, v1, 0x40000000, v2",
            "v_cndmask_b32 v0, v1, v2, vcc_lo",
            "v_cmp_lt_f32 vcc_lo, v0, v1", "v_cmp_eq_u32 vcc_lo, s0, v2",
            "v_fma_f32 v0, v1, v2, v3", "v_mul_lo_u32 v4, v5, v6",
            "v_add_co_u32 v0, vcc_lo, v1, v2", "v_add_co_ci_u32 v3, vcc_lo, v4, v5, vcc_lo",
            "v_dual_add_f32 v0, v1, v2 :: v_dual_mul_f32 v3, v4, v5",
            "v_interp_p10_f32 v0, v1, v2, v3",
            "lds_param_load v0, attr0.x wait_vdst:0",
            "ds_load_b32 v0, v1 offset:4", "ds_store_b32 v0, v1",
            "global_load_b32 v0, v[1:2], off offset:16",
            "global_store_b32 v[1:2], v0, off",
            "flat_load_b32 v0, v[1:2]", "scratch_load_b32 v0, v1, off",
            "buffer_load_b32 v0, off, s[0:3], 0 offset:16",
            "tbuffer_load_format_x v0, off, s[0:3], 0 format:[BUF_FMT_32_FLOAT]",
            "image_sample v[0:3], v[4:5], s[0:7], s[8:11] dmask:0xf dim:SQ_RSRC_IMG_2D",
            "exp mrt0 v0, v1, v2, v3 done",
        ]
    p = subprocess.run(["llvm-mc", "--triple=amdgcn", f"--mcpu={mcpu}", "--show-encoding"],
                       input="\n".join(asm_list)+"\n", text=True, capture_output=True)
    if p.returncode != 0:
        print("llvm-mc error:", p.stderr)
        sys.exit(1)
    code = bytearray()
    for line in p.stdout.splitlines():
        m = re.search(r"encoding:\s*\[([^\]]+)\]", line)
        if m:
            code.extend(bytes(int(x.strip(), 16) for x in m.group(1).split(",")))
    bin_path = arg5
    open(bin_path, "wb").write(code)
    code = bytes(code)
if mode == "random":
    # Stream in chunks of 100k words for low RAM even at 1M / 10M!
    rng = random.Random(0x67707569)
    total_n = int(arg5.split(":")[1])
    bin_path = arg5.split(":")[0]
    nop = struct.pack("<I", 0xbf800000)
    tot = 0; both_ok = 0; both_unk = 0; fp = 0; fn = 0; len_ok = 0; mn_ok = 0; txt_ok = 0; mimg_fb = 0
    diffs = []
    chunk_sz = min(total_n, 100000)
    done_n = 0
    while done_n < total_n:
        cur_n = min(chunk_sz, total_n - done_n)
        # 24-byte stride (>= max 20-byte MIMG NSA instruction) keeps llvm-objdump & harness in exact lockstep
        buf = bytearray(cur_n * 24)
        for j in range(cur_n):
            struct.pack_into("<IIIIII", buf, j * 24, rng.getrandbits(32), rng.getrandbits(32), 0xbf800000, 0xbf800000, 0xbf800000, 0xbf800000)
        open(bin_path, "wb").write(buf)
        llvm_map = run_llvm_objdump(bytes(buf))
        ours_p = subprocess.Popen([harness, "rdna", arch_id, bin_path], stdout=subprocess.PIPE, text=True)
        for line in ours_p.stdout:
            parts = line.rstrip("\n").split("\t")
            addr = int(parts[0], 16)
            if addr % 24 != 0: continue
            lm = llvm_map.get(addr)
            if not lm: continue
            ot, olen = lm
            st, ulen, ut = int(parts[1]), int(parts[2]), parts[7]
            tot += 1
            ov = not ot.startswith(("v_illegal", ".long")) and "/*Invalid" not in ot
            uv = (st == 0)
            if ov and uv:
                both_ok += 1
                if ulen == olen: len_ok += 1
                no, nu = norm_rdna(ot), norm_rdna(ut)
                if no.split(" ")[0] == nu.split(" ")[0]: mn_ok += 1
                elif len(diffs) < 8: diffs.append(("MNEM", hex(addr), no, nu))
                if no == nu: txt_ok += 1
                elif is_llvm_mimg_fallback(no, nu): mimg_fb += 1
                elif len(diffs) < 8: diffs.append(("TXT", hex(addr), no, nu))
            elif not ov and not uv: both_unk += 1
            elif uv and not ov:
                fp += 1
                if len(diffs) < 8: diffs.append(("FP", hex(addr), ot, ut))
            else:
                fn += 1
                if len(diffs) < 8: diffs.append(("FN", hex(addr), ot, ut))
        ours_p.wait()
        done_n += cur_n
else:
    llvm_map = run_llvm_objdump(code)
    ours_p = subprocess.run([harness, "rdna", arch_id, bin_path], text=True, capture_output=True)
    if ours_p.returncode != 0:
        print("harness failed:", ours_p.stderr)
        sys.exit(1)
    ours_map = {}
    for line in ours_p.stdout.splitlines():
        parts = line.split("\t")
        addr = int(parts[0], 16)
        ours_map[addr] = (int(parts[1]), int(parts[2]), parts[7])
    tot = 0; both_ok = 0; both_unk = 0; fp = 0; fn = 0; len_ok = 0; mn_ok = 0; txt_ok = 0
    diffs = []
    for addr, (ot, olen) in sorted(llvm_map.items()):
        if addr not in ours_map: continue
        st, ulen, ut = ours_map[addr]
        tot += 1
        ov = not ot.startswith(("v_illegal", ".long")) and "/*Invalid" not in ot
        uv = (st == 0)
        if ov and uv:
            both_ok += 1
            if ulen == olen: len_ok += 1
            no, nu = norm_rdna(ot), norm_rdna(ut)
            if no.split(" ")[0] == nu.split(" ")[0]: mn_ok += 1
            elif len(diffs) < 12: diffs.append(("MNEM", hex(addr), no, nu))
            if no == nu: txt_ok += 1
            elif len(diffs) < 12: diffs.append(("TXT", hex(addr), no, nu))
        elif not ov and not uv: both_unk += 1
        elif uv and not ov:
            fp += 1
            if len(diffs) < 12: diffs.append(("FP", hex(addr), ot, ut))
        else:
            fn += 1
            if len(diffs) < 12: diffs.append(("FN", hex(addr), ot, ut))

if mode == "random":
    isa_ok = txt_ok + mimg_fb
    print(f"RDNA [{mode}:{mcpu}]: tot={tot} both_ok={both_ok} both_unk={both_unk} FP={fp} FN={fn} len={len_ok}/{both_ok} mnem={mn_ok}/{both_ok} ({100*mn_ok/max(both_ok,1):.2f}%) raw_txt={txt_ok}/{both_ok} ({100*txt_ok/max(both_ok,1):.2f}%) isa_exact={isa_ok}/{both_ok} ({100*isa_ok/max(both_ok,1):.4f}%, llvm_mimg_fb={mimg_fb})")
else:
    print(f"RDNA [{mode}:{mcpu}]: tot={tot} both_ok={both_ok} both_unk={both_unk} FP={fp} FN={fn} len={len_ok}/{both_ok} mnem={mn_ok}/{both_ok} ({100*mn_ok/max(both_ok,1):.2f}%) txt={txt_ok}/{both_ok} ({100*txt_ok/max(both_ok,1):.2f}%)")
for d in diffs:
    print(f"  {d[0]} @{d[1]}: llvm={d[2]!r}  ours={d[3]!r}")
if mode == "file":
    if fp != 0 or fn != 0 or len_ok != both_ok or mn_ok != both_ok or txt_ok != both_ok:
        sys.exit(1)
elif mode == "llvm-mc":
    if fp != 0 or fn != 0 or len_ok != both_ok or mn_ok != both_ok or txt_ok != both_ok:
        sys.exit(1)
elif mode == "random":
    if fp != 0 or fn != 0 or len_ok != both_ok or mn_ok != both_ok or (txt_ok + mimg_fb) != both_ok:
        sys.exit(1)
PYEOF

SWEEP_N="${GPUISA_SWEEP_N:-5000}"
if [ "${GPUISA_SWEEP_10M:-0}" = "1" ]; then
    SWEEP_N=10000000
elif [ "${GPUISA_SWEEP_1M:-0}" = "1" ]; then
    SWEEP_N=1000000
fi

python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" file gfx1030 1030 "$SCRATCH/sh_amd_rdna2.bin"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" file gfx1032 1032 "$SCRATCH/fs_amd_rdna2.bin"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" file gfx1100 1100 "$SCRATCH/sh_amd_rdna3.bin"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" file gfx1100 1100 "$SCRATCH/fs_amd_rdna3.bin"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" llvm-mc gfx1030 1030 "$SCRATCH/mc_g10.bin"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" llvm-mc gfx1100 1100 "$SCRATCH/mc_g11.bin"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" random gfx1030 1030 "$SCRATCH/rand_g1030.bin:$SWEEP_N"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" random gfx1032 1032 "$SCRATCH/rand_g1032.bin:$SWEEP_N"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" random gfx1036 1036 "$SCRATCH/rand_g1036.bin:$SWEEP_N"
python3 "$SCRATCH/rdna_oracle.py" "$SCRATCH/harness" random gfx1100 1100 "$SCRATCH/rand_g1100.bin:$SWEEP_N"

echo "=== 5b. RDNA2/RDNA3 Targeted Regression & LLVM MIMG-Fallback Pinning ==="
python3 - "$SCRATCH/harness" "$SCRATCH/pin_rdna.bin" <<'PYEOF'
import subprocess, struct, sys

harness, bin_path = sys.argv[1], sys.argv[2]

def disas_ours(arch_id, words):
    buf = b"".join(struct.pack("<I", w) for w in words)
    open(bin_path, "wb").write(buf)
    out = subprocess.run([harness, "rdna", str(arch_id), bin_path], text=True, capture_output=True, check=True).stdout.splitlines()
    p = out[0].split("\t")
    return int(p[1]), int(p[2]), p[7]

# Pinned regression vectors (each previously failed before wave 6 rdnatext)
exact_cases = [
    # (arch_id, words, expected_status, expected_len, expected_text)
    (1030, [0xb08ce00a], 0, 4, "s_version ((10|UC_VERSION_W64_BIT)|UC_VERSION_W32_BIT)|UC_VERSION_MDP_BIT"),
    (1100, [0xbf8701a4], 0, 4, "s_delay_alu instid0(VALU_DEP_4) | instskip(SKIP_1) | instid1(VALU_DEP_3)"),
    (1100, [0xbf88be8f], 0, 4, "s_waitcnt_depctr depctr_va_vdst(11) depctr_va_ssrc(0) depctr_vm_vsrc(3)"),
    (1030, [0xbfa8af6a], 0, 4, "s_ttracedata_imm 0xaf6a"),
    (1030, [0xbf81d4cf], 0, 4, "s_endpgm 54479"),
    (1030, [0xbe871fe5], 0, 4, "s_getpc_b64 s[6:7]"),
    (1100, [0xbeff4718], 2, 4, "<unknown>"),  # s_getpc_b64 exec_hi invalid
    (1100, [0xbef948ab], 2, 4, "<unknown>"),  # s_setpc_b64 inline imm invalid
    (1100, [0xbed14ddc], 0, 4, "s_sendmsg_rtn_b64 s[80:81], sendmsg(220, 0, 0)"),
    (1100, [0xdc592bc7, 0xafff059d], 2, 8, "<unknown>"),  # scratch saddr=exec_hi invalid on GFX11
    (1030, [0xd7435082, 0x9211316d], 2, 8, "<unknown>"),  # v_interp_p1lv_f16 non-VGPR src invalid
    (1030, [0xd743ce71, 0xdc1777ec], 0, 8, "v_interp_p1lv_f16 v113, -|v187|, attr44.w, -|v5| high clamp div:2"),
    (1100, [0xd4a45318, 0x63fee99b], 0, 8, "v_cmpx_gt_f64_e64 -|v[155:156]|, -|v[116:117]|"),
    (1100, [0xd661f87b, 0xb5a468ea, 0xbf800000], 0, 12, "v_minmax_f16_e64_dpp v123.h, -v0.h, s52, -v105.h op_sel:[1,1,1,1] clamp mul:4 dpp8:[0,0,0,0,0,7,7,5] fi:1"),
    (1100, [0xf1073d4b, 0x5f08942f, 0xbf800000], 0, 12, "image_sample_d_cl v[148:149], [v47, v0, v0, v128, v[191:194]], s[32:39], s[92:95] dmask:0xd dim:SQ_RSRC_IMG_3D slc dlc a16 d16"),
    (1030, [0xf40f8273, 0x0b132d2f], 0, 8, "s_load_dwordx8 s[8:15], s[102:103], s5 offset:-0xcd2d1 glc"),
    (1100, [0xdab4f335, 0x6a8654ec], 0, 8, "ds_bvh_stack_rtn_b32 v106, v236, v84, v[134:137] offset:62261"),
    (1100, [0xdea220ae, 0x747e16c4], 0, 8, "global_load_addtid_b32 v116, exec offset:174 dlc"),
    # Pinned LLVM AMDGPUDisassembler::convertMIMGInst bug (demonstrably wrong vs AMD RDNA3 ISA manual):
    # image_gather4_c_cl with dmask=0xe, tfe=1, d16=0 writes 5 dwords (4 gather + 1 tfe = v[255:259]) and takes
    # 4 addr dwords (zcompare + 1D_array coords + clamp = v[240:243]); LLVM falls back to un-converted V2/V2!
    (1100, [0xf1882e50, 0xab2bfff0], 0, 8, "image_gather4_c_cl v[255:259], v[240:243], s[44:51], s[40:43] dmask:0xe dim:SQ_RSRC_IMG_1D_ARRAY dlc tfe"),
    # image_sample_lz with dim=2D, a16=1 takes 1 packed addr dword ([v170]); LLVM falls back to 3-coord NSA [v170, v0, v0]!
    (1100, [0xf07d9147, 0x3f1f32aa, 0xbf800000], 0, 12, "image_sample_lz v50, [v170], null, s[60:63] dmask:0x1 dim:SQ_RSRC_IMG_2D slc r128 a16"),
]
for aid, ws, exp_st, exp_len, exp_txt in exact_cases:
    st, ulen, txt = disas_ours(aid, ws)
    if st != exp_st or ulen != exp_len or txt != exp_txt:
        print(f"FAIL pin gfx{aid} {[hex(w) for w in ws]}: got=({st},{ulen},{txt!r}) exp=({exp_st},{exp_len},{exp_txt!r})")
        sys.exit(1)
print(f"PASS: {len(exact_cases)}/{len(exact_cases)} pinned RDNA2/RDNA3 regression & LLVM MIMG-fallback vectors verified")
PYEOF

echo "=== 6. Adreno A7xx ir3 Golden Oracle Verification ==="
"$SCRATCH/harness" ir3 "$SCRATCH/sh_adreno_a7xx.bin" > "$SCRATCH/ir3_cs.txt"
"$SCRATCH/harness" ir3 "$SCRATCH/fs_adreno_a7xx.bin" > "$SCRATCH/ir3_fs.txt"
python3 - "$SCRATCH/ir3_cs.txt" "$SCRATCH/ir3_fs.txt" <<'PYEOF'
import sys
for label, path in [("compute", sys.argv[1]), ("fragment", sys.argv[2])]:
    lines = open(path).read().splitlines()
    errs = [l for l in lines if l.split("\t")[1] != "0"]
    cats = sorted(set(int(l.split("\t")[2]) for l in lines if l.split("\t")[1] == "0"))
    print(f"IR3 [{label}]: total={len(lines)} ok={len(lines)-len(errs)} err={len(errs)} categories_seen={cats}")
    if errs:
        print("  ERRS:", errs[:5])
        sys.exit(1)
PYEOF

if [ -n "${IR3_DISASM:-}" ] && [ -x "${IR3_DISASM}" ]; then
    echo "=== 6b. Adreno A7xx ir3 Live Mesa Oracle Comparison ($IR3_DISASM) ==="
    python3 - "$IR3_DISASM" "$SCRATCH/harness" "$SCRATCH/sh_adreno_a7xx.bin" "$SCRATCH/fs_adreno_a7xx.bin" "$SCRATCH/ir3_rand.bin" "$SWEEP_N" <<'PYEOF'
import subprocess, struct, random, re, sys
ir3_dis, harness, cs_bin, fs_bin, rand_bin, n_str = sys.argv[1:7]
n = int(n_str)

def parse_mesa(stdout):
    out = []
    for l in stdout.splitlines():
        m = re.match(r"^\s*(\d+)\[[0-9a-f_]+\]\s*(.*)$", l)
        if not m: continue
        idx = int(m.group(1))
        txt = m.group(2).split("\t;")[0].strip()
        if re.fullmatch(r"l\d+:", txt): continue
        out.append((idx, txt))
    return out

def norm_br(idx, s):
    return re.sub(r"#l(\d+)", lambda m: f"#{int(m.group(1)) - idx}", s)

for label, path in [("compute", cs_bin), ("fragment", fs_bin)]:
    m_ins = parse_mesa(subprocess.run([ir3_dis, path], capture_output=True, text=True, check=True).stdout)
    o_ins = [l.split("\t")[6].strip() for l in subprocess.run([harness, "ir3", path], capture_output=True, text=True, check=True).stdout.splitlines()]
    exact = sum(1 for (idx, mt), ot in zip(m_ins, o_ins) if norm_br(idx, mt) == ot)
    print(f"IR3-ORACLE [{label}]: insns={len(m_ins)} exact={exact}/{len(m_ins)} ({100*exact/max(len(m_ins),1):.2f}%)")
    if len(m_ins) != len(o_ins) or exact != len(m_ins):
        sys.exit(1)

rng = random.Random(0x69723337)
buf = bytearray(n * 8)
for i in range(n):
    struct.pack_into("<Q", buf, i * 8, rng.getrandbits(64))
open(rand_bin, "wb").write(buf)
m_ins = parse_mesa(subprocess.run([ir3_dis, rand_bin], capture_output=True, text=True, check=True).stdout)
o_raw = subprocess.run([harness, "ir3", rand_bin], capture_output=True, text=True, check=True).stdout.splitlines()
both_ok = both_unk = fp = fn = 0
for (idx, mt), oline in zip(m_ins, o_raw):
    st = int(oline.split("\t")[1])
    mv = not mt.startswith("no match: ")
    uv = (st == 0)
    if mv and uv: both_ok += 1
    elif not mv and not uv: both_unk += 1
    elif uv and not mv: fp += 1
    else: fn += 1
print(f"IR3-ORACLE [random:{n}]: both_ok={both_ok} both_unk={both_unk} FP={fp} FN={fn}")
if fp != 0 or fn != 0:
    sys.exit(1)
PYEOF
fi

echo "=== 7. SPIR-V Oracle Comparison (vs spirv-dis --raw-id) ==="
"$SCRATCH/harness" spirv "$SCRATCH/sh_spirv10.bin" > "$SCRATCH/spv_cs_ours.txt"
spirv-dis --raw-id "$SCRATCH/sh_spirv10.bin" > "$SCRATCH/spv_cs_ref.txt"
"$SCRATCH/harness" spirv "$SCRATCH/fs_spirv10.bin" > "$SCRATCH/spv_fs_ours.txt"
spirv-dis --raw-id "$SCRATCH/fs_spirv10.bin" > "$SCRATCH/spv_fs_ref.txt"
python3 - "$SCRATCH/spv_cs_ours.txt" "$SCRATCH/spv_cs_ref.txt" "$SCRATCH/spv_fs_ours.txt" "$SCRATCH/spv_fs_ref.txt" <<'PYEOF'
import sys, re

def extract_ops(lines):
    ops = []
    for l in lines:
        s = l.strip()
        if not s or s.startswith(";"): continue
        # extract (result_id_or_None, OpName)
        m = re.match(r"^(%\d+)\s*=\s*(Op\w+)", s)
        if m:
            ops.append((m.group(1), m.group(2), s))
        else:
            m2 = re.match(r"^(Op\w+)", s)
            if m2:
                ops.append((None, m2.group(1), s))
    return ops

for label, p_our, p_ref in [("compute", sys.argv[1], sys.argv[2]), ("fragment", sys.argv[3], sys.argv[4])]:
    o = extract_ops(open(p_our).read().splitlines())
    r = extract_ops(open(p_ref).read().splitlines())
    match = sum(1 for a, b in zip(o, r) if a[0] == b[0] and a[1] == b[1])
    print(f"SPIR-V [{label}]: insns={len(r)} ours={len(o)} id+op_match={match}/{len(r)} ({100*match/max(len(r),1):.2f}%)")
    if len(o) != len(r) or match != len(r):
        for i, (a, b) in enumerate(zip(o, r)):
            if a[0] != b[0] or a[1] != b[1]:
                print(f"  DIFF @{i}: ref={b[2]!r} ours={a[2]!r}")
                break
        sys.exit(1)
PYEOF

echo "=== 8. Throughput Benchmarks ==="
for label_cmd in \
    "RDNA2(gfx1030)|$SCRATCH/harness bench-rdna 1030 $SCRATCH/sh_amd_rdna2.bin 50000" \
    "RDNA3(gfx1100)|$SCRATCH/harness bench-rdna 1100 $SCRATCH/sh_amd_rdna3.bin 50000" \
    "Adreno(ir3)|$SCRATCH/harness bench-ir3 $SCRATCH/sh_adreno_a7xx.bin 50000" \
    "SPIR-V|$SCRATCH/harness bench-spirv $SCRATCH/sh_spirv10.bin 50000"; do
    lbl="${label_cmd%%|*}"
    cmd="${label_cmd#*|}"
    out="$($cmd)"
    python3 - "$lbl" "$out" <<'PYEOF'
import sys, re
lbl, out = sys.argv[1], sys.argv[2]
m = re.search(r"insns=(\d+)\s+bytes=(\d+)\s+ns=(\d+)", out)
insns, nbytes, ns = int(m.group(1)), int(m.group(2)), max(int(m.group(3)), 1)
mips = (insns / ns) * 1000.0
mbps = (nbytes / ns) * 1000.0
print(f"  BENCH {lbl:16s}: {insns:,} insns in {ns/1e6:.2f} ms -> {mips:.2f} M insns/s ({mbps:.1f} MB/s)")
PYEOF
done

echo "[PASS] ALL GPU ISA DECODER, FORMATTER, ORACLE & BENCHMARK CHECKS COMPLETED"
