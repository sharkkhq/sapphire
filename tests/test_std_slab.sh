#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
QEMU_X64="/usr/local/bin/qemu-x86_64"

TMP="$(mktemp -d /tmp/opencode/test_std_slab.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Core Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/slab.asm" as slab
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

# Verify region text in std/slab.asm is 100% Layer 1 freestanding (zero svc/syscall/sys_trap or sys.* references)
TEXT_REGION=$(sed -n '/^region text/,/^region linux/p' "$ROOT/std/slab.asm")
if printf '%s\n' "$TEXT_REGION" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
    echo "FAIL: std/slab.asm region text must have 0 svc/syscall/sys_trap instructions"
    exit 1
fi
if printf '%s\n' "$TEXT_REGION" | grep -qE '\bsys\.'; then
    echo "FAIL: std/slab.asm region text must not reference sys.* (Layer 1 freestanding)"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64; slab.text is Layer 1 freestanding."

echo "=== 2. Multi-Target Contract Check (Core-Only & Full Linux, with pinned r15/x28 + --no-simd) ==="
cat > "$TMP/check_core.asm" <<'EOF'
pin cpu @ sysv_x64:r15, aapcs64:x28
import "std/atomic.asm" as atom
import "std/slab.asm" as slab

if_arch x86
    bits 64
end
org 0x400000

emit atom.text
emit slab.text
EOF

cat > "$TMP/check_full.asm" <<'EOF'
pin cpu @ sysv_x64:r15, aapcs64:x28
import "std/atomic.asm" as atom
import "std/slab.asm" as slab

if_arch x86
    bits 64
end
org 0x400000

emit atom.text
emit slab.text
emit slab.linux
EOF

for fixture in core full; do
    set +e
    OUT=$("$KY" check --no-simd --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_${fixture}.asm" 2>&1)
    RC=$?
    set -e
    if [ "$RC" -ne 0 ]; then
        printf '%s\n' "$OUT"
        echo "FAIL: kyogre check ($fixture) exited with status $RC"
        exit 1
    fi
    if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
        printf '%s\n' "$OUT"
        echo "FAIL: kyogre check ($fixture) had VIOLATED or UNPROVEN entries"
        exit 1
    fi
    OK_CNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
    if [ "$OK_CNT" -ne 2 ]; then
        printf '%s\n' "$OUT"
        echo "FAIL: kyogre check ($fixture) did not report 0 findings on BOTH sysv_x64 and aapcs64"
        exit 1
    fi
    PROVEN_CNT=$(printf '%s\n' "$OUT" | grep -c '^\[PROVEN' || true)
    echo "PASS: kyogre check ($fixture, pinned r15/x28, --no-simd, sysv_x64+aapcs64) -> $PROVEN_CNT PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."
done

echo "=== 3. Build & Run Dual-Arch Freestanding W^X ELF64 Test Fixture ==="
cat > "$TMP/test_slab.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/atomic.asm" as atom
import "std/slab.asm" as slab
import "std/os/linux_proc.asm" as proc

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit atom.text
emit slab.text
emit slab.linux
emit proc.text

contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

align 4
sys_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, res1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, saved_a @ abi.s4, saved_b @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(wstat: u64), align 16

            // ================================================================
            // A. slab_buf_size validation & overflow checks
            // ================================================================

            // slot_size == 0 -> (0, SLAB_ERR_INVALID)
            a0 = 0
            a1 = 4
            invoke slab.slab_buf_size
            if res ~= 0 then
                a0 = 1
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_INVALID
            if res1 ~= t0 then
                a0 = 2
                invoke fail_code
            end

            // slot_count == 0 -> (0, SLAB_ERR_INVALID)
            a0 = 16
            a1 = 0
            invoke slab.slab_buf_size
            if res ~= 0 then
                a0 = 3
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_INVALID
            if res1 ~= t0 then
                a0 = 4
                invoke fail_code
            end

            // slot_count == 0xFFFFFFFF (SLAB_NONE) -> (0, SLAB_ERR_INVALID)
            a0 = 16
            movi @a1, 0xFFFFFFFF
            invoke slab.slab_buf_size
            if res ~= 0 then
                a0 = 5
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_INVALID
            if res1 ~= t0 then
                a0 = 6
                invoke fail_code
            end

            // stride align_up overflow: slot_size = 0xFFFFFFFFFFFFFFF9, slot_count = 1
            movi @a0, 0xFFFFFFFFFFFFFFF9
            a1 = 1
            invoke slab.slab_buf_size
            if res ~= 0 then
                a0 = 7
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_OVERFLOW
            if res1 ~= t0 then
                a0 = 8
                invoke fail_code
            end

            // 64x64 multiply overflow: slot_size = 0x1000000000000, slot_count = 0x100000
            movi @a0, 0x0001000000000000
            movi @a1, 0x00100000
            invoke slab.slab_buf_size
            if res ~= 0 then
                a0 = 9
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_OVERFLOW
            if res1 ~= t0 then
                a0 = 10
                invoke fail_code
            end

            // slots_bytes + next_bytes overflow: slot_size = 0xFFFFFFFFFFFFFFF8, slot_count = 1
            movi @a0, 0xFFFFFFFFFFFFFFF8
            a1 = 1
            invoke slab.slab_buf_size
            if res ~= 0 then
                a0 = 11
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_OVERFLOW
            if res1 ~= t0 then
                a0 = 12
                invoke fail_code
            end

            // Valid: (slot_size=1, slot_count=4) -> stride=8, slots=32, next=16, total=48
            a0 = 1
            a1 = 4
            invoke slab.slab_buf_size
            if res ~= 48 then
                a0 = 13
                invoke fail_code
            end
            if res1 ~= slab.SLAB_OK then
                a0 = 14
                invoke fail_code
            end

            // Valid: (slot_size=13, slot_count=3) -> stride=16, slots=48, next=align_up(12,8)=16, total=64
            a0 = 13
            a1 = 3
            invoke slab.slab_buf_size
            if res ~= 64 then
                a0 = 15
                invoke fail_code
            end
            if res1 ~= slab.SLAB_OK then
                a0 = 16
                invoke fail_code
            end

            // ================================================================
            // B. slab_init_buf invalid arguments & guard-page rejection
            // ================================================================

            // NULL pool
            a0 = 0
            addr.near @a1, rw_buf
            a2 = 1024
            a3 = 16
            a4 = 4
            a5 = 0
            invoke slab.slab_init_buf
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 17
                invoke fail_code
            end

            // Misaligned buffer (buf + 1)
            addr.near @a0, rw_pool
            addr.near @a1, rw_buf
            a1 += 1
            a2 = 1024
            a3 = 16
            a4 = 4
            a5 = 0
            invoke slab.slab_init_buf
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 18
                invoke fail_code
            end

            // Reject SLAB_FLAG_GUARD_PAGES on slab_init_buf
            addr.near @a0, rw_pool
            addr.near @a1, rw_buf
            a2 = 1024
            a3 = 16
            a4 = 4
            a5 = slab.SLAB_FLAG_GUARD_PAGES
            invoke slab.slab_init_buf
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 19
                invoke fail_code
            end

            // Reject unknown flag bits
            addr.near @a0, rw_pool
            addr.near @a1, rw_buf
            a2 = 1024
            a3 = 16
            a4 = 4
            a5 = 0x10
            invoke slab.slab_init_buf
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 20
                invoke fail_code
            end

            // Buffer too small (need 4*16 + 16 = 80, pass 79)
            addr.near @a0, rw_pool
            addr.near @a1, rw_buf
            a2 = 79
            a3 = 13
            a4 = 4
            a5 = 0
            invoke slab.slab_init_buf
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 21
                invoke fail_code
            end

            // ================================================================
            // C. slab_init_buf, alloc, exhaustion -> OOM, LIFO reuse, ABA gen
            // ================================================================

            // Valid init: slot_size=13 (stride=16), slot_count=4, flags=0
            addr.near @a0, rw_pool
            addr.near @a1, rw_buf
            a2 = 80
            a3 = 13
            a4 = 4
            a5 = 0
            invoke slab.slab_init_buf
            if res ~= slab.SLAB_OK then
                a0 = 22
                invoke fail_code
            end

            // Check capacity == 4, stride == 16, in_use == 0
            addr.near @a0, rw_pool
            invoke slab.slab_capacity
            if res ~= 4 then
                a0 = 23
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke slab.slab_stride
            if res ~= 16 then
                a0 = 24
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke slab.slab_in_use
            if res ~= 0 then
                a0 = 25
                invoke fail_code
            end

            // Alloc all 4 slots: should return base+0, base+16, base+32, base+48
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 26
                invoke fail_code
            end
            p0 = res

            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 27
                invoke fail_code
            end
            p1 = res

            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 28
                invoke fail_code
            end
            p2 = res

            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 29
                invoke fail_code
            end
            p3 = res

            // Verify exact slot addresses & in_use == 4
            addr.near @t0, rw_buf
            if p0 ~= t0 then
                a0 = 30
                invoke fail_code
            end
            t0 += 16
            if p1 ~= t0 then
                a0 = 31
                invoke fail_code
            end
            t0 += 16
            if p2 ~= t0 then
                a0 = 32
                invoke fail_code
            end
            t0 += 16
            if p3 ~= t0 then
                a0 = 33
                invoke fail_code
            end

            addr.near @a0, rw_pool
            invoke slab.slab_in_use
            if res ~= 4 then
                a0 = 34
                invoke fail_code
            end

            // Verify free_head == (4 << 32) | 0xFFFFFFFF after 4 allocs
            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            movi @t0, 0x00000004FFFFFFFF
            if res ~= t0 then
                a0 = 35
                invoke fail_code
            end

            // 5th alloc -> SLAB_ERR_OOM, in_use remains 4, free_head unchanged
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res ~= 0 then
                a0 = 36
                invoke fail_code
            end
            movi @t0, slab.SLAB_ERR_OOM
            if res1 ~= t0 then
                a0 = 37
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke slab.slab_in_use
            if res ~= 4 then
                a0 = 38
                invoke fail_code
            end

            // LIFO reuse: free p2 (idx 2), then p0 (idx 0) -> gen becomes 6, head == 0
            addr.near @a0, rw_pool
            a1 = p2
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 39
                invoke fail_code
            end
            addr.near @a0, rw_pool
            a1 = p0
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 40
                invoke fail_code
            end

            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            movi @t0, 0x0000000600000000
            if res ~= t0 then
                a0 = 41
                invoke fail_code
            end

            // Next alloc must return p0 (LIFO), gen -> 7, head -> 2
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 42
                invoke fail_code
            end
            if res ~= p0 then
                a0 = 43
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            movi @t0, 0x0000000700000002
            if res ~= t0 then
                a0 = 44
                invoke fail_code
            end

            // Next alloc must return p2, gen -> 8, head -> SLAB_NONE
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 45
                invoke fail_code
            end
            if res ~= p2 then
                a0 = 46
                invoke fail_code
            end

            // ================================================================
            // D. ABA generation 0xFFFFFFFF -> 0 wrap test preserving low word
            // ================================================================

            // Free p1 (idx 1) so head_idx == 1, next_table[1] == SLAB_NONE
            addr.near @a0, rw_pool
            a1 = p1
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 47
                invoke fail_code
            end

            // Force free_head = (0xFFFFFFFF << 32) | 1
            addr.near @a0, rw_pool
            movi @a1, 0xFFFFFFFF00000001
            invoke atom.atomic_store_rel_u64

            // Alloc must return p1 and wrap gen to 0 with head_idx == 0xFFFFFFFF
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 48
                invoke fail_code
            end
            if res ~= p1 then
                a0 = 49
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            movi @t0, 0x00000000FFFFFFFF
            if res ~= t0 then
                a0 = 50
                invoke fail_code
            end

            // Force free_head = (0xFFFFFFFF << 32) | 0xFFFFFFFF, then free p1 (idx 1)
            // Must wrap gen to 0 and set low-word head_idx == 1
            addr.near @a0, rw_pool
            movi @a1, 0xFFFFFFFFFFFFFFFF
            invoke atom.atomic_store_rel_u64

            addr.near @a0, rw_pool
            a1 = p1
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 51
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            if res ~= 1 then
                a0 = 52
                invoke fail_code
            end

            // ================================================================
            // E. SLAB_FLAG_ZERO_ALLOC scrubbing dirty freed slots & bad_ptr
            // ================================================================

            // Init with slot_size=24 (stride=24), slot_count=2, SLAB_FLAG_ZERO_ALLOC
            addr.near @a0, rw_pool
            addr.near @a1, rw_buf
            a2 = 1024
            a3 = 24
            a4 = 2
            a5 = slab.SLAB_FLAG_ZERO_ALLOC
            invoke slab.slab_init_buf
            if res ~= slab.SLAB_OK then
                a0 = 53
                invoke fail_code
            end

            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 54
                invoke fail_code
            end
            p0 = res

            // Dirty all 24 bytes
            movi @t0, 0xDEADBEEFCAFEBABE
            mem64[p0 + 0]  = t0
            mem64[p0 + 8]  = t0
            mem64[p0 + 16] = t0

            // Free p0
            addr.near @a0, rw_pool
            a1 = p0
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 55
                invoke fail_code
            end

            // Re-alloc must return p0 scrubbed to all zeros
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 56
                invoke fail_code
            end
            if res ~= p0 then
                a0 = 57
                invoke fail_code
            end
            t0 = mem64[p0 + 0]
            t1 = mem64[p0 + 8]
            t0 |= t1
            t1 = mem64[p0 + 16]
            t0 |= t1
            if t0 ~= 0 then
                a0 = 58
                invoke fail_code
            end

            // Save in_use and free_head before bad slab_free calls
            addr.near @a0, rw_pool
            invoke slab.slab_in_use
            saved_a = res
            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            saved_b = res

            // NULL pool -> SLAB_ERR_INVALID
            a0 = 0
            a1 = p0
            invoke slab.slab_free
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 59
                invoke fail_code
            end

            // Below base (base - 1) -> SLAB_ERR_BAD_PTR
            addr.near @a0, rw_pool
            a1 = p0
            a1 -= 1
            invoke slab.slab_free
            movi @t0, slab.SLAB_ERR_BAD_PTR
            if res ~= t0 then
                a0 = 60
                invoke fail_code
            end

            // At endp (base + 48) -> SLAB_ERR_BAD_PTR
            addr.near @a0, rw_pool
            a1 = p0
            a1 += 48
            invoke slab.slab_free
            movi @t0, slab.SLAB_ERR_BAD_PTR
            if res ~= t0 then
                a0 = 61
                invoke fail_code
            end

            // Misaligned inside slot (base + 1) -> SLAB_ERR_BAD_PTR
            addr.near @a0, rw_pool
            a1 = p0
            a1 += 1
            invoke slab.slab_free
            movi @t0, slab.SLAB_ERR_BAD_PTR
            if res ~= t0 then
                a0 = 62
                invoke fail_code
            end

            // 8-byte aligned but NOT 24-byte stride aligned (base + 8) -> SLAB_ERR_BAD_PTR
            addr.near @a0, rw_pool
            a1 = p0
            a1 += 8
            invoke slab.slab_free
            movi @t0, slab.SLAB_ERR_BAD_PTR
            if res ~= t0 then
                a0 = 63
                invoke fail_code
            end

            // Verify in_use and free_head were NOT mutated by any bad free
            addr.near @a0, rw_pool
            invoke slab.slab_in_use
            if res ~= saved_a then
                a0 = 64
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke atom.atomic_load_acq_u64
            if res ~= saved_b then
                a0 = 65
                invoke fail_code
            end

            // slab_destroy_mmap on buffer-backed pool must fail with SLAB_ERR_INVALID
            addr.near @a0, rw_pool
            invoke slab.slab_destroy_mmap
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 66
                invoke fail_code
            end

            // ================================================================
            // F. slab_init_mmap + slab_destroy_mmap (unguarded & guarded)
            // ================================================================

            // Invalid page_size (2048 < 4096) -> SLAB_ERR_INVALID
            addr.near @a0, rw_pool
            a1 = 32
            a2 = 16
            a3 = 0
            movi @a4, 2048
            invoke slab.slab_init_mmap
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 67
                invoke fail_code
            end

            // Invalid page_size (6000 non-pow2) -> SLAB_ERR_INVALID
            addr.near @a0, rw_pool
            a1 = 32
            a2 = 16
            a3 = 0
            movi @a4, 6000
            invoke slab.slab_init_mmap
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 68
                invoke fail_code
            end

            // Unguarded mmap pool: slot_size=32, slot_count=16, flags=0, page_size=0 (4096)
            addr.near @a0, rw_pool
            a1 = 32
            a2 = 16
            a3 = 0
            a4 = 0
            invoke slab.slab_init_mmap
            if res ~= slab.SLAB_OK then
                a0 = 69
                invoke fail_code
            end

            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 70
                invoke fail_code
            end
            p0 = res
            movi @t0, 0x1122334455667788
            mem64[p0] = t0
            t1 = mem64[p0]
            if t1 ~= t0 then
                a0 = 71
                invoke fail_code
            end

            addr.near @a0, rw_pool
            a1 = p0
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 72
                invoke fail_code
            end

            addr.near @a0, rw_pool
            invoke slab.slab_destroy_mmap
            if res ~= slab.SLAB_OK then
                a0 = 73
                invoke fail_code
            end

            // Header must be zeroed after destroy; second destroy -> SLAB_ERR_INVALID
            addr.near @p0, rw_pool
            t0 = mem64[p0 + slab.SlabPool.map_base]
            t1 = mem64[p0 + slab.SlabPool.map_len]
            t0 |= t1
            t1 = mem64[p0 + slab.SlabPool.base]
            t0 |= t1
            if t0 ~= 0 then
                a0 = 74
                invoke fail_code
            end
            addr.near @a0, rw_pool
            invoke slab.slab_destroy_mmap
            movi @t0, slab.SLAB_ERR_INVALID
            if res ~= t0 then
                a0 = 75
                invoke fail_code
            end

            // Guarded mmap pool with non-page-multiple slot footprint:
            // slot_size=24, slot_count=100 -> 2400 + 400 = 2800B -> data_len=4096, map_len=12288
            addr.near @a0, rw_pool
            a1 = 24
            a2 = 100
            a3 = slab.SLAB_FLAG_GUARD_PAGES | slab.SLAB_FLAG_ZERO_ALLOC
            a4 = 0
            invoke slab.slab_init_mmap
            if res ~= slab.SLAB_OK then
                a0 = 76
                invoke fail_code
            end

            // Verify guard page geometry
            addr.near @p0, rw_pool
            p1 = mem64[p0 + slab.SlabPool.map_base]
            p2 = mem64[p0 + slab.SlabPool.map_len]
            p3 = mem64[p0 + slab.SlabPool.page_size]
            movi @t0, 4096
            if p3 ~= t0 then
                a0 = 77
                invoke fail_code
            end
            movi @t0, 12288
            if p2 ~= t0 then
                a0 = 78
                invoke fail_code
            end
            t0 = mem64[p0 + slab.SlabPool.base]
            t1 = p1
            t1 += p3
            if t0 ~= t1 then
                a0 = 79
                invoke fail_code
            end

            // Alloc, dirty, free, re-alloc (verify zeroed), free
            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 80
                invoke fail_code
            end
            saved_a = res
            movi @t0, 0xCAFEBABEDEADBEEF
            mem64[saved_a + 0] = t0
            mem64[saved_a + 8] = t0
            mem64[saved_a + 16] = t0

            addr.near @a0, rw_pool
            a1 = saved_a
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 81
                invoke fail_code
            end

            addr.near @a0, rw_pool
            invoke slab.slab_alloc
            if res1 ~= slab.SLAB_OK then
                a0 = 82
                invoke fail_code
            end
            if res ~= saved_a then
                a0 = 83
                invoke fail_code
            end
            t0 = mem64[saved_a + 0]
            t1 = mem64[saved_a + 8]
            t0 |= t1
            t1 = mem64[saved_a + 16]
            t0 |= t1
            if t0 ~= 0 then
                a0 = 84
                invoke fail_code
            end

            addr.near @a0, rw_pool
            a1 = saved_a
            invoke slab.slab_free
            if res ~= slab.SLAB_OK then
                a0 = 85
                invoke fail_code
            end

            // ================================================================
            // G. Forked child SIGSEGV guard-page proof (leading & trailing)
            // ================================================================

            // Child 1: read pool.base - 1 (leading PROT_NONE guard page) -> SIGSEGV (11)
            invoke proc.fork_proc
            if res <s 0 then
                a0 = 86
                invoke fail_code
            end
            if res == 0 then
                addr.near @p0, rw_pool
                t0 = mem64[p0 + slab.SlabPool.base]
                t0 -= 1
                t1 = mem8[t0]
                // Should never reach here
                a0 = 99
                invoke sys_exit
            end
            saved_a = res
            t0 = 0
            mem64[stack + frame.wstat] = t0
            a0 = saved_a
            addr_stack @a1, frame.wstat
            a2 = 0
            a3 = 0
            invoke proc.wait4
            if res ~= saved_a then
                a0 = 87
                invoke fail_code
            end
            t0:32 = mem32[stack + frame.wstat]
            t0 &= 0x7F
            if t0 ~= 11 then
                a0 = 88
                invoke fail_code
            end

            // Child 2: read pool.map_base + pool.map_len - pool.page_size (trailing PROT_NONE guard page) -> SIGSEGV (11)
            invoke proc.fork_proc
            if res <s 0 then
                a0 = 89
                invoke fail_code
            end
            if res == 0 then
                addr.near @p0, rw_pool
                t0 = mem64[p0 + slab.SlabPool.map_base]
                t1 = mem64[p0 + slab.SlabPool.map_len]
                t0 += t1
                t1 = mem64[p0 + slab.SlabPool.page_size]
                t0 -= t1
                t1 = mem8[t0]
                // Should never reach here
                a0 = 99
                invoke sys_exit
            end
            saved_a = res
            t0 = 0
            mem64[stack + frame.wstat] = t0
            a0 = saved_a
            addr_stack @a1, frame.wstat
            a2 = 0
            a3 = 0
            invoke proc.wait4
            if res ~= saved_a then
                a0 = 90
                invoke fail_code
            end
            t0:32 = mem32[stack + frame.wstat]
            t0 &= 0x7F
            if t0 ~= 11 then
                a0 = 91
                invoke fail_code
            end

            // Destroy guarded mmap pool
            addr.near @a0, rw_pool
            invoke slab.slab_destroy_mmap
            if res ~= slab.SLAB_OK then
                a0 = 92
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

align 0x1000
text_end:
rw_start:
align 8
rw_pool: fill 80, 0
align 8
rw_buf:  fill 1024, 0
file_end:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_slab.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_slab.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 4. Execute Natively (aapcs64) ==="
    (ulimit -c 0; "$TMP/test_a64")
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."
    if command -v "$QEMU_X64" >/dev/null 2>&1; then
        echo "=== 5. Execute via $QEMU_X64 (sysv_x64) ==="
        (ulimit -c 0; cd "$TMP" && "$QEMU_X64" "$TMP/test_x64")
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
elif [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 4. Execute Natively (sysv_x64) ==="
    (ulimit -c 0; "$TMP/test_x64")
    echo "PASS: Native sysv_x64 execution succeeded (exit 0)."
    if command -v qemu-aarch64 >/dev/null 2>&1; then
        echo "=== 5. Execute via qemu-aarch64 (aapcs64) ==="
        (ulimit -c 0; cd "$TMP" && qemu-aarch64 "$TMP/test_a64")
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    fi
else
    echo "FAIL: unsupported host arch $HOST_ARCH"; exit 1
fi

echo "=== ALL STD/SLAB TESTS PASSED ==="
