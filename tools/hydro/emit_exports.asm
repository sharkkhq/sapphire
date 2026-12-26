// Public modules are zero-byte Sapphire aliases. Write directly into the
// growing output stream, never into a synthetic assembly AST node.
contract _name
	inputs abi.arg0, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
	stack_net 0
end
align 4
_name:
	do
		let symbol @ abi.arg0, length @ abi.arg1
		length = mem64[symbol + defs.Sym.name_len]
		symbol = mem64[symbol + defs.Sym.name_ptr]
		tail_invoke hsys.out_bytes
	end

contract _alias
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
	stack_net 0
end
align 4
_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let symbol @ abi.s0, owner @ abi.s1, named @ abi.s2, method @ abi.s3, side @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			symbol := a0
			owner := a1
			named := a2
			method := a3
			addr.near @a0, .prefix
			invoke hsys.out_cstr
			side = 0
			while side <u 2 do
				if side ~= 0 then
					addr.near @a0, .equals
					invoke hsys.out_cstr
					a0 := owner
					invoke _name
					a0 = '.'
					invoke hsys.out_ch
				elseif named ~= 0 then
					a0 := owner
					invoke _name
					addr.near @a0, codegen.s_dunder
					invoke hsys.out_cstr
				end
				a0 := symbol
				invoke _name
				if method ~= 0 then
					addr.near @a0, codegen.s_dunder
					invoke hsys.out_cstr
					a0 := method
					invoke _name
				end
				side += 1
			end
			invoke hsys.out_nl
		end
		ret
	end
.prefix: byte "alias ", 0
.equals: byte " = ", 0

contract _module_path
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
	stack_net 0
end
align 4
_module_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let symbol @ abi.s0, owner @ abi.s1, named @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			symbol := a0
			owner := a1
			named := a2
			a0 = mem32[symbol + defs.Sym.slot]
			if a0 ~= 0 then
				invoke sema.sym_ptr
				if result ~= owner then
					goto .parent
				elseif named ~= 0 then
				.parent:
					a0 := result
					a1 := owner
					a2 := named
					invoke _module_path
					addr.near @a0, codegen.s_dunder
					invoke hsys.out_cstr
				end
			end
			a0 := symbol
			invoke _name
		end
		ret
	end

contract _member
	inputs abi.arg0, abi.arg1, abi.arg2, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
	stack_net 0
end
align 4
_member:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0
		let symbol @ abi.s0, owner @ abi.s1, named @ abi.s2, next_id @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			symbol := a0
			owner := a1
			named := a2
			kind = mem32[symbol + defs.Sym.kind]
			if kind == defs.SYMK_TYPE_ALIAS then
				goto .done
			elseif kind == defs.SYMK_MODULE then
				addr.near @a0, .module
				invoke hsys.out_cstr
				a0 := symbol
				a1 := owner
				a2 := named
				invoke _module_path
				invoke hsys.out_nl
			else
				a3 = 0
				invoke _alias
				if kind ~= defs.SYMK_STRUCT then
					if kind ~= defs.SYMK_ENUM then
						goto .done
					end
				end
			end
			next_id = mem64[symbol + defs.Sym.val]
			while next_id ~= 0 do
				a0 := next_id
				invoke sema.sym_ptr
				next_id = mem32[result + defs.Sym.next_field]
				a1 := owner
				a2 := named
				if kind == defs.SYMK_MODULE then
					a0 := result
					invoke _member
				else
					t0 = mem32[result + defs.Sym.kind]
					if t0 == defs.SYMK_METHOD then
						a3 := result
						a0 := symbol
						invoke _alias
					end
				end
			end
		.done:
		end
		ret
	end
.module: byte "// hydro: export module ", 0

contract aliases
	inputs abi.arg0, state
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.ret0, abi.ret1, flags
	stack_net 0
end
align 4
aliases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let node @ abi.s0, owner @ abi.s1, next_id @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			node := a0
			a0 = mem32[node + defs.AstNode.d]
			invoke sema.sym_ptr
			owner := result
			t0 = mem32[node + defs.AstNode.op]
			if t0 == 1 then
				next_id = mem32[node + defs.AstNode.b]
				while next_id ~= 0 do
					a0 := next_id
					invoke parser.node_ptr
					next_id = mem32[result + defs.AstNode.next]
					a0 = mem32[result + defs.AstNode.d]
					invoke sema.sym_ptr
					a0 := result
					a1 := owner
					a2 = 0
					invoke _member
				end
			else
				a0 := owner
				a1 := owner
				a2 = 1
				invoke _member
			end
		end
		ret
	end
