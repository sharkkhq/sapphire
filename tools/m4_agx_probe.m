// tools/m4_agx_probe.m — Apple M4 (t8132 / AGXAcceleratorG16G / usc_gen=3) Hardware & ISA Probe
// Compiles minimal differential Metal compute micro-kernels via MTLBinaryArchive,
// extracts real G16G B0 (cputype=0x01000013, cpusubtype=0x193) USC machine code from
// __TEXT,__compute -> inner Mach-O __TEXT,__text, verifies 8x4 SIMD-group lane mapping
// on live M4 silicon, and probes IOKit AGXAcceleratorG16G UserClient types.
//
// Build & run:
//   clang -O2 -fobjc-arc -framework Foundation -framework Metal -framework IOKit tools/m4_agx_probe.m -o /tmp/m4_agx_probe
//   /tmp/m4_agx_probe

#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

static void probe_iokit_agx(void) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault,
                           IOServiceMatching("IOAccelerator"));
    printf("=== 1. IOKit IOAccelerator / AGX Probe ===\n");
    if (!svc) { printf("  No IOAccelerator found\n"); return; }
    io_name_t cls_name;
    IOObjectGetClass(svc, cls_name);
    printf("  Matched IOClass: %s (service=0x%x)\n", cls_name, svc);
    for (uint32_t t = 0; t <= 9; t++) {
        io_connect_t conn = 0;
        kern_return_t kr = IOServiceOpen(svc, mach_task_self(), t, &conn);
        if (kr == KERN_SUCCESS && conn) {
            io_name_t uc_name;
            IOObjectGetClass(conn, uc_name);
            printf("  IOServiceOpen(type=%u): OK (conn=0x%x)\n", t, conn);
            IOServiceClose(conn);
        }
    }
    IOObjectRelease(svc);
}

static void verify_simd_lane_map(id<MTLDevice> dev) {
    printf("\n=== 2. M4 8x4 SIMD-Group Lane Order & Derivative Verification ===\n");
    NSError *err = nil;
    NSString *src = @"#include <metal_stdlib>\nusing namespace metal;\n"
        @"kernel void lane_chk(device uint *out [[buffer(0)]],\n"
        @"                     uint3 lid [[thread_position_in_threadgroup]],\n"
        @"                     uint lane [[thread_index_in_simdgroup]]) {\n"
        @"  uint linear = lid.x + 8u * lid.y;\n"
        @"  float v = float(lid.x) + 16.0f * float(lid.y);\n"
        @"  float px = simd_shuffle_xor(v, (ushort)1);\n"
        @"  float py = simd_shuffle_xor(v, (ushort)8);\n"
        @"  float dx = (lid.x & 1u) ? (v - px) : (px - v);\n"
        @"  float dy = (lid.y & 1u) ? (v - py) : (py - v);\n"
        @"  uint ok = (lane == linear && dx == 1.0f && dy == 16.0f) ? 1u : 0u;\n"
        @"  out[linear] = (lane << 16) | ok;\n"
        @"}\n";
    id<MTLLibrary> lib = [dev newLibraryWithSource:src options:nil error:&err];
    if (!lib) { printf("  ERR: %s\n", err.localizedDescription.UTF8String); return; }
    id<MTLComputePipelineState> pso = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"lane_chk"] error:&err];
    id<MTLBuffer> buf = [dev newBufferWithLength:32 * 4 options:MTLResourceStorageModeShared];
    id<MTLCommandQueue> q = [dev newCommandQueue];
    id<MTLCommandBuffer> cb = [q commandBuffer];
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:pso];
    [enc setBuffer:buf offset:0 atIndex:0];
    [enc dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(8, 4, 1)];
    [enc endEncoding]; [cb commit]; [cb waitUntilCompleted];
    uint32_t *o = (uint32_t *)buf.contents;
    int all_ok = 1;
    for (int i = 0; i < 32; i++) {
        if ((o[i] & 1u) == 0) {
            printf("  MISMATCH at linear=%d: lane=%u\n", i, o[i] >> 16);
            all_ok = 0;
        }
    }
    printf("  32/32 lanes match (lane == lid.x + 8*lid.y, ddx==1, ddy==16): %s\n",
           all_ok ? "PASS" : "FAIL");
}

static void dump_agx_kernel(id<MTLDevice> dev, const char *name, const char *sig, const char *body) {
    @autoreleasepool {
        NSError *err = nil;
        NSString *src = [NSString stringWithFormat:
            @"#include <metal_stdlib>\nusing namespace metal;\nkernel void k(%s) {\n%s\n}\n",
            sig, body];
        id<MTLLibrary> lib = [dev newLibraryWithSource:src options:nil error:&err];
        if (!lib) { printf("  [%-12s] compile err: %s\n", name, err.localizedDescription.UTF8String); return; }
        MTLComputePipelineDescriptor *desc = [MTLComputePipelineDescriptor new];
        desc.computeFunction = [lib newFunctionWithName:@"k"];
        MTLBinaryArchiveDescriptor *bdesc = [MTLBinaryArchiveDescriptor new];
        id<MTLBinaryArchive> bin = [dev newBinaryArchiveWithDescriptor:bdesc error:&err];
        [bin addComputePipelineFunctionsWithDescriptor:desc error:&err];
        NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"sapphire_agx_%s.bin", name]];
        [bin serializeToURL:[NSURL fileURLWithPath:tmp] error:&err];
        NSData *d = [NSData dataWithContentsOfFile:tmp];
        [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
        if (!d || d.length < 32) return;
        const uint8_t *p = (const uint8_t *)d.bytes;
        uint32_t nfat = __builtin_bswap32(*(const uint32_t *)(p + 4));
        for (uint32_t i = 0; i < nfat; i++) {
            uint32_t ct = __builtin_bswap32(*(const uint32_t *)(p + 8 + i * 20));
            uint32_t cs = __builtin_bswap32(*(const uint32_t *)(p + 12 + i * 20));
            uint32_t foff = __builtin_bswap32(*(const uint32_t *)(p + 16 + i * 20));
            if (ct != 0x01000013) continue;
            const uint8_t *s = p + foff;
            uint32_t ncmds = *(const uint32_t *)(s + 16);
            size_t pos = 32;
            for (uint32_t c = 0; c < ncmds; c++) {
                uint32_t cmd = *(const uint32_t *)(s + pos);
                uint32_t cmdsz = *(const uint32_t *)(s + pos + 4);
                if (cmd == 0x19) {
                    uint32_t nsects = *(const uint32_t *)(s + pos + 64);
                    size_t sp = pos + 72;
                    for (uint32_t j = 0; j < nsects; j++) {
                        if (strncmp((const char *)(s + sp), "__compute", 9) == 0) {
                            uint32_t coff = *(const uint32_t *)(s + sp + 48);
                            const uint8_t *inner = s + coff;
                            uint32_t incmds = *(const uint32_t *)(inner + 16);
                            size_t ip = 32;
                            for (uint32_t ic = 0; ic < incmds; ic++) {
                                uint32_t icmd = *(const uint32_t *)(inner + ip);
                                uint32_t icmdsz = *(const uint32_t *)(inner + ip + 4);
                                if (icmd == 0x19) {
                                    uint32_t nsub = *(const uint32_t *)(inner + ip + 64);
                                    size_t isp = ip + 72;
                                    for (uint32_t k = 0; k < nsub; k++) {
                                        if (strncmp((const char *)(inner + isp), "__text", 6) == 0) {
                                            uint64_t tsz = *(const uint64_t *)(inner + isp + 40);
                                            uint32_t toff = *(const uint32_t *)(inner + isp + 48);
                                            const uint8_t *code = inner + toff;
                                            printf("  %-12s [sub=0x%x %3lluB]: ", name, cs, (unsigned long long)tsz);
                                            for (uint64_t b = 0x40; b < tsz; b++) printf("%02x ", code[b]);
                                            printf("\n");
                                        }
                                        isp += 80;
                                    }
                                }
                                ip += icmdsz;
                            }
                        }
                        sp += 80;
                    }
                }
                pos += cmdsz;
            }
        }
    }
}

int main(void) {
    @autoreleasepool {
        probe_iokit_agx();
        id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
        if (!dev) { fprintf(stderr, "No Metal device\n"); return 1; }
        verify_simd_lane_map(dev);

        printf("\n=== 3. Differential Apple M4 G16G B0 (usc_gen=3) USC Machine Code ===\n");
        const char *sig_ab = "device uint *out [[buffer(0)]], device const uint *in [[buffer(1)]], uint i [[thread_position_in_grid]]";
        dump_agx_kernel(dev, "empty",    "device uint *out [[buffer(0)]]", "");
        dump_agx_kernel(dev, "copy",     sig_ab, "out[i] = in[i];");
        dump_agx_kernel(dev, "iadd",     sig_ab, "out[i] = in[i] + in[i + 1];");
        dump_agx_kernel(dev, "imad",     sig_ab, "out[i] = in[i] * in[i + 1] + in[i + 2];");
        dump_agx_kernel(dev, "and_u32",  sig_ab, "out[i] = in[i] & in[i + 1];");
        dump_agx_kernel(dev, "or_u32",   sig_ab, "out[i] = in[i] | in[i + 1];");
        dump_agx_kernel(dev, "xor_u32",  sig_ab, "out[i] = in[i] ^ in[i + 1];");
        dump_agx_kernel(dev, "fadd_f32", sig_ab, "out[i] = as_type<uint>(as_type<float>(in[i]) + as_type<float>(in[i + 1]));");
        dump_agx_kernel(dev, "fmul_f32", sig_ab, "out[i] = as_type<uint>(as_type<float>(in[i]) * as_type<float>(in[i + 1]));");
        dump_agx_kernel(dev, "ffma_f32", sig_ab, "out[i] = as_type<uint>(fma(as_type<float>(in[i]), as_type<float>(in[i + 1]), as_type<float>(in[i + 2])));");
        dump_agx_kernel(dev, "bar_none", "device uint *out [[buffer(0)]], uint i [[thread_position_in_grid]]",
                        "threadgroup_barrier(mem_flags::mem_none); out[i] = i;");
        dump_agx_kernel(dev, "bar_tg",   "device uint *out [[buffer(0)]], uint i [[thread_position_in_grid]]",
                        "threadgroup_barrier(mem_flags::mem_threadgroup); out[i] = i;");
        dump_agx_kernel(dev, "sr_lid",   "device uint *out [[buffer(0)]], uint lid [[thread_position_in_threadgroup]]",
                        "out[0] = lid;");
        dump_agx_kernel(dev, "sr_simd",  "device uint *out [[buffer(0)]], uint s [[thread_index_in_simdgroup]]",
                        "out[0] = s;");
    }
    return 0;
}
