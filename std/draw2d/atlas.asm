// std/draw2d/atlas.asm — Layer 1: Freestanding Dual-Arch Skyline Bottom-Left 2D Rectangle Packer
// Dependencies: none (100% freestanding, zero OS, zero heap, 0 bytes emitted on import)
// Portable 6-ABI (`sysv_x64`, `aapcs64`, `win64_x64`, `win64_a64`, `darwin_x64`, `darwin_a64`),
// pure integer (`--no-simd`), pin-safe (0 `abi.s5`/`r15`/`x28`).
// Regions: text (0 bytes emitted on import)

module_version 1, 0, 0

// ---- Caller-Owned Structs ----

// Single horizontal segment of the Skyline frontier (8 bytes, align 2)
struct AtlasNode, layout=c
	x:     u16 // hydro: u16
	y:     u16 // hydro: u16
	width: u16 // hydro: u16
	_pad:  u16 // hydro: u16
end

assert AtlasNode.SIZE  == 8
assert AtlasNode.ALIGN == 2
assert AtlasNode.x     == 0
assert AtlasNode.y     == 2
assert AtlasNode.width == 4
assert AtlasNode._pad  == 6

// Caller-backed 2D Skyline Bottom-Left atlas state (32 bytes, align 8)
struct Atlas, layout=c
	nodes:     u64 // hydro: *AtlasNode
	node_cap:  u32 // hydro: u32
	node_len:  u32 // hydro: u32
	width:     u32 // hydro: u32
	height:    u32 // hydro: u32
	used_area: u64 // hydro: u64
end

assert Atlas.SIZE      == 32
assert Atlas.ALIGN     == 8
assert Atlas.nodes     == 0
assert Atlas.node_cap  == 8
assert Atlas.node_len  == 12
assert Atlas.width     == 16
assert Atlas.height    == 20
assert Atlas.used_area == 24

// ---- Public Routine Contracts ----

// hydro: function init(atlas: *Atlas, nodes: *AtlasNode, node_cap: u32, size_wh: u64): bool
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function reset(atlas: *Atlas)
contract reset
	inputs    abi.arg0
	outputs   none
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function pack(atlas: *Atlas, width: u32, height: u32, out_xy: *u32): i64
contract pack
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

// hydro: function occupancy(atlas: *const Atlas): u32
// Returns atlas area occupancy in permille (0..1000): (used_area * 1000) / (width * height).
contract occupancy
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Region: text (Layer 1 freestanding)
// ============================================================================

region text, align=16

// init(arg0=atlas, arg1=nodes, arg2=node_cap:u32, arg3=size_wh:u64=(h<<32)|w) -> ret0=1 ok / 0 err
init:
	do
		let atl @ abi.arg0, nodes @ abi.arg1, cap @ abi.arg2, swh @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if atl == 0 then
			res = 0
			ret
		end
		if nodes == 0 then
			res = 0
			ret
		end
		cap:32 := cap:32
		if cap == 0 then
			res = 0
			ret
		end

		t0:32 := swh:32
		t1 = swh
		t1 >>= 32
		if t0 == 0 then
			res = 0
			ret
		end
		if t1 == 0 then
			res = 0
			ret
		end
		movi @swh, 65535
		if t0 >u swh then
			res = 0
			ret
		end
		if t1 >u swh then
			res = 0
			ret
		end

		mem64[atl + Atlas.nodes]     = nodes
		mem32[atl + Atlas.node_cap]  = cap:32
		mem32[atl + Atlas.width]     = t0:32
		mem32[atl + Atlas.height]    = t1:32
		t1 = 1
		mem32[atl + Atlas.node_len]  = t1:32
		t1 = 0
		mem64[atl + Atlas.used_area] = t1

		// Seed initial skyline node covering [0, width) at y = 0
		mem16[nodes + AtlasNode.x]     = t1
		mem16[nodes + AtlasNode.y]     = t1
		mem16[nodes + AtlasNode.width] = t0
		mem16[nodes + AtlasNode._pad]  = t1

		res = 1
		ret
	end

// reset(arg0=atlas)
reset:
	do
		let atl @ abi.arg0
		let t0 @ abi.t0, t1 @ abi.t1

		if atl == 0 then
			ret
		end
		t0 = mem64[atl + Atlas.nodes]
		if t0 == 0 then
			ret
		end
		t1:32 = mem32[atl + Atlas.node_cap]
		if t1 == 0 then
			ret
		end
		t1:32 = mem32[atl + Atlas.width]
		if t1 == 0 then
			ret
		end

		mem16[t0 + AtlasNode.width]  = t1
		t1 = 0
		mem16[t0 + AtlasNode.x]      = t1
		mem16[t0 + AtlasNode.y]      = t1
		mem16[t0 + AtlasNode._pad]   = t1
		mem64[atl + Atlas.used_area] = t1
		t1 = 1
		mem32[atl + Atlas.node_len]  = t1:32
		ret
	end

// pack(arg0=atlas, arg1=width:u32, arg2=height:u32, arg3=out_xy:*u32) -> ret0=1 ok / 0 full / -1 invalid
pack:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let nodes_s @ abi.s0, nlen_s @ abi.s1, rw_s @ abi.s2, rh_s @ abi.s3, idx_s @ abi.s4

		if a0 == 0 then
			res = -1
			ret
		end
		if a3 == 0 then
			res = -1
			ret
		end
		a1:32 := a1:32
		a2:32 := a2:32
		if a1 == 0 then
			res = -1
			ret
		end
		if a2 == 0 then
			res = -1
			ret
		end

		t0 = mem64[a0 + Atlas.nodes]
		if t0 == 0 then
			res = -1
			ret
		end
		t1:32 = mem32[a0 + Atlas.node_len]
		if t1 == 0 then
			res = -1
			ret
		end

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(atl: u64, out_xy: u64, aw: u64, ah: u64, ncap: u64, best_y: u64, best_x: u64, best_idx: u64, right_x: u64), align 16
			mem64[stack + frame.atl]    = a0
			mem64[stack + frame.out_xy] = a3
			nodes_s = t0
			nlen_s  = t1
			rw_s    = a1
			rh_s    = a2

			t0:32 = mem32[a0 + Atlas.width]
			t1:32 = mem32[a0 + Atlas.height]
			if t0 == 0 then
				res = -1
				goto .done
			end
			if t1 == 0 then
				res = -1
				goto .done
			end
			mem64[stack + frame.aw] = t0
			mem64[stack + frame.ah] = t1
			t0:32 = mem32[a0 + Atlas.node_cap]
			mem64[stack + frame.ncap] = t0

			// Reject rects larger than the atlas itself (full / cannot fit -> 0)
			t0 = mem64[stack + frame.aw]
			if rw_s >u t0 then
				res = 0
				goto .done
			end
			if rh_s >u t1 then
				res = 0
				goto .done
			end

			// 1. Skyline Bottom-Left search across all nodes[0..nlen_s-1]
			movi @t0, 0x10000
			mem64[stack + frame.best_y]   = t0
			t0 = 0
			mem64[stack + frame.best_x]   = t0
			movi @t0, -1
			mem64[stack + frame.best_idx] = t0

			idx_s = 0
			while idx_s <u nlen_s do
				t0 = idx_s
				t0 <<= 3
				t0 += nodes_s
				a0 = mem16[t0 + AtlasNode.x]
				mem64[stack + frame.right_x] = a0
				t1 = a0
				t1 += rw_s
				a1 = mem64[stack + frame.aw]
				if t1 >u a1 then
					break
				end

				// Scan nodes starting at idx_s covering width rw_s to find max y
				a1 = mem16[t0 + AtlasNode.y]                // cand_y
				a2 = rw_s                                   // rem
				a3 = idx_s                                  // j
				t1 = 1                                      // fits
				while a2 ~= 0 do
					if a3 >=u nlen_s then
						t1 = 0
						break
					end
					t0 = a3
					t0 <<= 3
					t0 += nodes_s
					res = mem16[t0 + AtlasNode.y]
					if res >u a1 then
						a1 = res
					end
					res = a1
					res += rh_s
					t0 = mem64[stack + frame.ah]
					if res >u t0 then
						t1 = 0
						break
					end
					t0 = a3
					t0 <<= 3
					t0 += nodes_s
					res = mem16[t0 + AtlasNode.width]
					if res >=u a2 then
						a2 = 0
					else
						a2 -= res
					end
					a3 += 1
				end

				if t1 ~= 0 then
					t0 = mem64[stack + frame.best_y]
					if a1 <u t0 then
						mem64[stack + frame.best_y]   = a1
						t0 = mem64[stack + frame.right_x]
						mem64[stack + frame.best_x]   = t0
						mem64[stack + frame.best_idx] = idx_s
					end
				end

				idx_s += 1
			end

			idx_s = mem64[stack + frame.best_idx]
			if idx_s <s 0 then
				res = 0
				goto .done
			end

			// 2. Count nodes starting at best_idx fully covered by [best_x, best_x + rw_s)
			a0 = mem64[stack + frame.best_x]
			a0 += rw_s
			mem64[stack + frame.right_x] = a0
			a1 = 0                                          // covered count
			a2 = idx_s                                      // m
			while a2 <u nlen_s do
				t0 = a2
				t0 <<= 3
				t0 += nodes_s
				t1 = mem16[t0 + AtlasNode.x]
				a3 = mem16[t0 + AtlasNode.width]
				t1 += a3
				if t1 <=u a0 then
					a1 += 1
					a2 += 1
				else
					break
				end
			end

			// 3. Insert / update skyline node at idx_s
			if a1 == 0 then
				// Strictly narrower than nodes[idx_s]: requires +1 node slot
				t0 = mem64[stack + frame.ncap]
				if nlen_s >=u t0 then
					res = 0
					goto .done
				end
				// Shift nodes[idx_s..nlen_s-1] right by 1
				a2 = nlen_s
				while a2 >u idx_s do
					a3 = a2
					a3 -= 1
					t0 = a3
					t0 <<= 3
					t1 = mem64[nodes_s + t0]
					t0 = a2
					t0 <<= 3
					mem64[nodes_s + t0] = t1
					a2 -= 1
				end
				nlen_s += 1

				// Write new node at idx_s
				t0 = idx_s
				t0 <<= 3
				t0 += nodes_s
				a2 = mem64[stack + frame.best_x]
				mem16[t0 + AtlasNode.x]     = a2
				a3 = mem64[stack + frame.best_y]
				a3 += rh_s
				mem16[t0 + AtlasNode.y]     = a3
				mem16[t0 + AtlasNode.width] = rw_s
				t1 = 0
				mem16[t0 + AtlasNode._pad]  = t1

				// Shrink shifted remainder node at idx_s + 1
				t0 += 8
				a2 = mem16[t0 + AtlasNode.x]
				a2 += rw_s
				mem16[t0 + AtlasNode.x] = a2
				a2 = mem16[t0 + AtlasNode.width]
				a2 -= rw_s
				mem16[t0 + AtlasNode.width] = a2
			else
				// Overwrite nodes[idx_s] with new skyline segment
				t0 = idx_s
				t0 <<= 3
				t0 += nodes_s
				a2 = mem64[stack + frame.best_x]
				mem16[t0 + AtlasNode.x]     = a2
				a3 = mem64[stack + frame.best_y]
				a3 += rh_s
				mem16[t0 + AtlasNode.y]     = a3
				mem16[t0 + AtlasNode.width] = rw_s
				t1 = 0
				mem16[t0 + AtlasNode._pad]  = t1

				// Remove extra (covered - 1) nodes by shifting tail left
				if a1 >u 1 then
					a2 = idx_s
					a2 += 1                                 // dst idx
					a3 = idx_s
					a3 += a1                                // src idx
					while a3 <u nlen_s do
						t0 = a3
						t0 <<= 3
						t1 = mem64[nodes_s + t0]
						t0 = a2
						t0 <<= 3
						mem64[nodes_s + t0] = t1
						a2 += 1
						a3 += 1
					end
					a1 -= 1
					nlen_s -= a1
				end

				// Trim partially overlapped next node at idx_s + 1
				a2 = idx_s
				a2 += 1
				if a2 <u nlen_s then
					t0 = a2
					t0 <<= 3
					t0 += nodes_s
					a3 = mem16[t0 + AtlasNode.x]
					t1 = mem64[stack + frame.right_x]
					if a3 <u t1 then
						a0 = t1
						a0 -= a3
						mem16[t0 + AtlasNode.x] = t1
						a3 = mem16[t0 + AtlasNode.width]
						a3 -= a0
						mem16[t0 + AtlasNode.width] = a3
					end
				end
			end

			// 4. Merge adjacent skyline nodes with identical y
			a0 = 0
			while a0 <u nlen_s do
				a1 = a0
				a1 += 1
				if a1 >=u nlen_s then
					break
				end
				t0 = a0
				t0 <<= 3
				t0 += nodes_s
				t1 = t0
				t1 += 8
				a2 = mem16[t0 + AtlasNode.y]
				a3 = mem16[t1 + AtlasNode.y]
				if a2 == a3 then
					a2 = mem16[t0 + AtlasNode.width]
					a3 = mem16[t1 + AtlasNode.width]
					a2 += a3
					mem16[t0 + AtlasNode.width] = a2
					// Shift nodes[a1+1..nlen_s-1] left by 1
					a2 = a1
					a3 = a1
					a3 += 1
					while a3 <u nlen_s do
						t0 = a3
						t0 <<= 3
						t1 = mem64[nodes_s + t0]
						t0 = a2
						t0 <<= 3
						mem64[nodes_s + t0] = t1
						a2 += 1
						a3 += 1
					end
					nlen_s -= 1
				else
					a0 += 1
				end
			end

			// 5. Commit updated node_len, used_area, and write out_xy
			a0 = mem64[stack + frame.atl]
			mem32[a0 + Atlas.node_len] = nlen_s:32
			t0 = rw_s
			t0 *= rh_s
			t1 = mem64[a0 + Atlas.used_area]
			t1 += t0
			mem64[a0 + Atlas.used_area] = t1

			a1 = mem64[stack + frame.out_xy]
			t0 = mem64[stack + frame.best_x]
			t1 = mem64[stack + frame.best_y]
			mem32[a1 + 0] = t0:32
			mem32[a1 + 4] = t1:32
			res = 1

			.done:
		end
		ret
	end

// occupancy(arg0=atlas) -> ret0=permille (0..1000)
occupancy:
	do
		let atl @ abi.arg0
		let res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1

		if atl == 0 then
			res = 0
			ret
		end
		t0:32 = mem32[atl + Atlas.width]
		t1:32 = mem32[atl + Atlas.height]
		t1 *= t0
		if t1 == 0 then
			res = 0
			ret
		end
		t0 = mem64[atl + Atlas.used_area]
		if t0 >=u t1 then
			res = 1000
			ret
		end
		movi @res, 1000
		t0 *= res
		if_arch aarch64
			udiv @res, @t0, @t1
		elseif_arch x86_64
			mov  rax, @t0
			xor  edx, edx
			div  @t1
		end
		if res >u 1000 then
			res = 1000
		end
		ret
	end

end
