#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="$ROOT/sapphire"
HYDRO="$ROOT/hydro"
TMP="$(mktemp -d /tmp/opencode/hydro_agg_161.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Compile & Verify Issue #161 Comprehensive Aggregate Copy Suite ==="
cat > "$TMP/agg161.hydro" << 'EOF'
export struct Empty
end

export struct Rec1
	b0: u8
end

export struct Rec3, packed
	a: u16
	b: u8
end

export struct Rec4
	x: u32
end

export struct Rec5, packed
	a: u32
	b: u8
end

export struct Rec7, packed
	a: u32
	b: u16
	c: u8
end

export struct Rec8
	v: u64
end

export struct Rec13, packed
	a: u64
	b: u32
	c: u8
end

export struct PropEntry
	key:    u64
	val:    u64
	setter: u64
	attrs:  u32
	hash:   u32
end

export struct Outer
	tag:  u64
	prop: PropEntry
	arr:  [4]u64
end

export struct Big64
	w: [8]u64
end

export struct Big65, packed
	w:    [8]u64
	tail: u8
end

export struct Big71, packed
	w:  [8]u64
	t4: u32
	t2: u16
	t1: u8
end

export struct Big200
	w: [25]u64
end

export enum Color: u32
	RED = 1
	BLUE = 2
end

region text
	export function enum_id(c: Color): Color
		return c
	end

	// Exact Issue #161 reproducer: out.* = arr[idx]
	export function copy_entry(arr: *PropEntry, idx: u64, out: *PropEntry)
		out.* = arr[idx]
	end

	export function test_all(): u64
		// 1. PropEntry (32B): out.* = arr[idx], arr[w] = arr[i], self-copy, local init & assign
		local entries: [3]PropEntry
		entries[0] = { key = 0x1111222233334444, val = 0x5555666677778888, setter = 0x9999aaaabbbbcccc, attrs = 0x12345678, hash = 0xdeadbeef }
		entries[1] = { key = 0x1020304050607080, val = 0xa0b0c0d0e0f00102, setter = 0x030405060708090a, attrs = 0xcafebabe, hash = 0xfeedface }
		entries[2] = { ..0 }

		local out: PropEntry = { ..0 }
		copy_entry(&entries[0], 1, &out)
		if out.key ~= 0x1020304050607080 then return 1 end
		if out.val ~= 0xa0b0c0d0e0f00102 then return 2 end
		if out.setter ~= 0x030405060708090a then return 3 end
		if out.attrs ~= 0xcafebabe then return 4 end
		if out.hash ~= 0xfeedface then return 5 end

		// arr[w] = arr[i] and self-copy arr[1] = arr[1]
		entries[2] = entries[0]
		entries[1] = entries[1]
		if entries[2].key ~= 0x1111222233334444 then return 6 end
		if entries[2].hash ~= 0xdeadbeef then return 7 end
		if entries[1].val ~= 0xa0b0c0d0e0f00102 then return 8 end

		// NK_LOCAL from arr[idx], ptr.*, and local ident
		local loc1: PropEntry = entries[0]
		local p_ent: *PropEntry = &entries[1]
		local loc2: PropEntry = p_ent.*
		local loc3: PropEntry = loc1
		if loc2.setter ~= 0x030405060708090a then return 9 end
		if loc3.attrs ~= 0x12345678 then return 10 end

		// NK_ASSIGN (NK_IDENT) from arr[idx], ptr.*, local
		loc3 = entries[1]
		if loc3.hash ~= 0xfeedface then return 11 end
		loc3 = loc1
		if loc3.key ~= 0x1111222233334444 then return 12 end

		// 2. Nested struct & array copy + record_init non-literal aggregate field!
		local a1: [4]u64
		a1[0] = 100
		a1[1] = 200
		a1[2] = 300
		a1[3] = 400
		local a2: [4]u64 = a1
		if a2[0] ~= 100 or a2[3] ~= 400 then return 13 end

		local o1: Outer = { tag = 77, prop = entries[0], arr = a1 }
		if o1.tag ~= 77 then return 14 end
		if o1.prop.val ~= 0x5555666677778888 then return 15 end
		if o1.prop.hash ~= 0xdeadbeef then return 16 end
		if o1.arr[1] ~= 200 or o1.arr[3] ~= 400 then return 17 end

		local o2: Outer = { ..0 }
		local po2: *Outer = &o2
		po2.prop = p_ent.*
		po2.arr = a2
		if o2.prop.key ~= 0x1020304050607080 then return 18 end
		if o2.prop.attrs ~= 0xcafebabe then return 19 end
		if o2.arr[2] ~= 300 then return 20 end

		// 3. Size 0, 1, 3, 4, 5, 7, 8, 13 packed structs with adjacent sentinel guards (zero overwrite!)
		local e0: Empty
		local e1: Empty = e0
		e0 = e1

		local guard_buf: [32]u8
		local gi: u64 = 0
		while gi < 32 do
			guard_buf[gi] = 0xA5
			gi += 1
		end

		local s1_src: Rec1 = { b0 = 0x42 }
		local p1: *Rec1 = (&guard_buf[0]) as *Rec1
		p1.* = s1_src
		if guard_buf[0] ~= 0x42 or guard_buf[1] ~= 0xA5 then return 21 end

		local s3_src: Rec3 = { a = 0x1234, b = 0x56 }
		local p3: *Rec3 = (&guard_buf[2]) as *Rec3
		p3.* = s3_src
		if p3.a ~= 0x1234 or p3.b ~= 0x56 or guard_buf[5] ~= 0xA5 then return 22 end

		// Size 4 struct (previously stored low 32 bits of src_ptr!)
		local s4_src: Rec4 = { x = 0x89abcdef }
		local p4: *Rec4 = (&guard_buf[8]) as *Rec4
		p4.* = s4_src
		if p4.x ~= 0x89abcdef or guard_buf[12] ~= 0xA5 then return 23 end

		local s5_src: Rec5 = { a = 0x11223344, b = 0x99 }
		local p5: *Rec5 = (&guard_buf[13]) as *Rec5
		p5.* = s5_src
		if p5.a ~= 0x11223344 or p5.b ~= 0x99 or guard_buf[18] ~= 0xA5 then return 24 end

		local s7_src: Rec7 = { a = 0x22334455, b = 0x6677, c = 0x88 }
		local p7: *Rec7 = (&guard_buf[19]) as *Rec7
		p7.* = s7_src
		if p7.a ~= 0x22334455 or p7.b ~= 0x6677 or p7.c ~= 0x88 or guard_buf[26] ~= 0xA5 then return 25 end

		local s8_src: Rec8 = { v = 0x0123456789abcdef }
		local s8_dst: Rec8 = { ..0 }
		local p8: *Rec8 = &s8_dst
		p8.* = s8_src
		if s8_dst.v ~= 0x0123456789abcdef then return 26 end

		local s13_src: Rec13 = { a = 0xfedcba9876543210, b = 0x55667788, c = 0x33 }
		local s13_dst: Rec13 = { ..0 }
		s13_dst = s13_src
		if s13_dst.a ~= 0xfedcba9876543210 or s13_dst.b ~= 0x55667788 or s13_dst.c ~= 0x33 then return 27 end

		// 4. Boundary sizes: 64B (exact unroll), 65B (loop + 1), 71B (loop + 4+2+1), 200B (loop)
		local b64_s: Big64
		local b64_d: Big64
		local k: u64 = 0
		while k < 8 do
			b64_s.w[k] = 0x1000 + k
			k += 1
		end
		local pb64: *Big64 = &b64_d
		pb64.* = b64_s
		if b64_d.w[0] ~= 0x1000 or b64_d.w[7] ~= 0x1007 then return 28 end

		local b65_s: Big65 = { ..0 }
		b65_s.w[0] = 0xaa00
		b65_s.w[7] = 0xaa07
		b65_s.tail = 0x7E
		local b65_d: Big65 = b65_s
		if b65_d.w[0] ~= 0xaa00 or b65_d.w[7] ~= 0xaa07 or b65_d.tail ~= 0x7E then return 29 end

		local b71_s: Big71 = { ..0 }
		b71_s.w[0] = 0xbb00
		b71_s.w[7] = 0xbb07
		b71_s.t4 = 0x12345678
		b71_s.t2 = 0x9abc
		b71_s.t1 = 0xde
		local b71_d: Big71 = { ..0 }
		local pb71: *Big71 = &b71_d
		pb71.* = b71_s
		if b71_d.w[0] ~= 0xbb00 or b71_d.w[7] ~= 0xbb07 or b71_d.t4 ~= 0x12345678 or b71_d.t2 ~= 0x9abc or b71_d.t1 ~= 0xde then return 30 end

		local b200_s: Big200
		local b200_d: Big200
		k = 0
		while k < 25 do
			b200_s.w[k] = 0x50000 + k * 3
			k += 1
		end
		b200_d = b200_s
		if b200_d.w[0] ~= 0x50000 or b200_d.w[12] ~= 0x50024 or b200_d.w[24] ~= 0x50048 then return 31 end

		// 5. Enum by-value param/return still works
		if enum_id(Color.BLUE) ~= Color.BLUE then return 32 end

		return 42
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/agg161.hydro" -o "$TMP/agg161.asm"

cat > "$TMP/harness.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "agg161.asm" as agg

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke agg.test_all
		a0 := r0
		invoke osproc.exit
	end

emit agg.text
emit osproc.text
text_end:
align 4096
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/harness.asm" >/dev/null
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_x64"
"$KY" build --target aapcs64 -I "$TMP" "$TMP/harness.asm" -o "$TMP/run_a64"
chmod +x "$TMP/run_x64" "$TMP/run_a64"

set +e
run_x64 "$TMP/run_x64"
rc_x64=$?
run_a64 "$TMP/run_a64"
rc_a64=$?
set -e
if [ "$rc_x64" -ne 42 ] || [ "$rc_a64" -ne 42 ]; then
	echo "FAIL: agg161 execution failed (x64=$rc_x64, a64=$rc_a64, expected 42)"
	exit 1
fi
echo "  PASS: all 32 aggregate copy runtime checks passed on sysv_x64 & aapcs64 + contracts PROVEN"

echo "=== 2. Negative Sema Soundness Locks ==="
expect_err() {
	local name="$1"
	local src="$2"
	printf '%s\n' "$src" > "$TMP/neg.hydro"
	if "$HYDRO" check "$TMP/neg.hydro" >/dev/null 2>&1; then
		echo "FAIL: expected compile error for $name"
		exit 1
	fi
	echo "  PASS: rejected $name"
}

expect_err "by-value struct param" '
struct P
	x: u64
	y: u64
end
region text
	function f(p: P): u64
		return p.x
	end
end'

expect_err "by-value struct return" '
struct P
	x: u64
end
region text
	function f(): P
		local p: P = { x = 1 }
		return p
	end
end'

expect_err "by-value array param" '
region text
	function f(a: [4]u64): u64
		return a[0]
	end
end'

expect_err "aggregate const decl" '
struct P
	x: u64
end
const C: P = 0
region text
	function f(): u64
		return 0
	end
end'

expect_err "aggregate == comparison" '
struct P
	x: u64
	y: u64
end
region text
	function f(a: *P, b: *P): bool
		return a.* == b.*
	end
end'

expect_err "transitive *const nested field write" '
struct Inner
	x: u64
end
struct Outer
	sub: Inner
	arr: [4]u64
end
region text
	function f(p: *const Outer)
		p.sub.x = 42
	end
end'

expect_err "transitive *const nested array element write" '
struct Outer
	arr: [4]u64
end
region text
	function f(p: *const Outer)
		p.arr[0] = 99
	end
end'

expect_err "OP_ADDR stripping *const via &p.sub" '
struct Inner
	x: u64
end
struct Outer
	sub: Inner
end
region text
	function f(p: *const Outer)
		local mp: *Inner = &p.sub
		mp.x = 42
	end
end'

expect_err "method auto-ref stripping *const via p.sub:mutate()" '
struct Inner
	x: u64
end
struct Outer
	sub: Inner
end
region text
	function Inner.mutate(self: *Inner)
		self.x = 1
	end
	function f(p: *const Outer)
		p.sub:mutate()
	end
end'

expect_err "asm portable aggregate in/out binding" '
struct Pair
	a: u64
	b: u64
end
region text
	function f(): u64
		local p: Pair = { a = 1, b = 2 }
		asm portable (in(x = p @ abi.arg0), clobbers(flags))
			x = x
		end
		return p.a
	end
end'

expect_err "const float decl rejected" '
const F: f64 = 1
region text
	function f(): u64
		return 0
	end
end'

expect_err "struct type identifier as lvalue base" '
struct Foo
	x: u64
end
region text
	function f()
		Foo.x = 1
	end
end'

echo "=== ALL ISSUE #161 HYDRO AGGREGATE COPY TESTS PASSED ==="
