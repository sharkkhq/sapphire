#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp18b_a64_enc.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$SCRIPT_DIR/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" tests/difftest/fixtures/wp18b_kyogre_env.asm

# 1. Cross-ABI strict contract verification for all 35 routines in src/a64_enc.asm
#    (23 contracted directly in src/a64_enc.asm + 12 deferred contracts verified against contracted stubs)
cat > "$TMP/wp18b_contracts.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj
include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
include once "tests/difftest/fixtures/wp18b_a64_simd_stub.asm" as a64_simd

if_arch aarch64
    contract parse_insn
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_branch_rel
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_add_sub
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_sys_misc
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_branch_adr
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 3072
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_addsub_logic
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 3072
        stack_net 0
    end
    contract enc_shift_dp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_cond_sel
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_ldst_pair_excl
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_ldst_single
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 3072
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 3328
        stack_net 0
    end
elseif_arch x86
    contract parse_insn
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_branch_rel
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_add_sub
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_sys_misc
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_branch_adr
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 3072
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_addsub_logic
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 3072
        stack_net 0
    end
    contract enc_shift_dp
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_cond_sel
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_ldst_pair_excl
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 2816
        stack_net 0
    end
    contract enc_ldst_single
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 3072
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 3328
        stack_net 0
    end
end
EOF
cat src/a64_enc.asm >> "$TMP/wp18b_contracts.asm"

for abi in sysv_x64 aapcs64; do
    out="$("$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/wp18b_contracts.asm" 2>&1 || true)"
    cnt="$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] wp18b_contracts\.' || true)"
    if [ "$cnt" -ne 35 ] || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: WP18b strict contracts on $abi (got $cnt/35):"
        printf '%s\n' "$out" | grep -v '^[PROVEN' || printf '%s\n' "$out" | tail -n 40
        exit 1
    fi
done
echo "  PASS: WP18b strict contracts: 35/35 a64_enc routines (23 in src/ + 12 deferred) PROVEN (0 findings) on both sysv_x64 and aapcs64"

# 2. Cross-host encoder identity: portable sysv_x64 NATIVE vs portable aapcs64 EMULATED vs ref a64_enc_a64.asm
#    Reads AArch64 assembly lines from stdin, lexes, parses each with a64_enc.parse_insn,
#    encodes each with a64_enc.encode_stmt, and writes emitted machine-code bytes to stdout.
make_driver() {
    local enc_src="$1"
    local out_asm="$2"
    cat > "$out_asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj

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
        frame locals(pos: u64, off: u64), align 16
            // mmap 8 MiB RW arena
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
            // Layout: [0..4096) State, [4096..69632) inbuf, [131072..524288) outbuf, [524288..8388608) arena
            inbuf = state
            movi @a0, 4096
            inbuf += a0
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

            // Read stdin into inbuf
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

            // Lex stdin: lex_source(filename, src, src_len)
            addr.near @a0, _fname
            a1 = inbuf
            a2 = inlen
            invoke lexer.lex_source
            toks = r0
            ntoks = r1

            // Allocate one reusable Stmt struct (128 bytes)
            a0 = 128
            invoke sys.alloc
            stmt = r0

            a0 = 0
            mem64[stack + frame.pos] = a0
            mem64[stack + frame.off] = a0

            // Loop over lines: skip NEWLINEs, parse_insn, encode_stmt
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
                    continue
                end
                a0 = toks
                a1 = ntoks
                addr_stack @a2, frame.pos
                addr.near @a3, _fname
                invoke a64_enc.parse_insn
                if r0 == 0 then
                    break
                end
                mem64[stmt + kyogre.SN_ARG1] = r0
                t0 = mem64[stack + frame.off]
                mem64[stmt + kyogre.SN_OFFSET] = t0
                t0 += 4
                mem64[stack + frame.off] = t0
                a0 = stmt
                invoke a64_enc.encode_stmt
            until ntoks == 0

            // Write stdout
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            if_arch aarch64
                mov x0, 1
                mov x8, lsys.SYS_WRITE
                svc 0
                mov x0, 0
                mov x8, lsys.SYS_EXIT
                svc 0
            elseif_arch x86
                mov eax, lsys.SYS_WRITE
                mov edi, 1
                mov rsi, @a1
                mov rdx, @a2
                syscall
                mov eax, lsys.SYS_EXIT
                xor edi, edi
                syscall
            end
        end
        ret
    end

_fname: byte "test.asm", 0

include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "src/expr.asm" as expr
include once "tests/difftest/fixtures/wp18b_a64_simd_stub.asm" as a64_simd
include once "$enc_src" as a64_enc
file_end:
EOF
}

make_driver "src/a64_enc.asm" "$TMP/drv_port.asm"
make_driver "tests/difftest/ref/a64_enc_a64.asm" "$TMP/drv_ref.asm"

"$KY" as --abi sysv_x64 -I "$TMP/env" -I "$ROOT" "$TMP/drv_port.asm" -o "$TMP/drv_x64"
"$KY" as --abi aapcs64  -I "$TMP/env" -I "$ROOT" "$TMP/drv_port.asm" -o "$TMP/drv_a64"
"$KY" as --abi aapcs64  -I "$TMP/env" -I "$ROOT" "$TMP/drv_ref.asm"  -o "$TMP/drv_ref"
chmod +x "$TMP/drv_x64" "$TMP/drv_a64" "$TMP/drv_ref"

cat > "$TMP/corpus.asm" <<'EOF'
nop
yield
wfe
wfi
sev
sevl
ret
eret
isb
clrex
dmb ish
dsb sy
isb sy
bti c
bti jc
psb csync
tsb csync
hint 7
clrex 3
udf 0x1234
svc 0
brk 0x42
hlt 0
mrs x0, nzcv
mrs x1, s3_3_c13_c0_2
mrs x2, dbgbvr3_el1
mrs x3, pmevcntr5_el0
msr tpidr_el0, x1
msr daifset, 2
msr spsel, 1
ic iallu
dc cvac, x0
tlbi vmalle1
at s1e1r, x0
sys 0, c7, c5, 0
sysl x0, 0, c7, c5, 0
b tgt
bl tgt
b.eq tgt
b.ne tgt
b.lt tgt
setf8 w1
setf16 w2
br x16
blr x17
ret x30
paciza x0
cbz x0, tgt
cbnz w1, tgt
tbz x2, 63, tgt
tbnz w3, 5, tgt
adr x0, tgt
adrp x1, tgt
mov x0, x1
mov x0, sp
mov sp, x0
mov x0, 0
mov x1, -1
mov x2, 0x1234
mov x3, 0x00ff00ff00ff00ff
mov w4, 0x55555555
mov sp, 0xff
movz x5, 0x1234, lsl 16
movn x6, 0x5678, lsl 32
movk x7, 0x9abc, lsl 48
mvn x8, x9, lsl 3
add x0, x1, 4095
add x0, x1, 0x1000
add x0, x1, -16
add sp, sp, w2, uxtw 3
adds x3, x4, x5, asr 2
sub x6, x7, x8, lsl 1
subs x9, x10, 1
cmp x0, 0
cmn w1, w2, sxth 1
neg x0, x1
negs w2, w3, lsl 4
ngc x4, x5
adc x6, x7, x8
sbc x9, x10, x11
and x0, x1, 0xff
orr x2, x3, 0xf0f0f0f0f0f0f0f0
eor x4, x5, x6, ror 7
bic x7, x8, 0xff
ands x9, x10, x11, lsr 3
tst w0, 0x80000001
lsl x0, x1, 5
lsr w2, w3, 3
asr x4, x5, 17
ror x6, x7, 9
lsl x0, x1, x2
lsrv w3, w4, w5
udiv x0, x1, x2
sdiv w3, w4, w5
mul x6, x7, x8
mneg w9, w10, w11
umulh x0, x1, x2
smulh x3, x4, x5
smull x0, w1, w2
umnegl x3, w4, w5
madd x0, x1, x2, x3
msub w4, w5, w6, w7
smaddl x0, w1, w2, x3
extr x0, x1, x2, 13
bfc x0, 4, 8
rmif x1, 3, 15
pacga x0, x1, sp
crc32b w0, w1, w2
crc32cx w3, w4, x5
rbit x0, x1
rev16 w2, w3
rev32 x4, x5
rev x6, x7
clz x8, x9
cls w10, w11
sxtb x0, w1
sxth w2, w3
sxtw x4, w5
uxtb w6, w7
uxth x8, w9
pacia x0, sp
sbfm x0, x1, 3, 15
ubfx w2, w3, 4, 8
bfi x4, x5, 8, 12
bfxil w6, w7, 2, 6
cset x0, eq
csetm w1, lt
cinc x2, x3, hi
cinv w4, w5, ge
cneg x6, x7, ne
csel x0, x1, x2, gt
csinc w3, w4, w5, ls
csinv x6, x7, x8, pl
csneg x9, x10, x11, mi
ccmp x0, x1, 4, eq
ccmn w2, 7, 2, ne
ldp x0, x1, [sp, 16]
stp x29, x30, [sp, -16]!
ldp x29, x30, [sp], 16
ldpsw x2, x3, [x4, -8]
ldnp w5, w6, [x7, 12]
stnp x8, x9, [x10, -24]
casp x0, x1, x2, x3, [x4]
caspa w4, w5, w6, w7, [x8]
stxp w0, x1, x2, [x3]
stlxp w4, w5, w6, [x7]
ldxp x0, x1, [x2]
ldaxp w3, w4, [x5]
stxr w0, x1, [x2]
stlxr w3, w4, [x5]
stxrb w6, w7, [x8]
stlxrh w9, w10, [x11]
cas x0, x1, [x2]
casal w3, w4, [x5]
casb w6, w7, [x8]
ldadd x0, x1, [x2]
ldaddal w3, w4, [x5]
ldclrb w6, w7, [x8]
swpl x9, x10, [x11]
prfm pldl1keep, [x0, 64]
prfm pstl1strm, [x1, x2, lsl 3]
prfm pldl2keep, tgt
prfum pldl1keep, [x0, -16]
ldr x0, tgt
ldrsw x1, tgt
ldxr x0, [x1]
ldaxr w2, [x3]
ldar x4, [x5]
stlr w6, [x7]
ldxrb w0, [x1]
ldaxrh w2, [x3]
ldarb w4, [x5]
stlrh w6, [x7]
ldapr x0, [x1]
ldaprb w2, [x3]
ldraa x0, [x1, 16]!
ldrab x2, [x3, -24]
stadd x0, [x1]
stsetl w2, [x3]
stclrb w4, [x5]
ldr x0, [x1, 24]
str w2, [x3, -8]!
ldr x4, [x5], 16
ldrb w6, [x7, x8]
strb w9, [x10, x11, lsl 0]
ldrsh x12, [x13, w14, sxtw 1]
ldur x15, [x16, -32]
stur w17, [x18, 4]
ldtr x19, [x20, -4]
EOF

"$TMP/drv_x64" < "$TMP/corpus.asm" > "$TMP/out_x64.bin"
qemu-aarch64 "$TMP/drv_a64" < "$TMP/corpus.asm" > "$TMP/out_a64.bin"
qemu-aarch64 "$TMP/drv_ref" < "$TMP/corpus.asm" > "$TMP/out_ref.bin"

sz="$(wc -c < "$TMP/out_x64.bin")"
if [ "$sz" -lt 600 ]; then
    echo "FAIL: WP18b encoder driver produced too few bytes ($sz)"
    exit 1
fi
if ! cmp -s "$TMP/out_x64.bin" "$TMP/out_a64.bin"; then
    echo "FAIL: WP18b sysv_x64 NATIVE vs aapcs64 EMULATED encoder output differs!"
    exit 1
fi
if ! cmp -s "$TMP/out_x64.bin" "$TMP/out_ref.bin"; then
    echo "FAIL: WP18b portable vs ref a64_enc_a64.asm encoder output differs!"
    exit 1
fi
echo "  PASS: WP18b cross-host encoder identity: $((sz / 4)) instructions ($sz B) byte-identical across sysv_x64 NATIVE == aapcs64 EMULATED == ref a64_enc_a64.asm"
