// std/i386/heap.asm — 32-bit x86 caller-backed stable IndexedHeap
// Zero globals, zero allocation, 0 bytes emitted on import, position-independent
// code for sysv_x86 (Linux i386 PIC ELF) and win32_x86 (Windows COFF cdecl DLLs).
//
// Public C-ABI shapes (see docs/i386-heap.md):
//   bool     stable_init(StableIndexedHeap *h, const StableHeapConfig *cfg)
//   bool     stable_push(StableIndexedHeap *h, uint64_t key, uint32_t id)
//   bool     stable_push_tie(StableIndexedHeap *h, uint64_t key, uint32_t id, uint64_t tie)
//   bool     stable_pop(StableIndexedHeap *h, uint64_t *out_key, uint32_t *out_id)
//   bool     stable_peek(const StableIndexedHeap *h, uint64_t *out_key, uint32_t *out_id)
//   bool     stable_decrease_key(StableIndexedHeap *h, uint32_t id, uint64_t new_key)
//   bool     stable_increase_key(StableIndexedHeap *h, uint32_t id, uint64_t new_key)
//   bool     stable_remove(StableIndexedHeap *h, uint32_t id, uint64_t *out_key)
//   bool     stable_heapify(StableIndexedHeap *h)
//   void     stable_clear(StableIndexedHeap *h)
//   uint32_t stable_len(const StableIndexedHeap *h)
//
// Entries compare lexicographically by (key: u64, order/tie: u64, id: u32),
// all unsigned; smaller wins. Automatic pushes allocate monotonic next_seq
// values, explicit ties store the caller's tie verbatim without touching
// next_seq, and sequence exhaustion rejects automatic pushes without mutation.
// HeapEntry._pad is reserved scratch used transactionally by stable_heapify and
// may be modified even when stable_heapify rejects without other mutation.

module_version 1, 0, 0

NONE = 0xFFFFFFFF

struct HeapEntry, layout=c
	key:  u64 // +0  priority key (unsigned, smaller wins)
	id:   u32 // +8  caller item identifier
	_pad: u32 // +12 reserved scratch/alignment (scratch exception on rejection)
end
assert HeapEntry.SIZE == 16
assert HeapEntry.key == 0
assert HeapEntry.id == 8
assert HeapEntry._pad == 12

// Caller-owned stable heap. The explicit _reserved word keeps every field at
// the same offset on sysv_x86 (u64 align 4) and win32_x86 (u64 align 8).
struct StableIndexedHeap, layout=c
	entries:  ptr // +0  *HeapEntry[cap]
	pos_map:  ptr // +4  optional *u32[cap], 0 if unused
	cap:      u32 // +8  max live entries (>=1; all array spans must fit 32-bit pointers)
	len:      u32 // +12 live entries
	pos_cap:  u32 // +16 cap when pos_map != 0, else 0
	_pad:     u32 // +20
	order:    ptr // +24 required *u64[cap], parallel to entry slots
	_reserved: u32 // +28 keeps next_seq 8-byte aligned on win32_x86
	next_seq: u64 // +32 next automatic insertion sequence (U64_MAX = exhausted)
end
assert StableIndexedHeap.SIZE == 40
assert StableIndexedHeap.entries == 0
assert StableIndexedHeap.pos_map == 4
assert StableIndexedHeap.cap == 8
assert StableIndexedHeap.len == 12
assert StableIndexedHeap.pos_cap == 16
assert StableIndexedHeap._pad == 20
assert StableIndexedHeap.order == 24
assert StableIndexedHeap._reserved == 28
assert StableIndexedHeap.next_seq == 32

struct StableHeapConfig, layout=c
	entries: ptr // +0
	pos_map: ptr // +4
	order:   ptr // +8  required
	cap:     u32 // +12
	_pad:    u32 // +16
end
assert StableHeapConfig.SIZE == 20
assert StableHeapConfig.ALIGN == 4
assert StableHeapConfig.entries == 0
assert StableHeapConfig.pos_map == 4
assert StableHeapConfig.order == 8
assert StableHeapConfig.cap == 12

// ----------------------------------------------------------------------------
// Contracts — public C-ABI entry points (cdecl; caller cleans; ret)
// ----------------------------------------------------------------------------

// hydro: function stable_init(h: *StableIndexedHeap, cfg: *const StableHeapConfig): bool
contract stable_init
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 48
	stack_net 0
end

// hydro: function stable_push(h: *StableIndexedHeap, key: u64, id: u32): bool
contract stable_push
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stable_push_tie(h: *StableIndexedHeap, key: u64, id: u32, tie: u64): bool
contract stable_push_tie
	stack_args 24
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function stable_pop(h: *StableIndexedHeap, out_key: *u64, out_id: *u32): bool
contract stable_pop
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stable_peek(h: *const StableIndexedHeap, out_key: *u64, out_id: *u32): bool
contract stable_peek
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function stable_decrease_key(h: *StableIndexedHeap, id: u32, new_key: u64): bool
contract stable_decrease_key
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stable_increase_key(h: *StableIndexedHeap, id: u32, new_key: u64): bool
contract stable_increase_key
	stack_args 16
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stable_remove(h: *StableIndexedHeap, id: u32, out_key: *u64): bool
contract stable_remove
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stable_heapify(h: *StableIndexedHeap): bool
contract stable_heapify
	stack_args 4
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

// hydro: function stable_clear(h: *StableIndexedHeap)
contract stable_clear
	stack_args 4
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 8
	stack_net 0
end

// hydro: function stable_len(h: *const StableIndexedHeap): u32
contract stable_len
	stack_args 4
	outputs eax
	clobbers flags
	stack_max 0
	stack_net 0
end

// ----------------------------------------------------------------------------
// Contracts — private helpers
// ----------------------------------------------------------------------------

// _less(ep_a, ep_b, order, idx_a, idx_b) -> eax = 1 if entry A < entry B
contract _less
	internal
	stack_args 20
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// _sift_up(h, idx, order)
contract _sift_up
	internal
	stack_args 12
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

// _sift_down(h, idx, order)
contract _sift_down
	internal
	stack_args 12
	outputs none
	clobbers abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// _lookup(h, id) -> eax = index or NONE
contract _lookup
	internal
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 8
	stack_net 0
end

// ----------------------------------------------------------------------------
// Code Region: stable
// ----------------------------------------------------------------------------
region stable, exec, align=16

// _less(ep_a, ep_b, order, idx_a, idx_b) -> eax
// Ordering: (key: u64, order: u64, id: u32), all unsigned.
_less:
	mov eax, [esp + 4]
	mov ecx, [esp + 8]
	mov edx, [eax + HeapEntry.key + 4]
	cmp edx, [ecx + HeapEntry.key + 4]
	jb .yes
	ja .no
	mov edx, [eax + HeapEntry.key]
	cmp edx, [ecx + HeapEntry.key]
	jb .yes
	ja .no
	mov eax, [esp + 16]
	shl eax, 3
	add eax, [esp + 12]
	mov ecx, [esp + 20]
	shl ecx, 3
	add ecx, [esp + 12]
	mov edx, [eax + 4]
	cmp edx, [ecx + 4]
	jb .yes
	ja .no
	mov edx, [eax]
	cmp edx, [ecx]
	jb .yes
	ja .no
	mov eax, [esp + 4]
	mov ecx, [esp + 8]
	mov edx, [eax + HeapEntry.id]
	cmp edx, [ecx + HeapEntry.id]
	jb .yes
.no:
	xor eax, eax
	ret
.yes:
	mov eax, 1
	ret

	// _lookup(h, id) -> eax = index or NONE. Validates pos_map range, len, and
	// entries[idx].id == id so stale mappings can never mutate the heap.
_lookup:
	push ebx
	mov eax, [esp + 8]
	test eax, eax
	jz .none
	mov ebx, [eax + StableIndexedHeap.pos_map]
	test ebx, ebx
	jz .none
	mov edx, [esp + 12]
	cmp edx, [eax + StableIndexedHeap.pos_cap]
	jae .none
	mov ecx, [ebx + edx * 4]
	cmp ecx, [eax + StableIndexedHeap.len]
	jae .none
	mov ebx, [eax + StableIndexedHeap.entries]
	mov eax, ecx
	shl eax, 4
	add eax, ebx
	cmp edx, [eax + HeapEntry.id]
	jne .none
	mov eax, ecx
	pop ebx
	ret
.none:
	mov eax, NONE
	pop ebx
	ret

	// _sift_up(h, idx, order)
_sift_up:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 16
	mov ebx, [ebp + 8]
	mov esi, [ebp + 12]
	mov eax, [ebp + 16]
	mov [ebp - 16], eax
	mov edi, [ebx + StableIndexedHeap.entries]
.loop:
	test esi, esi
	jz .done
	mov eax, esi
	dec eax
	shr eax, 1
	mov [ebp - 20], eax
	mov ecx, esi
	shl ecx, 4
	add ecx, edi
	mov [ebp - 24], ecx
	mov edx, eax
	shl edx, 4
	add edx, edi
	mov [ebp - 28], edx
	push eax
	push esi
	mov eax, [ebp - 16]
	push eax
	mov eax, [ebp - 28]
	push eax
	mov eax, [ebp - 24]
	push eax
	call _less
	add esp, 20
	test eax, eax
	jz .done
	mov eax, [ebp - 24]
	mov ecx, [ebp - 28]
	mov edx, [eax]
	xchg edx, [ecx]
	mov [eax], edx
	mov edx, [eax + 4]
	xchg edx, [ecx + 4]
	mov [eax + 4], edx
	mov edx, [eax + 8]
	xchg edx, [ecx + 8]
	mov [eax + 8], edx
	mov edx, [ebp - 16]
	mov eax, esi
	shl eax, 3
	add eax, edx
	mov ecx, [ebp - 20]
	shl ecx, 3
	add ecx, edx
	mov edx, [eax]
	xchg edx, [ecx]
	mov [eax], edx
	mov edx, [eax + 4]
	xchg edx, [ecx + 4]
	mov [eax + 4], edx
	mov edx, [ebx + StableIndexedHeap.pos_map]
	test edx, edx
	jz .no_pmap
	mov eax, [ebp - 24]
	mov ecx, [ebp - 28]
	mov eax, [eax + 8]
	shl eax, 2
	add eax, edx
	mov [eax], esi
	mov ecx, [ecx + 8]
	shl ecx, 2
	add ecx, edx
	mov eax, [ebp - 20]
	mov [ecx], eax
.no_pmap:
	mov esi, [ebp - 20]
	jmp .loop
.done:
	add esp, 16
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// _sift_down(h, idx, order)
_sift_down:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 32
	mov ebx, [ebp + 8]
	mov esi, [ebp + 12]
	mov eax, [ebp + 16]
	mov [ebp - 16], eax
	mov edi, [ebx + StableIndexedHeap.entries]
	mov eax, [ebx + StableIndexedHeap.len]
	mov [ebp - 20], eax
.outer:
	mov eax, [ebp - 20]
	cmp esi, eax
	jae .done
	mov [ebp - 24], esi
	mov eax, esi
	shl eax, 1
	jc .done
	inc eax
	cmp eax, [ebp - 20]
	jae .done
	mov [ebp - 28], eax
	// compare left child with current smallest (initially idx)
	mov ecx, eax
	shl ecx, 4
	add ecx, edi
	mov edx, [ebp - 24]
	shl edx, 4
	add edx, edi
	push dword [ebp - 24]
	push eax
	push dword [ebp - 16]
	push edx
	push ecx
	call _less
	add esp, 20
	test eax, eax
	jz .after_left
	mov eax, [ebp - 28]
	mov [ebp - 24], eax
.after_left:
	mov eax, [ebp - 28]
	inc eax
	cmp eax, [ebp - 20]
	jae .after_right
	mov [ebp - 28], eax
	mov ecx, eax
	shl ecx, 4
	add ecx, edi
	mov edx, [ebp - 24]
	shl edx, 4
	add edx, edi
	push dword [ebp - 24]
	push eax
	push dword [ebp - 16]
	push edx
	push ecx
	call _less
	add esp, 20
	test eax, eax
	jz .after_right
	mov eax, [ebp - 28]
	mov [ebp - 24], eax
.after_right:
	mov eax, [ebp - 24]
	cmp eax, esi
	je .done
	mov ecx, esi
	shl ecx, 4
	add ecx, edi
	mov edx, eax
	shl edx, 4
	add edx, edi
	mov [ebp - 32], ecx
	mov [ebp - 36], edx
	mov eax, [ecx]
	xchg eax, [edx]
	mov [ecx], eax
	mov eax, [ecx + 4]
	xchg eax, [edx + 4]
	mov [ecx + 4], eax
	mov eax, [ecx + 8]
	xchg eax, [edx + 8]
	mov [ecx + 8], eax
	mov eax, [ebp - 16]
	mov ecx, esi
	shl ecx, 3
	add ecx, eax
	mov edx, [ebp - 24]
	shl edx, 3
	add edx, eax
	mov eax, [ecx]
	xchg eax, [edx]
	mov [ecx], eax
	mov eax, [ecx + 4]
	xchg eax, [edx + 4]
	mov [ecx + 4], eax
	mov eax, [ebx + StableIndexedHeap.pos_map]
	test eax, eax
	jz .no_pmap
	mov ecx, [ebp - 32]
	mov edx, [ebp - 36]
	mov ecx, [ecx + 8]
	shl ecx, 2
	add ecx, eax
	mov [ecx], esi
	mov edx, [edx + 8]
	shl edx, 2
	add edx, eax
	mov ecx, [ebp - 24]
	mov [edx], ecx
.no_pmap:
	mov esi, [ebp - 24]
	jmp .outer
.done:
	add esp, 32
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

	// ----------------------------------------------------------------------------
	// Public API
	// ----------------------------------------------------------------------------

stable_init:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebp + 12]
	test esi, esi
	jz .fail
	mov eax, [esi + StableHeapConfig.entries]
	test eax, eax
	jz .fail
	mov edx, [esi + StableHeapConfig.order]
	test edx, edx
	jz .fail
	mov ecx, [esi + StableHeapConfig.cap]
	test ecx, ecx
	jz .fail
	// Reject before changing h unless each caller-owned byte span is
	// representable as 32-bit ILP32 pointer arithmetic: cap * element_size
	// must not overflow and base + byte_count (one-past-end) must not wrap.
	// entries: HeapEntry is 16 bytes (shift 4), so cap >> 28 must be zero.
	mov edi, ecx
	shr edi, 28
	test edi, edi
	jnz .fail
	mov edi, ecx
	shl edi, 4
	add edi, eax
	jc .fail
	// order/ties: u64 is 8 bytes (shift 3), so cap >> 29 must be zero.
	mov edi, ecx
	shr edi, 29
	test edi, edi
	jnz .fail
	mov edi, ecx
	shl edi, 3
	add edi, edx
	jc .fail
	// optional pos_map: u32 is 4 bytes (shift 2), so cap >> 30 must be zero.
	mov edi, [esi + StableHeapConfig.pos_map]
	test edi, edi
	jz .spans_ok
	mov esi, ecx
	shr esi, 30
	test esi, esi
	jnz .fail
	mov esi, ecx
	shl esi, 2
	add esi, edi
	jc .fail
.spans_ok:
	mov [ebx + StableIndexedHeap.entries], eax
	mov [ebx + StableIndexedHeap.pos_map], edi
	mov [ebx + StableIndexedHeap.cap], ecx
	mov [ebx + StableIndexedHeap.order], edx
	xor edx, edx
	mov [ebx + StableIndexedHeap.len], edx
	mov [ebx + StableIndexedHeap._pad], edx
	mov [ebx + StableIndexedHeap._reserved], edx
	mov [ebx + StableIndexedHeap.next_seq], edx
	mov [ebx + StableIndexedHeap.next_seq + 4], edx
	test edi, edi
	jz .no_pmap
	mov [ebx + StableIndexedHeap.pos_cap], ecx
	xor esi, esi
.loop:
	cmp esi, ecx
	jae .ok
	mov edx, NONE
	mov [edi + esi * 4], edx
	inc esi
	jmp .loop
.no_pmap:
	mov [ebx + StableIndexedHeap.pos_cap], edx
.ok:
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_push_tie:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov edi, [ebx + StableIndexedHeap.order]
	test edi, edi
	jz .fail
	mov esi, [ebx + StableIndexedHeap.len]
	mov eax, [ebx + StableIndexedHeap.cap]
	cmp esi, eax
	jae .fail
	mov ecx, [ebp + 20]
	mov edx, [ebx + StableIndexedHeap.pos_map]
	test edx, edx
	jz .id_ok
	cmp ecx, [ebx + StableIndexedHeap.pos_cap]
	jae .fail
	mov eax, [edx + ecx * 4]
	cmp eax, NONE
	jne .fail
.id_ok:
	mov eax, esi
	shl eax, 4
	add eax, [ebx + StableIndexedHeap.entries]
	mov edx, [ebp + 12]
	mov [eax + HeapEntry.key], edx
	mov edx, [ebp + 16]
	mov [eax + HeapEntry.key + 4], edx
	mov [eax + HeapEntry.id], ecx
	mov eax, esi
	shl eax, 3
	add eax, edi
	mov edx, [ebp + 24]
	mov [eax], edx
	mov edx, [ebp + 28]
	mov [eax + 4], edx
	mov edx, [ebx + StableIndexedHeap.pos_map]
	test edx, edx
	jz .no_pmap
	mov eax, esi
	mov [edx + ecx * 4], eax
.no_pmap:
	mov eax, esi
	inc eax
	mov [ebx + StableIndexedHeap.len], eax
	push edi
	push esi
	push ebx
	call _sift_up
	add esp, 12
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_push:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebx + StableIndexedHeap.next_seq]
	mov edi, [ebx + StableIndexedHeap.next_seq + 4]
	cmp esi, NONE
	jne .has_seq
	cmp edi, NONE
	je .fail
.has_seq:
	push edi
	push esi
	push dword [ebp + 20]
	push dword [ebp + 16]
	push dword [ebp + 12]
	push ebx
	call stable_push_tie
	add esp, 24
	test eax, eax
	jz .fail
	add esi, 1
	adc edi, 0
	mov [ebx + StableIndexedHeap.next_seq], esi
	mov [ebx + StableIndexedHeap.next_seq + 4], edi
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_pop:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 32
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebx + StableIndexedHeap.order]
	test esi, esi
	jz .fail
	mov eax, [ebx + StableIndexedHeap.len]
	test eax, eax
	jz .fail
	mov edi, [ebx + StableIndexedHeap.entries]
	mov ecx, [ebp + 12]
	test ecx, ecx
	jz .no_key
	mov edx, [edi + HeapEntry.key]
	mov [ecx], edx
	mov edx, [edi + HeapEntry.key + 4]
	mov [ecx + 4], edx
.no_key:
	mov ecx, [ebp + 16]
	mov edx, [edi + HeapEntry.id]
	test ecx, ecx
	jz .no_id
	mov [ecx], edx
.no_id:
	mov ecx, [ebx + StableIndexedHeap.pos_map]
	test ecx, ecx
	jz .no_pmap
	mov eax, NONE
	mov [ecx + edx * 4], eax
.no_pmap:
	mov eax, [ebx + StableIndexedHeap.len]
	dec eax
	mov [ebx + StableIndexedHeap.len], eax
	test eax, eax
	jz .success
	mov edx, eax
	shl edx, 4
	add edx, edi
	mov ecx, [edx + HeapEntry.key]
	mov [edi + HeapEntry.key], ecx
	mov ecx, [edx + HeapEntry.key + 4]
	mov [edi + HeapEntry.key + 4], ecx
	mov ecx, [edx + HeapEntry.id]
	mov [edi + HeapEntry.id], ecx
	mov eax, [ebx + StableIndexedHeap.len]
	mov edx, eax
	shl edx, 3
	add edx, esi
	mov ecx, [edx]
	mov [esi], ecx
	mov ecx, [edx + 4]
	mov [esi + 4], ecx
	mov edx, [ebx + StableIndexedHeap.pos_map]
	test edx, edx
	jz .no_moved_pmap
	mov ecx, [edi + HeapEntry.id]
	xor eax, eax
	mov [edx + ecx * 4], eax
.no_moved_pmap:
	push esi
	push 0
	push ebx
	call _sift_down
	add esp, 12
.success:
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	add esp, 32
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_peek:
	mov eax, [esp + 4]
	test eax, eax
	jz .fail
	mov ecx, [eax + StableIndexedHeap.len]
	test ecx, ecx
	jz .fail
	mov edx, [eax + StableIndexedHeap.entries]
	mov ecx, [esp + 8]
	test ecx, ecx
	jz .no_key
	mov eax, [edx + HeapEntry.key]
	mov [ecx], eax
	mov eax, [edx + HeapEntry.key + 4]
	mov [ecx + 4], eax
.no_key:
	mov ecx, [esp + 12]
	test ecx, ecx
	jz .no_id
	mov eax, [edx + HeapEntry.id]
	mov [ecx], eax
.no_id:
	mov eax, 1
	ret
.fail:
	xor eax, eax
	ret

stable_decrease_key:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebx + StableIndexedHeap.order]
	test esi, esi
	jz .fail
	push dword [ebp + 12]
	push ebx
	call _lookup
	add esp, 8
	mov edi, eax
	cmp edi, NONE
	je .fail
	mov eax, [ebx + StableIndexedHeap.entries]
	mov ecx, edi
	shl ecx, 4
	add ecx, eax
	mov edx, [ebp + 20]
	cmp edx, [ecx + HeapEntry.key + 4]
	ja .fail
	jb .ok_key
	mov edx, [ebp + 16]
	cmp edx, [ecx + HeapEntry.key]
	ja .fail
.ok_key:
	mov edx, [ebp + 16]
	mov [ecx + HeapEntry.key], edx
	mov edx, [ebp + 20]
	mov [ecx + HeapEntry.key + 4], edx
	push esi
	push edi
	push ebx
	call _sift_up
	add esp, 12
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_increase_key:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebx + StableIndexedHeap.order]
	test esi, esi
	jz .fail
	push dword [ebp + 12]
	push ebx
	call _lookup
	add esp, 8
	mov edi, eax
	cmp edi, NONE
	je .fail
	mov eax, [ebx + StableIndexedHeap.entries]
	mov ecx, edi
	shl ecx, 4
	add ecx, eax
	mov edx, [ebp + 20]
	cmp edx, [ecx + HeapEntry.key + 4]
	jb .fail
	ja .ok_key
	mov edx, [ebp + 16]
	cmp edx, [ecx + HeapEntry.key]
	jb .fail
.ok_key:
	mov edx, [ebp + 16]
	mov [ecx + HeapEntry.key], edx
	mov edx, [ebp + 20]
	mov [ecx + HeapEntry.key + 4], edx
	push esi
	push edi
	push ebx
	call _sift_down
	add esp, 12
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_remove:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 32
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebx + StableIndexedHeap.order]
	test esi, esi
	jz .fail
	push dword [ebp + 12]
	push ebx
	call _lookup
	add esp, 8
	mov edi, eax
	cmp edi, NONE
	je .fail
	mov eax, [ebx + StableIndexedHeap.entries]
	mov ecx, edi
	shl ecx, 4
	add ecx, eax
	mov edx, [ecx + HeapEntry.key]
	mov [ebp - 24], edx
	mov edx, [ecx + HeapEntry.key + 4]
	mov [ebp - 28], edx
	mov eax, [ebp + 16]
	test eax, eax
	jz .no_out
	mov edx, [ebp - 24]
	mov [eax], edx
	mov edx, [ebp - 28]
	mov [eax + 4], edx
.no_out:
	mov edx, [ebx + StableIndexedHeap.pos_map]
	mov eax, NONE
	mov ecx, [ebp + 12]
	mov [edx + ecx * 4], eax
	mov eax, [ebx + StableIndexedHeap.len]
	dec eax
	mov [ebx + StableIndexedHeap.len], eax
	mov [ebp - 32], eax
	cmp edi, eax
	jae .success
	mov edx, [ebx + StableIndexedHeap.entries]
	mov eax, [ebp - 32]
	shl eax, 4
	add eax, edx
	mov [ebp - 36], eax
	mov eax, edi
	shl eax, 4
	add eax, edx
	mov [ebp - 40], eax
	mov ecx, [ebp - 36]
	mov edx, [ebp - 40]
	mov eax, [ecx + HeapEntry.key]
	mov [edx + HeapEntry.key], eax
	mov eax, [ecx + HeapEntry.key + 4]
	mov [edx + HeapEntry.key + 4], eax
	mov eax, [ecx + HeapEntry.id]
	mov [edx + HeapEntry.id], eax
	mov [ebp - 16], eax
	mov eax, [ebp - 32]
	mov ecx, eax
	shl ecx, 3
	add ecx, esi
	mov edx, edi
	shl edx, 3
	add edx, esi
	mov eax, [ecx]
	mov [edx], eax
	mov eax, [ecx + 4]
	mov [edx + 4], eax
	mov edx, [ebx + StableIndexedHeap.pos_map]
	mov eax, [ebp - 16]
	mov ecx, edi
	mov [edx + eax * 4], ecx
	push esi
	push edi
	push ebx
	call _sift_up
	add esp, 12
	mov edx, [ebx + StableIndexedHeap.pos_map]
	mov eax, [ebp - 16]
	mov edi, [edx + eax * 4]
	push esi
	push edi
	push ebx
	call _sift_down
	add esp, 12
.success:
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	add esp, 32
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_heapify:
	push ebp
	mov ebp, esp
	push ebx
	push esi
	push edi
	sub esp, 32
	mov ebx, [ebp + 8]
	test ebx, ebx
	jz .fail
	mov esi, [ebx + StableIndexedHeap.order]
	test esi, esi
	jz .fail
	mov edi, [ebx + StableIndexedHeap.entries]
	test edi, edi
	jz .fail
	mov eax, [ebx + StableIndexedHeap.len]
	mov [ebp - 16], eax
	mov edx, [ebx + StableIndexedHeap.cap]
	mov [ebp - 20], edx
	cmp eax, edx
	ja .fail
	mov ecx, [ebx + StableIndexedHeap.pos_map]
	mov [ebp - 24], ecx
	test ecx, ecx
	jz .map_done
	mov eax, [ebx + StableIndexedHeap.pos_cap]
	cmp eax, edx
	jne .fail
	test edx, edx
	jz .fail
	xor ecx, ecx
.init_pad:
	cmp ecx, [ebp - 20]
	jae .init_done
	mov eax, ecx
	shl eax, 4
	add eax, edi
	mov dword [eax + HeapEntry._pad], NONE
	inc ecx
	jmp .init_pad
.init_done:
	xor ecx, ecx
.validate:
	cmp ecx, [ebp - 16]
	jae .validate_done
	mov eax, ecx
	shl eax, 4
	add eax, edi
	mov edx, [eax + HeapEntry.id]
	cmp edx, [ebp - 20]
	jae .fail
	mov eax, edx
	shl eax, 4
	add eax, edi
	mov edx, [eax + HeapEntry._pad]
	cmp edx, NONE
	jne .fail
	mov [eax + HeapEntry._pad], ecx
	inc ecx
	jmp .validate
.validate_done:
	mov edx, [ebp - 24]
	xor ecx, ecx
.copy_map:
	cmp ecx, [ebp - 20]
	jae .map_done
	mov eax, ecx
	shl eax, 4
	add eax, edi
	mov eax, [eax + HeapEntry._pad]
	mov [edx + ecx * 4], eax
	inc ecx
	jmp .copy_map
.map_done:
	mov eax, [ebp - 16]
	test eax, eax
	jz .sift_setup
	xor ecx, ecx
	xor edx, edx
	mov [ebp - 32], edx
	mov [ebp - 36], edx
.scan_order:
	cmp ecx, [ebp - 16]
	jae .scan_done
	mov edx, ecx
	shl edx, 3
	add edx, esi
	mov eax, [edx + 4]
	cmp eax, [ebp - 36]
	ja .new_max
	jb .scan_next
	mov eax, [edx]
	cmp eax, [ebp - 32]
	jbe .scan_next
.new_max:
	mov eax, [edx]
	mov [ebp - 32], eax
	mov eax, [edx + 4]
	mov [ebp - 36], eax
.scan_next:
	inc ecx
	jmp .scan_order
.scan_done:
	mov eax, [ebp - 32]
	cmp eax, NONE
	jne .not_sat
	mov edx, [ebp - 36]
	cmp edx, NONE
	jne .not_sat
	mov [ebx + StableIndexedHeap.next_seq], eax
	mov [ebx + StableIndexedHeap.next_seq + 4], edx
	jmp .sift_setup
.not_sat:
	mov eax, [ebp - 32]
	mov edx, [ebp - 36]
	add eax, 1
	adc edx, 0
	cmp edx, [ebx + StableIndexedHeap.next_seq + 4]
	ja .set_seq
	jb .sift_setup
	cmp eax, [ebx + StableIndexedHeap.next_seq]
	jbe .sift_setup
.set_seq:
	mov [ebx + StableIndexedHeap.next_seq], eax
	mov [ebx + StableIndexedHeap.next_seq + 4], edx
.sift_setup:
	mov eax, [ebp - 16]
	shr eax, 1
	mov [ebp - 28], eax
.sift_loop:
	mov eax, [ebp - 28]
	test eax, eax
	jz .success
	dec eax
	mov [ebp - 28], eax
	push esi
	push eax
	push ebx
	call _sift_down
	add esp, 12
	jmp .sift_loop
.success:
	mov eax, 1
	jmp .done
.fail:
	xor eax, eax
.done:
	add esp, 32
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret

stable_clear:
	mov eax, [esp + 4]
	test eax, eax
	jz .done
	xor ecx, ecx
	mov [eax + StableIndexedHeap.next_seq], ecx
	mov [eax + StableIndexedHeap.next_seq + 4], ecx
	mov ecx, [eax + StableIndexedHeap.len]
	xor edx, edx
	mov [eax + StableIndexedHeap.len], edx
	mov edx, [eax + StableIndexedHeap.pos_map]
	test edx, edx
	jz .done
	test ecx, ecx
	jz .done
	mov eax, [eax + StableIndexedHeap.entries]
	push esi
.loop:
	mov esi, [eax + HeapEntry.id]
	mov dword [edx + esi * 4], NONE
	add eax, HeapEntry.SIZE
	dec ecx
	jnz .loop
	pop esi
.done:
	ret

stable_len:
	mov eax, [esp + 4]
	test eax, eax
	jz .zero
	mov eax, [eax + StableIndexedHeap.len]
	ret
.zero:
	xor eax, eax
	ret

end
