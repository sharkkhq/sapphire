#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMPDIR="$(mktemp -d /tmp/opencode/test_obj_mc.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT

PASS=0
FAIL=0

pass() {
	echo "  [PASS] $1"
	PASS=$((PASS + 1))
}

fail() {
	echo "  [FAIL] $1"
	FAIL=$((FAIL + 1))
}

require_tool() {
	if ! command -v "$1" >/dev/null 2>&1; then
		echo "SKIP: required tool '$1' not found in PATH"
		exit 0
	fi
}

require_tool clang
require_tool ld64.lld
require_tool lld-link
require_tool llvm-ar
require_tool llvm-readobj
require_tool llvm-objdump
require_tool llvm-nm

# 1. Realistic multi-section Sapphire library (.text, .rodata, .data, .bss, export, extern, local/private labels, non-zero addend)
cat > "$TMPDIR/multi.asm" <<'EOF'
extern c_ext_add, function

MAGIC_CONST = 0x1234
export MAGIC_CONST

export compute_sum, function
export call_helper, function
export weak_fn, function, weak
export hidden_fn, function, hidden
export fn_ptr, object
export data_ptr, object
export ro_table, object
export bss_buf, object

region rodata, alloc, align=16
ro_table:
	qword 0x1111111122222222
ro_mid:
	qword 0x3333333344444444
	qword 0x5555555566666666
end

region data, write, align=8
fn_ptr:
	qword compute_sum
data_ptr:
	qword ro_table + 8
end

region bss, write, nobits, align=16
bss_buf:
	reserve u64[8], align=8
end

region text, exec, align=16
_local_mul:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r := a
		r *= b
		ret
	end

compute_sum:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			// Load from .rodata with non-zero addend (ro_table + 8)
			addr @t0, ro_table + 8
			t1 = mem64[t0]
			// Load via non-exported label inside .rodata
			addr @t0, ro_mid
			t0 = mem64[t0]
			// Store into .bss
			addr @r, bss_buf
			mem64[r] = t1
			// Reference a local label in .text
			addr @t1, .after_ref
			t1 = mem64[t1]
.after_ref:
			r := a
			r += b
			r += t0
		end
		ret
	end

call_helper:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		let sv0 @ abi.s0
		frame save abi.lr, abi.s0, align 16
			invoke _local_mul
			sv0 = r
			a = sv0
			b = 7
			invoke c_ext_add
		end
		ret
	end

weak_fn:
	do
		let r @ abi.ret0
		r = 42
		ret
	end

hidden_fn:
	do
		let r @ abi.ret0
		r = 99
		ret
	end
end
EOF

# 2. Real std/enc/codec.asm C-ABI library
cat > "$TMPDIR/codec_lib.asm" <<'EOF'
import "std/enc/codec.asm" as codec

export sap_hex_encode, function
export sap_utf8_validate, function

region text, exec, align=16
sap_hex_encode:
	do
		tail_invoke codec.hex_encode
	end

sap_utf8_validate:
	do
		tail_invoke codec.utf8_validate
	end

	emit codec.text
	align 16
	emit codec.rodata
end
EOF

# 3. C driver for Mach-O dylib & COFF/PE32+ exe linking
cat > "$TMPDIR/driver.c" <<'EOF'
#include <stdint.h>
#include <stddef.h>

extern uint64_t compute_sum(uint64_t a, uint64_t b);
extern uint64_t call_helper(uint64_t a, uint64_t b);
extern uint64_t weak_fn(void);
extern uint64_t (*fn_ptr)(uint64_t, uint64_t);
extern uint64_t *data_ptr;
extern uint64_t bss_buf[8];

extern size_t sap_hex_encode(const uint8_t *src, size_t len, uint8_t *dst, size_t cap);
extern uint64_t sap_utf8_validate(const uint8_t *src, size_t len);

uint64_t c_ext_add(uint64_t x, uint64_t y) {
	return x + y + 1;
}

uint64_t entry(void) {
	uint8_t out[16];
	uint8_t msg[4] = { 'A', 'B', 'C', 'D' };
	uint64_t v = compute_sum(10, 20);
	v += call_helper(3, 4);
	v += weak_fn();
	v += fn_ptr(1, 2);
	v += *data_ptr;
	v += bss_buf[0];
	v += sap_hex_encode(msg, 4, out, 16);
	v += sap_utf8_validate(msg, 4);
	return v;
}

int mainCRTStartup(void) {
	return (int)entry();
}
EOF

test_macho() {
	local abi="$1"
	local clang_arch="$2"
	local lld_arch="$3"
	local d="$TMPDIR/$abi"
	mkdir -p "$d"

	echo "=== Testing Mach-O 64 ($abi) ==="
	"$SAPPHIRE" build --target "$abi" --emit obj "$TMPDIR/multi.asm" -o "$d/multi.o"
	"$SAPPHIRE" build --target "$abi" --emit obj "$TMPDIR/codec_lib.asm" -o "$d/codec.o"

	# Verify object headers, sections, relocs, symbols, disassembly
	llvm-readobj --file-header --sections --relocs --symbols "$d/multi.o" > "$d/readobj.txt"
	grep -q "Format: Mach-O" "$d/readobj.txt" && pass "$abi: llvm-readobj Mach-O format" || fail "$abi: llvm-readobj Mach-O format"
	grep -q "FileType: Relocatable" "$d/readobj.txt" && pass "$abi: MH_OBJECT filetype" || fail "$abi: MH_OBJECT filetype"
	grep -q "Name: __text" "$d/readobj.txt" && pass "$abi: __TEXT,__text section" || fail "$abi: __TEXT,__text section"
	grep -q "Name: __const" "$d/readobj.txt" && pass "$abi: __TEXT,__const section" || fail "$abi: __TEXT,__const section"
	grep -q "Name: __data" "$d/readobj.txt" && pass "$abi: __DATA,__data section" || fail "$abi: __DATA,__data section"
	grep -q "Name: __bss" "$d/readobj.txt" && pass "$abi: __DATA,__bss section" || fail "$abi: __DATA,__bss section"
	grep -q "Name: _compute_sum" "$d/readobj.txt" && pass "$abi: _compute_sum symbol" || fail "$abi: _compute_sum symbol"
	grep -q "Name: _c_ext_add" "$d/readobj.txt" && pass "$abi: _c_ext_add extern symbol" || fail "$abi: _c_ext_add extern symbol"
	grep -q "Name: _MAGIC_CONST" "$d/readobj.txt" && pass "$abi: _MAGIC_CONST absolute symbol" || fail "$abi: _MAGIC_CONST absolute symbol"

	llvm-objdump -d -r "$d/multi.o" > "$d/objdump.txt"
	grep -q "<_compute_sum>:" "$d/objdump.txt" && pass "$abi: llvm-objdump -d -r disassembly" || fail "$abi: llvm-objdump -d -r disassembly"

	# Archive + symbol index
	llvm-ar rcs "$d/libmulti.a" "$d/multi.o" "$d/codec.o"
	llvm-nm --print-armap "$d/libmulti.a" > "$d/nm.txt"
	grep -q "_compute_sum" "$d/nm.txt" && grep -q "_sap_hex_encode" "$d/nm.txt" \
		&& pass "$abi: llvm-ar + llvm-nm -s archive index" || fail "$abi: llvm-ar + llvm-nm -s archive index"

	# Compile C driver + real ld64.lld link (0 warnings/errors)
	clang --target="${clang_arch}-apple-macosx11.0" -O2 -fno-stack-protector -c "$TMPDIR/driver.c" -o "$d/driver.o"
	if ! ld64.lld -arch "$lld_arch" -platform_version macos 11.0.0 11.0.0 -dylib -e _entry \
		"$d/driver.o" "$d/libmulti.a" -o "$d/out.dylib" 2>"$d/ld_err.txt"; then
		cat "$d/ld_err.txt"
		fail "$abi: ld64.lld failed"
		return
	fi
	if [ -s "$d/ld_err.txt" ]; then
		cat "$d/ld_err.txt"
		fail "$abi: ld64.lld produced warnings/errors"
	else
		pass "$abi: ld64.lld linked Mach-O dylib with 0 warnings/errors"
	fi

	# Verify resolved linked symbols & code
	llvm-objdump -d "$d/out.dylib" > "$d/dylib_dis.txt"
	grep -q "<_compute_sum>:" "$d/dylib_dis.txt" && grep -q "<_sap_hex_encode>:" "$d/dylib_dis.txt" \
		&& pass "$abi: linked dylib disassembles _compute_sum & _sap_hex_encode" || fail "$abi: linked dylib disassembly"
	llvm-nm "$d/out.dylib" | grep -q " T _entry" \
		&& pass "$abi: linked dylib exports _entry" || fail "$abi: linked dylib _entry"
}

test_coff() {
	local abi="$1"
	local clang_arch="$2"
	local lld_mach="$3"
	local d="$TMPDIR/$abi"
	mkdir -p "$d"

	echo "=== Testing COFF/PE32+ ($abi) ==="
	"$SAPPHIRE" build --target "$abi" --emit obj "$TMPDIR/multi.asm" -o "$d/multi.obj"
	"$SAPPHIRE" build --target "$abi" --emit obj "$TMPDIR/codec_lib.asm" -o "$d/codec.obj"

	# Verify object headers, sections, relocs, symbols, disassembly
	llvm-readobj --file-header --sections --relocs --symbols "$d/multi.obj" > "$d/readobj.txt"
	grep -q "Format: COFF" "$d/readobj.txt" && pass "$abi: llvm-readobj COFF format" || fail "$abi: llvm-readobj COFF format"
	grep -q "Name: .text" "$d/readobj.txt" && pass "$abi: .text section" || fail "$abi: .text section"
	grep -q "Name: .rdata" "$d/readobj.txt" && pass "$abi: .rdata section" || fail "$abi: .rdata section"
	grep -q "Name: .data" "$d/readobj.txt" && pass "$abi: .data section" || fail "$abi: .data section"
	grep -q "Name: .bss" "$d/readobj.txt" && pass "$abi: .bss section" || fail "$abi: .bss section"
	grep -q "Name: compute_sum" "$d/readobj.txt" && pass "$abi: compute_sum symbol (no leading _)" || fail "$abi: compute_sum symbol"
	grep -q "Name: c_ext_add" "$d/readobj.txt" && pass "$abi: c_ext_add extern symbol" || fail "$abi: c_ext_add extern symbol"
	grep -q "Name: MAGIC_CONST" "$d/readobj.txt" && pass "$abi: MAGIC_CONST absolute symbol" || fail "$abi: MAGIC_CONST absolute symbol"

	llvm-objdump -d -r "$d/multi.obj" > "$d/objdump.txt"
	grep -q "<compute_sum>:" "$d/objdump.txt" && pass "$abi: llvm-objdump -d -r disassembly" || fail "$abi: llvm-objdump -d -r disassembly"

	# Archive + symbol index
	llvm-ar rcs "$d/libmulti.lib" "$d/multi.obj" "$d/codec.obj"
	llvm-nm --print-armap "$d/libmulti.lib" > "$d/nm.txt"
	grep -q "compute_sum" "$d/nm.txt" && grep -q "sap_hex_encode" "$d/nm.txt" \
		&& pass "$abi: llvm-ar + llvm-nm -s archive index" || fail "$abi: llvm-ar + llvm-nm -s archive index"

	# Compile C driver + real lld-link PE32+ link (0 warnings/errors)
	clang --target="${clang_arch}-pc-windows-msvc" -O2 -fno-stack-protector -mno-stack-arg-probe \
		-c "$TMPDIR/driver.c" -o "$d/driver.obj"
	if ! lld-link "/machine:${lld_mach}" /subsystem:console /entry:mainCRTStartup /nodefaultlib \
		"$d/driver.obj" "$d/libmulti.lib" "/out:$d/out.exe" 2>"$d/ld_err.txt"; then
		cat "$d/ld_err.txt"
		fail "$abi: lld-link failed"
		return
	fi
	if [ -s "$d/ld_err.txt" ]; then
		cat "$d/ld_err.txt"
		fail "$abi: lld-link produced warnings/errors"
	else
		pass "$abi: lld-link linked PE32+ exe with 0 warnings/errors"
	fi

	# Verify linked PE32+ disassembly
	llvm-objdump -d "$d/out.exe" > "$d/exe_dis.txt"
	grep -q "file format coff" "$d/exe_dis.txt" \
		&& pass "$abi: linked PE32+ exe disassembles cleanly" || fail "$abi: linked PE32+ disassembly"
}

test_macho darwin_a64 aarch64 arm64
test_macho darwin_x64 x86_64  x86_64
test_coff  win64_x64  x86_64  X64
test_coff  win64_a64  aarch64 ARM64

echo "=== Testing --emit obj --defogger on Darwin & Win64 ==="
"$SAPPHIRE" build --target darwin_a64 --emit obj --defogger "$TMPDIR/dfg_darwin.defogger" "$TMPDIR/multi.asm" -o "$TMPDIR/dfg_darwin.o"
test -s "$TMPDIR/dfg_darwin.defogger" && pass "darwin_a64: --emit obj --defogger" || fail "darwin_a64: --emit obj --defogger"
"$SAPPHIRE" build --target win64_x64 --emit obj --defogger "$TMPDIR/dfg_win64.defogger" "$TMPDIR/multi.asm" -o "$TMPDIR/dfg_win64.obj"
test -s "$TMPDIR/dfg_win64.defogger" && pass "win64_x64: --emit obj --defogger" || fail "win64_x64: --emit obj --defogger"

echo ""
echo "Summary: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
