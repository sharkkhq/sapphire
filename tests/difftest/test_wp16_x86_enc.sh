#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${KYOGRE:-./kyogre}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_wp16_x86_enc.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 "$ROOT/tests/difftest/gen_env.py" --root "$ROOT" --out-dir "$TMP/env" >/dev/null

# 1. Cross-ABI strict contract verification for all 29 routines in src/x86_enc.asm
#    (19 contracted directly in src/x86_enc.asm + 10 deferred contracts verified against contracted stubs)
cat > "$TMP/wp16_contracts.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/wp18b_kyogre_env.asm" as kyogre
import "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
include once "src/sys.asm" as sys
include once "src/ieee.asm" as ieee
include once "src/lexer.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
include once "tests/difftest/fixtures/wp16_x86_simd_stub.asm" as x86_simd

if_arch aarch64
    contract resolve_mem
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
    contract enc_branches
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_alu_grp1
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_test_lea_shift
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_3op_1op_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_ext2_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_io_imul_bt_avx512
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract enc_sys_1op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 1280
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
    contract enc_branches
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_mov
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_alu_grp1
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_test_lea_shift
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_3op_1op_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_ext2_gp
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_io_imul_bt_avx512
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract enc_sys_1op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract encode_stmt
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1280
        stack_net 0
    end
end
EOF
cat src/x86_enc.asm >> "$TMP/wp16_contracts.asm"

for abi in sysv_x64 aapcs64; do
    out="$("$KY" advise --abi "$abi" --contracts --strict -I "$TMP/env" -I "$ROOT" "$TMP/wp16_contracts.asm" 2>&1 || true)"
    cnt="$(printf '%s\n' "$out" | grep -c '^\[PROVEN  \] wp16_contracts\.' || true)"
    if [ "$cnt" -ne 29 ] || ! printf '%s\n' "$out" | grep -q '0 violated, 0 unproven, 0 findings'; then
        echo "FAIL: WP16 strict contracts on $abi (got $cnt/29):"
        printf '%s\n' "$out" | grep -v '^\[PROVEN' || printf '%s\n' "$out" | tail -n 40
        exit 1
    fi
done
echo "  PASS: WP16 strict contracts: 29/29 x86_enc routines (19 in src/ + 10 deferred) PROVEN (0 findings) on both sysv_x64 and aapcs64"

# 2. Cross-host encoder identity: portable sysv_x64 NATIVE vs portable aapcs64 EMULATED vs ref x86_enc_a64.asm
#    Reads x86 assembly lines from stdin (with optional "bits 16/32/64" directives),
#    lexes, parses each with x86_enc.parse_insn, encodes each with x86_enc.encode_stmt,
#    and writes emitted machine-code bytes to stdout.
make_driver() {
    local enc_src="$1"
    local out_asm="$2"
    local mode_bits="$3"
    cat > "$out_asm" <<EOF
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
        frame locals(pos: u64, off: u64), align 16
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
            // Layout: [0..4096) State, [4096..69632) inbuf, [69632..131072) tmp_buf, [131072..524288) outbuf, [524288..8388608) arena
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

            // Lex stdin
            addr.near @a0, _fname
            a1 = inbuf
            a2 = inlen
            invoke lexer.lex_source
            toks = r0
            ntoks = r1

            a0 = 128
            invoke sys.alloc
            stmt = r0
            a0 = $mode_bits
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
                    continue
                end
                a0 = toks
                a1 = ntoks
                addr_stack @a2, frame.pos
                addr.near @a3, _fname
                a4 = $mode_bits
                invoke x86_enc.parse_insn
                if r0 == 0 then
                    break
                end
                mem64[stmt + kyogre.SN_ARG1] = r0
                t0 = mem64[stack + frame.off]
                mem64[stmt + kyogre.SN_OFFSET] = t0
                a0 = stmt
                a1 = 1
                invoke x86_enc.encode_stmt
                if a1 == 0 then
                    break
                end
                t0 = mem64[stack + frame.off]
                t0 += r0
                mem64[stack + frame.off] = t0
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
include once "tests/difftest/fixtures/wp16_x86_simd_stub.asm" as x86_simd
include once "$enc_src" as x86_enc
file_end:
EOF
}

cat > "$TMP/corpus64.asm" <<'EOF'
nop
hlt
ret
retf
retfq
leave
cli
sti
cld
std
clc
stc
cmc
int3
pause
syscall
sysretq
swapgs
pushfq
popfq
cpuid
rdtsc
rdtscp
lfence
mfence
sfence
endbr64
endbr32
wbnoinvd
serialize
xend
xtest
uiret
int 0x80
ret 16
retf 8
jmp rbx
jmp qword [rax + rcx*8 + 16]
call r12
call qword [rel tgt]
jmp near tgt
call tgt
je near tgt
jne near tgt
xbegin tgt
mov rax, rbx
mov r15d, r8d
mov sil, bpl
mov ah, bh
mov rcx, 42
mov rdx, -1
mov rax, 0x123456789abcdef0
movabs r10, 0xdeadbeefcafebabe
movabs al, [0x1122334455667788]
movabs [0x1122334455667788], rax
mov rax, [rsp + 8]
mov [r12 + r13*4 - 32], r14
mov qword [rbp], 0x1234
mov byte [rdi + rsi], 0xff
mov rax, cr3
mov cr8, rdx
mov rbx, dr7
mov ax, fs
mov gs, bx
add rax, rbx
or r8, 0x7f
adc rcx, 0x12345
sbb [rdi], rdx
and eax, 0xff
sub rsp, 64
xor r11d, r11d
cmp qword [rsi + 8], -1
lock add qword [rdi], 1
test rax, rbx
test al, 0x80
test qword [rsi], 0x100
lea rdi, [rel tgt]
lea rax, [rbx + rcx*8 + 0x100]
movzx eax, byte [rdi]
movzx rdx, word [rsi + 2]
movsx rax, bl
movsx rcx, word [rbp - 4]
movsxd rax, edx
bsf rax, rcx
bsr r8, qword [rsi]
cmove rax, rbx
cmovg r10, [r11 + 8]
shl rax, 1
shl rax, 5
shr rbx, cl
sar qword [rdi], 3
rol r8d, 7
ror r9w, cl
shld rax, rbx, 4
shrd [rdi], rcx, cl
imul rax, rbx, 10
imul rcx, qword [rsi], 0x1234
andn rax, rbx, rcx
mulx r8, r9, [rsi]
pdep rax, rbx, rcx
pext r10d, r11d, dword [rdi]
bextr rax, rbx, rcx
bzhi r8, [rdi], r9
shlx rax, rbx, rcx
sarx rdx, [rsi], rcx
shrx r12, r13, r14
rorx rax, rbx, 7
push rax
push r15
push 16
push 0x12345
push qword [rsp + 8]
pop rbp
pop fs
inc rax
dec qword [rdi]
lock inc dword [rsi]
bswap eax
bswap r15
sete al
setne byte [rdi]
not rax
neg dword [rsi]
mul rcx
imul rdx
div r8
idiv qword [rbp - 8]
enter 32, 0
xchg rax, rbx
xchg eax, eax
xchg r8, [rdi]
lock cmpxchg [rdi], rcx
lock xadd [rsi], rax
movbe rax, [rdi]
movbe [rsi], r10
blsr rax, rbx
blsmsk r8d, dword [rdi]
blsi r9, [rsi]
adcx rax, rbx
adox r8, [rdi]
invept rax, [rsi]
invpcid rcx, [rdx]
vmread [rdi], rax
vmwrite rbx, rcx
movdir64b rax, [rsi]
enqcmd rcx, [rdx]
movdiri [rdi], rax
wrssq [rsi], rbx
wrussd [rdi], eax
invlpga rax, ecx
ud0 rax, rbx
ud1 rcx, [rdx]
lfs rax, [rsi]
lgs rbx, [rdi]
lss rcx, [rdx]
in al, 0x60
in eax, dx
out 0x80, al
out dx, ax
lar rax, bx
lsl rcx, word [rdi]
imul rax, rbx
imul rcx, [rsi]
imul rdx, 100
bt rax, rbx
bts [rdi], rcx
lock btr qword [rsi], 5
btc r8, 12
popcnt rax, rbx
lzcnt r8d, dword [rdi]
tzcnt r9, [rsi]
crc32 eax, bl
crc32 rax, qword [rsi]
kmovw k1, k2
kmovq k3, rax
kmovq rbx, k4
kmovw [rdi], k5
vmovdqu64 zmm0, [rdi + 64]
vmovdqu64 [rsi + 128], zmm31
vmovaps zmm16, zmm17
lock cmpxchg16b [rdi]
rdrand rax
rdseed r12
nop qword [rax + rcx*4]
smsw ax
lmsw word [rdi]
clflush [rsi]
clflushopt [rdi]
clwb [rdx]
rdpid rax
xabort 1
hreset 0
vmptrld [rdi]
incsspq rax
rdsspq rbx
umonitor rax
senduipi rcx
vmrun rax
skinit eax
sgdt [rdi]
lidt [rsi]
invlpg [rdx]
sldt ax
ltr word [rdi]
rdfsbase rax
wrgsbase rbx
fxsave64 [rdi]
xsaveopt [rsi]
xsaves64 [rdx]
EOF

cat > "$TMP/corpus16.asm" <<'EOF'
into
aaa
aas
daa
das
pusha
popa
aam 10
aad 10
mov al, [0x1234]
mov [es:bx + si + 4], dx
mov word [bp], 0x5678
jmp 0x1000:0x2000
call 0x1000:0x0040
bound ax, [bx + di]
arpl [si], cx
lds ax, [bx]
les dx, [di + 8]
push ds
pop es
inc bx
dec si
cmpxchg8b [bx + si]
EOF

run_corpus() {
    local bits="$1"
    local corpus="$2"
    make_driver "src/x86_enc.asm" "$TMP/drv_port_${bits}.asm" "$bits"
    make_driver "tests/difftest/ref/x86_enc_a64.asm" "$TMP/drv_ref_${bits}.asm" "$bits"

    "$KY" as --abi sysv_x64 -I "$TMP/env" -I "$ROOT" "$TMP/drv_port_${bits}.asm" -o "$TMP/drv_x64_${bits}"
    "$KY" as --abi aapcs64  -I "$TMP/env" -I "$ROOT" "$TMP/drv_port_${bits}.asm" -o "$TMP/drv_a64_${bits}"
    "$KY" as --abi aapcs64  -I "$TMP/env" -I "$ROOT" "$TMP/drv_ref_${bits}.asm"  -o "$TMP/drv_ref_${bits}"
    chmod +x "$TMP/drv_x64_${bits}" "$TMP/drv_a64_${bits}" "$TMP/drv_ref_${bits}"

    "$TMP/drv_x64_${bits}" < "$corpus" > "$TMP/out_x64_${bits}.bin"
    qemu-aarch64 "$TMP/drv_a64_${bits}" < "$corpus" > "$TMP/out_a64_${bits}.bin"
    qemu-aarch64 "$TMP/drv_ref_${bits}" < "$corpus" > "$TMP/out_ref_${bits}.bin"

    cmp "$TMP/out_x64_${bits}.bin" "$TMP/out_a64_${bits}.bin"
    cmp "$TMP/out_x64_${bits}.bin" "$TMP/out_ref_${bits}.bin"
    local nlines nbytes
    nlines="$(wc -l < "$corpus")"
    nbytes="$(wc -c < "$TMP/out_x64_${bits}.bin")"
    if [ "$nbytes" -le 0 ]; then
        echo "FAIL: WP16 ${bits}-bit corpus produced 0 bytes"
        exit 1
    fi
    echo "  PASS: WP16 cross-host x86-${bits} encoder identity: ${nlines} insns (${nbytes} B) byte-identical (sysv_x64 NATIVE == aapcs64 EMULATED == ref)"
}

run_corpus 64 "$TMP/corpus64.asm"
run_corpus 16 "$TMP/corpus16.asm"
