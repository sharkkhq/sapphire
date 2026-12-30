// ============================================================================
// Toolchain Version & Deterministic Stdlib Manifest (`version`, `std-manifest`)
// ============================================================================

LAYER_L0 = 0
LAYER_L1 = 1
LAYER_L2 = 2

KIND_DATA = 0
KIND_SILICON = 1
KIND_CODE = 2

struct ManifestMod
	source: ptr
	length: usize
	log_path: u64
	major:    u64
	minor:    u64
	patch:    u64
	layer:    u64
	kind:     u64
	blake3:   u8[32]
end
assert ManifestMod.SIZE == 96

struct ManifestNode
	module: ptr
	edges: ptr
	color: u64
	depth: u64
end
assert ManifestNode.SIZE == 32

struct ManifestEdge
	path: ptr
	next: ptr
end

struct ManifestList
	items: u64
	count: u64
	cap:   u64
end
assert ManifestList.SIZE == 24

struct OldManMod
	path:    u64
	version: u64
	blake3:  u64
end
assert OldManMod.SIZE == 24

contract parse_toml_quoted_key
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_version
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract extract_asm_module_version
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract cstr_starts_with
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract slice_contains
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract slice_contains_word
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract classify_std_layer
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract ends_with_asm
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 48
	stack_net 0
end

contract manifest_collect_dir
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract manifest_sort
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract bytes_eq
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract manifest_check_diff
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_std_manifest
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// parse_toml_quoted_key(arg0=buf, arg1=len, arg2=key_cstr) -> ret0=arena_cstr_or_0
align 4
parse_toml_quoted_key:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_key @ abi.s2, s_klen @ abi.s3, s_vs @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			s_key = a2
			a0 = s_key
			invoke sys.strlen
			s_klen = r0

			.ptqk_line:
			if s_cur >=u s_end then
				r0 = 0
				goto .ptqk_ret
			end
			// Skip leading spaces/tabs
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end
			// Check key prefix
			t0 = s_end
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
					s_vs = s_cur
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
									a0 = s_vs
									while a0 <u s_end do
										t0 = mem8[a0]
										if t0 == '"' then
											a1 = a0
											a1 -= s_vs
											a0 = s_vs
											invoke sys.strndup
											goto .ptqk_ret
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
			// Advance to next line
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				s_cur += 1
				if t0 == 10 then
					break
				end
			end
			goto .ptqk_line
			.ptqk_ret:
		end
		ret
	end

// Continue the raw architecture list with all canonical profiles, in the
// same order as `inspect abi`. Style: 0 = human, 1 = TOML, 2 = JSON.
contract _version_targets
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_version_targets:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, style @ abi.s0, id @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			style = a0
			id = 1
			while id <=u sapphire.ABI_COUNT do
				a0 = ','
				invoke sys.out_push_byte
				if style ~= 2 then
					a0 = ' '
					invoke sys.out_push_byte
				end
				a0 = id
				invoke core_abi.abi_canon_name
				a0 := r0
				if style == 0 then
					invoke sys.out_cstr
				else
					invoke sys.out_json_cstr
				end
				id += 1
			end
			if style ~= 0 then
				a0 = ']'
				invoke sys.out_push_byte
			end
			if style ~= 2 then
				a0 = 10
				invoke sys.out_push_byte
			end
		end
		ret
	end

// run_version(arg0=cfg_flags) -> ret0=0
align 4
run_version:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_flgs @ abi.s0, s_has_h @ abi.s1, s_sver @ abi.s2, s_smerk @ abi.s3, s_tmp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dig: u8[32]), align 16
			s_flgs = a0
			s_has_h = 0
			s_sver = 0
			s_smerk = 0

			invoke toml.discover_std

			// Compute BLAKE3-256 of executing binary
			invoke sys.readlink_exe
			if r0 ~= 0 then
				a0 := r0
				invoke sys.read_file
				if r0 ~= 0 then
					a0 := r0
					a1 := r1
					addr_stack @a2, frame.dig
					a3 = 32
					invoke blake3.hash
					s_has_h = 1
				end
			end

			// Optional std/manifest.toml lookup
			a0 = mem64[state + sapphire.ST_STD_DIR]
			if a0 ~= 0 then
				addr.near @a1, s_manifest_toml_rel
				invoke sys.path_join
				a0 := r0
				invoke sys.read_file
				if r0 ~= 0 then
					s_tmp = r0
					a1 := r1
					a0 = s_tmp
					addr.near @a2, s_key_std_ver
					invoke parse_toml_quoted_key
					s_sver = r0

					a0 = mem64[state + sapphire.ST_STD_DIR]
					addr.near @a1, s_manifest_toml_rel
					invoke sys.path_join
					a0 := r0
					invoke sys.read_file
					if r0 ~= 0 then
						a0 := r0
						a1 := r1
						addr.near @a2, s_key_std_merkle
						invoke parse_toml_quoted_key
						s_smerk = r0
					end
				end
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0

			t0 = s_flgs
			t0 &= cli.CFGF_JSON
			if t0 ~= 0 then
				addr.near @a0, s_ver_json_1
				invoke sys.out_cstr
				a0 = sapphire.SAPPHIRE_VER_MAJOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = sapphire.SAPPHIRE_VER_MINOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = sapphire.SAPPHIRE_VER_PATCH
				invoke sys.out_dec
				addr.near @a0, s_ver_json_2
				invoke sys.out_cstr
				if s_has_h ~= 0 then
					addr_stack @a0, frame.dig
					a1 = 32
					invoke sys.out_hex_bytes
				else
					addr.near @a0, s_unknown
					invoke sys.out_cstr
				end
				addr.near @a0, s_ver_json_3
				invoke sys.out_cstr
				a0 = 2
				invoke _version_targets
				if s_sver ~= 0 then
					addr.near @a0, s_ver_json_sv
					invoke sys.out_cstr
					a0 = s_sver
					invoke sys.out_json_cstr
				end
				if s_smerk ~= 0 then
					addr.near @a0, s_ver_json_sm
					invoke sys.out_cstr
					a0 = s_smerk
					invoke sys.out_json_cstr
				end
				addr.near @a0, s_ver_json_end
				invoke sys.out_cstr
				goto .rv_write
			end

			t0 = s_flgs
			t0 &= cli.CFGF_TOML
			if t0 ~= 0 then
				addr.near @a0, s_ver_toml_1
				invoke sys.out_cstr
				a0 = sapphire.SAPPHIRE_VER_MAJOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = sapphire.SAPPHIRE_VER_MINOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = sapphire.SAPPHIRE_VER_PATCH
				invoke sys.out_dec
				addr.near @a0, s_ver_toml_2
				invoke sys.out_cstr
				if s_has_h ~= 0 then
					addr_stack @a0, frame.dig
					a1 = 32
					invoke sys.out_hex_bytes
				else
					addr.near @a0, s_unknown
					invoke sys.out_cstr
				end
				addr.near @a0, s_ver_toml_3
				invoke sys.out_cstr
				a0 = 1
				invoke _version_targets
				if s_sver ~= 0 then
					addr.near @a0, s_ver_toml_sv
					invoke sys.out_cstr
					a0 = s_sver
					invoke sys.out_cstr
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
				end
				if s_smerk ~= 0 then
					addr.near @a0, s_ver_toml_sm
					invoke sys.out_cstr
					a0 = s_smerk
					invoke sys.out_cstr
					addr.near @a0, s_q_nl
					invoke sys.out_cstr
				end
			else
				addr.near @a0, s_ver_hum_1
				invoke sys.out_cstr
				a0 = sapphire.SAPPHIRE_VER_MAJOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = sapphire.SAPPHIRE_VER_MINOR
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = sapphire.SAPPHIRE_VER_PATCH
				invoke sys.out_dec
				addr.near @a0, s_ver_hum_2
				invoke sys.out_cstr
				if s_has_h ~= 0 then
					addr_stack @a0, frame.dig
					a1 = 32
					invoke sys.out_hex_bytes
				else
					addr.near @a0, s_unknown
					invoke sys.out_cstr
				end
				addr.near @a0, s_ver_hum_3
				invoke sys.out_cstr
				a0 = 0
				invoke _version_targets
				if s_sver ~= 0 then
					addr.near @a0, s_ver_hum_std
					invoke sys.out_cstr
					a0 = s_sver
					invoke sys.out_cstr
					if s_smerk ~= 0 then
						addr.near @a0, s_ver_hum_merk
						invoke sys.out_cstr
						a0 = s_smerk
						invoke sys.out_cstr
						a0 = ')'
						invoke sys.out_push_byte
					end
					a0 = 10
					invoke sys.out_push_byte
				end
			end

			.rv_write:
			a0 = 1
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_fd
			r0 = 0
		end
		ret
	end

// Both languages use the same module_version directive.
// extract_asm_module_version(arg0=buf, arg1=len, arg2=out_3xu64_ptr) -> ret0=1(ok)/0(missing)/2(invalid_or_dup)
align 4
extract_asm_module_version:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_out @ abi.s2, s_found @ abi.s3, s_pi @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ds: u64, lend: u64), align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			s_out = a2
			s_found = 0

			.eamv_line:
			if s_cur >=u s_end then
				r0 = s_found
				goto .eamv_ret
			end
			// Locate end of current line
			a0 = s_cur
			while a0 <u s_end do
				t0 = mem8[a0]
				if t0 == 10 then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.lend] = a0

			// Skip leading spaces/tabs
			while s_cur <u a0 do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end

			// Match "module_version" (14 bytes) followed by space or tab
			t0 = a0
			t0 -= s_cur
			if t0 >=u 15 then
				addr.near @a1, s_kw_mod_ver
				t1 = 0
				while t1 <u 14 do
					t0 = mem8[s_cur + t1]
					// ASCII tolower for case-insensitive directive match
					if t0 >=u 'A' then
						if t0 <=u 'Z' then
							t0 += 32
						end
					end
					r0 = mem8[a1 + t1]
					if t0 ~= r0 then
						break
					end
					t1 += 1
				end
				if t1 == 14 then
					t0 = mem8[s_cur + 14]
					if t0 == ' ' then
						goto .eamv_parse
					end
					if t0 == 9 then
						.eamv_parse:
						if s_found ~= 0 then
							r0 = 2
							goto .eamv_ret
						end
						s_cur += 15
						s_pi = 0
						while s_pi <u 3 do
							a0 = mem64[stack + frame.lend]
							while s_cur <u a0 do
								t0 = mem8[s_cur]
								if t0 ~= ' ' then
									if t0 ~= 9 then
										break
									end
								end
								s_cur += 1
							end
							if s_pi >u 0 then
								if s_cur >=u a0 then
									r0 = 2
									goto .eamv_ret
								end
								t0 = mem8[s_cur]
								if t0 ~= ',' then
									r0 = 2
									goto .eamv_ret
								end
								s_cur += 1
								while s_cur <u a0 do
									t0 = mem8[s_cur]
									if t0 ~= ' ' then
										if t0 ~= 9 then
											break
										end
									end
									s_cur += 1
								end
							end
							mem64[stack + frame.ds] = s_cur
							while s_cur <u a0 do
								t0 = mem8[s_cur]
								if t0 <u '0' then
									break
								end
								if t0 >u '9' then
									break
								end
								s_cur += 1
							end
							a0 = mem64[stack + frame.ds]
							a1 = s_cur
							a1 -= a0
							invoke sys.parse_u16_dec_slice
							if r1 == 0 then
								r0 = 2
								goto .eamv_ret
							end
							mem64[s_out + s_pi * 8] = r0
							s_pi += 1
						end
						// Verify trailing characters on line are whitespace, '\r', or '//' comment
						a0 = mem64[stack + frame.lend]
						while s_cur <u a0 do
							t0 = mem8[s_cur]
							if t0 == ' ' then
								s_cur += 1
								continue
							end
							if t0 == 9 then
								s_cur += 1
								continue
							end
							if t0 == 13 then
								s_cur += 1
								continue
							end
							if t0 == '/' then
								t1 = s_cur
								t1 += 1
								if t1 <u a0 then
									t0 = mem8[t1]
									if t0 == '/' then
										break
									end
								end
							end
							r0 = 2
							goto .eamv_ret
						end
						s_found = 1
					end
				end
			end

			s_cur = mem64[stack + frame.lend]
			if s_cur <u s_end then
				s_cur += 1
			end
			goto .eamv_line
			.eamv_ret:
		end
		ret
	end

// cstr_starts_with(arg0=str, arg1=prefix) -> ret0=1/0
align 4
cstr_starts_with:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		.csw_lp:
		t1 = mem8[a1]
		if t1 == 0 then
			r0 = 1
			ret
		end
		t0 = mem8[a0]
		if t0 ~= t1 then
			r0 = 0
			ret
		end
		a0 += 1
		a1 += 1
		goto .csw_lp
	end

// slice_contains(arg0=hay, arg1=hay_len, arg2=needle_cstr) -> ret0=1/0
align 4
slice_contains:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_hay @ abi.s0, s_hlen @ abi.s1, s_ndl @ abi.s2, s_nlen @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_hay = a0
			s_hlen = a1
			s_ndl = a2
			a0 = s_ndl
			invoke sys.strlen
			s_nlen = r0
			if s_nlen == 0 then
				r0 = 1
				goto .sc_ret
			end
			if s_nlen >u s_hlen then
				r0 = 0
				goto .sc_ret
			end
			s_i = 0
			a2 = s_hlen
			a2 -= s_nlen
			while s_i <=u a2 do
				a0 = 0
				while a0 <u s_nlen do
					a1 = s_i
					a1 += a0
					t0 = mem8[s_hay + a1]
					t1 = mem8[s_ndl + a0]
					if t0 ~= t1 then
						break
					end
					a0 += 1
				end
				if a0 == s_nlen then
					r0 = 1
					goto .sc_ret
				end
				s_i += 1
			end
			r0 = 0
			.sc_ret:
		end
		ret
	end

// slice_contains_word(arg0=hay, arg1=hay_len, arg2=word_cstr) -> ret0=1/0
align 4
slice_contains_word:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_hay @ abi.s0, s_hlen @ abi.s1, s_ndl @ abi.s2, s_nlen @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lim: u64), align 16
			s_hay = a0
			s_hlen = a1
			s_ndl = a2
			a0 = s_ndl
			invoke sys.strlen
			s_nlen = r0
			if s_nlen == 0 then
				r0 = 0
				goto .scw_ret
			end
			if s_nlen >u s_hlen then
				r0 = 0
				goto .scw_ret
			end
			t0 = s_hlen
			t0 -= s_nlen
			mem64[stack + frame.lim] = t0
			s_i = 0
			.scw_lp:
			t0 = mem64[stack + frame.lim]
			if s_i >u t0 then
				r0 = 0
				goto .scw_ret
			end
			a0 = 0
			while a0 <u s_nlen do
				a1 = s_i
				a1 += a0
				t0 = mem8[s_hay + a1]
				t1 = mem8[s_ndl + a0]
				if t0 ~= t1 then
					break
				end
				a0 += 1
			end
			if a0 == s_nlen then
				// Check left boundary
				if s_i >u 0 then
					t0 = s_i
					t0 -= 1
					a0 = mem8[s_hay + t0]
					invoke sys.is_ident_char
					if r0 ~= 0 then
						goto .scw_next
					end
				end
				// Check right boundary
				t0 = s_i
				t0 += s_nlen
				if t0 <u s_hlen then
					a0 = mem8[s_hay + t0]
					invoke sys.is_ident_char
					if r0 ~= 0 then
						goto .scw_next
					end
				end
				r0 = 1
				goto .scw_ret
			end
			.scw_next:
			s_i += 1
			goto .scw_lp
			.scw_ret:
		end
		ret
	end

contract _manifest_path_in
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_manifest_path_in:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let path @ abi.s0, entry @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			path = a0
			entry = a1
			t0 = mem8[entry]
			while t0 ~= 0 do
				// Tables contain exact module stems, not path prefixes.
				a0 = path
				a1 = entry
				invoke cstr_starts_with
				if r0 ~= 0 then
					a0 = entry
					invoke sys.strlen
					t0 = path
					t0 += r0
					a0 = t0
					addr.near @a1, s_asm_extension
					invoke sys.streq
					if r0 ~= 0 then
						goto .done
					end
					a0 = entry
					invoke sys.strlen
					t0 = path
					t0 += r0
					a0 = t0
					addr.near @a1, s_hydro_extension
					invoke sys.streq
					if r0 ~= 0 then
						goto .done
					end
				end
				t0 = mem8[entry]
				while t0 ~= 0 do
					entry += 1
					t0 = mem8[entry]
				end
				entry += 1
				t0 = mem8[entry]
			end
			r0 = 0
			.done:
		end
		ret
	end

// Input is one trimmed, comment-free line. Return whether the directive
// imports a Bifrost runtime; retain normalized paths for forward references.
contract _manifest_dependency
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_manifest_dependency:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let a3 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1
		let cur @ abi.s0, limit @ abi.s1, path @ abi.s2, node @ abi.s3, target @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			cur = a0
			limit = a1
			path = a2
			node = a3
			t0 = limit
			t0 -= cur
			if t0 <u 8 then
				goto .skip
			end
			t0 = mem8[cur + 1]
			t0 |= 32
			if t0 == 'm' then
				addr.near @a2, s_kw_import
			else
				addr.near @a2, s_kw_include
			end
			t1 = mem8[a2]
			while t1 ~= 0 do
				t0 = mem8[cur]
				t0 |= 32
				if t0 ~= t1 then
					goto .skip
				end
				cur += 1
				a2 += 1
				t1 = mem8[a2]
			end
			t0 = mem8[cur]
			if t0 ~= ' ' then
				if t0 ~= 9 then
					goto .skip
				end
			end
			// Includes may have an intervening `once` modifier.
			while cur <u limit do
				t0 = mem8[cur]
				cur += 1
				if t0 == '"' then
					break
				end
			end
			a0 = cur
			while cur <u limit do
				t0 = mem8[cur]
				if t0 == '"' then
					break
				end
				cur += 1
			end
			if cur == limit then
				goto .skip
			end
			a1 = cur
			a1 -= a0
			invoke sys.strndup
			target = r0
			a0 = target
			addr.near @a1, s_std_root
			invoke cstr_starts_with
			if r0 == 0 then
				a0 = path
				invoke sys.path_dirname
				a0 := r0
				a1 = target
				invoke sys.path_join
				target = r0
			end
			a0 = target
			invoke sys.path_normalize
			target = r0
			if node ~= 0 then
				a0 = ManifestEdge.SIZE
				invoke sys.alloc
				mem64[r0 + ManifestEdge.path] = target
				t0 = mem64[node + ManifestNode.edges]
				mem64[r0 + ManifestEdge.next] = t0
				mem64[node + ManifestNode.edges] = r0
			end
			a0 = target
			addr.near @a1, s_driver_prefix
			invoke cstr_starts_with
			if r0 == 0 then
				a0 = target
				addr.near @a1, s_bifrost_runtimes
				invoke _manifest_path_in
			end
			goto .done
			.skip:
			r0 = 0
			.done:
		end
		ret
	end

// Export uses the same classifier without retaining the dependency graph.
align 4
classify_std_layer:
	do
		let node @ abi.arg3
		node = 0
		tail_invoke _manifest_classify
	end

contract _manifest_classify
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs abi.ret0, abi.ret1
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_manifest_classify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_path @ abi.s2, s_flgs @ abi.s3, s_ce @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lend: u64, qs: u64, node: u64, tbl_p: u64), align 16
			mem64[stack + frame.node] = a3
			s_cur = a0
			s_end = a0
			s_end += a1
			s_path = a2
			s_flgs = 0

			.csl_line:
			if s_cur >=u s_end then
				goto .csl_decide
			end

			// Find end of current line
			a0 = s_cur
			while a0 <u s_end do
				t0 = mem8[a0]
				if t0 == 10 then
					break
				end
				a0 += 1
			end
			mem64[stack + frame.lend] = a0

			// Skip leading spaces/tabs
			while s_cur <u a0 do
				t0 = mem8[s_cur]
				if t0 ~= ' ' then
					if t0 ~= 9 then
						break
					end
				end
				s_cur += 1
			end

			// Strip // comments outside double-quoted strings (skipping single-quoted char literals)
			a1 = s_cur
			a2 = 0
			while a1 <u a0 do
				t0 = mem8[a1]
				if a2 == 0 then
					if t0 == 39 then
						// Single-quoted char literal: skip 'x' or '\x'
						t1 = a1
						t1 += 2
						if t1 <u a0 then
							t0 = mem8[a1 + 1]
							if t0 == 92 then
								t1 += 1
							end
							if t1 <u a0 then
								t0 = mem8[t1]
								if t0 == 39 then
									a1 = t1
									a1 += 1
									continue
								end
							end
						end
					else
						if t0 == '"' then
							a2 = 1
						else
							if t0 == '/' then
								t1 = a1
								t1 += 1
								if t1 <u a0 then
									t0 = mem8[t1]
									if t0 == '/' then
										break
									end
								end
							end
						end
					end
				else
					if t0 == 92 then
						t1 = a1
						t1 += 1
						if t1 <u a0 then
							a1 += 2
							continue
						end
					end
					if t0 == '"' then
						a2 = 0
					end
				end
				a1 += 1
			end
			s_ce = a1
			if s_ce >u s_cur then
				t0 = mem8[s_ce - 1]
				if t0 == 13 then
					s_ce -= 1
				end
			end

			if s_cur >=u s_ce then
				goto .csl_next_line
			end

			// Public imports and exported shaders use the same underlying directives.
			t0 = mem8[s_cur]
			if t0 == 'p' then
				addr.near @a2, s_kw_pub
			elseif t0 == 'e' then
				addr.near @a2, api.api_kw_export
			else
				goto .csl_directive
			end
			a0 = s_cur
			a1 = s_ce
			invoke api._starts_kw
			if r0 ~= 0 then
				s_cur = r0
				if s_cur >=u s_ce then
					goto .csl_next_line
				end
			end
			.csl_directive:
			// Check "shader " or "shader\t" (0-region GPU shader modules are L1, not L0)
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 7 then
				addr.near @a1, s_kw_shader
				t1 = 0
				while t1 <u 6 do
					t0 = mem8[s_cur + t1]
					a2 = mem8[a1 + t1]
					if t0 ~= a2 then
						break
					end
					t1 += 1
				end
				if t1 == 6 then
					t0 = mem8[s_cur + 6]
					if t0 == ' ' then
						s_flgs |= 1
						s_flgs |= 8
					elseif t0 == 9 then
						s_flgs |= 1
						s_flgs |= 8
					end
				end
			end

			// Check "region " or "region\t"
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 7 then
				addr.near @a1, s_kw_region
				t1 = 0
				while t1 <u 6 do
					t0 = mem8[s_cur + t1]
					a2 = mem8[a1 + t1]
					if t0 ~= a2 then
						break
					end
					t1 += 1
				end
				if t1 == 6 then
					t0 = mem8[s_cur + 6]
					if t0 == ' ' then
						goto .csl_is_reg
					end
					if t0 == 9 then
						.csl_is_reg:
						s_flgs |= 1
						s_flgs &= ~16
						// Skip spaces/tabs after "region" to reach region name
						a0 = s_cur
						a0 += 7
						while a0 <u s_ce do
							t0 = mem8[a0]
							if t0 ~= ' ' then
								if t0 ~= 9 then
									break
								end
							end
							a0 += 1
						end
						mem64[stack + frame.qs] = a0
						// Check if optional OS/template region (linux, vm, start_main)
						a1 = s_ce
						a1 -= a0
						addr.near @a2, s_reg_opt_tbl
						mem64[stack + frame.tbl_p] = a2
						.csl_ropt_lp:
						a2 = mem64[stack + frame.tbl_p]
						t0 = mem8[a2]
						if t0 == 0 then
							goto .csl_ropt_done
						end
						a0 = mem64[stack + frame.qs]
						t1 = 0
						while t1 <u 64 do
							t0 = mem8[a2 + t1]
							if t0 == 0 then
								// Require boundary after region name
								a1 = a0
								a1 += t1
								if a1 >=u s_ce then
									s_flgs |= 16
									goto .csl_ropt_done
								end
								t0 = mem8[a1]
								if t0 == ' ' then
									s_flgs |= 16
									goto .csl_ropt_done
								elseif t0 == 9 then
									s_flgs |= 16
									goto .csl_ropt_done
								elseif t0 == ',' then
									s_flgs |= 16
									goto .csl_ropt_done
								elseif t0 == '(' then
									s_flgs |= 16
									goto .csl_ropt_done
								end
								break
							end
							a1 = a0
							a1 += t1
							if a1 >=u s_ce then
								break
							end
							a1 = mem8[a1]
							if a1 ~= t0 then
								break
							end
							t1 += 1
						end
						a2 = mem64[stack + frame.tbl_p]
						t0 = mem8[a2]
						while t0 ~= 0 do
							a2 += 1
							t0 = mem8[a2]
						end
						a2 += 1
						mem64[stack + frame.tbl_p] = a2
						goto .csl_ropt_lp
						.csl_ropt_done:
					end
				end
			end

			// Keep collecting edges even after the layer is known.
			t0 = mem8[s_cur]
			t0 |= 32
			if t0 == 'i' then
				a0 = s_cur
				a1 = s_ce
				a2 = s_path
				a3 = mem64[stack + frame.node]
				invoke _manifest_dependency
				if r0 ~= 0 then
					s_flgs |= 4
				end
			end
			t0 = s_flgs
			t0 &= 4
			if t0 ~= 0 then
				goto .csl_next_line
			end

			// Skip syscall keyword scan inside optional OS/template regions (region linux/vm/start_main)
			t0 = s_flgs
			t0 &= 16
			if t0 ~= 0 then
				goto .csl_next_line
			end

			// Check code line for sys_trap, dll_import, syscall, or svc
			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_systrap
			invoke slice_contains_word
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_dllimp
			invoke slice_contains_word
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_syscall
			invoke slice_contains_word
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			// Check svc: line starts with "svc " or "svc\t", or contains "svc #" or "svc\t"
			t0 = s_ce
			t0 -= s_cur
			if t0 >=u 4 then
				t0 = mem8[s_cur]
				if t0 == 's' then
					t0 = mem8[s_cur + 1]
					if t0 == 'v' then
						t0 = mem8[s_cur + 2]
						if t0 == 'c' then
							t0 = mem8[s_cur + 3]
							if t0 == ' ' then
								s_flgs |= 4
								goto .csl_next_line
							end
							if t0 == 9 then
								s_flgs |= 4
								goto .csl_next_line
							end
						end
					end
				end
			end
			a0 = s_cur
			a1 = s_ce
			a1 -= s_cur
			addr.near @a2, s_l2_kw_svchash
			invoke slice_contains
			if r0 ~= 0 then
				s_flgs |= 4
				goto .csl_next_line
			end

			.csl_next_line:
			s_cur = mem64[stack + frame.lend]
			if s_cur <u s_end then
				s_cur += 1
			end
			goto .csl_line

			.csl_decide:
			a0 = s_path
			addr.near @a1, s_silicon_paths
			invoke _manifest_path_in
			if r0 ~= 0 then
				r0 = LAYER_L0
				r1 = KIND_SILICON
				goto .csl_ret
			end
			a0 = s_path
			addr.near @a1, s_pfx_std_abi
			invoke cstr_starts_with
			if r0 ~= 0 then
				goto .csl_data
			end
			a0 = s_path
			addr.near @a1, s_data_paths
			invoke _manifest_path_in
			if r0 ~= 0 then
				goto .csl_data
			end
			t0 = s_flgs
			t1 = 5
			t0 &= t1
			if t0 == 0 then
				.csl_data:
				r0 = LAYER_L0
				r1 = KIND_DATA
				goto .csl_ret
			end

			// Check log_path L2 rules if not already L2
			t0 = s_flgs
			t0 &= 4
			if t0 == 0 then
				// std/os/* except std/os/xkb.asm
				a0 = s_path
				addr.near @a1, s_pfx_std_os
				invoke cstr_starts_with
				if r0 ~= 0 then
					a0 = s_path
					addr.near @a1, s_path_std_xkb
					invoke _manifest_path_in
					if r0 == 0 then
						s_flgs |= 4
					end
				end
			end

			t0 = s_flgs
			t0 &= 4
			if t0 == 0 then
				addr.near @t0, s_l2_path_pfx_tbl
				mem64[stack + frame.tbl_p] = t0
				.csl_ppfx_lp:
				a1 = mem64[stack + frame.tbl_p]
				t0 = mem8[a1]
				if t0 == 0 then
					goto .csl_ppfx_done
				end
				a0 = s_path
				invoke cstr_starts_with
				if r0 ~= 0 then
					s_flgs |= 4
					goto .csl_ppfx_done
				end
				a1 = mem64[stack + frame.tbl_p]
				t0 = mem8[a1]
				while t0 ~= 0 do
					a1 += 1
					t0 = mem8[a1]
				end
				a1 += 1
				mem64[stack + frame.tbl_p] = a1
				goto .csl_ppfx_lp
				.csl_ppfx_done:
			end

			t0 = s_flgs
			t0 &= 4
			if t0 == 0 then
				a0 = s_path
				addr.near @a1, s_l2_path_eq_tbl
				invoke _manifest_path_in
				t0 := r0
			end
			r1 = KIND_CODE
			if t0 ~= 0 then
				r0 = LAYER_L2
			else
				r0 = LAYER_L1
			end
			.csl_ret:
		end
		ret
	end

// ends_with_asm(arg0=cstr) -> ret0=1/0
align 4
ends_with_asm:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_str @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_str = a0
			invoke sys.strlen
			if r0 <u 5 then
				r0 = 0
				goto .ewa_ret
			end
			t0 := r0
			a0 = s_str
			a0 += t0
			a0 -= 4
			t0 = mem8[a0]
			if t0 ~= '.' then
				r0 = 0
				goto .ewa_ret
			end
			t0 = mem8[a0 + 1]
			if t0 ~= 'a' then
				r0 = 0
				goto .ewa_ret
			end
			t0 = mem8[a0 + 2]
			if t0 ~= 's' then
				r0 = 0
				goto .ewa_ret
			end
			t0 = mem8[a0 + 3]
			if t0 ~= 'm' then
				r0 = 0
				goto .ewa_ret
			end
			r0 = 1
			.ewa_ret:
		end
		ret
	end

// manifest_collect_dir(arg0=fs_dir, arg1=log_prefix, arg2=list_ptr) -> ret0=1(ok)/0(err)
align 4
manifest_collect_dir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_fs @ abi.s0, s_log @ abi.s1, s_list @ abi.s2, s_ents @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt: u64, c_fs: u64, c_log: u64, source: ptr, length: usize), align 16
			s_fs = a0
			s_log = a1
			s_list = a2
			a0 = s_fs
			invoke sys.list_dir
			if r0 == 0 then
				r0 = 0
				goto .mcd_ret
			end
			s_ents = r0
			mem64[stack + frame.cnt] = r1
			s_idx = 0

			.mcd_lp:
			t0 = mem64[stack + frame.cnt]
			if s_idx >=u t0 then
				r0 = 1
				goto .mcd_ret
			end
			t1 = s_idx
			t1 <<= 4
			a1 = mem64[s_ents + t1]        // name_cstr
			a0 = s_fs
			invoke sys.path_join
			mem64[stack + frame.c_fs] = r0

			t1 = s_idx
			t1 <<= 4
			a1 = mem64[s_ents + t1]        // name_cstr
			a0 = s_log
			invoke sys.path_join
			mem64[stack + frame.c_log] = r0

			t1 = s_idx
			t1 <<= 4
			t1 += 8
			t0 = mem64[s_ents + t1]        // is_dir
			if t0 ~= 0 then
				a0 = mem64[stack + frame.c_fs]
				a1 = mem64[stack + frame.c_log]
				a2 = s_list
				invoke manifest_collect_dir
				if r0 == 0 then
					goto .mcd_ret
				end
			else
				t1 = s_idx
				t1 <<= 4
				a0 = mem64[s_ents + t1]
				invoke ends_with_asm
				if r0 == 0 then
					a0 = mem64[stack + frame.c_fs]
					invoke hydro_paths.ends_with_hydro
				end
				if r0 ~= 0 then
					a0 = mem64[stack + frame.c_fs]
					invoke sys.read_file
					if r0 == 0 then
						goto .mcd_ret
					end
					mem64[stack + frame.source] = r0
					mem64[stack + frame.length] = r1
					if r1 >=u 21 then
						a0 := r0
						addr.near @a1, hydro_paths._hb_gen_hdr
						invoke cstr_starts_with
						if r0 ~= 0 then
							a0 = mem64[stack + frame.c_fs]
							invoke ends_with_asm
							if r0 ~= 0 then
								goto .mcd_next
							end
						end
					end
					// Append to ManifestList
					t0 = mem64[s_list + ManifestList.count]
					t1 = mem64[s_list + ManifestList.cap]
					if t0 >=u t1 then
						if t1 == 0 then
							t1 = 64
						else
							t1 <<= 1
						end
						mem64[s_list + ManifestList.cap] = t1
						a0 = t1
						a1 = ManifestMod.SIZE
						a0 *= a1
						invoke sys.alloc
						a1 = mem64[s_list + ManifestList.items]
						a2 = mem64[s_list + ManifestList.count]
						t0 = ManifestMod.SIZE
						a2 *= t0
						t0 = 0
						while t0 <u a2 do
							t1 = mem64[a1 + t0]
							mem64[r0 + t0] = t1
							t0 += 8
						end
						mem64[s_list + ManifestList.items] = r0
					end
					t0 = mem64[s_list + ManifestList.count]
					t1 = ManifestMod.SIZE
					a0 = t0
					a0 *= t1
					a1 = mem64[s_list + ManifestList.items]
					a0 += a1
					t1 = mem64[stack + frame.source]
					mem64[a0 + ManifestMod.source] = t1
					t1 = mem64[stack + frame.length]
					mem64[a0 + ManifestMod.length] = t1
					t1 = mem64[stack + frame.c_log]
					mem64[a0 + ManifestMod.log_path] = t1
					t0 += 1
					mem64[s_list + ManifestList.count] = t0
				end
			end
			.mcd_next:
			s_idx += 1
			goto .mcd_lp
			.mcd_ret:
		end
		ret
	end

// manifest_sort(arg0=items, arg1=count) — canonical ASCII sort by ManifestMod.log_path
align 4
manifest_sort:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_arr @ abi.s0, s_cnt @ abi.s1, s_i @ abi.s2, s_j @ abi.s3, s_pa @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_arr = a0
			s_cnt = a1
			s_i = 1
			while s_i <u s_cnt do
				s_j = s_i
				while s_j >u 0 do
					t0 = s_j
					t0 -= 1
					t1 = ManifestMod.SIZE
					t0 *= t1
					s_pa = s_arr
					s_pa += t0
					a0 = mem64[s_pa + ManifestMod.log_path]
					a1 = mem64[s_pa + ManifestMod.SIZE + ManifestMod.log_path]
					invoke sys.strcmp
					if r0 <=s 0 then
						break
					end
					// Swap adjacent records.
					a0 = 0
					while a0 <u ManifestMod.SIZE do
						t0 = mem64[s_pa + a0]
						a1 = a0
						a1 += ManifestMod.SIZE
						t1 = mem64[s_pa + a1]
						mem64[s_pa + a0] = t1
						mem64[s_pa + a1] = t0
						a0 += 8
					end
					s_j -= 1
				end
				s_i += 1
			end
		end
		ret
	end

// bytes_eq(arg0=a, arg1=alen, arg2=b, arg3=blen) -> ret0=1/0
align 4
bytes_eq:
	do
		let a @ abi.arg0, alen @ abi.arg1, b @ abi.arg2, blen @ abi.arg3
		let idx @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if alen ~= blen then
			r0 = 0
			ret
		end
		idx = 0
		while idx <u alen do
			t0 = mem8[a + idx]
			t1 = mem8[b + idx]
			if t0 ~= t1 then
				r0 = 0
				ret
			end
			idx += 1
		end
		r0 = 1
		ret
	end

// manifest_check_diff(arg0=old_buf, arg1=old_len, arg2=items, arg3=count)
// Parses old [[module]] entries and reports added/removed/modified modules to stderr.
align 4
manifest_check_diff:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_olds @ abi.s2, s_ocnt @ abi.s3, s_ocap @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(items: u64, ncnt: u64, oi: u64, ni: u64, diffs: u64, sv_olen: u64, sv_new_ver: u64, sv_new_hex: u64), align 16
			s_cur = a0
			s_end = a0
			s_end += a1
			mem64[stack + frame.items] = a2
			mem64[stack + frame.ncnt] = a3
			s_ocnt = 0
			s_ocap = 64
			a0 = 64 * OldManMod.SIZE
			invoke sys.alloc
			s_olds = r0

			// Parse [[module]] blocks from old_buf
			.mcdiff_scan:
			if s_cur >=u s_end then
				goto .mcdiff_cmp
			end
			// Find end of line
			a0 = s_cur
			while a0 <u s_end do
				t0 = mem8[a0]
				if t0 == 10 then
					break
				end
				a0 += 1
			end
			a1 = a0
			a1 -= s_cur
			// Check "[[module]]" (10 bytes)
			if a1 >=u 10 then
				a2 = s_cur
				t0 = mem8[a2]
				if t0 == '[' then
					t0 = mem8[a2 + 1]
					if t0 == '[' then
						// Start new OldManMod
						if s_ocnt >=u s_ocap then
							t0 = s_ocap
							t0 <<= 1
							s_ocap = t0
							a0 = t0
							a1 = OldManMod.SIZE
							a0 *= a1
							invoke sys.alloc
							a1 = s_ocnt
							t0 = OldManMod.SIZE
							a1 *= t0
							t0 = 0
							while t0 <u a1 do
								t1 = mem64[s_olds + t0]
								mem64[r0 + t0] = t1
								t0 += 8
							end
							s_olds = r0
						end
						s_ocnt += 1
						goto .mcdiff_nextline
					end
				end
			end
			if s_ocnt >u 0 then
				// Match path = "...", version = "...", blake3 = "..."
				a2 = s_cur
				a3 = a0
				a3 -= s_cur
				a0 = a2
				a1 = a3
				addr.near @a2, s_key_path
				invoke parse_toml_quoted_key
				if r0 ~= 0 then
					t0 = s_ocnt
					t0 -= 1
					t1 = OldManMod.SIZE
					t0 *= t1
					t0 += s_olds
					mem64[t0 + OldManMod.path] = r0
					goto .mcdiff_nextline
				end
				// Recompute line len
				a0 = s_cur
				while a0 <u s_end do
					t0 = mem8[a0]
					if t0 == 10 then
						break
					end
					a0 += 1
				end
				a1 = a0
				a1 -= s_cur
				a0 = s_cur
				addr.near @a2, s_key_version
				invoke parse_toml_quoted_key
				if r0 ~= 0 then
					t0 = s_ocnt
					t0 -= 1
					t1 = OldManMod.SIZE
					t0 *= t1
					t0 += s_olds
					mem64[t0 + OldManMod.version] = r0
					goto .mcdiff_nextline
				end
				a0 = s_cur
				while a0 <u s_end do
					t0 = mem8[a0]
					if t0 == 10 then
						break
					end
					a0 += 1
				end
				a1 = a0
				a1 -= s_cur
				a0 = s_cur
				addr.near @a2, s_key_blake3
				invoke parse_toml_quoted_key
				if r0 ~= 0 then
					t0 = s_ocnt
					t0 -= 1
					t1 = OldManMod.SIZE
					t0 *= t1
					t0 += s_olds
					mem64[t0 + OldManMod.blake3] = r0
				end
			end

			.mcdiff_nextline:
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				s_cur += 1
				if t0 == 10 then
					break
				end
			end
			goto .mcdiff_scan

			.mcdiff_cmp:
			t0 = 0
			mem64[stack + frame.oi] = t0
			mem64[stack + frame.ni] = t0
			mem64[stack + frame.diffs] = t0

			.mcdiff_merge:
			t0 = mem64[stack + frame.oi]
			t1 = mem64[stack + frame.ni]
			a0 = mem64[stack + frame.ncnt]
			if t0 >=u s_ocnt then
				if t1 >=u a0 then
					goto .mcdiff_fin
				end
				// Remaining new entries -> added
				a1 = ManifestMod.SIZE
				t1 *= a1
				a2 = mem64[stack + frame.items]
				a2 += t1
				s_cur = mem64[a2 + ManifestMod.log_path]
				a0 = 2
				addr.near @a1, s_err_man_added
				invoke sys.write_cstr
				a0 = 2
				a1 = s_cur
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, sapphire.msg_mat_nl
				invoke sys.write_cstr
				t0 = mem64[stack + frame.diffs]
				t0 += 1
				mem64[stack + frame.diffs] = t0
				t1 = mem64[stack + frame.ni]
				t1 += 1
				mem64[stack + frame.ni] = t1
				goto .mcdiff_merge
			end
			if t1 >=u a0 then
				// Remaining old entries -> removed
				a1 = OldManMod.SIZE
				t0 *= a1
				t0 += s_olds
				s_cur = mem64[t0 + OldManMod.path]
				if s_cur ~= 0 then
					a0 = 2
					addr.near @a1, s_err_man_removed
					invoke sys.write_cstr
					a0 = 2
					a1 = s_cur
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, sapphire.msg_mat_nl
					invoke sys.write_cstr
					t0 = mem64[stack + frame.diffs]
					t0 += 1
					mem64[stack + frame.diffs] = t0
				end
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
				goto .mcdiff_merge
			end

			a1 = OldManMod.SIZE
			t0 *= a1
			t0 += s_olds
			s_cur = mem64[t0 + OldManMod.path]
			a1 = ManifestMod.SIZE
			t1 *= a1
			a2 = mem64[stack + frame.items]
			a2 += t1
			s_end = mem64[a2 + ManifestMod.log_path]
			if s_cur == 0 then
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
				goto .mcdiff_merge
			end
			a0 = s_cur
			a1 = s_end
			invoke sys.strcmp
			if r0 <s 0 then
				a0 = 2
				addr.near @a1, s_err_man_removed
				invoke sys.write_cstr
				a0 = 2
				a1 = s_cur
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, sapphire.msg_mat_nl
				invoke sys.write_cstr
				t0 = mem64[stack + frame.diffs]
				t0 += 1
				mem64[stack + frame.diffs] = t0
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
			elseif r0 >s 0 then
				a0 = 2
				addr.near @a1, s_err_man_added
				invoke sys.write_cstr
				a0 = 2
				a1 = s_end
				invoke sys.write_cstr
				a0 = 2
				addr.near @a1, sapphire.msg_mat_nl
				invoke sys.write_cstr
				t0 = mem64[stack + frame.diffs]
				t0 += 1
				mem64[stack + frame.diffs] = t0
				t1 = mem64[stack + frame.ni]
				t1 += 1
				mem64[stack + frame.ni] = t1
			else
				// Same path: compare version & blake3 hex
				t0 = mem64[state + sapphire.ST_OUT_LEN]
				mem64[stack + frame.sv_olen] = t0
				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				t1 = mem64[stack + frame.ni]
				a1 = ManifestMod.SIZE
				t1 *= a1
				a2 = mem64[stack + frame.items]
				s_cur = a2
				s_cur += t1
				a0 = mem64[s_cur + ManifestMod.major]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_cur + ManifestMod.minor]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_cur + ManifestMod.patch]
				invoke sys.out_dec
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				a1 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.strndup
				mem64[stack + frame.sv_new_ver] = r0

				t0 = 0
				mem64[state + sapphire.ST_OUT_LEN] = t0
				a0 = s_cur
				a0 += ManifestMod.blake3
				a1 = 32
				invoke sys.out_hex_bytes
				a0 = mem64[state + sapphire.ST_OUT_BUF]
				a1 = mem64[state + sapphire.ST_OUT_LEN]
				invoke sys.strndup
				mem64[stack + frame.sv_new_hex] = r0

				t0 = mem64[stack + frame.sv_olen]
				mem64[state + sapphire.ST_OUT_LEN] = t0

				t0 = mem64[stack + frame.oi]
				a1 = OldManMod.SIZE
				t0 *= a1
				t0 += s_olds
				a0 = mem64[t0 + OldManMod.version]
				if a0 == 0 then
					goto .mcdiff_mod
				end
				a1 = mem64[stack + frame.sv_new_ver]
				invoke sys.streq
				if r0 == 0 then
					goto .mcdiff_mod
				end
				t0 = mem64[stack + frame.oi]
				a1 = OldManMod.SIZE
				t0 *= a1
				t0 += s_olds
				a0 = mem64[t0 + OldManMod.blake3]
				if a0 == 0 then
					goto .mcdiff_mod
				end
				a1 = mem64[stack + frame.sv_new_hex]
				invoke sys.streq
				if r0 == 0 then
					.mcdiff_mod:
					a0 = 2
					addr.near @a1, s_err_man_mod
					invoke sys.write_cstr
					a0 = 2
					a1 = s_end
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, sapphire.msg_mat_nl
					invoke sys.write_cstr
					t0 = mem64[stack + frame.diffs]
					t0 += 1
					mem64[stack + frame.diffs] = t0
				end
				t0 = mem64[stack + frame.oi]
				t0 += 1
				mem64[stack + frame.oi] = t0
				t1 = mem64[stack + frame.ni]
				t1 += 1
				mem64[stack + frame.ni] = t1
			end
			goto .mcdiff_merge

			.mcdiff_fin:
			t0 = mem64[stack + frame.diffs]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, s_err_man_hdr
				invoke sys.write_cstr
			end
		end
		ret
	end

// Nodes follow the canonical ManifestList order. Non-module includes and
// virtual selectors have no concrete entry in this manifest.
contract _manifest_find
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_manifest_find:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let a2 @ abi.arg2
		let nodes @ abi.s0, low @ abi.s1, high @ abi.s2, mid @ abi.s3, path @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			nodes = a0
			low = 0
			high = a1
			path = a2
			while low <u high do
				mid = low
				mid += high
				mid >>= 1
				t0 = mid
				t0 <<= 5
				t0 += nodes
				t0 = mem64[t0 + ManifestNode.module]
				a0 = mem64[t0 + ManifestMod.log_path]
				a1 = path
				invoke sys.strcmp
				if r0 == 0 then
					r0 = mid
					r0 <<= 5
					r0 += nodes
					goto .done
				elseif r0 <s 0 then
					low = mid
					low += 1
				else
					high = mid
				end
			end
			r0 = 0
			.done:
		end
		ret
	end

contract _manifest_out_layer
	inputs abi.arg0, state
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_manifest_out_layer:
	do
		let a0 @ abi.arg0, item @ abi.s0
		frame save abi.lr, abi.s0, align 16
			item = mem64[a0 + ManifestNode.module]
			a0 = mem64[item + ManifestMod.log_path]
			invoke sys.out_cstr
			addr.near @a0, s_layer_open
			invoke sys.out_cstr
			a0 = mem64[item + ManifestMod.layer]
			invoke sys.out_dec
			a0 = ')'
			invoke sys.out_push_byte
		end
		ret
	end

// Iterative three-color DFS: white (0), on the active path (1), done (2).
// Consume each adjacency list once; the active path needs at most count slots.
contract _manifest_validate
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
align 4
_manifest_validate:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let nodes @ abi.s0, count @ abi.s1, active @ abi.s2, depth @ abi.s3, dest @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(root: u64), align 16
			nodes = a0
			count = a1
			a0 = count
			a0 <<= 3
			invoke sys.alloc
			active = r0
			depth = 0
			mem64[stack + frame.root] = depth
			mem64[state + sapphire.ST_OUT_LEN] = depth
			.next_root:
			t0 = mem64[stack + frame.root]
			if t0 == count then
				r0 = 0
				goto .done
			end
			dest = t0
			dest <<= 5
			dest += nodes
			t0 += 1
			mem64[stack + frame.root] = t0
			t0 = mem64[dest + ManifestNode.color]
			if t0 ~= 0 then
				goto .next_root
			end
			.enter:
			t0 = 1
			mem64[dest + ManifestNode.color] = t0
			mem64[dest + ManifestNode.depth] = depth
			mem64[active + depth * 8] = dest
			.next_edge:
			t0 = mem64[active + depth * 8]
			t1 = mem64[t0 + ManifestNode.edges]
			if t1 == 0 then
				t1 = 2
				mem64[t0 + ManifestNode.color] = t1
				if depth == 0 then
					goto .next_root
				end
				depth -= 1
				goto .next_edge
			end
			a2 = mem64[t1 + ManifestEdge.path]
			t1 = mem64[t1 + ManifestEdge.next]
			mem64[t0 + ManifestNode.edges] = t1
			a0 = nodes
			a1 = count
			invoke _manifest_find
			if r0 == 0 then
				goto .next_edge
			end
			dest = r0
			t0 = mem64[active + depth * 8]
			t0 = mem64[t0 + ManifestNode.module]
			t0 = mem64[t0 + ManifestMod.layer]
			t1 = mem64[dest + ManifestNode.module]
			t1 = mem64[t1 + ManifestMod.layer]
			if t0 <u t1 then
				addr.near @a0, s_err_edge
				invoke sys.out_cstr
				a0 = mem64[active + depth * 8]
				invoke _manifest_out_layer
				addr.near @a0, s_arrow
				invoke sys.out_cstr
				a0 = dest
				invoke _manifest_out_layer
				goto .error
			end
			t0 = mem64[dest + ManifestNode.color]
			if t0 == 2 then
				goto .next_edge
			elseif t0 == 0 then
				depth += 1
				goto .enter
			end
			addr.near @a0, s_err_cycle
			invoke sys.out_cstr
			count = mem64[dest + ManifestNode.depth]
			while count <=u depth do
				t0 = mem64[active + count * 8]
				t0 = mem64[t0 + ManifestNode.module]
				a0 = mem64[t0 + ManifestMod.log_path]
				invoke sys.out_cstr
				addr.near @a0, s_arrow
				invoke sys.out_cstr
				count += 1
			end
			t0 = mem64[dest + ManifestNode.module]
			a0 = mem64[t0 + ManifestMod.log_path]
			invoke sys.out_cstr
			.error:
			a0 = 10
			invoke sys.out_push_byte
			a0 = 2
			a1 = mem64[state + sapphire.ST_OUT_BUF]
			a2 = mem64[state + sapphire.ST_OUT_LEN]
			invoke sys.write_fd
			r0 = 1
			.done:
		end
		ret
	end

// run_std_manifest(arg0=cfg_flags) -> ret0=0(ok)/1(err)
align 4
run_std_manifest:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let s_flgs @ abi.s0, s_std @ abi.s1, s_idx @ abi.s2, s_cnt @ abi.s3, s_mod @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(list: u8[ManifestList.SIZE], nodes: ptr, mctx: u8[blake3.Blake3Ctx.SIZE], merkle: u8[32], ver3: u64[3], ver8: u8[8], toml_p: u64, toml_l: u64, str_pool: u64, cur_off: u64, kidx_p: u64, kidx_l: u64), align 16
			s_flgs = a0
			invoke toml.discover_std
			s_std = mem64[state + sapphire.ST_STD_DIR]
			if s_std == 0 then
				a0 = 2
				addr.near @a1, s_err_no_std
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end

			// Initialize ManifestList
			t0 = 0
			mem64[stack + frame.list + ManifestList.items] = t0
			mem64[stack + frame.list + ManifestList.count] = t0
			mem64[stack + frame.list + ManifestList.cap] = t0

			a0 = s_std
			addr.near @a1, s_std_prefix
			addr_stack @a2, frame.list
			invoke manifest_collect_dir
			if r0 == 0 then
				a0 = 2
				addr.near @a1, s_err_walk_std
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end

			s_cnt = mem64[stack + frame.list + ManifestList.count]
			a0 = mem64[stack + frame.list + ManifestList.items]
			a1 = s_cnt
			invoke manifest_sort

			a0 = s_cnt
			a0 <<= 5
			invoke sys.alloc
			mem64[stack + frame.nodes] = r0

			// Hash each module & stream stdlib_merkle
			addr_stack @a0, frame.mctx
			invoke blake3.init

			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1

				a0 = mem64[s_mod + ManifestMod.source]
				a1 = mem64[s_mod + ManifestMod.length]
				a2 = s_mod
				a2 += ManifestMod.blake3
				a3 = 32
				invoke blake3.hash

				a0 = mem64[s_mod + ManifestMod.source]
				a1 = mem64[s_mod + ManifestMod.length]
				addr_stack @a2, frame.ver3
				invoke extract_asm_module_version
				if r0 ~= 1 then
					if r0 == 0 then
						a0 = 2
						addr.near @a1, s_err_no_mver
						invoke sys.write_cstr
					else
						a0 = 2
						addr.near @a1, s_err_bad_mver
						invoke sys.write_cstr
					end
					a0 = 2
					a1 = mem64[s_mod + ManifestMod.log_path]
					invoke sys.write_cstr
					a0 = 2
					addr.near @a1, sapphire.msg_mat_nl
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				t0 = mem64[stack + frame.ver3]
				mem64[s_mod + ManifestMod.major] = t0
				t0 = mem64[stack + frame.ver3 + 8]
				mem64[s_mod + ManifestMod.minor] = t0
				t0 = mem64[stack + frame.ver3 + 16]
				mem64[s_mod + ManifestMod.patch] = t0

				a0 = mem64[s_mod + ManifestMod.source]
				a1 = mem64[s_mod + ManifestMod.length]
				a2 = mem64[s_mod + ManifestMod.log_path]
				a3 = s_idx
				a3 <<= 5
				t0 = mem64[stack + frame.nodes]
				a3 += t0
				mem64[a3 + ManifestNode.module] = s_mod
				t0 = 0
				mem64[a3 + ManifestNode.edges] = t0
				mem64[a3 + ManifestNode.color] = t0
				invoke _manifest_classify
				mem64[s_mod + ManifestMod.layer] = r0
				mem64[s_mod + ManifestMod.kind] = r1

				// Feed merkle: logical_path || 0x00 || major:u16 || minor:u16 || patch:u16 || pre:u16(0) || blake3[32]
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				a2 := r0
				a2 += 1
				a1 = mem64[s_mod + ManifestMod.log_path]
				addr_stack @a0, frame.mctx
				invoke blake3.update

				addr_stack @a1, frame.ver8
				t0 = mem64[s_mod + ManifestMod.major]
				mem16[a1] = t0
				t0 = mem64[s_mod + ManifestMod.minor]
				mem16[a1 + 2] = t0
				t0 = mem64[s_mod + ManifestMod.patch]
				mem16[a1 + 4] = t0
				t0 = 0
				mem16[a1 + 6] = t0
				addr_stack @a0, frame.mctx
				a2 = 8
				invoke blake3.update

				addr_stack @a0, frame.mctx
				a1 = s_mod
				a1 += ManifestMod.blake3
				a2 = 32
				invoke blake3.update

				s_idx += 1
			end

			addr_stack @a0, frame.mctx
			addr_stack @a1, frame.merkle
			a2 = 32
			invoke blake3.finish

			a0 = mem64[stack + frame.nodes]
			a1 = s_cnt
			invoke _manifest_validate
			if r0 ~= 0 then
				goto .rsm_ret
			end

			// Build deterministic manifest.toml in ST_OUT_BUF
			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			addr.near @a0, s_man_hdr_1
			invoke sys.out_cstr
			a0 = sapphire.STDLIB_VER_MAJOR
			invoke sys.out_dec
			a0 = '.'
			invoke sys.out_push_byte
			a0 = sapphire.STDLIB_VER_MINOR
			invoke sys.out_dec
			a0 = '.'
			invoke sys.out_push_byte
			a0 = sapphire.STDLIB_VER_PATCH
			invoke sys.out_dec
			addr.near @a0, s_man_hdr_2
			invoke sys.out_cstr
			addr_stack @a0, frame.merkle
			a1 = 32
			invoke sys.out_hex_bytes
			addr.near @a0, s_q_nl
			invoke sys.out_cstr

			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1

				addr.near @a0, s_man_mod_1
				invoke sys.out_cstr
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.out_cstr
				addr.near @a0, s_man_mod_2
				invoke sys.out_cstr
				a0 = mem64[s_mod + ManifestMod.major]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_mod + ManifestMod.minor]
				invoke sys.out_dec
				a0 = '.'
				invoke sys.out_push_byte
				a0 = mem64[s_mod + ManifestMod.patch]
				invoke sys.out_dec
				addr.near @a0, s_man_mod_layer
				invoke sys.out_cstr
				t0 = mem64[s_mod + ManifestMod.layer]
				if t0 == LAYER_L0 then
					addr.near @a0, s_layer_l0
				else
					if t0 == LAYER_L1 then
						addr.near @a0, s_layer_l1
					else
						addr.near @a0, s_layer_l2
					end
				end
				invoke sys.out_cstr
				addr.near @a0, s_man_mod_kind
				invoke sys.out_cstr
				t0 = mem64[s_mod + ManifestMod.kind]
				if t0 == KIND_DATA then
					addr.near @a0, s_kind_data
				elseif t0 == KIND_SILICON then
					addr.near @a0, s_kind_silicon
				else
					addr.near @a0, s_kind_code
				end
				invoke sys.out_cstr
				addr.near @a0, s_man_mod_3
				invoke sys.out_cstr
				a0 = s_mod
				a0 += ManifestMod.blake3
				a1 = 32
				invoke sys.out_hex_bytes
				addr.near @a0, s_q_nl
				invoke sys.out_cstr

				s_idx += 1
			end

			// Snapshot TOML buffer into arena
			a0 = mem64[state + sapphire.ST_OUT_BUF]
			a1 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.toml_l] = a1
			invoke sys.strndup
			mem64[stack + frame.toml_p] = r0

			// Default (neither --write nor --check): print manifest TOML to stdout
			t0 = s_flgs
			t0 &= cli.CFGF_WRITE | cli.CFGF_CHECK
			if t0 == 0 then
				a0 = 1
				a1 = mem64[stack + frame.toml_p]
				a2 = mem64[stack + frame.toml_l]
				invoke sys.write_fd
				r0 = 0
				goto .rsm_ret
			end

			// Build compact binary manifest.kidx in ST_OUT_BUF
			t0 = 0
			mem64[stack + frame.str_pool] = t0
			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				t0 = mem64[stack + frame.str_pool]
				t0 += r0
				t0 += 1
				mem64[stack + frame.str_pool] = t0
				s_idx += 1
			end

			t0 = 0
			mem64[state + sapphire.ST_OUT_LEN] = t0
			// KIDX 56-byte header
			addr.near @a0, s_kidx_magic
			a1 = 4
			invoke sys.out_bytes
			a0 = 1
			invoke sys.out_push_u32
			a0 = s_cnt
			invoke sys.out_push_u32
			a0 = mem64[stack + frame.str_pool]
			invoke sys.out_push_u32
			a0 = sapphire.STDLIB_VER_MAJOR
			invoke sys.out_push_u16
			a0 = sapphire.STDLIB_VER_MINOR
			invoke sys.out_push_u16
			a0 = sapphire.STDLIB_VER_PATCH
			invoke sys.out_push_u16
			a0 = 0
			invoke sys.out_push_u16
			addr_stack @a0, frame.merkle
			a1 = 32
			invoke sys.out_bytes

			// KIDX sorted 48-byte records
			t0 = 0
			mem64[stack + frame.cur_off] = t0
			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				mem64[stack + frame.ver3] = r0     // path_len

				a0 = mem64[stack + frame.cur_off]
				invoke sys.out_push_u32
				a0 = mem64[stack + frame.ver3]
				invoke sys.out_push_u32
				a0 = mem64[s_mod + ManifestMod.major]
				invoke sys.out_push_u16
				a0 = mem64[s_mod + ManifestMod.minor]
				invoke sys.out_push_u16
				a0 = mem64[s_mod + ManifestMod.patch]
				invoke sys.out_push_u16
				a0 = 0
				invoke sys.out_push_u16
				a0 = s_mod
				a0 += ManifestMod.blake3
				a1 = 32
				invoke sys.out_bytes

				t0 = mem64[stack + frame.cur_off]
				t1 = mem64[stack + frame.ver3]
				t0 += t1
				t0 += 1
				mem64[stack + frame.cur_off] = t0
				s_idx += 1
			end

			// KIDX NUL-terminated string pool
			s_idx = 0
			while s_idx <u s_cnt do
				t0 = ManifestMod.SIZE
				t1 = s_idx
				t1 *= t0
				s_mod = mem64[stack + frame.list + ManifestList.items]
				s_mod += t1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.strlen
				a1 := r0
				a1 += 1
				a0 = mem64[s_mod + ManifestMod.log_path]
				invoke sys.out_bytes
				s_idx += 1
			end

			t0 = mem64[state + sapphire.ST_OUT_BUF]
			mem64[stack + frame.kidx_p] = t0
			t0 = mem64[state + sapphire.ST_OUT_LEN]
			mem64[stack + frame.kidx_l] = t0

			// Dispatch --write vs --check
			t0 = s_flgs
			t0 &= cli.CFGF_WRITE
			if t0 ~= 0 then
				a0 = s_std
				addr.near @a1, s_manifest_toml_rel
				invoke sys.path_join
				a0 := r0
				a1 = mem64[stack + frame.toml_p]
				a2 = mem64[stack + frame.toml_l]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, sapphire.msg_write_err
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				a0 = s_std
				addr.near @a1, s_manifest_kidx_rel
				invoke sys.path_join
				a0 := r0
				a1 = mem64[stack + frame.kidx_p]
				a2 = mem64[stack + frame.kidx_l]
				invoke sys.write_file
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, sapphire.msg_write_err
					invoke sys.write_cstr
					r0 = 1
					goto .rsm_ret
				end
				a0 = s_std
				addr_stack @a1, frame.merkle
				invoke api.write_std_api_index
				if r0 ~= 0 then
					a0 = 2
					addr.near @a1, sapphire.msg_write_err
					invoke sys.write_cstr
					r0 = 1
				end
				goto .rsm_ret
			end

			// --check: verify exact byte-match against std/manifest.toml and std/manifest.kidx
			a0 = s_std
			addr.near @a1, s_manifest_toml_rel
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, s_err_man_miss
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end
			s_mod = r0
			mem64[stack + frame.ver3] = r1
			a0 = s_mod
			a1 := r1
			a2 = mem64[stack + frame.toml_p]
			a3 = mem64[stack + frame.toml_l]
			invoke bytes_eq
			if r0 == 0 then
				a0 = s_mod
				a1 = mem64[stack + frame.ver3]
				a2 = mem64[stack + frame.list + ManifestList.items]
				a3 = s_cnt
				invoke manifest_check_diff
				r0 = 1
				goto .rsm_ret
			end

			a0 = s_std
			addr.near @a1, s_manifest_kidx_rel
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, s_err_kidx_diff
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end
			a0 := r0
			a1 := r1
			a2 = mem64[stack + frame.kidx_p]
			a3 = mem64[stack + frame.kidx_l]
			invoke bytes_eq
			if r0 == 0 then
				a0 = 2
				addr.near @a1, s_err_kidx_diff
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end
			a0 = s_std
			addr_stack @a1, frame.merkle
			invoke api.build_std_api_index
			if r0 ~= 0 then
				goto .api_diff
			end
			a0 = s_std
			addr.near @a1, api.api_s_api_kidx
			invoke sys.path_join
			a0 := r0
			invoke sys.read_file
			if r0 == 0 then
				goto .api_diff
			end
			a0 := r0
			a1 := r1
			a2 = mem64[state + sapphire.ST_OUT_BUF]
			a3 = mem64[state + sapphire.ST_OUT_LEN]
			invoke bytes_eq
			if r0 == 0 then
				.api_diff:
				a0 = 2
				addr.near @a1, s_err_api_diff
				invoke sys.write_cstr
				r0 = 1
				goto .rsm_ret
			end
			r0 = 0
			.rsm_ret:
		end
		ret
	end

s_manifest_toml_rel: byte "manifest.toml", 0
s_manifest_kidx_rel: byte "manifest.kidx", 0
s_std_prefix:        byte "std", 0
s_kw_mod_ver:        byte "module_version", 0
s_kidx_magic:        byte "KIDX"
s_unknown:           byte "unknown", 0
s_q_nl:              byte "\"\n", 0
s_key_std_ver:       byte "stdlib_version", 0
s_key_std_merkle:    byte "stdlib_merkle", 0
s_key_path:          byte "path", 0
s_key_version:       byte "version", 0
s_key_blake3:        byte "blake3", 0
s_ver_toml_1:        byte "sapphire_version = \"", 0
s_ver_toml_2:        byte "\"\ncommit = \"dev\"\nbinary_blake3 = \"", 0
s_ver_toml_3:        byte "\"\ntargets = [\"x86\", \"aarch64\"", 0
s_ver_toml_sv:       byte "stdlib_version = \"", 0
s_ver_toml_sm:       byte "stdlib_merkle = \"", 0
s_ver_json_1:        byte "{\"sapphire_version\":\"", 0
s_ver_json_2:        byte "\",\"commit\":\"dev\",\"binary_blake3\":\"", 0
s_ver_json_3:        byte "\",\"targets\":[\"x86\",\"aarch64\"", 0
s_ver_json_sv:       byte ",\"stdlib_version\":", 0
s_ver_json_sm:       byte ",\"stdlib_merkle\":", 0
s_ver_json_end:      byte "}\n", 0
s_ver_hum_1:         byte "sapphire ", 0
s_ver_hum_2:         byte " (dev)\nbinary_blake3: ", 0
s_ver_hum_3:         byte "\ntargets: x86, aarch64", 0
s_ver_hum_std:       byte "stdlib: ", 0
s_ver_hum_merk:      byte " (merkle ", 0
s_man_hdr_1:         byte "# Generated by `sapphire std-manifest --write` — do not edit by hand.\nstdlib_version = \"", 0
s_man_hdr_2:         byte "\"\nstdlib_merkle = \"", 0
s_man_mod_1:         byte "\n[[module]]\npath = \"", 0
s_man_mod_2:         byte "\"\nversion = \"", 0
s_man_mod_layer:     byte "\"\nlayer = \"", 0
s_man_mod_kind: byte "\"\nkind = \"", 0
s_kind_data: byte "data", 0
s_kind_silicon: byte "silicon", 0
s_kind_code: byte "code", 0
s_err_edge: byte "error: forbidden layer edge: ", 0
s_err_cycle: byte "error: import cycle: ", 0
s_arrow: byte " -> ", 0
s_layer_open: byte " (L", 0
s_man_mod_3:         byte "\"\nblake3 = \"", 0
s_layer_l0:          byte "L0", 0
s_layer_l1:          byte "L1", 0
s_layer_l2:          byte "L2", 0
s_kw_region:         byte "region", 0
s_kw_shader:         byte "shader", 0
s_err_api_diff: byte "error: std/api.kidx is out of date (run 'sapphire std-manifest --write')\n", 0
s_kw_pub: byte "pub", 0
s_asm_extension: byte ".asm", 0
s_hydro_extension: byte ".hydro", 0
s_kw_import:         byte "import", 0
s_l2_kw_systrap:     byte "sys_trap", 0
s_l2_kw_dllimp:      byte "dll_import", 0
s_l2_kw_syscall:     byte "syscall", 0
s_l2_kw_svchash:     byte "svc #", 0
s_kw_include: byte "include", 0
s_std_root: byte "std/", 0
s_pfx_std_abi: byte "std/abi/", 0
s_silicon_paths:
	byte "std/atomic", 0
	byte "std/arch/cpu", 0
	byte "std/ffi", 0
	byte 0
s_data_paths:
	byte "std/gpu/types", 0
	byte "std/elf64_dyn", 0
	byte "std/elf64_exe", 0
	byte "std/macho64_exe", 0
	byte "std/pe64_exe", 0
	byte 0
s_pfx_std_os:        byte "std/os/", 0
s_path_std_xkb:
	byte "std/os/xkb", 0
	byte 0
s_reg_opt_tbl:
	byte "linux", 0
	byte "vm", 0
	byte "start_main", 0
	byte 0
s_driver_prefix: byte "std/bifrost/drivers/", 0
s_bifrost_runtimes:
	byte "std/bifrost/auto", 0
	byte "std/bifrost/static", 0
	byte "std/bifrost/window_present", 0
	byte 0
s_l2_path_pfx_tbl:
	byte "std/bifrost/drivers/", 0
	byte "std/bifrost/ergo", 0
	byte "std/gpu/backend", 0
	byte "std/gpu/drm/", 0
	byte "std/gpu/dxg/", 0
	byte "std/gpu/apple/metal_", 0
	byte 0
// Classify integration modules independently of their OS imports. Otherwise
// adding an illegal edge to freestanding code would silently promote it.
s_l2_path_eq_tbl:
	byte "std/alloc/arena_vm", 0
	byte "std/alloc/buffer_vm", 0
	byte "std/alloc/jit_slab", 0
	byte "std/alloc/slab", 0
	byte "std/ds/bytebuf", 0
	byte "std/net/ca_bundle", 0
	byte "std/net/client", 0
	byte "std/net/tls", 0
	byte "std/net/udp", 0
	byte "std/storage/atomic_file", 0
	byte "std/storage/atomic_publish", 0
	byte "std/gpu/d3d12/win32", 0
	byte "std/gpu/vk/win32", 0
	byte "std/bifrost/static", 0
	byte "std/bifrost/scene", 0
	byte "std/bifrost/ui2d", 0
	byte "std/bifrost/glyph_batch", 0
	byte "std/io", 0
	byte "std/host_exe", 0
	byte "std/gpu/swapchain", 0
	byte "std/tui/term_linux", 0
	byte "std/tui/session", 0
	byte "std/tui/session_sys", 0
	byte "std/net/https", 0
	byte "std/storage/wal", 0
	byte "std/storage/kkv", 0
	byte "std/crypto/random", 0
	byte "std/crypto/random_linux", 0
	byte "std/crypto/random_darwin", 0
	byte "std/crypto/random_win32", 0
	byte "std/bifrost/auto", 0
	byte "std/bifrost/window_present", 0
	byte "std/gpu/rhi/facade", 0
	byte "std/gpu/rhi/backend_d3d12", 0
	byte "std/gpu/rhi/backend_metal", 0
	byte "std/gpu/rhi/backend_ruby", 0
	byte "std/gpu/rhi/backend_vk13", 0
	byte "std/gpu/vk/linux", 0
	byte 0
s_err_no_std:        byte "error: cannot locate std/ directory (pass -S <dir>)\n", 0
s_err_walk_std:      byte "error: failed to read std/ directory\n", 0
s_err_no_mver:       byte "error: missing 'module_version' in ", 0
s_err_bad_mver:      byte "error: invalid or duplicate 'module_version' in ", 0
s_err_man_miss:      byte "error: std/manifest.toml is missing (run 'sapphire std-manifest --write')\n", 0
s_err_man_added:     byte "error: std-manifest mismatch: added ", 0
s_err_man_removed:   byte "error: std-manifest mismatch: removed ", 0
s_err_man_mod:       byte "error: std-manifest mismatch: modified ", 0
s_err_man_hdr:       byte "error: std-manifest mismatch: std/manifest.toml differs from computed manifest\n", 0
s_err_kidx_diff:     byte "error: std/manifest.kidx is out of date (run 'sapphire std-manifest --write')\n", 0
