#!/usr/bin/env bash
# tests/test_std_graph_grid_search.sh — std/graph/grid_search.asm & std/i386/graph/grid_search.asm
# Tests 0-byte import, 6-ABI + i386 contracts, Python shortest-path oracle on random & tricky grids,
# edge cases (1x1, rectangular, disconnected, blocked corners, decrease-key, ties, overflow, capacity),
# x86-64 / AArch64 / i386 parity, and complete-search benchmarks.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/test_std_graph_grid_search.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

PASS=0
FAIL=0
pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1" >&2; FAIL=$((FAIL + 1)); }

echo "=== 1. Zero-byte import & 6-ABI / i386 static checks ==="
sapphire_zero_import "$SAPPHIRE" "std/graph/grid_search.asm" "$TMP" \
	&& pass "std/graph/grid_search.asm 0-byte import across 6 ABIs" \
	|| fail "std/graph/grid_search.asm 0-byte import failed"

sapphire_six_abi_check "$SAPPHIRE" "std/graph/grid_search.asm" \
	&& pass "std/graph/grid_search.asm 6-ABI contracts + pin-safe + --no-simd + --fmt" \
	|| fail "std/graph/grid_search.asm 6-ABI check failed"

for tgt in sysv_x86 win32_x86; do
	printf 'import "std/i386/graph/grid_search.asm" as grid\n' > "$TMP/imp32.asm"
	"$SAPPHIRE" build -t "$tgt" "$TMP/imp32.asm" -o "$TMP/imp32_$tgt.bin"
	if [[ ! -s "$TMP/imp32_$tgt.bin" ]]; then
		pass "std/i386/graph/grid_search.asm 0-byte import on $tgt"
	else
		fail "std/i386/graph/grid_search.asm emitted bytes on $tgt"
	fi
done

"$SAPPHIRE" check -t sysv_x86,win32_x86 --check-unemitted --contracts --lint --fmt \
	std/i386/graph/grid_search.asm > "$TMP/chk32.out" 2>&1 \
	&& [[ $(grep -c '^# check summary: 24 proven, 0 violated, 0 unproven, 0 findings$' "$TMP/chk32.out") -eq 2 ]] \
	&& pass "std/i386/graph/grid_search.asm 24/24 PROVEN on sysv_x86 & win32_x86" \
	|| { cat "$TMP/chk32.out"; fail "std/i386/graph/grid_search.asm check failed"; }

"$SAPPHIRE" advise --intent --contracts --check-unemitted -t sysv_x86 \
	std/i386/graph/grid_search.asm > "$TMP/align32.out" 2>&1 || true
if grep -q 'std/i386/graph/grid_search\.asm:.*\[call-stack-unaligned\]' "$TMP/align32.out"; then
	cat "$TMP/align32.out" >&2
	fail "std/i386/graph/grid_search.asm has [call-stack-unaligned] on sysv_x86"
else
	pass "std/i386/graph/grid_search.asm satisfies 16-byte sysv_x86 call-stack alignment"
fi

echo "=== 2. Build 64-bit (x86-64 + AArch64) and 32-bit (i386) objects ==="
cat > "$TMP/bundle64.asm" <<EOF
import "$ROOT/std/ds/heap.hydro" as heap
import "$ROOT/std/graph/distance.asm" as dist
import "$ROOT/std/graph/grid_search.asm" as grid

contract gs_workspace_size
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract gs_search
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

region text, align=16
	emit heap.indexed
	emit heap.stable
	emit dist.text
	emit grid.text

gs_workspace_size:
	do
		tail_invoke grid.workspace_size
	end

gs_search:
	do
		tail_invoke grid.search
	end
end
EOF

cat > "$TMP/bundle32.asm" <<EOF
import "$ROOT/std/i386/heap.asm" as heap
import "$ROOT/std/i386/graph/distance.asm" as dist
import "$ROOT/std/i386/graph/grid_search.asm" as grid

contract gs_workspace_size
	stack_args 12
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 16
	stack_net 0
end

contract gs_search
	stack_args 8
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 544
	stack_net 0
end

region text, align=16
	emit heap.stable
	emit dist.text
	emit grid.text

gs_workspace_size:
	jmp grid.workspace_size

gs_search:
	jmp grid.search
end
EOF

"$SAPPHIRE" export --allow-non-c-abi -t sysv_x64 "$TMP/bundle64.asm::gs_workspace_size,gs_search" -o "$TMP/gs_x64.o"
"$SAPPHIRE" export --allow-non-c-abi -t aapcs64 "$TMP/bundle64.asm::gs_workspace_size,gs_search" -o "$TMP/gs_a64.o"
"$SAPPHIRE" export -t sysv_x86 "$TMP/bundle32.asm::gs_workspace_size,gs_search" -o "$TMP/gs_i386.o"
if readelf -rW "$TMP/gs_i386.o" | grep -q 'R_386'; then
	fail "sysv_x86 grid_search bundle has relocations (not PIC-clean)"
else
	pass "sysv_x86 grid_search bundle is PIC-clean (0 relocations)"
fi

echo "=== 3. Differential oracle (Python) + edge cases + benchmarks (x86-64) ==="
gcc -shared -o "$TMP/libgs_x64.so" "$TMP/gs_x64.o"
python3 - "$TMP/libgs_x64.so" <<'PYEOF'
import ctypes, heapq, random, sys, time

lib = ctypes.CDLL(sys.argv[1])

OK, ERR_NO_ROUTE, ERR_INVALID_INPUT, ERR_OVERFLOW, ERR_CAPACITY = 0, 1, 2, 3, 4
FLAG_8WAY, FLAG_NO_CORNER_CUT = 1, 2
CELL_BLOCKED = 0xFFFFFFFF

class WsRes(ctypes.Structure):
    _fields_ = [("status", ctypes.c_uint64), ("bytes", ctypes.c_uint64)]

class GridSearchConfig(ctypes.Structure):
    _fields_ = [
        ("costs", ctypes.c_void_p),
        ("workspace", ctypes.c_void_p),
        ("workspace_bytes", ctypes.c_uint64),
        ("path_out", ctypes.c_void_p),
        ("path_cap", ctypes.c_uint32),
        ("width", ctypes.c_uint32),
        ("height", ctypes.c_uint32),
        ("flags", ctypes.c_uint32),
        ("start_x", ctypes.c_uint32),
        ("start_y", ctypes.c_uint32),
        ("goal_x", ctypes.c_uint32),
        ("goal_y", ctypes.c_uint32),
        ("cardinal_scale", ctypes.c_uint64),
        ("diagonal_scale", ctypes.c_uint64),
        ("heuristic_cardinal", ctypes.c_uint64),
        ("heuristic_diagonal", ctypes.c_uint64),
    ]

class GridSearchResult(ctypes.Structure):
    _fields_ = [
        ("total_cost", ctypes.c_uint64),
        ("path_len", ctypes.c_uint32),
        ("expanded", ctypes.c_uint32),
    ]

lib.gs_workspace_size.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
lib.gs_workspace_size.restype = WsRes
lib.gs_search.argtypes = [ctypes.POINTER(GridSearchConfig), ctypes.POINTER(GridSearchResult)]
lib.gs_search.restype = ctypes.c_uint64

def py_oracle(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale):
    if costs[sy*w + sx] == CELL_BLOCKED or costs[gy*w + gx] == CELL_BLOCKED:
        return None
    if sx == gx and sy == gy:
        return 0
    eight = bool(flags & FLAG_8WAY)
    no_cc = bool(flags & FLAG_NO_CORNER_CUT)
    dirs = [(-1,0,c_scale,False),(1,0,c_scale,False),(0,-1,c_scale,False),(0,1,c_scale,False)]
    if eight:
        dirs += [(-1,-1,d_scale,True),(1,-1,d_scale,True),(-1,1,d_scale,True),(1,1,d_scale,True)]
    dist = [None]*(w*h)
    sid, gid = sy*w + sx, gy*w + gx
    dist[sid] = 0
    pq = [(0, sid)]
    while pq:
        g, u = heapq.heappop(pq)
        if g != dist[u]: continue
        if u == gid: return g
        ux, uy = u % w, u // w
        for dx, dy, sc, is_diag in dirs:
            nx, ny = ux + dx, uy + dy
            if 0 <= nx < w and 0 <= ny < h:
                v = ny*w + nx
                if costs[v] == CELL_BLOCKED: continue
                if is_diag and no_cc:
                    if costs[uy*w + nx] == CELL_BLOCKED or costs[ny*w + ux] == CELL_BLOCKED:
                        continue
                ng = g + costs[v] * sc
                if dist[v] is None or ng < dist[v]:
                    dist[v] = ng
                    heapq.heappush(pq, (ng, v))
    return None

def run_search(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale, hc, hd, path_cap=None, ws_bytes=None):
    wsr = lib.gs_workspace_size(w, h)
    assert wsr.status == OK
    need = wsr.bytes if ws_bytes is None else ws_bytes
    # 8-byte aligned workspace via c_uint64 array
    ws_arr = (ctypes.c_uint64 * ((max(need, 8) + 7) // 8))()
    c_arr = (ctypes.c_uint32 * (w * h))(*costs)
    pcap = w * h if path_cap is None else path_cap
    p_arr = (ctypes.c_uint32 * max(pcap, 1))()
    cfg = GridSearchConfig(
        ctypes.addressof(c_arr), ctypes.addressof(ws_arr), need,
        ctypes.addressof(p_arr) if pcap > 0 else 0, pcap,
        w, h, flags, sx, sy, gx, gy, c_scale, d_scale, hc, hd
    )
    res = GridSearchResult()
    st = lib.gs_search(ctypes.byref(cfg), ctypes.byref(res))
    path = [p_arr[i] for i in range(res.path_len)] if st == OK else []
    return st, res, path

def verify_path(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale, path, expected_cost):
    assert len(path) >= 1
    assert path[0] == sy * w + sx
    assert path[-1] == gy * w + gx
    eight = bool(flags & FLAG_8WAY)
    no_cc = bool(flags & FLAG_NO_CORNER_CUT)
    total = 0
    for i in range(len(path)):
        cid = path[i]
        assert 0 <= cid < w * h and costs[cid] != CELL_BLOCKED
        if i > 0:
            ux, uy = path[i-1] % w, path[i-1] // w
            vx, vy = cid % w, cid // w
            dx, dy = abs(vx - ux), abs(vy - uy)
            assert dx <= 1 and dy <= 1 and (dx + dy) > 0
            if dx == 1 and dy == 1:
                assert eight
                if no_cc:
                    assert costs[uy*w + vx] != CELL_BLOCKED and costs[vy*w + ux] != CELL_BLOCKED
                total += costs[cid] * d_scale
            else:
                total += costs[cid] * c_scale
    assert total == expected_cost, (total, expected_cost)

# 1. Edge cases: 1x1 passable, 1x1 blocked, 1x1 undersized path buffer
st, res, path = run_search(1, 1, [5], 0, 0, 0, 0, 0, 1, 1, 0, 0)
assert st == OK and res.total_cost == 0 and path == [0]
st, res, _ = run_search(1, 1, [CELL_BLOCKED], 0, 0, 0, 0, 0, 1, 1, 0, 0)
assert st == ERR_NO_ROUTE
st, res, _ = run_search(1, 1, [5], 0, 0, 0, 0, 0, 1, 1, 0, 0, path_cap=0)
assert st == ERR_CAPACITY and res.path_len == 1

# 2. Corner-cutting on vs off on 2x2 diagonal block
#   [1, X]
#   [X, 1]
costs_cc = [1, CELL_BLOCKED, CELL_BLOCKED, 1]
st, res, path = run_search(2, 2, costs_cc, 0, 0, 1, 1, FLAG_8WAY, 10, 14, 10, 14)
assert st == OK and res.total_cost == 14 and path == [0, 3]
st, res, _ = run_search(2, 2, costs_cc, 0, 0, 1, 1, FLAG_8WAY | FLAG_NO_CORNER_CUT, 10, 14, 10, 14)
assert st == ERR_NO_ROUTE

# 3. Genuine decrease-key stress: 8-way unequal scales (cardinal=10, diagonal=18)
#    On 2x2 grid [1, 1, 1, 10]: (0,0)->(1,1) diagonally pushes id=3 with g=180;
#    then popping id=1 (g=10) relaxes id=3 cardinally to g=10+100=110 < 180 via stable_decrease_key!
st, res, path = run_search(2, 2, [1, 1, 1, 10], 0, 0, 1, 1, FLAG_8WAY, 10, 18, 0, 0)
assert st == OK and res.total_cost == 110 and path == [0, 1, 3], (st, res.total_cost, path)
# Also verify 8-way A* with octile(10, 18) triggers the same decrease-key and optimal cost
st, res, path = run_search(2, 2, [1, 1, 1, 10], 0, 0, 1, 1, FLAG_8WAY, 10, 18, 10, 18)
assert st == OK and res.total_cost == 110 and path == [0, 1, 3], (st, res.total_cost, path)

# 3b. Explicit equal-cost deterministic tie-breaking: (f, cell_id) ascending
#     On 2x2 uniform 4-way grid, id=1 and id=2 tie at f=1; id=1 must win -> path [0, 1, 3]
st, res, path = run_search(2, 2, [1, 1, 1, 1], 0, 0, 1, 1, 0, 1, 1, 0, 0)
assert st == OK and res.total_cost == 2 and path == [0, 1, 3], (st, res.total_cost, path)

# 3c. Unaligned workspace pointer rejected with ERR_INVALID_INPUT
ws_unaligned = (ctypes.c_uint8 * (40 * 4 + 16))()
c_unaligned = (ctypes.c_uint32 * 4)(1, 1, 1, 1)
p_unaligned = (ctypes.c_uint32 * 4)()
cfg_unaligned = GridSearchConfig(
    ctypes.addressof(c_unaligned), ctypes.addressof(ws_unaligned) + 4, 40 * 4,
    ctypes.addressof(p_unaligned), 4, 2, 2, 0, 0, 0, 1, 1, 1, 1, 0, 0
)
res_unaligned = GridSearchResult()
assert lib.gs_search(ctypes.byref(cfg_unaligned), ctypes.byref(res_unaligned)) == ERR_INVALID_INPUT

# 4. Undersized workspace & undersized path_out
wsr = lib.gs_workspace_size(5, 5)
assert wsr.status == OK and wsr.bytes == 40 * 25
st, res, _ = run_search(5, 5, [1]*25, 0, 0, 4, 4, 0, 1, 1, 0, 0, ws_bytes=wsr.bytes - 1)
assert st == ERR_CAPACITY
st, res, _ = run_search(5, 5, [1]*25, 0, 0, 4, 4, 0, 1, 1, 0, 0, path_cap=5)
assert st == ERR_CAPACITY and res.path_len == 9 and res.total_cost == 8

# 5. Cost overflow (step_cost mul overflow & g + step_cost overflow)
st, res, _ = run_search(2, 1, [1, 0xFFFFFFFE], 0, 0, 1, 0, 0, 1 << 40, 1, 0, 0)
assert st == ERR_OVERFLOW
st, res, _ = run_search(3, 1, [1, 0xFFFFFFFF - 1, 0xFFFFFFFF - 1], 0, 0, 2, 0, 0, (1 << 32), 1, 0, 0)
assert st == ERR_OVERFLOW

# 6. Invalid inputs
assert lib.gs_workspace_size(0, 5).status == ERR_INVALID_INPUT
assert lib.gs_workspace_size(65536, 65536).status == ERR_OVERFLOW
assert lib.gs_search(None, None) == ERR_INVALID_INPUT
res = GridSearchResult()
assert lib.gs_search(None, ctypes.byref(res)) == ERR_INVALID_INPUT

# 7. Randomized differential oracle across 60 grids (rectangular, 4-way, 8-way, corner-cut on/off, Dijkstra & A*)
rng = random.Random(340)
for trial in range(60):
    w = rng.choice([1, 2, 3, 5, 8, 13, 17])
    h = rng.choice([1, 2, 3, 5, 9, 11, 15])
    min_c = rng.choice([0, 1, 2, 3])
    costs = [CELL_BLOCKED if rng.random() < 0.22 else rng.randint(min_c, min_c + 20) for _ in range(w*h)]
    sx, sy = rng.randrange(w), rng.randrange(h)
    gx, gy = rng.randrange(w), rng.randrange(h)
    flags = rng.choice([0, FLAG_8WAY, FLAG_8WAY | FLAG_NO_CORNER_CUT])
    c_scale = rng.choice([1, 10])
    d_scale = c_scale if c_scale == 1 else rng.choice([10, 14, 20])
    opt = py_oracle(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale)

    # Dijkstra
    st_d, res_d, path_d = run_search(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale, 0, 0)
    if opt is None:
        assert st_d == ERR_NO_ROUTE, f"trial {trial}: expected NO_ROUTE, got {st_d}"
    else:
        assert st_d == OK and res_d.total_cost == opt, f"trial {trial}: {st_d} {res_d.total_cost} vs {opt}"
        verify_path(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale, path_d, opt)

    # A* (when min_c >= 1, admissible lower bound exists)
    if min_c >= 1:
        hc = min_c * c_scale
        hd = (min_c * d_scale) if (flags & FLAG_8WAY) else 0
        st_a, res_a, path_a = run_search(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale, hc, hd)
        if opt is None:
            assert st_a == ERR_NO_ROUTE
        else:
            assert st_a == OK and res_a.total_cost == opt
            verify_path(w, h, costs, sx, sy, gx, gy, flags, c_scale, d_scale, path_a, opt)
            assert res_a.expanded <= res_d.expanded, f"A* expanded {res_a.expanded} > Dijkstra {res_d.expanded}"

print("  Oracle: 60 random/tricky grids (Dijkstra + A*, 4-way & 8-way, corner-cut on/off) OK")

# 8. Complete-search benchmarks (init + search + path reconstruction)
for sz in (64, 128):
    rng = random.Random(sz * 100)
    costs = [CELL_BLOCKED if rng.random() < 0.18 else rng.randint(1, 5) for _ in range(sz*sz)]
    costs[0] = 1
    costs[sz*sz - 1] = 1
    wsr = lib.gs_workspace_size(sz, sz)
    ws_arr = (ctypes.c_uint64 * ((wsr.bytes + 7) // 8))()
    c_arr = (ctypes.c_uint32 * (sz*sz))(*costs)
    p_arr = (ctypes.c_uint32 * (sz*sz))()
    iters = 50 if sz == 64 else 15
    for label, flags, hc, hd in [
        ("4-way Dijkstra", 0, 0, 0),
        ("4-way A* (Manh)", 0, 10, 0),
        ("8-way Dijkstra", FLAG_8WAY | FLAG_NO_CORNER_CUT, 0, 0),
        ("8-way A* (Octile)", FLAG_8WAY | FLAG_NO_CORNER_CUT, 10, 14),
    ]:
        cfg = GridSearchConfig(
            ctypes.addressof(c_arr), ctypes.addressof(ws_arr), wsr.bytes,
            ctypes.addressof(p_arr), sz*sz, sz, sz, flags,
            0, 0, sz - 1, sz - 1, 10, 14, hc, hd
        )
        res = GridSearchResult()
        t0 = time.perf_counter()
        for _ in range(iters):
            st = lib.gs_search(ctypes.byref(cfg), ctypes.byref(res))
            assert st == OK
        dt_us = (time.perf_counter() - t0) * 1e6 / iters
        print(f"  [BENCH] {sz}x{sz} {label:18s}: {dt_us:8.1f} us/search  (cost={res.total_cost}, len={res.path_len}, expanded={res.expanded})")
PYEOF
pass "x86-64 oracle, edge cases & benchmarks passed"

echo "=== 4. Cross-arch parity (x86-64 vs AArch64 vs i386 deterministic path digest) ==="
cat > "$TMP/parity64.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { uint64_t status; uint64_t bytes; } WsRes;
typedef struct {
	const uint32_t *costs;
	void *workspace;
	uint64_t workspace_bytes;
	uint32_t *path_out;
	uint32_t path_cap, width, height, flags;
	uint32_t start_x, start_y, goal_x, goal_y;
	uint64_t cardinal_scale, diagonal_scale;
	uint64_t heuristic_cardinal, heuristic_diagonal;
} GridSearchConfig;
typedef struct { uint64_t total_cost; uint32_t path_len; uint32_t expanded; } GridSearchResult;

extern WsRes gs_workspace_size(uint32_t w, uint32_t h);
extern uint64_t gs_search(const GridSearchConfig *cfg, GridSearchResult *out);

int main(void) {
	enum { W = 13, H = 9, N = W * H };
	uint32_t costs[N];
	uint64_t ws[(40 * N + 7) / 8];
	uint32_t path[N];
	uint32_t s = 0x12345678u;
	for (int i = 0; i < N; i++) {
		s = s * 1664525u + 1013904223u;
		costs[i] = ((s >> 24) < 40) ? 0xFFFFFFFFu : (1u + ((s >> 16) % 7u));
	}
	costs[0] = 1; costs[N - 1] = 1;
	uint64_t hash = 14695981039346656037ULL;
	uint32_t modes[3] = { 0, 1, 3 };
	for (int m = 0; m < 3; m++) {
		for (int astar = 0; astar < 2; astar++) {
			GridSearchConfig cfg = {
				costs, ws, sizeof(ws), path, N, W, H, modes[m],
				0, 0, W - 1, H - 1, 10, 14,
				astar ? 10 : 0, (astar && (modes[m] & 1)) ? 14 : 0
			};
			GridSearchResult res;
			uint64_t st = gs_search(&cfg, &res);
			hash ^= st; hash *= 1099511628211ULL;
			hash ^= res.total_cost; hash *= 1099511628211ULL;
			hash ^= res.path_len; hash *= 1099511628211ULL;
			hash ^= res.expanded; hash *= 1099511628211ULL;
			if (st == 0) {
				for (uint32_t i = 0; i < res.path_len; i++) {
					hash ^= path[i]; hash *= 1099511628211ULL;
				}
			}
		}
	}
	/* Negative check: 4-byte-only aligned workspace must be rejected (requires 8-byte alignment) */
	GridSearchConfig bad_cfg = {
		costs, (char *)ws + 4, (uint32_t)(sizeof(ws) - 4), path, N, W, H, 0,
		0, 0, W - 1, H - 1, 10, 14, 0, 0
	};
	GridSearchResult bad_res;
	if (gs_search(&bad_cfg, &bad_res) != 2u) {
		fprintf(stderr, "FAIL: i386 unaligned workspace not rejected\n");
		return 1;
	}
	printf("DIGEST=%016llx\n", (unsigned long long)hash);
	return 0;
}
EOF

cat > "$TMP/parity32.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
	const uint32_t *costs;
	void *workspace;
	uint32_t workspace_bytes;
	uint32_t *path_out;
	uint32_t path_cap, width, height, flags;
	uint32_t start_x, start_y, goal_x, goal_y;
	uint64_t cardinal_scale, diagonal_scale;
	uint64_t heuristic_cardinal, heuristic_diagonal;
} GridSearchConfig;
typedef struct { uint64_t total_cost; uint32_t path_len; uint32_t expanded; } GridSearchResult;

extern uint32_t gs_workspace_size(uint32_t w, uint32_t h, uint32_t *out_bytes);
extern uint32_t gs_search(const GridSearchConfig *cfg, GridSearchResult *out);

int main(void) {
	enum { W = 13, H = 9, N = W * H };
	uint32_t costs[N];
	uint64_t ws[(40 * N + 7) / 8];
	uint32_t path[N];
	uint32_t s = 0x12345678u;
	for (int i = 0; i < N; i++) {
		s = s * 1664525u + 1013904223u;
		costs[i] = ((s >> 24) < 40) ? 0xFFFFFFFFu : (1u + ((s >> 16) % 7u));
	}
	costs[0] = 1; costs[N - 1] = 1;
	uint64_t hash = 14695981039346656037ULL;
	uint32_t modes[3] = { 0, 1, 3 };
	for (int m = 0; m < 3; m++) {
		for (int astar = 0; astar < 2; astar++) {
			GridSearchConfig cfg = {
				costs, ws, (uint32_t)sizeof(ws), path, N, W, H, modes[m],
				0, 0, W - 1, H - 1, 10, 14,
				astar ? 10 : 0, (astar && (modes[m] & 1)) ? 14 : 0
			};
			GridSearchResult res;
			uint32_t st = gs_search(&cfg, &res);
			hash ^= st; hash *= 1099511628211ULL;
			hash ^= res.total_cost; hash *= 1099511628211ULL;
			hash ^= res.path_len; hash *= 1099511628211ULL;
			hash ^= res.expanded; hash *= 1099511628211ULL;
			if (st == 0) {
				for (uint32_t i = 0; i < res.path_len; i++) {
					hash ^= path[i]; hash *= 1099511628211ULL;
				}
			}
		}
	}
	/* Negative check: 4-byte-only aligned workspace must be rejected (requires 8-byte alignment) */
	GridSearchConfig bad_cfg = {
		costs, (char *)ws + 4, (uint32_t)(sizeof(ws) - 4), path, N, W, H, 0,
		0, 0, W - 1, H - 1, 10, 14, 0, 0
	};
	GridSearchResult bad_res;
	if (gs_search(&bad_cfg, &bad_res) != 2u) {
		fprintf(stderr, "FAIL: i386 unaligned workspace not rejected\n");
		return 1;
	}
	printf("DIGEST=%016llx\n", (unsigned long long)hash);
	return 0;
}
EOF

gcc -O2 -Wall -Wextra "$TMP/parity64.c" "$TMP/gs_x64.o" -o "$TMP/par_x64"
DIG_X64="$(run_x64 "$TMP/par_x64")"
echo "  x86-64: $DIG_X64"

if [[ "$A64_CAN_RUN" -eq 1 ]]; then
	"$A64_CC" -O2 -Wall -Wextra "$TMP/parity64.c" "$TMP/gs_a64.o" -o "$TMP/par_a64"
	DIG_A64="$(run_a64 "$TMP/par_a64")"
	echo "  AArch64: $DIG_A64"
	[[ "$DIG_A64" == "$DIG_X64" ]] && pass "AArch64 deterministic search parity matches x86-64" || fail "AArch64 parity mismatch"
fi

if printf 'int main(void){return 0;}\n' | gcc -m32 -x c - -o "$TMP/p32" 2>/dev/null && "$TMP/p32"; then
	gcc -m32 -O2 -Wall -Wextra "$TMP/parity32.c" "$TMP/gs_i386.o" -o "$TMP/par_i386"
	DIG_32="$("$TMP/par_i386")"
	echo "  i386:   $DIG_32"
	[[ "$DIG_32" == "$DIG_X64" ]] && pass "i386 deterministic search parity matches x86-64" || fail "i386 parity mismatch"
fi

echo ""
echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
