// Standard Linux CLI roots. The assembler, not Hydro, owns region reachability.
import "std/os/fs.asm" as osfs

contract validate
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let line @ abi.s0, param @ abi.s1, index @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			line = 1
			addr.near @a0, .main
			a1 = 4
			invoke sema.lookup_sym
			if result == 0 then
				goto .bad
			end
			a0 := result
			invoke sema.sym_ptr
			t0 = mem32[result + defs.Sym.kind]
			if t0 ~= defs.SYMK_FUNC then
				goto .bad
			end
			param := result
			a0 = mem32[param + defs.Sym.node_id]
			invoke parser.node_ptr
			line = mem32[result + defs.AstNode.line]
			t0 = mem32[param + defs.Sym.type_id]
			if t0 ~= defs.TY_ID_I64 then
				goto .bad
			end
			t0 = mem32[param + defs.Sym.ret2_type_id]
			if t0 ~= 0 then
				goto .bad
			end
			t0 = mem32[result + defs.AstNode.flags]
			t1 = defs.NFLG_EXPORT
			t0 &= t1
			if t0 == 0 then
				goto .bad
			end
			t0 = mem32[result + defs.AstNode.c]
			if t0 == 0 then
				goto .bad
			end
			param = mem32[result + defs.AstNode.a]
			index = 0
			while index <u 3 do
				if param == 0 then
					goto .bad
				end
				a0 := param
				invoke parser.node_ptr
				param = mem32[result + defs.AstNode.next]
				a0 = mem32[result + defs.AstNode.type_id]
				if index == 0 then
					if a0 ~= defs.TY_ID_U64 then
						goto .bad
					end
				else
					invoke sema.type_ptr
					t0 = mem32[result + defs.TypeDesc.kind]
					if t0 ~= defs.TY_PTR then
						goto .bad
					end
					a0 = mem32[result + defs.TypeDesc.elem]
					invoke sema.type_ptr
					t0 = mem32[result + defs.TypeDesc.kind]
					if t0 ~= defs.TY_CONST_PTR then
						goto .bad
					end
					t0 = mem32[result + defs.TypeDesc.elem]
					if t0 ~= defs.TY_ID_U8 then
						goto .bad
					end
				end
				index += 1
			end
			if param ~= 0 then
				goto .bad
			end
			result = 1
			goto .done
		.bad:
			a0 := line
			addr.near @a1, .signature
			invoke sys.diag_err
			result = 0
		.done:
		end
		ret
	end
.main: byte "main", 0
.signature: byte "expected export function main(argc: u64, argv: **const u8, envp: **const u8): i64", 0

contract assemble
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
assemble:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let build @ abi.s0, args @ abi.s1, dest @ abi.s2, temp @ abi.s3, root @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argv: u64[9], tool: u8[512]), align 16
			build = mem64[state + defs.State.graph]
			dest = mem64[build + defs.Graph.binary]
			root = mem64[state + defs.State.plan_path]
			mem64[state + defs.State.plan_path] = dest
			invoke sys.plan_destination_ok
			mem64[state + defs.State.plan_path] = root
			if result == 0 then
				goto .bad
			end
			a0 = mem64[build + defs.Graph.directory]
			addr.near @a1, .name
			invoke graph._join
			root := result
			a0 := root
			addr.near @a1, .source
			addr.near @a2, .source_end
			a2 -= a1
			invoke graph._publish
			if result == 0 then
				goto .bad
			end
			a0 := dest
			a1 = mem64[build + defs.Graph.temp_suffix]
			invoke graph._join
			temp := result
			a0 := temp
			invoke osfs.open_excl_temp
			if result <s 0 then
				goto .bad
			end
			a0 := result
			invoke osfs.close
			if result ~= 0 then
				goto .cleanup
			end
			addr_stack @args, frame.argv
			a0 = mem64[build + defs.Graph.compiler]
			addr_stack @a1, frame.tool
			invoke main.resolve_sapphire_exe
			mem64[args] = result
			addr.near @t0, .build
			mem64[args + 8] = t0
			mem64[args + 16] = root
			addr.near @t0, .target
			mem64[args + 24] = t0
			a0 = mem64[state + defs.State.target_abi]
			invoke main.abi_name_cstr
			mem64[args + 32] = result
			addr.near @t0, .output
			mem64[args + 40] = t0
			mem64[args + 48] = temp
			t0 = mem64[build + defs.Graph.prune]
			if t0 ~= 0 then
				addr.near @t0, .prune
			end
			mem64[args + 56] = t0
			t0 = 0
			mem64[args + 64] = t0
			a0 = mem64[args]
			a1 := args
			invoke sys.spawn_wait
			if result ~= 0 then
				goto .cleanup
			end
			a0 := temp
			invoke sys.chmod_exec
			if result ~= 0 then
				goto .cleanup
			end
			a0 := temp
			a1 := dest
			invoke osfs.rename
			if result == 0 then
				result = 1
				goto .done
			end
		.cleanup:
			a0 := temp
			invoke sys.unlink_file
		.bad:
			a0 = 2
			addr.near @a1, .failure
			invoke sys.write_cstr
			result = 0
		.done:
		end
		ret
	end
.name: byte "host.asm", 0
.build: byte "build", 0
.target: byte "-t", 0
.output: byte "-o", 0
.prune: byte "--prune", 0
.failure: byte "hydro: could not assemble or publish host executable\n", 0
.source:
	byte "import \"std/host_exe.asm\" as host\nimport \"main.asm\" as app\n"
	byte "org host.ORG_BASE\nlink app.main as image\n"
	byte "emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)\n"
	byte "emit host.start_main(entry_fn=app.main)\nemit image.text\nemit image.rodata\n"
	byte "text_end:\nalign host.PAGE_SIZE\ndata_start:\nemit image.data\ndata_end:\nemit image.bss\nmem_end:\nemit host.footer\n"
.source_end:
