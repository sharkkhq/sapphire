#!/usr/bin/env bash
# WP19 verification:
#   1. Standalone strict contracts for all 34/34 routines in src/a64_simd.asm
#      (27 in src/ + 7 deferred calling expr.eval/core.*) on both sysv_x64 and aapcs64
#      (self-hosted --strict and C17 seed parity).
#   2. Cross-host FP/SIMD encoder identity (sysv_x64 NATIVE == aapcs64 EMULATED ==
#      preserved tests/difftest/ref/a64_simd_a64.asm) exercising lexer + a64_enc.parse_insn
#      + parse_vreg_suffix/parse_vlist/parse_vlist_suf + try_encode across all 9 enc_* helpers.
#   3. Cross-host FP/SIMD disassembler stream identity (4,096 random 32-bit words via
#      a64_simd.disasm_fp_simd) across sysv_x64 NATIVE == aapcs64 EMULATED == ref.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KY:-./kyogre}"
SEED="${SEED:-./bootstrap/kyogre}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp19.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp19_kyogre_env.asm tests/difftest/fixtures/wp18b_kyogre_env.asm >/dev/null

# ---------------------------------------------------------------------------
# 1. Standalone strict contracts: all 34/34 routines in src/a64_simd.asm
# ---------------------------------------------------------------------------
cat > "$TMP/wp19_contracts.asm" <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp19_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis

contract enc_ldst_fp
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_scalar_fp3
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_scalar_fp2
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_vec_shift_cmp
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_vec_4op
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
contract enc_vec_modimm
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end
if_arch aarch64
    contract try_encode
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
elseif_arch x86
    contract try_encode
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
end
EOF
cat src/a64_simd.asm >> "$TMP/wp19_contracts.asm"

for abi in sysv_x64 aapcs64; do
    out="$("$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/wp19_contracts.asm" 2>&1 || true)"
    cnt="$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] wp19_contracts\.' || true)"
    if [ "$cnt" -ne 34 ] || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: WP19 strict contracts on $abi (got $cnt/34):"
        printf '%s\n' "$out" | tail -n 30
        exit 1
    fi
    out_seed="$("$SEED" advise --abi "$abi" --contracts -I "$TMP/env" -I "$ROOT" "$TMP/wp19_contracts.asm" 2>&1 || true)"
    cnt_seed="$(printf '%s\n' "$out_seed" | grep -c '^\[PROVEN  \] wp19_contracts\.' || true)"
    if [ "$cnt_seed" -ne 34 ] || printf '%s\n' "$out_seed" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        echo "FAIL: WP19 C17 seed contracts on $abi (got $cnt_seed/34):"
        printf '%s\n' "$out_seed" | tail -n 30
        exit 1
    fi
done
echo "  PASS: WP19 strict contracts: 34/34 a64_simd routines (27 in src/ + 7 deferred) PROVEN (0 findings, seed parity) on both sysv_x64 and aapcs64"

# ---------------------------------------------------------------------------
# 2. Cross-host FP/SIMD encoder identity
# ---------------------------------------------------------------------------
make_enc_driver() {
    local simd_src="$1"
    local out_asm="$2"
    cat > "$out_asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj

org 0x400000
ehdr:
    byte 0x7f, "ELF", 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0
    word elf.ET_EXEC
if_arch aarch64
    word elf.EM_AARCH64
elseif_arch x86
    word elf.EM_X86_64
end
    dword 1
    qword _start, phdr - ehdr, 0
    dword 0
    word 64, 56, 1, 0, 0, 0
phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, file_end - ehdr, 0x1000

align 4
_start:
if_arch aarch64
    mov x0, 0
    movz x1, 0x0100, lsl 16
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, lsys.SYS_MMAP
    svc 0
    mov x28, x0
    bl run_enc
    mov x0, 0
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    mov eax, lsys.SYS_MMAP
    xor edi, edi
    mov esi, 0x01000000
    mov edx, 3
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    mov r15, rax
    call run_enc
    xor edi, edi
    mov eax, lsys.SYS_EXIT
    syscall
end

align 4
run_enc:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let inbuf @ abi.s0, toks @ abi.s1, ntoks @ abi.s2, pos @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pos_slot: u64, stmt_buf: u8[80], inlen: u64), align 16
            // Init arena at state + 1024 .. state + 0x00e00000
            t0 = state
            t0 += 1024
            mem64[state + kyogre.ST_ARENA_CUR] = t0
            movi @t1, 0x00e00000
            t1 += state
            mem64[state + kyogre.ST_ARENA_END] = t1
            // Output buffer at state + 0x00e00000 (1 MiB)
            mem64[state + kyogre.ST_OUT_BUF] = t1
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0
            movi @t0, 0x00100000
            mem64[state + kyogre.ST_OUT_CAP] = t0
            movi @t0, 0x00401000
            mem64[state + kyogre.ST_ORG] = t0
            mem64[state + kyogre.ST_CUR_DOLLAR] = t0
            // Input buffer at state + 0x00f00000 (1 MiB)
            movi @inbuf, 0x00f00000
            inbuf += state
            if_arch aarch64
                mov x0, 0
                mov x1, @inbuf
                movz x2, 0x0007, lsl 16
                mov x8, lsys.SYS_READ
                svc 0
                mov @t0, x0
            elseif_arch x86
                xor edi, edi
                mov rsi, @inbuf
                mov edx, 0x00070000
                mov eax, lsys.SYS_READ
                syscall
                mov @t0, rax
            end
            if t0 <s 0 then
                t0 = 0
            end
            mem64[stack + frame.inlen] = t0
            t1 = 0
            mem8[inbuf + t0] = t1:32

            addr.near @a0, _fname
            a1 = inbuf
            a2 = mem64[stack + frame.inlen]
            invoke lexer.lex_source
            toks := r0
            ntoks := r1
            pos = 0
            while pos <s ntoks do
                a0 = toks
                a1 = pos
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_EOF then
                    goto .done
                end
                if t0 == kyogre.TOK_NEWLINE then
                    pos += 1
                    goto .next_ln
                end
                mem64[stack + frame.pos_slot] = pos
                a0 = toks
                a1 = ntoks
                addr_stack @a2, frame.pos_slot
                addr.near @a3, _fname
                invoke a64_enc.parse_insn
                pos = mem64[stack + frame.pos_slot]
                if r0 ~= 0 then
                    a1 = r0
                    addr_stack @a0, frame.stmt_buf
                    invoke a64_simd.try_encode
                    // Push handled, ok, word (4 bytes each as u32)
                    t0 := r0
                    t1 = a1
                    if t0 ~= 0 then
                        if t1 ~= 0 then
                            a0 = a2
                            invoke sys.out_push_u32
                        else
                            movi @a0, 0xdead0001
                            invoke sys.out_push_u32
                        end
                    else
                        movi @a0, 0xdead0000
                        invoke sys.out_push_u32
                    end
                end
            .next_ln:
            end
        .done:
            a0 = 1
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke sys.write_fd
        end
        ret
    end
_fname: byte "wp19_enc.asm", 0

include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
include once "src/expr.asm" as expr
include once "src/a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis
include once "$simd_src" as a64_simd
file_end:
EOF
}

cat > "$TMP/corpus.asm" <<'EOF'
ldr s0, target_lbl
ldr d1, target_lbl
ldr q2, target_lbl
ldr b3, [x0]
ldr h4, [x1, 16]
ldr s5, [x2, 32]!
ldr d6, [x3], -8
ldr q7, [x4, x5, lsl 4]
str b8, [x6]
str h9, [x7, 4]
str s10, [x8, -16]!
str d11, [x9], 16
str q12, [x10, w11, sxtw 4]
ldur s13, [x12, -4]
stur d14, [x13, 12]
ldp s0, s1, [x2, 16]
stp d2, d3, [x4, -32]!
ldp q4, q5, [x6], 32
ldnp s6, s7, [x8, 8]
stnp q8, q9, [x10, -64]
ld1 {v0.16b}, [x0]
ld1 {v0.16b, v1.16b}, [x0], 32
ld2 {v0.8h, v1.8h}, [x1], x2
ld3 {v0.4s-v2.4s}, [x3]
ld4 {v0.2d-v3.2d}, [x4], 64
st1 {v4.8b, v5.8b}, [x5]
st2 {v6.4s, v7.4s}, [x6], x7
ld1r {v0.4s}, [x0]
ld2r {v1.8h, v2.8h}, [x1], 4
ld3r {v3.16b, v4.16b, v5.16b}, [x2], x3
ld4r {v6.2d, v7.2d, v8.2d, v9.2d}, [x4], 32
ld1 {v0.b}[7], [x0]
st1 {v1.h}[3], [x1], 2
ld2 {v2.s, v3.s}[1], [x2], x3
st4 {v4.d, v5.d, v6.d, v7.d}[0], [x4], 32
fadd s0, s1, s2
fsub d3, d4, d5
fmul h6, h7, h8
fdiv s9, s10, s11
fmax d12, d13, d14
fmin s15, s16, s17
fmaxnm d18, d19, d20
fminnm s21, s22, s23
fnmul d24, d25, d26
fmadd s0, s1, s2, s3
fmsub d4, d5, d6, d7
fnmadd h8, h9, h10, h11
fnmsub s12, s13, s14, s15
fcsel s0, s1, s2, eq
fcsel d3, d4, d5, lt
fccmp s0, s1, 4, ne
fccmpe d2, d3, 15, gt
fmov s0, s1
fabs d2, d3
fneg h4, h5
fsqrt s6, s7
frintn d8, d9
frintp s10, s11
frintm d12, d13
frintz s14, s15
frinta d16, d17
frintx s18, s19
frinti d20, d21
frint32z s22, s23
frint64x d24, d25
fcvt d0, s1
fcvt s2, d3
fcvt h4, s5
fcvt d6, h7
fcmp s0, s1
fcmp d2, 0.0
fcmpe s3, s4
fcmpe h5, 0.0
fmov s0, 1.0
fmov d1, -2.5
fmov h2, 0.5
fmov w0, s1
fmov s2, w3
fmov x4, d5
fmov d6, x7
fmov x8, v9.d[1]
fmov v10.d[1], x11
scvtf s0, w1
scvtf d2, x3
ucvtf s4, x5
ucvtf d6, w7
fcvtzs w0, s1
fcvtzu x2, d3
fcvtns x4, s5
fcvtms w6, d7
fcvtas x8, d9
fjcvtzs w0, d1
scvtf s0, w1, 8
fcvtzs x2, d3, 16
mov v0.16b, v1.16b
mov v2.8b, v3.8b
and v0.16b, v1.16b, v2.16b
bic v3.8b, v4.8b, v5.8b
orr v6.16b, v7.16b, v8.16b
orn v9.8b, v10.8b, v11.8b
eor v12.16b, v13.16b, v14.16b
bsl v15.16b, v16.16b, v17.16b
bit v18.8b, v19.8b, v20.8b
bif v21.16b, v22.16b, v23.16b
add v0.4s, v1.4s, v2.4s
sub v3.2d, v4.2d, v5.2d
mul v6.8h, v7.8h, v8.8h
mla v9.4s, v10.4s, v11.4s
mls v12.4h, v13.4h, v14.4h
sqadd v0.16b, v1.16b, v2.16b
uqsub v3.4s, v4.4s, v5.4s
smax v6.8h, v7.8h, v8.8h
umin v9.16b, v10.16b, v11.16b
cmeq v0.4s, v1.4s, v2.4s
cmgt v3.8h, v4.8h, v5.8h
cmhi v6.16b, v7.16b, v8.16b
cmtst v9.2d, v10.2d, v11.2d
fadd v0.4s, v1.4s, v2.4s
fsub v3.2d, v4.2d, v5.2d
fmul v6.8h, v7.8h, v8.8h
fdiv v9.4s, v10.4s, v11.4s
fmla v12.4s, v13.4s, v14.4s
fmls v15.2d, v16.2d, v17.2d
fcmeq v0.4s, v1.4s, v2.4s
fcmgt v3.2d, v4.2d, v5.2d
uzp1 v0.4s, v1.4s, v2.4s
trn2 v3.8h, v4.8h, v5.8h
zip1 v6.16b, v7.16b, v8.16b
saddl v0.8h, v1.8b, v2.8b
uaddl2 v3.4s, v4.8h, v5.8h
smull v6.2d, v7.2s, v8.2s
umull2 v9.4s, v10.8h, v11.8h
addhn v12.4h, v13.4s, v14.4s
rsubhn2 v15.16b, v16.8h, v17.8h
sdot v0.4s, v1.16b, v2.16b
udot v3.2s, v4.8b, v5.8b
smmla v6.4s, v7.16b, v8.16b
bfdot v9.4s, v10.8h, v11.8h
bfmmla v12.4s, v13.8h, v14.8h
fmlal v15.4s, v16.4h, v17.4h
fmlsl2 v18.4s, v19.4h, v20.4h
fmul v0.4s, v1.4s, v2.s[3]
fmla v3.2d, v4.2d, v5.d[1]
mul v6.8h, v7.8h, v8.h[5]
smull v9.4s, v10.4h, v11.h[2]
sqdmlal2 v12.2d, v13.4s, v14.s[1]
sdot v15.4s, v16.16b, v17.4b[2]
bfdot v18.4s, v19.8h, v20.2h[3]
shl v0.4s, v1.4s, 5
sshr v2.8h, v3.8h, 3
ushr v4.2d, v5.2d, 17
sli v6.16b, v7.16b, 4
sri v8.4s, v9.4s, 12
shrn v10.4h, v11.4s, 8
sqshrn2 v12.16b, v13.8h, 4
sshll v14.4s, v15.4h, 7
uxtl2 v16.2d, v17.4s
cmeq v0.4s, v1.4s, 0
cmlt v2.8h, v3.8h, 0
fcmeq v4.4s, v5.4s, 0.0
fcmle v6.2d, v7.2d, 0.0
tbl v0.16b, {v1.16b, v2.16b}, v3.16b
tbx v4.8b, {v5.16b, v6.16b, v7.16b}, v8.8b
ext v0.16b, v1.16b, v2.16b, 7
eor3 v3.16b, v4.16b, v5.16b, v6.16b
bcax v7.16b, v8.16b, v9.16b, v10.16b
xar v11.2d, v12.2d, v13.2d, 19
fcadd v14.4s, v15.4s, v16.4s, 90
fcmla v17.4s, v18.4s, v19.4s, 270
fcmla v20.4s, v21.4s, v22.s[1], 180
not v0.16b, v1.16b
cnt v2.8b, v3.8b
rbit v4.16b, v5.16b
clz v6.4s, v7.4s
abs v8.2d, v9.2d
neg v10.8h, v11.8h
rev64 v12.16b, v13.16b
saddlp v14.4s, v15.8h
xtn v16.4h, v17.4s
xtn2 v18.16b, v19.8h
fabs v20.4s, v21.4s
fsqrt v22.2d, v23.2d
fcvtn v24.4h, v25.4s
fcvtl2 v26.2d, v27.4s
bfcvtn v28.4h, v29.4s
aese v0.16b, v1.16b
aesmc v2.16b, v3.16b
addv b0, v1.16b
smaxv h2, v3.8h
uminv s4, v5.4s
saddlv h6, v7.8b
fmaxv s8, v9.4s
addp d0, v1.2d
faddp s2, v3.2s
dup v0.4s, w1
dup v2.2d, x3
dup v4.16b, v5.b[7]
dup s6, v7.s[2]
ins v0.s[1], w2
ins v3.d[0], v4.d[1]
umov w0, v1.b[3]
smov x2, v3.h[4]
movi v0.16b, 0x5a
movi v1.4s, 0xab, lsl 16
mvni v2.8h, 0x12, lsl 8
orr v3.4s, 0x34, lsl 24
movi v4.4s, 0x56, msl 8
movi v5.2d, 0x00ff00ff00ff00ff
fmov v6.4s, 1.0
fmov v7.2d, -0.5
fmov v8.8h, 2.0
EOF

make_enc_driver "src/a64_simd.asm" "$TMP/enc_port.asm"
make_enc_driver "tests/difftest/ref/a64_simd_a64.asm" "$TMP/enc_ref.asm"

"$KY" as --abi sysv_x64 -I "$TMP/env" -I "$ROOT" "$TMP/enc_port.asm" -o "$TMP/enc_x64"
"$KY" as --abi aapcs64 -I "$TMP/env" -I "$ROOT" "$TMP/enc_port.asm" -o "$TMP/enc_a64"
"$KY" as --abi aapcs64 -I "$TMP/env" -I "$ROOT" "$TMP/enc_ref.asm" -o "$TMP/enc_ref"
chmod +x "$TMP/enc_x64" "$TMP/enc_a64" "$TMP/enc_ref"

"$TMP/enc_x64" < "$TMP/corpus.asm" > "$TMP/out_x64.bin"
"$TMP/enc_a64" < "$TMP/corpus.asm" > "$TMP/out_a64.bin"
"$TMP/enc_ref" < "$TMP/corpus.asm" > "$TMP/out_ref.bin"

if ! cmp -s "$TMP/out_x64.bin" "$TMP/out_a64.bin"; then
    echo "FAIL: WP19 cross-host encoder mismatch (sysv_x64 vs aapcs64)"
    python3 - "$TMP" <<'PYEOF'
import struct, sys
t = sys.argv[1]
x = open(f"{t}/out_x64.bin", "rb").read()
a = open(f"{t}/out_a64.bin", "rb").read()
r = open(f"{t}/out_ref.bin", "rb").read()
ls = open(f"{t}/corpus.asm").read().splitlines()
for i in range(min(len(x), len(a)) // 4):
    if x[i*4:i*4+4] != a[i*4:i*4+4]:
        xw = struct.unpack_from("<I", x, i*4)[0]
        aw = struct.unpack_from("<I", a, i*4)[0]
        rw = struct.unpack_from("<I", r, i*4)[0]
        print(f"  L{i+1:3d}: {ls[i]:42s} x64={xw:08x} a64={aw:08x} ref={rw:08x}")
PYEOF
    exit 1
fi
if ! cmp -s "$TMP/out_x64.bin" "$TMP/out_ref.bin"; then
    echo "FAIL: WP19 encoder mismatch (portable vs ref a64_simd_a64.asm)"
    exit 1
fi
n_insns="$(wc -l < "$TMP/corpus.asm")"
out_sz="$(wc -c < "$TMP/out_x64.bin")"
# Ensure no 0xdead0000 / 0xdead0001 sentinels appeared
if python3 -c "import sys; b=open('$TMP/out_x64.bin','rb').read(); sys.exit(0 if (b'\x00\x00\xad\xde' not in b and b'\x01\x00\xad\xde' not in b) else 1)"; then
    :
else
    echo "FAIL: WP19 encoder corpus contained unhandled/failed instruction sentinel"
    exit 1
fi
echo "  PASS: WP19 cross-host encoder identity: ${n_insns} FP/SIMD instructions (${out_sz} B) byte-identical across sysv_x64 NATIVE == aapcs64 EMULATED == ref a64_simd_a64.asm"

# ---------------------------------------------------------------------------
# 3. Cross-host FP/SIMD disassembler stream identity (4,096 random words)
# ---------------------------------------------------------------------------
make_dis_driver() {
    local simd_src="$1"
    local out_asm="$2"
    cat > "$out_asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "tests/difftest/fixtures/wp19_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj

org 0x400000
ehdr:
    byte 0x7f, "ELF", 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0
    word elf.ET_EXEC
if_arch aarch64
    word elf.EM_AARCH64
elseif_arch x86
    word elf.EM_X86_64
end
    dword 1
    qword _start, phdr - ehdr, 0
    dword 0
    word 64, 56, 1, 0, 0, 0
phdr:
    dword elf.PT_LOAD, elf.PF_R | elf.PF_X
    qword 0, ehdr, ehdr, file_end - ehdr, file_end - ehdr, 0x1000

align 4
_start:
if_arch aarch64
    mov x0, 0
    movz x1, 0x0020, lsl 16
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, lsys.SYS_MMAP
    svc 0
    mov x28, x0
    bl run_dis
    mov x0, 0
    mov x8, lsys.SYS_EXIT
    svc 0
elseif_arch x86
    and rsp, -16
    mov eax, lsys.SYS_MMAP
    xor edi, edi
    mov esi, 0x00200000
    mov edx, 3
    mov r10d, 0x22
    mov r8, -1
    xor r9d, r9d
    syscall
    mov r15, rax
    call run_dis
    xor edi, edi
    mov eax, lsys.SYS_EXIT
    syscall
end

align 4
run_dis:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let inbuf @ abi.s0, nwords @ abi.s1, idx @ abi.s2, pc @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            movi @t0, 0x00010000
            t0 += state
            mem64[state + kyogre.ST_OUT_BUF] = t0
            t1 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t1
            movi @t1, 0x00180000
            mem64[state + kyogre.ST_OUT_CAP] = t1
            movi @inbuf, 0x00190000
            inbuf += state
            if_arch aarch64
                mov x0, 0
                mov x1, @inbuf
                movz x2, 0x4000
                mov x8, lsys.SYS_READ
                svc 0
                mov @t0, x0
            elseif_arch x86
                xor edi, edi
                mov rsi, @inbuf
                mov edx, 0x4000
                mov eax, lsys.SYS_READ
                syscall
                mov @t0, rax
            end
            nwords = t0
            nwords >>= 2
            idx = 0
            movi @pc, 0x400000
            while idx <s nwords do
                a0:32 = mem32[inbuf + idx * 4]
                a1 = pc
                invoke a64_simd.disasm_fp_simd
                if r0 == 0 then
                    a0:32 = '-'
                    invoke sys.out_push_byte
                end
                a0:32 = 10
                invoke sys.out_push_byte
                idx += 1
                pc += 4
            end
            a0 = 1
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke sys.write_fd
        end
        ret
    end

include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis
include once "$simd_src" as a64_simd
file_end:
EOF
}

python3 -c 'import random; r=random.Random(2026); open("'"$TMP"'/words.bin","wb").write(r.randbytes(4096*4))'
make_dis_driver "src/a64_simd.asm" "$TMP/dis_port.asm"
make_dis_driver "tests/difftest/ref/a64_simd_a64.asm" "$TMP/dis_ref.asm"

"$KY" as --abi sysv_x64 -I "$TMP/env" -I "$ROOT" "$TMP/dis_port.asm" -o "$TMP/dis_x64"
"$KY" as --abi aapcs64 -I "$TMP/env" -I "$ROOT" "$TMP/dis_port.asm" -o "$TMP/dis_a64"
"$KY" as --abi aapcs64 -I "$TMP/env" -I "$ROOT" "$TMP/dis_ref.asm" -o "$TMP/dis_ref"
chmod +x "$TMP/dis_x64" "$TMP/dis_a64" "$TMP/dis_ref"

"$TMP/dis_x64" < "$TMP/words.bin" > "$TMP/dis_x64.txt"
"$TMP/dis_a64" < "$TMP/words.bin" > "$TMP/dis_a64.txt"
"$TMP/dis_ref" < "$TMP/words.bin" > "$TMP/dis_ref.txt"

if ! cmp -s "$TMP/dis_x64.txt" "$TMP/dis_a64.txt"; then
    echo "FAIL: WP19 cross-host disasm mismatch (sysv_x64 vs aapcs64)"
    diff -u "$TMP/dis_x64.txt" "$TMP/dis_a64.txt" | head -n 20
    exit 1
fi
if ! cmp -s "$TMP/dis_x64.txt" "$TMP/dis_ref.txt"; then
    echo "FAIL: WP19 disasm mismatch (portable vs ref a64_simd_a64.asm)"
    diff -u "$TMP/dis_x64.txt" "$TMP/dis_ref.txt" | head -n 20
    exit 1
fi
dis_sz="$(wc -c < "$TMP/dis_x64.txt")"
echo "  PASS: WP19 cross-host disassembler stream identity (4,096 random words -> ${dis_sz} B): sysv_x64 NATIVE == aapcs64 EMULATED == ref a64_simd_a64.asm"
