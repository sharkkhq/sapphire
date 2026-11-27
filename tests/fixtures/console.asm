/* DS:SI = zero-terminated text, ES:DI = first cell, AH = attribute, DF = 0.
   Advances SI past the terminator and DI past the last cell. Clobbers AL and status flags. */
write:
.next:
	lodsb
	test al, al
	jz .done
	stosw
	jmp .next
.done:
	ret
