// tools/hydro/emit_post.asm — Opt 5 store-reload peephole, top-level decl emitters, string data pool, structured provenance, and dead-import pruning
// ---- Opt 5: Basic-Block Store-Reload Forwarding + Unread frame.e<N> Store Deletion ----

// match_frame_store(ptr: arg0, len: arg1) -> ret0 = 0 (no) | ((src_reg << 2) | kind), ret1 = N
// kind: 1=frame.l, 2=frame.e; src_reg: 0=t0, 1=a0, 2=a1, 3=a2, 4=a3, 5=r0, 6=r1
contract match_frame_store
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
match_frame_store:
	do
		let p @ abi.arg0, n @ abi.arg1, i @ abi.arg2, acc @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		if n <u 28 then
			goto .no
		end
		addr.near @acc, codegen.s_peep_pfx
		i = 0
		while i <u 20 do
			t0 = mem8[p + i]
			t1 = mem8[acc + i]
			if t0 ~= t1 then
				goto .no
			end
			i += 1
		end
		t0 = mem8[p + 20]
		if t0 == 108 then // 'l'
			t1 = 1
		elseif t0 == 101 then // 'e'
			t1 = 2
		else
			goto .no
		end
		i = 21
		acc = 0
		while i <u n do
			t0 = mem8[p + i]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t0 -= 48
			acc <<= 1
			t0 += acc
			acc <<= 2
			acc += t0
			i += 1
		end
		if i == 21 then
			goto .no
		end
		t0 := n
		t0 -= i
		if t0 ~= 6 then
			goto .no
		end
		p += i
		t0 = mem8[p]
		if t0 ~= 93 then // ']'
			goto .no
		end
		t0 = mem8[p + 1]
		if t0 ~= 32 then // ' '
			goto .no
		end
		t0 = mem8[p + 2]
		if t0 ~= 61 then // '='
			goto .no
		end
		t0 = mem8[p + 3]
		if t0 ~= 32 then // ' '
			goto .no
		end
		t0 = mem8[p + 4]
		i = mem8[p + 5]
		if t0 == 116 then // 't'
			if i ~= 48 then // '0'
				goto .no
			end
			r0 = 0
		elseif t0 == 97 then // 'a'
			if i <u 48 then
				goto .no
			end
			if i >u 51 then
				goto .no
			end
			r0 := i
			r0 -= 47
		elseif t0 == 114 then // 'r'
			if i == 48 then // '0'
				r0 = 5
			elseif i == 49 then // '1'
				r0 = 6
			else
				goto .no
			end
		else
			goto .no
		end
		r0 <<= 2
		r0 |= t1
		r1 := acc
		ret
	.no:
		r0 = 0
		r1 = 0
		ret
	end

// match_frame_load(ptr: arg0, len: arg1) -> ret0 = 0 (no) | 1 (frame.l) | 2 (frame.e), ret1 = N
// Matches `<dst> = mem64[stack + frame.<l|e><N>]` where <dst> in {t0, t1, r0, r1, a0, a1, a2, a3}
contract match_frame_load
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
match_frame_load:
	do
		let p @ abi.arg0, n @ abi.arg1, i @ abi.arg2, acc @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		if n <u 28 then
			goto .no
		end
		t0 = mem8[p]
		t1 = mem8[p + 1]
		if t0 == 116 then // 't'
			if t1 ~= 48 then
				if t1 ~= 49 then
					goto .no
				end
			end
		elseif t0 == 114 then // 'r'
			if t1 ~= 48 then
				if t1 ~= 49 then
					goto .no
				end
			end
		elseif t0 == 97 then // 'a'
			if t1 <u 48 then
				goto .no
			end
			if t1 >u 51 then
				goto .no
			end
		else
			goto .no
		end
		t0 = mem8[p + 2]
		if t0 ~= 32 then // ' '
			goto .no
		end
		t0 = mem8[p + 3]
		if t0 ~= 61 then // '='
			goto .no
		end
		t0 = mem8[p + 4]
		if t0 ~= 32 then // ' '
			goto .no
		end
		p += 5
		n -= 5
		addr.near @acc, codegen.s_peep_pfx
		i = 0
		while i <u 20 do
			t0 = mem8[p + i]
			t1 = mem8[acc + i]
			if t0 ~= t1 then
				goto .no
			end
			i += 1
		end
		t0 = mem8[p + 20]
		if t0 == 108 then // 'l'
			t1 = 1
		elseif t0 == 101 then // 'e'
			t1 = 2
		else
			goto .no
		end
		i = 21
		acc = 0
		while i <u n do
			t0 = mem8[p + i]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t0 -= 48
			acc <<= 1
			t0 += acc
			acc <<= 2
			acc += t0
			i += 1
		end
		if i == 21 then
			goto .no
		end
		t0 := n
		t0 -= i
		if t0 ~= 1 then
			goto .no
		end
		t0 = mem8[p + i]
		if t0 ~= 93 then // ']'
			goto .no
		end
		r0 := t1
		r1 := acc
		ret
	.no:
		r0 = 0
		r1 = 0
		ret
	end

// cstr_match(p: arg0, avail: arg1, cstr: arg2, exact: arg3) -> ret0 = 1 if bytes match
contract cstr_match
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
cstr_match:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		t0 = 0
		t1 = mem8[a2]
		while t1 ~= 0 do
			t0 += 1
			t1 = mem8[a2 + t0]
		end
		if a3 ~= 0 then
			if t0 ~= a1 then
				r0 = 0
				ret
			end
		else
			if t0 >u a1 then
				r0 = 0
				ret
			end
		end
		while t0 >u 0 do
			t1 = mem8[a0]
			a3 = mem8[a2]
			if t1 ~= a3 then
				r0 = 0
				ret
			end
			a0 += 1
			a2 += 1
			t0 -= 1
		end
		r0 = 1
		ret
	end

// match_dedup_line(p: arg0, n: arg1) -> ret0: 0=other, 1=qualifying t0:32 predecessor, 2=self `t0:32 := t0:32`
contract match_dedup_line
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
match_dedup_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
		let s_p @ abi.s0, s_n @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_p := a0
			s_n := a1
			a0 := s_p
			a1 := s_n
			addr.near @a2, codegen.s_dedup_self
			a3 = 1
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 2
				goto .done
			end
			a0 := s_p
			a1 := s_n
			addr.near @a2, codegen.s_dedup_zext8
			a3 = 1
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 1
				goto .done
			end
			a0 := s_p
			a1 := s_n
			addr.near @a2, codegen.s_dedup_zext16
			a3 = 1
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 1
				goto .done
			end
			a0 := s_p
			a1 := s_n
			addr.near @a2, codegen.s_dedup_t0_32
			a3 = 0
			invoke cstr_match
			if r0 ~= 0 then
				r0 = 1
				goto .done
			end
			if s_n >=u 13 then
				a0 := s_n
				a0 -= 1
				a1 := s_p
				a1 += a0
				t0 = mem8[a1]
				if t0 ~= 93 then // ']'
					goto .no
				end
				a0 := s_p
				a1 := s_n
				addr.near @a2, codegen.s_dedup_mem8
				a3 = 0
				invoke cstr_match
				if r0 ~= 0 then
					r0 = 1
					goto .done
				end
				a0 := s_p
				a1 := s_n
				addr.near @a2, codegen.s_dedup_mem16
				a3 = 0
				invoke cstr_match
				if r0 ~= 0 then
					r0 = 1
					goto .done
				end
				a0 := s_p
				a1 := s_n
				addr.near @a2, codegen.s_dedup_mem32
				a3 = 0
				invoke cstr_match
				if r0 ~= 0 then
					r0 = 1
					goto .done
				end
			end
		.no:
			r0 = 0
		.done:
		end
		ret
	end

// peephole_fn_body(body_start: arg0, state)
// Pass 1: In-place basic-block store-reload forwarding for frame.e<N>/frame.l<N>
// Pass 2: Global unread frame.e<N> store deletion (N < 64)
// Pass 3: Conservative local dedup of redundant `t0:32 := t0:32`
contract peephole_fn_body
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
peephole_fn_body:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
		let s_buf @ abi.s0, s_end @ abi.s1, s_rp @ abi.s2, s_wp @ abi.s3, s_ls @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(body_start: u64, ts: u64, te: u64, last_kind: u64, last_num: u64, last_was_load: u64, last_src_reg: u64, read_e_mask: u64, prev32: u64), align 16
			s_buf = mem64[state + defs.State.out_buf]
			s_end = mem64[state + defs.State.out_len]
			if a0 >=u s_end then
				goto .done
			end
			mem64[stack + frame.body_start] = a0

			// ---- Pass 1: Basic-Block Store-Reload Forwarding ----
			s_rp := a0
			s_wp := a0
			t0 = 0
			mem64[stack + frame.last_kind] = t0
			mem64[stack + frame.last_num] = t0
			mem64[stack + frame.last_was_load] = t0
			mem64[stack + frame.last_src_reg] = t0
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end

				// Trim leading spaces/tabs -> ts
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				mem64[stack + frame.ts] = a0

				// Trim trailing whitespace -> te
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				mem64[stack + frame.te] = a1

				// Blank line: copy verbatim, preserve last_*
				if a0 == a1 then
					goto .p1_copy
				end

				// Comment line (`// ...`): copy verbatim, preserve last_*
				a1 -= a0 // trimmed length
				if a1 >=u 2 then
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 47 then
						t0 = mem8[t1 + 1]
						if t0 == 47 then
							goto .p1_copy
						end
					end
				end

				// Check exact store: mem64[stack + frame.<l|e><N>] = <t0|a0..a3|r0|r1>
				a0 += s_buf
				invoke match_frame_store
				if r0 ~= 0 then
					a3 := r0
					a3 >>= 2
					r0 &= 3
					t0 = mem64[stack + frame.last_kind]
					if t0 == r0 then
						t1 = mem64[stack + frame.last_num]
						if t1 == r1 then
							t0 = mem64[stack + frame.last_was_load]
							if t0 == 1 then
								t1 = mem64[stack + frame.last_src_reg]
								if t1 == a3 then
									// Redundant self-store immediately after load -> DELETE line
									continue
								end
							end
						end
					end
					mem64[stack + frame.last_kind] = r0
					mem64[stack + frame.last_num] = r1
					mem64[stack + frame.last_src_reg] = a3
					t0 = 0
					mem64[stack + frame.last_was_load] = t0
					goto .p1_copy
				end

				// Check exact load: <dst> = mem64[stack + frame.<l|e><N>]
				a0 = mem64[stack + frame.ts]
				a1 = mem64[stack + frame.te]
				a1 -= a0
				a0 += s_buf
				invoke match_frame_load
				if r0 ~= 0 then
					t0 = mem64[stack + frame.last_kind]
					if t0 == r0 then
						t1 = mem64[stack + frame.last_num]
						if t1 == r1 then
							// Forwarding hit! Decode <dst> into dst_reg (0=t0, 1..4=a0..a3, 5=r0, 6=r1, 7=t1)
							a3 = mem64[stack + frame.ts]
							a3 += s_buf
							t0 = mem8[a3]
							t1 = mem8[a3 + 1]
							if t0 == 116 then // 't'
								if t1 == 48 then
									a3 = 0
								else
									a3 = 7
								end
							elseif t0 == 97 then // 'a'
								a3 := t1
								a3 -= 47
							else // 'r'
								a3 := t1
								a3 -= 43
							end
							t0 = mem64[stack + frame.last_src_reg]
							if a3 == t0 then
								// <dst> already holds frame.<X> -> DELETE line
								continue
							end
							// 6-ABI alias safety: only rewrite when src is t0 (0) OR dst is t0 (0) or t1 (7)
							if t0 ~= 0 then
								if a3 ~= 0 then
									if a3 ~= 7 then
										goto .p1_load_miss
									end
								end
							end
							// Rewrite to `<original_indent><dst> := <last_src_reg>\n` (keep last_* valid)
							a2 = mem64[stack + frame.ts]
							a3 := s_buf
							a3 += a2
							a0 = mem8[a3]
							a1 = mem8[a3 + 1]
							a3 := a0
							if s_wp == s_ls then
								s_wp := a2
							else
								a0 := s_ls
								while a0 <u a2 do
									t0 = mem8[s_buf + a0]
									mem8[s_buf + s_wp] = t0
									a0 += 1
									s_wp += 1
								end
							end
							t0 := s_buf
							t0 += s_wp
							mem8[t0] = a3
							mem8[t0 + 1] = a1
							t1 = 32 // ' '
							mem8[t0 + 2] = t1
							t1 = 58 // ':'
							mem8[t0 + 3] = t1
							t1 = 61 // '='
							mem8[t0 + 4] = t1
							t1 = 32 // ' '
							mem8[t0 + 5] = t1
							a2 = mem64[stack + frame.last_src_reg]
							match a2
							when 0 then
								t1 = 116 // 't'
								mem8[t0 + 6] = t1
								t1 = 48  // '0'
								mem8[t0 + 7] = t1
							when 1 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 48  // '0'
								mem8[t0 + 7] = t1
							when 2 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 49  // '1'
								mem8[t0 + 7] = t1
							when 3 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 50  // '2'
								mem8[t0 + 7] = t1
							when 4 then
								t1 = 97  // 'a'
								mem8[t0 + 6] = t1
								t1 = 51  // '3'
								mem8[t0 + 7] = t1
							when 5 then
								t1 = 114 // 'r'
								mem8[t0 + 6] = t1
								t1 = 48  // '0'
								mem8[t0 + 7] = t1
							else
								t1 = 114 // 'r'
								mem8[t0 + 6] = t1
								t1 = 49  // '1'
								mem8[t0 + 7] = t1
							end
							t1 = 10 // '\n'
							mem8[t0 + 8] = t1
							s_wp += 9
							continue
						end
					end
				.p1_load_miss:
					// Load miss (preserve r0/r1 across sysv_x64 and aapcs64!)
					a3 = mem64[stack + frame.ts]
					a3 += s_buf
					t0 = mem8[a3]
					t1 = mem8[a3 + 1]
					if t0 == 116 then
						if t1 == 48 then
							mem64[stack + frame.last_kind] = r0
							mem64[stack + frame.last_num] = r1
							t0 = 0
							mem64[stack + frame.last_src_reg] = t0
							t0 = 1
							mem64[stack + frame.last_was_load] = t0
							goto .p1_copy
						end
					end
					t0 = 0
					mem64[stack + frame.last_kind] = t0
					goto .p1_copy
				end

				// Any other line invalidates last_*
				t0 = 0
				mem64[stack + frame.last_kind] = t0

			.p1_copy:
				if s_wp == s_ls then
					s_wp := s_rp
				else
					a0 := s_ls
					while a0 <u s_rp do
						t0 = mem8[s_buf + a0]
						mem8[s_buf + s_wp] = t0
						a0 += 1
						s_wp += 1
					end
				end
			end
			mem64[state + defs.State.out_len] = s_wp
			s_end := s_wp

			// ---- Pass 2a: Build global read_e_mask over all non-store lines ----
			t0 = 0
			mem64[stack + frame.read_e_mask] = t0
			s_rp = mem64[stack + frame.body_start]
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				mem64[stack + frame.ts] = a0
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				mem64[stack + frame.te] = a1
				if a0 == a1 then
					continue
				end
				a1 -= a0
				if a1 >=u 2 then
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 47 then
						t0 = mem8[t1 + 1]
						if t0 == 47 then
							continue
						end
					end
				end
				// Skip exact `mem64[stack + frame.e<N>] = <reg>` stores
				a0 += s_buf
				invoke match_frame_store
				r0 &= 3
				if r0 == 2 then
					continue
				end
				// Scan line for every occurrence of `"frame.e"` + digits
				a0 = mem64[stack + frame.ts]
				a2 = mem64[stack + frame.te]
				while a0 <u a2 do
					t0 := a0
					t0 += 8
					if t0 >u a2 then
						break
					end
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 102 then // 'f'
						t0 = mem8[t1 + 1]
						if t0 == 114 then // 'r'
							t0 = mem8[t1 + 2]
							if t0 == 97 then // 'a'
								t0 = mem8[t1 + 3]
								if t0 == 109 then // 'm'
									t0 = mem8[t1 + 4]
									if t0 == 101 then // 'e'
										t0 = mem8[t1 + 5]
										if t0 == 46 then // '.'
											t0 = mem8[t1 + 6]
											if t0 == 101 then // 'e'
												t0 = mem8[t1 + 7]
												if t0 >=u 48 then
													if t0 <=u 57 then
														a0 += 7
														a1 = 0
														while a0 <u a2 do
															t0 = mem8[s_buf + a0]
															if t0 <u 48 then
																break
															end
															if t0 >u 57 then
																break
															end
															t0 -= 48
															a1 <<= 1
															t0 += a1
															a1 <<= 2
															a1 += t0
															a0 += 1
														end
														if a1 <u 64 then
															t0 = 1
															while a1 >u 0 do
																t0 <<= 1
																a1 -= 1
															end
															t1 = mem64[stack + frame.read_e_mask]
															t1 |= t0
															mem64[stack + frame.read_e_mask] = t1
														end
														continue
													end
												end
											end
										end
									end
								end
							end
						end
					end
					a0 += 1
				end
			end

			// ---- Pass 2b: Delete unread `mem64[stack + frame.e<N>] = t0` stores (N < 64) ----
			s_rp = mem64[stack + frame.body_start]
			s_wp := s_rp
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				if a0 <u a1 then
					a1 -= a0
					a0 += s_buf
					invoke match_frame_store
					r0 &= 3
					if r0 == 2 then
						if r1 <u 64 then
							t0 = 1
							a1 := r1
							while a1 >u 0 do
								t0 <<= 1
								a1 -= 1
							end
							t1 = mem64[stack + frame.read_e_mask]
							t1 &= t0
							if t1 == 0 then
								continue
							end
						end
					end
				end
				if s_wp == s_ls then
					s_wp := s_rp
				else
					a0 := s_ls
					while a0 <u s_rp do
						t0 = mem8[s_buf + a0]
						mem8[s_buf + s_wp] = t0
						a0 += 1
						s_wp += 1
					end
				end
			end
			mem64[state + defs.State.out_len] = s_wp
			s_end := s_wp

			// ---- Pass 3: Conservative local dedup of redundant `t0:32 := t0:32` ----
			// Only delete when immediately preceded (ignoring blank/comment lines) by
			// zext8/zext16, mem8/mem16/mem32 load into t0, or another t0:32 self-zext.
			// Any other line (label/branch/control/call/if_arch/assignment) resets state.
			s_rp = mem64[stack + frame.body_start]
			s_wp := s_rp
			t0 = 0
			mem64[stack + frame.prev32] = t0
			while s_rp <u s_end do
				s_ls := s_rp
				while s_rp <u s_end do
					t0 = mem8[s_buf + s_rp]
					s_rp += 1
					if t0 == 10 then
						break
					end
				end
				a0 := s_ls
				while a0 <u s_rp do
					t0 = mem8[s_buf + a0]
					if t0 == 32 then
						a0 += 1
					elseif t0 == 9 then
						a0 += 1
					else
						break
					end
				end
				mem64[stack + frame.ts] = a0
				a1 := s_rp
				while a1 >u a0 do
					t1 := a1
					t1 -= 1
					t0 = mem8[s_buf + t1]
					if t0 == 10 then
						a1 := t1
					elseif t0 == 13 then
						a1 := t1
					elseif t0 == 32 then
						a1 := t1
					elseif t0 == 9 then
						a1 := t1
					else
						break
					end
				end
				mem64[stack + frame.te] = a1
				if a0 == a1 then
					goto .p3_copy
				end
				a1 -= a0 // trimmed length
				if a1 >=u 2 then
					t1 := s_buf
					t1 += a0
					t0 = mem8[t1]
					if t0 == 47 then
						t0 = mem8[t1 + 1]
						if t0 == 47 then
							goto .p3_copy
						end
					end
				end
				t1 := s_buf
				t1 += a0
				a0 := t1
				invoke match_dedup_line
				if r0 == 2 then
					t0 = mem64[stack + frame.prev32]
					if t0 ~= 0 then
						continue
					end
					t0 = 1
					mem64[stack + frame.prev32] = t0
					goto .p3_copy
				end
				if r0 == 1 then
					t0 = 1
					mem64[stack + frame.prev32] = t0
					goto .p3_copy
				end
				t0 = 0
				mem64[stack + frame.prev32] = t0
			.p3_copy:
				if s_wp == s_ls then
					s_wp := s_rp
				else
					a0 := s_ls
					while a0 <u s_rp do
						t0 = mem8[s_buf + a0]
						mem8[s_buf + s_wp] = t0
						a0 += 1
						s_wp += 1
					end
				end
			end
			mem64[state + defs.State.out_len] = s_wp
		.done:
		end
		ret
	end

// Mirror src/frames.asm: x64 pushes before aligning the body; A64 may split
// the save area. Portable code must satisfy the largest applicable frame.
contract frame_bytes
	inputs abi.arg0, abi.arg1, abi.arg2, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
frame_bytes:
	do
		let body @ abi.arg0, mask @ abi.arg1, features @ abi.arg2, saves @ abi.arg3, target @ abi.arg4
		let tmp @ abi.t0, arm @ abi.t1, result @ abi.ret0
		saves = 0
		while mask ~= 0 do
			tmp := mask
			tmp &= 1
			tmp <<= 3
			saves += tmp
			mask >>= 1
		end
		target = mem64[state + defs.State.target_abi]
		tmp := features
		tmp &= defs.NFLG_HAS_CALLS
		if tmp ~= 0 then
			saves += 8
		end
		arm := body
		arm += saves
		if arm >u 504 then
			arm += 15
			arm -= saves
			arm &= ~15
			arm += saves
		end
		arm += 15
		arm &= ~15
		if target == defs.ABI_PORTABLE then
			goto .windows
		elseif target == defs.ABI_WIN64_X64 then
		.windows:
			if tmp ~= 0 then
				features &= defs.NFLG_HAS_WIDE_CALL
				if features == 0 then
					body += 32
				end
			end
		elseif target == defs.ABI_SYSV_X64 then
			goto .x64
		elseif target ~= defs.ABI_DARWIN_X64 then
			result := arm
			ret
		end
	.x64:
		if tmp ~= 0 then
			saves -= 8
		end
		body += 15
		body &= ~15
		saves &= ~15
		body += saves
		body += 8
		if target == defs.ABI_PORTABLE then
			if arm >u body then
				body := arm
			end
		end
		result := body
		ret
	end

// Native guards cannot contain portable operations. Select the enclosing
// function at assembly time when a target arm has operand transfers, so an
// inactive arm never evaluates inputs or copies an undefined output.
contract func_body
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
func_body:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let node @ abi.s0, mode @ abi.s1, target @ abi.s2, last @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			node := a0
			invoke parser.node_ptr
			a0 = mem32[r0 + defs.AstNode.c]
			invoke emit_expr.assembly_mode
			mode := r0
			if mode == 3 then
				target = defs.ASM_TGT_SYSV_X64
				last = defs.ASM_TGT_DARWIN_A64
			elseif mode == 2 then
				target = defs.ASM_TGT_X86_64
				last = defs.ASM_TGT_AARCH64
			else
				target = 0
				last = 0
			end
			while target <=u last do
				if target ~= 0 then
					a0 := target
					invoke emit_expr.target_guard
				end
				a0 := node
				a1 := mode
				a2 := target
				invoke emit_body
				if target ~= 0 then
					addr.near @a0, codegen.s_end_nl_col0
					invoke hsys.out_cstr
				end
				target += 1
			end
		end
		ret
	end

// Prove e0 is only live across literal materialization, which writes t0 alone.
contract _pair_temp_safe
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_pair_temp_safe:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, kind @ abi.t0, item @ abi.s0, cur @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cur = a0
			while cur ~= 0 do
				a0 = cur
				invoke parser.node_ptr
				item = r0
				kind = mem32[item + defs.AstNode.kind]
				match kind
					when defs.NK_BLOCK then
						a0 = mem32[item + defs.AstNode.a]
						invoke _pair_temp_safe
						if r0 == 0 then
							goto .done
						end
					when defs.NK_IF then
						a0 = mem32[item + defs.AstNode.b]
						invoke _pair_temp_safe
						if r0 == 0 then
							goto .done
						end
						a0 = mem32[item + defs.AstNode.c]
						invoke _pair_temp_safe
						if r0 == 0 then
							goto .done
						end
						goto .expr
					when defs.NK_RETURN then
						a0 = mem32[item + defs.AstNode.b]
						if a0 == 0 then
							goto .bad
						end
						invoke parser.node_ptr
						kind = mem32[r0 + defs.AstNode.kind]
						if kind <u defs.NK_INT_LIT then
							goto .bad
						elseif kind >u defs.NK_NIL_LIT then
							goto .bad
						end
						.expr:
						a0 = mem32[item + defs.AstNode.a]
						a1 = 0
						invoke emit_expr.calc_spill_expr
						if r0 ~= 0 then
							goto .bad
						end
					when defs.NK_LOCAL, defs.NK_ASSIGN, defs.NK_FN_CONTRACT then
						a0 = cur
						a1 = 0
						invoke emit_expr.calc_spill_stmt
						if r0 ~= 0 then
							goto .bad
						end
					else
						goto .bad
				end
				cur = mem32[item + defs.AstNode.next]
			end
			r0 = 1
			goto .done
			.bad:
			r0 = 0
			.done:
		end
		ret
	end

contract emit_body
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_body:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let s_id @ abi.s0, s_np @ abi.s1, s_sym @ abi.s2, s_i @ abi.s3, s_n @ abi.s4
        let tmp @ abi.t0, tmp2 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_val: u64, n_spills: u64, n_vspills: u64, has_vec: u64, has_calls: u64, has_frame: u64, old_arena: u64, slot_tbl: u64, n_slots: u64, n_prom: u64, n_stk_loc: u64, need_comma: u64, best_slot: u64, best_score: u64, pin_sm: u64, used_sm: u64, used_vm: u64, vol_clob: u64, max_vol: u64, argc: u64, p_idx: u64, best_lo: u64, best_hi: u64, cand_m: u64, cand_min: u64, cand_reg: u64, cand_bit: u64, fn_out_start: u64, f_bytes: u64, body_start: u64, slot_ctx: u8[16], xargs_n: u64, xoff: u64, e_regs: codegen.TempHomes, e_first: u64, scalar_spills: u64), align 16
			addr_stack @tmp, frame.e_regs
			mem64[tmp + codegen.TempHomes.assembly] = a1
			mem64[tmp + codegen.TempHomes.target] = a2
            s_id := a0
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sema.sym_ptr
            s_sym := r0
            mem64[state + defs.State.cur_fn_node] = s_id
            a0 := s_np
            invoke codegen.read_limits
            tmp = 0
            mem64[state + defs.State.cur_fn_xargs_max] = tmp
            tmp = mem64[state + defs.State.out_len]
            mem64[stack + frame.fn_out_start] = tmp
            invoke emit_slots.alloc_lbl
            mem64[state + defs.State.cur_ret_lbl] = r0
            tmp = 0
            mem64[state + defs.State.cur_fn_has_jt] = tmp
            mem64[state + defs.State.jt_head] = tmp
            mem64[state + defs.State.jt_tail] = tmp

            // #164: Precompute vector spill count and whether function uses SIMD vector ops (body OR params)
            tmp = 0
            mem64[state + defs.State.cur_vdepth] = tmp
            a0 = mem32[s_np + defs.AstNode.c]
            a1 = 0
            invoke emit_vec.calc_vspill_stmt
            mem64[stack + frame.n_vspills] = r0
            mem64[stack + frame.has_vec] = r1
            if r1 == 0 then
                s_i = mem32[s_np + defs.AstNode.a]
                while s_i ~= 0 do
                    a0 := s_i
                    invoke parser.node_ptr
                    s_n = mem32[r0 + defs.AstNode.next]
                    a0 = mem32[r0 + defs.AstNode.type_id]
                    invoke sema.is_vec_type
                    if r0 ~= 0 then
                        tmp = 1
                        mem64[stack + frame.has_vec] = tmp
                        break
                    end
                    s_i := s_n
                end
            end

            // Default FP scratch reservation: 2 when function uses SIMD vector ops (v2..v3 clobbered), else 0
            tmp = mem64[stack + frame.has_vec]
            if tmp ~= 0 then
                tmp2 = 2
            else
                tmp2 = 0
            end
            mem64[state + defs.State.cur_fn_n_fprom] = tmp2

            // Leaf/call status (calc_spill_stmt runs after slot promotion so promoted fast paths avoid dead e0 slots)
            tmp = mem32[s_np + defs.AstNode.flags]
            tmp &= defs.NFLG_HAS_CALLS
            mem64[stack + frame.has_calls] = tmp

            // M3B: parameter count and leaf volatile-GP eligibility/clobber mask
            a0 := s_np
            invoke emit_slots.param_words
            mem64[stack + frame.argc] = r0
            tmp = 0
            mem64[stack + frame.max_vol] = tmp
            tmp = 63
            mem64[stack + frame.vol_clob] = tmp
            // >6 params: extended-arg prologue loads p5.. before p0..p3 are copied,
            // so never promote into volatile arg aliases that could clobber incoming a0..a3.
            tmp = mem64[stack + frame.argc]
            if tmp >u 6 then
                goto .no_vol_leaf
            end
            tmp = mem64[stack + frame.has_calls]
            if tmp ~= 0 then
                goto .no_vol_leaf
            end
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @tmp2, defs.NFLG_HAS_DEFER
            tmp &= tmp2
            if tmp ~= 0 then
                goto .no_vol_leaf
            end
            tmp = mem64[stack + frame.e_regs + codegen.TempHomes.assembly]
            if tmp ~= 0 then
                goto .no_vol_leaf
            end
            tmp = mem64[state + defs.State.target_abi]
            if tmp == defs.ABI_PORTABLE then
                tmp = 4
            elseif tmp == defs.ABI_WIN64_X64 then
                tmp = 4
            else
                tmp = 6
            end
            mem64[stack + frame.max_vol] = tmp
            a0 = mem32[s_np + defs.AstNode.c]
            invoke emit_expr.ast_vol_clobber_mask
            mem64[stack + frame.vol_clob] = r0
        .no_vol_leaf:

            s_n = mem64[s_sym + defs.Sym.aux] // n_slots
            mem64[stack + frame.n_slots] = s_n

            tmp = 0
            mem64[stack + frame.slot_tbl] = tmp
            mem64[stack + frame.n_prom] = tmp
            mem64[stack + frame.n_stk_loc] = tmp
            mem64[stack + frame.used_sm] = tmp
            mem64[stack + frame.used_vm] = tmp
            invoke codegen.compute_pin_s_mask
            mem64[stack + frame.pin_sm] = r0

            // Tier-1 per-function slot analysis & callee-saved register promotion (abi.s0..abi.s4)
            // Uses dedicated reusable State.slot_scratch (no fragile arena_cur rewind)
            if s_n ~= 0 then
                tmp = mem64[state + defs.State.slot_scratch_cap]
                if s_n >u tmp then
                    a0 = mem64[state + defs.State.slot_scratch]
                    if a0 ~= 0 then
                        a1 := tmp
                        a1 <<= 5
                        invoke hsys.munmap_anon
                    end
                    a0 := s_n
                    if a0 <u 512 then
                        a0 = 512
                    end
                    mem64[state + defs.State.slot_scratch_cap] = a0
                    a0 <<= 5
                    invoke hsys.mmap_anon
                    mem64[state + defs.State.slot_scratch] = r0
                end
                r0 = mem64[state + defs.State.slot_scratch]
                mem64[stack + frame.slot_tbl] = r0

                // Initialize SlotInfo[0..n_slots-1]: size=0, flags=0, sym_id=0, frame_off=0, score=0, reg=0xffffffff, first_pos=0xffffffff, last_pos=0
                s_i = 0
                movi @a0, 0xffffffff
                while s_i <u s_n do
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = 0
                    mem32[tmp + codegen.SlotInfo.size] = tmp2
                    mem32[tmp + codegen.SlotInfo.flags] = tmp2
                    mem32[tmp + codegen.SlotInfo.sym_id] = tmp2
                    mem32[tmp + codegen.SlotInfo.frame_off] = tmp2
                    mem32[tmp + codegen.SlotInfo.score] = tmp2
                    mem32[tmp + codegen.SlotInfo.reg] = a0
                    mem32[tmp + codegen.SlotInfo.first_pos] = a0
                    mem32[tmp + codegen.SlotInfo.last_pos] = tmp2
                    s_i += 1
                end

                // Rule A: Record parameter declarations (init_weight = 1, first_pos = 0, last_pos = 0)
                s_i = mem32[s_np + defs.AstNode.a]
                while s_i ~= 0 do
                    a0 := s_i
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.d]
                    a1 = mem64[stack + frame.slot_tbl]
                    a2 = mem64[stack + frame.n_slots]
                    a3 = 1
                    invoke emit_slots.record_slot_decl
                    if r0 ~= 0 then
                        tmp = 0
                        mem32[r0 + codegen.SlotInfo.first_pos] = tmp
                        mem32[r0 + codegen.SlotInfo.last_pos] = tmp
                    end
                    a0 := s_i
                    invoke parser.node_ptr
                    s_i = mem32[r0 + defs.AstNode.next]
                end

                // Analyze function body AST (loop-weighted scores, live intervals, sizes, addr-taken)
                addr_stack @a4, frame.slot_ctx
                tmp = 0
                mem64[a4 + codegen.SlotCtx.tick] = tmp
                mem64[a4 + codegen.SlotCtx.in_defer] = tmp
                a0 = mem32[s_np + defs.AstNode.c]
                a1 = mem64[stack + frame.slot_tbl]
                a2 = mem64[stack + frame.n_slots]
                a3 = 1
                invoke emit_slots.analyze_slots
                a0 = mem64[stack + frame.slot_tbl]
                a1 = mem64[stack + frame.n_slots]
                a2 = mem64[stack + frame.pin_sm]
                invoke emit_slots.reserve_reg_locals
                if r0 <s 0 then
                    a0 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, codegen.s_reg_budget
                    invoke hsys.diag_err
                    goto .ret
                end
                mem64[stack + frame.used_sm] = r0

                // Opt 3 / M3B: Greedy disjoint-interval coloring; leaf functions try volatile GP regs (r_s5..r_s10) before callee-saved abi.s0..s4
            .color_loop:
                tmp = 0
                tmp -= 1
                mem64[stack + frame.best_slot] = tmp
				// A single-use parameter can stay in its incoming register for free.
				tmp = 1
				tmp2 = mem64[stack + frame.max_vol]
				if tmp2 ~= 0 then
					tmp = 0
				end
                mem64[stack + frame.best_score] = tmp

                s_n = 0
                movi @a0, 0xffffffff
            .prom_scan:
                tmp = mem64[stack + frame.n_slots]
                if s_n <u tmp then
                    tmp := s_n
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                    if tmp2 == a0 then
                        tmp2 = mem32[tmp + codegen.SlotInfo.flags]
                        tmp2 &= (codegen.SLOT_FLG_NONSCALAR | codegen.SLOT_FLG_ADDR | codegen.SLOT_FLG_FLOAT)
                        if tmp2 == 0 then
                            tmp2 = mem32[tmp + codegen.SlotInfo.first_pos]
                            if tmp2 ~= a0 then
                                tmp2 = mem32[tmp + codegen.SlotInfo.score]
                                tmp = mem64[stack + frame.best_score]
                                if tmp2 >u tmp then
                                    mem64[stack + frame.best_score] = tmp2
                                    mem64[stack + frame.best_slot] = s_n
                                end
                            end
                        end
                    end
                    s_n += 1
                    goto .prom_scan
                end

                tmp = mem64[stack + frame.best_slot]
                tmp2 = mem64[stack + frame.n_slots]
                if tmp >=u tmp2 then
                    goto .prom_done
                end
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                a2 = mem32[tmp + codegen.SlotInfo.first_pos]
                a3 = mem32[tmp + codegen.SlotInfo.last_pos]
                mem64[stack + frame.best_lo] = a2
                mem64[stack + frame.best_hi] = a3

                // Identify whether best_slot is parameter k (any arity)
                tmp = 0
                tmp -= 1
                mem64[stack + frame.p_idx] = tmp
                s_i = 0
                s_n = mem32[s_np + defs.AstNode.a]
                while s_n ~= 0 do
                    a0 := s_n
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sema.sym_ptr
                        tmp = mem32[r0 + defs.Sym.slot]
                        tmp2 = mem64[stack + frame.best_slot]
                        if tmp == tmp2 then
                            mem64[stack + frame.p_idx] = s_i
                            break
                        end
                    end
                    a0 := s_n
                    invoke parser.node_ptr
                    s_n = mem32[r0 + defs.AstNode.next]
					a0 = mem32[r0 + defs.AstNode.type_id]
					invoke emit_slots.is_span
					s_i += r0
                    s_i += 1
                end

                // Try volatile GP registers first when leaf-eligible
                tmp = mem64[stack + frame.max_vol]
                if tmp == 0 then
                    goto .try_callee
                end
                tmp2 = mem64[stack + frame.p_idx]
                if tmp2 >=u 6 then
                    // Regular local: m = max_vol-1 down to 0
                    tmp = mem64[stack + frame.max_vol]
                    tmp -= 1
                    mem64[stack + frame.cand_m] = tmp
                    tmp2 = 0
                    mem64[stack + frame.cand_min] = tmp2
                    tmp2 = 1
                    s_i = 0
                    while s_i <u tmp do
                        tmp2 <<= 1
                        s_i += 1
                    end
                    mem64[stack + frame.cand_bit] = tmp2
                    goto .vol_desc_loop
                end

                // Parameter p_idx: try natural zero-copy home m = p_idx first (if p_idx < max_vol)
                tmp2 = mem64[stack + frame.p_idx]
                tmp = mem64[stack + frame.max_vol]
                if tmp2 >=u tmp then
                    goto .vol_param_desc
                end
                mem64[stack + frame.cand_m] = tmp2
                tmp = 1
                s_i = 0
                while s_i <u tmp2 do
                    tmp <<= 1
                    s_i += 1
                end
                mem64[stack + frame.cand_bit] = tmp
                tmp = mem64[stack + frame.vol_clob]
                tmp2 = mem64[stack + frame.cand_bit]
                tmp &= tmp2
                if tmp ~= 0 then
                    goto .vol_param_desc
                end
                tmp2 = mem64[stack + frame.cand_m]
                tmp2 += codegen.GP_VOL_BASE
                mem64[stack + frame.cand_reg] = tmp2
                a0 := tmp2
                a1 = mem64[stack + frame.best_lo]
                a2 = mem64[stack + frame.best_hi]
                a3 = mem64[stack + frame.slot_tbl]
                a4 = mem64[stack + frame.n_slots]
                invoke emit_slots.color_reg_conflicts
                if r0 == 0 then
                    goto .assign_cand
                end
            .vol_param_desc:
                // Parameter fallback: m = max_vol-1 down to argc (never steal live incoming a_m)
                tmp = mem64[stack + frame.max_vol]
                tmp -= 1
                mem64[stack + frame.cand_m] = tmp
                tmp2 = mem64[stack + frame.argc]
                mem64[stack + frame.cand_min] = tmp2
                tmp2 = 1
                s_i = 0
                while s_i <u tmp do
                    tmp2 <<= 1
                    s_i += 1
                end
                mem64[stack + frame.cand_bit] = tmp2
                goto .vol_desc_loop

            .vol_desc_loop:
                tmp = mem64[stack + frame.cand_m]
                tmp2 = mem64[stack + frame.cand_min]
                if tmp <u tmp2 then
                    goto .try_callee
                end
                // Skip clobbered volatile registers
                tmp = mem64[stack + frame.cand_bit]
                tmp2 = mem64[stack + frame.vol_clob]
                tmp &= tmp2
                if tmp ~= 0 then
                    goto .vol_desc_next
                end
                tmp = mem64[stack + frame.cand_m]
                tmp += codegen.GP_VOL_BASE
                mem64[stack + frame.cand_reg] = tmp
                a0 := tmp
                a1 = mem64[stack + frame.best_lo]
                a2 = mem64[stack + frame.best_hi]
                a3 = mem64[stack + frame.slot_tbl]
                a4 = mem64[stack + frame.n_slots]
                invoke emit_slots.color_reg_conflicts
                if r0 == 0 then
                    goto .assign_cand
                end
            .vol_desc_next:
                tmp = mem64[stack + frame.cand_m]
                tmp2 = mem64[stack + frame.cand_min]
                if tmp == tmp2 then
                    goto .try_callee
                end
                tmp -= 1
                mem64[stack + frame.cand_m] = tmp
                tmp = mem64[stack + frame.cand_bit]
                tmp >>= 1
                mem64[stack + frame.cand_bit] = tmp
                goto .vol_desc_loop

            .try_callee:
                s_i = 0
                tmp = 1
                mem64[stack + frame.cand_bit] = tmp
            .callee_loop:
                if s_i >=u codegen.GP_CALLEE_CNT then
                    goto .color_fail
                end
                tmp = mem64[stack + frame.pin_sm]
                tmp2 = mem64[stack + frame.cand_bit]
                tmp &= tmp2
                if tmp ~= 0 then
                    goto .callee_next
                end
                mem64[stack + frame.cand_reg] = s_i
                a0 := s_i
                a1 = mem64[stack + frame.best_lo]
                a2 = mem64[stack + frame.best_hi]
                a3 = mem64[stack + frame.slot_tbl]
                a4 = mem64[stack + frame.n_slots]
                invoke emit_slots.color_reg_conflicts
                if r0 == 0 then
                    goto .assign_cand
                end
            .callee_next:
                s_i += 1
                tmp = mem64[stack + frame.cand_bit]
                tmp += tmp
                mem64[stack + frame.cand_bit] = tmp
                goto .callee_loop

            .color_fail:
                tmp = mem64[stack + frame.best_slot]
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                movi @a0, 0xfffffffe
                mem32[tmp + codegen.SlotInfo.reg] = a0
                goto .color_loop

            .assign_cand:
                tmp = mem64[stack + frame.best_slot]
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                a0 = mem64[stack + frame.cand_reg]
                mem32[tmp + codegen.SlotInfo.reg] = a0
                if a0 <u codegen.GP_CALLEE_CNT then
                    tmp = mem64[stack + frame.used_sm]
                    tmp2 = mem64[stack + frame.cand_bit]
                    tmp |= tmp2
                    mem64[stack + frame.used_sm] = tmp
                else
                    tmp = mem64[stack + frame.used_vm]
                    tmp2 = mem64[stack + frame.cand_bit]
                    tmp |= tmp2
                    mem64[stack + frame.used_vm] = tmp
                end
                goto .color_loop
            .prom_done:
                // Reset any 0xfffffffe markers back to 0xffffffff
                s_i = 0
                s_n = mem64[stack + frame.n_slots]
                movi @a0, 0xfffffffe
                movi @a1, 0xffffffff
                while s_i <u s_n do
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                    if tmp2 == a0 then
                        mem32[tmp + codegen.SlotInfo.reg] = a1
                    end
                    s_i += 1
                end

                // #158: Promote hot TY_FLOAT locals into universal volatile FP regs (xmm2..xmm5 / s2..s5 / d2..d5)
                // in pure leaf functions (no calls, no inline asm, no SIMD vector ops); in non-leaf functions, share remaining abi.s0..s4.
                tmp = mem64[stack + frame.has_calls]
                tmp2 = mem64[stack + frame.has_vec]
                tmp |= tmp2
                tmp2 = mem64[stack + frame.e_regs + codegen.TempHomes.assembly]
                tmp |= tmp2
                if tmp == 0 then
                    s_i = 0
                    while s_i <u 4 do
                        tmp = 0
                        tmp -= 1
                        mem64[stack + frame.best_slot] = tmp
                        tmp = 1
                        mem64[stack + frame.best_score] = tmp
                        s_n = 0
                    .fprom_scan:
                        tmp = mem64[stack + frame.n_slots]
                        if s_n <u tmp then
                            tmp := s_n
                            tmp <<= 5
                            tmp2 = mem64[stack + frame.slot_tbl]
                            tmp += tmp2
                            tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                            if tmp2 >=u codegen.SLOT_STACK_LIM then
                                tmp2 = mem32[tmp + codegen.SlotInfo.flags]
                                if tmp2 == codegen.SLOT_FLG_FLOAT then
                                    tmp2 = mem32[tmp + codegen.SlotInfo.score]
                                    tmp = mem64[stack + frame.best_score]
                                    if tmp2 >u tmp then
                                        mem64[stack + frame.best_score] = tmp2
                                        mem64[stack + frame.best_slot] = s_n
                                    end
                                end
                            end
                            s_n += 1
                            goto .fprom_scan
                        end
                        tmp = mem64[stack + frame.best_slot]
                        tmp2 = mem64[stack + frame.n_slots]
                        if tmp >=u tmp2 then
                            goto .fprom_done
                        end
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        tmp2 := s_i
                        tmp2 += codegen.FP_SLOT_BASE // 11..14 -> fp reg 2..5
                        mem32[tmp + codegen.SlotInfo.reg] = tmp2
                        s_i += 1
                    end
                .fprom_done:
                    mem64[state + defs.State.cur_fn_n_fprom] = s_i
                else
                    // Reserve xmm2..xmm3/v2..v3 when function uses SIMD vector ops
                    tmp = mem64[stack + frame.has_vec]
                    if tmp ~= 0 then
                        tmp2 = 2
                    else
                        tmp2 = 0
                    end
                    mem64[state + defs.State.cur_fn_n_fprom] = tmp2
                    // Non-leaf / inline-asm: allow hot float locals to use remaining unused abi.s0..abi.s4 slots (skipping pinned & GP-colored regs!)
                    s_i = 0
                    tmp = 1
                    mem64[stack + frame.need_comma] = tmp
                    while s_i <u codegen.GP_CALLEE_CNT do
                        tmp = mem64[stack + frame.need_comma]
                        tmp2 = mem64[stack + frame.pin_sm]
                        a0 = mem64[stack + frame.used_sm]
                        tmp2 |= a0
                        tmp2 &= tmp
                        if tmp2 ~= 0 then
                            tmp <<= 1
                            mem64[stack + frame.need_comma] = tmp
                            s_i += 1
                            continue
                        end
                        tmp = 0
                        tmp -= 1
                        mem64[stack + frame.best_slot] = tmp
                        tmp = 1
                        mem64[stack + frame.best_score] = tmp
                        s_n = 0
                    .fprom_gp_scan:
                        tmp = mem64[stack + frame.n_slots]
                        if s_n <u tmp then
                            tmp := s_n
                            tmp <<= 5
                            tmp2 = mem64[stack + frame.slot_tbl]
                            tmp += tmp2
                            tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                            if tmp2 >=u codegen.SLOT_STACK_LIM then
                                tmp2 = mem32[tmp + codegen.SlotInfo.flags]
                                if tmp2 == codegen.SLOT_FLG_FLOAT then
                                    tmp2 = mem32[tmp + codegen.SlotInfo.score]
                                    tmp = mem64[stack + frame.best_score]
                                    if tmp2 >u tmp then
                                        mem64[stack + frame.best_score] = tmp2
                                        mem64[stack + frame.best_slot] = s_n
                                    end
                                end
                            end
                            s_n += 1
                            goto .fprom_gp_scan
                        end
                        tmp = mem64[stack + frame.best_slot]
                        tmp2 = mem64[stack + frame.n_slots]
                        if tmp >=u tmp2 then
                            goto .fprom_gp_done
                        end
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        mem32[tmp + codegen.SlotInfo.reg] = s_i
                        tmp = mem64[stack + frame.need_comma]
                        tmp2 = mem64[stack + frame.used_sm]
                        tmp2 |= tmp
                        mem64[stack + frame.used_sm] = tmp2
                        tmp <<= 1
                        mem64[stack + frame.need_comma] = tmp
                        s_i += 1
                    end
                .fprom_gp_done:
                end
            end

            // Publish active slot promotion table for codegen & exact spill-depth calculation
            tmp = mem64[stack + frame.slot_tbl]
            mem64[state + defs.State.slot_reg_tbl] = tmp
            tmp = mem64[stack + frame.n_slots]
            mem64[state + defs.State.slot_cap] = tmp

            tmp = 0
            mem64[stack + frame.scalar_spills] = tmp
            // Issue #212: Gate M6B INL_STMTS inlining by caller GP spill pressure & per-caller expansion budget
            a1 = 0
            s_i = 0
            s_n = mem64[stack + frame.n_slots]
            while s_i <u s_n do
                tmp := s_i
                tmp <<= 5
                tmp2 = mem64[stack + frame.slot_tbl]
                tmp += tmp2
                tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                if tmp2 >=u codegen.SLOT_STACK_LIM then
                    tmp2 = mem32[tmp + codegen.SlotInfo.flags]
					a0 := tmp2
					a0 &= codegen.SLOT_FLG_NONSCALAR | codegen.SLOT_FLG_ADDR
					if a0 == 0 then
						a0 = mem32[tmp + codegen.SlotInfo.score]
						if a0 >u 1 then
							a0 = mem64[stack + frame.scalar_spills]
							a0 += 1
							mem64[stack + frame.scalar_spills] = a0
						end
					end
                    if tmp2 == 0 then
                        a1 += 1
                    end
                end
                s_i += 1
            end
            a0 = mem32[s_np + defs.AstNode.c]
            invoke emit_inline.gate_caller_inlines

            a0 = mem32[s_np + defs.AstNode.c]
            a1 = 0
            invoke emit_expr.calc_spill_stmt
            mem64[stack + frame.n_spills] = r0
            tmp = mem64[state + defs.State.cur_fn_xargs_max]
            mem64[stack + frame.xargs_n] = tmp
            tmp = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_HAS_DEFER
            tmp &= a0
            if tmp ~= 0 then
                a0 = mem32[s_np + defs.AstNode.c]
                invoke codegen.calc_max_for_depth
                tmp = mem64[stack + frame.n_spills]
                tmp += r0
                mem64[stack + frame.n_spills] = tmp
            end

			// Allocate a register prefix; remaining depths retain their original e<N> names.
			addr_stack @a4, frame.e_regs
			mem64[state + defs.State.cur_fn_e_reg_tbl] = a4
			tmp = 0
			mem64[state + defs.State.cur_fn_e_spill_cnt] = tmp
			mem64[stack + frame.f_bytes] = tmp
			tmp -= 1
			mem64[a4] = tmp
			a1 = mem64[stack + frame.used_vm]
			tmp = mem64[stack + frame.vol_clob]
			a1 |= tmp
			tmp := a1
			tmp <<= codegen.GP_VOL_BASE
			tmp2 = mem64[stack + frame.used_sm]
			tmp |= tmp2
			mem64[state + defs.State.cur_fn_live_mask] = tmp
			s_i = 0
			s_n = mem64[stack + frame.n_spills]
			// FP scratch takes e addresses; vector and inline paths also require memory.
			tmp = mem32[s_sym + defs.Sym.flags]
			tmp &= defs.SFLG_FP_CLOBBERS
			tmp2 = mem64[stack + frame.has_vec]
			tmp |= tmp2
			if tmp == 0 then
				a1 = mem64[state + defs.State.cur_fn_live_mask]
				a1 >>= codegen.GP_VOL_BASE
				a2 = 1
				a3 = 0
				while a3 <u 4 do
					if s_i >=u s_n then
						break
					end
					tmp = mem64[stack + frame.argc]
					if a3 >=u tmp then
						tmp := a1
						tmp &= a2
						if tmp == 0 then
							tmp := a3
							tmp += codegen.GP_VOL_BASE
							mem8[a4 + s_i] = tmp
							tmp = mem64[stack + frame.used_vm]
							tmp |= a2
							mem64[stack + frame.used_vm] = tmp
							s_i += 1
						end
					end
					a3 += 1
					a2 <<= 1
				end
			end
			if s_n == 1 then
				if s_i == 0 then
					tmp = mem32[s_np + defs.AstNode.op]
					if tmp ~= 0 then
						tmp = mem64[stack + frame.has_vec]
						tmp2 = mem64[stack + frame.has_calls]
						tmp |= tmp2
						tmp2 = mem32[s_sym + defs.Sym.flags]
						tmp2 &= defs.SFLG_FP_CLOBBERS
						tmp |= tmp2
						if tmp == 0 then
							a0 = mem32[s_np + defs.AstNode.c]
							invoke _pair_temp_safe
							if r0 ~= 0 then
								tmp = emit_slots.PAIR_TEMP
								mem8[stack + frame.e_regs] = tmp
								s_i = 1
							end
						end
					end
				end
			end
			mem64[stack + frame.e_first] = s_i
			s_n -= s_i
			mem64[stack + frame.n_spills] = s_n

            // Compute stack frame offsets in cache-hot 3-tier order matching locals(...) emission:
            //   Tier 1: stack-resident e slots + defer slots dr0, dr1
            //   Tier 2: stack-homed scalar locals (size <= 8), 8 B each
            //   Tier 3: stack-homed aggregate locals (size > 8, rounded to 8 B)
            //           followed by vector spill slots v0..v{n_vspills-1}
            tmp = mem64[stack + frame.n_spills]
            tmp <<= 3
            tmp2 = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_HAS_DEFER
            tmp2 &= a0
            if tmp2 ~= 0 then
                tmp += 16
            end
            mem64[stack + frame.tmp_val] = tmp // running frame_off
            s_n = 0

            // Tier 2: stack-homed scalar locals
            s_i = 0
            .stk_scalar_cnt:
                tmp = mem64[stack + frame.n_slots]
                if s_i <u tmp then
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                    if tmp2 >=u codegen.SLOT_STACK_LIM then
                        tmp2 = mem32[tmp + codegen.SlotInfo.size]
                        if tmp2 <=u 8 then
                            tmp2 = mem64[stack + frame.tmp_val]
                            mem32[tmp + codegen.SlotInfo.frame_off] = tmp2
                            tmp2 += 8
                            mem64[stack + frame.tmp_val] = tmp2
                            s_n += 1
                        end
                    end
                    s_i += 1
                    goto .stk_scalar_cnt
                end

            // Tier 3: stack-homed aggregate locals
            s_i = 0
            .stk_agg_cnt:
                tmp = mem64[stack + frame.n_slots]
                if s_i <u tmp then
                    tmp := s_i
                    tmp <<= 5
                    tmp2 = mem64[stack + frame.slot_tbl]
                    tmp += tmp2
                    tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                    if tmp2 >=u codegen.SLOT_STACK_LIM then
                        tmp2 = mem32[tmp + codegen.SlotInfo.size]
                        if tmp2 >u 8 then
                            tmp2 += 7
                            tmp2 >>= 3
                            tmp2 <<= 3
                            a0 = mem64[stack + frame.tmp_val]
                            mem32[tmp + codegen.SlotInfo.frame_off] = a0
                            a0 += tmp2
                            mem64[stack + frame.tmp_val] = a0
                            s_n += 1
                        end
                    end
                    s_i += 1
                    goto .stk_agg_cnt
                end
            mem64[stack + frame.n_stk_loc] = s_n

            tmp = mem64[stack + frame.has_calls]
            tmp2 = mem64[stack + frame.used_sm]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.n_stk_loc]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.n_spills]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.n_vspills]
            tmp |= tmp2
            tmp2 = mem64[stack + frame.xargs_n]
            tmp |= tmp2
            tmp2 = mem32[s_np + defs.AstNode.flags]
            movi @a0, defs.NFLG_HAS_DEFER
            tmp2 &= a0
            if tmp2 ~= 0 then
                tmp = 1
            end
            mem64[stack + frame.has_frame] = tmp

            // Optional export comment
            tmp = mem32[s_np + defs.AstNode.flags]
            tmp &= defs.NFLG_EXPORT_C
            if tmp ~= 0 then
                addr.near @a0, codegen.s_export_c_cmt
                invoke hsys.out_cstr
            end

            // Issue #167: Emit // @hydro-local and // @loc provenance right before function label
            a0 = mem32[s_np + defs.AstNode.d]
            a1 = mem64[stack + frame.slot_tbl]
            a2 = mem64[stack + frame.n_slots]
            invoke emit_slots.emit_hydro_locals
            tmp = 0
            mem64[state + defs.State.last_loc_line] = tmp
            a0 = mem32[s_np + defs.AstNode.line]
            a1 = 0
            invoke emit_slots.emit_loc

            // align 4 + <name>:
            addr.near @a0, codegen.s_align4
            invoke hsys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke emit_expr.sym_name
            tmp = mem32[s_np + defs.AstNode.flags]
            tmp &= defs.NFLG_KEEP_PREFIX | defs.NFLG_KEEP_C_NAME
            if tmp == 0 then
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr
            else
                a0 = ':'
                invoke hsys.out_ch
                a0 = ' '
                invoke hsys.out_ch
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_KEEP_PREFIX
                tmp2 = mem32[s_np + defs.AstNode.flags]
                tmp2 &= defs.NFLG_KEEP_C_NAME
                if tmp2 == 0 then
                    addr.near @a0, parser.keep_prefix
                elseif tmp == 0 then
                    addr.near @a0, parser.keep_c_name
                else
                    addr.near @a0, parser.keep_both
                end
                invoke hsys.out_cstr
                invoke hsys.out_nl
            end

            // do portable + register aliases
            addr.near @a0, codegen.s_fn_hdr_pfx
            invoke hsys.out_cstr
            tmp = mem64[state + defs.State.target_abi]
            if tmp ~= defs.ABI_PORTABLE then
                if tmp ~= defs.ABI_WIN64_X64 then
                    addr.near @a0, codegen.s_fn_hdr_a45
                    invoke hsys.out_cstr
                end
            end

            // Emit promoted register aliases: `let r_s<k> @ abi.s<k>, ...` and `r_s<5+m> @ abi.arg<m>, ...`
            s_n = mem64[stack + frame.used_sm]
            tmp2 = mem64[stack + frame.used_vm]
            s_n |= tmp2
            if s_n ~= 0 then
                addr.near @a0, codegen.s_let_rs_pfx
                invoke hsys.out_cstr
                tmp = 0
                mem64[stack + frame.tmp_val] = tmp
                s_i = 0
                s_n = 1
                while s_i <u codegen.GP_CALLEE_CNT do
                    tmp2 = mem64[stack + frame.used_sm]
                    tmp2 &= s_n
                    if tmp2 ~= 0 then
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_comma_sp
                            invoke hsys.out_cstr
                        end
                        addr.near @a0, codegen.s_rs_pfx
                        invoke hsys.out_cstr
                        a0 := s_i
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_at_abi_s
                        invoke hsys.out_cstr
                        a0 := s_i
                        invoke hsys.out_u64
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end
                    s_n <<= 1
                    s_i += 1
                end
                s_i = 0
                s_n = 1
                while s_i <u 6 do
                    tmp2 = mem64[stack + frame.used_vm]
                    tmp2 &= s_n
                    if tmp2 ~= 0 then
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_comma_sp
                            invoke hsys.out_cstr
                        end
                        addr.near @a0, codegen.s_rs_pfx
                        invoke hsys.out_cstr
                        a0 := s_i
                        a0 += codegen.GP_VOL_BASE
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_at_abi_arg
                        invoke hsys.out_cstr
                        a0 := s_i
                        invoke hsys.out_u64
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end
                    s_n <<= 1
                    s_i += 1
                end
                invoke hsys.out_nl
            end

            // Win64 guard-page stack probe for frames >= 4096 bytes (runs before s_get_arg4 while t0/t1 are free)
            tmp = mem64[stack + frame.has_frame]
            if tmp ~= 0 then
                tmp2 = mem64[stack + frame.n_spills]
                tmp2 <<= 3
				tmp = mem64[stack + frame.n_vspills]
				tmp <<= 4
				a0 = mem64[stack + frame.has_vec]
				a0 &= 2
				if a0 ~= 0 then
					tmp <<= 1
				end
				tmp2 += tmp
				// Seed the frame budget with the same spill bytes used by the probe.
				mem64[stack + frame.f_bytes] = tmp2
                tmp = mem64[stack + frame.xargs_n]
                tmp <<= 3
                tmp2 += tmp
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_HAS_DEFER
                if tmp ~= 0 then
                    tmp2 += 16
                end
                tmp2 += 128 // headroom for saved regs + Win64 shadow/outargs
                s_i = 0
                s_n = mem64[s_sym + defs.Sym.aux]
                while s_i <u s_n do
                    tmp := s_i
                    tmp <<= 5
                    a0 = mem64[stack + frame.slot_tbl]
                    tmp += a0
                    a1 = mem32[tmp + codegen.SlotInfo.reg]
                    if a1 >=u codegen.SLOT_STACK_LIM then
                        a0 = mem32[tmp + codegen.SlotInfo.size]
                        if a0 >u 8 then
                            a0 += 7
                            a0 >>= 3
                            a0 <<= 3
                            tmp2 += a0
                        else
                            tmp2 += 8
                        end
                    end
                    s_i += 1
                end
                movi @tmp, 4096
                if tmp2 >=u tmp then
                    // Account for 4096-byte AArch64 split-frame rounding + 1 guard page
                    tmp2 += 4095
                    tmp2 >>= 12
                    tmp2 += 1
                    mem64[stack + frame.tmp_val] = tmp2
                    a0 = mem64[state + defs.State.next_lbl]
                    tmp = a0
                    tmp += 1
                    mem64[state + defs.State.next_lbl] = tmp
                    mem64[stack + frame.need_comma] = a0
                    addr.near @a0, codegen.s_w64_probe_1
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.tmp_val]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_w64_probe_2
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_w64_probe_3
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_w64_probe_4
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.tmp_val]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_w64_probe_5
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_w64_probe_6
                    invoke hsys.out_cstr
                    a0 = mem64[stack + frame.need_comma]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_w64_probe_7
                    invoke hsys.out_cstr
                end
            end

            // Capture x86 stack words before the frame moves rsp. AArch64 keeps x6 live.
            tmp = mem64[stack + frame.argc]
            if tmp == 7 then
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_EXPORT_C
                if tmp ~= 0 then
                    addr.near @a0, codegen.s_capture_arg6
                    invoke hsys.out_cstr
                end
            end
            tmp = mem64[stack + frame.argc]
            if tmp == 5 then
                addr.near @a0, codegen.s_get_arg4
                invoke hsys.out_cstr
            elseif tmp >=u 6 then
                addr.near @a0, codegen.s_get_arg45
                invoke hsys.out_cstr
            end

            tmp = mem64[stack + frame.has_frame]
            if tmp ~= 0 then
                addr.near @a0, codegen.s_frame_pfx
                invoke hsys.out_cstr

                tmp = 0
                mem64[stack + frame.need_comma] = tmp

                // Optional `save [abi.lr,] abi.s<k>, ...` (only for used_sm bits)
                tmp = mem64[stack + frame.has_calls]
                tmp2 = mem64[stack + frame.used_sm]
                tmp |= tmp2
                if tmp ~= 0 then
                    addr.near @a0, codegen.s_save_pfx
                    invoke hsys.out_cstr
                    tmp = 0
                    mem64[stack + frame.tmp_val] = tmp

                    tmp = mem64[stack + frame.has_calls]
                    if tmp ~= 0 then
                        addr.near @a0, codegen.s_abi_lr
                        invoke hsys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end

                    s_i = 0
                    s_n = 1
                    while s_i <u codegen.GP_CALLEE_CNT do
                        tmp2 = mem64[stack + frame.used_sm]
                        tmp2 &= s_n
                        if tmp2 ~= 0 then
                            tmp = mem64[stack + frame.tmp_val]
                            if tmp ~= 0 then
                                addr.near @a0, codegen.s_comma_sp
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, codegen.s_abi_s
                            invoke hsys.out_cstr
                            a0 := s_i
                            invoke hsys.out_u64
                            tmp = 1
                            mem64[stack + frame.tmp_val] = tmp
                        end
                        s_n <<= 1
                        s_i += 1
                    end
                    tmp = 1
                    mem64[stack + frame.need_comma] = tmp
                end

                // Optional `locals(...)` (omitted when all locals are promoted and n_spills == 0 and n_vspills == 0!)
                tmp = mem64[stack + frame.n_stk_loc]
                tmp2 = mem64[stack + frame.n_spills]
                tmp |= tmp2
                tmp2 = mem64[stack + frame.n_vspills]
                tmp |= tmp2
                tmp2 = mem64[stack + frame.xargs_n]
                tmp |= tmp2
                tmp2 = mem32[s_np + defs.AstNode.flags]
                movi @a0, defs.NFLG_HAS_DEFER
                tmp2 &= a0
                if tmp2 ~= 0 then
                    tmp = 1
                end
                if tmp ~= 0 then
                    tmp = mem64[stack + frame.need_comma]
                    if tmp ~= 0 then
                        addr.near @a0, codegen.s_comma_sp
                        invoke hsys.out_cstr
                    end
                    addr.near @a0, codegen.s_locals_pfx
                    invoke hsys.out_cstr

                    tmp = 0
                    mem64[stack + frame.tmp_val] = tmp // loc_comma

                    // Emit the unpromoted e suffix (Tier 1, 8 B each)
                    s_n = mem64[stack + frame.n_spills]
                    s_i = mem64[stack + frame.e_first]
                    s_n += s_i
                    while s_i <u s_n do
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_comma_sp
                            invoke hsys.out_cstr
                        end
                        a0 = 101 // 'e'
                        invoke hsys.out_ch
                        a0 := s_i
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_colon_u64
                        invoke hsys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                        s_i += 1
                    end

                    // Emit defer return-value save slots dr0, dr1 (Tier 1, 8 B each)
                    tmp = mem32[s_np + defs.AstNode.flags]
                    movi @a0, defs.NFLG_HAS_DEFER
                    tmp &= a0
                    if tmp ~= 0 then
                        tmp2 = mem64[stack + frame.f_bytes]
                        tmp2 += 16
                        mem64[stack + frame.f_bytes] = tmp2
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_comma_sp
                            invoke hsys.out_cstr
                        end
                        addr.near @a0, codegen.s_defer_ret0_decl
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_comma_sp
                        invoke hsys.out_cstr
                        addr.near @a0, codegen.s_defer_ret1_decl
                        invoke hsys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end

                    // Emit stack-homed scalar local slots (Tier 2, size <= 8, 8 B each)
                    s_n = mem64[stack + frame.n_slots]
                    s_i = 0
                    while s_i <u s_n do
                        tmp := s_i
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                        if tmp2 >=u codegen.SLOT_STACK_LIM then
                            tmp2 = mem32[tmp + codegen.SlotInfo.size]
                            if tmp2 <=u 8 then
                                tmp = mem64[stack + frame.tmp_val]
                                if tmp ~= 0 then
                                    addr.near @a0, codegen.s_comma_sp
                                    invoke hsys.out_cstr
                                end
                                a0 = 108 // 'l'
                                invoke hsys.out_ch
                                a0 := s_i
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_colon_u64
                                invoke hsys.out_cstr
                                tmp2 = mem64[stack + frame.f_bytes]
                                tmp2 += 8
                                mem64[stack + frame.f_bytes] = tmp2
                                tmp = 1
                                mem64[stack + frame.tmp_val] = tmp
                            end
                        end
                        s_i += 1
                    end

                    // Emit stack-homed aggregate local slots (Tier 3, size > 8, rounded to 8 B)
                    s_n = mem64[stack + frame.n_slots]
                    s_i = 0
                    while s_i <u s_n do
                        tmp := s_i
                        tmp <<= 5
                        tmp2 = mem64[stack + frame.slot_tbl]
                        tmp += tmp2
                        tmp2 = mem32[tmp + codegen.SlotInfo.reg]
                        if tmp2 >=u codegen.SLOT_STACK_LIM then
                            tmp2 = mem32[tmp + codegen.SlotInfo.size]
                            if tmp2 >u 8 then
                                tmp2 += 7
                                tmp2 >>= 3
                                tmp2 <<= 3
                                mem64[stack + frame.need_comma] = tmp2
                                tmp = mem64[stack + frame.tmp_val]
                                if tmp ~= 0 then
                                    addr.near @a0, codegen.s_comma_sp
                                    invoke hsys.out_cstr
                                end
                                a0 = 108 // 'l'
                                invoke hsys.out_ch
                                a0 := s_i
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_colon_sp
                                invoke hsys.out_cstr
                                addr.near @a0, codegen.s_u8_lbrack
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.need_comma]
                                invoke hsys.out_u64
                                a0 = 93 // ']'
                                invoke hsys.out_ch
                                tmp = mem64[stack + frame.f_bytes]
                                tmp2 = mem64[stack + frame.need_comma]
                                tmp += tmp2
                                mem64[stack + frame.f_bytes] = tmp
                                tmp = 1
                                mem64[stack + frame.tmp_val] = tmp
                            end
                        end
                        s_i += 1
                    end

                    // Keep 16-byte slots in functions with no wide vectors.
                    s_n = mem64[stack + frame.n_vspills]
                    s_i = 0
                    while s_i <u s_n do
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_comma_sp
                            invoke hsys.out_cstr
                        end
                        a0 = 118 // 'v'
                        invoke hsys.out_ch
                        a0 := s_i
                        invoke hsys.out_u64
                        tmp = mem64[stack + frame.has_vec]
                        tmp &= 2
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_vspill_wide
                        else
                            addr.near @a0, codegen.s_vspill_decl
                        end
                        invoke hsys.out_cstr
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                        s_i += 1
                    end

                    // Emit caller extended-arg pack: xargs: u64[N] (N = max extra params beyond 5)
                    s_n = mem64[stack + frame.xargs_n]
                    if s_n ~= 0 then
                        tmp = mem64[stack + frame.tmp_val]
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_comma_sp
                            invoke hsys.out_cstr
                        end
                        addr.near @a0, codegen.s_xargs_pfx
                        invoke hsys.out_cstr
                        a0 := s_n
                        invoke hsys.out_u64
                        a0 = 93 // ']'
                        invoke hsys.out_ch
                        tmp = s_n
                        tmp <<= 3
                        tmp2 = mem64[stack + frame.f_bytes]
                        tmp2 += tmp
                        mem64[stack + frame.f_bytes] = tmp2
                        tmp = 1
                        mem64[stack + frame.tmp_val] = tmp
                    end

                    // Include outgoing words when computing total AArch64 frame body size;
                    // if > 4095 bytes and not a multiple of 4096, pad to next 4096B boundary
                    // so single-instruction `sub sp, sp, #imm, lsl #12` always assembles cleanly.
                    tmp = mem32[s_np + defs.AstNode.flags]
                    tmp &= defs.NFLG_HAS_WIDE_CALL
                    if tmp ~= 0 then
                        tmp2 = mem64[state + defs.State.target_abi]
                        if tmp2 == defs.ABI_PORTABLE then
                            goto .add_outargs48_sz
                        elseif tmp2 == defs.ABI_WIN64_X64 then
                        .add_outargs48_sz:
                            tmp2 = mem64[stack + frame.f_bytes]
                            tmp = mem32[s_np + defs.AstNode.flags]
                            tmp &= defs.NFLG_NATIVE_SEVEN
                            if tmp ~= 0 then
                                tmp2 += 64
                            else
                                tmp2 += 48
                            end
                            mem64[stack + frame.f_bytes] = tmp2
                        end
                    end
                    tmp = mem64[stack + frame.f_bytes]
                    tmp2 = 4095
                    if tmp >u tmp2 then
                        tmp &= tmp2
                        if tmp ~= 0 then
                            tmp2 = 4096
                            tmp2 -= tmp
                            tmp = mem64[stack + frame.f_bytes]
                            tmp += tmp2
                            mem64[stack + frame.f_bytes] = tmp
                            mem64[stack + frame.need_comma] = tmp2
                            tmp = mem64[stack + frame.tmp_val]
                            if tmp ~= 0 then
                                addr.near @a0, codegen.s_comma_sp
                                invoke hsys.out_cstr
                            end
                            addr.near @a0, codegen.s_fpad_pfx
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.need_comma]
                            invoke hsys.out_u64
                            a0 = 93 // ']'
                            invoke hsys.out_ch
                        end
                    end

                    addr.near @a0, codegen.s_rparen
                    invoke hsys.out_cstr
                end
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_NATIVE_SEVEN
                if tmp ~= 0 then
                    tmp2 = mem64[state + defs.State.target_abi]
                    if tmp2 == defs.ABI_SYSV_X64 then
                        goto .one_stack_word
                    elseif tmp2 == defs.ABI_DARWIN_X64 then
                    .one_stack_word:
                        addr.near @a0, codegen.s_outargs16
                        invoke hsys.out_cstr
                    elseif tmp2 == defs.ABI_WIN64_X64 then
                        goto .three_stack_words
                    elseif tmp2 == defs.ABI_PORTABLE then
                    .three_stack_words:
                        addr.near @a0, codegen.s_outargs64
                        invoke hsys.out_cstr
                    end
                    goto .outargs_done
                end
                tmp = mem32[s_np + defs.AstNode.flags]
                tmp &= defs.NFLG_HAS_WIDE_CALL
                if tmp ~= 0 then
                    tmp2 = mem64[state + defs.State.target_abi]
                    if tmp2 == defs.ABI_PORTABLE then
                        goto .emit_outargs48
                    elseif tmp2 == defs.ABI_WIN64_X64 then
                    .emit_outargs48:
						// A save-only frame has no locals clause to account for outargs.
						tmp = mem64[stack + frame.f_bytes]
						if tmp == 0 then
							tmp = 48
							mem64[stack + frame.f_bytes] = tmp
						end
                        addr.near @a0, codegen.s_comma_outargs48
                        invoke hsys.out_cstr
                    end
                end
            .outargs_done:
                addr.near @a0, codegen.s_comma_align16
                invoke hsys.out_cstr
            end

            // Store incoming 5th/6th params (already captured in t0/t1) BEFORE params 0..3
            s_i = mem32[s_np + defs.AstNode.a]
            s_n = 0
            while s_i ~= 0 do
				tmp = 0
				mem64[stack + frame.p_idx] = tmp
			.wide_word:
                if s_n >=u 4 then
                    a0 := s_i
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.d]
                    invoke sema.sym_ptr
                    tmp = mem32[r0 + defs.Sym.slot]
                    tmp2 = mem32[r0 + defs.Sym.type_id]
                    mem64[stack + frame.best_slot] = tmp
                    mem64[stack + frame.best_score] = tmp2
                    tmp = mem32[s_np + defs.AstNode.flags]
                    tmp &= defs.NFLG_EXPORT_C
                    if s_n == 5 then
                        tmp2 = mem64[stack + frame.argc]
                        if tmp ~= 0 then
                            tmp2 = 6
                        end
                        if tmp2 <=u 6 then
                            addr.near @a0, codegen.s_t0_mov_t1
                            invoke hsys.out_cstr
                        else
                            addr.near @a0, codegen.s_t0_ld64_t1
                            invoke hsys.out_cstr
                        end
                    elseif s_n >u 5 then
                        if tmp ~= 0 then
                            addr.near @a0, codegen.s_get_arg6
                            invoke hsys.out_cstr
                            goto .wide_ready
                        end
                        // Load extra param from caller pack pointer captured in t1
                        tmp = s_n
                        tmp -= 5
                        tmp <<= 3
                        mem64[stack + frame.xoff] = tmp
                        addr.near @a0, codegen.s_t0_ld64_t1_p
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.xoff]
                        invoke hsys.out_u64
                        addr.near @a0, codegen.s_rbrack_nl
                        invoke hsys.out_cstr
                    end
                .wide_ready:
					tmp = mem64[stack + frame.p_idx]
					if tmp ~= 0 then
						addr.near @a0, codegen.s_st_l
						invoke hsys.out_cstr
						a0 = mem64[stack + frame.best_slot]
						invoke hsys.out_u64
						addr.near @a0, codegen.s_span_arg_len
						invoke hsys.out_cstr
						goto .p45_next
					end
                    a0 = mem64[stack + frame.best_score]
                    invoke emit_slots.repr_type
                    tmp = mem32[r0 + defs.TypeDesc.kind]
                    if tmp == defs.TY_VEC then
                        a0 := r0
                        invoke emit_vec.storage_lanes
                        tmp2 := r0
                        if tmp2 >u 2 then
                            mem64[stack + frame.tmp_val] = tmp2
                            a0 = 0
                            a1 = 0
                            a2 := tmp2
                            invoke emit_vec.emit_vec_load_ptr
                            addr.near @a0, codegen.s_addr_l
                            invoke hsys.out_cstr
                            a0 = mem64[stack + frame.best_slot]
                            invoke hsys.out_u64
                            invoke hsys.out_nl
                            a0 = 0
                            a1 = 0
                            a2 = mem64[stack + frame.tmp_val]
                            invoke emit_vec.emit_vec_store_ptr
                            goto .p45_next
                        end
                    end
                    a0 = mem64[stack + frame.best_score]
                    invoke emit_slots.normalize_t0
                    a0 = mem64[stack + frame.best_slot]
                    invoke emit_slots.store_slot_t0
                .p45_next:
                end
				tmp = mem64[stack + frame.p_idx]
				if tmp == 0 then
					a0 := s_i
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.type_id]
					invoke emit_slots.is_span
					if r0 ~= 0 then
						mem64[stack + frame.p_idx] = r0
						s_n += 1
						goto .wide_word
					end
				end
                a0 := s_i
                invoke parser.node_ptr
                s_i = mem32[r0 + defs.AstNode.next]
                s_n += 1
            end

            // Capture peephole start BEFORE param spills so `frame.l<K> = a<N>; t0 = frame.l<K>` folds to `t0 := a<N>`
            tmp = mem64[state + defs.State.out_len]
            mem64[stack + frame.body_start] = tmp

            // Copy incoming params a0..a{min(argc,4)-1} into promoted r_sK or frame.l<slot>
            // Normalize sub-64-bit integer params on entry so 64-bit indexed addressing is always clean
            s_i = mem32[s_np + defs.AstNode.a]
            s_n = 0
            while s_i ~= 0 do
                if s_n >=u 4 then
                    break
                end
                a0 := s_i
                invoke parser.node_ptr
                a0 = mem32[r0 + defs.AstNode.d]
                invoke sema.sym_ptr
                tmp = mem32[r0 + defs.Sym.slot]
                tmp2 = mem32[r0 + defs.Sym.type_id]
                mem64[stack + frame.best_slot] = tmp
                mem64[stack + frame.best_score] = tmp2
                a0 := tmp2
                invoke emit_slots.repr_type
                tmp = mem32[r0 + defs.TypeDesc.kind]
                tmp2 = mem32[r0 + defs.TypeDesc.size]
                if tmp == defs.TY_VEC then
                    if tmp2 >u 8 then
                        a0 := r0
                        invoke emit_vec.storage_lanes
                        mem64[stack + frame.tmp_val] = r0
                        addr.near @a0, codegen.s_t0_mov_a_pfx
                        invoke hsys.out_cstr
                        a0 := s_n
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        addr.near @a0, codegen.s_addr_t1_l
                        invoke hsys.out_cstr
                        a0 = mem64[stack + frame.best_slot]
                        invoke hsys.out_u64
                        invoke hsys.out_nl
                        a0 = 0
                        a1 = 0
                        a2 = mem64[stack + frame.tmp_val]
                        invoke emit_vec.emit_vec_load_ptr
                        a0 = 0
                        a1 = 1
                        a2 = mem64[stack + frame.tmp_val]
                        invoke emit_vec.emit_vec_store_ptr
                        goto .p_next
                    end
                end
                if tmp == defs.TY_INT then
                    goto .p_norm_chk
                elseif tmp == defs.TY_UINT then
                .p_norm_chk:
                    if tmp2 <u 8 then
                        a0 = mem64[stack + frame.best_slot]
                        invoke emit_slots.get_slot_reg
                        if r0 <u codegen.GP_SLOT_LIMIT then
                            mem64[stack + frame.tmp_val] = r0
                            a0 = mem64[stack + frame.best_score]
                            invoke emit_slots.is_u32_type
                            if r0 ~= 0 then
                                addr.near @a0, codegen.s_rs_ind
                                invoke hsys.out_cstr
                                a0 = mem64[stack + frame.tmp_val]
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_colon32_mov_a
                                invoke hsys.out_cstr
                                a0 := s_n
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_zext32_rs_2
                                invoke hsys.out_cstr
                            else
                                a0 = mem64[stack + frame.best_slot]
                                a1 := s_n
                                invoke emit_slots.store_slot_arg
                                a0 = mem64[stack + frame.best_score]
                                a1 = mem64[stack + frame.tmp_val]
                                invoke emit_slots.normalize_rs
                            end
                            goto .p_next
                        else
                            a0 = mem64[stack + frame.best_score]
                            invoke emit_slots.is_u32_type
                            if r0 ~= 0 then
                                addr.near @a0, codegen.s_t0_32_mov_a_pfx
                                invoke hsys.out_cstr
                                a0 := s_n
                                invoke hsys.out_u64
                                addr.near @a0, codegen.s_zext32_rs_2
                                invoke hsys.out_cstr
                            else
                                addr.near @a0, codegen.s_t0_mov_a_pfx
                                invoke hsys.out_cstr
                                a0 := s_n
                                invoke hsys.out_u64
                                invoke hsys.out_nl
                                a0 = mem64[stack + frame.best_score]
                                invoke emit_slots.normalize_t0
                            end
                            a0 = mem64[stack + frame.best_slot]
                            invoke emit_slots.store_slot_t0
                            goto .p_next
                        end
                    end
                end
                a0 = mem64[stack + frame.best_slot]
                a1 := s_n
                invoke emit_slots.store_slot_arg
            .p_next:
				a0 = mem64[stack + frame.best_score]
				invoke emit_slots.is_span
				if r0 ~= 0 then
					s_n += 1
					if s_n <u 4 then
						addr.near @a0, codegen.s_t0_mov_a_pfx
						invoke hsys.out_cstr
						a0 := s_n
						invoke hsys.out_u64
						invoke hsys.out_nl
						addr.near @a0, codegen.s_st_l
						invoke hsys.out_cstr
						a0 = mem64[stack + frame.best_slot]
						invoke hsys.out_u64
						addr.near @a0, codegen.s_span_arg_len
						invoke hsys.out_cstr
					end
				end
                a0 := s_i
                invoke parser.node_ptr
                s_i = mem32[r0 + defs.AstNode.next]
                s_n += 1
            end

            // Emit function body (in tail position)
            // Reset defer stack and emit body (tail position = 1)
            tmp = 0
            mem64[state + defs.State.defer_cnt] = tmp
            mem64[state + defs.State.defer_loop_base] = tmp
            a0 = mem32[s_np + defs.AstNode.c]
            a1 = 0
            a2 = 1
            invoke emit_stmt.stmt

            // Opt 5: Basic-block store-reload forwarding + unread frame.e<N> store deletion
			tmp = mem64[stack + frame.e_regs + codegen.TempHomes.assembly]
			if tmp == 0 then
				a0 = mem64[stack + frame.body_start]
				invoke peephole_fn_body
			end

			tmp = mem64[state + defs.State.cur_fn_calls_none]
			if tmp ~= 0 then
				tmp = mem64[stack + frame.has_calls]
				if tmp ~= 0 then
					a0 = mem32[s_np + defs.AstNode.line]
					addr.near @a1, codegen.s_limit_calls
					invoke hsys.diag_err
				end
			end
			tmp = mem64[state + defs.State.cur_fn_has_spills_max]
			if tmp ~= 0 then
				tmp = mem64[stack + frame.scalar_spills]
				tmp2 = mem64[state + defs.State.cur_fn_e_spill_cnt]
				tmp += tmp2
				tmp2 = mem64[stack + frame.n_vspills]
				tmp += tmp2
				tmp2 = mem64[state + defs.State.cur_fn_spills_max]
				if tmp >u tmp2 then
					a0 = mem32[s_np + defs.AstNode.line]
					addr.near @a1, codegen.s_limit_spills
					invoke hsys.diag_err
				end
			end
			tmp = mem64[state + defs.State.cur_fn_has_stack_max]
			if tmp ~= 0 then
				tmp = mem64[stack + frame.has_frame]
				if tmp ~= 0 then
					a0 = mem64[stack + frame.f_bytes]
					a1 = mem64[stack + frame.used_sm]
					a2 = mem32[s_np + defs.AstNode.flags]
					invoke frame_bytes
					tmp = mem64[state + defs.State.cur_fn_stack_max]
					if r0 >u tmp then
						a0 = mem32[s_np + defs.AstNode.line]
						addr.near @a1, codegen.s_limit_stack
						invoke hsys.diag_err
					end
				end
			end
            // Clear active slot table (reusable slot_scratch stays owned by State)
            tmp = 0
            mem64[state + defs.State.slot_reg_tbl] = tmp
            mem64[state + defs.State.slot_cap] = tmp
            mem64[state + defs.State.cur_fn_e_reg_tbl] = tmp

            // Emit shared return label epilogue
            addr.near @a0, codegen.s_fn_ftr_lbl_pfx
            invoke hsys.out_cstr
            a0 = mem64[state + defs.State.cur_ret_lbl]
            invoke hsys.out_u64
            tmp = mem64[stack + frame.has_frame]
            if tmp ~= 0 then
                addr.near @a0, codegen.s_fn_ftr_framed
            else
                addr.near @a0, codegen.s_fn_ftr_frameless_tail
            end
            invoke hsys.out_cstr

            // If function emitted any dense jump table, promote all local `.L<digits>` labels
            // in this function to non-dot `_L<digits>` labels so `cc_try_jumptable` proves 100%
            // without non-dot arm labels resetting dot-label scope, then flush this function's
            // jump tables inline inside the owning region (text) right after the function epilogue.
            tmp = mem64[state + defs.State.cur_fn_has_jt]
            if tmp ~= 0 then
                s_i = mem64[stack + frame.fn_out_start]
                s_n = mem64[state + defs.State.out_len]
                a0 = mem64[state + defs.State.out_buf]
                if s_n >=u 4 then
                    s_n -= 3
                    while s_i <u s_n do
                        a1 := a0
                        a1 += s_i
                        tmp = mem8[a1]
                        // Skip // comments to end of line
                        if tmp == 47 then // '/'
                            tmp2 = mem8[a1 + 1]
                            if tmp2 == 47 then
                                s_i += 2
                                while s_i <u s_n do
                                    tmp2 = mem8[a0 + s_i]
                                    if tmp2 == 10 then
                                        break
                                    end
                                    s_i += 1
                                end
                                continue
                            end
                        end
                        // Skip string literals "..."
                        if tmp == 34 then // '"'
                            s_i += 1
                            while s_i <u s_n do
                                tmp2 = mem8[a0 + s_i]
                                if tmp2 == 34 then
                                    s_i += 1
                                    break
                                elseif tmp2 == 10 then
                                    break
                                end
                                s_i += 1
                            end
                            continue
                        end
                        if tmp == 32 then
                            goto .jt_chk_dot
                        elseif tmp == 10 then
                            goto .jt_chk_dot
                        elseif tmp == 9 then
                        .jt_chk_dot:
                            tmp = mem8[a1 + 1]
                            if tmp == 46 then // '.'
                                tmp = mem8[a1 + 2]
                                if tmp == 76 then // 'L'
                                    tmp = mem8[a1 + 3]
                                    if tmp >=u 48 then // '0'
                                        if tmp <=u 57 then // '9'
                                            tmp = 95 // '_'
                                            mem8[a1 + 1] = tmp
                                        end
                                    end
                                end
                            end
                        end
                        s_i += 1
                    end
                end
                invoke emit_jump_tables
            end
        .ret:
        end
        ret
    end

contract func
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
func:
    do
        let a0 @ abi.arg0, s_id @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_id := a0
            invoke codegen.func_contract
            a0 := s_id
            invoke func_body
        end
        ret
    end

include once "emit_exports.asm"

contract import_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
import_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_np @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            invoke parser.node_ptr
            s_np := r0
            addr.near @a0, codegen.s_import_pfx
            invoke hsys.out_cstr
            s_ptr = mem64[s_np + defs.AstNode.ptr]
            s_len = mem64[s_np + defs.AstNode.len]
            a0 = mem64[state + defs.State.graph]
            if a0 ~= 0 then
                a0 := s_ptr
                a1 := s_len
                invoke graph.emit_path
                goto .path_done
            end
            a0 := s_ptr
            a1 := s_len
            invoke hsys.out_bytes
        .path_done:
            addr.near @a0, codegen.s_import_as
            invoke hsys.out_cstr
            a0 = mem32[s_np + defs.AstNode.a]
            if a0 ~= 0 then
                invoke parser.node_ptr
                a1 = mem64[r0 + defs.AstNode.len]
                a0 = mem64[r0 + defs.AstNode.ptr]
                invoke hsys.out_bytes
            end
            s_ptr = mem64[s_np + defs.AstNode.val]
            if s_ptr ~= 0 then
                addr.near @a0, codegen.s_import_req
                invoke hsys.out_cstr
                a0 := s_ptr
                a0 >>= 32
                a0 &= 0xffff
                invoke hsys.out_u64
                a0 = '.'
                invoke hsys.out_ch
                a0 := s_ptr
                a0 >>= 16
                a0 &= 0xffff
                invoke hsys.out_u64
                a0 = '.'
                invoke hsys.out_ch
                a0 := s_ptr
                a0 &= 0xffff
                invoke hsys.out_u64
            end
            invoke hsys.out_nl
			a0 = mem32[s_np + defs.AstNode.flags]
			a0 &= defs.NFLG_EXPORT
			if a0 ~= 0 then
				a0 := s_np
				invoke emit_exports.aliases
			end
        end
        ret
    end

contract shader_emit_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
shader_emit_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0
        frame save abi.lr, abi.s0, align 16
            invoke parser.node_ptr
            s_np := r0
			a0 = mem32[s_np + defs.AstNode.op]
			if a0 ~= defs.PLACE_REGION then
				a0 = mem32[s_np + defs.AstNode.line]
				addr.near @a1, .direct_only
				invoke hsys.diag_err
				goto .done
			end
            addr.near @a0, codegen.s_emit_pfx
            invoke hsys.out_cstr
            a0 = mem64[s_np + defs.AstNode.ptr]
            a1 = mem64[s_np + defs.AstNode.len]
            invoke hsys.out_bytes
            a0 = mem32[s_np + defs.AstNode.a]
            if a0 ~= 0 then
				a0 = 46 // '.'
				invoke hsys.out_ch
				a0 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                a1 = mem64[r0 + defs.AstNode.len]
                a0 = mem64[r0 + defs.AstNode.ptr]
                invoke hsys.out_bytes
            end
            invoke hsys.out_nl
		.done:
        end
        ret
    end
.direct_only: byte "link roots and C aliases require direct sapphire build", 0
image_direct_msg: byte "image placement requires direct sapphire build", 0

contract enum_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
enum_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0, s_sym @ abi.s1, s_cur @ abi.s2, s_vp @ abi.s3, s_signed @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            invoke parser.node_ptr
            s_np := r0
            a0 = mem32[s_np + defs.AstNode.d]
            invoke sema.sym_ptr
            s_sym := r0
            a0 = mem32[s_sym + defs.Sym.type_id]
            invoke emit_slots.repr_type
            a0 = mem32[r0 + defs.TypeDesc.count]
            s_vp := a0
            invoke emit_slots.repr_type
            s_signed = mem32[r0 + defs.TypeDesc.kind]

            // Exported enums emit `// hydro: enum <Name>: <IntType>` ... `// hydro: end`
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_EXPORT
            if a0 ~= 0 then
                addr.near @a0, codegen.s_hydro_enum_pfx
                invoke hsys.out_cstr
                a0 = mem32[s_np + defs.AstNode.d]
                invoke emit_expr.sym_name
                addr.near @a0, codegen.s_colon_sp
                invoke hsys.out_cstr
                a0 := s_vp
                invoke emit_slots.hydro_type
                invoke hsys.out_nl
            end

            addr.near @a0, codegen.s_enum_pfx
            invoke hsys.out_cstr
            a0 = mem32[s_np + defs.AstNode.d]
            invoke emit_expr.sym_name
            invoke hsys.out_nl

            s_cur = mem32[s_np + defs.AstNode.b]
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_vp := r0
                a0 = 9 // '\t'
                invoke hsys.out_ch
                a0 = mem64[s_vp + defs.AstNode.ptr]
                a1 = mem64[s_vp + defs.AstNode.len]
                invoke hsys.out_bytes
                addr.near @a0, codegen.s_sp_eq_sp
                invoke hsys.out_cstr
                a0 = mem64[s_vp + defs.AstNode.val]
                if s_signed == defs.TY_INT then
                    invoke hsys.out_i64
                else
                    invoke hsys.out_u64
                end
                invoke hsys.out_nl
                s_cur = mem32[s_vp + defs.AstNode.next]
            end
            addr.near @a0, codegen.s_end_nl_col0
            invoke hsys.out_cstr
            a0 = mem32[s_np + defs.AstNode.flags]
            a0 &= defs.NFLG_EXPORT
            if a0 ~= 0 then
                addr.near @a0, codegen.s_hydro_end_nl
                invoke hsys.out_cstr
            end
            invoke hsys.out_nl
        end
        ret
    end

// Emit optional naming exceptions and terminate a constant declaration.
contract const_name_nl
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_max 400
	stack_net 0
end
const_name_nl:
	do
		let a0 @ abi.arg0, name_flags @ abi.s0
		let prefix @ abi.t0, spelling @ abi.t1
		frame save abi.lr, abi.s0, align 16
			name_flags = a0
			prefix = name_flags
			prefix &= defs.NFLG_KEEP_PREFIX
			spelling = name_flags
			spelling &= defs.NFLG_KEEP_C_NAME
			if prefix ~= 0 then
				a0 = ' '
				invoke hsys.out_ch
				spelling = name_flags
				spelling &= defs.NFLG_KEEP_C_NAME
				if spelling == 0 then
					addr.near @a0, parser.keep_prefix
				else
					addr.near @a0, parser.keep_both
				end
				invoke hsys.out_cstr
			elseif spelling ~= 0 then
				a0 = ' '
				invoke hsys.out_ch
				addr.near @a0, parser.keep_c_name
				invoke hsys.out_cstr
			end
			invoke hsys.out_nl
		end
		ret
	end

contract _const_decl
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_const_decl:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, kind @ abi.t0
		let s_np @ abi.s0, s_sym @ abi.s1, width @ abi.s2, data @ abi.s3, limit @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_np := a0
			width = mem32[s_np + defs.AstNode.op]
			if width ~= 0 then
				addr.near @a0, codegen.s_region_rodata
				invoke hsys.out_cstr
				addr.near @a0, .alignment
				invoke hsys.out_cstr
				a0 = mem32[s_np + defs.AstNode.d]
				invoke emit_expr.sym_name
				addr.near @a0, codegen.s_colon_nl
				invoke hsys.out_cstr
				data = mem64[s_np + defs.AstNode.val]
				limit = mem32[s_np + defs.AstNode.c]
				limit += data
				while data <u limit do
					if width == 1 then
						addr.near @a0, .bytes
						s_sym = mem8[data]
					elseif width == 2 then
						addr.near @a0, .words
						s_sym = mem16[data]
					elseif width == 4 then
						addr.near @a0, .dwords
						s_sym = mem32[data]
					else
						addr.near @a0, .qwords
						s_sym = mem64[data]
					end
					invoke hsys.out_cstr
					a0 := s_sym
					invoke hsys.out_u64
					invoke hsys.out_nl
					data += width
				end
				addr.near @a0, codegen.s_end_top
				invoke hsys.out_cstr
				goto .done
			end
			a0 = mem32[s_np + defs.AstNode.d]
			invoke sema.sym_ptr
			s_sym := r0
			a0 = mem32[s_np + defs.AstNode.d]
			invoke emit_expr.sym_name
			addr.near @a0, codegen.s_sp_eq_sp
			invoke hsys.out_cstr
			a0 = mem32[s_sym + defs.Sym.type_id]
			invoke emit_slots.repr_type
			kind = mem32[r0 + defs.TypeDesc.kind]
			a0 = mem64[s_sym + defs.Sym.val]
			if kind == defs.TY_INT then
				invoke hsys.out_i64
			else
				invoke hsys.out_u64
			end
			a0 = mem32[s_np + defs.AstNode.flags]
			invoke const_name_nl
		.done:
		end
		ret
	end
.alignment: byte "align 16", 10, 0
.bytes: byte "\tbyte ", 0
.words: byte "\tword ", 0
.dwords: byte "\tdword ", 0
.qwords: byte "\tqword ", 0

contract region_p1
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
region_p1:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1, s_sym @ abi.s2
        let kind @ abi.t0, body @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_IMPORT_DECL then
                    a0 := s_cur
                    invoke import_decl
                elseif kind == defs.NK_CONST_DECL then
					a0 := s_np
					invoke _const_decl
                elseif kind == defs.NK_ENUM_DECL then
                    a0 := s_cur
                    invoke enum_decl
                elseif kind == defs.NK_STRUCT_DECL then
                    a0 := s_cur
                    invoke codegen.struct_decl
                elseif kind == defs.NK_SHADER_DECL then
                    a0 := s_cur
                    invoke sh.emit_decl
                elseif kind == defs.NK_FUNC_DECL then
                    body = mem32[s_np + defs.AstNode.c]
                    if body ~= 0 then
                        a0 := s_cur
                        invoke codegen.func_contract
                    end
                elseif kind == defs.NK_NAMESPACE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke region_p1
                elseif kind == defs.NK_CONST_IF then
                    body = mem64[s_np + defs.AstNode.val]
                    if body == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke region_p1
                    elseif body == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke region_p1
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

contract region_p2
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
region_p2:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1
        let kind @ abi.t0, body @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_FUNC_DECL then
                    body = mem32[s_np + defs.AstNode.c]
                    if body ~= 0 then
                        a0 := s_cur
                        invoke func_body
                    end
                elseif kind == defs.NK_RAW_ASM then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    invoke hsys.out_bytes
                    invoke hsys.out_nl
                elseif kind == defs.NK_EMIT_DECL then
                    a0 := s_cur
                    invoke shader_emit_decl
                elseif kind == defs.NK_SHADER_EMIT then
                    a0 := s_cur
                    invoke sh.emit_artifact
                elseif kind == defs.NK_REGION_ALIGN then
                    addr.near @a0, codegen.s_reg_align_sp
                    invoke hsys.out_cstr
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                elseif kind == defs.NK_NAMESPACE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke region_p2
                elseif kind == defs.NK_CONST_IF then
                    body = mem64[s_np + defs.AstNode.val]
                    if body == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke region_p2
                    elseif body == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke region_p2
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

contract region_decl
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
region_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_reg @ abi.s0, s_attrs @ abi.s1, s_req @ abi.s2, s_first @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            invoke parser.node_ptr
            s_reg := r0

            // Pass 1: emit 0-byte declarations (imports, consts, enums, structs, and function contracts) outside region
            a0 = mem32[s_reg + defs.AstNode.a]
            invoke region_p1

            // region <name>[, exec|alloc|write|nobits|relro|allow_simd][, align=N][, requires=f1+f2]
            addr.near @a0, codegen.s_region_pfx
            invoke hsys.out_cstr
            a0 = mem64[s_reg + defs.AstNode.ptr]
            a1 = mem64[s_reg + defs.AstNode.len]
            invoke hsys.out_bytes

            s_attrs:32 = mem32[s_reg + defs.AstNode.op]
            t0 := s_attrs
            t0 &= defs.REG_ATTR_EXEC
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_exec
                invoke hsys.out_cstr
            end
            t0 := s_attrs
            t0 &= defs.REG_ATTR_ALLOC
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_alloc
                invoke hsys.out_cstr
            end
            t0 := s_attrs
            t0 &= defs.REG_ATTR_WRITE
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_write
                invoke hsys.out_cstr
            end
            t0 := s_attrs
            t0 &= defs.REG_ATTR_NOBITS
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_nobits
                invoke hsys.out_cstr
            end
            t0 := s_attrs
            t0 &= defs.REG_ATTR_RELRO
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_relro
                invoke hsys.out_cstr
            end
            t0 := s_attrs
            t0 &= defs.REG_ATTR_ALLOW_SIMD
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_allow_simd
                invoke hsys.out_cstr
            end
            t0 = mem64[s_reg + defs.AstNode.val]
            if t0 ~= 0 then
                addr.near @a0, codegen.s_ra_align
                invoke hsys.out_cstr
                a0 = mem64[s_reg + defs.AstNode.val]
                invoke hsys.out_u64
            end
            s_req:32 = mem32[s_reg + defs.AstNode.b]
            if s_req ~= 0 then
                addr.near @a0, codegen.s_ra_req
                invoke hsys.out_cstr
                s_first = 1
                while s_req ~= 0 do
                    if s_first == 0 then
                        a0 = '+'
                        invoke hsys.out_ch
                    end
                    s_first = 0
                    a0 := s_req
                    invoke parser.node_ptr
                    t0 := r0
                    s_req:32 = mem32[t0 + defs.AstNode.next]
                    a1 = mem64[t0 + defs.AstNode.len]
                    a0 = mem64[t0 + defs.AstNode.ptr]
                    invoke hsys.out_bytes
                end
            end
            invoke hsys.out_nl

            // Pass 2: emit function bodies, raw asm, and emit directives inside region
            a0 = mem32[s_reg + defs.AstNode.a]
            invoke region_p2

            addr.near @a0, codegen.s_end_top
            invoke hsys.out_cstr
            invoke hsys.out_nl
        end
        ret
    end

// ---- String Literal Data Pool Emitter ----

// has_region_decl(head: arg0) -> 1 if module contains any NK_REGION_DECL, else 0
contract has_region_decl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
has_region_decl:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1
        let kind @ abi.t0, taken @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]
                if kind == defs.NK_REGION_DECL then
                    r0 = 1
                    goto .done
                elseif kind == defs.NK_CONST_IF then
                    taken = mem64[s_np + defs.AstNode.val]
                    if taken == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke has_region_decl
                        if r0 ~= 0 then
                            goto .done
                        end
                    elseif taken == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke has_region_decl
                        if r0 ~= 0 then
                            goto .done
                        end
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.next]
            end
            r0 = 0
        .done:
        end
        ret
    end

// ast_calls_wide(node_id: arg0, want_mask: arg1, state) -> ret0 = bitmask of callee flags found (subset of want_mask)
contract ast_calls_wide
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
ast_calls_wide:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_np @ abi.s0, s_cur @ abi.s1, s_mask @ abi.s2, s_acc @ abi.s3
        let kind @ abi.t0, tmp @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a0 == 0 then
                r0 = 0
                goto .done
            end
            if a1 == 0 then
                r0 = 0
                goto .done
            end
            s_mask := a1
            s_acc = 0
            invoke parser.node_ptr
            s_np := r0
            kind = mem32[s_np + defs.AstNode.kind]

            if kind == defs.NK_CALL then
                tmp = mem32[s_np + defs.AstNode.flags]
                movi @a0, defs.NFLG_INDIRECT_CALL
                tmp &= a0
                if tmp ~= 0 then
                    a0 = mem32[s_np + defs.AstNode.a]
                    a1 := s_mask
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                end
                a0 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    tmp = mem32[r0 + defs.Sym.flags]
                    tmp &= s_mask
                    s_acc |= tmp
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                end
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_ASM_TARGET then
				goto .asm_bindings
			elseif kind == defs.NK_ASM_PORTABLE then
			.asm_bindings:
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0 = mem32[r0 + defs.AstNode.a]
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_BLOCK then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_CONST_FOR then
                s_cur = mem32[s_np + defs.AstNode.d]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_CONST_IF then
                tmp = mem64[s_np + defs.AstNode.val]
                if tmp == 1 then
                    a0 = mem32[s_np + defs.AstNode.b]
                    a1 := s_mask
                    invoke ast_calls_wide
                elseif tmp == 2 then
                    a0 = mem32[s_np + defs.AstNode.c]
                    a1 := s_mask
                    invoke ast_calls_wide
                else
                    r0 = 0
                end
                goto .done
            end

            if kind == defs.NK_RECORD_LIT then
                s_cur = mem32[s_np + defs.AstNode.a]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                r0 := s_acc
                goto .done
            end

            if kind == defs.NK_MATCH then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                s_cur = mem32[s_np + defs.AstNode.b]
                while s_cur ~= 0 do
                    a0 := s_cur
                    a1 := s_mask
                    a1 ^= s_acc
                    invoke ast_calls_wide
                    s_acc |= r0
                    if s_acc == s_mask then
                        r0 := s_acc
                        goto .done
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    s_cur = mem32[r0 + defs.AstNode.next]
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end

            // Nodes with child .a only: NK_DEFER, NK_EXPR_STMT, NK_UNARY, NK_CAST, NK_FIELD, NK_RECORD_FIELD
            if kind == defs.NK_DEFER then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_EXPR_STMT then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_UNARY then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_CAST then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_FIELD then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_RECORD_FIELD then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end

            // Nodes with child .b only: NK_LOCAL, NK_LOCAL2, NK_WHEN_ARM
            if kind == defs.NK_LOCAL then
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_LOCAL2 then
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end
            if kind == defs.NK_WHEN_ARM then
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                invoke ast_calls_wide
                goto .done
            end

            // Nodes with .a and .b: NK_ASSIGN, NK_WHILE, NK_RETURN, NK_BINARY, NK_INDEX
            if kind == defs.NK_ASSIGN then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_WHILE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_RETURN then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_BINARY then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_SPAN_CTOR then
                goto .both_children
            elseif kind == defs.NK_INDEX then
            .both_children:
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end

            // Nodes with .a, .b, and .c: NK_IF, NK_FOR_RANGE, NK_SUBSPAN
            if kind == defs.NK_SUBSPAN then
                goto .three_children
            elseif kind == defs.NK_IF then
            .three_children:
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end
            if kind == defs.NK_FOR_RANGE then
                a0 = mem32[s_np + defs.AstNode.a]
                a1 := s_mask
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.b]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                s_acc |= r0
                if s_acc == s_mask then
                    r0 := s_acc
                    goto .done
                end
                a0 = mem32[s_np + defs.AstNode.c]
                a1 := s_mask
                a1 ^= s_acc
                invoke ast_calls_wide
                r0 |= s_acc
                goto .done
            end

            r0 = 0
        .done:
        end
        ret
    end

// Fixed-point propagation of SFLG_WIDE_CLOBBERS, SFLG_FP_CLOBBERS, SFLG_PIN_READ, SFLG_PIN_WRITE in 1 AST pass
contract compute_wide_clobbers
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
compute_wide_clobbers:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_id @ abi.s0, s_cnt @ abi.s1, s_chg @ abi.s2, s_sym @ abi.s3, s_body @ abi.s4
        let kind @ abi.t0, flg @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cnt = mem64[state + defs.State.sym_cnt]
			// The scalar inliner binds one word per formal. Preserve span ABI pairs.
			s_id = 1
			while s_id <u s_cnt do
				a0 := s_id
				s_id += 1
				invoke sema.sym_ptr
				s_sym := r0
				kind = mem32[s_sym + defs.Sym.kind]
				if kind ~= defs.SYMK_FUNC then
					if kind ~= defs.SYMK_METHOD then
						if kind ~= defs.SYMK_IMPORT_FUNC then
							continue
						end
					end
				end
				a0 = mem32[s_sym + defs.Sym.node_id]
				if a0 == 0 then
					continue
				end
				invoke parser.node_ptr
				a0 := r0
				invoke emit_slots.param_words
				kind = mem64[s_sym + defs.Sym.val]
				if r0 == kind then
					a0 = mem32[s_sym + defs.Sym.type_id]
					invoke emit_slots.is_span
					if r0 == 0 then
						continue
					end
				end
				flg = mem32[s_sym + defs.Sym.flags]
				movi @kind, defs.SFLG_NOINLINE
				flg |= kind
				mem32[s_sym + defs.Sym.flags] = flg:32
			end
            s_chg = 1
            while s_chg ~= 0 do
                s_chg = 0
                s_id = 1
                while s_id <u s_cnt do
                    a0 := s_id
                    invoke sema.sym_ptr
                    s_sym := r0
                    kind = mem32[s_sym + defs.Sym.kind]
                    if kind == defs.SYMK_FUNC then
                        goto .check_fn
                    end
                    if kind == defs.SYMK_METHOD then
                        goto .check_fn
                    end
                    goto .next_sym

                .check_fn:
                    flg = mem32[s_sym + defs.Sym.flags]
                    kind := flg
                    kind &= defs.SFLG_HAS_CALLS
                    if kind == 0 then
                        goto .next_sym
                    end
                    a0 = mem32[s_sym + defs.Sym.node_id]
                    if a0 == 0 then
                        goto .next_sym
                    end
                    invoke parser.node_ptr
                    s_body = mem32[r0 + defs.AstNode.c]
                    if s_body == 0 then
                        goto .next_sym
                    end

                    movi @a1, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS | defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
                    flg = mem32[s_sym + defs.Sym.flags]
                    kind := flg
                    kind &= a1
                    a1 ^= kind
                    if a1 ~= 0 then
                        a0 := s_body
                        invoke ast_calls_wide
                        if r0 ~= 0 then
                            flg = mem32[s_sym + defs.Sym.flags]
                            flg |= r0
                            mem32[s_sym + defs.Sym.flags] = flg:32
                            s_chg = 1
                        end
                    end

                .next_sym:
                    s_id += 1
                end
            end
        end
        ret
    end

STR_CHUNK_MAX = 256

// Emit recorded dense-match jump tables in read-only data
contract emit_jump_tables
    inputs    state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
emit_jump_tables:
    do
        let a0 @ abi.arg0, t0 @ abi.t0
        let s_cur @ abi.s0, s_i @ abi.s1, s_span @ abi.s2, s_ent @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_cur = mem64[state + defs.State.jt_head]
            if s_cur == 0 then
                goto .done
            end
            addr.near @a0, codegen.s_align4
            invoke hsys.out_cstr
            while s_cur ~= 0 do
                a0 = mem64[s_cur + codegen.JtDesc.fn_sym_id]
                invoke emit_expr.sym_name
                addr.near @a0, codegen.s_jt_mid
                invoke hsys.out_cstr
                a0 = mem64[s_cur + codegen.JtDesc.jt_id]
                invoke hsys.out_u64
                addr.near @a0, codegen.s_colon_nl
                invoke hsys.out_cstr

                s_span = mem64[s_cur + codegen.JtDesc.span]
                s_ent = mem64[s_cur + codegen.JtDesc.entries]
                s_i = 0
                while s_i <u s_span do
                    addr.near @a0, codegen.s_jt_dword
                    invoke hsys.out_cstr
                    a0 = mem64[s_ent + s_i * 8]
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_jt_minus
                    invoke hsys.out_cstr
                    a0 = mem64[s_cur + codegen.JtDesc.fn_sym_id]
                    invoke emit_expr.sym_name
                    addr.near @a0, codegen.s_jt_mid
                    invoke hsys.out_cstr
                    a0 = mem64[s_cur + codegen.JtDesc.jt_id]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                    s_i += 1
                end
                s_cur = mem64[s_cur + codegen.JtDesc.next]
            end
            invoke hsys.out_nl
            t0 = 0
            mem64[state + defs.State.jt_head] = t0
            mem64[state + defs.State.jt_tail] = t0
        .done:
        end
        ret
    end

contract strings
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
strings:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let s_id @ abi.s0, s_cnt @ abi.s1, s_ptr @ abi.s2, s_len @ abi.s3, s_i @ abi.s4
		let cbyte @ abi.t0, nxt @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wrap: u64, run_end: u64), align 16
			mem64[stack + frame.wrap] = a0
			s_cnt = mem64[state + defs.State.node_cnt]
			s_id = 1
			while s_id <u s_cnt do
				a0 := s_id
				invoke parser.node_ptr
				cbyte = mem32[r0 + defs.AstNode.kind]
				if cbyte == defs.NK_STR_LIT then
					nxt = mem32[r0 + defs.AstNode.type_id]
					if nxt ~= 0 then
						s_ptr = mem64[r0 + defs.AstNode.ptr]
						s_len = mem64[r0 + defs.AstNode.len]

						cbyte = mem64[stack + frame.wrap]
						if cbyte == 1 then
							addr.near @a0, codegen.s_region_rodata
							invoke hsys.out_cstr
							cbyte = 2
							mem64[stack + frame.wrap] = cbyte
						end

						addr.near @a0, codegen.s_hstr_lbl
						invoke hsys.out_cstr
						a0 := s_id
						invoke hsys.out_u64
						addr.near @a0, codegen.s_hstr_byte
						invoke hsys.out_cstr

						s_i = 0
						while s_i <u s_len do
							// Emit printable ASCII runs as quoted "..." byte literals (split on '"', '\', <32, >=127)
							a1 := s_i
							a2 := s_i
							a2 += STR_CHUNK_MAX
							if a2 >u s_len then
								a2 := s_len
							end
							while a1 <u a2 do
								cbyte = mem8[s_ptr + a1]
								if cbyte <u 32 then
									break
								end
								if cbyte >=u 127 then
									break
								end
								if cbyte == 34 then // '"'
									break
								end
								if cbyte == 92 then // '\'
									break
								end
								a1 += 1
							end
							if a1 >u s_i then
								mem64[stack + frame.run_end] = a1
								a0 = 34 // '"'
								invoke hsys.out_ch
								a0 := s_ptr
								a0 += s_i
								a1 = mem64[stack + frame.run_end]
								a1 -= s_i
								invoke hsys.out_bytes
								addr.near @a0, codegen.s_quote_comma
								invoke hsys.out_cstr
								s_i = mem64[stack + frame.run_end]
							else
								cbyte = mem8[s_ptr + s_i]
								if cbyte == 92 then // '\'
									s_i += 1
									if s_i <u s_len then
										nxt = mem8[s_ptr + s_i]
										if nxt == 110 then // 'n'
											cbyte = 10
										elseif nxt == 114 then // 'r'
											cbyte = 13
										elseif nxt == 116 then // 't'
											cbyte = 9
										elseif nxt == 48 then // '0'
											cbyte = 0
										else
											cbyte := nxt
										end
									end
								end
								a0 := cbyte
								invoke hsys.out_u64
								addr.near @a0, codegen.s_comma_sp
								invoke hsys.out_cstr
								s_i += 1
							end
						end
						addr.near @a0, codegen.s_zero_nl
						invoke hsys.out_cstr
					end
				end
				s_id += 1
			end
			cbyte = mem64[stack + frame.wrap]
			if cbyte == 2 then
				addr.near @a0, codegen.s_end_top
				invoke hsys.out_cstr
			end
		end
		ret
	end

// ---- Exported Entry Point: emit.module(root_node) -> ok ----

contract _embed
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_embed:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		let sym @ abi.s0, path @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			invoke parser.node_ptr
			sym = mem32[result + defs.AstNode.d]
			a0 = mem64[result + defs.AstNode.val]
			invoke parser.node_ptr
			path := result
			addr.near @a0, _access_region
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _access_attrs
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _access_body
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _access_length
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _access_minus
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _asset_region
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _asset_attrs
			invoke hsys.out_cstr
			a0 = mem64[path + defs.AstNode.val]
			invoke hsys.out_u64
			addr.near @a0, _asset_label
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _asset_incbin
			invoke hsys.out_cstr
			a0 = mem64[path + defs.AstNode.ptr]
			a1 = mem64[path + defs.AstNode.len]
			invoke hsys.out_bytes
			addr.near @a0, _asset_limit
			invoke hsys.out_cstr
			a0 := sym
			invoke emit_expr.sym_name
			addr.near @a0, _asset_end
			invoke hsys.out_cstr
		end
		ret
	end
_access_region: byte "region _access__", 0
_access_attrs: byte ", exec, align=4", 10, 0
_access_body: byte ":", 10, "\tdo", 10, "\t\tlet base @ abi.ret0, length @ abi.ret1", 10, "\t\taddr @base, _asset__", 0
_access_length: byte 10, "\t\tmovi @length, _limit__", 0
_access_minus: byte " - _asset__", 0
_asset_region: byte 10, "\t\tret", 10, "\tend", 10, "end", 10, "region _asset__", 0
_asset_attrs: byte ", alloc, align=", 0
_asset_label: byte 10, "_asset__", 0
_asset_incbin: byte ":", 10, "\tincbin \"", 0
_asset_limit: byte "\"", 10, "_limit__", 0
_asset_end: byte ":", 10, "end", 10, 0

contract top_list
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
top_list:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_np @ abi.s1, s_sym @ abi.s2
        let kind @ abi.t0, body @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                s_np := r0
                kind = mem32[s_np + defs.AstNode.kind]

                if kind == defs.NK_IMPORT_DECL then
                    a0 := s_cur
                    invoke import_decl
                elseif kind == defs.NK_MOD_VERSION then
                    s_sym = mem64[s_np + defs.AstNode.val]
                    addr.near @a0, codegen.s_mod_ver_pfx
                    invoke hsys.out_cstr
                    a0 := s_sym
                    a0 >>= 32
                    a0 &= 0xffff
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_comma_sp
                    invoke hsys.out_cstr
                    a0 := s_sym
                    a0 >>= 16
                    a0 &= 0xffff
                    invoke hsys.out_u64
                    addr.near @a0, codegen.s_comma_sp
                    invoke hsys.out_cstr
                    a0 := s_sym
                    a0 &= 0xffff
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                elseif kind == defs.NK_IMAGE then
                    a0 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, image_direct_msg
                    invoke hsys.diag_err
                elseif kind == defs.NK_EMIT_DECL then
                    a0 := s_cur
                    invoke shader_emit_decl
                elseif kind == defs.NK_SHADER_DECL then
                    a0 := s_cur
                    invoke sh.emit_decl
                elseif kind == defs.NK_SHADER_EMIT then
                    a0 := s_cur
                    invoke sh.emit_artifact
                elseif kind == defs.NK_REGION_ALIGN then
                    addr.near @a0, codegen.s_reg_align_sp
                    invoke hsys.out_cstr
                    a0 = mem64[s_np + defs.AstNode.val]
                    invoke hsys.out_u64
                    invoke hsys.out_nl
                elseif kind == defs.NK_REGION_DECL then
                    a0 := s_cur
                    invoke region_decl
                elseif kind == defs.NK_CONST_DECL then
					a0 := s_np
					invoke _const_decl
                elseif kind == defs.NK_ENUM_DECL then
                    a0 := s_cur
                    invoke enum_decl
                elseif kind == defs.NK_STRUCT_DECL then
                    a0 := s_cur
                    invoke codegen.struct_decl
                elseif kind == defs.NK_RAW_ASM then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    invoke hsys.out_bytes
                    invoke hsys.out_nl
                elseif kind == defs.NK_FUNC_DECL then
                    body = mem32[s_np + defs.AstNode.c]
                    if body ~= 0 then
                        a0 := s_cur
                        invoke func
                    else
                        body = mem32[s_np + defs.AstNode.flags]
                        body &= defs.NFLG_EMBED
                        if body ~= 0 then
                            a0 := s_cur
                            invoke codegen.func_contract
                            a0 := s_cur
                            invoke _embed
                        end
                    end
                elseif kind == defs.NK_NAMESPACE then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke top_list
                elseif kind == defs.NK_CONST_IF then
                    body = mem64[s_np + defs.AstNode.val]
                    if body == 1 then
                        a0 = mem32[s_np + defs.AstNode.b]
                        invoke top_list
                    elseif body == 2 then
                        a0 = mem32[s_np + defs.AstNode.c]
                        invoke top_list
                    end
                end

                s_cur = mem32[s_np + defs.AstNode.next]
            end
        end
        ret
    end

// ---- Structured Provenance Block Emission (Issue #91) ----

contract prov_hex32
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
prov_hex32:
	do
		let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
		let s_p @ abi.s0, s_i @ abi.s1, s_tbl @ abi.s2, s_b @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_p := a0
			s_i = 0
			if s_p == 0 then
				while s_i <u 64 do
					a0 = '0'
					invoke hsys.out_ch
					s_i += 1
				end
				goto .ret
			end
			addr.near @s_tbl, codegen.s_prov_hex
			while s_i <u 32 do
				s_b = mem8[s_p + s_i]
				t0 := s_b
				t0 >>= 4
				t0 &= 15
				a0 = mem8[s_tbl + t0]
				invoke hsys.out_ch
				t1 := s_b
				t1 &= 15
				a0 = mem8[s_tbl + t1]
				invoke hsys.out_ch
				s_i += 1
			end
		.ret:
		end
		ret
	end

contract prov_slice_gt
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
prov_slice_gt:
	do
		let p1 @ abi.arg0, l1 @ abi.arg1, p2 @ abi.arg2, l2 @ abi.arg3
		let idx @ abi.arg4, min_l @ abi.arg5, ch1 @ abi.t0, ch2 @ abi.t1
		let r0 @ abi.ret0
		min_l := l1
		if l2 <u min_l then
			min_l := l2
		end
		idx = 0
		while idx <u min_l do
			ch1 = mem8[p1 + idx]
			ch2 = mem8[p2 + idx]
			if ch1 ~= ch2 then
				if ch1 >u ch2 then
					r0 = 1
					ret
				end
				r0 = 0
				ret
			end
			idx += 1
		end
		if l1 >u l2 then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

contract prov_prefix_dir_match
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
align 4
prov_prefix_dir_match:
	do
		let p @ abi.arg0, plen @ abi.arg1, d @ abi.arg2, dlen @ abi.arg3
		let idx @ abi.arg4, ch1 @ abi.t0, ch2 @ abi.t1, r0 @ abi.ret0
		if d == 0 then
			r0 = 0
			ret
		end
		if dlen == 0 then
			r0 = 0
			ret
		end
		if dlen == 1 then
			ch1 = mem8[d]
			if ch1 == '.' then
				r0 = 0
				ret
			end
			if ch1 == '/' then
				r0 = 0
				ret
			end
		end
		if plen <=u dlen then
			r0 = 0
			ret
		end
		ch1 = mem8[p + dlen]
		if ch1 ~= '/' then
			r0 = 0
			ret
		end
		idx = 0
		while idx <u dlen do
			ch1 = mem8[p + idx]
			ch2 = mem8[d + idx]
			if ch1 ~= ch2 then
				r0 = 0
				ret
			end
			idx += 1
		end
		r0 = 1
		ret
	end

contract prov_canon_path
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
// prov_canon_path(raw_cstr, std_dir, std_len, root_dir, root_dlen, scratch_8k) -> (out_ptr, out_len)
prov_canon_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_nbuf @ abi.s0, s_nlen @ abi.s1, s_src @ abi.s2, s_len @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(std_dir: u64, std_len: u64, root_dir: u64, root_dlen: u64, scratch: u64, add_std: u64), align 16
			mem64[stack + frame.std_dir] = a1
			mem64[stack + frame.std_len] = a2
			mem64[stack + frame.root_dir] = a3
			mem64[stack + frame.root_dlen] = a4
			mem64[stack + frame.scratch] = a5
			t0 = 0
			mem64[stack + frame.add_std] = t0

			s_nbuf := a5
			a1 := a0
			a0 := s_nbuf
			invoke interop.normalize_path
			s_nlen := r0

			// 1a. Under std_dir -> "std/<rel>"
			a0 := s_nbuf
			a1 := s_nlen
			a2 = mem64[stack + frame.std_dir]
			a3 = mem64[stack + frame.std_len]
			invoke prov_prefix_dir_match
			if r0 ~= 0 then
				t0 = mem64[stack + frame.std_len]
				t0 += 1
				s_src := s_nbuf
				s_src += t0
				s_len := s_nlen
				s_len -= t0
				t1 = 1
				mem64[stack + frame.add_std] = t1
				goto .copy_out
			end

			// 1b. Already starts with "std/"
			if s_nlen >=u 4 then
				t0 = mem8[s_nbuf]
				if t0 == 's' then
					t0 = mem8[s_nbuf + 1]
					if t0 == 't' then
						t0 = mem8[s_nbuf + 2]
						if t0 == 'd' then
							t0 = mem8[s_nbuf + 3]
							if t0 == '/' then
								s_src := s_nbuf
								s_len := s_nlen
								goto .copy_out
							end
						end
					end
				end
			end

			// 2. Under root file's directory -> "<rel>"
			a0 := s_nbuf
			a1 := s_nlen
			a2 = mem64[stack + frame.root_dir]
			a3 = mem64[stack + frame.root_dlen]
			invoke prov_prefix_dir_match
			if r0 ~= 0 then
				t0 = mem64[stack + frame.root_dlen]
				t0 += 1
				s_src := s_nbuf
				s_src += t0
				s_len := s_nlen
				s_len -= t0
				goto .copy_out
			end

			// 3. Under an explicit -I/--include directory -> "<rel>"
			s_i = 0
		.inc_loop:
			t0 = mem64[state + defs.State.inc_len]
			if s_i >=u t0 then
				goto .fallback
			end
			t0 = mem64[state + defs.State.inc_dirs]
			if t0 == 0 then
				goto .fallback
			end
			t1 := s_i
			t1 <<= 3
			a1 = mem64[t0 + t1]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.scratch]
				movi @t0, 4096
				a0 += t0
				invoke interop.normalize_path
				s_len := r0
				a0 := s_nbuf
				a1 := s_nlen
				a2 = mem64[stack + frame.scratch]
				movi @t0, 4096
				a2 += t0
				a3 := s_len
				invoke prov_prefix_dir_match
				if r0 ~= 0 then
					t0 := s_len
					t0 += 1
					s_src := s_nbuf
					s_src += t0
					s_len := s_nlen
					s_len -= t0
					goto .copy_out
				end
			end
			s_i += 1
			goto .inc_loop

			// 4. Fallback: guarantee zero leading '/' and zero '..'
		.fallback:
			t0 = mem8[s_nbuf]
			if t0 == '/' then
				// 4a. Contains "/std/" (e.g. resolved via ancestor search without -S)
				s_i = 0
			.scan_std_loop:
				t0 := s_i
				t0 += 5
				if t0 >u s_nlen then
					goto .scan_std_done
				end
				t1 := s_nbuf
				t1 += s_i
				t0 = mem8[t1]
				if t0 == '/' then
					t0 = mem8[t1 + 1]
					if t0 == 's' then
						t0 = mem8[t1 + 2]
						if t0 == 't' then
							t0 = mem8[t1 + 3]
							if t0 == 'd' then
								t0 = mem8[t1 + 4]
								if t0 == '/' then
									t1 := s_i
									t1 += 1
									s_src := s_nbuf
									s_src += t1
									s_len := s_nlen
									s_len -= t1
									goto .copy_out
								end
							end
						end
					end
				end
				s_i += 1
				goto .scan_std_loop
			.scan_std_done:

				// 4b. Common directory prefix with absolute root_dir (depth > 0)
				a3 = mem64[stack + frame.root_dlen]
				if a3 >u 0 then
					a2 = mem64[stack + frame.root_dir]
					t0 = mem8[a2]
					if t0 == '/' then
						s_i = 0
						s_len = 0
						while s_i <u s_nlen do
							if s_i >=u a3 then
								break
							end
							t0 = mem8[s_nbuf + s_i]
							t1 = mem8[a2 + s_i]
							if t0 ~= t1 then
								break
							end
							if t0 == '/' then
								s_len := s_i
							end
							s_i += 1
						end
						if s_len >u 0 then
							t0 := s_len
							t0 += 1
							if t0 <u s_nlen then
								s_src := s_nbuf
								s_src += t0
								s_len := s_nlen
								s_len -= t0
								goto .copy_out
							end
						end
					end
				end

				// 4c. Basename after last '/'
				s_i := s_nlen
				while s_i >u 0 do
					s_i -= 1
					t0 = mem8[s_nbuf + s_i]
					if t0 == '/' then
						t0 := s_i
						t0 += 1
						if t0 <u s_nlen then
							s_src := s_nbuf
							s_src += t0
							s_len := s_nlen
							s_len -= t0
							goto .copy_out
						end
						break
					end
				end
				s_src := s_nbuf
				s_len := s_nlen
				goto .copy_out
			end

			// 4d. Relative path: strip any leading "../" or "./"
			s_i = 0
		.strip_rel:
			t0 := s_i
			t0 += 3
			if t0 <u s_nlen then
				t0 := s_nbuf
				t0 += s_i
				t1 = mem8[t0]
				if t1 == '.' then
					t1 = mem8[t0 + 1]
					if t1 == '.' then
						t1 = mem8[t0 + 2]
						if t1 == '/' then
							s_i += 3
							goto .strip_rel
						end
					end
				end
			end
			t0 := s_i
			t0 += 2
			if t0 <u s_nlen then
				t0 := s_nbuf
				t0 += s_i
				t1 = mem8[t0]
				if t1 == '.' then
					t1 = mem8[t0 + 1]
					if t1 == '/' then
						s_i += 2
						goto .strip_rel
					end
				end
			end
			s_src := s_nbuf
			s_src += s_i
			s_len := s_nlen
			s_len -= s_i

		.copy_out:
			t0 = mem64[stack + frame.add_std]
			a0 := s_len
			if t0 ~= 0 then
				a0 += 4
			end
			a0 += 1
			invoke hsys.alloc
			s_i := r0
			a0 := s_i
			t0 = mem64[stack + frame.add_std]
			if t0 ~= 0 then
				addr.near @a1, codegen.s_prov_std_pfx
				a2 = 4
				invoke interop.copy_bytes
				a0 := r0
				s_len += 4
				a2 := s_len
				a2 -= 4
			else
				a2 := s_len
			end
			a1 := s_src
			invoke interop.copy_bytes
			t0 = 0
			mem8[r0] = t0
			r0 := s_i
			r1 := s_len
		end
		ret
	end

contract emit_provenance
	inputs    abi.arg0, state
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
// emit_provenance(root_node: arg0) — emit deterministic zero-byte provenance trailer
emit_provenance:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_i @ abi.s0, s_j @ abi.s1, s_arr @ abi.s2, s_cnt @ abi.s3, s_cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(root_node: u64, std_buf: u64, std_len: u64, root_buf: u64, root_dlen: u64, scratch: u64, ebuf: u8[512], tool_dig: u8[32], root_dig: u8[32]), align 16
			mem64[stack + frame.root_node] = a0

			// Zero-initialize 32-byte digests (fallback = 64 zeros when readlink_exe == 0)
			t0 = 0
			addr_stack @a0, frame.tool_dig
			mem64[a0] = t0
			mem64[a0 + 8] = t0
			mem64[a0 + 16] = t0
			mem64[a0 + 24] = t0
			addr_stack @a0, frame.root_dig
			mem64[a0] = t0
			mem64[a0 + 8] = t0
			mem64[a0 + 16] = t0
			mem64[a0 + 24] = t0

			// Compute @hydro-tool BLAKE3 digest:
			// --reproducible: canonical cross-OS compiler identity digest
			// default: host hydro executable binary digest (required by sapphire status DEP0 check)
			t0 = mem64[state + defs.State.reproducible]
			if t0 ~= 0 then
				addr.near @a0, codegen.s_prov_canon_id
				invoke hsys.strlen
				a1 = r0
				addr.near @a0, codegen.s_prov_canon_id
				addr_stack @a2, frame.tool_dig
				invoke hsys.hash_blake3
			else
				t0 = mem64[state + defs.State.graph]
				if t0 ~= 0 then
					addr_stack @a0, frame.tool_dig
					a1 := t0
					a1 += defs.Graph.tool_digest
					a2 = 32
					invoke interop.copy_bytes
					goto .tool_ready
				end
				addr_stack @a0, frame.ebuf
				a1 = 512
				invoke hsys.readlink_exe
				if r0 ~= 0 then
					addr_stack @a0, frame.ebuf
					invoke hsys.read_file
					if r0 ~= 0 then
						a0 := r0
						a1 := r1
						addr_stack @a2, frame.tool_dig
						invoke hsys.hash_blake3
					end
				end
			end

		.tool_ready:
			// Line 1: // @hydro-provenance v1
			addr.near @a0, codegen.s_prov_hdr
			invoke hsys.out_cstr

			// Line 2: // @hydro-tool ver=M.m.p commit=dev blake3=<64hex> target=<abi>
			addr.near @a0, codegen.s_prov_tool
			invoke hsys.out_cstr
			a0 = defs.HYDRO_VER_MAJOR
			invoke hsys.out_u64
			a0 = '.'
			invoke hsys.out_ch
			a0 = defs.HYDRO_VER_MINOR
			invoke hsys.out_u64
			a0 = '.'
			invoke hsys.out_ch
			a0 = defs.HYDRO_VER_PATCH
			invoke hsys.out_u64
			addr.near @a0, codegen.s_prov_tool_mid
			invoke hsys.out_cstr
			addr_stack @a0, frame.tool_dig
			invoke prov_hex32
			addr.near @a0, codegen.s_prov_target
			invoke hsys.out_cstr
			t0 = mem64[state + defs.State.target_abi]
			match t0
			when defs.ABI_AAPCS64 then
				addr.near @a0, codegen.s_prov_aapcs64
			when defs.ABI_SYSV_X64 then
				addr.near @a0, codegen.s_prov_sysv_x64
			when defs.ABI_DARWIN_A64 then
				addr.near @a0, codegen.s_prov_darwin_a64
			when defs.ABI_WIN64_X64 then
				addr.near @a0, codegen.s_prov_win64_x64
			when defs.ABI_WIN64_A64 then
				addr.near @a0, codegen.s_prov_win64_a64
			when defs.ABI_DARWIN_X64 then
				addr.near @a0, codegen.s_prov_darwin_x64
			else
				addr.near @a0, codegen.s_prov_portable
			end
			invoke hsys.out_cstr
			invoke hsys.out_nl

			// Prepare normalized std_dir, root_dir, and 8 KiB path scratch in arena
			t0 = mem64[state + defs.State.graph]
			if t0 ~= 0 then
				r0 = mem64[t0 + defs.Graph.prov_scratch]
				if r0 ~= 0 then
					goto .have_scratch
				end
			end
			movi @a0, 16384
			invoke hsys.alloc
			t0 = mem64[state + defs.State.graph]
			if t0 ~= 0 then
				mem64[t0 + defs.Graph.prov_scratch] = r0
			end
		.have_scratch:
			mem64[stack + frame.std_buf] = r0
			t0 = 4096
			r0 += t0
			mem64[stack + frame.root_buf] = r0
			r0 += t0
			mem64[stack + frame.scratch] = r0
			t0 = 0
			mem64[stack + frame.std_len] = t0
			a1 = mem64[state + defs.State.std_dir]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.std_buf]
				invoke interop.normalize_path
				mem64[stack + frame.std_len] = r0
			end

			t0 = 0
			mem64[stack + frame.root_dlen] = t0
			a1 = mem64[state + defs.State.src_path]
			if a1 ~= 0 then
				a0 = mem64[stack + frame.root_buf]
				invoke interop.normalize_path
				s_i := r0
				s_cur = mem64[stack + frame.root_buf]
				while s_i >u 0 do
					s_i -= 1
					t0 = mem8[s_cur + s_i]
					if t0 == '/' then
						mem64[stack + frame.root_dlen] = s_i
						break
					end
				end
			end

			// A refresh uses the already verified module digest and version.
			t0 = mem64[stack + frame.root_node]
			if t0 == 0 then
				goto .collect_inputs
			end
			a0 = mem64[state + defs.State.src_ptr]
			a1 = mem64[state + defs.State.src_len]
			if a0 ~= 0 then
				addr_stack @a2, frame.root_dig
				invoke hsys.hash_blake3
			end

		.collect_inputs:
			// Collect root .hydro + all mod_cache entries into ProvEntry[1 + mod_cache_cnt]
			s_cnt = mem64[state + defs.State.mod_cache_cnt]
			s_cnt += 1
			a0 := s_cnt
			a0 <<= 5
			invoke hsys.alloc
			s_arr := r0

			// Entry 0: root .hydro file
			a0 = mem64[state + defs.State.src_path]
			a1 = mem64[stack + frame.std_buf]
			a2 = mem64[stack + frame.std_len]
			a3 = mem64[stack + frame.root_buf]
			a4 = mem64[stack + frame.root_dlen]
			a5 = mem64[stack + frame.scratch]
			invoke prov_canon_path
			mem64[s_arr + defs.ProvEntry.path_ptr] = r0
			mem32[s_arr + defs.ProvEntry.path_len] = r1:32
			t0 = defs.MOD_KIND_HYDRO
			mem32[s_arr + defs.ProvEntry.kind] = t0:32
			a0 = mem64[stack + frame.root_node]
			if a0 == 0 then
				t1 = mem64[state + defs.State.graph]
				t1 = mem64[t1 + defs.Graph.refresh]
				t0 = mem64[t1 + defs.ModCacheEntry.packed_ver]
				t1 = mem64[t1 + defs.ModCacheEntry.hash_ptr]
			else
				invoke parser.node_ptr
				t0 = mem64[r0 + defs.AstNode.val]
				addr_stack @t1, frame.root_dig
			end
			mem64[s_arr + defs.ProvEntry.packed_ver] = t0
			mem64[s_arr + defs.ProvEntry.hash_ptr] = t1

			// Entries 1..mod_cache_cnt: transitive .hydro and .asm imports (skip shadow-only probes)
			s_cnt = 1
			s_i = 0
			s_j = mem64[state + defs.State.mod_cache_cnt]
			while s_i <u s_j do
				t0 := s_i
				t0 <<= 6
				s_cur = mem64[state + defs.State.mod_cache]
				s_cur += t0
				t1 = mem64[s_cur + defs.ModCacheEntry.hash_ptr]
				if t1 == 0 then
					s_i += 1
					continue
				end
				a0 = mem64[s_cur + defs.ModCacheEntry.path_ptr]
				a1 = mem64[stack + frame.std_buf]
				a2 = mem64[stack + frame.std_len]
				a3 = mem64[stack + frame.root_buf]
				a4 = mem64[stack + frame.root_dlen]
				a5 = mem64[stack + frame.scratch]
				invoke prov_canon_path
				t0 := s_cnt
				t0 <<= 5
				t0 += s_arr
				mem64[t0 + defs.ProvEntry.path_ptr] = r0
				mem32[t0 + defs.ProvEntry.path_len] = r1:32
				t1 = mem64[s_cur + defs.ModCacheEntry.kind]
				mem32[t0 + defs.ProvEntry.kind] = t1:32
				t1 = mem64[s_cur + defs.ModCacheEntry.packed_ver]
				mem64[t0 + defs.ProvEntry.packed_ver] = t1
				t1 = mem64[s_cur + defs.ModCacheEntry.hash_ptr]
				mem64[t0 + defs.ProvEntry.hash_ptr] = t1
				s_cnt += 1
				s_i += 1
			end

			// Insertion-sort ProvEntry[0..s_cnt-1] ascending by ASCII path
			s_i = 1
			while s_i <u s_cnt do
				s_j := s_i
				while s_j >u 0 do
					t0 := s_j
					t0 -= 1
					t0 <<= 5
					t0 += s_arr
					s_cur := t0
					s_cur += 32
					a0 = mem64[t0 + defs.ProvEntry.path_ptr]
					a1:32 = mem32[t0 + defs.ProvEntry.path_len]
					a2 = mem64[s_cur + defs.ProvEntry.path_ptr]
					a3:32 = mem32[s_cur + defs.ProvEntry.path_len]
					invoke prov_slice_gt
					if r0 == 0 then
						break
					end
					// Swap 32-byte entries at (s_cur - 32) and s_cur
					a0 := s_cur
					a0 -= 32
					t0 = mem64[a0]
					t1 = mem64[s_cur]
					mem64[a0] = t1
					mem64[s_cur] = t0
					t0 = mem64[a0 + 8]
					t1 = mem64[s_cur + 8]
					mem64[a0 + 8] = t1
					mem64[s_cur + 8] = t0
					t0 = mem64[a0 + 16]
					t1 = mem64[s_cur + 16]
					mem64[a0 + 16] = t1
					mem64[s_cur + 16] = t0
					t0 = mem64[a0 + 24]
					t1 = mem64[s_cur + 24]
					mem64[a0 + 24] = t1
					mem64[s_cur + 24] = t0
					s_j -= 1
				end
				s_i += 1
			end

			// Emit deduplicated @hydro-input lines
			s_i = 0
			while s_i <u s_cnt do
				t0 := s_i
				t0 <<= 5
				s_cur := s_arr
				s_cur += t0
				if s_i >u 0 then
					t1 := s_cur
					t1 -= 32
					a0 = mem64[t1 + defs.ProvEntry.path_ptr]
					a1:32 = mem32[t1 + defs.ProvEntry.path_len]
					a2 = mem64[s_cur + defs.ProvEntry.path_ptr]
					a3:32 = mem32[s_cur + defs.ProvEntry.path_len]
					invoke hsys.streq_slice
					if r0 ~= 0 then
						s_i += 1
						continue
					end
				end

				addr.near @a0, codegen.s_prov_input
				invoke hsys.out_cstr
				t0:32 = mem32[s_cur + defs.ProvEntry.kind]
				if t0 == defs.MOD_KIND_HYDRO then
					addr.near @a0, codegen.s_prov_hydro
				else
					addr.near @a0, codegen.s_prov_asm
				end
				invoke hsys.out_cstr
				addr.near @a0, codegen.s_prov_path
				invoke hsys.out_cstr
				a0 = mem64[s_cur + defs.ProvEntry.path_ptr]
				a1:32 = mem32[s_cur + defs.ProvEntry.path_len]
				invoke hsys.out_bytes
				addr.near @a0, codegen.s_prov_ver
				invoke hsys.out_cstr
				s_j = mem64[s_cur + defs.ProvEntry.packed_ver]
				a0 := s_j
				a0 >>= 32
				a0 &= 0xffff
				invoke hsys.out_u64
				a0 = '.'
				invoke hsys.out_ch
				a0 := s_j
				a0 >>= 16
				a0 &= 0xffff
				invoke hsys.out_u64
				a0 = '.'
				invoke hsys.out_ch
				a0 := s_j
				a0 &= 0xffff
				invoke hsys.out_u64
				addr.near @a0, codegen.s_prov_blake3
				invoke hsys.out_cstr
				a0 = mem64[s_cur + defs.ProvEntry.hash_ptr]
				invoke prov_hex32
				invoke hsys.out_nl
				s_i += 1
			end

			// Footer line: // @hydro-provenance-end
			addr.near @a0, codegen.s_prov_end
			invoke hsys.out_cstr
		end
		ret
	end

// ---- Dead-Import Pruning (issue #214) ----
// Emits only `import "..." as <alias>` lines whose alias appears as `<alias>.` in the emitted `.asm`
// (outside comments/strings). Type-only/const-only imports that folded away at Hydro compile time
// remain in provenance (`// @hydro-input`) but do not produce a dead `import` line.

contract _di_word_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_net 0
    ensures   abi.ret0 == if((old(abi.arg0) >=u 97 && old(abi.arg0) <=u 122) || (old(abi.arg0) >=u 65 && old(abi.arg0) <=u 90) || old(abi.arg0) == 95, 1, 0)
end
align 4
_di_word_start:
    do
        let chr @ abi.arg0, res @ abi.ret0
        if chr >=u 97 then
            if chr <=u 122 then
                res = 1
                ret
            end
        end
        if chr >=u 65 then
            if chr <=u 90 then
                res = 1
                ret
            end
        end
        if chr == 95 then
            res = 1
        else
            res = 0
        end
        ret
    end

contract _di_word_cont
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_net 0
    ensures   abi.ret0 == if((old(abi.arg0) >=u 48 && old(abi.arg0) <=u 57) || (old(abi.arg0) >=u 97 && old(abi.arg0) <=u 122) || (old(abi.arg0) >=u 65 && old(abi.arg0) <=u 90) || old(abi.arg0) == 95, 1, 0)
end
align 4
_di_word_cont:
    do
        let chr @ abi.arg0, res @ abi.ret0
        if chr >=u 48 then
            if chr <=u 57 then
                res = 1
                ret
            end
        end
        if chr >=u 97 then
            if chr <=u 122 then
                res = 1
                ret
            end
        end
        if chr >=u 65 then
            if chr <=u 90 then
                res = 1
                ret
            end
        end
        if chr == 95 then
            res = 1
        else
            res = 0
        end
        ret
    end

// Index dotted prefixes once, before in-place compaction invalidates output slices.
contract _di_used_symbols
	inputs state, abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_di_used_symbols:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let s_buf @ abi.s0, s_len @ abi.s1, used @ abi.s2, s_pos @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s4, locals(in_bc: u64, wstart: u64), align 16
			s_buf := a0
			s_len := a1
			a0 = mem64[state + defs.State.sym_cnt]
			invoke hsys.alloc
			used := r0
			s_pos = 0
			t0 = 0
			mem64[stack + frame.in_bc] = t0
			while s_pos <u s_len do
                t0 = mem8[s_buf + s_pos]
                if t0 == 10 then
                    s_pos += 1
                    continue
                end
                t1 = mem64[stack + frame.in_bc]
                if t1 ~= 0 then
                    if t0 == 42 then
                        t1 := s_pos
                        t1 += 1
                        if t1 <u s_len then
                            t1 = mem8[s_buf + t1]
                            if t1 == 47 then
                                t0 = 0
                                mem64[stack + frame.in_bc] = t0
                                s_pos += 2
                                continue
                            end
                        end
                    end
                    s_pos += 1
                    continue
                end
                if t0 == 47 then
                    t1 := s_pos
                    t1 += 1
                    if t1 <u s_len then
                        t1 = mem8[s_buf + t1]
                        if t1 == 47 then
                            // Preserve `// hydro:` FFI signature & struct-field type annotations (issue #241)
                            a0 := s_pos
                            a0 += 2
                            while a0 <u s_len do
                                t0 = mem8[s_buf + a0]
                                if t0 ~= 32 then
                                    if t0 ~= 9 then
                                        break
                                    end
                                end
                                a0 += 1
                            end
                            t0 := a0
                            t0 += 6
                            if t0 <=u s_len then
                                a2 := s_buf
                                a2 += a0
                                a1 = mem8[a2]
                                if a1 == 104 then
                                    a1 = mem8[a2 + 1]
                                    if a1 == 121 then
                                        a1 = mem8[a2 + 2]
                                        if a1 == 100 then
                                            a1 = mem8[a2 + 3]
                                            if a1 == 114 then
                                                a1 = mem8[a2 + 4]
                                                if a1 == 111 then
                                                    a1 = mem8[a2 + 5]
                                                    if a1 == 58 then
                                                        s_pos := t0
                                                        continue
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            while s_pos <u s_len do
                                t0 = mem8[s_buf + s_pos]
                                if t0 == 10 then
                                    break
                                end
                                s_pos += 1
                            end
                            continue
                        elseif t1 == 42 then
                            t0 = 1
                            mem64[stack + frame.in_bc] = t0
                            s_pos += 2
                            continue
                        end
                    end
                end
                if t0 == 34 then
                    s_pos += 1
                    while s_pos <u s_len do
                        t0 = mem8[s_buf + s_pos]
                        if t0 == 92 then
                            s_pos += 2
                            continue
                        end
                        s_pos += 1
                        if t0 == 34 then
                            break
                        end
                    end
                    continue
                end
                if t0 == 39 then
                    s_pos += 1
                    while s_pos <u s_len do
                        t0 = mem8[s_buf + s_pos]
                        if t0 == 92 then
                            s_pos += 2
                            continue
                        end
                        s_pos += 1
                        if t0 == 39 then
                            break
                        end
                    end
                    continue
                end
                a0 = t0
                invoke _di_word_start
                if r0 ~= 0 then
                    mem64[stack + frame.wstart] = s_pos
                    s_pos += 1
                    while s_pos <u s_len do
                        t0 = mem8[s_buf + s_pos]
                        a0 = t0
                        invoke _di_word_cont
                        if r0 == 0 then
                            break
                        end
                        s_pos += 1
                    end
					if s_pos >=u s_len then
						break
					end
					t0 = mem8[s_buf + s_pos]
					if t0 ~= '.' then
						continue
					end
					t1 = mem64[stack + frame.wstart]
					a0 := s_buf
					a0 += t1
					if t1 ~= 0 then
						t0 = mem8[a0 - 1]
						if t0 == '.' then
							continue
						end
					end
					a1 := s_pos
					a1 -= t1
					invoke sema.lookup_sym
					if r0 ~= 0 then
						t0 = 1
						mem8[used + r0] = t0
					end
					continue
				end
				s_pos += 1
			end
			r0 := used
        end
        ret
    end

contract prune_dead_imports
    inputs    state
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_net 0
end
align 4
prune_dead_imports:
    do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_buf @ abi.s0, s_len @ abi.s1, s_ls @ abi.s2, s_wp @ abi.s3, s_rp @ abi.s4
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line_next: u64, line_len: u64, is_imp: u64, alias_s: u64, alias_n: u64, pos: u64, used: u64), align 16
            s_buf = mem64[state + defs.State.out_buf]
            s_len = mem64[state + defs.State.out_len]
            s_ls = 0
			mem64[stack + frame.used] = s_ls
            s_wp = 0
            while s_ls <u s_len do
                s_rp := s_ls
                while s_rp <u s_len do
                    t0 = mem8[s_buf + s_rp]
                    if t0 == 10 then
                        s_rp += 1
                        break
                    end
                    s_rp += 1
                end
                mem64[stack + frame.line_next] = s_rp
                t0 = s_rp
                t0 -= s_ls
                mem64[stack + frame.line_len] = t0
                t1 = 0
                mem64[stack + frame.is_imp] = t1
                mem64[stack + frame.alias_n] = t1
                if t0 >=u 10 then
                    a0 := s_buf
                    a0 += s_ls
                    t0 = mem8[a0]
                    if t0 == 105 then // 'i'
                        t0 = mem8[a0 + 1]
                        if t0 == 109 then // 'm'
                            t0 = mem8[a0 + 2]
                            if t0 == 112 then // 'p'
                                t0 = mem8[a0 + 3]
                                if t0 == 111 then // 'o'
                                    t0 = mem8[a0 + 4]
                                    if t0 == 114 then // 'r'
                                        t0 = mem8[a0 + 5]
                                        if t0 == 116 then // 't'
                                            t0 = mem8[a0 + 6]
                                            if t0 == 32 then // ' '
                                                t0 = mem8[a0 + 7]
                                                if t0 == 34 then // '"'
                                                    // scan path to closing quote (absolute index in t0)
                                                    t0 = s_ls
                                                    t0 += 8
                                                    while t0 <u s_rp do
                                                        a1 := s_buf
                                                        a1 += t0
                                                        a1 = mem8[a1]
                                                        if a1 == 34 then
                                                            break
                                                        end
                                                        t0 += 1
                                                    end
                                                    mem64[stack + frame.pos] = t0
                                                    // closing quote at t0; require `" as <alias>`
                                                    a2 = t0
                                                    a2 += 5
                                                    if a2 <u s_rp then
                                                        a1 := s_buf
                                                        a1 += t0
                                                        t1 = mem8[a1]
                                                        if t1 == 34 then
                                                            t1 = mem8[a1 + 1]
                                                            if t1 == 32 then
                                                                t1 = mem8[a1 + 2]
                                                                if t1 == 97 then // 'a'
                                                                    t1 = mem8[a1 + 3]
                                                                    if t1 == 115 then // 's'
                                                                        t1 = mem8[a1 + 4]
                                                                        if t1 == 32 then
                                                                            t1 = mem64[stack + frame.pos]
                                                                            t1 += 5
                                                                            mem64[stack + frame.alias_s] = t1
                                                                            t0 = t1
                                                                            a2 = 0
                                                                            while t0 <u s_rp do
                                                                                a3 := s_buf
                                                                                a3 += t0
                                                                                a3 = mem8[a3]
                                                                                if a3 == 32 then
                                                                                    break
                                                                                elseif a3 == 9 then
                                                                                    break
                                                                                elseif a3 == 10 then
                                                                                    break
                                                                                end
                                                                                a2 += 1
                                                                                t0 += 1
                                                                            end
                                                                            mem64[stack + frame.alias_n] = a2
                                                                            if a2 ~= 0 then
                                                                                t0 = 1
                                                                                mem64[stack + frame.is_imp] = t0
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                t0 = mem64[stack + frame.is_imp]
                if t0 ~= 0 then
					t0 = mem64[stack + frame.used]
					if t0 == 0 then
						a0 := s_buf
						a1 := s_len
						invoke _di_used_symbols
						mem64[stack + frame.used] = r0
					end
					a0 = mem64[stack + frame.alias_s]
					a0 += s_buf
					a1 = mem64[stack + frame.alias_n]
					invoke sema.lookup_sym
					if r0 ~= 0 then
						t0 = mem64[stack + frame.used]
						t0 = mem8[t0 + r0]
						if t0 == 0 then
							s_ls = mem64[stack + frame.line_next]
							continue
						end
					end
                end
                if s_wp ~= s_ls then
                    t0 = s_ls
                    while t0 <u s_rp do
                        t1 = mem8[s_buf + t0]
                        mem8[s_buf + s_wp] = t1
                        t0 += 1
                        s_wp += 1
                    end
                else
                    s_wp = s_rp
                end
                s_ls = mem64[stack + frame.line_next]
            end
            mem64[state + defs.State.out_len] = s_wp
        end
        ret
    end

