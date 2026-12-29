// Standard Linux CLI roots. The assembler, not Hydro, owns region reachability.
import "std/os/fs.asm" as osfs

// Only explicit export lists expose imported symbols under bare root names.
// Sema records the resolved symbol on each list item, not in lexical scope.
contract _reexport
	inputs state, abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_reexport:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0
		let name @ abi.s0, length @ abi.s1, decl @ abi.s2, item @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			name := a0
			length := a1
			decl := a2
			while decl ~= 0 do
				a0 := decl
				invoke parser.node_ptr
				decl = mem32[result + defs.AstNode.next]
				t0 = mem32[result + defs.AstNode.kind]
				if t0 == defs.NK_REGION_DECL then
					a2 = mem32[result + defs.AstNode.a]
				elseif t0 == defs.NK_CONST_IF then
					t0 = mem64[result + defs.AstNode.val]
					if t0 == 1 then
						a2 = mem32[result + defs.AstNode.b]
					elseif t0 == 2 then
						a2 = mem32[result + defs.AstNode.c]
					else
						continue
					end
				elseif t0 == defs.NK_IMPORT_DECL then
					goto .import
				else
					continue
				end
				a0 := name
				a1 := length
				invoke _reexport
				if result ~= 0 then
					goto .done
				end
				continue
			.import:
				t0 = mem32[result + defs.AstNode.op]
				if t0 ~= 1 then
					continue
				end
				item = mem32[result + defs.AstNode.b]
				while item ~= 0 do
					a0 := item
					invoke parser.node_ptr
					item := result
					a0 := name
					a1 := length
					a2 = mem64[item + defs.AstNode.ptr]
					a3 = mem64[item + defs.AstNode.len]
					invoke sys.streq_slice
					if result ~= 0 then
						result = mem32[item + defs.AstNode.d]
						goto .done
					end
					item = mem32[item + defs.AstNode.next]
				end
			end
			result = 0
		.done:
		end
		ret
	end

contract validate
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let line @ abi.s0, param @ abi.s1, index @ abi.s2, name @ abi.s3, owner @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			line = 1
			owner = 0
			t0 = mem64[state + defs.State.graph]
			name = mem64[t0 + defs.Graph.entry_name]
			if name == 0 then
				addr.near @a0, .main
				mem64[t0 + defs.Graph.entry_name] = a0
				a1 = 4
				invoke sema.lookup_sym
				if result == 0 then
					goto .bad
				end
			else
				a0 := name
				invoke sys.strlen
				index := result
				a0 := name
				a1 := index
				invoke sema.lookup_sym
				if result == 0 then
					a0 = mem64[state + defs.State.root_node]
					invoke parser.node_ptr
					a2 = mem32[result + defs.AstNode.a]
					a0 := name
					a1 := index
					invoke _reexport
					if result == 0 then
						addr.near @a0, .missing
						goto .diagnose
					end
				end
			end
			a0 := result
			invoke sema.sym_ptr
			param := result
			if name == 0 then
				t0 = mem32[param + defs.Sym.kind]
				if t0 ~= defs.SYMK_FUNC then
					goto .bad
				end
			end
			a0 = mem32[param + defs.Sym.node_id]
			if a0 == 0 then
				goto .bad
			end
			invoke parser.node_ptr
			line = mem32[result + defs.AstNode.line]
			t0 = mem32[param + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				owner = mem32[result + defs.AstNode.d]
				// Imported bodies may have been discarded during interface parsing.
				t0 = mem32[result + defs.AstNode.flags]
				t0 &= defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM
				if t0 ~= 0 then
					goto .bad
				end
			elseif t0 == defs.SYMK_FUNC then
				t0 = mem32[result + defs.AstNode.c]
				if t0 == 0 then
					goto .bad
				end
			else
				goto .bad
			end
			t0 = mem32[result + defs.AstNode.flags]
			t1 = defs.NFLG_EXPORT
			t0 &= t1
			if t0 == 0 then
				if name == 0 then
					goto .bad
				end
				addr.near @a0, .private
				goto .diagnose
			end
			t0 = mem32[param + defs.Sym.type_id]
			if t0 ~= defs.TY_ID_I64 then
				goto .bad
			end
			t0 = mem32[param + defs.Sym.ret2_type_id]
			if t0 ~= 0 then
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
			if name == 0 then
				addr.near @name, .main
			end
			invoke graph._clear
			addr.near @a0, .expected
			invoke sys.out_cstr
			a0 := name
			invoke sys.out_cstr
			addr.near @a0, .signature
			invoke sys.out_cstr
			goto .report_error
		.diagnose:
			invoke graph._clear
			invoke sys.out_cstr
			a0 := name
			invoke sys.out_cstr
		.report_error:
			// Cloned aliases share the original declaration and its module slot.
			param = mem64[state + defs.State.src_path]
			if owner ~= 0 then
				a0 := owner
				invoke sema.sym_ptr
				owner = mem32[result + defs.Sym.slot]
				index = mem64[state + defs.State.mod_cache_cnt]
				t0 = mem64[state + defs.State.mod_cache]
				while index ~= 0 do
					t1 = mem64[t0 + defs.ModCacheEntry.mod_sym]
					if t1 == owner then
						t1 = mem64[t0 + defs.ModCacheEntry.path_ptr]
						mem64[state + defs.State.src_path] = t1
						break
					end
					t0 += defs.ModCacheEntry.SIZE
					index -= 1
				end
			end
			invoke graph._take
			a1 := result
			a0 := line
			invoke sys.diag_err
			mem64[state + defs.State.src_path] = param
			result = 0
		.done:
		end
		ret
	end
.main: byte "main", 0
.missing: byte "no root export named ", 0
.private: byte "private entry function ", 0
.expected: byte "expected export function ", 0
.signature: byte "(argc: u64, argv: **const u8, envp: **const u8): i64", 0

contract _reserve_output
	inputs state, abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
_reserve_output:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, temp @ abi.s0
		frame save abi.lr, abi.s0, align 16
			t0 = mem64[state + defs.State.graph]
			a1 = mem64[t0 + defs.Graph.temp_suffix]
			invoke graph._join
			temp := result
			a0 := temp
			invoke osfs.open_excl_temp
			if result >=s 0 then
				a0 := result
				invoke osfs.close
				if result == 0 then
					result := temp
					goto .done
				end
				a0 := temp
				invoke sys.unlink_file
			end
			result = 0
		.done:
		end
		ret
	end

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
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tool: u8[512], report: ptr, symbols: ptr), align 16
			build = mem64[state + defs.State.graph]
			dest = mem64[build + defs.Graph.binary]
			root = mem64[build + defs.Graph.host_path]
			invoke graph._clear
			addr.near @a0, .source
			invoke sys.out_cstr
			a0 = mem64[build + defs.Graph.entry_name]
			invoke sys.out_cstr
			addr.near @a0, .startup
			invoke sys.out_cstr
			a0 = mem64[build + defs.Graph.entry_name]
			invoke sys.out_cstr
			addr.near @a0, .sections
			invoke sys.out_cstr
			a0 := root
			a1 = mem64[state + defs.State.out_buf]
			a2 = mem64[state + defs.State.out_len]
			invoke graph._publish
			if result == 0 then
				goto .bad
			end
			a0 := dest
			invoke _reserve_output
			temp := result
			if temp == 0 then
				goto .bad
			end
			t0 = 0
			mem64[stack + frame.symbols] = t0
			a0 = mem64[build + defs.Graph.report]
			mem64[stack + frame.report] = a0
			if a0 ~= 0 then
				invoke _reserve_output
				mem64[stack + frame.report] = result
				if result == 0 then
					goto .cleanup
				end
			end
			a0 = mem64[build + defs.Graph.symbols]
			if a0 ~= 0 then
				invoke _reserve_output
				mem64[stack + frame.symbols] = result
				if result == 0 then
					goto .cleanup
				end
			end
			// Seven fixed arguments, four optional pairs, two switches, terminator.
			a0 = mem64[state + defs.State.inc_len]
			a0 <<= 4
			a0 += 18 * 8
			invoke sys.alloc
			args := result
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
			a1 := args
			a1 += 56
			a0 = mem64[state + defs.State.inc_dirs]
			a2 = mem64[state + defs.State.inc_len]
			while a2 ~= 0 do
				addr.near @t0, .include
				mem64[a1] = t0
				t0 = mem64[a0]
				mem64[a1 + 8] = t0
				a0 += 8
				a1 += 16
				a2 -= 1
			end
			t0 = mem64[build + defs.Graph.optimization]
			if t0 ~= 0 then
				mem64[a1 + 8] = t0
				addr.near @t0, .opt
				mem64[a1] = t0
				a1 += 16
			end
			t0 = mem64[stack + frame.symbols]
			if t0 ~= 0 then
				mem64[a1 + 8] = t0
				addr.near @t0, .symbols
				mem64[a1] = t0
				a1 += 16
			end
			t0 = mem64[state + defs.State.std_dir]
			if t0 ~= 0 then
				mem64[a1 + 8] = t0
				addr.near @t0, .std
				mem64[a1] = t0
				a1 += 16
			end
			t0 = mem64[stack + frame.report]
			if t0 ~= 0 then
				mem64[a1 + 8] = t0
				addr.near @t0, .report
				mem64[a1] = t0
				a1 += 16
			end
			addr.near @t0, .no_cache
			mem64[a1] = t0
			a1 += 8
			t0 = mem64[build + defs.Graph.prune]
			if t0 ~= 0 then
				addr.near @t0, .prune
			end
			mem64[a1] = t0
			t0 = 0
			mem64[a1 + 8] = t0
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
			a0 = mem64[stack + frame.report]
			if a0 ~= 0 then
				a1 = mem64[build + defs.Graph.report]
				invoke osfs.rename
				if result ~= 0 then
					goto .cleanup
				end
				mem64[stack + frame.report] = result
			end
			a0 = mem64[stack + frame.symbols]
			if a0 ~= 0 then
				a1 = mem64[build + defs.Graph.symbols]
				invoke osfs.rename
				if result ~= 0 then
					goto .cleanup
				end
				mem64[stack + frame.symbols] = result
			end
			a0 := temp
			a1 := dest
			invoke osfs.rename
			if result == 0 then
				result = 1
				goto .done
			end
		.cleanup:
			a0 = mem64[stack + frame.symbols]
			if a0 ~= 0 then
				invoke sys.unlink_file
			end
			a0 = mem64[stack + frame.report]
			if a0 ~= 0 then
				invoke sys.unlink_file
			end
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
.build: byte "build", 0
.target: byte "-t", 0
.output: byte "-o", 0
.prune: byte "--prune", 0
.no_cache: byte "--no-cache", 0
.report: byte "--link-report", 0
.include: byte "-I", 0
.opt: byte "--opt", 0
.symbols: byte "-g", 0
.std: byte "-S", 0
.failure: byte "hydro: could not assemble or publish host executable\n", 0
.source:
	byte "import \"std/host_exe.asm\" as host\nimport \"main.asm\" as app\n"
	byte "org host.ORG_BASE\nlink app.", 0
.startup:
	byte " as image\n"
	byte "emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)\n"
	byte "emit host.start_main(entry_fn=app.", 0
.sections:
	byte ")\nemit image.text\nemit image.rodata\n"
	byte "text_end:\nalign host.PAGE_SIZE\ndata_start:\nemit image.data\ndata_end:\nemit image.bss\nmem_end:\nemit host.footer\n", 0
