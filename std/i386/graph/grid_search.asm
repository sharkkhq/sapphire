// std/i386/graph/grid_search.asm — 32-bit x86 caller-backed weighted grid search
// Dependencies: Layer 1 (std/i386/heap.asm, std/i386/graph/distance.asm).
// Zero globals, zero allocation, 0 bytes emitted on import, position-independent
// code for sysv_x86 (Linux i386 PIC ELF) and win32_x86 (Windows COFF cdecl DLLs).
// Callers must emit: heap.stable, dist.text, grid_search.text.
//
// Public C-ABI shapes (identical search semantics to std/graph/grid_search.asm):
//   uint32_t workspace_size(uint32_t width, uint32_t height, uint32_t *out_bytes)
//   uint32_t search(const GridSearchConfig *cfg, GridSearchResult *out)
//
// Deterministic tie-breaking: lower f = g + h, then lower row-major cell ID.

module_version 1, 0, 0

import "../heap.asm" as heap
import "distance.asm" as dist

enum Status
	OK = 0
	NO_ROUTE = 1
	INVALID_INPUT = 2
	OVERFLOW = 3
	CAPACITY = 4
end

FLAG_8WAY = 1
FLAG_NO_CORNER_CUT = 2

CELL_BLOCKED = 0xFFFFFFFF
NONE = 0xFFFFFFFF
BYTES_PER_CELL = 40

// Caller-owned search configuration. Every u64 field is 8-byte aligned so
// sysv_x86 and win32_x86 share identical offsets.
struct GridSearchConfig, layout=c
	costs:              ptr // +0  *const u32[width * height]
	workspace:          ptr // +4  caller-owned scratch (>= workspace_size)
	workspace_bytes:    u32 // +8  size of workspace in bytes
	path_out:           ptr // +12 *u32[path_cap]
	path_cap:           u32 // +16
	width:              u32 // +20
	height:             u32 // +24
	flags:              u32 // +28 FLAG_8WAY | FLAG_NO_CORNER_CUT
	start_x:            u32 // +32
	start_y:            u32 // +36
	goal_x:             u32 // +40
	goal_y:             u32 // +44
	cardinal_scale:     u64 // +48
	diagonal_scale:     u64 // +56
	heuristic_cardinal: u64 // +64 (0 = Dijkstra)
	heuristic_diagonal: u64 // +72
end
assert GridSearchConfig.SIZE == 80
assert GridSearchConfig.costs == 0
assert GridSearchConfig.workspace == 4
assert GridSearchConfig.workspace_bytes == 8
assert GridSearchConfig.path_out == 12
assert GridSearchConfig.path_cap == 16
assert GridSearchConfig.width == 20
assert GridSearchConfig.height == 24
assert GridSearchConfig.flags == 28
assert GridSearchConfig.start_x == 32
assert GridSearchConfig.start_y == 36
assert GridSearchConfig.goal_x == 40
assert GridSearchConfig.goal_y == 44
assert GridSearchConfig.cardinal_scale == 48
assert GridSearchConfig.diagonal_scale == 56
assert GridSearchConfig.heuristic_cardinal == 64
assert GridSearchConfig.heuristic_diagonal == 72

struct GridSearchResult, layout=c
	total_cost: u64 // +0
	path_len:   u32 // +8
	expanded:   u32 // +12
end
assert GridSearchResult.SIZE == 16
assert GridSearchResult.total_cost == 0
assert GridSearchResult.path_len == 8
assert GridSearchResult.expanded == 12

// ============================================================================
// Contracts — public C-ABI entry points (cdecl; caller cleans; ret)
// ============================================================================

// hydro: function workspace_size(width: u32, height: u32, out_bytes: *u32): u32
contract workspace_size
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// hydro: function search(cfg: *const GridSearchConfig, out: *GridSearchResult): u32
contract search
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

// _heuristic(cfg, x, y, out_h) -> eax = status
contract _heuristic
	internal
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// _mul_u32_u64_checked(a: u32, b_lo: u32, b_hi: u32, out_ptr: *u64) -> eax = 1 ok, 0 ovf
contract _mul_u32_u64_checked
	internal
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

// ============================================================================
// Code Region: text
// ============================================================================
region text, align=16

// workspace_size(width, height, out_bytes) -> status
workspace_size:
	push ebx
	mov eax, [esp + 8]
	mov ecx, [esp + 12]
	mov ebx, [esp + 16]
	test eax, eax
	jz .invalid
	test ecx, ecx
	jz .invalid
	mul ecx
	test edx, edx
	jnz .ovf
	cmp eax, NONE
	je .ovf
	mov ecx, BYTES_PER_CELL
	mul ecx
	test edx, edx
	jnz .ovf
	test ebx, ebx
	jz .ok
	mov [ebx], eax
.ok:
	xor eax, eax
	pop ebx
	ret
.invalid:
	test ebx, ebx
	jz .ret_inv
	xor eax, eax
	mov [ebx], eax
.ret_inv:
	mov eax, Status.INVALID_INPUT
	pop ebx
	ret
.ovf:
	test ebx, ebx
	jz .ret_ovf
	xor eax, eax
	mov [ebx], eax
.ret_ovf:
	mov eax, Status.OVERFLOW
	pop ebx
	ret

	// _mul_u32_u64_checked(a: u32, b_lo: u32, b_hi: u32, out_ptr: *u64) -> 1 ok, 0 ovf
_mul_u32_u64_checked:
	push ebx
	push esi
	mov ebx, [esp + 12]
	mov eax, [esp + 16]
	mul ebx
	// edx:eax = a * b_lo
	mov ecx, eax
	mov esi, edx
	mov eax, [esp + 20]
	test eax, eax
	jz .store
	mul ebx
	test edx, edx
	jnz .ovf
	add esi, eax
	jc .ovf
.store:
	mov eax, [esp + 24]
	mov [eax], ecx
	mov [eax + 4], esi
	mov eax, 1
	pop esi
	pop ebx
	ret
.ovf:
	xor eax, eax
	pop esi
	pop ebx
	ret

	// _heuristic(cfg, x, y, out_h) -> status
_heuristic:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	mov ebx, [ebp + 8]
	mov esi, [ebp + 20]
	mov eax, [ebx + GridSearchConfig.heuristic_cardinal]
	mov edx, [ebx + GridSearchConfig.heuristic_cardinal + 4]
	mov ecx, eax
	or ecx, edx
	jz .zero
	mov ecx, [ebx + GridSearchConfig.flags]
	test ecx, FLAG_8WAY
	jz .manhattan
	// 8-way: chebyshev if h_diag == h_card, else octile
	cmp eax, [ebx + GridSearchConfig.heuristic_diagonal]
	jne .octile
	cmp edx, [ebx + GridSearchConfig.heuristic_diagonal + 4]
	jne .octile
	// chebyshev(x, y, gx, gy, h_card, out_h) — esp%16==0 -> sub 4 + 44 = 48
	sub esp, 4
	push esi
	push edx
	push eax
	push 0
	push dword [ebx + GridSearchConfig.goal_y]
	push 0
	push dword [ebx + GridSearchConfig.goal_x]
	push 0
	push dword [ebp + 16]
	push 0
	push dword [ebp + 12]
	call dist.chebyshev
	add esp, 48
	jmp .done
.manhattan:
	sub esp, 4
	push esi
	push edx
	push eax
	push 0
	push dword [ebx + GridSearchConfig.goal_y]
	push 0
	push dword [ebx + GridSearchConfig.goal_x]
	push 0
	push dword [ebp + 16]
	push 0
	push dword [ebp + 12]
	call dist.manhattan
	add esp, 48
	jmp .done
.octile:
	sub esp, 12
	push esi
	push dword [ebx + GridSearchConfig.heuristic_diagonal + 4]
	push dword [ebx + GridSearchConfig.heuristic_diagonal]
	push edx
	push eax
	push 0
	push dword [ebx + GridSearchConfig.goal_y]
	push 0
	push dword [ebx + GridSearchConfig.goal_x]
	push 0
	push dword [ebp + 16]
	push 0
	push dword [ebp + 12]
	call dist.octile
	add esp, 64
	jmp .done
.zero:
	xor eax, eax
	mov [esi], eax
	mov [esi + 4], eax
.done:
	pop esi
	pop ebx
	pop ebp
	ret

	// search(cfg, out) -> status
	// Stack layout (relative to ebp; ebx=cfg, esi=out, edi=costs):
	//   [ebp - 12]  saved ebx, esi, edi (pushed at -4, -8, -12)
	//   [ebp - 56]  hstate: StableIndexedHeap (40 bytes: -56..-17)
	//   [ebp - 76]  hcfg:   StableHeapConfig  (20 bytes: -76..-57)
	//   [ebp - 84]  pop_f:  u64
	//   [ebp - 88]  pop_u:  u32
	//   [ebp - 92]  expanded: u32
	//   [ebp - 96]  n_cells:  u32
	//   [ebp - 100] start_id: u32
	//   [ebp - 104] goal_id:  u32
	//   [ebp - 108] p_g:      ptr
	//   [ebp - 112] p_pos:    ptr
	//   [ebp - 116] p_par:    ptr
	//   [ebp - 124] g_u:      u64
	//   [ebp - 128] ux:       u32
	//   [ebp - 132] uy:       u32
	//   [ebp - 136] dir_lim:  u32
	//   [ebp - 140] dir:      u32
	//   [ebp - 144] nx:       u32
	//   [ebp - 148] ny:       u32
	//   [ebp - 152] vid:      u32
	//   [ebp - 160] new_g:    u64
	//   [ebp - 168] h_val:    u64
	//   [ebp - 176] step_c:   u64
	//   [ebp - 180] need_b:   u32
search:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 188

	mov esi, [ebp + 12]
	test esi, esi
	jz .ret_invalid
	xor eax, eax
	mov [esi + GridSearchResult.total_cost], eax
	mov [esi + GridSearchResult.total_cost + 4], eax
	mov [esi + GridSearchResult.path_len], eax
	mov [esi + GridSearchResult.expanded], eax

	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .ret_invalid
	mov edi, [ebx + GridSearchConfig.costs]
	test edi, edi
	jz .ret_invalid
	mov eax, [ebx + GridSearchConfig.workspace]
	test eax, eax
	jz .ret_invalid
	test eax, 7
	jnz .ret_invalid
	mov eax, [ebx + GridSearchConfig.flags]
	test eax, 0xFFFFFFFC
	jnz .ret_invalid
	mov ecx, [ebx + GridSearchConfig.width]
	mov edx, [ebx + GridSearchConfig.height]
	test ecx, ecx
	jz .ret_invalid
	test edx, edx
	jz .ret_invalid
	cmp [ebx + GridSearchConfig.start_x], ecx
	jae .ret_invalid
	cmp [ebx + GridSearchConfig.start_y], edx
	jae .ret_invalid
	cmp [ebx + GridSearchConfig.goal_x], ecx
	jae .ret_invalid
	cmp [ebx + GridSearchConfig.goal_y], edx
	jae .ret_invalid
	// Validate cardinal_scale >= 1
	mov eax, [ebx + GridSearchConfig.cardinal_scale]
	or eax, [ebx + GridSearchConfig.cardinal_scale + 4]
	jz .ret_invalid
	// If 8-way, validate diagonal_scale >= 1
	test dword [ebx + GridSearchConfig.flags], FLAG_8WAY
	jz .scales_ok
	mov eax, [ebx + GridSearchConfig.diagonal_scale]
	or eax, [ebx + GridSearchConfig.diagonal_scale + 4]
	jz .ret_invalid
.scales_ok:
	// Validate heuristic parameters
	mov eax, [ebx + GridSearchConfig.heuristic_cardinal]
	mov edx, [ebx + GridSearchConfig.heuristic_cardinal + 4]
	mov ecx, eax
	or ecx, edx
	jnz .heur_nonzero
	mov eax, [ebx + GridSearchConfig.heuristic_diagonal]
	or eax, [ebx + GridSearchConfig.heuristic_diagonal + 4]
	jnz .ret_invalid
	jmp .heur_ok
.heur_nonzero:
	test dword [ebx + GridSearchConfig.flags], FLAG_8WAY
	jz .heur_ok
	// Require h_diag >= h_card and (h_diag - h_card) <= h_card
	mov ecx, [ebx + GridSearchConfig.heuristic_diagonal]
	mov eax, [ebx + GridSearchConfig.heuristic_diagonal + 4]
	cmp eax, edx
	jb .ret_invalid
	ja .hd_ge_hc
	cmp ecx, [ebx + GridSearchConfig.heuristic_cardinal]
	jb .ret_invalid
.hd_ge_hc:
	sub ecx, [ebx + GridSearchConfig.heuristic_cardinal]
	sbb eax, edx
	cmp eax, edx
	ja .ret_invalid
	jb .heur_ok
	cmp ecx, [ebx + GridSearchConfig.heuristic_cardinal]
	ja .ret_invalid
.heur_ok:
	// Checked workspace_size (12B args -> sub 4 + 12 = 16)
	sub esp, 4
	lea eax, [ebp - 180]
	push eax
	push dword [ebx + GridSearchConfig.height]
	push dword [ebx + GridSearchConfig.width]
	call workspace_size
	add esp, 16
	test eax, eax
	jnz .done
	mov eax, [ebx + GridSearchConfig.workspace_bytes]
	cmp eax, [ebp - 180]
	jb .ret_capacity
	// Check workspace + workspace_bytes does not wrap 32-bit pointer
	mov ecx, [ebx + GridSearchConfig.workspace]
	add ecx, eax
	jc .ret_overflow

	// n_cells = width * height
	mov eax, [ebx + GridSearchConfig.width]
	mul dword [ebx + GridSearchConfig.height]
	mov [ebp - 96], eax

	// start_id = start_y * width + start_x
	mov eax, [ebx + GridSearchConfig.start_y]
	mul dword [ebx + GridSearchConfig.width]
	add eax, [ebx + GridSearchConfig.start_x]
	mov [ebp - 100], eax
	// goal_id = goal_y * width + goal_x
	mov eax, [ebx + GridSearchConfig.goal_y]
	mul dword [ebx + GridSearchConfig.width]
	add eax, [ebx + GridSearchConfig.goal_x]
	mov [ebp - 104], eax

	// Check start and goal passable
	mov ecx, [ebp - 100]
	cmp dword [edi + ecx * 4], CELL_BLOCKED
	je .ret_no_route
	cmp dword [edi + eax * 4], CELL_BLOCKED
	je .ret_no_route

	// Fast path: start == goal
	cmp ecx, eax
	jne .init_ws
	mov dword [esi + GridSearchResult.path_len], 1
	mov dword [esi + GridSearchResult.expanded], 1
	cmp dword [ebx + GridSearchConfig.path_cap], 1
	jb .ret_capacity
	mov edx, [ebx + GridSearchConfig.path_out]
	test edx, edx
	jz .ret_capacity
	mov [edx], ecx
	xor eax, eax
	jmp .done

.init_ws:
	// Partition workspace: g[8*n], entries[16*n], tie[8*n], pos[4*n], par[4*n]
	mov eax, [ebx + GridSearchConfig.workspace]
	mov ecx, [ebp - 96]
	mov [ebp - 108], eax
	mov edx, ecx
	shl edx, 3
	add eax, edx
	mov [ebp - 76 + heap.StableHeapConfig.entries], eax
	mov edx, ecx
	shl edx, 4
	add eax, edx
	mov [ebp - 76 + heap.StableHeapConfig.order], eax
	mov edx, ecx
	shl edx, 3
	add eax, edx
	mov [ebp - 76 + heap.StableHeapConfig.pos_map], eax
	mov [ebp - 112], eax
	mov edx, ecx
	shl edx, 2
	add eax, edx
	mov [ebp - 116], eax
	mov [ebp - 76 + heap.StableHeapConfig.cap], ecx
	xor eax, eax
	mov [ebp - 76 + heap.StableHeapConfig._pad], eax

	// Initialize g_scores[0..n-1] = INF and parents[0..n-1] = NONE
	xor edx, edx
	mov eax, [ebp - 108]
.init_loop:
	cmp edx, ecx
	jae .init_heap
	mov dword [eax + edx * 8], NONE
	mov dword [eax + edx * 8 + 4], NONE
	push ecx
	mov ecx, [ebp - 116]
	mov dword [ecx + edx * 4], NONE
	pop ecx
	inc edx
	jmp .init_loop

.init_heap:
	sub esp, 8
	lea eax, [ebp - 76]
	push eax
	lea eax, [ebp - 56]
	push eax
	call heap.stable_init
	add esp, 16
	test eax, eax
	jz .ret_invalid

	// g[start] = 0, expanded = 0
	mov eax, [ebp - 108]
	mov ecx, [ebp - 100]
	xor edx, edx
	mov [eax + ecx * 8], edx
	mov [eax + ecx * 8 + 4], edx
	mov [ebp - 92], edx

	// h0 = _heuristic(cfg, start_x, start_y)
	lea eax, [ebp - 168]
	push eax
	push dword [ebx + GridSearchConfig.start_y]
	push dword [ebx + GridSearchConfig.start_x]
	push ebx
	call _heuristic
	add esp, 16
	test eax, eax
	jnz .ret_overflow

	// push_tie(&hstate, h0, start_id, 0) (24B args -> sub 8 + 24 = 32)
	sub esp, 8
	push 0
	push 0
	push dword [ebp - 100]
	push dword [ebp - 164]
	push dword [ebp - 168]
	lea eax, [ebp - 56]
	push eax
	call heap.stable_push_tie
	add esp, 32
	test eax, eax
	jz .ret_capacity

	mov eax, 4
	test dword [ebx + GridSearchConfig.flags], FLAG_8WAY
	jz .set_dlim
	mov eax, 8
.set_dlim:
	mov [ebp - 136], eax

.main_loop:
	sub esp, 4
	lea eax, [ebp - 88]
	push eax
	lea eax, [ebp - 84]
	push eax
	lea eax, [ebp - 56]
	push eax
	call heap.stable_pop
	add esp, 16
	test eax, eax
	jz .no_route_exp

	inc dword [ebp - 92]
	mov eax, [ebp - 88]
	cmp eax, [ebp - 104]
	je .found

	// Load g_u = g_scores[u]
	mov ecx, [ebp - 108]
	mov edx, [ecx + eax * 8]
	mov [ebp - 124], edx
	mov edx, [ecx + eax * 8 + 4]
	mov [ebp - 120], edx

	// uy = u / width, ux = u % width
	xor edx, edx
	div dword [ebx + GridSearchConfig.width]
	mov [ebp - 132], eax
	mov [ebp - 128], edx

	xor eax, eax
	mov [ebp - 140], eax
.dir_loop:
	mov ecx, [ebp - 140]
	cmp ecx, [ebp - 136]
	jae .main_loop

	mov eax, [ebp - 128]
	mov edx, [ebp - 132]
	cmp ecx, 0
	je .d0
	cmp ecx, 1
	je .d1
	cmp ecx, 2
	je .d2
	cmp ecx, 3
	je .d3
	cmp ecx, 4
	je .d4
	cmp ecx, 5
	je .d5
	cmp ecx, 6
	je .d6
	// d7: (+1, +1)
	inc eax
	cmp eax, [ebx + GridSearchConfig.width]
	jae .next_dir
	inc edx
	cmp edx, [ebx + GridSearchConfig.height]
	jae .next_dir
	jmp .have_n
.d0:
	test eax, eax
	jz .next_dir
	dec eax
	jmp .have_n
.d1:
	inc eax
	cmp eax, [ebx + GridSearchConfig.width]
	jae .next_dir
	jmp .have_n
.d2:
	test edx, edx
	jz .next_dir
	dec edx
	jmp .have_n
.d3:
	inc edx
	cmp edx, [ebx + GridSearchConfig.height]
	jae .next_dir
	jmp .have_n
.d4:
	test eax, eax
	jz .next_dir
	test edx, edx
	jz .next_dir
	dec eax
	dec edx
	jmp .have_n
.d5:
	inc eax
	cmp eax, [ebx + GridSearchConfig.width]
	jae .next_dir
	test edx, edx
	jz .next_dir
	dec edx
	jmp .have_n
.d6:
	test eax, eax
	jz .next_dir
	inc edx
	cmp edx, [ebx + GridSearchConfig.height]
	jae .next_dir
	dec eax
.have_n:
	mov [ebp - 144], eax
	mov [ebp - 148], edx
	// vid = ny * width + nx
	mov eax, edx
	mul dword [ebx + GridSearchConfig.width]
	add eax, [ebp - 144]
	mov [ebp - 152], eax

	mov ecx, [edi + eax * 4]
	cmp ecx, CELL_BLOCKED
	je .next_dir

	// Corner-cutting check for diagonal moves (dir >= 4)
	cmp dword [ebp - 140], 4
	jb .step_mul
	test dword [ebx + GridSearchConfig.flags], FLAG_NO_CORNER_CUT
	jz .step_mul
	// Check (nx, uy)
	mov eax, [ebp - 132]
	mul dword [ebx + GridSearchConfig.width]
	add eax, [ebp - 144]
	cmp dword [edi + eax * 4], CELL_BLOCKED
	je .next_dir
	// Check (ux, ny)
	mov eax, [ebp - 148]
	mul dword [ebx + GridSearchConfig.width]
	add eax, [ebp - 128]
	cmp dword [edi + eax * 4], CELL_BLOCKED
	je .next_dir

.step_mul:
	lea eax, [ebp - 176]
	push eax
	cmp dword [ebp - 140], 4
	jae .use_diag
	push dword [ebx + GridSearchConfig.cardinal_scale + 4]
	push dword [ebx + GridSearchConfig.cardinal_scale]
	jmp .do_mul
.use_diag:
	push dword [ebx + GridSearchConfig.diagonal_scale + 4]
	push dword [ebx + GridSearchConfig.diagonal_scale]
.do_mul:
	push ecx
	call _mul_u32_u64_checked
	add esp, 16
	test eax, eax
	jz .ret_overflow

	// new_g = g_u + step_c (checked; reject INF = 0xFFFFFFFFFFFFFFFF)
	mov eax, [ebp - 124]
	mov edx, [ebp - 120]
	add eax, [ebp - 176]
	adc edx, [ebp - 172]
	jc .ret_overflow
	cmp eax, NONE
	jne .ng_not_inf
	cmp edx, NONE
	je .ret_overflow
.ng_not_inf:
	// Compare new_g < g_scores[vid]
	mov ecx, [ebp - 152]
	push esi
	mov esi, [ebp - 108]
	cmp edx, [esi + ecx * 8 + 4]
	ja .skip_relax
	jb .do_relax
	cmp eax, [esi + ecx * 8]
	jae .skip_relax
.do_relax:
	pop esi
	mov [ebp - 160], eax
	mov [ebp - 156], edx

	// h(nx, ny)
	lea eax, [ebp - 168]
	push eax
	push dword [ebp - 148]
	push dword [ebp - 144]
	push ebx
	call _heuristic
	add esp, 16
	test eax, eax
	jnz .ret_overflow

	// new_f = new_g + h_val (checked)
	mov eax, [ebp - 160]
	mov edx, [ebp - 156]
	add eax, [ebp - 168]
	adc edx, [ebp - 164]
	jc .ret_overflow
	mov [ebp - 168], eax
	mov [ebp - 164], edx

	// Commit g_scores[vid] = new_g, parents[vid] = pop_u
	mov ecx, [ebp - 152]
	mov eax, [ebp - 108]
	mov edx, [ebp - 160]
	mov [eax + ecx * 8], edx
	mov edx, [ebp - 156]
	mov [eax + ecx * 8 + 4], edx
	mov eax, [ebp - 116]
	mov edx, [ebp - 88]
	mov [eax + ecx * 4], edx

	// Update frontier: decrease_key if in heap, else push_tie
	mov eax, [ebp - 112]
	cmp dword [eax + ecx * 4], NONE
	je .do_push
	push dword [ebp - 164]
	push dword [ebp - 168]
	push ecx
	lea eax, [ebp - 56]
	push eax
	call heap.stable_decrease_key
	add esp, 16
	test eax, eax
	jz .ret_invalid
	jmp .next_dir
.do_push:
	sub esp, 8
	push 0
	push 0
	push ecx
	push dword [ebp - 164]
	push dword [ebp - 168]
	lea eax, [ebp - 56]
	push eax
	call heap.stable_push_tie
	add esp, 32
	test eax, eax
	jz .ret_capacity
	jmp .next_dir
.skip_relax:
	pop esi
.next_dir:
	inc dword [ebp - 140]
	jmp .dir_loop

.found:
	mov ecx, [ebp - 104]
	mov eax, [ebp - 108]
	mov edx, [eax + ecx * 8]
	mov [esi + GridSearchResult.total_cost], edx
	mov edx, [eax + ecx * 8 + 4]
	mov [esi + GridSearchResult.total_cost + 4], edx
	mov edx, [ebp - 92]
	mov [esi + GridSearchResult.expanded], edx

	// Pass 1: count path length
	mov eax, [ebp - 116]
	mov edx, 1
.cnt_loop:
	cmp ecx, [ebp - 100]
	je .cnt_done
	mov ecx, [eax + ecx * 4]
	cmp ecx, NONE
	je .ret_no_route
	inc edx
	jmp .cnt_loop
.cnt_done:
	mov [esi + GridSearchResult.path_len], edx
	cmp edx, [ebx + GridSearchConfig.path_cap]
	ja .ret_capacity
	mov edi, [ebx + GridSearchConfig.path_out]
	test edi, edi
	jz .ret_capacity

	// Pass 2: write path in forward order
	mov ecx, [ebp - 104]
.write_loop:
	test edx, edx
	jz .ok
	dec edx
	mov [edi + edx * 4], ecx
	test edx, edx
	jz .ok
	mov ecx, [eax + ecx * 4]
	jmp .write_loop
.ok:
	xor eax, eax
	jmp .done

.no_route_exp:
	mov eax, [ebp - 92]
	mov [esi + GridSearchResult.expanded], eax
.ret_no_route:
	mov eax, Status.NO_ROUTE
	jmp .done
.ret_invalid:
	mov eax, Status.INVALID_INPUT
	jmp .done
.ret_overflow:
	mov eax, Status.OVERFLOW
	jmp .done
.ret_capacity:
	mov eax, Status.CAPACITY
.done:
	add esp, 188
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

end
