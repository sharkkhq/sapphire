// std/i386/graph/distance.asm — 32-bit x86 freestanding checked grid distance helpers
// Zero globals, zero allocation, 0 bytes emitted on import, position-independent
// code for sysv_x86 (Linux i386 PIC ELF) and win32_x86 (Windows COFF cdecl DLLs).
//
// Public C-ABI shapes (identical arithmetic domain & results to std/graph/distance.asm):
//   uint32_t manhattan(int64_t x0, int64_t y0, int64_t x1, int64_t y1,
//                      uint64_t cardinal_cost, uint64_t *out_dist)
//   uint32_t chebyshev(int64_t x0, int64_t y0, int64_t x1, int64_t y1,
//                      uint64_t step_cost, uint64_t *out_dist)
//   uint32_t octile(int64_t x0, int64_t y0, int64_t x1, int64_t y1,
//                   uint64_t cardinal_cost, uint64_t diagonal_cost, uint64_t *out_dist)
//
// Status codes:
//   OK               = 0
//   ERR_INVALID_COST = 1  (cardinal_cost == 0, or for octile D < C or D > 2*C)
//   ERR_OVERFLOW     = 2  (u64 addition or multiplication overflow)
//
// If out_dist != NULL, writes the computed u64 distance on OK, or 0 on error.

module_version 1, 0, 0

OK = 0
ERR_INVALID_COST = 1
ERR_OVERFLOW = 2

// ============================================================================
// Contracts — public C-ABI entry points (cdecl; caller cleans; ret)
// ============================================================================

// hydro: function manhattan(x0: i64, y0: i64, x1: i64, y1: i64, cardinal_cost: u64, out_dist: *u64): u32
contract manhattan
	stack_args 44
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function chebyshev(x0: i64, y0: i64, x1: i64, y1: i64, step_cost: u64, out_dist: *u64): u32
contract chebyshev
	stack_args 44
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// hydro: function octile(x0: i64, y0: i64, x1: i64, y1: i64, cardinal_cost: u64, diagonal_cost: u64, out_dist: *u64): u32
contract octile
	stack_args 52
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 160
	stack_net 0
end

// ============================================================================
// Contracts — private helpers
// ============================================================================

// _abs_diff_i64(a_lo, a_hi, b_lo, b_hi) -> edx:eax = exact u64 |b - a|
contract _abs_diff_i64
	internal
	stack_args 16
	outputs eax, edx
	clobbers abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// _mul_u64_checked(a_lo, a_hi, b_lo, b_hi, out_ptr) -> eax = 1 if ok, 0 if overflow
contract _mul_u64_checked
	internal
	stack_args 20
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

// ============================================================================
// Code Region: text
// ============================================================================
region text, align=16

// _abs_diff_i64(a_lo, a_hi, b_lo, b_hi) -> edx:eax = |b - a| as exact u64
_abs_diff_i64:
	push ebx
	mov eax, [esp + 16]
	mov edx, [esp + 20]
	mov ecx, [esp + 8]
	mov ebx, [esp + 12]
	// Compare signed b (edx:eax) vs signed a (ebx:ecx)
	cmp edx, ebx
	jg .b_ge_a
	jl .a_gt_b
	cmp eax, ecx
	jae .b_ge_a
.a_gt_b:
	// a - b
	sub ecx, eax
	sbb ebx, edx
	mov eax, ecx
	mov edx, ebx
	pop ebx
	ret
.b_ge_a:
	// b - a
	sub eax, ecx
	sbb edx, ebx
	pop ebx
	ret

	// _mul_u64_checked(a_lo, a_hi, b_lo, b_hi, out_ptr) -> eax = 1 ok, 0 overflow
_mul_u64_checked:
	push ebx
	push esi
	push edi
	mov ebx, [esp + 16]
	mov esi, [esp + 20]
	mov ecx, [esp + 24]
	mov edi, [esp + 28]
	// If both high words are nonzero, product >= 2^64 -> overflow
	test esi, esi
	jz .hi_ok
	test edi, edi
	jnz .ovf
.hi_ok:
	// p0 = a_lo * b_lo -> edx:eax
	mov eax, ebx
	mul ecx
	// Save p0_lo in ebx (if esi != 0 we don't need a_lo; if edi != 0 we need a_lo!)
	// Keep a_lo in [esp + 16], use stack/regs cleanly:
	// Move p0_lo -> [esp + 16] (scratch? no, don't clobber caller stack args).
	// Save p0_lo in ebx, p0_hi in ecx after checking which hi is nonzero.
	test esi, esi
	jnz .mul_ahi
	test edi, edi
	jnz .mul_bhi
	// Both high words are zero -> edx:eax is final!
	jmp .store
.mul_ahi:
	// a_hi (esi) != 0, b_hi == 0. Save p0_lo in ebx, p0_hi in edi.
	mov ebx, eax
	mov edi, edx
	mov eax, esi
	mul ecx
	test edx, edx
	jnz .ovf
	add edi, eax
	jc .ovf
	mov eax, ebx
	mov edx, edi
	jmp .store
.mul_bhi:
	// b_hi (edi) != 0, a_hi == 0. Save p0_lo in ecx, p0_hi in esi.
	mov ecx, eax
	mov esi, edx
	mov eax, ebx
	mul edi
	test edx, edx
	jnz .ovf
	add esi, eax
	jc .ovf
	mov eax, ecx
	mov edx, esi
.store:
	mov ecx, [esp + 32]
	mov [ecx], eax
	mov [ecx + 4], edx
	mov eax, 1
	pop edi
	pop esi
	pop ebx
	ret
.ovf:
	xor eax, eax
	pop edi
	pop esi
	pop ebx
	ret

	// ----------------------------------------------------------------------------
	// Public API
	// ----------------------------------------------------------------------------

	// manhattan(x0, y0, x1, y1, cardinal_cost, out_dist) -> status
manhattan:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 28
	// Validate cardinal_cost != 0
	mov eax, [ebp + 40]
	or eax, [ebp + 44]
	jz .invalid
	// dx = |x1 - x0| -> esi:ebx
	push dword [ebp + 28]
	push dword [ebp + 24]
	push dword [ebp + 12]
	push dword [ebp + 8]
	call _abs_diff_i64
	add esp, 16
	mov ebx, eax
	mov esi, edx
	// dy = |y1 - y0| -> edx:eax
	push dword [ebp + 36]
	push dword [ebp + 32]
	push dword [ebp + 20]
	push dword [ebp + 16]
	call _abs_diff_i64
	add esp, 16
	// sum = dx + dy (checked unsigned overflow)
	add eax, ebx
	adc edx, esi
	jc .ovf
	// dist = cardinal_cost * sum
	sub esp, 12
	lea ecx, [ebp - 24]
	push ecx
	push edx
	push eax
	push dword [ebp + 44]
	push dword [ebp + 40]
	call _mul_u64_checked
	add esp, 32
	test eax, eax
	jz .ovf
	mov ecx, [ebp + 48]
	test ecx, ecx
	jz .ret_ok
	mov eax, [ebp - 24]
	mov edx, [ebp - 20]
	mov [ecx], eax
	mov [ecx + 4], edx
.ret_ok:
	xor eax, eax
	jmp .done
.invalid:
	mov ecx, [ebp + 48]
	test ecx, ecx
	jz .ret_invalid
	xor eax, eax
	mov [ecx], eax
	mov [ecx + 4], eax
.ret_invalid:
	mov eax, ERR_INVALID_COST
	jmp .done
.ovf:
	mov ecx, [ebp + 48]
	test ecx, ecx
	jz .ret_ovf
	xor eax, eax
	mov [ecx], eax
	mov [ecx + 4], eax
.ret_ovf:
	mov eax, ERR_OVERFLOW
.done:
	add esp, 28
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// chebyshev(x0, y0, x1, y1, step_cost, out_dist) -> status
chebyshev:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 28
	// Validate step_cost != 0
	mov eax, [ebp + 40]
	or eax, [ebp + 44]
	jz .invalid
	// dx = |x1 - x0| -> esi:ebx
	push dword [ebp + 28]
	push dword [ebp + 24]
	push dword [ebp + 12]
	push dword [ebp + 8]
	call _abs_diff_i64
	add esp, 16
	mov ebx, eax
	mov esi, edx
	// dy = |y1 - y0| -> edx:eax
	push dword [ebp + 36]
	push dword [ebp + 32]
	push dword [ebp + 20]
	push dword [ebp + 16]
	call _abs_diff_i64
	add esp, 16
	// M = max(dx, dy) in edx:eax
	cmp esi, edx
	ja .use_dx
	jb .have_m
	cmp ebx, eax
	jbe .have_m
.use_dx:
	mov eax, ebx
	mov edx, esi
.have_m:
	// dist = step_cost * M
	sub esp, 12
	lea ecx, [ebp - 24]
	push ecx
	push edx
	push eax
	push dword [ebp + 44]
	push dword [ebp + 40]
	call _mul_u64_checked
	add esp, 32
	test eax, eax
	jz .ovf
	mov ecx, [ebp + 48]
	test ecx, ecx
	jz .ret_ok
	mov eax, [ebp - 24]
	mov edx, [ebp - 20]
	mov [ecx], eax
	mov [ecx + 4], edx
.ret_ok:
	xor eax, eax
	jmp .done
.invalid:
	mov ecx, [ebp + 48]
	test ecx, ecx
	jz .ret_invalid
	xor eax, eax
	mov [ecx], eax
	mov [ecx + 4], eax
.ret_invalid:
	mov eax, ERR_INVALID_COST
	jmp .done
.ovf:
	mov ecx, [ebp + 48]
	test ecx, ecx
	jz .ret_ovf
	xor eax, eax
	mov [ecx], eax
	mov [ecx + 4], eax
.ret_ovf:
	mov eax, ERR_OVERFLOW
.done:
	add esp, 28
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// octile(x0, y0, x1, y1, cardinal_cost, diagonal_cost, out_dist) -> status
octile:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 44
	// Validate C >= 1
	mov eax, [ebp + 40]
	mov edx, [ebp + 44]
	mov ecx, eax
	or ecx, edx
	jz .invalid
	// Validate D >= C
	mov ebx, [ebp + 48]
	mov esi, [ebp + 52]
	cmp esi, edx
	jb .invalid
	ja .d_ge_c
	cmp ebx, eax
	jb .invalid
.d_ge_c:
	// Validate (D - C) <= C
	sub ebx, eax
	sbb esi, edx
	cmp esi, edx
	ja .invalid
	jb .cost_ok
	cmp ebx, eax
	ja .invalid
.cost_ok:
	// dx = |x1 - x0| -> esi:ebx
	push dword [ebp + 28]
	push dword [ebp + 24]
	push dword [ebp + 12]
	push dword [ebp + 8]
	call _abs_diff_i64
	add esp, 16
	mov ebx, eax
	mov esi, edx
	// dy = |y1 - y0| -> edx:eax
	push dword [ebp + 36]
	push dword [ebp + 32]
	push dword [ebp + 20]
	push dword [ebp + 16]
	call _abs_diff_i64
	add esp, 16
	// Order so esi:ebx = M (max), edx:eax = m (min)
	cmp esi, edx
	ja .ordered
	jb .swap
	cmp ebx, eax
	jae .ordered
.swap:
	xchg ebx, eax
	xchg esi, edx
.ordered:
	// Save m at [ebp - 24]..[ebp - 20]
	mov [ebp - 24], eax
	mov [ebp - 20], edx
	// diff = M - m in esi:ebx
	sub ebx, eax
	sbb esi, edx
	// term1 = C * diff -> [ebp - 32]..[ebp - 28]
	sub esp, 12
	lea ecx, [ebp - 32]
	push ecx
	push esi
	push ebx
	push dword [ebp + 44]
	push dword [ebp + 40]
	call _mul_u64_checked
	add esp, 32
	test eax, eax
	jz .ovf
	// term2 = D * m -> [ebp - 40]..[ebp - 36]
	sub esp, 12
	lea ecx, [ebp - 40]
	push ecx
	push dword [ebp - 20]
	push dword [ebp - 24]
	push dword [ebp + 52]
	push dword [ebp + 48]
	call _mul_u64_checked
	add esp, 32
	test eax, eax
	jz .ovf
	// dist = term1 + term2
	mov eax, [ebp - 32]
	mov edx, [ebp - 28]
	add eax, [ebp - 40]
	adc edx, [ebp - 36]
	jc .ovf
	mov ecx, [ebp + 56]
	test ecx, ecx
	jz .ret_ok
	mov [ecx], eax
	mov [ecx + 4], edx
.ret_ok:
	xor eax, eax
	jmp .done
.invalid:
	mov ecx, [ebp + 56]
	test ecx, ecx
	jz .ret_invalid
	xor eax, eax
	mov [ecx], eax
	mov [ecx + 4], eax
.ret_invalid:
	mov eax, ERR_INVALID_COST
	jmp .done
.ovf:
	mov ecx, [ebp + 56]
	test ecx, ecx
	jz .ret_ovf
	xor eax, eax
	mov [ecx], eax
	mov [ecx + 4], eax
.ret_ovf:
	mov eax, ERR_OVERFLOW
.done:
	add esp, 44
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

end
