contract probe
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 16
	stack_net 0
end

// Private calling convention: the helper returns the saved PC in ebx.
contract _thunk
	internal
	stack_args 0
	outputs ebx
	stack_max 0
	stack_net 0
end

// Ordinary PIC idiom: call the next instruction, then pop its return address.
contract probe_inline
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 16
	stack_net 0
end

region text, alloc, exec, align=16
probe:
	push ebx
	sub esp, 8
	call _thunk
_base:
	add ebx, gotpc(_base)
	mov eax, dword [ebx + gotoff(local_data)]
	add esp, 8
	pop ebx
	ret
probe_inline:
	push ebx
	call _base_inline
_base_inline:
	pop ebx
	add ebx, gotpc(_base_inline)
	mov eax, dword [ebx + gotoff(local_data)]
	pop ebx
	ret
_thunk:
	mov ebx, dword [esp]
	ret
end

region data, alloc, write
local_data: dword 42
end
