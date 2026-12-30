#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HYDRO="$ROOT/hydro"
SAPPHIRE="$ROOT/sapphire"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Test: Empty/comment-only asm lint & native secret/secret_mem clauses ==="

expect_err() {
	local label="$1"
	local file="$2"
	if "$HYDRO" check "$file" >/dev/null 2>"$TMP/err.txt"; then
		echo "FAIL: $label unexpectedly succeeded" >&2
		exit 1
	fi
	if ! grep -qi "${3:-empty or comment-only asm}" "$TMP/err.txt"; then
		echo "FAIL: $label unexpected diagnostic:" >&2
		cat "$TMP/err.txt" >&2
		exit 1
	fi
	echo "  PASS: $label rejected"
}

cat > "$TMP/empty_top.hydro" <<'EOF'
module_version 1, 0, 0
asm [=[ ]=]
EOF
expect_err "top-level empty asm" "$TMP/empty_top.hydro"

cat > "$TMP/comment_top.hydro" <<'EOF'
module_version 1, 0, 0
asm [=[
	// just a comment
	; semicolon comment
	# hash comment
	/* block comment */
]=]
EOF
expect_err "top-level comment-only asm" "$TMP/comment_top.hydro"

cat > "$TMP/comment_region.hydro" <<'EOF'
module_version 1, 0, 0
region text
	asm [=[ // region comment ]=]
end
EOF
expect_err "region comment-only asm" "$TMP/comment_region.hydro"

cat > "$TMP/comment_fn.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function f(x: u64): u64
	asm [=[ // prove: secret abi.arg0 ]=]
	return x
end
end
EOF
expect_err "function raw comment-only asm" "$TMP/comment_fn.hydro"

cat > "$TMP/comment_portable.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function f(x: u64): u64
	asm portable (clobber()) [=[ // comment ]=]
	return x
end
end
EOF
expect_err "function portable comment-only asm" "$TMP/comment_portable.hydro"

cat > "$TMP/empty_target.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function f(x: u64): u64
	asm aarch64 () [=[ ]=]
	return x
end
end
EOF
expect_err "function target empty asm" "$TMP/empty_target.hydro"

cat > "$TMP/quoted.hydro" <<'EOF'
region text
export function quoted(): u64
	asm [=[
		byte "/*"
		byte "\"/*", '/', '*'
		ret
	]=]
end
end
EOF
"$HYDRO" check "$TMP/quoted.hydro"

cat > "$TMP/unclosed.hydro" <<'EOF'
region text
export function unclosed(): u64
	asm [=[
		ret
		/*
	]=]
end
end
EOF
expect_err "unterminated block comment after ret" "$TMP/unclosed.hydro" 'unterminated block comment'

cat > "$TMP/secret_ok.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function ct_xor(a: u64, b: u64): u64
	secret a, b
	return a ^ b
end
export function ct_mem_or(a: *const u8, b: *const u8): u8
	secret_mem a, b
	return a[0] ^ b[0]
end
export function contextual_ident(x: u64): u64
	local secret: u64 = x + 1
	secret = secret ^ 3
	return secret
end
end
EOF
"$HYDRO" check "$TMP/secret_ok.hydro"
"$HYDRO" compile --reproducible "$TMP/secret_ok.hydro" -o "$TMP/secret_ok.asm"
grep -q '// prove: secret abi.arg0, abi.arg1' "$TMP/secret_ok.asm"
grep -q '// prove: secret_mem abi.arg0, abi.arg1' "$TMP/secret_ok.asm"
"$SAPPHIRE" check --prove --check-ct --check-unemitted --target sysv_x64,aapcs64 "$TMP/secret_ok.hydro" >/dev/null
echo "  PASS: secret/secret_mem codegen, CT proof, and contextual ident"

cat > "$TMP/secret_bad_ident.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function f(a: u64): u64
	secret unknown_param
	return a
end
end
EOF
if "$HYDRO" check "$TMP/secret_bad_ident.hydro" >/dev/null 2>&1; then
	echo "FAIL: unknown param in secret clause unexpectedly succeeded" >&2
	exit 1
fi
echo "  PASS: unknown param in secret rejected"

cat > "$TMP/secret_mem_nonptr.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function f(a: u64): u64
	secret_mem a
	return a
end
end
EOF
if "$HYDRO" check "$TMP/secret_mem_nonptr.hydro" >/dev/null 2>&1; then
	echo "FAIL: non-pointer in secret_mem unexpectedly succeeded" >&2
	exit 1
fi
echo "  PASS: non-pointer in secret_mem rejected"

echo "PASS: test_asm_lint_and_secret"
