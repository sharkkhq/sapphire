// EAX = mask. If ZF is clear, ECX = lowest set bit. If ZF is set, ECX is undefined.
first_set:
	bsf ecx, eax
	ret
