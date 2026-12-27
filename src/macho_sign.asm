// Keep output allocation in the host; SignPlan stores offsets across growth.
include once "src/macho_sign_core.hydro" as macho_sign_core
emit macho_sign_core.rodata
align 4
emit macho_sign_core.text

contract sign_out_buf
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
sign_out_buf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		frame save abi.lr, locals(plan: u8[macho_sign_core.SignPlan.SIZE]), align 16
			a2 = a0
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			addr_stack @a3, frame.plan
			invoke macho_sign_core.plan_sign
			if result ~= 0 then
				a0 = mem64[stack + frame.plan + macho_sign_core.SignPlan.total_len]
				invoke sys.out_ensure
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				a1 = mem64[state + sapphire.ST_OUT_LEN]
				addr_stack @a2, frame.plan
				invoke macho_sign_core.apply_sign
				if result ~= 0 then
					mem64[state + sapphire.ST_OUT_LEN] = result
					result = 1
				end
			end
		end
		ret
	end
