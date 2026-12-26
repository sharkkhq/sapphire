// src/compiler/ir/direct_shader.asm — Direct Hydro Shader AST -> Sapphire ST_SHADERS Lowering
// Lowers NK_SHADER_DECL and NK_SHADER_EMIT directly into Sapphire's shader IR
// without emitting or parsing generated shader text.

contract lower_shader_decl
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract lower_shader_emit
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

align 4
// lower_shader_decl(arg0=DirectCtx*, arg1=shader_node_id) -> ret0=1(ok)/0(err)
lower_shader_decl:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

align 4
// lower_shader_emit(arg0=DirectCtx*, arg1=emit_node_id) -> ret0=1(ok)/0(err)
lower_shader_emit:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
