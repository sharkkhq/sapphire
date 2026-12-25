CDA_MOD     = 0
CDA_SCOPE   = 8
CDA_TOKS    = 16
CDA_NTOKS   = 24
CDA_POS_PTR = 32
CDA_FILE    = 40
CDA_LINE    = 48
CDA_SIZE    = 56

DIA_MOD     = 0
DIA_SCOPE   = 8
DIA_BITS    = 16
DIA_TOKS    = 24
DIA_NTOKS   = 32
DIA_POS_PTR = 40
DIA_FILE    = 48
DIA_KW_LINE = 56
DIA_SIZE    = 64

contract abi_lookup_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract gpu_lookup_const
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.ret1, flags
    stack_max 0
    stack_net 0
end
contract contract_abi_at
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	stack_max 0
	stack_net 0
end
contract_abi_at:
	do
		let result @ abi.ret0
		result = 0
		ret
	end
contract parse_contract_decl
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_pin_decl
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_dll_import
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
abi_lookup_const:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
gpu_lookup_const:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        r0 = 0
        r1 = 0
        ret
    end
parse_contract_decl:
    do
        ret
    end
parse_pin_decl:
    do
        ret
    end
parse_dll_import:
    do
        ret
    end
