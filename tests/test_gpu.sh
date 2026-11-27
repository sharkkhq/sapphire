#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

SELFHOST="${SELFHOST:-./kyogre-selfhost}"
KYOGRE="${KYOGRE:-./kyogre}"

echo "==> 1. Zero-byte import guarantee & Layer 0/1 boundaries (selfhost + C17)"
cat > "$TMP/zero_gpu.asm" << 'EOF'
import "std/abi/drm.asm" as drm
import "std/abi/dxg.asm" as dxg
import "std/gpu/adreno/pm4_regs.asm" as pm4r
import "std/gpu/adreno/a7xx_cs_regs.asm" as csreg
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/dxg/rt.asm" as dxgrt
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
if grep -rnE '(os/linux|abi/linux|syscall|svc\b)' std/gpu/adreno/pm4.asm; then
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
    assert(LX_DXENUMADAPTERS3 == 0xc018473eUL);
    assert(LX_DXQUERYCLOCKCALIBRATION == 0xc028473dUL);
    assert(LX_DXSUBMITCOMMAND == 0xc180470fUL);
    assert(LX_DXMAPGPUVIRTUALADDRESS == 0xc068470cUL);
    assert(LX_DXCREATESYNCHRONIZATIONOBJECT == 0xc0604710UL);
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
if [ "$proven_cnt" -ne 23 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/adv_sh.txt"; then
    echo "FAIL: expected 23/23 PROVEN contracts (got $proven_cnt)"
    cat "$TMP/adv_sh.txt"
    exit 1
fi
adv_find=$("$SELFHOST" advise --arch aarch64 -I . "$TMP/pm4_adv.asm")
if [ -n "$adv_find" ]; then
    echo "FAIL: unexpected advisor findings:"
    echo "$adv_find"
    exit 1
fi
echo "    OK: 23/23 Adreno PM4 contracts PROVEN, 0 findings (selfhost == C17)"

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

    echo "==> 7. Phase 1 /dev/dxg freestanding runtime & live Adreno X1-85 probe"
    "$SELFHOST" advise --arch aarch64 -I . --contracts examples/gpu/dxg_probe.asm > "$TMP/dxg_adv_sh.txt"
    "$KYOGRE"   advise --arch aarch64 -I . --contracts examples/gpu/dxg_probe.asm > "$TMP/dxg_adv_c.txt"
    cmp "$TMP/dxg_adv_sh.txt" "$TMP/dxg_adv_c.txt"
    dxg_proven=$(grep -c '^\[PROVEN  \]' "$TMP/dxg_adv_sh.txt")
    if [ "$dxg_proven" -ne 52 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/dxg_adv_sh.txt"; then
        echo "FAIL: expected 52/52 PROVEN contracts in dxg_probe.asm (got $dxg_proven)"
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
    echo "    OK: dxg_probe ($(wc -c < "$TMP/dxg_probe_sh") B, ${dxg_proven}/52 contracts PROVEN, selfhost == C17)"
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
    if [ "$p1_proven" -ne 75 ] || grep -qE '^\[(VIOLATED|UNPROVEN)' "$TMP/p1_adv_sh.txt"; then
        echo "FAIL: expected 75/75 PROVEN contracts in adreno_phase1.asm (got $p1_proven)"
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
fi
echo "PASS: All Phase 0 & Phase 1 GPU ABI, specgen, contract, PM4 oracle, and hardware checks passed!"
