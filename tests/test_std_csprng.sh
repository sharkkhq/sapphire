#!/usr/bin/env bash
# tests/test_std_csprng.sh — Dual-Arch (aapcs64 + sysv_x64) Layer 1 CSPRNG + Hardware TRNG Suite
set -euo pipefail

KYOGRE="${KYOGRE:-./kyogre}"
QEMU_X64="${QEMU_X64:-/usr/local/bin/qemu-x86_64}"
TMP=$(mktemp -d /tmp/opencode/kyogre_csprng_XXXXXX 2>/dev/null || mktemp -d /tmp/kyogre_csprng_XXXXXX)
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Boundary Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/crypto/csprng.asm" as csprng
EOF

for tgt in aapcs64 sysv_x64; do
    "$KYOGRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done

# Verify Layer 1 freestanding boundary: 0 OS imports and 0 svc/syscall instructions in std/crypto/csprng.asm
if grep -E '^[[:space:]]*import[[:space:]]' std/crypto/csprng.asm | grep -qiE 'os/|abi/|linux|win32|darwin|macos'; then
    echo "FAIL: OS/ABI import found in std/crypto/csprng.asm"
    exit 1
fi
if sed 's://.*::' std/crypto/csprng.asm | grep -qwE 'svc|syscall'; then
    echo "FAIL: svc/syscall instruction found in std/crypto/csprng.asm"
    exit 1
fi
echo "PASS: Layer 1 freestanding boundary clean (0 OS imports, 0 svc/syscall instructions)"

echo "=== 2. Dual-Target Contract Verification (sysv_x64,aapcs64) ==="
cat > "$TMP/check_contracts.asm" <<'EOF'
import "std/crypto/chacha20_poly1305.asm" as cc
import "std/crypto/sha256.asm" as sha
import "std/crypto/csprng.asm" as csprng
emit cc.text
emit sha.text
emit csprng.text
EOF

OUT=$("$KYOGRE" check --target sysv_x64,aapcs64 --contracts "$TMP/check_contracts.asm")
echo "$OUT"
if echo "$OUT" | grep -qE "VIOLATED|UNPROVEN"; then
    echo "FAIL: contract violation or unproven routine detected"
    exit 1
fi
SUM_COUNT=$(echo "$OUT" | grep -c "0 violated, 0 unproven, 0 findings" || true)
if [ "$SUM_COUNT" -ne 2 ]; then
    echo "FAIL: expected clean check summaries for both targets (got $SUM_COUNT)"
    exit 1
fi
PROVEN_TOTAL=$(echo "$OUT" | grep -c "^\[PROVEN" || true)
if [ "$PROVEN_TOTAL" -lt 18 ]; then
    echo "FAIL: expected >=18 PROVEN entries across both targets (got $PROVEN_TOTAL)"
    exit 1
fi
echo "PASS: contracts 100% PROVEN on sysv_x64 and aapcs64 ($PROVEN_TOTAL total proven, 0 violated, 0 unproven, 0 findings)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (KAT + Key Erasure + Stats + HW TRNG) ==="
cat > "$TMP/test_csprng_rt.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/crypto/chacha20_poly1305.asm" as cc
import "std/crypto/sha256.asm" as sha
import "std/crypto/csprng.asm" as csprng

if_arch x86
    bits 64
end

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

contract write_all
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

contract mem_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract mem_fill
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract mem_copy
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract mem_all_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end

align 4
exit_code:
    do
        let code @ abi.arg0
        if_arch aarch64
            mov x8, linux.SYS_EXIT_GROUP
            svc 0
        elseif_arch x86
            mov eax, linux.SYS_EXIT_GROUP
            syscall
        end
    end

align 4
write_all:
    do
        let fd @ abi.arg0, ptr @ abi.arg1, len @ abi.arg2
        let rv @ abi.ret0
        let fd_s @ abi.s0, ptr_s @ abi.s1, rem_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            fd_s = fd
            ptr_s = ptr
            rem_s = len
            while rem_s ~= 0 do
                fd = fd_s
                ptr = ptr_s
                len = rem_s
                if_arch aarch64
                    mov x8, linux.SYS_WRITE
                    svc 0
                elseif_arch x86
                    mov eax, linux.SYS_WRITE
                    syscall
                end
                if rv <=s 0 then
                    rem_s = 0
                else
                    ptr_s += rv
                    rem_s -= rv
                end
            end
        end
        ret
    end

align 4
mem_eq:
    do
        let pa @ abi.arg0, pb @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, ba @ abi.t0, bb @ abi.t1, rv @ abi.ret0
        i = 0
        while i <u n do
            ba = mem8[pa + i]
            bb = mem8[pb + i]
            if ba ~= bb then
                rv = 0
                ret
            end
            i += 1
        end
        rv = 1
        ret
    end

align 4
mem_fill:
    do
        let dst @ abi.arg0, val @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3
        i = 0
        while i <u n do
            mem8[dst + i] = val
            i += 1
        end
        ret
    end

align 4
mem_copy:
    do
        let dst @ abi.arg0, src @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, b @ abi.t0
        i = 0
        while i <u n do
            b = mem8[src + i]
            mem8[dst + i] = b
            i += 1
        end
        ret
    end

align 4
mem_all_eq:
    do
        let buf @ abi.arg0, val @ abi.arg1, n @ abi.arg2
        let i @ abi.arg3, b @ abi.t0, rv @ abi.ret0
        i = 0
        while i <u n do
            b = mem8[buf + i]
            if b ~= val then
                rv = 0
                ret
            end
            i += 1
        end
        rv = 1
        ret
    end

align 16
_start:
    if_arch x86
        and rsp, -16
    end
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let rng_p @ abi.s0, cnt @ abi.s1, cur_len @ abi.s2, idx @ abi.s3, has_hw @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rng: csprng.Csprng, prev_key: u8[32], u64_tmp: u64, hw_flag: u8[8]), align 16
            addr_stack @rng_p, frame.rng

            // ---- 1. Deterministic KAT + Forward Secrecy (Key Erasure) ----
            a0 = rng_p
            addr.near @a1, test_seed
            invoke csprng.csprng_init

            // Run csprng_fill for lengths: 0, 1, 16, 32, 33, 100, 256
            idx = 0
            while idx <u 7 do
                addr.near @t0, fill_lens
                cur_len = mem64[t0 + idx * 8]

                // Snapshot prev_key = rng.key
                addr_stack @a0, frame.prev_key
                a1 = rng_p
                a2 = 32
                invoke mem_copy

                // Set guard bands around fill_buf[0..cur_len)
                addr.near @a0, guard_pre
                a1 = 0xcc
                a2 = 16
                invoke mem_fill
                addr.near @a0, fill_buf
                a1 = 0x55
                a2 = 272
                invoke mem_fill

                // Call csprng_fill(rng, fill_buf, cur_len)
                a0 = rng_p
                addr.near @a1, fill_buf
                a2 = cur_len
                invoke csprng.csprng_fill

                // Verify pre-guard untouched
                addr.near @a0, guard_pre
                a1 = 0xcc
                a2 = 16
                invoke mem_all_eq
                if rv ~= 1 then
                    a0 = 10
                    invoke exit_code
                end

                // Verify post-guard (fill_buf + cur_len .. +16) untouched (still 0x55)
                addr.near @a0, fill_buf
                a0 += cur_len
                a1 = 0x55
                a2 = 16
                invoke mem_all_eq
                if rv ~= 1 then
                    a0 = 11
                    invoke exit_code
                end

                // Forward secrecy: rng.key MUST differ from prev_key on EVERY fill!
                addr_stack @a0, frame.prev_key
                a1 = rng_p
                a2 = 32
                invoke mem_eq
                if rv ~= 0 then
                    a0 = 12
                    invoke exit_code
                end

                // Emit generated bytes + new rng.key to stdout
                if cur_len ~= 0 then
                    a0 = 1
                    addr.near @a1, fill_buf
                    a2 = cur_len
                    invoke write_all
                end
                a0 = 1
                a1 = rng_p
                a2 = 32
                invoke write_all

                idx += 1
            end

            // ---- 2. csprng_u64 ----
            a0 = rng_p
            invoke csprng.csprng_u64
            mem64[stack + frame.u64_tmp] = rv
            a0 = 1
            addr_stack @a1, frame.u64_tmp
            a2 = 8
            invoke write_all

            // ---- 3. csprng_reseed + 64-byte fill ----
            a0 = rng_p
            addr.near @a1, reseed_ent
            a2 = 19
            invoke csprng.csprng_reseed

            a0 = 1
            a1 = rng_p
            a2 = 32
            invoke write_all

            a0 = rng_p
            addr.near @a1, fill_buf
            a2 = 64
            invoke csprng.csprng_fill

            a0 = 1
            addr.near @a1, fill_buf
            a2 = 64
            invoke write_all

            // ---- 4. csprng_u64_range edge cases & large bound ----
            // bound = 0 -> must return 0
            a0 = rng_p
            a1 = 0
            invoke csprng.csprng_u64_range
            if rv ~= 0 then
                a0 = 20
                invoke exit_code
            end
            mem64[stack + frame.u64_tmp] = rv
            a0 = 1
            addr_stack @a1, frame.u64_tmp
            a2 = 8
            invoke write_all

            // bound = 1 -> must return 0
            a0 = rng_p
            a1 = 1
            invoke csprng.csprng_u64_range
            if rv ~= 0 then
                a0 = 21
                invoke exit_code
            end
            mem64[stack + frame.u64_tmp] = rv
            a0 = 1
            addr_stack @a1, frame.u64_tmp
            a2 = 8
            invoke write_all

            // Large non-power-of-two bound: 0x9000000000000003 (16 samples)
            cnt = 0
            while cnt <u 16 do
                a0 = rng_p
                addr.near @t0, big_bound
                a1 = mem64[t0]
                invoke csprng.csprng_u64_range
                addr.near @t0, big_bound
                t1 = mem64[t0]
                if rv >=u t1 then
                    a0 = 22
                    invoke exit_code
                end
                mem64[stack + frame.u64_tmp] = rv
                a0 = 1
                addr_stack @a1, frame.u64_tmp
                a2 = 8
                invoke write_all
                cnt += 1
            end

            // ---- 5. Statistical Sanity: 4096 bytes ----
            a0 = rng_p
            addr.near @a1, stat_buf
            a2 = 4096
            invoke csprng.csprng_fill
            a0 = 1
            addr.near @a1, stat_buf
            a2 = 4096
            invoke write_all

            // ---- 6. Uniformity: 1000 x csprng_u64_range(rng, 10) ----
            addr.near @a0, buckets
            a1 = 0
            a2 = 80
            invoke mem_fill

            cnt = 0
            while cnt <u 1000 do
                a0 = rng_p
                a1 = 10
                invoke csprng.csprng_u64_range
                if rv >=u 10 then
                    a0 = 23
                    invoke exit_code
                end
                addr.near @t0, range_samples
                mem8[t0 + cnt] = rv
                addr.near @t0, buckets
                t1 = mem64[t0 + rv * 8]
                t1 += 1
                mem64[t0 + rv * 8] = t1
                cnt += 1
            end

            // Verify all 10 buckets [0..9] were hit
            cnt = 0
            while cnt <u 10 do
                addr.near @t0, buckets
                t1 = mem64[t0 + cnt * 8]
                if t1 == 0 then
                    a0 = 24
                    invoke exit_code
                end
                cnt += 1
            end

            a0 = 1
            addr.near @a1, range_samples
            a2 = 1000
            invoke write_all

            // ---- 7. Hardware TRNG (Zero OS Syscalls, Fail-Closed) ----
            invoke csprng.csprng_hw_has_rng
            has_hw = rv
            if has_hw >u 1 then
                a0 = 30
                invoke exit_code
            end

            // Emit '0' or '1' to stderr for test harness reporting
            t0 = has_hw
            t0 += 48
            mem8[stack + frame.hw_flag] = t0
            a0 = 2
            addr_stack @a1, frame.hw_flag
            a2 = 1
            invoke write_all

            if has_hw == 1 then
                // 64-byte hardware TRNG read -> must succeed and be non-zero
                addr.near @a0, hw_buf64
                a1 = 0
                a2 = 64
                invoke mem_fill

                addr.near @a0, hw_buf64
                a1 = 64
                invoke csprng.csprng_hw_entropy
                if rv ~= 1 then
                    a0 = 31
                    invoke exit_code
                end
                addr.near @a0, hw_buf64
                a1 = 0
                a2 = 64
                invoke mem_all_eq
                if rv ~= 0 then
                    a0 = 32
                    invoke exit_code
                end

                // Two consecutive 32-byte reads -> both succeed and differ
                addr.near @a0, hw_a32
                a1 = 32
                invoke csprng.csprng_hw_entropy
                if rv ~= 1 then
                    a0 = 33
                    invoke exit_code
                end
                addr.near @a0, hw_b32
                a1 = 32
                invoke csprng.csprng_hw_entropy
                if rv ~= 1 then
                    a0 = 34
                    invoke exit_code
                end
                addr.near @a0, hw_a32
                addr.near @a1, hw_b32
                a2 = 32
                invoke mem_eq
                if rv ~= 0 then
                    a0 = 35
                    invoke exit_code
                end

                // Unaligned length (19 bytes) with guard bands
                addr.near @a0, guard_pre
                a1 = 0xcc
                a2 = 16
                invoke mem_fill
                addr.near @a0, fill_buf
                a1 = 0x55
                a2 = 35
                invoke mem_fill

                addr.near @a0, fill_buf
                a1 = 19
                invoke csprng.csprng_hw_entropy
                if rv ~= 1 then
                    a0 = 36
                    invoke exit_code
                end
                addr.near @a0, guard_pre
                a1 = 0xcc
                a2 = 16
                invoke mem_all_eq
                if rv ~= 1 then
                    a0 = 37
                    invoke exit_code
                end
                addr.near @a0, fill_buf
                a0 += 19
                a1 = 0x55
                a2 = 16
                invoke mem_all_eq
                if rv ~= 1 then
                    a0 = 38
                    invoke exit_code
                end

                // csprng_init_hw -> returns 1 and produces non-zero bytes
                a0 = rng_p
                invoke csprng.csprng_init_hw
                if rv ~= 1 then
                    a0 = 39
                    invoke exit_code
                end
                a0 = rng_p
                addr.near @a1, hw_a32
                a2 = 32
                invoke csprng.csprng_fill
                addr.near @a0, hw_a32
                a1 = 0
                a2 = 32
                invoke mem_all_eq
                if rv ~= 0 then
                    a0 = 40
                    invoke exit_code
                end
            else
                // Fail-closed: if hardware RNG unavailable, must return 0 cleanly
                addr.near @a0, hw_buf64
                a1 = 64
                invoke csprng.csprng_hw_entropy
                if rv ~= 0 then
                    a0 = 41
                    invoke exit_code
                end
                a0 = rng_p
                invoke csprng.csprng_init_hw
                if rv ~= 0 then
                    a0 = 42
                    invoke exit_code
                end
            end

            a0 = 0
            invoke exit_code
        end
    end

emit cc.text
emit sha.text
emit csprng.text

align 16
test_seed:
    byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07
    byte 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
    byte 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17
    byte 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f

reseed_ent:
    byte "extra-entropy-2026!"

align 8
fill_lens:
    qword 0, 1, 16, 32, 33, 100, 256

big_bound:
    qword 0x9000000000000003

align 0x1000
text_end:

rw_start:
guard_pre:      fill 16, 0
fill_buf:       fill 288, 0
stat_buf:       fill 4096, 0
buckets:        fill 80, 0
range_samples:  fill 1000, 0
hw_buf64:       fill 64, 0
hw_a32:         fill 32, 0
hw_b32:         fill 32, 0
file_end:
mem_end:
EOF

"$KYOGRE" build --target aapcs64 "$TMP/test_csprng_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
"$TMP/test_a64" > "$TMP/out_a64.bin" 2> "$TMP/hw_a64.txt"
HW_A64=$(cat "$TMP/hw_a64.txt")
echo "PASS: aapcs64 native W^X ELF64 runtime succeeded (hw_has_rng=$HW_A64)"

"$KYOGRE" build --target sysv_x64 "$TMP/test_csprng_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
"$QEMU_X64" "$TMP/test_x64" > "$TMP/out_x64.bin" 2> "$TMP/hw_x64.txt"
HW_X64=$(cat "$TMP/hw_x64.txt")
echo "PASS: sysv_x64 qemu-x86_64 W^X ELF64 runtime succeeded (hw_has_rng=$HW_X64)"

echo "=== 4. Cross-Arch Bit-Identity & Python Reference Verification ==="
cmp "$TMP/out_a64.bin" "$TMP/out_x64.bin"
echo "PASS: aapcs64 and sysv_x64 deterministic outputs are 100% bit-identical ($(wc -c < "$TMP/out_a64.bin") bytes)"

python3 - "$TMP/out_a64.bin" <<'PYEOF'
import hashlib
import struct
import sys

def rotl32(v, c):
    return ((v << c) & 0xffffffff) | (v >> (32 - c))

def qround(st, a, b, c, d):
    st[a] = (st[a] + st[b]) & 0xffffffff; st[d] ^= st[a]; st[d] = rotl32(st[d], 16)
    st[c] = (st[c] + st[d]) & 0xffffffff; st[b] ^= st[c]; st[b] = rotl32(st[b], 12)
    st[a] = (st[a] + st[b]) & 0xffffffff; st[d] ^= st[a]; st[d] = rotl32(st[d], 8)
    st[c] = (st[c] + st[d]) & 0xffffffff; st[b] ^= st[c]; st[b] = rotl32(st[b], 7)

def chacha20_block(key, counter, nonce):
    init = [0x61707865, 0x3320646e, 0x79622d32, 0x6b206574]
    init.extend(struct.unpack("<8I", key))
    init.append(counter & 0xffffffff)
    init.extend(struct.unpack("<3I", nonce))
    work = list(init)
    for _ in range(10):
        qround(work, 0, 4, 8, 12)
        qround(work, 1, 5, 9, 13)
        qround(work, 2, 6, 10, 14)
        qround(work, 3, 7, 11, 15)
        qround(work, 0, 5, 10, 15)
        qround(work, 1, 6, 11, 12)
        qround(work, 2, 7, 8, 13)
        qround(work, 3, 4, 9, 14)
    out = [(work[i] + init[i]) & 0xffffffff for i in range(16)]
    return struct.pack("<16I", *out)

class RefCsprng:
    def __init__(self, seed32):
        self.key = bytes(seed32)
        self.nonce = b"\x00" * 12

    def reseed(self, entropy):
        h = hashlib.sha256()
        h.update(b"KYOGRE-CSPRNG-RESEED")
        h.update(self.key)
        h.update(entropy)
        self.key = h.digest()

    def fill(self, n):
        blk0 = chacha20_block(self.key, 0, self.nonce)
        new_key = blk0[:32]
        out = bytearray(blk0[32 : 32 + min(n, 32)])
        rem = n - len(out)
        ctr = 1
        while rem > 0:
            blk = chacha20_block(self.key, ctr, self.nonce)
            ctr += 1
            take = min(rem, 64)
            out.extend(blk[:take])
            rem -= take
        self.key = new_key
        return bytes(out)

    def u64(self):
        return struct.unpack("<Q", self.fill(8))[0]

    def u64_range(self, bound):
        if bound <= 1:
            return 0
        x = self.u64()
        m = x * bound
        lo = m & 0xffffffffffffffff
        if lo < bound:
            t = (-bound & 0xffffffffffffffff) % bound
            while lo < t:
                x = self.u64()
                m = x * bound
                lo = m & 0xffffffffffffffff
        return m >> 64

seed = bytes(range(32))
rng = RefCsprng(seed)
expected = bytearray()

for n in [0, 1, 16, 32, 33, 100, 256]:
    prev_key = rng.key
    out = rng.fill(n)
    assert rng.key != prev_key, f"Key did not change for n={n}"
    expected.extend(out)
    expected.extend(rng.key)

expected.extend(struct.pack("<Q", rng.u64()))

rng.reseed(b"extra-entropy-2026!")
expected.extend(rng.key)
expected.extend(rng.fill(64))

expected.extend(struct.pack("<Q", rng.u64_range(0)))
expected.extend(struct.pack("<Q", rng.u64_range(1)))
for _ in range(16):
    expected.extend(struct.pack("<Q", rng.u64_range(0x9000000000000003)))

stat_bytes = rng.fill(4096)
expected.extend(stat_bytes)

samples = bytes(rng.u64_range(10) for _ in range(1000))
expected.extend(samples)

with open(sys.argv[1], "rb") as f:
    actual = f.read()

if actual != bytes(expected):
    print(f"FAIL: mismatch! actual len={len(actual)}, expected len={len(expected)}")
    for i, (a, b) in enumerate(zip(actual, expected)):
        if a != b:
            print(f"First diff at byte {i}: actual=0x{a:02x}, expected=0x{b:02x}")
            break
    sys.exit(1)

# Statistical sanity on 4096-byte output
ones = sum(bin(b).count("1") for b in stat_bytes)
total_bits = len(stat_bytes) * 8
ratio = ones / total_bits
distinct = len(set(stat_bytes))
assert 0.47 <= ratio <= 0.53, f"Hamming weight out of range: {ones}/{total_bits} ({ratio:.4f})"
assert distinct >= 245, f"Too few distinct byte values: {distinct}/256"

# Uniformity on 1000 x csprng_u64_range(10)
counts = [samples.count(i) for i in range(10)]
assert all(0 <= s < 10 for s in samples)
assert all(50 <= c <= 160 for c in counts), f"Skewed bucket counts: {counts}"

print(f"PASS: Python reference KAT exact match ({len(actual)} bytes)")
print(f"PASS: 4096B stats: Hamming weight={ones}/{total_bits} ({ratio*100:.2f}%), distinct bytes={distinct}/256")
print(f"PASS: 1000x csprng_u64_range(10) buckets={counts}")
PYEOF

echo "ALL TESTS PASSED!"
