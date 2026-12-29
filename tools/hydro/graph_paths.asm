// Compare existing files by identity and new destinations by parent identity
// plus basename. Absolute paths, hard links and aliased directories all agree.
import "std/os/fs.asm" as osfs

struct Binding, layout=c
	device: u64
	inode: u64
	name: ptr
	next: ptr
end

contract _bind
	inputs state, abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_bind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, second @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let table @ abi.s0, path @ abi.s1, name @ abi.s2, key @ abi.s3, cursor @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(writing: u64), align 16
			table := a0
			path := a1
			mem64[stack + frame.writing] = a2
			if path == 0 then
				goto .ok
			end
			a0 = Binding.SIZE
			invoke sys.alloc
			key := result
			addr.near @name, .empty
			a0 := path
			invoke sys._file_identity
			t0 = -2
			if result == t0 then
				a0 := path
				invoke sys.strlen
				name := path
				name += result
				while name >u path do
					t0 = mem8[name - 1]
					if t0 == '/' then
						break
					end
					name -= 1
				end
				t0 = mem8[name]
				if t0 == 0 then
					goto .bad
				end
				if name == path then
					addr.near @a0, .dot
				else
					cursor := name
					cursor -= path
					a0 := cursor
					a0 += 1
					invoke sys.alloc
					a0 := result
					a1 := path
					a2 := cursor
					cursor := a0
					invoke interop.copy_bytes
					t0 = 0
					mem8[result] = t0
					a0 := cursor
				end
				invoke sys._file_identity
			end
			if result <s 0 then
				goto .bad
			end
			mem64[key + Binding.device] = result
			mem64[key + Binding.inode] = second
			mem64[key + Binding.name] = name
			t0 = mem64[stack + frame.writing]
			if t0 ~= 0 then
				t0 = mem8[name]
				if t0 == 0 then
					a0 := path
					invoke osfs.is_dir
					if result ~= 0 then
						goto .bad
					end
				end
			end
			a0 := name
			invoke sys.strlen
			a1 := result
			a0 := name
			invoke interop.hash_asm_slice
			t0 = mem64[key + Binding.inode]
			result ^= t0
			t0 = mem64[table]
			result &= t0
			result <<= 3
			table += result
			table += 8
			cursor = mem64[table]
			while cursor ~= 0 do
				t0 = mem64[cursor + Binding.inode]
				t1 = mem64[key + Binding.inode]
				if t0 == t1 then
					t0 = mem64[cursor + Binding.device]
					t1 = mem64[key + Binding.device]
					if t0 == t1 then
						a0 = mem64[cursor + Binding.name]
						a1 := name
						invoke main.cstr_eq
						if result ~= 0 then
							t0 = mem64[stack + frame.writing]
							if t0 ~= 0 then
								goto .bad
							end
							goto .ok
						end
					end
				end
				cursor = mem64[cursor + Binding.next]
			end
			t0 = mem64[table]
			mem64[key + Binding.next] = t0
			mem64[table] = key
		.ok:
			result = 1
			goto .done
		.bad:
			a0 = 2
			addr.near @a1, .error
			invoke sys.write_cstr
			a0 = 2
			a1 := path
			invoke sys.write_cstr
			a0 = 2
			addr.near @a1, .newline
			invoke sys.write_cstr
			result = 0
		.done:
		end
		ret
	end
.empty: byte 0
.dot: byte ".", 0
.error: byte "hydro: graph path collision or inaccessible path: ", 0
.newline: byte 10, 0

contract validate
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let table @ abi.s0, item @ abi.s1, build @ abi.s2, left @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			build = mem64[state + defs.State.graph]
			left = mem64[state + defs.State.mod_cache_cnt]
			left += 1
			table = 8
			while table <u left do
				table <<= 1
			end
			table <<= 2
			a0 := table
			a0 += 1
			a0 <<= 3
			invoke sys.alloc
			table -= 1
			mem64[result] = table
			table := result
			item = mem64[state + defs.State.pkg_manifests]
			while item ~= 0 do
				a0 := table
				a1 = mem64[item + interop_pkg.PkgManifest.path_ptr]
				a2 = 0
				invoke _bind
				if result == 0 then
					goto .done
				end
				item = mem64[item + interop_pkg.PkgManifest.next]
			end
			item = mem64[build + defs.Graph.nodes]
			while left ~= 0 do
				a0 := table
				a1 = mem64[item + graph.Unit.path]
				a2 = 0
				invoke _bind
				if result == 0 then
					goto .done
				end
				item += graph.Unit.SIZE
				left -= 1
			end
			left = mem64[state + defs.State.mod_cache_cnt]
			left += 1
			item = mem64[build + defs.Graph.nodes]
			while left ~= 0 do
				a1 = mem64[item + graph.Unit.output]
				if a1 ~= 0 then
					a0 := table
					a2 = 1
					invoke _bind
					if result == 0 then
						goto .done
					end
					a0 = mem64[item + graph.Unit.output]
					addr.near @a1, .key
					invoke graph._join
					mem64[item + graph.Unit.stamp] = result
					a1 := result
					a0 := table
					a2 = 1
					invoke _bind
					if result == 0 then
						goto .done
					end
				end
				item += graph.Unit.SIZE
				left -= 1
			end
			a0 := table
			a1 = mem64[state + defs.State.plan_path]
			a2 = 1
			invoke _bind
			if result == 0 then
				goto .done
			end
			t0 = mem64[build + defs.Graph.executable]
			if t0 ~= 0 then
				a0 := table
				a1 = mem64[build + defs.Graph.binary]
				a2 = 1
				invoke _bind
				if result == 0 then
					goto .done
				end
				a0 := table
				a1 = mem64[build + defs.Graph.report]
				a2 = 1
				invoke _bind
				if result == 0 then
					goto .done
				end
				a0 := table
				a1 = mem64[build + defs.Graph.symbols]
				a2 = 1
				invoke _bind
				if result == 0 then
					goto .done
				end
				a0 = mem64[build + defs.Graph.directory]
				addr.near @a1, .host
				invoke graph._join
				mem64[build + defs.Graph.host_path] = result
				a1 := result
				a0 := table
				a2 = 1
				invoke _bind
			end
		.done:
		end
		ret
	end
.key: byte ".key", 0
.host: byte "host.asm", 0
