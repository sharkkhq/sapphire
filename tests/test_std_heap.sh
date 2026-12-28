#!/usr/bin/env bash
# tests/test_std_heap.sh — Dual-Arch (aapcs64 + sysv_x64) Freestanding Heap Test Suite
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d /tmp/opencode/test_std_heap.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_heap.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte & Layer 1 Freestanding Check (aapcs64 + sysv_x64) ==="
if grep -qE '^\s*(import|include)\b' std/ds/heap.hydro; then
    echo "FAIL: std/ds/heap.hydro must be Layer 1 freestanding (no import/include)"
    exit 1
fi
if grep -qE '^\s*region\s+(data|bss)\b' std/ds/heap.hydro; then
    echo "FAIL: std/ds/heap.hydro must have zero mutable globals (no data/bss regions)"
    exit 1
fi
if ! grep -qE '^module_version 1, 0, 0$' std/ds/heap.hydro; then
    echo "FAIL: std/ds/heap.hydro must declare module_version 1, 0, 0"
    exit 1
fi

"${HYDRO:-./hydro}" compile --reproducible std/ds/heap.hydro -o "$TMP/heap.asm"
HYDRO_CNT=$(grep -c '^[[:space:]]*// hydro: function ' "$TMP/heap.asm")
if [ "$HYDRO_CNT" -ne 28 ]; then
    echo "FAIL: expected 28 public hydro signatures (got $HYDRO_CNT)"
    exit 1
fi

cat > "$TMP/import_only.asm" <<'EOF'
import "std/ds/heap.hydro" as heap
EOF

for tgt in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    SZ=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$SZ" -ne 0 ]; then
        echo "FAIL: import-only emitted $SZ bytes on $tgt (expected 0)"
        exit 1
    fi
    echo "PASS: import-only emits 0 bytes on $tgt"
done
echo "PASS: Layer 1 freestanding check passed (28 hydro signatures, 0 OS deps, 0 globals)"

echo "=== 2. 6-ABI Pin-Safe Static Contract, Lint & Format Verification ==="
CHECK_OUT=$("$SAPPHIRE" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --check-unemitted --std-pin --pin-safe --lint --fmt std/ds/heap.hydro)
printf '%s\n' "$CHECK_OUT"

for tgt in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
    summary=$(printf '%s\n' "$CHECK_OUT" | awk -v t="# target: $tgt" '
        $0 == t { in_t = 1; next }
        /^# target: / { in_t = 0 }
        in_t && /^# check summary:/ { print }
    ')
    if [ -z "$summary" ]; then
        echo "FAIL: missing check summary for $tgt"
        exit 1
    fi
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: 37 proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $tgt: $summary"
        exit 1
    fi
done
echo "PASS: 37/37 PROVEN on all 6 ABIs (0 violated, 0 unproven, 0 findings)"

echo "=== 3. Freestanding W^X ELF64 Runtime Verification (aapcs64 + sysv_x64) ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/ds/heap.hydro" as heap

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit heap.text
emit heap.indexed

contract exit_code
    inputs    abi.arg0
    clobbers  abi.syscall_clobbers
    noreturn
end

align 16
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

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(item: heap.HeapItem, okey: u64, oid: u32), align 16
            addr @p0, min_items
            addr @p4, min_heap
            addr @p1, idx_entries
            addr @p2, idx_pmap
            addr @p3, idx_heap

            // ----------------------------------------------------------------
            // Test 1: MinHeap init, len, is_empty, push, peek, pop
            // ----------------------------------------------------------------
            a0 := p4
            a1 := p0
            a2 = 8
            invoke heap.init
            a0 := p4
            invoke heap.len
            if r0 ~= 0 then
                a0 = 1
                invoke exit_code
            end
            a0 := p4
            invoke heap.is_empty
            if r0 ~= 1 then
                a0 = 2
                invoke exit_code
            end

            a0 := p4
            a1 = 5
            a2 = 50
            invoke heap.push
            if r0 ~= 1 then
                a0 = 3
                invoke exit_code
            end
            a0 := p4
            a1 = 3
            a2 = 30
            invoke heap.push
            if r0 ~= 1 then
                a0 = 4
                invoke exit_code
            end
            a0 := p4
            a1 = 8
            a2 = 80
            invoke heap.push
            if r0 ~= 1 then
                a0 = 5
                invoke exit_code
            end
            a0 := p4
            a1 = 1
            a2 = 10
            invoke heap.push
            if r0 ~= 1 then
                a0 = 6
                invoke exit_code
            end
            a0 := p4
            a1 = 4
            a2 = 40
            invoke heap.push
            if r0 ~= 1 then
                a0 = 7
                invoke exit_code
            end

            a0 := p4
            invoke heap.len
            if r0 ~= 5 then
                a0 = 8
                invoke exit_code
            end
            a0 := p4
            invoke heap.is_empty
            if r0 ~= 0 then
                a0 = 9
                invoke exit_code
            end

            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.peek
            if r0 ~= 1 then
                a0 = 10
                invoke exit_code
            end
            addr_stack @t0, frame.item
            t1 = mem64[t0 + heap.HeapItem.key]
            if t1 ~= 1 then
                a0 = 11
                invoke exit_code
            end
            t1 = mem64[t0 + heap.HeapItem.value]
            if t1 ~= 10 then
                a0 = 12
                invoke exit_code
            end

            // Pop 5: (1,10), (3,30), (4,40), (5,50), (8,80)
            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.pop
            if r0 ~= 1 then
                a0 = 13
                invoke exit_code
            end
            addr_stack @t0, frame.item
            t1 = mem64[t0 + heap.HeapItem.key]
            if t1 ~= 1 then
                a0 = 14
                invoke exit_code
            end
            t1 = mem64[t0 + heap.HeapItem.value]
            if t1 ~= 10 then
                a0 = 15
                invoke exit_code
            end

            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.pop
            if r0 ~= 1 then
                a0 = 16
                invoke exit_code
            end
            addr_stack @t0, frame.item
            t1 = mem64[t0 + heap.HeapItem.key]
            if t1 ~= 3 then
                a0 = 17
                invoke exit_code
            end
            t1 = mem64[t0 + heap.HeapItem.value]
            if t1 ~= 30 then
                a0 = 18
                invoke exit_code
            end

            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.pop
            if r0 ~= 1 then
                a0 = 19
                invoke exit_code
            end
            addr_stack @t0, frame.item
            t1 = mem64[t0 + heap.HeapItem.key]
            if t1 ~= 4 then
                a0 = 20
                invoke exit_code
            end
            t1 = mem64[t0 + heap.HeapItem.value]
            if t1 ~= 40 then
                a0 = 21
                invoke exit_code
            end

            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.pop
            if r0 ~= 1 then
                a0 = 22
                invoke exit_code
            end
            addr_stack @t0, frame.item
            t1 = mem64[t0 + heap.HeapItem.key]
            if t1 ~= 5 then
                a0 = 23
                invoke exit_code
            end
            t1 = mem64[t0 + heap.HeapItem.value]
            if t1 ~= 50 then
                a0 = 24
                invoke exit_code
            end

            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.pop
            if r0 ~= 1 then
                a0 = 25
                invoke exit_code
            end
            addr_stack @t0, frame.item
            t1 = mem64[t0 + heap.HeapItem.key]
            if t1 ~= 8 then
                a0 = 26
                invoke exit_code
            end
            t1 = mem64[t0 + heap.HeapItem.value]
            if t1 ~= 80 then
                a0 = 27
                invoke exit_code
            end

            a0 := p4
            invoke heap.len
            if r0 ~= 0 then
                a0 = 28
                invoke exit_code
            end
            a0 := p4
            addr_stack @a1, frame.item
            invoke heap.pop
            if r0 ~= 0 then
                a0 = 29
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 2: IndexedHeap push, peek, decrease_key, indexed_increase_key
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 30
                invoke exit_code
            end

            a0 := p3
            a1 = 10
            a2 = 1
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 31
                invoke exit_code
            end
            a0 := p3
            a1 = 20
            a2 = 2
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 32
                invoke exit_code
            end
            a0 := p3
            a1 = 5
            a2 = 3
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 33
                invoke exit_code
            end
            a0 := p3
            a1 = 30
            a2 = 4
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 34
                invoke exit_code
            end
            a0 := p3
            a1 = 15
            a2 = 5
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 35
                invoke exit_code
            end
            a0 := p3
            a1 = 25
            a2 = 6
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 36
                invoke exit_code
            end
            a0 := p3
            a1 = 7
            a2 = 7
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 37
                invoke exit_code
            end
            a0 := p3
            a1 = 40
            a2 = 8
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 38
                invoke exit_code
            end

            a0 := p3
            invoke heap.indexed_len
            if r0 ~= 8 then
                a0 = 39
                invoke exit_code
            end

            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_peek
            if r0 ~= 1 then
                a0 = 40
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 5 then
                a0 = 41
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 3 then
                a0 = 42
                invoke exit_code
            end

            // decrease_key: id=8 (key 40) -> 2, sifts to root
            a0 := p3
            a1 = 8
            a2 = 2
            invoke heap.decrease_key
            if r0 ~= 1 then
                a0 = 43
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_peek
            if r0 ~= 1 then
                a0 = 44
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 2 then
                a0 = 45
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 8 then
                a0 = 46
                invoke exit_code
            end

            // decrease_key rejects increase, out-of-bounds id, missing id
            a0 := p3
            a1 = 4
            a2 = 99
            invoke heap.decrease_key
            if r0 ~= 0 then
                a0 = 47
                invoke exit_code
            end
            a0 := p3
            a1 = 99
            a2 = 1
            invoke heap.decrease_key
            if r0 ~= 0 then
                a0 = 48
                invoke exit_code
            end
            a0 := p3
            a1 = 0
            a2 = 1
            invoke heap.decrease_key
            if r0 ~= 0 then
                a0 = 49
                invoke exit_code
            end

            // indexed_increase_key rejects decrease on id=8 (2 -> 1)
            a0 := p3
            a1 = 8
            a2 = 1
            invoke heap.indexed_increase_key
            if r0 ~= 0 then
                a0 = 50
                invoke exit_code
            end
            // equal key is allowed
            a0 := p3
            a1 = 8
            a2 = 2
            invoke heap.indexed_increase_key
            if r0 ~= 1 then
                a0 = 51
                invoke exit_code
            end
            // increase interior id=3 (key 5 -> 50) sifts down
            a0 := p3
            a1 = 3
            a2 = 50
            invoke heap.indexed_increase_key
            if r0 ~= 1 then
                a0 = 52
                invoke exit_code
            end
            // decreasing id=3 now (50 -> 45) is rejected
            a0 := p3
            a1 = 3
            a2 = 45
            invoke heap.indexed_increase_key
            if r0 ~= 0 then
                a0 = 53
                invoke exit_code
            end
            // out-of-bounds id and missing id
            a0 := p3
            a1 = 99
            a2 = 1
            invoke heap.indexed_increase_key
            if r0 ~= 0 then
                a0 = 54
                invoke exit_code
            end
            a0 := p3
            a1 = 0
            a2 = 1
            invoke heap.indexed_increase_key
            if r0 ~= 0 then
                a0 = 55
                invoke exit_code
            end
            // equal key on another id
            a0 := p3
            a1 = 2
            a2 = 20
            invoke heap.indexed_increase_key
            if r0 ~= 1 then
                a0 = 56
                invoke exit_code
            end
            // root must still be id=8 key=2
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_peek
            if r0 ~= 1 then
                a0 = 57
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 2 then
                a0 = 58
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 8 then
                a0 = 59
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 3a: indexed_remove root
            // Push (10,1), (20,2), (5,3), (30,4) -> root (5,3)
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 60
                invoke exit_code
            end
            a0 := p3
            a1 = 10
            a2 = 1
            invoke heap.indexed_push
            a0 := p3
            a1 = 20
            a2 = 2
            invoke heap.indexed_push
            a0 := p3
            a1 = 5
            a2 = 3
            invoke heap.indexed_push
            a0 := p3
            a1 = 30
            a2 = 4
            invoke heap.indexed_push

            a0 := p3
            a1 = 3
            invoke heap.indexed_remove
            if r1 ~= 1 then
                a0 = 61
                invoke exit_code
            end
            if r0 ~= 5 then
                a0 = 62
                invoke exit_code
            end
            // removing id=3 again fails: (0, false)
            a0 := p3
            a1 = 3
            invoke heap.indexed_remove
            if r1 ~= 0 then
                a0 = 63
                invoke exit_code
            end
            if r0 ~= 0 then
                a0 = 64
                invoke exit_code
            end
            // remaining pop order: (10,1), (20,2), (30,4)
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 65
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 10 then
                a0 = 66
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 1 then
                a0 = 67
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 68
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 20 then
                a0 = 69
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 2 then
                a0 = 70
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 71
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 30 then
                a0 = 72
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 4 then
                a0 = 73
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 0 then
                a0 = 74
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 3b: indexed_remove interior with sift-up
            // Push keys [1,100,5,110,120,10,6] with ids 1..7 ->
            // array [1,100,5,110,120,10,6]
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 75
                invoke exit_code
            end
            a0 := p3
            a1 = 1
            a2 = 1
            invoke heap.indexed_push
            a0 := p3
            a1 = 100
            a2 = 2
            invoke heap.indexed_push
            a0 := p3
            a1 = 5
            a2 = 3
            invoke heap.indexed_push
            a0 := p3
            a1 = 110
            a2 = 4
            invoke heap.indexed_push
            a0 := p3
            a1 = 120
            a2 = 5
            invoke heap.indexed_push
            a0 := p3
            a1 = 10
            a2 = 6
            invoke heap.indexed_push
            a0 := p3
            a1 = 6
            a2 = 7
            invoke heap.indexed_push

            // Remove id=5 at index 4 (key 120); last id=7 (key 6) sifts up to index 1
            a0 := p3
            a1 = 5
            invoke heap.indexed_remove
            if r1 ~= 1 then
                a0 = 76
                invoke exit_code
            end
            if r0 ~= 120 then
                a0 = 77
                invoke exit_code
            end
            // pos_map[id=7] == 1, pos_map[id=2] == 4, pos_map[id=5] == NONE
            t0 = mem32[p2 + 28]
            if t0 ~= 1 then
                a0 = 78
                invoke exit_code
            end
            t0 = mem32[p2 + 8]
            if t0 ~= 4 then
                a0 = 79
                invoke exit_code
            end
            t0 = mem32[p2 + 20]
            movi @t1, 0xFFFFFFFF
            if t0 ~= t1 then
                a0 = 80
                invoke exit_code
            end
            // remaining sorted pop order: (1,1),(5,3),(6,7),(10,6),(100,2),(110,4)
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 81
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 1 then
                a0 = 82
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 1 then
                a0 = 83
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 84
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 5 then
                a0 = 85
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 3 then
                a0 = 86
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 87
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 6 then
                a0 = 88
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 7 then
                a0 = 89
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 90
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 10 then
                a0 = 91
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 6 then
                a0 = 92
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 93
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 100 then
                a0 = 94
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 2 then
                a0 = 95
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 96
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 110 then
                a0 = 97
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 4 then
                a0 = 98
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 3c: indexed_remove interior with sift-down
            // Push keys [1,2,3,4,5,6] ids 1..6 -> array [1,2,3,4,5,6]
            // Remove id=2 at index 1: last id=6 (key 6) sifts down to index 3
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 99
                invoke exit_code
            end
            a0 := p3
            a1 = 1
            a2 = 1
            invoke heap.indexed_push
            a0 := p3
            a1 = 2
            a2 = 2
            invoke heap.indexed_push
            a0 := p3
            a1 = 3
            a2 = 3
            invoke heap.indexed_push
            a0 := p3
            a1 = 4
            a2 = 4
            invoke heap.indexed_push
            a0 := p3
            a1 = 5
            a2 = 5
            invoke heap.indexed_push
            a0 := p3
            a1 = 6
            a2 = 6
            invoke heap.indexed_push

            a0 := p3
            a1 = 2
            invoke heap.indexed_remove
            if r1 ~= 1 then
                a0 = 100
                invoke exit_code
            end
            if r0 ~= 2 then
                a0 = 101
                invoke exit_code
            end
            // pos_map[id=6] == 3, pos_map[id=4] == 1
            t0 = mem32[p2 + 24]
            if t0 ~= 3 then
                a0 = 102
                invoke exit_code
            end
            t0 = mem32[p2 + 16]
            if t0 ~= 1 then
                a0 = 103
                invoke exit_code
            end
            // pop order: (1,1),(3,3),(4,4),(5,5),(6,6)
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 104
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 1 then
                a0 = 105
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 1 then
                a0 = 106
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 107
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 3 then
                a0 = 108
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 3 then
                a0 = 109
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 110
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 4 then
                a0 = 111
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 4 then
                a0 = 112
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 113
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 5 then
                a0 = 114
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 5 then
                a0 = 115
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 116
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 6 then
                a0 = 117
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 6 then
                a0 = 118
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 3d: indexed_remove tail; missing / out-of-bounds / no pos_map
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 119
                invoke exit_code
            end
            a0 := p3
            a1 = 1
            a2 = 1
            invoke heap.indexed_push
            a0 := p3
            a1 = 2
            a2 = 2
            invoke heap.indexed_push
            a0 := p3
            a1 = 3
            a2 = 3
            invoke heap.indexed_push

            a0 := p3
            a1 = 3
            invoke heap.indexed_remove
            if r1 ~= 1 then
                a0 = 120
                invoke exit_code
            end
            if r0 ~= 3 then
                a0 = 121
                invoke exit_code
            end
            a0 := p3
            invoke heap.indexed_len
            if r0 ~= 2 then
                a0 = 122
                invoke exit_code
            end
            t0 = mem32[p2 + 12]
            movi @t1, 0xFFFFFFFF
            if t0 ~= t1 then
                a0 = 123
                invoke exit_code
            end
            // tail id now missing
            a0 := p3
            a1 = 3
            invoke heap.indexed_remove
            if r1 ~= 0 then
                a0 = 124
                invoke exit_code
            end
            if r0 ~= 0 then
                a0 = 125
                invoke exit_code
            end
            // out-of-bounds id (>= pos_cap=16)
            a0 := p3
            a1 = 99
            invoke heap.indexed_remove
            if r1 ~= 0 then
                a0 = 126
                invoke exit_code
            end
            if r0 ~= 0 then
                a0 = 127
                invoke exit_code
            end
            // missing id 0 (pos_map[0] == NONE)
            a0 := p3
            a1 = 0
            invoke heap.indexed_remove
            if r1 ~= 0 then
                a0 = 128
                invoke exit_code
            end
            if r0 ~= 0 then
                a0 = 129
                invoke exit_code
            end
            // remaining pop order: (1,1),(2,2)
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 130
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 1 then
                a0 = 131
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 1 then
                a0 = 132
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 133
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 2 then
                a0 = 134
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 2 then
                a0 = 135
                invoke exit_code
            end

            // remove/increase without pos_map fail
            a0 := p3
            a1 := p1
            a2 = 16
            a3 = 0
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 136
                invoke exit_code
            end
            a0 := p3
            a1 = 1
            a2 = 1
            invoke heap.indexed_push
            if r0 ~= 1 then
                a0 = 137
                invoke exit_code
            end
            a0 := p3
            a1 = 1
            invoke heap.indexed_remove
            if r1 ~= 0 then
                a0 = 138
                invoke exit_code
            end
            if r0 ~= 0 then
                a0 = 139
                invoke exit_code
            end
            a0 := p3
            a1 = 1
            a2 = 2
            invoke heap.indexed_increase_key
            if r0 ~= 0 then
                a0 = 140
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 4: indexed_heapify unsorted -> exact sorted pop + pos_map
            // entries: (50,1),(20,2),(80,3),(10,4),(60,5),(30,6),(40,7)
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 141
                invoke exit_code
            end
            t0 = 50
            mem64[p1 + 0] = t0
            t0 = 1
            mem32[p1 + 8] = t0:32
            t0 = 20
            mem64[p1 + 16] = t0
            t0 = 2
            mem32[p1 + 24] = t0:32
            t0 = 80
            mem64[p1 + 32] = t0
            t0 = 3
            mem32[p1 + 40] = t0:32
            t0 = 10
            mem64[p1 + 48] = t0
            t0 = 4
            mem32[p1 + 56] = t0:32
            t0 = 60
            mem64[p1 + 64] = t0
            t0 = 5
            mem32[p1 + 72] = t0:32
            t0 = 30
            mem64[p1 + 80] = t0
            t0 = 6
            mem32[p1 + 88] = t0:32
            t0 = 40
            mem64[p1 + 96] = t0
            t0 = 7
            mem32[p1 + 104] = t0:32
            t0 = 7
            mem32[p3 + heap.IndexedHeap.len] = t0:32

            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 1 then
                a0 = 142
                invoke exit_code
            end

            // verify pos_map[entries[i].id] == i for every slot
            a2 = 0
            while a2 <u 7 do
                t0 = a2
                t0 <<= 4
                t0 += p1
                t0 = mem32[t0 + heap.HeapEntry.id]
                t1 = t0
                t1 <<= 2
                t1 += p2
                t1 = mem32[t1]
                if t1 ~= a2 then
                    a0 = 143
                    invoke exit_code
                end
                a2 += 1
            end

            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_peek
            if r0 ~= 1 then
                a0 = 144
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 10 then
                a0 = 145
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 4 then
                a0 = 146
                invoke exit_code
            end

            // exact sorted pop order: (10,4),(20,2),(30,6),(40,7),(50,1),(60,5),(80,3)
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 147
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 10 then
                a0 = 148
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 4 then
                a0 = 149
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 150
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 20 then
                a0 = 151
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 2 then
                a0 = 152
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 153
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 30 then
                a0 = 154
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 6 then
                a0 = 155
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 156
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 40 then
                a0 = 157
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 7 then
                a0 = 158
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 159
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 50 then
                a0 = 160
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 1 then
                a0 = 161
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 162
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 60 then
                a0 = 163
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 5 then
                a0 = 164
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 165
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 80 then
                a0 = 166
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 3 then
                a0 = 167
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 5: indexed_heapify rejection: duplicate id, id >= pos_cap,
            //         pos_cap == 0, len > cap, null h, null entries
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 168
                invoke exit_code
            end
            t0 = 10
            mem64[p1 + 0] = t0
            t0 = 1
            mem32[p1 + 8] = t0:32
            t0 = 20
            mem64[p1 + 16] = t0
            t0 = 2
            mem32[p1 + 24] = t0:32
            t0 = 30
            mem64[p1 + 32] = t0
            t0 = 1
            mem32[p1 + 40] = t0:32
            t0 = 3
            mem32[p3 + heap.IndexedHeap.len] = t0:32
            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 0 then
                a0 = 169
                invoke exit_code
            end

            // id == pos_cap (16) out of range
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 170
                invoke exit_code
            end
            t0 = 10
            mem64[p1 + 0] = t0
            t0 = 1
            mem32[p1 + 8] = t0:32
            t0 = 20
            mem64[p1 + 16] = t0
            t0 = 16
            mem32[p1 + 24] = t0:32
            t0 = 2
            mem32[p3 + heap.IndexedHeap.len] = t0:32
            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 0 then
                a0 = 171
                invoke exit_code
            end

            // pos_cap == 0 with non-null pos_map
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 172
                invoke exit_code
            end
            t0 = 0
            mem32[p3 + heap.IndexedHeap.pos_cap] = t0:32
            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 0 then
                a0 = 173
                invoke exit_code
            end

            // len > cap
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 174
                invoke exit_code
            end
            t0 = 17
            mem32[p3 + heap.IndexedHeap.len] = t0:32
            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 0 then
                a0 = 175
                invoke exit_code
            end

            // null h
            a0 = 0
            invoke heap.indexed_heapify
            if r0 ~= 0 then
                a0 = 176
                invoke exit_code
            end

            // null entries
            a0 := p3
            a1 := p1
            a2 = 16
            a3 := p2
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 177
                invoke exit_code
            end
            t0 = 0
            mem64[p3 + heap.IndexedHeap.entries] = t0
            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 0 then
                a0 = 178
                invoke exit_code
            end

            // ----------------------------------------------------------------
            // Test 6: indexed_heapify without pos_map (pos_map == 0)
            // entries: (40,1),(10,2),(30,3),(20,4)
            // ----------------------------------------------------------------
            a0 := p3
            a1 := p1
            a2 = 16
            a3 = 0
            invoke heap.indexed_init
            if r0 ~= 1 then
                a0 = 179
                invoke exit_code
            end
            t0 = 40
            mem64[p1 + 0] = t0
            t0 = 1
            mem32[p1 + 8] = t0:32
            t0 = 10
            mem64[p1 + 16] = t0
            t0 = 2
            mem32[p1 + 24] = t0:32
            t0 = 30
            mem64[p1 + 32] = t0
            t0 = 3
            mem32[p1 + 40] = t0:32
            t0 = 20
            mem64[p1 + 48] = t0
            t0 = 4
            mem32[p1 + 56] = t0:32
            t0 = 4
            mem32[p3 + heap.IndexedHeap.len] = t0:32
            a0 := p3
            invoke heap.indexed_heapify
            if r0 ~= 1 then
                a0 = 180
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_peek
            if r0 ~= 1 then
                a0 = 181
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 10 then
                a0 = 182
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 2 then
                a0 = 183
                invoke exit_code
            end
            // sorted pop order: (10,2),(20,4),(30,3),(40,1)
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 184
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 10 then
                a0 = 185
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 2 then
                a0 = 186
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 187
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 20 then
                a0 = 188
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 4 then
                a0 = 189
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 190
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 30 then
                a0 = 191
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 3 then
                a0 = 192
                invoke exit_code
            end
            a0 := p3
            addr_stack @a1, frame.okey
            addr_stack @a2, frame.oid
            invoke heap.indexed_pop
            if r0 ~= 1 then
                a0 = 193
                invoke exit_code
            end
            addr_stack @t0, frame.okey
            t1 = mem64[t0]
            if t1 ~= 40 then
                a0 = 194
                invoke exit_code
            end
            addr_stack @t0, frame.oid
            t1 = mem32[t0]
            if t1 ~= 1 then
                a0 = 195
                invoke exit_code
            end

            // All tests passed!
            a0 = 0
            invoke exit_code
        end
    end

align 4096
text_end:
rw_start:
min_items:
    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
min_heap:
    qword 0, 0, 0
idx_entries:
    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
idx_pmap:
    qword 0, 0, 0, 0, 0, 0, 0, 0
idx_heap:
    qword 0, 0, 0, 0
file_end:
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_a64 "$TMP/test_a64"
    echo "PASS: aapcs64 freestanding W^X ELF64 runtime tests passed (exit 0)!"
else
    echo "SKIP: aapcs64 execution unavailable on this host (build succeeded)."
fi

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_x64 "$TMP/test_x64"
    echo "PASS: sysv_x64 freestanding W^X ELF64 runtime tests passed (exit 0)!"
else
    echo "SKIP: sysv_x64 execution unavailable on this host (build succeeded)."
fi

echo "=== 4. Stable IndexedHeap Randomized Differential Model (native sysv_x64 + QEMU aapcs64) ==="
python3 tests/heap_stable_model.py "$TMP/stable_rand.asm"
"$SAPPHIRE" build --target sysv_x64 "$TMP/stable_rand.asm" -o "$TMP/stable_rand_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/stable_rand.asm" -o "$TMP/stable_rand_a64"
chmod +x "$TMP/stable_rand_x64" "$TMP/stable_rand_a64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_x64 "$TMP/stable_rand_x64"
    echo "PASS: sysv_x64 randomized differential model (removals/decreases/increases/stable ties/overflow/heapify) passed!"
else
    echo "SKIP: sysv_x64 execution unavailable on this host (build succeeded)."
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_a64 "$TMP/stable_rand_a64"
    echo "PASS: aapcs64 QEMU randomized differential model (removals/decreases/increases/stable ties/overflow/heapify) passed!"
else
    echo "SKIP: aapcs64 execution unavailable on this host (build succeeded)."
fi

echo "ALL std/ds/heap.hydro TESTS PASSED!"
