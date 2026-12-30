// tools/hydro/main.asm — Hydro CLI driver and compiler pipeline orchestration
// Portable across AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

// ---- Function Contracts ----

contract cstr_eq
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract cstr_prefix
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

contract write_output
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract _dep_emit_escaped
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract write_depfile
    inputs    state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract write_plan
    inputs    state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract _emit_dependencies
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end

contract _validate_plan_paths
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract try_std_cand
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract discover_std
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end

contract out_hex_bytes
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_manifest_key
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

if_abi sysv_x64
    contract run_version
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, ymm0..ymm15, flags
        stack_net 0
    end
else
    contract run_version
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

contract has_substr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract is_test_hydro_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract collect_hydro_tests
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_net 0
end

contract detect_qemu
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract abi_name_cstr
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, flags
    stack_max 0
    stack_net 0
end

contract parse_test_targets
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract resolve_sapphire_exe
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract fmt_tmp_path
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    clobbers  abi.volatile_gp, flags
    stack_net 0
end

contract run_test_cmd
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
    stack_net 0
end

if_abi sysv_x64
    contract host_main
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0
        clobbers  abi.volatile_gp, abi.syscall_clobbers, ymm0..ymm15, flags
        stack_net 0
    end
else
    contract host_main
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0
        clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
        stack_net 0
    end
end

contract slice_has_substr_ci
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract emit_check_json
	inputs    abi.arg0, state
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

contract run_hydro_api
	inputs    state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_net 0
end

// ---- Helpers ----

align 4
// cstr_eq(arg0=a, arg1=b) -> ret0=1 if equal, 0 otherwise
cstr_eq:
    do
        let a @ abi.arg0, b @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            ca = mem8[a]
            cb = mem8[b]
            if ca:32 == cb:32 then
                if ca:32 == 0 then
                    res = 1
                    ret
                end
            else
                break
            end
            a += 1
            b += 1
        until ca:32 == 0
        res = 0
        ret
    end

align 4
// cstr_prefix(arg0=s, arg1=prefix) -> ret0=ptr after prefix if matched, 0 otherwise
cstr_prefix:
    do
        let s @ abi.arg0, p @ abi.arg1, ca @ abi.arg2, cb @ abi.arg3
        let res @ abi.ret0
        repeat
            cb = mem8[p]
            if cb:32 == 0 then
                res := s
                ret
            end
            ca = mem8[s]
            if ca:32 ~= cb:32 then
                break
            end
            s += 1
            p += 1
        until cb:32 == 0
        res = 0
        ret
    end

// write_output() -> ret0=0 on success, 1 on write error
write_output:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            a0 = mem64[state + defs.State.out_path]
            a1 = mem64[state + defs.State.out_buf]
            a2 = mem64[state + defs.State.out_len]
            if a0 ~= 0 then
                t0:32 = mem8[a0]
                if t0:32 == '-' then
                    t1:32 = mem8[a0 + 1]
                    if t1:32 == 0 then
                        a0 = 0
                    end
                end
            end
            if a0 ~= 0 then
                invoke sys.write_file
            else
                a0 = 1
                invoke sys.write_fd
            end
            if res == 0 then
                a0 = 2
                addr.near @a1, .s_err_write
                invoke sys.write_cstr
                res = 1
            else
                res = 0
            end
        end
        ret
    end
.s_err_write: byte "hydro: failed to write output file\n", 0

align 4
// _dep_emit_escaped(ptr: arg0, len: arg1, is_target: arg2) — emit Make-escaped path into State.out_buf
_dep_emit_escaped:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, s_p @ abi.s0, s_n @ abi.s1, s_i @ abi.s2, s_tgt @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_p := a0
            s_n := a1
            s_tgt := a2
            s_i = 0
            while s_i <u s_n do
                t0:32 = mem8[s_p + s_i]
                if t0:32 == ' ' then
                    a0 = '\\'
                    invoke sys.out_ch
                    a0 = ' '
                    invoke sys.out_ch
                elseif t0:32 == '\t' then
                    a0 = '\\'
                    invoke sys.out_ch
                    a0 = '\t'
                    invoke sys.out_ch
                elseif t0:32 == '#' then
                    a0 = '\\'
                    invoke sys.out_ch
                    a0 = '#'
                    invoke sys.out_ch
                elseif t0:32 == '\\' then
                    a0 = '\\'
                    invoke sys.out_ch
                    a0 = '\\'
                    invoke sys.out_ch
                elseif t0:32 == '$' then
                    a0 = '$'
                    invoke sys.out_ch
                    a0 = '$'
                    invoke sys.out_ch
                elseif t0:32 == ':' then
                    if s_tgt ~= 0 then
                        a0 = '\\'
                        invoke sys.out_ch
                    end
                    a0 = ':'
                    invoke sys.out_ch
                else
                    a0 := t0
                    invoke sys.out_ch
                end
                s_i += 1
            end
        end
        ret
    end

align 4
// write_depfile() -> ret0=0 on success, 1 on write error
// Emits standard Make depfile: `<target>: <src> <dep1> <dep2> ...\n`
write_depfile:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_i @ abi.s0, s_cnt @ abi.s1, s_cur @ abi.s2, s_j @ abi.s3, s_dp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_dp = mem64[state + defs.State.dep_path]
            if s_dp == 0 then
                res = 0
                goto .wd_done
            end
            // Reset output buffer (main .asm has already been written)
            t0 = 0
            mem64[state + defs.State.out_len] = t0

            // Target name(s): -MT list ([count, ptr...]), else -o output path, else input path
            t0 = mem64[state + defs.State.dep_target]
            if t0 ~= 0 then
                s_cur = t0
                s_cnt = mem64[s_cur]
                s_i = 0
                while s_i <u s_cnt do
                    if s_i ~= 0 then
                        a0 = ' '
                        invoke sys.out_ch
                    end
                    t0 := s_i
                    t0 += 1
                    t0 <<= 3
                    s_j = mem64[s_cur + t0]
                    a0 := s_j
                    invoke sys.strlen
                    a1 := res
                    a0 := s_j
                    a2 = 1
                    invoke _dep_emit_escaped
                    s_i += 1
                end
            else
                t0 = mem64[state + defs.State.out_path]
                if t0 == 0 then
                    t0 = mem64[state + defs.State.src_path]
                end
                if t0 ~= 0 then
                    s_cur := t0
                    a0 := t0
                    invoke sys.strlen
                    a1 := res
                    a0 := s_cur
                    a2 = 1
                    invoke _dep_emit_escaped
                end
            end
            a0 = ':'
            invoke sys.out_ch

            // Primary source file (omit only when reading stdin "-")
            t0 = mem64[state + defs.State.src_path]
            if t0 ~= 0 then
                t1:32 = mem8[t0]
                if t1:32 == '-' then
                    t1:32 = mem8[t0 + 1]
                    if t1:32 == 0 then
                        t0 = 0
                    end
                end
            end
            if t0 ~= 0 then
                s_cur := t0
                a0 = ' '
                invoke sys.out_ch
                a0 := s_cur
                invoke sys.strlen
                a1 := res
                a0 := s_cur
                a2 = 0
                invoke _dep_emit_escaped
            end

            a0 = 0
            invoke _emit_dependencies
            invoke sys.out_nl

            a0 := s_dp
            a1 = mem64[state + defs.State.out_buf]
            a2 = mem64[state + defs.State.out_len]
            invoke sys.write_file
            if res == 0 then
                a0 = 2
                addr.near @a1, .s_err_dep
                invoke sys.write_cstr
                res = 1
            else
                res = 0
            end
        .wd_done:
        end
        ret
    end
.s_err_dep: byte "hydro: failed to write depfile\n", 0

align 4
// write_plan() -> ret0=0 on success (or disabled), 1 on write error
// Emits deterministic JSON compile plan into State.out_buf and writes State.plan_path.
write_plan:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let plan @ abi.s0
		frame save abi.lr, abi.s0, align 16
			plan = mem64[state + defs.State.plan_path]
			if plan == 0 then
				r0 = 0
				goto .wp_done
			end
			invoke sys.plan_destination_ok
			if r0 == 0 then
				a0 = 2
				addr.near @a1, .wp_alias
				invoke sys.write_cstr
				r0 = 1
				goto .wp_done
			end
			// Reuse the existing output buffer (no extra plan-sized allocation)
			t0 = 0
			mem64[state + defs.State.out_len] = t0

			addr.near @a0, .wp_head
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.target_abi]
			invoke abi_name_cstr
			a0 := r0
			invoke sys.out_json_cstr
			addr.near @a0, .wp_root
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.src_path]
			invoke sys.out_json_cstr
			addr.near @a0, .wp_output
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.out_path]
			invoke sys.out_json_cstr
			addr.near @a0, .wp_inputs
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.src_path]
			invoke sys.out_json_cstr
			a0 = 1
			invoke _emit_dependencies
			addr.near @a0, .wp_tail
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.out_buf]
			a1 = mem64[state + defs.State.out_len]
			invoke codec.utf8_validate
			if r0 == 0 then
				a0 = 2
				addr.near @a1, .wp_utf8
				invoke sys.write_cstr
				r0 = 1
				goto .wp_done
			end

			a0 := plan
			a1 = mem64[state + defs.State.out_buf]
			a2 = mem64[state + defs.State.out_len]
			invoke sys.write_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, .wp_err
				invoke sys.write_cstr
				r0 = 1
			else
				r0 = 0
			end
		.wp_done:
		end
		ret
	end
.wp_head:   byte "{\"version\":1,\"target\":", 0
.wp_root:   byte ",\"root\":", 0
.wp_output: byte ",\"output\":", 0
.wp_inputs: byte ",\"inputs\":[", 0
.wp_tail:   byte "]}\n", 0
.wp_utf8:   byte "hydro: --plan requires UTF-8 paths\n", 0
.wp_alias:  byte "hydro: --plan destination aliases another file or cannot be verified\n", 0
.wp_err:    byte "hydro: failed to write plan file\n", 0

align 4
// The module cache is unique by normalized path and ABI. Only shadow
// probes switch ABI, and those entries have no provenance hash.
_emit_dependencies:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let entry @ abi.s0, remaining @ abi.s1, json @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			json := a0
			entry = mem64[state + defs.State.mod_cache]
			remaining = mem64[state + defs.State.mod_cache_cnt]
			while remaining ~= 0 do
				t0 = mem64[entry + defs.ModCacheEntry.hash_ptr]
				if t0 ~= 0 then
					if json ~= 0 then
						a0 = ','
					else
						a0 = ' '
					end
					invoke sys.out_ch
					a0 = mem64[entry + defs.ModCacheEntry.path_ptr]
					a1 = mem64[entry + defs.ModCacheEntry.path_len]
					if json ~= 0 then
						invoke sys.out_json_str
					else
						a2 = 0
						invoke _dep_emit_escaped
					end
				end
				entry += defs.ModCacheEntry.SIZE
				remaining -= 1
			end
		end
		ret
	end

align 4
// Compare normalized paths before opening any output. Keep the user's
// original spellings for the plan and for filesystem operations.
_validate_plan_paths:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, t0 @ abi.t0
		let paths @ abi.s0, index @ abi.s1, other @ abi.s2, path @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			paths := a0
			t0 = mem64[state + defs.State.src_path]
			mem64[paths] = t0
			t0 = mem64[state + defs.State.out_path]
			mem64[paths + 8] = t0
			t0 = mem64[state + defs.State.plan_path]
			mem64[paths + 16] = t0
			t0 = mem64[state + defs.State.dep_path]
			mem64[paths + 24] = t0
			count = 24
			if t0 ~= 0 then
				count = 32
			end
			index = 0
			while index <u count do
				path = mem64[paths + index]
				if path == 0 then
					goto .invalid
				end
				a0 := path
				invoke sys.strlen
				if result == 0 then
					goto .invalid
				end
				if result == 1 then
					t0 = mem8[path]
					if t0 == '-' then
						goto .invalid
					end
				end
				a0 := result
				a0 += 1
				invoke sys.alloc
				a1 := path
				path := result
				a0 := path
				invoke interop.normalize_path
				mem64[paths + index] = path
				other = 0
				while other <u index do
					a0 := path
					a1 = mem64[paths + other]
					invoke cstr_eq
					if result ~= 0 then
						goto .collision
					end
					other += 8
				end
				index += 8
			end
			result = 1
			goto .done
		.invalid:
			addr.near @a1, .named
			goto .error
		.collision:
			addr.near @a1, .distinct
		.error:
			a0 = 2
			invoke sys.write_cstr
			result = 0
		.done:
		end
		ret
	end
.named: byte "hydro: --plan requires named input, -o output and plan files\n", 0
.distinct: byte "hydro: --plan requires distinct input and output paths\n", 0

align 4
// try_std_cand(arg0=dir_ptr, arg1=dir_len, arg2=suffix_cstr) -> ret0=1 if found (sets State.std_dir)
try_std_cand:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dir @ abi.s0, s_dlen @ abi.s1, s_suf @ abi.s2, s_buf @ abi.s3, s_blen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pbuf: u8[1024], slen: u64), align 16
            s_dir := a0
            s_dlen := a1
            s_suf := a2
            addr_stack @s_buf, frame.pbuf

            a0 := s_suf
            invoke sys.strlen
            mem64[stack + frame.slen] = r0

            // Check total length: dir_len + slen + 14 ("/abi/linux.asm") + 1 <= 1024
            s_blen := s_dlen
            s_blen += r0
            t0 := s_blen
            t0 += 16
            if t0 >u 1024 then
                r0 = 0
                goto .ret
            end

            // Copy dir_ptr[0..dir_len) + suffix
            a0 := s_buf
            a1 := s_dir
            a2 := s_dlen
            invoke interop.copy_bytes
            a0 := r0
            a1 := s_suf
            a2 = mem64[stack + frame.slen]
            invoke interop.copy_bytes
            a0 := r0
            addr.near @a1, .s_probe_linux
            a2 = 14
            invoke interop.copy_bytes
            t0 = 0
            mem8[r0] = t0

            a0 := s_buf
            invoke sys.file_exists
            if r0 == 0 then
                goto .ret
            end

            // Found! Persist base candidate path in arena
            a0 := s_blen
            a0 += 1
            invoke sys.alloc
            s_dir := r0
            a0 := s_dir
            a1 := s_buf
            a2 := s_blen
            invoke interop.copy_bytes
            t0 = 0
            mem8[r0] = t0
            mem64[state + defs.State.std_dir] = s_dir
            r0 = 1
        .ret:
        end
        ret
    end
.s_probe_linux: byte "/abi/linux.asm", 0

align 4
// discover_std() — auto-resolve std/ relative to hydro binary if State.std_dir == 0
discover_std:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_buf @ abi.s0, s_dlen @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ebuf: u8[4096]), align 16
            t0 = mem64[state + defs.State.std_dir]
            if t0 ~= 0 then
                goto .ret
            end
            addr_stack @s_buf, frame.ebuf
            a0 := s_buf
            a1 = 4096
            invoke sys.readlink_exe
            if r0 == 0 then
                goto .ret
            end

            // Strip executable basename to obtain exe_dir
            s_dlen := r0
        .find_slash:
            if s_dlen == 0 then
                goto .ret
            end
            s_dlen -= 1
            t0 = mem8[s_buf + s_dlen]
            if t0 ~= '/' then
                goto .find_slash
            end

            // 1. <exe_dir>/std
            a0 := s_buf
            a1 := s_dlen
            addr.near @a2, .s_suf_std
            invoke try_std_cand
            if r0 ~= 0 then
                goto .ret
            end

            // 2. <exe_dir>/../std
            a0 := s_buf
            a1 := s_dlen
            addr.near @a2, .s_suf_up_std
            invoke try_std_cand
            if r0 ~= 0 then
                goto .ret
            end

            // 3. <exe_dir>/../share/sapphire/std
            a0 := s_buf
            a1 := s_dlen
            addr.near @a2, .s_suf_share_std
            invoke try_std_cand
        .ret:
        end
        ret
    end
.s_suf_std:       byte "/std", 0
.s_suf_up_std:    byte "/../std", 0
.s_suf_share_std: byte "/../share/sapphire/std", 0

align 4
// out_hex_bytes(ptr: arg0, len: arg1)
out_hex_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_n @ abi.s1, s_i @ abi.s2, s_tbl @ abi.s3, s_b @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_p := a0
            s_n := a1
            s_i = 0
            addr.near @s_tbl, .hex_digits
            while s_i <u s_n do
                s_b = mem8[s_p + s_i]
                t0 := s_b
                t0 >>= 4
                t0 &= 15
                a0 = mem8[s_tbl + t0]
                invoke sys.out_ch
                t1 := s_b
                t1 &= 15
                a0 = mem8[s_tbl + t1]
                invoke sys.out_ch
                s_i += 1
            end
        end
        ret
    end
.hex_digits: byte "0123456789abcdef"

align 4
// parse_manifest_key(buf: arg0, len: arg1, key_cstr: arg2) -> (val_ptr: ret0, val_len: ret1)
parse_manifest_key:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_end @ abi.s1, s_key @ abi.s2, s_klen @ abi.s3, s_vs @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cur := a0
            s_end := a0
            s_end += a1
            s_key := a2
            a0 := s_key
            invoke sys.strlen
            s_klen := r0

        .line:
            if s_cur >=u s_end then
                r0 = 0
                r1 = 0
                goto .ret
            end
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                if t0 ~= ' ' then
                    if t0 ~= 9 then
                        break
                    end
                end
                s_cur += 1
            end
            t0 := s_end
            t0 -= s_cur
            if t0 >=u s_klen then
                t1 = 0
                while t1 <u s_klen do
                    a0 = mem8[s_cur + t1]
                    a1 = mem8[s_key + t1]
                    if a0 ~= a1 then
                        break
                    end
                    t1 += 1
                end
                if t1 == s_klen then
                    s_vs := s_cur
                    s_vs += s_klen
                    while s_vs <u s_end do
                        t0 = mem8[s_vs]
                        if t0 ~= ' ' then
                            if t0 ~= 9 then
                                break
                            end
                        end
                        s_vs += 1
                    end
                    if s_vs <u s_end then
                        t0 = mem8[s_vs]
                        if t0 == '=' then
                            s_vs += 1
                            while s_vs <u s_end do
                                t0 = mem8[s_vs]
                                if t0 ~= ' ' then
                                    if t0 ~= 9 then
                                        break
                                    end
                                end
                                s_vs += 1
                            end
                            if s_vs <u s_end then
                                t0 = mem8[s_vs]
                                if t0 == '"' then
                                    s_vs += 1
                                    a0 := s_vs
                                    while a0 <u s_end do
                                        t0 = mem8[a0]
                                        if t0 == '"' then
                                            r1 := a0
                                            r1 -= s_vs
                                            r0 := s_vs
                                            goto .ret
                                        end
                                        if t0 == 10 then
                                            break
                                        end
                                        a0 += 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                s_cur += 1
                if t0 == 10 then
                    break
                end
            end
            goto .line
        .ret:
        end
        ret
    end

align 4
// run_version(is_toml: arg0) -> exit_code: ret0
run_version:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_toml @ abi.s0, s_has_h @ abi.s1, s_mbuf @ abi.s2, s_mlen @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_p: u64, sv_l: u64, sm_p: u64, sm_l: u64, dig: u8[32], pbuf: u8[1024], ebuf: u8[4096], _pad: u8[3008]), align 16
            s_toml := a0
            s_has_h = 0
            s_mbuf = 0
            s_mlen = 0
            t0 = 0
            mem64[stack + frame.sv_p] = t0
            mem64[stack + frame.sv_l] = t0
            mem64[stack + frame.sm_p] = t0
            mem64[stack + frame.sm_l] = t0

            invoke discover_std

            // Compute self-binary BLAKE3-256
            addr_stack @a0, frame.ebuf
            a1 = 4096
            invoke sys.readlink_exe
            if r0 ~= 0 then
                addr_stack @a0, frame.ebuf
                invoke sys.read_file
                if r0 ~= 0 then
                    a0 := r0
                    a1 := r1
                    addr_stack @a2, frame.dig
                    invoke sys.hash_blake3
                    s_has_h = 1
                end
            end

            // Optional <std_dir>/manifest.toml
            s_tmp = mem64[state + defs.State.std_dir]
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke sys.strlen
                if r0 <u 1000 then
                    s_mlen := r0
                    addr_stack @a0, frame.pbuf
                    a1 := s_tmp
                    a2 := s_mlen
                    invoke interop.copy_bytes
                    a0 := r0
                    addr.near @a1, .s_man_suf
                    a2 = 14
                    invoke interop.copy_bytes
                    t0 = 0
                    mem8[r0] = t0
                    addr_stack @a0, frame.pbuf
                    invoke sys.read_file
                    if r0 ~= 0 then
                        s_mbuf := r0
                        s_mlen := r1
                        a0 := s_mbuf
                        a1 := s_mlen
                        addr.near @a2, .s_k_sver
                        invoke parse_manifest_key
                        mem64[stack + frame.sv_p] = r0
                        mem64[stack + frame.sv_l] = r1
                        a0 := s_mbuf
                        a1 := s_mlen
                        addr.near @a2, .s_k_smerk
                        invoke parse_manifest_key
                        mem64[stack + frame.sm_p] = r0
                        mem64[stack + frame.sm_l] = r1
                    end
                end
            end

            t0 = 0
            mem64[state + defs.State.out_len] = t0

            if s_toml ~= 0 then
                addr.near @a0, .s_vt1
                invoke sys.out_cstr
                a0 = defs.HYDRO_VER_MAJOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_MINOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_PATCH
                invoke sys.out_u64
                addr.near @a0, .s_vt2
                invoke sys.out_cstr
                if s_has_h ~= 0 then
                    addr_stack @a0, frame.dig
                    a1 = 32
                    invoke out_hex_bytes
                else
                    addr.near @a0, .s_unk
                    invoke sys.out_cstr
                end
                addr.near @a0, .s_vt3
                invoke sys.out_cstr
                a0 = mem64[stack + frame.sv_p]
                if a0 ~= 0 then
                    addr.near @a0, .s_vt_sv
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sv_p]
                    a1 = mem64[stack + frame.sv_l]
                    invoke sys.out_bytes
                    addr.near @a0, .s_qnl
                    invoke sys.out_cstr
                end
                a0 = mem64[stack + frame.sm_p]
                if a0 ~= 0 then
                    addr.near @a0, .s_vt_sm
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sm_p]
                    a1 = mem64[stack + frame.sm_l]
                    invoke sys.out_bytes
                    addr.near @a0, .s_qnl
                    invoke sys.out_cstr
                end
            else
                addr.near @a0, .s_vh1
                invoke sys.out_cstr
                a0 = defs.HYDRO_VER_MAJOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_MINOR
                invoke sys.out_u64
                a0 = '.'
                invoke sys.out_ch
                a0 = defs.HYDRO_VER_PATCH
                invoke sys.out_u64
                addr.near @a0, .s_vh2
                invoke sys.out_cstr
                if s_has_h ~= 0 then
                    addr_stack @a0, frame.dig
                    a1 = 32
                    invoke out_hex_bytes
                else
                    addr.near @a0, .s_unk
                    invoke sys.out_cstr
                end
                addr.near @a0, .s_vh3
                invoke sys.out_cstr
                a0 = mem64[stack + frame.sv_p]
                if a0 ~= 0 then
                    addr.near @a0, .s_vh_std
                    invoke sys.out_cstr
                    a0 = mem64[stack + frame.sv_p]
                    a1 = mem64[stack + frame.sv_l]
                    invoke sys.out_bytes
                    a0 = mem64[stack + frame.sm_p]
                    if a0 ~= 0 then
                        addr.near @a0, .s_vh_mk
                        invoke sys.out_cstr
                        a0 = mem64[stack + frame.sm_p]
                        a1 = mem64[stack + frame.sm_l]
                        invoke sys.out_bytes
                        a0 = ')'
                        invoke sys.out_ch
                    end
                    invoke sys.out_nl
                end
            end

            invoke write_output
        end
        ret
    end
.s_man_suf: byte "/manifest.toml", 0
.s_k_sver:  byte "stdlib_version", 0
.s_k_smerk: byte "stdlib_merkle", 0
.s_unk:     byte "unknown", 0
.s_qnl:     byte "\"\n", 0
.s_vt1:     byte "hydro_version = \"", 0
.s_vt2:     byte "\"\ncommit = \"dev\"\nbinary_blake3 = \"", 0
.s_vt3:     byte "\"\ntargets = [\"portable\", \"aapcs64\", \"sysv_x64\", \"darwin_a64\", \"darwin_x64\", \"win64_x64\", \"win64_a64\"]\n", 0
.s_vt_sv:   byte "stdlib_version = \"", 0
.s_vt_sm:   byte "stdlib_merkle = \"", 0
.s_vh1:     byte "hydro ", 0
.s_vh2:     byte " (dev)\nbinary_blake3: ", 0
.s_vh3:     byte "\ntargets: portable, aapcs64, sysv_x64, darwin_a64, darwin_x64, win64_x64, win64_a64\n", 0
.s_vh_std:  byte "stdlib: ", 0
.s_vh_mk:   byte " (merkle ", 0

// ---- Portable `hydro test` Subcommand ----

if_abi sysv_x64
    HT_HOST_ABI   = defs.ABI_SYSV_X64
    HT_HOST_LINUX = 1
elseif_abi aapcs64
    HT_HOST_ABI   = defs.ABI_AAPCS64
    HT_HOST_LINUX = 1
elseif_abi darwin_a64
    HT_HOST_ABI   = defs.ABI_DARWIN_A64
    HT_HOST_LINUX = 0
else
    HT_HOST_ABI   = defs.ABI_SYSV_X64
    HT_HOST_LINUX = 0
end

ht_s_tests:      byte "tests", 0
ht_s_dot:        byte ".", 0
ht_s_compile:    byte "compile", 0
ht_s_t:          byte "-t", 0
ht_s_build:      byte "build", 0
ht_s_target:     byte "--target", 0
ht_s_target_eq:  byte "--target=", 0
ht_s_filter:     byte "--filter", 0
ht_s_filter_eq:  byte "--filter=", 0
ht_s_qemu:       byte "--qemu", 0
ht_s_qemu_eq:    byte "--qemu=", 0
ht_s_keep_tmp:   byte "--keep-tmp", 0
ht_s_o:          byte "-o", 0
ht_s_sap_local:  byte "./sapphire", 0
ht_s_sap_suf:    byte "/sapphire", 0
ht_s_tmp_pfx:    byte "/tmp/hydro_test_", 0
ht_s_asm_suf:    byte ".asm", 0
ht_s_bin_suf:    byte ".bin", 0
ht_s_portable:   byte "portable", 0
ht_s_sysv_x64:   byte "sysv_x64", 0
ht_s_aapcs64:    byte "aapcs64", 0
ht_s_darwin_a64: byte "darwin_a64", 0
ht_s_darwin_x64: byte "darwin_x64", 0
ht_s_win64_x64:  byte "win64_x64", 0
ht_s_win64_a64:  byte "win64_a64", 0
ht_s_qemu_a64_1: byte "/usr/bin/qemu-aarch64", 0
ht_s_qemu_a64_2: byte "/usr/bin/qemu-aarch64-static", 0
ht_s_qemu_x64_1: byte "/usr/bin/qemu-x86_64", 0
ht_s_qemu_x64_2: byte "/usr/bin/qemu-x86_64-static", 0
ht_s_pass:       byte "  PASS  ", 0
ht_s_fail:       byte "  FAIL  ", 0
ht_s_skip:       byte "  SKIP  ", 0
ht_s_sp2:        byte "  ", 0
ht_s_cmp_fail:   byte " (compile failed)\n", 0
ht_s_bld_fail:   byte " (build failed)\n", 0
ht_s_rc_pre:     byte " (exit=", 0
ht_s_rc_suf:     byte ")\n", 0
ht_s_no_run:     byte " (no runner for target)\n", 0
ht_s_nl:         byte "\n", 0
ht_s_sum1:       byte "# test summary: ", 0
ht_s_sum2:       byte " passed, ", 0
ht_s_sum3:       byte " failed, ", 0
ht_s_sum4:       byte " skipped\n", 0
ht_s_notests:    byte "hydro test: no matching tests found\n", 0
ht_s_bad_tgt:    byte "hydro test: unknown target ABI in --target\n", 0
ht_s_bad_arg:    byte "hydro test: missing option argument\n", 0
ht_s_bad_opt:    byte "hydro test: unknown option\n", 0
ht_s_minus:      byte "-", 0
ht_s_test_pfx:   byte "test_", 0
ht_s_test_suf:   byte "_test.hydro", 0
ht_s_hydro_suf:  byte ".hydro", 0

align 4
// has_substr(arg0=haystack_cstr, arg1=needle_cstr) -> ret0=1 if needle in haystack else 0
has_substr:
    do
        let hay @ abi.arg0, ndl @ abi.arg1, i @ abi.arg2, j @ abi.arg3
        let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
        if ndl == 0 then
            res = 1
            ret
        end
        c2 = mem8[ndl]
        if c2:32 == 0 then
            res = 1
            ret
        end
        i = 0
        while hay == hay do
            c1 = mem8[hay + i]
            if c1:32 == 0 then
                res = 0
                ret
            end
            j = 0
            while hay == hay do
                c2 = mem8[ndl + j]
                if c2:32 == 0 then
                    res = 1
                    ret
                end
                c1 := i
                c1 += j
                c1 = mem8[hay + c1]
                if c1:32 ~= c2:32 then
                    break
                end
                j += 1
            end
            i += 1
        end
        res = 0
        ret
    end

align 4
// is_test_hydro_name(arg0=basename_cstr) -> ret0=1 if test_*.hydro or *_test.hydro else 0
is_test_hydro_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_name @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_name := a0
            invoke sys.strlen
            s_len := r0
            if s_len <u 11 then
                r0 = 0
                goto .done
            end
            // Must end with ".hydro" (6 bytes)
            a0 := s_name
            a0 += s_len
            a0 -= 6
            addr.near @a1, ht_s_hydro_suf
            invoke cstr_eq
            if r0 == 0 then
                goto .done
            end
            // Check prefix "test_"
            a0 := s_name
            addr.near @a1, ht_s_test_pfx
            invoke cstr_prefix
            if r0 ~= 0 then
                r0 = 1
                goto .done
            end
            // Check suffix "_test.hydro" (11 bytes)
            a0 := s_name
            a0 += s_len
            a0 -= 11
            addr.near @a1, ht_s_test_suf
            invoke cstr_eq
        .done:
        end
        ret
    end

align 4
// collect_hydro_tests(arg0=dir, arg1=filter, arg2=arr_ptr*, arg3=cnt_ptr*, arg4=cap_ptr*, arg5=depth)
collect_hydro_tests:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_dir @ abi.s0, s_ents @ abi.s1, s_ecnt @ abi.s2, s_i @ abi.s3, s_full @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flt: u64, arr_p: u64, cnt_p: u64, cap_p: u64, depth: u64, dlen: u64, nlen: u64, namep: u64, isdir: u64), align 16
            if a5 >=u 64 then
                goto .done
            end
            s_dir := a0
            mem64[stack + frame.flt] = a1
            mem64[stack + frame.arr_p] = a2
            mem64[stack + frame.cnt_p] = a3
            mem64[stack + frame.cap_p] = a4
            mem64[stack + frame.depth] = a5

            a0 := s_dir
            invoke sys.strlen
            mem64[stack + frame.dlen] = r0

            a0 := s_dir
            invoke sys.list_dir
            if r0 == 0 then
                goto .done
            end
            s_ents := r0
            s_ecnt := r1
            s_i = 0
            while s_i <u s_ecnt do
                t0 := s_i
                t0 <<= 4
                a0 = mem64[s_ents + t0]
                t0 += 8
                t1 = mem64[s_ents + t0]
                mem64[stack + frame.namep] = a0
                mem64[stack + frame.isdir] = t1
                invoke sys.strlen
                mem64[stack + frame.nlen] = r0

                // Build full_path = dir + "/" + name in arena
                a0 = mem64[stack + frame.dlen]
                t0 = mem64[stack + frame.nlen]
                a0 += t0
                a0 += 2
                invoke sys.alloc
                s_full := r0
                a0 := s_full
                a1 := s_dir
                a2 = mem64[stack + frame.dlen]
                invoke interop.copy_bytes
                t0 = '/'
                mem8[r0] = t0
                a0 := r0
                a0 += 1
                a1 = mem64[stack + frame.namep]
                a2 = mem64[stack + frame.nlen]
                invoke interop.copy_bytes
                t0 = 0
                mem8[r0] = t0

                t0 = mem64[stack + frame.isdir]
                if t0 ~= 0 then
                    a0 := s_full
                    a1 = mem64[stack + frame.flt]
                    a2 = mem64[stack + frame.arr_p]
                    a3 = mem64[stack + frame.cnt_p]
                    a4 = mem64[stack + frame.cap_p]
                    a5 = mem64[stack + frame.depth]
                    a5 += 1
                    invoke collect_hydro_tests
                else
                    a0 = mem64[stack + frame.namep]
                    invoke is_test_hydro_name
                    if r0 ~= 0 then
                        a0 := s_full
                        a1 = mem64[stack + frame.flt]
                        invoke has_substr
                        if r0 ~= 0 then
                            // Append s_full to dynamic doubling array
                            a2 = mem64[stack + frame.cnt_p]
                            a3 = mem64[stack + frame.cap_p]
                            t0 = mem64[a2]
                            t1 = mem64[a3]
                            if t0 >=u t1 then
                                if t1 == 0 then
                                    t1 = 32
                                else
                                    t1 <<= 1
                                end
                                mem64[a3] = t1
                                a0 := t1
                                a0 <<= 3
                                invoke sys.alloc
                                a4 = mem64[stack + frame.arr_p]
                                a1 = mem64[a4]
                                a2 = mem64[stack + frame.cnt_p]
                                t1 = mem64[a2]
                                t0 = 0
                                while t0 <u t1 do
                                    a3 = mem64[a1 + t0 * 8]
                                    mem64[r0 + t0 * 8] = a3
                                    t0 += 1
                                end
                                mem64[a4] = r0
                            end
                            a4 = mem64[stack + frame.arr_p]
                            a1 = mem64[a4]
                            a2 = mem64[stack + frame.cnt_p]
                            t0 = mem64[a2]
                            mem64[a1 + t0 * 8] = s_full
                            t0 += 1
                            mem64[a2] = t0
                        end
                    end
                end
                s_i += 1
            end
        .done:
        end
        ret
    end

align 4
// detect_qemu(arg0=abi_id, arg1=user_qemu) -> ret0=qemu_cstr or 0
detect_qemu:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_abi @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_abi := a0
            if s_abi == defs.ABI_AAPCS64 then
                if a1 ~= 0 then
                    r0 := a1
                    goto .done
                end
                addr.near @a0, ht_s_qemu_a64_1
                invoke sys.file_exists
                if r0 ~= 0 then
                    addr.near @r0, ht_s_qemu_a64_1
                    goto .done
                end
                addr.near @a0, ht_s_qemu_a64_2
                invoke sys.file_exists
                if r0 ~= 0 then
                    addr.near @r0, ht_s_qemu_a64_2
                    goto .done
                end
            elseif s_abi == defs.ABI_SYSV_X64 then
                if a1 ~= 0 then
                    r0 := a1
                    goto .done
                end
                addr.near @a0, ht_s_qemu_x64_1
                invoke sys.file_exists
                if r0 ~= 0 then
                    addr.near @r0, ht_s_qemu_x64_1
                    goto .done
                end
                addr.near @a0, ht_s_qemu_x64_2
                invoke sys.file_exists
                if r0 ~= 0 then
                    addr.near @r0, ht_s_qemu_x64_2
                    goto .done
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

align 4
// abi_name_cstr(arg0=abi_id) -> ret0=cstr
abi_name_cstr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        match a0
        when defs.ABI_PORTABLE then
            addr.near @r0, ht_s_portable
        when defs.ABI_AAPCS64 then
            addr.near @r0, ht_s_aapcs64
        when defs.ABI_DARWIN_A64 then
            addr.near @r0, ht_s_darwin_a64
        when defs.ABI_DARWIN_X64 then
            addr.near @r0, ht_s_darwin_x64
        when defs.ABI_WIN64_X64 then
            addr.near @r0, ht_s_win64_x64
        when defs.ABI_WIN64_A64 then
            addr.near @r0, ht_s_win64_a64
        else
            addr.near @r0, ht_s_sysv_x64
        end
        ret
    end

align 4
// parse_test_targets(arg0=csv_cstr, arg1=out_u64_arr[16]) -> ret0=count (0 on error)
parse_test_targets:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let s_cur @ abi.s0, s_out @ abi.s1, s_cnt @ abi.s2, s_tok @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tbuf: u8[32]), align 16
            s_cur := a0
            s_out := a1
            s_cnt = 0
        .next:
            t0 = mem8[s_cur]
            if t0:32 == 0 then
                r0 := s_cnt
                goto .done
            end
            s_tok := s_cur
            s_len = 0
            while s_len <u 30 do
                t0 = mem8[s_cur]
                if t0:32 == 0 then
                    break
                end
                if t0:32 == ',' then
                    s_cur += 1
                    break
                end
                addr_stack @a0, frame.tbuf
                mem8[a0 + s_len] = t0
                s_len += 1
                s_cur += 1
            end
            addr_stack @a0, frame.tbuf
            t0 = 0
            mem8[a0 + s_len] = t0
            if s_len == 0 then
                r0 = 0
                goto .done
            end
            if s_cnt >=u 16 then
                r0 := s_cnt
                goto .done
            end

            addr_stack @a0, frame.tbuf
            addr.near @a1, ht_s_sysv_x64
            invoke cstr_eq
            if r0 ~= 0 then
                t0 = defs.ABI_SYSV_X64
                goto .store
            end
            addr_stack @a0, frame.tbuf
            addr.near @a1, ht_s_aapcs64
            invoke cstr_eq
            if r0 ~= 0 then
                t0 = defs.ABI_AAPCS64
                goto .store
            end
            addr_stack @a0, frame.tbuf
            addr.near @a1, ht_s_darwin_a64
            invoke cstr_eq
            if r0 ~= 0 then
                t0 = defs.ABI_DARWIN_A64
                goto .store
            end
            addr_stack @a0, frame.tbuf
            addr.near @a1, ht_s_darwin_x64
            invoke cstr_eq
            if r0 ~= 0 then
                t0 = defs.ABI_DARWIN_X64
                goto .store
            end
            addr_stack @a0, frame.tbuf
            addr.near @a1, ht_s_win64_x64
            invoke cstr_eq
            if r0 ~= 0 then
                t0 = defs.ABI_WIN64_X64
                goto .store
            end
            addr_stack @a0, frame.tbuf
            addr.near @a1, ht_s_win64_a64
            invoke cstr_eq
            if r0 ~= 0 then
                t0 = defs.ABI_WIN64_A64
                goto .store
            end
            r0 = 0
            goto .done
        .store:
            mem64[s_out + s_cnt * 8] = t0
            s_cnt += 1
            goto .next
        .done:
        end
        ret
    end

align 4
// resolve_sapphire_exe(arg0=self_exe, arg1=buf_512) -> ret0=sapphire_path_cstr
resolve_sapphire_exe:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        let s_self @ abi.s0, s_buf @ abi.s1, s_len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_self := a0
            s_buf := a1
            a0 := s_self
            invoke sys.strlen
            s_len := r0
            // Strip basename to get directory of <self>
        .find_sl:
            if s_len == 0 then
                goto .fallback
            end
            s_len -= 1
            t0 = mem8[s_self + s_len]
            if t0:32 ~= '/' then
                goto .find_sl
            end
            if s_len >u 480 then
                goto .fallback
            end
            a0 := s_buf
            a1 := s_self
            a2 := s_len
            invoke interop.copy_bytes
            a0 := r0
            addr.near @a1, ht_s_sap_suf
            a2 = 10
            invoke interop.copy_bytes
            a0 := s_buf
            invoke sys.file_exists
            if r0 ~= 0 then
                r0 := s_buf
                goto .done
            end
        .fallback:
            addr.near @r0, ht_s_sap_local
        .done:
        end
        ret
    end

align 4
// fmt_tmp_path(arg0=buf, arg1=pid16, arg2=fi16, arg3=ti, arg4=suffix_cstr)
// Formats `/tmp/hydro_test_<pid16>_<fi16>_<ti><suffix>\0`
fmt_tmp_path:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_pid @ abi.s1, s_fi @ abi.s2, s_ti @ abi.s3, s_suf @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dbuf: u8[24]), align 16
            s_p := a0
            s_pid := a1
            s_fi := a2
            s_ti := a3
            s_suf := a4

            // Copy "/tmp/hydro_test_" (16 bytes)
            a0 := s_p
            addr.near @a1, ht_s_tmp_pfx
            a2 = 16
            invoke interop.copy_bytes
            s_p := r0

            // Emit 3 decimal numbers separated by '_'
            a3 = 0
            while a3 <u 3 do
                if a3 == 0 then
                    t0 := s_pid
                elseif a3 == 1 then
                    t1 = '_'
                    mem8[s_p] = t1
                    s_p += 1
                    t0 := s_fi
                else
                    t1 = '_'
                    mem8[s_p] = t1
                    s_p += 1
                    t0 := s_ti
                end
                addr_stack @a5, frame.dbuf + 20
                a1 := a5
                a4 = 10
                repeat
                    if_arch aarch64
                        udiv @r0, @t0, @a4
                        msub @t1, @r0, @a4, @t0
                    elseif_arch x86
                        mov rax, @t0
                        xor edx, edx
                        div @a4
                        mov @t1, rdx
                    end
                    t1:32 += '0'
                    a5 -= 1
                    mem8[a5] = t1
                    t0 := r0
                until t0 == 0
                while a5 <u a1 do
                    t1 = mem8[a5]
                    mem8[s_p] = t1
                    s_p += 1
                    a5 += 1
                end
                a3 += 1
            end

            // Copy suffix + NUL
            a0 := s_suf
            invoke sys.strlen
            a2 := r0
            a2 += 1
            a0 := s_p
            a1 := s_suf
            invoke interop.copy_bytes
        end
        ret
    end

align 4
// run_test_cmd(arg0=argc, arg1=argv) -> ret0=exit_code (0 iff failed == 0)
run_test_cmd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, s_i @ abi.s2, s_cur @ abi.s3, s_ti @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(root_p: u64, flt_p: u64, qemu_p: u64, tgt_csv: u64, keep_tmp: u64, n_tgts: u64, t_arr: u64, t_cnt: u64, t_cap: u64, self_p: u64, sap_p: u64, pid16: u64, n_pass: u64, n_fail: u64, n_skip: u64, cur_file: u64, cur_abi: u64, cur_aname: u64, tgts: u64[16], cargv: u64[10], asm_buf: u8[128], bin_buf: u8[128], sap_buf: u8[512], self_buf: u8[4096], _pad: u8[2976]), align 16
            s_argc := a0
            s_argv := a1

            t0 = 0
            mem64[stack + frame.root_p] = t0
            mem64[stack + frame.flt_p] = t0
            mem64[stack + frame.qemu_p] = t0
            mem64[stack + frame.tgt_csv] = t0
            mem64[stack + frame.keep_tmp] = t0
            mem64[stack + frame.t_arr] = t0
            mem64[stack + frame.t_cnt] = t0
            mem64[stack + frame.t_cap] = t0
            mem64[stack + frame.n_pass] = t0
            mem64[stack + frame.n_fail] = t0
            mem64[stack + frame.n_skip] = t0

            // Parse argv[2..argc-1]
            s_i = 2
            while s_i <s s_argc do
                s_cur = mem64[s_argv + s_i * 8]

                a0 := s_cur
                addr.near @a1, ht_s_target
                invoke cstr_eq
                if r0 == 0 then
                    a0 := s_cur
                    addr.near @a1, ht_s_t
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=s s_argc then
                        a0 = 2
                        addr.near @a1, ht_s_bad_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[s_argv + s_i * 8]
                    mem64[stack + frame.tgt_csv] = t0
                    s_i += 1
                    continue
                end
                a0 := s_cur
                addr.near @a1, ht_s_target_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    mem64[stack + frame.tgt_csv] = r0
                    s_i += 1
                    continue
                end

                a0 := s_cur
                addr.near @a1, ht_s_filter
                invoke cstr_eq
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=s s_argc then
                        a0 = 2
                        addr.near @a1, ht_s_bad_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[s_argv + s_i * 8]
                    mem64[stack + frame.flt_p] = t0
                    s_i += 1
                    continue
                end
                a0 := s_cur
                addr.near @a1, ht_s_filter_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    mem64[stack + frame.flt_p] = r0
                    s_i += 1
                    continue
                end

                a0 := s_cur
                addr.near @a1, ht_s_qemu
                invoke cstr_eq
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=s s_argc then
                        a0 = 2
                        addr.near @a1, ht_s_bad_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .ret
                    end
                    t0 = mem64[s_argv + s_i * 8]
                    mem64[stack + frame.qemu_p] = t0
                    s_i += 1
                    continue
                end
                a0 := s_cur
                addr.near @a1, ht_s_qemu_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    mem64[stack + frame.qemu_p] = r0
                    s_i += 1
                    continue
                end

                a0 := s_cur
                addr.near @a1, ht_s_keep_tmp
                invoke cstr_eq
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.keep_tmp] = t0
                    s_i += 1
                    continue
                end

                // Reject unknown options starting with '-'
                t0:32 = mem8[s_cur]
                if t0:32 == '-' then
                    a0 = 2
                    addr.near @a1, ht_s_bad_opt
                    invoke sys.write_cstr
                    r0 = 1
                    goto .ret
                end

                // Positional path|dir
                mem64[stack + frame.root_p] = s_cur
                s_i += 1
            end

            // Parse targets (default: host ABI)
            a0 = mem64[stack + frame.tgt_csv]
            if a0 ~= 0 then
                addr_stack @a1, frame.tgts
                invoke parse_test_targets
                if r0 == 0 then
                    a0 = 2
                    addr.near @a1, ht_s_bad_tgt
                    invoke sys.write_cstr
                    r0 = 1
                    goto .ret
                end
                mem64[stack + frame.n_tgts] = r0
            else
                t0 = HT_HOST_ABI
                addr_stack @a0, frame.tgts
                mem64[a0] = t0
                t0 = 1
                mem64[stack + frame.n_tgts] = t0
            end

            // Resolve default root path (`tests` if dir exists else `.`)
            a0 = mem64[stack + frame.root_p]
            if a0 == 0 then
                addr.near @a0, ht_s_tests
                invoke sys.is_dir
                if r0 ~= 0 then
                    addr.near @t0, ht_s_tests
                else
                    addr.near @t0, ht_s_dot
                end
                mem64[stack + frame.root_p] = t0
            end

            // Discover tests (directory recursive or single file)
            a0 = mem64[stack + frame.root_p]
            invoke sys.is_dir
            if r0 ~= 0 then
                a0 = mem64[stack + frame.root_p]
                a1 = mem64[stack + frame.flt_p]
                addr_stack @a2, frame.t_arr
                addr_stack @a3, frame.t_cnt
                addr_stack @a4, frame.t_cap
                a5 = 0
                invoke collect_hydro_tests
            else
                a0 = mem64[stack + frame.root_p]
                invoke sys.file_exists
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.root_p]
                    a1 = mem64[stack + frame.flt_p]
                    invoke has_substr
                    if r0 ~= 0 then
                        a0 = 8
                        invoke sys.alloc
                        t0 = mem64[stack + frame.root_p]
                        mem64[r0] = t0
                        mem64[stack + frame.t_arr] = r0
                        t0 = 1
                        mem64[stack + frame.t_cnt] = t0
                    end
                end
            end

            t0 = mem64[stack + frame.t_cnt]
            if t0 == 0 then
                a0 = 2
                addr.near @a1, ht_s_notests
                invoke sys.write_cstr
                r0 = 1
                goto .ret
            end

            // Locate <self> and <sapphire> executables
            addr_stack @a0, frame.self_buf
            a1 = 4096
            invoke sys.readlink_exe
            if r0 ~= 0 then
                addr_stack @t0, frame.self_buf
            else
                t0 = mem64[s_argv]
            end
            mem64[stack + frame.self_p] = t0

            a0 := t0
            addr_stack @a1, frame.sap_buf
            invoke resolve_sapphire_exe
            mem64[stack + frame.sap_p] = r0

            invoke sys.getpid
            r0 &= 0xffff
            mem64[stack + frame.pid16] = r0

            // Execute each discovered test across each target ABI
            s_i = 0
        .file_lp:
            t0 = mem64[stack + frame.t_cnt]
            if s_i >=u t0 then
                goto .summary
            end
                a0 = mem64[stack + frame.t_arr]
                t0 = mem64[a0 + s_i * 8]
                mem64[stack + frame.cur_file] = t0

                s_ti = 0
            .tgt_lp:
                t0 = mem64[stack + frame.n_tgts]
                if s_ti >=u t0 then
                    goto .next_file
                end
                    addr_stack @a0, frame.tgts
                    t0 = mem64[a0 + s_ti * 8]
                    mem64[stack + frame.cur_abi] = t0
                    a0 := t0
                    invoke abi_name_cstr
                    mem64[stack + frame.cur_aname] = r0

                    // Format temp paths: /tmp/hydro_test_<pid16>_<fi16>_<ti>.{asm,bin}
                    addr_stack @a0, frame.asm_buf
                    a1 = mem64[stack + frame.pid16]
                    a2 := s_i
                    a2 &= 0xffff
                    a3 := s_ti
                    addr.near @a4, ht_s_asm_suf
                    invoke fmt_tmp_path

                    addr_stack @a0, frame.bin_buf
                    a1 = mem64[stack + frame.pid16]
                    a2 := s_i
                    a2 &= 0xffff
                    a3 := s_ti
                    addr.near @a4, ht_s_bin_suf
                    invoke fmt_tmp_path

                    // Step 1: <self> compile -t <abi> <file> -o <tmp.asm>
                    addr_stack @a1, frame.cargv
                    t0 = mem64[stack + frame.self_p]
                    mem64[a1] = t0
                    addr.near @t0, ht_s_compile
                    mem64[a1 + 8] = t0
                    addr.near @t0, ht_s_t
                    mem64[a1 + 16] = t0
                    t0 = mem64[stack + frame.cur_aname]
                    mem64[a1 + 24] = t0
                    t0 = mem64[stack + frame.cur_file]
                    mem64[a1 + 32] = t0
                    addr.near @t0, ht_s_o
                    mem64[a1 + 40] = t0
                    addr_stack @t0, frame.asm_buf
                    mem64[a1 + 48] = t0
                    t0 = 0
                    mem64[a1 + 56] = t0

                    a0 = mem64[stack + frame.self_p]
                    invoke sys.spawn_wait
                    if r0 ~= 0 then
                        a0 = 1
                        addr.near @a1, ht_s_fail
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_aname]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_sp2
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_file]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_cmp_fail
                        invoke sys.write_cstr
                        t0 = mem64[stack + frame.n_fail]
                        t0 += 1
                        mem64[stack + frame.n_fail] = t0
                        goto .cleanup
                    end

                    // Step 2: <sapphire> build --target <abi> <tmp.asm> -o <tmp.bin> + chmod 0755
                    addr_stack @a1, frame.cargv
                    t0 = mem64[stack + frame.sap_p]
                    mem64[a1] = t0
                    addr.near @t0, ht_s_build
                    mem64[a1 + 8] = t0
                    addr.near @t0, ht_s_target
                    mem64[a1 + 16] = t0
                    t0 = mem64[stack + frame.cur_aname]
                    mem64[a1 + 24] = t0
                    addr_stack @t0, frame.asm_buf
                    mem64[a1 + 32] = t0
                    addr.near @t0, ht_s_o
                    mem64[a1 + 40] = t0
                    addr_stack @t0, frame.bin_buf
                    mem64[a1 + 48] = t0
                    t0 = 0
                    mem64[a1 + 56] = t0

                    a0 = mem64[stack + frame.sap_p]
                    invoke sys.spawn_wait
                    if r0 ~= 0 then
                        a0 = 1
                        addr.near @a1, ht_s_fail
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_aname]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_sp2
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_file]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_bld_fail
                        invoke sys.write_cstr
                        t0 = mem64[stack + frame.n_fail]
                        t0 += 1
                        mem64[stack + frame.n_fail] = t0
                        goto .cleanup
                    end

                    addr_stack @a0, frame.bin_buf
                    invoke sys.chmod_exec

                    // Step 3: Execute natively or via QEMU
                    t0 = mem64[stack + frame.cur_abi]
                    if t0 == HT_HOST_ABI then
                        addr_stack @a1, frame.cargv
                        addr_stack @t0, frame.bin_buf
                        mem64[a1] = t0
                        t0 = 0
                        mem64[a1 + 8] = t0
                        addr_stack @a0, frame.bin_buf
                        invoke sys.spawn_wait
                    else
                        t1 = HT_HOST_LINUX
                        if t1 == 0 then
                            goto .do_skip
                        end
                        a0 = mem64[stack + frame.cur_abi]
                        a1 = mem64[stack + frame.qemu_p]
                        invoke detect_qemu
                        if r0 == 0 then
                            goto .do_skip
                        end
                        addr_stack @a1, frame.cargv
                        mem64[a1] = r0
                        addr_stack @t0, frame.bin_buf
                        mem64[a1 + 8] = t0
                        t0 = 0
                        mem64[a1 + 16] = t0
                        a0 := r0
                        invoke sys.spawn_wait
                    end

                    if r0 == 0 then
                        a0 = 1
                        addr.near @a1, ht_s_pass
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_aname]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_sp2
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_file]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_nl
                        invoke sys.write_cstr
                        t0 = mem64[stack + frame.n_pass]
                        t0 += 1
                        mem64[stack + frame.n_pass] = t0
                    else
                        s_cur := r0
                        a0 = 1
                        addr.near @a1, ht_s_fail
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_aname]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_sp2
                        invoke sys.write_cstr
                        a0 = 1
                        a1 = mem64[stack + frame.cur_file]
                        invoke sys.write_cstr
                        a0 = 1
                        addr.near @a1, ht_s_rc_pre
                        invoke sys.write_cstr
                        if s_cur <s 0 then
                            a0 = 1
                            addr.near @a1, ht_s_minus
                            invoke sys.write_cstr
                            a1 = 0
                            a1 -= s_cur
                        else
                            a1 := s_cur
                        end
                        a0 = 1
                        invoke sys.write_u64_fd
                        a0 = 1
                        addr.near @a1, ht_s_rc_suf
                        invoke sys.write_cstr
                        t0 = mem64[stack + frame.n_fail]
                        t0 += 1
                        mem64[stack + frame.n_fail] = t0
                    end
                    goto .cleanup

                .do_skip:
                    a0 = 1
                    addr.near @a1, ht_s_skip
                    invoke sys.write_cstr
                    a0 = 1
                    a1 = mem64[stack + frame.cur_aname]
                    invoke sys.write_cstr
                    a0 = 1
                    addr.near @a1, ht_s_sp2
                    invoke sys.write_cstr
                    a0 = 1
                    a1 = mem64[stack + frame.cur_file]
                    invoke sys.write_cstr
                    a0 = 1
                    addr.near @a1, ht_s_no_run
                    invoke sys.write_cstr
                    t0 = mem64[stack + frame.n_skip]
                    t0 += 1
                    mem64[stack + frame.n_skip] = t0

                .cleanup:
                    t0 = mem64[stack + frame.keep_tmp]
                    if t0 == 0 then
                        addr_stack @a0, frame.asm_buf
                        invoke sys.unlink_file
                        addr_stack @a0, frame.bin_buf
                        invoke sys.unlink_file
                    end
                    s_ti += 1
                    goto .tgt_lp
                .next_file:
                s_i += 1
                goto .file_lp

        .summary:
            a0 = 1
            addr.near @a1, ht_s_sum1
            invoke sys.write_cstr
            a0 = 1
            a1 = mem64[stack + frame.n_pass]
            invoke sys.write_u64_fd
            a0 = 1
            addr.near @a1, ht_s_sum2
            invoke sys.write_cstr
            a0 = 1
            a1 = mem64[stack + frame.n_fail]
            invoke sys.write_u64_fd
            a0 = 1
            addr.near @a1, ht_s_sum3
            invoke sys.write_cstr
            a0 = 1
            a1 = mem64[stack + frame.n_skip]
            invoke sys.write_u64_fd
            a0 = 1
            addr.near @a1, ht_s_sum4
            invoke sys.write_cstr

            t0 = mem64[stack + frame.n_fail]
            if t0 == 0 then
                r0 = 0
            else
                r0 = 1
            end
        .ret:
        end
        ret
    end

contract _enable_graph
	inputs state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_enable_graph:
	do
		let a0 @ abi.arg0, result @ abi.ret0
		frame save abi.lr, align 16
			result = mem64[state + defs.State.graph]
			if result == 0 then
				a0 = defs.Graph.SIZE
				invoke sys.alloc
				mem64[state + defs.State.graph] = result
			end
		end
		ret
	end

// ---- CLI Entry ----

align 4
// host_main(arg0=argc, arg1=argv) -> ret0=exit_code
host_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, idx @ abi.s2, cur_arg @ abi.s3, root @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_p: u64, out_p: u64, abi_mode: u64, cmd_mode: u64, ver_toml: u64, reproducible: u64, mt_old: u64, mt_new: u64, mt_cnt: u64, plan_paths: u64[4], fe_req: u8[defs.HydroCompileReq.SIZE], fe_res: u8[defs.HydroCompileRes.SIZE]), align 16
            s_argc = a0
            s_argv = a1

            // Initialize local CLI state
            a0 = 0
            mem64[stack + frame.src_p] = a0
            mem64[stack + frame.out_p] = a0
            mem64[stack + frame.abi_mode] = a0
            mem64[stack + frame.cmd_mode] = a0
            mem64[stack + frame.ver_toml] = a0
            mem64[stack + frame.reproducible] = a0
            mem64[state + defs.State.plan_path] = a0

            // Require at least 1 argument after program name
            if s_argc <s 2 then
                a0 = 2
                addr.near @a1, .s_usage
                invoke sys.write_cstr
                r0 = 1
                goto .done
            end

            // Parse subcommand or --help / -h
            cur_arg = mem64[s_argv + 8]
            a0 = cur_arg
            addr.near @a1, .s_flag_help
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = 1
                addr.near @a1, .s_usage
                invoke sys.write_cstr
                r0 = 0
                goto .done
            end
            a0 = cur_arg
            addr.near @a1, .s_flag_h
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = 1
                addr.near @a1, .s_usage
                invoke sys.write_cstr
                r0 = 0
                goto .done
            end

            // Dispatch `hydro test` subcommand directly
            a0 = cur_arg
            addr.near @a1, .s_cmd_test
            invoke cstr_eq
            if r0 ~= 0 then
                a0 := s_argc
                a1 := s_argv
                invoke run_test_cmd
                goto .done
            end

            a0 := cur_arg
            addr.near @a1, .s_cmd_build
            invoke cstr_eq
            if r0 ~= 0 then
                invoke _enable_graph
                t0 = 1
                mem64[r0 + defs.Graph.executable] = t0
                t0 = HT_HOST_ABI
                mem64[stack + frame.abi_mode] = t0
                addr.near @cur_arg, .s_cmd_compile
            end
            a0 = cur_arg
            addr.near @a1, .s_cmd_compile
            invoke cstr_eq
            if r0 ~= 0 then
                a0 = defs.CMD_COMPILE
                mem64[stack + frame.cmd_mode] = a0
            else
                a0 = cur_arg
                addr.near @a1, .s_cmd_lex
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = defs.CMD_LEX
                    mem64[stack + frame.cmd_mode] = a0
                else
                    a0 = cur_arg
                    addr.near @a1, .s_cmd_parse
                    invoke cstr_eq
                    if r0 ~= 0 then
                        a0 = defs.CMD_PARSE
                        mem64[stack + frame.cmd_mode] = a0
                    else
                        a0 = cur_arg
                        addr.near @a1, .s_cmd_check
                        invoke cstr_eq
                        if r0 ~= 0 then
                            a0 = defs.CMD_CHECK
                            mem64[stack + frame.cmd_mode] = a0
                        else
                            a0 = cur_arg
                            addr.near @a1, .s_cmd_api
                            invoke cstr_eq
                            if r0 ~= 0 then
                                a0 = defs.CMD_API
                                mem64[stack + frame.cmd_mode] = a0
                            else
                                a0 = cur_arg
                                addr.near @a1, .s_cmd_version
                                invoke cstr_eq
                                if r0 == 0 then
                                    a0 = cur_arg
                                    addr.near @a1, .s_flag_version
                                    invoke cstr_eq
                                end
                                if r0 == 0 then
                                    a0 = cur_arg
                                    addr.near @a1, .s_flag_V
                                    invoke cstr_eq
                                end
                                if r0 ~= 0 then
                                    a0 = defs.CMD_VERSION
                                    mem64[stack + frame.cmd_mode] = a0
                                else
                                    a0 = 2
                                    addr.near @a1, .s_err_cmd
                                    invoke sys.write_cstr
                                    a0 = 2
                                    addr.near @a1, .s_usage
                                    invoke sys.write_cstr
                                    r0 = 1
                                    goto .done
                                end
                            end
                        end
                    end
                end
            end

            // Parse remaining CLI arguments (argv[2..argc-1])
            idx = 2
            while idx <s s_argc do
                cur_arg = mem64[s_argv + idx * 8]

                // -h / --help anywhere
                a0 = cur_arg
                addr.near @a1, .s_flag_help
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = 1
                    addr.near @a1, .s_usage
                    invoke sys.write_cstr
                    r0 = 0
                    goto .done
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_h
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = 1
                    addr.near @a1, .s_usage
                    invoke sys.write_cstr
                    r0 = 0
                    goto .done
                end

                // -o / --output / --output=<file>
                a0 = cur_arg
                addr.near @a1, .s_flag_o
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_output
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 == defs.CMD_CHECK then
                        a0 = 2
                        addr.near @a1, .s_err_o_check
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_o_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = mem64[s_argv + idx * 8]
                    mem64[stack + frame.out_p] = a0
                    idx += 1
                    continue
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_output_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    cur_arg = r0
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 == defs.CMD_CHECK then
                        a0 = 2
                        addr.near @a1, .s_err_o_check
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    mem64[stack + frame.out_p] = cur_arg
                    idx += 1
                    continue
                end

                // -t / --target / --target=<portable|aapcs64|sysv_x64>
                a0 = cur_arg
                addr.near @a1, .s_flag_t
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_target
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        if a0 ~= defs.CMD_CHECK then
                            a0 = 2
                            addr.near @a1, .s_err_target_cmd
                            invoke sys.write_cstr
                            r0 = 1
                            goto .done
                        end
                    end
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_target_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    cur_arg = mem64[s_argv + idx * 8]
                    r0 = 1
                else
                    a0 = cur_arg
                    addr.near @a1, .s_flag_target_eq
                    invoke cstr_prefix
                    if r0 ~= 0 then
                        cur_arg = r0
                    end
                end
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        if a0 ~= defs.CMD_CHECK then
                            a0 = 2
                            addr.near @a1, .s_err_target_cmd
                            invoke sys.write_cstr
                            r0 = 1
                            goto .done
                        end
                    end
                    a0 = cur_arg
                    addr.near @a1, .s_abi_aapcs64
                    invoke cstr_eq
                    if r0 ~= 0 then
                        a0 = defs.ABI_AAPCS64
                        mem64[stack + frame.abi_mode] = a0
                    else
                        a0 = cur_arg
                        addr.near @a1, .s_abi_sysv_x64
                        invoke cstr_eq
                        if r0 ~= 0 then
                            a0 = defs.ABI_SYSV_X64
                            mem64[stack + frame.abi_mode] = a0
                        else
                            a0 = cur_arg
                            addr.near @a1, .s_abi_portable
                            invoke cstr_eq
                            if r0 ~= 0 then
                                a0 = defs.ABI_PORTABLE
                                mem64[stack + frame.abi_mode] = a0
                            else
                                a0 = cur_arg
                                addr.near @a1, .s_abi_darwin_a64
                                invoke cstr_eq
                                if r0 ~= 0 then
                                    a0 = defs.ABI_DARWIN_A64
                                    mem64[stack + frame.abi_mode] = a0
                                else
                                    a0 = cur_arg
                                    addr.near @a1, .s_abi_win64_x64
                                    invoke cstr_eq
                                    if r0 ~= 0 then
                                        a0 = defs.ABI_WIN64_X64
                                        mem64[stack + frame.abi_mode] = a0
                                    else
                                        a0 = cur_arg
                                        addr.near @a1, .s_abi_win64_a64
                                        invoke cstr_eq
                                        if r0 ~= 0 then
                                            a0 = defs.ABI_WIN64_A64
                                            mem64[stack + frame.abi_mode] = a0
                                        else
                                            a0 = cur_arg
                                            addr.near @a1, .s_abi_darwin_x64
                                            invoke cstr_eq
                                            if r0 ~= 0 then
                                                a0 = defs.ABI_DARWIN_X64
                                                mem64[stack + frame.abi_mode] = a0
                                            else
                                                a0 = 2
                                                addr.near @a1, .s_err_target_val
                                                invoke sys.write_cstr
                                                r0 = 1
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    idx += 1
                    continue
                end

                // -I <dir>, -I<dir>, --include <dir>, --include=<dir>
                a0 = cur_arg
                addr.near @a1, .s_flag_I
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_include
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_I_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    cur_arg = mem64[s_argv + idx * 8]
                    r0 = 1
                else
                    a0 = cur_arg
                    addr.near @a1, .s_flag_include_eq
                    invoke cstr_prefix
                    if r0 ~= 0 then
                        cur_arg = r0
                    else
                        a0 = cur_arg
                        addr.near @a1, .s_flag_I
                        invoke cstr_prefix
                        if r0 ~= 0 then
                            a1 = mem8[r0]
                            if a1:32 ~= 0 then
                                cur_arg = r0
                            else
                                r0 = 0
                            end
                        end
                    end
                end
                if r0 ~= 0 then
					t0 = mem64[state + defs.State.graph]
					if t0 ~= 0 then
						t0 = mem64[t0 + defs.Graph.executable]
						if t0 ~= 0 then
							a0 := cur_arg
							invoke sys.is_dir
							if r0 == 0 then
								goto .bad_include
							end
						end
					end
                    a0 = mem64[state + defs.State.inc_len]
                    a1 = mem64[state + defs.State.inc_cap]
                    if a0 >=u a1 then
                        // Geometrically grow State.inc_dirs (no arbitrary -I cap)
                        a2 := a1
                        if a2 == 0 then
                            a2 = defs.INC_INIT_CAP
                        else
                            a2 <<= 1
                        end
                        mem64[state + defs.State.inc_cap] = a2
                        a0 := a2
                        a0 <<= 3
                        invoke sys.alloc
                        a2 := r0
                        a3 = mem64[state + defs.State.inc_dirs]
                        a1 = mem64[state + defs.State.inc_len]
                        t0 = 0
                        while t0 <u a1 do
                            t1 := t0
                            t1 <<= 3
                            a0 = mem64[a3 + t1]
                            mem64[a2 + t1] = a0
                            t0 += 1
                        end
                        mem64[state + defs.State.inc_dirs] = a2
                    end
                    a0 = mem64[state + defs.State.inc_len]
                    a1 := a0
                    a1 <<= 3
                    a2 = mem64[state + defs.State.inc_dirs]
                    mem64[a2 + a1] = cur_arg
                    a0 += 1
                    mem64[state + defs.State.inc_len] = a0
                    idx += 1
                    continue
                end

                // -S <dir>, --std <dir>, --std=<dir>
                a0 = cur_arg
                addr.near @a1, .s_flag_S
                invoke cstr_eq
                if r0 == 0 then
                    a0 = cur_arg
                    addr.near @a1, .s_flag_std
                    invoke cstr_eq
                end
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_S_arg
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    cur_arg = mem64[s_argv + idx * 8]
                    mem64[state + defs.State.std_dir] = cur_arg
                    idx += 1
                    continue
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_std_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    mem64[state + defs.State.std_dir] = r0
                    idx += 1
                    continue
                end

                // --toml (valid for version)
                a0 = cur_arg
                addr.near @a1, .s_flag_toml
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_VERSION then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = 1
                    mem64[stack + frame.ver_toml] = a0
                    idx += 1
                    continue
                end

                a0 := cur_arg
                addr.near @a1, .s_graph
                invoke cstr_eq
                if r0 ~= 0 then
                    invoke _enable_graph
                    t0 = 1
                    mem64[r0 + defs.Graph.enabled] = t0
                    idx += 1
                    continue
                end
                a0 := cur_arg
                addr.near @a1, .s_out_dir
                invoke cstr_eq
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        goto .bad_graph
                    end
                    invoke _enable_graph
                    t0 = mem64[r0 + defs.Graph.directory]
                    if t0 ~= 0 then
                        goto .bad_graph
                    end
                    t0 = mem64[s_argv + idx * 8]
                    mem64[r0 + defs.Graph.directory] = t0
                    idx += 1
                    continue
                end
				a0 := cur_arg
				addr.near @a1, .s_entry
				invoke cstr_eq
				if r0 ~= 0 then
					idx += 1
					if idx >=s s_argc then
						goto .bad_graph
					end
					invoke _enable_graph
					t0 = mem64[r0 + defs.Graph.executable]
					if t0 == 0 then
						goto .bad_graph
					end
					t0 = mem64[r0 + defs.Graph.entry_name]
					if t0 ~= 0 then
						goto .bad_graph
					end
					t0 = mem64[s_argv + idx * 8]
					t1 = mem8[t0]
					if t1 == 0 then
						goto .bad_graph
					end
					mem64[r0 + defs.Graph.entry_name] = t0
					idx += 1
					continue
				end
				a0 := cur_arg
				addr.near @a1, .s_opt
				invoke cstr_eq
				if r0 ~= 0 then
					idx += 1
					if idx >=s s_argc then
						goto .bad_opt
					end
					cur_arg = mem64[s_argv + idx * 8]
					a0 := cur_arg
					addr.near @a1, .s_none
					invoke cstr_eq
					if r0 == 0 then
						a0 := cur_arg
						addr.near @a1, .s_safe
						invoke cstr_eq
					end
					if r0 == 0 then
						a0 := cur_arg
						addr.near @a1, .s_max
						invoke cstr_eq
					end
					if r0 == 0 then
						goto .bad_opt
					end
					invoke _enable_graph
					t0 = mem64[r0 + defs.Graph.executable]
					if t0 == 0 then
						goto .bad_opt
					end
					mem64[r0 + defs.Graph.optimization] = cur_arg
					idx += 1
					continue
				end
				a0 := cur_arg
				addr.near @a1, .s_symbols
				invoke cstr_eq
				if r0 ~= 0 then
					idx += 1
					if idx >=s s_argc then
						goto .bad_symbols
					end
					invoke _enable_graph
					t0 = mem64[r0 + defs.Graph.executable]
					if t0 == 0 then
						goto .bad_symbols
					end
					cur_arg = mem64[s_argv + idx * 8]
					t0 = mem8[cur_arg]
					if t0 == 0 then
						goto .bad_symbols
					end
					if t0 == '-' then
						goto .bad_symbols
					end
					mem64[r0 + defs.Graph.symbols] = cur_arg
					idx += 1
					continue
				end
				a0 := cur_arg
				addr.near @a1, .s_link_report
				invoke cstr_eq
				if r0 ~= 0 then
					idx += 1
					if idx >=s s_argc then
						goto .bad_graph
					end
					invoke _enable_graph
					t0 = mem64[r0 + defs.Graph.report]
					if t0 ~= 0 then
						goto .bad_graph
					end
					t0 = mem64[s_argv + idx * 8]
					mem64[r0 + defs.Graph.report] = t0
					idx += 1
					continue
				end
                a0 := cur_arg
                addr.near @a1, .s_no_cache
                invoke cstr_eq
                if r0 ~= 0 then
                    invoke _enable_graph
                    t0 = 1
                    mem64[r0 + defs.Graph.bypass] = t0
                    idx += 1
                    continue
                end
                a0 := cur_arg
                addr.near @a1, .s_explain
                invoke cstr_eq
                if r0 ~= 0 then
                    invoke _enable_graph
                    t0 = 1
                    mem64[r0 + defs.Graph.explain] = t0
                    idx += 1
                    continue
                end
                a0 := cur_arg
                addr.near @a1, .s_prune
                invoke cstr_eq
                if r0 ~= 0 then
                    invoke _enable_graph
                    t0 = 1
                    mem64[r0 + defs.Graph.prune] = t0
                    idx += 1
                    continue
                end

                // --reproducible (deterministic canonical @hydro-tool BLAKE3 across hosts)
                a0 = cur_arg
                addr.near @a1, .s_flag_repro
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = 1
                    mem64[stack + frame.reproducible] = a0
                    idx += 1
                    continue
                end

                // --plan <file>
                a0 = cur_arg
                addr.near @a1, .s_flag_plan
                invoke cstr_eq
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        goto .bad_plan
                    end
                    t0 := idx
                    t0 <<= 3
                    a0 = mem64[s_argv + t0]
                else
                    a0 = cur_arg
                    addr.near @a1, .s_flag_plan_eq
                    invoke cstr_prefix
                    a0 := r0
                end
                if a0 ~= 0 then
                    t0 = mem64[stack + frame.cmd_mode]
                    if t0 ~= defs.CMD_COMPILE then
                        goto .bad_plan
                    end
                    t0 = mem64[state + defs.State.plan_path]
                    if t0 ~= 0 then
                        goto .bad_plan
                    end
                    mem64[state + defs.State.plan_path] = a0
                    idx += 1
                    continue
                end

                // -MF <depfile> (emit Make dependency file)
                a0 = cur_arg
                addr.near @a1, .s_flag_MF
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    t0 = idx
                    t0 <<= 3
                    a0 = mem64[s_argv + t0]
                    mem64[state + defs.State.dep_path] = a0
                    idx += 1
                    continue
                end

                // -MT <target> (override Make depfile target name)
                a0 = cur_arg
                addr.near @a1, .s_flag_MT
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = mem64[stack + frame.cmd_mode]
                    if a0 ~= defs.CMD_COMPILE then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    t0 = idx
                    t0 <<= 3
                    cur_arg = mem64[s_argv + t0]
                    t0 = mem64[state + defs.State.dep_target]
                    if t0 == 0 then
                        // First -MT: heap table [count=1, target_ptr]
                        a0 = 16
                        invoke sys.alloc
                        t0 = 1
                        mem64[r0] = t0
                        mem64[r0 + 8] = cur_arg
                        mem64[state + defs.State.dep_target] = r0
                    else
                        // Subsequent -MT: grow [count, ptr...] table by one target
                        mem64[stack + frame.mt_old] = t0
                        t0 = mem64[t0]
                        mem64[stack + frame.mt_cnt] = t0
                        t0 += 2
                        t0 <<= 3
                        a0 := t0
                        invoke sys.alloc
                        mem64[stack + frame.mt_new] = r0
                        t0 = 0
                        t1 = mem64[stack + frame.mt_cnt]
                        t1 += 1
                        while t0 <u t1 do
                            a0 := t0
                            a0 <<= 3
                            a1 = mem64[stack + frame.mt_old]
                            a1 += a0
                            a2 = mem64[a1]
                            a3 = mem64[stack + frame.mt_new]
                            a3 += a0
                            mem64[a3] = a2
                            t0 += 1
                        end
                        a0 = mem64[stack + frame.mt_new]
                        t0 = mem64[stack + frame.mt_cnt]
                        t0 += 1
                        mem64[a0] = t0
                        t1 := t0
                        t1 <<= 3
                        a0 += t1
                        mem64[a0] = cur_arg
                        a0 = mem64[stack + frame.mt_new]
                        mem64[state + defs.State.dep_target] = a0
                    end
                    idx += 1
                    continue
                end

                // --json
                a0 = cur_arg
                addr.near @a1, .s_flag_json
                invoke cstr_eq
                if r0 ~= 0 then
                    a0 = 1
                    mem64[state + defs.State.json_mode] = a0
                    idx += 1
                    continue
                end

                // --filter <SUBSTR> / --filter=<SUBSTR>
                a0 = cur_arg
                addr.near @a1, .s_flag_filter
                invoke cstr_eq
                if r0 ~= 0 then
                    idx += 1
                    if idx >=s s_argc then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                    a0 = mem64[s_argv + idx * 8]
                    mem64[state + defs.State.filter_str] = a0
                    idx += 1
                    continue
                end
                a0 = cur_arg
                addr.near @a1, .s_flag_filter_eq
                invoke cstr_prefix
                if r0 ~= 0 then
                    mem64[state + defs.State.filter_str] = r0
                    idx += 1
                    continue
                end

                // Reject unknown options starting with '-' (allow standalone '-' for stdin)
                a0 = mem8[cur_arg]
                if a0:32 == 45 then
                    a0 = mem8[cur_arg + 1]
                    if a0:32 ~= 0 then
                        a0 = 2
                        addr.near @a1, .s_err_opt
                        invoke sys.write_cstr
                        r0 = 1
                        goto .done
                    end
                end

                // Positional input file (disallowed for version)
                a0 = mem64[stack + frame.cmd_mode]
                if a0 == defs.CMD_VERSION then
                    a0 = 2
                    addr.near @a1, .s_err_extra
                    invoke sys.write_cstr
                    r0 = 1
                    goto .done
                end
                a0 = mem64[stack + frame.src_p]
                if a0 ~= 0 then
                    a0 = 2
                    addr.near @a1, .s_err_extra
                    invoke sys.write_cstr
                    r0 = 1
                    goto .done
                end
                mem64[stack + frame.src_p] = cur_arg
                idx += 1
            end

            t0 = mem64[state + defs.State.graph]
            if t0 ~= 0 then
                a0 = mem64[stack + frame.cmd_mode]
                if a0 ~= defs.CMD_COMPILE then
                    goto .bad_graph
                end
            end
            // Dispatch 0-input version subcommand
            a0 = mem64[stack + frame.cmd_mode]
            if a0 == defs.CMD_VERSION then
                a1 = mem64[stack + frame.out_p]
                mem64[state + defs.State.out_path] = a1
                a0 = mem64[stack + frame.ver_toml]
                invoke run_version
                goto .done
            end

            // Require input file
            a0 = mem64[stack + frame.src_p]
            if a0 == 0 then
                a0 = 2
                addr.near @a1, .s_err_no_input
                invoke sys.write_cstr
                r0 = 1
                goto .done
            end

            // -MF with stdin requires an explicit real target (-o <file> or -MT)
            a0 = mem64[state + defs.State.dep_path]
            if a0 ~= 0 then
                a0 = mem64[state + defs.State.dep_target]
                if a0 == 0 then
                    a0 = mem64[stack + frame.src_p]
                    t0:32 = mem8[a0]
                    if t0:32 == '-' then
                        t0:32 = mem8[a0 + 1]
                        if t0:32 == 0 then
                            a0 = mem64[stack + frame.out_p]
                            if a0 == 0 then
                                goto .mf_stdin_bad
                            end
                            t0:32 = mem8[a0]
                            if t0:32 == '-' then
                                t0:32 = mem8[a0 + 1]
                                if t0:32 == 0 then
                                    goto .mf_stdin_bad
                                end
                            end
                        end
                    end
                end
            end
            goto .mf_stdin_ok
        .mf_stdin_bad:
            a0 = 2
            addr.near @a1, .s_err_mf_stdin
            invoke sys.write_cstr
            r0 = 1
            goto .done
        .mf_stdin_ok:

            // Store CLI configuration into global State
            a0 = mem64[stack + frame.src_p]
            mem64[state + defs.State.src_path] = a0
            a1 = mem64[stack + frame.out_p]
            mem64[state + defs.State.out_path] = a1
            a1 = mem64[stack + frame.abi_mode]
            mem64[state + defs.State.target_abi] = a1
            a1 = mem64[stack + frame.cmd_mode]
            mem64[state + defs.State.cmd_mode] = a1
            a1 = mem64[stack + frame.reproducible]
            mem64[state + defs.State.reproducible] = a1
            t0 = mem64[state + defs.State.graph]
            if t0 ~= 0 then
                invoke graph.configure
                if r0 == 0 then
                    goto .bad_graph
                end
            end
            t0 = mem64[state + defs.State.plan_path]
            if t0 ~= 0 then
                addr_stack @a0, frame.plan_paths
                invoke _validate_plan_paths
                if r0 == 0 then
                    r0 = 1
                    goto .done
                end
            end

			a0 = mem64[state + defs.State.src_path]
			t0 = mem8[a0]
			if t0 ~= '/' then
				invoke sys.parent_depth
				mem64[state + defs.State.parent_depth] = r0
			end

            // Auto-discover std/ relative to hydro binary if -S/--std was not provided
            invoke discover_std

            // Read input source file
            a0 = mem64[state + defs.State.src_path]
            invoke sys.read_file
            if r0 == 0 then
                a0 = 2
                addr.near @a1, .s_err_read
                invoke sys.write_cstr
                a0 = 1
                mem64[state + defs.State.err_cnt] = a0
                a0 = 0
                mem64[state + defs.State.last_err_line] = a0
                addr.near @a0, .s_err_read_msg
                mem64[state + defs.State.last_err_msg] = a0
                goto .fail_stage
            end
            mem64[state + defs.State.src_ptr] = r0
            mem64[state + defs.State.src_len] = r1

            // Populate immutable frontend request from CLI state and invoke reusable frontend
            t0 = mem64[state + defs.State.src_path]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.src_path] = t0
            mem64[stack + frame.fe_req + defs.HydroCompileReq.src_ptr] = r0
            mem64[stack + frame.fe_req + defs.HydroCompileReq.src_len] = r1
            t0 = mem64[state + defs.State.target_abi]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.target_abi] = t0
            t0 = mem64[state + defs.State.cmd_mode]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.cmd_mode] = t0
            t0 = mem64[state + defs.State.reproducible]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.reproducible] = t0
            t0 = mem64[state + defs.State.std_dir]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.std_dir] = t0
            t0 = mem64[state + defs.State.inc_dirs]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.inc_dirs] = t0
            t0 = mem64[state + defs.State.inc_len]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.inc_len] = t0
            t0 = mem64[state + defs.State.parent_depth]
            mem64[stack + frame.fe_req + defs.HydroCompileReq.parent_depth] = t0
            t0 = 0
            mem64[stack + frame.fe_req + defs.HydroCompileReq.embedded_mode] = t0
            mem64[stack + frame.fe_req + defs.HydroCompileReq.diag_suppressed] = t0
            t0 = mem64[state + defs.State.graph]
            if t0 ~= 0 then
                t0 = 1
            end
            mem64[stack + frame.fe_req + defs.HydroCompileReq.stop_after_sema] = t0

            addr_stack @a0, frame.fe_req
            addr_stack @a1, frame.fe_res
            invoke frontend.compile_module
            if r0 ~= 0 then
                goto .fail_stage
            end
            root = mem64[stack + frame.fe_res + defs.HydroCompileRes.root_node]

            a0 = mem64[state + defs.State.cmd_mode]
            if a0 == defs.CMD_LEX then
                invoke write_output
                goto .done
            end
            if a0 == defs.CMD_PARSE then
                invoke write_output
                goto .done
            end
            if a0 == defs.CMD_CHECK then
                a0 = mem64[state + defs.State.json_mode]
                if a0 ~= 0 then
                    a0 = 1
                    invoke emit_check_json
                else
                    a0 = 1
                    addr.near @a1, .s_ok
                    invoke sys.write_cstr
                end
                r0 = 0
                goto .done
            end
            if a0 == defs.CMD_API then
                invoke run_hydro_api
                goto .done
            end

            t0 = mem64[state + defs.State.graph]
            if t0 ~= 0 then
                invoke graph.run
                goto .done
            end

            t0 = mem64[state + defs.State.plan_path]
            if t0 ~= 0 then
                addr_stack @cur_arg, frame.plan_paths
                idx = 8
                while idx <u 32 do
                    a0 = mem64[cur_arg + idx]
                    if a0 ~= 0 then
                        invoke sys.strlen
                        a1 := r0
                        a0 = mem64[cur_arg + idx]
                        invoke interop.lookup_mod_cache
                        if r0 ~= 0 then
                            a0 = 2
                            addr.near @a1, .s_err_plan_dep
                            invoke sys.write_cstr
                            r0 = 1
                            goto .done
                        end
                    end
                    idx += 8
                end
            end
            invoke write_output
            if r0 == 0 then
                invoke write_depfile
            end
            if r0 == 0 then
                invoke write_plan
            end
            goto .done

.bad_include:
			a0 = 2
			addr.near @a1, .s_err_include
			invoke sys.write_cstr
			a0 = 2
			a1 := cur_arg
			invoke sys.write_cstr
			addr.near @a1, .s_include_end
			goto .bad_option
.bad_opt:
			addr.near @a1, .s_err_mode
			goto .bad_option
.bad_symbols:
			addr.near @a1, .s_err_symbols
			goto .bad_option
.bad_graph:
            addr.near @a1, .s_err_graph
.bad_option:
			a0 = 2
            invoke sys.write_cstr
            r0 = 1
            goto .done

.bad_plan:
            a0 = 2
            addr.near @a1, .s_err_plan_arg
            invoke sys.write_cstr
            r0 = 1
            goto .done

.fail_stage:
            a0 = mem64[state + defs.State.json_mode]
            if a0 ~= 0 then
                a0 = 0
                invoke emit_check_json
            end
            r0 = 1

.done:
        end
        ret
    end

.s_flag_help:      byte "--help", 0
.s_flag_h:         byte "-h", 0
.s_flag_o:         byte "-o", 0
.s_flag_output:    byte "--output", 0
.s_flag_output_eq: byte "--output=", 0
.s_flag_t:         byte "-t", 0
.s_flag_target:    byte "--target", 0
.s_flag_target_eq: byte "--target=", 0
.s_flag_I:         byte "-I", 0
.s_flag_include:   byte "--include", 0
.s_flag_include_eq: byte "--include=", 0
.s_flag_S:         byte "-S", 0
.s_flag_std:       byte "--std", 0
.s_flag_std_eq:    byte "--std=", 0
.s_flag_toml:      byte "--toml", 0
.s_flag_json:      byte "--json", 0
.s_flag_filter:    byte "--filter", 0
.s_flag_filter_eq: byte "--filter=", 0
.s_flag_repro:     byte "--reproducible", 0
.s_flag_MF:        byte "-MF", 0
.s_flag_MT:        byte "-MT", 0
.s_flag_plan:      byte "--plan", 0
.s_flag_plan_eq:   byte "--plan=", 0
.s_flag_version:   byte "--version", 0
.s_flag_V:         byte "-V", 0
.s_cmd_compile:    byte "compile", 0
.s_cmd_build:      byte "build", 0
.s_graph:          byte "--graph", 0
.s_out_dir:        byte "--out-dir", 0
.s_no_cache:       byte "--no-cache", 0
.s_explain:        byte "--explain", 0
.s_prune:          byte "--prune", 0
.s_entry:          byte "--entry", 0
.s_link_report:    byte "--link-report", 0
.s_err_graph:      byte "hydro: expected compile --graph [--out-dir DIR] or build [--entry NAME] [-t sysv_x64|aapcs64] -o FILE with a named input\n", 0
.s_cmd_lex:        byte "lex", 0
.s_cmd_parse:      byte "parse", 0
.s_cmd_check:      byte "check", 0
.s_cmd_api:        byte "api", 0
.s_cmd_version:    byte "version", 0
.s_cmd_test:       byte "test", 0
.s_abi_aapcs64:    byte "aapcs64", 0
.s_abi_sysv_x64:   byte "sysv_x64", 0
.s_abi_portable:   byte "portable", 0
.s_abi_darwin_a64: byte "darwin_a64", 0
.s_abi_win64_x64:  byte "win64_x64", 0
.s_abi_win64_a64:  byte "win64_a64", 0
.s_abi_darwin_x64: byte "darwin_x64", 0
.s_ok:             byte "ok\n", 0
.s_err_cmd:        byte "hydro: unknown command\n", 0
.s_err_opt:        byte "hydro: unknown option\n", 0
.s_err_o_arg:      byte "hydro: missing argument for -o/--output\n", 0
.s_err_o_check:    byte "hydro: -o/--output is not valid for check\n", 0
.s_err_target_arg: byte "hydro: missing argument for -t/--target\n", 0
.s_err_target_cmd: byte "hydro: -t/--target is only valid for compile and check\n", 0
.s_err_target_val: byte "hydro: unknown -t/--target value (expected portable, aapcs64, sysv_x64, darwin_a64, darwin_x64, win64_x64, or win64_a64)\n", 0
.s_err_I_arg:      byte "hydro: missing argument for -I/--include\n", 0
.s_err_include: byte "hydro: missing or inaccessible -I/--include directory: ", 0
.s_include_end: byte 10, 0
.s_opt: byte "--opt", 0
.s_none: byte "none", 0
.s_safe: byte "safe", 0
.s_max: byte "max", 0
.s_symbols: byte "-g", 0
.s_err_mode: byte "hydro build: --opt requires none, safe or max\n", 0
.s_err_symbols: byte "hydro build: -g requires a Defogger output path\n", 0
.s_err_S_arg:      byte "hydro: missing argument for -S/--std\n", 0
.s_err_extra:      byte "hydro: unexpected extra argument\n", 0
.s_err_mf_stdin:   byte "hydro: -MF with stdin requires -o <output> or -MT <target>\n", 0
.s_err_plan_dep:   byte "hydro: --plan output collides with an imported module\n", 0
.s_err_plan_arg:   byte "hydro: expected hydro compile <input> -o <output> --plan <file>\n", 0
.s_err_no_input:   byte "hydro: missing input file\n", 0
.s_err_read:       byte "hydro: failed to read input file\n", 0
.s_err_read_msg:   byte "failed to read input file", 0
.s_usage:
    byte "Usage:\n"
    byte "  hydro compile <in.hydro> [-o, --output <out.asm>] [-t, --target portable|aapcs64|sysv_x64|darwin_a64|darwin_x64|win64_x64|win64_a64] [-I, --include <dir>] [-S, --std <dir>] [-MF <depfile>] [-MT <target>] [--plan <file>] [--reproducible]\n"
    byte "  hydro compile <in.hydro> --graph [--out-dir DIR] [-t TARGET] [--plan FILE] [--no-cache] [--explain]\n"
    byte "  hydro build   <in.hydro> [--entry NAME] [-t sysv_x64|aapcs64] -o FILE [-I DIR]... [--opt MODE] [-g FILE] [--out-dir DIR] [--plan FILE] [--link-report FILE] [--prune] [--no-cache] [--explain]\n"
	byte "    -I, --include <dir>  Repeatable in both stages: importing directory (including generated modules) first, then roots in order. std/ uses the standard library (-S).\n"
	byte "    --opt none|safe|max  Sapphire optimization mode (default: none)\n"
	byte "    -g <path>            Write a Defogger symbol sidecar for the executable\n"
    byte "  hydro lex     <in.hydro> [-o, --output <out>]\n"
    byte "  hydro parse   <in.hydro> [-o, --output <out>]\n"
    byte "  hydro check   <in.hydro|-> [--json] [-t, --target ...] [-I, --include <dir>] [-S, --std <dir>]\n"
    byte "  hydro api     <in.hydro|-> [--filter <SUBSTR>] [--json] [-I, --include <dir>] [-S, --std <dir>]\n"
    byte "  hydro version [--toml] [-S, --std <dir>]\n"
    byte "  hydro -h, --help\n", 0

align 4
// slice_has_substr_ci(arg0=ptr, arg1=len, arg2=needle_cstr_or_0) -> ret0=1/0
slice_has_substr_ci:
	do
		let ptr @ abi.arg0, len @ abi.arg1, ndl @ abi.arg2
		let i @ abi.arg3, j @ abi.arg4, idx @ abi.arg5
		let c1 @ abi.t0, c2 @ abi.t1, res @ abi.ret0
		if ndl == 0 then
			res = 1
			ret
		end
		c2:32 = mem8[ndl]
		if c2:32 == 0 then
			res = 1
			ret
		end
		i = 0
		while i <u len do
			j = 0
			while ptr == ptr do
				c2:32 = mem8[ndl + j]
				if c2:32 == 0 then
					res = 1
					ret
				end
				idx = i
				idx += j
				if idx >=u len then
					res = 0
					ret
				end
				c1:32 = mem8[ptr + idx]
				if c1:32 >=u 'A' then
					if c1:32 <=u 'Z' then
						c1 += 32
					end
				end
				if c2:32 >=u 'A' then
					if c2:32 <=u 'Z' then
						c2 += 32
					end
				end
				if c1:32 ~= c2:32 then
					break
				end
				j += 1
			end
			i += 1
		end
		res = 0
		ret
	end

align 4
// emit_check_json(arg0=ok_flag) — writes {"file":...,"ok":true|false,"errors":N,...}\n to stdout
emit_check_json:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let ok_f @ abi.s0
		frame save abi.lr, abi.s0, align 16
			ok_f = a0
			t0 = 0
			mem64[state + defs.State.out_len] = t0
			addr.near @a0, .hj_open
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.src_path]
			invoke sys.out_json_cstr
			addr.near @a0, .hj_ok
			invoke sys.out_cstr
			if ok_f ~= 0 then
				addr.near @a0, .hj_true
			else
				addr.near @a0, .hj_false
			end
			invoke sys.out_cstr
			addr.near @a0, .hj_errs
			invoke sys.out_cstr
			a0 = mem64[state + defs.State.err_cnt]
			invoke sys.out_u64
			if ok_f == 0 then
				t0 = mem64[state + defs.State.last_err_msg]
				if t0 ~= 0 then
					addr.near @a0, .hj_eline
					invoke sys.out_cstr
					a0 = mem64[state + defs.State.last_err_line]
					invoke sys.out_u64
					addr.near @a0, .hj_emsg
					invoke sys.out_cstr
					a0 = mem64[state + defs.State.last_err_msg]
					invoke sys.out_json_cstr
				end
			end
			addr.near @a0, .hj_end
			invoke sys.out_cstr
			a0 = 1
			a1 = mem64[state + defs.State.out_buf]
			a2 = mem64[state + defs.State.out_len]
			invoke sys.write_fd
		end
		ret
	end
.hj_open:  byte "{\"file\":", 0
.hj_ok:    byte ",\"ok\":", 0
.hj_true:  byte "true", 0
.hj_false: byte "false", 0
.hj_errs:  byte ",\"errors\":", 0
.hj_eline: byte ",\"error_line\":", 0
.hj_emsg:  byte ",\"error_message\":", 0
.hj_end:   byte "}\n", 0

align 4
// run_hydro_api() -> ret0=0 — dumps typed top-level Hydro symbols from sema Sym/TypeDesc tables
run_hydro_api:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let idx @ abi.s0, cnt @ abi.s1, symp @ abi.s2, is_j @ abi.s3, any @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flt: u64, kind: u64, td: u64, fsid: u64, fsp: u64, fany: u64), align 16
			is_j = mem64[state + defs.State.json_mode]
			t0 = mem64[state + defs.State.filter_str]
			mem64[stack + frame.flt] = t0
			t0 = 0
			mem64[state + defs.State.out_len] = t0
			any = 0

			if is_j ~= 0 then
				addr.near @a0, .ha_j_open
				invoke sys.out_cstr
				a0 = mem64[state + defs.State.src_path]
				invoke sys.out_json_cstr
				addr.near @a0, .ha_j_items
				invoke sys.out_cstr
			else
				addr.near @a0, .ha_t_hdr
				invoke sys.out_cstr
				a0 = mem64[state + defs.State.src_path]
				invoke sys.out_cstr
				a0 = 10
				invoke sys.out_ch
			end

			cnt = mem64[state + defs.State.sym_cnt]
			idx = 1
			.rha_lp:
			if idx >=u cnt then
				goto .rha_done
			end
			a0 = idx
			invoke sema.sym_ptr
			symp = r0
			// Top-level scope only (scope == 0)
			t0:32 = mem32[symp + defs.Sym.scope]
			if t0:32 ~= 0 then
				idx += 1
				goto .rha_lp
			end
			t0:32 = mem32[symp + defs.Sym.kind]
			mem64[stack + frame.kind] = t0
			// Only public/structural top-level kinds
			if t0 == defs.SYMK_FIELD then
				idx += 1
				goto .rha_lp
			end
			if t0 == defs.SYMK_PARAM then
				idx += 1
				goto .rha_lp
			end
			if t0 == defs.SYMK_LOCAL then
				idx += 1
				goto .rha_lp
			end
			if t0 == defs.SYMK_ENUM_VAR then
				idx += 1
				goto .rha_lp
			end
			if t0 == defs.SYMK_IMPORT_FUNC then
				idx += 1
				goto .rha_lp
			end
			if t0 == defs.SYMK_NONE then
				idx += 1
				goto .rha_lp
			end

			// Apply optional --filter
			a0 = mem64[symp + defs.Sym.name_ptr]
			a1 = mem64[symp + defs.Sym.name_len]
			a2 = mem64[stack + frame.flt]
			invoke slice_has_substr_ci
			if r0 == 0 then
				idx += 1
				goto .rha_lp
			end

			if is_j ~= 0 then
				if any ~= 0 then
					a0 = ','
					invoke sys.out_ch
				end
				any = 1
				addr.near @a0, .ha_j_kind
				invoke sys.out_cstr
				t0 = mem64[stack + frame.kind]
				match t0
					when defs.SYMK_STRUCT then
						t1:32 = mem32[symp + defs.Sym.flags]
						t1 &= defs.SFLG_UNION
						if t1 ~= 0 then
							addr.near @a0, .ha_k_union
						else
							addr.near @a0, .ha_k_struct
						end
					when defs.SYMK_ENUM then
						addr.near @a0, .ha_k_enum
					when defs.SYMK_FUNC then
						addr.near @a0, .ha_k_func
					when defs.SYMK_METHOD then
						addr.near @a0, .ha_k_meth
					when defs.SYMK_CONST then
						addr.near @a0, .ha_k_const
					when defs.SYMK_TYPE_ALIAS then
						addr.near @a0, .ha_k_type
					when defs.SYMK_PIN then
						addr.near @a0, .ha_k_pin
					when defs.SYMK_SHADER then
						addr.near @a0, .ha_k_shader
					when defs.SYMK_MODULE then
						addr.near @a0, .ha_k_mod
					when defs.SYMK_NAMESPACE then
						addr.near @a0, .ha_k_ns
					else
						addr.near @a0, .ha_k_other
				end
				invoke sys.out_cstr
				addr.near @a0, .ha_j_nm
				invoke sys.out_cstr
				a0 = mem64[symp + defs.Sym.name_ptr]
				a1 = mem64[symp + defs.Sym.name_len]
				invoke sys.out_json_str

				t1:32 = mem32[symp + defs.Sym.flags]
				t0 = t1
				movi @a0, defs.SFLG_EXPORT | defs.SFLG_EXPORT_C
				t0 &= a0
				if t0 ~= 0 then
					addr.near @a0, .ha_j_exp
					invoke sys.out_cstr
				end

				t0 = mem64[stack + frame.kind]
				t1 = mem32[symp + defs.Sym.flags]
				t1 &= defs.SFLG_STATIC_ARRAY
				if t1 ~= 0 then
					goto .json_layout
				end
				if t0 == defs.SYMK_STRUCT then
				.json_layout:
					a0:32 = mem32[symp + defs.Sym.type_id]
					invoke sema.type_ptr
					mem64[stack + frame.td] = r0
					addr.near @a0, .ha_j_size
					invoke sys.out_cstr
					a1 = mem64[stack + frame.td]
					a0:32 = mem32[a1 + defs.TypeDesc.size]
					invoke sys.out_u64
					addr.near @a0, .ha_j_align
					invoke sys.out_cstr
					a1 = mem64[stack + frame.td]
					a0:32 = mem32[a1 + defs.TypeDesc.align]
					invoke sys.out_u64
				elseif t0 == defs.SYMK_FUNC then
					addr.near @a0, .ha_j_params
					invoke sys.out_cstr
					a0 = mem64[symp + defs.Sym.val]
					invoke sys.out_u64
				elseif t0 == defs.SYMK_CONST then
					addr.near @a0, .ha_j_val
					invoke sys.out_cstr
					a0:32 = mem32[symp + defs.Sym.type_id]
					invoke sema.type_ptr
					t0:32 = mem32[r0 + defs.TypeDesc.kind]
					a0 = mem64[symp + defs.Sym.val]
					if t0:32 == defs.TY_INT then
						invoke sys.out_i64
					else
						invoke sys.out_u64
					end
				end
				a0 = '}'
				invoke sys.out_ch
			else
				// Compact text mode
				t1:32 = mem32[symp + defs.Sym.flags]
				t0 = t1
				movi @a0, defs.SFLG_EXPORT | defs.SFLG_EXPORT_C
				t0 &= a0
				if t0 ~= 0 then
					addr.near @a0, .ha_t_exp
					invoke sys.out_cstr
				end
				t0 = mem64[stack + frame.kind]
				match t0
					when defs.SYMK_STRUCT then
						t1:32 = mem32[symp + defs.Sym.flags]
						t1 &= defs.SFLG_UNION
						if t1 ~= 0 then
							addr.near @a0, .ha_t_union
						else
							addr.near @a0, .ha_t_struct
						end
					when defs.SYMK_ENUM then
						addr.near @a0, .ha_t_enum
					when defs.SYMK_FUNC then
						addr.near @a0, .ha_t_func
					when defs.SYMK_METHOD then
						addr.near @a0, .ha_t_meth
					when defs.SYMK_CONST then
						addr.near @a0, .ha_t_const
					when defs.SYMK_TYPE_ALIAS then
						addr.near @a0, .ha_t_type
					when defs.SYMK_PIN then
						addr.near @a0, .ha_t_pin
					when defs.SYMK_SHADER then
						addr.near @a0, .ha_t_shader
					when defs.SYMK_MODULE then
						addr.near @a0, .ha_t_mod
					when defs.SYMK_NAMESPACE then
						addr.near @a0, .ha_t_ns
					else
						addr.near @a0, .ha_t_other
				end
				invoke sys.out_cstr
				a0 = mem64[symp + defs.Sym.name_ptr]
				a1 = mem64[symp + defs.Sym.name_len]
				invoke sys.out_bytes
				t0 = mem64[stack + frame.kind]
				t1 = mem32[symp + defs.Sym.flags]
				t1 &= defs.SFLG_STATIC_ARRAY
				if t1 ~= 0 then
					goto .array_layout
				end
				if t0 == defs.SYMK_STRUCT then
				.array_layout:
					a0:32 = mem32[symp + defs.Sym.type_id]
					invoke sema.type_ptr
					mem64[stack + frame.td] = r0
					addr.near @a0, .ha_t_sz
					invoke sys.out_cstr
					a1 = mem64[stack + frame.td]
					a0:32 = mem32[a1 + defs.TypeDesc.size]
					invoke sys.out_u64
					addr.near @a0, .ha_t_al
					invoke sys.out_cstr
					a1 = mem64[stack + frame.td]
					a0:32 = mem32[a1 + defs.TypeDesc.align]
					invoke sys.out_u64
					a0 = ')'
					invoke sys.out_ch
				elseif t0 == defs.SYMK_FUNC then
					addr.near @a0, .ha_t_ar
					invoke sys.out_cstr
					a0 = mem64[symp + defs.Sym.val]
					invoke sys.out_u64
					a0 = ')'
					invoke sys.out_ch
				elseif t0 == defs.SYMK_CONST then
					addr.near @a0, .ha_t_eq
					invoke sys.out_cstr
					a0:32 = mem32[symp + defs.Sym.type_id]
					invoke sema.type_ptr
					t0:32 = mem32[r0 + defs.TypeDesc.kind]
					a0 = mem64[symp + defs.Sym.val]
					if t0:32 == defs.TY_INT then
						invoke sys.out_i64
					else
						invoke sys.out_u64
					end
				end
				a0 = 10
				invoke sys.out_ch
			end

			idx += 1
			goto .rha_lp

			.rha_done:
			if is_j ~= 0 then
				addr.near @a0, .ha_j_end
				invoke sys.out_cstr
			end
			invoke write_output
		end
		ret
	end
.ha_j_open:   byte "{\"file\":", 0
.ha_j_items:  byte ",\"items\":[", 0
.ha_j_kind:   byte "{\"kind\":", 0
.ha_k_struct: byte "\"struct\"", 0
.ha_k_union:  byte "\"union\"", 0
.ha_k_enum:   byte "\"enum\"", 0
.ha_k_func:   byte "\"function\"", 0
.ha_k_meth:   byte "\"method\"", 0
.ha_k_const:  byte "\"const\"", 0
.ha_k_type:   byte "\"type\"", 0
.ha_k_pin:    byte "\"pin\"", 0
.ha_k_shader: byte "\"shader\"", 0
.ha_k_mod:    byte "\"import\"", 0
.ha_k_ns:     byte "\"namespace\"", 0
.ha_k_other:  byte "\"symbol\"", 0
.ha_j_nm:     byte ",\"name\":", 0
.ha_j_exp:    byte ",\"exported\":true", 0
.ha_j_size:   byte ",\"size\":", 0
.ha_j_align:  byte ",\"align\":", 0
.ha_j_params: byte ",\"params\":", 0
.ha_j_val:    byte ",\"value\":", 0
.ha_j_end:    byte "]}\n", 0
.ha_t_hdr:    byte "# ", 0
.ha_t_exp:    byte "export ", 0
.ha_t_struct: byte "struct ", 0
.ha_t_union:  byte "union ", 0
.ha_t_enum:   byte "enum ", 0
.ha_t_func:   byte "function ", 0
.ha_t_meth:   byte "method ", 0
.ha_t_const:  byte "const ", 0
.ha_t_type:   byte "type ", 0
.ha_t_pin:    byte "pin ", 0
.ha_t_shader: byte "shader ", 0
.ha_t_mod:    byte "import ", 0
.ha_t_ns:     byte "namespace ", 0
.ha_t_other:  byte "symbol ", 0
.ha_t_sz:     byte " (size=", 0
.ha_t_al:     byte ", align=", 0
.ha_t_ar:     byte " (params=", 0
.ha_t_eq:     byte " = ", 0
