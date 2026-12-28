#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_virt_abi.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODS=(
	std/abi/sandbox.asm
	std/abi/kvm.asm
	std/abi/vfio.asm
	std/abi/hvf.asm
	std/abi/whpx.asm
	std/arch/riscv64.asm
	std/hw/nic/e1000e.hydro
)

echo "=== 1. 6-ABI contract/lint/fmt/pin-safe verification ==="
for m in "${MODS[@]}"; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$m" >/dev/null
done

echo "=== 2. 0-byte import check across x86-64 and AArch64 ==="
cat > "$TMP/zero.asm" <<'EOF'
import "std/abi/sandbox.asm" as sbx
import "std/abi/kvm.asm" as kvm
import "std/abi/vfio.asm" as vfio
import "std/abi/hvf.asm" as hvf
import "std/abi/whpx.asm" as whpx
import "std/arch/riscv64.asm" as rv
import "std/hw/nic/e1000e.hydro" as e1000e
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done

echo "=== 3. Runtime constant & struct layout verification (x64 & A64) ==="
cat > "$TMP/check_abi.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/abi/sandbox.asm" as sbx
import "std/abi/kvm.asm" as kvm
import "std/abi/vfio.asm" as vfio
import "std/abi/hvf.asm" as hvf
import "std/abi/whpx.asm" as whpx
import "std/arch/riscv64.asm" as rv
import "std/hw/nic/e1000e.hydro" as nic

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let t0 @ abi.t0, rv0 @ abi.ret0
		t0 = sbx.SockFilter.SIZE
		if t0 ~= 8 then
			rv0 = 1
			ret
		end
		t0 = sbx.SockFprog.SIZE
		if t0 ~= 16 then
			rv0 = 2
			ret
		end
		t0 = kvm.KvmSregs.SIZE
		if t0 ~= 312 then
			rv0 = 3
			ret
		end
		t0 = vfio.UsbfsUrb.SIZE
		if t0 ~= 56 then
			rv0 = 4
			ret
		end
		t0 = hvf.HvVcpuExit.SIZE
		if t0 ~= 40 then
			rv0 = 5
			ret
		end
		t0 = whpx.WhvRunVpExitContext.SIZE
		if t0 ~= 128 then
			rv0 = 6
			ret
		end
		t0 = rv.CSR_SATP
		if t0 ~= 0x180 then
			rv0 = 7
			ret
		end
		t0 = nic.BM82574L_PHY_ID2
		if t0 ~= 0x0cb1 then
			rv0 = 8
			ret
		end
		rv0 = 0
		ret
	end

emit nic.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
"$SAPPHIRE" build --target sysv_x64 "$TMP/check_abi.asm" -o "$TMP/check_abi_x64"
chmod +x "$TMP/check_abi_x64"
run_x64 "$TMP/check_abi_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/check_abi.asm" -o "$TMP/check_abi_a64"
chmod +x "$TMP/check_abi_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/check_abi_a64"
fi

if command -v cc >/dev/null 2>&1 && [ -f /usr/include/linux/kvm.h ] && [ -f /usr/include/linux/vfio.h ] && [ -f /usr/include/linux/seccomp.h ]; then
	echo "=== 4. Host Linux UAPI header parity proof ==="
	cat > "$TMP/uapi_check.c" <<'EOF'
#include <stddef.h>
#include <stdio.h>
#include <linux/kvm.h>
#include <linux/vfio.h>
#include <linux/usbdevice_fs.h>
#include <linux/seccomp.h>
#include <linux/filter.h>
#include <linux/audit.h>
#include <sys/prctl.h>
#define CHK(expr, val) do { if ((unsigned long long)(expr) != (unsigned long long)(val)) { \
	fprintf(stderr, "MISMATCH %s: host=0x%llx std=0x%llx\n", #expr, (unsigned long long)(expr), (unsigned long long)(val)); return 1; } } while (0)
int main(void) {
	CHK(KVM_GET_API_VERSION, 0xAE00);
	CHK(KVM_CREATE_VM, 0xAE01);
	CHK(KVM_SET_USER_MEMORY_REGION, 0x4020AE46);
	CHK(KVM_RUN, 0xAE80);
	CHK(sizeof(struct kvm_userspace_memory_region), 32);
	CHK(sizeof(struct kvm_regs), 144);
	CHK(sizeof(struct kvm_sregs), 312);
	CHK(offsetof(struct kvm_run, exit_reason), 8);
	CHK(VFIO_GET_API_VERSION, 0x3B64);
	CHK(VFIO_DEVICE_GET_INFO, 0x3B6B);
	CHK(VFIO_IOMMU_MAP_DMA, 0x3B71);
	CHK(sizeof(struct vfio_region_info), 32);
	CHK(sizeof(struct vfio_iommu_type1_dma_map), 32);
	CHK(sizeof(struct usbdevfs_urb), 56);
	CHK(PR_SET_NO_NEW_PRIVS, 0x26);
	CHK(SECCOMP_SET_MODE_FILTER, 0x1);
	CHK(SECCOMP_RET_KILL_PROCESS, 0x80000000);
	CHK(SECCOMP_RET_ALLOW, 0x7FFF0000);
	CHK(AUDIT_ARCH_X86_64, 0xC000003E);
	CHK(AUDIT_ARCH_AARCH64, 0xC00000B7);
	CHK(sizeof(struct sock_filter), 8);
	CHK(sizeof(struct sock_fprog), 16);
	return 0;
}
EOF
	cc -O2 "$TMP/uapi_check.c" -o "$TMP/uapi_check"
	"$TMP/uapi_check"
fi

echo "PASS: std/abi/{sandbox,kvm,vfio,hvf,whpx}, std/arch/riscv64 & std/hw/nic/e1000e verified!"
