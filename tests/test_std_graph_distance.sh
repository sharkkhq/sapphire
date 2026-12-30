#!/usr/bin/env bash
# tests/test_std_graph_distance.sh — std/graph/distance.asm & std/i386/graph/distance.asm
# Tests 0-byte import, 6-ABI + i386 contracts, symmetry, extreme i64 coordinates,
# octile boundary & invalid ratios, overflow, admissibility, and x86-64/AArch64/i386 parity.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/test_std_graph_distance.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

PASS=0
FAIL=0
pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1" >&2; FAIL=$((FAIL + 1)); }

echo "=== 1. Zero-byte import & 6-ABI / i386 static checks ==="
sapphire_zero_import "$SAPPHIRE" "std/graph/distance.asm" "$TMP" \
	&& pass "std/graph/distance.asm 0-byte import across 6 ABIs" \
	|| fail "std/graph/distance.asm 0-byte import failed"

sapphire_six_abi_check "$SAPPHIRE" "std/graph/distance.asm" \
	&& pass "std/graph/distance.asm 6-ABI contracts + pin-safe + --no-simd + --fmt" \
	|| fail "std/graph/distance.asm 6-ABI check failed"

for tgt in sysv_x86 win32_x86; do
	printf 'import "std/i386/graph/distance.asm" as dist\n' > "$TMP/imp32.asm"
	"$SAPPHIRE" build -t "$tgt" "$TMP/imp32.asm" -o "$TMP/imp32_$tgt.bin"
	if [[ ! -s "$TMP/imp32_$tgt.bin" ]]; then
		pass "std/i386/graph/distance.asm 0-byte import on $tgt"
	else
		fail "std/i386/graph/distance.asm emitted bytes on $tgt"
	fi
done

"$SAPPHIRE" check -t sysv_x86,win32_x86 --contracts --emit obj --lint --fmt \
	std/i386/graph/distance.asm > "$TMP/chk32.out" 2>&1 \
	&& [[ $(grep -c '^# check summary: 5 proven, 0 violated, 0 unproven, 0 findings$' "$TMP/chk32.out") -eq 2 ]] \
	&& pass "std/i386/graph/distance.asm 5/5 PROVEN on sysv_x86 & win32_x86" \
	|| { cat "$TMP/chk32.out"; fail "std/i386/graph/distance.asm check failed"; }

"$SAPPHIRE" advise --intent --contracts --check-unemitted -t sysv_x86 \
	std/i386/graph/distance.asm > "$TMP/align32.out" 2>&1 || true
if grep -q 'std/i386/graph/distance\.asm:.*\[call-stack-unaligned\]' "$TMP/align32.out"; then
	cat "$TMP/align32.out" >&2
	fail "std/i386/graph/distance.asm has [call-stack-unaligned] on sysv_x86"
else
	pass "std/i386/graph/distance.asm satisfies 16-byte sysv_x86 call-stack alignment"
fi

echo "=== 2. Build 64-bit (x86-64 + AArch64) and 32-bit (i386) objects ==="
"$SAPPHIRE" export --allow-non-c-abi -t sysv_x64 "std/graph/distance.asm::manhattan,chebyshev,octile" -o "$TMP/dist_x64.o"
"$SAPPHIRE" export --allow-non-c-abi -t aapcs64 "std/graph/distance.asm::manhattan,chebyshev,octile" -o "$TMP/dist_a64.o"
"$SAPPHIRE" export -t sysv_x86 "std/i386/graph/distance.asm::manhattan,chebyshev,octile" -o "$TMP/dist_i386.o"
if readelf -rW "$TMP/dist_i386.o" | grep -q 'R_386'; then
	fail "sysv_x86 distance object has relocations (not PIC-clean)"
else
	pass "sysv_x86 distance object is PIC-clean (0 relocations)"
fi

cat > "$TMP/test64.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <limits.h>

typedef struct { uint64_t status; uint64_t dist; } DistRes;
extern DistRes manhattan(int64_t x0, int64_t y0, int64_t x1, int64_t y1, uint64_t c);
extern DistRes chebyshev(int64_t x0, int64_t y0, int64_t x1, int64_t y1, uint64_t c);
extern DistRes octile(int64_t x0, int64_t y0, int64_t x1, int64_t y1, uint64_t c, uint64_t d);

enum { OK = 0, ERR_INVALID_COST = 1, ERR_OVERFLOW = 2 };

static void check(int cond, const char *msg) {
	if (!cond) { fprintf(stderr, "FAIL: %s\n", msg); exit(1); }
}

int main(void) {
	DistRes r, r2;
	/* Zero distance */
	r = manhattan(42, -99, 42, -99, 10);
	check(r.status == OK && r.dist == 0, "manhattan zero");
	r = chebyshev(42, -99, 42, -99, 10);
	check(r.status == OK && r.dist == 0, "chebyshev zero");
	r = octile(42, -99, 42, -99, 10, 14);
	check(r.status == OK && r.dist == 0, "octile zero");

	/* Symmetry & exact unobstructed grid distances */
	r  = manhattan(-5, 10, 7, -3, 3);
	r2 = manhattan(7, -3, -5, 10, 3);
	check(r.status == OK && r.dist == 75 && r2.status == OK && r2.dist == r.dist, "manhattan sym");

	r  = chebyshev(-5, 10, 7, -3, 5);
	r2 = chebyshev(7, -3, -5, 10, 5);
	check(r.status == OK && r.dist == 65 && r2.status == OK && r2.dist == r.dist, "chebyshev sym");

	r  = octile(-5, 10, 7, -3, 10, 14);
	r2 = octile(7, -3, -5, 10, 10, 14);
	/* dx=12, dy=13 => M=13, m=12 => 10*1 + 14*12 = 178 */
	check(r.status == OK && r.dist == 178 && r2.status == OK && r2.dist == r.dist, "octile sym");

	/* Octile boundary ratios: D == C (equals Chebyshev) and D == 2*C (equals Manhattan) */
	r  = octile(1, 2, 11, 27, 7, 7);
	r2 = chebyshev(1, 2, 11, 27, 7);
	check(r.status == OK && r.dist == r2.dist && r.dist == 175, "octile D==C == chebyshev");

	r  = octile(1, 2, 11, 27, 7, 14);
	r2 = manhattan(1, 2, 11, 27, 7);
	check(r.status == OK && r.dist == r2.dist && r.dist == 245, "octile D==2*C == manhattan");

	/* Large C > UINT64_MAX/2 where 2*C would wrap if computed naively */
	uint64_t big_c = (UINT64_MAX / 2) + 10;
	r = octile(0, 0, 1, 1, big_c, UINT64_MAX);
	check(r.status == OK && r.dist == UINT64_MAX, "octile large C valid D <= 2*C no wrap");
	r = octile(0, 0, 1, 1, big_c, big_c - 1);
	check(r.status == ERR_INVALID_COST && r.dist == 0, "octile large C D < C rejected");

	/* Invalid costs */
	check(manhattan(0, 0, 0, 0, 0).status == ERR_INVALID_COST, "manhattan C==0");
	check(chebyshev(0, 0, 0, 0, 0).status == ERR_INVALID_COST, "chebyshev C==0");
	check(octile(0, 0, 0, 0, 0, 0).status == ERR_INVALID_COST, "octile C==0,D==0");
	check(octile(0, 0, 3, 4, 10, 9).status == ERR_INVALID_COST, "octile D < C");
	check(octile(0, 0, 3, 4, 10, 21).status == ERR_INVALID_COST, "octile D > 2*C");

	/* Extreme signed i64 coordinates: INT64_MIN to INT64_MAX => dx = UINT64_MAX */
	r = chebyshev(INT64_MIN, 0, INT64_MAX, 0, 1);
	check(r.status == OK && r.dist == UINT64_MAX, "chebyshev INT64_MIN..INT64_MAX C=1");
	r = chebyshev(INT64_MAX, 0, INT64_MIN, 0, 1);
	check(r.status == OK && r.dist == UINT64_MAX, "chebyshev INT64_MAX..INT64_MIN C=1");
	r = chebyshev(INT64_MIN, 0, INT64_MAX, 0, 2);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "chebyshev extreme mul overflow");

	r = manhattan(INT64_MIN, 0, INT64_MAX, 0, 1);
	check(r.status == OK && r.dist == UINT64_MAX, "manhattan INT64_MIN..INT64_MAX dy=0 C=1");
	r = manhattan(INT64_MIN, 0, INT64_MAX, 1, 1);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "manhattan dx+dy overflow");
	r = manhattan(INT64_MIN, INT64_MIN, INT64_MAX, INT64_MAX, 1);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "manhattan extreme both axes overflow");
	r = manhattan(0, 0, 1000000000LL, 1000000000LL, UINT64_MAX / 1000000000ULL);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "manhattan mul overflow");

	r = octile(INT64_MIN, INT64_MIN, INT64_MAX, INT64_MAX, 1, 1);
	check(r.status == OK && r.dist == UINT64_MAX, "octile extreme D==C==1");
	r = octile(INT64_MIN, INT64_MIN, INT64_MAX, INT64_MAX, 1, 2);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "octile extreme D*m overflow");
	r = octile(INT64_MIN, 0, INT64_MAX, 1, 1, 2);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "octile term1+term2 overflow");
	r = octile(0, 0, 100, 0, UINT64_MAX / 50, UINT64_MAX / 50);
	check(r.status == ERR_OVERFLOW && r.dist == 0, "octile C*(M-m) overflow");

	/* Emit deterministic parity digest over a sweep of inputs */
	int64_t xs[] = { INT64_MIN, -1000000, -7, 0, 1, 13, 1000000, INT64_MAX };
	uint64_t cs[] = { 0, 1, 2, 10, (1ULL << 32) + 3, UINT64_MAX / 2, UINT64_MAX };
	uint64_t hash = 14695981039346656037ULL;
	for (int i = 0; i < 8; i++) {
		for (int j = 0; j < 8; j++) {
			for (int k = 0; k < 7; k++) {
				DistRes m = manhattan(xs[i], xs[j], xs[(i+3)&7], xs[(j+5)&7], cs[k]);
				DistRes ch = chebyshev(xs[i], xs[j], xs[(i+3)&7], xs[(j+5)&7], cs[k]);
				DistRes oc = octile(xs[i], xs[j], xs[(i+3)&7], xs[(j+5)&7], cs[k], cs[(k+1)%7]);
				uint64_t vals[6] = { m.status, m.dist, ch.status, ch.dist, oc.status, oc.dist };
				for (int v = 0; v < 6; v++) { hash ^= vals[v]; hash *= 1099511628211ULL; }
			}
		}
	}
	printf("DIGEST=%016llx\n", (unsigned long long)hash);
	return 0;
}
EOF

cat > "$TMP/test32.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <limits.h>

extern uint32_t manhattan(int64_t x0, int64_t y0, int64_t x1, int64_t y1, uint64_t c, uint64_t *out);
extern uint32_t chebyshev(int64_t x0, int64_t y0, int64_t x1, int64_t y1, uint64_t c, uint64_t *out);
extern uint32_t octile(int64_t x0, int64_t y0, int64_t x1, int64_t y1, uint64_t c, uint64_t d, uint64_t *out);

int main(void) {
	int64_t xs[] = { INT64_MIN, -1000000, -7, 0, 1, 13, 1000000, INT64_MAX };
	uint64_t cs[] = { 0, 1, 2, 10, (1ULL << 32) + 3, UINT64_MAX / 2, UINT64_MAX };
	uint64_t hash = 14695981039346656037ULL;
	for (int i = 0; i < 8; i++) {
		for (int j = 0; j < 8; j++) {
			for (int k = 0; k < 7; k++) {
				uint64_t md = 99, chd = 99, ocd = 99;
				uint32_t ms = manhattan(xs[i], xs[j], xs[(i+3)&7], xs[(j+5)&7], cs[k], &md);
				uint32_t chs = chebyshev(xs[i], xs[j], xs[(i+3)&7], xs[(j+5)&7], cs[k], &chd);
				uint32_t ocs = octile(xs[i], xs[j], xs[(i+3)&7], xs[(j+5)&7], cs[k], cs[(k+1)%7], &ocd);
				uint64_t vals[6] = { ms, md, chs, chd, ocs, ocd };
				for (int v = 0; v < 6; v++) { hash ^= vals[v]; hash *= 1099511628211ULL; }
			}
		}
	}
	printf("DIGEST=%016llx\n", (unsigned long long)hash);
	return 0;
}
EOF

echo "=== 3. Run x86-64, AArch64, i386 tests and verify bit-identical parity ==="
gcc -O2 -Wall -Wextra "$TMP/test64.c" "$TMP/dist_x64.o" -o "$TMP/run_x64"
DIG_X64="$(run_x64 "$TMP/run_x64")"
echo "  x86-64: $DIG_X64"
pass "x86-64 distance tests passed"

if [[ "$A64_CAN_RUN" -eq 1 ]]; then
	"$A64_CC" -O2 -Wall -Wextra "$TMP/test64.c" "$TMP/dist_a64.o" -o "$TMP/run_a64"
	DIG_A64="$(run_a64 "$TMP/run_a64")"
	echo "  AArch64: $DIG_A64"
	if [[ "$DIG_A64" == "$DIG_X64" ]]; then
		pass "AArch64 parity matches x86-64 ($DIG_A64)"
	else
		fail "AArch64 digest mismatch: $DIG_A64 vs $DIG_X64"
	fi
else
	echo "  [SKIP] AArch64 runtime not available"
fi

if printf 'int main(void){return 0;}\n' | gcc -m32 -x c - -o "$TMP/p32" 2>/dev/null && "$TMP/p32"; then
	gcc -m32 -O2 -Wall -Wextra "$TMP/test32.c" "$TMP/dist_i386.o" -o "$TMP/run_i386"
	DIG_32="$("$TMP/run_i386")"
	echo "  i386:   $DIG_32"
	if [[ "$DIG_32" == "$DIG_X64" ]]; then
		pass "i386 parity matches x86-64 ($DIG_32)"
	else
		fail "i386 digest mismatch: $DIG_32 vs $DIG_X64"
	fi
else
	echo "  [SKIP] i386 runtime not available"
fi

echo "=== 4. Admissibility & exact unobstructed shortest-cost oracle (Python) ==="
python3 - "$TMP/dist_x64.o" <<'PYEOF'
import ctypes, heapq, random, subprocess, sys, tempfile, os

obj = sys.argv[1]
so = obj + ".so"
subprocess.check_call(["gcc", "-shared", "-o", so, obj])
lib = ctypes.CDLL(so)

class DistRes(ctypes.Structure):
    _fields_ = [("status", ctypes.c_uint64), ("dist", ctypes.c_uint64)]

for fn, nargs in [("manhattan", 5), ("chebyshev", 5), ("octile", 6)]:
    f = getattr(lib, fn)
    f.restype = DistRes
    f.argtypes = [ctypes.c_int64]*4 + [ctypes.c_uint64]*(nargs - 4)

def dijkstra_grid(w, h, costs, eight_way, c_scale, d_scale, sx, sy):
    dist = [[None]*w for _ in range(h)]
    dist[sy][sx] = 0
    pq = [(0, sx, sy)]
    dirs = [(-1,0,c_scale),(1,0,c_scale),(0,-1,c_scale),(0,1,c_scale)]
    if eight_way:
        dirs += [(-1,-1,d_scale),(1,-1,d_scale),(-1,1,d_scale),(1,1,d_scale)]
    while pq:
        g, x, y = heapq.heappop(pq)
        if g != dist[y][x]: continue
        for dx, dy, sc in dirs:
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h and costs[ny][nx] is not None:
                ng = g + costs[ny][nx] * sc
                if dist[ny][nx] is None or ng < dist[ny][nx]:
                    dist[ny][nx] = ng
                    heapq.heappush(pq, (ng, nx, ny))
    return dist

# 1. Exact shortest costs on unobstructed uniform grid
w, h = 11, 9
unif = [[1]*w for _ in range(h)]
d4 = dijkstra_grid(w, h, unif, False, 10, 0, 2, 3)
d8c = dijkstra_grid(w, h, unif, True, 7, 7, 2, 3)
d8o = dijkstra_grid(w, h, unif, True, 10, 14, 2, 3)
for y in range(h):
    for x in range(w):
        r4 = lib.manhattan(2, 3, x, y, 10)
        assert r4.status == 0 and r4.dist == d4[y][x]
        rc = lib.chebyshev(2, 3, x, y, 7)
        assert rc.status == 0 and rc.dist == d8c[y][x]
        ro = lib.octile(2, 3, x, y, 10, 14)
        assert ro.status == 0 and ro.dist == d8o[y][x]

# 2. Admissibility on random weighted grids with obstacles
rng = random.Random(341)
for trial in range(10):
    min_w = rng.randint(1, 5)
    grid = [[None if rng.random() < 0.2 else rng.randint(min_w, min_w + 15) for _ in range(w)] for _ in range(h)]
    grid[0][0] = min_w
    d4 = dijkstra_grid(w, h, grid, False, 10, 0, 0, 0)
    d8o = dijkstra_grid(w, h, grid, True, 10, 14, 0, 0)
    for y in range(h):
        for x in range(w):
            if d4[y][x] is not None:
                r = lib.manhattan(0, 0, x, y, min_w * 10)
                assert r.status == 0 and r.dist <= d4[y][x], (r.dist, d4[y][x])
            if d8o[y][x] is not None:
                r = lib.octile(0, 0, x, y, min_w * 10, min_w * 14)
                assert r.status == 0 and r.dist <= d8o[y][x], (r.dist, d8o[y][x])
                rc = lib.chebyshev(0, 0, x, y, min_w * 10)
                assert rc.status == 0 and rc.dist <= d8o[y][x], (rc.dist, d8o[y][x])
print("  Oracle: unobstructed exact + 10 weighted-grid admissibility trials OK")
PYEOF
pass "Unobstructed exactness & weighted-grid admissibility oracle passed"

echo ""
echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
