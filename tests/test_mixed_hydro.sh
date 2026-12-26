#!/usr/bin/env bash
# tests/test_mixed_hydro.sh — Verify direct .hydro imports, .hydro roots, GLYF single-command build,
# diamond imports, cycles, colliding package filenames, and generated companion conflict checks.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"

TMP="$(mktemp -d /tmp/opencode/sapphire_mixed_hydro.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; exit 1; }

echo "=== 1. GLYF single-command build parity ==="
"$SAPPHIRE" build --prune --target sysv_x64 "$ROOT/tools/glyf/main.asm" -o "$TMP/glyf_one"
chmod +x "$TMP/glyf_one"
GLYF_OUT="$("$TMP/glyf_one" --help 2>&1 || true)"
if ! printf '%s\n' "$GLYF_OUT" | grep -q "usage: glyf"; then
	fail "single-command glyf --help output unexpected"
fi
ok "single-command GLYF build (tools/glyf/main.asm importing cli.hydro) works"

echo "=== 2. Direct .hydro root build & sapphire run ==="
mkdir -p "$TMP/root_app"
cat > "$TMP/root_app/main.hydro" <<'EOF'
region text

export function main(): i64
	return 42
end

end
EOF
set +e
(cd "$TMP/root_app" && "$SAPPHIRE" run main.hydro)
RC=$?
set -e
if [ "$RC" -ne 42 ]; then
	fail "sapphire run main.hydro returned $RC, expected 42"
fi
ok "direct .hydro root build and sapphire run propagate exit code 42"

echo "=== 3. Diamond .hydro import (interned once by canonical path) ==="
mkdir -p "$TMP/diamond"
cat > "$TMP/diamond/leaf.hydro" <<'EOF'
region text

export function seven(): i64
	return 7
end

end
EOF
cat > "$TMP/diamond/left.asm" <<'EOF'
import "leaf.hydro" as leaf
region text, exec
get_left:
	do
		frame save abi.lr, align 16
			invoke leaf.seven
		end
		ret
	end
end
EOF
cat > "$TMP/diamond/right.asm" <<'EOF'
import "leaf.hydro" as leaf
region text, exec
get_right:
	do
		frame save abi.lr, align 16
			invoke leaf.seven
		end
		ret
	end
end
EOF
cat > "$TMP/diamond/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "left.asm" as left
import "right.asm" as right
import "leaf.hydro" as leaf

region text
entry_main:
	do
		let sv0 @ abi.s0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			invoke left.get_left
			sv0 = r0
			invoke right.get_right
			r0 += sv0
		end
		ret
	end
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit left.text
emit right.text
emit leaf.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
set +e
(cd "$TMP/diamond" && "$SAPPHIRE" run main.asm)
RC=$?
set -e
if [ "$RC" -ne 14 ]; then
	fail "diamond .hydro import returned $RC, expected 14"
fi
ok "diamond .hydro import interns one canonical module and returns 14"

echo "=== 4. Two packages with the same .hydro filename ==="
mkdir -p "$TMP/twopkg/pkg_a" "$TMP/twopkg/pkg_b"
cat > "$TMP/twopkg/sapphire.toml" <<'EOF'
[packages]
pkga = "pkg_a"
pkgb = "pkg_b"
EOF
cat > "$TMP/twopkg/pkg_a/sapphire.toml" <<'EOF'
[package]
entry = "mod.hydro"
EOF
cat > "$TMP/twopkg/pkg_b/sapphire.toml" <<'EOF'
[package]
entry = "mod.hydro"
EOF
cat > "$TMP/twopkg/pkg_a/mod.hydro" <<'EOF'
region text

export function val(): i64
	return 10
end

end
EOF
cat > "$TMP/twopkg/pkg_b/mod.hydro" <<'EOF'
region text

export function val(): i64
	return 23
end

end
EOF
cat > "$TMP/twopkg/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "pkga" as pa
import "pkgb" as pb

region text
entry_main:
	do
		let sv0 @ abi.s0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			invoke pa.val
			sv0 = r0
			invoke pb.val
			r0 += sv0
		end
		ret
	end
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit pa.text
emit pb.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
set +e
(cd "$TMP/twopkg" && "$SAPPHIRE" run main.asm)
RC=$?
set -e
if [ "$RC" -ne 33 ]; then
	fail "two packages with same mod.hydro filename returned $RC, expected 33"
fi
ok "two packages with same mod.hydro filename and [package].entry return 33"

echo "=== 5. Generated .asm companion conflict detection ==="
mkdir -p "$TMP/conflict"
cat > "$TMP/conflict/lib.hydro" <<'EOF'
region text

export function val(): i64
	return 1
end

end
EOF
"$HYDRO" compile "$TMP/conflict/lib.hydro" --reproducible -o "$TMP/conflict/lib.asm"
cat > "$TMP/conflict/main.asm" <<'EOF'
import "lib.hydro" as hlib
import "lib.asm" as alib
nop
EOF
if (cd "$TMP/conflict" && "$SAPPHIRE" build --target sysv_x64 main.asm -o out.bin 2>"$TMP/conflict/err.txt"); then
	fail "accepted conflicting generated .asm companion alongside .hydro source"
fi
if ! grep -Fq "conflicting import" "$TMP/conflict/err.txt"; then
	fail "missing conflict diagnostic: $(cat "$TMP/conflict/err.txt")"
fi
# Reverse import order: generated .asm BEFORE .hydro must also be rejected!
cat > "$TMP/conflict/rev.asm" <<'EOF'
import "lib.asm" as alib
import "lib.hydro" as hlib
nop
EOF
if (cd "$TMP/conflict" && "$SAPPHIRE" build --target sysv_x64 rev.asm -o out.bin 2>"$TMP/conflict/rev_err.txt"); then
	fail "accepted conflicting generated .asm companion imported BEFORE .hydro source"
fi
if ! grep -Fq "conflicting import" "$TMP/conflict/rev_err.txt"; then
	fail "missing reverse-order conflict diagnostic: $(cat "$TMP/conflict/rev_err.txt")"
fi
ok "generated .asm companion imported alongside .hydro source rejected in both import orders"

echo "=== 6. --deps depfile records .hydro inputs ==="
"$SAPPHIRE" build --prune --target sysv_x64 --deps "$TMP/glyf.d" "$ROOT/tools/glyf/main.asm" -o "$TMP/glyf_dep"
if ! grep -Fq "cli.hydro" "$TMP/glyf.d"; then
	fail "--deps depfile missing cli.hydro: $(cat "$TMP/glyf.d")"
fi
ok "--deps depfile records imported .hydro source (cli.hydro)"

echo "PASS: test_mixed_hydro ($PASS checks)"
