#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRATCH="$REPO_ROOT/.a64dec_test_scratch_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

cd "$REPO_ROOT"

echo "=== 1. Zero-Byte Import Guarantee ==="
cat > "$SCRATCH/imp_only.asm" <<'EOF'
import "tools/defogger/arch/a64/types.asm" as t
import "tools/defogger/arch/a64/tables.asm" as tbl
import "tools/defogger/arch/a64/decode.asm" as a64d
import "tools/defogger/arch/a64/format.asm" as a64f
EOF
nice -n 10 "$SAPPHIRE" build --target x86 "$SCRATCH/imp_only.asm" -o "$SCRATCH/imp_only.bin"
imp_sz=$(wc -c < "$SCRATCH/imp_only.bin")
if [ "$imp_sz" -ne 0 ]; then
    echo "FAIL: import-only emitted $imp_sz bytes (expected 0)"
    exit 1
fi
echo "PASS: import-only emits 0 bytes"

echo "=== 2. Contract Verification (sapphire advise --contracts) ==="
cat > "$SCRATCH/adv_check.asm" <<'EOF'
import "tools/defogger/arch/a64/types.asm" as t
import "tools/defogger/arch/a64/tables.asm" as tbl
import "tools/defogger/arch/a64/decode.asm" as a64d
import "tools/defogger/arch/a64/format.asm" as a64f
bits 64
org 0x400000
emit a64d.text
emit a64f.text
emit a64f.rodata
emit tbl.rodata
EOF
adv_out=$(nice -n 10 "$SAPPHIRE" advise --no-lint --no-fmt --target sysv_x64 --contracts "$SCRATCH/adv_check.asm")
if echo "$adv_out" | grep -qE '\[(VIOLATED|UNPROVEN)\]|\[[a-z0-9-]+\]$'; then
    echo "FAIL: sapphire advise reported findings:"
    echo "$adv_out"
    exit 1
fi
proven_cnt=$(echo "$adv_out" | grep -c '^\[PROVEN' || true)
echo "PASS: $proven_cnt/$proven_cnt contracts [PROVEN], 0 advise findings"

echo "=== 3. Build Native x86-64 Harness & Run Structured Unit Tests ==="
nice -n 10 "$SAPPHIRE" build --target x86 tests/defogger/fixtures/a64dec/harness.asm -o "$SCRATCH/harness"
chmod +x "$SCRATCH/harness"
unit_out=$("$SCRATCH/harness" unit)
if [ "$unit_out" != "UNIT_PASS" ]; then
    echo "FAIL: harness unit tests returned: $unit_out"
    exit 1
fi
echo "PASS: native structured unit tests ($unit_out)"

# Shared Python oracle comparator (streams both sides for low memory & speed)
cat > "$SCRATCH/oracle_cmp.py" <<'PYEOF'
import subprocess, re, struct, sys, os, collections

label = sys.argv[1]
harness = sys.argv[2]
bin_path = sys.argv[3]
elf_path = sys.argv[4]
base_addr = int(sys.argv[5], 0)
min_mnem_pct = float(sys.argv[6])
min_txt_pct = float(sys.argv[7])
max_fp_pct = float(sys.argv[8])
require_zero_fn = (sys.argv[9] == "1")

def norm(s):
    s = s.split("//")[0].strip().lower()
    s = re.sub(r"\s*<[^>]+>\s*", "", s)
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r"\s*,\s*", ", ", s)
    s = re.sub(r"#(-?)(\d+\.\d+)", lambda m: f"#{m.group(1)}{float(m.group(2)):.8f}", s)
    s = re.sub(r"#(-?)(0x[0-9a-f]+|\d+)(?!\.)", lambda m: f"#{m.group(1) or ''}{hex(int(m.group(2),0))}", s)
    s = re.sub(r"\b0x0+([0-9a-f]+)\b", r"0x\1", s)
    return s.strip()

ours_p = subprocess.Popen([harness, "stream", bin_path, hex(base_addr)], stdout=subprocess.PIPE, text=True)
obj_p  = subprocess.Popen(["llvm-objdump", "-d", "-z", "--triple=aarch64", "--mattr=+all", elf_path], stdout=subprocess.PIPE, text=True)

obj_iter = (m for l in obj_p.stdout
            if (m := re.match(r"^\s*([0-9a-f]+):\s+([0-9a-f]{8})\s+(.*)$", l))
            and int(m.group(1), 16) >= base_addr)

tot = 0; both_ok = 0; both_unk = 0; fp = 0; fn = 0; mn_ok = 0; txt_ok = 0
diffs = []
for our_line, om in zip(ours_p.stdout, obj_iter):
    p = our_line.rstrip("\n").split("\t")
    st, uw, ut = int(p[1]), p[2], p[4]
    ow, ot = om.group(2), om.group(3).strip()
    tot += 1
    ov = (ot != "<unknown>"); uv = (st == 0)
    if ov and uv:
        both_ok += 1
        no, nu = norm(ot), norm(ut)
        if no.split(" ")[0] == nu.split(" ")[0]: mn_ok += 1
        if no == nu: txt_ok += 1
        elif len(diffs) < 15: diffs.append(("DIFF", ow, no, nu))
    elif not ov and not uv:
        both_unk += 1
    elif uv and not ov:
        fp += 1
        if len(diffs) < 15: diffs.append(("FP", ow, ot, ut))
    else:
        fn += 1
        if require_zero_fn and len(diffs) < 15: diffs.append(("FN", ow, ot, ut))

ours_p.wait(); obj_p.wait()
mn_pct = 100.0 * mn_ok / max(both_ok, 1)
txt_pct = 100.0 * txt_ok / max(both_ok, 1)
fp_pct = 100.0 * fp / max(tot, 1)
print(f"ORACLE [{label}]: words={tot} both_ok={both_ok} both_unk={both_unk} FP={fp} ({fp_pct:.4f}%) FN={fn} mnem={mn_ok}/{both_ok} ({mn_pct:.4f}%) txt={txt_ok}/{both_ok} ({txt_pct:.4f}%)")
if fp_pct > max_fp_pct or mn_pct < min_mnem_pct or txt_pct < min_txt_pct or (require_zero_fn and fn > 0):
    print(f"FAIL [{label}]: thresholds not met (sample diffs):")
    for d in diffs:
        print(f"  {d[0]} ({d[1]}): obj={d[2]!r}  ours={d[3]!r}")
    sys.exit(1)
PYEOF

echo "=== 4. Oracle 1: ./sapphire Self-Hosted AArch64 ELF Binary (~305 KB) ==="
python3 "$SCRATCH/oracle_cmp.py" "sapphire-elf" "$SCRATCH/harness" "$SAPPHIRE" "$SAPPHIRE" 0x400000 100.0 100.0 0.0 1

echo "=== 5. Oracle 2: AArch64 std/ Code (mem, str, math, fmt, simd/f32) ==="
cat > "$SCRATCH/std_a64.asm" <<'EOF'
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/math/math.hydro" as math
import "std/fmt.hydro" as fmt
import "std/math/vec_f32.hydro" as sf32
org 0
emit mem.text
emit str.text
emit math.text
emit fmt.text
emit sf32.text
EOF
nice -n 10 "$SAPPHIRE" build --target aarch64 "$SCRATCH/std_a64.asm" -o "$SCRATCH/std_a64.bin"
python3 - "$SCRATCH/std_a64.bin" "$SCRATCH/std_a64.elf" <<'PYEOF'
import struct, sys
code = open(sys.argv[1], "rb").read()
off = 120; vaddr = 0x400000; filesz = off + len(code)
ehdr = struct.pack("<16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01"+b"\x00"*9, 2, 183, 1, vaddr+off, 64, 0, 0, 64, 56, 1, 0, 0, 0)
phdr = struct.pack("<IIQQQQQQ", 1, 5, 0, vaddr, vaddr, filesz, filesz, 0x1000)
open(sys.argv[2], "wb").write(ehdr + phdr + code)
PYEOF
python3 "$SCRATCH/oracle_cmp.py" "sapphire-std-a64" "$SCRATCH/harness" "$SCRATCH/std_a64.bin" "$SCRATCH/std_a64.elf" 0x400078 100.0 100.0 0.0 1

echo "=== 6. Oracle 3: Exhaustive Generated Corpus (llvm-mc, All ISA Classes) ==="
python3 - "$SCRATCH/corpus3.bin" "$SCRATCH/corpus3.elf" <<'PYEOF'
import subprocess, re, struct, sys

asm_lines = [
    # Base DP imm
    "adr x0, #0x100", "adrp x1, #0x4000",
    "add x0, x1, #0x123", "add x0, sp, #0x10", "mov sp, x0", "adds w2, w3, #0x5, lsl #12",
    "sub x4, x5, #0x20", "subs x6, x7, #0x1", "cmp x8, #0x42", "cmn w9, #0x7",
    "and x0, x1, #0xff", "orr x2, x3, #0x1010101010101010", "eor w4, w5, #0xf0f0f0f0",
    "ands x6, x7, #0x7", "tst x8, #0x1", "mov x9, #0x5555555555555555",
    "movz x0, #0x1234, lsl #16", "movn w1, #0x1234", "movk x2, #0xabcd, lsl #48",
    "asr x0, x1, #5", "lsl w2, w3, #7", "lsr x4, x5, #12", "ror x6, x7, #3",
    "sbfiz x0, x1, #4, #8", "sbfx w2, w3, #2, #6", "ubfiz x4, x5, #3, #5", "ubfx w6, w7, #1, #4",
    "sxtb x0, w1", "sxth x2, w3", "sxtw x4, w5", "uxtb w6, w7", "uxth w8, w9",
    "bfi x0, x1, #4, #8", "bfxil w2, w3, #2, #6", "bfc x4, #4, #8", "extr x0, x1, x2, #15",
    # MTE DP
    "addg x0, sp, #0x20, #3", "subg x1, x2, #0x40, #5",
    "subp x0, x1, x2", "subps x3, x4, x5", "cmpp x6, x7", "irg x8, x9, x10", "gmi x11, x12, x13",
    # Base DP reg
    "udiv x0, x1, x2", "sdiv w3, w4, w5", "lsl x0, x1, x2", "lsr w3, w4, w5", "asr x6, x7, x8", "ror w9, w10, w11",
    "crc32b w0, w1, w2", "crc32h w0, w1, w2", "crc32w w0, w1, w2", "crc32x w0, w1, x2",
    "crc32cb w0, w1, w2", "crc32ch w0, w1, w2", "crc32cw w0, w1, w2", "crc32cx w0, w1, x2",
    "rbit x0, x1", "rev16 w2, w3", "rev32 x4, x5", "rev x6, x7", "rev w8, w9", "clz x10, x11", "cls w12, w13",
    "and x0, x1, x2, lsl #3", "bic w3, w4, w5, lsr #2", "orr x6, x7, x8, asr #4", "orn w9, w10, w11, ror #1",
    "eor x0, x1, x2", "eon x3, x4, x5", "ands x6, x7, x8", "bics x9, x10, x11", "mov x0, x1", "mvn w2, w3", "tst x4, x5",
    "add x0, x1, x2, lsl #2", "adds x3, x4, x5", "sub w6, w7, w8, asr #3", "subs x9, x10, x11",
    "neg x0, x1", "negs w2, w3", "cmp x4, x5", "cmn w6, w7",
    "add x0, sp, w1, uxtw #2", "sub x2, x3, w4, sxtw #3", "cmp sp, w5, uxtw",
    "adc x0, x1, x2", "adcs w3, w4, w5", "sbc x6, x7, x8", "sbcs w9, w10, w11", "ngc x0, x1", "ngcs w2, w3",
    "rmif x0, #5, #0xf", "setf8 w1", "setf16 w2",
    "ccmp x0, x1, #0x4, eq", "ccmn w2, #0x5, #0x2, ne",
    "csel x0, x1, x2, eq", "csinc x3, x4, x5, ne", "csinv w6, w7, w8, lt", "csneg x9, x10, x11, ge",
    "cset x0, eq", "csetm w1, hi", "cinc x2, x3, ls", "cinv w4, w5, mi", "cneg x6, x7, pl",
    "madd x0, x1, x2, x3", "msub w4, w5, w6, w7", "mul x8, x9, x10", "mneg w11, w12, w13",
    "smaddl x0, w1, w2, x3", "smsubl x4, w5, w6, x7", "smull x8, w9, w10", "smnegl x11, w12, w13",
    "umaddl x0, w1, w2, x3", "umsubl x4, w5, w6, x7", "umull x8, w9, w10", "umnegl x11, w12, w13",
    "smulh x0, x1, x2", "umulh x3, x4, x5",
    # Branches & System
    "b #0x40", "bl #0x80", "b.eq #0x20", "b.ne #-0x20", "bc.lt #0x10",
    "cbz x0, #0x30", "cbnz w1, #-0x10", "tbz x2, #35, #0x14", "tbnz w3, #5, #-0x14",
    "br x0", "blr x1", "ret", "ret x2", "eret", "drps",
    "braaz x0", "brabz x1", "blraaz x2", "blrabz x3", "retaa", "retab", "eretaa", "eretab",
    "braa x0, x1", "brab x2, sp", "blraa x3, x4", "blrab x5, x6",
    "svc #0x0", "hvc #0x1", "smc #0x2", "brk #0x3", "hlt #0x4", "udf #0x42", "dcps1", "dcps2 #0x5", "dcps3",
    "nop", "yield", "wfe", "wfi", "sev", "sevl", "esb", "csdb", "bti c", "bti j", "bti jc",
    "paciasp", "autiasp", "pacibsp", "autibsp", "xpaclri",
    "clrex", "dsb sy", "dmb ish", "isb", "sb", "ssbb", "pssbb",
    "msr spsel, #0x1", "msr daifset, #0xf", "msr daifclr, #0x2", "cfinv", "xaflag", "axflag",
    "mrs x0, tpidr_el0", "msr tpidr_el0, x1", "mrs x2, mdscr_el1", "mrs x3, dbgbvr0_el1",
    "mrs x4, pmccntr_el0", "mrs x5, id_aa64pfr0_el1", "mrs x6, s3_3_c15_c0_0",
    "ic ialluis", "dc cvac, x0", "tlbi vmalle1is", "at s1e1r, x1",
    # PAuth
    "pacia x0, x1", "pacib x2, sp", "pacda x3, x4", "pacdb x5, x6",
    "autia x0, x1", "autib x2, sp", "autda x3, x4", "autdb x5, x6",
    "paciza x0", "pacdza x1", "autiza x2", "autdza x3", "xpaci x4", "xpacd x5", "pacga x0, x1, sp",
    "ldraa x0, [x1, #0x10]", "ldrab x2, [x3, #-0x18]!",
    # Loads & Stores + LSE + RCPC + MTE + AdvSIMD Struct
    "ldr x0, [sp]", "ldr x1, [x2, #0x18]", "str w3, [x4, #0x4]",
    "ldrb w0, [x1, #1]", "strb w2, [x3, #2]", "ldrh w4, [x5, #4]", "strh w6, [x7, #6]",
    "ldrsb x0, [x1, #1]", "ldrsb w2, [x3, #2]", "ldrsh x4, [x5, #4]", "ldrsw x6, [x7, #8]",
    "ldr x0, [x1, #0x10]!", "str x2, [x3], #-0x10", "ldur x4, [x5, #-0x8]", "stur w6, [x7, #-0x4]",
    "ldtr x0, [x1, #0x8]", "sttr w2, [x3, #-0x4]",
    "ldr x0, [x1, x2, lsl #3]", "ldr w3, [x4, w5, uxtw #2]", "strb w6, [x7, x8]",
    "ldr s0, [x1, #0x4]", "str d1, [x2, #0x8]", "ldr q2, [x3, #0x10]", "str h3, [x4, #0x2]", "ldr b4, [x5, #0x1]",
    "ldr x0, #0x40", "ldrsw x1, #0x44", "ldr d2, #0x48", "prfm pldl1keep, [x0, #0x40]",
    "stp x29, x30, [sp, #-0x10]!", "ldp x29, x30, [sp], #0x10", "ldpsw x0, x1, [x2, #0x8]",
    "ldnp x0, x1, [x2, #0x10]", "stnp q0, q1, [x3, #0x20]",
    "ldxr x0, [x1]", "stxr w2, x0, [x1]", "ldaxr w3, [x4]", "stlxr w5, w3, [x4]",
    "ldxp x0, x1, [x2]", "stxp w3, x0, x1, [x2]", "ldaxp x4, x5, [x6]", "stlxp w7, x4, x5, [x6]",
    "ldar x0, [x1]", "stlr w2, [x3]", "ldarb w4, [x5]", "stlrh w6, [x7]",
    "cas x0, x1, [x2]", "casal w3, w4, [x5]", "casb w0, w1, [x2]", "cash w3, w4, [x5]",
    "casp x0, x1, x2, x3, [x4]", "caspal w0, w1, w2, w3, [x4]",
    "swp x0, x1, [x2]", "swpal w3, w4, [x5]", "ldadd x0, x1, [x2]", "ldaddal x0, x1, [x2]",
    "ldclr w0, w1, [x2]", "ldeor x0, x1, [x2]", "ldset x0, x1, [x2]",
    "ldsmax x0, x1, [x2]", "ldsmin x0, x1, [x2]", "ldumax x0, x1, [x2]", "ldumin x0, x1, [x2]",
    "stadd x0, [x1]", "staddl w2, [x3]", "stsetl x4, [x5]",
    "ldapr x0, [x1]", "ldaprb w2, [x3]", "ldaprh w4, [x5]",
    "ldapur x0, [x1, #-0x8]", "stlur w2, [x3, #0x4]",
    "stg x0, [x1, #0x10]", "stzg x0, [x1, #0x20]!", "st2g x0, [x1], #0x20", "stgp x0, x1, [x2, #0x10]", "ldg x0, [x1, #0x10]",
    "ld1 { v0.16b }, [x0]", "ld2 { v0.4s, v1.4s }, [x1], #0x20", "st3 { v0.8h, v1.8h, v2.8h }, [x2], x3",
    "ld4r { v0.2d, v1.2d, v2.2d, v3.2d }, [x4]", "ld1 { v0.s }[2], [x5]", "st2 { v0.h, v1.h }[3], [x6], #0x4",
    # Scalar FP
    "fadd s0, s1, s2", "fsub d3, d4, d5", "fmul h6, h7, h8", "fdiv d0, d1, d2",
    "fmax s0, s1, s2", "fmin d3, d4, d5", "fmaxnm s0, s1, s2", "fminnm d3, d4, d5", "fnmul d0, d1, d2",
    "fmadd d0, d1, d2, d3", "fmsub s4, s5, s6, s7", "fnmadd d0, d1, d2, d3", "fnmsub s4, s5, s6, s7",
    "fmov s0, s1", "fabs d2, d3", "fneg h4, h5", "fsqrt d6, d7",
    "fcvt d0, s1", "fcvt s2, d3", "fcvt h4, s5", "bfcvt h0, s1",
    "frintn d0, d1", "frintp d2, d3", "frintm d4, d5", "frintz d6, d7", "frinta s0, s1", "frintx s2, s3", "frinti s4, s5",
    "frint32z s0, s1", "frint64x d2, d3",
    "fcmp d0, d1", "fcmp s2, #0.0", "fcmpe d3, d4", "fcmpe h5, #0.0",
    "fccmp d0, d1, #0x4, eq", "fccmpe s2, s3, #0x0, lt",
    "fcsel d0, d1, d2, ge", "fmov d0, #1.0", "fmov s1, #-2.5", "fmov h2, #0.5",
    "fmov w0, s1", "fmov d2, x3", "fmov x4, v5.d[1]", "fmov v6.d[1], x7",
    "scvtf d0, x1", "ucvtf s2, w3", "fcvtzs x4, d5", "fcvtzu w6, s7",
    "fcvtns x0, d1", "fcvtnu w2, s3", "fcvtas x4, d5", "fcvtps x6, d7", "fcvtms x8, d9", "fjcvtzs w0, d1",
    "scvtf d0, x1, #8", "fcvtzs w2, s3, #4",
    # Crypto
    "aese v0.16b, v1.16b", "aesd v2.16b, v3.16b", "aesmc v4.16b, v5.16b", "aesimc v6.16b, v7.16b",
    "sha1c q0, s1, v2.4s", "sha1p q3, s4, v5.4s", "sha1m q6, s7, v8.4s",
    "sha1su0 v0.4s, v1.4s, v2.4s", "sha1h s3, s4", "sha1su1 v5.4s, v6.4s",
    "sha256h q0, q1, v2.4s", "sha256h2 q3, q4, v5.4s", "sha256su0 v6.4s, v7.4s", "sha256su1 v8.4s, v9.4s, v10.4s",
    "sha512h q0, q1, v2.2d", "sha512h2 q3, q4, v5.2d", "sha512su0 v6.2d, v7.2d", "sha512su1 v8.2d, v9.2d, v10.2d",
    "eor3 v0.16b, v1.16b, v2.16b, v3.16b", "bcax v4.16b, v5.16b, v6.16b, v7.16b",
    "rax1 v0.2d, v1.2d, v2.2d", "xar v3.2d, v4.2d, v5.2d, #0x7",
    "sm3ss1 v0.4s, v1.4s, v2.4s, v3.4s", "sm3tt1a v0.4s, v1.4s, v2.s[1]", "sm3tt2b v3.4s, v4.4s, v5.s[2]",
    "sm3partw1 v0.4s, v1.4s, v2.4s", "sm3partw2 v3.4s, v4.4s, v5.4s",
    "sm4e v0.4s, v1.4s", "sm4ekey v2.4s, v3.4s, v4.4s",
    # AdvSIMD
    "add v0.16b, v1.16b, v2.16b", "sub v3.4s, v4.4s, v5.4s", "mul v6.8h, v7.8h, v8.8h",
    "mla v0.4s, v1.4s, v2.4s", "mls v3.8h, v4.8h, v5.8h", "sqadd v6.2d, v7.2d, v8.2d",
    "and v0.16b, v1.16b, v2.16b", "orr v3.8b, v4.8b, v5.8b", "mov v6.16b, v7.16b",
    "eor v0.16b, v1.16b, v2.16b", "bsl v3.16b, v4.16b, v5.16b", "bit v6.8b, v7.8b, v8.8b", "bif v9.16b, v10.16b, v11.16b",
    "fadd v0.4s, v1.4s, v2.4s", "fsub v3.2d, v4.2d, v5.2d", "fmul v6.4s, v7.4s, v8.4s",
    "fmla v0.4s, v1.4s, v2.4s", "fmls v3.2d, v4.2d, v5.2d", "fdiv v6.4s, v7.4s, v8.4s",
    "fadd v0.8h, v1.8h, v2.8h", "fmul v3.4h, v4.4h, v5.4h", "fmla v6.8h, v7.8h, v8.8h",
    "sdot v0.4s, v1.16b, v2.16b", "udot v3.2s, v4.8b, v5.8b", "usdot v6.4s, v7.16b, v8.16b",
    "fcmla v0.4s, v1.4s, v2.4s, #90", "fcadd v3.2d, v4.2d, v5.2d, #270",
    "bfdot v0.4s, v1.8h, v2.8h", "bfmmla v3.4s, v4.8h, v5.8h",
    "smmla v0.4s, v1.16b, v2.16b", "ummla v3.4s, v4.16b, v5.16b", "usmmla v6.4s, v7.16b, v8.16b",
    "sqrdmlah v0.4s, v1.4s, v2.4s", "sqrdmlsh v3.8h, v4.8h, v5.8h",
    "dup v0.4s, w1", "dup v2.2d, v3.d[1]", "mov w4, v5.s[2]", "umov w6, v7.h[3]", "smov x8, v9.b[4]",
    "mov v0.s[1], w2", "mov v3.d[0], v4.d[1]",
    "uzp1 v0.4s, v1.4s, v2.4s", "trn1 v3.8h, v4.8h, v5.8h", "zip1 v6.16b, v7.16b, v8.16b",
    "uzp2 v0.2d, v1.2d, v2.2d", "trn2 v3.4s, v4.4s, v5.4s", "zip2 v6.8b, v7.8b, v8.8b",
    "tbl v0.16b, { v1.16b, v2.16b }, v3.16b", "tbx v4.8b, { v5.16b, v6.16b, v7.16b }, v8.8b",
    "ext v0.16b, v1.16b, v2.16b, #0x4",
    "movi v0.4s, #0x42, lsl #8", "mvni v1.8h, #0x12", "movi v2.16b, #0xff", "movi v3.2d, #0xff00ff00ff00ff00",
    "fmov v4.4s, #1.0", "fmov v5.2d, #-2.0",
    "cnt v0.16b, v1.16b", "mvn v2.16b, v3.16b", "rbit v4.8b, v5.8b", "abs v6.4s, v7.4s", "neg v8.2d, v9.2d",
    "rev64 v0.4s, v1.4s", "rev32 v2.8h, v3.8h", "rev16 v4.16b, v5.16b",
    "xtn v0.4h, v1.4s", "xtn2 v2.8h, v3.4s", "sqxtn v4.8b, v5.8h", "uqxtn2 v6.16b, v7.8h",
    "addv s0, v1.4s", "saddlv h2, v3.8b", "umaxv b4, v5.16b", "fmaxv s6, v7.4s",
    "saddl v0.4s, v1.4h, v2.4h", "uaddl2 v3.4s, v4.8h, v5.8h", "smull v6.2d, v7.2s, v8.2s", "pmull v0.1q, v1.1d, v2.1d",
    "shl v0.4s, v1.4s, #5", "sshr v2.2d, v3.2d, #7", "ushr v4.16b, v5.16b, #3",
    "shrn v0.4h, v1.4s, #4", "sshll v2.4s, v3.4h, #2", "sxtl v4.4s, v5.4h", "uxtl2 v6.2d, v7.4s",
    "mul v0.4s, v1.4s, v2.s[3]", "mla v3.8h, v4.8h, v5.h[2]", "fmla v6.4s, v7.4s, v8.s[1]", "fmul v9.2d, v10.2d, v11.d[0]",
    "add d0, d1, d2", "sub d3, d4, d5", "addp d6, v7.2d", "faddp s0, v1.2s", "mov d0, v1.d[1]", "shl d2, d3, #4",
    # SVE
    "add z0.s, z1.s, z2.s", "sub z3.d, z4.d, z5.d", "and z6.d, z7.d, z8.d", "orr z9.d, z10.d, z11.d",
    "add z0.s, p0/m, z0.s, z1.s", "subr z2.d, p1/m, z2.d, z3.d", "sdiv z4.s, p2/m, z4.s, z5.s",
    "mla z0.s, p0/m, z1.s, z2.s", "msb z3.d, p1/m, z4.d, z5.d",
    "cmpeq p0.s, p1/z, z2.s, z3.s", "cmpgt p2.b, p3/z, z4.b, z5.d", "cmplo p4.h, p5/z, z6.h, #0x20",
    "fmla z0.s, p0/m, z1.s, z2.s", "fnmsb z3.d, p1/m, z4.d, z5.d", "fcmla z0.s, p0/m, z1.s, z2.s, #90",
    "index z0.s, #1, #2", "addvl x0, x1, #2", "addpl x2, sp, #-1", "rdvl x3, #4",
    "mov z0.s, w1", "sel z0.s, p1, z2.s, z3.s",
    "ptrue p0.s", "pfalse p1.b", "whilelt p0.s, x1, x2", "whilelo p2.d, x3, x4",
    "fadd z0.s, z1.s, z2.s", "fmul z3.d, z4.d, z5.d",
    "ld1w { z0.s }, p0/z, [x1]", "st1d { z2.d }, p1, [x3]",
    "ld1sb { z0.s }, p0/z, [x1, x2]", "ldff1h { z3.h }, p2/z, [x4, x5, lsl #1]",
    "ldnf1w { z6.s }, p3/z, [x7, #0x2, mul vl]", "st1h { z8.h }, p4, [x9, #-0x1, mul vl]",
    "ldr z10, [x11, #0x3, mul vl]", "str z12, [x13, #-0x2, mul vl]",
    # SME
    "ld1b {za0h.b[w12, 0]}, p0/z, [x1, x2]", "ld1h {za1v.h[w13, 3]}, p1/z, [x3, x4, lsl #1]",
    "st1w {za2h.s[w14, 1]}, p2, [x5, x6, lsl #2]", "st1d {za3v.d[w15, 0]}, p3, [x7]",
    "ld1q {za5h.q[w12, 0]}, p4/z, [x8, x9, lsl #4]", "st1q {za7v.q[w13, 0]}, p5, [x10]",
    "fmopa za0.s, p0/m, p1/m, z2.s, z3.s", "fmops za1.d, p2/m, p3/m, z4.d, z5.d",
    "bfmopa za2.s, p4/m, p5/m, z6.h, z7.h", "smopa za0.s, p0/m, p1/m, z2.b, z3.b",
    "umops za3.d, p6/m, p7/m, z8.h, z9.h", "sumopa za1.s, p1/m, p2/m, z3.b, z4.b",
    # ARMv9.4-9.6: RPRFM, CSSC, CPA, PAuth_LR, CMPBR, D128, LSUI, LSFE, MOPS, THE, LSE128, RCPC3, LS64, LUT
    "rprfm pldkeep, x0, [x1]", "rprfm pststrm, x2, [sp]",
    "smax x0, x1, #0x5", "umin w2, w3, #0x10", "smax x4, x5, x6", "umin w7, w8, w9",
    "addpt x0, sp, x1, lsl #3", "subpt x2, x3, x4", "maddpt x5, x6, x7, x8", "msubpt x9, x10, x11, x12",
    "autiasppc #-0x10", "autibsppc #-0x20", "retaasppc #-0x10", "retabsppc #-0x20",
    "cbgt x0, x1, #0x10", "cbhi w2, #0x5, #0x14", "cbbne w3, w4, #0x18", "cbheq w5, w6, #0x1c",
    "mrrs x0, x1, ttbr0_el1", "msrr ttbr0_el1, x2, x3", "sysp #0x4, c12, c7, #0x1, x4, x5",
    "ldtp x0, x1, [x2, #0x10]", "sttp q0, q1, [x3, #-0x20]!", "ldtnp x4, x5, [x6, #0x8]",
    "ldtxr x0, [x1]", "stltxr w2, x0, [x1]", "cast x0, x1, [x2]", "caspat x0, x1, x2, x3, [x4]",
    "ldtadd x0, x1, [x2]", "sttsetl w3, [x4]", "swpt x5, x6, [x7]",
    "ldfadd s0, s1, [x2]", "ldbfmaxal h3, h4, [x5]", "stfminl d6, [x7]",
    "cpyfp [x0]!, [x1]!, x2!", "cpyfm [x0]!, [x1]!, x2!", "cpyfe [x0]!, [x1]!, x2!",
    "setp [x0]!, x1!, x2", "setgp [x3]!, x4!, x5", "setgop [x6]!, x7!",
    "rcwcas x0, x1, [x2]", "rcwcasp x0, x1, x2, x3, [x4]", "rcwswpa x5, x6, [x7]", "rcwsclrpl x8, x9, [x10]",
    "swpp x0, x1, [x2]", "ldclrp x3, x4, [x5]", "ldsetpal x6, x7, [x8]",
    "ldapur q0, [x1, #-0x10]", "stlur d2, [x3, #0x8]",
    "ldiapp x0, x1, [x2], #16", "stilp w3, w4, [x5, #-8]!", "ldap x6, x7, [x8]",
    "ldap1 { v0.d }[0], [x1]", "stl1 { v2.d }[1], [x3]", "ldapr x0, [x1], #8", "stlr w2, [x3, #-4]!",
    "ld64b x0, [x1]", "st64b x2, [x3]", "st64bv x4, x6, [x5]", "st64bv0 x8, x10, [x9]",
    "luti2 v0.16b, { v1.16b }, v2[3]", "luti4 v3.8h, { v4.8h, v5.8h }, v6[2]",
    # Residual regression pins + Wave 4 F1 tail (SVE gather/scatter/prf, SVE2/2.1/2.2, SME2/2.1, FP8/FAMINMAX)
    "cneg w15, wzr, lo", "frintp v3.4s, v27.4s", "frintx v26.4s, v18.4s", "frint64x v16.4s, v21.4s",
    "msr S3_0_C0_C3_0, x22",
    "famax v0.4s, v1.4s, v2.4s", "famin v3.8h, v4.8h, v5.8h",
    "fscale v0.4s, v1.4s, v2.4s", "fcvtn v0.8b, v1.4h, v2.4h", "bf1cvtl v0.8h, v1.8b",
    "ld1w { z0.s }, p0/z, [x1, z2.s, uxtw #2]", "st1d { z3.d }, p1, [x4, z5.d, lsl #3]",
    "ld1rw { z0.s }, p0/z, [x1, #0x4]", "ld2h { z0.h, z1.h }, p0/z, [x1]",
    "prfb pldl1keep, p0, [x1, #0x2, mul vl]", "prfw pstl1strm, p1, [z2.s, #0x8]",
    "aesd z0.b, z0.b, z1.b", "sm4e z2.s, z2.s, z3.s", "rax1 z4.d, z5.d, z6.d",
    "histcnt z0.s, p0/z, z1.s, z2.s", "match p0.h, p1/z, z2.h, z3.h", "nmatch p2.b, p3/z, z4.b, z5.b",
    "saddlb z0.h, z1.b, z2.b", "sqxtnb z3.h, z4.s", "cdot z5.s, z6.b, z7.b, #90",
    "whilelt { p0.s, p1.s }, x0, x1", "psel p0, p1, p2.s[w12, 3]", "pext { p0.h, p1.h }, pn8[1]",
    "zero { zt0 }", "luti2 { z0.b, z1.b }, zt0, z2[0]", "luti4 { z4.h - z7.h }, zt0, z3[1]",
    "mova { z0.s, z1.s }, za0h.s[w12, 0:1]", "movaz { z4.h - z7.h }, za0v.h[w13, 0:3]",
    "fmla za.s[w8, 0, vgx2], { z0.s, z1.s }, z2.s[1]",
    "sdot za.s[w9, 2, vgx4], { z4.b - z7.b }, { z8.b - z11.b }",
    "sel { z0.s, z1.s }, pn8, { z2.s, z3.s }, { z4.s, z5.s }",
    "sel { z0.b - z3.b }, pn9, { z4.b - z7.b }, { z8.b - z11.b }",
    "sclamp { z0.s - z3.s }, z4.s, z5.s", "fclamp { z2.h, z3.h }, z6.h, z7.h",
    "sqrshr z0.b, { z4.s - z7.s }, #0x4", "uqrshrn z1.h, { z8.d - z11.d }, #0xc",
    "luti6 { z0.h - z3.h }, { z4.h, z5.h }, { z6, z7 }[1]",
    "luti6 { z0.h, z4.h, z8.h, z12.h }, { z5.h, z6.h }, { z10, z11 }[0]",
]

mc_out = subprocess.check_output(
    ["llvm-mc", "--assemble", "--show-encoding", "--triple=aarch64", "--mattr=+all"],
    input="\n".join(asm_lines) + "\n", text=True
)
words = [struct.unpack("<I", bytes(int(x.strip(), 16) for x in m.group(1).split(",")))[0]
         for l in mc_out.splitlines() if (m := re.search(r"encoding:\s*\[([^\]]+)\]", l))]
code = b"".join(struct.pack("<I", w) for w in words)
open(sys.argv[1], "wb").write(code)
off = 120; vaddr = 0x400000; filesz = off + len(code)
ehdr = struct.pack("<16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01"+b"\x00"*9, 2, 183, 1, vaddr+off, 64, 0, 0, 64, 56, 1, 0, 0, 0)
phdr = struct.pack("<IIQQQQQQ", 1, 5, 0, vaddr, vaddr, filesz, filesz, 0x1000)
open(sys.argv[2], "wb").write(ehdr + phdr + code)
PYEOF
python3 "$SCRATCH/oracle_cmp.py" "llvm-mc-all-classes" "$SCRATCH/harness" "$SCRATCH/corpus3.bin" "$SCRATCH/corpus3.elf" 0x400078 100.0 100.0 0.0 1

echo "=== 7. Oracle 4: Deterministic Sweep Over 1,000,000 Random 32-Bit Words ==="
python3 - "$SCRATCH/rand1m.bin" "$SCRATCH/rand1m.elf" <<'PYEOF'
import struct, sys
N = 1000000
words = []
x = 0x9E3779B9
for _ in range(N):
    x ^= (x << 13) & 0xFFFFFFFF
    x ^= (x >> 17)
    x ^= (x << 5) & 0xFFFFFFFF
    words.append(x)
code = b"".join(struct.pack("<I", w) for w in words)
open(sys.argv[1], "wb").write(code)
off = 120; vaddr = 0x400000; filesz = off + len(code)
ehdr = struct.pack("<16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01"+b"\x00"*9, 2, 183, 1, vaddr+off, 64, 0, 0, 64, 56, 1, 0, 0, 0)
phdr = struct.pack("<IIQQQQQQ", 1, 5, 0, vaddr, vaddr, filesz, filesz, 0x1000)
open(sys.argv[2], "wb").write(ehdr + phdr + code)
PYEOF
python3 "$SCRATCH/oracle_cmp.py" "random-1M" "$SCRATCH/harness" "$SCRATCH/rand1m.bin" "$SCRATCH/rand1m.elf" 0x400078 100.0 100.0 0.0 1

if [ "${A64DEC_SWEEP_10M:-0}" = "1" ]; then
    echo "=== 7b. Opt-in 10M Random 32-Bit Word Sweep ==="
    python3 - "$SCRATCH/rand10m.bin" "$SCRATCH/rand10m.elf" <<'PYEOF'
import struct, sys
N = 10000000
words = []
x = 0x9E3779B9
for _ in range(N):
    x ^= (x << 13) & 0xFFFFFFFF
    x ^= (x >> 17)
    x ^= (x << 5) & 0xFFFFFFFF
    words.append(x)
code = b"".join(struct.pack("<I", w) for w in words)
open(sys.argv[1], "wb").write(code)
off = 120; vaddr = 0x400000; filesz = off + len(code)
ehdr = struct.pack("<16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01"+b"\x00"*9, 2, 183, 1, vaddr+off, 64, 0, 0, 64, 56, 1, 0, 0, 0)
phdr = struct.pack("<IIQQQQQQ", 1, 5, 0, vaddr, vaddr, filesz, filesz, 0x1000)
open(sys.argv[2], "wb").write(ehdr + phdr + code)
PYEOF
    python3 "$SCRATCH/oracle_cmp.py" "random-10M" "$SCRATCH/harness" "$SCRATCH/rand10m.bin" "$SCRATCH/rand10m.elf" 0x400078 100.0 100.0 0.0 1
fi

echo "=== 8. Native Decode Throughput Benchmark ==="
bench_out=$("$SCRATCH/harness" bench "$SAPPHIRE" 200)
python3 - "$bench_out" <<'PYEOF'
import re, sys
s = sys.argv[1]
m = re.match(r"BENCH insns=(\d+) ns=(\d+)", s)
insns, ns = int(m.group(1)), int(m.group(2))
sec = ns / 1e9
mips = (insns / sec) / 1e6
mbps = ((insns * 4) / sec) / (1024 * 1024)
print(f"BENCH [sapphire-elf x200]: {insns:,} insns in {sec*1000:.2f} ms => {mips:.2f} M insns/sec ({mbps:.1f} MB/s)")
PYEOF

echo "=== ALL A64DEC TESTS PASSED ==="
