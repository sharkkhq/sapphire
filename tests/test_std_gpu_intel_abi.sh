#!/usr/bin/env bash
# tests/test_std_gpu_intel_abi.sh — Layer-0 Intel i915 & Xe DRM uAPI + GenXML Command Header Oracle
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/intel_abi.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import & Layer-0 purity (x64 & a64) ==="
for mod in std/abi/drm.asm std/gpu/intel/mi_regs.asm std/gpu/intel/xe_regs.asm; do
	cat > "$TMP/zb.asm" <<EOF
import "$mod" as m
EOF
	for tgt in sysv_x64 aapcs64; do
		"$SAPPHIRE" build --target "$tgt" "$TMP/zb.asm" -o "$TMP/zb.bin"
		sz="$(wc -c < "$TMP/zb.bin")"
		if [ "$sz" -ne 0 ]; then
			echo "FAIL: $mod emitted $sz bytes on $tgt" >&2
			exit 1
		fi
	done
	"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --pin-safe "$mod"
done
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe std/gpu/intel/mi_regs.asm
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe std/gpu/intel/xe_regs.asm
echo "PASS: Layer-0 Intel modules emit 0 bytes and pass --contracts --pin-safe"

echo "=== [2] Kernel Header C Oracle (<drm/drm.h>, <drm/i915_drm.h>, <drm/xe_drm.h>) ==="
if [ -f /usr/include/drm/i915_drm.h ] && [ -f /usr/include/drm/xe_drm.h ] && command -v cc >/dev/null 2>&1; then
	cat > "$TMP/intel_drm_oracle.c" <<'CEOF'
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <drm/drm.h>
#include <drm/i915_drm.h>
#include <drm/xe_drm.h>

int main(void) {
	/* ---- Xe DRM uAPI ---- */
	assert(sizeof(struct drm_xe_device_query) == 40);
	assert(sizeof(struct drm_xe_query_config) == 8);
	assert(sizeof(struct drm_xe_gt) == 96);
	assert(offsetof(struct drm_xe_gt, reference_clock) == 12);
	assert(offsetof(struct drm_xe_gt, near_mem_regions) == 16);
	assert(offsetof(struct drm_xe_gt, ip_ver_major) == 32);
	assert(offsetof(struct drm_xe_gt, ip_ver_minor) == 34);
	assert(sizeof(struct drm_xe_query_gt_list) == 8);
	assert(sizeof(struct drm_xe_mem_region) == 88);
	assert(offsetof(struct drm_xe_mem_region, min_page_size) == 4);
	assert(offsetof(struct drm_xe_mem_region, total_size) == 8);
	assert(offsetof(struct drm_xe_mem_region, cpu_visible_size) == 24);
	assert(sizeof(struct drm_xe_query_mem_regions) == 8);
	assert(sizeof(struct drm_xe_engine_class_instance) == 8);
	assert(sizeof(struct drm_xe_engine) == 32);
	assert(sizeof(struct drm_xe_query_engines) == 8);
	assert(sizeof(struct drm_xe_gem_create) == 56);
	assert(sizeof(struct drm_xe_gem_mmap_offset) == 40);
	assert(sizeof(struct drm_xe_vm_create) == 32);
	assert(sizeof(struct drm_xe_vm_destroy) == 24);
	assert(sizeof(struct drm_xe_vm_bind_op) == 80);
	assert(sizeof(struct drm_xe_vm_bind) == 136);
	assert(sizeof(struct drm_xe_exec_queue_create) == 48);
	assert(sizeof(struct drm_xe_exec_queue_destroy) == 24);
	assert(sizeof(struct drm_xe_exec) == 56);
	assert(sizeof(struct drm_xe_wait_user_fence) == 72);
	assert(sizeof(struct drm_xe_sync) == 48);

	assert(DRM_XE_ENGINE_CLASS_VM_BIND == 5);
	assert(DRM_XE_MEM_REGION_CLASS_SYSMEM == 0);
	assert(DRM_XE_MEM_REGION_CLASS_VRAM == 1);
	assert(DRM_XE_GEM_CREATE_FLAG_NO_COMPRESSION == (1u << 3));
	assert(DRM_XE_VM_BIND_FLAG_DUMPABLE == (1u << 3));

	assert((uint32_t)DRM_IOCTL_XE_DEVICE_QUERY == 0xc0286440u);
	assert((uint32_t)DRM_IOCTL_XE_GEM_CREATE == 0xc0386441u);
	assert((uint32_t)DRM_IOCTL_XE_GEM_MMAP_OFFSET == 0xc0286442u);
	assert((uint32_t)DRM_IOCTL_XE_VM_CREATE == 0xc0206443u);
	assert((uint32_t)DRM_IOCTL_XE_VM_DESTROY == 0x40186444u);
	assert((uint32_t)DRM_IOCTL_XE_VM_BIND == 0x40886445u);
	assert((uint32_t)DRM_IOCTL_XE_EXEC_QUEUE_CREATE == 0xc0306446u);
	assert((uint32_t)DRM_IOCTL_XE_EXEC_QUEUE_DESTROY == 0x40186447u);
	assert((uint32_t)DRM_IOCTL_XE_EXEC == 0x40386449u);
	assert((uint32_t)DRM_IOCTL_XE_WAIT_USER_FENCE == 0xc048644au);

	/* ---- i915 DRM uAPI ---- */
	assert(sizeof(struct drm_i915_getparam) == 16);
	assert(offsetof(struct drm_i915_getparam, value) == 8);
	assert(sizeof(struct i915_user_extension) == 32);
	assert(offsetof(struct i915_user_extension, next_extension) == 0);
	assert(offsetof(struct i915_user_extension, name) == 8);
	assert(offsetof(struct i915_user_extension, flags) == 12);
	assert(sizeof(struct drm_i915_gem_create) == 16);
	assert(offsetof(struct drm_i915_gem_create, handle) == 8);
	assert(sizeof(struct drm_i915_gem_memory_class_instance) == 4);
	assert(sizeof(struct drm_i915_gem_create_ext) == 24);
	assert(offsetof(struct drm_i915_gem_create_ext, handle) == 8);
	assert(offsetof(struct drm_i915_gem_create_ext, extensions) == 16);
	assert(sizeof(struct drm_i915_gem_create_ext_memory_regions) == 48);
	assert(offsetof(struct drm_i915_gem_create_ext_memory_regions, num_regions) == 36);
	assert(offsetof(struct drm_i915_gem_create_ext_memory_regions, regions) == 40);
	assert(sizeof(struct drm_i915_gem_mmap) == 40);
	assert(offsetof(struct drm_i915_gem_mmap, addr_ptr) == 24);
	assert(sizeof(struct drm_i915_gem_mmap_gtt) == 16);
	assert(offsetof(struct drm_i915_gem_mmap_gtt, offset) == 8);
	assert(sizeof(struct drm_i915_gem_mmap_offset) == 32);
	assert(offsetof(struct drm_i915_gem_mmap_offset, offset) == 8);
	assert(offsetof(struct drm_i915_gem_mmap_offset, flags) == 16);
	assert(sizeof(struct drm_i915_gem_caching) == 8);
	assert(sizeof(struct drm_i915_gem_exec_object2) == 56);
	assert(offsetof(struct drm_i915_gem_exec_object2, offset) == 24);
	assert(offsetof(struct drm_i915_gem_exec_object2, flags) == 32);
	assert(sizeof(struct drm_i915_gem_exec_fence) == 8);
	assert(sizeof(struct drm_i915_gem_execbuffer2) == 64);
	assert(offsetof(struct drm_i915_gem_execbuffer2, buffer_count) == 8);
	assert(offsetof(struct drm_i915_gem_execbuffer2, cliprects_ptr) == 32);
	assert(offsetof(struct drm_i915_gem_execbuffer2, flags) == 40);
	assert(offsetof(struct drm_i915_gem_execbuffer2, rsvd1) == 48);
	assert(sizeof(struct drm_i915_gem_wait) == 16);
	assert(offsetof(struct drm_i915_gem_wait, timeout_ns) == 8);
	assert(sizeof(struct drm_i915_gem_context_create) == 8);
	assert(sizeof(struct drm_i915_gem_context_create_ext) == 16);
	assert(offsetof(struct drm_i915_gem_context_create_ext, extensions) == 8);
	assert(sizeof(struct drm_i915_gem_context_destroy) == 8);
	assert(sizeof(struct drm_i915_gem_context_param) == 24);
	assert(offsetof(struct drm_i915_gem_context_param, param) == 8);
	assert(offsetof(struct drm_i915_gem_context_param, value) == 16);
	assert(sizeof(struct drm_i915_gem_context_create_ext_setparam) == 56);
	assert(offsetof(struct drm_i915_gem_context_create_ext_setparam, param) == 32);
	assert(sizeof(struct drm_i915_gem_vm_control) == 16);
	assert(offsetof(struct drm_i915_gem_vm_control, vm_id) == 12);
	assert(sizeof(struct drm_i915_query_item) == 24);
	assert(offsetof(struct drm_i915_query_item, data_ptr) == 16);
	assert(sizeof(struct drm_i915_query) == 16);
	assert(offsetof(struct drm_i915_query, items_ptr) == 8);
	assert(sizeof(struct i915_engine_class_instance) == 4);
	assert(sizeof(struct drm_i915_engine_info) == 56);
	assert(sizeof(struct drm_i915_query_engine_info) == 16);
	assert(sizeof(struct drm_i915_memory_region_info) == 88);
	assert(offsetof(struct drm_i915_memory_region_info, probed_size) == 8);
	assert(offsetof(struct drm_i915_memory_region_info, probed_cpu_visible_size) == 24);
	assert(sizeof(struct drm_i915_query_memory_regions) == 16);

	assert(I915_PARAM_CHIPSET_ID == 4);
	assert(I915_PARAM_HAS_ALIASING_PPGTT == 18);
	assert(I915_PARAM_HAS_EXEC_SOFTPIN == 37);
	assert(I915_PARAM_HAS_EXEC_BATCH_FIRST == 48);
	assert(I915_PARAM_CS_TIMESTAMP_FREQUENCY == 51);
	assert(I915_MMAP_OFFSET_FIXED == 4);
	assert(EXEC_OBJECT_PINNED == (1u << 4));
	assert(EXEC_OBJECT_SUPPORTS_48B_ADDRESS == (1u << 3));
	assert(I915_EXEC_BATCH_FIRST == (1u << 18));
	assert(I915_EXEC_FENCE_ARRAY == (1u << 19));

	assert((uint32_t)DRM_IOCTL_I915_GETPARAM == 0xc0106446u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CREATE == 0xc010645bu);
	assert((uint32_t)DRM_IOCTL_I915_GEM_MMAP == 0xc028645eu);
	assert((uint32_t)DRM_IOCTL_I915_GEM_MMAP_GTT == 0xc0106464u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_MMAP_OFFSET == 0xc0206464u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_EXECBUFFER2 == 0x40406469u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_EXECBUFFER2_WR == 0xc0406469u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_WAIT == 0xc010646cu);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CONTEXT_CREATE == 0xc008646du);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CONTEXT_CREATE_EXT == 0xc010646du);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CONTEXT_DESTROY == 0x4008646eu);
	assert((uint32_t)DRM_IOCTL_I915_GEM_SET_CACHING == 0x4008646fu);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CONTEXT_GETPARAM == 0xc0186474u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CONTEXT_SETPARAM == 0xc0186475u);
	assert((uint32_t)DRM_IOCTL_I915_QUERY == 0xc0106479u);
	assert((uint32_t)DRM_IOCTL_I915_GEM_VM_CREATE == 0xc010647au);
	assert((uint32_t)DRM_IOCTL_I915_GEM_VM_DESTROY == 0x4010647bu);
	assert((uint32_t)DRM_IOCTL_I915_GEM_CREATE_EXT == 0xc018647cu);

	puts("intel_drm_oracle OK");
	return 0;
}
CEOF
	cc -Wall -Wextra -Werror "$TMP/intel_drm_oracle.c" -o "$TMP/intel_drm_oracle"
	"$TMP/intel_drm_oracle"
else
	echo "SKIP: kernel DRM headers or cc unavailable"
fi

echo "=== [3] Mesa GenXML Command Header Oracle (if available) ==="
GENXML_DIR="${MESA_GENXML_DIR:-/tmp/opencode/mesa-intel/src/intel/genxml}"
if [ -d "$GENXML_DIR" ]; then
	python3 - "$GENXML_DIR" "$ROOT/std/gpu/intel/mi_regs.asm" <<'PYEOF'
import os, re, sys, xml.etree.ElementTree as ET

genxml_dir, mi_path = sys.argv[1], sys.argv[2]

def load_genxml(fname, seen=None):
    if seen is None:
        seen = set()
    p = os.path.join(genxml_dir, fname)
    if p in seen:
        return {}
    seen.add(p)
    root = ET.parse(p).getroot()
    insns = {}
    for imp in root.findall("import"):
        insns.update(load_genxml(imp.attrib["name"], seen))
    for ins in root.findall("instruction"):
        insns[ins.attrib["name"]] = ins
    return insns

def field_start(f):
    dw = int(f.attrib["dword"])
    lo = int(f.attrib["bits"].split(":")[-1])
    return dw * 32 + lo

def dw0_header(ins):
    length = int(ins.attrib["length"])
    bias = int(ins.attrib.get("bias", "2"))
    dw0 = 0
    for f in ins.findall("field"):
        if int(f.attrib["dword"]) != 0:
            continue
        st = int(f.attrib["bits"].split(":")[-1])
        if "default" in f.attrib:
            val = int(f.attrib["default"], 0)
            dw0 |= (val << st)
        elif f.attrib["name"] == "DWord Length":
            dw0 |= ((length - bias) << st)
    return dw0, length

g8  = load_genxml("gen80.xml")
g9  = load_genxml("gen90.xml")
g12 = load_genxml("gen120.xml")
g125 = load_genxml("gen125.xml")
xe2 = load_genxml("xe2.xml")
xe3 = load_genxml("xe3.xml")

checks = [
    (g8,   "STATE_BASE_ADDRESS",     0x6101000e, 16),
    (g9,   "STATE_BASE_ADDRESS",     0x61010011, 19),
    (g12,  "STATE_BASE_ADDRESS",     0x61010014, 22),
    (g125, "STATE_BASE_ADDRESS",     0x61010014, 22),
    (xe2,  "STATE_BASE_ADDRESS",     0x61010014, 22),
    (g9,   "MI_SEMAPHORE_WAIT",      0x0e000002, 4),
    (g125, "MI_SEMAPHORE_WAIT",      0x0e000002, 4),
    (xe2,  "MI_SEMAPHORE_WAIT",      0x0e000003, 5),
    (g9,   "PIPE_CONTROL",           0x7a000004, 6),
    (g125, "PIPE_CONTROL",           0x7a000004, 6),
    (xe2,  "PIPE_CONTROL",           0x7a000004, 6),
    (g9,   "MEDIA_VFE_STATE",        0x70000007, 9),
    (g12,  "MEDIA_VFE_STATE",        0x70000007, 9),
    (g9,   "MEDIA_CURBE_LOAD",       0x70010002, 4),
    (g9,   "MEDIA_INTERFACE_DESCRIPTOR_LOAD", 0x70020002, 4),
    (g9,   "MEDIA_STATE_FLUSH",      0x70040000, 2),
    (g9,   "GPGPU_WALKER",           0x7105000d, 15),
    (g12,  "GPGPU_WALKER",           0x7105000d, 15),
    (g125, "STATE_COMPUTE_MODE",     0x61050000, 2),
    (xe2,  "STATE_COMPUTE_MODE",     0x61050001, 3),
    (g125, "CFE_STATE",              0x72000004, 6),
    (xe2,  "CFE_STATE",              0x72000004, 6),
    (g125, "COMPUTE_WALKER",         0x72080025, 39),
    (xe2,  "COMPUTE_WALKER",         0x72080026, 40),
    (xe3,  "COMPUTE_WALKER",         0x72080026, 40),
    (g12,  "3DSTATE_DEPTH_BUFFER",   0x78050006, 8),
    (g125, "3DSTATE_DEPTH_BUFFER",   0x78050008, 10),
    (xe2,  "3DSTATE_DEPTH_BUFFER",   0x78050006, 8),
    (g125, "3DSTATE_BINDING_TABLE_POOL_ALLOC", 0x79190002, 4),
    (g125, "STATE_SIP",              0x61020001, 3),
]
for db, name, exp_hdr, exp_len in checks:
    got_hdr, got_len = dw0_header(db[name])
    assert got_hdr == exp_hdr and got_len == exp_len, (
        f"{name}: got hdr=0x{got_hdr:08x} len={got_len}, exp hdr=0x{exp_hdr:08x} len={exp_len}"
    )

# Verify PIPE_CONTROL DW0[11] Untyped Data Port Cache Flush & MI_STORE_DATA_IMM DW0[21] Store Qword
pc_fields = {f.attrib["name"]: field_start(f) for f in g125["PIPE_CONTROL"].findall("field")}
assert pc_fields["Untyped Data Port Cache Flush Enable"] == 11
sdi_fields = {f.attrib["name"]: field_start(f) for f in g125["MI_STORE_DATA_IMM"].findall("field")}
assert sdi_fields["Store Qword"] == 21
print(f"genxml_oracle OK ({len(checks)} instruction headers + bitfields verified across Gen8..Xe3)")
PYEOF
else
	echo "SKIP: Mesa GenXML directory not present at $GENXML_DIR"
fi

echo "PASS: test_std_gpu_intel_abi.sh"
