// Graph nodes have the same indices as the resolver cache, plus one for the root.
import "std/os/fs.asm" as osfs
import "std/crypto/blake3.hydro" as blake3
emit osfs.text

struct Edge, layout=c
	owner: u64
	child: u64
	next: ptr
end
struct Unit, layout=c
	path: ptr
	name: ptr
	output: ptr
	stamp: ptr
	inputs: ptr
	digest: ptr
	kind: u64
	status: u64
	cursor: ptr
	entry: ptr
	generation: u64
	key: u8[32]
	code_key: u8[32]
	surface: u8[32]
end

contract _clear
	inputs state
	clobbers abi.t0, flags
	stack_net 0
end
align 4
_clear:
	do
		let n @ abi.t0
		n = 0
		mem64[state + defs.State.out_len] = n
		ret
	end

contract _take
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_take:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, path @ abi.s0
		frame save abi.lr, abi.s0, align 16
			a0 = 0
			invoke sys.out_ch
			a0 = mem64[state + defs.State.out_len]
			invoke sys.alloc
			path := result
			a0 := path
			a1 = mem64[state + defs.State.out_buf]
			a2 = mem64[state + defs.State.out_len]
			invoke interop.copy_bytes
			invoke _clear
			result := path
		end
		ret
	end

contract _join
	inputs state, abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_join:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, suffix @ abi.s0
		frame save abi.lr, abi.s0, align 16
			suffix := a1
			invoke _clear
			invoke sys.out_cstr
			a0 := suffix
			invoke sys.out_cstr
			invoke _take
		end
		ret
	end

contract _absolute
	inputs state, abi.arg0
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_absolute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, path @ abi.s0
		frame save abi.lr, abi.s0, align 16
			path := a0
			t0 = mem8[path]
			if t0 ~= '/' then
				t0 = mem64[state + defs.State.graph]
				a0 = mem64[t0 + defs.Graph.cwd]
				a1 := path
				invoke _join
				path := result
			else
				a1 := path
				addr.near @a0, .empty
				invoke _join
				path := result
			end
			a0 := path
			a1 := path
			invoke interop.normalize_path
			result := path
		end
		ret
	end
.empty: byte 0

// Both paths are normalized and absolute. The directory ends in '/'.
contract _relative
	inputs state, abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_relative:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, n @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, dir @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			path := a0
			dir := a1
			n = 0
			while dir ~= 0 do
				t0 = mem8[dir + n]
				t1 = mem8[path + n]
				if t0 == 0 then
					break
				end
				if t0 ~= t1 then
					break
				end
				n += 1
				if t0 == '/' then
					path += n
					dir += n
					n = 0
				end
			end
			invoke _clear
			while dir ~= 0 do
				t0 = mem8[dir]
				if t0 == 0 then
					break
				end
				if t0 == '/' then
					addr.near @a0, .up
					invoke sys.out_cstr
				end
				dir += 1
			end
			a0 := path
			invoke sys.out_cstr
			invoke _take
		end
		ret
	end
.up: byte "../", 0

contract _out_path_hash
	inputs state, abi.arg0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_out_path_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, path @ abi.s0
		frame save abi.lr, abi.s0, locals(digest: u8[32]), align 16
			path := a0
			invoke sys.strlen
			a1 := result
			a0 := path
			addr_stack @a2, frame.digest
			invoke _hash
			addr_stack @a0, frame.digest
			a1 = 32
			invoke main.out_hex_bytes
		end
		ret
	end

contract configure
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
configure:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let build @ abi.s0, dir @ abi.s1, path @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			build = mem64[state + defs.State.graph]
			t0 = mem64[state + defs.State.dep_path]
			t1 = mem64[state + defs.State.dep_target]
			t0 |= t1
			if t0 ~= 0 then
				goto .bad
			end
			a0 = mem64[state + defs.State.src_path]
			addr.near @a1, .dash
			invoke main.cstr_eq
			if result ~= 0 then
				goto .bad
			end
			dir = mem64[build + defs.Graph.directory]
			path = mem64[state + defs.State.out_path]
			t0 = mem64[build + defs.Graph.executable]
			if t0 ~= 0 then
				if path == 0 then
					goto .bad
				end
				t0 = mem8[path]
				if t0 == 0 then
					goto .bad
				end
				a0 := path
				addr.near @a1, .dash
				invoke main.cstr_eq
				if result ~= 0 then
					goto .bad
				end
				t0 = mem64[state + defs.State.target_abi]
				if t0 ~= defs.ABI_SYSV_X64 then
					if t0 ~= defs.ABI_AAPCS64 then
						goto .bad
					end
				end
				mem64[build + defs.Graph.binary] = path
			else
				t0 = mem64[build + defs.Graph.enabled]
				if t0 == 0 then
					goto .bad
				end
				t0 = mem64[build + defs.Graph.prune]
				t1 = mem64[build + defs.Graph.report]
				t0 |= t1
				t0 |= path
				if t0 ~= 0 then
					goto .bad
				end
			end
			a0 = 4096
			invoke sys.alloc
			path := result
			a0 := path
			a1 = 4096
			invoke osfs.getcwd
			if result <=s 0 then
				goto .bad
			end
			a0 := path
			addr.near @a1, .slash
			invoke _join
			mem64[build + defs.Graph.cwd] = result
			a0 = mem64[state + defs.State.src_path]
			invoke _absolute
			path := result
			if dir == 0 then
				a0 := path
				a1 = mem64[build + defs.Graph.cwd]
				invoke _relative
				dir := result
				addr.near @a0, .tree
				invoke sys.out_cstr
				a0 = mem64[state + defs.State.target_abi]
				invoke main.abi_name_cstr
				a0 := result
				invoke sys.out_cstr
				a0 = '/'
				invoke sys.out_ch
				a0 := dir
				invoke _out_path_hash
				invoke _take
				dir := result
			end
			t0 = mem8[dir]
			if t0 == 0 then
				goto .bad
			end
			a0 := dir
			invoke sys.strlen
			a1 := result
			while a1 ~= 0 do
				t0 := dir
				t0 += a1
				t0 = mem8[t0 - 1]
				if t0 ~= '/' then
					break
				end
				a1 -= 1
			end
			a0 := dir
			invoke sys.out_bytes
			a0 = '/'
			invoke sys.out_ch
			invoke _take
			mem64[build + defs.Graph.directory] = result
			a0 := result
			addr.near @a1, .root
			invoke _join
			mem64[state + defs.State.out_path] = result
			a0 := path
			invoke sys.strlen
			t0 := path
			t0 += result
			while t0 >u path do
				t1 = mem8[t0 - 1]
				if t1 == '/' then
					break
				end
				t0 -= 1
			end
			t1 = 0
			mem8[t0] = t1
			mem64[build + defs.Graph.base] = path
			result = 1
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end
.slash: byte "/", 0
.root: byte "main.asm", 0
.tree: byte ".cache/hydro/", 0
.dash: byte "-", 0

contract _index
	inputs state, abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_index:
	do
		let result @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			invoke interop.lookup_mod_cache
			if result ~= 0 then
				t0 = mem64[state + defs.State.mod_cache]
				result -= t0
				result >>= 6
				result += 1
			end
		end
		ret
	end

// Only indices survive cache growth. Recording after successful resolution also
// captures semantic edges that disappear during inlining or import pruning.
contract record_import
	inputs state, abi.arg0, abi.arg1
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
record_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
		let build @ abi.s0, child @ abi.s1, owner @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			build = mem64[state + defs.State.graph]
			t0 = mem64[build + defs.Graph.nodes]
			if t0 ~= 0 then
				goto .done
			end
			invoke _index
			child := result
			owner = mem64[state + defs.State.import_depth]
			if owner ~= 0 then
				a0 = mem64[state + defs.State.src_path]
				invoke sys.strlen
				a1 := result
				a0 = mem64[state + defs.State.src_path]
				invoke _index
				owner := result
			end
			a0 = Edge.SIZE
			invoke sys.alloc
			mem64[result + Edge.owner] = owner
			mem64[result + Edge.child] = child
			t0 = mem64[build + defs.Graph.edges]
			mem64[result + Edge.next] = t0
			mem64[build + defs.Graph.edges] = result
		.done:
		end
		ret
	end

// Codegen uses only the current module's direct edges; the names were frozen
// before any worker started and so do not depend on worker discovery order.
contract emit_path
	inputs state, abi.arg0, abi.arg1
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
emit_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, edge @ abi.s1, child @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let line @ abi.arg2
			line = 0
			invoke interop.resolve_import_path
			path := result
			if path == 0 then
				goto .bad
			end
			t0 = mem64[state + defs.State.graph]
			t0 = mem64[t0 + defs.Graph.current]
			edge = mem64[t0 + Unit.cursor]
			if edge ~= 0 then
				child = mem64[edge + Edge.child]
				a0 := path
				a1 = mem64[child + Unit.path]
				invoke main.cstr_eq
				if result ~= 0 then
					goto .found
				end
			end
			t0 = mem64[state + defs.State.graph]
			t0 = mem64[t0 + defs.Graph.current]
			edge = mem64[t0 + Unit.inputs]
			while edge ~= 0 do
				child = mem64[edge + Edge.child]
				a0 := path
				a1 = mem64[child + Unit.path]
				invoke main.cstr_eq
				if result ~= 0 then
					goto .found
				end
				edge = mem64[edge + Edge.next]
			end
		.bad:
			a0 = 0
			addr.near @a1, .missing
			invoke sys.diag_err
			goto .done
		.found:
			t0 = mem64[state + defs.State.graph]
			t0 = mem64[t0 + defs.Graph.current]
			edge = mem64[edge + Edge.next]
			mem64[t0 + Unit.cursor] = edge
			a0 = mem64[child + Unit.name]
			invoke sys.out_cstr
		.done:
		end
		ret
	end
.missing: byte "graph import changed during compilation", 0

contract _lock_tree
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
_lock_tree:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
		let dir @ abi.s0, cursor @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			t0 = mem64[state + defs.State.graph]
			dir = mem64[t0 + defs.Graph.directory]
			cursor := dir
			cursor += 1
			t0 = mem8[cursor]
			while t0 ~= 0 do
				if t0 == '/' then
					t0 = 0
					mem8[cursor] = t0
					a0 := dir
					a1 = 493
					invoke osfs.mkdir
					t0 = '/'
					mem8[cursor] = t0
					if result ~= 0 then
						t0 = -17
						if result ~= t0 then
							goto .bad
						end
					end
				end
				cursor += 1
				t0 = mem8[cursor]
			end
			// Hold the directory lock through publication of the plan and executable.
			a0 := dir
			invoke osfs.open_ro
			if result <s 0 then
				goto .bad
			end
			a0 := result
			a1 = 2
			invoke osfs.flock
			if result ~= 0 then
				goto .bad
			end
			// Relative assembly imports must be based on the physical directory,
			// including when the caller reached it through a symlink.
			a0 = 4096
			invoke sys.alloc
			cursor := result
			a0 := dir
			invoke osfs.chdir
			if result ~= 0 then
				goto .bad
			end
			a0 := cursor
			a1 = 4096
			invoke osfs.getcwd
			dir := result
			t0 = mem64[state + defs.State.graph]
			a0 = mem64[t0 + defs.Graph.cwd]
			invoke osfs.chdir
			if result ~= 0 then
				goto .bad
			end
			if dir <=s 0 then
				goto .bad
			end
			a0 := cursor
			addr.near @a1, .slash
			invoke _join
			t0 = mem64[state + defs.State.graph]
			mem64[t0 + defs.Graph.output] = result
			result = 1
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end

.slash: byte "/", 0

contract _publish
	inputs state, abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
_publish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0
		let dest @ abi.s0, data @ abi.s1, length @ abi.s2, temp @ abi.s3, handle @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dest := a0
			data := a1
			length := a2
			// Construct the sibling name without borrowing the live output buffer.
			invoke sys.strlen
			temp := result
			t0 = mem64[state + defs.State.graph]
			handle = mem64[t0 + defs.Graph.temp_suffix]
			a0 := handle
			invoke sys.strlen
			a0 := result
			a0 += temp
			a0 += 1
			invoke sys.alloc
			a2 := temp
			temp := result
			a0 := temp
			a1 := dest
			invoke interop.copy_bytes
			t0 := result
			repeat
				a1 = mem8[handle]
				mem8[t0] = a1
				handle += 1
				t0 += 1
			until a1 == 0
			a0 := temp
			invoke osfs.open_excl_temp
			if result <s 0 then
				goto .bad
			end
			handle := result
			a0 := handle
			a1 := data
			a2 := length
			invoke sys.write_fd
			data := result
			a0 := handle
			invoke osfs.close
			if result ~= 0 then
				goto .cleanup
			end
			if data == 0 then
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
			result = 0
		.done:
		end
		ret
	end

contract _hash
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_hash:
	do
		frame save abi.lr, align 16
			let width @ abi.arg3
			width = 32
			invoke blake3.hash
		end
		ret
	end

contract _prepare
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end
align 4
_prepare:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1, build @ abi.s0, item @ abi.s1, entry @ abi.s2, left @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(digest: u8[32]), align 16
			build = mem64[state + defs.State.graph]
			invoke _clear
			addr.near @a0, .temp
			invoke sys.out_cstr
			invoke sys.getpid
			a0 := result
			invoke sys.out_u64
			invoke _take
			mem64[build + defs.Graph.temp_suffix] = result
			a0 = 4096
			invoke sys.alloc
			path := result
			a0 := path
			a1 = 4096
			invoke sys.readlink_exe
			if result == 0 then
				goto .bad
			end
			mem64[build + defs.Graph.compiler] = path
			a0 := path
			a1 := build
			a1 += defs.Graph.tool_digest
			invoke worker.hash_file
			if result == 0 then
				goto .bad
			end
			a0 := build
			a0 += defs.Graph.tool_digest
			a1 = 32
			invoke sys.out_bytes
			a0 = mem64[state + defs.State.target_abi]
			invoke sys.out_ch
			a0 = mem64[state + defs.State.reproducible]
			invoke sys.out_ch
			a0 = mem64[state + defs.State.std_dir]
			if a0 ~= 0 then
				invoke sys.out_json_cstr
			end
			a0 = 0
			invoke sys.out_ch
			// Canonical provenance selects the first matching include directory.
			left = mem64[state + defs.State.inc_len]
			entry = mem64[state + defs.State.inc_dirs]
			while left ~= 0 do
				a0 = mem64[entry]
				invoke sys.out_json_cstr
				entry += 8
				left -= 1
			end
			a0 = 0
			invoke sys.out_ch
			a0 = mem64[build + defs.Graph.optimization]
			if a0 ~= 0 then
				invoke sys.out_json_cstr
			end
			a0 = 0
			invoke sys.out_ch
			a0 = mem64[build + defs.Graph.symbols]
			if a0 ~= 0 then
				invoke sys.out_json_cstr
			end
			a0 = 0
			invoke sys.out_ch
			// Include transitive assembly contracts even when reached only by aliases.
			left = mem64[state + defs.State.mod_cache_cnt]
			entry = mem64[state + defs.State.mod_cache]
			while left ~= 0 do
				t0 = mem64[entry + defs.ModCacheEntry.kind]
				if t0 == defs.MOD_KIND_ASM then
					a0 = mem64[entry + defs.ModCacheEntry.path_ptr]
					invoke sys.out_json_cstr
					a0 = mem64[entry + defs.ModCacheEntry.hash_ptr]
					if a0 == 0 then
						// A portable shadow probe contributes clobbers but not provenance.
						a0 = mem64[entry + defs.ModCacheEntry.path_ptr]
						addr_stack @a1, frame.digest
						invoke worker.hash_file
						if result == 0 then
							goto .bad
						end
						addr_stack @a0, frame.digest
					end
					a1 = 32
					invoke sys.out_bytes
				end
				entry += defs.ModCacheEntry.SIZE
				left -= 1
			end
			a0 = mem64[state + defs.State.out_buf]
			a1 = mem64[state + defs.State.out_len]
			a2 := build
			a2 += defs.Graph.config
			invoke _hash
			invoke _clear
			left = mem64[state + defs.State.mod_cache_cnt]
			entry = mem64[state + defs.State.mod_cache]
			a0 := left
			a0 += 1
			t0 = Unit.SIZE
			a0 *= t0
			invoke sys.alloc
			item := result
			mem64[build + defs.Graph.nodes] = item
			t0 = mem64[state + defs.State.src_path]
			mem64[item + Unit.path] = t0
			t0 = mem64[state + defs.State.out_path]
			mem64[item + Unit.output] = t0
			t0 = defs.MOD_KIND_HYDRO
			mem64[item + Unit.kind] = t0
			a0 = 32
			invoke sys.alloc
			mem64[item + Unit.digest] = result
			a2 := result
			a0 = mem64[state + defs.State.src_ptr]
			a1 = mem64[state + defs.State.src_len]
			invoke _hash
			while left ~= 0 do
				item += Unit.SIZE
				mem64[item + Unit.entry] = entry
				t0 = mem64[entry + defs.ModCacheEntry.kind]
				mem64[item + Unit.kind] = t0
				t0 = mem64[entry + defs.ModCacheEntry.hash_ptr]
				mem64[item + Unit.digest] = t0
				a0 = mem64[entry + defs.ModCacheEntry.path_ptr]
				mem64[item + Unit.path] = a0
				invoke _absolute
				a0 := result
				t0 = mem64[item + Unit.kind]
				if t0 == defs.MOD_KIND_HYDRO then
					a1 = mem64[build + defs.Graph.base]
					invoke _relative
					a0 := result
					invoke _out_path_hash
					addr.near @a0, .extension
					invoke sys.out_cstr
					invoke _take
					mem64[item + Unit.name] = result
					a1 := result
					a0 = mem64[build + defs.Graph.directory]
					invoke _join
					mem64[item + Unit.output] = result
				else
					t0 = 1
					mem64[build + defs.Graph.has_assembly] = t0
					a1 = mem64[build + defs.Graph.output]
					invoke _relative
					mem64[item + Unit.name] = result
				end
				entry += defs.ModCacheEntry.SIZE
				left -= 1
			end
			entry = mem64[build + defs.Graph.edges]
			while entry ~= 0 do
				left = mem64[entry + Edge.next]
				t0 = Unit.SIZE
				t1 = mem64[build + defs.Graph.nodes]
				item = mem64[entry + Edge.owner]
				item *= t0
				item += t1
				path = mem64[entry + Edge.child]
				path *= t0
				path += t1
				mem64[entry + Edge.child] = path
				t0 = mem64[item + Unit.inputs]
				mem64[entry + Edge.next] = t0
				mem64[item + Unit.inputs] = entry
				entry := left
			end
			result = 1
			goto .done
		.bad:
			result = 0
		.done:
		end
		ret
	end
.temp: byte ".tmp-", 0
.extension: byte ".asm", 0

include once "graph_paths.asm" as paths
include once "graph_compile.asm" as worker
include once "graph_host.asm" as host_build

if_abi sysv_x64
	contract run
		inputs state
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract run
		inputs state
		outputs abi.ret0
		clobbers abi.volatile_gp, abi.syscall_clobbers, flags
		stack_net 0
	end
end
align 4
run:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0, build @ abi.s0
		frame save abi.lr, abi.s0, align 16
			build = mem64[state + defs.State.graph]
			t0 = mem64[build + defs.Graph.executable]
			if t0 ~= 0 then
				invoke host_build.validate
				if result == 0 then
					goto .bad
				end
			end
			// Parsing is complete. Workers initialize their own token buffers.
			a0 = mem64[state + defs.State.toks]
			a1 = mem64[state + defs.State.tok_cap]
			a1 <<= 6
			invoke sys.munmap_anon
			t0 = 0
			mem64[state + defs.State.toks] = t0
			mem64[state + defs.State.tok_cap] = t0
			mem64[state + defs.State.tok_cnt] = t0
			invoke _lock_tree
			if result == 0 then
				goto .bad
			end
			invoke _prepare
			if result == 0 then
				goto .bad
			end
			invoke paths.validate
			if result == 0 then
				goto .bad
			end
			a0 = mem64[build + defs.Graph.nodes]
			invoke worker.visit
			if result == 0 then
				goto .bad
			end
			t0 = mem64[build + defs.Graph.executable]
			if t0 ~= 0 then
				invoke host_build.assemble
				if result == 0 then
					goto .bad
				end
			end
			invoke worker.plan
			if result == 0 then
				goto .bad
			end
			a0 = 2
			addr.near @a1, .compiled
			invoke sys.write_cstr
			a0 = 2
			a1 = mem64[build + defs.Graph.compiled]
			invoke sys.write_u64_fd
			a0 = 2
			addr.near @a1, .reused
			invoke sys.write_cstr
			a0 = 2
			a1 = mem64[build + defs.Graph.reused]
			invoke sys.write_u64_fd
			a0 = 2
			addr.near @a1, .newline
			invoke sys.write_cstr
			result = 0
			goto .done
		.bad:
			a0 = 2
			addr.near @a1, .error
			invoke sys.write_cstr
			result = 1
		.done:
		end
		ret
	end
.compiled: byte "compiled ", 0
.reused: byte ", reused ", 0
.newline: byte 10, 0
.error: byte "hydro: graph build failed\n", 0
