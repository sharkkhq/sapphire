// std/crypto/whirlpool.asm — Layer 1: Dual-Arch Freestanding ISO/IEC 10118-3 Whirlpool (2003 Final)
// 512-bit cryptographic hash (Miyaguchi-Preneel, 10 rounds, 512-bit block, 256-bit bit-length padding).
// Dependencies: none (zero OS, zero syscalls, zero heap, zero hidden mutable globals).
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28).

module_version 1, 0, 0

DIGEST_SIZE = 64
BLOCK_SIZE = 64

struct State, layout=c
	state:    u64[8]
	buf:      u8[64]
	buf_len:  u64
	total_lo: u64
	total_hi: u64
end
assert State.SIZE == 152
assert State.state == 0
assert State.buf == 64
assert State.buf_len == 128
assert State.total_lo == 136
assert State.total_hi == 144

// ============================================================================
// Contracts & Hydro Typed Signatures
// ============================================================================

// hydro: function init(st: *State)
contract init
	inputs    abi.arg0
	outputs   none
	clobbers  abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function update(st: *State, data: *const u8, len: usize)
contract update
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function finish(st: *State, out64: *u8)
contract finish
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// hydro: function hash(data: *const u8, len: usize, out64: *u8)
contract hash
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 768
	stack_net 0
end

contract _load_u64_be
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _store_u64_be
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _compress
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

// ============================================================================
// Read-Only Constants Region (ISO/IEC 10118-3 Final 2003 C0 & RC Tables)
// ============================================================================
region rodata, align=16

_whirlpool_c0:
	qword 0x18186018c07830d8, 0x23238c2305af4626, 0xc6c63fc67ef991b8, 0xe8e887e8136fcdfb
	qword 0x878726874ca113cb, 0xb8b8dab8a9626d11, 0x0101040108050209, 0x4f4f214f426e9e0d
	qword 0x3636d836adee6c9b, 0xa6a6a2a6590451ff, 0xd2d26fd2debdb90c, 0xf5f5f3f5fb06f70e
	qword 0x7979f979ef80f296, 0x6f6fa16f5fcede30, 0x91917e91fcef3f6d, 0x52525552aa07a4f8
	qword 0x60609d6027fdc047, 0xbcbccabc89766535, 0x9b9b569baccd2b37, 0x8e8e028e048c018a
	qword 0xa3a3b6a371155bd2, 0x0c0c300c603c186c, 0x7b7bf17bff8af684, 0x3535d435b5e16a80
	qword 0x1d1d741de8693af5, 0xe0e0a7e05347ddb3, 0xd7d77bd7f6acb321, 0xc2c22fc25eed999c
	qword 0x2e2eb82e6d965c43, 0x4b4b314b627a9629, 0xfefedffea321e15d, 0x575741578216aed5
	qword 0x15155415a8412abd, 0x7777c1779fb6eee8, 0x3737dc37a5eb6e92, 0xe5e5b3e57b56d79e
	qword 0x9f9f469f8cd92313, 0xf0f0e7f0d317fd23, 0x4a4a354a6a7f9420, 0xdada4fda9e95a944
	qword 0x58587d58fa25b0a2, 0xc9c903c906ca8fcf, 0x2929a429558d527c, 0x0a0a280a5022145a
	qword 0xb1b1feb1e14f7f50, 0xa0a0baa0691a5dc9, 0x6b6bb16b7fdad614, 0x85852e855cab17d9
	qword 0xbdbdcebd8173673c, 0x5d5d695dd234ba8f, 0x1010401080502090, 0xf4f4f7f4f303f507
	qword 0xcbcb0bcb16c08bdd, 0x3e3ef83eedc67cd3, 0x0505140528110a2d, 0x676781671fe6ce78
	qword 0xe4e4b7e47353d597, 0x27279c2725bb4e02, 0x4141194132588273, 0x8b8b168b2c9d0ba7
	qword 0xa7a7a6a7510153f6, 0x7d7de97dcf94fab2, 0x95956e95dcfb3749, 0xd8d847d88e9fad56
	qword 0xfbfbcbfb8b30eb70, 0xeeee9fee2371c1cd, 0x7c7ced7cc791f8bb, 0x6666856617e3cc71
	qword 0xdddd53dda68ea77b, 0x17175c17b84b2eaf, 0x4747014702468e45, 0x9e9e429e84dc211a
	qword 0xcaca0fca1ec589d4, 0x2d2db42d75995a58, 0xbfbfc6bf9179632e, 0x07071c07381b0e3f
	qword 0xadad8ead012347ac, 0x5a5a755aea2fb4b0, 0x838336836cb51bef, 0x3333cc3385ff66b6
	qword 0x636391633ff2c65c, 0x02020802100a0412, 0xaaaa92aa39384993, 0x7171d971afa8e2de
	qword 0xc8c807c80ecf8dc6, 0x19196419c87d32d1, 0x494939497270923b, 0xd9d943d9869aaf5f
	qword 0xf2f2eff2c31df931, 0xe3e3abe34b48dba8, 0x5b5b715be22ab6b9, 0x88881a8834920dbc
	qword 0x9a9a529aa4c8293e, 0x262698262dbe4c0b, 0x3232c8328dfa64bf, 0xb0b0fab0e94a7d59
	qword 0xe9e983e91b6acff2, 0x0f0f3c0f78331e77, 0xd5d573d5e6a6b733, 0x80803a8074ba1df4
	qword 0xbebec2be997c6127, 0xcdcd13cd26de87eb, 0x3434d034bde46889, 0x48483d487a759032
	qword 0xffffdbffab24e354, 0x7a7af57af78ff48d, 0x90907a90f4ea3d64, 0x5f5f615fc23ebe9d
	qword 0x202080201da0403d, 0x6868bd6867d5d00f, 0x1a1a681ad07234ca, 0xaeae82ae192c41b7
	qword 0xb4b4eab4c95e757d, 0x54544d549a19a8ce, 0x93937693ece53b7f, 0x222288220daa442f
	qword 0x64648d6407e9c863, 0xf1f1e3f1db12ff2a, 0x7373d173bfa2e6cc, 0x12124812905a2482
	qword 0x40401d403a5d807a, 0x0808200840281048, 0xc3c32bc356e89b95, 0xecec97ec337bc5df
	qword 0xdbdb4bdb9690ab4d, 0xa1a1bea1611f5fc0, 0x8d8d0e8d1c830791, 0x3d3df43df5c97ac8
	qword 0x97976697ccf1335b, 0x0000000000000000, 0xcfcf1bcf36d483f9, 0x2b2bac2b4587566e
	qword 0x7676c57697b3ece1, 0x8282328264b019e6, 0xd6d67fd6fea9b128, 0x1b1b6c1bd87736c3
	qword 0xb5b5eeb5c15b7774, 0xafaf86af112943be, 0x6a6ab56a77dfd41d, 0x50505d50ba0da0ea
	qword 0x45450945124c8a57, 0xf3f3ebf3cb18fb38, 0x3030c0309df060ad, 0xefef9bef2b74c3c4
	qword 0x3f3ffc3fe5c37eda, 0x55554955921caac7, 0xa2a2b2a2791059db, 0xeaea8fea0365c9e9
	qword 0x656589650fecca6a, 0xbabad2bab9686903, 0x2f2fbc2f65935e4a, 0xc0c027c04ee79d8e
	qword 0xdede5fdebe81a160, 0x1c1c701ce06c38fc, 0xfdfdd3fdbb2ee746, 0x4d4d294d52649a1f
	qword 0x92927292e4e03976, 0x7575c9758fbceafa, 0x06061806301e0c36, 0x8a8a128a249809ae
	qword 0xb2b2f2b2f940794b, 0xe6e6bfe66359d185, 0x0e0e380e70361c7e, 0x1f1f7c1ff8633ee7
	qword 0x6262956237f7c455, 0xd4d477d4eea3b53a, 0xa8a89aa829324d81, 0x96966296c4f43152
	qword 0xf9f9c3f99b3aef62, 0xc5c533c566f697a3, 0x2525942535b14a10, 0x59597959f220b2ab
	qword 0x84842a8454ae15d0, 0x7272d572b7a7e4c5, 0x3939e439d5dd72ec, 0x4c4c2d4c5a619816
	qword 0x5e5e655eca3bbc94, 0x7878fd78e785f09f, 0x3838e038ddd870e5, 0x8c8c0a8c14860598
	qword 0xd1d163d1c6b2bf17, 0xa5a5aea5410b57e4, 0xe2e2afe2434dd9a1, 0x616199612ff8c24e
	qword 0xb3b3f6b3f1457b42, 0x2121842115a54234, 0x9c9c4a9c94d62508, 0x1e1e781ef0663cee
	qword 0x4343114322528661, 0xc7c73bc776fc93b1, 0xfcfcd7fcb32be54f, 0x0404100420140824
	qword 0x51515951b208a2e3, 0x99995e99bcc72f25, 0x6d6da96d4fc4da22, 0x0d0d340d68391a65
	qword 0xfafacffa8335e979, 0xdfdf5bdfb684a369, 0x7e7ee57ed79bfca9, 0x242490243db44819
	qword 0x3b3bec3bc5d776fe, 0xabab96ab313d4b9a, 0xcece1fce3ed181f0, 0x1111441188552299
	qword 0x8f8f068f0c890383, 0x4e4e254e4a6b9c04, 0xb7b7e6b7d1517366, 0xebeb8beb0b60cbe0
	qword 0x3c3cf03cfdcc78c1, 0x81813e817cbf1ffd, 0x94946a94d4fe3540, 0xf7f7fbf7eb0cf31c
	qword 0xb9b9deb9a1676f18, 0x13134c13985f268b, 0x2c2cb02c7d9c5851, 0xd3d36bd3d6b8bb05
	qword 0xe7e7bbe76b5cd38c, 0x6e6ea56e57cbdc39, 0xc4c437c46ef395aa, 0x03030c03180f061b
	qword 0x565645568a13acdc, 0x44440d441a49885e, 0x7f7fe17fdf9efea0, 0xa9a99ea921374f88
	qword 0x2a2aa82a4d825467, 0xbbbbd6bbb16d6b0a, 0xc1c123c146e29f87, 0x53535153a202a6f1
	qword 0xdcdc57dcae8ba572, 0x0b0b2c0b58271653, 0x9d9d4e9d9cd32701, 0x6c6cad6c47c1d82b
	qword 0x3131c43195f562a4, 0x7474cd7487b9e8f3, 0xf6f6fff6e309f115, 0x464605460a438c4c
	qword 0xacac8aac092645a5, 0x89891e893c970fb5, 0x14145014a04428b4, 0xe1e1a3e15b42dfba
	qword 0x16165816b04e2ca6, 0x3a3ae83acdd274f7, 0x6969b9696fd0d206, 0x09092409482d1241
	qword 0x7070dd70a7ade0d7, 0xb6b6e2b6d954716f, 0xd0d067d0ceb7bd1e, 0xeded93ed3b7ec7d6
	qword 0xcccc17cc2edb85e2, 0x424215422a578468, 0x98985a98b4c22d2c, 0xa4a4aaa4490e55ed
	qword 0x2828a0285d885075, 0x5c5c6d5cda31b886, 0xf8f8c7f8933fed6b, 0x8686228644a411c2
	assert $ - _whirlpool_c0 == 2048

_whirlpool_rc:
	qword 0x1823c6e887b8014f, 0x36a6d2f5796f9152
	qword 0x60bc9b8ea30c7b35, 0x1de0d7c22e4bfe57
	qword 0x157737e59ff04ada, 0x58c9290ab1a06b85
	qword 0xbd5d10f4cb3e0567, 0xe427418ba77d95d8
	qword 0xfbee7c66dd17479e, 0xca2dbf07ad5a8333
	assert $ - _whirlpool_rc == 80

end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

align 16
_load_u64_be:
	do
		let p @ abi.arg0, idx @ abi.arg1, rv @ abi.ret0, b @ abi.t0, acc @ abi.t1
		acc = 0
		idx = 0
		while idx <u 8 do
			acc <<= 8
			b = mem8[p + idx]
			acc |= b
			idx += 1
		end
		rv = acc
		ret
	end

align 16
_store_u64_be:
	do
		let p @ abi.arg0, val @ abi.arg1, idx @ abi.arg2, b @ abi.t0
		idx = 8
		while idx >u 0 do
			idx -= 1
			b = val
			mem8[p + idx] = b
			val >>= 8
		end
		ret
	end

// _compress(state_p: *u64, block64: *const u8)
align 16
_compress:
	do
		let st_in @ abi.arg0, blk_in @ abi.arg1
		let a0 @ abi.arg0, rv @ abi.ret0
		let idx @ abi.arg0, j @ abi.arg1, acc @ abi.arg2, row @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let k_p @ abi.s0, s_p @ abi.s1, l_p @ abi.s2, c0_p @ abi.s3, rnd @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(k: u64[8], s: u64[8], l: u64[8], b: u64[8], st_p: u64, blk_p: u64, rc_p: u64), align 16
			mem64[stack + frame.st_p] = st_in
			mem64[stack + frame.blk_p] = blk_in

			addr.near @c0_p, _whirlpool_c0
			addr.near @t0, _whirlpool_rc
			mem64[stack + frame.rc_p] = t0

			addr_stack @k_p, frame.k
			addr_stack @s_p, frame.s
			addr_stack @l_p, frame.l

			// Unpack 8 big-endian u64 words into b[0..7], copy H -> k, s = b ^ k
			rnd = 0
			while rnd <u 8 do
				a0 = mem64[stack + frame.blk_p]
				t0 = rnd
				t0 <<= 3
				a0 += t0
				invoke _load_u64_be
				addr_stack @t0, frame.b
				mem64[t0 + rnd * 8] = rv
				t1 = mem64[stack + frame.st_p]
				t0 = mem64[t1 + rnd * 8]
				mem64[k_p + rnd * 8] = t0
				t0 ~= rv
				mem64[s_p + rnd * 8] = t0
				rnd += 1
			end

			// 10 Whirlpool rounds
			rnd = 0
			while rnd <u 10 do
				// Key schedule: L[i] = (i==0 ? RC[rnd] : 0) ^ xor_{j=0..7} rotr64(C0[byte(K[(i-j)&7], j)], 8*j)
				idx = 0
				while idx <u 8 do
					acc = 0
					j = 8
					while j >u 0 do
						j -= 1
						// acc = rotr64(acc, 8)
						t0 = acc
						t0 >>= 8
						t1 = acc
						t1 <<= 56
						acc = t0
						acc |= t1

						row = idx
						row -= j
						row &= 7
						row <<= 3
						t0 = 7
						t0 -= j
						row += t0
						t1 = mem8[k_p + row]
						t0 = mem64[c0_p + t1 * 8]
						acc ~= t0
					end
					if idx == 0 then
						t1 = mem64[stack + frame.rc_p]
						t0 = mem64[t1 + rnd * 8]
						acc ~= t0
					end
					mem64[l_p + idx * 8] = acc
					idx += 1
				end

				// K = L
				idx = 0
				while idx <u 8 do
					t0 = mem64[l_p + idx * 8]
					mem64[k_p + idx * 8] = t0
					idx += 1
				end

				// State update: L[i] = K[i] ^ xor_{j=0..7} rotr64(C0[byte(S[(i-j)&7], j)], 8*j)
				idx = 0
				while idx <u 8 do
					acc = 0
					j = 8
					while j >u 0 do
						j -= 1
						t0 = acc
						t0 >>= 8
						t1 = acc
						t1 <<= 56
						acc = t0
						acc |= t1

						row = idx
						row -= j
						row &= 7
						row <<= 3
						t0 = 7
						t0 -= j
						row += t0
						t1 = mem8[s_p + row]
						t0 = mem64[c0_p + t1 * 8]
						acc ~= t0
					end
					t0 = mem64[k_p + idx * 8]
					acc ~= t0
					mem64[l_p + idx * 8] = acc
					idx += 1
				end

				// S = L
				idx = 0
				while idx <u 8 do
					t0 = mem64[l_p + idx * 8]
					mem64[s_p + idx * 8] = t0
					idx += 1
				end

				rnd += 1
			end

			// Miyaguchi-Preneel feedforward: H[i] ^= S[i] ^ B[i]
			l_p = mem64[stack + frame.st_p]
			addr_stack @k_p, frame.b
			idx = 0
			while idx <u 8 do
				t0 = mem64[l_p + idx * 8]
				t1 = mem64[s_p + idx * 8]
				t0 ~= t1
				t1 = mem64[k_p + idx * 8]
				t0 ~= t1
				mem64[l_p + idx * 8] = t0
				idx += 1
			end
		end
		ret
	end

// init(st: *State)
align 16
init:
	do
		let st @ abi.arg0, idx @ abi.arg1, z @ abi.t0
		if st == 0 then
			ret
		end
		z = 0
		idx = 0
		while idx <u 19 do
			mem64[st + idx * 8] = z
			idx += 1
		end
		ret
	end

// update(st: *State, data: *const u8, len: usize)
align 16
update:
	do
		let st_in @ abi.arg0, data_in @ abi.arg1, len_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let st_p @ abi.s0, cur @ abi.s1, rem @ abi.s2, blen @ abi.s3, buf_p @ abi.s4

		if st_in == 0 then
			ret
		end
		if data_in == 0 then
			ret
		end
		if len_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st_p = st_in
			cur = data_in
			rem = len_in

			// 128-bit total byte count addition
			t0 = mem64[st_p + State.total_lo]
			t1 = t0
			t0 += rem
			mem64[st_p + State.total_lo] = t0
			if t0 <u t1 then
				t1 = mem64[st_p + State.total_hi]
				t1 += 1
				mem64[st_p + State.total_hi] = t1
			end

			blen = mem64[st_p + State.buf_len]
			if blen >=u BLOCK_SIZE then
				blen = 0
			end
			buf_p = st_p
			buf_p += State.buf

			// Fill partial block buffer if non-empty
			if blen >u 0 then
				while blen <u BLOCK_SIZE do
					if rem == 0 then
						break
					end
					t0 = mem8[cur]
					mem8[buf_p + blen] = t0
					cur += 1
					rem -= 1
					blen += 1
				end
				if blen == BLOCK_SIZE then
					a0 = st_p
					a1 = buf_p
					invoke _compress
					blen = 0
				end
			end

			// Compress full 64-byte blocks directly from input
			while rem >=u BLOCK_SIZE do
				a0 = st_p
				a1 = cur
				invoke _compress
				cur += BLOCK_SIZE
				rem -= BLOCK_SIZE
			end

			// Copy remaining tail bytes into buf
			while rem >u 0 do
				t0 = mem8[cur]
				mem8[buf_p + blen] = t0
				cur += 1
				rem -= 1
				blen += 1
			end

			mem64[st_p + State.buf_len] = blen
		end
		ret
	end

// finish(st: *State, out64: *u8)
align 16
finish:
	do
		let st_in @ abi.arg0, out_in @ abi.arg1
		let a0 @ abi.arg0, a1 @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1
		let st_p @ abi.s0, out_p @ abi.s1, buf_p @ abi.s2, blen @ abi.s3, idx @ abi.s4

		if st_in == 0 then
			ret
		end
		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			st_p = st_in
			out_p = out_in
			buf_p = st_p
			buf_p += State.buf
			blen = mem64[st_p + State.buf_len]
			if blen >=u BLOCK_SIZE then
				blen = 0
			end

			// Append 0x80 padding byte
			t0 = 0x80
			mem8[buf_p + blen] = t0
			blen += 1

			// If fewer than 32 bytes remain for 256-bit bit length, pad & compress now
			if blen >u 32 then
				t0 = 0
				while blen <u BLOCK_SIZE do
					mem8[buf_p + blen] = t0
					blen += 1
				end
				a0 = st_p
				a1 = buf_p
				invoke _compress
				blen = 0
			end

			// Zero bytes up to offset 48 (upper 128 bits of 256-bit length are zero)
			t0 = 0
			while blen <u 48 do
				mem8[buf_p + blen] = t0
				blen += 1
			end

			// Store 128-bit bit length (total_bytes * 8) big-endian at buf[48..63]
			t0 = mem64[st_p + State.total_lo]
			t1 = mem64[st_p + State.total_hi]
			t1 <<= 3
			idx = t0
			idx >>= 61
			t1 |= idx
			a0 = buf_p
			a0 += 48
			a1 = t1
			invoke _store_u64_be

			t0 = mem64[st_p + State.total_lo]
			t0 <<= 3
			a0 = buf_p
			a0 += 56
			a1 = t0
			invoke _store_u64_be

			// Compress final block
			a0 = st_p
			a1 = buf_p
			invoke _compress

			// Serialize 8 x u64 state big-endian into out64
			idx = 0
			while idx <u 8 do
				a0 = out_p
				t0 = idx
				t0 <<= 3
				a0 += t0
				a1 = mem64[st_p + idx * 8]
				invoke _store_u64_be
				idx += 1
			end
		end
		ret
	end

// hash(data: *const u8, len: usize, out64: *u8)
align 16
hash:
	do
		let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0
		let dp @ abi.s0, dlen @ abi.s1, out_p @ abi.s2, st_p @ abi.s3, idx @ abi.s4

		if out_in == 0 then
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(st: u8[152]), align 16
			dp = data_in
			dlen = len_in
			out_p = out_in
			addr_stack @st_p, frame.st

			a0 = st_p
			invoke init

			if dp ~= 0 then
				if dlen >u 0 then
					a0 = st_p
					a1 = dp
					a2 = dlen
					invoke update
				end
			end

			a0 = st_p
			a1 = out_p
			invoke finish

			// Scrub local state
			t0 = 0
			idx = 0
			while idx <u 19 do
				mem64[st_p + idx * 8] = t0
				idx += 1
			end
		end
		ret
	end

end
