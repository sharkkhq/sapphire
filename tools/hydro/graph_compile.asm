// Compile dependency-first. Workers inherit the immutable resolution map but
// use fresh frontend tables; the kernel releases their arenas at child exit.
import "std/enc/codec.hydro" as codec
import "std/os/fs.asm" as osfs

if_abi sysv_x64
	contract _frontend
		inputs state, abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract _frontend
		inputs state, abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, flags
		stack_net 0
	end
end
align 4
_frontend:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, length @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1, item @ abi.s0, old @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(saved: u8[defs.State.SIZE], digest: u8[32], req: u8[defs.HydroCompileReq.SIZE], res: u8[defs.HydroCompileRes.SIZE]), align 16
			item := a0
			addr_stack @old, frame.saved
			a0 := old
			a1 := state
			a2 = defs.State.SIZE
			invoke interop.copy_bytes
			t0 = defs.State.src_path
			t1 = 0
			while t0 <u defs.State.SIZE do
				mem64[state + t0] = t1
				t0 += 8
			end
			t0 = mem64[old + defs.State.graph]
			mem64[state + defs.State.graph] = t0
			// Resolver keys are (importer directory, spelling); inherited paths and
			// parsed manifests remain valid across the copy-on-write fork.
			t0 = mem64[old + defs.State.pkg_manifests]
			mem64[state + defs.State.pkg_manifests] = t0
			t0 = mem64[old + defs.State.imp_cache_ptr]
			mem64[state + defs.State.imp_cache_ptr] = t0
			t0 = mem64[old + defs.State.imp_cache_cap]
			mem64[state + defs.State.imp_cache_cap] = t0
			t0 = mem64[old + defs.State.imp_cache_cnt]
			mem64[state + defs.State.imp_cache_cnt] = t0
			t0 = mem64[old + defs.State.parent_depth]
			mem64[state + defs.State.parent_depth] = t0
			t0 = mem64[old + defs.State.std_dir]
			mem64[state + defs.State.std_dir] = t0
			t0 = mem64[old + defs.State.inc_dirs]
			mem64[state + defs.State.inc_dirs] = t0
			t0 = mem64[old + defs.State.inc_len]
			mem64[state + defs.State.inc_len] = t0
			t0 = mem64[old + defs.State.target_abi]
			mem64[state + defs.State.target_abi] = t0
			t0 = mem64[old + defs.State.reproducible]
			mem64[state + defs.State.reproducible] = t0
			t0 = defs.CMD_COMPILE
			mem64[state + defs.State.cmd_mode] = t0
			invoke sys.init_tables
			a0 = mem64[item + graph.Unit.path]
			mem64[state + defs.State.src_path] = a0
			invoke sys.read_file
			if result == 0 then
				goto .bad
			end
			mem64[state + defs.State.src_ptr] = result
			mem64[state + defs.State.src_len] = length
			a0 := result
			a1 := length
			addr_stack @a2, frame.digest
			invoke graph._hash
			addr_stack @a0, frame.digest
			a1 = 32
			a2 = mem64[item + graph.Unit.digest]
			let a3 @ abi.arg3
			a3 = 32
			invoke sys.streq_slice
			if result == 0 then
				goto .bad
			end
			addr_stack @a0, frame.req
			t0 = mem64[item + graph.Unit.path]
			mem64[a0 + defs.HydroCompileReq.src_path] = t0
			t0 = mem64[state + defs.State.src_ptr]
			mem64[a0 + defs.HydroCompileReq.src_ptr] = t0
			t0 = mem64[state + defs.State.src_len]
			mem64[a0 + defs.HydroCompileReq.src_len] = t0
			t0 = mem64[state + defs.State.target_abi]
			mem64[a0 + defs.HydroCompileReq.target_abi] = t0
			t0 = defs.CMD_COMPILE
			mem64[a0 + defs.HydroCompileReq.cmd_mode] = t0
			t0 = mem64[state + defs.State.reproducible]
			mem64[a0 + defs.HydroCompileReq.reproducible] = t0
			t0 = mem64[state + defs.State.std_dir]
			mem64[a0 + defs.HydroCompileReq.std_dir] = t0
			t0 = mem64[state + defs.State.inc_dirs]
			mem64[a0 + defs.HydroCompileReq.inc_dirs] = t0
			t0 = mem64[state + defs.State.inc_len]
			mem64[a0 + defs.HydroCompileReq.inc_len] = t0
			t0 = mem64[state + defs.State.parent_depth]
			mem64[a0 + defs.HydroCompileReq.parent_depth] = t0
			t0 = 0
			mem64[a0 + defs.HydroCompileReq.embedded_mode] = t0
			mem64[a0 + defs.HydroCompileReq.diag_suppressed] = t0
			t0 = 1
			mem64[a0 + defs.HydroCompileReq.stop_after_sema] = t0
			addr_stack @a1, frame.res
			invoke frontend.compile_module
			if result ~= 0 then
				goto .bad
			end
			result = 1
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end

if_abi sysv_x64
	contract _generate
		inputs state, abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract _generate
		inputs state, abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, flags
		stack_net 0
	end
end
align 4
_generate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, item @ abi.s0
		frame save abi.lr, abi.s0, align 16
			item := a0
			invoke graph._clear
			a0 = mem64[state + defs.State.root_node]
			invoke codegen.module
			a1 = mem64[state + defs.State.err_cnt]
			if a1 ~= 0 then
				result = 0
			elseif result ~= 0 then
				a0 = mem64[item + graph.Unit.output]
				a1 = mem64[state + defs.State.out_buf]
				a2 = mem64[state + defs.State.out_len]
				invoke graph._publish
			end
		end
		ret
	end

include once "graph_interface.asm" as surface_cache

struct Record, layout=c
	inputs_key: u8[32]
	code_key: u8[32]
	artifact: u8[32]
end
assert Record.SIZE == 96
assert graph.Unit.code_key - graph.Unit.key == Record.code_key

contract _key
	inputs state, abi.arg0, abi.arg1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, item @ abi.s0, edge @ abi.s1, child @ abi.s2, offset @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			item := a0
			offset := a1
			invoke graph._clear
			a0 = mem64[state + defs.State.graph]
			a0 += defs.Graph.config
			a1 = 32
			invoke sys.out_bytes
			a0 = mem64[item + graph.Unit.digest]
			a1 = 32
			invoke sys.out_bytes
			a0 = mem64[item + graph.Unit.path]
			invoke sys.out_json_cstr
			edge = mem64[item + graph.Unit.inputs]
			while edge ~= 0 do
				child = mem64[edge + graph.Edge.child]
				a0 = mem64[child + graph.Unit.name]
				invoke sys.out_json_cstr
				a0 := child
				a0 += offset
				a1 = 32
				invoke sys.out_bytes
				edge = mem64[edge + graph.Edge.next]
			end
			a0 = mem64[state + defs.State.out_buf]
			a1 = mem64[state + defs.State.out_len]
			a2 := item
			if offset == graph.Unit.key then
				a2 += graph.Unit.key
				invoke graph._hash
			else
				a2 += graph.Unit.code_key
				invoke graph._hash
				// Callers only see retained source and transitive interfaces.
				a0 = mem64[item + graph.Unit.entry]
				if a0 ~= 0 then
					a0 = mem64[state + defs.State.out_buf]
					a0 += 32
					a1 = mem64[item + graph.Unit.digest]
					a1 += defs.SourceDigest.interface_key
					a2 = 32
					invoke interop.copy_bytes
					a0 = mem64[state + defs.State.out_buf]
					a1 = mem64[state + defs.State.out_len]
					a2 := item
					a2 += graph.Unit.surface
					invoke graph._hash
				end
			end
			invoke graph._clear
		end
		ret
	end

contract _report
	inputs state, abi.arg0, abi.arg1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_report:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, item @ abi.s0
		frame save abi.lr, abi.s0, align 16
			item := a0
			a0 = 2
			invoke sys.write_cstr
			a0 = 2
			a1 = mem64[item + graph.Unit.path]
			invoke sys.write_cstr
			a0 = 2
			addr.near @a1, .newline
			invoke sys.write_cstr
		end
		ret
	end
.newline: byte 10, 0

// Never retain entire artifacts in the parent's arena across worker forks.
contract hash_file
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
hash_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, length @ abi.ret1
		let digest @ abi.s0, data @ abi.s1, size @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			digest := a1
			a1 = 0
			invoke osfs.mmap_file_ro
			if result >s 0 then
				data := result
				size := length
				a0 := data
				a1 := size
				a2 := digest
				invoke graph._hash
				a0 := data
				a1 := size
				invoke osfs.unmap_file_ro
				if result == 0 then
					result = 1
					goto .done
				end
			end
			result = 0
		.done:
		end
		ret
	end

if_abi sysv_x64
	contract visit
		inputs state, abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract visit
		inputs state, abi.arg0
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, flags
		stack_net 0
	end
end
align 4
visit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0
		let t0 @ abi.t0, item @ abi.s0, edge @ abi.s1, build @ abi.s2, stamp @ abi.s3, record @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(data: u8[Record.SIZE], saved: u8[Record.SIZE], refresh: u64), align 16
			item := a0
			build = mem64[state + defs.State.graph]
			t0 = mem64[item + graph.Unit.kind]
			if t0 == defs.MOD_KIND_ASM then
				goto .ok
			end
			t0 = mem64[item + graph.Unit.status]
			if t0 == 2 then
				goto .ok
			elseif t0 == 1 then
				goto .bad
			end
			t0 = 1
			mem64[item + graph.Unit.status] = t0
			edge = mem64[item + graph.Unit.inputs]
			while edge ~= 0 do
				a0 = mem64[edge + graph.Edge.child]
				invoke visit
				if result == 0 then
					goto .bad
				end
				edge = mem64[edge + graph.Edge.next]
			end
			a0 := item
			a1 = graph.Unit.key
			invoke _key
			t0 = mem64[build + defs.Graph.has_assembly]
			if t0 == 0 then
				a0 := item
				a1 = graph.Unit.surface
				invoke _key
			end
			stamp = mem64[item + graph.Unit.stamp]
			t0 = mem64[build + defs.Graph.bypass]
			if t0 ~= 0 then
				addr.near @a1, .bypass
				goto .miss
			end
			addr_stack @record, frame.saved
			a0 := stamp
			a1 := record
			a2 = Record.SIZE
			invoke osfs.read_file_buf
			if result ~= Record.SIZE then
				addr.near @a1, .absent
				goto .miss
			end
			a0 := record
			a1 = 32
			a2 := item
			a2 += graph.Unit.key
			a3 = 32
			invoke sys.streq_slice
			if result == 0 then
				t0 = mem64[build + defs.Graph.has_assembly]
				if t0 ~= 0 then
					goto .changed_inputs
				end
				a0 := record
				a0 += Record.code_key
				a1 = 32
				a2 := item
				a2 += graph.Unit.code_key
				a3 = 32
				invoke sys.streq_slice
				if result == 0 then
					goto .changed_inputs
				end
				a0 := item
				a1 := record
				a1 += Record.artifact
				invoke surface_cache.refresh
				if result == 0 then
					goto .changed_inputs
				end
				mem64[stack + frame.refresh] = result
				t0 = mem64[build + defs.Graph.explain]
				if t0 ~= 0 then
					a0 := item
					addr.near @a1, .refreshed
					invoke _report
				end
				goto .stamp
			end
			a0 = mem64[item + graph.Unit.output]
			addr_stack @a1, frame.data
			invoke hash_file
			if result ~= 0 then
				addr_stack @a0, frame.data
				a1 = 32
				a2 := record
				a2 += Record.artifact
				a3 = 32
				invoke sys.streq_slice
				if result ~= 0 then
					t0 = mem64[build + defs.Graph.explain]
					if t0 ~= 0 then
						a0 := item
						addr.near @a1, .hit
						invoke _report
					end
					goto .reuse
				end
			end
			addr.near @a1, .corrupt
			goto .miss
		.changed_inputs:
			addr.near @a1, .changed
		.miss:
			t0 = 0
			mem64[stack + frame.refresh] = t0
			t0 = mem64[build + defs.Graph.explain]
			if t0 ~= 0 then
				a0 := item
				invoke _report
			end
			mem64[build + defs.Graph.current] = item
			t0 = mem64[item + graph.Unit.inputs]
			mem64[item + graph.Unit.cursor] = t0
			t0 = mem64[build + defs.Graph.nodes]
			if item == t0 then
				a0 := item
				invoke _generate
				if result == 0 then
					goto .bad
				end
			else
				a0 = 0
				a1 = 0
				invoke sys.spawn_wait
				t0 = -2
				if result == t0 then
					a0 := item
					invoke _frontend
					if result ~= 0 then
						a0 := item
						invoke _generate
					end
					result ^= 1
					a0 := result
					invoke sys.exit
				end
				if result ~= 0 then
					goto .bad
				end
			end
		.stamp:
			addr_stack @a0, frame.data
			a1 := item
			a1 += graph.Unit.key
			a2 = Record.artifact
			invoke interop.copy_bytes
			t0 = mem64[stack + frame.refresh]
			if t0 ~= 0 then
				a2 := result
				a0 = mem64[state + defs.State.out_buf]
				a1 = mem64[state + defs.State.out_len]
				invoke graph._hash
			else
				a1 := result
				a0 = mem64[item + graph.Unit.output]
				invoke hash_file
				if result == 0 then
					goto .bad
				end
			end
			a0 := stamp
			addr_stack @a1, frame.data
			a2 = Record.SIZE
			invoke graph._publish
			if result == 0 then
				goto .bad
			end
			t0 = mem64[stack + frame.refresh]
			if t0 ~= 0 then
				goto .reuse
			end
			t0 = mem64[build + defs.Graph.compiled]
			t0 += 1
			mem64[build + defs.Graph.compiled] = t0
			goto .ok
		.reuse:
			t0 = mem64[build + defs.Graph.reused]
			t0 += 1
			mem64[build + defs.Graph.reused] = t0
		.ok:
			t0 = 2
			mem64[item + graph.Unit.status] = t0
			result = 1
			goto .done
		.bad:
			a0 := item
			addr.near @a1, .failed
			invoke _report
			result = 0
		.done:
		end
		ret
	end
.hit: byte "hit: ", 0
.refreshed: byte "refreshed provenance: ", 0
.bypass: byte "miss (cache bypassed): ", 0
.absent: byte "miss (no valid record): ", 0
.changed: byte "miss (inputs or configuration changed): ", 0
.corrupt: byte "miss (missing or altered output): ", 0
.failed: byte "hydro: while building ", 0

contract plan
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let item @ abi.s0, edge @ abi.s1, left @ abi.s2, dest @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			dest = mem64[state + defs.State.plan_path]
			if dest == 0 then
				result = 1
				goto .done
			end
			invoke graph._clear
			addr.near @a0, .head
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.target_abi]
			invoke main.abi_name_cstr
			a0 := result
			invoke sys.out_json_cstr
			addr.near @a0, .root
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.src_path]
			invoke sys.out_json_cstr
			addr.near @a0, .manifests
			invoke sys.out_cstr
			item = mem64[state + defs.State.pkg_manifests]
			left = 0
			while item ~= 0 do
				edge = mem64[item + interop_pkg.PkgManifest.path_ptr]
				if edge ~= 0 then
					if left ~= 0 then
						a0 = ','
						invoke sys.out_ch
					end
					a0 := edge
					invoke sys.out_json_cstr
					left = 1
				end
				item = mem64[item + interop_pkg.PkgManifest.next]
			end
			addr.near @a0, .units
			invoke sys.out_cstr
			t0 = mem64[state + defs.State.graph]
			item = mem64[t0 + defs.Graph.nodes]
			left = mem64[state + defs.State.mod_cache_cnt]
			left += 1
			while left ~= 0 do
				addr.near @a0, .source
				invoke sys.out_cstr
				a0 = mem64[item + graph.Unit.path]
				invoke sys.out_json_cstr
				t0 = mem64[item + graph.Unit.output]
				if t0 ~= 0 then
					addr.near @a0, .output
					invoke sys.out_cstr
					a0 = mem64[item + graph.Unit.output]
					invoke sys.out_json_cstr
					addr.near @a0, .imports
					invoke sys.out_cstr
					edge = mem64[item + graph.Unit.inputs]
					while edge ~= 0 do
						t0 = mem64[edge + graph.Edge.child]
						a0 = mem64[t0 + graph.Unit.path]
						invoke sys.out_json_cstr
						edge = mem64[edge + graph.Edge.next]
						if edge ~= 0 then
							a0 = ','
							invoke sys.out_ch
						end
					end
					a0 = ']'
					invoke sys.out_ch
				end
				a0 = '}'
				invoke sys.out_ch
				item += graph.Unit.SIZE
				left -= 1
				if left ~= 0 then
					a0 = ','
					invoke sys.out_ch
				end
			end
			addr.near @a0, .tail
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.out_buf]
			a1 = mem64[state + defs.State.out_len]
			invoke codec.utf8_validate
			if result ~= 0 then
				a0 := dest
				a1 = mem64[state + defs.State.out_buf]
				a2 = mem64[state + defs.State.out_len]
				invoke graph._publish
			end
		.done:
		end
		ret
	end
.head: byte "{\"version\":1,\"kind\":\"graph\",\"target\":", 0
.root: byte ",\"root\":", 0
.manifests: byte ",\"manifests\":[", 0
.units: byte "],\"modules\":[", 0
.source: byte "{\"source\":", 0
.output: byte ",\"output\":", 0
.imports: byte ",\"imports\":[", 0
.tail: byte "]}\n", 0
