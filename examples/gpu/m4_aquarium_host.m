// examples/gpu/m4_aquarium_host.m — Native macOS host for Sapphire M4 GPU Aquarium payload
// Modes:
//   --bench                 Render all 6 Aquarium exhibits on M4 GPU, verify pixels & print FPS
//   --ppm <out.ppm> [idx]   Render exhibit [idx] (0..5) to a 640x360 PPM image
//   (default)               Open interactive native macOS Cocoa window at 60 FPS (Left/Right switches)

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <sys/mman.h>
#include <pthread.h>
#include <mach/mach_time.h>
#include <libkern/OSCacheControl.h>
#include <objc/runtime.h>
#include <objc/message.h>

extern void *MTLCreateSystemDefaultDevice(void);
extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *pool);

typedef struct {
    void *mtl_create_default_device;
    void *objc_get_class;
    void *sel_register_name;
    void *objc_msg_send;
    void *autorelease_pool_push;
    void *autorelease_pool_pop;
} MetalProcs;

typedef struct {
    float res_x, res_y, time;
    float yaw, pitch, dist;
    float cos_yaw, sin_yaw, cos_pitch, sin_pitch;
    uint32_t light_mode;
    float open_param;
    uint32_t cam_mode;
    uint32_t _pad[3];
} AqUbo;

typedef int64_t (*aq_init_fn)(void *state, const MetalProcs *procs, uint64_t w, uint64_t h);
typedef uint32_t *(*aq_render_fn)(void *state, uint64_t exhibit_idx, const AqUbo *ubo);

static const char *EXHIBITS[6] = {
    "Impact Splash Crown",
    "Translucent Moon Jellyfish",
    "Violet Void Blackhole",
    "Jade Wind Tornado Ribbons",
    "Human Iris Fibres (DDX/DDY)",
    "Quartz Points Geode"
};

static double now_sec(void) {
    static mach_timebase_info_data_t tb = {0, 0};
    if (tb.denom == 0) mach_timebase_info(&tb);
    return (double)mach_absolute_time() * (double)tb.numer / (double)tb.denom * 1e-9;
}

static void fill_ubo(AqUbo *u, uint32_t w, uint32_t h, float t, float yaw, float pitch) {
    memset(u, 0, sizeof(*u));
    u->res_x = (float)w; u->res_y = (float)h; u->time = t;
    u->yaw = yaw; u->pitch = pitch; u->dist = 2.6f;
    u->cos_yaw = cosf(yaw); u->sin_yaw = sinf(yaw);
    u->cos_pitch = cosf(pitch); u->sin_pitch = sinf(pitch);
    u->light_mode = 0; u->open_param = 0.5f; u->cam_mode = 0;
}

static void write_ppm(const char *path, const uint32_t *bgra, uint32_t w, uint32_t h) {
    FILE *f = fopen(path, "wb");
    if (!f) { perror("fopen ppm"); exit(1); }
    fprintf(f, "P6\n%u %u\n255\n", w, h);
    uint8_t *row = (uint8_t *)malloc(w * 3);
    for (uint32_t y = 0; y < h; y++) {
        const uint32_t *src = bgra + y * w;
        for (uint32_t x = 0; x < w; x++) {
            uint32_t px = src[x]; // 0xFFRRGGBB
            row[x * 3 + 0] = (uint8_t)((px >> 16) & 0xff);
            row[x * 3 + 1] = (uint8_t)((px >> 8) & 0xff);
            row[x * 3 + 2] = (uint8_t)(px & 0xff);
        }
        fwrite(row, 1, w * 3, f);
    }
    free(row);
    fclose(f);
}

int main(int argc, char **argv) {
    const char *bin_path = "build/m4_aquarium.bin";
    int bench_mode = 0;
    const char *ppm_path = NULL;
    uint64_t ppm_idx = 0;
    uint32_t W = 640, H = 360;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--bench") == 0) bench_mode = 1;
        else if (strcmp(argv[i], "--ppm") == 0 && i + 1 < argc) {
            ppm_path = argv[++i];
            if (i + 1 < argc && argv[i + 1][0] != '-') ppm_idx = strtoull(argv[++i], NULL, 10);
        } else if (strcmp(argv[i], "--bin") == 0 && i + 1 < argc) {
            bin_path = argv[++i];
        }
    }

    FILE *f = fopen(bin_path, "rb");
    if (!f) { perror(bin_path); return 1; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *raw = (uint8_t *)malloc((size_t)sz);
    if (fread(raw, 1, (size_t)sz, f) != (size_t)sz) { perror("fread"); return 1; }
    fclose(f);

    size_t map_sz = ((size_t)sz + 0x3fff) & ~(size_t)0x3fff;
    uint8_t *code = (uint8_t *)mmap(NULL, map_sz, PROT_READ | PROT_WRITE | PROT_EXEC,
                                    MAP_PRIVATE | MAP_ANONYMOUS | MAP_JIT, -1, 0);
    if (code == MAP_FAILED) { perror("mmap MAP_JIT"); return 1; }
    pthread_jit_write_protect_np(0);
    memcpy(code, raw, (size_t)sz);
    free(raw);
    pthread_jit_write_protect_np(1);
    sys_icache_invalidate(code, map_sz);

    MetalProcs procs = {
        .mtl_create_default_device = (void *)MTLCreateSystemDefaultDevice,
        .objc_get_class            = (void *)objc_getClass,
        .sel_register_name         = (void *)sel_registerName,
        .objc_msg_send             = (void *)objc_msgSend,
        .autorelease_pool_push     = (void *)objc_autoreleasePoolPush,
        .autorelease_pool_pop      = (void *)objc_autoreleasePoolPop,
    };

    uint8_t state[256] __attribute__((aligned(16)));
    memset(state, 0, sizeof(state));
    aq_init_fn aq_init = (aq_init_fn)(code + 0);
    aq_render_fn aq_render = (aq_render_fn)(code + 4);

    double t0 = now_sec();
    int64_t rc = aq_init(state, &procs, W, H);
    double t_init = (now_sec() - t0) * 1000.0;
    if (rc != 0) { fprintf(stderr, "aq_init failed: %lld\n", (long long)rc); return 1; }
    printf("Sapphire M4 Aquarium initialized (%ux%u, 6 exhibits compiled in %.1f ms)\n", W, H, t_init);

    if (bench_mode) {
        AqUbo ubo;
        for (uint64_t idx = 0; idx < 6; idx++) {
            fill_ubo(&ubo, W, H, 1.25f, 0.4f, 0.25f);
            // Warmup frame
            uint32_t *fb = aq_render(state, idx, &ubo);
            if (!fb) { fprintf(stderr, "render failed for %llu\n", (unsigned long long)idx); return 1; }
            // Timed 5 frames
            double s0 = now_sec();
            for (int r = 0; r < 5; r++) {
                ubo.time += 0.016f;
                fb = aq_render(state, idx, &ubo);
            }
            double ms = (now_sec() - s0) * 1000.0 / 5.0;
            uint32_t transitions = 0, prev = fb[0];
            for (uint32_t k = 1; k < W * H; k++) {
                if (fb[k] != prev) { transitions++; prev = fb[k]; }
            }
            printf("  [%llu] %-30s %5.2f ms/frame (%6.1f FPS) center=0x%08x transitions=%u\n",
                   (unsigned long long)idx, EXHIBITS[idx], ms, 1000.0 / ms,
                   fb[(H/2)*W + (W/2)], transitions);
            if (transitions < 1000) { fprintf(stderr, "FAIL: blank frame!\n"); return 1; }
        }
        return 0;
    }

    if (ppm_path) {
        AqUbo ubo;
        fill_ubo(&ubo, W, H, 1.5f, 0.4f, 0.25f);
        uint32_t *fb = aq_render(state, ppm_idx % 6, &ubo);
        if (!fb) { fprintf(stderr, "aq_render failed\n"); return 1; }
        write_ppm(ppm_path, fb, W, H);
        printf("Wrote %s (%ux%u, exhibit %llu: %s)\n", ppm_path, W, H,
               (unsigned long long)(ppm_idx % 6), EXHIBITS[ppm_idx % 6]);
        return 0;
    }

    // Interactive native macOS Cocoa window at 60 FPS
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSRect rect = NSMakeRect(100, 100, W, H);
        NSWindow *win = [[NSWindow alloc] initWithContentRect:rect
                                                    styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [win setReleasedWhenClosed:NO];
        [win setTitle:@"The Aquarium - Sapphire Apple M4 GPU"];
        NSView *view = [win contentView];
        [view setWantsLayer:YES];
        CALayer *layer = [view layer];
        [win makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];

        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        uint64_t cur = 0;
        float yaw = 0.4f, pitch = 0.25f;
        double start = now_sec();
        AqUbo ubo;

        while ([win isVisible]) {
            @autoreleasepool {
                NSEvent *ev;
                while ((ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                                untilDate:nil
                                                   inMode:NSDefaultRunLoopMode
                                                  dequeue:YES])) {
                    if (ev.type == NSEventTypeKeyDown) {
                        uint16_t kc = ev.keyCode;
                        if (kc == 53 || kc == 12) { [win close]; break; } // Esc / Q
                        if (kc == 124) cur = (cur + 1) % 6;               // Right
                        if (kc == 123) cur = (cur + 5) % 6;               // Left
                        [win setTitle:[NSString stringWithFormat:@"The Aquarium (M4 GPU) — %s", EXHIBITS[cur]]];
                    } else if (ev.type == NSEventTypeLeftMouseDragged) {
                        yaw += (float)ev.deltaX * 0.01f;
                        pitch += (float)ev.deltaY * 0.01f;
                    }
                    [NSApp sendEvent:ev];
                }
                if (![win isVisible]) break;

                fill_ubo(&ubo, W, H, (float)(now_sec() - start), yaw, pitch);
                uint32_t *fb = aq_render(state, cur, &ubo);
                if (fb) {
                    NSData *copy = [NSData dataWithBytes:fb length:(size_t)W * H * 4];
                    CGDataProviderRef prov = CGDataProviderCreateWithCFData((__bridge CFDataRef)copy);
                    CGImageRef img = CGImageCreate(W, H, 8, 32, W * 4, cs,
                        kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst,
                        prov, NULL, false, kCGRenderingIntentDefault);
                    [CATransaction begin];
                    [CATransaction setDisableActions:YES];
                    layer.contents = (__bridge id)img;
                    [CATransaction commit];
                    CGImageRelease(img);
                    CGDataProviderRelease(prov);
                }
            }
        }
        CGColorSpaceRelease(cs);
    }
    return 0;
}
