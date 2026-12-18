#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_idempotent_emit.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
HOST_ARCH="$(uname -m)"

echo "=== Test #237: Idempotent emit & deferred library facade dependencies ==="

# Shared freestanding dependency
cat > "$TMP/shared.asm" <<'EOF'
region text, align=16
add_ten:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 10
		ret
	end
end
EOF

# Facade A bundles shared.text
cat > "$TMP/fac_a.asm" <<'EOF'
import "./shared.asm" as sh
CONST_A = 5
region text, align=16
	emit sh.text
fn_a:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sh.add_ten
			r0 += 1
		end
		ret
	end
end
EOF

# Facade B ALSO bundles shared.text
cat > "$TMP/fac_b.asm" <<'EOF'
import "./shared.asm" as sh
region text, align=16
	emit sh.text
fn_b:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sh.add_ten
			r0 += 2
		end
		ret
	end
end
EOF

# Case 1: Compose BOTH facades in one ELF executable (both x64 and a64)
cat > "$TMP/both.asm" <<'EOF'
import "std/host_exe.asm" as exe
import "std/os/proc.asm" as proc
import "./fac_a.asm" as fa
import "./fac_b.asm" as fb

org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv0 @ abi.s0
		frame save abi.lr, abi.s0, align 16
			a0 = 10
			invoke fa.fn_a      // 10 + 10 + 1 = 21
			sv0 := r0
			a0 = 10
			invoke fb.fn_b      // 10 + 10 + 2 = 22
			sv0 += r0           // 43
			a0 := sv0
			invoke proc.exit
		end
	end
	emit fa.text
	emit fb.text
	emit fb.text                // direct duplicate emit -> idempotent no-op
	emit proc.text
end
emit text
align 4096
text_end:
EOF

# Case 2: Import Facade A (constants only, NEVER emit fa.text!) and ONLY emit fb.text
cat > "$TMP/only_b.asm" <<'EOF'
import "std/host_exe.asm" as exe
import "std/os/proc.asm" as proc
import "./fac_a.asm" as fa
import "./fac_b.asm" as fb

org exe.ORG_BASE
emit exe.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

region text, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = fa.CONST_A     // 5 (fa imported, fa.text NOT emitted!)
			invoke fb.fn_b      // 5 + 10 + 2 = 17
			a0 := r0
			invoke proc.exit
		end
	end
	emit fb.text
	emit proc.text
end
emit text
align 4096
text_end:
EOF

# Case 3: --emit obj with alloc region emitting both facades (+ direct duplicate emit)
cat > "$TMP/obj_both.asm" <<'EOF'
import "./fac_a.asm" as fa
import "./fac_b.asm" as fb
export entry, function
region text, alloc, exec, align=16
entry:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke fa.fn_a
			a0 := r0
			invoke fb.fn_b
		end
		ret
	end
	emit fa.text
	emit fb.text
	emit fb.text
end
EOF

# Case 3b: --emit obj directly on a non-alloc root facade containing deferred emit
cat > "$TMP/obj_nonalloc_root.asm" <<'EOF'
import "./shared.asm" as sh
export root_fn, function
region text, align=16
	emit sh.text
root_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sh.add_ten
		end
		ret
	end
end
EOF

# Case 3c: --emit obj importing an unused ALLOC facade (must NOT steal sh.text!)
cat > "$TMP/fac_alloc.asm" <<'EOF'
import "./shared.asm" as sh
ALLOC_CONST = 7
region text, alloc, exec, align=16
	emit sh.text
fn_alloc:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke sh.add_ten
		end
		ret
	end
end
EOF
cat > "$TMP/obj_unused_alloc.asm" <<'EOF'
import "./fac_alloc.asm" as fal
import "./fac_b.asm" as fb
export entry, function
region text, alloc, exec, align=16
entry:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = fal.ALLOC_CONST
			invoke fb.fn_b
		end
		ret
	end
	emit fb.text
end
EOF

# Case 4 (negative): Parameterized region emitted twice MUST still fail
cat > "$TMP/param_dup.asm" <<'EOF'
region pr(V)
	qword V
end
emit pr(V=1)
emit pr(V=2)
EOF

# Case 5 (negative): Self-emit MUST still fail
cat > "$TMP/self_emit.asm" <<'EOF'
region a
	emit a
end
emit a
EOF

# Case 6: Top-level emit_once is idempotent, while bare top-level duplicate emit still fails
cat > "$TMP/top_emit_once.asm" <<'EOF'
import "./shared.asm" as sh
emit_once sh.text
emit_once sh.text
EOF

cat > "$TMP/top_dup_emit.asm" <<'EOF'
import "./shared.asm" as sh
emit sh.text
emit sh.text
EOF

run_bin() {
    local arch="$1" bin="$2" want="$3"
    local rc=0
    if [ "$arch" = "sysv_x64" ]; then
        if [ "$HOST_ARCH" = "x86_64" ]; then
            "$bin" || rc=$?
        elif command -v qemu-x86_64 >/dev/null 2>&1; then
            qemu-x86_64 "$bin" || rc=$?
        else
            echo "  (skip sysv_x64 run on $HOST_ARCH)"
            return 0
        fi
    else
        if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
            "$bin" || rc=$?
        elif command -v qemu-aarch64 >/dev/null 2>&1; then
            qemu-aarch64 "$bin" || rc=$?
        else
            echo "  (skip qemu-aarch64 run: not installed)"
            return 0
        fi
    fi
    if [ "$rc" -ne "$want" ]; then
        echo "FAIL ($arch $bin): exit $rc != want $want"
        exit 1
    fi
}

for arch in sysv_x64 aapcs64; do
    "$SAPPHIRE" build --target "$arch" "$TMP/both.asm" -o "$TMP/both_$arch"
    chmod +x "$TMP/both_$arch"
    run_bin "$arch" "$TMP/both_$arch" 43

    "$SAPPHIRE" build --target "$arch" "$TMP/only_b.asm" -o "$TMP/only_b_$arch"
    chmod +x "$TMP/only_b_$arch"
    run_bin "$arch" "$TMP/only_b_$arch" 17

    "$SAPPHIRE" build --emit obj --target "$arch" "$TMP/obj_both.asm" -o "$TMP/obj_both_$arch.o"
    "$SAPPHIRE" build --emit obj --target "$arch" "$TMP/obj_nonalloc_root.asm" -o "$TMP/obj_nonalloc_$arch.o"
    "$SAPPHIRE" build --emit obj --target "$arch" "$TMP/obj_unused_alloc.asm" -o "$TMP/obj_unused_alloc_$arch.o"
    echo "  $arch PASS (both=43, only_b=17, obj_both/nonalloc/unused_alloc OK)"
done

if "$SAPPHIRE" build --target sysv_x64 "$TMP/param_dup.asm" -o "$TMP/pdup.bin" 2>"$TMP/pdup.err"; then
    echo "FAIL: duplicate parameterized region emit unexpectedly succeeded"
    exit 1
fi
grep -q "region has already been emitted" "$TMP/pdup.err" || {
    echo "FAIL: unexpected error for param_dup:"
    cat "$TMP/pdup.err"
    exit 1
}

if "$SAPPHIRE" build --target sysv_x64 "$TMP/self_emit.asm" -o "$TMP/semit.bin" 2>"$TMP/semit.err"; then
    echo "FAIL: self-emit unexpectedly succeeded"
    exit 1
fi
grep -q "cannot emit a region inside itself" "$TMP/semit.err" || {
    echo "FAIL: unexpected error for self_emit:"
    cat "$TMP/semit.err"
    exit 1
}

"$SAPPHIRE" build --target sysv_x64 "$TMP/top_emit_once.asm" -o "$TMP/teo.bin"
"$SAPPHIRE" build --target aapcs64 "$TMP/top_emit_once.asm" -o "$TMP/teo_a64.bin"

if "$SAPPHIRE" build --target sysv_x64 "$TMP/top_dup_emit.asm" -o "$TMP/tdup.bin" 2>"$TMP/tdup.err"; then
    echo "FAIL: bare top-level duplicate emit unexpectedly succeeded"
    exit 1
fi
grep -q "region has already been emitted" "$TMP/tdup.err" || {
    echo "FAIL: unexpected error for top_dup_emit:"
    cat "$TMP/tdup.err"
    exit 1
}
echo "  top-level emit_once + negative tests PASS (parameterized dup, self-emit, top-level dup rejected)"

echo "PASS: test_idempotent_emit"
