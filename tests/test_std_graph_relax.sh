#!/usr/bin/env bash
# tests/test_std_graph_relax.sh — std/graph/relax.asm (scalar + opt-in SIMD)
# Tests 0-byte import, 6-ABI contracts, --no-simd scalar-only build, differential
# scalar vs SIMD parity on x86-64 (SSE2) & AArch64 (ASIMD), and both contiguous-batch
# and end-to-end grid-search (with gather/scatter) benchmarks.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/test_std_graph_relax.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

PASS=0
FAIL=0
pass() { echo "  [PASS] $1"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $1" >&2; FAIL=$((FAIL + 1)); }

echo "=== 1. Zero-byte import, 6-ABI checks, and --no-simd scalar-only build ==="
sapphire_zero_import "$SAPPHIRE" "std/graph/relax.asm" "$TMP" \
	&& pass "std/graph/relax.asm 0-byte import across 6 ABIs" \
	|| fail "std/graph/relax.asm 0-byte import failed"

out=$("$SAPPHIRE" check --target "${SIX_ABI_LIST// /,}" --check-unemitted \
	--std-pin --pin-safe --fmt --failures-only std/graph/relax.asm 2>&1) || {
	printf '%s\n' "$out" >&2
	fail "std/graph/relax.asm 6-ABI check failed"
}
if [[ $(grep -c '^# check summary: 4 proven, 0 violated, 0 unproven, 0 findings$' <<< "$out") -eq 6 ]]; then
	pass "std/graph/relax.asm 4/4 PROVEN across all 6 ABIs (0 findings)"
else
	printf '%s\n' "$out" >&2
	fail "unexpected 6-ABI summary for std/graph/relax.asm"
fi

# Verify --no-simd builds cleanly when emitting ONLY scalar `region text`
cat > "$TMP/scalar_only.asm" <<EOF
import "$ROOT/std/graph/relax.asm" as relax
emit relax.text
EOF
for abi in $SIX_ABI_LIST; do
	"$SAPPHIRE" check --target "$abi" --no-simd --pin-safe "$TMP/scalar_only.asm" > "$TMP/nosimd_$abi.out" 2>&1 \
		|| { cat "$TMP/nosimd_$abi.out"; fail "--no-simd check failed on $abi"; }
	"$SAPPHIRE" build --target "$abi" "$TMP/scalar_only.asm" -o "$TMP/nosimd_$abi.bin" \
		|| fail "scalar-only build failed on $abi"
done
pass "Scalar region (relax.text) builds & checks cleanly with --no-simd across all 6 ABIs"

echo "=== 2. Build x86-64 (SSE2) and AArch64 (ASIMD) objects ==="
"$SAPPHIRE" export -t sysv_x64 "std/graph/relax.asm::relax8,relax_batch,relax8_simd,relax_batch_simd" -o "$TMP/relax_x64.o"
"$SAPPHIRE" export -t aapcs64 "std/graph/relax.asm::relax8,relax_batch,relax8_simd,relax_batch_simd" -o "$TMP/relax_a64.o"

cat > "$TMP/test_relax.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct {
	uint64_t source_dist;
	const uint64_t *edge_costs;
	uint64_t *best_dists;
	uint64_t active_mask;
	uint64_t count;
} RelaxBatch;

extern uint64_t relax8(uint64_t src, const uint64_t *edges, uint64_t *best, uint64_t active_mask);
extern uint64_t relax_batch(const RelaxBatch *desc);
extern uint64_t relax8_simd(uint64_t src, const uint64_t *edges, uint64_t *best, uint64_t active_mask);
extern uint64_t relax_batch_simd(const RelaxBatch *desc);

static void check(int cond, const char *msg) {
	if (!cond) { fprintf(stderr, "FAIL: %s\n", msg); exit(1); }
}

static uint64_t ref_relax(uint64_t src, const uint64_t *edges, uint64_t *best, uint64_t mask, uint64_t cnt) {
	if (cnt > 64) cnt = 64;
	uint64_t changed = 0;
	for (uint64_t i = 0; i < cnt; i++) {
		if (!((mask >> i) & 1ULL)) continue;
		uint64_t cand = src + edges[i];
		if (cand < src) cand = UINT64_MAX;
		if (cand < best[i]) {
			best[i] = cand;
			changed |= (1ULL << i);
		}
	}
	return changed;
}

static uint64_t rng_state = 0x9E3779B97F4A7C15ULL;
static uint64_t xorshift64(void) {
	uint64_t x = rng_state;
	x ^= x << 13; x ^= x >> 7; x ^= x << 17;
	return rng_state = x;
}

static double now_ns(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (double)ts.tv_sec * 1e9 + (double)ts.tv_nsec;
}

int main(int argc, char **argv) {
	int run_bench = (argc > 1 && strcmp(argv[1], "--bench") == 0);

	/* 1. Boundary & overflow tests on relax8 vs relax8_simd */
	uint64_t boundary_edges[8] = {
		0, 1, 5, UINT64_MAX, UINT64_MAX - 1, UINT64_MAX / 2, 10, 0
	};
	uint64_t boundary_srcs[] = {
		0, 1, 10, UINT64_MAX / 2, UINT64_MAX / 2 + 1, UINT64_MAX - 5, UINT64_MAX - 1, UINT64_MAX
	};
	uint64_t boundary_bests[8] = {
		0, 1, 15, UINT64_MAX, UINT64_MAX - 1, UINT64_MAX, 20, 0
	};

	for (size_t s = 0; s < sizeof(boundary_srcs)/sizeof(boundary_srcs[0]); s++) {
		for (uint64_t mask = 0; mask < 256; mask++) {
			uint64_t b_ref[8], b_sc[8], b_si[8];
			memcpy(b_ref, boundary_bests, sizeof(b_ref));
			memcpy(b_sc,  boundary_bests, sizeof(b_sc));
			memcpy(b_si,  boundary_bests, sizeof(b_si));
			uint64_t m_ref = ref_relax(boundary_srcs[s], boundary_edges, b_ref, mask, 8);
			uint64_t m_sc  = relax8(boundary_srcs[s], boundary_edges, b_sc, mask);
			uint64_t m_si  = relax8_simd(boundary_srcs[s], boundary_edges, b_si, mask);
			check(m_sc == m_ref && memcmp(b_sc, b_ref, sizeof(b_ref)) == 0, "relax8 boundary scalar != ref");
			check(m_si == m_ref && memcmp(b_si, b_ref, sizeof(b_ref)) == 0, "relax8_simd boundary != ref");
		}
	}

	/* 2. Null / zero / clamping edge cases */
	check(relax8(5, NULL, boundary_bests, 0xFF) == 0, "relax8 null edge");
	check(relax8(5, boundary_edges, NULL, 0xFF) == 0, "relax8 null best");
	check(relax8(5, boundary_edges, boundary_bests, 0) == 0, "relax8 zero mask");
	check(relax8_simd(5, NULL, boundary_bests, 0xFF) == 0, "relax8_simd null edge");
	check(relax8_simd(5, boundary_edges, NULL, 0xFF) == 0, "relax8_simd null best");
	check(relax8_simd(5, boundary_edges, boundary_bests, 0) == 0, "relax8_simd zero mask");
	check(relax_batch(NULL) == 0 && relax_batch_simd(NULL) == 0, "relax_batch null desc");

	/* 3. Differential test across counts 0..65 (odd/even/clamped) with random + adversarial values */
	for (uint64_t cnt = 0; cnt <= 65; cnt++) {
		uint64_t edges[65], b_ref[65], b_sc[65], b_si[65];
		for (int trial = 0; trial < 20; trial++) {
			uint64_t src = (trial % 5 == 0) ? (UINT64_MAX - (xorshift64() & 15)) : (xorshift64() & 0xFFFFF);
			uint64_t mask = (trial == 0) ? 0ULL : ((trial == 1) ? ~0ULL : xorshift64());
			for (int i = 0; i < 65; i++) {
				edges[i] = (trial % 3 == 0) ? (xorshift64() & 31) : xorshift64();
				/* Inject deliberate ties and INF_DIST */
				if (i % 7 == 0) b_ref[i] = UINT64_MAX;
				else if (i % 7 == 1) b_ref[i] = src + edges[i];
				else b_ref[i] = (trial % 3 == 0) ? (src + (xorshift64() & 63)) : xorshift64();
			}
			memcpy(b_sc, b_ref, sizeof(b_ref));
			memcpy(b_si, b_ref, sizeof(b_ref));
			uint64_t m_ref = ref_relax(src, edges, b_ref, mask, cnt);
			RelaxBatch d_sc = { src, edges, b_sc, mask, cnt };
			RelaxBatch d_si = { src, edges, b_si, mask, cnt };
			uint64_t m_sc = relax_batch(&d_sc);
			uint64_t m_si = relax_batch_simd(&d_si);
			check(m_sc == m_ref && memcmp(b_sc, b_ref, sizeof(b_ref)) == 0, "relax_batch scalar != ref");
			check(m_si == m_ref && memcmp(b_si, b_ref, sizeof(b_ref)) == 0, "relax_batch_simd != ref");
		}
	}
	printf("  Differential tests (all 256 8-lane masks + counts 0..65 + overflow/ties): OK\n");

	if (!run_bench) return 0;

	/* 4. Benchmark A: Contiguous batches (relax8 & relax_batch count=64) */
	uint64_t edges64[64], best_init[64], best_buf[64];
	for (int i = 0; i < 64; i++) { edges64[i] = (uint64_t)(10 + (i % 7)); best_init[i] = 1000; }
	volatile uint64_t sink = 0;
	const int ITERS8 = 2000000;
	double t0, dt_sc8, dt_si8;

	memcpy(best_buf, best_init, sizeof(best_buf));
	t0 = now_ns();
	for (int i = 0; i < ITERS8; i++) {
		uint64_t src = (uint64_t)(950 - (i & 63));
		best_buf[i & 7] = 1000;
		sink ^= relax8(src, edges64, best_buf, 0xFF);
	}
	dt_sc8 = (now_ns() - t0) / ITERS8;

	memcpy(best_buf, best_init, sizeof(best_buf));
	t0 = now_ns();
	for (int i = 0; i < ITERS8; i++) {
		uint64_t src = (uint64_t)(950 - (i & 63));
		best_buf[i & 7] = 1000;
		sink ^= relax8_simd(src, edges64, best_buf, 0xFF);
	}
	dt_si8 = (now_ns() - t0) / ITERS8;
	printf("  [BENCH] Contiguous 8-lane  scalar: %6.2f ns/call | SIMD: %6.2f ns/call (%.2fx)\n",
	       dt_sc8, dt_si8, dt_sc8 / dt_si8);

	const int ITERS64 = 500000;
	RelaxBatch bdesc = { 500, edges64, best_buf, ~0ULL, 64 };
	memcpy(best_buf, best_init, sizeof(best_buf));
	t0 = now_ns();
	for (int i = 0; i < ITERS64; i++) {
		bdesc.source_dist = (uint64_t)(950 - (i & 63));
		best_buf[i & 63] = 1000;
		sink ^= relax_batch(&bdesc);
	}
	double dt_sc64 = (now_ns() - t0) / ITERS64;

	memcpy(best_buf, best_init, sizeof(best_buf));
	t0 = now_ns();
	for (int i = 0; i < ITERS64; i++) {
		bdesc.source_dist = (uint64_t)(950 - (i & 63));
		best_buf[i & 63] = 1000;
		sink ^= relax_batch_simd(&bdesc);
	}
	double dt_si64 = (now_ns() - t0) / ITERS64;
	printf("  [BENCH] Contiguous 64-lane scalar: %6.2f ns/call | SIMD: %6.2f ns/call (%.2fx)\n",
	       dt_sc64, dt_si64, dt_sc64 / dt_si64);

	/* 5. Benchmark B: Complete 64x64 8-way Dijkstra grid search comparing:
	 *    (a) direct scalar neighbor relaxation (no gather/scatter)
	 *    (b) gather 8 neighbors -> relax8_simd -> scatter + heap updates */
	enum { W = 64, H = 64, N = W * H };
	uint32_t costs[N];
	uint32_t s = 0xCAFEBABEu;
	for (int i = 0; i < N; i++) {
		s = s * 1664525u + 1013904223u;
		costs[i] = ((s >> 24) < 40) ? 0xFFFFFFFFu : (1u + ((s >> 16) % 5u));
	}
	costs[0] = 1; costs[N - 1] = 1;

	static const int dx8[8] = { -1, 1, 0, 0, -1, 1, -1, 1 };
	static const int dy8[8] = { 0, 0, -1, 1, -1, -1, 1, 1 };
	static const uint64_t sc8[8] = { 10, 10, 10, 10, 14, 14, 14, 14 };

	enum { HEAP_CAP = N * 8 };
	uint64_t g_arr[N], *heap_k = malloc((size_t)HEAP_CAP * sizeof(uint64_t));
	uint32_t *heap_v = malloc((size_t)HEAP_CAP * sizeof(uint32_t)), par[N];
	check(heap_k != NULL && heap_v != NULL, "bench heap alloc");
	const int SEARCH_ITERS = 60;
	double dt_direct = 0, dt_simd_gs = 0;
	uint64_t goal_direct = 0, goal_simd = 0;

	for (int mode = 0; mode < 2; mode++) {
		t0 = now_ns();
		for (int it = 0; it < SEARCH_ITERS; it++) {
			for (int i = 0; i < N; i++) { g_arr[i] = UINT64_MAX; par[i] = 0xFFFFFFFFu; }
			g_arr[0] = 0;
			int hlen = 0;
			heap_k[hlen] = 0; heap_v[hlen++] = 0;
			while (hlen > 0) {
				uint64_t fu = heap_k[0]; uint32_t u = heap_v[0];
				heap_k[0] = heap_k[--hlen]; heap_v[0] = heap_v[hlen];
				int idx = 0;
				while (2*idx + 1 < hlen) {
					int c = 2*idx + 1;
					if (c + 1 < hlen && heap_k[c+1] < heap_k[c]) c++;
					if (heap_k[idx] <= heap_k[c]) break;
					uint64_t tk = heap_k[idx]; heap_k[idx] = heap_k[c]; heap_k[c] = tk;
					uint32_t tv = heap_v[idx]; heap_v[idx] = heap_v[c]; heap_v[c] = tv;
					idx = c;
				}
				if (fu != g_arr[u]) continue;
				if (u == N - 1) break;
				int ux = (int)(u % W), uy = (int)(u / W);
				if (mode == 0) {
					for (int d = 0; d < 8; d++) {
						int nx = ux + dx8[d], ny = uy + dy8[d];
						if ((unsigned)nx >= W || (unsigned)ny >= H) continue;
						uint32_t v = (uint32_t)(ny * W + nx);
						uint32_t cc = costs[v];
						if (cc == 0xFFFFFFFFu) continue;
						uint64_t ng = fu + (uint64_t)cc * sc8[d];
						if (ng < g_arr[v]) {
							g_arr[v] = ng; par[v] = u;
							check(hlen < HEAP_CAP, "bench heap overflow");
							int p = hlen++;
							heap_k[p] = ng; heap_v[p] = v;
							while (p > 0) {
								int pr = (p - 1) >> 1;
								if (heap_k[pr] <= heap_k[p]) break;
								uint64_t tk = heap_k[pr]; heap_k[pr] = heap_k[p]; heap_k[p] = tk;
								uint32_t tv = heap_v[pr]; heap_v[pr] = heap_v[p]; heap_v[p] = tv;
								p = pr;
							}
						}
					}
				} else {
					uint64_t e8[8], b8[8];
					uint32_t vids[8];
					uint64_t amask = 0;
					for (int d = 0; d < 8; d++) {
						int nx = ux + dx8[d], ny = uy + dy8[d];
						if ((unsigned)nx >= W || (unsigned)ny >= H) continue;
						uint32_t v = (uint32_t)(ny * W + nx);
						uint32_t cc = costs[v];
						if (cc == 0xFFFFFFFFu) continue;
						vids[d] = v;
						e8[d] = (uint64_t)cc * sc8[d];
						b8[d] = g_arr[v];
						amask |= (1ULL << d);
					}
					uint64_t chg = relax8_simd(fu, e8, b8, amask);
					while (chg) {
						int d = __builtin_ctzll(chg);
						chg &= chg - 1;
						uint32_t v = vids[d];
						uint64_t ng = b8[d];
						g_arr[v] = ng; par[v] = u;
						check(hlen < HEAP_CAP, "bench heap overflow");
						int p = hlen++;
						heap_k[p] = ng; heap_v[p] = v;
						while (p > 0) {
							int pr = (p - 1) >> 1;
							if (heap_k[pr] <= heap_k[p]) break;
							uint64_t tk = heap_k[pr]; heap_k[pr] = heap_k[p]; heap_k[p] = tk;
							uint32_t tv = heap_v[pr]; heap_v[pr] = heap_v[p]; heap_v[p] = tv;
							p = pr;
						}
					}
				}
			}
			if (mode == 0) goal_direct = g_arr[N - 1];
			else goal_simd = g_arr[N - 1];
		}
		double us = (now_ns() - t0) / 1e3 / SEARCH_ITERS;
		if (mode == 0) dt_direct = us; else dt_simd_gs = us;
	}
	check(goal_direct == goal_simd && par[N - 1] != 0xFFFFFFFFu, "grid search direct vs relax8_simd cost mismatch");
	printf("  [BENCH] 64x64 8-way search direct-scalar: %6.1f us | gather+relax8_simd+scatter: %6.1f us (%.2fx, cost=%llu)\n",
	       dt_direct, dt_simd_gs, dt_direct / dt_simd_gs, (unsigned long long)goal_direct);
	if (dt_simd_gs >= dt_direct) {
		printf("  [CONCLUSION] Gather/scatter + heap updates dominate grid search; keep SIMD relax opt-in for contiguous/CSR batches.\n");
	} else {
		printf("  [CONCLUSION] SIMD relax achieved net speedup even with gather/scatter (%.2fx); still opt-in via region text_simd.\n",
		       dt_direct / dt_simd_gs);
	}
	free(heap_k);
	free(heap_v);
	(void)sink;
	return 0;
}
EOF

echo "=== 3. Run x86-64 (SSE2) differential tests & benchmarks ==="
gcc -O2 -Wall -Wextra "$TMP/test_relax.c" "$TMP/relax_x64.o" -o "$TMP/run_x64"
run_x64 "$TMP/run_x64" --bench
pass "x86-64 SSE2 differential tests & benchmarks passed"

echo "=== 4. Run AArch64 (ASIMD) differential tests ==="
if [[ "$A64_CAN_RUN" -eq 1 ]]; then
	"$A64_CC" -O2 -Wall -Wextra "$TMP/test_relax.c" "$TMP/relax_a64.o" -o "$TMP/run_a64"
	run_a64 "$TMP/run_a64"
	pass "AArch64 ASIMD differential tests passed"
else
	echo "  [SKIP] AArch64 runtime not available"
fi

echo ""
echo "=== Summary: $PASS passed, $FAIL failed ==="
[[ "$FAIL" -eq 0 ]]
