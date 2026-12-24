import "std/os/fs.asm" as osfs

// Rebuild the resolver slice for one cached module, in discovery order.
contract _collect
	inputs state, abi.arg0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_collect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let edge @ abi.s0, child @ abi.s1, build @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			build = mem64[state + defs.State.graph]
			edge = mem64[a0 + graph.Unit.inputs]
			while edge ~= 0 do
				child = mem64[edge + graph.Edge.child]
				t0 = mem64[child + graph.Unit.generation]
				t1 = mem64[build + defs.Graph.generation]
				if t0 ~= t1 then
					mem64[child + graph.Unit.generation] = t1
					t0 = mem64[state + defs.State.mod_cache_cnt]
					t1 := t0
					t1 += 1
					mem64[state + defs.State.mod_cache_cnt] = t1
					t0 <<= 6
					a0 = mem64[state + defs.State.mod_cache]
					a0 += t0
					a1 = mem64[child + graph.Unit.entry]
					a2 = defs.ModCacheEntry.SIZE
					invoke interop.copy_bytes
					a0 := child
					invoke _collect
				end
				edge = mem64[edge + graph.Edge.next]
			end
		end
		ret
	end

if_abi sysv_x64
	contract refresh
		inputs state, abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract refresh
		inputs state, abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, flags
		stack_net 0
	end
end
align 4
refresh:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, length @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let item @ abi.s0, build @ abi.s1, data @ abi.s2, size @ abi.s3, cursor @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path: ptr, entries: ptr, count: u64, digest: u8[32]), align 16
			item := a0
			cursor := a1
			build = mem64[state + defs.State.graph]
			a0 = mem64[item + graph.Unit.output]
			a1 = 0
			invoke osfs.mmap_file_ro
			if result <=s 0 then
				goto .bad
			end
			data := result
			size := length
			// Verify the same snapshot whose code prefix will be published.
			invoke graph._clear
			a0 := data
			a1 := size
			invoke sys.out_bytes
			a0 := data
			a1 := size
			invoke osfs.unmap_file_ro
			if result ~= 0 then
				goto .bad
			end
			data = mem64[state + defs.State.out_buf]
			a0 := data
			a1 := size
			addr_stack @a2, frame.digest
			invoke graph._hash
			addr_stack @a0, frame.digest
			a1 = 32
			a2 := cursor
			a3 = 32
			invoke sys.streq_slice
			if result == 0 then
				goto .bad
			end
			addr.near @a0, codegen.s_prov_hdr
			invoke sys.strlen
			cursor := size
			if cursor <u result then
				goto .bad
			end
			cursor -= result
			mem64[stack + frame.count] = result
			while cursor ~= 0 do
				t0 = mem8[data + cursor]
				if t0 == '/' then
					a0 := data
					a0 += cursor
					a1 = mem64[stack + frame.count]
					addr.near @a2, codegen.s_prov_hdr
					a3 := a1
					invoke sys.streq_slice
					if result ~= 0 then
						break
					end
				end
				cursor -= 1
			end
			if cursor == 0 then
				goto .bad
			end
			mem64[state + defs.State.out_len] = cursor
			t0 = mem64[item + graph.Unit.entry]
			if t0 == 0 then
				a0 = mem64[state + defs.State.root_node]
				invoke emit_post.emit_provenance
			else
				mem64[build + defs.Graph.refresh] = t0
				t0 = mem64[state + defs.State.src_path]
				mem64[stack + frame.path] = t0
				t0 = mem64[state + defs.State.mod_cache]
				mem64[stack + frame.entries] = t0
				t0 = mem64[state + defs.State.mod_cache_cnt]
				mem64[stack + frame.count] = t0
				t1 = mem64[build + defs.Graph.closure]
				if t1 == 0 then
					a0 := t0
					a0 <<= 6
					invoke sys.alloc
					t1 := result
					mem64[build + defs.Graph.closure] = t1
				end
				mem64[state + defs.State.mod_cache] = t1
				t0 = 0
				mem64[state + defs.State.mod_cache_cnt] = t0
				t0 = mem64[build + defs.Graph.generation]
				t0 += 1
				mem64[build + defs.Graph.generation] = t0
				t0 = mem64[item + graph.Unit.path]
				mem64[state + defs.State.src_path] = t0
				a0 := item
				invoke _collect
				a0 = 0
				invoke emit_post.emit_provenance
				t0 = mem64[stack + frame.path]
				mem64[state + defs.State.src_path] = t0
				t0 = mem64[stack + frame.entries]
				mem64[state + defs.State.mod_cache] = t0
				t0 = mem64[stack + frame.count]
				mem64[state + defs.State.mod_cache_cnt] = t0
			end
			a0 = mem64[item + graph.Unit.output]
			a1 = mem64[state + defs.State.out_buf]
			a2 = mem64[state + defs.State.out_len]
			invoke graph._publish
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end
