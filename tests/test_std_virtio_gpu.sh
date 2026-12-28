#!/usr/bin/env bash
# tests/test_std_virtio_gpu.sh — Dual-Arch Verification Suite for Issue #121
# Module: std/hw/virtio_gpu.hydro (VirtIO-GPU 1.x 2D & EDID wire structs, constants & command initializers)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_virtio_gpu.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_virtio_gpu.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MOD="std/hw/virtio_gpu.hydro"

echo "=== 1. Zero-Byte-on-Import & Layer 0/1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/hw/virtio_gpu.hydro" as vgpu
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' "$MOD" | grep -qE '\b(svc|syscall|sys_trap|import)\b'; then
	echo "FAIL: $MOD contains OS import or svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MOD" | grep -q 'abi\.s5'; then
	echo "FAIL: $MOD touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64; 100% Layer 0/1 freestanding & pin-safe."

echo "=== 2. Direct --no-simd --contracts --lint --fmt --pin-safe Check ==="
direct_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$MOD" 2>&1)
echo "$direct_out"
if [ "$(printf '%s\n' "$direct_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: direct check failed on $MOD"
	exit 1
fi
echo "PASS: direct --no-simd --contracts --lint --fmt --pin-safe passed with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs (sysv_x64, aapcs64, darwin_a64) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/hw/virtio_gpu.hydro" as vgpu

org 0x400000

emit vgpu.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
if [ "$(printf '%s\n' "$check_out" | grep -c '8 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '8 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 8/8 contracts PROVEN (24/24 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing std/hw/virtio_gpu.hydro ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/hw/virtio_gpu.hydro" as vgpu

region text
export function check_vgpu_cmds(
	hdr: *vgpu.GpuCtrlHdr,
	c2d: *vgpu.GpuResourceCreate2d,
	sc: *vgpu.GpuSetScanout,
	edid: *vgpu.GpuGetEdid
): bool
	vgpu.init_get_display_info(hdr)
	vgpu.init_resource_create_2d(c2d, 1, vgpu.FORMAT_B8G8R8X8_UNORM, 1280, 720)
	vgpu.init_set_scanout(sc, 0, 1, 1280, 720)
	vgpu.init_get_edid(edid, 0)
	return vgpu.resp_is_ok(hdr)
end

export function check_vgpu_xfer(
	xfer: *vgpu.GpuTransferToHost2d,
	fl: *vgpu.GpuResourceFlush,
	rect: *const vgpu.GpuRect
)
	vgpu.init_transfer_to_host_2d(xfer, 1, rect, 0)
	vgpu.init_resource_flush(fl, 1, rect)
end
end
EOF
	"$HYDRO" check "$TMP/check_hydro.hydro"
	echo "PASS: ./hydro check succeeded importing & calling std/hw/virtio_gpu.hydro!"
fi

echo "=== 5. Dual-Arch Runtime Struct, Offset, Builder & Response Validation Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/hw/virtio_gpu.hydro" as vgpu

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// ---- Compile-Time Size, Offset & Constant Assertions ----
assert vgpu.F_VIRGL == 0
assert vgpu.F_EDID == 1
assert vgpu.F_VIRGL_MASK == 1
assert vgpu.F_EDID_MASK == 2
assert vgpu.EVENT_DISPLAY == 1
assert vgpu.MAX_SCANOUTS == 16
assert vgpu.GpuResourceDetachBacking.SIZE == 32
assert vgpu.CMD_GET_CAPSET_INFO == 0x0108
assert vgpu.CMD_GET_CAPSET == 0x0109

assert vgpu.CMD_GET_DISPLAY_INFO == 0x0100
assert vgpu.CMD_RESOURCE_CREATE_2D == 0x0101
assert vgpu.CMD_RESOURCE_UNREF == 0x0102
assert vgpu.CMD_SET_SCANOUT == 0x0103
assert vgpu.CMD_RESOURCE_FLUSH == 0x0104
assert vgpu.CMD_TRANSFER_TO_HOST_2D == 0x0105
assert vgpu.CMD_RESOURCE_ATTACH_BACKING == 0x0106
assert vgpu.CMD_RESOURCE_DETACH_BACKING == 0x0107
assert vgpu.CMD_GET_EDID == 0x010a

assert vgpu.RESP_OK_NODATA == 0x1100
assert vgpu.RESP_OK_DISPLAY_INFO == 0x1101
assert vgpu.RESP_OK_EDID == 0x1104
assert vgpu.RESP_ERR_UNSPEC == 0x1200
assert vgpu.RESP_ERR_OUT_OF_MEMORY == 0x1201
assert vgpu.RESP_ERR_INVALID_SCANOUT_ID == 0x1202
assert vgpu.RESP_ERR_INVALID_RESOURCE_ID == 0x1203
assert vgpu.RESP_ERR_INVALID_CONTEXT_ID == 0x1204
assert vgpu.RESP_ERR_INVALID_PARAMETER == 0x1205

assert vgpu.FORMAT_B8G8R8A8_UNORM == 1
assert vgpu.FORMAT_B8G8R8X8_UNORM == 2
assert vgpu.FORMAT_R8G8B8A8_UNORM == 67
assert vgpu.FORMAT_X8B8G8R8_UNORM == 68
assert vgpu.FORMAT_R8G8B8X8_UNORM == 134

// Struct sizes (GpuConfig + 13 wire structs)
assert vgpu.GpuConfig.SIZE == 16
assert vgpu.GpuCtrlHdr.SIZE == 24
assert vgpu.GpuRect.SIZE == 16
assert vgpu.GpuDisplayOne.SIZE == 24
assert vgpu.GpuRespDisplayInfo.SIZE == 408
assert vgpu.GpuResourceCreate2d.SIZE == 40
assert vgpu.GpuResourceUnref.SIZE == 32
assert vgpu.GpuSetScanout.SIZE == 48
assert vgpu.GpuResourceFlush.SIZE == 48
assert vgpu.GpuTransferToHost2d.SIZE == 56
assert vgpu.GpuResourceAttachBacking.SIZE == 32
assert vgpu.GpuMemEntry.SIZE == 16
assert vgpu.GpuGetEdid.SIZE == 32
assert vgpu.GpuRespEdid.SIZE == 1056

// Exact VirtIO 1.2 wire field offsets
assert vgpu.GpuConfig.events_read == 0
assert vgpu.GpuConfig.events_clear == 4
assert vgpu.GpuConfig.num_scanouts == 8
assert vgpu.GpuConfig.num_capsets == 12

assert vgpu.GpuCtrlHdr.req_type == 0
assert vgpu.GpuCtrlHdr.flags == 4
assert vgpu.GpuCtrlHdr.fence_id == 8
assert vgpu.GpuCtrlHdr.ctx_id == 16
assert vgpu.GpuCtrlHdr.ring_idx == 20
assert vgpu.GpuCtrlHdr.padding == 21

assert vgpu.GpuRect.x == 0
assert vgpu.GpuRect.y == 4
assert vgpu.GpuRect.width == 8
assert vgpu.GpuRect.height == 12

assert vgpu.GpuDisplayOne.r == 0
assert vgpu.GpuDisplayOne.enabled == 16
assert vgpu.GpuDisplayOne.flags == 20

assert vgpu.GpuRespDisplayInfo.hdr == 0
assert vgpu.GpuRespDisplayInfo.pmodes == 24

assert vgpu.GpuResourceCreate2d.hdr == 0
assert vgpu.GpuResourceCreate2d.resource_id == 24
assert vgpu.GpuResourceCreate2d.format == 28
assert vgpu.GpuResourceCreate2d.width == 32
assert vgpu.GpuResourceCreate2d.height == 36

assert vgpu.GpuResourceUnref.hdr == 0
assert vgpu.GpuResourceUnref.resource_id == 24
assert vgpu.GpuResourceUnref.padding == 28

assert vgpu.GpuSetScanout.hdr == 0
assert vgpu.GpuSetScanout.r == 24
assert vgpu.GpuSetScanout.scanout_id == 40
assert vgpu.GpuSetScanout.resource_id == 44

assert vgpu.GpuResourceFlush.hdr == 0
assert vgpu.GpuResourceFlush.r == 24
assert vgpu.GpuResourceFlush.resource_id == 40
assert vgpu.GpuResourceFlush.padding == 44

assert vgpu.GpuTransferToHost2d.hdr == 0
assert vgpu.GpuTransferToHost2d.r == 24
assert vgpu.GpuTransferToHost2d.offset == 40
assert vgpu.GpuTransferToHost2d.resource_id == 48
assert vgpu.GpuTransferToHost2d.padding == 52

assert vgpu.GpuResourceAttachBacking.hdr == 0
assert vgpu.GpuResourceAttachBacking.resource_id == 24
assert vgpu.GpuResourceAttachBacking.nr_entries == 28

assert vgpu.GpuMemEntry.addr == 0
assert vgpu.GpuMemEntry.length == 8
assert vgpu.GpuMemEntry.padding == 12

assert vgpu.GpuGetEdid.hdr == 0
assert vgpu.GpuGetEdid.scanout == 24
assert vgpu.GpuGetEdid.padding == 28

assert vgpu.GpuRespEdid.hdr == 0
assert vgpu.GpuRespEdid.size == 24
assert vgpu.GpuRespEdid.padding == 28
assert vgpu.GpuRespEdid.edid == 32

emit vgpu.text

// Helper: poison buffer [arg0, arg0 + arg1) with 0xAA
poison_buf:
	do
		let p @ abi.arg0, n @ abi.arg1, i @ abi.t0, v @ abi.t1
		i = 0
		v = 0xaa
		while i <u n do
			mem8[p + i] = v
			i += 1
		end
		ret
	end

_fail:
	do
		sys_trap lsys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let res @ abi.ret0, p @ abi.t0, u @ abi.t1, v @ abi.s0

		frame save abi.lr, abi.s0, locals(buf: u8[64], rect: u8[16]), align 16
			// ---- Test 1: init_get_display_info + null guard ----
			a0 = 0
			invoke vgpu.init_get_display_info

			addr_stack @a0, frame.buf
			a1 = 24
			invoke poison_buf

			addr_stack @a0, frame.buf
			invoke vgpu.init_get_display_info

			addr_stack @p, frame.buf
			u = mem32[p + 0]
			if u ~= vgpu.CMD_GET_DISPLAY_INFO then
				a0 = 1
				goto _fail
			end
			u = mem32[p + 4]
			if u ~= 0 then
				a0 = 2
				goto _fail
			end
			u = mem64[p + 8]
			if u ~= 0 then
				a0 = 3
				goto _fail
			end
			u = mem64[p + 16]
			if u ~= 0 then
				a0 = 4
				goto _fail
			end

			// ---- Test 2: init_resource_create_2d (with upper-32 garbage bits) + null guard ----
			a0 = 0
			a1 = 1
			a2 = 2
			a3 = 640
			a4 = 480
			invoke vgpu.init_resource_create_2d

			addr_stack @a0, frame.buf
			a1 = 40
			invoke poison_buf

			addr_stack @a0, frame.buf
			movi @a1, 0xdeadbeef00000007
			movi @a2, 0xcafebabe00000002
			movi @a3, 0x1111111100000500
			movi @a4, 0x22222222000002d0
			invoke vgpu.init_resource_create_2d

			addr_stack @p, frame.buf
			u = mem32[p + 0]
			if u ~= vgpu.CMD_RESOURCE_CREATE_2D then
				a0 = 5
				goto _fail
			end
			u = mem32[p + 4]
			if u ~= 0 then
				a0 = 6
				goto _fail
			end
			u = mem64[p + 8]
			if u ~= 0 then
				a0 = 7
				goto _fail
			end
			u = mem64[p + 16]
			if u ~= 0 then
				a0 = 8
				goto _fail
			end
			u = mem32[p + 24]
			if u ~= 7 then
				a0 = 9
				goto _fail
			end
			u = mem32[p + 28]
			if u ~= vgpu.FORMAT_B8G8R8X8_UNORM then
				a0 = 10
				goto _fail
			end
			u = mem32[p + 32]
			if u ~= 1280 then
				a0 = 11
				goto _fail
			end
			u = mem32[p + 36]
			if u ~= 720 then
				a0 = 12
				goto _fail
			end

			// ---- Test 3: init_set_scanout + null guard ----
			a0 = 0
			a1 = 0
			a2 = 1
			a3 = 1920
			a4 = 1080
			invoke vgpu.init_set_scanout

			addr_stack @a0, frame.buf
			a1 = 48
			invoke poison_buf

			addr_stack @a0, frame.buf
			movi @a1, 0xaaaaaaaa00000002
			movi @a2, 0xbbbbbbbb00000009
			movi @a3, 0xcccccccc00000780
			movi @a4, 0xdddddddd00000438
			invoke vgpu.init_set_scanout

			addr_stack @p, frame.buf
			u = mem32[p + 0]
			if u ~= vgpu.CMD_SET_SCANOUT then
				a0 = 13
				goto _fail
			end
			u = mem64[p + 8]
			if u ~= 0 then
				a0 = 14
				goto _fail
			end
			u = mem64[p + 16]
			if u ~= 0 then
				a0 = 15
				goto _fail
			end
			// r.x == 0, r.y == 0
			u = mem64[p + 24]
			if u ~= 0 then
				a0 = 16
				goto _fail
			end
			// r.width == 1920, r.height == 1080
			u = mem32[p + 32]
			if u ~= 1920 then
				a0 = 17
				goto _fail
			end
			u = mem32[p + 36]
			if u ~= 1080 then
				a0 = 18
				goto _fail
			end
			// scanout_id == 2, resource_id == 9
			u = mem32[p + 40]
			if u ~= 2 then
				a0 = 19
				goto _fail
			end
			u = mem32[p + 44]
			if u ~= 9 then
				a0 = 20
				goto _fail
			end

			// ---- Test 4: init_transfer_to_host_2d (with rect, with null rect, with null dst) ----
			a0 = 0
			a1 = 1
			a2 = 0
			a3 = 0
			invoke vgpu.init_transfer_to_host_2d

			addr_stack @p, frame.rect
			u = 10
			mem32[p + 0] = u
			u = 20
			mem32[p + 4] = u
			u = 320
			mem32[p + 8] = u
			u = 240
			mem32[p + 12] = u

			addr_stack @a0, frame.buf
			a1 = 56
			invoke poison_buf

			addr_stack @a0, frame.buf
			movi @a1, 0xfeedface00000005
			addr_stack @a2, frame.rect
			movi @a3, 0x0000000100028000
			invoke vgpu.init_transfer_to_host_2d

			addr_stack @p, frame.buf
			u = mem32[p + 0]
			if u ~= vgpu.CMD_TRANSFER_TO_HOST_2D then
				a0 = 21
				goto _fail
			end
			u = mem32[p + 24]
			if u ~= 10 then
				a0 = 22
				goto _fail
			end
			u = mem32[p + 28]
			if u ~= 20 then
				a0 = 23
				goto _fail
			end
			u = mem32[p + 32]
			if u ~= 320 then
				a0 = 24
				goto _fail
			end
			u = mem32[p + 36]
			if u ~= 240 then
				a0 = 25
				goto _fail
			end
			u = mem64[p + 40]
			movi @v, 0x0000000100028000
			if u ~= v then
				a0 = 26
				goto _fail
			end
			u = mem32[p + 48]
			if u ~= 5 then
				a0 = 27
				goto _fail
			end
			u = mem32[p + 52]
			if u ~= 0 then
				a0 = 28
				goto _fail
			end

			// Null rect -> rect zeroed
			addr_stack @a0, frame.buf
			a1 = 56
			invoke poison_buf

			addr_stack @a0, frame.buf
			a1 = 3
			a2 = 0
			movi @a3, 0x1000
			invoke vgpu.init_transfer_to_host_2d

			addr_stack @p, frame.buf
			u = mem64[p + 24]
			if u ~= 0 then
				a0 = 29
				goto _fail
			end
			u = mem64[p + 32]
			if u ~= 0 then
				a0 = 30
				goto _fail
			end
			u = mem64[p + 40]
			movi @v, 0x1000
			if u ~= v then
				a0 = 31
				goto _fail
			end
			u = mem32[p + 48]
			if u ~= 3 then
				a0 = 32
				goto _fail
			end
			u = mem32[p + 52]
			if u ~= 0 then
				a0 = 33
				goto _fail
			end

			// ---- Test 5: init_resource_flush (with rect, with null rect, with null dst) ----
			a0 = 0
			a1 = 1
			a2 = 0
			invoke vgpu.init_resource_flush

			addr_stack @a0, frame.buf
			a1 = 48
			invoke poison_buf

			addr_stack @a0, frame.buf
			movi @a1, 0x123456780000000b
			addr_stack @a2, frame.rect
			invoke vgpu.init_resource_flush

			addr_stack @p, frame.buf
			u = mem32[p + 0]
			if u ~= vgpu.CMD_RESOURCE_FLUSH then
				a0 = 34
				goto _fail
			end
			u = mem32[p + 24]
			if u ~= 10 then
				a0 = 35
				goto _fail
			end
			u = mem32[p + 28]
			if u ~= 20 then
				a0 = 36
				goto _fail
			end
			u = mem32[p + 32]
			if u ~= 320 then
				a0 = 37
				goto _fail
			end
			u = mem32[p + 36]
			if u ~= 240 then
				a0 = 38
				goto _fail
			end
			u = mem32[p + 40]
			if u ~= 11 then
				a0 = 39
				goto _fail
			end
			u = mem32[p + 44]
			if u ~= 0 then
				a0 = 40
				goto _fail
			end

			// Null rect -> rect zeroed
			addr_stack @a0, frame.buf
			a1 = 48
			invoke poison_buf

			addr_stack @a0, frame.buf
			a1 = 4
			a2 = 0
			invoke vgpu.init_resource_flush

			addr_stack @p, frame.buf
			u = mem64[p + 24]
			if u ~= 0 then
				a0 = 41
				goto _fail
			end
			u = mem64[p + 32]
			if u ~= 0 then
				a0 = 42
				goto _fail
			end
			u = mem32[p + 40]
			if u ~= 4 then
				a0 = 43
				goto _fail
			end
			u = mem32[p + 44]
			if u ~= 0 then
				a0 = 44
				goto _fail
			end

			// ---- Test 6: init_get_edid + null guard ----
			a0 = 0
			a1 = 0
			invoke vgpu.init_get_edid

			addr_stack @a0, frame.buf
			a1 = 32
			invoke poison_buf

			addr_stack @a0, frame.buf
			movi @a1, 0x9988776600000003
			invoke vgpu.init_get_edid

			addr_stack @p, frame.buf
			u = mem32[p + 0]
			if u ~= vgpu.CMD_GET_EDID then
				a0 = 45
				goto _fail
			end
			u = mem32[p + 4]
			if u ~= 0 then
				a0 = 46
				goto _fail
			end
			u = mem64[p + 8]
			if u ~= 0 then
				a0 = 47
				goto _fail
			end
			u = mem64[p + 16]
			if u ~= 0 then
				a0 = 48
				goto _fail
			end
			u = mem32[p + 24]
			if u ~= 3 then
				a0 = 49
				goto _fail
			end
			u = mem32[p + 28]
			if u ~= 0 then
				a0 = 50
				goto _fail
			end

			// ---- Test 7: resp_is_ok (null, OK codes, boundary & error codes) ----
			a0 = 0
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 51
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, vgpu.RESP_OK_NODATA
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 1 then
				a0 = 52
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, vgpu.RESP_OK_DISPLAY_INFO
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 1 then
				a0 = 53
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, vgpu.RESP_OK_EDID
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 1 then
				a0 = 54
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, 0x10ff
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 55
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, 0x1105
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 61
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, 0x11ff
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 62
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, vgpu.RESP_ERR_UNSPEC
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 56
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, vgpu.RESP_ERR_OUT_OF_MEMORY
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 57
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, vgpu.RESP_ERR_INVALID_PARAMETER
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 58
				goto _fail
			end

			addr_stack @p, frame.buf
			u = vgpu.CMD_GET_DISPLAY_INFO
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 59
				goto _fail
			end

			addr_stack @p, frame.buf
			movi @u, 0xffffffff
			mem32[p + 0] = u
			a0 := p
			invoke vgpu.resp_is_ok
			if res ~= 0 then
				a0 = 60
				goto _fail
			end
		end

		a0 = 0
		sys_trap lsys.SYS_EXIT
	end

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
echo "PASS: sysv_x64 runtime test suite passed (all 60 assertions)."

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
run_a64 "$TMP/test_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime test suite passed (all 60 assertions)."

echo "ALL VIRTIO-GPU TESTS PASSED!"
