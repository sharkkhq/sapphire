#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/bifrost/motion.hydro 0-Byte Import & Layer 1 Freestanding Boundary ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/bifrost/motion.hydro" as motion
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	./sapphire build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/bifrost/motion.hydro emitted $sz bytes on $tgt"
		exit 1
	fi
done
if grep -nE '^\s*import |(os/linux|abi/linux|syscall|svc\b)' std/bifrost/motion.hydro; then
	echo "FAIL: std/bifrost/motion.hydro must remain dependency-free and Layer 1 freestanding"
	exit 1
fi
echo "PASS: 0-byte import on all 6 ABIs, zero imports, freestanding!"

echo "=== 2. 6-ABI Contract, Pin-Safe, No-SIMD, Lint & Fmt Proof ==="
./sapphire check \
	--target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --no-simd --lint --fmt std/bifrost/motion.hydro
echo "PASS: common 6-ABI contract/fmt/lint proof clean!"

echo "=== 3. Dual-Arch Runtime Differential & Boundary Tests ==="
cat > "$TMP/lib_wrap.asm" <<'EOF'
import "std/bifrost/motion.hydro" as motion

export k_ease_out_cubic, function
export k_ease_in_out_cubic, function
export k_ease_out_quad, function
export k_progress_q16, function
export k_lerp_i32, function
export k_lerp_u32, function
export k_step_toward_q16, function
export k_tween_init, function
export k_tween_set, function
export k_tween_snap, function
export k_tween_step, function
export k_tween_alpha_u8, function
export k_scroller_init, function
export k_scroller_set_bounds, function
export k_scroller_impulse, function
export k_scroller_jump, function
export k_scroller_step, function
export k_scrollbar_thumb, function

region text, alloc, exec, align=16
	emit motion.text

	align 4
	k_ease_out_cubic:
		if_arch x86_64
			jmp motion.ease_out_cubic
		else
			b motion.ease_out_cubic
		end
	k_ease_in_out_cubic:
		if_arch x86_64
			jmp motion.ease_in_out_cubic
		else
			b motion.ease_in_out_cubic
		end
	k_ease_out_quad:
		if_arch x86_64
			jmp motion.ease_out_quad
		else
			b motion.ease_out_quad
		end
	k_progress_q16:
		if_arch x86_64
			jmp motion.progress_q16
		else
			b motion.progress_q16
		end
	k_lerp_i32:
		if_arch x86_64
			jmp motion.lerp_i32
		else
			b motion.lerp_i32
		end
	k_lerp_u32:
		if_arch x86_64
			jmp motion.lerp_u32
		else
			b motion.lerp_u32
		end
	k_step_toward_q16:
		if_arch x86_64
			jmp motion.step_toward_q16
		else
			b motion.step_toward_q16
		end
	k_tween_init:
		if_arch x86_64
			jmp motion.tween_init
		else
			b motion.tween_init
		end
	k_tween_set:
		if_arch x86_64
			jmp motion.tween_set
		else
			b motion.tween_set
		end
	k_tween_snap:
		if_arch x86_64
			jmp motion.tween_snap
		else
			b motion.tween_snap
		end
	k_tween_step:
		if_arch x86_64
			jmp motion.tween_step
		else
			b motion.tween_step
		end
	k_tween_alpha_u8:
		if_arch x86_64
			jmp motion.tween_alpha_u8
		else
			b motion.tween_alpha_u8
		end
	k_scroller_init:
		if_arch x86_64
			jmp motion.scroller_init
		else
			b motion.scroller_init
		end
	k_scroller_set_bounds:
		if_arch x86_64
			jmp motion.scroller_set_bounds
		else
			b motion.scroller_set_bounds
		end
	k_scroller_impulse:
		if_arch x86_64
			jmp motion.scroller_impulse
		else
			b motion.scroller_impulse
		end
	k_scroller_jump:
		if_arch x86_64
			jmp motion.scroller_jump
		else
			b motion.scroller_jump
		end
	k_scroller_step:
		if_arch x86_64
			jmp motion.scroller_step
		else
			b motion.scroller_step
		end

	if_arch x86_64
		// SysV ABI wrapper: (spec=rdi, out_pair=rsi) -> stores ret0 at [rsi], ret1 at [rsi+4]
		k_scrollbar_thumb:
			push rsi
			call motion.scrollbar_thumb
			pop rsi
			mov dword [rsi], eax
			mov dword [rsi + 4], edx
			ret
	else
		// AAPCS64 wrapper: (spec=x0, out_pair=x1)
		k_scrollbar_thumb:
			stp x1, x30, [sp, -16]!
			bl motion.scrollbar_thumb
			ldr x2, [sp]
			str w0, [x2]
			str w1, [x2, 4]
			ldr x30, [sp, 8]
			add sp, sp, 16
			ret
	end
end
EOF

cat > "$TMP/test_main.c" <<'EOF'
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
	uint32_t start_q16, target_q16, cur_q16, active;
	uint64_t start_ns, dur_ns;
} Tween;

typedef struct {
	int32_t pos_q8, target_q8, min_q8, max_q8, vel_q8;
	uint32_t active;
	uint64_t last_ns;
} SmoothScroller;

typedef struct {
	int32_t track_len, viewport_len, content_len, scroll_pos, min_thumb, _pad0;
} ScrollbarSpec;

_Static_assert(sizeof(Tween) == 32, "Tween size");
_Static_assert(sizeof(SmoothScroller) == 32, "SmoothScroller size");
_Static_assert(sizeof(ScrollbarSpec) == 24, "ScrollbarSpec size");

extern uint32_t k_ease_out_cubic(uint32_t t_q16);
extern uint32_t k_ease_in_out_cubic(uint32_t t_q16);
extern uint32_t k_ease_out_quad(uint32_t t_q16);
extern uint32_t k_progress_q16(uint64_t elapsed_ns, uint64_t duration_ns);
extern int32_t k_lerp_i32(int32_t start, int32_t end_val, uint32_t t_q16);
extern uint32_t k_lerp_u32(uint32_t start, uint32_t end_val, uint32_t t_q16);
extern int32_t k_step_toward_q16(int32_t cur, int32_t target, uint32_t dt_ms, uint32_t half_life_ms);
extern void k_tween_init(Tween *tw, uint32_t initial_q16);
extern void k_tween_set(Tween *tw, uint32_t target_q16, uint64_t dur_ns, uint64_t now_ns);
extern void k_tween_snap(Tween *tw);
extern uint32_t k_tween_step(Tween *tw, uint64_t now_ns);
extern uint32_t k_tween_alpha_u8(const Tween *tw);
extern void k_scroller_init(SmoothScroller *s, int32_t min_q8, int32_t max_q8);
extern void k_scroller_set_bounds(SmoothScroller *s, int32_t min_q8, int32_t max_q8);
extern uint32_t k_scroller_impulse(SmoothScroller *s, int32_t delta_q8, uint64_t now_ns, uint32_t reduce_motion);
extern void k_scroller_jump(SmoothScroller *s, int32_t pos_q8);
extern uint32_t k_scroller_step(SmoothScroller *s, uint64_t now_ns);
extern void k_scrollbar_thumb(const ScrollbarSpec *spec, int32_t out[2]);

#define CHECK(cond, msg, ...) do { \
	if (!(cond)) { fprintf(stderr, "FAIL: " msg "\n", ##__VA_ARGS__); exit(1); } \
} while (0)

static int64_t sar16(int64_t v) {
	return v >= 0 ? (v >> 16) : -(((-v) + 65535) >> 16);
}

static uint32_t ref_ease_out_cubic(uint32_t t) {
	if (t >= 65536u) return 65536u;
	uint64_t inv = 65536u - t;
	uint64_t inv2 = (inv * inv) >> 16;
	inv2 = (inv2 * inv) >> 16;
	return (uint32_t)(65536u - inv2);
}

static uint32_t ref_ease_in_out_cubic(uint32_t t) {
	if (t >= 65536u) return 65536u;
	if (t < 32768u) {
		uint64_t t0 = t;
		t0 *= t;
		t0 >>= 16;
		t0 *= t;
		t0 >>= 14;
		return (uint32_t)t0;
	}
	uint64_t t0 = 65536u - t;
	uint64_t t1 = t0 * t0 >> 16;
	t1 = t1 * t0 >> 14;
	return (uint32_t)(65536u - t1);
}

static uint32_t ref_ease_out_quad(uint32_t t) {
	if (t >= 65536u) return 65536u;
	uint64_t inv = 65536u - t;
	uint64_t inv2 = (inv * inv) >> 16;
	return (uint32_t)(65536u - inv2);
}

static uint32_t ref_progress_q16(uint64_t elapsed, uint64_t dur) {
	if (dur == 0 || elapsed >= dur) return 65536u;
	if (elapsed == 0) return 0;
	return (uint32_t)(((__uint128_t)elapsed * 65536u) / dur);
}

static int32_t ref_lerp_i32(int32_t start, int32_t end_val, uint32_t t) {
	if (t > 65536u) t = 65536u;
	int64_t diff = (int64_t)end_val - (int64_t)start;
	int64_t delta = sar16(diff * (int64_t)t);
	return (int32_t)((int64_t)start + delta);
}

static uint32_t ref_lerp_u32(uint32_t start, uint32_t end_val, uint32_t t) {
	if (t > 65536u) t = 65536u;
	int64_t diff = (int64_t)end_val - (int64_t)start;
	int64_t delta = sar16(diff * (int64_t)t);
	return (uint32_t)((int64_t)start + delta);
}

static int32_t ref_step_toward(int32_t cur, int32_t target, uint32_t dt, uint32_t hl) {
	if (cur == target) return target;
	if (hl == 0) return target;
	if (dt == 0) return cur;
	if ((uint64_t)dt >= (uint64_t)hl * 12u) return target;
	uint64_t x = ((uint64_t)dt << 16) / (uint64_t)hl;
	uint64_t n = x >> 16;
	uint64_t f = x & 0xFFFFu;
	uint64_t f2 = (f * f) >> 16;
	uint64_t f3 = (f2 * f) >> 16;
	uint64_t t1 = (f * 45426u) >> 16;
	uint64_t term2 = (f2 * 15743u) >> 16;
	uint64_t term3 = (f3 * 3638u) >> 16;
	uint64_t decay = 65536u - t1 + term2 - term3;
	decay >>= n;
	uint64_t alpha = 65536u - decay;
	int64_t diff = (int64_t)target - (int64_t)cur;
	int64_t delta = sar16(diff * (int64_t)alpha);
	if (delta == 0) delta = diff > 0 ? 1 : -1;
	return (int32_t)((int64_t)cur + delta);
}

static void test_easing(void) {
	uint32_t prev_c = 0, prev_io = 0, prev_q = 0;
	for (uint32_t t = 0; t <= 65536u; t++) {
		uint32_t c = k_ease_out_cubic(t);
		uint32_t io = k_ease_in_out_cubic(t);
		uint32_t q = k_ease_out_quad(t);
		CHECK(c == ref_ease_out_cubic(t), "ease_out_cubic t=%u got=%u want=%u",
		      t, c, ref_ease_out_cubic(t));
		CHECK(io == ref_ease_in_out_cubic(t), "ease_in_out_cubic t=%u got=%u want=%u",
		      t, io, ref_ease_in_out_cubic(t));
		CHECK(q == ref_ease_out_quad(t), "ease_out_quad t=%u got=%u want=%u",
		      t, q, ref_ease_out_quad(t));
		CHECK(c >= prev_c && io >= prev_io && q >= prev_q, "easing monotonicity t=%u", t);
		CHECK(c <= 65536u && io <= 65536u && q <= 65536u, "easing bounds t=%u", t);
		prev_c = c; prev_io = io; prev_q = q;
	}
	CHECK(k_ease_out_cubic(0) == 0 && k_ease_out_cubic(65536u) == 65536u, "ease cubic endpoints");
	CHECK(k_ease_in_out_cubic(0) == 0 && k_ease_in_out_cubic(32768u) == 32768u &&
	      k_ease_in_out_cubic(65536u) == 65536u, "ease inout endpoints");
	CHECK(k_ease_out_quad(0) == 0 && k_ease_out_quad(65536u) == 65536u, "ease quad endpoints");
	for (uint32_t k = 0; k < 200; k++) {
		uint32_t t = 65536u + k * 100000u;
		CHECK(k_ease_out_cubic(t) == 65536u, "ease_out_cubic clamps high");
		CHECK(k_ease_in_out_cubic(t) == 65536u, "ease_in_out_cubic clamps high");
		CHECK(k_ease_out_quad(t) == 65536u, "ease_out_quad clamps high");
	}
	CHECK(k_ease_out_cubic(UINT32_MAX) == 65536u, "ease_out_cubic UINT32_MAX");
	CHECK(k_ease_in_out_cubic(UINT32_MAX) == 65536u, "ease_in_out_cubic UINT32_MAX");
	CHECK(k_ease_out_quad(UINT32_MAX) == 65536u, "ease_out_quad UINT32_MAX");
}

static void test_progress_lerp(void) {
	CHECK(k_progress_q16(0, 0) == 65536u, "progress dur0");
	CHECK(k_progress_q16(UINT64_MAX, 0) == 65536u, "progress dur0 huge");
	CHECK(k_progress_q16(0, 1000) == 0, "progress elapsed0");
	CHECK(k_progress_q16(1000, 1000) == 65536u, "progress elapsed==dur");
	CHECK(k_progress_q16(UINT64_MAX, UINT64_MAX) == 65536u, "progress max");
	CHECK(k_progress_q16(999, 1000) == ref_progress_q16(999, 1000), "progress near end");

	uint64_t rng = 0x123456789ABCDEF0ULL;
	for (int i = 0; i < 5000; i++) {
		rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17;
		uint64_t dur = rng >> (rng & 63);
		rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17;
		uint64_t el = dur ? (rng % dur) : rng;
		if (dur == 0) el = rng;
		uint32_t got = k_progress_q16(el, dur);
		uint32_t want = ref_progress_q16(el, dur);
		CHECK(got == want, "progress el=%llu dur=%llu got=%u want=%u",
		      (unsigned long long)el, (unsigned long long)dur, got, want);
	}
	/* Large-duration exactness that naive (elapsed << 16) would overflow */
	uint64_t big_dur = 0xE000000000000001ULL;
	uint64_t big_el = 0x7000000000000000ULL;
	CHECK(k_progress_q16(big_el, big_dur) == ref_progress_q16(big_el, big_dur),
	      "progress large exact");
	CHECK(k_progress_q16(UINT64_MAX - 1, UINT64_MAX) == ref_progress_q16(UINT64_MAX - 1, UINT64_MAX),
	      "progress u64 edge exact");
	CHECK(k_progress_q16(1, UINT64_MAX) == ref_progress_q16(1, UINT64_MAX),
	      "progress tiny exact");
	CHECK(k_progress_q16(1, 3) == 21845u, "progress 1/3 exact");

	for (int i = 0; i <= 65536; i += 257) {
		uint32_t t = (uint32_t)i;
		CHECK(k_lerp_i32(0, 1000, t) == ref_lerp_i32(0, 1000, t), "lerp_i32 pos");
		CHECK(k_lerp_i32(-1000, 1000, t) == ref_lerp_i32(-1000, 1000, t), "lerp_i32 neg");
		CHECK(k_lerp_i32(1000, -1000, t) == ref_lerp_i32(1000, -1000, t), "lerp_i32 rev");
		CHECK(k_lerp_u32(0, 0xFFFFFFFFu, t) == ref_lerp_u32(0, 0xFFFFFFFFu, t), "lerp_u32 max");
		CHECK(k_lerp_u32(0xFFFFFFFFu, 0, t) == ref_lerp_u32(0xFFFFFFFFu, 0, t), "lerp_u32 rev");
		CHECK(k_lerp_u32(0x12345678u, 0x9ABCDEF0u, t) == ref_lerp_u32(0x12345678u, 0x9ABCDEF0u, t),
		      "lerp_u32 mid");
	}
	CHECK(k_lerp_i32(INT32_MIN, INT32_MAX, 0) == INT32_MIN, "lerp_i32 min t0");
	CHECK(k_lerp_i32(INT32_MIN, INT32_MAX, 65536u) == INT32_MAX, "lerp_i32 max t1");
	CHECK(k_lerp_i32(123, -456, 65536u) == -456, "lerp_i32 exact t1");
	CHECK(k_lerp_i32(123, -456, 0) == 123, "lerp_i32 exact t0");
	CHECK(k_lerp_i32(123, -456, UINT32_MAX) == -456, "lerp_i32 clamps t high");
	CHECK(k_lerp_u32(123, 456, UINT32_MAX) == 456u, "lerp_u32 clamps t high");
	CHECK(k_lerp_u32(456, 123, 65536u) == 123u, "lerp_u32 exact t1");
	CHECK(k_lerp_u32(456, 123, 0) == 456u, "lerp_u32 exact t0");
	CHECK(k_lerp_u32(0, UINT32_MAX, 65536u) == UINT32_MAX, "lerp_u32 max t1");
}

static void test_step_toward(void) {
	const uint32_t hls[] = { 0, 1, 16, 45, 100, 1000000 };
	const int32_t vals[] = { 0, 1, -1, 1000, -1000, INT32_MAX, INT32_MIN };
	for (size_t hi = 0; hi < sizeof(hls) / sizeof(hls[0]); hi++) {
		for (size_t ci = 0; ci < sizeof(vals) / sizeof(vals[0]); ci++) {
			for (size_t ti = 0; ti < sizeof(vals) / sizeof(vals[0]); ti++) {
				for (uint32_t dt = 0; dt <= 130; dt += 13) {
					int32_t got = k_step_toward_q16(vals[ci], vals[ti], dt, hls[hi]);
					int32_t want = ref_step_toward(vals[ci], vals[ti], dt, hls[hi]);
					CHECK(got == want, "step cur=%d tgt=%d dt=%u hl=%u got=%d want=%d",
					      vals[ci], vals[ti], dt, hls[hi], got, want);
				}
			}
		}
	}
	/* Convergence without stalling: every non-snap step moves strictly toward target */
	int32_t cur = -50000;
	for (int i = 0; i < 500; i++) {
		int32_t next = k_step_toward_q16(cur, 120000, 16, 45);
		CHECK(next > cur && next <= 120000, "step monotonic i=%d cur=%d next=%d", i, cur, next);
		cur = next;
		if (cur == 120000) break;
	}
	CHECK(cur == 120000, "step converges to target");
	int32_t neg = 50000;
	for (int i = 0; i < 500; i++) {
		int32_t next = k_step_toward_q16(neg, -70000, 16, 45);
		CHECK(next < neg && next >= -70000, "step monotonic neg i=%d", i);
		neg = next;
		if (neg == -70000) break;
	}
	CHECK(neg == -70000, "step converges negative");
	/* Tiny dt still moves at least 1 unit */
	CHECK(k_step_toward_q16(0, 1000000, 1, 1000000) >= 1, "step no stall tiny dt");
	CHECK(k_step_toward_q16(0, -1000000, 1, 1000000) <= -1, "step no stall tiny dt neg");
}

static void test_tween(void) {
	k_tween_init(NULL, 0);
	k_tween_set(NULL, 100, 10, 20);
	k_tween_snap(NULL);
	CHECK(k_tween_step(NULL, 0) == 0, "tween_step null");
	CHECK(k_tween_alpha_u8(NULL) == 0, "tween_alpha null");

	Tween tw;
	memset(&tw, 0xEE, sizeof(tw));
	k_tween_init(&tw, 70000);
	CHECK(tw.start_q16 == 65536u && tw.cur_q16 == 65536u && tw.target_q16 == 65536u, "tween_init clamp");
	CHECK(tw.active == 0 && tw.start_ns == 0 && tw.dur_ns == 0, "tween_init fields");
	k_tween_init(&tw, 1234);
	CHECK(tw.start_q16 == 1234u && tw.cur_q16 == 1234u && tw.target_q16 == 1234u, "tween_init value");

	/* dur_ns == 0 snaps immediately */
	k_tween_set(&tw, 5000, 0, 777);
	CHECK(tw.cur_q16 == 5000u && tw.target_q16 == 5000u && tw.start_q16 == 5000u, "tween_set snap dur0");
	CHECK(tw.active == 0 && tw.start_ns == 0 && tw.dur_ns == 0, "tween_set snap fields");

	/* target == cur snaps */
	k_tween_set(&tw, 5000, 1000, 777);
	CHECK(tw.active == 0 && tw.cur_q16 == 5000u, "tween_set snap same target");

	/* Normal tween: 0 -> 65536 over 1ms, now=10ms */
	k_tween_init(&tw, 0);
	k_tween_set(&tw, 65536, 1000000, 10000);
	CHECK(tw.start_q16 == 0 && tw.target_q16 == 65536u && tw.cur_q16 == 0, "tween_set start");
	CHECK(tw.active == 1 && tw.start_ns == 10000 && tw.dur_ns == 1000000, "tween_set times");

	CHECK(k_tween_step(&tw, 9000) == 1, "tween_step before start active");
	CHECK(tw.cur_q16 == 0, "tween_step before start stays start");

	const uint64_t times[] = { 10000, 110000, 260000, 500000, 750000, 999999 };
	for (size_t i = 0; i < sizeof(times) / sizeof(times[0]); i++) {
		uint64_t elapsed = times[i] - 10000;
		uint32_t want = ref_lerp_u32(0, 65536u,
		       ref_ease_out_cubic(ref_progress_q16(elapsed, 1000000)));
		uint32_t active = k_tween_step(&tw, times[i]);
		CHECK(active == 1, "tween_step active i=%zu", i);
		CHECK(tw.cur_q16 == want, "tween_step value i=%zu got=%u want=%u", i, tw.cur_q16, want);
		CHECK(tw.active == 1, "tween_step flags active i=%zu", i);
	}
	CHECK(k_tween_step(&tw, 1010000) == 0, "tween_step finish return");
	CHECK(tw.cur_q16 == 65536u && tw.start_q16 == 65536u && tw.target_q16 == 65536u,
	      "tween_step finish value");
	CHECK(tw.active == 0 && tw.start_ns == 0 && tw.dur_ns == 0, "tween_step finish fields");
	CHECK(k_tween_step(&tw, 2000000) == 0, "tween_step inactive stays 0");

	/* Mid-flight retarget starts from current value; snap jumps to target */
	k_tween_init(&tw, 0);
	k_tween_set(&tw, 65536, 1000000, 100);
	CHECK(k_tween_step(&tw, 300100) == 1, "retarget step1");
	uint32_t mid = tw.cur_q16;
	CHECK(mid > 0 && mid < 65536u, "retarget mid range");
	k_tween_set(&tw, 0, 500000, 400000);
	CHECK(tw.start_q16 == mid && tw.cur_q16 == mid && tw.target_q16 == 0, "retarget fields");
	CHECK(tw.active == 1 && tw.start_ns == 400000 && tw.dur_ns == 500000, "retarget times");
	CHECK(k_tween_step(&tw, 500000) == 1, "retarget progress");
	CHECK(tw.cur_q16 <= mid, "retarget moving down");
	k_tween_snap(&tw);
	CHECK(tw.cur_q16 == 0 && tw.start_q16 == 0 && tw.target_q16 == 0, "tween_snap value");
	CHECK(tw.active == 0 && tw.start_ns == 0 && tw.dur_ns == 0, "tween_snap fields");

	/* tween_alpha_u8 mapping and bounds */
	const uint32_t alphas[] = { 0, 1, 128, 32768, 65535, 65536, 100000 };
	for (size_t i = 0; i < sizeof(alphas) / sizeof(alphas[0]); i++) {
		memset(&tw, 0, sizeof(tw));
		tw.cur_q16 = alphas[i];
		uint32_t got = k_tween_alpha_u8(&tw);
		uint64_t want = ((uint64_t)alphas[i] * 255u + 32768u) >> 16;
		if (want > 255u) want = 255u;
		CHECK(got == (uint32_t)want, "tween_alpha %zu got=%u want=%llu", i, got,
		      (unsigned long long)want);
		CHECK(got <= 255u, "tween_alpha bound");
	}
}

static void test_scroller(void) {
	k_scroller_init(NULL, 0, 100);
	k_scroller_set_bounds(NULL, 0, 100);
	k_scroller_jump(NULL, 5);
	CHECK(k_scroller_impulse(NULL, 10, 0, 0) == 0, "scroller_impulse null");
	CHECK(k_scroller_step(NULL, 0) == 0, "scroller_step null");

	SmoothScroller s;
	memset(&s, 0xEE, sizeof(s));
	k_scroller_init(&s, 5000, 100);
	CHECK(s.min_q8 == 5000 && s.max_q8 == 5000 && s.pos_q8 == 5000 && s.target_q8 == 5000,
	      "scroller_init inverted bounds");
	CHECK(s.vel_q8 == 0 && s.active == 0 && s.last_ns == 0, "scroller_init fields");

	k_scroller_init(&s, -5000, 20000);
	CHECK(s.pos_q8 == -5000 && s.target_q8 == -5000 && s.min_q8 == -5000 && s.max_q8 == 20000,
	      "scroller_init normal");

	/* reduce_motion snaps target/pos within bounds */
	uint32_t active = k_scroller_impulse(&s, 100000, 5000, 1);
	CHECK(active == 0, "impulse reduce returns 0");
	CHECK(s.target_q8 == 20000 && s.pos_q8 == 20000 && s.active == 0 && s.vel_q8 == 0,
	      "impulse reduce snaps clamped");
	CHECK(k_scroller_step(&s, 5016) == 0, "step inactive 0");

	/* jump clamps and settles */
	k_scroller_jump(&s, 999999);
	CHECK(s.pos_q8 == 20000 && s.target_q8 == 20000 && s.active == 0, "jump clamp high");
	k_scroller_jump(&s, -999999);
	CHECK(s.pos_q8 == -5000 && s.target_q8 == -5000 && s.active == 0, "jump clamp low");
	k_scroller_jump(&s, -1234);
	CHECK(s.pos_q8 == -1234 && s.target_q8 == -1234 && s.active == 0, "jump inside");

	/* impulse starts motion and clamps target */
	active = k_scroller_impulse(&s, 50000, 1000, 0);
	CHECK(active == 1 && s.target_q8 == 20000 && s.active == 1 && s.last_ns == 1000,
	      "impulse start");
	CHECK(k_scroller_impulse(&s, -100000, 1000, 0) == 1, "impulse negative target active");
	CHECK(s.target_q8 == -5000, "impulse negative clamps");
	/* now target is min; pos -1234 > min. Step convergence */
	int32_t last_pos = s.pos_q8;
	uint64_t now = 1000;
	int settled_step = -1;
	for (int i = 0; i < 2000; i++) {
		now += 16000000;
		uint32_t r = k_scroller_step(&s, now);
		CHECK(s.pos_q8 >= s.min_q8 && s.pos_q8 <= s.max_q8, "step clamps bounds i=%d pos=%d", i, s.pos_q8);
		if (r == 1) {
			CHECK(s.active == 1, "step active flag");
			CHECK(s.pos_q8 <= last_pos, "step monotonic toward min i=%d", i);
			CHECK(s.vel_q8 == s.pos_q8 - last_pos, "step vel tracks delta i=%d", i);
		} else {
			CHECK(s.pos_q8 == s.target_q8 && s.active == 0 && s.vel_q8 == 0,
			      "step settled state i=%d", i);
			settled_step = i;
			break;
		}
		last_pos = s.pos_q8;
	}
	CHECK(settled_step >= 0, "scroller converges and settles");
	CHECK(s.pos_q8 == -5000, "scroller settled at target");

	/* Positive convergence, same/backwards timestamps still converge without stall */
	k_scroller_init(&s, -1000, 30000);
	k_scroller_jump(&s, -1000);
	CHECK(k_scroller_impulse(&s, 25000, 100, 0) == 1, "impulse positive");
	last_pos = s.pos_q8;
	for (int i = 0; i < 2000; i++) {
		uint32_t r = k_scroller_step(&s, 100); /* unchanged time -> dt=1ms */
		CHECK(s.pos_q8 >= s.min_q8 && s.pos_q8 <= s.max_q8, "step same-now clamp");
		if (r == 1) {
			CHECK(s.pos_q8 >= last_pos, "step same-now monotonic i=%d", i);
		} else {
			CHECK(s.pos_q8 == s.target_q8 && s.active == 0 && s.vel_q8 == 0, "step same-now settled");
			last_pos = s.pos_q8;
			break;
		}
		last_pos = s.pos_q8;
	}
	CHECK(s.pos_q8 == s.target_q8 && s.pos_q8 == 24000, "step same-now converged to 24000");

	/* set_bounds clamps pos/target and clears active when equal */
	k_scroller_init(&s, 0, 10000);
	k_scroller_jump(&s, 8000);
	CHECK(k_scroller_impulse(&s, 2000, 0, 0) == 1, "impulse moves target");
	k_scroller_jump(&s, 5000);
	k_scroller_set_bounds(&s, 6000, 7000);
	CHECK(s.min_q8 == 6000 && s.max_q8 == 7000 && s.pos_q8 == 6000 && s.target_q8 == 6000,
	      "set_bounds clamps both");
	CHECK(s.active == 0 && s.vel_q8 == 0, "set_bounds clears active");
	k_scroller_set_bounds(&s, 7000, 5000);
	CHECK(s.min_q8 == 7000 && s.max_q8 == 7000 && s.pos_q8 == 7000 && s.target_q8 == 7000,
	      "set_bounds inverted");
	/* impulse with delta 0 at target stays inactive */
	k_scroller_jump(&s, 5000);
	CHECK(k_scroller_impulse(&s, 0, 42, 0) == 0, "impulse zero at target");
	CHECK(s.active == 0 && s.vel_q8 == 0, "impulse zero fields");
}

static void ref_scrollbar(const ScrollbarSpec *sp, int32_t out[2]) {
	if (!sp) { out[0] = 0; out[1] = 0; return; }
	int64_t track = sp->track_len;
	int64_t vp = sp->viewport_len;
	int64_t ct = sp->content_len;
	if (track <= 0 || vp <= 0 || ct <= vp) { out[0] = 0; out[1] = 0; return; }
	int64_t th = (track * vp) / ct;
	if (sp->min_thumb > 0 && th < sp->min_thumb) th = sp->min_thumb;
	if (th > track) th = track;
	if (th < 0) th = 0;
	int64_t travel = track - th;
	int64_t max_scroll = ct - vp;
	int64_t scroll = sp->scroll_pos;
	if (scroll < 0) scroll = 0;
	else if (scroll > max_scroll) scroll = max_scroll;
	int64_t pos = 0;
	if (travel > 0) pos = (scroll * travel) / max_scroll;
	out[0] = (int32_t)pos;
	out[1] = (int32_t)th;
}

static void test_scrollbar(void) {
	int32_t out[2] = { -1, -1 };
	k_scrollbar_thumb(NULL, out);
	CHECK(out[0] == 0 && out[1] == 0, "scrollbar null");

	const int32_t tracks[] = { -10, 0, 1, 10, 100, 1000, 100000 };
	const int32_t vps[] = { -5, 0, 1, 5, 50, 1000 };
	const int32_t cts[] = { -1, 0, 1, 5, 50, 1000, 5000 };
	const int32_t scrolls[] = { INT32_MIN, -100, -1, 0, 1, 50, 1000, 100000, INT32_MAX };
	const int32_t mins[] = { -5, 0, 1, 10, 2000 };

	for (size_t ti = 0; ti < sizeof(tracks) / sizeof(tracks[0]); ti++) {
		for (size_t vi = 0; vi < sizeof(vps) / sizeof(vps[0]); vi++) {
			for (size_t ci = 0; ci < sizeof(cts) / sizeof(cts[0]); ci++) {
				for (size_t si = 0; si < sizeof(scrolls) / sizeof(scrolls[0]); si++) {
					for (size_t mi = 0; mi < sizeof(mins) / sizeof(mins[0]); mi++) {
						ScrollbarSpec sp = {
							.track_len = tracks[ti], .viewport_len = vps[vi],
							.content_len = cts[ci], .scroll_pos = scrolls[si],
							.min_thumb = mins[mi], ._pad0 = 0
						};
						int32_t want[2];
						ref_scrollbar(&sp, want);
						k_scrollbar_thumb(&sp, out);
						CHECK(out[0] == want[0] && out[1] == want[1],
						      "scrollbar t=%d vp=%d ct=%d sc=%d min=%d got=(%d,%d) want=(%d,%d)",
						      sp.track_len, sp.viewport_len, sp.content_len, sp.scroll_pos,
						      sp.min_thumb, out[0], out[1], want[0], want[1]);
						CHECK(out[1] >= 0 && out[1] <= (sp.track_len > 0 ? sp.track_len : 0),
						      "scrollbar thumb_len bounds");
						CHECK(out[0] >= 0 && out[0] <= (sp.track_len > 0 ? sp.track_len : 0),
						      "scrollbar thumb_pos bounds");
					}
				}
			}
		}
	}
	/* Explicit monotonicity and endpoint checks */
	ScrollbarSpec sp = { .track_len = 200, .viewport_len = 50, .content_len = 500,
	                     .scroll_pos = 0, .min_thumb = 16, ._pad0 = 0 };
	int32_t prev = -1;
	for (int32_t pos = 0; pos <= 500; pos += 5) {
		sp.scroll_pos = pos;
		k_scrollbar_thumb(&sp, out);
		CHECK(out[1] == 20, "scrollbar thumb_len 200*50/500=20");
		CHECK(out[0] >= prev, "scrollbar monotonic pos");
		CHECK(out[0] <= sp.track_len - out[1], "scrollbar travel bound");
		prev = out[0];
	}
	sp.scroll_pos = -999;
	k_scrollbar_thumb(&sp, out);
	CHECK(out[0] == 0, "scrollbar negative scroll clamps 0");
	sp.scroll_pos = 199999;
	k_scrollbar_thumb(&sp, out);
	CHECK(out[0] == sp.track_len - out[1], "scrollbar high scroll clamps travel");
	sp.min_thumb = 500;
	k_scrollbar_thumb(&sp, out);
	CHECK(out[1] == sp.track_len && out[0] == 0, "scrollbar min_thumb clamps to track");
	sp.viewport_len = 500;
	k_scrollbar_thumb(&sp, out);
	CHECK(out[0] == 0 && out[1] == 0, "scrollbar content==viewport zero thumb");
	/* Large 32-bit positive products (fit in i64, exercise 64-bit division) */
	ScrollbarSpec big = { .track_len = 2000000000, .viewport_len = 1000000000,
	                      .content_len = 2000000000, .scroll_pos = 500000000,
	                      .min_thumb = 1, ._pad0 = 0 };
	int32_t want[2];
	ref_scrollbar(&big, want);
	k_scrollbar_thumb(&big, out);
	CHECK(out[0] == want[0] && out[1] == want[1], "scrollbar large products");
}

int main(void) {
	test_easing();
	test_progress_lerp();
	test_step_toward();
	test_tween();
	test_scroller();
	test_scrollbar();
	printf("STD_DRAW2D_MOTION_OK\n");
	return 0;
}
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	./sapphire build --target sysv_x64 --emit obj "$TMP/lib_wrap.asm" -o "$TMP/lib_x64.o"
	$CLANG -O2 -Wall -Wextra "$TMP/test_main.c" "$TMP/lib_x64.o" -o "$TMP/test_x64"
	echo "--- Running sysv_x64 ---"
	out64=$(run_x64 "$TMP/test_x64")
	printf '%s\n' "$out64" | grep -qx 'STD_DRAW2D_MOTION_OK'
	echo "PASS: sysv_x64 motion suite passed!"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	./sapphire build --target aapcs64 --emit obj "$TMP/lib_wrap.asm" -o "$TMP/lib_a64.o"
	"$A64_CC" -O2 -Wall -Wextra "$TMP/test_main.c" "$TMP/lib_a64.o" -o "$TMP/test_a64"
	echo "--- Running aapcs64 ---"
	outa64=$(run_a64 "$TMP/test_a64")
	printf '%s\n' "$outa64" | grep -qx 'STD_DRAW2D_MOTION_OK'
	echo "PASS: aapcs64 motion suite passed!"
fi

if [ "$X64_CAN_RUN" -ne 1 ] && [ "$A64_CAN_RUN" -ne 1 ]; then
	echo "FAIL: neither x86-64 nor AArch64 execution available"
	exit 1
fi

echo "PASS: tests/test_std_bifrost_motion.sh"
