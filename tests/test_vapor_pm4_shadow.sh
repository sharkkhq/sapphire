#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_vapor_pm4_shadow.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import, Layer-1 Freestanding & 6-ABI Proof ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/gpu/amd/pm4_verify.hydro" as pm4v
EOF

for target in sysv_x64 aapcs64 win64_x64 darwin_a64; do
	"$KY" build --target "$target" "$TMP/imp.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

if sed 's|//.*||' "$ROOT/std/gpu/amd/pm4_verify.hydro" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: std/gpu/amd/pm4_verify.hydro must have 0 syscall instructions (Layer-1 freestanding)"
	exit 1
fi

"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/gpu/amd/pm4_verify.hydro" >/dev/null
echo "PASS: 0-byte import (4 targets), 0 syscalls, and 6-ABI pin-safe contract/lint/fmt PROVEN."

echo "=== 2. Dual-Arch Hydro Negative-Proof Suite (sysv_x64 + QEMU aapcs64) ==="
cat > "$TMP/pm4v_neg.hydro" <<'EOF'
module_version 1, 0, 0

import "std/gpu/amd/pm4_verify.hydro" as pm4v
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d

const IB_VA: u64       = 0x0000000100000000
const VS_VA: u64       = 0x0000000100200000
const PS_VA: u64       = 0x0000000100210000
const CS_VA: u64       = 0x0000000100220000
const VB_VA: u64       = 0x0000000100300000
const IDX_VA: u64      = 0x0000000100310000
const IND_VA: u64      = 0x0000000100320000
const TS_VA: u64       = 0x0000000100330000
const CS_BUF_VA: u64   = 0x0000000100340000
const COLOR_VA: u64    = 0x0000000101000000
const DEPTH_VA: u64    = 0x0000000102000000

struct Pm4Buf
	base: *u32
	dw: u32
	cap: u32
end

region text

function hash_mix(acc: u64, val: u64): u64
	local x = (acc ^ (val + 0x9e3779b97f4a7c15)) * 0xbf58476d1ce4e5b9
	x = (x ^ (x >> 30)) * 0x94d049bb133111eb
	return x ^ (x >> 31)
end

function hash_err(acc: u64, rc: i32, e: *const pm4v.Pm4VerifyError): u64
	local h = hash_mix(acc, rc as u64)
	h = hash_mix(h, e.code as u64)
	h = hash_mix(h, ((e.dword_idx as u64) << 32) | (e.opcode as u64))
	h = hash_mix(h, e.aux as u64)
	h = hash_mix(h, e.bad_va)
	return h
end

function pkt3_hdr(op: u32, payload_cnt: u32, shader_type: u32): u32
	local cnt: u32 = 0x3fff
	if payload_cnt ~= 0 then
		cnt = (payload_cnt - 1) & 0x3fff
	end
	return (3 << 30) | (cnt << 16) | ((op & 0xff) << 8) | ((shader_type & 1) << 1)
end

function pb_reset(pb: *Pm4Buf, ptr: *u32, cap_dw: u32)
	pb.base = ptr
	pb.dw = 0
	pb.cap = cap_dw
end

function pb_push(pb: *Pm4Buf, w: u32)
	if pb.dw < pb.cap then
		pb.base[pb.dw] = w
		pb.dw = pb.dw + 1
	end
end

function pb_set_sh1(pb: *Pm4Buf, reg: u32, val: u32, sh_type: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_SET_SH_REG, 2, sh_type))
	pb_push(pb, (reg - apm4r.SI_SH_REG_OFFSET) >> 2)
	pb_push(pb, val)
end

function pb_set_sh2(pb: *Pm4Buf, reg: u32, lo: u32, hi: u32, sh_type: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_SET_SH_REG, 3, sh_type))
	pb_push(pb, (reg - apm4r.SI_SH_REG_OFFSET) >> 2)
	pb_push(pb, lo)
	pb_push(pb, hi)
end

function pb_set_ctx1(pb: *Pm4Buf, reg: u32, val: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_SET_CONTEXT_REG, 2, 0))
	pb_push(pb, (reg - apm4r.SI_CONTEXT_REG_OFFSET) >> 2)
	pb_push(pb, val)
end

function pb_set_uconfig1(pb: *Pm4Buf, reg: u32, val: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_SET_UCONFIG_REG, 2, 0))
	pb_push(pb, (reg - apm4r.CIK_UCONFIG_REG_OFFSET) >> 2)
	pb_push(pb, val)
end

function pb_dma_fill32(pb: *Pm4Buf, dst_va: u64, fill_val: u32, byte_cnt: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_DMA_DATA, 6, 0))
	pb_push(pb, apm4r.DMA_DATA_ENGINE_ME | apm4r.DMA_DATA_DST_MC | apm4r.DMA_DATA_SRC_DATA | apm4r.DMA_DATA_CP_SYNC)
	pb_push(pb, fill_val)
	pb_push(pb, 0)
	pb_push(pb, (dst_va & 0xffffffff) as u32)
	pb_push(pb, (dst_va >> 32) as u32)
	pb_push(pb, byte_cnt & 0x03ffffff)
end

function pb_release_mem(pb: *Pm4Buf, ev: u32, data_sel: u32, addr: u64, sh_type: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_RELEASE_MEM, 7, sh_type))
	pb_push(pb, (ev & 0x3f) | (apm4r.EVENT_INDEX_EOP << 8) | apm4r.RELEASE_MEM_GL2_WB | apm4r.RELEASE_MEM_GL2_INV)
	pb_push(pb, data_sel)
	pb_push(pb, (addr & 0xffffffff) as u32)
	pb_push(pb, (addr >> 32) as u32)
	pb_push(pb, 0)
	pb_push(pb, 0)
	pb_push(pb, 0)
end

function pb_emit_gfx_state(pb: *Pm4Buf, depth_va: u64, vs_rsrc3: u32, include_idx_type: u32)
	// Context control + clear state
	pb_push(pb, pkt3_hdr(apm4r.PKT3_CONTEXT_CONTROL, 2, 0))
	pb_push(pb, 0x80000000)
	pb_push(pb, 0x80000000)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_CLEAR_STATE, 1, 0))
	pb_push(pb, 0)

	// VS shader PC + RSRC1..3 + user data (vb_va, stride=32)
	pb_set_sh2(pb, ag3d.SPI_SHADER_PGM_LO_VS, ((VS_VA >> 8) & 0xffffffff) as u32, ((VS_VA >> 40) & 0xff) as u32, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_PGM_RSRC1_VS, 0x00200004, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_PGM_RSRC2_VS, 0x00000006, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_PGM_RSRC3_VS, vs_rsrc3, 0)
	pb_set_sh2(pb, ag3d.SPI_SHADER_USER_DATA_VS_0, (VB_VA & 0xffffffff) as u32, (VB_VA >> 32) as u32, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_USER_DATA_VS_0 + 8, 32, 0)

	// PS shader PC + RSRC1..3
	pb_set_sh2(pb, ag3d.SPI_SHADER_PGM_LO_PS, ((PS_VA >> 8) & 0xffffffff) as u32, ((PS_VA >> 40) & 0xff) as u32, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_PGM_RSRC1_PS, 0x00200004, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_PGM_RSRC2_PS, 0x0000000c, 0)
	pb_set_sh1(pb, ag3d.SPI_SHADER_PGM_RSRC3_PS, 0x0000ffff, 0)

	// Color MRT0: 1280x720 linear RGBA8
	pb_set_ctx1(pb, ag3d.CB_TARGET_MASK, 0xf)
	pb_set_ctx1(pb, ag3d.CB_COLOR_CONTROL, (ag3d.CB_NORMAL << 4) | (0xcc << 16))
	pb_set_ctx1(pb, ag3d.CB_COLOR0_BASE, ((COLOR_VA >> 8) & 0xffffffff) as u32)
	pb_set_ctx1(pb, ag3d.CB_COLOR0_BASE_EXT, ((COLOR_VA >> 40) & 0xff) as u32)
	pb_set_ctx1(pb, ag3d.CB_COLOR0_INFO, (ag3d.COLOR_8_8_8_8 << 2))
	pb_set_ctx1(pb, ag3d.CB_COLOR0_ATTRIB2, ((1280 - 1) << 14) | (720 - 1))

	// Depth Z32F: 1280x720 SW_64KB_Z
	pb_set_ctx1(pb, ag3d.DB_DEPTH_CONTROL, ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK | ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK)
	pb_set_ctx1(pb, ag3d.DB_Z_INFO, 3 | (apm4r.ADDR_SW_64KB_Z << 4))
	pb_set_ctx1(pb, ag3d.DB_DEPTH_SIZE_XY, (1280 - 1) | ((720 - 1) << 16))
	pb_set_ctx1(pb, ag3d.DB_Z_READ_BASE, ((depth_va >> 8) & 0xffffffff) as u32)
	pb_set_ctx1(pb, ag3d.DB_Z_READ_BASE_HI, ((depth_va >> 40) & 0xff) as u32)
	pb_set_ctx1(pb, ag3d.DB_Z_WRITE_BASE, ((depth_va >> 8) & 0xffffffff) as u32)
	pb_set_ctx1(pb, ag3d.DB_Z_WRITE_BASE_HI, ((depth_va >> 40) & 0xff) as u32)

	// NUM_INSTANCES = 1 + optional INDEX_TYPE
	pb_push(pb, pkt3_hdr(apm4r.PKT3_NUM_INSTANCES, 1, 0))
	pb_push(pb, 1)
	if include_idx_type ~= 0 then
		pb_push(pb, pkt3_hdr(apm4r.PKT3_INDEX_TYPE, 1, 0))
		pb_push(pb, apm4r.VGT_INDEX_16)
	end
end

function pb_draw_index2(pb: *Pm4Buf, idx_va: u64, count: u32)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_DRAW_INDEX_2, 5, 0))
	pb_push(pb, count)
	pb_push(pb, (idx_va & 0xffffffff) as u32)
	pb_push(pb, (idx_va >> 32) as u32)
	pb_push(pb, count)
	pb_push(pb, apm4r.DI_SRC_SEL_DMA)
end

function pb_emit_compute_pass(pb: *Pm4Buf, sh_type: u32)
	pb_set_sh2(pb, ag10r.COMPUTE_PGM_LO, ((CS_VA >> 8) & 0xffffffff) as u32, ((CS_VA >> 40) & 0xff) as u32, sh_type)
	pb_set_sh1(pb, ag10r.COMPUTE_PGM_RSRC1, 0x00200004, sh_type)
	pb_set_sh1(pb, ag10r.COMPUTE_PGM_RSRC2, 0x00000010, sh_type)
	pb_set_sh1(pb, ag10r.COMPUTE_NUM_THREAD_X, 64, sh_type)
	pb_set_sh1(pb, ag10r.COMPUTE_NUM_THREAD_Y, 1, sh_type)
	pb_set_sh1(pb, ag10r.COMPUTE_NUM_THREAD_Z, 1, sh_type)
	pb_set_sh2(pb, ag10r.COMPUTE_USER_DATA_0, (CS_BUF_VA & 0xffffffff) as u32, (CS_BUF_VA >> 32) as u32, sh_type)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_DISPATCH_DIRECT, 4, sh_type))
	pb_push(pb, 8)
	pb_push(pb, 1)
	pb_push(pb, 1)
	pb_push(pb, ag10r.COMPUTE_DISPATCH_INITIATOR_COMPUTE_SHADER_EN_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_CS_W32_EN_MASK)
	pb_push(pb, pkt3_hdr(apm4r.PKT3_EVENT_WRITE, 1, sh_type))
	pb_push(pb, ag10r.CS_PARTIAL_FLUSH | (apm4r.EVENT_INDEX_PARTIAL_FLUSH << 8))
end

function setup_base_mmu(mmu: *pm4v.Pm4MmuTable, ents: *pm4v.Pm4MmuEntry, cap: u32, depth_bytes: u64): i32
	if pm4v.mmu_init(mmu, ents, cap) ~= pm4v.PM4_OK then return -1 end
	if pm4v.mmu_map(mmu, IB_VA, 1048576) ~= pm4v.PM4_OK then return -2 end
	if pm4v.mmu_map(mmu, VS_VA, 4096) ~= pm4v.PM4_OK then return -3 end
	if pm4v.mmu_map(mmu, PS_VA, 4096) ~= pm4v.PM4_OK then return -4 end
	if pm4v.mmu_map(mmu, CS_VA, 4096) ~= pm4v.PM4_OK then return -5 end
	if pm4v.mmu_map(mmu, VB_VA, 65536) ~= pm4v.PM4_OK then return -6 end
	if pm4v.mmu_map(mmu, IDX_VA, 65536) ~= pm4v.PM4_OK then return -7 end
	if pm4v.mmu_map(mmu, IND_VA, 4096) ~= pm4v.PM4_OK then return -8 end
	if pm4v.mmu_map(mmu, TS_VA, 4096) ~= pm4v.PM4_OK then return -9 end
	if pm4v.mmu_map(mmu, CS_BUF_VA, 65536) ~= pm4v.PM4_OK then return -10 end
	if pm4v.mmu_map(mmu, COLOR_VA, 3686400) ~= pm4v.PM4_OK then return -11 end
	if pm4v.mmu_map(mmu, DEPTH_VA, depth_bytes) ~= pm4v.PM4_OK then return -12 end
	return 0
end

function check_layout(bpp: u32, sw: u32, w: u32, h: u32, exp_p: u64, exp_sz: u64): (i32, u64)
	local p, sz = pm4v.surface_layout(bpp, sw, w, h)
	if p ~= exp_p or sz ~= exp_sz then
		return 1, 0
	end
	return 0, p ^ sz
end

export function run_neg_suite(ib_raw: *u32): (i32, u64)
	local h: u64 = 0x5AD0F00D12345678

	// ---- A. surface_layout across adversarial non-128 resolutions & invalid dims ----
	local e1, v1 = check_layout(4, pm4v.SW_LINEAR, 64, 64, 256, 16384)
	if e1 ~= 0 then return 1, 0 end
	h = hash_mix(h, v1)

	local e2, v2 = check_layout(4, pm4v.SW_64KB_Z, 64, 64, 512, 65536)
	if e2 ~= 0 then return 2, 0 end
	h = hash_mix(h, v2)

	local e3, v3 = check_layout(4, pm4v.SW_LINEAR, 128, 100, 512, 51200)
	if e3 ~= 0 then return 3, 0 end
	local e4, v4 = check_layout(4, pm4v.SW_64KB_Z, 128, 100, 512, 65536)
	if e4 ~= 0 then return 4, 0 end
	h = hash_mix(h, v3 ^ v4)

	local e5, v5 = check_layout(4, pm4v.SW_LINEAR, 1280, 720, 5120, 3686400)
	if e5 ~= 0 then return 5, 0 end
	local e6, v6 = check_layout(4, pm4v.SW_64KB_Z, 1280, 720, 5120, 3932160)
	if e6 ~= 0 then return 6, 0 end
	h = hash_mix(h, v5 ^ v6)

	local e7, v7 = check_layout(4, pm4v.SW_LINEAR, 1920, 1080, 7680, 8294400)
	if e7 ~= 0 then return 7, 0 end
	local e8, v8 = check_layout(4, pm4v.SW_64KB_Z, 1920, 1080, 7680, 8847360)
	if e8 ~= 0 then return 8, 0 end
	h = hash_mix(h, v7 ^ v8)

	local e9, v9 = check_layout(4, pm4v.SW_LINEAR, 3840, 2160, 15360, 33177600)
	if e9 ~= 0 then return 9, 0 end
	local e10, v10 = check_layout(4, pm4v.SW_64KB_Z, 3840, 2160, 15360, 33423360)
	if e10 ~= 0 then return 10, 0 end
	h = hash_mix(h, v9 ^ v10)

	// Invalid dims: 0x10 and 20000x10
	local e11, _ = check_layout(4, pm4v.SW_LINEAR, 0, 10, 0, 0)
	if e11 ~= 0 then return 11, 0 end
	local e12, _ = check_layout(4, pm4v.SW_64KB_Z, 20000, 10, 0, 0)
	if e12 ~= 0 then return 12, 0 end

	// ---- B. MMU sorted insert, overlap, wraparound, >48-bit VA, overflow-proof lookup, UAF ----
	local ents: [32]pm4v.Pm4MmuEntry
	local mmu: pm4v.Pm4MmuTable
	if pm4v.mmu_init(&mmu, &ents[0], 32) ~= pm4v.PM4_OK then return 13, 0 end

	// Out-of-order inserts must stay sorted
	if pm4v.mmu_map(&mmu, 0x300000, 0x10000) ~= pm4v.PM4_OK then return 14, 0 end
	if pm4v.mmu_map(&mmu, 0x100000, 0x10000) ~= pm4v.PM4_OK then return 15, 0 end
	if pm4v.mmu_map(&mmu, 0x200000, 0x10000) ~= pm4v.PM4_OK then return 16, 0 end
	if ents[0].base_va ~= 0x100000 or ents[1].base_va ~= 0x200000 or ents[2].base_va ~= 0x300000 then
		return 17, 0
	end

	// Overlap rejection
	if pm4v.mmu_map(&mmu, 0x108000, 0x10000) ~= pm4v.PM4_ERR_OVERLAP then return 18, 0 end
	if pm4v.mmu_map(&mmu, 0x1f8000, 0x10000) ~= pm4v.PM4_ERR_OVERLAP then return 19, 0 end

	// u64 wraparound & >48-bit VA rejection
	if pm4v.mmu_map(&mmu, 0xFFFFFFFFFFFFF000, 0x2000) ~= pm4v.PM4_ERR_INVALID then return 20, 0 end
	if pm4v.mmu_map(&mmu, (1 as u64) << 49, 4096) ~= pm4v.PM4_ERR_INVALID then return 21, 0 end

	// Overflow-proof mmu_lookup
	local rem = pm4v.mmu_lookup(&mmu, 0x100000 + 16, 0xFFFFFFFFFFFFFFF0, 0)
	if rem ~= 0 then return 22, 0 end
	rem = pm4v.mmu_lookup(&mmu, 0x100000 + 16, 64, 15)
	if rem ~= (0x10000 - 16) then return 23, 0 end
	h = hash_mix(h, rem)

	// Unmap tombstone / UAF
	if pm4v.mmu_unmap(&mmu, 0x200000) ~= pm4v.PM4_OK then return 24, 0 end
	if pm4v.mmu_lookup(&mmu, 0x200000, 4, 0) ~= 0 then return 25, 0 end
	if pm4v.mmu_unmap(&mmu, 0x200000) ~= pm4v.PM4_ERR_NOT_FOUND then return 26, 0 end

	// ---- C. All 13 PM4 Verifier Crash & Security Classes ----
	local pb: Pm4Buf
	local desc: pm4v.Pm4VerifyDesc
	local err: pm4v.Pm4VerifyError
	local rc: i32 = 0

	// Class 1: Valid minimal GFX pass (0xffff1000 1-dw NOP pad, RELEASE_MEM(DISCARD) addr=0, 1280x720 D32F clear + DRAW_INDEX_2)
	if setup_base_mmu(&mmu, &ents[0], 32, 3932160) ~= 0 then return 30, 0 end
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA, 0x0000ffff, 1)
	pb_dma_fill32(&pb, DEPTH_VA, 0x3f800000, 3932160)
	pb_draw_index2(&pb, IDX_VA, 36)
	pb_release_mem(&pb, ag10r.CACHE_FLUSH_AND_INV_TS_EVENT, apm4r.EOP_DATA_SEL_DISCARD, 0, 0)
	pb_push(&pb, apm4r.PM4_PKT3_NOP_PAD)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_OK then return 31, 0 end
	h = hash_err(h, rc, &err)

	// Class 2: Valid minimal Compute MEC pass (SET_SH_REG 0xb800..0xb91c, DISPATCH_DIRECT, CS_PARTIAL_FLUSH, RELEASE_MEM(TS))
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_compute_pass(&pb, 1)
	pb_release_mem(&pb, ag10r.BOTTOM_OF_PIPE_TS, apm4r.EOP_DATA_SEL_TIMESTAMP | apm4r.EOP_DST_SEL_MEM, TS_VA, 1)
	pb_push(&pb, apm4r.PM4_PKT3_NOP_PAD)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_COMPUTE, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_OK then return 32, 0 end
	h = hash_err(h, rc, &err)

	// Class 3: MEC Compute-ring violation: PKT3_PFP_SYNC_ME on QUEUE_COMPUTE -> PM4_ERR_RING_VIOL
	pb_reset(&pb, ib_raw, 4096)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_PFP_SYNC_ME, 1, 0))
	pb_push(&pb, 0)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_COMPUTE, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_RING_VIOL then return 33, 0 end
	h = hash_err(h, rc, &err)

	// Class 4: MEC SET_SH_REG targeting VS (0xb120) on QUEUE_COMPUTE -> PM4_ERR_RING_VIOL
	pb_reset(&pb, ib_raw, 4096)
	pb_set_sh1(&pb, 0xb120, 0x1234, 1)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_COMPUTE, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_RING_VIOL or err.aux ~= 0xb120 then return 34, 0 end
	h = hash_err(h, rc, &err)

	// Class 5: 1280x720 D32F CP-DMA BO Overrun (old buggy 3,735,552 B BO vs 3,932,160 B) -> PM4_ERR_MMU_BOUNDS + exact err.bad_va
	if setup_base_mmu(&mmu, &ents[0], 32, 3735552) ~= 0 then return 35, 0 end
	pb_reset(&pb, ib_raw, 4096)
	pb_dma_fill32(&pb, DEPTH_VA, 0x3f800000, 3932160)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_MMU_BOUNDS or err.bad_va ~= DEPTH_VA then return 36, 0 end
	h = hash_err(h, rc, &err)

	// Restore valid 3,932,160 B D32F BO for subsequent classes
	if setup_base_mmu(&mmu, &ents[0], 32, 3932160) ~= 0 then return 37, 0 end

	// Class 6: Corrupted 0x3f800000 (1.0f) and 0x00000000 headers -> PM4_ERR_BAD_HEADER
	pb_reset(&pb, ib_raw, 4096)
	pb_push(&pb, 0x3f800000)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_BAD_HEADER or err.opcode ~= 0x3f800000 then return 38, 0 end
	h = hash_err(h, rc, &err)

	pb_reset(&pb, ib_raw, 4096)
	pb_push(&pb, 0x00000000)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_BAD_HEADER or err.opcode ~= 0 then return 39, 0 end
	h = hash_err(h, rc, &err)

	// Class 7: Privileged GRBM_GFX_INDEX (0x30800) UCONFIG write -> PM4_ERR_BAD_REG
	pb_reset(&pb, ib_raw, 4096)
	pb_set_uconfig1(&pb, 0x30800, 0xe0000000)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_BAD_REG or err.aux ~= 0x30800 then return 40, 0 end
	h = hash_err(h, rc, &err)

	// Class 8: Privileged SPI_SHADER_PGM_RSRC1_VS.PRIV=1 (1 << 20) & PKT3_WRITE_DATA DST_SEL=0 -> PM4_ERR_PRIV_BIT
	pb_reset(&pb, ib_raw, 4096)
	pb_set_sh1(&pb, ag3d.SPI_SHADER_PGM_RSRC1_VS, 1 << 20, 0)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_PRIV_BIT then return 41, 0 end
	h = hash_err(h, rc, &err)

	pb_reset(&pb, ib_raw, 4096)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_WRITE_DATA, 4, 0))
	pb_push(&pb, 0) // DST_SEL = 0 (raw MMIO!)
	pb_push(&pb, 0x00008000)
	pb_push(&pb, 0)
	pb_push(&pb, 0xdeadbeef)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_PRIV_BIT then return 42, 0 end
	h = hash_err(h, rc, &err)

	// Class 9: SPI_SHADER_PGM_RSRC3_VS.CU_EN == 0 SPI hang -> PM4_ERR_HANG_TRAP
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA, 0, 1)
	pb_draw_index2(&pb, IDX_VA, 36)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_HANG_TRAP then return 43, 0 end
	h = hash_err(h, rc, &err)

	// Class 10: Unaligned DB_Z_READ_BASE (not 64 KiB aligned) -> PM4_ERR_MMU_BOUNDS
	// Map a slightly larger BO so only the 64 KiB alignment check fails!
	if setup_base_mmu(&mmu, &ents[0], 32, 3932160 + 65536) ~= 0 then return 44, 0 end
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA + 256, 0x0000ffff, 1)
	pb_draw_index2(&pb, IDX_VA, 36)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_MMU_BOUNDS or err.bad_va ~= (DEPTH_VA + 256) then return 45, 0 end
	h = hash_err(h, rc, &err)

	// Class 11: GPU Use-After-Free (mmu_unmap index buffer then DRAW_INDEX_2) -> PM4_ERR_MMU_BOUNDS
	if setup_base_mmu(&mmu, &ents[0], 32, 3932160) ~= 0 then return 46, 0 end
	if pm4v.mmu_unmap(&mmu, IDX_VA) ~= pm4v.PM4_OK then return 47, 0 end
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA, 0x0000ffff, 1)
	pb_draw_index2(&pb, IDX_VA, 36)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_MMU_BOUNDS or err.bad_va ~= IDX_VA then return 48, 0 end
	h = hash_err(h, rc, &err)

	// Restore full MMU
	if setup_base_mmu(&mmu, &ents[0], 32, 3932160) ~= 0 then return 49, 0 end

	// Class 12: IB > 1 MiB (1048580 B) -> PM4_ERR_IB_SIZE, and truncated packet -> PM4_ERR_TRUNCATED
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = 0, ib_bytes = 1048580, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_IB_SIZE then return 50, 0 end
	h = hash_err(h, rc, &err)

	pb_reset(&pb, ib_raw, 4096)
	// Header claims 5 payload dwords (6 total), but IB only has 3 dwords (12 bytes)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_DRAW_INDEX_2, 5, 0))
	pb_push(&pb, 36)
	pb_push(&pb, 0)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = 12, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_TRUNCATED then return 51, 0 end
	h = hash_err(h, rc, &err)

	// Class 13a: DRAW_INDEX_2 without prior PKT3_INDEX_TYPE -> PM4_ERR_STATE
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA, 0x0000ffff, 0)
	pb_draw_index2(&pb, IDX_VA, 36)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_STATE then return 52, 0 end
	h = hash_err(h, rc, &err)

	// Class 13b: Same-IB DISPATCH_DIRECT -> DRAW_INDEX_INDIRECT without PFP_SYNC_ME -> PM4_ERR_HAZARD
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA, 0x0000ffff, 1)
	pb_emit_compute_pass(&pb, 0)
	// Bind INDEX_BASE + SET_BASE(1) then DRAW_INDEX_INDIRECT without PKT3_PFP_SYNC_ME!
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_INDEX_BASE, 2, 0))
	pb_push(&pb, (IDX_VA & 0xffffffff) as u32)
	pb_push(&pb, (IDX_VA >> 32) as u32)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_SET_BASE, 3, 0))
	pb_push(&pb, 1)
	pb_push(&pb, (IND_VA & 0xffffffff) as u32)
	pb_push(&pb, (IND_VA >> 32) as u32)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_DRAW_INDEX_INDIRECT, 4, 0))
	pb_push(&pb, 0)
	pb_push(&pb, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2)
	pb_push(&pb, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 28) - apm4r.SI_SH_REG_OFFSET) >> 2)
	pb_push(&pb, apm4r.DI_SRC_SEL_DMA)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_ERR_HAZARD then return 53, 0 end
	h = hash_err(h, rc, &err)

	// Also prove inserting PFP_SYNC_ME cures the hazard -> PM4_OK!
	pb_reset(&pb, ib_raw, 4096)
	pb_emit_gfx_state(&pb, DEPTH_VA, 0x0000ffff, 1)
	pb_emit_compute_pass(&pb, 0)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_PFP_SYNC_ME, 1, 0))
	pb_push(&pb, 0)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_INDEX_BASE, 2, 0))
	pb_push(&pb, (IDX_VA & 0xffffffff) as u32)
	pb_push(&pb, (IDX_VA >> 32) as u32)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_SET_BASE, 3, 0))
	pb_push(&pb, 1)
	pb_push(&pb, (IND_VA & 0xffffffff) as u32)
	pb_push(&pb, (IND_VA >> 32) as u32)
	pb_push(&pb, pkt3_hdr(apm4r.PKT3_DRAW_INDEX_INDIRECT, 4, 0))
	pb_push(&pb, 0)
	pb_push(&pb, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 24) - apm4r.SI_SH_REG_OFFSET) >> 2)
	pb_push(&pb, ((ag3d.SPI_SHADER_USER_DATA_VS_0 + 28) - apm4r.SI_SH_REG_OFFSET) >> 2)
	pb_push(&pb, apm4r.DI_SRC_SEL_DMA)
	desc = { ib_cpu_va = ib_raw as u64, ib_gpu_va = IB_VA, ib_bytes = (pb.dw as u64) * 4, queue = pm4v.QUEUE_GFX, flags = 0 }
	rc = pm4v.verify_ib(&mmu, &desc, &err)
	if rc ~= pm4v.PM4_OK then return 54, 0 end
	h = hash_err(h, rc, &err)

	return 0, h
end

end
EOF

"$HYDRO" compile -t portable --reproducible -I "$ROOT" "$TMP/pm4v_neg.hydro" -o "$TMP/pm4v_neg.asm"

cat > "$TMP/pm4v_neg_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/gpu/amd/pm4_verify.hydro" as pm4v
import "$TMP/pm4v_neg.asm" as neg

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, hash @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
			addr.near @a0, g_ib_buf
			invoke neg.run_neg_suite
			code := r0
			hash := r1
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end
			a0 = osio.STDOUT_FD
			addr.near @a1, s_pfx
			a2 = 12
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := hash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text
emit pm4v.text
emit neg.text

s_pfx: byte "SHADOW_HASH="
s_nl:  byte 10
text_end:
align 4096
g_ib_buf:
bss_end = g_ib_buf + 65536
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/pm4v_neg_host.asm" >/dev/null
"$KY" build --target sysv_x64 "$TMP/pm4v_neg_host.asm" -o "$TMP/pm4v_neg_x64"
"$KY" build --target aapcs64  "$TMP/pm4v_neg_host.asm" -o "$TMP/pm4v_neg_a64"
chmod +x "$TMP/pm4v_neg_x64" "$TMP/pm4v_neg_a64"

NEG_X64="$("$TMP/pm4v_neg_x64")"
echo "  x86-64:  $NEG_X64"
if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	NEG_A64="$(run_a64 "$TMP/pm4v_neg_a64")"
	echo "  aarch64: $NEG_A64"
	if [ "$NEG_X64" != "$NEG_A64" ]; then
		echo "FAIL: SHADOW_HASH mismatch between x86-64 and AArch64!"
		exit 1
	fi
	echo "PASS: All 13 PM4 crash/security classes + surface_layout + MMU proven bit-identical across sysv_x64 & aapcs64!"
else
	echo "PASS: All 13 PM4 crash/security classes + surface_layout + MMU proven on sysv_x64 (QEMU aarch64 not present)."
fi

echo "=== 3. VAPOR Adversarial Shadow-HW Storm + Zeller ddmin Shrinker (Dual-Arch x86-64 & AArch64) ==="
VAPOR_DIR="${VAPOR_DIR:-$ROOT/../vapor}"
if [ -f "$VAPOR_DIR/vapor/lib.asm" ]; then
	cat > "$TMP/pm4_vapor.hydro" <<'EOF'
module_version 1, 0, 0

import "std/gpu/amd/pm4_verify.hydro" as pm4v
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/gfx10_regs.asm" as ag10r
import "std/gpu/amd/gfx10_3d_regs.asm" as ag3d

import "vapor/types.asm" as vt
import "vapor/engine.asm" as veng
import "vapor/scenario.asm" as vscn

export const PM4_CAP_ID: u32 = 88

const BASE_VS_VA: u64     = 0x0000000100100000
const BASE_PS_VA: u64     = 0x0000000100110000
const BASE_CS_VA: u64     = 0x0000000100120000
const BASE_VB_VA: u64     = 0x0000000100200000
const BASE_IDX_VA: u64    = 0x0000000100210000
const BASE_TS_VA: u64     = 0x0000000100220000
const BASE_CSBUF_VA: u64  = 0x0000000100230000
const RING_IB_BASE: u64   = 0x0000000101000000
const RING_COL_BASE: u64  = 0x0000000110000000
const RING_DEP_BASE: u64  = 0x0000000140000000

export struct Pm4CbTable
	apply_move_fn: u64
	step_fn: u64
	check_inv_fn: u64
	snap_hash_fn: u64
	reset_fn: u64
end

export struct Pm4ShadowCap
	rng: vt.VaporRng
	mmu: pm4v.Pm4MmuTable
	ents: [64]pm4v.Pm4MmuEntry
	ib_buf: [512]u32
	ring_fence: [4]u64
	ring_col_va: [4]u64
	ring_dep_va: [4]u64
	ring_ib_va: [4]u64
	ring_mapped: [4]u32
	cur_fence: u64
	done_fence: u64
	steps_ok: u64
	steps_err: u64
	latency_ns: u64
	ib_hash: u64
	stalled: u32
	disabled: u32
	lost: u32
	wisp_active: u32
	bug_mode: u32
	last_inv_err: i32
end

region text

function pkt3_hdr(op: u32, payload_cnt: u32, sh_type: u32): u32
	local cnt: u32 = 0x3fff
	if payload_cnt ~= 0 then
		cnt = (payload_cnt - 1) & 0x3fff
	end
	return (3 << 30) | (cnt << 16) | ((op & 0xff) << 8) | ((sh_type & 1) << 1)
end

function push_dw(c: *Pm4ShadowCap, idx: *u32, w: u32)
	local i = idx.*
	if i < 512 then
		c.ib_buf[i] = w
		idx.* = i + 1
	end
end

function emit_sh1(c: *Pm4ShadowCap, idx: *u32, reg: u32, val: u32, sh_type: u32)
	push_dw(c, idx, pkt3_hdr(apm4r.PKT3_SET_SH_REG, 2, sh_type))
	push_dw(c, idx, (reg - apm4r.SI_SH_REG_OFFSET) >> 2)
	push_dw(c, idx, val)
end

function emit_sh2(c: *Pm4ShadowCap, idx: *u32, reg: u32, lo: u32, hi: u32, sh_type: u32)
	push_dw(c, idx, pkt3_hdr(apm4r.PKT3_SET_SH_REG, 3, sh_type))
	push_dw(c, idx, (reg - apm4r.SI_SH_REG_OFFSET) >> 2)
	push_dw(c, idx, lo)
	push_dw(c, idx, hi)
end

function emit_ctx1(c: *Pm4ShadowCap, idx: *u32, reg: u32, val: u32)
	push_dw(c, idx, pkt3_hdr(apm4r.PKT3_SET_CONTEXT_REG, 2, 0))
	push_dw(c, idx, (reg - apm4r.SI_CONTEXT_REG_OFFSET) >> 2)
	push_dw(c, idx, val)
end

function rebuild_shadow_hw(c: *Pm4ShadowCap, seed: u64)
	vt.rng_derive(&c.rng, seed, vt.DOMAIN_MOVE, PM4_CAP_ID as u64)
	pm4v.mmu_init(&c.mmu, &c.ents[0], 64)
	pm4v.mmu_map(&c.mmu, BASE_VS_VA, 4096)
	pm4v.mmu_map(&c.mmu, BASE_PS_VA, 4096)
	pm4v.mmu_map(&c.mmu, BASE_CS_VA, 4096)
	pm4v.mmu_map(&c.mmu, BASE_VB_VA, 65536)
	pm4v.mmu_map(&c.mmu, BASE_IDX_VA, 65536)
	pm4v.mmu_map(&c.mmu, BASE_TS_VA, 4096)
	pm4v.mmu_map(&c.mmu, BASE_CSBUF_VA, 65536)

	for i in 0 ..< 4 do
		c.ring_fence[i] = 0
		c.ring_col_va[i] = RING_COL_BASE + ((i as u64) << 26)
		c.ring_dep_va[i] = RING_DEP_BASE + ((i as u64) << 26)
		c.ring_ib_va[i]  = RING_IB_BASE  + ((i as u64) << 20)
		c.ring_mapped[i] = 0
	end
	c.cur_fence = 0
	c.done_fence = 0
	c.steps_ok = 0
	c.steps_err = 0
	c.latency_ns = 0
	c.ib_hash = 0x123456789abcdef0
	c.stalled = 0
	c.disabled = 0
	c.lost = 0
	c.wisp_active = 0
	c.last_inv_err = 0
end

function pick_resolution(r: u64): (u32, u32)
	if r == 0 then return 64, 64 end
	if r == 1 then return 128, 100 end
	if r == 2 then return 1280, 720 end
	if r == 3 then return 1920, 1080 end
	return 3840, 2160
end

export function cap_apply_move(eng_raw: *u8, cap_raw: *u8, mv_raw: *const u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *Pm4ShadowCap
	local mv = mv_raw as *const vt.VaporMove
	match mv.kind
	when vt.MOVE_SPIKES then
		c.latency_ns = 5000000
	when vt.MOVE_THUNDER_WAVE then
		c.stalled = 1
	when vt.MOVE_DISABLE then
		c.disabled = 1
	when vt.MOVE_PERISH_SONG then
		c.lost = 1
	when vt.MOVE_WILL_O_WISP then
		c.wisp_active = 1
	when vt.MOVE_RECOVER then
		c.lost = 0
		c.stalled = 0
		c.disabled = 0
		c.wisp_active = 0
		// Fence-safe TDR recovery: retire all in-flight BOs cleanly
		c.done_fence = c.cur_fence
	when vt.MOVE_REFRESH then
		c.stalled = 0
		c.disabled = 0
	when vt.MOVE_HAZE then
		c.latency_ns = 0
		c.wisp_active = 0
	when vt.MOVE_HEAL_BELL then
		c.stalled = 0
		c.disabled = 0
		c.wisp_active = 0
	else
	end
	return 0
end

export function cap_step(eng_raw: *u8, cap_raw: *u8, now_ns: u64): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *Pm4ShadowCap

	// Advance fence completion when not stalled and not lost
	if c.stalled == 0 and c.lost == 0 then
		if c.done_fence < c.cur_fence then
			c.done_fence = c.cur_fence
		end
	end

	// Disabled or lost device gracefully rejects submission (no invalid IB sent to HW)
	if c.lost ~= 0 or c.disabled ~= 0 then
		c.steps_err = c.steps_err + 1
		return 0
	end

	// Pick a slot in the 4-deep BO/IB ring; respect fence-tracked in-flight protection!
	local slot: u32 = (c.cur_fence & 3) as u32
	if c.ring_mapped[slot] ~= 0 and c.ring_fence[slot] > c.done_fence then
		// Slot is still in-flight! Wait/skip unless bug_mode + WillOWisp + ThunderWave triggers unguarded overwrite!
		if c.bug_mode == 0 or c.wisp_active == 0 then
			c.steps_err = c.steps_err + 1
			return 0
		end
	end

	// Reclaim old slot BOs if previously mapped
	if c.ring_mapped[slot] ~= 0 then
		pm4v.mmu_unmap(&c.mmu, c.ring_col_va[slot])
		pm4v.mmu_unmap(&c.mmu, c.ring_dep_va[slot])
		pm4v.mmu_unmap(&c.mmu, c.ring_ib_va[slot])
		c.ring_mapped[slot] = 0
	end

	// Choose random non-128 resolution and queue (GFX or Compute)
	local w, h = pick_resolution(vt.rng_range(&c.rng, 5))
	local do_compute = vt.rng_range(&c.rng, 2)
	local _, col_bytes = pm4v.surface_layout(4, pm4v.SW_LINEAR, w, h)
	local _, dep_bytes = pm4v.surface_layout(4, pm4v.SW_64KB_Z, w, h)

	// Fault injection in bug_mode when WillOWisp + ThunderWave are both active:
	// undersize D32F BO by 4 KiB (simulating unguarded BO overrun under stall!)
	local map_dep_bytes = dep_bytes
	if c.bug_mode ~= 0 and c.wisp_active ~= 0 and c.stalled ~= 0 then
		do_compute = 0
		map_dep_bytes = dep_bytes - 4096
	end

	pm4v.mmu_map(&c.mmu, c.ring_col_va[slot], col_bytes)
	pm4v.mmu_map(&c.mmu, c.ring_dep_va[slot], map_dep_bytes)
	pm4v.mmu_map(&c.mmu, c.ring_ib_va[slot], 4096)
	c.ring_mapped[slot] = 1

	local idx: u32 = 0
	local queue: u32 = pm4v.QUEUE_GFX
	if do_compute ~= 0 then
		queue = pm4v.QUEUE_COMPUTE
		emit_sh2(c, &idx, ag10r.COMPUTE_PGM_LO, ((BASE_CS_VA >> 8) & 0xffffffff) as u32, ((BASE_CS_VA >> 40) & 0xff) as u32, 1)
		emit_sh1(c, &idx, ag10r.COMPUTE_PGM_RSRC1, 0x00200004, 1)
		emit_sh1(c, &idx, ag10r.COMPUTE_PGM_RSRC2, 0x00000010, 1)
		emit_sh1(c, &idx, ag10r.COMPUTE_NUM_THREAD_X, 64, 1)
		emit_sh1(c, &idx, ag10r.COMPUTE_NUM_THREAD_Y, 1, 1)
		emit_sh1(c, &idx, ag10r.COMPUTE_NUM_THREAD_Z, 1, 1)
		emit_sh2(c, &idx, ag10r.COMPUTE_USER_DATA_0, (BASE_CSBUF_VA & 0xffffffff) as u32, (BASE_CSBUF_VA >> 32) as u32, 1)
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_DISPATCH_DIRECT, 4, 1))
		push_dw(c, &idx, 4)
		push_dw(c, &idx, 1)
		push_dw(c, &idx, 1)
		push_dw(c, &idx, ag10r.COMPUTE_DISPATCH_INITIATOR_COMPUTE_SHADER_EN_MASK | ag10r.COMPUTE_DISPATCH_INITIATOR_CS_W32_EN_MASK)
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_EVENT_WRITE, 1, 1))
		push_dw(c, &idx, ag10r.CS_PARTIAL_FLUSH | (apm4r.EVENT_INDEX_PARTIAL_FLUSH << 8))
		push_dw(c, &idx, apm4r.PM4_PKT3_NOP_PAD)
	else
		local col_va = c.ring_col_va[slot]
		local dep_va = c.ring_dep_va[slot]
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_CONTEXT_CONTROL, 2, 0))
		push_dw(c, &idx, 0x80000000)
		push_dw(c, &idx, 0x80000000)
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_CLEAR_STATE, 1, 0))
		push_dw(c, &idx, 0)
		emit_sh2(c, &idx, ag3d.SPI_SHADER_PGM_LO_VS, ((BASE_VS_VA >> 8) & 0xffffffff) as u32, ((BASE_VS_VA >> 40) & 0xff) as u32, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_PGM_RSRC1_VS, 0x00200004, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_PGM_RSRC2_VS, 0x00000006, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_PGM_RSRC3_VS, 0x0000ffff, 0)
		emit_sh2(c, &idx, ag3d.SPI_SHADER_USER_DATA_VS_0, (BASE_VB_VA & 0xffffffff) as u32, (BASE_VB_VA >> 32) as u32, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_USER_DATA_VS_0 + 8, 32, 0)
		emit_sh2(c, &idx, ag3d.SPI_SHADER_PGM_LO_PS, ((BASE_PS_VA >> 8) & 0xffffffff) as u32, ((BASE_PS_VA >> 40) & 0xff) as u32, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_PGM_RSRC1_PS, 0x00200004, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_PGM_RSRC2_PS, 0x0000000c, 0)
		emit_sh1(c, &idx, ag3d.SPI_SHADER_PGM_RSRC3_PS, 0x0000ffff, 0)
		emit_ctx1(c, &idx, ag3d.CB_TARGET_MASK, 0xf)
		emit_ctx1(c, &idx, ag3d.CB_COLOR_CONTROL, (ag3d.CB_NORMAL << 4) | (0xcc << 16))
		emit_ctx1(c, &idx, ag3d.CB_COLOR0_BASE, ((col_va >> 8) & 0xffffffff) as u32)
		emit_ctx1(c, &idx, ag3d.CB_COLOR0_BASE_EXT, ((col_va >> 40) & 0xff) as u32)
		emit_ctx1(c, &idx, ag3d.CB_COLOR0_INFO, (ag3d.COLOR_8_8_8_8 << 2))
		emit_ctx1(c, &idx, ag3d.CB_COLOR0_ATTRIB2, ((w - 1) << 14) | (h - 1))
		emit_ctx1(c, &idx, ag3d.DB_DEPTH_CONTROL, ag3d.DB_DEPTH_CONTROL_Z_ENABLE_MASK | ag3d.DB_DEPTH_CONTROL_Z_WRITE_ENABLE_MASK)
		emit_ctx1(c, &idx, ag3d.DB_Z_INFO, 3 | (apm4r.ADDR_SW_64KB_Z << 4))
		emit_ctx1(c, &idx, ag3d.DB_DEPTH_SIZE_XY, (w - 1) | ((h - 1) << 16))
		emit_ctx1(c, &idx, ag3d.DB_Z_READ_BASE, ((dep_va >> 8) & 0xffffffff) as u32)
		emit_ctx1(c, &idx, ag3d.DB_Z_READ_BASE_HI, ((dep_va >> 40) & 0xff) as u32)
		emit_ctx1(c, &idx, ag3d.DB_Z_WRITE_BASE, ((dep_va >> 8) & 0xffffffff) as u32)
		emit_ctx1(c, &idx, ag3d.DB_Z_WRITE_BASE_HI, ((dep_va >> 40) & 0xff) as u32)
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_NUM_INSTANCES, 1, 0))
		push_dw(c, &idx, 1)
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_INDEX_TYPE, 1, 0))
		push_dw(c, &idx, apm4r.VGT_INDEX_16)
		push_dw(c, &idx, pkt3_hdr(apm4r.PKT3_DRAW_INDEX_2, 5, 0))
		push_dw(c, &idx, 36)
		push_dw(c, &idx, (BASE_IDX_VA & 0xffffffff) as u32)
		push_dw(c, &idx, (BASE_IDX_VA >> 32) as u32)
		push_dw(c, &idx, 36)
		push_dw(c, &idx, apm4r.DI_SRC_SEL_DMA)
		push_dw(c, &idx, apm4r.PM4_PKT3_NOP_PAD)
	end

	local desc: pm4v.Pm4VerifyDesc = {
		ib_cpu_va = (&c.ib_buf[0]) as u64,
		ib_gpu_va = c.ring_ib_va[slot],
		ib_bytes = (idx as u64) * 4,
		queue = queue,
		flags = 0
	}
	local err: pm4v.Pm4VerifyError
	local rc = pm4v.verify_ib(&c.mmu, &desc, &err)
	if rc ~= pm4v.PM4_OK then
		c.last_inv_err = rc
		c.steps_err = c.steps_err + 1
	else
		c.cur_fence = c.cur_fence + 1
		c.ring_fence[slot] = c.cur_fence
		c.steps_ok = c.steps_ok + 1
		c.ib_hash = vt.hash_mix_u64(c.ib_hash, ((w as u64) << 32) | (h as u64))
		c.ib_hash = vt.hash_mix_u64(c.ib_hash, ((queue as u64) << 32) | (idx as u64))
	end
	return 0
end

export function cap_check_inv(eng_raw: *u8, cap_raw: *u8): i32
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *Pm4ShadowCap
	return c.last_inv_err
end

export function cap_snap_hash(eng_raw: *u8, cap_raw: *u8): u64
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *Pm4ShadowCap
	local h = vt.hash_mix_u64(c.ib_hash, c.steps_ok)
	h = vt.hash_mix_u64(h, c.steps_err)
	h = vt.hash_mix_u64(h, c.cur_fence)
	h = vt.hash_mix_u64(h, c.done_fence)
	h = vt.hash_mix_u64(h, (c.mmu.count as u64) | ((c.last_inv_err as u64) << 32))
	return h
end

export function cap_reset(eng_raw: *u8, cap_raw: *u8): i32
	local eng = eng_raw as *const veng.VaporEngine
	local cap = cap_raw as *const vt.VaporCapability
	local c = cap.user_ctx as *Pm4ShadowCap
	rebuild_shadow_hw(c, eng.seed)
	return 0
end

export function run_pm4_vapor(arena: *u8, cb: *const Pm4CbTable, out_ddmin_cnt: *u32, out_ddmin_hash: *u64): (i32, u64)
	local eng = arena as *veng.VaporEngine
	local ev_buf = (&arena[4096]) as *vt.VaporEvent
	local cap_buf = (&arena[36864]) as *vt.VaporCapability
	local sh_cap = (&arena[40960]) as *Pm4ShadowCap
	sh_cap.bug_mode = 0
	rebuild_shadow_hw(sh_cap, 0x5AD0B007)

	veng.engine_init(eng, cap_buf, 4, ev_buf, 256)
	veng.engine_set_step_dt(eng, 1000000)

	local vcap: vt.VaporCapability = {
		id = PM4_CAP_ID,
		kind = vt.CAP_KIND_CUSTOM,
		user_ctx = sh_cap as u64,
		apply_move_fn = cb.apply_move_fn,
		step_fn = cb.step_fn,
		check_inv_fn = cb.check_inv_fn,
		snap_hash_fn = cb.snap_hash_fn,
		reset_fn = cb.reset_fn,
		..0
	}
	if veng.engine_register_cap(eng, &vcap) ~= 0 then return 1, 0 end

	// Episode 1: Cured multi-step adversarial storm -> MUST PASS!
	local moves: [10]vt.VaporMove
	for i in 0 ..< 10 do
		moves[i] = { ..0 }
		moves[i].cap_id = PM4_CAP_ID
		moves[i].target_node = vt.NODE_ALL
	end
	moves[0].at_step = 2
	moves[0].kind = vt.MOVE_SPIKES
	moves[1].at_step = 4
	moves[1].kind = vt.MOVE_THUNDER_WAVE
	moves[2].at_step = 6
	moves[2].kind = vt.MOVE_DISABLE
	moves[3].at_step = 8
	moves[3].kind = vt.MOVE_PERISH_SONG
	moves[4].at_step = 10
	moves[4].kind = vt.MOVE_RECOVER
	moves[5].at_step = 12
	moves[5].kind = vt.MOVE_THUNDER_WAVE
	moves[6].at_step = 15
	moves[6].kind = vt.MOVE_REFRESH
	moves[7].at_step = 18
	moves[7].kind = vt.MOVE_SAFEGUARD
	moves[8].at_step = 21
	moves[8].kind = vt.MOVE_MIST
	moves[9].at_step = 24
	moves[9].kind = vt.MOVE_HAZE

	local res1: vt.VaporResult
	local rc = veng.engine_run_steps(eng, 0x5AD0B007, 30, &moves[0], 10, &res1)
	if rc ~= 0 or res1.passed == 0 then return 2, 0 end
	if sh_cap.steps_ok == 0 or sh_cap.steps_err == 0 then return 3, 0 end
	local clean_hash = res1.trace_hash

	// Episode 2: Fault-injected 10-move storm -> deterministic fail + Zeller ddmin shrinks to <= 2 moves!
	sh_cap.bug_mode = 1
	local bug_moves: [10]vt.VaporMove
	for i in 0 ..< 10 do
		bug_moves[i] = { ..0 }
		bug_moves[i].cap_id = PM4_CAP_ID
		bug_moves[i].target_node = vt.NODE_ALL
	end
	bug_moves[0].at_step = 1
	bug_moves[0].kind = vt.MOVE_SPIKES
	bug_moves[1].at_step = 2
	bug_moves[1].kind = vt.MOVE_CONFUSE_RAY
	bug_moves[2].at_step = 3
	bug_moves[2].kind = vt.MOVE_TOXIC
	bug_moves[3].at_step = 4
	bug_moves[3].kind = vt.MOVE_THUNDER_WAVE
	bug_moves[4].at_step = 6
	bug_moves[4].kind = vt.MOVE_TRICK_ROOM
	bug_moves[5].at_step = 7
	bug_moves[5].kind = vt.MOVE_WILL_O_WISP
	bug_moves[6].at_step = 9
	bug_moves[6].kind = vt.MOVE_WHIRLPOOL
	bug_moves[7].at_step = 11
	bug_moves[7].kind = vt.MOVE_SAFEGUARD
	bug_moves[8].at_step = 13
	bug_moves[8].kind = vt.MOVE_MIST
	bug_moves[9].at_step = 15
	bug_moves[9].kind = vt.MOVE_SPIKES

	local res_fail: vt.VaporResult
	rc = veng.engine_run_steps(eng, 0x5AD0B007, 20, &bug_moves[0], 10, &res_fail)
	if rc ~= 0 or res_fail.passed ~= 0 then return 4, 0 end
	if res_fail.fail_inv_code ~= pm4v.PM4_ERR_MMU_BOUNDS then return 5, 0 end

	local out_moves: [10]vt.VaporMove
	local scratch_moves: [10]vt.VaporMove
	local plan: vscn.VaporShrinkPlan = {
		in_moves = &bug_moves[0],
		out_moves = &out_moves[0],
		scratch_moves = &scratch_moves[0],
		in_count = 10,
		out_count = 0,
		max_iters = 64,
		_pad = 0
	}
	local res2: vt.VaporResult
	rc = vscn.scenario_shrink(eng, 0x5AD0B007, 20, &plan, &res2)
	if rc ~= 0 then return 6, 0 end
	if plan.out_count == 0 or plan.out_count > 2 then return 7, 0 end
	if res2.fail_inv_code ~= pm4v.PM4_ERR_MMU_BOUNDS then return 8, 0 end

	out_ddmin_cnt.* = plan.out_count
	out_ddmin_hash.* = res2.trace_hash
	return 0, clean_hash
end

end
EOF

	"$HYDRO" compile -t portable --reproducible -I "$ROOT" -I "$VAPOR_DIR" "$TMP/pm4_vapor.hydro" -o "$TMP/pm4_vapor.asm"

	cat > "$TMP/pm4_vapor_host.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/gpu/amd/pm4_verify.hydro" as pm4v
import "vapor/lib.asm" as vapor
import "$TMP/pm4_vapor.asm" as vmod

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let code @ abi.s0, hash @ abi.s1, dcnt @ abi.s2, dhash @ abi.s3, t0 @ abi.t0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cb: vmod.Pm4CbTable, out_cnt: u32, out_hash: u64, buf: u8[32]), align 16
			addr_stack @a1, frame.cb
			addr.near @t0, vmod.cap_apply_move
			mem64[a1 + vmod.Pm4CbTable.apply_move_fn] = t0
			addr.near @t0, vmod.cap_step
			mem64[a1 + vmod.Pm4CbTable.step_fn] = t0
			addr.near @t0, vmod.cap_check_inv
			mem64[a1 + vmod.Pm4CbTable.check_inv_fn] = t0
			addr.near @t0, vmod.cap_snap_hash
			mem64[a1 + vmod.Pm4CbTable.snap_hash_fn] = t0
			addr.near @t0, vmod.cap_reset
			mem64[a1 + vmod.Pm4CbTable.reset_fn] = t0
			addr.near @a0, g_vapor_arena
			addr_stack @a2, frame.out_cnt
			addr_stack @a3, frame.out_hash
			invoke vmod.run_pm4_vapor
			code := r0
			hash := r1
			if code:32 ~= 0 then
				a0 = code
				invoke osproc.exit
			end
			dcnt:32 = mem32[stack + frame.out_cnt]
			dhash = mem64[stack + frame.out_hash]

			a0 = osio.STDOUT_FD
			addr.near @a1, s_vh
			a2 = 18
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := hash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dc
			a2 = 11
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := dcnt
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_dh
			a2 = 12
			invoke osio.write_all
			addr_stack @a0, frame.buf
			a1 = 32
			a2 := dhash
			invoke fmt.u64_hex
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all

			a0 = osio.STDOUT_FD
			addr.near @a1, s_nl
			a2 = 1
			invoke osio.write_all
			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit osproc.text
emit osio.text
emit fmt.text
emit pm4v.text
emit vapor.rodata
emit vapor.text
emit vmod.text

s_vh: byte "VAPOR_SHADOW_HASH="
s_dc: byte " DDMIN_OUT="
s_dh: byte " DDMIN_HASH="
s_nl: byte 10
text_end:
align 4096
g_vapor_arena:
bss_end = g_vapor_arena + 262144
EOF

	"$KY" build -I "$VAPOR_DIR" --target sysv_x64 "$TMP/pm4_vapor_host.asm" -o "$TMP/pm4_vapor_x64"
	"$KY" build -I "$VAPOR_DIR" --target aapcs64  "$TMP/pm4_vapor_host.asm" -o "$TMP/pm4_vapor_a64"
	chmod +x "$TMP/pm4_vapor_x64" "$TMP/pm4_vapor_a64"

	V_X64="$("$TMP/pm4_vapor_x64")"
	echo "  VAPOR x86-64:  $V_X64"
	if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
		V_A64="$(run_a64 "$TMP/pm4_vapor_a64")"
		echo "  VAPOR aarch64: $V_A64"
		if [ "$V_X64" != "$V_A64" ]; then
			echo "FAIL: VAPOR_SHADOW_HASH / DDMIN mismatch between x86-64 and AArch64!"
			exit 1
		fi
		echo "PASS: VAPOR Shadow-HW adversarial storm + Zeller ddmin (10 -> <=2 moves) bit-identical across x86-64 & AArch64!"
	else
		echo "PASS: VAPOR Shadow-HW adversarial storm + Zeller ddmin proven on sysv_x64."
	fi
else
	echo "SKIP: $VAPOR_DIR not present (standalone Sapphire CI)"
fi

echo "=== 4. Real RDNA 2 Emitter End-to-End Zero-False-Positive Proof (sysv_x64, 0 GPU syscalls) ==="
cat > "$TMP/pm4_rdna2_e2e.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/pm4.hydro" as apm4
import "std/gpu/amd/gfx.hydro" as agfx
import "std/gpu/amd/compute.hydro" as acomp
import "std/gpu/amd/pm4_verify.hydro" as pm4v

VA_IB         = 0x0000000100000000
VA_VS         = 0x0000000100200000
VA_FS         = 0x0000000100210000
VA_CS         = 0x0000000100220000
VA_VB         = 0x0000000100300000
VA_IDX        = 0x0000000100310000
VA_VS_UNIF    = 0x0000000100320000
VA_FS_UNIF    = 0x0000000100340000
VA_TEX_TBL    = 0x0000000100360000
VA_IND        = 0x0000000100370000
VA_TS         = 0x0000000100380000
VA_CS_BUF     = 0x0000000100390000
VA_COL_1280   = 0x0000000101000000
VA_DEP_1280   = 0x0000000102000000
VA_COL_1920   = 0x0000000103000000
VA_DEP_1920   = 0x0000000104000000

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

_start:
	frame save rbx, r12, r13, r14, locals(mmu: pm4v.Pm4MmuTable, ents: pm4v.Pm4MmuEntry[32], stream: apm4.AmdPm4Stream, gdesc: agfx.AmdGfxDrawDesc, cdesc: acomp.AmdCsDispatchDesc, vdesc: pm4v.Pm4VerifyDesc, verr: pm4v.Pm4VerifyError, numbuf: u8[32]), align 16
		// 1. Initialize MMU and map all realistic GPU VAs
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.ents]
		mov edx, 32
		call pm4v.mmu_init
		test eax, eax
		jnz .fail1

		// Map core BOs
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_IB
		mov edx, 1048576
		call pm4v.mmu_map
		test eax, eax
		jnz .fail2

		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_VS
		mov edx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_FS
		mov edx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_CS
		mov edx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_VB
		mov edx, 65536
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_IDX
		mov edx, 65536
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_VS_UNIF
		mov edx, 65536
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_FS_UNIF
		mov edx, 65536
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_TEX_TBL
		mov edx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_IND
		mov edx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_TS
		mov edx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_CS_BUF
		mov edx, 65536
		call pm4v.mmu_map

		// Map 1280x720 & 1920x1080 color + D32F depth using pm4v.surface_layout
		mov edi, 4
		mov esi, pm4v.SW_LINEAR
		mov edx, 1280
		mov ecx, 720
		call pm4v.surface_layout
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_COL_1280
		call pm4v.mmu_map

		mov edi, 4
		mov esi, pm4v.SW_64KB_Z
		mov edx, 1280
		mov ecx, 720
		call pm4v.surface_layout
		mov r14, rdx                // save exact 1280x720 D32F size (3,932,160 B)
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_DEP_1280
		call pm4v.mmu_map

		mov edi, 4
		mov esi, pm4v.SW_LINEAR
		mov edx, 1920
		mov ecx, 1080
		call pm4v.surface_layout
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_COL_1920
		call pm4v.mmu_map

		mov edi, 4
		mov esi, pm4v.SW_64KB_Z
		mov edx, 1920
		mov ecx, 1080
		call pm4v.surface_layout
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_DEP_1920
		call pm4v.mmu_map

		// ================================================================
		// Stream A: Real 1280x720 PBR pass with 500 indexed draws (u16)
		// ================================================================
		lea rdi, [rsp + frame.stream]
		lea rsi, [rip + g_ib_buf]
		mov edx, 262144
		call apm4.init

		// Zero AmdGfxDrawDesc (128B)
		lea rdi, [rsp + frame.gdesc]
		xor eax, eax
		mov ecx, 16
	.z_g1:
		mov [rdi], rax
		add rdi, 8
		sub ecx, 1
		jnz .z_g1

		lea rbx, [rsp + frame.gdesc]
		mov rax, VA_COL_1280
		mov [rbx + agfx.AmdGfxDrawDesc.color_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.width], 1280
		mov dword [rbx + agfx.AmdGfxDrawDesc.height], 720
		mov rax, VA_DEP_1280
		mov [rbx + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
		mov rax, VA_VS
		mov [rbx + agfx.AmdGfxDrawDesc.vs_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.vs_vgprs], 32
		mov dword [rbx + agfx.AmdGfxDrawDesc.vs_num_params], 3
		mov rax, VA_VS_UNIF
		mov [rbx + agfx.AmdGfxDrawDesc.vs_unif_gpu_va], rax
		mov rax, VA_FS
		mov [rbx + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.fs_vgprs], 32
		mov dword [rbx + agfx.AmdGfxDrawDesc.cull_mode], 1
		mov rax, VA_FS_UNIF
		mov [rbx + agfx.AmdGfxDrawDesc.fs_unif_gpu_va], rax
		mov rax, VA_VB
		mov [rbx + agfx.AmdGfxDrawDesc.vb_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.vb_stride], 48
		mov dword [rbx + agfx.AmdGfxDrawDesc.vertex_count], 36
		mov dword [rbx + agfx.AmdGfxDrawDesc.color_swap], 0
		mov rax, VA_TEX_TBL
		mov [rbx + agfx.AmdGfxDrawDesc.fs_tex_table_gpu_va], rax
		mov rax, VA_IDX
		mov [rbx + agfx.AmdGfxDrawDesc.idx_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U16
		mov dword [rbx + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH | agfx.AMD_GFX_DRAW_NO_FLUSH
		mov dword [rbx + agfx.AmdGfxDrawDesc.clear_color], 0xff102030
		mov dword [rbx + agfx.AmdGfxDrawDesc.clear_depth], 0x3f800000

		lea rdi, [rsp + frame.stream]
		lea rsi, [rsp + frame.gdesc]
		call agfx.emit_draw
		test rax, rax
		jz .fail3

		// 499 fast indexed draws -> 500 total draws for 1280x720
		xor r12d, r12d
	.lp_a:
		cmp r12d, 499
		jae .lp_a_done
		lea rdi, [rsp + frame.stream]
		mov rsi, r12
		shl rsi, 6
		mov rax, VA_VS_UNIF
		add rsi, rax
		mov rdx, VA_FS_UNIF
		mov ecx, 36
		mov r8, VA_IDX
		call agfx.emit_draw_fast
		test rax, rax
		jz .fail4
		add r12d, 1
		jmp .lp_a
	.lp_a_done:

		lea rdi, [rsp + frame.stream]
		mov rsi, VA_TS
		call agfx.emit_end_pass
		test rax, rax
		jz .fail5

		lea rdi, [rsp + frame.stream]
		mov esi, 8
		call apm4.emit_pad_align
		test rax, rax
		jz .fail6

		lea rdi, [rsp + frame.stream]
		call apm4.len_bytes
		mov r13, rax                // save Stream A byte length for negative checks!

		lea rbx, [rsp + frame.vdesc]
		lea rax, [rip + g_ib_buf]
		mov [rbx + pm4v.Pm4VerifyDesc.ib_cpu_va], rax
		mov rax, VA_IB
		mov [rbx + pm4v.Pm4VerifyDesc.ib_gpu_va], rax
		mov [rbx + pm4v.Pm4VerifyDesc.ib_bytes], r13
		mov dword [rbx + pm4v.Pm4VerifyDesc.queue], pm4v.QUEUE_GFX
		mov dword [rbx + pm4v.Pm4VerifyDesc.flags], 0

		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		test eax, eax
		jnz .fail7

		// Negative Check 1 on real Stream A: submit GFX stream on QUEUE_COMPUTE -> PM4_ERR_RING_VIOL
		mov dword [rbx + pm4v.Pm4VerifyDesc.queue], pm4v.QUEUE_COMPUTE
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		cmp eax, pm4v.PM4_ERR_RING_VIOL
		jne .fail8
		mov dword [rbx + pm4v.Pm4VerifyDesc.queue], pm4v.QUEUE_GFX

		// Negative Check 2 on real Stream A: flip 1 byte in dword 0 -> PM4_ERR_BAD_HEADER
		lea rcx, [rip + g_ib_buf]
		mov r12d, [rcx]
		mov eax, r12d
		xor eax, 0x80000000
		mov [rcx], eax
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		cmp eax, pm4v.PM4_ERR_BAD_HEADER
		jne .fail9
		lea rcx, [rip + g_ib_buf]
		mov [rcx], r12d

		// Negative Check 3 on real Stream A: shrink D32F BO by 4 KiB -> PM4_ERR_MMU_BOUNDS + exact bad_va
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_DEP_1280
		call pm4v.mmu_unmap
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_DEP_1280
		mov rdx, r14
		sub rdx, 4096
		call pm4v.mmu_map
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		cmp eax, pm4v.PM4_ERR_MMU_BOUNDS
		jne .fail10
		mov rax, [rsp + frame.verr + pm4v.Pm4VerifyError.bad_va]
		mov rcx, VA_DEP_1280
		cmp rax, rcx
		jne .fail10

		// Restore full 1280x720 D32F BO
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_DEP_1280
		call pm4v.mmu_unmap
		lea rdi, [rsp + frame.mmu]
		mov rsi, VA_DEP_1280
		mov rdx, r14
		call pm4v.mmu_map

		// ================================================================
		// Stream B: Real 1920x1080 PBR pass with 500 indexed draws (u32) -> 1,000 total!
		// ================================================================
		lea rdi, [rsp + frame.stream]
		lea rsi, [rip + g_ib_buf]
		mov edx, 262144
		call apm4.init

		lea rbx, [rsp + frame.gdesc]
		mov rax, VA_COL_1920
		mov [rbx + agfx.AmdGfxDrawDesc.color_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.width], 1920
		mov dword [rbx + agfx.AmdGfxDrawDesc.height], 1080
		mov rax, VA_DEP_1920
		mov [rbx + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U32

		lea rdi, [rsp + frame.stream]
		lea rsi, [rsp + frame.gdesc]
		call agfx.emit_draw
		test rax, rax
		jz .fail11

		xor r12d, r12d
	.lp_b:
		cmp r12d, 499
		jae .lp_b_done
		lea rdi, [rsp + frame.stream]
		mov rsi, r12
		shl rsi, 6
		mov rax, VA_VS_UNIF
		add rsi, rax
		mov rdx, VA_FS_UNIF
		mov ecx, 36
		mov r8, VA_IDX
		call agfx.emit_draw_fast
		test rax, rax
		jz .fail12
		add r12d, 1
		jmp .lp_b
	.lp_b_done:

		lea rdi, [rsp + frame.stream]
		mov rsi, VA_TS
		call agfx.emit_end_pass
		lea rdi, [rsp + frame.stream]
		mov esi, 8
		call apm4.emit_pad_align
		lea rdi, [rsp + frame.stream]
		call apm4.len_bytes

		lea rbx, [rsp + frame.vdesc]
		mov [rbx + pm4v.Pm4VerifyDesc.ib_bytes], rax
		mov dword [rbx + pm4v.Pm4VerifyDesc.queue], pm4v.QUEUE_GFX
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		test eax, eax
		jnz .fail13

		// ================================================================
		// Stream C: Depth-only shadow pass (color_swap = 0xffffffff) + emit_draw_indirect
		// ================================================================
		lea rdi, [rsp + frame.stream]
		lea rsi, [rip + g_ib_buf]
		mov edx, 262144
		call apm4.init

		lea rbx, [rsp + frame.gdesc]
		mov qword [rbx + agfx.AmdGfxDrawDesc.color_gpu_va], 0
		mov dword [rbx + agfx.AmdGfxDrawDesc.width], 1280
		mov dword [rbx + agfx.AmdGfxDrawDesc.height], 720
		mov rax, VA_DEP_1280
		mov [rbx + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
		mov dword [rbx + agfx.AmdGfxDrawDesc.color_swap], 0xffffffff
		mov dword [rbx + agfx.AmdGfxDrawDesc.idx_type], agfx.AMD_GFX_IDX_U16
		mov dword [rbx + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_CLEAR_DEPTH | agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH

		lea rdi, [rsp + frame.stream]
		lea rsi, [rsp + frame.gdesc]
		call agfx.emit_draw
		test rax, rax
		jz .fail14

		lea rdi, [rsp + frame.stream]
		mov rsi, VA_IDX
		mov edx, 1024
		call apm4.emit_index_base
		test rax, rax
		jz .fail15

		lea rdi, [rsp + frame.stream]
		mov rsi, VA_VS_UNIF
		mov rdx, VA_IND
		xor ecx, ecx
		call agfx.emit_draw_indirect
		test rax, rax
		jz .fail16

		lea rdi, [rsp + frame.stream]
		xor esi, esi
		call agfx.emit_end_pass
		lea rdi, [rsp + frame.stream]
		mov esi, 8
		call apm4.emit_pad_align
		lea rdi, [rsp + frame.stream]
		call apm4.len_bytes

		lea rbx, [rsp + frame.vdesc]
		mov [rbx + pm4v.Pm4VerifyDesc.ib_bytes], rax
		mov dword [rbx + pm4v.Pm4VerifyDesc.queue], pm4v.QUEUE_GFX
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		test eax, eax
		jnz .fail17

		// ================================================================
		// Stream D: Compute dispatch + timestamp on QUEUE_COMPUTE
		// ================================================================
		lea rdi, [rsp + frame.stream]
		lea rsi, [rip + g_ib_buf]
		mov edx, 262144
		call apm4.init

		lea rdi, [rsp + frame.cdesc]
		xor eax, eax
		mov ecx, 13
	.z_c:
		mov [rdi], rax
		add rdi, 8
		sub ecx, 1
		jnz .z_c

		lea rbx, [rsp + frame.cdesc]
		mov rax, VA_CS
		mov [rbx + acomp.AmdCsDispatchDesc.shader_gpu_va], rax
		mov dword [rbx + acomp.AmdCsDispatchDesc.vgprs], 32
		mov dword [rbx + acomp.AmdCsDispatchDesc.lds_blocks], 0
		mov dword [rbx + acomp.AmdCsDispatchDesc.local_x], 64
		mov dword [rbx + acomp.AmdCsDispatchDesc.local_y], 1
		mov dword [rbx + acomp.AmdCsDispatchDesc.local_z], 1
		mov dword [rbx + acomp.AmdCsDispatchDesc.grid_x], 16
		mov dword [rbx + acomp.AmdCsDispatchDesc.grid_y], 1
		mov dword [rbx + acomp.AmdCsDispatchDesc.grid_z], 1
		mov rax, VA_CS_BUF
		mov [rbx + acomp.AmdCsDispatchDesc.buf_va], rax

		lea rdi, [rsp + frame.stream]
		lea rsi, [rsp + frame.cdesc]
		call acomp.emit_dispatch
		test rax, rax
		jz .fail18

		lea rdi, [rsp + frame.stream]
		mov rsi, VA_TS
		call agfx.emit_timestamp
		test rax, rax
		jz .fail19

		lea rdi, [rsp + frame.stream]
		mov esi, 8
		call apm4.emit_pad_align
		lea rdi, [rsp + frame.stream]
		call apm4.len_bytes

		lea rbx, [rsp + frame.vdesc]
		mov [rbx + pm4v.Pm4VerifyDesc.ib_bytes], rax
		mov dword [rbx + pm4v.Pm4VerifyDesc.queue], pm4v.QUEUE_COMPUTE
		lea rdi, [rsp + frame.mmu]
		lea rsi, [rsp + frame.vdesc]
		lea rdx, [rsp + frame.verr]
		call pm4v.verify_ib
		test eax, eax
		jnz .fail20

		// Print summary line
		mov edi, osio.STDOUT_FD
		lea rsi, [rip + s_ok]
		mov edx, s_ok_end - s_ok
		call osio.write_all

		xor edi, edi
		call osproc.exit

	.fail1:  mov edi, 1
		jmp .die
	.fail2:  mov edi, 2
		jmp .die
	.fail3:  mov edi, 3
		jmp .die
	.fail4:  mov edi, 4
		jmp .die
	.fail5:  mov edi, 5
		jmp .die
	.fail6:  mov edi, 6
		jmp .die
	.fail7:  mov edi, 7
		jmp .die
	.fail8:  mov edi, 8
		jmp .die
	.fail9:  mov edi, 9
		jmp .die
	.fail10: mov edi, 10
		jmp .die
	.fail11: mov edi, 11
		jmp .die
	.fail12: mov edi, 12
		jmp .die
	.fail13: mov edi, 13
		jmp .die
	.fail14: mov edi, 14
		jmp .die
	.fail15: mov edi, 15
		jmp .die
	.fail16: mov edi, 16
		jmp .die
	.fail17: mov edi, 17
		jmp .die
	.fail18: mov edi, 18
		jmp .die
	.fail19: mov edi, 19
		jmp .die
	.fail20: mov edi, 20
	.die:
		call osproc.exit
	end
	ret

emit osproc.text
emit osio.text
emit fmt.text
emit apm4.text
emit agfx.text
emit acomp.text
emit pm4v.text

s_ok: byte "PASS: Real RDNA 2 emitters (1,000 PBR draws @ 1280x720+1920x1080, depth-only indirect, compute+TS) -> 0 false positives; 3/3 fault mutations caught!", 10
s_ok_end:
text_end:
align 4096
g_ib_buf:
bss_end = g_ib_buf + 1048576
EOF

"$KY" check --target sysv_x64 --contracts "$TMP/pm4_rdna2_e2e.asm" >/dev/null
"$KY" build --target sysv_x64 "$TMP/pm4_rdna2_e2e.asm" -o "$TMP/pm4_rdna2_e2e"
chmod +x "$TMP/pm4_rdna2_e2e"
"$TMP/pm4_rdna2_e2e"

echo "ALL VAPOR PM4 SHADOW-HW VERIFIER & DDMIN TESTS PASSED!"
