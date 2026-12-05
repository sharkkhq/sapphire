#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_gex.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/abi/gex.asm 0-Byte Import Across All 6 Targets & std/gex.asm on sysv_x64/aapcs64 ==="
cat > "$TMP/imp_gex_abi.asm" <<'EOF'
import "std/abi/gex.asm" as gex
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
    "$KY" build --target "$tgt" -I "$ROOT" "$TMP/imp_gex_abi.asm" -o "$TMP/z_abi_${tgt}.bin"
    test "$(wc -c < "$TMP/z_abi_${tgt}.bin")" -eq 0
done
cat > "$TMP/imp_gex.asm" <<'EOF'
import "std/abi/gex.asm" as gex
import "std/gex.asm" as sgex
EOF
for tgt in sysv_x64 aapcs64; do
    "$KY" build --target "$tgt" -I "$ROOT" "$TMP/imp_gex.asm" -o "$TMP/z_${tgt}.bin"
    test "$(wc -c < "$TMP/z_${tgt}.bin")" -eq 0
done
echo "PASS: std/abi/gex.asm (all 6 targets) & std/gex.asm (sysv_x64/aapcs64) emit 0 bytes on import."

echo "=== 2. std/gex.asm --no-simd + --contracts + Pinned r15/x28 Verification (sysv_x64 & aapcs64) ==="
cat > "$TMP/chk_sgex.asm" <<'EOF'
pin cpu @ sysv_x64:r15, aapcs64:x28
import "std/hash/crc32c.asm" as crc
import "std/gex.asm" as sgex
if_arch x86
    bits 64
end
org 0x400000
emit crc.rodata
emit crc.text
emit sgex.text
EOF
OUT=$("$KY" check --no-simd --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/chk_sgex.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: std/gex.asm had VIOLATED or UNPROVEN"
    exit 1
fi
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '9 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 9 proven, 0 findings under --no-simd on BOTH sysv_x64 & aapcs64"
    exit 1
fi
echo "PASS: std/gex.asm + crc32c -> 9/9 PROVEN, 0 findings under --no-simd on both sysv_x64 & aapcs64."

echo "=== 3. Build 4 End-to-End GEX1 Binaries (FIXED -2 GiB Kernel & PIC User on x64 + a64) ==="
# 3a. Higher-half FIXED kernel (-2 GiB, RX + RO + RW with .data + .bss, pruned dead imported SIMD region)
cat > "$TMP/lib_dead.asm" <<'EOF'
if_arch x86_64
region dead_simd, requires=avx2, align=16
unused_simd_fn:
    ret
end
elseif_arch aarch64
region dead_simd, requires=asimd, align=16
unused_simd_fn:
    ret
end
end
EOF

cat > "$TMP/kernel.asm" <<'EOF'
import "lib_dead.asm" as dead
if_arch x86
    bits 64
end
org 0xffffffff80000000
export _start

contract helper_add
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

region text, exec, align=16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        addr @a0, ro_banner
        a1 = 42
        invoke helper_add
        ret
    end

helper_add:
    do
        let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
        r := a
        r += b
        ret
    end

emit dead.dead_simd
end

region rodata, alloc, align=16
ro_banner:
    byte "Groudon-GEX1-Kernel", 0
end

region data, write, align=16
rw_init:
    qword 0x1122334455667788
end

region bss, write, nobits, align=16
rw_bss:
    reserve u64[512], align=16
end
EOF

# 3b. PIC userspace executable (no org -> image_base=0, REL0 in relro + write, ISA0 from requires=, DBG0)
cat > "$TMP/user_pic.asm" <<'EOF'
if_arch x86
    bits 64
end
export _start

if_arch x86_64
region text, exec, requires=sse2, align=16
_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        addr @a0, vtable
        r0 = mem64[a0]
        ret
    end
target_fn:
    do
        let r0 @ abi.ret0
        r0 = 7
        ret
    end
end
elseif_arch aarch64
region text, exec, requires=asimd, align=16
_start:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        addr @a0, vtable
        r0 = mem64[a0]
        ret
    end
target_fn:
    do
        let r0 @ abi.ret0
        r0 = 7
        ret
    end
end
end

region rodata, alloc, align=16
ro_msg:
    byte "GEX1-PIC-User", 0
end

region relro, relro, align=16
vtable:
    qword target_fn
    qword ro_msg
end

region data, write, align=16
mut_ptr:
    qword _start
    qword target_fn - _start
end

region bss, write, nobits, align=16
scratch:
    reserve u8[4096], align=16
end
EOF

"$KY" check --emit gex --prune --no-simd --target sysv_x64,aapcs64 --contracts "$TMP/kernel.asm" > "$TMP/kern_chk.out"
test "$(grep -c '1 proven, 0 violated, 0 unproven, 0 findings' "$TMP/kern_chk.out")" -eq 2

for tgt in sysv_x64 aapcs64; do
    "$KY" build --emit gex --prune --target "$tgt" "$TMP/kernel.asm" -o "$TMP/kern_${tgt}.gex"
    "$KY" build --emit gex --prune --target "$tgt" --defogger "$TMP/user_${tgt}.defogger" "$TMP/user_pic.asm" -o "$TMP/user_${tgt}.gex"
done
echo "PASS: Built & contract-checked all 4 GEX1 images (kernel FIXED -2GiB + user PIC on sysv_x64 & aapcs64)."

echo "=== 4. Negative Compiler Checks (Strict W^X & Forbidden REL0 in RX/RO) ==="
cat > "$TMP/bad_rwx.asm" <<'EOF'
bits 64
region text, write, exec
_start:
    ret
end
EOF
if "$KY" build --emit gex --target sysv_x64 "$TMP/bad_rwx.asm" -o "$TMP/bad.gex" 2>/dev/null; then
    echo "FAIL: --emit gex accepted RWX region"; exit 1
fi

cat > "$TMP/bad_rel_ro.asm" <<'EOF'
bits 64
region text, exec
_start:
    ret
end
region rodata, alloc
bad_ptr:
    qword _start
end
EOF
if "$KY" build --emit gex --target sysv_x64 "$TMP/bad_rel_ro.asm" -o "$TMP/bad.gex" 2>/dev/null; then
    echo "FAIL: --emit gex accepted PIC relocation in SEG_RO"; exit 1
fi
echo "PASS: --emit gex rejected RWX region and forbidden PIC relocation in SEG_RO."

echo "=== 5. kyogre disasm GEX1 Auto-Detection & High-Half 16-Hex-Digit PC Oracle ==="
for tgt in sysv_x64 aapcs64; do
    "$KY" disasm "$TMP/kern_${tgt}.gex" > "$TMP/dis_k_${tgt}.txt"
    grep -q '; GEX1 (' "$TMP/dis_k_${tgt}.txt"
    grep -q 'ffffffff80000000:' "$TMP/dis_k_${tgt}.txt"
    "$KY" disasm "$TMP/user_${tgt}.gex" > "$TMP/dis_u_${tgt}.txt"
    grep -q '; GEX1 (' "$TMP/dis_u_${tgt}.txt"
done
# Corrupt GEX1 CRC must be rejected cleanly by kyogre disasm (no raw fallback!)
cp "$TMP/kern_sysv_x64.gex" "$TMP/corrupt.gex"
python3 -c 'p="'"$TMP/corrupt.gex"'"; d=bytearray(open(p,"rb").read()); d[60]^=0xff; open(p,"wb").write(d)'
if "$KY" disasm "$TMP/corrupt.gex" >/dev/null 2>&1; then
    echo "FAIL: kyogre disasm accepted corrupt GEX1 CRC"; exit 1
fi
echo "PASS: kyogre disasm auto-detected GEX1 arch/SEG_RX with 16-digit high-half PCs and rejected corrupt CRC."

echo "=== 6. Native std/gex.asm Validator Harness Over Emitted GEX1 Files & Malformed Mutations ==="
cat > "$TMP/gex_val_cli.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/abi/gex.asm" as gex
import "std/hash/crc32c.asm" as crc
import "std/gex.asm" as sgex

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit crc.rodata
emit crc.text
emit sgex.text

contract sys_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

sys_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

// CLI: gex_val_cli <file> <exp_arch:0..2> <exp_kind:0..3> <isa_mask_dec>
// Exits 0 on GEX_OK, or (100 - err) e.g. -1 -> 101, -16 -> 116
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

        if_arch x86
            mov @sv0, rsp
        elseif_arch aarch64
            mov @sv0, sp
        end

        frame locals(pol: sgex.GexPolicy, info: sgex.GexInfo), align 16
            t0 = mem64[sv0]
            if t0 <u 5 then
                a0 = 99
                invoke sys_exit_group
            end
            // Zero policy
            t0 = 0
            mem64[stack + frame.pol + 0] = t0
            mem64[stack + frame.pol + 8] = t0

            // argv[2] = exp_arch (single digit '0'..'2')
            a0 = mem64[sv0 + 24]
            t0 = mem8[a0]
            t0 -= '0'
            mem8[stack + frame.pol + sgex.GexPolicy.expected_arch] = t0
            // argv[3] = exp_kind (single digit '0'..'3')
            a0 = mem64[sv0 + 32]
            t0 = mem8[a0]
            t0 -= '0'
            mem8[stack + frame.pol + sgex.GexPolicy.expected_kind] = t0
            t0 = 12
            mem8[stack + frame.pol + sgex.GexPolicy.host_page_shift] = t0
            t0:32 = sgex.GEX_VAL_F_ALL
            mem32[stack + frame.pol + sgex.GexPolicy.flags] = t0:32
            // argv[4] = host_isa_mask (decimal)
            a0 = mem64[sv0 + 40]
            t1 = 0
            movi @a2, 65536
            while t1 <u a2 do
                t0 = mem8[a0]
                if t0 == 0 then
                    break
                end
                t0 -= '0'
                a1 = t1
                t1 <<= 3
                a1 <<= 1
                t1 += a1
                t1 += t0
                a0 += 1
            end
            mem64[stack + frame.pol + sgex.GexPolicy.host_isa_mask] = t1

            // Open & read argv[1]
            movi @a0, sys.AT_FDCWD
            a1 = mem64[sv0 + 16]
            a2 = sys.O_RDONLY
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if r0 <s 0 then
                a0 = 98
                invoke sys_exit_group
            end
            sv1 = r0
            sv2 = 0
            addr.near @sv3, rw_in
            movi @a3, 262144
            while sv2 <u a3 do
                a0 = sv1
                a1 = sv3
                a1 += sv2
                a2 = a3
                a2 -= sv2
                if_arch x86
                    sys_trap sys.SYS_READ
                elseif_arch aarch64
                    sys_trap sys.SYS_READ
                end
                if r0 <=s 0 then
                    break
                end
                sv2 += r0
            end
            a0 = sv1
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            a0 = sv3
            a1 = sv2
            addr_stack @a2, frame.pol
            addr_stack @a3, frame.info
            invoke sgex.gex_validate
            if r0 == 0 then
                a0 = 0
                invoke sys_exit_group
            end
            a0 = 100
            a0 -= r0
            invoke sys_exit_group
        end
    end

align 0x1000
text_end:
rw_start:
file_end:
align 16
rw_in: fill 262144, 0
mem_end:
EOF

"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/gex_val_cli.asm" -o "$TMP/gex_val_x64"
"$KY" build --target aapcs64  -I "$ROOT" "$TMP/gex_val_cli.asm" -o "$TMP/gex_val_a64"
chmod +x "$TMP/gex_val_x64" "$TMP/gex_val_a64"

if [ "$HOST_ARCH" = "x86_64" ]; then
    VAL="$TMP/gex_val_x64"
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    VAL="$TMP/gex_val_a64"
else
    echo "FAIL: unsupported host arch $HOST_ARCH"; exit 1
fi

python3 - "$VAL" "$TMP" <<'PYEOF'
import os, struct, subprocess, sys
val, tmp = sys.argv[1], sys.argv[2]

def run_val(path, arch=0, kind=0, isa=0xffff):
    r = subprocess.run([val, path, str(arch), str(kind), str(isa)])
    return r.returncode

def crc32c(data):
    c = 0xffffffff
    for b in data:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ (0x82f63b78 if (c & 1) else 0)
    return c ^ 0xffffffff

def fix_crc(buf):
    scnt, ecnt = buf[7], buf[8]
    mend = 64 + scnt * 32 + ecnt * 16
    buf[60:64] = b"\x00\x00\x00\x00"
    struct.pack_into("<I", buf, 60, crc32c(buf[:mend]))

# 1. All 4 emitted GEX1 files MUST validate cleanly!
assert run_val(os.path.join(tmp, "kern_sysv_x64.gex"), 1, 1, 0) == 0
assert run_val(os.path.join(tmp, "kern_aapcs64.gex"),  2, 1, 0) == 0
assert run_val(os.path.join(tmp, "user_sysv_x64.gex"), 1, 2, 1) == 0   # SSE2 bit 0!
assert run_val(os.path.join(tmp, "user_aapcs64.gex"),  2, 2, 1) == 0   # ASIMD bit 0!

# 2. Verify ISA0 gating rejects missing host CPU feature -> GEX_ERR_UNSUPPORTED (-16 -> 116)!
assert run_val(os.path.join(tmp, "user_sysv_x64.gex"), 1, 2, 0) == 116
assert run_val(os.path.join(tmp, "user_aapcs64.gex"),  2, 2, 0) == 116

# 3. Verify --prune stripped dead_simd (AVX2) from kernel so ISA0 was NOT emitted!
kern_raw = open(os.path.join(tmp, "kern_sysv_x64.gex"), "rb").read()
assert run_val(os.path.join(tmp, "kern_sysv_x64.gex"), 1, 1, 0) == 0
# Check exact REL0 count == 3 (target_fn, ro_msg, _start; target_fn - _start canceled!)
user_raw = bytearray(open(os.path.join(tmp, "user_sysv_x64.gex"), "rb").read())
scnt, ecnt = user_raw[7], user_raw[8]
exts = [struct.unpack_from("<IIII", user_raw, 64 + scnt * 32 + i * 16) for i in range(ecnt)]
tags = [e[0] for e in exts]
assert tags == [0x30415349, 0x30474244, 0x304C4552], f"expected sorted [ISA0, DBG0, REL0], got {[hex(t) for t in tags]}"
rel0_off, rel0_sz = exts[2][2], exts[2][3]
assert rel0_sz == 24, f"expected 3 REL0 entries (24B), got {rel0_sz}B"
dbg0_off, dbg0_sz = exts[1][2], exts[1][3]
assert dbg0_sz > 40 and b"user_sysv_x64.defogger" in user_raw[dbg0_off+40:dbg0_off+dbg0_sz]

# 4. Negative validator mutation tests (must ALL fail with exact GEX_ERR_INVAL=101 or GEX_ERR_UNSUPPORTED=116)
def mutate_and_check(base_bytes, fn, exp_rc, label):
    b = bytearray(base_bytes)
    fn(b)
    p = os.path.join(tmp, "mut.gex")
    open(p, "wb").write(b)
    rc = run_val(p, 0, 0, 0xffff)
    assert rc == exp_rc, f"FAIL mutation {label}: got rc={rc}, exp={exp_rc}"

# Bad CRC -> 101
mutate_and_check(user_raw, lambda b: b.__setitem__(60, b[60] ^ 1), 101, "bad_crc")
# Bad magic -> 101
mutate_and_check(user_raw, lambda b: (b.__setitem__(0, 0), fix_crc(b)), 101, "bad_magic")
# Non-zero page-0 padding -> 101
mutate_and_check(user_raw, lambda b: b.__setitem__(4095, 0xaa), 101, "nonzero_page0_pad")
# Invalid RWX segment kind (5) -> 101
mutate_and_check(user_raw, lambda b: (b.__setitem__(64 + 28, 5), fix_crc(b)), 101, "bad_seg_kind_rwx")
# Entry outside SEG_RX -> 101
mutate_and_check(user_raw, lambda b: (struct.pack_into("<Q", b, 32, 0x100000), fix_crc(b)), 101, "entry_oob")
# Duplicate ext tag -> 101
mutate_and_check(user_raw, lambda b: (struct.pack_into("<I", b, 64 + scnt * 32 + 16, 0x30415349), fix_crc(b)), 101, "dup_ext_tag")
# Unknown ext with EXT_F_REQUIRED -> GEX_ERR_UNSUPPORTED (116)!
mutate_and_check(user_raw, lambda b: (struct.pack_into("<II", b, 64 + scnt * 32 + 32, 0x5a5a5a5a, 1), fix_crc(b)), 116, "unk_req_ext")
# REL0 targeting SEG_RX (rva = 0) -> 101
mutate_and_check(user_raw, lambda b: struct.pack_into("<Q", b, rel0_off, 0), 101, "rel0_in_rx")
# REL0 unaligned (rva |= 1) -> 101
mutate_and_check(user_raw, lambda b: struct.pack_into("<Q", b, rel0_off, struct.unpack_from("<Q", b, rel0_off)[0] | 1), 101, "rel0_unaligned")
# Wrong arch via policy -> 116
assert run_val(os.path.join(tmp, "kern_sysv_x64.gex"), 2, 1, 0) == 116

print("PASS: std/gex.asm validated all 4 emitted GEX1 binaries, ISA0/DBG0/REL0 payloads, and all 10 negative mutations!")
PYEOF

echo "=== ALL GEX1 (#37) END-TO-END TESTS PASSED ==="
