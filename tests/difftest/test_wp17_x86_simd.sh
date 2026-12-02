#!/usr/bin/env bash
# WP17: Strict cross-ABI contract proofs (all 28 routines in src/x86_simd.asm)
# and cross-host x86 SIMD encoder + disassembler identity (sysv_x64 NATIVE ==
# aapcs64 EMULATED == preserved native AArch64 reference).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
SEED="${SEED:-./bootstrap/kyogre}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp17_x86_simd.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$ROOT/tests/difftest/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" >/dev/null

# 1. Cross-ABI strict contract verification for all 28 routines in src/x86_simd.asm
#    (15 contracted directly in src/x86_simd.asm + 13 deferred encoder routines verified against contracted stubs)
cp "$ROOT/src/x86_x87.asm" "$TMP/x86_x87_ct.asm"
cat >> "$TMP/x86_x87_ct.asm" <<'EOF'

if_arch aarch64
    contract emit_mem_x87
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract emit_mem_x87
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end
EOF

cp "$ROOT/src/x86_enc.asm" "$TMP/x86_enc_ct.asm"
cat >> "$TMP/x86_enc_ct.asm" <<'EOF'
if_arch aarch64
    contract resolve_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
elseif_arch x86
    contract resolve_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
end
EOF

cp "$ROOT/src/x86_simd.asm" "$TMP/x86_simd_ct.asm"
cat >> "$TMP/x86_simd_ct.asm" <<'EOF'
if_arch aarch64
    contract apply_rm_op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 640
        stack_net 0
    end
    contract enc_0op_1op
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_fma_bcast
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_perm_gather
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_vex_extr_p4
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_legacy
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_vex
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_simd
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_packed_shifts
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_conv_msk
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_movdq
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_pextr_pinsr_mmx
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1280
        stack_net 0
    end
elseif_arch x86
    contract apply_rm_op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 640
        stack_net 0
    end
    contract enc_0op_1op
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_fma_bcast
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_perm_gather
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_vex_extr_p4
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_legacy
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_vex
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_simd
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_packed_shifts
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_conv_msk
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_movdq
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_pextr_pinsr_mmx
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1280
        stack_net 0
    end
end
EOF

cat > "$TMP/wp17_contracts.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
include once "$TMP/x86_enc_ct.asm" as x86_enc
include once "src/x86_dis.asm" as x86_dis
include once "$TMP/x86_x87_ct.asm" as x86_x87
include once "$TMP/x86_simd_ct.asm" as x86_simd
EOF

for abi in aapcs64 sysv_x64; do
    if ! "$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/wp17_contracts.asm" > "$TMP/adv_${abi}.txt" 2>&1; then
        echo "FAIL: WP17 advise ($abi) exited non-zero:"
        grep -E 'error:|VIOLATED|UNPROVEN|findings' "$TMP/adv_${abi}.txt" | head -n 40
        exit 1
    fi
    "$SEED" advise --abi "$abi" --contracts -I "$TMP/env" -I "$ROOT" "$TMP/wp17_contracts.asm" > "$TMP/adv_${abi}_seed.txt"
    diff -u <(grep '^\[' "$TMP/adv_${abi}_seed.txt") <(grep '^\[' "$TMP/adv_${abi}.txt")
    if grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/adv_${abi}.txt"; then
        echo "FAIL: WP17 contracts ($abi) had VIOLATED/UNPROVEN:"
        grep -E '^\[(VIOLATED|UNPROVEN)' "$TMP/adv_${abi}.txt"
        exit 1
    fi
    if ! grep -q '0 violated, 0 unproven, 0 findings' "$TMP/adv_${abi}.txt"; then
        echo "FAIL: WP17 contracts ($abi) unexpected summary:"
        tail -n 5 "$TMP/adv_${abi}.txt"
        exit 1
    fi
    cnt=$(grep -c '^\[PROVEN  \] x86_simd\.' "$TMP/adv_${abi}.txt")
    if [ "$cnt" -ne 28 ]; then
        echo "FAIL: expected 28 x86_simd PROVEN on $abi, got $cnt"
        exit 1
    fi
    echo "  PASS: WP17 contracts ($abi): $cnt/28 x86_simd PROVEN (0 violated, 0 unproven, 0 findings; seed == selfhost)"
done

# 2. Cross-host x86 SIMD encoder + disassembler identity:
#    sysv_x64 (NATIVE) == aapcs64 (EMULATED) == preserved native AArch64 reference
cat > "$TMP/corpus.asm" <<'EOF'
fnop
fld qword [rax + 16]
fstp dword [rbx]
emms
ldmxcsr dword [rax]
stmxcsr dword [rbx + 16]
vldmxcsr dword [rcx]
vstmxcsr dword [rdx + 8]
clflush byte [rsi]
prefetchnta byte [rdi]
prefetcht0 byte [r8]
prefetcht1 byte [r9]
prefetcht2 byte [r10]
vzeroupper
vzeroall
vfmadd132ps xmm0, xmm1, xmm2
vfmadd213pd ymm3, ymm4, ymm5
vfmsub231ss xmm6, xmm7, dword [rax]
vfnmadd132sd xmm8, xmm9, qword [rbx + 8]
vfnmsub213ps ymm10, ymm11, ymm12
vfmaddsub132ps ymm0, ymm1, ymm2
vfmsubadd231pd xmm3, xmm4, xmm5
vbroadcastss ymm0, xmm1
vbroadcastss xmm2, dword [rax]
vbroadcastsd ymm3, xmm4
vbroadcastsd ymm5, qword [rbx]
vpbroadcastb ymm0, xmm1
vpbroadcastw xmm2, xmm3
vpbroadcastd ymm4, dword [rcx]
vpbroadcastq ymm5, xmm6
vbroadcastf128 ymm7, xmmword [rdx]
vbroadcasti128 ymm8, xmmword [rsi]
vpermq ymm0, ymm1, 0xe4
vpermpd ymm2, ymmword [rax], 0x1b
vpermd ymm3, ymm4, ymm5
vpermps ymm6, ymm7, ymmword [rbx]
vpermilps xmm0, xmm1, 0x39
vpermilpd ymm2, ymm3, 0x05
vpermilps ymm4, ymm5, ymm6
vpermilpd xmm7, xmm8, xmmword [rcx]
vpgatherdd ymm0, [rax + ymm1*4 + 16], ymm2
vpgatherdq ymm3, [rbx + xmm4*8], ymm5
vpgatherqd xmm6, [rcx + ymm7*4 - 8], xmm8
vpgatherqq ymm9, [rdx + ymm10*8 + 32], ymm11
vgatherdps xmm0, [rsi + xmm1*4], xmm2
vgatherdpd ymm3, [rdi + xmm4*8 + 64], ymm5
vgatherqps xmm6, [r8 + xmm7*2], xmm8
vgatherqpd ymm9, [r9 + ymm10*8], ymm11
vcvtps2ph xmm0, ymm1, 0
vcvtps2ph qword [rax], xmm2, 4
vextracti128 xmm0, ymm1, 1
vextractf128 xmmword [rbx], ymm2, 0
vmaskmovps ymm0, ymm1, ymmword [rax]
vmaskmovpd xmmword [rbx], xmm2, xmm3
vpmaskmovd ymm4, ymm5, ymmword [rcx]
vpmaskmovq xmmword [rdx], xmm6, xmm7
vperm2i128 ymm0, ymm1, ymm2, 0x21
vperm2f128 ymm3, ymm4, ymmword [rax], 0x31
vinserti128 ymm5, ymm6, xmm7, 1
vinsertf128 ymm8, ymm9, xmmword [rbx], 0
vblendvps ymm0, ymm1, ymm2, ymm3
vblendvpd xmm4, xmm5, xmm6, xmm7
vpblendvb ymm8, ymm9, ymmword [rax], ymm10
pclmullqlqdq xmm0, xmm1
vpclmulhqlqdq xmm2, xmm3, xmm4
pclmullqhqdq xmm5, xmmword [rax]
vpclmulhqhqdq xmm6, xmm7, xmm8
addps xmm0, xmm1
addpd xmm2, xmmword [rax]
vaddps ymm0, ymm1, ymm2
vsubsd xmm3, xmm4, qword [rbx]
vmovss xmm0, xmm1, xmm12
vmovsd xmm12, xmm1, xmm0
vmovaps xmm0, xmm12
vmovups ymm1, ymmword [rcx]
vmovups ymmword [rdx], ymm2
movaps xmm0, xmm1
movups xmmword [rax], xmm2
paddd mm0, mm1
paddq mm2, qword [rax]
punpcklbw mm3, dword [rbx]
pshufw mm4, mm5, 0xe4
movntq qword [rcx], mm6
maskmovq mm0, mm1
pblendvb xmm0, xmm1, xmm0
blendvps xmm2, xmm3, xmm0
blendvpd xmm4, xmm5, xmm0
vcvtpd2ps xmm0, ymm1
vcvtpd2ps xmm2, ymmword [rax]
vcvtpd2ps xmm3, xmmword [rbx]
vpmovsxbd ymm0, xmm1
vpmovzxbw ymm2, xmmword [rcx]
psllw xmm0, 3
psrld xmm1, xmm2
pslldq xmm3, 4
psraw mm0, 2
psrlq mm1, mm2
vpsllw ymm0, ymm1, 5
vpsrld ymm2, ymm3, xmm4
vpslldq ymm5, ymm6, 2
cvtsi2ss xmm0, eax
cvtsi2sd xmm1, rbx
vcvtsi2ss xmm2, xmm3, dword [rax]
vcvtsi2sd xmm4, xmm5, qword [rbx]
cvttss2si eax, xmm0
cvttsd2si rbx, xmm1
vcvtss2si ecx, dword [rax]
vcvtsd2si rdx, xmm2
pmovmskb eax, xmm0
pmovmskb ecx, mm1
movmskps edx, xmm2
vmovmskpd rax, ymm3
vpmovmskb rbx, ymm4
movd xmm0, eax
movd dword [rax], xmm1
movq xmm2, rbx
movq rcx, xmm3
movq xmm4, xmm5
movq qword [rdx], xmm6
vmovd xmm0, eax
vmovq xmm1, xmm12
vmovq xmm2, qword [rsi]
vmovq qword [rdi], xmm3
movd mm0, eax
movd edx, mm1
movq mm2, rbx
movq rcx, mm3
movq mm4, mm5
movq qword [rax], mm6
pextrb eax, xmm0, 3
pextrw ebx, xmm1, 2
pextrw word [rax], xmm2, 1
pextrw ecx, mm3, 0
pextrd edx, xmm4, 1
pextrq r8, xmm5, 1
extractps r9d, xmm6, 2
vpextrb r10d, xmm7, 5
vpextrw r11d, xmm8, 3
vpextrd dword [rbx], xmm9, 0
vpextrq r12, xmm10, 1
vextractps dword [rcx], xmm11, 3
pinsrb xmm0, eax, 1
pinsrw xmm1, ebx, 2
pinsrw mm2, ecx, 3
pinsrd xmm3, edx, 0
pinsrq xmm4, r8, 1
vpinsrb xmm5, xmm6, byte [rax], 2
vpinsrw xmm7, xmm8, word [rbx], 1
vpinsrd xmm9, xmm10, r9d, 3
vpinsrq xmm11, xmm12, r10, 0
movnti dword [rax], ebx
movnti qword [rcx], rdx
movq2dq xmm0, mm1
movdq2q mm2, xmm3
cvtpi2ps xmm4, mm5
cvtpi2pd xmm6, qword [rax]
cvttps2pi mm0, xmm1
cvtps2pi mm2, qword [rbx]
cvttpd2pi mm3, xmm4
cvtpd2pi mm5, xmmword [rcx]
EOF

build_harness() {
    local target_abi="$1"
    local use_ref="$2"
    local out_bin="$3"
    local x87_inc="src/x86_x87.asm"
    local simd_inc="src/x86_simd.asm"
    if [ "$use_ref" = "1" ]; then
        x87_inc="tests/difftest/ref/x86_x87_a64.asm"
        simd_inc="tests/difftest/ref/x86_simd_a64.asm"
    fi
    cat > "$TMP/harness_${target_abi}_${use_ref}.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj

org 0x400000
ehdr:
    byte 0x7f, "ELF", 2, 1, 1, 0
    fill 8, 0
    word elf.ET_EXEC
    if_arch aarch64
        word elf.EM_AARCH64
    elseif_arch x86
        word elf.EM_X86_64
    end
    dword 1
    qword _start
    qword 64
    qword 0
    dword 0
    word 64
    word 56
    word 1
    word 0
    word 0
    word 0
phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000

align 4
_start:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let inbuf @ abi.s0, inlen @ abi.s1, toks @ abi.s2, ntoks @ abi.s3, stmt @ abi.s4
        if_arch x86
            and rsp, -16
        end
        frame locals(pos: u64, off: u64, enc_len: u64, enc_buf: u64), align 16
            if_arch aarch64
                mov x0, 0
                movz x1, 0x80, lsl 16
                mov x2, 3
                mov x3, 0x22
                mov x4, -1
                mov x5, 0
                mov x8, lsys.SYS_MMAP
                svc 0
                mov @state, x0
            elseif_arch x86
                mov eax, lsys.SYS_MMAP
                xor edi, edi
                mov esi, 0x800000
                mov edx, 3
                mov r10d, 0x22
                mov r8, -1
                xor r9d, r9d
                syscall
                mov @state, rax
            end
            inbuf = state
            movi @a0, 4096
            inbuf += a0
            a1 = state
            movi @a0, 69632
            a1 += a0
            mem64[state + kyogre.ST_TMP_BUF] = a1
            a1 = state
            movi @a0, 131072
            a1 += a0
            mem64[state + kyogre.ST_OUT_BUF] = a1
            a0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = a0
            movi @a0, 393216
            mem64[state + kyogre.ST_OUT_CAP] = a0
            a1 = state
            movi @a0, 524288
            a1 += a0
            mem64[state + kyogre.ST_ARENA_CUR] = a1
            a1 = state
            movi @a0, 0x800000
            a1 += a0
            mem64[state + kyogre.ST_ARENA_END] = a1
            movi @a0, 0x401000
            mem64[state + kyogre.ST_ORG] = a0
            a0 = 0
            mem64[state + kyogre.ST_ERR_COUNT] = a0

            // Read stdin
            inlen = 0
            repeat
                t0 = inbuf
                t0 += inlen
                movi @a2, 65535
                a2 -= inlen
                if a2 <=s 0 then
                    break
                end
                if_arch aarch64
                    mov x0, 0
                    mov x1, @t0
                    mov x2, @a2
                    mov x8, lsys.SYS_READ
                    svc 0
                elseif_arch x86
                    mov eax, lsys.SYS_READ
                    xor edi, edi
                    mov rsi, @t0
                    mov rdx, @a2
                    syscall
                end
                if r0 <=s 0 then
                    break
                end
                inlen += r0
            until a2 == 0
            a0 = 0
            mem8[inbuf + inlen] = a0:32

            // Lex and encode all lines
            addr.near @a0, _fname
            a1 = inbuf
            a2 = inlen
            invoke lexer.lex_source
            toks = r0
            ntoks = r1

            a0 = 128
            invoke sys.alloc
            stmt = r0
            a0 = 64
            mem64[stmt + kyogre.SN_BITS] = a0
            a0 = 0
            mem64[stack + frame.pos] = a0
            mem64[stack + frame.off] = a0

            repeat
                t0 = mem64[stack + frame.pos]
                if t0 >=s ntoks then
                    break
                end
                a0 = toks
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + kyogre.TK_KIND]
                if t1 == kyogre.TOK_EOF then
                    break
                end
                if t1 == kyogre.TOK_NEWLINE then
                    t0 = mem64[stack + frame.pos]
                    t0 += 1
                    mem64[stack + frame.pos] = t0
                else
                    a0 = toks
                    a1 = ntoks
                    addr_stack @a2, frame.pos
                    addr.near @a3, _fname
                    invoke x86_enc.parse_insn
                    if r0 == 0 then
                        a0 = 1
                        invoke sys.exit
                    end
                    mem64[stmt + kyogre.SN_ARG1] = r0
                    t0 = mem64[stack + frame.off]
                    mem64[stmt + kyogre.SN_OFFSET] = t0
                    a0 = stmt
                    a1 = 1
                    invoke x86_enc.encode_stmt
                    if a1 == 0 then
                        a0 = 2
                        invoke sys.exit
                    end
                    t0 = mem64[stack + frame.off]
                    t0 += r0
                    mem64[stack + frame.off] = t0
                end
            until ntoks == 0

            // Copy encoded bytes to arena, then disassemble them into out_buf after encoded bytes
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.enc_len] = t0
            a0 = t0
            invoke sys.alloc
            mem64[stack + frame.enc_buf] = r0
            t0 = mem64[stack + frame.enc_len]
            t1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = 0
            while a2 <s t0 do
                a3 = mem8[t1 + a2]
                mem8[r0 + a2] = a3:32
                a2 += 1
            end

            // Append separator "\n---DIS---\n" then disassemble encoded bytes
            addr.near @a0, _sep
            invoke sys.out_cstr
            a0 = 64
            mem64[state + kyogre.ST_DIS_BITS] = a0
            a0 = 0
            mem64[state + kyogre.ST_DIS_SRC] = a0
            a0 = mem64[stack + frame.enc_buf]
            a1 = mem64[stack + frame.enc_len]
            invoke x86_dis.disasm_buffer

            // Write out_buf to stdout
            a0 = 1
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke sys.write_fd
            a0 = 0
            invoke sys.exit
        end
    end

_fname: byte "simd_corpus.asm", 0
_sep:   byte 10, "---DIS---", 10, 0

include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "src/expr.asm" as expr
include once "src/x86_enc.asm" as x86_enc
include once "src/x86_dis.asm" as x86_dis
include once "$x87_inc" as x86_x87
include once "$simd_inc" as x86_simd

file_end:
EOF
    "$KY" as --abi "$target_abi" -I "$TMP/env" -I "$ROOT" "$TMP/harness_${target_abi}_${use_ref}.asm" -o "$out_bin"
    chmod +x "$out_bin"
}

build_harness sysv_x64 0 "$TMP/simd_x64"
build_harness aapcs64  0 "$TMP/simd_a64"
build_harness aapcs64  1 "$TMP/simd_ref"

"$TMP/simd_x64" < "$TMP/corpus.asm" > "$TMP/out_x64.bin"
qemu-aarch64 "$TMP/simd_a64" < "$TMP/corpus.asm" > "$TMP/out_a64.bin"
qemu-aarch64 "$TMP/simd_ref" < "$TMP/corpus.asm" > "$TMP/out_ref.bin"

cmp "$TMP/out_x64.bin" "$TMP/out_a64.bin"
cmp "$TMP/out_x64.bin" "$TMP/out_ref.bin"
ninsns=$(wc -l < "$TMP/corpus.asm")
nbytes=$(wc -c < "$TMP/out_x64.bin")
echo "  PASS: WP17 cross-host x86 SIMD encode+disasm identity ($ninsns insns, $nbytes B output: sysv_x64 NATIVE == aapcs64 EMULATED == AArch64 ref)"
