#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_std_vex.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
ALL6_LIST="sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64"

echo "=== 1. Zero-Byte Import (6 ABIs), Module Version, Hydro FFI & Layer 1 Freestanding Gate ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/vex/rast.hydro" as rast
import "std/vex/parse.hydro" as parse
import "std/vex/vex.hydro" as vex
EOF

for tgt in $ALL6_LIST; do
	./sapphire build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: importing std/vex/{rast,parse,vex}.asm emitted $sz bytes on $tgt"
		exit 1
	fi
done

for mod in std/vex/scan.hydro std/vex/rast.hydro std/vex/parse.hydro std/vex/vex.hydro; do
	if ! grep -qE '^[[:space:]]*module_version[[:space:]]+1,[[:space:]]*0,[[:space:]]*0$' "$mod"; then
		echo "FAIL: $mod missing top-level 'module_version 1, 0, 0'"
		exit 1
	fi
	if grep -nE '(std/os/|std/io\.asm|\bsys_trap\b|\bsyscall\b|\bsvc\b)' "$mod"; then
		echo "FAIL: $mod violated Layer 1 freestanding boundary (OS import or syscall)"
		exit 1
	fi
	if grep -nE '(user/vex/|user/lib/|std/gfx/|docs/spec/)' "$mod"; then
		echo "FAIL: $mod contains stale path reference"
		exit 1
	fi
done

API_OUT=$(./sapphire inspect api std/vex/vex.hydro)
for sym in pack_find validate inspect frame_at render_at render; do
	if ! printf '%s\n' "$API_OUT" | grep -qE "contract ${sym} .*\[hydro: function ${sym}\("; then
		echo "FAIL: std/vex/vex.hydro public contract '${sym}' missing accurate '// hydro: function ${sym}(...)' annotation"
		printf '%s\n' "$API_OUT"
		exit 1
	fi
done
echo "PASS: 0-byte import on all 6 ABIs, module_version 1.0.0, Hydro FFI annotations & Layer 1 freestanding clean!"

echo "=== 2. Strict Pin-Safe, No-SIMD, Contract & Formatting Proof (6 ABIs) ==="
for mod in std/vex/scan.hydro std/vex/rast.hydro std/vex/parse.hydro std/vex/vex.hydro; do
	CHK_OUT=$(./sapphire check \
		--target "$ALL6" \
		--no-simd --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt \
		"$mod" 2>&1)
	if printf '%s\n' "$CHK_OUT" | grep -qE '(VIOLATED|UNPROVEN|[1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings)'; then
		echo "FAIL: strict check failed for $mod"
		printf '%s\n' "$CHK_OUT"
		exit 1
	fi
	proven=$(printf '%s\n' "$CHK_OUT" | grep -m1 'check summary:' | sed -E 's/.*summary: ([0-9]+) proven.*/\1/')
	echo "PASS: $mod -> ${proven} proven, 0 violated, 0 unproven, 0 findings across all 6 ABIs"
done

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 vs aapcs64 QEMU Bit-for-Bit Parity) ==="
cat > "$TMP/lib_vex.asm" <<'EOF'
import "std/draw2d/blit.hydro" as blit
import "std/draw2d/color.hydro" as color
import "std/draw2d/blur.hydro" as blur
import "std/math/fixed.hydro" as fixed
import "std/enc/codec.hydro" as codec
import "std/compress/deflate.hydro" as deflate
import "std/image/png.hydro" as png
import "std/hash/crc32c.hydro" as crc32c
import "std/vex/vex.hydro" as vex

export k_vex_validate, function
export k_vex_inspect, function
export k_vex_frame_at, function
export k_vex_render, function
export k_vex_render_at, function
export k_vex_pack_find, function
export k_crc32c_hash, function

region rodata, alloc, align=16
	emit color.rodata
	emit fixed.rodata
	emit codec.rodata
	emit deflate.rodata
	emit crc32c.rodata
	emit vex.rodata
end

region text, alloc, exec, align=16
	emit blit.text
	emit color.text
	emit blur.text
	emit fixed.text
	emit codec.text
	emit deflate.text
	emit png.text
	emit crc32c.text
	emit vex.text

	align 4
	k_vex_validate:
		if_arch x86_64
			jmp vex.validate
		else
			b vex.validate
		end

	align 4
	k_vex_inspect:
		if_arch x86_64
			jmp vex.inspect
		else
			b vex.inspect
		end

	align 4
	k_vex_frame_at:
		if_arch x86_64
			jmp vex.frame_at
		else
			b vex.frame_at
		end

	align 4
	k_vex_render:
		if_arch x86_64
			jmp vex.render
		else
			b vex.render
		end

	align 4
	k_vex_render_at:
		if_arch x86_64
			jmp vex.render_at
		else
			b vex.render_at
		end

	align 4
	k_vex_pack_find:
		if_arch x86_64
			jmp vex.pack_find
		else
			b vex.pack_find
		end

	align 4
	k_crc32c_hash:
		if_arch x86_64
			jmp crc32c.hash
		else
			b crc32c.hash
		end
end
EOF

cat > "$TMP/harness.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum {
	ERR_OK = 0,
	ERR_SYNTAX = 1,
	ERR_UNSUPPORTED = 2,
	ERR_RANGE = 3,
	ERR_LIMIT = 4,
	ERR_UNBALANCED = 5,
	ERR_INVALID_REF = 6,
	ERR_NOT_FOUND = 7,
	ERR_OUT_OF_MEMORY = 8,
	ERR_BAD_ARG = 9
};

enum {
	RENDER_STRETCH = 1,
	RENDER_DEFLATE = 2
};

enum {
	LOOP_INFINITE = 0,
	LOOP_ONCE = 1,
	LOOP_PINGPONG = 2,
	LOOP_COUNT = 3
};

enum {
	DOC_FLAG_HAS_HOTSPOT = 1,
	DOC_FLAG_ANIM_FRAMES = 2,
	DOC_FLAG_ANIM_CONTINUOUS = 4
};

#define FRAME_AUTO 0xFFFFFFFFu

typedef struct {
	uint64_t pixels;
	uint32_t width;
	uint32_t height;
	uint32_t stride_px;
	uint32_t _pad;
	int32_t clip_x0;
	int32_t clip_y0;
	int32_t clip_x1;
	int32_t clip_y1;
} BlitSurface;

typedef struct {
	uint32_t error_code;
	uint32_t line;
	uint32_t column;
	uint32_t _pad;
} Diagnostic;

typedef struct {
	uint64_t src_ptr;
	uint64_t src_len;
	uint64_t scratch_ptr;
	uint64_t scratch_len;
	int32_t dst_x;
	int32_t dst_y;
	int32_t dst_width;
	int32_t dst_height;
	uint32_t tint_argb;
	uint32_t flags;
	uint64_t out_diag;
} RenderSpec;

typedef struct {
	int64_t canvas_w_q16;
	int64_t canvas_h_q16;
	int64_t hotspot_x_q16;
	int64_t hotspot_y_q16;
	uint32_t frame_count;
	uint32_t total_duration_ms;
	uint16_t loop_mode;
	uint16_t loop_count;
	uint32_t flags;
} DocumentInfo;

typedef struct {
	uint32_t frame_index;
	uint32_t delay_ms;
	uint32_t next_change_ms;
	uint32_t finished;
} FrameTiming;

extern uint64_t k_vex_validate(const char *src, uint64_t len, Diagnostic *diag);
extern uint64_t k_vex_inspect(const RenderSpec *spec, DocumentInfo *info);
extern uint64_t k_vex_frame_at(const RenderSpec *spec, uint32_t time_ms, FrameTiming *out);
extern uint64_t k_vex_render(BlitSurface *surf, const RenderSpec *spec);
extern uint64_t k_vex_render_at(BlitSurface *surf, const RenderSpec *spec, uint32_t time_ms, uint32_t frame_idx);
extern uint32_t k_crc32c_hash(const void *src, uint64_t len);

#define CHECK(cond, msg) do { \
	if (!(cond)) { \
		fprintf(stderr, "FAIL: %s (line %d)\n", (msg), __LINE__); \
		return 1; \
	} \
} while (0)

static void init_surface(BlitSurface *s, uint32_t *pix, uint32_t w, uint32_t h, uint32_t fill) {
	for (uint32_t i = 0; i < w * h; ++i) pix[i] = fill;
	s->pixels = (uint64_t)(uintptr_t)pix;
	s->width = w;
	s->height = h;
	s->stride_px = w;
	s->_pad = 0;
	s->clip_x0 = 0;
	s->clip_y0 = 0;
	s->clip_x1 = (int32_t)w;
	s->clip_y1 = (int32_t)h;
}

static RenderSpec make_spec(const char *doc, uint8_t *scratch, size_t scratch_len,
                            int32_t w, int32_t h, uint32_t tint, uint32_t flags, Diagnostic *diag) {
	RenderSpec sp;
	memset(&sp, 0, sizeof(sp));
	sp.src_ptr = (uint64_t)(uintptr_t)doc;
	sp.src_len = doc ? (uint64_t)strlen(doc) : 0;
	sp.scratch_ptr = (uint64_t)(uintptr_t)scratch;
	sp.scratch_len = (uint64_t)scratch_len;
	sp.dst_x = 0;
	sp.dst_y = 0;
	sp.dst_width = w;
	sp.dst_height = h;
	sp.tint_argb = tint;
	sp.flags = flags;
	sp.out_diag = (uint64_t)(uintptr_t)diag;
	return sp;
}

static uint32_t count_diff(const uint32_t *a, const uint32_t *b, uint32_t n) {
	uint32_t c = 0;
	for (uint32_t i = 0; i < n; ++i) {
		if (a[i] != b[i]) ++c;
	}
	return c;
}

static uint32_t count_neq(const uint32_t *a, uint32_t val, uint32_t n) {
	uint32_t c = 0;
	for (uint32_t i = 0; i < n; ++i) {
		if (a[i] != val) ++c;
	}
	return c;
}

/* (a) Rich geometry, paths (M/L/Q/C/A/Z), strokes/caps/joins/dash, linear/radial/conic gradients,
 *     push/pop transforms (translate/scale/rotate), opacity, clip/unclip, layer, shadow & blur. */
static const char DOC_RICH[] =
	"vex 1\n"
	"canvas 96 96\n"
	"\n"
	"linear sky 0 0 0 96\n"
	"    stop 0 #4CA8F5\n"
	"    stop 0.6 #2862B8\n"
	"    stop 1 #102448\n"
	"end\n"
	"\n"
	"radial sun 28 24 22\n"
	"    space srgb\n"
	"    stop 0 #FFF6C0FF\n"
	"    stop 0.5 #FFAA22D0\n"
	"    stop 1 #FF550000\n"
	"end\n"
	"\n"
	"conic badge 72 24 0\n"
	"    stop 0 #FF3366\n"
	"    stop 0.5 #33DD88\n"
	"    stop 1 #FF3366\n"
	"end\n"
	"\n"
	"define star_mark\n"
	"    fill #FFFFFFCC\n"
	"    polygon 0 -8 2 -2 8 -2 3 2 5 8 0 4 -5 8 -3 2 -8 -2 -2 -2\n"
	"end\n"
	"\n"
	"// Background rounded card with linear gradient\n"
	"fill @sky\n"
	"roundrect 2 2 92 92 14\n"
	"\n"
	"// Radial glow circle + conic squircle\n"
	"fill @sun\n"
	"circle 28 24 20\n"
	"fill @badge\n"
	"squircle 58 10 28 28 8\n"
	"\n"
	"// Ellipse with solid fill + dashed round-cap stroke\n"
	"fill #22CC88B0\n"
	"stroke #FFFFFF\n"
	"width 2.5\n"
	"cap round\n"
	"join round\n"
	"dash 0 5 3\n"
	"ellipse 28 66 18 11\n"
	"dash none\n"
	"\n"
	"// Path with move, line, quad, cubic, arc, close + miter/bevel strokes\n"
	"fill #F2C94CCC\n"
	"stroke #1C1C28\n"
	"width 2\n"
	"cap square\n"
	"join miter\n"
	"miter 4\n"
	"path\n"
	"    move 48 52\n"
	"    line 84 52\n"
	"    quad 90 66 78 78\n"
	"    cubic 68 88 54 86 48 74\n"
	"    arc 10 10 0 0 1 48 52\n"
	"    close\n"
	"end\n"
	"\n"
	"// Open stroked line path with short/relative commands & bevel join\n"
	"fill none\n"
	"stroke #FF6699\n"
	"width 3\n"
	"cap butt\n"
	"join bevel\n"
	"path\n"
	"    M 10 86\n"
	"    l 22 -8 18 6 24 -7\n"
	"end\n"
	"\n"
	"// Grouped transform (push/translate/rotate/scale/opacity/pop) + reusable define\n"
	"push\n"
	"    translate 48 44\n"
	"    rotate 25\n"
	"    scale 1.2 1.2\n"
	"    opacity 0.85\n"
	"    draw @star_mark\n"
	"pop\n"
	"\n"
	"// Clipping region + unclip + rect\n"
	"clip nonzero\n"
	"    M 12 42\n"
	"    L 42 42\n"
	"    L 42 56\n"
	"    L 12 56\n"
	"    Z\n"
	"end\n"
	"fill #FF4433AA\n"
	"stroke none\n"
	"rect 8 38 40 24\n"
	"unclip\n"
	"\n"
	"// Isolated layer with alpha & multiply blend + soft shadow\n"
	"layer 44 14 40 40 0.75\n"
	"    blend multiply\n"
	"    shadow 2 2 2 #00000080\n"
	"    fill #99EE66\n"
	"    rect 50 20 20 14\n"
	"    shadow none\n"
	"end\n";

/* (b1) Symbolic icon using `current` paint for tint override */
static const char DOC_TINT[] =
	"vex 1\n"
	"canvas 32 32\n"
	"fill current\n"
	"roundrect 4 4 24 24 6\n"
	"fill none\n"
	"stroke current\n"
	"width 2\n"
	"circle 16 16 12\n";

/* (b2) Wide aspect ratio canvas (120x40) for letterbox vs stretch check */
static const char DOC_WIDE[] =
	"vex 1\n"
	"canvas 120 40\n"
	"fill #3399FF\n"
	"rect 0 0 120 40\n"
	"fill #FFEE33\n"
	"circle 60 20 12\n";

/* (c1) Multi-frame animated VEX with hotspot, loop pingpong, duration, frames + *_to interpolation */
static const char DOC_ANIM[] =
	"vex 1\n"
	"canvas 48 48\n"
	"hotspot 6 8\n"
	"loop pingpong\n"
	"duration 400\n"
	"\n"
	"define base_ring\n"
	"    fill none\n"
	"    stroke #3689E6\n"
	"    width 3\n"
	"    circle 24 24 14\n"
	"end\n"
	"\n"
	"frame 50\n"
	"    draw @base_ring\n"
	"    push\n"
	"        translate 24 24\n"
	"        rotate_to 0 90\n"
	"        translate_to 0 0 4 2\n"
	"        scale_to 1 1 1.25 1.25\n"
	"        opacity_to 0.5 1.0\n"
	"        fill #FF4455\n"
	"        circle 0 -12 4\n"
	"    pop\n"
	"end\n"
	"\n"
	"frame 80\n"
	"    draw @base_ring\n"
	"    push\n"
	"        translate 24 24\n"
	"        rotate_to 0 90\n"
	"        fill #33CC66\n"
	"        rect 8 -4 8 8\n"
	"    pop\n"
	"end\n"
	"\n"
	"frame 70\n"
	"    draw @base_ring\n"
	"    push\n"
	"        translate 24 24\n"
	"        rotate_to 0 90\n"
	"        fill #FFCC22\n"
	"        polygon 0 10 5 18 -5 18\n"
	"    pop\n"
	"end\n";

/* (c2) One-shot animated doc for loop once / finished==1 test */
static const char DOC_ONCE[] =
	"vex 1\n"
	"canvas 24 24\n"
	"loop once\n"
	"frame 40\n"
	"    fill #FF0000\n"
	"    rect 2 2 8 8\n"
	"end\n"
	"frame 60\n"
	"    fill #00FF00\n"
	"    rect 12 12 8 8\n"
	"end\n";

/* (d1) Transactional rollback: valid shape followed by syntax error */
static const char DOC_BAD_AFTER_VALID[] =
	"vex 1\n"
	"canvas 64 64\n"
	"fill #FF0000\n"
	"rect 0 0 64 64\n"
	"circle 32 32 20\n"
	"bogus_opcode 1 2 3\n";

/* (d2) Transactional rollback: valid frame 0 followed by broken frame 1 */
static const char DOC_BAD_FRAME1[] =
	"vex 1\n"
	"canvas 32 32\n"
	"frame 40\n"
	"    fill #00FF00\n"
	"    rect 0 0 32 32\n"
	"end\n"
	"frame 40\n"
	"    fill @nonexistent_grad\n"
	"    rect 0 0 32 32\n"
	"end\n";

/* (e) Negative security / bounds test vectors */
static const char DOC_BAD_HDR[]       = "vex 2\ncanvas 32 32\n";
static const char DOC_NO_CANVAS[]     = "vex 1\nfill #FFFFFF\nrect 0 0 10 10\n";
static const char DOC_UNBAL_PATH[]    = "vex 1\ncanvas 32 32\npath\n    move 1 1\n    line 10 10\n";
static const char DOC_UNBAL_POP[]     = "vex 1\ncanvas 32 32\npop\n";
static const char DOC_BAD_RANGE[]     = "vex 1\ncanvas 32 32\nopacity 1.5\nrect 0 0 10 10\n";
static const char DOC_ZERO_RECT[]     = "vex 1\ncanvas 32 32\nrect 0 0 0 10\n";
static const char DOC_BAD_REF[]       = "vex 1\ncanvas 32 32\nfill @missing\nrect 0 0 10 10\n";
static const char DOC_BARE_CR[]       = "vex 1\rcanvas 32 32\n";
static const char DOC_UTF8_BOM[]      = "\xEF\xBB\xBFvex 1\ncanvas 32 32\n";
static const char DOC_SCALE_CROSS[]   = "vex 1\ncanvas 32 32\nduration 100\nscale_to -1 1 1 1\nrect 4 4 8 8\n";

int main(void) {
	const size_t SCRATCH_SZ = 4 * 1024 * 1024;
	uint8_t *scratch = (uint8_t *)malloc(SCRATCH_SZ);
	CHECK(scratch != NULL, "malloc scratch");

	/* --- (a) Rich VEX v1.1 document --- */
	{
		Diagnostic d;
		uint64_t err = k_vex_validate(DOC_RICH, strlen(DOC_RICH), &d);
		CHECK(err == ERR_OK, "validate(DOC_RICH) == ERR_OK");

		const uint32_t W = 96, H = 96;
		uint32_t *fb = (uint32_t *)malloc(W * H * 4);
		BlitSurface surf;
		init_surface(&surf, fb, W, H, 0xFF000000u);
		RenderSpec sp = make_spec(DOC_RICH, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0, 0, &d);

		DocumentInfo info;
		err = k_vex_inspect(&sp, &info);
		CHECK(err == ERR_OK, "inspect(DOC_RICH) == ERR_OK");
		CHECK(info.canvas_w_q16 == (96LL << 16), "DOC_RICH canvas_w == 96");
		CHECK(info.canvas_h_q16 == (96LL << 16), "DOC_RICH canvas_h == 96");
		CHECK(info.frame_count == 1, "DOC_RICH static frame_count == 1");
		CHECK(info.total_duration_ms == 0, "DOC_RICH static duration == 0");

		err = k_vex_render(&surf, &sp);
		CHECK(err == ERR_OK, "render(DOC_RICH) == ERR_OK");
		CHECK(count_neq(fb, 0xFF000000u, W * H) > (W * H) / 2, "DOC_RICH painted >50% of canvas");
		uint32_t crc = k_crc32c_hash(fb, (uint64_t)W * H * 4);
		printf("CRC:rich=0x%08x\n", crc);
		free(fb);
	}

	/* --- (b) Tint override & aspect-preserving vs stretch --- */
	{
		Diagnostic d;
		const uint32_t W = 48, H = 48;
		uint32_t *fb_red = (uint32_t *)malloc(W * H * 4);
		uint32_t *fb_blu = (uint32_t *)malloc(W * H * 4);
		BlitSurface s1, s2;
		init_surface(&s1, fb_red, W, H, 0xFF101010u);
		init_surface(&s2, fb_blu, W, H, 0xFF101010u);

		RenderSpec sp1 = make_spec(DOC_TINT, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0xFFFF2244u, 0, &d);
		RenderSpec sp2 = make_spec(DOC_TINT, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0xFF2288FFu, 0, &d);
		CHECK(k_vex_render(&s1, &sp1) == ERR_OK, "render(DOC_TINT red)");
		CHECK(k_vex_render(&s2, &sp2) == ERR_OK, "render(DOC_TINT blue)");
		CHECK(count_diff(fb_red, fb_blu, W * H) > 200, "tint override changes painted pixels");

		/* Center pixel should reflect red vs blue tint */
		uint32_t c_red = fb_red[(H / 2) * W + (W / 2)];
		uint32_t c_blu = fb_blu[(H / 2) * W + (W / 2)];
		CHECK(((c_red >> 16) & 0xFF) > ((c_red) & 0xFF), "red tint center R > B");
		CHECK(((c_blu) & 0xFF) > ((c_blu >> 16) & 0xFF), "blue tint center B > R");

		printf("CRC:tint_red=0x%08x\n", k_crc32c_hash(fb_red, (uint64_t)W * H * 4));
		printf("CRC:tint_blu=0x%08x\n", k_crc32c_hash(fb_blu, (uint64_t)W * H * 4));
		free(fb_red);
		free(fb_blu);
	}
	{
		Diagnostic d;
		const uint32_t W = 64, H = 64;
		const uint32_t BG = 0xFF202020u;
		uint32_t *fb_fit = (uint32_t *)malloc(W * H * 4);
		uint32_t *fb_str = (uint32_t *)malloc(W * H * 4);
		BlitSurface s_fit, s_str;
		init_surface(&s_fit, fb_fit, W, H, BG);
		init_surface(&s_str, fb_str, W, H, BG);

		RenderSpec sp_fit = make_spec(DOC_WIDE, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0, 0, &d);
		RenderSpec sp_str = make_spec(DOC_WIDE, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0, RENDER_STRETCH, &d);
		CHECK(k_vex_render(&s_fit, &sp_fit) == ERR_OK, "render(DOC_WIDE aspect-fit)");
		CHECK(k_vex_render(&s_str, &sp_str) == ERR_OK, "render(DOC_WIDE stretch)");
		/* Letterboxed 120x40 in 64x64 occupies y in ~[21..42]: top row y=2 MUST stay BG, stretch MUST paint it! */
		CHECK(fb_fit[2 * W + 32] == BG, "aspect-fit preserves transparent letterbox top band");
		CHECK(fb_str[2 * W + 32] != BG, "stretch fills top band");
		CHECK(count_diff(fb_fit, fb_str, W * H) > 1000, "aspect-fit != stretch");

		printf("CRC:aspect_fit=0x%08x\n", k_crc32c_hash(fb_fit, (uint64_t)W * H * 4));
		printf("CRC:aspect_str=0x%08x\n", k_crc32c_hash(fb_str, (uint64_t)W * H * 4));
		free(fb_fit);
		free(fb_str);
	}

	/* --- (c) Multi-frame animated VEX + hotspot + duration + loop + *_to interpolation --- */
	{
		Diagnostic d;
		CHECK(k_vex_validate(DOC_ANIM, strlen(DOC_ANIM), &d) == ERR_OK, "validate(DOC_ANIM)");

		RenderSpec sp = make_spec(DOC_ANIM, scratch, SCRATCH_SZ, 48, 48, 0, 0, &d);
		DocumentInfo info;
		CHECK(k_vex_inspect(&sp, &info) == ERR_OK, "inspect(DOC_ANIM)");
		CHECK(info.canvas_w_q16 == (48LL << 16), "DOC_ANIM canvas_w == 48");
		CHECK(info.canvas_h_q16 == (48LL << 16), "DOC_ANIM canvas_h == 48");
		CHECK(info.hotspot_x_q16 == (6LL << 16), "DOC_ANIM hotspot_x == 6");
		CHECK(info.hotspot_y_q16 == (8LL << 16), "DOC_ANIM hotspot_y == 8");
		CHECK(info.frame_count == 3, "DOC_ANIM frame_count == 3");
		CHECK(info.total_duration_ms == 200, "DOC_ANIM total_duration_ms == 200 (50+80+70)");
		CHECK(info.loop_mode == LOOP_PINGPONG, "DOC_ANIM loop_mode == LOOP_PINGPONG");
		CHECK(info.flags == (DOC_FLAG_HAS_HOTSPOT | DOC_FLAG_ANIM_FRAMES | DOC_FLAG_ANIM_CONTINUOUS),
		      "DOC_ANIM flags == HAS_HOTSPOT|ANIM_FRAMES|ANIM_CONTINUOUS");

		FrameTiming ft;
		/* t=0 -> frame 0 (delay 50, next_change 50, finished 0) */
		CHECK(k_vex_frame_at(&sp, 0, &ft) == ERR_OK, "frame_at(t=0)");
		CHECK(ft.frame_index == 0 && ft.delay_ms == 50 && ft.next_change_ms == 50 && ft.finished == 0,
		      "frame_at(t=0) values");
		/* t=60 -> frame 1 (delay 80, next_change 70, finished 0) */
		CHECK(k_vex_frame_at(&sp, 60, &ft) == ERR_OK, "frame_at(t=60)");
		CHECK(ft.frame_index == 1 && ft.delay_ms == 80 && ft.next_change_ms == 70 && ft.finished == 0,
		      "frame_at(t=60) values");
		/* t=150 -> frame 2 (delay 70, next_change 50, finished 0) */
		CHECK(k_vex_frame_at(&sp, 150, &ft) == ERR_OK, "frame_at(t=150)");
		CHECK(ft.frame_index == 2 && ft.delay_ms == 70 && ft.next_change_ms == 50 && ft.finished == 0,
		      "frame_at(t=150) values");
		/* Pingpong period = 200 + 80 = 280; t=210 -> reverse bounce to frame 1 (next_change 70) */
		CHECK(k_vex_frame_at(&sp, 210, &ft) == ERR_OK, "frame_at(t=210 pingpong)");
		CHECK(ft.frame_index == 1 && ft.delay_ms == 80 && ft.next_change_ms == 70 && ft.finished == 0,
		      "frame_at(t=210 pingpong bounce) values");

		/* Loop once finished check */
		RenderSpec sp_once = make_spec(DOC_ONCE, NULL, 0, 24, 24, 0, 0, &d);
		CHECK(k_vex_frame_at(&sp_once, 150, &ft) == ERR_OK, "frame_at(DOC_ONCE t=150)");
		CHECK(ft.frame_index == 1 && ft.delay_ms == 60 && ft.next_change_ms == 0xFFFFFFFFu && ft.finished == 1,
		      "DOC_ONCE finished at t>=100");

		const uint32_t W = 48, H = 48;
		uint32_t *fb0 = (uint32_t *)malloc(W * H * 4);
		uint32_t *fb1 = (uint32_t *)malloc(W * H * 4);
		uint32_t *fb2 = (uint32_t *)malloc(W * H * 4);
		uint32_t *fb0_mid = (uint32_t *)malloc(W * H * 4);
		BlitSurface s0, s1, s2, s0m;
		init_surface(&s0, fb0, W, H, 0xFF000000u);
		init_surface(&s1, fb1, W, H, 0xFF000000u);
		init_surface(&s2, fb2, W, H, 0xFF000000u);
		init_surface(&s0m, fb0_mid, W, H, 0xFF000000u);

		CHECK(k_vex_render_at(&s0, &sp, 0, FRAME_AUTO) == ERR_OK, "render_at(t=0, AUTO)");
		CHECK(k_vex_render_at(&s1, &sp, 60, FRAME_AUTO) == ERR_OK, "render_at(t=60, AUTO)");
		CHECK(k_vex_render_at(&s2, &sp, 150, FRAME_AUTO) == ERR_OK, "render_at(t=150, AUTO)");
		/* Same frame 0 at different continuous phase (t=0 vs t=200) must differ due to *_to transforms! */
		CHECK(k_vex_render_at(&s0m, &sp, 200, 0) == ERR_OK, "render_at(t=200, frame=0)");
		CHECK(count_diff(fb0, fb1, W * H) > 20, "render_at(t=0) != render_at(t=60)");
		CHECK(count_diff(fb1, fb2, W * H) > 20, "render_at(t=60) != render_at(t=150)");
		CHECK(count_diff(fb0, fb0_mid, W * H) > 20, "continuous *_to changes frame 0 between t=0 and t=200");

		/* Explicit OOB frame_idx must fail with ERR_RANGE */
		CHECK(k_vex_render_at(&s0, &sp, 0, 3) == ERR_RANGE, "render_at(frame_idx=3) == ERR_RANGE");

		printf("CRC:anim_t0=0x%08x\n", k_crc32c_hash(fb0, (uint64_t)W * H * 4));
		printf("CRC:anim_t60=0x%08x\n", k_crc32c_hash(fb1, (uint64_t)W * H * 4));
		printf("CRC:anim_t150=0x%08x\n", k_crc32c_hash(fb2, (uint64_t)W * H * 4));
		printf("CRC:anim_f0_t200=0x%08x\n", k_crc32c_hash(fb0_mid, (uint64_t)W * H * 4));
		free(fb0);
		free(fb1);
		free(fb2);
		free(fb0_mid);
	}

	/* --- (d) Transactional rollback guarantee --- */
	{
		const uint32_t W = 64, H = 64;
		const uint32_t SENTINEL = 0xFF123456u;
		uint32_t *fb = (uint32_t *)malloc(W * H * 4);
		BlitSurface surf;
		Diagnostic d;

		init_surface(&surf, fb, W, H, SENTINEL);
		RenderSpec sp = make_spec(DOC_BAD_AFTER_VALID, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0, 0, &d);
		uint64_t err = k_vex_render(&surf, &sp);
		CHECK(err == ERR_SYNTAX, "render(DOC_BAD_AFTER_VALID) == ERR_SYNTAX");
		CHECK(d.error_code == ERR_SYNTAX && d.line == 6, "diagnostic reports ERR_SYNTAX on line 6");
		CHECK(count_neq(fb, SENTINEL, W * H) == 0, "transactional rollback: ALL pixels still 0xFF123456");

		/* Multi-frame transactional rollback: frame 0 valid, frame 1 invalid ref */
		init_surface(&surf, fb, W, H, SENTINEL);
		RenderSpec sp2 = make_spec(DOC_BAD_FRAME1, scratch, SCRATCH_SZ, (int32_t)W, (int32_t)H, 0, 0, &d);
		err = k_vex_render_at(&surf, &sp2, 0, 0);
		CHECK(err == ERR_INVALID_REF, "render_at(DOC_BAD_FRAME1, frame 0) fails with ERR_INVALID_REF from frame 1");
		CHECK(count_neq(fb, SENTINEL, W * H) == 0, "multi-frame rollback: ALL pixels still 0xFF123456");

		printf("CRC:rollback_sentinel=0x%08x\n", k_crc32c_hash(fb, (uint64_t)W * H * 4));
		free(fb);
	}

	/* --- (e) Negative security, grammar & bounds tests --- */
	{
		Diagnostic d;
		DocumentInfo info;
		FrameTiming ft;
		uint32_t fb_small[16 * 16];
		BlitSurface surf;
		init_surface(&surf, fb_small, 16, 16, 0xFF000000u);

		CHECK(k_vex_validate(NULL, 10, &d) == ERR_BAD_ARG, "validate(NULL) == ERR_BAD_ARG");
		CHECK(k_vex_validate("", 0, &d) == ERR_SYNTAX, "validate(empty) == ERR_SYNTAX");
		CHECK(k_vex_validate(DOC_BAD_HDR, strlen(DOC_BAD_HDR), &d) == ERR_UNSUPPORTED, "validate(vex 2) == ERR_UNSUPPORTED");
		CHECK(k_vex_validate(DOC_NO_CANVAS, strlen(DOC_NO_CANVAS), &d) == ERR_SYNTAX, "validate(no canvas) == ERR_SYNTAX");
		CHECK(k_vex_validate(DOC_UNBAL_PATH, strlen(DOC_UNBAL_PATH), &d) == ERR_UNBALANCED, "validate(unclosed path) == ERR_UNBALANCED");
		CHECK(k_vex_validate(DOC_UNBAL_POP, strlen(DOC_UNBAL_POP), &d) == ERR_UNBALANCED, "validate(unmatched pop) == ERR_UNBALANCED");
		CHECK(k_vex_validate(DOC_BAD_RANGE, strlen(DOC_BAD_RANGE), &d) == ERR_RANGE, "validate(opacity 1.5) == ERR_RANGE");
		CHECK(k_vex_validate(DOC_ZERO_RECT, strlen(DOC_ZERO_RECT), &d) == ERR_RANGE, "validate(zero width rect) == ERR_RANGE");
		CHECK(k_vex_validate(DOC_BAD_REF, strlen(DOC_BAD_REF), &d) == ERR_INVALID_REF, "validate(@missing) == ERR_INVALID_REF");
		CHECK(k_vex_validate(DOC_BARE_CR, strlen(DOC_BARE_CR), &d) == ERR_SYNTAX, "validate(bare CR) == ERR_SYNTAX");
		CHECK(k_vex_validate(DOC_UTF8_BOM, strlen(DOC_UTF8_BOM), &d) == ERR_SYNTAX, "validate(UTF-8 BOM) == ERR_SYNTAX");

		/* scale_to zero-crossing at midpoint (t=50 of 100 -> scale_x == 0 -> ERR_RANGE) */
		RenderSpec sp_cross = make_spec(DOC_SCALE_CROSS, scratch, SCRATCH_SZ, 16, 16, 0, 0, &d);
		CHECK(k_vex_render_at(&surf, &sp_cross, 50, FRAME_AUTO) == ERR_RANGE, "scale_to zero-crossing rejected with ERR_RANGE");

		/* Null pointers & OOB target dims & undersized scratch */
		RenderSpec sp_ok = make_spec(DOC_TINT, scratch, SCRATCH_SZ, 16, 16, 0xFFFFFFFFu, 0, &d);
		CHECK(k_vex_render(NULL, &sp_ok) == ERR_BAD_ARG, "render(NULL surf) == ERR_BAD_ARG");
		CHECK(k_vex_render(&surf, NULL) == ERR_BAD_ARG, "render(NULL spec) == ERR_BAD_ARG");
		CHECK(k_vex_inspect(&sp_ok, NULL) == ERR_BAD_ARG, "inspect(NULL info) == ERR_BAD_ARG");
		CHECK(k_vex_frame_at(&sp_ok, 0, NULL) == ERR_BAD_ARG, "frame_at(NULL timing) == ERR_BAD_ARG");

		BlitSurface null_pix = surf;
		null_pix.pixels = 0;
		CHECK(k_vex_render(&null_pix, &sp_ok) == ERR_BAD_ARG, "render(NULL pixels) == ERR_BAD_ARG");

		RenderSpec sp_null_src = sp_ok;
		sp_null_src.src_ptr = 0;
		CHECK(k_vex_render(&surf, &sp_null_src) == ERR_BAD_ARG, "render(NULL src_ptr) == ERR_BAD_ARG");

		RenderSpec sp_bad_dim = sp_ok;
		sp_bad_dim.dst_width = 0;
		CHECK(k_vex_render(&surf, &sp_bad_dim) == ERR_RANGE, "render(dst_width=0) == ERR_RANGE");
		sp_bad_dim.dst_width = 16384;
		CHECK(k_vex_render(&surf, &sp_bad_dim) == ERR_LIMIT, "render(dst_width>8192) == ERR_LIMIT");

		RenderSpec sp_oom = make_spec(DOC_TINT, NULL, 0, 16, 16, 0xFFFFFFFFu, 0, &d);
		CHECK(k_vex_render(&surf, &sp_oom) == ERR_OUT_OF_MEMORY, "render(NULL scratch) == ERR_OUT_OF_MEMORY");
		sp_oom = make_spec(DOC_TINT, scratch, 64, 16, 16, 0xFFFFFFFFu, 0, &d);
		CHECK(k_vex_render(&surf, &sp_oom) == ERR_OUT_OF_MEMORY, "render(64B scratch) == ERR_OUT_OF_MEMORY");
		sp_oom = make_spec(DOC_TINT, scratch, 2048, 16, 16, 0xFFFFFFFFu, 0, &d);
		CHECK(k_vex_render(&surf, &sp_oom) == ERR_OUT_OF_MEMORY, "render(2KB scratch) == ERR_OUT_OF_MEMORY");

		(void)info;
		(void)ft;
	}

	free(scratch);
	printf("ALL_TESTS_OK\n");
	return 0;
}
EOF

# Build & run x86-64
if [ "$X64_CAN_RUN" -ne 1 ]; then
	echo "FAIL: x86-64 execution unavailable"
	exit 1
fi
./sapphire build --target sysv_x64 --emit obj "$TMP/lib_vex.asm" -o "$TMP/lib_vex_x64.o"
$CLANG -O2 -Wall -Wextra -Werror "$TMP/harness.c" "$TMP/lib_vex_x64.o" -o "$TMP/vex_test_x64"
run_x64 "$TMP/vex_test_x64" > "$TMP/out_x64.txt"
cat "$TMP/out_x64.txt"
grep -q '^ALL_TESTS_OK$' "$TMP/out_x64.txt"

# Build & run AArch64 (QEMU or native)
if [ "$A64_CAN_RUN" -ne 1 ]; then
	echo "FAIL: AArch64 cross/native execution unavailable (required for dual-arch parity)"
	exit 1
fi
./sapphire build --target aapcs64 --emit obj "$TMP/lib_vex.asm" -o "$TMP/lib_vex_a64.o"
$A64_CC -O2 -Wall -Wextra -Werror "$TMP/harness.c" "$TMP/lib_vex_a64.o" -o "$TMP/vex_test_a64"
run_a64 "$TMP/vex_test_a64" > "$TMP/out_a64.txt"
grep -q '^ALL_TESTS_OK$' "$TMP/out_a64.txt"

if ! diff -u "$TMP/out_x64.txt" "$TMP/out_a64.txt"; then
	echo "FAIL: sysv_x64 vs aapcs64 framebuffer CRC32C mismatch!"
	exit 1
fi
echo "PASS: Exact bit-for-bit CRC32C parity between sysv_x64 and aapcs64 across ALL rendered framebuffers!"
