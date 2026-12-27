// Content-addressed host build and proof evidence cache.
// Includes are explicit: the Ruby compiler has no ambient cache and does not include this unit.

include once "src/state.asm" as st

contract resolve_dir
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract status_cstr
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, flags
	stack_max 0
	stack_net 0
end
contract _copy
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end
contract _hash
	inputs abi.arg0, abi.arg1, abi.arg2
	clobbers abi.volatile_gp, flags
	stack_max 4096
	stack_net 0
end
contract _path
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _append_pid
	inputs abi.arg0, abi.arg1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _write_file_atomic
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _read
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _publish
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _key
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _eligible
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _dependency
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract try_load_image
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract store_image
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _artifact_hash
	inputs abi.arg0, abi.arg1, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _artifact_key
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract _routine_fragment
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract store_artifacts
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract proof_lookup
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract proof_store
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract hydro_lookup
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
contract hydro_store
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end

align 4
resolve_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = mem64[a0 + st.ST_CACHE_DIR]
			if t0 ~= 0 then
				r0 = t0
			else
				t0 = mem64[a0 + st.ST_PROJ_ROOT]
				if t0 ~= 0 then
					a0 = t0
					addr.near @a1, _dir_project
					invoke sys.path_join
				else
					addr.near @r0, _dir_default
				end
			end
		end
		ret
	end

align 4
status_cstr:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if a0 == st.CSTAT_HIT then
			addr.near @r0, _s_hit
		elseif a0 == st.CSTAT_MISS_ABSENT then
			addr.near @r0, _s_absent
		elseif a0 == st.CSTAT_MISS_INPUT then
			addr.near @r0, _s_input
		elseif a0 == st.CSTAT_MISS_TARGET then
			addr.near @r0, _s_target
		elseif a0 == st.CSTAT_MISS_CORRUPT then
			addr.near @r0, _s_corrupt
		elseif a0 == st.CSTAT_DISABLED then
			addr.near @r0, _s_disabled
		elseif a0 == st.CSTAT_PARTIAL_RELOC then
			addr.near @r0, _s_partial
		elseif a0 == st.CSTAT_FRAG_HIT then
			addr.near @r0, _s_frag
		else
			addr.near @r0, _s_none
		end
		ret
	end

align 4
_copy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		while a2 >=u 8 do
			t0 = mem64[a1]
			mem64[a0] = t0
			a0 += 8
			a1 += 8
			a2 -= 8
		end
		while a2 ~= 0 do
			t0 = mem8[a1]
			mem8[a0] = t0
			a0 += 1
			a1 += 1
			a2 -= 1
		end
		ret
	end

align 4
_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		frame save abi.lr, align 16
			a3 = 32
			invoke blake3.hash
		end
		ret
	end

align 4
// _path(dir, key32, extension) -> arena-owned path
_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dir @ abi.s0, key @ abi.s1, ext @ abi.s2, name @ abi.s3, i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dir = a0
			key = a1
			ext = a2
			a0 = state
			invoke resolve_dir
			a0 := r0
			a1 = dir
			invoke sys.path_join
			dir = r0
			a0 = 72
			invoke sys.alloc
			name = r0
			addr.near @a3, _hex
			i = 0
			while i <u 32 do
				t0 = mem8[key + i]
				t1 = t0
				t1 >>= 4
				t1 = mem8[a3 + t1]
				a0 = i
				a0 <<= 1
				mem8[name + a0] = t1
				t0 &= 15
				t0 = mem8[a3 + t0]
				a0 += 1
				mem8[name + a0] = t0
				i += 1
			end
			a0 = name
			a1 = 64
			a2 = 71
			a3 = ext
			invoke sys.buf_append_cstr
			a0 = dir
			a1 = name
			invoke sys.path_join
		end
		ret
	end

align 4
_append_pid:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, pos @ abi.s1, val @ abi.s2, ptr @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(digits: u8[32]), align 16
			path = a0
			pos = a1
			invoke sys.getpid
			val = r0
			addr_stack @ptr, frame.digits + 31
			t0 = 10
			repeat
				if_arch aarch64
					udiv @r0, @val, @t0
					msub @a2, @r0, @t0, @val
				elseif_arch x86
					mov rax, @val
					xor edx, edx
					div @t0
				end
				a2 += '0'
				ptr -= 1
				mem8[ptr] = a2
				val = r0
			until val == 0
			addr_stack @a3, frame.digits + 31
			while ptr <u a3 do
				a2 = mem8[ptr]
				mem8[path + pos] = a2
				ptr += 1
				pos += 1
			end
			a2 = 0
			mem8[path + pos] = a2
		end
		ret
	end

align 4
_write_file_atomic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, data @ abi.s1, length @ abi.s2, tmp @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(saved_pos: u64), align 16
			path = a0
			data = a1
			length = a2
			invoke sys.path_dirname
			a0 := r0
			invoke sys.mkdir_p
			if r0 ~= 0 then
				r0 = -1
				goto .wa_ret
			end
			a0 = path
			invoke sys.strlen
			a0 := r0
			a0 += 32
			invoke sys.alloc
			tmp = r0
			a0 = tmp
			a1 = 0
			a2 = -1
			a3 = path
			invoke sys.buf_append_cstr
			t0 := r0
			a0 = tmp
			a1 = t0
			a2 = -1
			addr.near @a3, _tmp_suffix
			invoke sys.buf_append_cstr
			mem64[stack + frame.saved_pos] = r0
			a0 = tmp
			a1 = mem64[stack + frame.saved_pos]
			invoke _append_pid
			a0 = tmp
			a1 = data
			a2 = length
			invoke sys.write_file
			if r0 ~= 0 then
				goto .wa_fail
			end
			a0 = tmp
			a1 = path
			invoke sys.rename_file
			if r0 == 0 then
				goto .wa_ret
			end
			.wa_fail:
			a0 = tmp
			invoke sys.unlink_file
			r0 = -1
			.wa_ret:
		end
		ret
	end

align 4
_read:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let path @ abi.s0, magic @ abi.s1, data @ abi.s2, length @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(digest: u8[32]), align 16
			path = a0
			magic = a1
			invoke sys.read_file
			if r0 == 0 then
				r1 = 0
				goto .rd_ret
			end
			data = r0
			length = r1
			if length <u 40 then
				goto .rd_corrupt
			end
			t0:32 = mem32[data]
			if t0:32 ~= magic:32 then
				goto .rd_corrupt
			end
			t0:32 = mem32[data + 4]
			if t0:32 ~= 1 then
				goto .rd_corrupt
			end
			a0 = data
			a0 += 40
			a1 = length
			a1 -= 40
			addr_stack @a2, frame.digest
			invoke _hash
			a0 = 0
			while a0 <u 32 do
				addr_stack @a1, frame.digest
				t0 = mem8[a1 + a0]
				a1 = data
				a1 += 8
				a1 = mem8[a1 + a0]
				if t0 ~= a1 then
					goto .rd_corrupt
				end
				a0 += 1
			end
			r0 = data
			r0 += 40
			r1 = length
			r1 -= 40
			goto .rd_ret
			.rd_corrupt:
			a0 = path
			invoke sys.unlink_file
			t0 = st.CSTAT_MISS_CORRUPT
			mem64[state + st.ST_CACHE_STATUS] = t0
			addr.near @t0, _s_corrupt
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			r0 = 0
			r1 = 0
			.rd_ret:
		end
		ret
	end

align 4
_publish:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, magic @ abi.s1, data @ abi.s2, length @ abi.s3, dest @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			path = a0
			magic = a1
			data = a2
			length = a3
			a0 = length
			a0 += 41
			invoke sys.alloc
			dest = r0
			mem32[dest] = magic:32
			t0 = 1
			mem32[dest + 4] = t0:32
			a0 = data
			a1 = length
			a2 = dest
			a2 += 8
			invoke _hash
			a0 = dest
			a0 += 40
			a1 = data
			a2 = length
			invoke _copy
			a0 = path
			a1 = dest
			a2 = length
			a2 += 40
			invoke _write_file_atomic
		end
		ret
	end

align 4
_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let path @ abi.s0, out @ abi.s1, data @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(config: u8[136], digest: u8[32]), align 16
			path = a0
			out = a1
			invoke sys.canon_path
			path = r0
			a0 = path
			invoke sys.read_file
			if r0 == 0 then
				goto .key_ret
			end
			data = r0
			a0 = data
			a1 := r1
			addr_stack @a2, frame.digest
			invoke _hash
			a0 = 0
			while a0 <u 136 do
				t0 = 0
				addr_stack @a1, frame.config
				mem8[a1 + a0] = t0
				a0 += 1
			end
			movi @t0, st.SAPPHIRE_VER_MAJOR | (st.SAPPHIRE_VER_MINOR << 16) | (st.SAPPHIRE_VER_PATCH << 32)
			mem64[stack + frame.config] = t0
			t0 = mem64[state + st.ST_ABI]
			mem64[stack + frame.config + 8] = t0
			t0 = mem64[state + st.ST_ARCH]
			mem64[stack + frame.config + 16] = t0
			t0 = mem64[state + st.ST_OUT_FMT]
			mem64[stack + frame.config + 24] = t0
			t0 = mem64[state + st.ST_OPT_LEVEL]
			mem64[stack + frame.config + 32] = t0
			t0 = mem64[state + st.ST_GC_ENABLED]
			mem64[stack + frame.config + 40] = t0
			t0 = mem64[state + st.ST_GPU]
			mem64[stack + frame.config + 48] = t0
			t0 = mem64[state + st.ST_EMIT_REG]
			if t0 <s 0 then
				t0 = 0
			end
			mem64[stack + frame.config + 56] = t0
			t0 = mem64[state + st.ST_HYDRO_LOWER_MODE]
			mem64[stack + frame.config + 64] = t0
			a0 = path
			invoke sys.strlen
			a1 = r0
			a0 = path
			a2 = out
			invoke _hash
			// Include the canonical path digest, then the configuration and root file digest.
			a0 = 0
			while a0 <u 32 do
				t0 = mem8[out + a0]
				addr_stack @a1, frame.config
				a1 += 72
				mem8[a1 + a0] = t0
				a0 += 1
			end
			a0 = 0
			while a0 <u 32 do
				addr_stack @a1, frame.digest
				t0 = mem8[a1 + a0]
				addr_stack @a1, frame.config
				a1 += 104
				mem8[a1 + a0] = t0
				a0 += 1
			end
			addr_stack @a0, frame.config
			a1 = 136
			a2 = out
			invoke _hash
			r0 = 1
			.key_ret:
		end
		ret
	end

align 4
_eligible:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_DISABLED
			if t0 ~= 0 then
				t0 = st.CSTAT_DISABLED
				mem64[state + st.ST_CACHE_STATUS] = t0
				addr.near @t0, _s_disabled
				mem64[state + st.ST_CACHE_MISS_REASON] = t0
				r0 = 0
				goto .elig_ret
			end
			t0 = mem8[a0]
			if t0 == '-' then
				t0 = mem8[a0 + 1]
				if t0 == 0 then
					goto .elig_miss
				end
			end
			t0 = mem64[state + st.ST_OUT_FMT]
			if t0 == st.FMT_EXE then
				goto .elig_miss
			end
			t0 = mem64[state + st.ST_LIST_PATH]
			t1 = mem64[state + st.ST_MAP_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_LINK_REPORT_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_DEFOGGER_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_DEP_PATH]
			t0 |= t1
			t1 = mem64[state + st.ST_CLI_DEF_LEN]
			t0 |= t1
			t1 = mem64[state + st.ST_INC_LEN]
			t0 |= t1
			t1 = mem64[state + st.ST_CLI_PIN_LEN]
			t0 |= t1
			t1 = mem64[state + st.ST_EMBED_SRC]
			t0 |= t1
			t1 = mem64[state + st.ST_EXE_IS_LIB]
			t0 |= t1
			if t0 ~= 0 then
				goto .elig_miss
			end
			r0 = 1
			goto .elig_ret
			.elig_miss:
			t0 = st.CSTAT_MISS_TARGET
			mem64[state + st.ST_CACHE_STATUS] = t0
			addr.near @t0, _s_target
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			r0 = 0
			.elig_ret:
		end
		ret
	end

align 4
_dependency:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let path @ abi.s0, out @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(mapping: u64, capacity: u64), align 16
			path = a0
			out = a1
			a1 = 1
			invoke sys.read_file_ex
			if r0 == 0 then
				goto .dep_ret
			end
			mem64[stack + frame.mapping] = r0
			mem64[stack + frame.capacity] = a3
			a0 := r0
			a1 := r1
			a2 = out
			invoke _hash
			a1 = mem64[stack + frame.capacity]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.mapping]
				invoke sys.munmap_anon
			end
			r0 = 1
			.dep_ret:
		end
		ret
	end

align 4
try_load_image:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, data @ abi.s1, end_p @ abi.s2, cur @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key: u8[32], digest: u8[32], image_len: u64, saved_byte: u64), align 16
			path = a0
			t0 = 0
			mem64[state + st.ST_CACHE_IMG_HIT] = t0
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_NO_IMG_CACHE
			if t0 ~= 0 then
				r0 = 0
				goto .load_ret
			end
			invoke _eligible
			if r0 == 0 then
				goto .load_ret
			end
			a0 = path
			addr_stack @a1, frame.key
			invoke _key
			if r0 == 0 then
				goto .load_input
			end
			addr.near @a0, _dir_img
			addr_stack @a1, frame.key
			addr.near @a2, _ext_img
			invoke _path
			a0 := r0
			movi @a1, 0x474d4953
			invoke _read
			if r0 == 0 then
				if r1 == 0 then
					t0 = mem64[state + st.ST_CACHE_STATUS]
					if t0 ~= st.CSTAT_MISS_CORRUPT then
						t0 = st.CSTAT_MISS_ABSENT
						mem64[state + st.ST_CACHE_STATUS] = t0
						addr.near @t0, _s_absent
						mem64[state + st.ST_CACHE_MISS_REASON] = t0
					end
				end
				goto .load_ret
			end
			data = r0
			if r1 <u 24 then
				goto .load_corrupt
			end
			end_p = data
			end_p += r1
			cur = data
			cur += 24
			count = mem64[data]
			t0 = mem64[data + 16]
			mem64[stack + frame.image_len] = t0
			while count ~= 0 do
				t1 = end_p
				t1 -= cur
				if t1 <u 8 then
					goto .load_corrupt
				end
				cur += 8
				t0 = mem64[cur - 8]
				if t0 == 0 then
					t1 = end_p
					t1 -= cur
					if t1 <u 8 then
						goto .load_corrupt
					end
					t0 = mem64[cur]
					cur += 8
					if t0 == 0 then
						goto .load_corrupt
					end
					t1 = end_p
					t1 -= cur
					if t0 >u t1 then
						goto .load_corrupt
					end
					a0 = cur
					cur += t0
					if cur >=u end_p then
						goto .load_corrupt
					end
					t0 = mem8[cur]
					if t0 ~= 0 then
						goto .load_corrupt
					end
					cur += 1
					invoke sys.file_exists
					if r0 ~= 0 then
						goto .load_target
					end
					count -= 1
					continue
				end
				t1 = end_p
				t1 -= cur
				if t0 >u t1 then
					goto .load_corrupt
				end
				cur += t0
				t1 = end_p
				t1 -= cur
				if t1 <u 32 then
					goto .load_corrupt
				end
				t1 = cur
				cur += 32
				a0 = cur
				a0 -= 32
				a0 -= t0
				t0 = mem8[t1]
				mem64[stack + frame.saved_byte] = t0
				t0 = 0
				mem8[t1] = t0
				// Hash dependency path as stored, not an arena or compiler pointer.
				addr_stack @a1, frame.digest
				invoke _dependency
				t1 := r0
				t0 = mem64[stack + frame.saved_byte]
				a0 = cur
				a0 -= 32
				mem8[a0] = t0
				if t1 == 0 then
					goto .load_input
				end
				a0 = 0
				while a0 <u 32 do
					addr_stack @a1, frame.digest
					t0 = mem8[a1 + a0]
					t1 = cur
					t1 -= 32
					t1 = mem8[t1 + a0]
					if t0 ~= t1 then
						goto .load_input
					end
					a0 += 1
				end
				count -= 1
			end
			t0 = end_p
			t0 -= cur
			t1 = mem64[stack + frame.image_len]
			if t0 ~= t1 then
				goto .load_corrupt
			end
			a0 = t1
			invoke sys.out_ensure
			a0 = mem64[state + st.ST_OUT_BUF]
			a1 = cur
			a2 = mem64[stack + frame.image_len]
			invoke _copy
			t0 = mem64[stack + frame.image_len]
			mem64[state + st.ST_OUT_LEN] = t0
			t0 = mem64[data + 8]
			mem64[state + st.ST_CACHE_REUSED_FNS] = t0
			t0 = 0
			mem64[state + st.ST_CACHE_REBUILT_FNS] = t0
			t0 = 1
			mem64[state + st.ST_CACHE_IMG_HIT] = t0
			t0 = st.CSTAT_HIT
			mem64[state + st.ST_CACHE_STATUS] = t0
			addr.near @t0, _s_hit
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			r0 = 1
			goto .load_ret
			.load_target:
			addr.near @a0, _dir_img
			addr_stack @a1, frame.key
			addr.near @a2, _ext_img
			invoke _path
			a0 := r0
			invoke sys.unlink_file
			t0 = st.CSTAT_MISS_TARGET
			mem64[state + st.ST_CACHE_STATUS] = t0
			addr.near @t0, _s_override
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			r0 = 0
			goto .load_ret
			.load_input:
			t0 = st.CSTAT_MISS_INPUT
			mem64[state + st.ST_CACHE_STATUS] = t0
			addr.near @t0, _s_input
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			r0 = 0
			goto .load_ret
			.load_corrupt:
			addr.near @a0, _dir_img
			addr_stack @a1, frame.key
			addr.near @a2, _ext_img
			invoke _path
			a0 := r0
			invoke sys.unlink_file
			t0 = st.CSTAT_MISS_CORRUPT
			mem64[state + st.ST_CACHE_STATUS] = t0
			addr.near @t0, _s_corrupt
			mem64[state + st.ST_CACHE_MISS_REASON] = t0
			r0 = 0
			.load_ret:
		end
		ret
	end

align 4
store_image:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let path @ abi.s0, data @ abi.s1, pos @ abi.s2, idx @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key: u8[32], digest: u8[32], capacity: u64, phase: u64, saved_path: u64, saved_len: u64, path_len: u64), align 16
			path = a0
			invoke _eligible
			if r0 == 0 then
				goto .store_ret
			end
			a0 = path
			addr_stack @a1, frame.key
			invoke _key
			if r0 == 0 then
				goto .store_ret
			end
			count = mem64[state + st.ST_MOD_LEN]
			t0 = mem64[state + st.ST_DEP_LEN]
			count += t0
			t0 = mem64[state + st.ST_INCBIN_LEN]
			count += t0
			count += 1
			a0 = mem64[state + st.ST_OUT_LEN]
			a0 += 24
			pos = count
			pos <<= 12
			a0 += pos
			mem64[stack + frame.capacity] = a0
			idx = 0
			t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			while idx <u t0 do
				t0 = mem64[state + st.ST_NEG_PROBES]
				a0 = mem64[t0 + idx * 8]
				invoke sys.strlen
				t0 = r0
				t0 += 17
				a0 = mem64[stack + frame.capacity]
				a0 += t0
				mem64[stack + frame.capacity] = a0
				idx += 1
				t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			end
			a0 = mem64[stack + frame.capacity]
			mem64[stack + frame.capacity] = a0
			invoke sys.alloc
			data = r0
			pos = 24
			idx = 0
			t0 = 0
			mem64[stack + frame.phase] = t0
			.store_mod:
			t0 = mem64[state + st.ST_MOD_LEN]
			if idx <u t0 then
				t0 = mem64[state + st.ST_MODS]
				a0 = idx
				movi @a1, st.MOD_SIZE
				a0 *= a1
				t0 += a0
				a0 = mem64[t0 + st.MOD_NORM]
				goto .store_dep
			end
			idx = 0
			t0 = 1
			mem64[stack + frame.phase] = t0
			.store_dep_list:
			t0 = mem64[state + st.ST_DEP_LEN]
			if idx <u t0 then
				t0 = mem64[state + st.ST_DEP_LIST]
				a0 = mem64[t0 + idx * 8]
				goto .store_dep
			end
			idx = 0
			t0 = 2
			mem64[stack + frame.phase] = t0
			.store_inc:
			t0 = mem64[state + st.ST_INCBIN_LEN]
			if idx <u t0 then
				t0 = mem64[state + st.ST_INCBINS]
				a0 = idx
				movi @a1, st.IB_SIZE
				a0 *= a1
				t0 += a0
				a0 = mem64[t0 + st.IB_PATH]
				goto .store_dep
			end
			t0 = 3
			mem64[stack + frame.phase] = t0
			a0 = path
			invoke sys.canon_path
			a0 := r0
			goto .store_root
			.store_dep:
			if a0 == 0 then
				goto .store_next
			end
			// The module list also contains the synthetic .hydro root; skip it.
			t0 = mem8[a0]
			if t0 == '<' then
				goto .store_next
			end
			.store_root:
			// Deduplicate modules, explicit dependencies and include binaries.
			mem64[stack + frame.saved_path] = a0
			invoke sys.strlen
			mem64[stack + frame.path_len] = r0
			t0 = 24
			while t0 <u pos do
				t1 = mem64[data + t0]
				mem64[stack + frame.saved_len] = t1
				a3 = mem64[stack + frame.path_len]
				if t1 == 0 then
					t0 += 8
					t1 = mem64[data + t0]
					t0 += 8
					t0 += t1
					continue
				end
				if t1 == a3 then
					a1 = data
					a1 += t0
					a1 += 8
					a0 = mem64[stack + frame.saved_path]
					a2 = 0
					while a2 <u t1 do
						a3 = mem8[a0 + a2]
						t1 = mem8[a1 + a2]
						if a3 ~= t1 then
							break
						end
						a2 += 1
					end
					t1 = mem64[stack + frame.saved_len]
					if a2 == t1 then
						goto .store_next
					end
				end
				t0 += 8
				a1 = data
				a1 += t0
				a1 = mem64[a1 - 8]
				t0 += a1
				t0 += 32
			end
			a0 = mem64[stack + frame.saved_path]
			invoke sys.strlen
			t0 = r0
			mem64[stack + frame.saved_len] = t0
			mem64[data + pos] = t0
			pos += 8
			a0 = data
			a0 += pos
			a1 = mem64[stack + frame.saved_path]
			a2 = t0
			invoke _copy
			t0 = mem64[stack + frame.saved_len]
			pos += t0
			a0 = mem64[stack + frame.saved_path]
			a1 = data
			a1 += pos
			invoke _dependency
			if r0 == 0 then
				r0 = 0
				goto .store_ret
			end
			pos += 32
			.store_next:
			t0 = mem64[stack + frame.phase]
			if t0 == 3 then
				goto .store_finish
			end
			idx += 1
			if t0 == 0 then
				goto .store_mod
			elseif t0 == 1 then
				goto .store_dep_list
			else
				goto .store_inc
			end
			.store_finish:
			count = 0
			idx = 24
			while idx <u pos do
				count += 1
				t0 = mem64[data + idx]
				idx += 8
				idx += t0
				idx += 32
			end
			idx = 0
			t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			while idx <u t0 do
				t0 = mem64[state + st.ST_NEG_PROBES]
				a0 = mem64[t0 + idx * 8]
				mem64[stack + frame.saved_path] = a0
				invoke sys.strlen
				if r0 == 0 then
					idx += 1
					t0 = mem64[state + st.ST_NEG_PROBE_LEN]
					continue
				end
				t0 = 0
				mem64[data + pos] = t0
				pos += 8
				mem64[stack + frame.saved_len] = r0
				mem64[data + pos] = r0
				pos += 8
				a0 = data
				a0 += pos
				a1 = mem64[stack + frame.saved_path]
				a2 = mem64[stack + frame.saved_len]
				invoke _copy
				t0 = mem64[stack + frame.saved_len]
				pos += t0
				t0 = 0
				mem8[data + pos] = t0
				pos += 1
				count += 1
				idx += 1
				t0 = mem64[state + st.ST_NEG_PROBE_LEN]
			end
			mem64[data] = count
			t0 = mem64[state + st.ST_CONTRACT_LEN]
			mem64[data + 8] = t0
			t0 = mem64[state + st.ST_OUT_LEN]
			mem64[data + 16] = t0
			a0 = data
			a0 += pos
			a1 = mem64[state + st.ST_OUT_BUF]
			a2 = t0
			invoke _copy
			t0 = mem64[state + st.ST_OUT_LEN]
			pos += t0
			addr.near @a0, _dir_img
			addr_stack @a1, frame.key
			addr.near @a2, _ext_img
			invoke _path
			a0 := r0
			movi @a1, 0x474d4953
			a2 = data
			a3 = pos
			invoke _publish
			.store_ret:
		end
		ret
	end

align 4
_artifact_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let kind @ abi.s0, out @ abi.s1, idx @ abi.s2, item @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(hash: u8[blake3.Blake3Ctx.SIZE]), align 16
			kind = a0
			out = a1
			addr_stack @a0, frame.hash
			invoke blake3.init
			if kind == 0 then
				idx = 0
				.ah_contract:
				t0 = mem64[state + st.ST_CONTRACT_LEN]
				if idx >=u t0 then
					goto .ah_done
				end
				a0 = idx
				movi @a1, st.CT_SIZE
				a0 *= a1
				item = mem64[state + st.ST_CONTRACTS]
				item += a0
				a0 = mem64[item + st.CT_NAME]
				if a0 ~= 0 then
					invoke sys.strlen
					t0 := r0
					addr_stack @a0, frame.hash
					a1 = mem64[item + st.CT_NAME]
					a2 = t0
					invoke blake3.update
				end
				addr_stack @a0, frame.hash
				a1 = item
				a1 += st.CT_IN_MASK
				a2 = 64
				invoke blake3.update
				idx += 1
				goto .ah_contract
			elseif kind == 1 then
				idx = 0
				.ah_dep:
				t0 = mem64[state + st.ST_MOD_LEN]
				if idx >=u t0 then
					goto .ah_done
				end
				a0 = idx
				movi @a1, st.MOD_SIZE
				a0 *= a1
				item = mem64[state + st.ST_MODS]
				item += a0
				a0 = mem64[item + st.MOD_NORM]
				if a0 ~= 0 then
					invoke sys.strlen
					t0 := r0
					addr_stack @a0, frame.hash
					a1 = mem64[item + st.MOD_NORM]
					a2 = t0
					invoke blake3.update
				end
				idx += 1
				goto .ah_dep
			elseif kind == 3 then
				idx = 0
				.ah_source:
				t0 = mem64[state + st.ST_MOD_LEN]
				if idx >=u t0 then
					goto .ah_done
				end
				a0 = idx
				movi @a1, st.MOD_SIZE
				a0 *= a1
				item = mem64[state + st.ST_MODS]
				item += a0
				a0 = mem64[item + st.MOD_NORM]
				if a0 ~= 0 then
					t0 = mem8[a0]
					if t0 ~= '<' then
						invoke sys.read_file
						if r0 ~= 0 then
							t0 := r0
							t1 := r1
							addr_stack @a0, frame.hash
							a1 = t0
							a2 = t1
							invoke blake3.update
						end
					end
				end
				idx += 1
				goto .ah_source
			else
				a0 = mem64[state + st.ST_OUT_BUF]
				a1 = mem64[state + st.ST_OUT_LEN]
				if a0 ~= 0 then
					addr_stack @a0, frame.hash
					a1 = mem64[state + st.ST_OUT_BUF]
					a2 = mem64[state + st.ST_OUT_LEN]
					invoke blake3.update
				end
			end
			.ah_done:
			addr_stack @a0, frame.hash
			a1 = out
			a2 = 32
			invoke blake3.finish
		end
		ret
	end

align 4
_artifact_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let key @ abi.s0, kind @ abi.s1, data @ abi.s2, length @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			path = a0
			key = a1
			kind = a2
			invoke sys.canon_path
			path = r0
			a0 := r0
			invoke sys.strlen
			length = r0
			a0 = length
			a0 += 73
			invoke sys.alloc
			data = r0
			a0 = data
			a1 = key
			a2 = 32
			invoke _copy
			mem64[data + 32] = kind
			a0 = data
			a0 += 40
			a1 = path
			a2 = length
			invoke _copy
			a0 = data
			a1 = length
			a1 += 40
			a2 = key
			invoke _hash
			r0 = 1
		end
		ret
	end

align 4
_routine_fragment:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let ct @ abi.s0, sym @ abi.s1, data @ abi.s2, start @ abi.s3, finish @ abi.s4, idx @ abi.arg3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key: u8[32], body: u8[32], record: u8[64], line: u64, endline: u64, length: u64), align 16
			movi @a1, st.CT_SIZE
			a0 *= a1
			ct = mem64[state + st.ST_CONTRACTS]
			ct += a0
			a0 = mem64[ct + st.CT_MOD]
			a1 = mem64[ct + st.CT_NAME]
			invoke core.find_ordinary_sym
			if r0 <s 0 then
				goto .rf_ret
			end
			a0 := r0
			invoke core.sym_ptr
			sym = r0
			t0 = mem64[sym + st.SM_ADDR_DEF]
			if t0 == 0 then
				goto .rf_ret
			end
			a0 = mem64[ct + st.CT_FILE]
			invoke sys.read_file
			if r0 == 0 then
				goto .rf_ret
			end
			data = r0
			mem64[stack + frame.length] = r1
			start = mem64[sym + st.SM_LINE]
			finish = -1
			idx = 0
			.rf_next:
			t0 = mem64[state + st.ST_SYM_LEN]
			if idx >=u t0 then
				goto .rf_ranges
			end
			a0 = idx
			invoke core.sym_ptr
			t0 = mem64[r0 + st.SM_KIND]
			if t0 == st.SYM_LABEL then
				t0 = mem64[r0 + st.SM_FILE]
				t1 = mem64[ct + st.CT_FILE]
				if t0 == t1 then
					t0 = mem64[r0 + st.SM_LINE]
					if t0 >u start then
						if t0 <u finish then
							finish = t0
						end
					end
				end
			end
			idx += 1
			goto .rf_next
			.rf_ranges:
			mem64[stack + frame.endline] = finish
			finish = mem64[stack + frame.length]
			t0 = 1
			mem64[stack + frame.line] = t0
			idx = 0
			.rf_scan:
			if idx >=u finish then
				goto .rf_hash
			end
			t0 = mem64[stack + frame.line]
			if t0 == start then
				start = idx
				goto .rf_end
			end
			t0 = mem8[data + idx]
			if t0 == 10 then
				t0 = mem64[stack + frame.line]
				t0 += 1
				mem64[stack + frame.line] = t0
			end
			idx += 1
			goto .rf_scan
			.rf_end:
			while idx <u finish do
				t0 = mem8[data + idx]
				if t0 == 10 then
					t0 = mem64[stack + frame.line]
					t0 += 1
					mem64[stack + frame.line] = t0
					t1 = mem64[stack + frame.endline]
					if t0 == t1 then
						finish = idx
						finish += 1
						break
					end
				end
				idx += 1
			end
			.rf_hash:
			if start >=u finish then
				goto .rf_ret
			end
			a0 = data
			a0 += start
			a1 = finish
			a1 -= start
			addr_stack @a2, frame.body
			invoke _hash
			a0 = mem64[ct + st.CT_NAME]
			invoke sys.strlen
			mem64[stack + frame.length] = r0
			a0 := r0
			a0 += 33
			invoke sys.alloc
			data = r0
			a0 = data
			a1 = mem64[ct + st.CT_NAME]
			a2 = mem64[stack + frame.length]
			invoke _copy
			a0 = data
			t0 = mem64[stack + frame.length]
			a0 += t0
			addr_stack @a1, frame.body
			a2 = 32
			invoke _copy
			a0 = data
			a1 = mem64[stack + frame.length]
			a1 += 32
			addr_stack @a2, frame.key
			invoke _hash
			addr_stack @a0, frame.record
			a1 = ct
			a1 += st.CT_IN_MASK
			a2 = 64
			invoke _copy
			addr_stack @a0, frame.record
			a1 = 64
			addr_stack @a2, frame.record
			invoke _hash
			addr_stack @a0, frame.record
			a0 += 32
			addr_stack @a1, frame.body
			a2 = 32
			invoke _copy
			addr.near @a0, _dir_frag
			addr_stack @a1, frame.key
			addr.near @a2, _ext_frag
			invoke _path
			a0 := r0
			movi @a1, 0x47415246
			addr_stack @a2, frame.record
			a3 = 64
			invoke _publish
			.rf_ret:
		end
		ret
	end

align 4
store_artifacts:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, pos @ abi.s1, data @ abi.s2, dir @ abi.s3, kind @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key: u8[32], digest: u8[32], path: u64, routine: u64), align 16
			mem64[stack + frame.path] = a0
			t0 = 0
			mem64[stack + frame.routine] = t0
			invoke _eligible
			if r0 == 0 then
				goto .art_ret
			end
			t0 = mem64[state + st.ST_STMT_LEN]
			if t0 == 0 then
				goto .art_ret
			end
			idx = 0
			.art_loop:
			if idx >=u 5 then
				goto .art_routines
			end
			if idx == 0 then
				addr.near @dir, _dir_frag
				addr.near @kind, _ext_frag
			elseif idx == 1 then
				addr.near @dir, _dir_dep
				addr.near @kind, _ext_dep
			elseif idx == 2 then
				addr.near @dir, _dir_fixup
				addr.near @kind, _ext_fixup
			elseif idx == 3 then
				addr.near @dir, _dir_smap
				addr.near @kind, _ext_smap
			else
				addr.near @dir, _dir_cost
				addr.near @kind, _ext_cost
			end
			a0 = 4096
			invoke sys.alloc
			data = r0
			pos = 0
			if idx == 0 then
				// Interface, body, and source-map identities are separate.
				a0 = 0
				a1 = data
				invoke _artifact_hash
				pos += 32
			end
			a0 = 1
			a1 = data
			a1 += pos
			invoke _artifact_hash
			pos += 32
			if idx == 3 then
				a0 = 3
				a1 = data
				a1 += pos
				invoke _artifact_hash
				pos += 32
			end
			if idx == 4 then
				t0 = mem64[state + st.ST_OPT_FACTS]
				mem64[data + pos] = t0
				pos += 8
			end
			a0 = data
			a1 = pos
			addr_stack @a2, frame.key
			invoke _hash
			a0 = mem64[stack + frame.path]
			addr_stack @a1, frame.key
			a2 = idx
			invoke _artifact_key
			a0 = dir
			addr_stack @a1, frame.key
			a2 = kind
			invoke _path
			a0 := r0
			movi @a1, 0x47415246
			a2 = data
			a3 = pos
			invoke _publish
			idx += 1
			goto .art_loop
			.art_routines:
			t0 = mem64[state + st.ST_CONTRACT_LEN]
			t1 = mem64[stack + frame.routine]
			if t1 >=u t0 then
				r0 = 0
				goto .art_ret
			end
			a0 = t1
			invoke _routine_fragment
			t0 = mem64[stack + frame.routine]
			t0 += 1
			mem64[stack + frame.routine] = t0
			goto .art_routines
			.art_ret:
		end
		ret
	end

align 4
proof_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let status @ abi.s0, witness @ abi.s1, path @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			status = a1
			witness = a2
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_DISABLED
			if t0 ~= 0 then
				r0 = 0
				goto .pl_ret
			end
			addr.near @a2, _ext_proof
			a1 = a0
			addr.near @a0, _dir_proof
			invoke _path
			path = r0
			a0 := r0
			movi @a1, 0x52504353
			invoke _read
			if r0 == 0 then
				goto .pl_ret
			end
			if r1 <u 8 then
				a0 = path
				invoke sys.unlink_file
				t0 = st.CSTAT_MISS_CORRUPT
				mem64[state + st.ST_CACHE_STATUS] = t0
				addr.near @t0, _s_corrupt
				mem64[state + st.ST_CACHE_MISS_REASON] = t0
				goto .pl_miss
			end
			t0 = mem64[r0]
			if t0 == 2 then
				goto .pl_miss
			end
			if t0 >u 4 then
				goto .pl_miss
			end
			mem64[status] = t0
			if witness ~= 0 then
				r0 += 8
				mem64[witness] = r0
				if r1 == 8 then
					t0 = 0
					mem64[witness] = t0
				end
			end
			r0 = 1
			goto .pl_ret
			.pl_miss:
			r0 = 0
			.pl_ret:
		end
		ret
	end

align 4
proof_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let key @ abi.s0, status @ abi.s1, witness @ abi.s2, length @ abi.s3, data @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			key = a0
			status = a1
			witness = a2
			length = a3
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_DISABLED
			if t0 ~= 0 then
				r0 = 0
				goto .ps_ret
			end
			if status >u 4 then
				r0 = 0
				goto .ps_ret
			end
			if status == 2 then
				r0 = 0
				goto .ps_ret
			end
			a0 = length
			a0 += 9
			invoke sys.alloc
			data = r0
			mem64[data] = status
			a0 = data
			a0 += 8
			a1 = witness
			a2 = length
			if a1 == 0 then
				a2 = 0
			end
			invoke _copy
			addr.near @a0, _dir_proof
			a1 = key
			addr.near @a2, _ext_proof
			invoke _path
			a0 := r0
			movi @a1, 0x52504353
			a2 = data
			a3 = length
			a3 += 8
			invoke _publish
			.ps_ret:
		end
		ret
	end

align 4
hydro_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		frame save abi.lr, align 16
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_DISABLED
			if t0 ~= 0 then
				r0 = 0
				r1 = 0
				goto .hl_ret
			end
			addr.near @a2, _ext_hydro
			a1 = a0
			addr.near @a0, _dir_hydro
			invoke _path
			a0 := r0
			movi @a1, 0x41534353
			invoke _read
			.hl_ret:
		end
		ret
	end

align 4
hydro_store:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let data @ abi.s0, length @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			data = a1
			length = a2
			t0 = mem64[state + st.ST_CACHE_FLAGS]
			t0 &= st.CACHEF_DISABLED
			if t0 ~= 0 then
				r0 = 0
				goto .hs_ret
			end
			addr.near @a2, _ext_hydro
			a1 = a0
			addr.near @a0, _dir_hydro
			invoke _path
			a0 := r0
			movi @a1, 0x41534353
			a2 = data
			a3 = length
			invoke _publish
			.hs_ret:
		end
		ret
	end

_dir_default: byte ".sapphire/cache", 0
_dir_project: byte ".sapphire/cache", 0
_dir_img: byte "img", 0
_dir_frag: byte "frag", 0
_dir_dep: byte "dep", 0
_dir_fixup: byte "fixup", 0
_dir_smap: byte "smap", 0
_dir_cost: byte "cost", 0
_dir_proof: byte "proof", 0
_dir_hydro: byte "hydro", 0
_ext_img: byte ".scimg", 0
_ext_frag: byte ".scfrag", 0
_ext_dep: byte ".scdep", 0
_ext_fixup: byte ".scfix", 0
_ext_smap: byte ".scmap", 0
_ext_cost: byte ".sccost", 0
_ext_proof: byte ".scprf", 0
_ext_hydro: byte ".scasm", 0
_tmp_suffix: byte ".tmp.", 0
_hex: byte "0123456789abcdef", 0
_s_none: byte "none", 0
_s_hit: byte "hit", 0
_s_absent: byte "cache file absent", 0
_s_input: byte "input dependency missing or changed", 0
_s_target: byte "target or sidecar requires a fresh build", 0
_s_override: byte "target_override_added", 0
_s_corrupt: byte "corrupt cache: invalid magic, version, checksum or record length", 0
_s_disabled: byte "cache disabled", 0
_s_partial: byte "partial relocation", 0
_s_frag: byte "fragment_hit", 0
align 4
