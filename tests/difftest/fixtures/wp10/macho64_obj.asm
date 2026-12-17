// WP10 stub for module macho64_obj

contract write_object
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
write_object:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end
