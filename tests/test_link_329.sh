#!/usr/bin/env bash
# Dedicated regression suite for #329: opt-in transitive link plans from entry
# symbols (`link ... as <image>`, `emit image.{text,rodata,data,bss}`).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/sapphire_link_329.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
PASS=0
pass() { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $*" >&2; exit 1; }
[ -x "$SAPPHIRE" ] || fail "sapphire binary not executable: $SAPPHIRE"

hex_of() { od -An -tx1 -v "$1" | tr -d ' \n'; }

echo "=== 1. Diamond dependencies, table-kept callback, unrelated imports, dedup, report ==="
D="$TMP/diamond"; mkdir -p "$D"
cat > "$D/shared.asm" <<'ASM'
region text
shared_entry:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			r0 = 1
		end
		ret
	end
end
region rodata
shared_const:
	dword 0x55AA55AA
end
ASM
cat > "$D/cb.asm" <<'ASM'
region text
callback:
	byte 0xCC
end
ASM
cat > "$D/unrelated.asm" <<'ASM'
region text
unused_fn:
	byte 0xEE
end
ASM
cat > "$D/liba.asm" <<'ASM'
import "shared.asm" as sh
region text
a_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, sh.shared_entry
			r0 = 2
		end
		ret
	end
end
region rodata
a_table:
	qword sh.shared_const
end
ASM
cat > "$D/libb.asm" <<'ASM'
import "shared.asm" as sh
region text
b_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, sh.shared_entry
			r0 = 3
		end
		ret
	end
end
ASM
cat > "$D/app.asm" <<'ASM'
import "liba.asm" as la
import "libb.asm" as lb
import "cb.asm" as cb
import "unrelated.asm" as un
alias table_cb = cb.callback
region text
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, table
			addr.near @a1, dvar
			addr.near @a2, buf
			addr.near @a3, la.a_table
			invoke la.a_fn
			invoke lb.b_fn
			r0 = 0
		end
		ret
	end
end
region rodata
table:
	qword table_cb
end
region data
dvar:
	dword 42
end
region bss, nobits
buf:
	reserve 16
end
ASM
cat > "$D/main.asm" <<'ASM'
import "app.asm" as app
link app.main as image
emit image.text
emit image.rodata
emit image.data
emit image.bss
ASM

for tgt in sysv_x64 aapcs64; do
	(cd "$D" && "$SAPPHIRE" build --target "$tgt" main.asm -o "out_${tgt}.bin" --link-report "rep_${tgt}.txt")
	(cd "$D" && "$SAPPHIRE" build --target "$tgt" --prune main.asm -o "out_${tgt}_prune.bin" --link-report "rep_${tgt}_prune.txt")
	(cd "$D" && "$SAPPHIRE" build --target "$tgt" main.asm -o "out_${tgt}_again.bin" --link-report "rep_${tgt}_again.txt")
	test -s "$D/out_${tgt}.bin" || fail "$tgt: empty output"
	cmp -s "$D/out_${tgt}.bin" "$D/out_${tgt}_prune.bin" || fail "$tgt: --prune changed linked bytes"
	cmp -s "$D/out_${tgt}.bin" "$D/out_${tgt}_again.bin" || fail "$tgt: non-deterministic linked bytes"
	cmp -s "$D/rep_${tgt}.txt" "$D/rep_${tgt}_again.txt" || fail "$tgt: non-deterministic link report"
	rep="$D/rep_${tgt}.txt"
	for needle in \
		"link image:" \
		"root app.main" \
		"region app.text owner=app (app.asm) section=text" \
		"region app.rodata owner=app (app.asm) section=rodata" \
		"region app.data owner=app (app.asm) section=data" \
		"region app.bss owner=app (app.asm) section=bss" \
		"region la.text" \
		"region la.rodata" \
		"region lb.text" \
		"region cb.text owner=cb (cb.asm) section=text" \
		"region sh.text" \
		"region sh.rodata" \
		"path=root main -> app.text -> app.rodata -> cb.text"; do
		grep -Fq "$needle" "$rep" || fail "$tgt: report missing '$needle'"
	done
	# Diamond shared regions are emitted once; duplicate references are counted.
	test "$(grep -c 'region sh.text ' "$rep")" -eq 1 || fail "$tgt: shared text region not deduplicated"
	test "$(grep -c 'region sh.rodata ' "$rep")" -eq 1 || fail "$tgt: shared rodata region not deduplicated"
	grep -Eq 'region sh.text .* dedup=[1-9]' "$rep" || fail "$tgt: report does not report shared dedup count"
	if grep -q "unrelated" "$rep"; then fail "$tgt: unrelated import leaked into link plan"; fi
	if grep -q "region un\." "$rep"; then fail "$tgt: unrelated module region emitted"; fi
done
pass "diamond link dedups shared regions, keeps table callback alive, omits unrelated imports, deterministic on both targets"

echo "=== 2. Adding a private dependency needs no host edit ==="
D2="$TMP/adddep"; mkdir -p "$D2"; cp "$D/app.asm" "$D/cb.asm" "$D/liba.asm" "$D/libb.asm" "$D/shared.asm" "$D/unrelated.asm" "$D2/"
cat > "$D2/app.asm" <<'ASM'
import "liba.asm" as la
import "cb.asm" as cb
import "unrelated.asm" as un
alias table_cb = cb.callback
region text
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, table
			addr.near @a1, dvar
			addr.near @a2, buf
			addr.near @a3, la.a_table
			invoke la.a_fn
			r0 = 0
		end
		ret
	end
end
region rodata
table:
	qword table_cb
end
region data
dvar:
	dword 42
end
region bss, nobits
buf:
	reserve 16
end
ASM
cat > "$D2/main.asm" <<'ASM'
import "app.asm" as app
link app.main as image
emit image.text
emit image.rodata
emit image.data
emit image.bss
ASM
(cd "$D2" && "$SAPPHIRE" build --target sysv_x64 main.asm -o before.bin --link-report before.txt)
cp "$D2/app.asm" "$D2/app_before_ref.asm"
# Replace app with the version that also calls libb (host main.asm untouched).
cp "$D/app.asm" "$D2/app.asm"
(cd "$D2" && "$SAPPHIRE" build --target sysv_x64 main.asm -o after.bin --link-report after.txt)
if grep -q "region lb.text" "$D2/before.txt"; then fail "unexpected lb.text before adding dependency"; fi
grep -Fq "region lb.text" "$D2/after.txt" || fail "added private dependency missing from plan"
if cmp -s "$D2/before.bin" "$D2/after.bin"; then fail "added dependency did not change image bytes"; fi
pass "host root unchanged while private dependency appears transitively"

echo "=== 3. Additional roots (comma list) include registration tables ==="
D3="$TMP/multi"; mkdir -p "$D3"
cat > "$D3/cb2.asm" <<'ASM'
region text
callback2:
	byte 0xD2
end
ASM
cat > "$D3/w.asm" <<'ASM'
import "cb2.asm" as cb2
region text
main:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			r0 = 0
		end
		ret
	end
end
region rodata
regtab:
	qword tab_cb
end
alias tab_cb = cb2.callback2
ASM
cat > "$D3/main.asm" <<'ASM'
import "w.asm" as w
link w.main, w.regtab as image
emit image.text
emit image.rodata
ASM
(cd "$D3" && "$SAPPHIRE" build --target sysv_x64 main.asm -o multi.bin --link-report multi.txt)
grep -Fq "root w.regtab" "$D3/multi.txt" || fail "second root missing from report"
grep -Fq "region cb2.text" "$D3/multi.txt" || fail "registration table callback not kept alive by additional root"
pass "comma-separated additional roots keep table callbacks alive"

echo "=== 4. Active target branches are followed ==="
D4="$TMP/targets"; mkdir -p "$D4"
cat > "$D4/xm.asm" <<'ASM'
region text
x86_entry:
	byte 0x86
end
ASM
cat > "$D4/am.asm" <<'ASM'
region text
a64_entry:
	byte 0xA6
end
ASM
cat > "$D4/t.asm" <<'ASM'
import "xm.asm" as xm
import "am.asm" as am
if_arch x86
region text
entry:
	lea rax, [rel table]
	ret
end
region rodata
table:
	qword xm.x86_entry
end
else
region text
entry:
	adr x0, table
	ret
end
region rodata
table:
	qword am.a64_entry
end
end
ASM
cat > "$D4/main.asm" <<'ASM'
import "t.asm" as t
link t.entry as image
emit image.text
emit image.rodata
ASM
(cd "$D4" && "$SAPPHIRE" build --target sysv_x64 main.asm -o x64.bin --link-report x64.txt && "$SAPPHIRE" build --target aapcs64 main.asm -o a64.bin --link-report a64.txt)
grep -Fq "region xm.text" "$D4/x64.txt" || fail "sysv_x64 active target branch missing"
if grep -q "region am.text" "$D4/x64.txt"; then fail "inactive a64 module leaked into sysv_x64 plan"; fi
grep -Fq "region am.text" "$D4/a64.txt" || fail "aapcs64 active target branch missing"
if grep -q "region xm.text" "$D4/a64.txt"; then fail "inactive x86 module leaked into aapcs64 plan"; fi
case "$(hex_of "$D4/x64.bin")" in *86*) ;; *) fail "sysv_x64 output missing x86 callback byte";; esac
case "$(hex_of "$D4/a64.bin")" in *a6*) ;; *) fail "aapcs64 output missing a64 callback byte";; esac
pass "link planning follows active if_arch statements per target"

echo "=== 5. Region alignment and explicit manual placement ==="
D5="$TMP/align"; mkdir -p "$D5"
cat > "$D5/w.asm" <<'ASM'
region text
main:
	byte 0x11
end
region rodata, align=16
val:
	dword 0x22446688
end
ASM
cat > "$D5/main.asm" <<'ASM'
import "w.asm" as w
link w.main, w.val as image
emit image.text
emit image.rodata
ASM
(cd "$D5" && "$SAPPHIRE" build --target sysv_x64 main.asm -o align.bin)
[ "$(wc -c < "$D5/align.bin")" -eq 20 ] || fail "aligned rodata placement produced wrong size"
[ "$(hex_of "$D5/align.bin")" = "1100000000000000000000000000000088664422" ] || fail "aligned rodata bytes wrong: $(hex_of "$D5/align.bin")"
pass "planned region alignment is preserved on emit"

echo "=== 6. Diagnostics + explicit placement for unclassified/parameterized regions ==="
D6="$TMP/diag"; mkdir -p "$D6"
cat > "$D6/w.asm" <<'ASM'
region text
wmain:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, weird_sym
			r0 = 0
		end
		ret
	end
end
region misc
weird_sym:
	byte 1
end
ASM
cat > "$D6/main.asm" <<'ASM'
import "w.asm" as w
link w.wmain as image
emit image.text
ASM
cat > "$D6/manual.asm" <<'ASM'
import "w.asm" as w
link w.wmain as image
emit w.misc
emit image.text
ASM
cat > "$D6/missing.asm" <<'ASM'
import "w.asm" as w
link w.missing as image
emit image.text
ASM
cat > "$D6/c.asm" <<'ASM'
region text
cmain:
	byte 0
end
ASM
cat > "$D6/badsection.asm" <<'ASM'
import "c.asm" as c
link c.cmain as image
emit image.bogus
ASM
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 main.asm -o diag.bin 2> uncls.err) && fail "unclassified region unexpectedly accepted"
grep -Fq "w.misc" "$D6/uncls.err" || fail "unclassified diagnostic missing region name"
grep -Fq "no unambiguous section class" "$D6/uncls.err" || fail "unclassified diagnostic missing guidance"
grep -Fq "w.asm:" "$D6/uncls.err" || fail "unclassified diagnostic missing source location"
grep -Fq "path=root wmain" "$D6/uncls.err" || fail "unclassified diagnostic missing root path"
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 manual.asm -o manual.bin --link-report manual.txt)
grep -Fq "region w.misc" "$D6/manual.txt" || fail "explicitly placed region missing from report"
grep -Fq "status=explicit" "$D6/manual.txt" || fail "explicit placement status missing from report"
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 missing.asm -o miss.bin 2> missing.err) && fail "missing root unexpectedly accepted"
grep -Fq "w.missing" "$D6/missing.err" || fail "missing root diagnostic missing symbol"
grep -Fq "unresolved reference" "$D6/missing.err" || fail "missing root diagnostic missing wording"
grep -Fq "missing.asm:" "$D6/missing.err" || fail "missing root diagnostic missing source location"
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 badsection.asm -o badsec.bin 2> badsec.err) && fail "unknown image section unexpectedly accepted"
grep -Fq "unknown link image section" "$D6/badsec.err" || fail "bad section diagnostic missing wording"
# Parameterized region requires explicit emit with arguments.
cat > "$D6/p.asm" <<'ASM'
region text
pmain:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			addr.near @a0, ptab
			r0 = 0
		end
		ret
	end
end
region fmt(x=1)
ptab:
	dword x
end
ASM
cat > "$D6/param.asm" <<'ASM'
import "p.asm" as p
link p.pmain as image
emit image.rodata
ASM
(cd "$D6" && "$SAPPHIRE" build --target sysv_x64 param.asm -o param.bin 2> param.err) && fail "parameterized region unexpectedly auto-placed"
grep -Fq "parameterized region 'p.fmt'" "$D6/param.err" || fail "parameterized diagnostic missing region"
grep -Fq "path=root pmain -> p.text -> p.fmt" "$D6/param.err" || fail "parameterized diagnostic missing path"
pass "unclassified, unresolved, unknown-section and parameterized diagnostics carry locations and root paths"

echo "=== 7. Startup preservation (#252) with linked image and --prune ==="
D7="$TMP/startup"; mkdir -p "$D7"
cat > "$D7/app.asm" <<'ASM'
region text
main:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			r0 = 7
		end
		ret
	end
end
ASM
cat > "$D7/main.asm" <<'ASM'
import "std/host_exe.asm" as exe
import "app.asm" as app
org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=_end, mem_end=_end)
_start:
	do
		frame save abi.lr, align 16
			invoke app.main
		end
		if_arch x86
			mov edi, eax
			mov eax, 60
			syscall
		else
			mov x8, 93
			svc 0
		end
	end
link app.main as image
emit image.text
align exe.PAGE_SIZE
_end:
emit exe.footer
ASM
for tgt in sysv_x64 aapcs64; do
	(cd "$D7" && "$SAPPHIRE" build --target "$tgt" main.asm -o "out_${tgt}.bin" --link-report "rep_${tgt}.txt")
	(cd "$D7" && "$SAPPHIRE" build --target "$tgt" --prune main.asm -o "out_${tgt}_p.bin" --link-report "rep_${tgt}_p.txt")
	cmp -s "$D7/out_${tgt}.bin" "$D7/out_${tgt}_p.bin" || fail "$tgt: --prune changed startup+link image bytes"
	grep -Fq "region app.text" "$D7/rep_${tgt}_p.txt" || fail "$tgt: pruned plan lost app.text"
done
[ "$(head -c4 "$D7/out_sysv_x64_p.bin" | od -An -tx1 | tr -d ' \n')" = "7f454c46" ] || fail "sysv_x64 startup header lost"
if [ "$(uname -m)" = "x86_64" ]; then
	chmod +x "$D7/out_sysv_x64_p.bin"
	set +e
	"$D7/out_sysv_x64_p.bin"
	rc=$?
	set -e
	[ "$rc" -eq 7 ] || fail "startup+link binary exited $rc, expected 7"
fi
pass "startup header/footer and linked entry roots survive --prune (#252)"

echo "=== 8. Local roots and mandatory placement ==="
cat > "$TMP/local.asm" <<'ASM'
region text
main:
	qword message
end
region rodata
message:
	byte 42
end
link main as image
emit image.text
ASM
if "$SAPPHIRE" build -t sysv_x64 "$TMP/local.asm" -o "$TMP/local" 2> "$TMP/omitted"; then
	fail "accepted a link plan with missing rodata placement"
fi
grep -Fq 'has no placement' "$TMP/omitted" || fail "missing placement diagnostic"
grep -Fq 'path=root main -> local.text -> local.rodata' "$TMP/omitted" || fail "missing inclusion path"
printf 'emit image.rodata\n' >> "$TMP/local.asm"
"$SAPPHIRE" build -t sysv_x64 "$TMP/local.asm" -o "$TMP/local"
[ "$(hex_of "$TMP/local")" = '08000000000000002a' ] || fail "root-module region not placed"
pass "bare roots include local regions and fail closed on omitted placement"

cp "$TMP/local.asm" "$TMP/original"
for report in "$TMP/./local.asm" "$TMP/local"; do
	if "$SAPPHIRE" build -t sysv_x64 "$TMP/local.asm" -o "$TMP/local" --link-report "$report" 2> "$TMP/conflict"; then
		fail "accepted a link report that overwrites an input or output"
	fi
	grep -q -- '--link-report must be distinct' "$TMP/conflict" || fail "missing report path diagnostic"
done
cmp "$TMP/original" "$TMP/local.asm"
printf 'import "%s/c.asm" as image\nlink image.cmain as image\n' "$D6" > "$TMP/clash.asm"
if "$SAPPHIRE" build -t sysv_x64 "$TMP/clash.asm" -o "$TMP/clash" 2> "$TMP/conflict"; then
	fail "accepted an ambiguous plan name"
fi
grep -q 'conflicts with an imported module' "$TMP/conflict" || fail "missing plan name diagnostic"

echo "=== Results: $PASS passed ==="
