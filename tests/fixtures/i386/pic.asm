contract probe
	stack_args 0
	outputs eax
	clobbers flags
	stack_max 16
	stack_net 0
end

// Private calling convention: the helper returns the saved PC in ebx.
contract _thunk
	outputs ebx
	stack_max 0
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
_thunk:
	mov ebx, dword [esp]
	ret
end

region data, alloc, write
local_data: dword 42
end
