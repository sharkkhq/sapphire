#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
TMP="$(mktemp -d /tmp/hydro-select.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
arch="$(uname -m)"
case "$arch" in aarch64) host=aapcs64 ;; x86_64) host=sysv_x64 ;; *) echo "unsupported host: $arch" >&2; exit 1 ;; esac
if [[ -z "${SAPPHIRE:-}" ]]; then
	./bootstrap/sapphire build --no-cache -t "$host" src/sapphire.asm -o "$TMP/sapphire"
	chmod +x "$TMP/sapphire"
	SAPPHIRE="$TMP/sapphire"
fi
if [[ -z "${HYDRO:-}" ]]; then
	"$SAPPHIRE" build --opt safe -t "$host" tools/hydro/hydro.asm -o "$TMP/hydro"
	chmod +x "$TMP/hydro"
	HYDRO="$TMP/hydro"
fi
run_x64() {
	if [[ "$arch" == x86_64 ]]; then "$@"; else
		local runner="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
		if [[ -z "$runner" && -x /usr/local/bin/qemu-x86_64 ]]; then runner=/usr/local/bin/qemu-x86_64; fi
		[[ -n "$runner" ]] || { echo 'need qemu-x86_64' >&2; return 1; }
		"$runner" "$@"
	fi
}
run_a64() {
	if [[ "$arch" == aarch64 ]]; then "$@"; else
		local runner="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
		[[ -n "$runner" ]] || { echo 'need qemu-aarch64' >&2; return 1; }
		"$runner" "$@"
	fi
}

cat > "$TMP/select.hydro" <<'EOF'
region text
	enum Choice: u32
		First = 3
		Second = 8
	end
	noinline function u64v(c: bool, a: u64, b: u64): u64
		return select(c, a, b)
	end
	noinline function i64v(c: bool, a: i64, b: i64): i64
		return select(c, a, b)
	end
	noinline function i32v(c: bool, a: i32, b: i32): i32
		return select(c, a, b)
	end
	noinline function u8v(c: bool, a: u8, b: u8): u8
		return select(c, a, b)
	end
	noinline function boolv(c: bool, a: bool, b: bool): bool
		return select(c, a, b)
	end
	noinline function ptrv(c: bool, a: *const u8, b: *const u8): *const u8
		return select(c, a, b)
	end
	noinline function enumv(c: bool, a: Choice, b: Choice): Choice
		return select(c, a, b)
	end
	noinline function f32v(c: bool, a: f32, b: f32): f32
		return select(c, a, b)
	end
	noinline function f64v(c: bool, a: f64, b: f64): f64
		return select(c, a, b)
	end
	noinline function nested(c: bool, d: bool, a: u64, b: u64, e: u64): u64
		return select(c, select(d, a, b), select(d, b, e))
	end
	noinline function step(p: *u64, n: u64): u64
		p[0] = p[0] * 10 + n
		return n
	end
	noinline function order(p: *u64, c: bool): u64
		return select((step(p, c as u64) ~= 0), step(p, 2), step(p, 3))
	end
	noinline function bits32(v: f32): u32
		return (&v as *const u32)[0]
	end
	noinline function bits64(v: f64): u64
		return (&v as *const u64)[0]
	end
	export function hydro_main(): u64
		local p: u64 = 0
		local one: u8 = 1
		local two: u8 = 2
		if u64v(true, 0x123456789abcdef0, 17) ~= 0x123456789abcdef0 then return 1 end
		if u64v(false, 0x123456789abcdef0, 17) ~= 17 then return 2 end
		if i64v(true, -9223372036854775807, 27) ~= -9223372036854775807 then return 3 end
		if i64v(false, -9223372036854775807, 27) ~= 27 then return 4 end
		if i32v(true, -2147483647, 99) ~= -2147483647 then return 5 end
		if i32v(false, -2147483647, 99) ~= 99 then return 6 end
		if u8v(true, 255, 7) ~= 255 then return 7 end
		if u8v(false, 255, 7) ~= 7 then return 8 end
		if not boolv(true, true, false) then return 9 end
		if boolv(false, true, false) then return 10 end
		if boolv(true, false, true) then return 11 end
		if not boolv(false, false, true) then return 12 end
		if ptrv(true, &one, &two) ~= &one then return 13 end
		if ptrv(false, &one, &two) ~= &two then return 14 end
		if ptrv(true, nil, &two) ~= nil then return 15 end
		if ptrv(false, nil, &two) ~= &two then return 16 end
		if enumv(true, Choice.First, Choice.Second) ~= Choice.First then return 17 end
		if enumv(false, Choice.First, Choice.Second) ~= Choice.Second then return 18 end
		if f32v(true, 1.25, -2.5) ~= 1.25 then return 19 end
		if f32v(false, 1.25, -2.5) ~= -2.5 then return 20 end
		if f64v(true, -3.5, 7.25) ~= -3.5 then return 21 end
		if f64v(false, -3.5, 7.25) ~= 7.25 then return 22 end
		if bits32(f32v(true, -0.0, 0.0)) ~= 0x80000000 then return 23 end
		if bits64(f64v(false, -0.0, 0.0)) ~= 0 then return 24 end
		if nested(true, false, 11, 22, 33) ~= 22 then return 25 end
		if nested(false, true, 11, 22, 33) ~= 22 then return 26 end
		if nested(false, false, 11, 22, 33) ~= 33 then return 27 end
		if nested(true, true, 11, 22, 33) ~= 11 then return 28 end
		if order(&p, false) ~= 3 or p ~= 23 then return 29 end
		p = 0
		if order(&p, true) ~= 2 or p ~= 123 then return 30 end
		return 0
	end
	export function main(argc: u64, argv: **const u8, envp: **const u8): i64
		return hydro_main() as i64
	end
end
EOF

cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "MODULE" as prog
org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_bss + 4096)
align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke prog.hydro_main
		a0 := r0
		sys_trap sys.SYS_EXIT_GROUP
	end
emit prog.text
_text_end:
align 0x1000
_bss:
EOF

"$SAPPHIRE" build --target aapcs64 tools/hydro/hydro.asm -o "$TMP/hydro_a64"
"$SAPPHIRE" build --target sysv_x64 tools/hydro/hydro.asm -o "$TMP/hydro_x64"
chmod +x "$TMP/hydro_a64" "$TMP/hydro_x64"
run_a64 "$TMP/hydro_a64" compile --reproducible "$TMP/select.hydro" -o "$TMP/select_a64.asm"
run_x64 "$TMP/hydro_x64" compile --reproducible "$TMP/select.hydro" -o "$TMP/select_x64.asm"
cmp "$TMP/select_a64.asm" "$TMP/select_x64.asm"
"$HYDRO" compile --reproducible "$TMP/select.hydro" -o "$TMP/select.asm"
cmp "$TMP/select.asm" "$TMP/select_a64.asm"
grep -q 'cmovne @t0, @t1' "$TMP/select.asm"
grep -q 'csel @t0, @t1, @t0, ne' "$TMP/select.asm"
if grep -q 'invoke select' "$TMP/select.asm"; then exit 1; fi

for module in select.asm select.hydro; do
	sed "s|MODULE|$module|" "$TMP/harness.asm" > "$TMP/${module##*.}_harness.asm"
	for target in aapcs64 sysv_x64; do
		name="$TMP/${module##*.}_$target"
		if [[ "$module" == select.hydro ]]; then
			"$SAPPHIRE" build --no-legacy-hydro-text --target "$target" -I "$TMP" "$TMP/${module##*.}_harness.asm" -o "$name"
		else
			"$SAPPHIRE" build --target "$target" -I "$TMP" "$TMP/${module##*.}_harness.asm" -o "$name"
		fi
		chmod +x "$name"
		if [[ "$target" == aapcs64 ]]; then run_a64 "$name"; else run_x64 "$name"; fi
		llvm-objdump -d "$name" > "$TMP/disas"
		if [[ "$target" == aapcs64 ]]; then
			grep -q 'csel' "$TMP/disas"
		else
			grep -q 'cmovne' "$TMP/disas"
		fi
	done
done

for target in aapcs64 sysv_x64; do
	"$HYDRO" build --entry main -t "$target" "$TMP/select.hydro" -o "$TMP/hydrobuild_$target"
	chmod +x "$TMP/hydrobuild_$target"
	if [[ "$target" == aapcs64 ]]; then run_a64 "$TMP/hydrobuild_$target"; else run_x64 "$TMP/hydrobuild_$target"; fi
	"$HYDRO" check -t "$target" std/audio/simd.hydro
	"$HYDRO" compile -t "$target" --reproducible std/audio/simd.hydro -o "$TMP/audio_$target.asm"
	grep -q 'region text, requires=simd128' "$TMP/audio_$target.asm"
	"$SAPPHIRE" check --target "$target" "$TMP/audio_$target.asm"
	"$SAPPHIRE" build --target "$target" --emit obj std/audio/simd.hydro -o "$TMP/audio_$target.o"
done

for spec in 'select(1, 2, 3)|select condition must be bool' 'select(true, 1 as u32, 2 as u64)|select operands must have matching scalar, pointer, or enum types' 'select(true, 1, 2.0)|select operands must have matching scalar, pointer, or enum types' 'select(true, p, q)|select operands must have matching scalar, pointer, or enum types' 'select(true, 1, 2, 3)|wrong number of arguments' 'select(true, 1)|wrong number of arguments'; do
	expr="${spec%%|*}"; message="${spec#*|}"
	cat > "$TMP/bad.hydro" <<EOF
region text
struct Pair
	a: u64
end
export function bad(): u64
	local p: Pair = {a = 1}
	local q: Pair = {a = 2}
	return $expr
end
end
EOF
	if "$HYDRO" check "$TMP/bad.hydro" > "$TMP/error" 2>&1; then echo "unexpected hydro success: $expr" >&2; exit 1; fi
	grep -q "$message" "$TMP/error"
	if "$SAPPHIRE" check --target aapcs64 "$TMP/bad.hydro" > "$TMP/error" 2>&1; then echo "unexpected direct success: $expr" >&2; exit 1; fi
	grep -q "$message" "$TMP/error"
done
cat > "$TMP/bool.hydro" <<'EOF'
region text
export function bad(): bool
	return select(true, 1, 2)
end
end
EOF
if "$HYDRO" check "$TMP/bool.hydro" > "$TMP/error" 2>&1; then exit 1; fi
grep -q 'type mismatch' "$TMP/error"
if "$SAPPHIRE" check --target aapcs64 "$TMP/bool.hydro" > "$TMP/error" 2>&1; then exit 1; fi
grep -q 'type mismatch' "$TMP/error"
cat > "$TMP/void.hydro" <<'EOF'
region text
function nothing()
end
export function bad(): u64
	return select(true, nothing(), nothing())
end
end
EOF
if "$HYDRO" check "$TMP/void.hydro" > "$TMP/error" 2>&1; then exit 1; fi
grep -q 'select operands must have matching scalar, pointer, or enum types' "$TMP/error"
if "$SAPPHIRE" check --target aapcs64 "$TMP/void.hydro" > "$TMP/error" 2>&1; then exit 1; fi
grep -q 'select operands must have matching scalar, pointer, or enum types' "$TMP/error"

echo 'PASS: branchless Hydro select, cross-architecture parity, direct import, and portable audio SIMD'
