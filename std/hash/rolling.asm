// std/hash/rolling.asm — Layer 1: Rolling & Content-Defined Chunking (CDC) Hashes
// Includes FastCDC Gear hash, Buzhash, Rsync weak rolling checksum, and Rabin-Karp mod 2^64.
// Dependencies: none (freestanding, zero OS/syscalls, zero global mutable state, 0-byte import, pin-safe).
// Regions: rodata, text

module_version 1, 0, 0

RK_BASE = 0x00000100000001B3

struct GearState, layout=c
	fp: u64
end
assert GearState.SIZE == 8

struct BuzhashState, layout=c
	hash:    u32
	win_len: u32
end
assert BuzhashState.SIZE == 8

struct RsyncRoll, layout=c
	s1:      u32
	s2:      u32
	win_len: u32
	_pad:    u32
end
assert RsyncRoll.SIZE == 16

// ============================================================================
// Public Contracts & Hydro FFI Signatures
// ============================================================================

// hydro: function gear_find_cut(src: *const u8, len: usize, mask: u64, min_size: usize): usize
contract gear_find_cut
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function buzhash_init(st: *BuzhashState, window: *const u8, win_len: usize): u32
contract buzhash_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function buzhash_roll(st: *BuzhashState, out_byte: u8, in_byte: u8): u32
contract buzhash_roll
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function rsync_init(st: *RsyncRoll, src: *const u8, win_len: usize): u32
contract rsync_init
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function rsync_roll(st: *RsyncRoll, out_byte: u8, in_byte: u8): u32
contract rsync_roll
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function rk_hash(src: *const u8, len: usize): u64
contract rk_hash
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function rk_roll(h: u64, out_byte: u8, in_byte: u8, base_pow: u64): u64
contract rk_roll
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Read-Only Data: FastCDC Gear Table (256 x u64) & Buzhash Table (256 x u32)
// ============================================================================

region rodata, align=16
_gear_table:
	qword 0x2cb0f69f4abea221, 0x9417034723148989, 0xdd555950609dfe03, 0xdbafb150deb12800
	qword 0x7e789b2e6c442cb6, 0xf41e5636c7e4f8c4, 0x0959d150f8fba7e4, 0xa97316f13cdb9eea
	qword 0x74cd8258f9520068, 0x55c74a62e116868b, 0xd2f4c799a2023cbd, 0xdf98cb79a37b51b9
	qword 0x396f5885524f3905, 0xaf1d56386ca3b276, 0xa9ffbe6b5104e85a, 0x6bd0c51b9fd533b3
	qword 0x980ce91c50ab4b56, 0x28ac395780fe62c5, 0x768912e3a6bcedc7, 0x50b3e8c9332c7c88
	qword 0xce3bbfe520bd47da, 0xcba6c8e8e0bb7c4f, 0xbf194db8434a346d, 0x7d8f2a7b60416d7f
	qword 0x0849d1f6e0e10a5e, 0x7654b590d064e22f, 0x16d1da9507df3af2, 0xf63aef1089ea30e4
	qword 0x9ade6673cc6c522b, 0x4c75bc274e37087c, 0xd35e12b49f51f27b, 0x22ddf2ffcee481ea
	qword 0x06007fb13c59a1f1, 0x8966a38c651ea4da, 0x25242f018fc01ac6, 0xa73ec74fa31b717c
	qword 0x7ee0abdd9797d3a2, 0x5c06ff7dc4ac1880, 0x8434e41042c28a7d, 0x770a372d64327351
	qword 0xeed940dad9e9c06d, 0x8977e93646524825, 0xa9897f0a62a51616, 0xa35d4250c53f2b3a
	qword 0x4072542a94b9c33e, 0x3154a7a62447e8ab, 0x686865712a1a245e, 0x0fba67727d7b3b98
	qword 0x0634e2024536912f, 0xd9ff52a26cf9881a, 0x9435dc0399f932da, 0x18d39fc1af93e7f0
	qword 0x12f7147c1e7f46ab, 0xdedf66783eddb4a0, 0x6f75480614554798, 0xe40e95e8ef84bde2
	qword 0xbb41fe601fefb566, 0x5c3702e4c7bf19f1, 0x8c7d1d0d3d4a8ec5, 0xee779996ba62dccb
	qword 0x80ccb15bf530844b, 0xdf56e7dc4d57959c, 0x9eb86a81fe90b68e, 0x6a25741fa696fbd3
	qword 0x7009346385a45644, 0x8f4acc8c1520dd73, 0x75a59d61ae0f8464, 0xd9600a5f4b8b735c
	qword 0x90ee70d4c2774058, 0x8a5f6c4b9a613341, 0xbae94e097390fd42, 0x653727708a8cae7c
	qword 0x54a64593163b976f, 0x551fb9261926a565, 0x903b2aad4c38672a, 0x83731d929aa1ff24
	qword 0x48311d2ec01f36ed, 0x53a5db5b92e313ef, 0xd3b8cb608aab8b70, 0x0f022cd022ea0cbf
	qword 0xba7e97a12f21baa6, 0xb895acc1e36f3046, 0x88cb4b1adbf0f0c0, 0xa08f47edd89b430b
	qword 0x4060ccb36efd6c18, 0x0dcf835fb6b9345e, 0x38df4ac46ee5762b, 0x986360357932dcbd
	qword 0xbdeb8d63741fe7d9, 0x5d23cb0aedffc430, 0x6a5efe3a842100a4, 0x0d4cc01bf4e09a16
	qword 0x03dbef4217c97212, 0x3d8ded6c69c8b3ac, 0x53d290fa4dcee280, 0x00ce706478000997
	qword 0xbdf7b12c56756763, 0x06c99071719dc103, 0xd5897678e0df3fee, 0x74429d9ac72f7146
	qword 0x9730ae769149cbba, 0x10ec1a636fd6612d, 0x5dc5d9ea650fa766, 0xb360e068cac3adc2
	qword 0xf8df11cb5ce17a0c, 0xa9292bbae2191df9, 0x3f3d169157da4aef, 0x41d2dab33367f9df
	qword 0x95e671eefbd33cae, 0xd5bedcacb64a8fa9, 0xe494760f1ba45656, 0x21b556b8b6ee2c5f
	qword 0xa1ed31d3d69b05cc, 0x025819f971a39e83, 0xb9b3379a4081919a, 0x550758640bf14a28
	qword 0x151feebb4e040f10, 0x423490df7adfc8b3, 0x8bae8d6e276c88e4, 0x526dd4f720811612
	qword 0xffd5fb93b0b2d28c, 0xa9abb68f830215a8, 0x1751110c78d039fe, 0x103f09c76e08c0b5
	qword 0x2862583ce905324f, 0x939829751e945862, 0xfd2baf95439547ee, 0x3f96e3e88a7e3ef0
	qword 0x3db34783d40d6e72, 0xb2fd49e41fa25861, 0x18d2c928bf0bc4a3, 0x2806ff0a63ce82b4
	qword 0x86748de3e14404e4, 0xa22ae3b5ff1a68ce, 0x316214df224e0d71, 0xd8fb60f9bcdde6b5
	qword 0x75931e90d5b688cd, 0x97974eee0cea70ba, 0x3c0e3e31c2286c53, 0x538bc977baa5c994
	qword 0xf384a2908191bd29, 0x0e28d06838b555d6, 0xe3cf2205411e6d7a, 0xedecb325806e77f0
	qword 0x5b8463e7456b20b8, 0x5569ba971a13cabd, 0x97d3d2e344f1e484, 0x17704ebfa5491f08
	qword 0xd068968795a32b72, 0x7d579c7c04aea72a, 0x056f6c5d6e07d38d, 0x8267cc6ec5069efc
	qword 0xdf270c1ef21852df, 0x75f3cfa3ff5b74a8, 0x9453cd41c9093294, 0xad8cc50d02158220
	qword 0x494a8e68b6811522, 0xfdc2dc1fb526a978, 0xa00d7fb47afa2772, 0x02a5a6b22b45d376
	qword 0xdb7a320686bd2cbb, 0xbb7ec9db8ed84107, 0xa0419a506cb535ef, 0x751678b4c82d1e2a
	qword 0xd6a0398ca01ef5ac, 0xbec9d0e6fd0b27e8, 0x363ed5d997c510ea, 0xaa8cfd101861575f
	qword 0xc35f6c57190c3646, 0xaa58edd1230b6282, 0xaee6bb4c99509c3a, 0x6a1e8c62db7b532b
	qword 0xd275c05e4924350a, 0xdd5c0daa5d4b823e, 0xa9ae10999c1f45da, 0xd0778e076a846e20
	qword 0x6f7304aecd9bbf45, 0x692ab383113c68ae, 0x8b0280356f484328, 0x99866efb37b72076
	qword 0xb5797760c7108ba6, 0x439febc33d5c0ca0, 0xa306a36c73e81d09, 0xa927b037250bc6b9
	qword 0xdf2bde709a68740b, 0xedcd706720f932cc, 0x61a884c301ee6d4e, 0x8108084290f3f2ef
	qword 0x28321ea11485bd62, 0x969e36e0e6f9b6de, 0x3e6b1d5cf28c5483, 0xc72ebc0070076b77
	qword 0x13d73121a7a448f6, 0x22743fa795feb53a, 0x2bd608cca7803150, 0xcae4b5723d21581c
	qword 0x8e70bbb87a85a239, 0xd98023b873b129ae, 0x77b69e4fcfe53920, 0x0508e387973f9b5f
	qword 0xbf2966d283c64f11, 0xaecdf57019e23471, 0x36e7a8e998fe1e04, 0x0780542bb39c8cd9
	qword 0x4095e66dab7aee65, 0x2086704201a7469e, 0x5a5d698442d2e216, 0xe421106739485e0c
	qword 0xea88e48d6eedd5ed, 0xf8f91dad5142564d, 0x0504199b2e70f466, 0xa0b0e2c6526d6ee5
	qword 0xfb3bef18a0e0c8a9, 0x197b1a5236d9566b, 0xb14e3945730a5bdf, 0xb9b7d6906877ea75
	qword 0xf618a46b8de61fc1, 0x3fb889497a2f1241, 0xb3aeeaf7fefa8bc5, 0xcbe100a2efd63f9a
	qword 0x3556152543cc4204, 0xd9605d470d63ab58, 0x15545749b38b81b5, 0x22db5baa269e9752
	qword 0x780040e30aa2c9e6, 0xc180448b0640c9cb, 0x6b2a492483c9456e, 0xa76cee29e128036c
	qword 0x089f699d6bb0f074, 0x29faf34444846eca, 0xb3c982023f05a58b, 0xe6efc66581e03a5a
	qword 0x52939eb64b758485, 0xf9354e3df005a534, 0xc68b2a012aa99d70, 0xea7d677dc1397e0f
	qword 0x1734bd4c86de6e03, 0x0356a82459388a9f, 0xc43aa3ece4266ee2, 0x893bc7d1412eae2d
	qword 0x3aab49744f9b080e, 0xed294b9dfc776923, 0xcd6e499b5d4dade2, 0x9550e1f6c3b36609
	qword 0x2283c0a27f964ef1, 0x3a9760919b276c63, 0xdec8b25069a70cfb, 0x3b5fab4305a819c8
	qword 0x37accf033fb26034, 0x9c01f1c52e8578dd, 0xc810f4676d8701df, 0x6233712c854b1dfc
	qword 0x90fa9224644845d6, 0x9305a3afe347f3d0, 0xd5e66dbd1941872b, 0xe23fa3d2ba84472e

_buz_table:
	dword 0x53e612ba, 0xdb035080, 0x22f367be, 0x306bb0e4, 0x943d092d, 0x23a937bf, 0xbce768cd, 0x66b31842
	dword 0x56b2873f, 0xbaa7b915, 0x94b5abcd, 0x4c9e9a29, 0x473ad82d, 0xad77aebe, 0x6e4d0ba2, 0x9f2b6c7a
	dword 0x58539d3d, 0x775edd21, 0xac8da3eb, 0xb03c989f, 0x879aa779, 0x97cd72bc, 0x7b4e6df0, 0x1ad55418
	dword 0x91f01077, 0xde8898dc, 0x1873b9bf, 0x852730ec, 0x993d1c01, 0x24575fa3, 0xb8312d80, 0x2f9f4db8
	dword 0x75f93bfb, 0xc896fdd2, 0x9a2256ee, 0xa8ef5043, 0x409220f1, 0x94d0dc5a, 0x2dcdab90, 0x07412e88
	dword 0x1c6013c7, 0x7232a750, 0x42508ab1, 0x96838e0b, 0x02b79ca3, 0x2fdd20f0, 0xcf0921d9, 0x1e19c0ec
	dword 0x446b38c9, 0x838c2a23, 0x2c41fe05, 0x5bd1e2ff, 0x475c5e23, 0x5537957f, 0x5ddce9ad, 0xde4bec27
	dword 0xbf6a729a, 0xabed4e95, 0xbb5b122b, 0x29b68183, 0xe5088d26, 0xd1caa144, 0xfe342011, 0x2b23e738
	dword 0x14d5c2d9, 0x6a5ebfb9, 0x0e115196, 0x5a661542, 0x2f670eb5, 0x64f23fa1, 0xef00da5c, 0xd749d3f9
	dword 0xb745402f, 0xd366fe21, 0xe988fd89, 0x1474bf16, 0xfd7b1f67, 0x74116c9a, 0x213e6ff2, 0x8d480d9b
	dword 0x76a06d52, 0x4abe9191, 0xc0f973d2, 0x5d675a84, 0xd0a9e129, 0x97b414b4, 0x7657beb5, 0x9ce94926
	dword 0xd40c491c, 0xf609223e, 0x7b7b58a5, 0x8e47083f, 0xff307938, 0x1457c60a, 0x45785b75, 0x42c9f7fc
	dword 0x66913567, 0x55b53293, 0x66d0afde, 0xae6ce9b7, 0xdd78910d, 0xa7678ea9, 0x6cbf246a, 0x00bf3390
	dword 0x7bfc47f0, 0x6353338c, 0x5f3319c7, 0xa8bc1855, 0x1f0080b5, 0x1f515e24, 0xe09534c5, 0xa6726f34
	dword 0x4c79e575, 0xe451d589, 0xbc30a5d3, 0x400e47e3, 0x3d6e79e5, 0xd1382123, 0x3de5a112, 0x11d79e3c
	dword 0xb93c0d50, 0x999bb1e4, 0x05ce43e7, 0x32ab07a7, 0x87949801, 0xedfc99c7, 0x756771c1, 0xe8501f49
	dword 0x88bb1259, 0x59cb4d67, 0x39cf3992, 0x8057bafa, 0xb1abef74, 0x3ff08107, 0x0846641e, 0x87e04a08
	dword 0x9e6c27b8, 0x1a776467, 0xe1bc3911, 0x35073c6d, 0xac77b164, 0xa12ea3b8, 0x07389dce, 0x8f2effe2
	dword 0x8ff8e870, 0x7974f385, 0x5e34c808, 0xa1232f13, 0xf0c4b2da, 0xb5818328, 0xf1c17fad, 0x9681935c
	dword 0x8f68aecf, 0x48b97c6a, 0x6c5553b3, 0x9d5eef9c, 0x460e8ae5, 0x417df2d6, 0xf2752be8, 0x8cca6aa1
	dword 0x1202d824, 0xc93006ed, 0x306d09b9, 0x5d907140, 0x24d6f21f, 0xc0b56f59, 0xa614c7e7, 0xc54b0d73
	dword 0x7d845715, 0x66ff3ac8, 0xc923de64, 0xcbe27094, 0x08a1acf4, 0xd2a3f6c6, 0x5f126cd5, 0x07456f5a
	dword 0x510a2640, 0xdf6a3875, 0x027ccc0e, 0x04a763e8, 0x6a17c4ee, 0xa54a6a8d, 0xfa451b3e, 0xad18abca
	dword 0xe7430e0e, 0x0e95c71c, 0x84fa4542, 0x023e4b3f, 0xd3212409, 0xaed26902, 0x6476293c, 0x0d883c06
	dword 0x203da8fc, 0xe7d99af9, 0x56225eab, 0x967480ec, 0x9faa0f65, 0x24c5343a, 0xee0f3bf3, 0x5381c295
	dword 0x1c088e00, 0x2beeb743, 0xb487048e, 0xb9a08e69, 0x5129a581, 0x89af5a3f, 0xaf27bff7, 0x13e66cea
	dword 0x3d499e6a, 0x530eaabc, 0x1daa8b57, 0xcf73351f, 0xf9b6d152, 0x9f6cc5fc, 0x9fc6ee83, 0xf96a0227
	dword 0xde558111, 0x74cac24b, 0x262690c5, 0x5f459bbc, 0x543321af, 0xfa22839e, 0x2301db2c, 0xf179f3f7
	dword 0x982df6c0, 0x78dc0589, 0x37ebad9c, 0xe7037e5b, 0x91a0d427, 0x710ad1d7, 0xcb346b61, 0x55362ced
	dword 0x1d3181c6, 0x05572415, 0x08ef14e1, 0xa9933dc3, 0x6e8a6db8, 0x70763ac8, 0x5b0bec41, 0xac4d2071
	dword 0xd2ecf6d2, 0xa0ca564d, 0x2abec61a, 0x35208973, 0x2c229114, 0xd242db20, 0x83139e27, 0xd183241a
	dword 0x45705716, 0x5cf1760e, 0x999ffeea, 0x8ce7126c, 0x1eb4bb59, 0x35258535, 0x14954078, 0x64a5cd14
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// gear_find_cut(arg0=src, arg1=len, arg2=mask, arg3=min_size) -> ret0=cut_pos (<= len)
gear_find_cut:
	do
		frame save abi.s0, abi.s1, abi.s2, align 16
			let a0 @ abi.arg0, len @ abi.arg1, mask @ abi.arg2, min_sz @ abi.arg3
			let src @ abi.s0, tbl @ abi.s1, fprint @ abi.s2
			let t0 @ abi.t0, t1 @ abi.t1
			let pos @ abi.ret0

			src = a0
			if len <=u min_sz then
				pos = len
			else
				addr.near @tbl, _gear_table
				fprint = 0
				pos = min_sz
				while pos <u len do
					t0 = mem8[src + pos]
					t1 = mem64[tbl + t0 * 8]
					fprint <<= 1
					fprint += t1
					pos += 1
					t0 = fprint
					t0 &= mask
					if t0 == 0 then
						break
					end
				end
			end
		end
		ret
	end

// buzhash_init(arg0=st, arg1=window, arg2=win_len) -> ret0=u32
buzhash_init:
	do
		let a0 @ abi.arg0, win @ abi.arg1, wlen @ abi.arg2, tbl @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let hv @ abi.ret0

		t0 = a0
		mem32[t0 + BuzhashState.win_len] = wlen:32
		addr.near @tbl, _buz_table
		hv = 0
		while wlen >u 0 do
			if_arch aarch64
				ror @hv:32, @hv:32, 31
			elseif_arch x86
				rol @hv:32, 1
			end
			t1 = mem8[win]
			t1:32 = mem32[tbl + t1 * 4]
			hv:32 ~= t1:32
			win += 1
			wlen -= 1
		end
		mem32[t0 + BuzhashState.hash] = hv:32
		ret
	end

// buzhash_roll(arg0=st, arg1=out_byte, arg2=in_byte) -> ret0=u32
buzhash_roll:
	do
		let a0 @ abi.arg0, out_b @ abi.arg1, in_b @ abi.arg2, tbl @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let hv @ abi.ret0

		t0 = a0
		addr.near @tbl, _buz_table
		// Load out_v = tbl[out_byte & 0xff] and in_v = tbl[in_byte & 0xff]
		out_b &= 0xff
		in_b &= 0xff
		out_b:32 = mem32[tbl + out_b * 4]
		in_b:32 = mem32[tbl + in_b * 4]

		// Rotate out_v left by (win_len & 31)
		t1:32 = mem32[t0 + BuzhashState.win_len]
		t1:32 &= 31
		if_arch aarch64
			mov @hv:32, 32
			sub @hv:32, @hv:32, @t1:32
			rorv @out_b:32, @out_b:32, @hv:32
		elseif_arch x86
			mov ecx, @t1:32
			rol @out_b:32, cl
		end

		hv:32 = mem32[t0 + BuzhashState.hash]
		if_arch aarch64
			ror @hv:32, @hv:32, 31
		elseif_arch x86
			rol @hv:32, 1
		end
		hv:32 ~= out_b:32
		hv:32 ~= in_b:32
		mem32[t0 + BuzhashState.hash] = hv:32
		ret
	end

// rsync_init(arg0=st, arg1=src, arg2=win_len) -> ret0=u32
rsync_init:
	do
		let a0 @ abi.arg0, src @ abi.arg1, wlen @ abi.arg2, sum2 @ abi.arg3
		let st @ abi.t0, bval @ abi.t1
		let sum1 @ abi.ret0

		st = a0
		mem32[st + RsyncRoll.win_len] = wlen:32
		sum1 = 0
		sum2 = 0
		while wlen >u 0 do
			bval = mem8[src]
			sum1:32 += bval:32
			sum1:32 &= 0xFFFF
			sum2:32 += sum1:32
			sum2:32 &= 0xFFFF
			src += 1
			wlen -= 1
		end
		mem32[st + RsyncRoll.s1] = sum1:32
		mem32[st + RsyncRoll.s2] = sum2:32
		bval = 0
		mem32[st + RsyncRoll._pad] = bval:32
		sum2:32 <<= 16
		sum1:32 |= sum2:32
		ret
	end

// rsync_roll(arg0=st, arg1=out_byte, arg2=in_byte) -> ret0=u32
rsync_roll:
	do
		let a0 @ abi.arg0, out_b @ abi.arg1, in_b @ abi.arg2, sum2 @ abi.arg3
		let st @ abi.t0, t1 @ abi.t1
		let sum1 @ abi.ret0

		st = a0
		out_b &= 0xff
		in_b &= 0xff
		sum1:32 = mem32[st + RsyncRoll.s1]
		sum2:32 = mem32[st + RsyncRoll.s2]
		t1:32 = mem32[st + RsyncRoll.win_len]

		// s1 = (s1 - out_byte + in_byte) & 0xFFFF
		sum1:32 -= out_b:32
		sum1:32 += in_b:32
		sum1:32 &= 0xFFFF

		// s2 = (s2 - win_len * out_byte + s1) & 0xFFFF
		t1:32 *= out_b:32
		sum2:32 -= t1:32
		sum2:32 += sum1:32
		sum2:32 &= 0xFFFF

		mem32[st + RsyncRoll.s1] = sum1:32
		mem32[st + RsyncRoll.s2] = sum2:32
		sum2:32 <<= 16
		sum1:32 |= sum2:32
		ret
	end

// rk_hash(arg0=src, arg1=len) -> ret0=u64
rk_hash:
	do
		let a0 @ abi.arg0, len @ abi.arg1
		let src @ abi.t0, base @ abi.t1, bval @ abi.arg2
		let hv @ abi.ret0

		src = a0
		movi @base, RK_BASE
		hv = 0
		while len >u 0 do
			bval = mem8[src]
			hv *= base
			hv += bval
			src += 1
			len -= 1
		end
		ret
	end

// rk_roll(arg0=h, arg1=out_byte, arg2=in_byte, arg3=base_pow) -> ret0=u64
rk_roll:
	do
		let h_in @ abi.arg0, out_b @ abi.arg1, in_b @ abi.arg2, bpow @ abi.arg3
		let t0 @ abi.t0, base @ abi.t1
		let hv @ abi.ret0

		hv := h_in
		out_b &= 0xff
		in_b &= 0xff
		t0 = out_b
		t0 *= bpow
		hv -= t0
		movi @base, RK_BASE
		hv *= base
		hv += in_b
		ret
	end
end
