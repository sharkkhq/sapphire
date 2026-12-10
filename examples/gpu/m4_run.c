// examples/gpu/m4_run.c — Minimal macOS ARM64 host loader for Sapphire darwin_a64 Metal payloads
// Populates MetalProcs (matching std/gpu/apple/metal_rt.asm), loads a Sapphire-assembled
// flat PIC payload into MAP_JIT memory, and invokes it natively on Apple Silicon GPU.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <pthread.h>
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

typedef int64_t (*m4_entry_fn)(const MetalProcs *procs, uint64_t *out_results);

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <sapphire_m4_payload.bin>\n", argv[0]);
        return 2;
    }

    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror("fopen"); return 1; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0) { fprintf(stderr, "empty payload\n"); return 1; }

    uint8_t *raw = (uint8_t *)malloc((size_t)sz);
    if (!raw) { perror("malloc"); return 1; }
    if (fread(raw, 1, (size_t)sz, f) != (size_t)sz) { perror("fread"); return 1; }
    fclose(f);

    size_t map_sz = ((size_t)sz + 0x3fff) & ~(size_t)0x3fff;
    void *code = mmap(NULL, map_sz, PROT_READ | PROT_WRITE | PROT_EXEC,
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

    uint64_t results[4] = {0, 0, 0, 0};
    m4_entry_fn entry = (m4_entry_fn)code;
    int64_t rc = entry(&procs, results);

    printf("Sapphire M4 GPU payload returned: %lld\n", (long long)rc);
    printf("  xor_rgba  fb[0]           = 0x%08llx (expected 0xff000000)\n", (unsigned long long)results[0]);
    printf("  xor_rgba  fb[13*256 + 42] = 0x%08llx (expected 0xff270d2a)\n", (unsigned long long)results[1]);
    printf("  xor_rgba  fb[65535]       = 0x%08llx (expected 0xff00ffff)\n", (unsigned long long)results[2]);
    printf("  lds_atom  out[0]          = %llu (expected 16384)\n", (unsigned long long)results[3]);

    munmap(code, map_sz);
    return (rc == 0) ? 0 : 1;
}
