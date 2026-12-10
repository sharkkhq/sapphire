// src/gex_sign_cli.asm — Decoupled `kyogre sign` and `kyogre verify` Host CLI Module (Issue #94)
// Privilege separation: ONLY invoked by VERB_SIGN and VERB_VERIFY; zero key access in build/update.
// References only gex_abi.*, sgex.*, gex_sign.*, and sys.* (plus pinned `state` from spine.asm).

// ============================================================================
// Contracts
// ============================================================================

contract parse_key32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _scrub_bytes
	inputs    abi.arg0, abi.arg1
	clobbers  abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _parse_trust_tier
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
	stack_max 48
	stack_net 0
end

contract _print_verify_err
	inputs    abi.arg0, abi.arg1, abi.arg2
	clobbers  abi.volatile_gp, flags
	stack_max 4096
	stack_net 0
end

contract run_sign
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

contract run_verify
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

// ============================================================================
// Implementations
// ============================================================================

align 4
// parse_key32(arg0=buf, arg1=len, arg2=out32) -> ret0=1 (ok) / 0 (invalid)
// Accepts raw 32-byte key (checked before whitespace trimming) OR 64-char hex + optional trailing whitespace.
parse_key32:
	do
		let buf @ abi.arg0, len @ abi.arg1, out @ abi.arg2, idx @ abi.arg3, hi @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0

		if buf == 0 then
			res = 0
			ret
		end
		if out == 0 then
			res = 0
			ret
		end

		// Exact 32-byte raw binary key (must be checked before trimming trailing whitespace)
		if len == 32 then
			idx = 0
			while idx <u 32 do
				t0 = mem8[buf + idx]
				mem8[out + idx] = t0
				idx += 1
			end
			res = 1
			ret
		end

		// Trim trailing ASCII whitespace (\t, \n, \r, ' ') for hex-encoded key files
		while len ~= 0 do
			t0 = len
			t0 -= 1
			t1 = mem8[buf + t0]
			match t1
				when 9, 10, 13, 32 then
					len = t0
				else
					break
			end
		end

		if len ~= 64 then
			res = 0
			ret
		end

		// Decode 64 ASCII hex characters into 32 bytes
		idx = 0
		while idx <u 64 do
			t0 = mem8[buf + idx]
			if t0 >=u '0' then
				if t0 <=u '9' then
					t0 -= '0'
					goto .pk_nib_ok
				end
			end
			if t0 >=u 'a' then
				if t0 <=u 'f' then
					t0 -= 'a'
					t0 += 10
					goto .pk_nib_ok
				end
			end
			if t0 >=u 'A' then
				if t0 <=u 'F' then
					t0 -= 'A'
					t0 += 10
					goto .pk_nib_ok
				end
			end
			// Invalid hex character: scrub partial output and reject
			t0 = 0
			idx = 0
			while idx <u 32 do
				mem8[out + idx] = t0
				idx += 1
			end
			res = 0
			ret
			.pk_nib_ok:
			t1 = idx
			t1 &= 1
			if t1 == 0 then
				hi = t0
				hi <<= 4
			else
				hi |= t0
				t1 = idx
				t1 >>= 1
				mem8[out + t1] = hi
			end
			idx += 1
		end
		res = 1
		ret
	end

align 4
// _scrub_bytes(arg0=ptr, arg1=len) — zeroes sensitive key buffers in place
_scrub_bytes:
	do
		let ptr @ abi.arg0, len @ abi.arg1, idx @ abi.arg2, zero @ abi.t0
		if ptr ~= 0 then
			zero = 0
			idx = 0
			while idx <u len do
				mem8[ptr + idx] = zero
				idx += 1
			end
		end
		ret
	end

align 4
// _parse_trust_tier(arg0=trust_str, arg1=allow_empty) -> ret0=0|SIG0_TRUST_VENDOR|SIG0_TRUST_LOCAL_REBUILD|-1
_parse_trust_tier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let s_str @ abi.s0

		if a0 == 0 then
			if a1 ~= 0 then
				r0 = 0
			else
				r0 = -1
			end
			ret
		end
		t0 = mem8[a0]
		if t0 == 0 then
			if a1 ~= 0 then
				r0 = 0
			else
				r0 = -1
			end
			ret
		end

		frame save abi.lr, abi.s0, align 16
			s_str = a0
			addr.near @a1, s_trust_vendor
			invoke sys.streq
			if r0 ~= 0 then
				r0 = gex_abi.SIG0_TRUST_VENDOR
				goto .ptt_done
			end
			a0 = s_str
			addr.near @a1, s_trust_local
			invoke sys.streq
			if r0 ~= 0 then
				r0 = gex_abi.SIG0_TRUST_LOCAL_REBUILD
				goto .ptt_done
			end
			r0 = -1
			.ptt_done:
		end
		ret
	end

align 4
// _print_verify_err(arg0=in_buf, arg1=in_len, arg2=req_trust) — classifies SIG0 verification failure to stderr
_print_verify_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_len @ abi.s1, s_req @ abi.s2, s_sig @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(info: sgex.GexInfo, digest: u8[32]), align 16
			s_buf = a0
			s_len = a1
			s_req = a2

			// 1. Check structural GEX1 validity first
			a0 = s_buf
			a1 = s_len
			a2 = 0
			addr_stack @a3, frame.info
			invoke sgex.validate
			if r0 ~= 0 then
				movi @t0, gex_abi.GEX_ERR_UNSUPPORTED
				if r0 == t0 then
					addr.near @a1, msg_v_unsup_gex
				else
					addr.near @a1, msg_v_bad_gex
				end
				a0 = 2
				invoke sys.write_cstr
				goto .pve_done
			end

			// 2. Check SIG0 presence and exact size
			addr_stack @a0, frame.info
			t0:32 = mem32[a0 + sgex.GexInfo.sig0_off]
			if t0:32 == 0 then
				a0 = 2
				addr.near @a1, msg_v_no_sig0
				invoke sys.write_cstr
				goto .pve_done
			end
			t1:32 = mem32[a0 + sgex.GexInfo.sig0_size]
			if t1:32 ~= gex_abi.Sig0Payload.SIZE then
				a0 = 2
				addr.near @a1, msg_v_bad_sig0
				invoke sys.write_cstr
				goto .pve_done
			end

			s_sig = s_buf
			s_sig += t0

			// 3. Check SIG0 version, algorithm, padding, and trust tier
			t0 = mem16[s_sig + gex_abi.Sig0Payload.version]
			if t0 ~= gex_abi.SIG0_VERSION then
				a0 = 2
				addr.near @a1, msg_v_unsup_sig0
				invoke sys.write_cstr
				goto .pve_done
			end
			t0 = mem16[s_sig + gex_abi.Sig0Payload.alg_id]
			if t0 ~= gex_abi.SIG0_ALG_BLAKE3_ED25519 then
				a0 = 2
				addr.near @a1, msg_v_unsup_sig0
				invoke sys.write_cstr
				goto .pve_done
			end
			t0 = mem16[s_sig + gex_abi.Sig0Payload._pad]
			if t0 ~= 0 then
				a0 = 2
				addr.near @a1, msg_v_bad_sig0
				invoke sys.write_cstr
				goto .pve_done
			end
			t0 = mem16[s_sig + gex_abi.Sig0Payload.trust_tier]
			if t0 ~= gex_abi.SIG0_TRUST_VENDOR then
				if t0 ~= gex_abi.SIG0_TRUST_LOCAL_REBUILD then
					a0 = 2
					addr.near @a1, msg_v_bad_sig0
					invoke sys.write_cstr
					goto .pve_done
				end
			end
			if s_req ~= 0 then
				if t0 ~= s_req then
					a0 = 2
					addr.near @a1, msg_v_tier_mismatch
					invoke sys.write_cstr
					goto .pve_done
				end
			end

			// 4. Compare canonical content digest to distinguish tampered image vs key/signature failure
			a0 = s_buf
			a1 = s_len
			addr_stack @a2, frame.digest
			invoke sgex.compute_sig0_digest
			if r0 ~= 0 then
				a0 = 2
				addr.near @a1, msg_v_bad_gex
				invoke sys.write_cstr
				goto .pve_done
			end
			addr_stack @a0, frame.digest
			a1 = s_sig
			a1 += gex_abi.Sig0Payload.content_digest
			a2 = 0
			a3 = 0
			while a3 <u 32 do
				t0 = mem8[a0 + a3]
				t1 = mem8[a1 + a3]
				t0 ^= t1
				a2 |= t0
				a3 += 1
			end
			if a2 ~= 0 then
				a0 = 2
				addr.near @a1, msg_v_digest_mismatch
				invoke sys.write_cstr
				goto .pve_done
			end

			a0 = 2
			addr.near @a1, msg_v_key_or_sig
			invoke sys.write_cstr
			.pve_done:
		end
		ret
	end

align 4
// run_sign(arg0=in_path, arg1=out_path, arg2=key_path, arg3=trust_str) -> ret0=0 (ok) / 1 (err)
run_sign:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_in @ abi.s0, s_out @ abi.s1, s_key @ abi.s2, s_tier @ abi.s3, s_buf @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seed32: u8[32], trust_p: u64, key_buf: u64, key_len: u64, in_len: u64, out_buf: u64, out_sz: u64, out_len: u64, rc: u64), align 16
			s_in = a0
			s_out = a1
			s_key = a2
			mem64[stack + frame.trust_p] = a3
			t0 = 1
			mem64[stack + frame.rc] = t0

			// 1. Validate all required arguments are non-null and non-empty
			if s_in == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_in
				invoke sys.write_cstr
				goto .rs_done
			end
			t0 = mem8[s_in]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_in
				invoke sys.write_cstr
				goto .rs_done
			end
			if s_out == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_out
				invoke sys.write_cstr
				goto .rs_done
			end
			t0 = mem8[s_out]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_out
				invoke sys.write_cstr
				goto .rs_done
			end
			if s_key == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_key
				invoke sys.write_cstr
				goto .rs_done
			end
			t0 = mem8[s_key]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_key
				invoke sys.write_cstr
				goto .rs_done
			end
			t0 = mem64[stack + frame.trust_p]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_trust
				invoke sys.write_cstr
				goto .rs_done
			end
			t0 = mem8[t0]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_no_trust
				invoke sys.write_cstr
				goto .rs_done
			end

			// 2. Parse trust tier ("vendor" | "local")
			a0 = mem64[stack + frame.trust_p]
			a1 = 0
			invoke _parse_trust_tier
			if r0 <s 0 then
				a0 = 2
				addr.near @a1, msg_s_bad_trust
				invoke sys.write_cstr
				goto .rs_done
			end
			s_tier = r0

			// 3. Read Ed25519 signing seed (raw 32B or 64-char hex), then scrub raw file buffer
			a0 = s_key
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_read_key
				invoke sys.write_cstr
				goto .rs_done
			end
			mem64[stack + frame.key_buf] = r0
			mem64[stack + frame.key_len] = r1
			a0 := r0
			a1 := r1
			addr_stack @a2, frame.seed32
			invoke parse_key32
			s_buf = r0
			a0 = mem64[stack + frame.key_buf]
			a1 = mem64[stack + frame.key_len]
			invoke _scrub_bytes
			if s_buf == 0 then
				a0 = 2
				addr.near @a1, msg_s_bad_key
				invoke sys.write_cstr
				goto .rs_done
			end

			// 4. Read input GEX1 binary
			a0 = s_in
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_s_read_in
				invoke sys.write_cstr
				goto .rs_done
			end
			s_buf = r0
			mem64[stack + frame.in_len] = r1

			// 5. Compute exact signed output size (also validates GEX1 W^X/CRC/format)
			a0 = s_buf
			a1 = mem64[stack + frame.in_len]
			invoke gex_sign.sign_size
			if r1 ~= 0 then
				movi @t0, gex_abi.GEX_ERR_UNSUPPORTED
				if r1 == t0 then
					addr.near @a1, msg_s_unsup_gex
				else
					addr.near @a1, msg_s_bad_gex
				end
				a0 = 2
				invoke sys.write_cstr
				goto .rs_done
			end
			mem64[stack + frame.out_sz] = r0

			// 6. Allocate exact signed output buffer and emit SIG0
			a0 := r0
			invoke sys.alloc
			mem64[stack + frame.out_buf] = r0

			a2 = mem64[stack + frame.out_buf]
			a0 = s_buf
			a1 = mem64[stack + frame.in_len]
			a3 = mem64[stack + frame.out_sz]
			addr_stack @a4, frame.seed32
			a5 = s_tier
			invoke gex_sign.sign
			if r1 ~= 0 then
				a0 = 2
				addr.near @a1, msg_s_sign_fail
				invoke sys.write_cstr
				goto .rs_done
			end
			mem64[stack + frame.out_len] = r0

			// 7. Scrub seed32 immediately after signing
			addr_stack @a0, frame.seed32
			a1 = 32
			invoke _scrub_bytes

			// 8. Write signed GEX1 image to output path
			a0 = s_out
			a1 = mem64[stack + frame.out_buf]
			a2 = mem64[stack + frame.out_len]
			invoke sys.write_file
			if r0 ~= 0 then
				a0 = 2
				addr.near @a1, msg_s_write_out
				invoke sys.write_cstr
				goto .rs_done
			end

			// 9. Print concise confirmation to stdout
			a0 = 1
			addr.near @a1, msg_s_ok_1
			invoke sys.write_cstr
			a0 = 1
			a1 = s_out
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, msg_ok_trust
			invoke sys.write_cstr
			a0 = 1
			if s_tier == gex_abi.SIG0_TRUST_VENDOR then
				addr.near @a1, s_trust_vendor
			else
				addr.near @a1, s_trust_local
			end
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, msg_s_ok_2
			invoke sys.write_cstr
			a0 = 1
			a1 = mem64[stack + frame.out_len]
			invoke sys.write_dec
			a0 = 1
			addr.near @a1, msg_s_ok_3
			invoke sys.write_cstr

			t0 = 0
			mem64[stack + frame.rc] = t0

			.rs_done:
			// Always scrub stack seed32 on every exit path
			addr_stack @a0, frame.seed32
			a1 = 32
			invoke _scrub_bytes
			r0 = mem64[stack + frame.rc]
		end
		ret
	end

align 4
// run_verify(arg0=in_path, arg1=pubkey_path, arg2=req_trust_str) -> ret0=0 (ok) / 1 (err)
run_verify:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_in @ abi.s0, s_pub @ abi.s1, s_req @ abi.s2, s_buf @ abi.s3, s_len @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pub32: u8[32], req_str: u64, tier: u64, rc: u64), align 16
			s_in = a0
			s_pub = a1
			mem64[stack + frame.req_str] = a2
			t0 = 1
			mem64[stack + frame.rc] = t0

			// 1. Validate required paths
			if s_in == 0 then
				a0 = 2
				addr.near @a1, msg_v_no_in
				invoke sys.write_cstr
				goto .rv_done
			end
			t0 = mem8[s_in]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_v_no_in
				invoke sys.write_cstr
				goto .rv_done
			end
			if s_pub == 0 then
				a0 = 2
				addr.near @a1, msg_v_no_pub
				invoke sys.write_cstr
				goto .rv_done
			end
			t0 = mem8[s_pub]
			if t0 == 0 then
				a0 = 2
				addr.near @a1, msg_v_no_pub
				invoke sys.write_cstr
				goto .rv_done
			end

			// 2. Parse optional --require-trust (NULL/empty -> 0 = accept either tier)
			a0 = mem64[stack + frame.req_str]
			a1 = 1
			invoke _parse_trust_tier
			if r0 <s 0 then
				a0 = 2
				addr.near @a1, msg_v_bad_trust
				invoke sys.write_cstr
				goto .rv_done
			end
			s_req = r0

			// 3. Read Ed25519 public key (raw 32B or 64-char hex)
			a0 = s_pub
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_v_read_pub
				invoke sys.write_cstr
				goto .rv_done
			end
			a0 := r0
			a1 := r1
			addr_stack @a2, frame.pub32
			invoke parse_key32
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_v_bad_pub
				invoke sys.write_cstr
				goto .rv_done
			end

			// 4. Read input GEX1 image
			a0 = s_in
			invoke sys.read_file
			if r0 == 0 then
				a0 = 2
				addr.near @a1, msg_v_read_in
				invoke sys.write_cstr
				goto .rv_done
			end
			s_buf = r0
			s_len = r1

			// 5. Verify SIG0 signature & trust policy (fail-closed)
			a0 = s_buf
			a1 = s_len
			addr_stack @a2, frame.pub32
			a3 = s_req
			invoke sgex.verify_sig0
			if r0 ~= 0 then
				a0 = s_buf
				a1 = s_len
				a2 = s_req
				invoke _print_verify_err
				goto .rv_done
			end
			mem64[stack + frame.tier] = r1

			// 6. Print concise verification confirmation to stdout
			a0 = 1
			addr.near @a1, msg_v_ok_1
			invoke sys.write_cstr
			a0 = 1
			a1 = s_in
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, msg_ok_trust
			invoke sys.write_cstr
			a0 = 1
			t0 = mem64[stack + frame.tier]
			if t0 == gex_abi.SIG0_TRUST_VENDOR then
				addr.near @a1, s_trust_vendor
			else
				addr.near @a1, s_trust_local
			end
			invoke sys.write_cstr
			a0 = 1
			addr.near @a1, msg_v_ok_2
			invoke sys.write_cstr

			t0 = 0
			mem64[stack + frame.rc] = t0

			.rv_done:
			r0 = mem64[stack + frame.rc]
		end
		ret
	end

// ============================================================================
// String Constants
// ============================================================================

s_trust_vendor:        byte "vendor", 0
s_trust_local:         byte "local", 0

msg_ok_trust:          byte " (trust=", 0
msg_s_ok_1:            byte "signed ", 0
msg_s_ok_2:            byte ", ", 0
msg_s_ok_3:            byte " bytes)\n", 0
msg_v_ok_1:            byte "verified ", 0
msg_v_ok_2:            byte ")\n", 0

msg_s_no_in:           byte "error: sign requires an input GEX1 file\n", 0
msg_s_no_out:          byte "error: sign requires an output file path (-o)\n", 0
msg_s_no_key:          byte "error: sign requires an Ed25519 key file (--key)\n", 0
msg_s_no_trust:        byte "error: sign requires a trust tier (--trust vendor|local)\n", 0
msg_s_bad_trust:       byte "error: invalid trust tier (expected 'vendor' or 'local')\n", 0
msg_s_read_key:        byte "error: cannot read signing key file\n", 0
msg_s_bad_key:         byte "error: invalid Ed25519 key (expected 32 raw bytes or 64 hex characters)\n", 0
msg_s_read_in:         byte "error: cannot read input GEX1 file\n", 0
msg_s_bad_gex:         byte "error: input GEX1 image failed validation (W^X, header CRC32C, or format error)\n", 0
msg_s_unsup_gex:       byte "error: input GEX1 image uses unsupported architecture, ABI version, or required extension\n", 0
msg_s_sign_fail:       byte "error: failed to sign GEX1 image\n", 0
msg_s_write_out:       byte "error: cannot write signed GEX1 output file\n", 0

msg_v_no_in:           byte "error: verify requires an input GEX1 file\n", 0
msg_v_no_pub:          byte "error: verify requires an Ed25519 public key file (--pubkey)\n", 0
msg_v_bad_trust:       byte "error: invalid required trust tier (expected 'vendor' or 'local')\n", 0
msg_v_read_pub:        byte "error: cannot read public key file\n", 0
msg_v_bad_pub:         byte "error: invalid Ed25519 public key (expected 32 raw bytes or 64 hex characters)\n", 0
msg_v_read_in:         byte "error: cannot read input GEX1 file\n", 0
msg_v_bad_gex:         byte "error: verification failed: invalid GEX1 image\n", 0
msg_v_unsup_gex:       byte "error: verification failed: unsupported GEX1 architecture, ABI version, or required extension\n", 0
msg_v_no_sig0:         byte "error: verification failed: missing SIG0 signature\n", 0
msg_v_bad_sig0:        byte "error: verification failed: malformed SIG0 payload\n", 0
msg_v_unsup_sig0:      byte "error: verification failed: unsupported SIG0 version or algorithm\n", 0
msg_v_tier_mismatch:   byte "error: verification failed: trust tier mismatch\n", 0
msg_v_digest_mismatch: byte "error: verification failed: content digest mismatch (image modified)\n", 0
msg_v_key_or_sig:      byte "error: verification failed: key mismatch or invalid Ed25519 signature\n", 0

align 4
