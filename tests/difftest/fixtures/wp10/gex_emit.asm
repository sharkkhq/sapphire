// WP10 stub for module gex_emit

contract prepare_stmts
	inputs    state
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end
align 4
prepare_stmts:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end

contract record_pic_reloc
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  flags
	stack_max 0
	stack_net 0
end
align 4
record_pic_reloc:
	do
		ret
	end

contract finalize_image
	inputs    state
	clobbers  flags
	stack_max 0
	stack_net 0
end
align 4
finalize_image:
	do
		ret
	end
