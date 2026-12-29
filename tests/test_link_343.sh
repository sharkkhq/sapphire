#!/usr/bin/env bash
# Dedicated regression suite for #343: manual placement must not hide reachable
# dependencies from link planning (explicit regions are traversed, not re-placed).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sapphire_link_343.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
PASS=0
pass() { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $*" >&2; exit 1; }
[ -x "$SAPPHIRE" ] || fail "sapphire binary not executable: $SAPPHIRE"

hex_of() { od -An -tx1 -v "$1" | tr -d ' \n'; }
count_hex() { printf '%s' "$1" | grep -o "$2" | wc -l; }

echo "=== 1. Emit crc.text before linking crc.hash ==="
D1="$TMP/crc"; mkdir -p "$D1"
cat > "$D1/manual.asm" <<'ASM'
import "std/hash/crc32c.hydro" as crc
emit crc.text
link crc.hash as image
emit image.text
emit image.rodata
ASM
cat > "$D1/planned.asm" <<'ASM'
import "std/hash/crc32c.hydro" as crc
link crc.hash as image
emit image.text
emit image.rodata
ASM
for tgt in sysv_x64 aapcs64; do
	if ! (cd "$ROOT" && "$SAPPHIRE" check -t "$tgt" "$D1/manual.asm") > "$D1/check_${tgt}.log" 2>&1; then
		cat "$D1/check_${tgt}.log" >&2
		fail "$tgt: check rejected manual crc.text placement before link"
	fi
	grep -Fq "2 proven, 0 violated, 0 unproven, 0 findings" "$D1/check_${tgt}.log" || \
		fail "$tgt: unexpected check summary for crc reproducer"
	(cd "$D1" && "$SAPPHIRE" build --target "$tgt" manual.asm -o "manual_${tgt}.bin" --link-report "rep_${tgt}.txt")
	(cd "$D1" && "$SAPPHIRE" build --target "$tgt" --prune manual.asm -o "manual_${tgt}_p.bin" --link-report "repp_${tgt}.txt")
	(cd "$D1" && "$SAPPHIRE" build --target "$tgt" planned.asm -o "planned_${tgt}.bin")
	cmp -s "$D1/manual_${tgt}.bin" "$D1/planned_${tgt}.bin" || \
		fail "$tgt: manual crc.text placement changed linked bytes"
	cmp -s "$D1/manual_${tgt}.bin" "$D1/manual_${tgt}_p.bin" || \
		fail "$tgt: --prune changed crc reproducer bytes"
	for rep in "$D1/rep_${tgt}.txt" "$D1/repp_${tgt}.txt"; do
		grep -Fq "region crc.text owner=crc (" "$rep" || fail "$tgt: report missing explicit crc.text owner"
		grep -Eq 'region crc\.text .* status=explicit' "$rep" || fail "$tgt: crc.text not reported explicit"
		grep -Eq 'region crc\.rodata owner=crc \([^)]*crc32c\.hydro\) section=rodata status=planned' "$rep" || \
			fail "$tgt: report missing planned crc.rodata table"
		grep -Fq "path=root hash -> crc.text -> crc.rodata" "$rep" || \
			fail "$tgt: report missing explicit-owner inclusion path to table"
	done
done
pass "crc.text placed manually is traversed to crc.rodata on both ABIs, with and without --prune"

echo "=== 2. Larger spk reproducer on both ABIs, with and without pruning ==="
D2="$TMP/spk"; mkdir -p "$D2"
cat > "$D2/main.asm" <<'ASM'
import "std/storage/spk.hydro" as spk
emit spk.text
link spk.spk_validate as image
emit image.text
emit image.rodata
ASM
for tgt in sysv_x64 aapcs64; do
	(cd "$D2" && "$SAPPHIRE" build --target "$tgt" main.asm -o "out_${tgt}.bin" --link-report "rep_${tgt}.txt")
	(cd "$D2" && "$SAPPHIRE" build --target "$tgt" --prune main.asm -o "out_${tgt}_p.bin" --link-report "repp_${tgt}.txt")
	for rep in "$D2/rep_${tgt}.txt" "$D2/repp_${tgt}.txt"; do
		grep -Eq 'region spk\.decode owner=spk .* status=explicit' "$rep" || fail "$tgt: nested spk.decode not reported explicit"
		# corphish.text explicitly places crc32c.text, but not the table it references.
		grep -Eq 'region crc32c\.text owner=crc32c \([^)]*crc32c\.hydro\) .*status=explicit' "$rep" || \
			fail "$tgt: spk report missing explicit crc32c dependency"
		grep -Eq 'region crc32c\.rodata .*section=rodata status=planned .*crc32c\.text -> crc32c\.rodata' "$rep" || \
			fail "$tgt: spk report missing planned crc32c table"
		grep -Eq 'region xxh\.rodata owner=xxh \([^)]*xxhash\.hydro\) section=rodata status=planned' "$rep" || \
			fail "$tgt: spk report missing planned rodata table"
	done
done
pass "spk manual region placement resolves the full dependency graph on both ABIs with and without --prune"

echo "=== 3. Nested emits inside an explicitly placed region ==="
D3="$TMP/nested"; mkdir -p "$D3"
cat > "$D3/shared.asm" <<'ASM'
region rodata
shared_tbl:
	qword 0x0123456789abcdef
end
ASM
cat > "$D3/nest.asm" <<'ASM'
import "shared.asm" as sh
region rodata
nest_tbl:
	dword 0x55667788
end
region text
child_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, sh.shared_tbl
			addr.near @a0, nest_tbl
			r0 = 3
		end
		ret
	end
end
ASM
cat > "$D3/parent.asm" <<'ASM'
import "nest.asm" as n
region empty
end
region text
parent_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			r0 = 4
		end
		ret
	end
	emit n.text
	emit empty
end
ASM
cat > "$D3/main.asm" <<'ASM'
import "parent.asm" as q
emit q.text
link q.parent_fn as image
emit image.text
emit image.rodata
ASM
for tgt in sysv_x64 aapcs64; do
	(cd "$D3" && "$SAPPHIRE" build --target "$tgt" --no-prune main.asm -o "out_${tgt}.bin" --link-report "rep_${tgt}.txt")
	(cd "$D3" && "$SAPPHIRE" build --target "$tgt" --prune main.asm -o "out_${tgt}_p.bin" --link-report "repp_${tgt}.txt")
	for rep in "$D3/rep_${tgt}.txt" "$D3/repp_${tgt}.txt"; do
		grep -Eq 'region q\.text .* status=explicit' "$rep" || fail "$tgt: nested parent q.text not explicit"
		grep -Eq 'region q\.empty .* status=explicit' "$rep" || fail "$tgt: trailing empty edge missing"
		grep -Eq 'region n\.text .* status=explicit' "$rep" || fail "$tgt: nested child n.text not explicit"
		grep -Fq "region n.rodata owner=n" "$rep" || fail "$tgt: nested child rodata dependency missing"
		grep -Fq "region sh.rodata owner=sh" "$rep" || fail "$tgt: nested shared rodata dependency missing"
		grep -Fq "path=root parent_fn -> q.text -> n.text -> n.rodata" "$rep" || \
			fail "$tgt: nested inclusion path missing explicit owners"
	done
	hex="$(hex_of "$D3/out_${tgt}.bin")"
	[ "$(count_hex "$hex" 'efcdab8967452301')" -eq 1 ] || \
		fail "$tgt: nested shared table emitted more than once"
done
cat > "$D3/child.asm" <<'ASM'
import "parent.asm" as q
import "nest.asm" as n
emit q.text
link n.child_fn as image
emit image.text
emit image.rodata
ASM
for tgt in sysv_x64 aapcs64; do
	(cd "$D3" && "$SAPPHIRE" build -t "$tgt" --prune child.asm -o child.bin --link-report child.txt)
	grep -Fq 'path=root child_fn -> n.text -> n.rodata' "$D3/child.txt" || fail "$tgt: nested root lost its defining owner"
	if grep -Fq 'region q.text' "$D3/child.txt"; then fail "$tgt: nested root pulled in its wrapper"; fi
done
pass "nested emits under a manual region traverse their dependencies without duplicate placement"

echo "=== 4. Shared dependency reached by both manual and planned code ==="
D4="$TMP/shared"; mkdir -p "$D4"
cat > "$D4/shared.asm" <<'ASM'
region rodata
shared_tbl:
	qword 0x0123456789abcdef
end
ASM
cat > "$D4/man.asm" <<'ASM'
import "shared.asm" as sh
region text
manual_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, sh.shared_tbl
			r0 = 1
		end
		ret
	end
end
ASM
cat > "$D4/plan.asm" <<'ASM'
import "shared.asm" as sh
import "man.asm" as m
region text
plan_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, sh.shared_tbl
			invoke m.manual_fn
			r0 = 2
		end
		ret
	end
end
ASM
cat > "$D4/main.asm" <<'ASM'
import "plan.asm" as p
import "man.asm" as m
emit m.text
link p.plan_fn as image
emit image.text
emit image.rodata
ASM
for tgt in sysv_x64 aapcs64; do
	(cd "$D4" && "$SAPPHIRE" build --target "$tgt" main.asm -o "out_${tgt}.bin" --link-report "rep_${tgt}.txt")
	(cd "$D4" && "$SAPPHIRE" build --target "$tgt" --prune main.asm -o "out_${tgt}_p.bin" --link-report "repp_${tgt}.txt")
	for rep in "$D4/rep_${tgt}.txt" "$D4/repp_${tgt}.txt"; do
		grep -Fq "region m.text owner=m" "$rep" || fail "$tgt: shared report missing explicit owner m.text"
		grep -Eq 'region m\.text .* status=explicit' "$rep" || fail "$tgt: m.text not reported explicit"
		grep -Fq "region sh.rodata owner=sh" "$rep" || fail "$tgt: shared rodata missing from report"
		grep -Eq 'region sh\.rodata .* dedup=[1-9]' "$rep" || fail "$tgt: shared rodata not deduplicated"
	done
	for bin in "$D4/out_${tgt}.bin" "$D4/out_${tgt}_p.bin"; do
		hex="$(hex_of "$bin")"
		[ "$(count_hex "$hex" 'efcdab8967452301')" -eq 1 ] || \
			fail "$tgt: shared table emitted more than once ($bin)"
	done
done
pass "shared manual/planned dependency is deduplicated and emitted exactly once on both ABIs"

echo "=== 5. Ambiguous dependency from an explicit owner is diagnosed, not guessed ==="
D5="$TMP/diag"; mkdir -p "$D5"
cat > "$D5/bad.asm" <<'ASM'
region text
bad_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, weird
			r0 = 0
		end
		ret
	end
end
region misc
weird:
	byte 1
end
ASM
cat > "$D5/main.asm" <<'ASM'
import "bad.asm" as b
emit b.text
link b.bad_fn as image
emit image.text
ASM
for tgt in sysv_x64 aapcs64; do
	if "$SAPPHIRE" build -t "$tgt" "$D5/main.asm" -o "$D5/out_${tgt}.bin" 2> "$D5/err_${tgt}"; then
		fail "$tgt: ambiguous dependency of an explicit region was accepted"
	fi
	grep -Fq "region 'b.misc' has no unambiguous section class" "$D5/err_${tgt}" || \
		fail "$tgt: ambiguous dependency diagnostic missing region guidance"
	grep -Fq "path=root bad_fn -> b.text -> b.misc" "$D5/err_${tgt}" || \
		fail "$tgt: ambiguous dependency diagnostic missing explicit owner inclusion path"
done
pass "ambiguous dependency of an explicit owner is diagnosed with its inclusion path on both ABIs"

echo "=== 6. Zero-byte imports and unrelated manual layout stay untouched ==="
D6="$TMP/layout"; mkdir -p "$D6"
cat > "$D6/unrelated.asm" <<'ASM'
region text
unused_fn:
	byte 0xEE
end
ASM
cat > "$D6/app.asm" <<'ASM'
region text
app_fn:
	byte 0x42
end
ASM
cat > "$D6/main.asm" <<'ASM'
import "std/hash/crc32c.hydro" as crc
import "unrelated.asm" as un
import "app.asm" as app
emit un.text
link app.app_fn as image
emit image.text
ASM
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 --no-prune main.asm -o out.bin --link-report rep.txt)
[ "$(hex_of "$D6/out.bin")" = ee42 ] || fail "unrelated manual layout changed"
grep -Fq "region app.text owner=app" "$D6/rep.txt" || fail "planned region missing in unrelated-layout test"
if grep -q "region un\." "$D6/rep.txt"; then fail "unrelated manual region leaked into link report"; fi
if grep -q "region crc\." "$D6/rep.txt"; then fail "zero-byte import leaked into link report"; fi
grep -Fq "path=root app_fn -> app.text" "$D6/rep.txt" || fail "unexpected inclusion path in unrelated-layout test"
# crc32c imported with zero bytes must not emit anything.
cat > "$D6/zero.asm" <<'ASM'
import "std/hash/crc32c.hydro" as crc
ASM
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 zero.asm -o zero.bin)
[ "$(wc -c < "$D6/zero.bin")" -eq 0 ] || fail "zero-byte import no longer emits zero bytes"
pass "zero-byte imports and unrelated manual layout remain isolated"

echo "=== Results: $PASS passed ==="
