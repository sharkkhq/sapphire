#!/usr/bin/env bash
# tests/hydro/test_milestone3_lang.sh — Milestone 3 end-to-end language, regalloc & contract suite
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_m3_lang.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Positive runtime suite (spans, bounds proofs, .max/.min, distinct types, contextual regs, machine contracts, target asm) ==="
cat > "$TMP/span_mod.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function sub_roundtrip(s: []const u8, lo: usize, hi: usize): []const u8
		return s[lo ..< hi]
	end
end
EOF
"$HYDRO" compile "$TMP/span_mod.hydro" -o "$TMP/span_mod.asm"
"$SAP" check --target sysv_x64,aapcs64 --check-unemitted --contracts "$TMP/span_mod.asm"

cat > "$TMP/m3_ok.hydro" <<'EOF'
module_version 1, 0, 0

import "./span_mod.asm" as smod

export type PhysAddr = distinct u64
export type VirtAddr = distinct u64

export const MAX_USIZE: usize = usize.max
export const MIN_USIZE: usize = usize.min
export const MAX_U8: u8 = u8.max
export const MIN_I64: i64 = i64.min
export const MAX_I64: i64 = i64.max

region text
	export function add_phys(base: PhysAddr, off: u64): PhysAddr
		stack_max 0
		spills 0
		calls none
		return ((base as u64) + off) as PhysAddr
	end

	export function sum_span(data: []const u8): u64
		calls none
		local total: u64 = 0
		for i in 0 ..< data.len do
			total += data[i] as u64
		end
		return total
	end

	export function put_checked(data: []u8, index: usize, value: u8)
		requires index < data.len
		writes data[index]
		ensures data[index] == value
		calls none
		data[index] = value
	end

	export function get_guarded(data: []const u8, index: usize): u8
		calls none
		if index >= data.len then
			return 0
		end
		return data[index]
	end

	export function get_if_guarded(data: []const u8, index: usize): u8
		if index < data.len then
			return data[index]
		end
		return 255
	end

	export function make_sub(arr: *u8, lo: usize, hi: usize): []u8
		return arr[lo ..< hi]
	end

	// Contextual register spellings in ordinary typed code + mixed asm portable
	export function reg_names_test(ch: u64, sp: u64, x11: u64, s0: u64, b3: u64): u64
		local al: u64 = ch + sp
		local fs: u64 = x11 + s0 + b3
		local out: u64 = 0
		asm portable (in(a = al @ abi.arg0, b = fs @ abi.arg1), out(r = out @ abi.ret0), memory(none)) [=[
			r := a
			r += b
		]=]
		return out
	end

	// Target-specific exact asm arms (ABI-correct across sysv_x64, darwin_x64, win64_x64, aarch64)
	export function bswap_u32(v: u32): u32
		local res: u32 = 0
		asm sysv_x64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov eax, edi
			bswap eax
		]=]
		asm darwin_x64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov eax, edi
			bswap eax
		]=]
		asm win64_x64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov eax, ecx
			bswap eax
		]=]
		asm aarch64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			rev w0, w0
		]=]
		return res
	end

	export function empty_span(): []u8
		return nil
	end

	export function two_asm_same_names(v: u64): u64
		local mid: u64 = 0
		local out: u64 = 0
		asm portable (in(a = v @ abi.arg0), out(r = mid @ abi.ret0), memory(none)) [=[
			r := a
			r += 10
		]=]
		asm portable (in(a = mid @ abi.arg0), out(r = out @ abi.ret0), memory(none)) [=[
			r := a
			r += 5
		]=]
		return out
	end

	export function run_all(): u32
		// 1. Integer .max / .min
		if MAX_USIZE ~= ~(0 as usize) then return 1 end
		if MIN_USIZE ~= 0 then return 2 end
		if MAX_U8 ~= 255 then return 3 end
		if MAX_I64 ~= 9223372036854775807 then return 4 end
		if MIN_I64 ~= (0 - 9223372036854775807) - 1 then return 5 end

		// 2. Distinct nominal types
		local p: PhysAddr = 0x1000 as PhysAddr
		local p2: PhysAddr = add_phys(p, 0x200)
		if (p2 as u64) ~= 0x1200 then return 6 end

		// 3. Spans: ctor, subspan, widening []u8 -> []const u8, bounds-proven indexing
		local buf: [8]u8
		local i: usize = 0
		while i < 8 do
			buf[i] = (i + 1) as u8
			i += 1
		end
		local s: []u8 = span(&buf[0], 8)
		if s.len ~= 8 or s.ptr ~= &buf[0] then return 7 end
		put_checked(s, 3, 40)
		if buf[3] ~= 40 then return 8 end
		if get_guarded(s, 3) ~= 40 then return 9 end
		if get_guarded(s, 8) ~= 0 then return 10 end
		if get_if_guarded(s, 0) ~= 1 then return 11 end
		if get_if_guarded(s, 99) ~= 255 then return 12 end
		// Sum of [1, 2, 3, 40, 5, 6, 7, 8] = 72
		if sum_span(s) ~= 72 then return 13 end
		// Subspan [2 ..< 5] -> [3, 40, 5], sum = 48
		local sub: []u8 = make_sub(&buf[0], 2, 5)
		if sub.len ~= 3 then return 14 end
		if sum_span(sub) ~= 48 then return 15 end
		local sub2: []u8 = s[1 ..< 4]
		if sub2.len ~= 3 or sum_span(sub2) ~= 45 then return 16 end

		// 4. Contextual register spellings + asm portable
		if reg_names_test(1, 2, 3, 4, 5) ~= 15 then return 17 end

		// 5. Exact target asm arms
		if bswap_u32(0x12345678) ~= 0x78563412 then return 18 end

		// 6. nil span return, reversed subspan (no underflow), repeated asm binding names, exported span FFI round-trip
		local es: []u8 = empty_span()
		if es.ptr ~= nil or es.len ~= 0 then return 19 end
		local rev_sub: []u8 = s[3 ..< 1]
		if rev_sub.len ~= 0 then return 20 end
		local rev_ptr: []u8 = make_sub(&buf[0], 3, 1)
		if rev_ptr.len ~= 0 then return 21 end
		if two_asm_same_names(7) ~= 22 then return 22 end
		local rt: []const u8 = smod.sub_roundtrip(s, 1, 4)
		if rt.len ~= 3 or sum_span(rt) ~= 45 then return 23 end

		return 0
	end
end
EOF

"$HYDRO" compile "$TMP/m3_ok.hydro" -o "$TMP/m3_ok.asm"
"$SAP" check --target sysv_x64,aapcs64 --check-unemitted --contracts "$TMP/m3_ok.asm"

cat > "$TMP/driver.asm" <<'EOF'
import "std/host_exe.asm" as host
import "./span_mod.asm" as smod
import "./m3_ok.asm" as m3
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
main:
	do
		frame save abi.lr, align 16
			invoke m3.run_all
		end
		ret
	end
emit smod.text
emit m3.text
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

if [ "$X64_CAN_RUN" = "1" ]; then
	"$SAP" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/m3_x64"
	chmod +x "$TMP/m3_x64"
	run_x64 "$TMP/m3_x64"
	echo "  PASS: sysv_x64 runtime (23/23 checks)"
fi

if [ "$A64_CAN_RUN" = "1" ] || [ -n "$A64_QEMU" ]; then
	"$SAP" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/m3_a64"
	chmod +x "$TMP/m3_a64"
	run_a64 "$TMP/m3_a64"
	echo "  PASS: aapcs64 runtime (23/23 checks)"
fi

echo "=== 2. Negative compile-time rejection tests ==="

expect_hydro_fail() {
	local label="$1"
	local file="$2"
	local want="$3"
	local err_out
	if err_out=$("$HYDRO" compile "$file" -o "$TMP/fail_out.asm" 2>&1); then
		echo "FAIL [$label]: expected compilation error, but succeeded"
		exit 1
	fi
	if [ -n "$want" ] && ! printf '%s\n' "$err_out" | grep -qi "$want"; then
		echo "FAIL [$label]: error did not match '$want':"
		printf '%s\n' "$err_out"
		exit 1
	fi
	echo "  PASS: rejected $label"
}

# 2a. Unproved span index
cat > "$TMP/neg_unproved_idx.hydro" <<'EOF'
region text
	export function bad(s: []const u8, i: usize): u8
		return s[i]
	end
end
EOF
expect_hydro_fail "unproved span index" "$TMP/neg_unproved_idx.hydro" "bound\|span"

# 2b. []const T -> []T mutability violation
cat > "$TMP/neg_const_span.hydro" <<'EOF'
region text
	function take_mut(s: []u8): usize
		return s.len
	end
	export function bad(s: []const u8): usize
		return take_mut(s)
	end
end
EOF
expect_hydro_fail "const-to-mut span narrowing" "$TMP/neg_const_span.hydro" ""

# 2c. Span in export "c" rejected
cat > "$TMP/neg_c_span.hydro" <<'EOF'
region text
	export "c" function bad(s: []const u8): usize
		return s.len
	end
end
EOF
expect_hydro_fail "span in export c" "$TMP/neg_c_span.hydro" "c\|span"

# 2d. Distinct nominal type implicit mixing rejected
cat > "$TMP/neg_distinct.hydro" <<'EOF'
type PhysAddr = distinct u64
type VirtAddr = distinct u64
region text
	export function bad(p: PhysAddr): VirtAddr
		return p
	end
end
EOF
expect_hydro_fail "distinct type implicit mix" "$TMP/neg_distinct.hydro" ""

# 2e. calls none violation
cat > "$TMP/neg_calls_none.hydro" <<'EOF'
region text
	noinline function helper(x: u64): u64
		return x + 1
	end
	export function bad(x: u64): u64
		calls none
		return helper(x)
	end
end
EOF
expect_hydro_fail "calls none violation" "$TMP/neg_calls_none.hydro" "calls none"

# 2f. stack_max 0 violation
cat > "$TMP/neg_stack_max.hydro" <<'EOF'
region text
	export function bad(x: u64): u64
		stack_max 0
		local arr: [16]u64
		arr[0] = x
		return arr[0]
	end
end
EOF
expect_hydro_fail "stack_max 0 violation" "$TMP/neg_stack_max.hydro" "stack_max"

# 2g. Pinned register clobber in exact asm rejected
cat > "$TMP/neg_pin_asm.hydro" <<'EOF'
region text
	export function bad(v: u64): u64
		local res: u64 = 0
		asm x86_64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0)) [=[
			mov r15, rdi
			mov rax, r15
		]=]
		return res
	end
end
EOF
expect_hydro_fail "pinned register clobber in asm" "$TMP/neg_pin_asm.hydro" "pin\|r15"

# 2h. Checked // hydro: vs contract boundary disagreement rejected
cat > "$TMP/bad_ffi.asm" <<'EOF'
// hydro: function mismatch(x: u64): u64
contract mismatch
	inputs abi.arg0
	outputs none
	clobbers flags
	stack_max 0
	stack_net 0
end
region text
align 4
mismatch:
	do
		ret
	end
end
EOF
cat > "$TMP/neg_ffi.hydro" <<EOF
import "$TMP/bad_ffi.asm" as bf
region text
	export function use_it(x: u64): u64
		return bf.mismatch(x)
	end
end
EOF
expect_hydro_fail "// hydro: vs contract return disagreement" "$TMP/neg_ffi.hydro" ""

# 2i. Store through []const u8 rejected
cat > "$TMP/neg_const_span_store.hydro" <<'EOF'
region text
	export function bad(s: []const u8, i: usize)
		if i < s.len then
			s[i] = 42
		end
	end
end
EOF
expect_hydro_fail "store to []const u8" "$TMP/neg_const_span_store.hydro" ""

# 2j. Aliased mutation invalidating span index bound
cat > "$TMP/neg_aliased_idx.hydro" <<'EOF'
region text
	export function bad(s: []const u8, i: usize): u8
		if i < s.len then
			local p: *usize = &i
			p[0] = 99
			return s[i]
		end
		return 0
	end
end
EOF
expect_hydro_fail "aliased index mutation before span read" "$TMP/neg_aliased_idx.hydro" "bound\|span"

# 2k. Loop backedge invalidating outer span index guard
cat > "$TMP/neg_loop_backedge_idx.hydro" <<'EOF'
region text
	export function bad(s: []const u8, i: usize): u8
		local acc: u8 = 0
		if i < s.len then
			while i < 10 do
				acc += s[i]
				i += 1
			end
		end
		return acc
	end
end
EOF
expect_hydro_fail "loop backedge invalidating outer span guard" "$TMP/neg_loop_backedge_idx.hydro" "bound\|span"

# 2l. 32-bit pinned register clobber in asm x86_64 (r15d)
cat > "$TMP/neg_pin_r15d.hydro" <<'EOF'
region text
	export function bad(v: u64): u64
		local res: u64 = 0
		asm x86_64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			xor r15d, r15d
			mov rax, rdi
		]=]
		asm aarch64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov x0, x0
		]=]
		return res
	end
end
EOF
expect_hydro_fail "pinned r15d clobber in asm x86_64" "$TMP/neg_pin_r15d.hydro" "pin\|r15"

# 2m. 32-bit pinned register clobber in asm aarch64 (w28)
cat > "$TMP/neg_pin_w28.hydro" <<'EOF'
region text
	export function bad(v: u64): u64
		local res: u64 = 0
		asm x86_64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov rax, rdi
		]=]
		asm aarch64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov w28, #0
			mov x0, x0
		]=]
		return res
	end
end
EOF
expect_hydro_fail "pinned w28 clobber in asm aarch64" "$TMP/neg_pin_w28.hydro" "pin\|x28\|w28"

# 2n. Target asm missing aarch64 arm
cat > "$TMP/neg_asm_missing_a64.hydro" <<'EOF'
region text
	export function bad(v: u64): u64
		local res: u64 = 0
		asm x86_64 (in(x = v @ abi.arg0), out(r = res @ abi.ret0), memory(none)) [=[
			mov rax, rdi
		]=]
		return res
	end
end
EOF
expect_hydro_fail "asm x86_64 missing aarch64 arm" "$TMP/neg_asm_missing_a64.hydro" ""

# 2o. Out-of-range integer literal for distinct u8
cat > "$TMP/neg_distinct_u8_range.hydro" <<'EOF'
type Small = distinct u8
region text
	export function bad(): Small
		return 256
	end
end
EOF
expect_hydro_fail "distinct u8 literal overflow (256)" "$TMP/neg_distinct_u8_range.hydro" ""

# 2p. Distinct span alias in export "c" rejected
cat > "$TMP/neg_distinct_c_span.hydro" <<'EOF'
type Bytes = distinct []u8
region text
	export "c" function bad(b: Bytes): usize
		return (b as []u8).len
	end
end
EOF
expect_hydro_fail "distinct span in export c" "$TMP/neg_distinct_c_span.hydro" "c\|span"

# 2q. Span in multi-return rejected (exceeds 2 return regs)
cat > "$TMP/neg_span_multiret.hydro" <<'EOF'
region text
	export function bad(s: []u8): ([]u8, u64)
		return s, 0
	end
end
EOF
expect_hydro_fail "span in multi-return" "$TMP/neg_span_multiret.hydro" ""

# 2r. Checked // hydro: 2-return vs 1-output contract mismatch
cat > "$TMP/bad_ffi2.asm" <<'EOF'
// hydro: function mismatch2(x: u64): (u64, u64)
contract mismatch2
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_max 0
	stack_net 0
end
region text
align 4
mismatch2:
	do
		abi.ret0 := abi.arg0
		ret
	end
end
EOF
cat > "$TMP/neg_ffi2.hydro" <<EOF
import "$TMP/bad_ffi2.asm" as bf2
region text
	export function use_it(x: u64): u64
		local a, b = bf2.mismatch2(x)
		return a + b
	end
end
EOF
expect_hydro_fail "// hydro: 2-return vs 1-output contract mismatch" "$TMP/neg_ffi2.hydro" ""

echo "PASS: tests/hydro/test_milestone3_lang.sh"
