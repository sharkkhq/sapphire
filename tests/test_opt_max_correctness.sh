#!/usr/bin/env bash
set -euo pipefail

SAP="${SAPPHIRE:-./sapphire}"
DEFOGGER="${DEFOGGER:-./defogger}"
HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	HOST_ABI="aapcs64"
else
	HOST_ABI="sysv_x64"
fi

TMP="$(mktemp -d /tmp/sapphire_opt_max_correctness.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  PASS: $1"; }
bad() { fail=$((fail + 1)); echo "  FAIL: $1" >&2; }

echo "=== Sapphire --opt max Correctness & Hardening Suite (host=$HOST_ABI) ==="

# ---------------------------------------------------------------------------
# 1. Positive + negative boundary assertions after inlined calls (all 6 ABIs)
# ---------------------------------------------------------------------------
cat > "$TMP/boundary_pos.asm" <<'EOF'
entry:
	do
		invoke leaf
	end
assert $ == after_call
after_call:
	do
		ret
	end
leaf:
	do
		let result @ abi.ret0
		result = 42
		result += 7
		ret
	end
EOF
sed 's/assert \$ == after_call/assert \$ < after_call/' "$TMP/boundary_pos.asm" > "$TMP/boundary_neg.asm"

b_ok=1
for t in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	for o in none safe max; do
		if ! "$SAP" build --no-cache -t "$t" --opt "$o" "$TMP/boundary_pos.asm" -o "$TMP/bp_${t}_${o}" 2>/dev/null; then
			bad "boundary positive failed ($t $o)"
			b_ok=0
		fi
		if "$SAP" build --no-cache -t "$t" --opt "$o" "$TMP/boundary_neg.asm" -o "$TMP/bn_${t}_${o}" 2>/dev/null; then
			bad "boundary negative unexpectedly passed ($t $o)"
			b_ok=0
		fi
	done
done
[ "$b_ok" -eq 1 ] && ok "boundary assertions (positive + negative) across 6 ABIs x 3 opt levels"

# ---------------------------------------------------------------------------
# 2. Object-mode assertions (--emit obj): false assert & inlined boundary
# ---------------------------------------------------------------------------
cat > "$TMP/obj_false.asm" <<'EOF'
export entry, function
region text, alloc, exec
	entry:
		do
			ret
		end
	assert 0 == 1
end
EOF

cat > "$TMP/obj_boundary_pos.asm" <<'EOF'
export entry, function
region text, alloc, exec
	entry:
		do
			invoke leaf
		end
	assert $ == after_call
	after_call:
		do
			ret
		end
	leaf:
		do
			let result @ abi.ret0
			result = 42
			result += 7
			ret
		end
end
EOF
sed 's/assert \$ == after_call/assert \$ < after_call/' "$TMP/obj_boundary_pos.asm" > "$TMP/obj_boundary_neg.asm"

obj_ok=1
for t in sysv_x64 aapcs64; do
	for o in none safe max; do
		if "$SAP" build --no-cache --emit obj -t "$t" --opt "$o" "$TMP/obj_false.asm" -o "$TMP/of_${t}_${o}.o" 2>"$TMP/of.err"; then
			bad "object assert 0 == 1 unexpectedly passed ($t $o)"
			obj_ok=0
		elif ! grep -q "assertion failed" "$TMP/of.err"; then
			bad "object assert 0 == 1 failed without 'assertion failed' ($t $o)"
			obj_ok=0
		fi
		if ! "$SAP" build --no-cache --emit obj -t "$t" --opt "$o" "$TMP/obj_boundary_pos.asm" -o "$TMP/obp_${t}_${o}.o" 2>/dev/null; then
			bad "object boundary positive failed ($t $o)"
			obj_ok=0
		fi
		if "$SAP" build --no-cache --emit obj -t "$t" --opt "$o" "$TMP/obj_boundary_neg.asm" -o "$TMP/obn_${t}_${o}.o" 2>/dev/null; then
			bad "object boundary negative unexpectedly passed ($t $o)"
			obj_ok=0
		fi
	done
done
[ "$obj_ok" -eq 1 ] && ok "object-mode assertions (false + positive/negative boundary) across x64/a64 x 3 opt levels"

# ---------------------------------------------------------------------------
# 3. Non-NOP align inside callee must prevent inlining
# ---------------------------------------------------------------------------
cat > "$TMP/non_nop_align.asm" <<'EOF'
caller:
	do
		invoke padded_leaf
		ret
	end
padded_leaf:
	align 16, 0xCC
	do
		let r @ abi.ret0
		r = 7
		ret
	end
EOF

align_ok=1
for t in sysv_x64 aapcs64; do
	"$SAP" build --no-cache -t "$t" --opt max --list "$TMP/align_${t}.lst" "$TMP/non_nop_align.asm" -o "$TMP/align_${t}.bin"
	if [ "$t" = "sysv_x64" ]; then
		call_re='[[:space:]]call[[:space:]]+'
	else
		call_re='[[:space:]]bl[[:space:]]+'
	fi
	if ! grep -E "$call_re" "$TMP/align_${t}.lst" >/dev/null; then
		bad "non-NOP align callee was erroneously inlined ($t)"
		align_ok=0
	fi
done
[ "$align_ok" -eq 1 ] && ok "non-NOP align callee not inlined under --opt max (x64 + a64)"

# ---------------------------------------------------------------------------
# 4. Jump-threading 3-cycle trampoline must terminate cleanly (no infinite loop)
# ---------------------------------------------------------------------------
cat > "$TMP/tramp3.asm" <<'EOF'
entry:
	do
		let x @ abi.arg0
		if x == 0 then
			goto .l1
		end
		ret
		.l1:
		goto .l2
		.l2:
		goto .l3
		.l3:
		goto .l1
	end
EOF

cyc_ok=1
for t in sysv_x64 aapcs64; do
	if ! timeout 10 "$SAP" build --no-cache -t "$t" --opt max "$TMP/tramp3.asm" -o "$TMP/tramp3_${t}.bin"; then
		bad "3-cycle trampoline hung or failed under --opt max ($t)"
		cyc_ok=0
	fi
done
[ "$cyc_ok" -eq 1 ] && ok "jump-threading 3-cycle trampoline terminates cleanly under --opt max (x64 + a64)"

# ---------------------------------------------------------------------------
# 5. Native runtime differential (none == safe == max) + Defogger -g sidecar
# ---------------------------------------------------------------------------
cat > "$TMP/diff_prog.asm" <<'EOF'
import "std/host_exe.asm" as hex

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

tiny_mix:
	do
		let x @ abi.arg0, y @ abi.arg1, r @ abi.ret0
		r = x
		r ^= y
		r += 17
		ret
	end

main:
	do
		let i @ abi.s0, acc @ abi.s1, limit @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			i = 0
			acc = 1
			limit = 200
			while i <u limit do
				a0 = acc
				a1 = i
				invoke tiny_mix
				acc = r0
				t0 = acc
				t0 &= 1
				if t0 ~= 0 then
					acc += 3
				end
				i += 1
			end
			acc &= 127
			r0 = acc
		end
		ret
	end

align hex.PAGE_SIZE
text_end:
mem_end:
emit hex.footer
EOF

"$SAP" build --no-cache -t "$HOST_ABI" --opt none "$TMP/diff_prog.asm" -o "$TMP/diff_none"
"$SAP" build --no-cache -t "$HOST_ABI" --opt safe "$TMP/diff_prog.asm" -o "$TMP/diff_safe"
"$SAP" build --no-cache -t "$HOST_ABI" --opt max -g "$TMP/diff_max.defogger" "$TMP/diff_prog.asm" -o "$TMP/diff_max"
chmod +x "$TMP/diff_none" "$TMP/diff_safe" "$TMP/diff_max"

set +e
"$TMP/diff_none"; rc_none=$?
"$TMP/diff_safe"; rc_safe=$?
"$TMP/diff_max";  rc_max=$?
set -e

if [ "$rc_none" -eq "$rc_safe" ] && [ "$rc_none" -eq "$rc_max" ]; then
	ok "native runtime differential bit-identical (none=$rc_none == safe=$rc_safe == max=$rc_max)"
else
	bad "native runtime differential mismatch (none=$rc_none safe=$rc_safe max=$rc_max)"
fi

if [ -x "$DEFOGGER" ]; then
	if "$DEFOGGER" info "$TMP/diff_max" -g "$TMP/diff_max.defogger" >/dev/null 2>&1 || "$DEFOGGER" -g "$TMP/diff_max.defogger" -e "quit" >/dev/null 2>&1; then
		ok "defogger loaded --opt max -g sidecar cleanly"
	else
		bad "defogger failed to load --opt max -g sidecar"
	fi
fi

# ---------------------------------------------------------------------------
# 6. Defogger real-application build under --opt max (x64 + a64)
# ---------------------------------------------------------------------------
df_ok=1
for t in sysv_x64 aapcs64; do
	if ! "$SAP" build --no-cache -t "$t" --opt max tools/defogger/main.asm -o "$TMP/defogger_${t}"; then
		bad "defogger --opt max build failed ($t)"
		df_ok=0
	fi
done
[ "$df_ok" -eq 1 ] && ok "defogger builds cleanly under --opt max (sysv_x64 + aapcs64)"

# ---------------------------------------------------------------------------
# 7. --opt-stats, --opt-disable, --opt-only, and basic-block opt_max_bb rules
# ---------------------------------------------------------------------------
cat > "$TMP/bb_opt.asm" <<'EOF'
import "std/host_exe.asm" as hex

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

main:
	do
		let a @ abi.s0, b @ abi.s1, c @ abi.s2, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(slot0: u64, slot1: u64), align 16
			// Redundant constants, redundant copies, dead pure def, zero-stores
			t0 = 0
			mem64[stack + frame.slot0] = t0
			t0 = 0
			mem64[stack + frame.slot1] = t0
			a = 13
			b = a
			a = b
			t1 = 99
			t1 += 7
			c = a
			c += 29
			r0 = c
		end
		ret
	end

align hex.PAGE_SIZE
text_end:
mem_end:
emit hex.footer
EOF

"$SAP" build --no-cache -t "$HOST_ABI" --opt none "$TMP/bb_opt.asm" -o "$TMP/bb_none"
"$SAP" build --no-cache -t "$HOST_ABI" --opt max --opt-stats "$TMP/bb_opt.asm" -o "$TMP/bb_max" 2>"$TMP/bb_stats.err"
"$SAP" build --no-cache -t "$HOST_ABI" --opt max --opt-disable cfg_fold --opt-stats "$TMP/bb_opt.asm" -o "$TMP/bb_nocf" 2>"$TMP/bb_nocf.err"
chmod +x "$TMP/bb_none" "$TMP/bb_max" "$TMP/bb_nocf"

set +e
"$TMP/bb_none"; rc_bb_none=$?
"$TMP/bb_max";  rc_bb_max=$?
"$TMP/bb_nocf"; rc_bb_nocf=$?
set -e

if [ "$rc_bb_none" -eq 42 ] && [ "$rc_bb_max" -eq 42 ] && [ "$rc_bb_nocf" -eq 42 ]; then
	ok "opt_max_bb runtime differential exact (none=42 == max=42 == no-cfg_fold=42)"
else
	bad "opt_max_bb runtime mismatch (none=$rc_bb_none max=$rc_bb_max nocf=$rc_bb_nocf)"
fi

if grep -q "opt-stats: lvl=2" "$TMP/bb_stats.err" && ! grep -q "cfg_fold=0" "$TMP/bb_stats.err"; then
	ok "--opt-stats reports active cfg_fold transformations under --opt max"
else
	bad "--opt-stats did not report active cfg_fold: $(cat "$TMP/bb_stats.err")"
fi

if grep -q "cfg_fold=0" "$TMP/bb_nocf.err"; then
	ok "--opt-disable cfg_fold cleanly disables opt_max_bb pass"
else
	bad "--opt-disable cfg_fold failed: $(cat "$TMP/bb_nocf.err")"
fi

echo "=== Summary: $pass passed, $fail failed ==="
[ "$fail" -eq 0 ]
