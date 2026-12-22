bits 32
module_version 1, 0, 0
// Invoke any one- or two-word cdecl entry with register sentinels. The
// second word is unused for one-argument functions. Include the alignment
// pad needed to enter a SysV callee with esp == 12 (mod 16).
region text, exec, align=16
checked_call:
	push ebp
	push ebx
	push esi
	push edi
	mov ebp, 0x5a5aa5a5
	mov ebx, 0x13579bdf
	mov esi, 0x2468ace0
	mov edi, 0x10203040
	mov eax, [esp + 20]
	sub esp, 4
	push dword [esp + 32]
	push dword [esp + 32]
	call eax
	add esp, 12
	cmp ebp, 0x5a5aa5a5
	jne .bad
	cmp ebx, 0x13579bdf
	jne .bad
	cmp esi, 0x2468ace0
	jne .bad
	cmp edi, 0x10203040
	jne .bad
	jmp .done
.bad:
	mov eax, -1000
.done:
	pop edi
	pop esi
	pop ebx
	pop ebp
	ret
end
