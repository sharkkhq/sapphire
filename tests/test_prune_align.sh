#!/usr/bin/env bash
# Regression tests for GitHub issue #215:
# --prune must preserve a region's alignment (RG_ALIGN / leading STMT_ALIGN) when
# earlier chunk(s) of that region are pruned, across raw and --emit obj streams,
# on both sysv_x64 and aapcs64.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT_DIR/sapphire}"
TMP="${TMPDIR:-/tmp/opencode}/sapphire_prune_align_$$"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0

pass() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
fail() { echo "  FAIL: $1"; FAIL=$((FAIL + 1)); }

build_and_run() {
    local name="$1"
    local target="$2"
    local src="$3"
    local out="$TMP/${name}_${target}"
    if ! "$SAPPHIRE" build --target "$target" --prune "$src" -o "$out"; then
        fail "$name ($target): build failed"
        return
    fi
    chmod +x "$out"
    if [ "$target" = "sysv_x64" ]; then
        if [ "$X64_CAN_RUN" -eq 1 ]; then
            if run_x64 "$out"; then
                pass "$name ($target): build + run ok"
            else
                fail "$name ($target): runtime failed (exit $?)"
            fi
        else
            pass "$name ($target): build ok (no x64 runner)"
        fi
    else
        if [ "$A64_CAN_RUN" -eq 1 ]; then
            if run_a64 "$out"; then
                pass "$name ($target): build + run ok"
            else
                fail "$name ($target): runtime failed (exit $?)"
            fi
        else
            pass "$name ($target): build ok (no a64 runner)"
        fi
    fi
}

echo "=== Issue #215: --prune region alignment preservation ==="

# ----------------------------------------------------------------------------
# Case 1: emit ff.text + emit prs.text calling ff.write_f64 & only prs.skip_hws
# ----------------------------------------------------------------------------
cat > "$TMP/case1_ff_prs.asm" <<'EOF'
import "std/host_exe.asm" as exe
import "std/fmt_float.hydro" as ff
import "std/parse.hydro" as prs

org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=_end, mem_end=_end)

_start:
	do
		invoke main
		if_arch x86
			mov edi, eax
			mov eax, 60
			syscall
		else
			mov x8, 93
			svc 0
		end
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, locals(buf: u8[64]), align 16
			// Keep ff.write_f64 (+ _ff_ryu_inv_off) live
			movi @a0, 0x3ff8000000000000
			addr_stack @a1, frame.buf
			a2 = 64
			a3 = 2
			invoke ff.write_f64
			if r0 == 0 then
				r0 = 10
				goto .done
			end

			// Call only prs.skip_hws (prunes earlier chunks of prs.text)
			addr.near @a0, sample_ws
			a1 = a0
			a1 += 5
			invoke prs.skip_hws
			addr.near @a1, sample_ws
			r0 -= a1
			if r0 ~= 3 then
				r0 = 11
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

sample_ws:
	byte "   hi"

emit ff.text
emit prs.text
align exe.PAGE_SIZE
_end:
emit exe.footer
EOF

build_and_run "case1_ff_prs" "sysv_x64" "$TMP/case1_ff_prs.asm"
build_and_run "case1_ff_prs" "aapcs64"  "$TMP/case1_ff_prs.asm"

# ----------------------------------------------------------------------------
# Case 2: emit ff.text + emit js.text calling ff.write_f64 & only js.writer_init
# ----------------------------------------------------------------------------
cat > "$TMP/case2_ff_js.asm" <<'EOF'
import "std/host_exe.asm" as exe
import "std/fmt_float.hydro" as ff
import "std/json.hydro" as js

org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=_end, mem_end=_end)

_start:
	do
		invoke main
		if_arch x86
			mov edi, eax
			mov eax, 60
			syscall
		else
			mov x8, 93
			svc 0
		end
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, locals(buf: u8[64], jw: u8[64]), align 16
			// Keep ff.write_f64 (+ _ff_ryu_inv_off) live
			movi @a0, 0x400921fb54442d18
			addr_stack @a1, frame.buf
			a2 = 64
			a3 = 4
			invoke ff.write_f64
			if r0 == 0 then
				r0 = 20
				goto .done
			end

			// Call only js.writer_init (prunes j_s_true..j_hex_lc, scan_hex4, etc.)
			addr_stack @a0, frame.jw
			addr_stack @a1, frame.buf
			a2 = 64
			invoke js.writer_init

			// Verify JsonWriter.cap == 64 and JsonWriter.len == 0
			addr_stack @a1, frame.jw
			r0 = mem64[a1 + js.JsonWriter.cap]
			if r0 ~= 64 then
				r0 = 21
				goto .done
			end
			r0 = mem64[a1 + js.JsonWriter.len]
			if r0 ~= 0 then
				r0 = 22
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

emit ff.text
emit js.text
align exe.PAGE_SIZE
_end:
emit exe.footer
EOF

build_and_run "case2_ff_js" "sysv_x64" "$TMP/case2_ff_js.asm"
build_and_run "case2_ff_js" "aapcs64"  "$TMP/case2_ff_js.asm"

# ----------------------------------------------------------------------------
# Case 2b: std/json.hydro with j_s_false alive and scan_hex4 pruned
# ----------------------------------------------------------------------------
cat > "$TMP/case2b_js_bool.asm" <<'EOF'
import "std/host_exe.asm" as exe
import "std/json.hydro" as js

org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=_end, mem_end=_end)

_start:
	do
		invoke main
		if_arch x86
			mov edi, eax
			mov eax, 60
			syscall
		else
			mov x8, 93
			svc 0
		end
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		frame save abi.lr, locals(buf: u8[64], jw: u8[64]), align 16
			addr_stack @a0, frame.jw
			addr_stack @a1, frame.buf
			a2 = 64
			invoke js.writer_init

			addr_stack @a0, frame.jw
			a1 = 0
			invoke js.writer_bool
			if r0 ~= 1 then
				r0 = 25
				goto .done
			end

			addr_stack @a1, frame.jw
			r0 = mem64[a1 + js.JsonWriter.len]
			if r0 ~= 5 then
				r0 = 26
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

emit js.text
align exe.PAGE_SIZE
_end:
emit exe.footer
EOF

build_and_run "case2b_js_bool" "sysv_x64" "$TMP/case2b_js_bool.asm"
build_and_run "case2b_js_bool" "aapcs64"  "$TMP/case2b_js_bool.asm"

# ----------------------------------------------------------------------------
# Case 3: Synthetic unaligned byte 0x90 + region text, align=16 (dead + live)
# ----------------------------------------------------------------------------
cat > "$TMP/lib_odd.asm" <<'EOF'
region odd
odd_pad:
	byte 0x90
end
EOF

cat > "$TMP/lib_aligned.asm" <<'EOF'
region text, align=16
dead_fn:
	do
		let r0 @ abi.ret0
		r0 = 99
		ret
	end

live_fn:
	do
		let r0 @ abi.ret0
		r0 = 42
		ret
	end
end
EOF

cat > "$TMP/case3_synth.asm" <<EOF
import "std/host_exe.asm" as exe
import "$TMP/lib_odd.asm" as odd
import "$TMP/lib_aligned.asm" as aligned_mod

org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=_end, mem_end=_end)

_start:
	do
		invoke main
		if_arch x86
			mov edi, eax
			mov eax, 60
			syscall
		else
			mov x8, 93
			svc 0
		end
	end

main:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			// Keep odd_pad live so the stream before aligned_mod.text ends on an odd byte
			addr.near @t0, odd.odd_pad
			r0:32 = mem8[t0]
			if r0 ~= 0x90 then
				r0 = 30
				goto .done
			end

			// Verify aligned_mod.live_fn is 16-byte aligned even though aligned_mod.dead_fn was pruned
			addr.near @t0, aligned_mod.live_fn
			t0 &= 15
			if t0 ~= 0 then
				r0 = 31
				goto .done
			end

			// Call aligned_mod.live_fn and verify return value
			invoke aligned_mod.live_fn
			if r0 ~= 42 then
				r0 = 32
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

emit odd.odd
emit aligned_mod.text
align exe.PAGE_SIZE
_end:
emit exe.footer
EOF

build_and_run "case3_synth" "sysv_x64" "$TMP/case3_synth.asm"
build_and_run "case3_synth" "aapcs64"  "$TMP/case3_synth.asm"

# ----------------------------------------------------------------------------
# Case 4: --emit obj --prune (RegRec stream) on sysv_x64 and aapcs64
# ----------------------------------------------------------------------------
cat > "$TMP/case4_obj.asm" <<EOF
import "$TMP/lib_odd.asm" as odd
import "$TMP/lib_aligned.asm" as aligned_mod

export call_live, function
export get_live_addr, function

region text, alloc, exec, align=16
call_live:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			addr.near @t0, odd.odd_pad
			r0:32 = mem8[t0]
			if r0 ~= 0x90 then
				r0 = 1
				goto .done
			end
			invoke aligned_mod.live_fn
		.done:
		end
		ret
	end

get_live_addr:
	do
		let r0 @ abi.ret0
		addr.near @r0, aligned_mod.live_fn
		ret
	end

emit odd.odd
emit aligned_mod.text
end
EOF

cat > "$TMP/case4_main.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
extern uint64_t call_live(void);
extern uint64_t get_live_addr(void);
int main(void) {
    uint64_t addr = get_live_addr();
    if ((addr & 15u) != 0u) {
        fprintf(stderr, "live_fn unaligned: 0x%llx\n", (unsigned long long)addr);
        return 40;
    }
    uint64_t v = call_live();
    if (v != 42u) {
        fprintf(stderr, "call_live returned %llu\n", (unsigned long long)v);
        return 41;
    }
    return 0;
}
EOF

for target in sysv_x64 aapcs64; do
    obj="$TMP/case4_${target}.o"
    if ! "$SAPPHIRE" build --target "$target" --emit obj --prune "$TMP/case4_obj.asm" -o "$obj"; then
        fail "case4_obj ($target): --emit obj --prune failed"
        continue
    fi
    if [ "$target" = "sysv_x64" ] && [ "$X64_CAN_RUN" -eq 1 ] && command -v cc >/dev/null 2>&1; then
        if cc -no-pie "$TMP/case4_main.c" "$obj" -o "$TMP/case4_sysv_x64" && run_x64 "$TMP/case4_sysv_x64"; then
            pass "case4_obj ($target): --emit obj --prune + link + run ok"
        else
            fail "case4_obj ($target): link or run failed"
        fi
    elif [ "$target" = "aapcs64" ] && [ "$A64_CAN_RUN" -eq 1 ] && [ -n "${A64_CC:-}" ]; then
        if "$A64_CC" -no-pie "$TMP/case4_main.c" "$obj" -o "$TMP/case4_aapcs64" && run_a64 "$TMP/case4_aapcs64"; then
            pass "case4_obj ($target): --emit obj --prune + link + run ok"
        else
            fail "case4_obj ($target): link or run failed"
        fi
    else
        pass "case4_obj ($target): --emit obj --prune ok"
    fi
done

# ----------------------------------------------------------------------------
# Case 5 (Issue #252): std/host_exe.asm host.header_wx(entry=host._start) +
# host.start_main(entry_fn=...) under --prune across sysv_x64, aapcs64,
# darwin_a64, win64_x64, verifying host._start/elf_exe.start_main stay live
# while unused imported library routines are still pruned.
# ----------------------------------------------------------------------------
cat > "$TMP/case5_host_exe.asm" <<EOF
import "std/host_exe.asm" as host
import "$TMP/lib_aligned.asm" as aligned_mod

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=app_main)

app_main:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke aligned_mod.live_fn
			if r0 ~= 42 then
				r0 = 1
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

emit aligned_mod.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

build_and_run "case5_host_exe" "sysv_x64" "$TMP/case5_host_exe.asm"
build_and_run "case5_host_exe" "aapcs64"  "$TMP/case5_host_exe.asm"
# Verify dead_fn was still pruned while elf_exe.start_main body survived
if "$SAPPHIRE" build --target sysv_x64 --prune --list "$TMP/case5.lst" "$TMP/case5_host_exe.asm" -o "$TMP/case5_chk" \
   && grep -q "elf_exe.start_main" "$TMP/case5.lst" \
   && ! grep -q "dead_fn:" "$TMP/case5.lst"; then
    pass "case5_host_exe (#252): host._start -> elf_exe.start_main preserved & dead_fn pruned"
else
    fail "case5_host_exe (#252): listing check failed"
fi
for target in darwin_a64 win64_x64; do
    if "$SAPPHIRE" build --target "$target" --prune --list "$TMP/case5_${target}.lst" "$TMP/case5_host_exe.asm" -o "$TMP/case5_${target}" \
       && grep -q "_start:" "$TMP/case5_${target}.lst" \
       && ! grep -q "dead_fn:" "$TMP/case5_${target}.lst"; then
        pass "case5_host_exe ($target, #252): --prune keeps host._start body & prunes dead_fn"
    else
        fail "case5_host_exe ($target, #252): build or listing check failed"
    fi
done

# Case 5b (#252): parameterless nested emit inside an imported facade region (`outer_lbl: emit inner`)
cat > "$TMP/lib_nested.asm" <<'EOF'
region inner
inner_lbl:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
end

region outer
outer_lbl:
	emit inner
end
EOF

cat > "$TMP/case5b_nested.asm" <<EOF
import "std/host_exe.asm" as host
import "$TMP/lib_nested.asm" as nest
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=nest.outer_lbl)
emit nest.outer
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
build_and_run "case5b_nested" "sysv_x64" "$TMP/case5b_nested.asm"
build_and_run "case5b_nested" "aapcs64"  "$TMP/case5b_nested.asm"

echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
