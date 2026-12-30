// std/graph/grid_search.asm — Layer 1: Freestanding caller-backed weighted grid search
// Dependencies: Layer 1 (std/ds/heap.hydro, std/graph/distance.asm).
// Portable across all 6 ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// 0 bytes emitted on import, zero mutable globals, zero hidden allocation, pin-safe.
// Callers must emit: heap.indexed, heap.stable, dist.text, grid_search.text.
//
// Model:
//   - Rectangular grid of dimensions width * height, row-major cell IDs (id = y * width + x).
//   - Per-cell destination entry costs in costs[id]: u32 (0..0xFFFFFFFE passable,
//     CELL_BLOCKED = 0xFFFFFFFF impassable).
//   - Cardinal step cost = u64(costs[v]) * cardinal_scale;
//     Diagonal step cost = u64(costs[v]) * diagonal_scale (when FLAG_8WAY is set).
//   - One shared engine for both Dijkstra (heuristic_cardinal == 0) and A*
//     (heuristic_cardinal > 0, using std/graph/distance.asm Manhattan/Chebyshev/Octile).
//   - Deterministic tie-breaking: lower f = g + h, then lower row-major cell ID.
//   - Edge handling requires no padded border.
//   - Workspace size: exact 40 * (width * height) bytes, 8-byte aligned, caller-owned.
//   - Output path includes both start (path_out[0]) and goal (path_out[path_len - 1]).

module_version 1, 0, 0

import "../ds/heap.hydro" as heap
import "distance.asm" as dist

OK = 0
ERR_NO_ROUTE = 1
ERR_INVALID_INPUT = 2
ERR_OVERFLOW = 3
ERR_CAPACITY = 4

FLAG_8WAY = 1
FLAG_NO_CORNER_CUT = 2

CELL_BLOCKED = 0xFFFFFFFF
NONE = 0xFFFFFFFF
INF_DIST = 0xFFFFFFFFFFFFFFFF
BYTES_PER_CELL = 40

struct GridSearchConfig, layout=c
	costs:              ptr // +0  *const u32[width * height] (CELL_BLOCKED = 0xFFFFFFFF)
	workspace:          ptr // +8  caller-owned scratch buffer (8-byte aligned, >= workspace_size)
	workspace_bytes:    u64 // +16 size of workspace in bytes
	path_out:           ptr // +24 *u32[path_cap] caller-owned output cell IDs (start..goal)
	path_cap:           u32 // +32 capacity of path_out in u32 elements
	width:              u32 // +36 grid width (>= 1)
	height:             u32 // +40 grid height (>= 1)
	flags:              u32 // +44 FLAG_8WAY | FLAG_NO_CORNER_CUT
	start_x:            u32 // +48
	start_y:            u32 // +52
	goal_x:             u32 // +56
	goal_y:             u32 // +60
	cardinal_scale:     u64 // +64 multiplier for cardinal entry cost (>= 1)
	diagonal_scale:     u64 // +72 multiplier for diagonal entry cost (>= 1 if FLAG_8WAY)
	heuristic_cardinal: u64 // +80 min cardinal step cost (0 = Dijkstra)
	heuristic_diagonal: u64 // +88 min diagonal step cost (0 = Dijkstra; valid octile cost if FLAG_8WAY & heuristic_cardinal > 0)
end
assert GridSearchConfig.SIZE == 96
assert GridSearchConfig.ALIGN == 8
assert GridSearchConfig.costs == 0
assert GridSearchConfig.workspace == 8
assert GridSearchConfig.workspace_bytes == 16
assert GridSearchConfig.path_out == 24
assert GridSearchConfig.path_cap == 32
assert GridSearchConfig.width == 36
assert GridSearchConfig.height == 40
assert GridSearchConfig.flags == 44
assert GridSearchConfig.start_x == 48
assert GridSearchConfig.start_y == 52
assert GridSearchConfig.goal_x == 56
assert GridSearchConfig.goal_y == 60
assert GridSearchConfig.cardinal_scale == 64
assert GridSearchConfig.diagonal_scale == 72
assert GridSearchConfig.heuristic_cardinal == 80
assert GridSearchConfig.heuristic_diagonal == 88

struct GridSearchResult, layout=c
	total_cost: u64 // +0  total shortest-path cost (0 on error or start == goal)
	path_len:   u32 // +8  number of cell IDs in path (includes start and goal)
	expanded:   u32 // +12 number of cells popped from frontier
end
assert GridSearchResult.SIZE == 16
assert GridSearchResult.ALIGN == 8
assert GridSearchResult.total_cost == 0
assert GridSearchResult.path_len == 8
assert GridSearchResult.expanded == 12

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function workspace_size(width: u32, height: u32): (u64, u64)
contract workspace_size
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

// hydro: function search(cfg: *const GridSearchConfig, out: *GridSearchResult): u64
contract search
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

// _heuristic(cfg, x, y) -> (status, h)
contract _heuristic
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

// ============================================================================
// Code Region (`region text`, Layer 1 freestanding)
// ============================================================================
region text, align=16

// workspace_size(width: u32, height: u32) -> (status: u64, bytes: u64)
// Returns checked byte count (40 * width * height) required for workspace.
workspace_size:
	do
		let w @ abi.arg0, h @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		t0 = w
		t0 <<= 32
		t0 >>= 32
		t1 = h
		t1 <<= 32
		t1 >>= 32
		if t0 == 0 then
			r0 = ERR_INVALID_INPUT
			r1 = 0
			ret
		end
		if t1 == 0 then
			r0 = ERR_INVALID_INPUT
			r1 = 0
			ret
		end
		t0 *= t1
		movi @t1, NONE
		if t0 >=u t1 then
			r0 = ERR_OVERFLOW
			r1 = 0
			ret
		end
		t1 = BYTES_PER_CELL
		t0 *= t1
		r1 = t0
		r0 = OK
		ret
	end

// _heuristic(cfg, x, y) -> (status, h)
// Dispatches to zero (Dijkstra), manhattan (4-way), chebyshev or octile (8-way).
_heuristic:
	do
		frame save abi.lr, abi.s0, align 16
			let cfg @ abi.arg0, x @ abi.arg1, y @ abi.arg2
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let gx @ abi.s0
			t0 = mem64[cfg + GridSearchConfig.heuristic_cardinal]
			if t0 == 0 then
				r0 = OK
				r1 = 0
				goto .ret
			end
			t1 = mem32[cfg + GridSearchConfig.flags]
			t1 &= FLAG_8WAY
			if t1 == 0 then
				// 4-way: manhattan(x, y, goal_x, goal_y, heuristic_cardinal)
				gx = mem32[cfg + GridSearchConfig.goal_x]
				a3 = mem32[cfg + GridSearchConfig.goal_y]
				a0 = x
				a1 = y
				a2 = gx
				if_abi win64_x64
					sub rsp, 48
					mov [rsp + 32], @t0
					call dist.manhattan
					add rsp, 48
				else
					if_arch aarch64
						mov x4, @t0
						bl dist.manhattan
					elseif_arch x86
						mov r8, @t0
						call dist.manhattan
					end
				end
				goto .ret
			end
			// 8-way: chebyshev if heuristic_diagonal == heuristic_cardinal, else octile
			t1 = mem64[cfg + GridSearchConfig.heuristic_diagonal]
			if t1 == t0 then
				gx = mem32[cfg + GridSearchConfig.goal_x]
				a3 = mem32[cfg + GridSearchConfig.goal_y]
				a0 = x
				a1 = y
				a2 = gx
				if_abi win64_x64
					sub rsp, 48
					mov [rsp + 32], @t0
					call dist.chebyshev
					add rsp, 48
				else
					if_arch aarch64
						mov x4, @t0
						bl dist.chebyshev
					elseif_arch x86
						mov r8, @t0
						call dist.chebyshev
					end
				end
				goto .ret
			end
			// octile(x, y, goal_x, goal_y, heuristic_cardinal, heuristic_diagonal)
			gx = mem32[cfg + GridSearchConfig.goal_x]
			a3 = mem32[cfg + GridSearchConfig.goal_y]
			a0 = x
			a1 = y
			a2 = gx
			if_abi win64_x64
				sub rsp, 48
				mov [rsp + 32], @t0
				mov [rsp + 40], @t1
				call dist.octile
				add rsp, 48
			else
				if_arch aarch64
					mov x4, @t0
					mov x5, @t1
					bl dist.octile
				elseif_arch x86
					mov r8, @t0
					mov r9, @t1
					call dist.octile
				end
			end
			.ret:
		end
		ret
	end

// search(cfg: *const GridSearchConfig, out: *GridSearchResult) -> status: u64
search:
	do
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hstate: heap.StableIndexedHeap, hcfg: heap.StableHeapConfig, pop_f: u64, pop_u: u32, expanded: u32, n_cells: u64, width: u64, height: u64, start_id: u64, goal_id: u64, p_g: u64, p_pos: u64, p_par: u64, g_u: u64, ux: u64, uy: u64, dir_lim: u64, dir: u64, nx: u64, ny: u64, vid: u64, new_g: u64), align 16

			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
			let s_cfg @ abi.s0, s_out @ abi.s1, s_costs @ abi.s2, s_flags @ abi.s3, s_tmp @ abi.s4

			if a1 == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			s_cfg = a0
			s_out = a1
			// Zero output struct immediately
			t0 = 0
			mem64[s_out + GridSearchResult.total_cost] = t0
			mem32[s_out + GridSearchResult.path_len] = t0:32
			mem32[s_out + GridSearchResult.expanded] = t0:32

			if s_cfg == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end

			// Validate pointers, alignment, flags, dimensions
			s_costs = mem64[s_cfg + GridSearchConfig.costs]
			if s_costs == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			t0 = mem64[s_cfg + GridSearchConfig.workspace]
			if t0 == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			t1 = t0
			t1 &= 7
			if t1 ~= 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end

			s_flags = mem32[s_cfg + GridSearchConfig.flags]
			t1 = s_flags
			t1 >>= 2
			if t1 ~= 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end

			t0 = mem32[s_cfg + GridSearchConfig.width]
			t1 = mem32[s_cfg + GridSearchConfig.height]
			if t0 == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			if t1 == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			mem64[stack + frame.width] = t0
			mem64[stack + frame.height] = t1

			// Validate start/goal bounds
			a0 = mem32[s_cfg + GridSearchConfig.start_x]
			if a0 >=u t0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			a1 = mem32[s_cfg + GridSearchConfig.start_y]
			if a1 >=u t1 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			a2 = mem32[s_cfg + GridSearchConfig.goal_x]
			if a2 >=u t0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			a3 = mem32[s_cfg + GridSearchConfig.goal_y]
			if a3 >=u t1 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end

			// Validate scales & heuristic parameters
			t0 = mem64[s_cfg + GridSearchConfig.cardinal_scale]
			if t0 == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end
			t0 = s_flags
			t0 &= FLAG_8WAY
			if t0 ~= 0 then
				t1 = mem64[s_cfg + GridSearchConfig.diagonal_scale]
				if t1 == 0 then
					r0 = ERR_INVALID_INPUT
					goto .ret
				end
			end

			t0 = mem64[s_cfg + GridSearchConfig.heuristic_cardinal]
			t1 = mem64[s_cfg + GridSearchConfig.heuristic_diagonal]
			if t0 == 0 then
				if t1 ~= 0 then
					r0 = ERR_INVALID_INPUT
					goto .ret
				end
			else
				a0 = s_flags
				a0 &= FLAG_8WAY
				if a0 ~= 0 then
					if t1 <u t0 then
						r0 = ERR_INVALID_INPUT
						goto .ret
					end
					a1 = t1
					a1 -= t0
					if a1 >u t0 then
						r0 = ERR_INVALID_INPUT
						goto .ret
					end
				end
			end

			// Check n_cells = width * height and workspace_bytes >= 40 * n_cells
			a0 = mem64[stack + frame.width]
			a1 = mem64[stack + frame.height]
			invoke workspace_size
			if r0 ~= OK then
				goto .ret
			end
			t0 = mem64[s_cfg + GridSearchConfig.workspace_bytes]
			if t0 <u r1 then
				r0 = ERR_CAPACITY
				goto .ret
			end
			// Check workspace pointer + workspace_bytes does not wrap
			t1 = mem64[s_cfg + GridSearchConfig.workspace]
			a0 = t1
			a0 += t0
			if a0 <u t1 then
				r0 = ERR_OVERFLOW
				goto .ret
			end

			// n_cells = width * height
			t0 = mem64[stack + frame.width]
			t1 = mem64[stack + frame.height]
			t0 *= t1
			mem64[stack + frame.n_cells] = t0

			// Compute start_id and goal_id
			a0 = mem32[s_cfg + GridSearchConfig.start_y]
			t1 = mem64[stack + frame.width]
			a0 *= t1
			a1 = mem32[s_cfg + GridSearchConfig.start_x]
			a0 += a1
			mem64[stack + frame.start_id] = a0

			a2 = mem32[s_cfg + GridSearchConfig.goal_y]
			a2 *= t1
			a3 = mem32[s_cfg + GridSearchConfig.goal_x]
			a2 += a3
			mem64[stack + frame.goal_id] = a2

			// Check start and goal are passable
			t0 = mem32[s_costs + a0 * 4]
			movi @t1, CELL_BLOCKED
			if t0 == t1 then
				r0 = ERR_NO_ROUTE
				goto .ret
			end
			t0 = mem32[s_costs + a2 * 4]
			if t0 == t1 then
				r0 = ERR_NO_ROUTE
				goto .ret
			end

			// Fast path: start == goal (handles 1x1 grids directly)
			if a0 == a2 then
				t0 = 1
				mem32[s_out + GridSearchResult.path_len] = t0:32
				mem32[s_out + GridSearchResult.expanded] = t0:32
				t1 = mem32[s_cfg + GridSearchConfig.path_cap]
				if t1 <u t0 then
					r0 = ERR_CAPACITY
					goto .ret
				end
				t1 = mem64[s_cfg + GridSearchConfig.path_out]
				if t1 == 0 then
					r0 = ERR_CAPACITY
					goto .ret
				end
				mem32[t1] = a0:32
				r0 = OK
				goto .ret
			end

			// Partition workspace:
			//   g_scores:     [0, 8*n)
			//   heap_entries: [8*n, 24*n)
			//   heap_tie:     [24*n, 32*n)
			//   heap_pos:     [32*n, 36*n)
			//   parents:      [36*n, 40*n)
			t0 = mem64[s_cfg + GridSearchConfig.workspace]
			t1 = mem64[stack + frame.n_cells]
			mem64[stack + frame.p_g] = t0
			a0 = t1
			a0 <<= 3
			t0 += a0
			mem64[stack + frame.hcfg + heap.StableHeapConfig.entries] = t0
			a1 = t1
			a1 <<= 4
			t0 += a1
			mem64[stack + frame.hcfg + heap.StableHeapConfig.order] = t0
			t0 += a0
			mem64[stack + frame.hcfg + heap.StableHeapConfig.pos_map] = t0
			mem64[stack + frame.p_pos] = t0
			a2 = t1
			a2 <<= 2
			t0 += a2
			mem64[stack + frame.p_par] = t0
			mem32[stack + frame.hcfg + heap.StableHeapConfig.cap] = t1:32
			a3 = 0
			mem32[stack + frame.hcfg + heap.StableHeapConfig._pad] = a3:32

			// Initialize g_scores[0..n-1] = INF_DIST and parents[0..n-1] = NONE
			a0 = mem64[stack + frame.p_g]
			a1 = mem64[stack + frame.p_par]
			movi @a2, INF_DIST
			movi @a3, NONE
			t0 = 0
			while t0 <u t1 do
				mem64[a0 + t0 * 8] = a2
				mem32[a1 + t0 * 4] = a3:32
				t0 += 1
			end

			// Initialize StableIndexedHeap
			addr_stack @a0, frame.hstate
			addr_stack @a1, frame.hcfg
			invoke heap.stable_init
			if r0 == 0 then
				r0 = ERR_INVALID_INPUT
				goto .ret
			end

			// Set g[start] = 0 and push start with f = h(start)
			t0 = mem64[stack + frame.p_g]
			t1 = mem64[stack + frame.start_id]
			a0 = 0
			mem64[t0 + t1 * 8] = a0
			mem32[stack + frame.expanded] = a0:32

			a0 = s_cfg
			a1 = mem32[s_cfg + GridSearchConfig.start_x]
			a2 = mem32[s_cfg + GridSearchConfig.start_y]
			invoke _heuristic
			if r0 ~= OK then
				r0 = ERR_OVERFLOW
				goto .ret
			end
			a1 := r1
			addr_stack @a0, frame.hstate
			a2 = mem64[stack + frame.start_id]
			a3 = 0
			invoke heap.stable_push_tie
			if r0 == 0 then
				r0 = ERR_CAPACITY
				goto .ret
			end

			// Set neighbor count: 8 if FLAG_8WAY else 4
			t0 = s_flags
			t0 &= FLAG_8WAY
			if t0 ~= 0 then
				t1 = 8
			else
				t1 = 4
			end
			mem64[stack + frame.dir_lim] = t1

			// Main search loop
			.main_loop:
			addr_stack @a0, frame.hstate
			addr_stack @a1, frame.pop_f
			addr_stack @a2, frame.pop_u
			invoke heap.stable_pop
			if r0 == 0 then
				t0 = mem32[stack + frame.expanded]
				mem32[s_out + GridSearchResult.expanded] = t0:32
				r0 = ERR_NO_ROUTE
				goto .ret
			end

			t0 = mem32[stack + frame.expanded]
			t0 += 1
			mem32[stack + frame.expanded] = t0:32

			s_tmp = mem32[stack + frame.pop_u]
			t1 = mem64[stack + frame.goal_id]
			if s_tmp == t1 then
				goto .found
			end

			// Load g_u = g_scores[u]
			t0 = mem64[stack + frame.p_g]
			t1 = mem64[t0 + s_tmp * 8]
			mem64[stack + frame.g_u] = t1

			// Compute uy = u / width, ux = u - uy * width
			t0 = mem64[stack + frame.width]
			if_arch aarch64
				udiv @a0, @s_tmp, @t0
				msub @r1, @a0, @t0, @s_tmp
			elseif_arch x86
				mov rax, @s_tmp
				xor edx, edx
				div @t0
				mov @a0, rax
			end
			mem64[stack + frame.uy] = a0
			mem64[stack + frame.ux] = r1

			// Relax all valid neighbors (dir = 0..dir_lim-1)
			t0 = 0
			mem64[stack + frame.dir] = t0
			.dir_loop:
			t0 = mem64[stack + frame.dir]
			t1 = mem64[stack + frame.dir_lim]
			if t0 >=u t1 then
				goto .main_loop
			end

			a0 = mem64[stack + frame.ux]
			a1 = mem64[stack + frame.uy]
			a2 = mem64[stack + frame.width]
			a3 = mem64[stack + frame.height]

			// Direction dispatch:
			// 0: (-1, 0), 1: (+1, 0), 2: (0, -1), 3: (0, +1),
			// 4: (-1, -1), 5: (+1, -1), 6: (-1, +1), 7: (+1, +1)
			match t0
				when 0 then
					if a0 == 0 then
						goto .next_dir
					end
					a0 -= 1
				when 1 then
					a0 += 1
					if a0 >=u a2 then
						goto .next_dir
					end
				when 2 then
					if a1 == 0 then
						goto .next_dir
					end
					a1 -= 1
				when 3 then
					a1 += 1
					if a1 >=u a3 then
						goto .next_dir
					end
				when 4 then
					if a0 == 0 then
						goto .next_dir
					end
					if a1 == 0 then
						goto .next_dir
					end
					a0 -= 1
					a1 -= 1
				when 5 then
					a0 += 1
					if a0 >=u a2 then
						goto .next_dir
					end
					if a1 == 0 then
						goto .next_dir
					end
					a1 -= 1
				when 6 then
					if a0 == 0 then
						goto .next_dir
					end
					a1 += 1
					if a1 >=u a3 then
						goto .next_dir
					end
					a0 -= 1
				else
					a0 += 1
					if a0 >=u a2 then
						goto .next_dir
					end
					a1 += 1
					if a1 >=u a3 then
						goto .next_dir
					end
			end

			mem64[stack + frame.nx] = a0
			mem64[stack + frame.ny] = a1

			// vid = ny * width + nx
			t1 = a1
			t1 *= a2
			t1 += a0
			mem64[stack + frame.vid] = t1

			// Check if destination cell is blocked
			a3 = mem32[s_costs + t1 * 4]
			movi @t1, CELL_BLOCKED
			if a3 == t1 then
				goto .next_dir
			end

			// Corner-cutting check for diagonal moves (dir >= 4)
			if t0 >=u 4 then
				t1 = s_flags
				t1 &= FLAG_NO_CORNER_CUT
				if t1 ~= 0 then
					// Check (nx, uy) and (ux, ny)
					t1 = mem64[stack + frame.uy]
					t1 *= a2
					t1 += a0
					t1 = mem32[s_costs + t1 * 4]
					movi @a0, CELL_BLOCKED
					if t1 == a0 then
						goto .next_dir
					end
					t1 = a1
					t1 *= a2
					a0 = mem64[stack + frame.ux]
					t1 += a0
					t1 = mem32[s_costs + t1 * 4]
					movi @a0, CELL_BLOCKED
					if t1 == a0 then
						goto .next_dir
					end
				end
			end

			// Compute step_cost = cell_cost * scale (checked 128-bit mul)
			if t0 >=u 4 then
				t1 = mem64[s_cfg + GridSearchConfig.diagonal_scale]
			else
				t1 = mem64[s_cfg + GridSearchConfig.cardinal_scale]
			end
			if_arch aarch64
				umulh @a0, @a3, @t1
				mul @t0, @a3, @t1
			elseif_arch x86
				mov rax, @a3
				mul @t1
				mov @a0, rdx
				mov @t0, rax
			end
			if a0 ~= 0 then
				r0 = ERR_OVERFLOW
				goto .ret
			end

			// new_g = g_u + step_cost (checked u64 add; reject INF_DIST sentinel)
			t1 = mem64[stack + frame.g_u]
			t0 += t1
			if t0 <u t1 then
				r0 = ERR_OVERFLOW
				goto .ret
			end
			movi @a0, INF_DIST
			if t0 == a0 then
				r0 = ERR_OVERFLOW
				goto .ret
			end

			// Relax if new_g < g_scores[vid]
			a1 = mem64[stack + frame.p_g]
			a2 = mem64[stack + frame.vid]
			a3 = mem64[a1 + a2 * 8]
			if t0 >=u a3 then
				goto .next_dir
			end
			mem64[stack + frame.new_g] = t0

			// Compute h(nx, ny) and new_f = new_g + h (checked u64 add)
			a0 = s_cfg
			a1 = mem64[stack + frame.nx]
			a2 = mem64[stack + frame.ny]
			invoke _heuristic
			if r0 ~= OK then
				r0 = ERR_OVERFLOW
				goto .ret
			end
			t0 = mem64[stack + frame.new_g]
			t1 = t0
			t1 += r1
			if t1 <u t0 then
				r0 = ERR_OVERFLOW
				goto .ret
			end

			// Commit g_scores[vid] = new_g, parents[vid] = u
			a0 = mem64[stack + frame.p_g]
			a1 = mem64[stack + frame.vid]
			mem64[a0 + a1 * 8] = t0
			a2 = mem64[stack + frame.p_par]
			mem32[a2 + a1 * 4] = s_tmp:32

			// Update frontier: decrease_key if in heap, else push_tie(new_f, vid, 0)
			a3 = mem64[stack + frame.p_pos]
			a0 = mem32[a3 + a1 * 4]
			movi @a2, NONE
			if a0 ~= a2 then
				addr_stack @a0, frame.hstate
				a1 = mem64[stack + frame.vid]
				a2 = t1
				invoke heap.stable_decrease_key
				if r0 == 0 then
					r0 = ERR_INVALID_INPUT
					goto .ret
				end
			else
				addr_stack @a0, frame.hstate
				a2 = mem64[stack + frame.vid]
				a1 = t1
				a3 = 0
				invoke heap.stable_push_tie
				if r0 == 0 then
					r0 = ERR_CAPACITY
					goto .ret
				end
			end

			.next_dir:
			t0 = mem64[stack + frame.dir]
			t0 += 1
			mem64[stack + frame.dir] = t0
			goto .dir_loop

			// Reconstruct path from goal_id back to start_id
			.found:
			t0 = mem64[stack + frame.p_g]
			t1 = mem64[stack + frame.goal_id]
			a0 = mem64[t0 + t1 * 8]
			mem64[s_out + GridSearchResult.total_cost] = a0
			a1 = mem32[stack + frame.expanded]
			mem32[s_out + GridSearchResult.expanded] = a1:32

			// Pass 1: count path length
			a2 = mem64[stack + frame.p_par]
			a3 = mem64[stack + frame.start_id]
			movi @a0, NONE
			t0 = 1
			while t1 ~= a3 do
				t1 = mem32[a2 + t1 * 4]
				if t1 == a0 then
					r0 = ERR_NO_ROUTE
					goto .ret
				end
				t0 += 1
			end
			mem32[s_out + GridSearchResult.path_len] = t0:32

			// Validate path_out buffer capacity
			a0 = mem32[s_cfg + GridSearchConfig.path_cap]
			if t0 >u a0 then
				r0 = ERR_CAPACITY
				goto .ret
			end
			a1 = mem64[s_cfg + GridSearchConfig.path_out]
			if a1 == 0 then
				r0 = ERR_CAPACITY
				goto .ret
			end

			// Pass 2: write path in forward order (start..goal)
			t1 = mem64[stack + frame.goal_id]
			while t0 >u 0 do
				t0 -= 1
				mem32[a1 + t0 * 4] = t1:32
				if t0 >u 0 then
					t1 = mem32[a2 + t1 * 4]
				end
			end

			r0 = OK
			.ret:
		end
		ret
	end

end
