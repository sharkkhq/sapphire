// Minimal WP11 core_abi mock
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

align 4
abi_lookup_const:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, align 16
            addr.near @a1, _ca_sa
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 16
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end
_ca_sa: byte "stack_align", 0
align 4

gpu_lookup_const:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, align 16
            addr.near @a1, _ca_wv
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 64
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end
_ca_wv: byte "wave", 0
align 4

contract_abi_at:
	do
		let result @ abi.ret0
		result = 0
		ret
	end
parse_contract_decl:
parse_pin_decl:
parse_dll_import:
    do
        ret
    end
