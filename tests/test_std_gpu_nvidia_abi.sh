#!/usr/bin/env bash
# tests/test_std_gpu_nvidia_abi.sh — M1 Layer 0 NVIDIA ABI, Nouveau DRM uAPI & Hardware Class Oracles
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/nv_abi.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== [1] Zero-byte import & Layer-0 purity (x64 & a64) ==="
for mod in "std/abi/drm.asm" "std/abi/nvidia_rm.asm" "std/gpu/nvidia/regs.asm"; do
	if grep -qE '^\s*(import|include)\b' "$ROOT/$mod"; then
		echo "FAIL: Layer-0 module $mod must not import/include anything" >&2
		exit 1
	fi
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
	if [ "$mod" = "std/abi/drm.asm" ]; then
		"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --fmt --pin-safe "$ROOT/$mod"
	else
		"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/$mod"
	fi
done
echo "PASS: Layer-0 modules emit 0 bytes and pass --contracts --lint --fmt --pin-safe"

echo "=== [2] Kernel Header C Oracle (<drm/drm.h> & <drm/nouveau_drm.h>) ==="
if [ -f /usr/include/drm/nouveau_drm.h ]; then
	cat > "$TMP/nouveau_oracle.c" <<'EOF'
#include <assert.h>
#include <stddef.h>
#include <stdio.h>
#include <drm/drm.h>
#include <drm/nouveau_drm.h>

int main(void) {
	/* Core DRM timeline syncobj */
	assert(sizeof(struct drm_syncobj_timeline_wait) == 48);
	assert(offsetof(struct drm_syncobj_timeline_wait, points) == 8);
	assert(offsetof(struct drm_syncobj_timeline_wait, timeout_nsec) == 16);
	assert(offsetof(struct drm_syncobj_timeline_wait, deadline_nsec) == 40);
	assert((unsigned long)DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT == 0xc03064caUL);

	/* Nouveau structs */
	assert(sizeof(struct drm_nouveau_getparam) == 16);
	assert(offsetof(struct drm_nouveau_getparam, value) == 8);

	assert(sizeof(struct drm_nouveau_channel_alloc) == 88);
	assert(offsetof(struct drm_nouveau_channel_alloc, channel) == 8);
	assert(offsetof(struct drm_nouveau_channel_alloc, notifier_handle) == 16);
	assert(offsetof(struct drm_nouveau_channel_alloc, subchan) == 20);
	assert(offsetof(struct drm_nouveau_channel_alloc, nr_subchan) == 84);

	assert(sizeof(struct drm_nouveau_channel_free) == 4);

	assert(sizeof(struct drm_nouveau_gem_info) == 40);
	assert(offsetof(struct drm_nouveau_gem_info, size) == 8);
	assert(offsetof(struct drm_nouveau_gem_info, map_handle) == 24);
	assert(offsetof(struct drm_nouveau_gem_info, tile_mode) == 32);

	assert(sizeof(struct drm_nouveau_gem_new) == 48);
	assert(offsetof(struct drm_nouveau_gem_new, channel_hint) == 40);
	assert(offsetof(struct drm_nouveau_gem_new, align) == 44);

	assert(sizeof(struct drm_nouveau_gem_cpu_prep) == 8);
	assert(sizeof(struct drm_nouveau_gem_cpu_fini) == 4);

	assert(sizeof(struct drm_nouveau_sync) == 16);
	assert(offsetof(struct drm_nouveau_sync, timeline_value) == 8);

	assert(sizeof(struct drm_nouveau_vm_init) == 16);
	assert(offsetof(struct drm_nouveau_vm_init, kernel_managed_size) == 8);

	assert(sizeof(struct drm_nouveau_vm_bind_op) == 40);
	assert(offsetof(struct drm_nouveau_vm_bind_op, handle) == 8);
	assert(offsetof(struct drm_nouveau_vm_bind_op, addr) == 16);
	assert(offsetof(struct drm_nouveau_vm_bind_op, bo_offset) == 24);
	assert(offsetof(struct drm_nouveau_vm_bind_op, range) == 32);

	assert(sizeof(struct drm_nouveau_vm_bind) == 40);
	assert(offsetof(struct drm_nouveau_vm_bind, wait_ptr) == 16);
	assert(offsetof(struct drm_nouveau_vm_bind, sig_ptr) == 24);
	assert(offsetof(struct drm_nouveau_vm_bind, op_ptr) == 32);

	assert(sizeof(struct drm_nouveau_exec_push) == 16);
	assert(offsetof(struct drm_nouveau_exec_push, va_len) == 8);
	assert(offsetof(struct drm_nouveau_exec_push, flags) == 12);

	assert(sizeof(struct drm_nouveau_exec) == 40);
	assert(offsetof(struct drm_nouveau_exec, wait_ptr) == 16);
	assert(offsetof(struct drm_nouveau_exec, sig_ptr) == 24);
	assert(offsetof(struct drm_nouveau_exec, push_ptr) == 32);

	/* Nouveau ioctls */
	assert((unsigned long)DRM_IOCTL_NOUVEAU_GETPARAM      == 0xc0106440UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_CHANNEL_ALLOC == 0xc0586442UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_CHANNEL_FREE  == 0x40046443UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_VM_INIT       == 0xc0106450UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_VM_BIND       == 0xc0286451UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_EXEC          == 0xc0286452UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_GEM_NEW       == 0xc0306480UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_GEM_CPU_PREP  == 0x40086482UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_GEM_CPU_FINI  == 0x40046483UL);
	assert((unsigned long)DRM_IOCTL_NOUVEAU_GEM_INFO      == 0xc0286484UL);

	puts("nouveau_oracle OK");
	return 0;
}
EOF
	gcc -Wall -Wextra -Werror "$TMP/nouveau_oracle.c" -o "$TMP/nouveau_oracle"
	"$TMP/nouveau_oracle"
else
	echo "SKIP: /usr/include/drm/nouveau_drm.h not present"
fi

echo "=== [3] NVIDIA open-gpu-doc Class Method Oracle (if available) ==="
OPEN_GPU_DOC="${OPEN_GPU_DOC:-/tmp/opencode/open-gpu-doc}"
if [ -f "$OPEN_GPU_DOC/classes/compute/clc7c0.h" ] && [ -f "$OPEN_GPU_DOC/classes/3d/clc797.h" ]; then
	cat > "$TMP/nv_class_oracle.c" <<'EOF'
#include <assert.h>
#include <stdio.h>
#include "classes/compute/clc5c0.h"
#include "classes/compute/clc7c0.h"
#include "classes/3d/clc797.h"
#include "classes/dma-copy/clc7b5.h"
#include "classes/host/clc46f.h"

int main(void) {
	/* Compute methods */
	assert(NVC7C0_SET_OBJECT == 0x0000);
	assert(NVC7C0_WAIT_FOR_IDLE == 0x0110);
	assert(NVC7C0_SET_REPORT_SEMAPHORE_PAYLOAD_LOWER == 0x0158);
	assert(NVC7C0_SET_REPORT_SEMAPHORE_ADDRESS_LOWER == 0x0160);
	assert(NVC7C0_REPORT_SEMAPHORE_EXECUTE == 0x0168);
	assert(NVC7C0_INVALIDATE_SHADER_CACHES == 0x021c);
	assert(NVC7C0_SET_SHADER_SHARED_MEMORY_WINDOW_A == 0x02a0);
	assert(NVC7C0_SET_SHADER_SHARED_MEMORY_WINDOW_B == 0x02a4);
	assert(NVC7C0_SEND_PCAS_A == 0x02b4);
	assert(NVC5C0_SEND_SIGNALING_PCAS_B == 0x02bc);
	assert(NVC7C0_SEND_SIGNALING_PCAS2_B == 0x02c0);
	assert(NVC7C0_SET_SHADER_LOCAL_MEMORY_A == 0x0790);
	assert(NVC7C0_SET_SHADER_LOCAL_MEMORY_WINDOW_A == 0x07b0);
	assert(NVC7C0_INVALIDATE_SHADER_CACHES_NO_WFI == 0x1698);
	assert(NVC7C0_SET_REPORT_SEMAPHORE_A == 0x1b00);

	/* Copy Engine methods */
	assert(NVC7B5_SET_SEMAPHORE_A == 0x0240);
	assert(NVC7B5_LAUNCH_DMA == 0x0300);
	assert(NVC7B5_OFFSET_IN_UPPER == 0x0400);
	assert(NVC7B5_LINE_LENGTH_IN == 0x0418);

	/* Host semaphore methods */
	assert(NVC46F_SEM_ADDR_LO == 0x005c);
	assert(NVC46F_SEM_PAYLOAD_LO == 0x0064);
	assert(NVC46F_SEM_EXECUTE == 0x006c);

	/* 3D methods */
	assert(NVC797_SET_COLOR_TARGET_A(0) == 0x0800);
	assert(NVC797_SET_COLOR_TARGET_A(1) == 0x0840);
	assert(NVC797_SET_VIEWPORT_SCALE_X(0) == 0x0a00);
	assert(NVC797_SET_VIEWPORT_CLIP_HORIZONTAL(0) == 0x0c00);
	assert(NVC797_SET_VERTEX_ARRAY_START == 0x0d74);
	assert(NVC797_DRAW_VERTEX_ARRAY == 0x0d78);
	assert(NVC797_SET_SCISSOR_ENABLE(0) == 0x0e00);
	assert(NVC797_SET_ZT_A == 0x0fe0);
	assert(NVC797_SET_SURFACE_CLIP_HORIZONTAL == 0x0ff4);
	assert(NVC797_SET_VERTEX_ATTRIBUTE_A(0) == 0x1160);
	assert(NVC797_END == 0x1614);
	assert(NVC797_BEGIN == 0x1618);
	assert(NVC797_SET_CT_WRITE(0) == 0x1a00);
	assert(NVC797_SET_VERTEX_STREAM_A_FORMAT(0) == 0x1c00);
	assert(NVC797_SET_PIPELINE_SHADER(0) == 0x2000);
	assert(NVC797_SET_PIPELINE_SHADER(1) == 0x2040);
	assert(NVC797_SET_PIPELINE_REGISTER_COUNT(0) == 0x200c);
	assert(NVC797_SET_PIPELINE_PROGRAM_ADDRESS_A(0) == 0x2014);
	assert(NVC797_SET_CONSTANT_BUFFER_SELECTOR_A == 0x2380);
	assert(NVC797_BIND_GROUP_CONSTANT_BUFFER(0) == 0x2410);
	assert(NVC797_BIND_GROUP_CONSTANT_BUFFER(1) == 0x2430);

	puts("nv_class_oracle OK");
	return 0;
}
EOF
	mkdir -p "$TMP/inc"
	cat > "$TMP/inc/nvtypes.h" <<'EOF'
#include <stdint.h>
typedef uint8_t NvU8; typedef uint16_t NvU16; typedef uint32_t NvU32; typedef uint64_t NvU64;
typedef int8_t NvS8; typedef int16_t NvS16; typedef int32_t NvS32; typedef int64_t NvS64;
typedef uint32_t NvV32;
EOF
	gcc -Wall -Wextra -Werror -I "$TMP/inc" -I "$OPEN_GPU_DOC" "$TMP/nv_class_oracle.c" -o "$TMP/nv_class_oracle"
	"$TMP/nv_class_oracle"
else
	echo "SKIP: OPEN_GPU_DOC not found at $OPEN_GPU_DOC"
fi

echo "PASS: test_std_gpu_nvidia_abi.sh"
