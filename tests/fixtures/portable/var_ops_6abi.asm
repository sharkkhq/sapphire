// Portable variable shift + unsigned umulh fixture for all six canonical ABIs (Issue #277)
// Contracts require every non-destination register to be preserved across lowering.

contract shift_var_keep
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 16
	stack_net 0
end

contract shift_dest_arg3
	inputs    abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.ret0, flags
	stack_max 16
	stack_net 0
end

contract shift_same_alias
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 16
	stack_net 0
end

contract umulh_rax_keep
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 16
	stack_net 0
end

contract umulh_t0_keep
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 16
	stack_net 0
end

contract umulh_ret1_dst
	inputs    abi.arg0, abi.arg3
	outputs   abi.ret0
	clobbers  abi.ret0, abi.ret1, flags
	stack_max 16
	stack_net 0
end

contract umulh_ret1_src
	inputs    abi.arg0, abi.arg3
	outputs   abi.ret0
	clobbers  abi.ret0, abi.ret1, abi.t0, flags
	stack_max 16
	stack_net 0
end

contract umulh_alias_self
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, flags
	stack_max 16
	stack_net 0
end

region text

shift_var_keep:
	do
		let a @ abi.arg0, c @ abi.arg1, t @ abi.t0, r @ abi.ret0
		t = a
		t <<= c
		t >>= c
		t >>>= c
		t:32 <<= c:32
		t:32 >>= c:32
		t:32 >>s= c:32
		r = t
		ret
	end

shift_dest_arg3:
	do
		let d @ abi.arg3, c @ abi.arg2, r @ abi.ret0
		d <<= c
		d >>= c
		d:32 >>s= c:32
		r = d
		ret
	end

shift_same_alias:
	do
		let a @ abi.arg0, t @ abi.t0, r @ abi.ret0
		t = a
		t <<= t
		t >>s= t
		t:32 <<= t:32
		r = t
		ret
	end

umulh_rax_keep:
	do
		let a @ abi.arg0, b @ abi.arg1, r @ abi.ret0
		r = umulh(a, b)
		ret
	end

umulh_t0_keep:
	do
		let a @ abi.arg0, b @ abi.arg1, t @ abi.t0, r @ abi.ret0
		t = umulh(a, b)
		r = t
		ret
	end

umulh_ret1_dst:
	do
		let a @ abi.arg0, b @ abi.arg3, d @ abi.ret1, r @ abi.ret0
		d = umulh(a, b)
		r = d
		ret
	end

umulh_ret1_src:
	do
		let a @ abi.arg0, b @ abi.arg3, x @ abi.ret1, t @ abi.t0, r @ abi.ret0
		x = a
		t = umulh(x, b)
		r = t
		ret
	end

umulh_alias_self:
	do
		let a @ abi.arg0, t @ abi.t0, r @ abi.ret0
		t = a
		t = umulh(t, t)
		r = t
		ret
	end

end

emit text
