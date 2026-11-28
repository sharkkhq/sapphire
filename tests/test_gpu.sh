#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SELFHOST="${SELFHOST:-./kyogre}"
KYOGRE="${KYOGRE:-./bootstrap/kyogre}"

echo "==> 1. Zero-byte import guarantee & Layer 0/1 boundaries (selfhost + C17)"
cat > "$TMP/zero_gpu.asm" << 'EOF'
import "std/abi/drm.asm" as drm
import "std/abi/dxg.asm" as dxg
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/a7xx_cs_regs.asm" as csreg
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as ir3
import "std/gpu/adreno/compute.asm" as adcs
import "std/gpu/dxg/rt.asm" as dxgrt
import "std/gpu/dxg/win32.asm" as dxgw
EOF
for arch in aarch64 x86; do
    "$SELFHOST" as --arch "$arch" -I . "$TMP/zero_gpu.asm" -o "$TMP/z_sh_${arch}.bin"
    "$KYOGRE"   as --arch "$arch" -I . "$TMP/zero_gpu.asm" -o "$TMP/z_c_${arch}.bin"
    cmp "$TMP/z_sh_${arch}.bin" "$TMP/z_c_${arch}.bin"
    test "$(wc -c < "$TMP/z_sh_${arch}.bin")" -eq 0
done
if grep -rnE '^\s*(import|include)\b' std/abi/drm.asm std/abi/dxg.asm std/gpu/adreno/pm4_regs.asm std/gpu/adreno/a7xx_cs_regs.asm; then
    echo "FAIL: Layer 0 GPU module must not import or include other files"; exit 1
fi
if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/gpu/adreno/pm4.asm std/gpu/shader_ir.asm std/gpu/adreno/ir3.asm std/gpu/adreno/compute.asm; then
    echo "FAIL: Layer 1 GPU module must be freestanding (no OS/syscall references)"; exit 1
fi
echo "    OK: 0 bytes on import + Layer 0/1 freestanding boundaries verified (aarch64 + x86)"

echo "==> 2. Bit-31 _IOWR ioctl constant encoding parity (selfhost vs C17, aarch64 + x86)"
cat > "$TMP/ioctl_imm.asm" << 'EOF'
import "std/abi/drm.asm" as drm
import "std/abi/dxg.asm" as dxg

if_arch aarch64
    movi w1, dxg.LX_DXENUMADAPTERS3
    movi w2, dxg.LX_DXSUBMITCOMMAND
    movi w3, drm.DRM_IOCTL_MSM_GEM_SUBMIT
    movi w4, drm.DRM_IOCTL_AMDGPU_CS
    movi w5, drm.DRM_IOCTL_XE_VM_BIND
elseif_arch x86_64
    bits 64
    mov esi, dxg.LX_DXENUMADAPTERS3
    mov edx, dxg.LX_DXSUBMITCOMMAND
    mov ecx, drm.DRM_IOCTL_MSM_GEM_SUBMIT
    mov r8d, drm.DRM_IOCTL_AMDGPU_CS
    mov r9d, drm.DRM_IOCTL_XE_VM_BIND
end
EOF
for arch in aarch64 x86; do
    "$SELFHOST" as --arch "$arch" -I . "$TMP/ioctl_imm.asm" -o "$TMP/ioc_sh_${arch}.bin"
    "$KYOGRE"   as --arch "$arch" -I . "$TMP/ioctl_imm.asm" -o "$TMP/ioc_c_${arch}.bin"
    cmp "$TMP/ioc_sh_${arch}.bin" "$TMP/ioc_c_${arch}.bin"
done
echo "    OK: 0xC0... _IOWR immediate encodings match byte-for-byte"

echo "==> 3. Go gpu-specgen unit tests"
go -C tools/gpu-specgen test ./...
echo "    OK: tools/gpu-specgen tests passed"

echo "==> 4. C kernel-header sizeof/offsetof/ioctl oracle (DRM + WSL2 d3dkmthk.h)"
cat > "$TMP/abi_oracle.c" << 'EOF'
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <linux/types.h>
#include <sys/ioctl.h>
#include <drm/drm.h>
#include <drm/msm_drm.h>
#include <drm/amdgpu_drm.h>
#include <drm/xe_drm.h>
#ifdef HAVE_D3DKMTHK
#ifndef __packed
#define __packed __attribute__((packed))
#endif
#include <misc/d3dkmthk.h>
#endif

int main(void) {
    /* Core DRM */
    assert(sizeof(struct drm_version) == 64);
    assert(offsetof(struct drm_version, name_len) == 16);
    assert(offsetof(struct drm_version, desc) == 56);
    assert(DRM_IOCTL_VERSION == 0xc0406400UL);
    assert(DRM_IOCTL_SYNCOBJ_WAIT == 0xc02864c3UL);

    /* MSM (Adreno) */
    assert(sizeof(struct drm_msm_gem_submit) == 72);
    assert(offsetof(struct drm_msm_gem_submit, bos) == 16);
    assert(offsetof(struct drm_msm_gem_submit, syncobj_stride) == 64);
    assert(DRM_IOCTL_MSM_GEM_SUBMIT == 0xc0486446UL);

    /* AMDGPU & Intel Xe */
    assert(sizeof(struct drm_amdgpu_gem_va) == 64);
    assert(DRM_IOCTL_AMDGPU_CS == 0xc0186444UL);
    assert(DRM_IOCTL_XE_VM_BIND == 0x40886445UL);

#ifdef HAVE_D3DKMTHK
    /* WSL2 /dev/dxg (d3dkmthk.h) */
    assert(sizeof(struct d3dkmt_adapterinfo) == 20);
    assert(sizeof(struct d3dkmt_enumadapters3) == 24);
    assert(sizeof(struct d3dkmt_queryclockcalibration) == 40);
    assert(offsetof(struct d3dkmt_queryclockcalibration, clock_data.gpu_frequency) == 12);
    assert(offsetof(struct d3dkmt_queryclockcalibration, clock_data.flags) == 36);
    assert(sizeof(struct d3dkmt_isfeatureenabled) == 12);
    assert(sizeof(struct d3dkmt_querystatistics) == 808);
    assert(sizeof(struct d3dddi_allocationinfo2) == 96);
    assert(offsetof(struct d3dddi_allocationinfo2, gpu_virtual_address) == 40);
    assert(sizeof(struct d3dkmt_createallocation) == 72);
    assert(sizeof(struct d3dddi_mapgpuvirtualaddress) == 104);
    assert(offsetof(struct d3dddi_mapgpuvirtualaddress, virtual_address) == 88);
    assert(sizeof(struct d3dkmt_createsynchronizationobject2) == 96);
    assert(offsetof(struct d3dkmt_createsynchronizationobject2, sync_object) == 88);
    assert(sizeof(struct d3dkmt_submitcommand) == 384);
    assert(offsetof(struct d3dkmt_submitcommand, broadcast_context) == 28);
    assert(offsetof(struct d3dkmt_submitcommand, priv_drv_data) == 288);
    assert(offsetof(struct d3dkmt_submitcommand, history_buffer_array) == 376);
    assert(sizeof(struct d3dkmt_evict) == 32);
    assert(offsetof(struct d3dkmt_evict, allocations) == 8);
    assert(offsetof(struct d3dkmt_evict, num_bytes_to_trim) == 24);
    assert(sizeof(struct d3dkmt_freegpuvirtualaddress) == 24);
    assert(offsetof(struct d3dkmt_freegpuvirtualaddress, base_address) == 8);
    assert(offsetof(struct d3dkmt_freegpuvirtualaddress, size) == 16);
    assert(LX_DXENUMADAPTERS3 == 0xc018473eUL);
    assert(LX_DXQUERYCLOCKCALIBRATION == 0xc028473dUL);
    assert(LX_DXSUBMITCOMMAND == 0xc180470fUL);
    assert(LX_DXMAPGPUVIRTUALADDRESS == 0xc068470cUL);
    assert(LX_DXCREATESYNCHRONIZATIONOBJECT == 0xc0604710UL);
    assert(LX_DXEVICT == 0xc020471eUL);
    assert(LX_DXFREEGPUVIRTUALADDRESS == 0xc0184720UL);
    printf("ABI_ORACLE_OK (DRM + d3dkmthk.h)\n");
#else
    printf("ABI_ORACLE_OK (DRM)\n");
#endif
    return 0;
}
EOF
HDR_DIR="/usr/src/linux-headers-$(uname -r)/include"
if [ -f "$HDR_DIR/misc/d3dkmthk.h" ]; then
    gcc -O2 -DHAVE_D3DKMTHK -I"$HDR_DIR" "$TMP/abi_oracle.c" -o "$TMP/abi_oracle"
else
    gcc -O2 "$TMP/abi_oracle.c" -o "$TMP/abi_oracle"
fi
"$TMP/abi_oracle"

echo "==> 5. Adreno PM4 emitter: 100% contract proof & selfhost/C17 parity"
cat > "$TMP/pm4_adv.asm" << 'EOF'
import "std/gpu/adreno/pm4.asm" as pm4
org 0x400000
emit pm4.text
EOF

"$SELFHOST" advise --arch aarch64 -I . --contracts "$TMP/pm4_adv.asm" > "$TMP/adv_sh.txt"
"$KYOGRE"   advise --arch aarch64 -I . --contracts "$TMP/pm4_adv.asm" > "$TMP/adv_c.txt"
cmp "$TMP/adv_sh.txt" "$TMP/adv_c.txt"
proven_cnt=$(grep -c '^\[PROVEN  \]' "$TMP/adv_sh.txt")
if [ "$proven_cnt" -ne 24 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/adv_sh.txt"; then
    echo "FAIL: expected 24/24 PROVEN contracts (got $proven_cnt)"
    cat "$TMP/adv_sh.txt"
    exit 1
fi
adv_find=$("$SELFHOST" advise --arch aarch64 -I . "$TMP/pm4_adv.asm")
if [ -n "$adv_find" ]; then
    echo "FAIL: unexpected advisor findings:"
    echo "$adv_find"
    exit 1
fi
echo "    OK: 24/24 Adreno PM4 contracts PROVEN, 0 findings (selfhost == C17)"

if [ "$(uname -m)" = "aarch64" ]; then
    echo "==> 6. Native AArch64 Adreno PM4 oracle test (Mesa freedreno_pm4.h decoder)"
    cat > "$TMP/pm4_mod.asm" << 'EOF'
import "std/gpu/adreno/pm4.asm" as pm4
export k_pm4_init
export k_pm4_len_bytes
export k_pm4_odd_parity
export k_pm4_pkt4_hdr
export k_pm4_pkt7_hdr
export k_pm4_emit_pkt4_reg1
export k_pm4_emit_nop
export k_pm4_emit_wait_mem_writes
export k_pm4_emit_wait_for_idle
export k_pm4_emit_wait_for_me
export k_pm4_emit_mem_write32
export k_pm4_emit_mem_write64
export k_pm4_emit_indirect_buffer
export k_pm4_emit_event_write7_ts32
export k_pm4_emit_reg_to_mem

region text, align=16
k_pm4_init:                  b pm4.pm4_init
k_pm4_len_bytes:             b pm4.pm4_len_bytes
k_pm4_odd_parity:            b pm4.pm4_odd_parity
k_pm4_pkt4_hdr:              b pm4.pm4_pkt4_hdr
k_pm4_pkt7_hdr:              b pm4.pm4_pkt7_hdr
k_pm4_emit_pkt4_reg1:        b pm4.pm4_emit_pkt4_reg1
k_pm4_emit_nop:              b pm4.pm4_emit_nop
k_pm4_emit_wait_mem_writes:  b pm4.pm4_emit_wait_mem_writes
k_pm4_emit_wait_for_idle:    b pm4.pm4_emit_wait_for_idle
k_pm4_emit_wait_for_me:      b pm4.pm4_emit_wait_for_me
k_pm4_emit_mem_write32:      b pm4.pm4_emit_mem_write32
k_pm4_emit_mem_write64:      b pm4.pm4_emit_mem_write64
k_pm4_emit_indirect_buffer:  b pm4.pm4_emit_indirect_buffer
k_pm4_emit_event_write7_ts32: b pm4.pm4_emit_event_write7_ts32
k_pm4_emit_reg_to_mem:       b pm4.pm4_emit_reg_to_mem
emit pm4.text
end
EOF
    "$SELFHOST" as --arch aarch64 -I . --format elf64-obj "$TMP/pm4_mod.asm" -o "$TMP/pm4_sh.o"
    "$KYOGRE"   as --arch aarch64 -I . --format elf64-obj "$TMP/pm4_mod.asm" -o "$TMP/pm4_c.o"
    cmp "$TMP/pm4_sh.o" "$TMP/pm4_c.o"

    cat > "$TMP/pm4_oracle.c" << 'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    uint32_t *base;
    uint64_t dwords;
    uint64_t cap;
} Pm4Stream;

extern Pm4Stream *k_pm4_init(Pm4Stream *s, uint32_t *buf, uint64_t cap);
extern uint64_t   k_pm4_len_bytes(Pm4Stream *s);
extern uint32_t   k_pm4_odd_parity(uint32_t v);
extern uint32_t   k_pm4_pkt4_hdr(uint32_t reg, uint32_t cnt);
extern uint32_t   k_pm4_pkt7_hdr(uint32_t op, uint32_t cnt);
extern uint64_t   k_pm4_emit_pkt4_reg1(Pm4Stream *s, uint32_t reg, uint32_t val);
extern uint64_t   k_pm4_emit_nop(Pm4Stream *s, uint32_t n);
extern uint64_t   k_pm4_emit_wait_mem_writes(Pm4Stream *s);
extern uint64_t   k_pm4_emit_wait_for_idle(Pm4Stream *s);
extern uint64_t   k_pm4_emit_wait_for_me(Pm4Stream *s);
extern uint64_t   k_pm4_emit_mem_write32(Pm4Stream *s, uint64_t va, uint32_t val);
extern uint64_t   k_pm4_emit_mem_write64(Pm4Stream *s, uint64_t va, uint64_t val);
extern uint64_t   k_pm4_emit_indirect_buffer(Pm4Stream *s, uint64_t va, uint32_t dwords);
extern uint64_t   k_pm4_emit_event_write7_ts32(Pm4Stream *s, uint32_t ev, uint64_t va, uint32_t val);
extern uint64_t   k_pm4_emit_reg_to_mem(Pm4Stream *s, uint32_t reg, uint32_t cnt, uint64_t va);

/* Exact Mesa src/freedreno/common/freedreno_pm4.h reference checks */
static unsigned ref_odd_parity(unsigned val) {
    return (0x9669u >> (0xfu & (val ^ (val >> 4) ^ (val >> 8) ^ (val >> 12) ^
                                (val >> 16) ^ (val >> 20) ^ (val >> 24) ^ (val >> 28)))) & 1u;
}
static int ref_pkt_is_type4(uint32_t pkt) {
    uint32_t off = (pkt >> 8) & 0x3ffffu;
    uint32_t sz  = pkt & 0x7fu;
    return ((pkt & 0xf0000000u) == 0x40000000u) &&
           (((pkt >> 27) & 1u) == ref_odd_parity(off)) &&
           (((pkt >> 7) & 1u) == ref_odd_parity(sz));
}
static int ref_pkt_is_type7(uint32_t pkt) {
    uint32_t op = (pkt >> 16) & 0x7fu;
    uint32_t sz = pkt & 0x3fffu;
    return ((pkt & 0xf0000000u) == 0x70000000u) &&
           ((pkt & 0x0f000000u) == 0u) &&
           (((pkt >> 23) & 1u) == ref_odd_parity(op)) &&
           (((pkt >> 15) & 1u) == ref_odd_parity(sz));
}

int main(void) {
    for (uint32_t v = 0; v < 4096; v++) {
        assert(k_pm4_odd_parity(v) == ref_odd_parity(v));
    }
    const uint32_t hi_vals[] = {0x3ffffu, 0x10000u, 0x80000000u, 0xdeadbeefu, 0xffffffffu};
    for (size_t i = 0; i < sizeof(hi_vals)/sizeof(hi_vals[0]); i++) {
        assert(k_pm4_odd_parity(hi_vals[i]) == ref_odd_parity(hi_vals[i]));
    }
    assert(k_pm4_odd_parity(0) == 1);
    assert(k_pm4_odd_parity(0x3d) == 0); /* 0b111101 -> 5 ones -> odd parity 0 */
    assert(ref_pkt_is_type4(k_pm4_pkt4_hdr(0x3ffffu, 0x7fu)));
    assert(ref_pkt_is_type7(k_pm4_pkt7_hdr(0x7fu, 0x3fffu)));

    uint32_t buf[64];
    memset(buf, 0xaa, sizeof(buf));
    Pm4Stream s;
    assert(k_pm4_init(&s, buf, 64) == &s);

    assert(k_pm4_emit_nop(&s, 0) == 1);
    assert(k_pm4_emit_nop(&s, 2) == 1);
    assert(k_pm4_emit_pkt4_reg1(&s, 0x8801, 0x12345678u) == 1);
    assert(k_pm4_emit_mem_write32(&s, 0x00000012cafe0000ULL, 0xcafebabeu) == 1);
    assert(k_pm4_emit_mem_write64(&s, 0x00000012cafe0008ULL, 0x1122334455667788ULL) == 1);
    assert(k_pm4_emit_wait_mem_writes(&s) == 1);
    assert(k_pm4_emit_wait_for_idle(&s) == 1);
    assert(k_pm4_emit_wait_for_me(&s) == 1);
    assert(k_pm4_emit_indirect_buffer(&s, 0x0000000200010000ULL, 16) == 1);
    assert(k_pm4_emit_event_write7_ts32(&s, 0x04, 0x00000012cafe0010ULL, 0x42) == 1);
    assert(k_pm4_emit_reg_to_mem(&s, 0x0e00, 2, 0x00000012cafe0020ULL) == 1);

    /* Walk and validate every packet in the stream */
    uint64_t idx = 0;
    /* 0. CP_NOP (cnt=0) */
    assert(ref_pkt_is_type7(buf[idx]) && buf[idx] == 0x70108000u);
    idx += 1;
    /* 1. CP_NOP (cnt=2) */
    assert(ref_pkt_is_type7(buf[idx]));
    assert(((buf[idx] >> 16) & 0x7f) == 0x10 && (buf[idx] & 0x3fff) == 2);
    assert(buf[idx + 1] == 0 && buf[idx + 2] == 0);
    idx += 3;

    /* 2. PKT4 reg 0x8801 */
    assert(ref_pkt_is_type4(buf[idx]));
    assert(((buf[idx] >> 8) & 0x3ffff) == 0x8801 && (buf[idx] & 0x7f) == 1);
    assert(buf[idx + 1] == 0x12345678u);
    idx += 2;

    /* 3. CP_MEM_WRITE 32-bit */
    assert(ref_pkt_is_type7(buf[idx]));
    assert(((buf[idx] >> 16) & 0x7f) == 0x3d && (buf[idx] & 0x3fff) == 3);
    assert(buf[idx + 1] == 0xcafe0000u && buf[idx + 2] == 0x12u && buf[idx + 3] == 0xcafebabeu);
    idx += 4;

    /* 4. CP_MEM_WRITE 64-bit */
    assert(ref_pkt_is_type7(buf[idx]));
    assert(((buf[idx] >> 16) & 0x7f) == 0x3d && (buf[idx] & 0x3fff) == 4);
    assert(buf[idx + 1] == 0xcafe0008u && buf[idx + 2] == 0x12u);
    assert(buf[idx + 3] == 0x55667788u && buf[idx + 4] == 0x11223344u);
    idx += 5;

    /* 5-7. WAIT_MEM_WRITES (0x12), WAIT_FOR_IDLE (0x26), WAIT_FOR_ME (0x13) */
    assert(ref_pkt_is_type7(buf[idx]) && ((buf[idx] >> 16) & 0x7f) == 0x12 && (buf[idx] & 0x3fff) == 0);
    assert(buf[idx] == 0x70928000u);
    idx += 1;
    assert(ref_pkt_is_type7(buf[idx]) && ((buf[idx] >> 16) & 0x7f) == 0x26 && (buf[idx] & 0x3fff) == 0);
    assert(buf[idx] == 0x70268000u);
    idx += 1;
    assert(ref_pkt_is_type7(buf[idx]) && ((buf[idx] >> 16) & 0x7f) == 0x13 && (buf[idx] & 0x3fff) == 0);
    assert(buf[idx] == 0x70138000u);
    idx += 1;

    /* 8. CP_INDIRECT_BUFFER (0x3f) */
    assert(ref_pkt_is_type7(buf[idx]) && ((buf[idx] >> 16) & 0x7f) == 0x3f && (buf[idx] & 0x3fff) == 3);
    assert(buf[idx + 1] == 0x00010000u && buf[idx + 2] == 0x2u && buf[idx + 3] == 16u);
    idx += 4;

    /* 9. CP_EVENT_WRITE7 (0x46) CACHE_FLUSH_TS (0x04) + WRITE_ENABLED (bit 27) */
    assert(ref_pkt_is_type7(buf[idx]) && ((buf[idx] >> 16) & 0x7f) == 0x46 && (buf[idx] & 0x3fff) == 4);
    assert(buf[idx + 1] == (0x04u | (1u << 27)));
    assert(buf[idx + 2] == 0xcafe0010u && buf[idx + 3] == 0x12u && buf[idx + 4] == 0x42u);
    idx += 5;

    /* 10. CP_REG_TO_MEM (0x3e) */
    assert(ref_pkt_is_type7(buf[idx]) && ((buf[idx] >> 16) & 0x7f) == 0x3e && (buf[idx] & 0x3fff) == 3);
    assert(buf[idx + 1] == (0x0e00u | (2u << 18)));
    assert(buf[idx + 2] == 0xcafe0020u && buf[idx + 3] == 0x12u);
    idx += 4;

    assert(s.dwords == idx);
    assert(k_pm4_len_bytes(&s) == idx * 4);

    /* Atomic overflow check: cap=2 rejects 4-dword CP_MEM_WRITE with s.dwords untouched */
    uint32_t tiny[2] = {0x55555555u, 0x66666666u};
    k_pm4_init(&s, tiny, 2);
    assert(k_pm4_emit_mem_write32(&s, 0x1000, 1) == 0);
    assert(s.dwords == 0 && tiny[0] == 0x55555555u && tiny[1] == 0x66666666u);

    /* Range rejection checks: oversized NOP and zero/oversized IB */
    k_pm4_init(&s, buf, 64);
    assert(k_pm4_emit_nop(&s, 0x4000u) == 0 && s.dwords == 0);
    assert(k_pm4_emit_indirect_buffer(&s, 0x1000, 0) == 0 && s.dwords == 0);
    assert(k_pm4_emit_indirect_buffer(&s, 0x1000, 0x100000u) == 0 && s.dwords == 0);

    printf("PM4_ORACLE_OK (%llu dwords / %llu bytes verified)\n",
           (unsigned long long)idx, (unsigned long long)(idx * 4));
    return 0;
}
EOF
    gcc -O2 "$TMP/pm4_oracle.c" "$TMP/pm4_sh.o" -o "$TMP/pm4_oracle"
    "$TMP/pm4_oracle"

    echo "==> 6b. Portable ShaderIr + Adreno A7xx ir3 lowering oracle (contracts + ISA decoder)"
    cat > "$TMP/ir3_adv.asm" << 'EOF'
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as ir3
org 0x400000
emit shir.text
emit ir3.text
EOF
    "$SELFHOST" advise --arch aarch64 -I . --contracts "$TMP/ir3_adv.asm" > "$TMP/ir3_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts "$TMP/ir3_adv.asm" > "$TMP/ir3_adv_c.txt"
    cmp "$TMP/ir3_adv_sh.txt" "$TMP/ir3_adv_c.txt"
    ir3_proven=$(grep -c '^\[PROVEN  \]' "$TMP/ir3_adv_sh.txt")
    if [ "$ir3_proven" -ne 36 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/ir3_adv_sh.txt"; then
        echo "FAIL: expected 36/36 PROVEN contracts for shader_ir + ir3 (got $ir3_proven)"
        cat "$TMP/ir3_adv_sh.txt"
        exit 1
    fi
    test -z "$("$SELFHOST" advise --arch aarch64 -I . "$TMP/ir3_adv.asm")"

    cat > "$TMP/ir3_mod.asm" << 'EOF'
import "std/gpu/shader_ir.asm" as shir
import "std/gpu/adreno/ir3.asm" as ir3
export k_shir_init
export k_shir_mov_imm
export k_shir_mov_reg
export k_shir_mov_uniform
export k_shir_mov_sys
export k_shir_binop
export k_shir_immop
export k_shir_store_u32
export k_shir_load_u32
export k_shir_end
export k_ir3_lower
region text, align=16
k_shir_init:        b shir.shir_init
k_shir_mov_imm:     b shir.shir_mov_imm
k_shir_mov_reg:     b shir.shir_mov_reg
k_shir_mov_uniform: b shir.shir_mov_uniform
k_shir_mov_sys:     b shir.shir_mov_sys
k_shir_binop:       b shir.shir_binop
k_shir_immop:       b shir.shir_immop
k_shir_store_u32:   b shir.shir_store_u32
k_shir_load_u32:    b shir.shir_load_u32
k_shir_end:         b shir.shir_end
k_ir3_lower:        b ir3.ir3_lower_shader_ir
emit shir.text
emit ir3.text
end
EOF
    "$SELFHOST" as --arch aarch64 -I . --format elf64-obj "$TMP/ir3_mod.asm" -o "$TMP/ir3_sh.o"
    "$KYOGRE"   as --arch aarch64 -I . --format elf64-obj "$TMP/ir3_mod.asm" -o "$TMP/ir3_c.o"
    cmp "$TMP/ir3_sh.o" "$TMP/ir3_c.o"

    cat > "$TMP/ir3_oracle.c" << 'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { uint8_t op, dst, src0, src1; uint32_t imm32; } ShaderIrOp;
typedef struct {
    ShaderIrOp *ops; uint64_t count; uint64_t cap;
    uint32_t local_x, local_y, local_z, num_bufs;
} ShaderIr;
typedef struct {
    uint64_t code_bytes;
    uint32_t instr_units, full_regs, const_vec4s, buf_cbase, user_cbase, flags;
} ShaderArtifact;

extern uint64_t k_shir_init(ShaderIr*, ShaderIrOp*, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_mov_imm(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_mov_reg(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_mov_uniform(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_mov_sys(ShaderIr*, uint32_t, uint32_t);
extern uint64_t k_shir_binop(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_immop(ShaderIr*, uint32_t, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_store_u32(ShaderIr*, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_load_u32(ShaderIr*, uint32_t, uint32_t, uint32_t);
extern uint64_t k_shir_end(ShaderIr*);
extern uint64_t k_ir3_lower(ShaderIr*, uint64_t*, uint64_t, ShaderArtifact*);

int main(void) {
    ShaderIrOp ops[32];
    ShaderIr ir;
    assert(k_shir_init(&ir, ops, 32, 8, 8, 1, 1) == 1);
    /* Bounds rejection checks */
    assert(k_shir_mov_imm(&ir, 32, 0) == 0);
    assert(k_shir_mov_reg(&ir, 32, 0) == 0);
    assert(k_shir_mov_reg(&ir, 0, 32) == 0);
    assert(k_shir_store_u32(&ir, 1, 0, 0) == 0); /* num_bufs=1 -> buf 1 rejected */
    assert(ir.count == 0);

    /* Emit portable compute ops: GLOBAL_ID_X, LOAD_U32, MUL_U32, OR_U32_IMM(0xff000000), ADD_U32_IMM(-5), MOV_REG, STORE_U32, END */
    assert(k_shir_mov_sys(&ir, 0, 6) == 1);                 /* v0 = GLOBAL_ID_X */
    assert(k_shir_mov_uniform(&ir, 1, 0) == 1);             /* v1 = uniform[0] (c2) */
    assert(k_shir_immop(&ir, 10, 5, 0, 2) == 1);            /* v5 = v0 << 2 */
    assert(k_shir_load_u32(&ir, 6, 0, 5) == 1);             /* v6 = buf0[v5] (ldg.u32 + (sy)nop) */
    assert(k_shir_binop(&ir, 6, 2, 6, 1) == 1);             /* v2 = MUL_U32(v6, v1) (3x mull.u) */
    assert(k_shir_immop(&ir, 14, 3, 2, 0xff000000u) == 1);  /* v3 = v2 | 0xff000000 (must materialize!) */
    assert(k_shir_immop(&ir, 12, 4, 3, (uint32_t)-5) == 1); /* v4 = v3 + (-5) (signed imm11!) */
    assert(k_shir_mov_reg(&ir, 7, 4) == 1);                 /* v7 = v4 (cat1 mov.u32u32) */
    assert(k_shir_store_u32(&ir, 0, 5, 7) == 1);            /* buf0[v5] = v7 (stg.u32 + (ss)nop) */
    assert(k_shir_end(&ir) == 1);

    uint64_t code[192];
    ShaderArtifact art;
    memset(&art, 0, sizeof(art));
    assert(k_ir3_lower(&ir, code, 192, &art) == 1);
    assert(art.code_bytes > 0 && (art.code_bytes % 128) == 0);
    assert(art.instr_units == art.code_bytes / 128);
    assert(art.full_regs == 6);
    assert(art.const_vec4s == 4);
    assert(art.buf_cbase == 0 && art.user_cbase == 2);

    /* Decode emitted ir3 words and verify key instruction invariants */
    int saw_mov_alpha = 0, saw_mull = 0, saw_cmps_lt = 0, saw_stg = 0, saw_ldg = 0, saw_end = 0, saw_neg5 = 0;
    int saw_ss_after_stg = 0, saw_sy_after_ldg = 0;
    uint64_t n = art.code_bytes / 8;
    for (uint64_t i = 0; i < n; i++) {
        uint64_t ins = code[i];
        uint32_t cat = (uint32_t)(ins >> 61);
        if (cat == 0 && ((ins >> 55) & 0xf) == 6) saw_end++;
        if (cat == 1 && ((ins >> 53) & 3) == 2 && (uint32_t)ins == 0xff000000u) saw_mov_alpha++;
        if (cat == 2 && ((ins >> 53) & 0x3f) == 50) saw_mull++;
        if (cat == 2 && ((ins >> 53) & 0x3f) == 20 && ((ins >> 48) & 7) == 0) saw_cmps_lt++;
        if (cat == 2 && ((ins >> 53) & 0x3f) == 16 && (((ins >> 16) & 0x3fff) == (0x2000u | ((uint32_t)-5 & 0x7ffu)))) saw_neg5++;
        if (cat == 6 && ((ins >> 54) & 0x1f) == 3) {
            saw_stg++;
            if (i + 1 < n && code[i + 1] == (1ULL << 44)) saw_ss_after_stg++; /* (ss)nop WAR sync */
        }
        if (cat == 6 && ((ins >> 54) & 0x1f) == 0 && ((ins >> 22) & 1) == 0) {
            saw_ldg++;
            if (i + 1 < n && code[i + 1] == (1ULL << 60)) saw_sy_after_ldg++; /* (sy)nop RAW sync */
        }
    }
    assert(saw_mov_alpha == 1);     /* large imm32 materialized via cat1 mov */
    assert(saw_mull == 3);          /* full 32x32 multiply uses 3x 16x16->32 mull.u */
    assert(saw_cmps_lt == 2);       /* 64-bit carry propagation for both LOAD and STORE */
    assert(saw_neg5 == 1);          /* signed imm11 (-5) encoded inline */
    assert(saw_stg == 1 && saw_ss_after_stg == 1);
    assert(saw_ldg == 1 && saw_sy_after_ldg == 1);
    assert(saw_end == 1);           /* single END followed by >= 4 trailing NOPs */

    /* Raw-IR bounds rejection checks: invalid vreg=32 and invalid FMA imm32=32 must fail lowering cleanly */
    ops[0].dst = 32;
    assert(k_ir3_lower(&ir, code, 192, &art) == 0);
    ops[0].dst = 0;
    {
        ShaderIrOp bad_fma[2] = {
            { .op = 23, .dst = 0, .src0 = 1, .src1 = 2, .imm32 = 32 },
            { .op = 0,  .dst = 0, .src0 = 0, .src1 = 0, .imm32 = 0  },
        };
        ShaderIr bir = { .ops = bad_fma, .count = 2, .cap = 2, .local_x = 1, .local_y = 1, .local_z = 1, .num_bufs = 0 };
        assert(k_ir3_lower(&bir, code, 192, &art) == 0);
    }

    /* Overflow check: tiny output buffer returns 0 */
    assert(k_ir3_lower(&ir, code, 4, &art) == 0);
    printf("IR3_ORACLE_OK (%llu bytes / %u units, 36/36 contracts PROVEN)\n",
           (unsigned long long)art.code_bytes, art.instr_units);
    return 0;
}
EOF
    gcc -O2 "$TMP/ir3_oracle.c" "$TMP/ir3_sh.o" -o "$TMP/ir3_oracle"
    "$TMP/ir3_oracle"

    echo "==> 7. Phase 1 /dev/dxg freestanding runtime & live Adreno X1-85 probe"
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/dxg_probe.asm > "$TMP/dxg_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/dxg_probe.asm > "$TMP/dxg_adv_c.txt"
    cmp "$TMP/dxg_adv_sh.txt" "$TMP/dxg_adv_c.txt"
    dxg_proven=$(grep -c '^\[PROVEN  \]' "$TMP/dxg_adv_sh.txt")
    if [ "$dxg_proven" -ne 54 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/dxg_adv_sh.txt"; then
        echo "FAIL: expected 54/54 PROVEN contracts in dxg_probe.asm (got $dxg_proven)"
        cat "$TMP/dxg_adv_sh.txt"
        exit 1
    fi
    dxg_find=$("$SELFHOST" advise --arch aarch64 -I . examples/gpu/dxg_probe.asm)
    if [ -n "$dxg_find" ]; then
        echo "FAIL: unexpected advisor findings in dxg_probe.asm:"
        echo "$dxg_find"
        exit 1
    fi
    "$SELFHOST" as --arch aarch64 -I . examples/gpu/dxg_probe.asm -o "$TMP/dxg_probe_sh"
    "$KYOGRE"   as --arch aarch64 -I . examples/gpu/dxg_probe.asm -o "$TMP/dxg_probe_c"
    cmp "$TMP/dxg_probe_sh" "$TMP/dxg_probe_c"
    echo "    OK: dxg_probe ($(wc -c < "$TMP/dxg_probe_sh") B, ${dxg_proven}/54 contracts PROVEN, selfhost == C17)"
    if [ -r /dev/dxg ] && [ -w /dev/dxg ]; then
        chmod +x "$TMP/dxg_probe_sh"
        "$TMP/dxg_probe_sh" | tee "$TMP/dxg_probe.out"
        grep -q 'device_exec_state=1' "$TMP/dxg_probe.out"
        grep -q '^DXG_PROBE_OK$' "$TMP/dxg_probe.out"
    else
        echo "    SKIP live /dev/dxg run (device not present)"
    fi

    echo "==> 8. Phase 1 raw Adreno X1-85 PM4 silicon proof (CP_MEM_WRITE + CP_EVENT_WRITE7)"
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/adreno_phase1.asm > "$TMP/p1_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/adreno_phase1.asm > "$TMP/p1_adv_c.txt"
    cmp "$TMP/p1_adv_sh.txt" "$TMP/p1_adv_c.txt"
    p1_proven=$(grep -c '^\[PROVEN  \]' "$TMP/p1_adv_sh.txt")
    if [ "$p1_proven" -ne 78 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/p1_adv_sh.txt"; then
        echo "FAIL: expected 78/78 PROVEN contracts in adreno_phase1.asm (got $p1_proven)"
        cat "$TMP/p1_adv_sh.txt"
        exit 1
    fi
    p1_find=$("$SELFHOST" advise --arch aarch64 -I . examples/gpu/adreno_phase1.asm)
    if [ -n "$p1_find" ]; then
        echo "FAIL: unexpected advisor findings in adreno_phase1.asm:"
        echo "$p1_find"
        exit 1
    fi
    "$SELFHOST" as --arch aarch64 -I . examples/gpu/adreno_phase1.asm -o "$TMP/adreno_phase1_sh"
    "$KYOGRE"   as --arch aarch64 -I . examples/gpu/adreno_phase1.asm -o "$TMP/adreno_phase1_c"
    cmp "$TMP/adreno_phase1_sh" "$TMP/adreno_phase1_c"
    echo "    OK: adreno_phase1 ($(wc -c < "$TMP/adreno_phase1_sh") B, $(grep -c '^\[PROVEN' "$TMP/p1_adv_sh.txt") contracts PROVEN, selfhost == C17)"
    if [ -r /dev/dxg ] && [ -w /dev/dxg ]; then
        chmod +x "$TMP/adreno_phase1_sh"
        "$TMP/adreno_phase1_sh" | tee "$TMP/adreno_phase1.out"
        grep -q '^ADRENO_PHASE1_SILICON_PROVEN$' "$TMP/adreno_phase1.out"
    else
        echo "    SKIP live Adreno /dev/dxg execution (device not present)"
    fi

    echo "==> 9. Phase 2 portable ShaderIr -> Adreno A7xx ir3 65,536-thread compute + PPM proof"
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/adreno_compute_ppm.asm > "$TMP/p2_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/adreno_compute_ppm.asm > "$TMP/p2_adv_c.txt"
    cmp "$TMP/p2_adv_sh.txt" "$TMP/p2_adv_c.txt"
    p2_proven=$(grep -c '^\[PROVEN  \]' "$TMP/p2_adv_sh.txt")
    if [ "$p2_proven" -ne 117 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/p2_adv_sh.txt"; then
        echo "FAIL: expected 117/117 PROVEN contracts in adreno_compute_ppm.asm (got $p2_proven)"
        cat "$TMP/p2_adv_sh.txt"
        exit 1
    fi
    p2_find=$("$SELFHOST" advise --arch aarch64 -I . examples/gpu/adreno_compute_ppm.asm)
    if [ -n "$p2_find" ]; then
        echo "FAIL: unexpected advisor findings in adreno_compute_ppm.asm:"
        echo "$p2_find"
        exit 1
    fi
    "$SELFHOST" as --arch aarch64 -I . examples/gpu/adreno_compute_ppm.asm -o "$TMP/adreno_compute_sh"
    "$KYOGRE"   as --arch aarch64 -I . examples/gpu/adreno_compute_ppm.asm -o "$TMP/adreno_compute_c"
    cmp "$TMP/adreno_compute_sh" "$TMP/adreno_compute_c"
    echo "    OK: adreno_compute_ppm ($(wc -c < "$TMP/adreno_compute_sh") B, ${p2_proven}/117 contracts PROVEN, selfhost == C17)"
    if [ -r /dev/dxg ] && [ -w /dev/dxg ]; then
        chmod +x "$TMP/adreno_compute_sh"
        "$TMP/adreno_compute_sh" --out "$TMP/gpu_xor.ppm" | tee "$TMP/adreno_compute.out"
        grep -q 'mismatches=0 exec_state=1' "$TMP/adreno_compute.out"
        grep -q '^ADRENO_PHASE2_COMPUTE_PROVEN$' "$TMP/adreno_compute.out"
        test "$(wc -c < "$TMP/gpu_xor.ppm")" -eq 196623
    else
        echo "    SKIP live Adreno Phase 2 compute execution (device not present)"
    fi

    echo "==> 10. Phase 2.5 first-class shader compute ... end + emit ... as ... (parity, oracle & live silicon)"
    cat > "$TMP/p25_shmod.asm" << 'EOF'
shader compute xor_rgba, local=(8, 8, 1)
    buffer fb @ 0
    uniform width @ 0

    let gx  @ v0
    let gy  @ v1
    let w   @ v2
    let off @ v3
    let x   @ v4
    let g8  @ v5
    let b16 @ v6
    let px  @ v7

    gx  = global_id.x
    gy  = global_id.y
    w   = width
    off = gy * w
    off = off + gx
    off = off << 2

    x   = gx ^ gy
    g8  = gy << 8
    px  = gx | g8
    b16 = x << 16
    px  = px | b16
    px  = px | 0xff000000

    store32 fb[off], px
    end_shader
end
EOF
    # Zero-byte import guarantee for shader-only module
    cat > "$TMP/p25_zero.asm" << EOF
import "$TMP/p25_shmod.asm" as shmod
EOF
    for arch in aarch64 x86; do
        "$SELFHOST" as --arch "$arch" "$TMP/p25_zero.asm" -o "$TMP/p25z_sh_${arch}.bin"
        "$KYOGRE"   as --arch "$arch" "$TMP/p25_zero.asm" -o "$TMP/p25z_c_${arch}.bin"
        cmp "$TMP/p25z_sh_${arch}.bin" "$TMP/p25z_c_${arch}.bin"
        test "$(wc -c < "$TMP/p25z_sh_${arch}.bin")" -eq 0
    done

    # Cross-oracle check: emit xor_rgba as adreno_a7xx == runtime ir3_lower_shader_ir(emit xor_rgba as shader_ir)
    cat > "$TMP/p25_emit_ir3.asm" << EOF
import "$TMP/p25_shmod.asm" as shmod
k_a7xx:
    emit shmod.xor_rgba as adreno_a7xx
EOF
    cat > "$TMP/p25_emit_ir.asm" << EOF
import "$TMP/p25_shmod.asm" as shmod
k_ir:
    emit shmod.xor_rgba as shader_ir
EOF
    for arch in aarch64 x86; do
        "$SELFHOST" as --arch "$arch" "$TMP/p25_emit_ir3.asm" -o "$TMP/p25_ir3_sh_${arch}.bin"
        "$KYOGRE"   as --arch "$arch" "$TMP/p25_emit_ir3.asm" -o "$TMP/p25_ir3_c_${arch}.bin"
        cmp "$TMP/p25_ir3_sh_${arch}.bin" "$TMP/p25_ir3_c_${arch}.bin"
        "$SELFHOST" as --arch "$arch" "$TMP/p25_emit_ir.asm" -o "$TMP/p25_ir_sh_${arch}.bin"
        "$KYOGRE"   as --arch "$arch" "$TMP/p25_emit_ir.asm" -o "$TMP/p25_ir_c_${arch}.bin"
        cmp "$TMP/p25_ir_sh_${arch}.bin" "$TMP/p25_ir_c_${arch}.bin"
    done
    cmp "$TMP/p25_ir3_sh_aarch64.bin" "$TMP/p25_ir3_sh_x86.bin"
    cmp "$TMP/p25_ir_sh_aarch64.bin" "$TMP/p25_ir_sh_x86.bin"

    cat > "$TMP/p25_cross_oracle.c" << 'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint8_t op, dst, src0, src1; uint32_t imm32; } ShaderIrOp;
typedef struct {
    ShaderIrOp *ops; uint64_t count; uint64_t cap;
    uint32_t local_x, local_y, local_z, num_bufs;
} ShaderIr;
typedef struct {
    uint64_t code_bytes;
    uint32_t instr_units, full_regs, const_vec4s, buf_cbase, user_cbase, flags;
} ShaderArtifact;

extern uint64_t k_ir3_lower(ShaderIr*, uint64_t*, uint64_t, ShaderArtifact*);

static uint8_t *read_all(const char *path, size_t *out_len) {
    FILE *f = fopen(path, "rb");
    assert(f != NULL);
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    uint8_t *buf = malloc((size_t)sz);
    assert(buf != NULL);
    assert(fread(buf, 1, (size_t)sz, f) == (size_t)sz);
    fclose(f);
    *out_len = (size_t)sz;
    return buf;
}

int main(int argc, char **argv) {
    assert(argc == 3);
    size_t ir3_len = 0, ir_len = 0;
    uint8_t *emitted_ir3 = read_all(argv[1], &ir3_len);
    uint8_t *emitted_ir  = read_all(argv[2], &ir_len);
    assert(ir_len > 0 && (ir_len % sizeof(ShaderIrOp)) == 0);
    ShaderIr ir = {
        .ops = (ShaderIrOp *)emitted_ir,
        .count = ir_len / sizeof(ShaderIrOp),
        .cap = ir_len / sizeof(ShaderIrOp),
        .local_x = 8, .local_y = 8, .local_z = 1, .num_bufs = 1
    };
    uint64_t rt_code[256];
    ShaderArtifact art;
    memset(&art, 0, sizeof(art));
    assert(k_ir3_lower(&ir, rt_code, 256, &art) == 1);
    assert(art.code_bytes == ir3_len);
    assert(memcmp(emitted_ir3, rt_code, ir3_len) == 0);
    printf("P25_CROSS_ORACLE_OK (compile-time emit == runtime ir3_lower_shader_ir, %zu bytes)\n", ir3_len);
    free(emitted_ir3);
    free(emitted_ir);
    return 0;
}
EOF
    gcc -O2 "$TMP/p25_cross_oracle.c" "$TMP/ir3_sh.o" -o "$TMP/p25_cross_oracle"
    "$TMP/p25_cross_oracle" "$TMP/p25_ir3_sh_aarch64.bin" "$TMP/p25_ir_sh_aarch64.bin"

    # Negative diagnostic parity (both selfhost and C17 must reject)
    for bad in \
        $'shader compute s, local=(1,1,1)\n\tend_shader\nend\nemit s as nope\n' \
        $'shader compute s, local=(0,1,1)\n\tend_shader\nend\n' \
        $'shader compute s, local=(1,1,1)\n\tv32 = 1\n\tend_shader\nend\n' \
        $'width = 123\nshader compute s, local=(1,1,1)\n\tuniform width @ 0\n\tv0 = v0 + width\n\tend_shader\nend\n' \
        $'shader compute s, local=(1,1,1)\n\tend_shader\nend\nregion b, address=0x1000\n\temit s as adreno_a7xx\nend\n' \
        $'shader compute s, local=(1,1,1)\n\tend_shader\nend\nif_const 1\nlbl:\nelseif_const 0\n\tnop\nend\n\temit s as adreno_a7xx\nassert lbl.SIZE > 0\n'; do
        printf '%s' "$bad" > "$TMP/p25_bad.asm"
        if "$SELFHOST" as --arch aarch64 "$TMP/p25_bad.asm" -o "$TMP/p25_bad.bin" 2>/dev/null; then
            echo "FAIL: selfhost accepted invalid Phase 2.5 shader input"; exit 1
        fi
        if "$KYOGRE" as --arch aarch64 "$TMP/p25_bad.asm" -o "$TMP/p25_bad.bin" 2>/dev/null; then
            echo "FAIL: C17 accepted invalid Phase 2.5 shader input"; exit 1
        fi
    done

    # Dynamic ops growth (>512 ops), inactive if_const with `frame = ...` alias, and `v01` alias parity
    {
        echo 'if_const 0'
        echo 'shader compute skipped_frame_alias, local=(1,1,1)'
        echo '    let frame @ v0'
        echo '    frame = 7'
        echo '    end_shader'
        echo 'end'
        echo 'end'
        echo 'shader compute big_unrolled, local=(8,1,1)'
        echo '    let v01 @ v1'
        echo '    v0 = 1'
        echo '    v01 = v0'
        for i in $(seq 1 550); do
            echo '    v0 = v0 + 1'
        done
        echo '    end_shader'
        echo 'end'
        echo 'k_big:'
        echo '    emit big_unrolled as adreno_a7xx'
        echo 'assert k_big.OP_COUNT == 553'
    } > "$TMP/p25_big.asm"
    "$SELFHOST" as --arch aarch64 "$TMP/p25_big.asm" -o "$TMP/p25_big_sh.bin"
    "$KYOGRE"   as --arch aarch64 "$TMP/p25_big.asm" -o "$TMP/p25_big_c.bin"
    cmp "$TMP/p25_big_sh.bin" "$TMP/p25_big_c.bin"
    echo "    OK: >512-op dynamic shader growth + inactive frame= skipping + v01 parity verified (selfhost == C17)"

    # Live Adreno X1-85 silicon proof of examples/gpu/adreno_shader_lang.asm
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/adreno_shader_lang.asm > "$TMP/p25_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/adreno_shader_lang.asm > "$TMP/p25_adv_c.txt"
    cmp "$TMP/p25_adv_sh.txt" "$TMP/p25_adv_c.txt"
    p25_proven=$(grep -c '^\[PROVEN  \]' "$TMP/p25_adv_sh.txt")
    if [ "$p25_proven" -ne 81 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/p25_adv_sh.txt"; then
        echo "FAIL: expected 81/81 PROVEN contracts in adreno_shader_lang.asm (got $p25_proven)"
        cat "$TMP/p25_adv_sh.txt"
        exit 1
    fi
    p25_find=$("$SELFHOST" advise --arch aarch64 -I . examples/gpu/adreno_shader_lang.asm)
    if [ -n "$p25_find" ]; then
        echo "FAIL: unexpected advisor findings in adreno_shader_lang.asm:"
        echo "$p25_find"
        exit 1
    fi
    "$SELFHOST" as --arch aarch64 -I . examples/gpu/adreno_shader_lang.asm -o "$TMP/adreno_lang_sh"
    "$KYOGRE"   as --arch aarch64 -I . examples/gpu/adreno_shader_lang.asm -o "$TMP/adreno_lang_c"
    cmp "$TMP/adreno_lang_sh" "$TMP/adreno_lang_c"
    echo "    OK: adreno_shader_lang ($(wc -c < "$TMP/adreno_lang_sh") B, ${p25_proven}/81 contracts PROVEN, selfhost == C17)"
    if [ -r /dev/dxg ] && [ -w /dev/dxg ]; then
        chmod +x "$TMP/adreno_lang_sh"
        "$TMP/adreno_lang_sh" --out "$TMP/gpu_lang_xor.ppm" | tee "$TMP/adreno_lang.out"
        grep -q 'mismatches=0 exec_state=1' "$TMP/adreno_lang.out"
        grep -q '^ADRENO_PHASE25_SHADER_LANG_PROVEN$' "$TMP/adreno_lang.out"
        test "$(wc -c < "$TMP/gpu_lang_xor.ppm")" -eq 196623
        cmp "$TMP/gpu_xor.ppm" "$TMP/gpu_lang_xor.ppm"
        echo "    OK: Phase 2.5 PPM matches Phase 2 PPM byte-for-byte (196,623 bytes)!"
    else
        echo "    SKIP live Adreno Phase 2.5 execution (device not present)"
    fi

    echo "==> 11. Phase 3 Stage 2 shaders (f32 + SFU + nested if/else/while + v0..v31 + live 3D raytracer)"
    cat > "$TMP/p3_sh_all.asm" << 'EOF'
shader compute p3_ops, local=(8, 8, 1)
    buffer fb @ 0
    uniform w @ 0
    let tid @ v0
    let fx  @ v1
    let c0  @ v2
    let c1  @ v3
    let hi  @ v24
    let acc @ v25
    let i   @ v26
    tid = global_id.x
    fx  = u32_to_f32(tid)
    c0  = 2.5
    c1  = -0.25
    v4  = -0.0
    v5  = 0x1.8p+1
    hi  = fma(fx, c0, c1)
    hi  = fadd(hi, c0)
    hi  = fsub(hi, c1)
    hi  = fmul(hi, c0)
    hi  = fmin(hi, c0)
    hi  = fmax(hi, c1)
    hi  = fneg(hi)
    hi  = fabs(hi)
    hi  = ffloor(hi)
    v27 = frcp(c0)
    v28 = frsq(c0)
    v29 = fsqrt(c0)
    v30 = f32_to_u32(hi)
    v31 = s32_to_f32(v30)
    v10 = f32_to_s32(v31)
    acc = 0
    i   = 0
    if f32 fx < c0 then
        if u32 tid ~= acc then
            acc = 10
        else
            acc = 20
        end
    else
        while s32 i != tid do
            acc = acc + i
            i   = i + 1
        end
    end
    store32 fb[tid], acc
    end_shader
end
EOF
    cat > "$TMP/p3_emit_a7.asm" << EOF
import "$TMP/p3_sh_all.asm" as p3m
k_p3:
    emit p3m.p3_ops as adreno_a7xx
assert k_p3.FULLREGS == 10
assert k_p3.BRANCHSTACK == 4
EOF
    cat > "$TMP/p3_emit_ir.asm" << EOF
import "$TMP/p3_sh_all.asm" as p3m
k_p3ir:
    emit p3m.p3_ops as shader_ir
EOF
    for arch in aarch64 x86; do
        "$SELFHOST" as --arch "$arch" "$TMP/p3_emit_a7.asm" -o "$TMP/p3_a7_sh_${arch}.bin"
        "$KYOGRE"   as --arch "$arch" "$TMP/p3_emit_a7.asm" -o "$TMP/p3_a7_c_${arch}.bin"
        cmp "$TMP/p3_a7_sh_${arch}.bin" "$TMP/p3_a7_c_${arch}.bin"
        "$SELFHOST" as --arch "$arch" "$TMP/p3_emit_ir.asm" -o "$TMP/p3_ir_sh_${arch}.bin"
        "$KYOGRE"   as --arch "$arch" "$TMP/p3_emit_ir.asm" -o "$TMP/p3_ir_c_${arch}.bin"
        cmp "$TMP/p3_ir_sh_${arch}.bin" "$TMP/p3_ir_c_${arch}.bin"
    done
    cmp "$TMP/p3_a7_sh_aarch64.bin" "$TMP/p3_a7_sh_x86.bin"
    cmp "$TMP/p3_ir_sh_aarch64.bin" "$TMP/p3_ir_sh_x86.bin"
    # Cross-oracle: compile-time emit as adreno_a7xx == runtime ir3_lower_shader_ir(emit as shader_ir)!
    "$TMP/p25_cross_oracle" "$TMP/p3_a7_sh_aarch64.bin" "$TMP/p3_ir_sh_aarch64.bin"

    # Negative Phase 3 diagnostics parity (both selfhost and C17 must reject)
    for bad in \
        $'shader compute s, local=(1,1,1)\n\tif u32 v0 < v1 then\n\t\tend_shader\n\tend\nend\n' \
        $'shader compute s, local=(1,1,1)\n\telse\n\tend_shader\nend\n' \
        $'shader compute s, local=(1,1,1)\n\tlet fadd @ v0\n\tend_shader\nend\n' \
        $'shader compute s, local=(1,1,1)\n\tv0 = unknown_fn(v1)\n\tend_shader\nend\n' \
        $'shader compute s, local=(1,1,1)\n\tif f64 v0 < v1 then\n\tend\n\tend_shader\nend\n'; do
        printf '%s' "$bad" > "$TMP/p3_bad.asm"
        if "$SELFHOST" as --arch aarch64 "$TMP/p3_bad.asm" -o "$TMP/p3_bad.bin" 2>/dev/null; then
            echo "FAIL: selfhost accepted invalid Phase 3 shader input"; exit 1
        fi
        if "$KYOGRE" as --arch aarch64 "$TMP/p3_bad.asm" -o "$TMP/p3_bad.bin" 2>/dev/null; then
            echo "FAIL: C17 accepted invalid Phase 3 shader input"; exit 1
        fi
    done

    # Live Adreno X1-85 3D Raytracer proof
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/adreno_3d_raytrace.asm > "$TMP/p3_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/adreno_3d_raytrace.asm > "$TMP/p3_adv_c.txt"
    cmp "$TMP/p3_adv_sh.txt" "$TMP/p3_adv_c.txt"
    p3_proven=$(grep -c '^\[PROVEN  \]' "$TMP/p3_adv_sh.txt")
    if [ "$p3_proven" -ne 81 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/p3_adv_sh.txt"; then
        echo "FAIL: expected 81/81 PROVEN contracts in adreno_3d_raytrace.asm (got $p3_proven)"
        cat "$TMP/p3_adv_sh.txt"
        exit 1
    fi
    p3_find=$("$SELFHOST" advise --arch aarch64 -I . examples/gpu/adreno_3d_raytrace.asm)
    if [ -n "$p3_find" ]; then
        echo "FAIL: unexpected advisor findings in adreno_3d_raytrace.asm:"
        echo "$p3_find"
        exit 1
    fi
    "$SELFHOST" as --arch aarch64 -I . examples/gpu/adreno_3d_raytrace.asm -o "$TMP/adreno_3d_sh"
    "$KYOGRE"   as --arch aarch64 -I . examples/gpu/adreno_3d_raytrace.asm -o "$TMP/adreno_3d_c"
    cmp "$TMP/adreno_3d_sh" "$TMP/adreno_3d_c"
    echo "    OK: adreno_3d_raytrace ($(wc -c < "$TMP/adreno_3d_sh") B, ${p3_proven}/81 contracts PROVEN, selfhost == C17)"
    if [ -r /dev/dxg ] && [ -w /dev/dxg ]; then
        chmod +x "$TMP/adreno_3d_sh"
        "$TMP/adreno_3d_sh" --out "$TMP/gpu_3d.ppm" | tee "$TMP/adreno_3d.out"
        grep -q 'errors=0 exec_state=1' "$TMP/adreno_3d.out"
        grep -q '^ADRENO_PHASE3_3D_RAYTRACE_PROVEN$' "$TMP/adreno_3d.out"
        test "$(wc -c < "$TMP/gpu_3d.ppm")" -eq 196623
    else
        echo "    SKIP live Adreno Phase 3 3D raytracer execution (device not present)"
    fi

    echo "==> 12. Native Windows 11 ARM64 PE32+ D3DKMT 3D Raytracer (.exe parity + live Windows silicon)"
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/adreno_3d_raytrace_win.asm > "$TMP/p3w_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/adreno_3d_raytrace_win.asm > "$TMP/p3w_adv_c.txt"
    cmp "$TMP/p3w_adv_sh.txt" "$TMP/p3w_adv_c.txt"
    p3w_proven=$(grep -c '^\[PROVEN  \]' "$TMP/p3w_adv_sh.txt")
    if [ "$p3w_proven" -ne 45 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/p3w_adv_sh.txt"; then
        echo "FAIL: expected 45/45 PROVEN contracts in adreno_3d_raytrace_win.asm (got $p3w_proven)"
        cat "$TMP/p3w_adv_sh.txt"
        exit 1
    fi
    test -z "$("$SELFHOST" advise --arch aarch64 -I . examples/gpu/adreno_3d_raytrace_win.asm)"
    "$SELFHOST" as --arch aarch64 -I . examples/gpu/adreno_3d_raytrace_win.asm -o "$TMP/adreno_3d_sh.exe"
    "$KYOGRE"   as --arch aarch64 -I . examples/gpu/adreno_3d_raytrace_win.asm -o "$TMP/adreno_3d_c.exe"
    cmp "$TMP/adreno_3d_sh.exe" "$TMP/adreno_3d_c.exe"
    echo "    OK: adreno_3d_raytrace.exe ($(wc -c < "$TMP/adreno_3d_sh.exe") B, ${p3w_proven}/45 contracts PROVEN, selfhost == C17)"
    if [ -w /mnt/c/Users/Public ] && [ -x /mnt/c/Windows/System32/cmd.exe ]; then
        chmod +x "$TMP/adreno_3d_sh.exe"
        "$TMP/adreno_3d_sh.exe" --snapshot "C:\\Users\\Public\\kyogre_p3_win_test.ppm" | tee "$TMP/adreno_3d_win.out"
        grep -q '^ADRENO_WIN32_3D_RAYTRACE_PROVEN$' "$TMP/adreno_3d_win.out"
        test "$(wc -c < /mnt/c/Users/Public/kyogre_p3_win_test.ppm)" -eq 196623
        if [ -f "$TMP/gpu_3d.ppm" ]; then
            cmp "$TMP/gpu_3d.ppm" /mnt/c/Users/Public/kyogre_p3_win_test.ppm
            echo "    OK: Native Windows 11 .exe PPM matches Linux WSL2 PPM byte-for-byte (196,623 bytes)!"
        fi
        rm -f /mnt/c/Users/Public/kyogre_p3_win_test.ppm
    fi
fi
echo "PASS: All Phase 0, Phase 1, Phase 2, Phase 2.5 & Phase 3 GPU ABI, specgen, shader language, ir3 oracle, and live silicon checks passed!"
