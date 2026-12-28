#!/usr/bin/env bash
# Per-compilation Hydro module interface reuse (tools/hydro/interop_iface.asm).
# Every image and diagnostic must match a build that loads each workspace's
# imports itself (SAPPHIRE_NO_HYDRO_IFACE=1), across import orders that change
# which importer first binds a module and its types' owners.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."

SAP="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_hydro_iface.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); echo "  [PASS] $1"; }
fail() { echo "  [FAIL] $1" >&2; exit 1; }

# build_both <name> <build args...>: builds with and without reuse; rc, output and image must match.
build_both() {
	local name=$1
	shift
	local rc0=0 rc1=0
	"$SAP" build --no-cache "$@" -o "$TMP/$name.reuse" >"$TMP/$name.reuse.out" 2>&1 || rc0=$?
	SAPPHIRE_NO_HYDRO_IFACE=1 "$SAP" build --no-cache "$@" -o "$TMP/$name.fresh" >"$TMP/$name.fresh.out" 2>&1 || rc1=$?
	[ "$rc0" = "$rc1" ] || fail "$name: exit $rc0 with reuse, $rc1 without"
	cmp -s "$TMP/$name.reuse.out" "$TMP/$name.fresh.out" || {
		diff "$TMP/$name.fresh.out" "$TMP/$name.reuse.out" >&2 || true
		fail "$name: diagnostics differ"
	}
	if [ "$rc0" = 0 ]; then
		cmp "$TMP/$name.reuse" "$TMP/$name.fresh" || fail "$name: images differ"
	fi
	BUILD_RC=$rc0
}

echo "=== Hydro module interface reuse ==="

cat >"$TMP/shape.hydro" <<'EOF'
module_version 1, 2, 0

export struct Vec2
	x: i64
	y: i64
end

export enum Axis: u32
	X = 1
	Y = 2
end

region text
	export function Vec2.len2(self: *const Vec2): i64
		return self.x * self.x + self.y * self.y
	end

	export function Vec2.pick(self: *const Vec2, axis: Axis): i64
		if axis == Axis.X then
			return self.x
		end
		return self.y
	end

	export function make(x: i64, y: i64, out: *Vec2)
		out.x = x
		out.y = y
	end

	function _private_twice(v: i64): i64
		return v + v
	end

	export noinline function twice(v: i64): i64
		return _private_twice(v)
	end
end
EOF

# Re-exports shape twice: as a nested module and by name.
cat >"$TMP/mid.hydro" <<'EOF'
import "shape.hydro" as sh require ^1.1
export import "shape.hydro" as shape
export from "shape.hydro" { make }

region text
	export noinline function area(w: i64, h: i64): i64
		local v: sh.Vec2
		sh.make(w, h, &v)
		return v.x * v.y + sh.twice(0)
	end

	export noinline function norm2(v: *const sh.Vec2): i64
		return v:len2()
	end
end
EOF

# First binds shape through mid, then rebinds its methods to the root alias.
cat >"$TMP/app.hydro" <<'EOF'
import "mid.hydro" as m
import "shape.hydro" as geom

region text
	export noinline function run(): i64
		local v: m.shape.Vec2
		v.x = 3
		v.y = 4
		local p = v:pick(geom.Axis.Y)
		return m.norm2(&v) + m.area(2, 5) + p + geom.twice(1)
	end
end
EOF

# Binds shape at the root first, then reaches mid.
cat >"$TMP/other.hydro" <<'EOF'
import "shape.hydro" as shp
import "mid.hydro" as md

region text
	export noinline function run(): i64
		local v: shp.Vec2
		shp.make(1, 2, &v)
		return v:len2() + md.norm2(&v) + shp.twice(v:pick(shp.Axis.X))
	end
end
EOF

# Reaches shape only through bridge, whose cached binding was a clone.
cat >"$TMP/bridge.hydro" <<'EOF'
import "shape.hydro" as inner

region text
	export noinline function scale(v: *const inner.Vec2, k: i64): i64
		return v:len2() * k
	end
end
EOF
cat >"$TMP/late.hydro" <<'EOF'
import "bridge.hydro" as link
import "shape.hydro" as pt

region text
	export noinline function run(): i64
		local v: pt.Vec2
		pt.make(2, 0, &v)
		return link.scale(&v, 2) + v:pick(pt.Axis.X)
	end
end
EOF

write_main() {
	local out=$1
	shift
	{
		echo 'import "std/host_exe.asm" as host'
		local mod
		for mod in "$@"; do
			echo "import \"${mod#*:}.hydro\" as ${mod%%:*}"
		done
		echo
		echo 'org host.ORG_BASE'
		echo 'emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)'
		echo 'emit host.start_main(entry_fn=main)'
		for mod in "$@"; do
			echo "emit ${mod%%:*}.text"
		done
		cat <<'EOF'

main:
	do
		let r0 @ abi.ret0, acc @ abi.s0
		frame save abi.lr, abi.s0, align 16
			acc = 0
EOF
		for mod in "$@"; do
			case ${mod%%:*} in
			app | other | late)
				printf '\t\t\tinvoke %s.run\n\t\t\tacc += r0\n' "${mod%%:*}"
				;;
			esac
		done
		cat <<'EOF'
			r0 := acc
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF
	} >"$out"
}

run_exit() {
	if [ "$(uname -m)" = x86_64 ] && [ "$(uname -s)" = Linux ]; then
		chmod +x "$1"
		local rc=0
		"$1" || rc=$?
		[ "$rc" = "$2" ] || fail "$1 exited $rc, expected $2"
	fi
}

# 41 + 12 + 10, independent of which root first loads each module.
write_main "$TMP/fwd.asm" app other bridge late mid shape
write_main "$TMP/rev.asm" shape mid late bridge other app
write_main "$TMP/mixed.asm" late app shape other mid bridge
for prog in fwd rev mixed; do
	build_both "$prog" -t sysv_x64 "$TMP/$prog.asm"
	[ "$BUILD_RC" = 0 ] || { cat "$TMP/$prog.reuse.out" >&2; fail "$prog did not build"; }
	run_exit "$TMP/$prog.reuse" 63
done
build_both fwd_a64 -t aapcs64 "$TMP/fwd.asm"
[ "$BUILD_RC" = 0 ] || fail "aapcs64 build failed"
ok "shared imports, nested first bindings and root rebinding match fresh loads in 3 orders (x64 + a64)"

# Byte-identical roots share tokens, not the meaning of a relative import.
# The leaves collide on length but differ in the final digit.
mkdir -p "$TMP/left" "$TMP/right"
for side in left right; do
	cat >"$TMP/$side/entry.hydro" <<'EOF'
import "leaf.hydro" as leaf
region text
	export noinline function value(): i64
		return leaf.VALUE as i64
	end
end
EOF
done
printf 'export const VALUE = 13\n' >"$TMP/left/leaf.hydro"
printf 'export const VALUE = 17\n' >"$TMP/right/leaf.hydro"
cat >"$TMP/pair.hydro" <<'EOF'
import "left/entry.hydro" as left
import "right/entry.hydro" as right
region text
	export noinline function run(): i64
		return left.value() + right.value()
	end
end
EOF
write_main "$TMP/pair.asm" app:pair first:left/entry second:right/entry
build_both pair -t sysv_x64 "$TMP/pair.asm"
[ "$BUILD_RC" = 0 ] || { cat "$TMP/pair.reuse.out" >&2; fail "pair did not build"; }
run_exit "$TMP/pair.reuse" 30
ok "identical tokens retain importer directories and distinguish same-length inputs"

# Diagnostics raised while another root's imports are already cached.
cat >"$TMP/bad_member.hydro" <<'EOF'
import "mid.hydro" as m

region text
	export noinline function run(): i64
		return m.nope(1)
	end
end
EOF
cat >"$TMP/cyc_a.hydro" <<'EOF'
import "cyc_b.hydro" as cb

region text
	export noinline function run(): i64
		return 1
	end
end
EOF
cat >"$TMP/cyc_b.hydro" <<'EOF'
import "shape.hydro" as sh
import "cyc_a.hydro" as ca

region text
	export noinline function fb(): i64
		return sh.twice(2)
	end
end
EOF
cat >"$TMP/self_cyc.hydro" <<'EOF'
import "mid.hydro" as m
import "self_cyc.hydro" as me

region text
	export noinline function run(): i64
		return 1
	end
end
EOF
for bad in bad_member cyc_a self_cyc; do
	write_main "$TMP/main_$bad.asm" app "$bad"
	build_both "$bad" -t sysv_x64 "$TMP/main_$bad.asm"
	[ "$BUILD_RC" != 0 ] || fail "$bad: expected a diagnostic"
done
grep -q "bad_member.hydro:5: error: unknown imported function" "$TMP/bad_member.reuse.out" || fail "missing member diagnostic"
grep -q "cyc_a.hydro:1: error: cyclic .hydro import of '.*cyc_b.hydro'" "$TMP/cyc_a.reuse.out" || fail "missing cycle diagnostic"
grep -q "self_cyc.hydro:2: error: cyclic .hydro import" "$TMP/self_cyc.reuse.out" || fail "missing self-import diagnostic"
ok "member, cycle and self-import diagnostics after cached roots match fresh loads"

# emit_main <out> <hydro modules...>: a root that imports the modules and emits
# only the first one's text (later modules are interface-only probes).
emit_main() {
	local out=$1
	shift
	{
		echo 'import "std/host_exe.asm" as host'
		local mod
		for mod in "$@"; do
			echo "import \"$mod.hydro\" as $mod"
		done
		cat <<EOF

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit $1.text

main:
	do
		frame save abi.lr, align 16
			invoke $1.run
		end
		ret
	end

text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF
	} >"$out"
}

# A warmed module reached late: tail.hydro (31 deep) is cached first, then a
# 40-deep chain ends in it, so a fresh load passes MAX_IMPORT_DEPTH.
mkdir -p "$TMP/deep"
for i in $(seq 1 30); do
	if [ "$i" -lt 30 ]; then
		printf 'import "c%d.hydro" as n\n\nexport const C%d = %d\n' $((i + 1)) "$i" "$i"
	else
		printf 'export const C%d = %d\n' "$i" "$i"
	fi >"$TMP/deep/c$i.hydro"
done
for i in $(seq 1 40); do
	if [ "$i" -lt 40 ]; then
		printf 'import "d%d.hydro" as n\n\nexport const D%d = %d\n' $((i + 1)) "$i" "$i"
	else
		printf 'import "tail.hydro" as n\n\nexport const D%d = %d\n' "$i" "$i"
	fi >"$TMP/deep/d$i.hydro"
done
printf 'import "c1.hydro" as n\n\nregion text\n\texport noinline function run(): i64\n\t\treturn 1\n\tend\nend\n' >"$TMP/deep/tail.hydro"
emit_main "$TMP/deep/main.asm" tail d1
build_both deep -t sysv_x64 "$TMP/deep/main.asm"
[ "$BUILD_RC" != 0 ] || fail "deep: expected the import depth limit"
grep -q "c24.hydro:1: error: cyclic .hydro import of '.*c25.hydro'" "$TMP/deep.reuse.out" || fail "missing import depth diagnostic"
ok "a warmed module reached past the import depth limit matches fresh loads"

# An .asm import cycle: the cache skips the back edge to ca.asm, which a root
# reaching cb.asm first must load (and fail to resolve ca's alias into cb).
mkdir -p "$TMP/asmcyc"
printf 'import "cb.asm" as cb\n\nCA = 7\nalias CB_VIA = cb.CB\n' >"$TMP/asmcyc/ca.asm"
printf 'import "ca.asm" as ca\n\nCB = 5\n' >"$TMP/asmcyc/cb.asm"
printf 'import "ca.asm" as a\n\nregion text\n\texport noinline function run(): i64\n\t\treturn a.CA as i64\n\tend\nend\n' >"$TMP/asmcyc/via_a.hydro"
printf 'import "cb.asm" as b\n\nregion text\n\texport noinline function run(): i64\n\t\treturn b.CB as i64\n\tend\nend\n' >"$TMP/asmcyc/via_b.hydro"
emit_main "$TMP/asmcyc/main.asm" via_a via_b
build_both asmcyc -t sysv_x64 "$TMP/asmcyc/main.asm"
[ "$BUILD_RC" != 0 ] || fail "asmcyc: expected a diagnostic"
grep -q "ca.asm:1: error: unresolved alias target" "$TMP/asmcyc.reuse.out" || fail "missing alias diagnostic behind the .asm cycle"
ok ".asm import cycles disable reuse and match fresh loads"

if [ -f tools/glyf/main.asm ]; then
	build_both glyf -t sysv_x64 --prune tools/glyf/main.asm
	[ "$BUILD_RC" = 0 ] || fail "glyf build failed"
	ok "GLYF image matches fresh loads"
fi

echo "=== $PASS Hydro interface reuse checks passed ==="
