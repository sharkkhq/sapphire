#!/usr/bin/env bash
# Offline by default: 6-ABI contract check + dual-arch SDMA v5.2 packet encoding verification.
# --run [--all-gpus]: live AMDGPU_HW_IP_DMA ring verification + SDMA vs CP-DMA bandwidth benchmark.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh

run=0
all=0
for arg in "$@"; do
	case "$arg" in
		--run) run=1 ;;
		--all-gpus) all=1 ;;
		*) echo "usage: $0 [--run [--all-gpus]]" >&2; exit 2 ;;
	esac
done
if ((all && !run)); then
	echo '--all-gpus requires --run' >&2
	exit 2
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sap=${SAPPHIRE:-./sapphire}
hyd=${HYDRO:-./hydro}

# 1. Offline 6-ABI contract + lint + fmt verification on std/gpu/amd/sdma.hydro
"$sap" check --contracts --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/gpu/amd/sdma.hydro >/dev/null
"$sap" check --contracts --target sysv_x64,aapcs64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/gpu/drm/amdgpu_rt.asm >/dev/null
"$sap" check --contracts --target sysv_x64,aapcs64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/gpu/backend/amd_drm.asm >/dev/null
echo 'PASS: 6-ABI contracts + lint + fmt (sdma.asm, amdgpu_rt.asm, amd_drm.asm)'

# 2. Offline dual-arch (sysv_x64 + aapcs64) SDMA v5.2 packet encoding & bounds verification
cat > "$tmp/offline_sdma.asm" <<'ASM'
org 0x400000
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import_start:
import "std/gpu/amd/sdma.hydro" as sdma
import_end:
assert import_end - import_start == 0

emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rc @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let st @ abi.s0, buf @ abi.s1, desc @ abi.s2

		addr.near @st, stream_mem
		addr.near @buf, pkt_buf
		addr.near @desc, desc_mem

		// Test init(null) -> 0
		a0 = 0
		a1 := buf
		a2 = 64
		invoke sdma.init
		if rc ~= 0 then
			a0 = 1
			goto .fail
		end

		// Test init(&st, buf, 64) -> &st
		a0 := st
		a1 := buf
		a2 = 64
		invoke sdma.init
		if rc ~= st then
			a0 = 2
			goto .fail
		end

		// Test emit_nop(3) -> 3 zero dwords
		a0 := st
		a1 = 3
		invoke sdma.emit_nop
		if rc ~= 1 then
			a0 = 3
			goto .fail
		end
		a0 := st
		invoke sdma.len_bytes
		if rc ~= 12 then
			a0 = 4
			goto .fail
		end
		t0:32 = mem32[buf + 0]
		t1:32 = mem32[buf + 4]
		t0:32 |= t1:32
		t1:32 = mem32[buf + 8]
		t0:32 |= t1:32
		if t0:32 ~= 0 then
			a0 = 5
			goto .fail
		end

		// Test emit_copy_linear: 0x240000 bytes (2.25 MiB -> 3 packets: 1 MiB, 1 MiB, 256 KiB = 21 dwords)
		a0 := st
		a1 := buf
		a2 = 64
		invoke sdma.init
		a0 := st
		movi @a1, 0x0000000120000000
		movi @a2, 0x0000000110000000
		movi @a3, 0x00240000
		invoke sdma.emit_copy_linear
		if rc ~= 1 then
			a0 = 6
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 21 then
			a0 = 7
			goto .fail
		end
		// Check packet 0: [1, 0xfffff, 0, 0x10000000, 1, 0x20000000, 1]
		t0:32 = mem32[buf + 0]
		if t0:32 ~= 1 then
			a0 = 8
			goto .fail
		end
		t0:32 = mem32[buf + 4]
		movi @t1:32, 0x000fffff
		if t0:32 ~= t1:32 then
			a0 = 9
			goto .fail
		end
		t0:32 = mem32[buf + 8]
		if t0:32 ~= 0 then
			a0 = 10
			goto .fail
		end
		t0:32 = mem32[buf + 12]
		movi @t1:32, 0x10000000
		if t0:32 ~= t1:32 then
			a0 = 11
			goto .fail
		end
		t0:32 = mem32[buf + 16]
		if t0:32 ~= 1 then
			a0 = 12
			goto .fail
		end
		t0:32 = mem32[buf + 20]
		movi @t1:32, 0x20000000
		if t0:32 ~= t1:32 then
			a0 = 13
			goto .fail
		end
		t0:32 = mem32[buf + 24]
		if t0:32 ~= 1 then
			a0 = 14
			goto .fail
		end
		// Check packet 2 (offset 14 dwords = 56 bytes): count = 0x3ffff, src_lo = 0x10200000, dst_lo = 0x20200000
		t0:32 = mem32[buf + 60]
		movi @t1:32, 0x0003ffff
		if t0:32 ~= t1:32 then
			a0 = 15
			goto .fail
		end
		t0:32 = mem32[buf + 68]
		movi @t1:32, 0x10200000
		if t0:32 ~= t1:32 then
			a0 = 16
			goto .fail
		end
		t0:32 = mem32[buf + 76]
		movi @t1:32, 0x20200000
		if t0:32 ~= t1:32 then
			a0 = 17
			goto .fail
		end

		// Test atomic rollback on capacity overflow (cap=10 dwords, 2 MiB needs 14 dwords)
		a0 := st
		a1 := buf
		a2 = 10
		invoke sdma.init
		a0 := st
		a1 = 1
		invoke sdma.emit_nop
		a0 := st
		movi @a1, 0x20000000
		movi @a2, 0x10000000
		movi @a3, 0x00200000
		invoke sdma.emit_copy_linear
		if rc ~= 0 then
			a0 = 18
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 1 then
			a0 = 19
			goto .fail
		end

		// Test emit_fill_u32: 4096 bytes -> 5 dwords: [(2<<30)|11, dst_lo, dst_hi, val, 4095]
		a0 := st
		a1 := buf
		a2 = 64
		invoke sdma.init
		a0 := st
		movi @a1, 0x0000000230001000
		movi @a2, 4096
		movi @a3:32, 0xcafebabe
		invoke sdma.emit_fill_u32
		if rc ~= 1 then
			a0 = 20
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 5 then
			a0 = 21
			goto .fail
		end
		t0:32 = mem32[buf + 0]
		movi @t1:32, 0x8000000b
		if t0:32 ~= t1:32 then
			a0 = 22
			goto .fail
		end
		t0:32 = mem32[buf + 4]
		movi @t1:32, 0x30001000
		if t0:32 ~= t1:32 then
			a0 = 23
			goto .fail
		end
		t0:32 = mem32[buf + 8]
		if t0:32 ~= 2 then
			a0 = 24
			goto .fail
		end
		t0:32 = mem32[buf + 12]
		movi @t1:32, 0xcafebabe
		if t0:32 ~= t1:32 then
			a0 = 25
			goto .fail
		end
		t0:32 = mem32[buf + 16]
		movi @t1:32, 4095
		if t0:32 ~= t1:32 then
			a0 = 26
			goto .fail
		end
		// Unaligned fill must fail
		a0 := st
		movi @a1, 0x30001002
		movi @a2, 4096
		movi @a3:32, 0x12345678
		invoke sdma.emit_fill_u32
		if rc ~= 0 then
			a0 = 27
			goto .fail
		end

		// Test emit_copy_2d: 13 dwords
		a0 := st
		a1 := buf
		a2 = 64
		invoke sdma.init
		movi @t0, 0x0000000140000000
		mem64[desc + sdma.AmdSdmaCopy2d.src_va] = t0
		movi @t0, 0x0000000150000000
		mem64[desc + sdma.AmdSdmaCopy2d.dst_va] = t0
		t0:32 = 13
		mem32[desc + sdma.AmdSdmaCopy2d.src_x] = t0:32
		t0:32 = 7
		mem32[desc + sdma.AmdSdmaCopy2d.src_y] = t0:32
		t0:32 = 128
		mem32[desc + sdma.AmdSdmaCopy2d.src_pitch] = t0:32
		t0:32 = 29
		mem32[desc + sdma.AmdSdmaCopy2d.dst_x] = t0:32
		t0:32 = 11
		mem32[desc + sdma.AmdSdmaCopy2d.dst_y] = t0:32
		t0:32 = 192
		mem32[desc + sdma.AmdSdmaCopy2d.dst_pitch] = t0:32
		t0:32 = 37
		mem32[desc + sdma.AmdSdmaCopy2d.width] = t0:32
		t0:32 = 19
		mem32[desc + sdma.AmdSdmaCopy2d.height] = t0:32
		t0:32 = 2
		mem32[desc + sdma.AmdSdmaCopy2d.element_log2] = t0:32
		a0 := st
		a1 := desc
		invoke sdma.emit_copy_2d
		if rc ~= 1 then
			a0 = 28
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 13 then
			a0 = 29
			goto .fail
		end
		t0:32 = mem32[buf + 0]
		movi @t1:32, (2 << 29) | (4 << 8) | 1
		if t0:32 ~= t1:32 then
			a0 = 30
			goto .fail
		end
		t0:32 = mem32[buf + 12]
		movi @t1:32, (7 << 16) | 13
		if t0:32 ~= t1:32 then
			a0 = 31
			goto .fail
		end
		t0:32 = mem32[buf + 16]
		movi @t1:32, 127 << 13
		if t0:32 ~= t1:32 then
			a0 = 32
			goto .fail
		end
		t0:32 = mem32[buf + 44]
		movi @t1:32, (18 << 16) | 36
		if t0:32 ~= t1:32 then
			a0 = 33
			goto .fail
		end

		// Test emit_timestamp + pad_end
		a0 := st
		movi @a1, 0x0000000360000008
		invoke sdma.emit_timestamp
		if rc ~= 1 then
			a0 = 34
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 16 then
			a0 = 35
			goto .fail
		end
		t0:32 = mem32[buf + 52]
		movi @t1:32, (2 << 8) | 13
		if t0:32 ~= t1:32 then
			a0 = 36
			goto .fail
		end
		// Already 8-dw aligned (16), pad_end stays at 16
		a0 := st
		invoke sdma.pad_end
		if rc ~= 1 then
			a0 = 37
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 16 then
			a0 = 38
			goto .fail
		end
		// Emit 1 more timestamp (19 dwords) -> pad_end pads to 24 dwords
		a0 := st
		movi @a1, 0x0000000360000010
		invoke sdma.emit_timestamp
		if rc ~= 1 then
			a0 = 39
			goto .fail
		end
		a0 := st
		invoke sdma.pad_end
		if rc ~= 1 then
			a0 = 40
			goto .fail
		end
		t0 = mem64[st + sdma.AmdSdmaStream.dwords]
		if t0 ~= 24 then
			a0 = 41
			goto .fail
		end
		// Unaligned timestamp must fail
		a0 := st
		movi @a1, 0x0000000360000004
		invoke sdma.emit_timestamp
		if rc ~= 0 then
			a0 = 42
			goto .fail
		end

		a0 = 0
		.fail:
		invoke proc.exit
	end

emit proc.text
emit sdma.text
align 4096
text_end:
stream_mem = text_end
desc_mem = stream_mem + 64
pkt_buf = desc_mem + 64
bss_end = pkt_buf + 1024
ASM

"$sap" build -t sysv_x64 "$tmp/offline_sdma.asm" -o "$tmp/offline_x64"
chmod +x "$tmp/offline_x64"
"$tmp/offline_x64"
"$sap" build -t aapcs64 "$tmp/offline_sdma.asm" -o "$tmp/offline_a64"
chmod +x "$tmp/offline_a64"
if ((A64_CAN_RUN)); then
	run_a64 "$tmp/offline_a64"
	echo 'PASS: dual-arch (sysv_x64 + aapcs64) SDMA v5.2 packet encoding verified'
else
	echo 'PASS: sysv_x64 SDMA v5.2 packet encoding verified (aapcs64 built cleanly)'
fi

((run)) || exit 0

# 3. Live dual-GPU SDMA v5.2 hardware verification + SDMA vs CP-DMA bandwidth benchmark
cat > "$tmp/probe.hydro" <<'HYDRO'
module_version 1, 0, 0
import "std/abi/drm.asm" as drm
import "std/gpu/types.asm" as gt
import "std/gpu/amd/sdma.hydro" as sdma
import "std/gpu/amd/pm4_regs.asm" as pm4r
import "std/gpu/backend/amd_drm.asm" as gpu
import "std/os/time.asm" as clock

const GUARD_BYTES: u64 = 2048
const GUARD_DW: usize = 512
const BUF_8M: u64 = 8388608
const BUF_8M_DW: usize = 2097152
const BENCH_ROUNDS: usize = 26

struct Report
	device_id:    u32
	dma_rings:    u32
	ring1_tested: u32
	_pad0:        u32
	ts0:          u64
	ts1:          u64
	ts2:          u64
	copy_times:   [52]u64
	fill_times:   [52]u64
end

region text

function submit_sdma_wait(dev: *gpu.GpuDevice, ib: *gt.GpuSlab, st: *sdma.AmdSdmaStream, ring: u32, elapsed: *u64): i32
	if sdma.pad_end(st) ~= 1 then return 101 end
	local cb: gt.GpuCmdBuf = { ib_gpu_va = ib.gpu_va, ib_cpu_va = ib.cpu_va, ib_cap_bytes = 32768, cursor_bytes = sdma.len_bytes(st), ..0 }
	local fence: gt.GpuFence
	local t0 = clock.clock_monotonic_ns()
	if gpu.submit_dma(dev, &cb, ring, &fence) ~= gt.GPU_OK then return 102 end
	if gpu.wait_fence(dev, &fence, drm.AMDGPU_TIMEOUT_INFINITE as u64) ~= gt.GPU_OK then return 103 end
	local t1 = clock.clock_monotonic_ns()
	if elapsed ~= (0 as *u64) then
		elapsed[0] = t1 - t0
	end
	return 0
end

function emit_cpdma_copy(buf: *u32, dst_va: u64, src_va: u64, bytes: u32): u64
	// 7-dword PKT3_DMA_DATA (compute ring, CP_SYNC | SRC_TC_L2 | DST_TC_L2) + 1 NOP pad = 8 dwords
	buf[0] = (3 << 30) | (5 << 16) | (pm4r.PKT3_DMA_DATA << 8) | (pm4r.PM4_SHADER_TYPE_COMPUTE << 1)
	buf[1] = pm4r.DMA_DATA_CP_SYNC | pm4r.DMA_DATA_SRC_TC_L2 | pm4r.DMA_DATA_DST_TC_L2
	buf[2] = (src_va & 0xffffffff) as u32
	buf[3] = (src_va >> 32) as u32
	buf[4] = (dst_va & 0xffffffff) as u32
	buf[5] = (dst_va >> 32) as u32
	buf[6] = bytes
	buf[7] = pm4r.PM4_PKT3_NOP_PAD
	return 32
end

function emit_cpdma_fill32(buf: *u32, dst_va: u64, bytes: u32, fill_val: u32): u64
	// 7-dword PKT3_DMA_DATA constant fill (compute ring, CP_SYNC | SRC_DATA | DST_TC_L2) + 1 NOP pad = 8 dwords
	buf[0] = (3 << 30) | (5 << 16) | (pm4r.PKT3_DMA_DATA << 8) | (pm4r.PM4_SHADER_TYPE_COMPUTE << 1)
	buf[1] = pm4r.DMA_DATA_CP_SYNC | pm4r.DMA_DATA_SRC_DATA | pm4r.DMA_DATA_DST_TC_L2
	buf[2] = fill_val
	buf[3] = 0
	buf[4] = (dst_va & 0xffffffff) as u32
	buf[5] = (dst_va >> 32) as u32
	buf[6] = bytes
	buf[7] = pm4r.PM4_PKT3_NOP_PAD
	return 32
end

function submit_cpdma_wait(dev: *gpu.GpuDevice, ib: *gt.GpuSlab, ib_bytes: u64, elapsed: *u64): i32
	local cb: gt.GpuCmdBuf = { ib_gpu_va = ib.gpu_va + 16384, ib_cpu_va = ib.cpu_va + 16384, ib_cap_bytes = 16384, cursor_bytes = ib_bytes, ..0 }
	local fence: gt.GpuFence
	local t0 = clock.clock_monotonic_ns()
	if gpu.submit_queue(dev, &cb, gt.GPU_QUEUE_COMPUTE, 0, &fence) ~= gt.GPU_OK then return 104 end
	if gpu.wait_fence(dev, &fence, drm.AMDGPU_TIMEOUT_INFINITE as u64) ~= gt.GPU_OK then return 105 end
	local t1 = clock.clock_monotonic_ns()
	if elapsed ~= (0 as *u64) then
		elapsed[0] = t1 - t0
	end
	return 0
end

export function run(path: u64, out_ptr: u64): i32
	local rep = out_ptr as *Report
	local dev: gpu.GpuDevice
	if gpu.dev_open_path(&dev, path) ~= gt.GPU_OK then return 10 end
	defer gpu.dev_close(&dev)

	local rings = gpu.dma_rings(&dev)
	if rings == 0 then return 11 end
	rep.device_id = dev.info.device_id
	rep.dma_rings = rings
	rep.ring1_tested = 0
	rep.ts0 = 0
	rep.ts1 = 0
	rep.ts2 = 0

	local mem_flags: u32 = gt.GPU_MEM_DEVICE_LOCAL | gt.GPU_MEM_HOST_VISIBLE
	local ib: gt.GpuSlab
	local buf_a: gt.GpuSlab
	local buf_b: gt.GpuSlab
	local surf_s: gt.GpuSlab
	local surf_d: gt.GpuSlab
	if gpu.slab_alloc(&dev, 65536, gt.GPU_MEM_HOST_VISIBLE, &ib) ~= gt.GPU_OK then return 12 end
	defer gpu.slab_free(&dev, &ib)
	if gpu.slab_alloc(&dev, BUF_8M + 4096, mem_flags, &buf_a) ~= gt.GPU_OK then return 13 end
	defer gpu.slab_free(&dev, &buf_a)
	if gpu.slab_alloc(&dev, BUF_8M + 4096, mem_flags, &buf_b) ~= gt.GPU_OK then return 14 end
	defer gpu.slab_free(&dev, &buf_b)
	if gpu.slab_alloc(&dev, 131072, mem_flags, &surf_s) ~= gt.GPU_OK then return 15 end
	defer gpu.slab_free(&dev, &surf_s)
	if gpu.slab_alloc(&dev, 131072, mem_flags, &surf_d) ~= gt.GPU_OK then return 16 end
	defer gpu.slab_free(&dev, &surf_d)

	local pa = buf_a.cpu_va as *u32
	local pb = buf_b.cpu_va as *u32
	local ts_cpu = (ib.cpu_va + 32768) as *u64
	local ts_va = ib.gpu_va + 32768
	local st: sdma.AmdSdmaStream
	local rc: i32 = 0

	// ---- Test 1a: emit_fill_u32 (4 KiB) ----
	pb[GUARD_DW - 1] = 0xa5a5a5a5
	for i in 0 ..< 1024 do
		pb[GUARD_DW + (i as usize)] = 0x11111111
	end
	pb[GUARD_DW + 1024] = 0xa5a5a5a5
	sdma.init(&st, ib.cpu_va as *u32, 8192)
	if sdma.emit_fill_u32(&st, buf_b.gpu_va + GUARD_BYTES, 4096, 0xcafebabe) ~= 1 then return 20 end
	rc = submit_sdma_wait(&dev, &ib, &st, 0, 0 as *u64)
	if rc ~= 0 then return 110 + (rc - 100) end
	if pb[GUARD_DW - 1] ~= 0xa5a5a5a5 or pb[GUARD_DW + 1024] ~= 0xa5a5a5a5 then return 21 end
	for i in 0 ..< 1024 do
		if pb[GUARD_DW + (i as usize)] ~= 0xcafebabe then return 22 end
	end

	// ---- Test 1b: emit_fill_u32 (4 MiB, 4 chunked packets) ----
	pb[GUARD_DW - 1] = 0x5a5a5a5a
	pb[GUARD_DW + 1048576] = 0x5a5a5a5a
	pb[GUARD_DW] = 0
	pb[GUARD_DW + 1048575] = 0
	sdma.init(&st, ib.cpu_va as *u32, 8192)
	if sdma.emit_fill_u32(&st, buf_b.gpu_va + GUARD_BYTES, 4194304, 0x13579bdf) ~= 1 then return 23 end
	rc = submit_sdma_wait(&dev, &ib, &st, 0, 0 as *u64)
	if rc ~= 0 then return 120 + (rc - 100) end
	if pb[GUARD_DW - 1] ~= 0x5a5a5a5a or pb[GUARD_DW + 1048576] ~= 0x5a5a5a5a then return 24 end
	for i in 0 ..< 1048576 do
		if pb[GUARD_DW + (i as usize)] ~= 0x13579bdf then return 25 end
	end

	// ---- Populate 8 MiB source pattern in buf_a ----
	for i in 0 ..< BUF_8M_DW do
		local x = ((i as u32) * 2654435761) ^ 0x5a3c19f7
		pa[GUARD_DW + i] = x
	end

	// ---- Test 2: emit_copy_linear (64 B, 64 KiB, 8 MiB multi-packet chunked) ----
	local sizes: [3]u64
	sizes[0] = 64
	sizes[1] = 65536
	sizes[2] = BUF_8M
	for s in 0 ..< 3 do
		local sz = sizes[s as usize]
		local dw = (sz >> 2) as usize
		pb[GUARD_DW - 1] = 0xdead0001
		pb[GUARD_DW + dw] = 0xdead0002
		pb[GUARD_DW] = 0
		pb[GUARD_DW + dw - 1] = 0
		sdma.init(&st, ib.cpu_va as *u32, 8192)
		if sdma.emit_copy_linear(&st, buf_b.gpu_va + GUARD_BYTES, buf_a.gpu_va + GUARD_BYTES, sz) ~= 1 then return 30 end
		rc = submit_sdma_wait(&dev, &ib, &st, 0, 0 as *u64)
		if rc ~= 0 then return 130 + (rc - 100) end
		if pb[GUARD_DW - 1] ~= 0xdead0001 or pb[GUARD_DW + dw] ~= 0xdead0002 then return 31 end
		for i in 0 ..< dw do
			if pb[GUARD_DW + i] ~= pa[GUARD_DW + i] then return 32 + (s as i32) end
		end
	end

	// ---- Test 3: emit_copy_2d (pitched 2D sub-window copy) ----
	local ps = surf_s.cpu_va as *u32
	local pd = surf_d.cpu_va as *u32
	for y in 0 ..< 64 do
		for x in 0 ..< 128 do
			ps[(y as usize) * 128 + (x as usize)] = ((y as u32) << 16) | (x as u32) | 0x80000000
		end
		for x in 0 ..< 192 do
			pd[(y as usize) * 192 + (x as usize)] = 0x55555555
		end
	end
	local desc: sdma.AmdSdmaCopy2d = { src_va = surf_s.gpu_va, dst_va = surf_d.gpu_va, src_x = 13, src_y = 7, src_pitch = 128, dst_x = 29, dst_y = 11, dst_pitch = 192, width = 37, height = 19, element_log2 = 2, _pad0 = 0 }
	sdma.init(&st, ib.cpu_va as *u32, 8192)
	if sdma.emit_copy_2d(&st, &desc) ~= 1 then return 40 end
	rc = submit_sdma_wait(&dev, &ib, &st, 0, 0 as *u64)
	if rc ~= 0 then return 140 + (rc - 100) end
	for y in 0 ..< 64 do
		for x in 0 ..< 192 do
			local got = pd[(y as usize) * 192 + (x as usize)]
			local inside = (x >= 29 and x < 66 and y >= 11 and y < 30)
			if inside then
				local sx = (x - 29 + 13) as u32
				local sy = (y - 11 + 7) as u32
				local exp = (sy << 16) | sx | 0x80000000
				if got ~= exp then return 41 end
			else
				if got ~= 0x55555555 then return 42 end
			end
		end
	end

	// ---- Test 4: emit_timestamp (monotonic nonzero GPU timestamps) ----
	ts_cpu[0] = 0
	ts_cpu[1] = 0
	sdma.init(&st, ib.cpu_va as *u32, 8192)
	if sdma.emit_timestamp(&st, ts_va) ~= 1 then return 50 end
	if sdma.emit_fill_u32(&st, buf_b.gpu_va + GUARD_BYTES, 65536, 0x11223344) ~= 1 then return 51 end
	if sdma.emit_timestamp(&st, ts_va + 8) ~= 1 then return 52 end
	rc = submit_sdma_wait(&dev, &ib, &st, 0, 0 as *u64)
	if rc ~= 0 then return 150 + (rc - 100) end
	rep.ts0 = ts_cpu[0]
	rep.ts1 = ts_cpu[1]
	if rep.ts0 == 0 or rep.ts1 == 0 or rep.ts1 < rep.ts0 then return 53 end

	// ---- Test 5: Ring 1 verification (on dual-ring GPUs such as RX 6700 XT) ----
	if (rings & 2) ~= 0 then
		ts_cpu[2] = 0
		pb[GUARD_DW] = 0
		pb[GUARD_DW + 16383] = 0
		sdma.init(&st, ib.cpu_va as *u32, 8192)
		if sdma.emit_fill_u32(&st, buf_b.gpu_va + GUARD_BYTES, 65536, 0xfacefeed) ~= 1 then return 60 end
		if sdma.emit_copy_linear(&st, buf_b.gpu_va + GUARD_BYTES, buf_a.gpu_va + GUARD_BYTES, 65536) ~= 1 then return 61 end
		if sdma.emit_timestamp(&st, ts_va + 16) ~= 1 then return 62 end
		rc = submit_sdma_wait(&dev, &ib, &st, 1, 0 as *u64)
		if rc ~= 0 then return 160 + (rc - 100) end
		for i in 0 ..< 16384 do
			if pb[GUARD_DW + (i as usize)] ~= pa[GUARD_DW + (i as usize)] then return 63 end
		end
		rep.ts2 = ts_cpu[2]
		if rep.ts2 == 0 or rep.ts2 < rep.ts1 then return 64 end
		rep.ring1_tested = 1
	end

	// ---- Test 6a: Paired 8 MiB Copy Benchmark (SDMA vs CP-DMA, 5 warmup + 21 measured) ----
	local elapsed: u64 = 0
	for r in 0 ..< BENCH_ROUNDS do
		for slot in 0 ..< 2 do
			local mode = ((r + (slot as usize)) & 1) as usize
			if mode == 0 then
				sdma.init(&st, ib.cpu_va as *u32, 8192)
				if sdma.emit_copy_linear(&st, buf_b.gpu_va + GUARD_BYTES, buf_a.gpu_va + GUARD_BYTES, BUF_8M) ~= 1 then return 70 end
				rc = submit_sdma_wait(&dev, &ib, &st, 0, &elapsed)
				if rc ~= 0 then return 170 + (rc - 100) end
			else
				local ib_bytes = emit_cpdma_copy((ib.cpu_va + 16384) as *u32, buf_b.gpu_va + GUARD_BYTES, buf_a.gpu_va + GUARD_BYTES, BUF_8M as u32)
				rc = submit_cpdma_wait(&dev, &ib, ib_bytes, &elapsed)
				if rc ~= 0 then return 175 + (rc - 104) end
			end
			rep.copy_times[r * 2 + mode] = elapsed
		end
	end
	// Verify final 8 MiB copy output bit-exact
	for i in 0 ..< BUF_8M_DW do
		if pb[GUARD_DW + i] ~= pa[GUARD_DW + i] then return 71 end
	end

	// ---- Test 6b: Paired 8 MiB Fill Benchmark (SDMA vs CP-DMA, 5 warmup + 21 measured) ----
	for r in 0 ..< BENCH_ROUNDS do
		for slot in 0 ..< 2 do
			local mode = ((r + (slot as usize)) & 1) as usize
			local pat: u32 = 0x24680000 | ((r as u32) << 4) | (mode as u32)
			if mode == 0 then
				sdma.init(&st, ib.cpu_va as *u32, 8192)
				if sdma.emit_fill_u32(&st, buf_b.gpu_va + GUARD_BYTES, BUF_8M, pat) ~= 1 then return 80 end
				rc = submit_sdma_wait(&dev, &ib, &st, 0, &elapsed)
				if rc ~= 0 then return 180 + (rc - 100) end
			else
				local ib_bytes = emit_cpdma_fill32((ib.cpu_va + 16384) as *u32, buf_b.gpu_va + GUARD_BYTES, BUF_8M as u32, pat)
				rc = submit_cpdma_wait(&dev, &ib, ib_bytes, &elapsed)
				if rc ~= 0 then return 185 + (rc - 104) end
			end
			rep.fill_times[r * 2 + mode] = elapsed
		end
	end
	// Verify final 8 MiB fill output bit-exact (last round r=25, slot=1 -> mode=(25+1)&1=0 -> pat=0x24680190)
	local last_pat: u32 = 0x24680000 | (((BENCH_ROUNDS - 1) as u32) << 4) | 0
	for i in 0 ..< BUF_8M_DW do
		if pb[GUARD_DW + i] ~= last_pat then return 83 end
	end

	return 0
end

end
HYDRO

"$hyd" compile -t portable --reproducible "$tmp/probe.hydro" -o "$tmp/probe.asm"

cat > "$tmp/host.asm" <<'ASM'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/proc.asm" as proc
import "std/os/io.asm" as io
import "std/os/time.asm" as clock
import "std/gpu/amd/sdma.hydro" as sdma
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu
import "std/gpu/backend/amd_drm.asm" as gpu
import "probe.asm" as probe

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	mov rdi, [rsp + 16]
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rc @ abi.ret0
		addr.near @a1, report
		invoke probe.run
		if rc == 0 then
			a0 = 1
			addr.near @a1, report
			movi @a2, probe.Report.SIZE
			invoke io.write_all
			if rc <s 0 then
				rc = 99
			else
				rc = 0
			end
		end
		a0 := rc
		invoke proc.exit
	end

emit mem.text
emit linux.text
emit proc.text
emit io.text
emit clock.text
emit sdma.text
emit amdgpu.text
emit gpu.core
emit gpu.gfx
emit probe.text
align 4096
text_end:
report = text_end
bss_end = report + 4096
ASM

"$sap" build -t sysv_x64 "$tmp/host.asm" -o "$tmp/host"
chmod +x "$tmp/host"

nodes=("${AMDGPU_RENDER_NODE:-/dev/dri/renderD128}")
if ((all)); then
	nodes=(/dev/dri/renderD128 /dev/dri/renderD129)
fi

klog_cmd=""
if dmesg >/dev/null 2>&1; then
	klog_cmd="dmesg"
elif journalctl -k -n 1 >/dev/null 2>&1; then
	klog_cmd="journalctl -k --no-pager"
fi
klog_before=""
if [ -n "$klog_cmd" ]; then
	klog_before=$($klog_cmd | grep -ciE 'amdgpu.*(fault|timeout|reset|hang|ring sdma)' || true)
fi

python3 - "$tmp/host" "${nodes[@]}" <<'PY'
import statistics
import struct
import subprocess
import sys

BYTES_8M = 8 * 1024 * 1024
FMT = '<IIIIQQQ52Q52Q'
EXPECTED_LEN = struct.calcsize(FMT)

def run_node(node):
    p = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE)
    if p.returncode != 0:
        raise ValueError(f'probe failed with exit code {p.returncode}')
    if len(p.stdout) != EXPECTED_LEN:
        raise ValueError(f'unexpected report size {len(p.stdout)} != {EXPECTED_LEN}')
    vals = struct.unpack(FMT, p.stdout)
    dev_id, dma_rings, ring1_tested, _pad, ts0, ts1, ts2 = vals[:7]
    copy_raw = vals[7:7 + 52]
    fill_raw = vals[7 + 52:7 + 104]
    copy_pairs = [(copy_raw[i * 2], copy_raw[i * 2 + 1]) for i in range(5, 26)]
    fill_pairs = [(fill_raw[i * 2], fill_raw[i * 2 + 1]) for i in range(5, 26)]

    sdma_copy_ns = statistics.median(a for a, _ in copy_pairs)
    cp_copy_ns = statistics.median(b for _, b in copy_pairs)
    sdma_fill_ns = statistics.median(a for a, _ in fill_pairs)
    cp_fill_ns = statistics.median(b for _, b in fill_pairs)

    sdma_copy_gbs = BYTES_8M / sdma_copy_ns
    cp_copy_gbs = BYTES_8M / cp_copy_ns
    sdma_fill_gbs = BYTES_8M / sdma_fill_ns
    cp_fill_gbs = BYTES_8M / cp_fill_ns

    ring_count = bin(dma_rings).count('1')
    print(f'{node} (dev=0x{dev_id:04x}): AMDGPU_HW_IP_DMA available_rings=0x{dma_rings:x} ({ring_count} rings), ring1_verified={bool(ring1_tested)}')
    print(f'  timestamps: ts0={ts0}, ts1={ts1} (+{ts1 - ts0} ticks)' + (f', ts2(ring1)={ts2}' if ring1_tested else ''))
    print(f'  8 MiB Copy (21 paired rounds): SDMA {sdma_copy_ns/1000:.2f} us ({sdma_copy_gbs:.2f} GB/s) vs CP-DMA {cp_copy_ns/1000:.2f} us ({cp_copy_gbs:.2f} GB/s) [{cp_copy_ns/sdma_copy_ns:.2f}x]')
    print(f'  8 MiB Fill (21 paired rounds): SDMA {sdma_fill_ns/1000:.2f} us ({sdma_fill_gbs:.2f} GB/s) vs CP-DMA {cp_fill_ns/1000:.2f} us ({cp_fill_gbs:.2f} GB/s) [{cp_fill_ns/sdma_fill_ns:.2f}x]')
    print(f'  PASS: fill_u32 (4 KiB, 4 MiB), copy_linear (64 B, 64 KiB, 8 MiB), copy_2d (37x19 pitched), timestamp, ring1={bool(ring1_tested)}')

failed = False
for node in sys.argv[2:]:
    try:
        run_node(node)
    except Exception as e:
        print(f'{node}: FAIL {e}', file=sys.stderr)
        failed = True
sys.exit(1 if failed else 0)
PY

if [ -n "$klog_before" ]; then
	klog_after=$($klog_cmd | grep -ciE 'amdgpu.*(fault|timeout|reset|hang|ring sdma)' || true)
	if ((klog_after > klog_before)); then
		echo "FAIL: new amdgpu faults/timeouts in kernel log ($klog_before -> $klog_after)" >&2
		$klog_cmd | grep -iE 'amdgpu.*(fault|timeout|reset|hang|ring sdma)' | tail -n 10 >&2
		exit 1
	fi
	echo "PASS: kernel log zero new amdgpu GPU faults ($klog_after total historical)"
fi
