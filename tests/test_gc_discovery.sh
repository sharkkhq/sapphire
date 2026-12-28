#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

KY="${SAPPHIRE:-./sapphire}"
D="build/gc-discovery-test-$$"
mkdir -p "$D"
trap 'rm -rf "$D"' EXIT

{
	for n in $(seq 0 31); do
		printf 'region part%s, alloc, exec, align=4\n' "$n"
		printf 'live_%s:\n' "$n"
		printf '\tdo\n\t\tret\n\tend\n'
		printf 'dead_%s:\n\tfill 32, 0xCC\n' "$n"
		printf 'table_%s:\n\tbyte 0x%02x\n' "$n" "$n"
		printf 'deadtable_%s:\n\tfill 32, 0xDD\nend\n' "$n"
	done
} > "$D/lib.asm"

for order in forward reverse; do
	{
		printf 'import "lib.asm" as lib\nexport entry, function\nregion text, alloc, exec\nentry:\n\tdo\n'
		for n in $(seq 0 31); do printf '\t\tinvoke lib.live_%s\n' "$n"; done
		printf '\t\tret\n\tend\nend\nregion data, alloc, write\n'
		for n in $(seq 0 31); do printf '\tqword lib.table_%s\n' "$n"; done
		printf 'end\n'
		if [ "$order" = forward ]; then indices=$(seq 0 31); else indices=$(seq 31 -1 0); fi
		for n in $indices; do
			printf 'region part%s, alloc, exec, align=4\n\temit lib.part%s\nend\n' "$n" "$n"
		done
	} > "$D/$order.asm"
	for target in sysv_x64 aapcs64; do
		"$KY" build --target "$target" --emit obj --no-prune --map "$D/$order-$target-full.map" "$D/$order.asm" -o "$D/$order-$target-full.o"
		"$KY" build --target "$target" --emit obj --prune --map "$D/$order-$target.map" "$D/$order.asm" -o "$D/$order-$target.o"
		for n in $(seq 0 31); do
			grep -q "lib\.live_$n\$" "$D/$order-$target.map"
			grep -q "lib\.table_$n\$" "$D/$order-$target.map"
			grep -q "lib\.dead_$n\$" "$D/$order-$target-full.map"
			grep -q "lib\.deadtable_$n\$" "$D/$order-$target-full.map"
			if grep -E "lib\.dead(table)?_$n\$" "$D/$order-$target.map"; then
				echo "unexpected retained symbol in $order-$target.map" >&2
				exit 1
			fi
		done
		[ "$(wc -c < "$D/$order-$target.o")" -lt "$(wc -c < "$D/$order-$target-full.o")" ]
	done
done

# Root assertions on either side of a removed suffix use the compacted boundary,
# not the next surviving statement's index or an imported assertion's owner.
cat > "$D/boundary.asm" <<'EOF'
import "lib.asm" as lib
assert $ == 0
qword lib.table_0
emit lib.part0
assert $ == 9
byte 0x55
assert $ == 10
EOF
"$KY" build --no-cache --target sysv_x64 --prune "$D/boundary.asm" -o "$D/boundary.bin"
[ "$(wc -c < "$D/boundary.bin")" -eq 10 ]

echo 'PASS: GC discovery, assertion boundaries and object compaction across 32 emitted regions and both orders'
