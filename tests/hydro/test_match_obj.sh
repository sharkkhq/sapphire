#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

HYDRO="${HYDRO:-./hydro}"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/hydro_match_obj.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #200: Dense match jump tables in region text + 6-ABI --emit obj ==="

cat > "$TMP/match_obj.hydro" << 'EOF'
region text
	export "c" function dispatch16(k: u64): u64
		match k
		when 0 then return 100
		when 1 then return 101
		when 2 then return 104
		when 3 then return 109
		when 4 then return 116
		when 5 then return 125
		when 6 then return 136
		when 7 then return 149
		when 8 then return 164
		when 9 then return 181
		when 10 then return 200
		when 11 then return 221
		when 12 then return 244
		when 13 then return 269
		when 14 then return 296
		when 15 then return 325
		else return 9999
		end
	end

	// Plain function without a jump table between two jump-table functions
	export "c" function helper_mix(x: u64, y: u64): u64
		return x * 3 + y
	end

	// Biased dense match (min_val = 10, 18 arms: 10..27 + else)
	export "c" function dispatch_biased(k: u64): u64
		match k
		when 10 then return 1010
		when 11 then return 1021
		when 12 then return 1032
		when 13 then return 1043
		when 14 then return 1054
		when 15 then return 1065
		when 16 then return 1076
		when 17 then return 1087
		when 18 then return 1098
		when 19 then return 1109
		when 20 then return 1120
		when 21 then return 1131
		when 22 then return 1142
		when 23 then return 1153
		when 24 then return 1164
		when 25 then return 1175
		when 26 then return 1186
		when 27 then return 1197
		else return 8888
		end
	end

	// Two dense jump tables inside a single function
	export "c" function dispatch_dual(a: u64, b: u64): u64
		local x: u64 = 0
		match a
		when 0 then x = 10
		when 1 then x = 20
		when 2 then x = 30
		when 3 then x = 40
		when 4 then x = 50
		when 5 then x = 60
		when 6 then x = 70
		when 7 then x = 80
		else x = 5
		end
		local y: u64 = 0
		match b
		when 0 then y = 1
		when 1 then y = 2
		when 2 then y = 3
		when 3 then y = 4
		when 4 then y = 5
		when 5 then y = 6
		when 6 then y = 7
		when 7 then y = 8
		else y = 99
		end
		return helper_mix(x, y)
	end

	export "c" function run_all(): u64
		local i: u64 = 0
		while i < 16 do
			local expected: u64 = 100 + i * i
			if dispatch16(i) ~= expected then
				return 100 + i
			end
			i = i + 1
		end
		if dispatch16(16) ~= 9999 then return 120 end
		if dispatch16(999) ~= 9999 then return 121 end

		if dispatch_biased(9) ~= 8888 then return 200 end
		local j: u64 = 10
		while j < 28 do
			local exp_b: u64 = 1010 + (j - 10) * 11
			if dispatch_biased(j) ~= exp_b then
				return 200 + j
			end
			j = j + 1
		end
		if dispatch_biased(28) ~= 8888 then return 250 end

		local a: u64 = 0
		while a < 8 do
			local b: u64 = 0
			while b < 8 do
				local exp_d: u64 = ((a + 1) * 10) * 3 + (b + 1)
				if dispatch_dual(a, b) ~= exp_d then
					return 300 + a * 8 + b
				end
				b = b + 1
			end
			a = a + 1
		end
		if dispatch_dual(99, 99) ~= (5 * 3 + 99) then return 399 end
		return 0
	end
end
EOF

echo "=== 1. Compile with --reproducible & verify jump tables are in region text ==="
"$HYDRO" compile --reproducible "$TMP/match_obj.hydro" -o "$TMP/match_obj.asm"

grep -q 'dispatch16__jt_' "$TMP/match_obj.asm" \
	|| { echo "FAIL: dispatch16 jump table not emitted"; exit 1; }
grep -q 'dispatch_biased__jt_' "$TMP/match_obj.asm" \
	|| { echo "FAIL: dispatch_biased jump table not emitted"; exit 1; }
grep -q 'dispatch_dual__jt_' "$TMP/match_obj.asm" \
	|| { echo "FAIL: dispatch_dual jump table not emitted"; exit 1; }
if grep -q '^region rodata' "$TMP/match_obj.asm"; then
	echo "FAIL: jump tables must be emitted inside region text, not region rodata"
	exit 1
fi
echo "  PASS: jump tables emitted inline inside region text (no region rodata)"

echo "=== 2. 6-ABI contract, unemitted & pin-safety verification ==="
cat > "$TMP/check_wrap.asm" << 'EOF'
import "match_obj.asm" as m
emit m.text
EOF

"$SAPPHIRE" check \
	--target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 \
	--contracts --check-unemitted --std-pin --pin-safe \
	-I "$TMP" "$TMP/check_wrap.asm"
echo "  PASS: 6-ABI check passed with 0 violations, 0 unproven, 0 findings"

echo "=== 3. Assemble --emit obj across all 6 ABIs + llvm-readobj verification ==="
cat > "$TMP/match_lib.asm" << 'EOF'
import "match_obj.asm" as m

export dispatch16, function
export dispatch_biased, function
export dispatch_dual, function
export run_all, function

region text, exec, align=16
dispatch16:
	do
		tail_invoke m.dispatch16
	end
dispatch_biased:
	do
		tail_invoke m.dispatch_biased
	end
dispatch_dual:
	do
		tail_invoke m.dispatch_dual
	end
run_all:
	do
		tail_invoke m.run_all
	end
	emit m.text
end
EOF

ALL_ABIS=(sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64)
for abi in "${ALL_ABIS[@]}"; do
	case "$abi" in
		win64_*) ext="obj" ;;
		*)       ext="o"   ;;
	esac
	# 3a. Direct --emit obj of the Hydro-generated .asm
	raw_obj="$TMP/match_raw_${abi}.${ext}"
	"$SAPPHIRE" build --target "$abi" --emit obj "$TMP/match_obj.asm" -o "$raw_obj"
	[ -s "$raw_obj" ] || { echo "FAIL: empty raw object for $abi"; exit 1; }

	# 3b. C-ABI exported --emit obj wrapper (used for linking & execution below)
	obj="$TMP/match_${abi}.${ext}"
	"$SAPPHIRE" build --target "$abi" --emit obj -I "$TMP" "$TMP/match_lib.asm" -o "$obj"
	sz="$(wc -c < "$obj")"
	[ "$sz" -gt 0 ] || { echo "FAIL: empty object for $abi"; exit 1; }
	ro="$TMP/readobj_${abi}.txt"
	llvm-readobj --file-header --sections --symbols "$obj" > "$ro"

	case "$abi" in
		sysv_x64)
			grep -q "Format: elf64-x86-64" "$ro" || { echo "FAIL: $abi not elf64-x86-64"; exit 1; }
			grep -q "Type: Relocatable" "$ro" || { echo "FAIL: $abi not Relocatable"; exit 1; }
			grep -q "Name: dispatch16" "$ro" || { echo "FAIL: $abi missing dispatch16"; exit 1; }
			grep -q "Name: run_all" "$ro" || { echo "FAIL: $abi missing run_all"; exit 1; }
			;;
		aapcs64)
			grep -q "Format: elf64-littleaarch64" "$ro" || { echo "FAIL: $abi not elf64-littleaarch64"; exit 1; }
			grep -q "Type: Relocatable" "$ro" || { echo "FAIL: $abi not Relocatable"; exit 1; }
			grep -q "Name: dispatch16" "$ro" || { echo "FAIL: $abi missing dispatch16"; exit 1; }
			grep -q "Name: run_all" "$ro" || { echo "FAIL: $abi missing run_all"; exit 1; }
			;;
		darwin_x64|darwin_a64)
			grep -q "Format: Mach-O" "$ro" || { echo "FAIL: $abi not Mach-O"; exit 1; }
			grep -q "FileType: Relocatable" "$ro" || { echo "FAIL: $abi not MH_OBJECT Relocatable"; exit 1; }
			grep -q "Name: _dispatch16" "$ro" || { echo "FAIL: $abi missing _dispatch16"; exit 1; }
			grep -q "Name: _run_all" "$ro" || { echo "FAIL: $abi missing _run_all"; exit 1; }
			;;
		win64_x64|win64_a64)
			grep -q "Format: COFF" "$ro" || { echo "FAIL: $abi not COFF"; exit 1; }
			grep -q "Name: .text" "$ro" || { echo "FAIL: $abi missing .text"; exit 1; }
			grep -q "Name: dispatch16" "$ro" || { echo "FAIL: $abi missing dispatch16"; exit 1; }
			grep -q "Name: run_all" "$ro" || { echo "FAIL: $abi missing run_all"; exit 1; }
			;;
	esac
	echo "  PASS: --emit obj $abi -> ${sz} bytes (llvm-readobj verified)"
done

echo "=== 4. Link & execute --emit obj on native sysv_x64 & QEMU aapcs64 ==="
cat > "$TMP/driver.c" << 'EOF'
#include <stdint.h>
#include <stdio.h>

extern uint64_t dispatch16(uint64_t k);
extern uint64_t dispatch_biased(uint64_t k);
extern uint64_t dispatch_dual(uint64_t a, uint64_t b);
extern uint64_t run_all(void);

int main(void) {
	uint64_t rc = run_all();
	if (rc != 0) {
		fprintf(stderr, "FAIL: run_all() returned %llu\n", (unsigned long long)rc);
		return 1;
	}
	for (uint64_t i = 0; i < 16; i++) {
		uint64_t got = dispatch16(i);
		uint64_t exp = 100 + i * i;
		if (got != exp) {
			fprintf(stderr, "FAIL: dispatch16(%llu) = %llu, expected %llu\n",
				(unsigned long long)i, (unsigned long long)got, (unsigned long long)exp);
			return 2;
		}
	}
	if (dispatch16(42) != 9999) {
		fprintf(stderr, "FAIL: dispatch16(42) != 9999\n");
		return 3;
	}
	for (uint64_t j = 10; j < 28; j++) {
		uint64_t got = dispatch_biased(j);
		uint64_t exp = 1010 + (j - 10) * 11;
		if (got != exp) {
			fprintf(stderr, "FAIL: dispatch_biased(%llu) = %llu, expected %llu\n",
				(unsigned long long)j, (unsigned long long)got, (unsigned long long)exp);
			return 4;
		}
	}
	if (dispatch_biased(0) != 8888 || dispatch_biased(28) != 8888) {
		fprintf(stderr, "FAIL: dispatch_biased else arm mismatch\n");
		return 5;
	}
	if (dispatch_dual(7, 7) != 80 * 3 + 8 || dispatch_dual(0, 0) != 10 * 3 + 1) {
		fprintf(stderr, "FAIL: dispatch_dual mismatch\n");
		return 6;
	}
	return 0;
}
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	$CLANG -O2 "$TMP/driver.c" "$TMP/match_sysv_x64.o" -o "$TMP/test_x64"
	"$TMP/test_x64"
	echo "  PASS: sysv_x64 linked & executed all dense match arms accurately"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$A64_CC" -O2 "$TMP/driver.c" "$TMP/match_aapcs64.o" -o "$TMP/test_a64"
	run_a64 "$TMP/test_a64"
	echo "  PASS: aapcs64 linked & executed all dense match arms accurately via QEMU"
fi

echo "PASS: tests/hydro/test_match_obj.sh"
