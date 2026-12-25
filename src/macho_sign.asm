// src/macho_sign.asm — Pure-Sapphire Portable Mach-O 64-bit Ad-Hoc SHA-256 Signer
// Appends a deterministic, XNU/AMFI-valid LC_CODE_SIGNATURE (CS_SuperBlob +
// CS_CodeDirectory v0x20400, flags=CS_ADHOC|CS_LINKER_SIGNED, 4 KiB SHA-256 page hashes)
// directly to `state.ST_OUT_BUF` during `sapphire build --sign-macho`.
// Works identically on Linux (sysv_x64, aapcs64) and macOS (darwin_a64) with zero `/usr/bin/codesign`.
// Uses `debug_info.sha256_compute` directly for FIPS 180-4 SHA-256 page digests.

MS_MH_MAGIC_64      = 0xfeedfacf
MS_MH_EXECUTE       = 2
MS_CPU_TYPE_ARM64   = 0x0100000c
MS_LC_SEGMENT_64    = 0x19
MS_LC_CODE_SIG      = 0x1d
MS_LC_MAIN          = 0x80000028
MS_CS_MAGIC_SUPER   = 0xfade0cc0
MS_CS_MAGIC_CODEDIR = 0xfade0c02
MS_CS_CD_VERSION    = 0x00020400
MS_CS_FLAGS_ADHOC   = 0x00020002        // CS_ADHOC | CS_LINKER_SIGNED
MS_CS_CD_HDR_SIZE   = 88                // 0x58 bytes for CodeDirectory v0x20400

// ============================================================================
// Contracts
// ============================================================================

contract _put_be32
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _put_be64
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract sign_out_buf
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

// ============================================================================
// Implementations
// ============================================================================

align 4
// _put_be32(arg0=dst, arg1=val32)
_put_be32:
	do
		let dst @ abi.arg0, val @ abi.arg1, t0 @ abi.t0
		t0 = val
		t0 >>= 24
		mem8[dst + 0] = t0
		t0 = val
		t0 >>= 16
		mem8[dst + 1] = t0
		t0 = val
		t0 >>= 8
		mem8[dst + 2] = t0
		mem8[dst + 3] = val
		ret
	end

align 4
// _put_be64(arg0=dst, arg1=val64)
_put_be64:
	do
		let dst @ abi.arg0, val @ abi.arg1, t0 @ abi.t0
		t0 = val
		t0 >>= 56
		mem8[dst + 0] = t0
		t0 = val
		t0 >>= 48
		mem8[dst + 1] = t0
		t0 = val
		t0 >>= 40
		mem8[dst + 2] = t0
		t0 = val
		t0 >>= 32
		mem8[dst + 3] = t0
		t0 = val
		t0 >>= 24
		mem8[dst + 4] = t0
		t0 = val
		t0 >>= 16
		mem8[dst + 5] = t0
		t0 = val
		t0 >>= 8
		mem8[dst + 6] = t0
		mem8[dst + 7] = val
		ret
	end

align 4
if_const cli_defined(SAP_WINDOWS_X64)
	ALT_SEPARATOR = 92
elseif_abi win64_a64
	ALT_SEPARATOR = 92
else
	ALT_SEPARATOR = '/'
end
// sign_out_buf(arg0=out_path_or_0) -> ret0=1 (ok) / 0 (invalid Mach-O or missing __TEXT/__LINKEDIT/headerpad)
sign_out_buf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let buf @ abi.s0, ulen @ abi.s1, cur @ abi.s2, idx @ abi.s3, cd @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ident: u64, ident_len: u64, vm_align: u64, ncmds: u64, szcmds: u64, found_text: u64, text_foff: u64, text_fsz: u64, le_off: u64, le_foff: u64, le_fsz: u64, min_off: u64, sig_off: u64, sig_sz: u64, nslots: u64, hash_off: u64, cd_len: u64, sb_len: u64, total_len: u64), align 16
			// Derive basename identifier from out_path (fallback: "sapphire")
			cur = a0
			if cur ~= 0 then
				idx = cur
				t0:32 = mem8[cur]
				while t0:32 ~= 0 do
					if t0:32 == ALT_SEPARATOR then
						t0:32 = '/'
					end
					if t0:32 == '/' then
						idx = cur
						idx += 1
					end
					cur += 1
					t0:32 = mem8[cur]
				end
				t0:32 = mem8[idx]
				if t0:32 == 0 then
					addr.near @idx, s_def_ident
				end
			else
				addr.near @idx, s_def_ident
			end
			mem64[stack + frame.ident] = idx
			a0 = idx
			invoke sys.strlen
			r0 += 1
			mem64[stack + frame.ident_len] = r0

			// 1. Validate MH_MAGIC_64 & header geometry
			buf = mem64[state + sapphire.ST_OUT_BUF]
			ulen = mem64[state + sapphire.ST_OUT_LEN]
			if ulen <u 64 then
				r0 = 0
				goto .ms_ret
			end
			t0:32 = mem32[buf]
			movi @t1:32, MS_MH_MAGIC_64
			if t0:32 ~= t1:32 then
				r0 = 0
				goto .ms_ret
			end
			// Require MH_EXECUTE (filetype == 2)
			t0:32 = mem32[buf + 12]
			if t0:32 ~= MS_MH_EXECUTE then
				r0 = 0
				goto .ms_ret
			end

			t0:32 = mem32[buf + 4]
			movi @t1:32, MS_CPU_TYPE_ARM64
			if t0:32 == t1:32 then
				t0 = 0x4000
			else
				t0 = 0x1000
			end
			mem64[stack + frame.vm_align] = t0

			t0:32 = mem32[buf + 16]
			mem64[stack + frame.ncmds] = t0
			t1:32 = mem32[buf + 20]
			mem64[stack + frame.szcmds] = t1
			t0 = t1
			t0 += 48
			if t0 >u ulen then
				r0 = 0
				goto .ms_ret
			end

			// Verify 16 bytes of zero headerpad immediately after load commands
			cur = buf
			cur += 32
			cur += t1
			t0 = mem64[cur]
			if t0 ~= 0 then
				r0 = 0
				goto .ms_ret
			end
			t0 = mem64[cur + 8]
			if t0 ~= 0 then
				r0 = 0
				goto .ms_ret
			end

			// 2. Scan load commands for __TEXT, __LINKEDIT, sections & LC_MAIN (reject already-signed binaries)
			t0 = 0
			mem64[stack + frame.found_text] = t0
			mem64[stack + frame.text_foff] = t0
			mem64[stack + frame.text_fsz] = t0
			mem64[stack + frame.le_off] = t0
			mem64[stack + frame.le_foff] = t0
			mem64[stack + frame.le_fsz] = t0
			mem64[stack + frame.min_off] = ulen

			cur = 32
			idx = 0
			cd = mem64[stack + frame.szcmds]
			cd += 32
			a0 = mem64[stack + frame.ncmds]
			while idx <u a0 do
				t0 = cur
				t0 += 8
				if t0 >u cd then
					r0 = 0
					goto .ms_ret
				end
				a1 = buf
				a1 += cur
				t0:32 = mem32[a1]
				t1:32 = mem32[a1 + 4]
				if t1 <u 8 then
					r0 = 0
					goto .ms_ret
				end
				a2 = cur
				a2 += t1
				if a2 >u cd then
					r0 = 0
					goto .ms_ret
				end
				if t0:32 == MS_LC_CODE_SIG then
					r0 = 0
					goto .ms_ret
				end
				movi @a2:32, MS_LC_MAIN
				if t0:32 == a2:32 then
					if t1 >=u 24 then
						a2 = mem64[a1 + 8]
						if a2 ~= 0 then
							a0 = mem64[stack + frame.min_off]
							if a2 <u a0 then
								mem64[stack + frame.min_off] = a2
							end
						end
					end
				end
				if t0:32 == MS_LC_SEGMENT_64 then
					if t1 >=u 72 then
						a0 = mem64[a1 + 8]
						// "__TEXT\0\0" = 0x0000545845545f5f
						movi @a2, 0x0000545845545f5f
						if a0 == a2 then
							a2 = 1
							mem64[stack + frame.found_text] = a2
							a2 = mem64[a1 + 40]
							mem64[stack + frame.text_foff] = a2
							a2 = mem64[a1 + 48]
							mem64[stack + frame.text_fsz] = a2
						else
							// "__LINKED" = 0x44454b4e494c5f5f, "IT" = 0x5449, byte 10 = NUL
							movi @a2, 0x44454b4e494c5f5f
							if a0 == a2 then
								a2:32 = mem16[a1 + 16]
								movi @t0:32, 0x5449
								if a2:32 == t0:32 then
									a2:32 = mem8[a1 + 18]
									if a2:32 == 0 then
										mem64[stack + frame.le_off] = cur
										a2 = mem64[a1 + 40]
										mem64[stack + frame.le_foff] = a2
										a2 = mem64[a1 + 48]
										mem64[stack + frame.le_fsz] = a2
									end
								end
							end
						end
						// Scan non-S_ZEROFILL sections for minimum non-zero file offset
						a0:32 = mem32[a1 + 64]
						a2 = a0
						t0 = 80
						a2 *= t0
						a2 += 72
						if a2 >u t1 then
							r0 = 0
							goto .ms_ret
						end
						a1 += 72
						while a0 ~= 0 do
							t0:32 = mem32[a1 + 64]
							t0:32 &= 0xff
							if t0:32 ~= 1 then
								a2:32 = mem32[a1 + 48]
								if a2 ~= 0 then
									t0 = mem64[stack + frame.min_off]
									if a2 <u t0 then
										mem64[stack + frame.min_off] = a2
									end
								end
							end
							a1 += 80
							a0 -= 1
						end
					end
				end
				cur += t1
				idx += 1
				a0 = mem64[stack + frame.ncmds]
			end

			t0 = mem64[stack + frame.found_text]
			if t0 == 0 then
				r0 = 0
				goto .ms_ret
			end
			t0 = mem64[stack + frame.le_off]
			if t0 == 0 then
				r0 = 0
				goto .ms_ret
			end
			// Require 32 + szcmds + 16 <= min_content_off (never overwrite __text / sections)
			t0 = mem64[stack + frame.szcmds]
			t0 += 48
			t1 = mem64[stack + frame.min_off]
			if t0 >u t1 then
				r0 = 0
				goto .ms_ret
			end
			// Require le_foff <= ulen and le_foff + old_le_fsz <= ulen (no underflow)
			t0 = mem64[stack + frame.le_foff]
			if t0 >u ulen then
				r0 = 0
				goto .ms_ret
			end
			t1 = ulen
			t1 -= t0
			a0 = mem64[stack + frame.le_fsz]
			if a0 >u t1 then
				r0 = 0
				goto .ms_ret
			end

			// 3. Compute sig_off, nslots (4 KiB pages), hash_off, cd_len, sb_len, sig_sz, total_len
			t0 = ulen
			t0 += 15
			t0 &= -16
			mem64[stack + frame.sig_off] = t0

			t1 = t0
			t1 += 4095
			t1 >>= 12
			mem64[stack + frame.nslots] = t1

			a0 = mem64[stack + frame.ident_len]
			a0 += MS_CS_CD_HDR_SIZE
			mem64[stack + frame.hash_off] = a0

			a1 = t1
			a1 <<= 5
			a1 += a0
			mem64[stack + frame.cd_len] = a1

			a2 = a1
			a2 += 20
			mem64[stack + frame.sb_len] = a2

			a2 += 15
			a2 &= -16
			mem64[stack + frame.sig_sz] = a2

			t0 += a2
			mem64[stack + frame.total_len] = t0
			// Require total_len <= 0xffffffff for 32-bit LC_CODE_SIGNATURE & CodeDirectory.codeLimit
			movi @t1, 0xffffffff
			if t0 >u t1 then
				r0 = 0
				goto .ms_ret
			end

			// 4. Grow ST_OUT_BUF to total_len & zero-fill [ulen, total_len)
			a0 = t0
			invoke sys.out_ensure
			buf = mem64[state + sapphire.ST_OUT_BUF]
			cur = ulen
			t1 = mem64[stack + frame.total_len]
			t0 = 0
			while cur <u t1 do
				mem8[buf + cur] = t0
				cur += 1
			end

			// 5. Patch Mach-O header, append LC_CODE_SIGNATURE, and grow __LINKEDIT BEFORE hashing page 0
			cur = mem64[stack + frame.szcmds]
			cur += 32
			a1 = buf
			a1 += cur
			t0 = MS_LC_CODE_SIG
			mem32[a1] = t0:32
			t0 = 16
			mem32[a1 + 4] = t0:32
			t0 = mem64[stack + frame.sig_off]
			mem32[a1 + 8] = t0:32
			t0 = mem64[stack + frame.sig_sz]
			mem32[a1 + 12] = t0:32

			t0 = mem64[stack + frame.ncmds]
			t0 += 1
			mem32[buf + 16] = t0:32
			t0 = mem64[stack + frame.szcmds]
			t0 += 16
			mem32[buf + 20] = t0:32

			cur = mem64[stack + frame.le_off]
			a1 = buf
			a1 += cur
			t0 = mem64[stack + frame.total_len]
			t1 = mem64[stack + frame.le_foff]
			t0 -= t1
			mem64[a1 + 48] = t0
			t1 = mem64[stack + frame.vm_align]
			a2 = t1
			t1 -= 1
			t0 += t1
			t1 = 0
			t1 -= a2
			t0 &= t1
			a2 = mem64[a1 + 32]
			if t0 >u a2 then
				mem64[a1 + 32] = t0
			end

			// 6. Emit big-endian CS_SuperBlob (20B) + CS_CodeDirectory v0x20400 (88B)
			cd = mem64[stack + frame.sig_off]
			cd += buf

			a0 = cd
			movi @a1, MS_CS_MAGIC_SUPER
			invoke _put_be32
			a0 = cd
			a0 += 4
			a1 = mem64[stack + frame.sb_len]
			invoke _put_be32
			a0 = cd
			a0 += 8
			a1 = 1
			invoke _put_be32
			// +12 type = 0 (already zeroed)
			a0 = cd
			a0 += 16
			a1 = 20
			invoke _put_be32

			cd += 20
			a0 = cd
			movi @a1, MS_CS_MAGIC_CODEDIR
			invoke _put_be32
			a0 = cd
			a0 += 4
			a1 = mem64[stack + frame.cd_len]
			invoke _put_be32
			a0 = cd
			a0 += 8
			movi @a1, MS_CS_CD_VERSION
			invoke _put_be32
			a0 = cd
			a0 += 12
			movi @a1, MS_CS_FLAGS_ADHOC
			invoke _put_be32
			a0 = cd
			a0 += 16
			a1 = mem64[stack + frame.hash_off]
			invoke _put_be32
			a0 = cd
			a0 += 20
			a1 = MS_CS_CD_HDR_SIZE
			invoke _put_be32
			// +24 nSpecialSlots = 0 (already zeroed)
			a0 = cd
			a0 += 28
			a1 = mem64[stack + frame.nslots]
			invoke _put_be32
			a0 = cd
			a0 += 32
			a1 = mem64[stack + frame.sig_off]
			invoke _put_be32

			t0 = 32
			mem8[cd + 36] = t0          // hashSize = 32
			t0 = 2
			mem8[cd + 37] = t0          // hashType = SHA-256
			// +38 platform = 0 (already zeroed)
			t0 = 12
			mem8[cd + 39] = t0          // pageSize = 12 (4096B)
			// +40..+63 remain 0

			a0 = cd
			a0 += 64
			a1 = mem64[stack + frame.text_foff]
			invoke _put_be64
			a0 = cd
			a0 += 72
			a1 = mem64[stack + frame.text_fsz]
			invoke _put_be64
			a0 = cd
			a0 += 80
			a1 = 1                      // CS_EXECSEG_MAIN_BINARY
			invoke _put_be64

			// Copy NUL-terminated identifier at cd + 88
			a0 = mem64[stack + frame.ident]
			a1 = mem64[stack + frame.ident_len]
			a2 = cd
			a2 += MS_CS_CD_HDR_SIZE
			idx = 0
			while idx <u a1 do
				t0:32 = mem8[a0 + idx]
				mem8[a2 + idx] = t0
				idx += 1
			end

			// 7. Compute SHA-256 hash of every 4 KiB page in [0, sig_off)
			t0 = mem64[stack + frame.hash_off]
			cd += t0
			idx = 0
			cur = mem64[stack + frame.nslots]
			while idx <u cur do
				t0 = idx
				t0 <<= 12
				a0 = buf
				a0 += t0
				a1 = mem64[stack + frame.sig_off]
				a1 -= t0
				t1 = 4096
				if a1 >u t1 then
					a1 = 4096
				end
				t1 = idx
				t1 <<= 5
				a2 = cd
				a2 += t1
				invoke debug_info.sha256_compute
				idx += 1
			end

			t0 = mem64[stack + frame.total_len]
			mem64[state + sapphire.ST_OUT_LEN] = t0
			r0 = 1
			.ms_ret:
		end
		ret
	end

align 4
s_def_ident: byte "sapphire", 0
align 4
