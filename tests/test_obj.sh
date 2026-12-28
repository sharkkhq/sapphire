#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="./sapphire"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Priority 4 Verification: Relocatable ELF64 Objects (--emit obj) ==="

# ----------------------------------------------------------------------------
# 1. Native AArch64: C <-> Asm, cross-object refs, GCC & Clang, GNU ld & LLD,
#    non-PIE, PIE, and Shared Library (.so with GOT/PIC)
# ----------------------------------------------------------------------------
cat > "$TMP/a64_lib.asm" << 'EOF'
export asm_add_scaled, function
export asm_call_c_and_malloc, function
export asm_read_rodata, function
export asm_bump_bss, function
export asm_weak_val, function, weak
export asm_hidden_helper, function, hidden
export shared_counter, object
export shared_bss_buf, object

extern c_combine, function
extern malloc, function
extern free, function
extern ext_factor, object

region rodata, alloc, align=16
ro_table:
	qword 100, 200, 300, 400
end

region data, alloc, write, align=8
shared_counter:
	qword 10
data_ptr_to_counter:
	qword shared_counter
end

region bss, alloc, write, nobits, align=16
shared_bss_buf:
	fill 64
end

region text, alloc, exec, align=16
// u64 asm_add_scaled(u64 a, u64 b) -> (a + b) * ext_factor + shared_counter
// Uses PIC-safe GOT addressing for external & exported globals so it links
// cleanly into non-PIE, PIE, and shared libraries (.so)!
asm_add_scaled:
	add x0, x0, x1
	adrp x2, got(ext_factor)
	ldr x2, [x2, got_lo12(ext_factor)]
	ldr x3, [x2]
	mul x0, x0, x3
	adrp x4, got(shared_counter)
	ldr x4, [x4, got_lo12(shared_counter)]
	ldr x5, [x4]
	add x0, x0, x5
	ret

// u64 asm_call_c_and_malloc(u64 x, u64 y)
// Allocates 16 bytes via libc malloc, stores x and y, calls C c_combine(p[0], p[1]),
// frees buffer via libc free, returns result + asm_hidden_helper().
asm_call_c_and_malloc:
	frame save x19, x20, x21, x29, x30
		mov x19, x0
		mov x20, x1
		mov x0, 16
		bl malloc
		mov x21, x0
		str x19, [x21, 0]
		str x20, [x21, 8]
		ldr x0, [x21, 0]
		ldr x1, [x21, 8]
		bl c_combine
		mov x19, x0
		mov x0, x21
		bl free
		bl asm_hidden_helper
		add x0, x19, x0
	end
	ret

// u64 asm_read_rodata(u64 idx) -> ro_table[idx] (local cross-section ref)
asm_read_rodata:
	adrp x1, ro_table
	add x1, x1, lo12(ro_table)
	ldr x0, [x1, x0, lsl 3]
	ret

// u64 asm_bump_bss(u64 delta) -> shared_bss_buf[0] += delta; return new value
asm_bump_bss:
	adrp x1, got(shared_bss_buf)
	ldr x1, [x1, got_lo12(shared_bss_buf)]
	ldr x2, [x1]
	add x2, x2, x0
	str x2, [x1]
	mov x0, x2
	ret

// Weak function (overridden by strong symbol in a64_extra.asm)
asm_weak_val:
	mov x0, 111
	ret

// Hidden function (not exported outside DSO, direct PC-rel call within module)
asm_hidden_helper:
	mov x0, 7
	ret
end
EOF

cat > "$TMP/a64_extra.asm" << 'EOF'
export asm_weak_val, function
export ext_factor, object
export asm_cross_obj_sum, function

extern asm_read_rodata, function
extern shared_counter, object

region data, alloc, write, align=8
ext_factor:
	qword 3
end

region text, alloc, exec, align=16
// Strong override of asm_weak_val
asm_weak_val:
	mov x0, 222
	ret

// Calls function & reads data from a64_lib.o
asm_cross_obj_sum:
	frame save x19, x29, x30
		mov x0, 2
		bl asm_read_rodata
		mov x19, x0
		adrp x1, got(shared_counter)
		ldr x1, [x1, got_lo12(shared_counter)]
		ldr x2, [x1]
		add x0, x19, x2
	end
	ret
end
EOF

cat > "$TMP/driver.c" << 'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern uint64_t asm_add_scaled(uint64_t a, uint64_t b);
extern uint64_t asm_call_c_and_malloc(uint64_t x, uint64_t y);
extern uint64_t asm_read_rodata(uint64_t idx);
extern uint64_t asm_bump_bss(uint64_t delta);
extern uint64_t asm_weak_val(void);
extern uint64_t asm_cross_obj_sum(void);
extern uint64_t shared_counter;
extern uint64_t ext_factor;

uint64_t c_combine(uint64_t a, uint64_t b) {
    return a * 10 + b;
}

int main(void) {
    if (shared_counter != 10) { fprintf(stderr, "FAIL shared_counter=%llu\n", (unsigned long long)shared_counter); return 1; }
    if (ext_factor != 3)      { fprintf(stderr, "FAIL ext_factor=%llu\n", (unsigned long long)ext_factor); return 1; }

    uint64_t r1 = asm_add_scaled(4, 5); // (4+5)*3 + 10 = 37
    if (r1 != 37) { fprintf(stderr, "FAIL r1=%llu\n", (unsigned long long)r1); return 1; }

    shared_counter = 20;
    uint64_t r2 = asm_add_scaled(4, 5); // (4+5)*3 + 20 = 47
    if (r2 != 47) { fprintf(stderr, "FAIL r2=%llu\n", (unsigned long long)r2); return 1; }

    uint64_t r3 = asm_call_c_and_malloc(6, 8); // (6*10+8) + 7 = 75
    if (r3 != 75) { fprintf(stderr, "FAIL r3=%llu\n", (unsigned long long)r3); return 1; }

    uint64_t r4 = asm_read_rodata(3); // 400
    if (r4 != 400) { fprintf(stderr, "FAIL r4=%llu\n", (unsigned long long)r4); return 1; }

    uint64_t r5 = asm_bump_bss(13); // 0 + 13 = 13
    uint64_t r6 = asm_bump_bss(29); // 13 + 29 = 42
    if (r5 != 13 || r6 != 42) { fprintf(stderr, "FAIL bss %llu %llu\n", (unsigned long long)r5, (unsigned long long)r6); return 1; }

    uint64_t r7 = asm_weak_val(); // strong override = 222
    if (r7 != 222) { fprintf(stderr, "FAIL weak=%llu\n", (unsigned long long)r7); return 1; }

    uint64_t r8 = asm_cross_obj_sum(); // ro_table[2](300) + shared_counter(20) = 320
    if (r8 != 320) { fprintf(stderr, "FAIL cross=%llu\n", (unsigned long long)r8); return 1; }

    printf("ALL_OK:%llu,%llu,%llu,%llu,%llu,%llu,%llu\n",
           (unsigned long long)r1, (unsigned long long)r2, (unsigned long long)r3,
           (unsigned long long)r4, (unsigned long long)r6, (unsigned long long)r7,
           (unsigned long long)r8);
    return 0;
}
EOF

# Assemble relocatable ELF64 objects with `build --emit obj`
"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/a64_lib.asm" -o "$TMP/a64_lib.o"
"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/a64_extra.asm" -o "$TMP/a64_extra.o"

# Verify deterministic/reproducible byte-identical object generation
"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/a64_lib.asm" -o "$TMP/a64_lib_2.o"
cmp "$TMP/a64_lib.o" "$TMP/a64_lib_2.o"
echo "PASS: AArch64 .o generation is byte-identical reproducible!"

# Check symbol bindings/visibilities/types via readelf
readelf -sW "$TMP/a64_lib.o" | grep -q "FUNC.*WEAK.*DEFAULT.*asm_weak_val"
readelf -sW "$TMP/a64_lib.o" | grep -q "FUNC.*GLOBAL.*HIDDEN.*asm_hidden_helper"
readelf -sW "$TMP/a64_lib.o" | grep -q "OBJECT.*GLOBAL.*DEFAULT.*shared_counter"
readelf -sW "$TMP/a64_lib.o" | grep -q "FUNC.*GLOBAL.*DEFAULT.*UND.*malloc"
echo "PASS: AArch64 symbol table bindings, visibilities, types, and UND externs verified!"

# Test 1A: GCC + GNU ld (PIE)
$A64_CC -O2 -fPIE -pie "$TMP/driver.c" "$TMP/a64_lib.o" "$TMP/a64_extra.o" -o "$TMP/app_gcc_pie"
OUT=$(run_a64 "$TMP/app_gcc_pie")
[ "$OUT" = "ALL_OK:37,47,75,400,42,222,320" ]
echo "PASS: AArch64 GCC + GNU ld (PIE) linked & executed: $OUT"

# Test 1B: GCC + GNU ld (non-PIE)
$A64_CC -O2 -fno-PIE -no-pie "$TMP/driver.c" "$TMP/a64_lib.o" "$TMP/a64_extra.o" -o "$TMP/app_gcc_nopie"
OUT=$(run_a64 "$TMP/app_gcc_nopie")
[ "$OUT" = "ALL_OK:37,47,75,400,42,222,320" ]
echo "PASS: AArch64 GCC + GNU ld (non-PIE) linked & executed: $OUT"

# Test 1C: Clang + GNU ld (PIE)
$A64_CLANG -O2 -fPIE -pie -fuse-ld=bfd "$TMP/driver.c" "$TMP/a64_lib.o" "$TMP/a64_extra.o" -o "$TMP/app_clang_bfd"
OUT=$(run_a64 "$TMP/app_clang_bfd")
[ "$OUT" = "ALL_OK:37,47,75,400,42,222,320" ]
echo "PASS: AArch64 Clang + GNU ld (PIE) linked & executed: $OUT"

# Test 1D: Clang + LLVM LLD (PIE)
$A64_CLANG -O2 -fPIE -pie -fuse-ld=lld "$TMP/driver.c" "$TMP/a64_lib.o" "$TMP/a64_extra.o" -o "$TMP/app_clang_lld"
OUT=$(run_a64 "$TMP/app_clang_lld")
[ "$OUT" = "ALL_OK:37,47,75,400,42,222,320" ]
echo "PASS: AArch64 Clang + LLVM LLD (PIE) linked & executed: $OUT"

# Test 1E: Shared Library (.so) built with GCC and Clang+LLD, linked and executed!
$A64_CC -shared "$TMP/a64_lib.o" "$TMP/a64_extra.o" -o "$TMP/libsapphire_gcc.so"
# Verify hidden symbol is NOT dynamically exported in .dynsym
if readelf --dyn-syms -W "$TMP/libsapphire_gcc.so" | grep -q "asm_hidden_helper"; then
    echo "FAIL: hidden symbol leaked into .dynsym!" >&2
    exit 1
fi
$A64_CC -O2 "$TMP/driver.c" -Wl,-rpath,"$TMP" -Wl,--export-dynamic "$TMP/libsapphire_gcc.so" -o "$TMP/app_so_gcc"
OUT=$(run_a64 "$TMP/app_so_gcc")
[ "$OUT" = "ALL_OK:37,47,75,400,42,222,320" ]
echo "PASS: AArch64 Shared Library (.so) via GCC + GNU ld linked & executed (hidden symbol stripped from .dynsym)!"

$A64_CLANG -shared -fuse-ld=lld "$TMP/a64_lib.o" "$TMP/a64_extra.o" -o "$TMP/libsapphire_lld.so"
$A64_CLANG -O2 -fuse-ld=lld "$TMP/driver.c" -Wl,-rpath,"$TMP" -Wl,--export-dynamic "$TMP/libsapphire_lld.so" -o "$TMP/app_so_lld"
OUT=$(run_a64 "$TMP/app_so_lld")
[ "$OUT" = "ALL_OK:37,47,75,400,42,222,320" ]
echo "PASS: AArch64 Shared Library (.so) via Clang + LLVM LLD linked & executed!"

# ----------------------------------------------------------------------------
# 2. Packaging std/mem.hydro into a linkable ELF64 .o library and calling from C
# ----------------------------------------------------------------------------
cat > "$TMP/std_mem_lib.asm" << 'EOF'
import "std/mem.hydro" as mem

export ky_mem_copy, function
export ky_mem_eq, function

region text, alloc, exec, align=16
ky_mem_copy:
	b mem.copy
ky_mem_eq:
	b mem.eq
	emit mem.text
end
EOF

cat > "$TMP/test_std_c.c" << 'EOF'
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void *ky_mem_copy(void *dst, const void *src, size_t n);
extern uint64_t ky_mem_eq(const void *a, const void *b, size_t n);

int main(void) {
    char src[32] = "Sapphire-ELF64-Stdlib-Interop!";
    char dst[32] = {0};
    ky_mem_copy(dst, src, sizeof(src));
    if (ky_mem_eq(dst, src, sizeof(src)) != 1) return 1;
    dst[5] = 'X';
    if (ky_mem_eq(dst, src, sizeof(src)) != 0) return 2;
    return 0;
}
EOF

"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/std_mem_lib.asm" -o "$TMP/std_mem_lib.o"
$A64_CC -O2 "$TMP/test_std_c.c" "$TMP/std_mem_lib.o" -o "$TMP/app_std_c"
run_a64 "$TMP/app_std_c"
echo "PASS: Freestanding std/mem.hydro packaged into ELF64 .o and called from C!"

# ----------------------------------------------------------------------------
# 3. No section permission inference from names + arbitrary section names
# ----------------------------------------------------------------------------
cat > "$TMP/no_infer.asm" << 'EOF'
region text
plain_lbl:
	nop
end

region custom_exec, alloc, exec, align=32
custom_fn:
	ret
end
EOF
"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/no_infer.asm" -o "$TMP/no_infer.o"
# .text with no attributes must have NO flags (flags column empty, not AX)
TEXT_LINE=$(readelf -SW "$TMP/no_infer.o" | grep ' \.text ')
if echo "$TEXT_LINE" | grep -q ' AX '; then
    echo "FAIL: .text flags were inferred from name! $TEXT_LINE" >&2
    exit 1
fi
CUSTOM_LINE=$(readelf -SW "$TMP/no_infer.o" | grep ' \.custom_exec ')
echo "$CUSTOM_LINE" | grep -q ' AX '
echo "$CUSTOM_LINE" | grep -q ' 32$'
echo "PASS: Region flags never inferred from names; arbitrary region names & alignments honored!"

# ----------------------------------------------------------------------------
# 3B. Implicit SHF_ALLOC for exec and nobits regions without explicit alloc (Issue #55)
# ----------------------------------------------------------------------------
cat > "$TMP/implicit_alloc.asm" << 'EOF'
export impl_exec_fn, function
export impl_bump_bss, function

region custom_exec, exec, align=16
impl_exec_fn:
	mov x0, 42
	ret
end

region bss_impl, write, nobits, align=16
impl_bss_slot:
	fill 128
end

region write_only, write, align=8
	qword 7
end

region plain_attrless
	nop
end

region text, exec, align=16
impl_bump_bss:
	adrp x1, impl_bss_slot
	add x1, x1, lo12(impl_bss_slot)
	ldr x2, [x1]
	add x2, x2, x0
	str x2, [x1]
	mov x0, x2
	ret
end
EOF

cat > "$TMP/implicit_alloc_driver.c" << 'EOF'
#include <stdint.h>
#include <stdio.h>

extern uint64_t impl_exec_fn(void);
extern uint64_t impl_bump_bss(uint64_t delta);

int main(void) {
    if (impl_exec_fn() != 42) {
        fprintf(stderr, "FAIL impl_exec_fn\n");
        return 1;
    }
    uint64_t a = impl_bump_bss(19);
    uint64_t b = impl_bump_bss(23);
    if (a != 19 || b != 42) {
        fprintf(stderr, "FAIL impl_bump_bss: %llu %llu\n",
                (unsigned long long)a, (unsigned long long)b);
        return 1;
    }
    return 0;
}
EOF

"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/implicit_alloc.asm" -o "$TMP/implicit_alloc.o"
IMPL_EXEC_LINE=$(readelf -SW "$TMP/implicit_alloc.o" | grep ' \.custom_exec ')
echo "$IMPL_EXEC_LINE" | grep -q ' PROGBITS '
echo "$IMPL_EXEC_LINE" | grep -q ' AX '

IMPL_BSS_LINE=$(readelf -SW "$TMP/implicit_alloc.o" | grep ' \.bss_impl ')
echo "$IMPL_BSS_LINE" | grep -q ' NOBITS '
echo "$IMPL_BSS_LINE" | grep -q ' 000080 '
echo "$IMPL_BSS_LINE" | grep -q ' WA '

WRITE_ONLY_LINE=$(readelf -SW "$TMP/implicit_alloc.o" | grep ' \.write_only ')
echo "$WRITE_ONLY_LINE" | grep -q ' W '
if echo "$WRITE_ONLY_LINE" | grep -q ' WA '; then
    echo "FAIL: write-only region unexpectedly got SHF_ALLOC! $WRITE_ONLY_LINE" >&2
    exit 1
fi

PLAIN_LINE=$(readelf -SW "$TMP/implicit_alloc.o" | grep ' \.plain_attrless ')
if echo "$PLAIN_LINE" | grep -qE ' (A|W|X|WA|AX|WX|WAX) '; then
    echo "FAIL: attrless region unexpectedly got section flags! $PLAIN_LINE" >&2
    exit 1
fi

# Verify linking and executing a binary whose region text, exec and bss_impl, write, nobits omit alloc
$A64_CC -O2 "$TMP/implicit_alloc_driver.c" "$TMP/implicit_alloc.o" -o "$TMP/app_implicit_alloc"
run_a64 "$TMP/app_implicit_alloc"
echo "PASS: Implicit SHF_ALLOC for exec and nobits regions verified (headers + link/exec)!"

# ----------------------------------------------------------------------------
# 4. AArch64 Relocation Oracle Comparison against GNU as & LLVM clang
# ----------------------------------------------------------------------------
cat > "$TMP/a64_reloc_ky.asm" << 'EOF'
export test_relocs, function
extern ext_fn, function
extern ext_var, object
extern ext_tls, object

region text, alloc, exec, align=16
test_relocs:
	bl ext_fn
	adrp x0, ext_var + 8
	add x0, x0, lo12(ext_var + 8)
	ldr x1, [x0, lo12(ext_var)]
	adrp x2, got(ext_var)
	ldr x2, [x2, got_lo12(ext_var)]
	add x3, x3, tprel_hi12(ext_tls)
	add x3, x3, tprel_lo12(ext_tls)
	b ext_fn
end

region data, alloc, write, align=8
ptr_slot:
	qword ext_var + 16
end
EOF

cat > "$TMP/a64_reloc_gas.s" << 'EOF'
.text
.global test_relocs
.type test_relocs, %function
test_relocs:
	bl ext_fn
	adrp x0, ext_var+8
	add x0, x0, :lo12:ext_var+8
	ldr x1, [x0, :lo12:ext_var]
	adrp x2, :got:ext_var
	ldr x2, [x2, :got_lo12:ext_var]
	add x3, x3, :tprel_hi12:ext_tls
	add x3, x3, :tprel_lo12_nc:ext_tls
	b ext_fn

.data
ptr_slot:
	.quad ext_var+16
EOF

"$SAPPHIRE" build --target aarch64 --emit obj "$TMP/a64_reloc_ky.asm" -o "$TMP/a64_reloc_ky.o"
$A64_AS "$TMP/a64_reloc_gas.s" -o "$TMP/a64_reloc_gas.o"
$A64_CLANG -c "$TMP/a64_reloc_gas.s" -o "$TMP/a64_reloc_clang.o"

extract_relocs() {
    readelf -rW "$1" | awk '/^0000/{print $1, $3, $5, $6, $7}'
}
diff -u <(extract_relocs "$TMP/a64_reloc_gas.o") <(extract_relocs "$TMP/a64_reloc_ky.o")
diff -u <(extract_relocs "$TMP/a64_reloc_clang.o") <(extract_relocs "$TMP/a64_reloc_ky.o")
echo "PASS: AArch64 RELA relocations (9 entries: CALL26/JUMP26/PG_HI21/ADD_LO12/LDST64_LO12/GOT/TLSLE/ABS64) match BOTH GNU as and LLVM clang EXACTLY!"

# ----------------------------------------------------------------------------
# 5. x86-64 Relocatable Object, Relocation Oracle vs Clang, & LLD Linking
# ----------------------------------------------------------------------------
cat > "$TMP/x64_reloc_ky.asm" << 'EOF'
export x64_fn, function
extern ext_fn, function
extern ext_var, object
extern ext_tls, object

region text, alloc, exec, align=16
x64_fn:
	call ext_fn
	call plt(ext_fn)
	lea rax, [rel ext_var + 4]
	cmp dword [rel ext_var], 42
	mov rcx, [rel gotpcrel(ext_var)]
	mov rdx, ext_var + 16
	mov eax, [fs:tpoff(ext_tls)]
	jmp ext_fn
end

region data, alloc, write, align=8
x64_ptr:
	qword ext_var + 24
end
EOF

cat > "$TMP/x64_reloc_clang.s" << 'EOF'
.intel_syntax noprefix
.text
.global x64_fn
.type x64_fn, @function
x64_fn:
	call ext_fn@PLT
	call ext_fn@PLT
	lea rax, [rip + ext_var + 4]
	cmp dword ptr [rip + ext_var], 42
	mov rcx, qword ptr [rip + ext_var@GOTPCREL]
	movabs rdx, offset ext_var + 16
	mov eax, dword ptr fs:[ext_tls@TPOFF]
	jmp ext_fn@PLT

.data
x64_ptr:
	.quad ext_var + 24
EOF

"$SAPPHIRE" build --target x86 --emit obj "$TMP/x64_reloc_ky.asm" -o "$TMP/x64_reloc_ky.o"
"$SAPPHIRE" build --target x86 --emit obj "$TMP/x64_reloc_ky.asm" -o "$TMP/x64_reloc_ky_2.o"
cmp "$TMP/x64_reloc_ky.o" "$TMP/x64_reloc_ky_2.o"
echo "PASS: x86-64 .o generation is byte-identical reproducible!"

$CLANG --target=x86_64-linux-gnu -c "$TMP/x64_reloc_clang.s" -o "$TMP/x64_reloc_clang.o"
# Normalize clang's R_X86_64_REX_GOTPCRELX -> R_X86_64_GOTPCREL (Sapphire intentionally emits
# non-relaxable R_X86_64_GOTPCREL so linkers never silently substitute instructions).
diff -u <(extract_relocs "$TMP/x64_reloc_clang.o" | sed 's/R_X86_64_REX_GOTPCRELX/R_X86_64_GOTPCREL/') \
        <(extract_relocs "$TMP/x64_reloc_ky.o")
echo "PASS: x86-64 RELA relocations (9 entries: PLT32/PC32/-8-imm/GOTPCREL/64/TPOFF32) match LLVM clang offsets & addends EXACTLY!"

# Cross-object + C interop x86-64 shared library link test via clang + ld.lld
cat > "$TMP/x64_lib.asm" << 'EOF'
export x64_compute, function
export x64_weak_fn, function, weak
export x64_hidden_fn, function, hidden
export x64_global, object
export x64_bss_slot, object

extern c_helper, function

region rodata, alloc, align=16
x64_consts:
	qword 1000, 2000
end

region data, alloc, write, align=8
x64_global:
	qword 55
end

region bss, alloc, write, nobits, align=16
x64_bss_slot:
	fill 32
end

region text, alloc, exec, align=16
x64_compute:
	push rbx
	mov rbx, rdi
	call c_helper
	mov rcx, [rel gotpcrel(x64_global)]
	add rax, [rcx]
	lea rdx, [rel x64_consts]
	add rax, [rdx + 8]
	add rax, rbx
	call x64_hidden_fn
	pop rbx
	ret

x64_weak_fn:
	mov eax, 1
	ret

x64_hidden_fn:
	add rax, 9
	ret
end
EOF

cat > "$TMP/x64_c.c" << 'EOF'
#include <stdint.h>
extern uint64_t x64_compute(uint64_t x);
extern uint64_t x64_global;
uint64_t c_helper(uint64_t x) { return x * 2; }
uint64_t entry_from_c(uint64_t x) { return x64_compute(x) + x64_global; }
EOF

"$SAPPHIRE" build --target x86 --emit obj "$TMP/x64_lib.asm" -o "$TMP/x64_lib.o"
$CLANG --target=x86_64-linux-gnu -O2 -fPIC -c "$TMP/x64_c.c" -o "$TMP/x64_c.o"
ld.lld -shared "$TMP/x64_lib.o" "$TMP/x64_c.o" -o "$TMP/libx64_test.so"
readelf --dyn-syms -W "$TMP/libx64_test.so" | grep -q "FUNC.*GLOBAL.*x64_compute"
readelf --dyn-syms -W "$TMP/libx64_test.so" | grep -q "FUNC.*GLOBAL.*entry_from_c"
if readelf --dyn-syms -W "$TMP/libx64_test.so" | grep -q "x64_hidden_fn"; then
    echo "FAIL: x86-64 hidden symbol leaked into .dynsym!" >&2
    exit 1
fi
echo "PASS: x86-64 C + Sapphire .o linked into PIC shared library (.so) via Clang + LLVM LLD cleanly!"

echo "=== ALL PRIORITY 4 ELF64 OBJECT TESTS PASSED ==="
