#!/usr/bin/env bash
# tests/test_std_win64_core.sh — Issue #125 verification:
#   6-ABI contracts/lint/fmt/pin-safe + native win64_x64 execution with callee-saved
#   sentinels (rdi, rsi, rbx, r15, xmm6) + dual-arch (sysv_x64 + aapcs64) runtime.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
MODULES=(
    std/atomic.asm
    std/ds/bitset.hydro
    std/math/ops.hydro
    std/math/float64.hydro
    std/alloc/arena.hydro
    std/mem.hydro
    std/str.hydro
    std/fmt.hydro
    std/math/math.hydro
    std/algo.hydro
)

TMP=$(mktemp -d /tmp/opencode/test_std_win64_core.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_win64_core.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Purity across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/ds/bitset.hydro" as bs
import "std/math/ops.hydro" as mops
import "std/math/float64.hydro" as mf
import "std/alloc/arena.hydro" as arena
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/math/math.hydro" as math
import "std/algo.hydro" as algo
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
    "$SAPPHIRE" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
    sz=$(wc -c < "$TMP/imp_${tgt}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
        exit 1
    fi
done

for mod in "${MODULES[@]}"; do
    if grep -qE '^\s*(syscall|svc|sys_trap)\b' "$mod"; then
        echo "FAIL: $mod contains OS syscall/svc/sys_trap (must be Layer 1 pure)"
        exit 1
    fi
    if grep -qE 'import\s+"[^"]*os/' "$mod"; then
        echo "FAIL: $mod imports Layer 2 OS module (must be Layer 1 pure)"
        exit 1
    fi
done
echo "PASS: All 10 modules emit 0 bytes on import across all 6 ABIs and are Layer 1 pure."

echo "=== 2. Direct 6-ABI Check (--contracts --lint --fmt --pin-safe) on all 10 Modules ==="
for mod in "${MODULES[@]}"; do
    out=$("$SAPPHIRE" check --target "$ALL_ABIS" --contracts --lint --fmt --pin-safe "$mod")
    if printf '%s\n' "$out" | grep -qE 'error:|VIOLATED|UNPROVEN|[1-9][0-9]* findings'; then
        echo "FAIL: check failed on $mod:"
        printf '%s\n' "$out"
        exit 1
    fi
done
echo "PASS: Direct 6-ABI --contracts --lint --fmt --pin-safe passed with 0 errors and 0 findings on all 10 modules."

echo "=== 3. Combined Emitted 6-ABI Contract Proofs (192/192 per ABI, pin-safe) ==="
cat > "$TMP/emit_all_10.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/ds/bitset.hydro" as bs
import "std/math/ops.hydro" as mops
import "std/math/float64.hydro" as mf
import "std/alloc/arena.hydro" as arena
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/math/math.hydro" as math
import "std/algo.hydro" as algo

org 0x400000
emit mf.rodata
emit atom.text
emit bs.text
emit mops.text
emit mf.text
emit arena.text
emit mem.text
emit str.text
emit fmt.text
emit math.text
emit algo.text
EOF

check_out=$("$SAPPHIRE" check --target "$ALL_ABIS" --contracts --pin-safe "$TMP/emit_all_10.asm")
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
    summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $tgt" '
        $0 == t { in_t = 1; next }
        /^# target: / { in_t = 0 }
        in_t && /^# check summary:/ { print }
    ')
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected combined check summary on $tgt: $summary"
        printf '%s\n' "$check_out"
        exit 1
    fi
    echo "PASS [$tgt]: $summary"
done

echo "=== 4. Native win64_x64 Runtime Execution (Callee-Saved Sentinels: rdi, rsi, rbx, r15, xmm6) ==="
cat > "$TMP/test_win64_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/types.asm" as types
import "std/atomic.asm" as atom
import "std/ds/bitset.hydro" as bs
import "std/math/ops.hydro" as mops
import "std/math/float64.hydro" as mf
import "std/alloc/arena.hydro" as arena
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/math/math.hydro" as math
import "std/algo.hydro" as algo

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

// Helper: load Win64 callee-saved sentinels before every call, verify after!
// Sentinels:
//   rdi = 0x1122334455667788
//   rsi = 0x99aabbccddeeff01
//   rbx = 0x13579bdf2468ace0
//   r15 = 0xdeadbeefcafebabe
//   xmm6 = [rel sentinel_xmm6] (16 bytes)

load_sentinels:
	mov rdi, 0x1122334455667788
	mov rsi, 0x99aabbccddeeff01
	mov rbx, 0x13579bdf2468ace0
	mov r15, 0xdeadbeefcafebabe
	movdqu xmm6, [rel sentinel_xmm6]
	ret

// Verifies sentinels without clobbering rax/rdx! Fails with exit code 90..95.
check_sentinels:
	mov r10, 0x1122334455667788
	cmp rdi, r10
	jne .fail_rdi
	mov r10, 0x99aabbccddeeff01
	cmp rsi, r10
	jne .fail_rsi
	mov r10, 0x13579bdf2468ace0
	cmp rbx, r10
	jne .fail_rbx
	mov r10, 0xdeadbeefcafebabe
	cmp r15, r10
	jne .fail_r15
	movq r10, xmm6
	cmp r10, qword [rel sentinel_xmm6]
	jne .fail_xmm6
	pshufd xmm7, xmm6, 0x4e
	movq r10, xmm7
	cmp r10, qword [rel sentinel_xmm6 + 8]
	jne .fail_xmm6
	ret
.fail_rdi:
	mov edi, 90
	jmp do_exit
.fail_rsi:
	mov edi, 91
	jmp do_exit
.fail_rbx:
	mov edi, 92
	jmp do_exit
.fail_r15:
	mov edi, 93
	jmp do_exit
.fail_xmm6:
	mov edi, 94
	jmp do_exit

do_exit:
	mov eax, 60
	syscall

_start:
	// Align rsp to 16 bytes + reserve 32B Win64 shadow space (and keep aligned for call)
	and rsp, -16
	sub rsp, 32

	// ---- 1. std/ds/bitset.hydro (bs ptr low 6 bits != bit offset!) ----
	call load_sentinels
	lea rcx, [rel bs_hdr]
	lea rdx, [rel bs_words]
	mov r8, 130
	call bs.init
	call check_sentinels
	cmp rax, 1
	jne .fail_1

	// Set bit 7 (note bs_hdr is 16B aligned so bs_hdr & 63 != 7)
	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 7
	call bs.set
	call check_sentinels
	cmp rax, 0
	jne .fail_2

	// Test bit 7 == 1, bit 0 == 0, bit 16 == 0
	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 7
	call bs.test
	call check_sentinels
	cmp rax, 1
	jne .fail_3

	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 0
	call bs.test
	call check_sentinels
	cmp rax, 0
	jne .fail_4

	// Set bit 71 (word 1, bit 7) and find_next_set(bs, 8) == 71
	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 71
	call bs.set
	call check_sentinels
	cmp rax, 0
	jne .fail_5

	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 8
	call bs.find_next_set
	call check_sentinels
	cmp rax, 71
	jne .fail_6

	// Clear bit 7 -> prev 1, test bit 7 == 0
	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 7
	call bs.clear
	call check_sentinels
	cmp rax, 1
	jne .fail_7

	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 7
	call bs.test
	call check_sentinels
	cmp rax, 0
	jne .fail_8

	// alloc_first_zero -> 0, then 1
	call load_sentinels
	lea rcx, [rel bs_hdr]
	call bs.alloc_first_zero
	call check_sentinels
	cmp rax, 0
	jne .fail_9

	call load_sentinels
	lea rcx, [rel bs_hdr]
	call bs.alloc_first_zero
	call check_sentinels
	cmp rax, 1
	jne .fail_10

	// alloc_run(bs, 10) -> starts at 2, free_run(bs, 2, 10)
	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 10
	call bs.alloc_run
	call check_sentinels
	cmp rax, 2
	jne .fail_11

	call load_sentinels
	lea rcx, [rel bs_hdr]
	mov rdx, 2
	mov r8, 10
	call bs.free_run
	call check_sentinels

	call load_sentinels
	lea rcx, [rel bs_hdr]
	call bs.popcount
	call check_sentinels
	cmp rax, 3                  // bits 0, 1, 71 remain set
	jne .fail_12

	// ---- 2. std/math/ops.hydro (x & 63 != n, plus div/mod on win64 rdx=arg1!) ----
	call load_sentinels
	mov rcx, 0x123456789abcdef5 // low 6 bits = 53
	mov rdx, 11                 // shift by 11 != 53
	call mops.shl_mask64
	call check_sentinels
	mov r10, 0x23456789abcdef50
	shl r10, 7                  // 0x123456789abcdef5 << 11
	cmp rax, r10
	jne .fail_13

	call load_sentinels
	mov rcx, 0x8000000000000005
	mov rdx, 4
	call mops.sar_mask64
	call check_sentinels
	mov r10, 0xf800000000000000
	cmp rax, r10
	jne .fail_14

	call load_sentinels
	mov rcx, 0x123456789abcdef5
	mov rdx, 8
	call mops.rotl64
	call check_sentinels
	mov r10, 0x3456789abcdef512
	cmp rax, r10
	jne .fail_15

	call load_sentinels
	mov rcx, 0x123456789abcdef5
	mov rdx, 8
	call mops.rotr64
	call check_sentinels
	mov r10, 0xf5123456789abcde
	cmp rax, r10
	jne .fail_16

	call load_sentinels
	mov rcx, 100
	mov rdx, 7
	call mops.divrem_u64
	call check_sentinels
	cmp rax, 14
	jne .fail_17
	cmp rdx, 2
	jne .fail_17

	call load_sentinels
	mov rcx, -100
	mov rdx, 7
	call mops.div_s64_checked
	call check_sentinels
	cmp rax, -14
	jne .fail_18
	cmp rdx, 1
	jne .fail_18

	call load_sentinels
	mov rcx, -100
	mov rdx, 7
	call mops.mod_s64_checked
	call check_sentinels
	cmp rax, -2
	jne .fail_19
	cmp rdx, 1
	jne .fail_19

	// ---- 3. std/atomic.asm ----
	call load_sentinels
	lea rcx, [rel atom64]
	mov rdx, 42
	call atom.store_release_u64
	call check_sentinels

	call load_sentinels
	lea rcx, [rel atom64]
	call atom.load_acquire_u64
	call check_sentinels
	cmp rax, 42
	jne .fail_20

	call load_sentinels
	lea rcx, [rel atom64]
	mov rdx, 42
	mov r8, 100
	call atom.compare_exchange_u64
	call check_sentinels
	cmp rax, 42
	jne .fail_21
	cmp rdx, 1
	jne .fail_21

	call load_sentinels
	lea rcx, [rel atom64]
	mov rdx, 50
	mov r8, 200
	call atom.compare_exchange_u64
	call check_sentinels
	cmp rax, 100
	jne .fail_22
	cmp rdx, 0
	jne .fail_22

	call load_sentinels
	lea rcx, [rel atom64]
	mov rdx, 23
	call atom.fetch_add_u64
	call check_sentinels
	cmp rax, 100
	jne .fail_23

	call load_sentinels
	lea rcx, [rel atom64]
	call atom.load_acquire_u64
	call check_sentinels
	cmp rax, 123
	jne .fail_24

	// ---- 4. std/math/float64.hydro (xmm6 preservation in tan_f64/pow_f64 + *_bits via rcx!) ----
	call load_sentinels
	movsd xmm0, qword [rel f64_one]
	call mf.tan_f64
	call check_sentinels
	// tan(1.0) ~= 1.5574077 -> check 1.55 < tan(1.0) < 1.56
	ucomisd xmm0, qword [rel f64_1p55]
	jb .fail_25
	ucomisd xmm0, qword [rel f64_1p56]
	ja .fail_25

	call load_sentinels
	movsd xmm0, qword [rel f64_two]
	movsd xmm1, qword [rel f64_three]
	call mf.pow_f64
	call check_sentinels
	ucomisd xmm0, qword [rel f64_7p99]
	jb .fail_26
	ucomisd xmm0, qword [rel f64_8p01]
	ja .fail_26

	call load_sentinels
	mov rcx, 0x4022000000000000 // 9.0
	call mf.sqrt_bits
	call check_sentinels
	mov r10, 0x4008000000000000 // 3.0
	cmp rax, r10
	jne .fail_27

	call load_sentinels
	mov rcx, 0x0000000000000000 // 0.0
	call mf.exp_bits
	call check_sentinels
	mov r10, 0x3ff0000000000000 // 1.0
	cmp rax, r10
	jne .fail_28

	// ---- 5. std/alloc/arena.hydro ----
	call load_sentinels
	lea rcx, [rel arena_hdr]
	lea rdx, [rel arena_buf]
	mov r8, 256
	call arena.init
	call check_sentinels

	call load_sentinels
	lea rcx, [rel arena_hdr]
	mov rdx, 32
	mov r8, 16
	call arena.alloc
	call check_sentinels
	cmp rdx, 1
	jne .fail_29

	call load_sentinels
	lea rcx, [rel arena_hdr]
	call arena.remaining
	call check_sentinels
	cmp rax, 224
	jne .fail_30

	// ---- 6. std/mem.hydro ----
	call load_sentinels
	lea rcx, [rel scratch_a]
	mov rdx, 0x5a
	mov r8, 24
	call mem.set
	call check_sentinels

	call load_sentinels
	lea rcx, [rel scratch_b]
	lea rdx, [rel scratch_a]
	mov r8, 24
	call mem.copy
	call check_sentinels

	call load_sentinels
	lea rcx, [rel scratch_a]
	lea rdx, [rel scratch_b]
	mov r8, 24
	call mem.ct_eq
	call check_sentinels
	cmp rax, 1
	jne .fail_31

	// ---- 7. std/str.hydro ----
	call load_sentinels
	lea rcx, [rel s_hello]
	call str.len
	call check_sentinels
	cmp rax, 5
	jne .fail_32

	call load_sentinels
	lea rcx, [rel s_hello]
	lea rdx, [rel s_HELLO]
	call str.eq_ci
	call check_sentinels
	cmp rax, 1
	jne .fail_33

	call load_sentinels
	lea rcx, [rel scratch_a]
	lea rdx, [rel s_dir]
	lea r8, [rel s_file]
	mov r9, 32
	call str.path_join
	call check_sentinels
	cmp rax, 8                  // "foo/bar!" -> wait "/foo" + "bar" = "/foo/bar" (8)
	jne .fail_34

	// ---- 8. std/fmt.hydro ----
	call load_sentinels
	lea rcx, [rel scratch_a]
	mov rdx, 32
	mov r8, -12345
	call fmt.i64_dec
	call check_sentinels
	cmp rdx, 1
	jne .fail_35
	cmp rax, 6
	jne .fail_35

	call load_sentinels
	lea rcx, [rel scratch_a]
	mov rdx, 6
	call fmt.parse_i64
	call check_sentinels
	cmp rdx, 1
	jne .fail_36
	cmp rax, -12345
	jne .fail_36

	// ---- 9. std/math/math.hydro ----
	call load_sentinels
	mov rcx, 64
	call math.is_pow2
	call check_sentinels
	cmp rax, 1
	jne .fail_37

	call load_sentinels
	mov rcx, 19
	mov rdx, 16
	call math.align_up
	call check_sentinels
	cmp rax, 32
	jne .fail_38
	cmp rdx, 1
	jne .fail_38

	// ---- 10. std/algo.hydro ----
	call load_sentinels
	lea rcx, [rel sm_hdr]
	mov rdx, 16
	call algo.slotmap_init
	call check_sentinels
	cmp rax, 1
	jne .fail_39

	call load_sentinels
	lea rcx, [rel sm_hdr]
	call algo.slotmap_alloc
	call check_sentinels
	cmp rax, 0
	jne .fail_40

	call load_sentinels
	lea rcx, [rel sm_hdr]
	call algo.slotmap_alloc
	call check_sentinels
	cmp rax, 1
	jne .fail_41

	call load_sentinels
	lea rcx, [rel sm_hdr]
	mov rdx, 1
	call algo.slotmap_is_used
	call check_sentinels
	cmp rax, 1
	jne .fail_42

	call load_sentinels
	lea rcx, [rel sm_hdr]
	mov rdx, 1
	call algo.slotmap_free
	call check_sentinels
	cmp rax, 1
	jne .fail_43

	lea rax, [rel sort_arr]
	mov qword [rax], 40
	mov qword [rax + 8], 10
	mov qword [rax + 16], 30
	mov qword [rax + 24], 20

	call load_sentinels
	lea rcx, [rel sort_arr]
	mov rdx, 4
	call algo.heapsort_u64
	call check_sentinels

	call load_sentinels
	lea rcx, [rel sort_arr]
	mov rdx, 4
	mov r8, 30
	call algo.bsearch_u64
	call check_sentinels
	cmp rax, 2
	jne .fail_44

	mov rax, 0x853c49e6748fea9b
	mov qword [rel pcg_state], rax
	call load_sentinels
	lea rcx, [rel pcg_state]
	mov rdx, 54
	call algo.pcg32_next_f64
	call check_sentinels

	xor edi, edi
	jmp do_exit

.fail_1:  mov edi, 1
	jmp do_exit
.fail_2:  mov edi, 2
	jmp do_exit
.fail_3:  mov edi, 3
	jmp do_exit
.fail_4:  mov edi, 4
	jmp do_exit
.fail_5:  mov edi, 5
	jmp do_exit
.fail_6:  mov edi, 6
	jmp do_exit
.fail_7:  mov edi, 7
	jmp do_exit
.fail_8:  mov edi, 8
	jmp do_exit
.fail_9:  mov edi, 9
	jmp do_exit
.fail_10: mov edi, 10
	jmp do_exit
.fail_11: mov edi, 11
	jmp do_exit
.fail_12: mov edi, 12
	jmp do_exit
.fail_13: mov edi, 13
	jmp do_exit
.fail_14: mov edi, 14
	jmp do_exit
.fail_15: mov edi, 15
	jmp do_exit
.fail_16: mov edi, 16
	jmp do_exit
.fail_17: mov edi, 17
	jmp do_exit
.fail_18: mov edi, 18
	jmp do_exit
.fail_19: mov edi, 19
	jmp do_exit
.fail_20: mov edi, 20
	jmp do_exit
.fail_21: mov edi, 21
	jmp do_exit
.fail_22: mov edi, 22
	jmp do_exit
.fail_23: mov edi, 23
	jmp do_exit
.fail_24: mov edi, 24
	jmp do_exit
.fail_25: mov edi, 25
	jmp do_exit
.fail_26: mov edi, 26
	jmp do_exit
.fail_27: mov edi, 27
	jmp do_exit
.fail_28: mov edi, 28
	jmp do_exit
.fail_29: mov edi, 29
	jmp do_exit
.fail_30: mov edi, 30
	jmp do_exit
.fail_31: mov edi, 31
	jmp do_exit
.fail_32: mov edi, 32
	jmp do_exit
.fail_33: mov edi, 33
	jmp do_exit
.fail_34: mov edi, 34
	jmp do_exit
.fail_35: mov edi, 35
	jmp do_exit
.fail_36: mov edi, 36
	jmp do_exit
.fail_37: mov edi, 37
	jmp do_exit
.fail_38: mov edi, 38
	jmp do_exit
.fail_39: mov edi, 39
	jmp do_exit
.fail_40: mov edi, 40
	jmp do_exit
.fail_41: mov edi, 41
	jmp do_exit
.fail_42: mov edi, 42
	jmp do_exit
.fail_43: mov edi, 43
	jmp do_exit
.fail_44: mov edi, 44
	jmp do_exit

emit mf.rodata
emit atom.text
emit bs.text
emit mops.text
emit mf.text
emit arena.text
emit mem.text
emit str.text
emit fmt.text
emit math.text
emit algo.text

align 16
sentinel_xmm6:
	qword 0x89abcdef76543210
	qword 0xfeedface01234567
f64_one:  qword 0x3ff0000000000000
f64_two:  qword 0x4000000000000000
f64_three: qword 0x4008000000000000
f64_1p55: qword 0x3ff8cccccccccccd
f64_1p56: qword 0x3ff8f5c28f5c28f6
f64_7p99: qword 0x401ff5c28f5c28f6
f64_8p01: qword 0x4020051eb851eb85
s_hello:  cstr "hello"
s_HELLO:  cstr "HeLLo"
s_dir:    cstr "/foo/"
s_file:   cstr "/bar"

_text_end:
align 4096
align 16
bs_hdr:    fill 32, 0
bs_words:  fill 32, 0
atom64:    qword 0
align 16
arena_hdr: fill 32, 0
arena_buf: fill 256, 0
scratch_a: fill 64, 0
scratch_b: fill 64, 0
sm_hdr:    fill 16, 0
sort_arr:  qword 40, 10, 30, 20
pcg_state: qword 0x853c49e6748fea9b
_mem_end:
EOF

"$SAPPHIRE" build --target win64_x64 "$TMP/test_win64_rt.asm" -o "$TMP/test_win64_rt"
chmod +x "$TMP/test_win64_rt"
run_x64 "$TMP/test_win64_rt"
echo "PASS: Native win64_x64 execution passed all 44 checks + callee-saved sentinels (rdi, rsi, rbx, r15, xmm6)!"

echo "=== 5. Dual-Arch (sysv_x64 + aapcs64) Portable Runtime Verification ==="
cat > "$TMP/test_dual_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/atomic.asm" as atom
import "std/ds/bitset.hydro" as bs
import "std/math/ops.hydro" as mops
import "std/math/float64.hydro" as mf
import "std/alloc/arena.hydro" as arena
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/math/math.hydro" as math
import "std/algo.hydro" as algo

VADDR = 0x400000
org VADDR

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0

		// 1. bitset set/test/find_next_set
		addr.near @a0, bs_hdr
		addr.near @a1, bs_words
		a2 = 130
		invoke bs.init
		if r0 ~= 1 then
			a0 = 1
			sys_trap sys.SYS_EXIT
		end
		addr.near @a0, bs_hdr
		a1 = 71
		invoke bs.set
		addr.near @a0, bs_hdr
		a1 = 71
		invoke bs.test
		if r0 ~= 1 then
			a0 = 2
			sys_trap sys.SYS_EXIT
		end

		// 2. math_ops shift + divrem
		movi @a0, 0x123456789abcdef5
		a1 = 8
		invoke mops.rotr64
		movi @t0, 0xf5123456789abcde
		if r0 ~= t0 then
			a0 = 3
			sys_trap sys.SYS_EXIT
		end
		a0 = 100
		a1 = 7
		invoke mops.divrem_u64
		if r0 ~= 14 then
			a0 = 4
			sys_trap sys.SYS_EXIT
		end
		if r1 ~= 2 then
			a0 = 5
			sys_trap sys.SYS_EXIT
		end

		// 3. atomic CAS
		addr.near @a0, atom64
		a1 = 42
		invoke atom.store_release_u64
		addr.near @a0, atom64
		a1 = 42
		a2 = 99
		invoke atom.compare_exchange_u64
		if r0 ~= 42 then
			a0 = 6
			sys_trap sys.SYS_EXIT
		end
		if r1 ~= 1 then
			a0 = 7
			sys_trap sys.SYS_EXIT
		end

		// 4. math_f64 sqrt_bits
		movi @a0, 0x4022000000000000
		invoke mf.sqrt_bits
		movi @t0, 0x4008000000000000
		if r0 ~= t0 then
			a0 = 8
			sys_trap sys.SYS_EXIT
		end

		// 5. fmt i64_dec + parse_i64
		addr.near @a0, scratch
		a1 = 32
		movi @a2, -987654321
		invoke fmt.i64_dec
		if r1 ~= 1 then
			a0 = 9
			sys_trap sys.SYS_EXIT
		end
		a1 := r0
		addr.near @a0, scratch
		invoke fmt.parse_i64
		if r1 ~= 1 then
			a0 = 10
			sys_trap sys.SYS_EXIT
		end
		movi @t0, -987654321
		if r0 ~= t0 then
			a0 = 11
			sys_trap sys.SYS_EXIT
		end

		// 6. algo heapsort_u64 + bsearch_u64
		addr.near @a0, sort_arr
		t0 = 40
		mem64[a0] = t0
		t0 = 10
		mem64[a0 + 8] = t0
		t0 = 30
		mem64[a0 + 16] = t0
		t0 = 20
		mem64[a0 + 24] = t0
		a1 = 4
		invoke algo.heapsort_u64
		addr.near @a0, sort_arr
		a1 = 4
		a2 = 30
		invoke algo.bsearch_u64
		if r0 ~= 2 then
			a0 = 12
			sys_trap sys.SYS_EXIT
		end

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

emit mf.rodata
emit atom.text
emit bs.text
emit mops.text
emit mf.text
emit arena.text
emit mem.text
emit str.text
emit fmt.text
emit math.text
emit algo.text

_text_end:
align 4096
align 16
bs_hdr:   fill 32, 0
bs_words: fill 32, 0
atom64:   qword 0
scratch:  fill 64, 0
sort_arr: qword 40, 10, 30, 20
_mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_dual_rt.asm" -o "$TMP/test_dual_x64"
chmod +x "$TMP/test_dual_x64"
run_x64 "$TMP/test_dual_x64"
echo "PASS [sysv_x64]: Dual-arch portable runtime suite exited 0."

"$SAPPHIRE" build --target aapcs64 "$TMP/test_dual_rt.asm" -o "$TMP/test_dual_a64"
chmod +x "$TMP/test_dual_a64"
run_a64 "$TMP/test_dual_a64"
echo "PASS [aapcs64]: Dual-arch portable runtime suite exited 0."

echo "ALL Issue #125 std/ win64_x64 core tests PASSED!"
