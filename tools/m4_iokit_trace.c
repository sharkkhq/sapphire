// tools/m4_iokit_trace.c — Read-only Asahi-style DYLD_INSERT_LIBRARIES IOKit AGX Tracer for macOS ARM64
// Safely observes IOKit IOServiceOpen / IOConnectCallMethod / IOConnectCallStructMethod / IOConnectMapMemory64
// calls made by Apple's AGXMetalG16G driver inside any ad-hoc-signed Sapphire binary (SIP stays enabled!).
//
// Build & run against our zero-C M4 Metal binary:
//   clang -shared -O2 -framework IOKit tools/m4_iokit_trace.c -o /tmp/libm4_iokit_trace.dylib
//   codesign -s - -f /tmp/libm4_iokit_trace.dylib
//   DYLD_INSERT_LIBRARIES=/tmp/libm4_iokit_trace.dylib /tmp/m4_standalone

#include <IOKit/IOKitLib.h>
#include <stdio.h>
#include <stdint.h>

#define DYLD_INTERPOSE(_repl, _orig) \
    __attribute__((used)) static const struct { const void *repl; const void *orig; } _interpose_##_orig \
    __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_repl, (const void *)(unsigned long)&_orig };

static kern_return_t wrap_IOServiceOpen(io_service_t service, task_port_t owningTask, uint32_t type, io_connect_t *connect) {
    kern_return_t kr = IOServiceOpen(service, owningTask, type, connect);
    io_name_t name = {0};
    IOObjectGetClass(service, name);
    fprintf(stderr, "[AGX-TRACE] IOServiceOpen(%s, type=0x%x/%u) -> kr=0x%x conn=0x%x\n",
            name, type, type, kr, connect ? *connect : 0);
    return kr;
}

static kern_return_t wrap_IOServiceClose(io_connect_t connect) {
    kern_return_t kr = IOServiceClose(connect);
    fprintf(stderr, "[AGX-TRACE] IOServiceClose(conn=0x%x) -> kr=0x%x\n", connect, kr);
    return kr;
}

static kern_return_t wrap_IOConnectCallMethod(
    mach_port_t conn, uint32_t sel,
    const uint64_t *in, uint32_t inCnt,
    const void *inStruct, size_t inStructCnt,
    uint64_t *out, uint32_t *outCnt,
    void *outStruct, size_t *outStructCnt)
{
    kern_return_t kr = IOConnectCallMethod(conn, sel, in, inCnt, inStruct, inStructCnt, out, outCnt, outStruct, outStructCnt);
    fprintf(stderr, "[AGX-TRACE] IOConnectCallMethod(conn=0x%x, sel=%3u, inS=%u, inB=%4zu, outS=%u, outB=%4zu) -> kr=0x%x\n",
            conn, sel, inCnt, inStructCnt, outCnt ? *outCnt : 0, outStructCnt ? *outStructCnt : 0, kr);
    return kr;
}

static kern_return_t wrap_IOConnectCallStructMethod(
    mach_port_t conn, uint32_t sel,
    const void *inStruct, size_t inStructCnt,
    void *outStruct, size_t *outStructCnt)
{
    kern_return_t kr = IOConnectCallStructMethod(conn, sel, inStruct, inStructCnt, outStruct, outStructCnt);
    fprintf(stderr, "[AGX-TRACE] IOConnectCallStructMethod(conn=0x%x, sel=%3u, inB=%4zu, outB=%4zu) -> kr=0x%x\n",
            conn, sel, inStructCnt, outStructCnt ? *outStructCnt : 0, kr);
    return kr;
}

static kern_return_t wrap_IOConnectMapMemory64(
    io_connect_t conn, uint32_t memType, task_port_t intoTask,
    mach_vm_address_t *atAddress, mach_vm_size_t *ofSize, IOOptionBits options)
{
    kern_return_t kr = IOConnectMapMemory64(conn, memType, intoTask, atAddress, ofSize, options);
    fprintf(stderr, "[AGX-TRACE] IOConnectMapMemory64(conn=0x%x, memType=%u, opts=0x%x) -> kr=0x%x addr=0x%llx size=0x%llx\n",
            conn, memType, options, kr,
            atAddress ? (unsigned long long)*atAddress : 0ULL,
            ofSize ? (unsigned long long)*ofSize : 0ULL);
    return kr;
}

DYLD_INTERPOSE(wrap_IOServiceOpen, IOServiceOpen)
DYLD_INTERPOSE(wrap_IOServiceClose, IOServiceClose)
DYLD_INTERPOSE(wrap_IOConnectCallMethod, IOConnectCallMethod)
DYLD_INTERPOSE(wrap_IOConnectCallStructMethod, IOConnectCallStructMethod)
DYLD_INTERPOSE(wrap_IOConnectMapMemory64, IOConnectMapMemory64)
