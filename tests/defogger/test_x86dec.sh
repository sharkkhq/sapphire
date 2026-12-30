#!/usr/bin/env bash
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRATCH="$REPO_ROOT/.x86dec_test_scratch_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

cd "$REPO_ROOT"

echo "=== 1. Zero-Byte Import Guarantee ==="
cat > "$SCRATCH/imp_only.asm" <<'EOF'
import "tools/defogger/arch/x86/types.asm" as t
import "tools/defogger/arch/x86/tables.asm" as tbl
import "tools/defogger/arch/x86/decode.asm" as x86d
import "tools/defogger/arch/x86/format.asm" as x86f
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
import "tools/defogger/arch/x86/tables.asm" as tbl
import "tools/defogger/arch/x86/decode.asm" as x86d
import "tools/defogger/arch/x86/format.asm" as x86f
bits 64
org 0x400000
emit x86d.text
emit x86f.text
emit x86f.rodata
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
nice -n 10 "$SAPPHIRE" build --target x86 tests/defogger/fixtures/x86dec/harness.asm -o "$SCRATCH/harness"
chmod +x "$SCRATCH/harness"
unit_out=$("$SCRATCH/harness" unit)
if [ "$unit_out" != "UNIT_PASS" ]; then
    echo "FAIL: harness unit tests returned: $unit_out"
    exit 1
fi
echo "PASS: native structured unit tests ($unit_out)"

# Shared Python oracle comparator
cat > "$SCRATCH/oracle_cmp.py" <<'PYEOF'
import re, sys

mode_label, ours_path, obj_path, min_norm_pct = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
file_size = int(sys.argv[5]) if len(sys.argv) > 5 else None

def norm(s):
    s = s.split("#")[0].strip().lower()
    s = re.sub(r"\s+", " ", s)
    # Strip objdump display-only prefix tokens before mnemonic
    for pfx in ("addr32 ", "addr16 ", "data16 ", "data32 ", "rex.w ", "notrack ", "cs ", "ds ", "es ", "ss ", "bnd ", "{vex} "):
        while s.startswith(pfx):
            s = s[len(pfx):].strip()
    s = re.sub(r"\b(byte|word|dword|qword|tbyte|xmmword|ymmword|zmmword|oword|yword|zword)\s+ptr\b", r"\1", s)
    s = s.replace("xmmword", "oword").replace("ymmword", "yword").replace("zmmword", "zword")
    # Normalize EVEX broadcast: objdump "dword bcst [mem]" vs Intel/Sapphire "dword [mem]{1toN}"
    s = re.sub(r"\b(word|dword|qword)\s+bcst\s+(\[[^\]]+\])", r"bcst \2", s)
    s = re.sub(r"\b(?:word|dword|qword)\s+(\[[^\]]+\])\{1to\d+\}", r"bcst \1", s)
    # Handle rep/repne/lock prefix before string ops
    pfx_out = ""
    parts = s.split(" ", 1)
    m = parts[0]
    ops = parts[1] if len(parts) > 1 else ""
    if m in ("repz", "repe"): m = "rep"
    if m == "repnz": m = "repne"
    if m in ("rep", "repne", "lock") and ops:
        pfx_out = m + " "
        parts2 = ops.split(" ", 1)
        m = parts2[0]
        ops = parts2[1] if len(parts2) > 1 else ""
    # Objdump string-op expansion -> compact Intel/Sapphire mnemonic
    if m in ("movs", "stos", "lods", "scas", "cmps", "ins", "outs") and ops:
        sz_m = re.search(r"\b(byte|word|dword|qword)\b", ops)
        if sz_m:
            suf = {"byte": "b", "word": "w", "dword": "d", "qword": "q"}[sz_m.group(1)]
            m = m + suf
            ops = ""
    if m == "nop" and ops: ops = ""
    if m == "xchg" and ops.replace(" ", "") in ("ax,ax", "eax,eax", "rax,rax"): m = "nop"; ops = ""
    if m == "movabs": m = "mov"
    if m == "retq": m = "ret"
    if m == "sysretq": m = "sysret"
    if m in ("lgdtd", "lidtd", "sgdtd", "sidtd"): m = m[:-1]
    if m == "cltq": m = "cdqe"
    if m == "cqto": m = "cqo"
    if m == "cwtl": m = "cwde"
    if m == "cltd": m = "cdq"
    if m == "cbtw": m = "cbw"
    if m == "cwtd": m = "cwd"
    if m == "ud2a": m = "ud2"
    if m == "int" and ops.strip() in ("3", "0x3"): m = "int3"; ops = ""
    if m == "wait": m = "fwait"
    # Objdump SSE/AVX/AVX-512 comparison pseudo-ops -> canonical cmp* with imm8 predicate
    fp_preds = {
        "eq":0,"lt":1,"le":2,"unord":3,"neq":4,"nlt":5,"nle":6,"ord":7,
        "eq_uq":8,"nge":9,"ngt":10,"false":11,"neq_oq":12,"ge":13,"gt":14,"true":15,
        "eq_os":16,"lt_oq":17,"le_oq":18,"unord_s":19,"neq_us":20,"nlt_uq":21,"nle_uq":22,"ord_s":23,
        "eq_us":24,"nge_uq":25,"ngt_uq":26,"false_os":27,"neq_os":28,"ge_oq":29,"gt_oq":30,"true_us":31,
    }
    int_preds = {"eq":0,"lt":1,"le":2,"false":3,"neq":4,"nlt":5,"nle":6,"true":7}
    pclmul_preds = {"lqlq": 0x00, "hqlq": 0x01, "lqhq": 0x10, "hqhq": 0x11}
    cm = re.match(r"^(v?)cmp([a-z_]+)(ps|pd|ss|sd|ph|sh)$", m)
    if cm and cm.group(2) in fp_preds:
        m = f"{cm.group(1)}cmp{cm.group(3)}"
        ops = f"{ops},{hex(fp_preds[cm.group(2)])}"
    else:
        icm = re.match(r"^vpcmp([a-z]+?)(ub|uw|ud|uq|b|w|d|q)$", m)
        if icm and icm.group(1) in int_preds:
            m = f"vpcmp{icm.group(2)}"
            ops = f"{ops},{hex(int_preds[icm.group(1)])}"
        else:
            pm = re.match(r"^(v?)pclmul([a-z]{4})dq$", m)
            if pm and pm.group(2) in pclmul_preds:
                m = f"{pm.group(1)}pclmulqdq"
                ops = f"{ops},{hex(pclmul_preds[pm.group(2)])}"
            else:
                vpcom_preds = {"lt":0,"le":1,"gt":2,"ge":3,"eq":4,"neq":5,"false":6,"true":7}
                xm = re.match(r"^vpcom([a-z]+?)(u?[bwdq])$", m)
                if xm and xm.group(1) in vpcom_preds:
                    m = f"vpcom{xm.group(2)}"
                    ops = f"{ops},{hex(vpcom_preds[xm.group(1)])}"
    ops = re.sub(r"\s*,\s*", ",", ops)
    ops = re.sub(r"\s*\+\s*", "+", ops)
    ops = re.sub(r"\s*-\s*", "-", ops)
    ops = re.sub(r"\s*\*\s*", "*", ops)
    ops = re.sub(r"\*1\b", "", ops)
    ops = re.sub(r"\+0x0\b", "", ops)
    ops = re.sub(r"\b0x0+([0-9a-f]+)", r"0x\1", ops)
    ops = re.sub(r"(?<![0-9a-fx])([0-9])(?![0-9a-fx])", lambda g: hex(int(g.group(1))), ops)
    # Normalize objdump unsigned 64-bit negative RIP displacement [rip+0xffffffff...] -> [rip-0x...]
    def _rip_neg(g):
        v = int(g.group(1), 16)
        if v >= (1 << 63):
            return f"[rip-{hex((1 << 64) - v)}]"
        return g.group(0)
    ops = re.sub(r"\[rip\+0x([0-9a-f]{16})\]", _rip_neg, ops)
    # Normalize objdump seg:0xN -> [seg:0xN], implicit [ds:0xN] -> [0xN], seg:[...] -> [seg:...]
    ops = re.sub(r"(?<!\[)\b([a-z]{2}):(0x[0-9a-f]+)\b", r"[\1:\2]", ops)
    ops = re.sub(r"\[ds:(0x[0-9a-f]+)\]", r"[\1]", ops)
    ops = re.sub(r"\b([a-z]{2}):\[", r"[\1:", ops)
    ops = re.sub(r"\b(byte|word|dword|qword|oword|yword|zword|tbyte)\s+", "", ops)
    # Normalize st vs st(0x0)
    ops = re.sub(r"\bst\b(?!\()", "st(0x0)", ops)
    # Normalize commutative xchg r, rax -> xchg rax, r (90+rd form)
    if m == "xchg" and "," in ops:
        a, b = ops.split(",", 1)
        if b in ("rax", "eax", "ax") and a != b:
            ops = f"{b},{a}"
    return (pfx_out + m + (" " + ops if ops else "")).strip()

obj = {}
last_addr = -1
for line in open(obj_path):
    m = re.match(r"^\s*([0-9a-f]+):\t([0-9a-f ]+?)\t(.*)$", line)
    if m:
        addr = int(m.group(1), 16)
        b = m.group(2).strip().split()
        obj[addr] = [len(b), "".join(b), m.group(3).strip()]
        last_addr = addr
    else:
        m2 = re.match(r"^\s*([0-9a-f]+):\t([0-9a-f ]+)$", line)
        if m2 and last_addr >= 0:
            b = m2.group(2).strip().split()
            obj[last_addr][0] += len(b)
            obj[last_addr][1] += "".join(b)

ours = {}
for line in open(ours_path):
    parts = line.rstrip("\n").split("\t")
    if len(parts) < 5:
        print(f"FAIL: malformed harness line: {line!r}")
        sys.exit(1)
    addr = int(parts[0], 16)
    ours[addr] = (int(parts[1]), parts[2], parts[3], parts[4])

tot = 0; len_ok = 0; mnem_ok = 0; norm_ok = 0; mism = []
for addr, (olen, obytes, otxt) in sorted(obj.items()):
    if otxt.startswith("(bad)") or otxt.startswith(".byte"):
        continue
    tot += 1
    if addr not in ours:
        mism.append((addr, olen, obytes, otxt, -1, "<desync>"))
        continue
    ulen, ubytes, ucf, utxt = ours[addr]
    if ulen != olen:
        # objdump prints a standalone REX prefix at an artificial corpus boundary;
        # the decoder correctly reports a truncated instruction instead.
        if (file_size is not None and 0 < file_size - addr <= 15 and
                re.fullmatch(r"rex(?:\.[WRXB]+)?", otxt) and ucf == "ERR:1" and
                all(k <= addr or v[2].startswith(("(bad)", ".byte")) for k, v in obj.items())):
            tot -= 1
            continue
        mism.append((addr, olen, obytes, otxt, ulen, utxt))
        continue
    len_ok += 1
    no = norm(otxt); nu = norm(utxt)
    if no.split(" ")[0] == nu.split(" ")[0]:
        mnem_ok += 1
    else:
        print(f"  0x{addr:x}: obj={otxt}  ours={utxt}")
    if no == nu:
        norm_ok += 1

len_pct = 100.0 * len_ok / max(tot, 1)
mnem_pct = 100.0 * mnem_ok / max(tot, 1)
norm_pct = 100.0 * norm_ok / max(tot, 1)
print(f"ORACLE [{mode_label}]: insns={tot} len={len_ok}/{tot} ({len_pct:.3f}%) mnem={mnem_ok}/{tot} ({mnem_pct:.2f}%) norm={norm_ok}/{tot} ({norm_pct:.2f}%)")
if mism:
    print(f"FAIL [{mode_label}]: {len(mism)} length mismatches (showing first 15):")
    for x in mism[:15]:
        print(f"  0x{x[0]:x}: obj=({x[1]}B {x[2]} {x[3]})  ours=({x[4]}B {x[5]})")
    sys.exit(1)
if mnem_ok != tot:
    print(f"FAIL [{mode_label}]: mnemonic match {mnem_ok}/{tot} ({mnem_pct:.2f}%) < 100.00%")
    sys.exit(1)
if norm_pct < min_norm_pct:
    print(f"FAIL [{mode_label}]: normalized text match {norm_pct:.2f}% < {min_norm_pct:.2f}%")
    sys.exit(1)
PYEOF

echo "=== 4. Oracle 1: Sapphire std/ x86-64 Code (GP + SSE2 + AVX2 + FMA3) ==="
cat > "$SCRATCH/std_corpus.asm" <<'EOF'
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/math/math.hydro" as math
import "std/fmt.hydro" as fmt
import "std/math/vec_f32.hydro" as sf32
bits 64
org 0
emit mem.text
emit str.text
emit math.text
emit fmt.text
emit sf32.text
emit sf32.text_avx2
emit sf32.text_avx2_fma
EOF
nice -n 10 "$SAPPHIRE" build --target x86 "$SCRATCH/std_corpus.asm" -o "$SCRATCH/std_corpus.bin"
"$SCRATCH/harness" 64 "$SCRATCH/std_corpus.bin" > "$SCRATCH/std_ours.txt"
nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/std_corpus.bin" > "$SCRATCH/std_obj.txt"
python3 "$SCRATCH/oracle_cmp.py" "sapphire-std-x64" "$SCRATCH/std_ours.txt" "$SCRATCH/std_obj.txt" 99.9

echo "=== 5. Oracle 2: 16-bit, 32-bit, and 64-bit Extended ISA (x87, SSE-SSE4.2, AVX/AVX2/FMA3, BMI1/2, System, EVEX) ==="
python3 - "$SCRATCH" <<'PYEOF'
import sys, os
sc = sys.argv[1]

# 16-bit real mode corpus
b16 = bytes([
    0x90,                               # nop
    0x06, 0x07, 0x1E, 0x1F,             # push/pop es, ds
    0xB8, 0x34, 0x12,                   # mov ax, 0x1234
    0x8B, 0x07,                         # mov ax, [bx]
    0x8B, 0x44, 0x10,                   # mov ax, [si+0x10]
    0x8B, 0x80, 0x00, 0x02,             # mov ax, [bx+si+0x200]
    0x8B, 0x06, 0x34, 0x12,             # mov ax, [0x1234]
    0x66, 0xB8, 0x78, 0x56, 0x34, 0x12, # mov eax, 0x12345678
    0x67, 0x8B, 0x04, 0x88,             # mov ax, [eax+ecx*4]
    0xA1, 0x00, 0x10,                   # mov ax, [0x1000]
    0xCD, 0x21,                         # int 0x21
    0xCF,                               # iret
    0xE8, 0x10, 0x00,                   # call 0x...
    0xEB, 0xFE,                         # jmp short $
    0x74, 0x02,                         # je +2
    0xC3,                               # ret
])
open(os.path.join(sc, "isa16.bin"), "wb").write(b16)

# 32-bit protected mode corpus
b32 = bytes([
    0x55, 0x89, 0xE5,                   # push ebp; mov ebp, esp
    0x83, 0xEC, 0x10,                   # sub esp, 0x10
    0x8B, 0x45, 0x08,                   # mov eax, [ebp+8]
    0x8D, 0x04, 0x85, 0x00, 0x00, 0x00, 0x00, # lea eax, [eax*4+0]
    0x66, 0x8B, 0x00,                   # mov ax, [eax]
    0x0F, 0x20, 0xC0,                   # mov eax, cr0
    0x0F, 0x22, 0xD8,                   # mov cr3, eax
    0x0F, 0x01, 0x10,                   # lgdt [eax]
    0x0F, 0x01, 0x18,                   # lidt [eax]
    0x0F, 0x32, 0x0F, 0x30,             # rdmsr; wrmsr
    0xE4, 0x60, 0xE6, 0x60,             # in al, 0x60; out 0x60, al
    0xEC, 0xEE,                         # in al, dx; out dx, al
    0x0F, 0xA2, 0x0F, 0x31,             # cpuid; rdtsc
    0xC9, 0xC3,                         # leave; ret
])
open(os.path.join(sc, "isa32.bin"), "wb").write(b32)

# 64-bit extended ISA corpus (privileged, x87, SSE-SSE4.2, AVX/AVX2/FMA3, BMI1/2, EVEX/AVX-512)
b64 = bytes([
    # Privileged & system
    0x0F, 0x20, 0xC0,                   # mov rax, cr0
    0x0F, 0x22, 0xD8,                   # mov cr3, rax
    0x0F, 0x21, 0xF8,                   # mov rax, dr7
    0x0F, 0x23, 0xF8,                   # mov dr7, rax
    0x0F, 0x01, 0x10,                   # lgdt [rax]
    0x0F, 0x01, 0x18,                   # lidt [rax]
    0x0F, 0x32, 0x0F, 0x30,             # rdmsr; wrmsr
    0x0F, 0xAE, 0x20,                   # xsave [rax]
    0x0F, 0xAE, 0x28,                   # xrstor [rax]
    0x0F, 0x01, 0xD0,                   # xgetbv
    0x0F, 0x05, 0x48, 0x0F, 0x07,       # syscall; sysretq
    0x48, 0xCF,                         # iretq
    0xCC, 0xCD, 0x80,                   # int3; int 0x80
    0x0F, 0xA2, 0x0F, 0x31, 0x0F, 0x01, 0xF9, # cpuid; rdtsc; rdtscp
    0xF3, 0x0F, 0x1E, 0xFA,             # endbr64
    0x0F, 0xAE, 0xE8, 0x0F, 0xAE, 0xF0, 0x0F, 0xAE, 0xF8, # lfence; mfence; sfence
    # x87
    0xD9, 0xE8, 0xD9, 0xEE, 0xD8, 0xC1, 0xDE, 0xC1, # fld1; fldz; fadd st0,st1; faddp st1,st0
    0xD9, 0x00, 0xDD, 0x18, 0xDF, 0xE0, # fld dword [rax]; fstp qword [rax]; fnstsw ax
    # SSE..SSE4.2
    0x0F, 0x28, 0xC1,                   # movaps xmm0, xmm1
    0x66, 0x0F, 0x58, 0xC1,             # addpd xmm0, xmm1
    0xF3, 0x0F, 0x59, 0xC1,             # mulss xmm0, xmm1
    0xF2, 0x0F, 0x5E, 0xC1,             # divsd xmm0, xmm1
    0x66, 0x0F, 0x38, 0x00, 0xC1,       # pshufb xmm0, xmm1
    0x66, 0x0F, 0x3A, 0x0F, 0xC1, 0x04, # palignr xmm0, xmm1, 4
    0xF2, 0x48, 0x0F, 0x38, 0xF1, 0xC3, # crc32 rax, rbx
    0xF3, 0x48, 0x0F, 0xB8, 0xC3,       # popcnt rax, rbx
    # AVX / AVX2 / FMA3
    0xC5, 0xF4, 0x58, 0xC2,             # vaddps ymm0, ymm1, ymm2
    0xC4, 0xE2, 0x75, 0xB8, 0xC2,       # vfmadd231ps ymm0, ymm1, ymm2
    0xC5, 0xF8, 0x77,                   # vzeroupper
    # BMI1 / BMI2
    0xC4, 0xE2, 0xF0, 0xF2, 0xC2,       # andn rax, rcx, rdx
    0xC4, 0xE2, 0xF0, 0xF3, 0xCA,       # blsr rcx, rdx
    0xC4, 0xE2, 0xF2, 0xF5, 0xC2,       # pext rax, rcx, rdx
    0xC4, 0xE2, 0xF3, 0xF5, 0xC2,       # pdep rax, rcx, rdx
    0xC4, 0xE3, 0xFB, 0xF0, 0xC1, 0x07, # rorx rax, rcx, 7
    0xC4, 0xE2, 0xE9, 0xF7, 0xC2,       # shlx rax, rdx, rcx
    # AVX-512 EVEX & opmask
    0x62, 0xF1, 0x74, 0x48, 0x58, 0xC2, # vaddps zmm0, zmm1, zmm2
    0x62, 0xF1, 0x74, 0xC9, 0x58, 0xC2, # vaddps zmm0{k1}{z}, zmm1, zmm2
    0x62, 0xF1, 0x7C, 0x48, 0x28, 0x00, # vmovaps zmm0, zword [rax]
    0xC5, 0xF4, 0x41, 0xC2,             # kandw k0, k1, k2 (VEX.L1.0F.W0 41 /r)
    0xC5, 0xF8, 0x90, 0xC1,             # kmovw k0, k1 (VEX.L0.0F.W0 90 /r)
])
open(os.path.join(sc, "isa64.bin"), "wb").write(b64)
PYEOF

for pair in "16:isa16:i8086" "32:isa32:i386" "64:isa64:i386:x86-64"; do
    mode="${pair%%:*}"
    rest="${pair#*:}"
    name="${rest%%:*}"
    arch="${rest#*:}"
    "$SCRATCH/harness" "$mode" "$SCRATCH/${name}.bin" > "$SCRATCH/${name}_ours.txt"
    nice -n 10 objdump -D -b binary -m "$arch" -M intel "$SCRATCH/${name}.bin" > "$SCRATCH/${name}_obj.txt"
    python3 "$SCRATCH/oracle_cmp.py" "isa-${mode}bit" "$SCRATCH/${name}_ours.txt" "$SCRATCH/${name}_obj.txt" 99.9
done

echo "=== 5b. Oracle 2b: AVX-512 (F/CD/BW/DQ/VL/VNNI/IFMA/VBMI/VBMI2/BITALG/VPOPCNTDQ/BF16/FP16/VAES/VPCLMUL/GFNI), AMX, 3DNow! ==="
if command -v clang >/dev/null 2>&1; then
cat > "$SCRATCH/avx512_ext.s" <<'AVXEof'
.intel_syntax noprefix
vaddps xmm0, xmm1, xmmword ptr [rax + 0x10]
vaddps ymm0, ymm1, ymmword ptr [rax + 0x20]
vaddps zmm0, zmm1, zmmword ptr [rax + 0x40]
vaddps zmm0{k1}{z}, zmm1, dword ptr [rax + 4]{1to16}
vaddpd zmm2{k2}, zmm3, qword ptr [rbx - 8]{1to8}
vaddpd ymm4, ymm5, qword ptr [rcx + 16]{1to4}
vcvtps2pd xmm0, qword ptr [rax + 8]
vcvtps2pd ymm0, xmmword ptr [rax + 0x10]
vcvtps2pd zmm0, ymmword ptr [rax + 0x20]
vcvtps2pd zmm0, dword ptr [rax + 4]{1to8}
vmovups xmm16, xmmword ptr [rax + 0x10]
vmovdqu32 ymm17, ymmword ptr [rdx + r8 - 0x40]
vmovdqa64 zmm18, zmmword ptr [rsi + 0x80]
vmovdqu8 zmm19, zmmword ptr [rdi - 0x40]
vmovdqu16 ymm20, ymmword ptr [rbp + 0x20]
vaddss xmm0, xmm1, dword ptr [rax + 4]
vaddsd xmm0, xmm1, qword ptr [rax + 8]
vpbroadcastb zmm0, byte ptr [rax + 1]
vpbroadcastw zmm0, word ptr [rax + 2]
vpbroadcastd zmm0, dword ptr [rax + 4]
vpbroadcastq zmm0, qword ptr [rax + 8]
vcvttss2si rax, dword ptr [rbx + 4]
vcvttsd2si rcx, qword ptr [rbx + 8]
vbroadcastf32x2 zmm0, qword ptr [rax + 8]
vbroadcastf64x2 zmm0, xmmword ptr [rax + 0x10]
vbroadcastf32x4 zmm0, xmmword ptr [rax + 0x10]
vbroadcastf64x4 zmm0, ymmword ptr [rax + 0x20]
vbroadcastf32x8 zmm0, ymmword ptr [rax + 0x20]
vinserti32x4 zmm8, zmm8, xmmword ptr [r9 + rdx - 0x40], 1
vextracti32x4 xmmword ptr [rbx + 0x40], zmm0, 2
vinserti64x4 zmm16, zmm16, ymmword ptr [rdx + r12 - 0x40], 1
vextracti64x4 ymmword ptr [rbx + 0x40], zmm1, 1
vinsertf32x8 zmm2, zmm3, ymmword ptr [rax + 0x20], 1
vextractf32x8 ymmword ptr [rax + 0x20], zmm4, 1
vpmovsxbw zmm0, ymmword ptr [rax + 0x20]
vpmovsxbd zmm0, xmmword ptr [rax + 0x10]
vpmovsxbq zmm0, qword ptr [rax + 8]
vpmovwb ymmword ptr [rax + 0x20], zmm0
vpmovdb xmmword ptr [rax + 0x10], zmm0
vpmovqb qword ptr [rax + 8], zmm0
vpslld zmm0, zmm1, xmmword ptr [rax + 0x10]
vmovddup xmm0, qword ptr [rax + 8]
vmovddup ymm0, ymmword ptr [rax + 0x20]
vmovddup zmm0, zmmword ptr [rax + 0x40]
vaddps zmm0, zmm1, zmm2, {rn-sae}
vaddps zmm0, zmm1, zmm2, {rd-sae}
vaddps zmm0, zmm1, zmm2, {ru-sae}
vaddps zmm0, zmm1, zmm2, {rz-sae}
vmaxps zmm0, zmm1, zmm2, {sae}
vrndscaleps zmm0, zmm1, {sae}, 3
vaddss xmm0, xmm1, xmm2, {rd-sae}
vfmadd231ps zmm0, zmm1, zmm2, {rn-sae}
vfmadd231pd zmm0, zmm1, zmm2, {rz-sae}
vpxord zmm12, zmm12, zmm0
vpxorq zmm13, zmm14, zmm15
vpandd ymm1, ymm2, ymm3
vpord zmm4, zmm5, dword ptr [rax + 4]{1to16}
vpcmpeqd k1, zmm0, zmm1
vpcmpgtq k2, zmm2, zmm3
vpcmpud k3, ymm4, ymm5, 1
vcmpps k4, zmm6, zmm7, 2
vptestmd k5, zmm0, zmm1
vptestnmq k6, zmm2, zmm3
vfpclassps k7, zmm0, 0x1f
vpmovm2d zmm0, k1
vpmovd2m k2, zmm0
vpmovm2b zmm1, k3
vpmovb2m k4, zmm1
vpbroadcastd zmm0, eax
vpbroadcastq zmm1, rbx
vprord zmm0, zmm1, 5
vprolq zmm2, zmm3, 7
vpsraq zmm4, zmm5, 3
vpternlogd zmm0, zmm1, zmm2, 0xca
valignd zmm0, zmm1, zmm2, 4
vshuff32x4 zmm0, zmm1, zmm2, 0xe4
vshufi64x2 zmm0, zmm1, zmm2, 0x4e
vpermt2d zmm0, zmm1, zmm2
vpermi2ps zmm3, zmm4, zmm5
vpblendmd zmm0{k1}, zmm1, zmm2
vcompressps zmmword ptr [rax + 4], zmm0
vexpandpd zmm1, zmmword ptr [rax + 8]
vpgatherdd zmm0{k1}, dword ptr [rax + zmm1*4 + 4]
vpscatterdq qword ptr [rax + ymm1*8 + 8]{k2}, zmm0
vpconflictd zmm0, zmm1
vplzcntq zmm2, zmm3
vrcp14ps zmm0, zmm1
vrsqrt14pd zmm2, zmm3
vgetexpps zmm4, zmm5
vgetmantpd zmm6, zmm7, 1
vscalefps zmm0, zmm1, zmm2
vrangeps zmm0, zmm1, zmm2, 3
vreducepd zmm0, zmm1, 2
vfixupimmps zmm0, zmm1, zmm2, 1
vdbpsadbw zmm0, zmm1, zmm2, 0x44
vpdpbusd zmm0, zmm1, zmm2
vpdpbusds zmm0, zmm1, dword ptr [rax + 4]{1to16}
vpdpwssd zmm3, zmm4, zmm5
vpdpwssds zmm6, zmm7, zmm8
vpmadd52luq zmm0, zmm1, zmm2
vpmadd52huq zmm3, zmm4, qword ptr [rax + 8]{1to8}
vpermb zmm0, zmm1, zmm2
vpermw zmm3, zmm4, zmm5
vpermi2b zmm0, zmm1, zmm2
vpermt2w zmm3, zmm4, zmm5
vpmultishiftqb zmm0, zmm1, zmm2
vpshldd zmm0, zmm1, zmm2, 3
vpshrdq zmm3, zmm4, zmm5, 5
vpshldvd zmm0, zmm1, zmm2
vpshrdvq zmm3, zmm4, zmm5
vpcompressb zmmword ptr [rax + 1], zmm0
vpexpandw zmm1, zmmword ptr [rax + 2]
vpopcntb zmm0, zmm1
vpopcntw zmm2, zmm3
vpopcntd zmm4, zmm5
vpopcntq zmm6, zmm7
vpshufbitqmb k1, zmm0, zmm1
vcvtne2ps2bf16 zmm0, zmm1, zmm2
vcvtneps2bf16 ymm0, zmm1
vdpbf16ps zmm0, zmm1, zmm2
vaesenc zmm0, zmm1, zmm2
vaesenclast zmm0, zmm1, zmm2
vaesdec zmm0, zmm1, zmm2
vaesdeclast zmm0, zmm1, zmm2
vpclmulqdq zmm0, zmm1, zmm2, 0x11
vgf2p8mulb zmm0, zmm1, zmm2
vgf2p8affineqb zmm0, zmm1, zmm2, 5
vgf2p8affineinvqb zmm0, zmm1, zmm2, 7
vmovsh xmm0, word ptr [rax + 2]
vmovsh word ptr [rax + 2], xmm0
vmovw xmm0, eax
vmovw eax, xmm0
vaddph zmm0, zmm1, zmmword ptr [rax + 0x40]
vaddph zmm0{k1}{z}, zmm1, word ptr [rax + 2]{1to32}
vaddsh xmm0, xmm1, word ptr [rax + 2]
vsubph ymm2, ymm3, ymm4
vmulph zmm5, zmm6, zmm7, {rn-sae}
vdivsh xmm0, xmm1, xmm2, {rz-sae}
vsqrtph zmm0, zmm1
vminph zmm0, zmm1, zmm2, {sae}
vmaxsh xmm0, xmm1, xmm2
vcmpph k1, zmm0, zmm1, 1
vcmpsh k2, xmm0, xmm1, 2
vcomish xmm0, xmm1
vucomish xmm0, word ptr [rax + 2]
vcvtph2psx zmm0, ymmword ptr [rax + 0x20]
vcvtps2phx ymm0, zmmword ptr [rax + 0x40]
vcvtph2dq zmm0, ymm1
vcvtdq2ph ymm0, zmm1
vcvtph2w zmm0, zmm1
vcvtw2ph zmm0, zmm1
vcvtsh2si eax, xmm0
vcvtsi2sh xmm0, xmm1, eax
vfmadd231ph zmm0, zmm1, zmm2, {rn-sae}
vfmsub132sh xmm0, xmm1, word ptr [rax + 2]
vrcpph zmm0, zmm1
vrsqrtsh xmm0, xmm1, xmm2
vgetexpph zmm0, zmm1
vscalefph zmm0, zmm1, zmm2
vfcmaddcph zmm0, zmm1, zmm2
vfmaddcph zmm3, zmm4, zmm5
vfcmulcph zmm6, zmm7, zmm8
vfmulcsh xmm0, xmm1, xmm2
vrndscaleph zmm0, zmm1, 3
vreduceph zmm0, zmm1, 2
vgetmantph zmm0, zmm1, 1
vfpclassph k1, zmm0, 0x0f
ldtilecfg [rax + 0x40]
sttilecfg [rax + 0x40]
tilerelease
tilezero tmm0
tileloadd tmm1, [rax + rbx*4 + 0x10]
tileloaddt1 tmm2, [rax + rcx*1]
tilestored [rax + rdx*2 + 0x20], tmm3
tdpbssd tmm0, tmm1, tmm2
tdpbsud tmm1, tmm2, tmm3
tdpbusd tmm2, tmm3, tmm4
tdpbuud tmm3, tmm4, tmm5
tdpbf16ps tmm4, tmm5, tmm6
tdpfp16ps tmm5, tmm6, tmm7
femms
pfadd mm0, mm1
pfsub mm2, qword ptr [rax + 8]
pfsubr mm3, mm4
pfmul mm5, mm6
pfmin mm0, mm7
pfmax mm1, mm2
pfcmpge mm3, mm4
pfcmpgt mm5, mm6
pfcmpeq mm7, mm0
pfacc mm1, mm2
pfnacc mm3, mm4
pfpnacc mm5, mm6
pfrcp mm0, mm1
pfrcpit1 mm2, mm3
pfrcpit2 mm4, mm5
pfrsqrt mm6, mm7
pfrsqit1 mm0, mm1
pi2fd mm2, mm3
pi2fw mm4, mm5
pf2id mm6, mm7
pf2iw mm0, mm1
pmulhrw mm2, mm3
pswapd mm4, mm5
pavgusb mm6, mm7
AVXEof
    nice -n 10 clang -c -x assembler -target x86_64-linux-gnu \
        -mavx512f -mavx512cd -mavx512bw -mavx512dq -mavx512vl \
        -mavx512vnni -mavx512ifma -mavx512vbmi -mavx512vbmi2 \
        -mavx512bitalg -mavx512vpopcntdq -mavx512bf16 -mavx512fp16 \
        -mvaes -mvpclmulqdq -mgfni \
        -mamx-tile -mamx-int8 -mamx-bf16 -mamx-fp16 \
        "$SCRATCH/avx512_ext.s" -o "$SCRATCH/avx512_ext.o"
    objcopy -O binary --only-section=.text "$SCRATCH/avx512_ext.o" "$SCRATCH/avx512_ext.bin"
    "$SCRATCH/harness" 64 "$SCRATCH/avx512_ext.bin" > "$SCRATCH/avx512_ours.txt"
    nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/avx512_ext.bin" > "$SCRATCH/avx512_obj.txt"
    python3 "$SCRATCH/oracle_cmp.py" "avx512-amx-3dnow" "$SCRATCH/avx512_ours.txt" "$SCRATCH/avx512_obj.txt" 100.0
fi

echo "=== 5c. Oracle 2c: APX, AVX10.2, AMX-COMPLEX/FP8/TF32, Xeon Phi (ER/PF/4FMAPS/4VNNIW), RAO-INT, VMX ==="
if command -v as >/dev/null 2>&1; then
cat > "$SCRATCH/apx_avx10_phi.s" <<'APXEof'
.intel_syntax noprefix
add r16, r17
mov r20d, r21d
mov r24b, r25b
mov r28w, r29w
lea r16, [r17 + r18*4 + 0x10]
push r16
pop r31
inc r22
jmpabs 0x1122334455667788
add r16, r17, r18
{nf} add rax, rbx
{nf} add r16, r17, r18
sub r16, r17, 0x42
imul r16, r17, r18
imulzu ax, bx, 5
shl r16, r17, 3
ror r16, r17, cl
andn r16, r17, r18
cmove r16, r17, r18
cfcmove rax, rbx
cfcmovne qword ptr [r16 + 8], r17
ccmpne {dfv=of,sf,zf,cf} rax, rbx
ccmpb {dfv=} r16, 0x10
cteste {dfv=cf} r16, r17
ctestne {dfv=zf} rax, 0x55
push2 r16, r17
push2p r18, r19
pop2 r20, r21
pop2p r22, r23
setzuo r16b
setzue al
vminmaxps zmm0, zmm1, zmm2, 3
vminmaxpd ymm0, ymm1, ymm2, 1
vminmaxph zmm0, zmm1, zmm2, 0
vminmaxss xmm0, xmm1, xmm2, 2
vminmaxsd xmm0, xmm1, xmm2, 2
vminmaxsh xmm0, xmm1, xmm2, 2
vcvttps2ibs zmm0, zmm1
vcvttpd2udqs ymm0, zmm1
vcvttph2iubs zmm0, zmm1
vcvttss2sis eax, xmm0
vcvttsd2usis rax, xmm0
vcvtbf162ibs zmm0, zmm1
vaddbf16 zmm0, zmm1, zmm2
vfmadd231bf16 zmm0, zmm1, zmm2
vcomisbf16 xmm0, xmm1
tcmmimfp16ps tmm0, tmm1, tmm2
tcmmrlfp16ps tmm3, tmm4, tmm5
tdpbf8ps tmm0, tmm1, tmm2
tdpbhf8ps tmm0, tmm1, tmm2
tdphbf8ps tmm0, tmm1, tmm2
tdphf8ps tmm0, tmm1, tmm2
tmmultf32ps tmm0, tmm1, tmm2
vexp2ps zmm0, zmm1
vrcp28pd zmm0, zmm1
vrsqrt28ss xmm0, xmm1, xmm2
vgatherpf0dps [rax + zmm0*4]{k1}
vscatterpf1qpd [rax + zmm0*8]{k2}
v4fmaddps zmm0, zmm4, xmmword ptr [rax]
v4fnmaddss xmm0, xmm4, xmmword ptr [rax]
vp4dpwssd zmm0, zmm4, xmmword ptr [rax]
vp4dpwssds zmm0, zmm4, xmmword ptr [rax]
xrstors [rsi]
aadd dword ptr [rax], ebx
vmread rcx, rdx
vmwrite rdx, rcx
ffreep st(3)
APXEof
    nice -n 10 as --64 -march=+amx_tf32 "$SCRATCH/apx_avx10_phi.s" -o "$SCRATCH/apx_avx10_phi.o"
    objcopy -O binary --only-section=.text "$SCRATCH/apx_avx10_phi.o" "$SCRATCH/apx_avx10_phi.bin"
    "$SCRATCH/harness" 64 "$SCRATCH/apx_avx10_phi.bin" > "$SCRATCH/apx_ours.txt"
    nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/apx_avx10_phi.bin" > "$SCRATCH/apx_obj.txt"
    python3 "$SCRATCH/oracle_cmp.py" "apx-avx10.2-amx-phi" "$SCRATCH/apx_ours.txt" "$SCRATCH/apx_obj.txt" 100.0
fi

echo "=== 5d. Oracle 2d: AMD XOP, FMA4, TBM, LWP, SM3/SM4/SHA512, AVX-VNNI-INT8/16, AVX-IFMA, AVX-NE-CONVERT, CMPccXADD, FP8, SVM, CET/MOVDIR, PadLock ==="
if command -v as >/dev/null 2>&1; then
cat > "$SCRATCH/xop_modern.s" <<'XOPEof'
.intel_syntax noprefix
bextr eax, ebx, 0x1234
blcfill eax, ebx
blsfill eax, ebx
blcs eax, ebx
tzmsk eax, ebx
blcic eax, ebx
blsic eax, ebx
t1mskc eax, ebx
blcmsk eax, ebx
blci eax, ebx
llwpcb rax
slwpcb rax
lwpins eax, ebx, 0x1234
lwpval eax, ebx, 0x1234
vpermil2ps xmm0, xmm1, xmm2, xmm3, 1
vpermil2pd ymm0, ymm1, ymm2, ymm3, 2
vfmaddsubps xmm0, xmm1, xmm2, xmm3
vfmaddsubpd ymm0, ymm1, ymm2, ymm3
vfmsubaddps xmm0, xmm1, xmm2, xmm3
vfmsubaddpd ymm0, ymm1, ymm2, ymm3
vfmaddps xmm0, xmm1, xmm2, xmm3
vfmaddpd ymm0, ymm1, ymm2, ymm3
vfmaddss xmm0, xmm1, xmm2, xmm3
vfmaddsd xmm0, xmm1, xmm2, xmm3
vfmsubps xmm0, xmm1, xmm2, xmm3
vfmsubpd ymm0, ymm1, ymm2, ymm3
vfnmaddps xmm0, xmm1, xmm2, xmm3
vfnmsubpd ymm0, ymm1, ymm2, ymm3
vpmacsww xmm0, xmm1, xmm2, xmm3
vpmacssww xmm0, xmm1, xmm2, xmm3
vpmacsdd xmm0, xmm1, xmm2, xmm3
vpmacssdd xmm0, xmm1, xmm2, xmm3
vpmacsswd xmm0, xmm1, xmm2, xmm3
vpmacswd xmm0, xmm1, xmm2, xmm3
vpmadcsswd xmm0, xmm1, xmm2, xmm3
vpmadcswd xmm0, xmm1, xmm2, xmm3
vpcmov xmm0, xmm1, xmm2, xmm3
vpcmov ymm0, ymm1, ymm2, ymm3
vpperm xmm0, xmm1, xmm2, xmm3
vprotb xmm0, xmm1, 3
vprotw xmm0, xmm1, 3
vprotd xmm0, xmm1, 3
vprotq xmm0, xmm1, 3
vprotb xmm0, xmm1, xmm2
vpshab xmm0, xmm1, xmm2
vpshlq xmm0, xmm1, xmm2
vpcomb xmm0, xmm1, xmm2, 1
vpcomw xmm0, xmm1, xmm2, 2
vpcomd xmm0, xmm1, xmm2, 3
vpcomq xmm0, xmm1, xmm2, 4
vpcomub xmm0, xmm1, xmm2, 5
vpcomuw xmm0, xmm1, xmm2, 6
vpcomud xmm0, xmm1, xmm2, 7
vpcomuq xmm0, xmm1, xmm2, 0
vphaddbw xmm0, xmm1
vphadddq xmm0, xmm1
vphaddubw xmm0, xmm1
vphaddudq xmm0, xmm1
vphsubbw xmm0, xmm1
vphsubdq xmm0, xmm1
vfrczps xmm0, xmm1
vfrczpd ymm0, ymm1
vfrczss xmm0, xmm1
vfrczsd xmm0, xmm1
vsm3msg1 xmm0, xmm1, xmm2
vsm3msg2 xmm0, xmm1, xmm2
vsm3rnds2 xmm0, xmm1, xmm2, 1
vsm4key4 xmm0, xmm1, xmm2
vsm4key4 ymm0, ymm1, ymm2
vsm4key4 zmm0, zmm1, zmm2
vsm4rnds4 xmm0, xmm1, xmm2
vsm4rnds4 ymm0, ymm1, ymm2
vsm4rnds4 zmm0, zmm1, zmm2
vsha512msg1 ymm0, xmm1
vsha512msg2 ymm0, ymm1
vsha512rnds2 ymm0, ymm1, xmm2
vpdpbssd xmm0, xmm1, xmm2
vpdpbssds ymm0, ymm1, ymm2
vpdpbsud xmm0, xmm1, xmm2
vpdpbsuds ymm0, ymm1, ymm2
vpdpbuud xmm0, xmm1, xmm2
vpdpbuuds ymm0, ymm1, ymm2
vpdpwsud xmm0, xmm1, xmm2
vpdpwsuds ymm0, ymm1, ymm2
vpdpwusd xmm0, xmm1, xmm2
vpdpwusds ymm0, ymm1, ymm2
vpdpwuud xmm0, xmm1, xmm2
vpdpwuuds ymm0, ymm1, ymm2
{vex} vpmadd52luq xmm0, xmm1, xmm2
{vex} vpmadd52huq ymm0, ymm1, ymm2
vbcstnebf162ps xmm0, word ptr [rax]
vbcstnesh2ps ymm0, word ptr [rax]
vcvtneebf162ps xmm0, xmmword ptr [rax]
vcvtneeph2ps ymm0, ymmword ptr [rax]
vcvtneobf162ps xmm0, xmmword ptr [rax]
vcvtneoph2ps ymm0, ymmword ptr [rax]
{vex} vcvtneps2bf16 xmm0, xmm1
{vex} vcvtneps2bf16 xmm0, ymm1
cmpoxadd dword ptr [rax], ebx, ecx
cmpnoxadd qword ptr [rax], rbx, rcx
cmpzxadd dword ptr [rax], ebx, ecx
cmpnzxadd qword ptr [rax], rbx, rcx
cmplxadd dword ptr [rax], ebx, ecx
cmpgexadd dword ptr [rax], ebx, ecx
cmpgxadd qword ptr [rax], rbx, rcx
vgf2p8mulb ymm0, ymm1, ymm2
vgf2p8affineqb ymm0, ymm1, ymm2, 1
vgf2p8affineinvqb ymm0, ymm1, ymm2, 2
vcvt2ph2bf8 zmm0, zmm1, zmm2
vcvt2ph2bf8s zmm0, zmm1, zmm2
vcvt2ph2hf8 zmm0, zmm1, zmm2
vcvt2ph2hf8s zmm0, zmm1, zmm2
vcvtph2bf8 ymm0, zmm1
vcvtph2hf8s ymm0, zmm1
vcvtbiasph2bf8 ymm0, zmm1, zmm2
vcvthf82ph zmm0, ymm1
vcvt2ps2phx zmm0, zmm1, zmm2
monitorx
mwaitx
clzero
rdpru
mcommit
tlbsync
vmmcall
vmload
vmsave
stgi
clgi
skinit
pbndkb
wrssd dword ptr [rax], ebx
wrssq qword ptr [rax], rbx
movdiri dword ptr [rax], ebx
movdir64b rax, [rbx]
enqcmd rax, [rbx]
enqcmds rax, [rbx]
XOPEof
    nice -n 10 as --64 "$SCRATCH/xop_modern.s" -o "$SCRATCH/xop_modern.o"
    objcopy -O binary --only-section=.text "$SCRATCH/xop_modern.o" "$SCRATCH/xop_modern.bin"
    "$SCRATCH/harness" 64 "$SCRATCH/xop_modern.bin" > "$SCRATCH/xop_ours.txt"
    nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/xop_modern.bin" > "$SCRATCH/xop_obj.txt"
    python3 "$SCRATCH/oracle_cmp.py" "xop-fma4-tbm-sm34-sha512-vnni-fp8" "$SCRATCH/xop_ours.txt" "$SCRATCH/xop_obj.txt" 100.0
fi

echo "=== 6. Oracle 3: Real System Binaries (/usr/bin/ls, /usr/bin/bash, /usr/bin/objdump, 2MB /usr/bin/gdb) ==="
for bin in /usr/bin/ls /usr/bin/objdump /usr/bin/bash; do
    if [ -r "$bin" ]; then
        bn="$(basename "$bin")"
        objcopy -O binary --only-section=.text "$bin" "$SCRATCH/${bn}.bin"
        "$SCRATCH/harness" 64 "$SCRATCH/${bn}.bin" > "$SCRATCH/${bn}_ours.txt"
        nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/${bn}.bin" > "$SCRATCH/${bn}_obj.txt"
        python3 "$SCRATCH/oracle_cmp.py" "usr-bin-${bn}" "$SCRATCH/${bn}_ours.txt" "$SCRATCH/${bn}_obj.txt" 99.9
    fi
done

if [ -r /usr/bin/gdb ]; then
    objcopy -O binary --only-section=.text /usr/bin/gdb "$SCRATCH/gdb_full.bin"
    head -c 2097152 "$SCRATCH/gdb_full.bin" > "$SCRATCH/gdb_2m.bin"
    rm -f "$SCRATCH/gdb_full.bin"
    "$SCRATCH/harness" 64 "$SCRATCH/gdb_2m.bin" > "$SCRATCH/gdb_ours.txt"
    nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/gdb_2m.bin" > "$SCRATCH/gdb_obj.txt"
    python3 "$SCRATCH/oracle_cmp.py" "usr-bin-gdb-2MB" "$SCRATCH/gdb_ours.txt" "$SCRATCH/gdb_obj.txt" 99.9 2097152
fi

if [ -r /usr/lib/libLLVM.so ]; then
    objcopy -O binary --only-section=.text /usr/lib/libLLVM.so "$SCRATCH/llvm_full.bin"
    head -c 4194304 "$SCRATCH/llvm_full.bin" > "$SCRATCH/llvm_4m.bin"
    rm -f "$SCRATCH/llvm_full.bin"
    "$SCRATCH/harness" 64 "$SCRATCH/llvm_4m.bin" > "$SCRATCH/llvm_ours.txt"
    nice -n 10 objdump -D -b binary -m i386:x86-64 -M intel "$SCRATCH/llvm_4m.bin" > "$SCRATCH/llvm_obj.txt"
    python3 "$SCRATCH/oracle_cmp.py" "usr-lib-libLLVM-4MB" "$SCRATCH/llvm_ours.txt" "$SCRATCH/llvm_obj.txt" 99.9 4194304
fi

echo "=== 7. Deterministic Random Byte Fuzzing & Truncation Verification ==="
python3 - "$SCRATCH" <<'PYEOF'
import os, random, subprocess, sys

sc = sys.argv[1]
harness = os.path.join(sc, "harness")
rng = random.Random(0x58383644)  # deterministic seed

# 1) 64 KB deterministic random stream in 16, 32, and 64-bit modes
rand_bytes = bytes(rng.getrandbits(8) for _ in range(65536))
rpath = os.path.join(sc, "rand64k.bin")
open(rpath, "wb").write(rand_bytes)
for mode in ("16", "32", "64"):
    p = subprocess.run([harness, mode, rpath], stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
    lines = p.stdout.decode("ascii").splitlines()
    ok_cnt = sum(1 for l in lines if "\tERR:" not in l)
    err_cnt = len(lines) - ok_cnt
    # Verify monotonic addresses & no OOB
    prev = -1
    for l in lines:
        parts = l.split("\t")
        assert len(parts) == 5, f"malformed line: {l!r}"
        addr = int(parts[0], 16)
        ln = int(parts[1])
        assert addr > prev and addr < len(rand_bytes)
        assert ln == 0 or (1 <= ln <= 15 and addr + ln <= len(rand_bytes))
        prev = addr
    print(f"FUZZ [mode={mode}]: 65536B random -> {ok_cnt} decoded, {err_cnt} rejected, 0 crashes/OOB")

# 2) Truncation tests: every proper prefix of valid multi-byte instructions must yield ERR:1 (TRUNCATED)
samples = [
    bytes.fromhex("488d0510000000"),          # lea rax, [rip+0x10] (7B)
    bytes.fromhex("c4e275b8c2"),              # vfmadd231ps ymm0,ymm1,ymm2 (5B)
    bytes.fromhex("62f174c958c2"),            # vaddps zmm0{k1}{z},zmm1,zmm2 (6B)
    bytes.fromhex("48b81122334455667788"),    # mov rax, imm64 (10B)
    bytes.fromhex("660f3a0fc104"),            # palignr xmm0, xmm1, 4 (6B)
    bytes.fromhex("f30f1efa"),                # endbr64 (4B)
]
trunc_checked = 0
for s in samples:
    for k in range(1, len(s)):
        tp = os.path.join(sc, "trunc.bin")
        open(tp, "wb").write(s[:k])
        p = subprocess.run([harness, "64", tp], stdout=subprocess.PIPE, check=True)
        first = p.stdout.decode("ascii").splitlines()[0]
        parts = first.split("\t")
        assert parts[3] == "ERR:1" and parts[4] == "<truncated>", f"expected ERR:1/<truncated> for {s[:k].hex()}, got {first!r}"
        trunc_checked += 1
print(f"PASS: {trunc_checked}/{trunc_checked} truncated prefixes returned X86_ERR_TRUNCATED")
PYEOF

if [ "${X86DEC_SWEEP_10M:-0}" = "1" ]; then
    echo "=== 7b. Opt-in 10M Random-Byte Sweep (16/32/64-bit modes) ==="
    python3 - "$SCRATCH" <<'PYEOF'
import os, random, subprocess, sys
sc = sys.argv[1]
harness = os.path.join(sc, "harness")
rng = random.Random(0x58383644)
rand_bytes = bytes(rng.getrandbits(8) for _ in range(10 * 1024 * 1024))
rpath = os.path.join(sc, "rand10m.bin")
open(rpath, "wb").write(rand_bytes)
for mode in ("16", "32", "64"):
    p = subprocess.run([harness, mode, rpath], stdout=subprocess.PIPE, check=True)
    lines = p.stdout.decode("ascii").splitlines()
    ok_cnt = sum(1 for l in lines if "\tERR:" not in l)
    err_cnt = len(lines) - ok_cnt
    print(f"SWEEP-10M [mode={mode}]: 10MB -> {ok_cnt} decoded, {err_cnt} rejected, 0 crashes/OOB")
PYEOF
fi

echo "=== 8. Native Decode Throughput Benchmark ==="
bench_bin="$SCRATCH/gdb_2m.bin"
if [ ! -f "$bench_bin" ]; then
    bench_bin="$SCRATCH/std_corpus.bin"
fi
bench_out=$("$SCRATCH/harness" 64 "$bench_bin" bench 10)
echo "$bench_out"
python3 - "$bench_out" <<'PYEOF'
import re, sys
m = re.match(r"BENCH insns=(\d+) bytes=(\d+) ns=(\d+)", sys.argv[1].strip())
assert m, f"unexpected bench output: {sys.argv[1]!r}"
insns, nbytes, ns = int(m.group(1)), int(m.group(2)), max(int(m.group(3)), 1)
sec = ns / 1e9
print(f"THROUGHPUT: {insns/sec/1e6:.2f} M insns/s ({nbytes/sec/1e6:.1f} MB/s) over {insns} insns in {sec*1000:.1f} ms")
PYEOF

echo "=== ALL X86DEC TESTS PASSED ==="
