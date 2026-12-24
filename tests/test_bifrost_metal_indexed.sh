#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_bifrost_metal_indexed.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Static contract & pin-safe proofs for Metal indexed direct draws ==="
"$KY" check --target darwin_a64,darwin_x64 --check-unemitted --std-pin --pin-safe --lint \
	"$ROOT/std/gpu/apple/metal_gfx.asm" >/dev/null
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/metal.asm" >/dev/null
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/features.asm" >/dev/null
echo "PASS: metal_gfx.asm, metal.asm, features.asm statically proven."

echo "=== 2. Zero-byte import, capability parity & static link matrix (darwin_a64 & darwin_x64) ==="
cat > "$TMP/imp_zero.asm" <<'EOF'
import "std/gpu/apple/metal_gfx.asm" as mgfx
import "std/bifrost/drivers/metal.asm" as metal
import "std/bifrost/drivers/features.asm" as features
EOF
for abi in darwin_a64 darwin_x64; do
	"$KY" build --target "$abi" "$TMP/imp_zero.asm" -o "$TMP/imp_zero_$abi.bin"
	if [ "$(wc -c < "$TMP/imp_zero_$abi.bin")" -ne 0 ]; then
		echo "FAIL: non-zero bytes on import for $abi"
		exit 1
	fi
done

python3 - "$ROOT" > "$TMP/metal_caps.asm" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
matrix = json.loads((root / 'docs/bifrost-capabilities.json').read_text())
print('import "std/bifrost/drivers/features.asm" as features')
print('import "std/bifrost/types.asm" as bt')
mask = ' | '.join('bt.CAP_' + key for key in matrix['operations'])
flags = matrix['drivers']['METAL']['flags']
assert 'INDEXED' in flags, f'METAL missing INDEXED in capabilities json: {flags}'
expected = ' | '.join('bt.CAP_' + key for key in flags)
print(f'assert (features.METAL & ({mask})) == ({expected})')
PY
for abi in darwin_a64 darwin_x64 sysv_x64 aapcs64; do
	"$KY" build --target "$abi" "$TMP/metal_caps.asm" -o "$TMP/metal_caps_$abi.bin"
done

awk '/^struct DriverOps,/ { ops=1; next } ops && /^end/ { exit }
     ops { sub(/:/,"",$1); print "qword bfs." $1 }' "$ROOT/std/bifrost/types.asm" > "$TMP/verbs.asm"
for abi in darwin_a64 darwin_x64; do
	cat > "$TMP/static_metal.asm" <<'EOF'
import "std/bifrost/static.asm" as bfs
import "std/bifrost/drivers/metal.asm" as expected
emit bfs.core
assert bfs.open == expected.open_device
qword bfs.format_usage
qword bfs.bind_programs
qword bfs.binding_view
EOF
	cat "$TMP/verbs.asm" >> "$TMP/static_metal.asm"
	"$KY" build --target "$abi" --gpu apple_msl "$TMP/static_metal.asm" -o "$TMP/static_metal_$abi.bin"
done
echo "PASS: 0-byte import, capability parity, and static link matrix verified for darwin_a64 & darwin_x64."

echo "=== 3. Dual-ABI live execution of darwin_x64 & darwin_a64 Metal indexed direct draws ==="
cat > "$TMP/darwin_blob.asm" <<'EOF'
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/metal.asm" as metal
import "std/gpu/apple/metal_gfx.asm" as mgfx

align 16
blob_base:
	qword metal.draw - blob_base
	qword metal.draw_indirect - blob_base
	qword metal._exec_draw - blob_base
	qword mgfx.draw_indexed_sync - blob_base
	qword metal.MetalDev.SIZE
	qword metal.MetalPipe.SIZE
	qword metal.MetalSlabRec.SIZE
	qword metal.MetalDev.res_tbl
	qword metal.MetalDev.mctx
	qword metal.MetalDev.slab_cap
	qword metal.MetalDev.slab_ptr
	qword metal.MetalDev.pass_color0
	qword metal.MetalDev.pass_color1
	qword metal.MetalPipe.gpipe

emit core.text
emit metal.core
EOF

"$KY" build --target darwin_x64 "$TMP/darwin_blob.asm" -o "$TMP/darwin_x64_blob.bin"
"$KY" build --target darwin_a64 "$TMP/darwin_blob.asm" -o "$TMP/darwin_a64_blob.bin"

run_arch_test() {
	local host_abi="$1"
	local darwin_abi="$2"
	local blob_path="$3"
	local runner="$4"
	local out_bin="$TMP/metal_idx_${darwin_abi}"

	cat > "$TMP/runner_${darwin_abi}.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/bifrost/types.asm" as bt
import "std/gpu/apple/metal_rt.asm" as mtl
import "std/gpu/apple/metal_gfx.asm" as mgfx

SEL_OTHER         = 1
SEL_SET_VBUF      = 101
SEL_DRAW_IDX_INST = 102
SEL_DRAW_INST     = 103

struct Rec, layout=c
	vb_calls:        u64
	vb_buf:          u64
	vb_off:          u64
	draw_idx_calls:  u64
	draw_prim_calls: u64
	prim:            u64
	idx_count:       u64
	idx_type:        u64
	idx_buf:         u64
	idx_off:         u64
	inst_cnt:        u64
	base_vertex:     i64
	base_inst:       u64
end

org 0x400000
emit elf.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let blob @ abi.s0, procs @ abi.s1, dev @ abi.s2, cur @ abi.s3, pipe_h @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			addr.near @blob, darwin_blob

			// Init mock MetalProcs
			addr.near @procs, g_procs
			addr.near @t0, mock_create_dev
			mem64[procs + mtl.MetalProcs.mtl_create_default_device] = t0
			addr.near @t0, mock_get_class
			mem64[procs + mtl.MetalProcs.objc_get_class] = t0
			addr.near @t0, mock_sel_reg
			mem64[procs + mtl.MetalProcs.sel_register_name] = t0
			addr.near @t0, mock_msg_send
			mem64[procs + mtl.MetalProcs.objc_msg_send] = t0
			addr.near @t0, mock_pool_push
			mem64[procs + mtl.MetalProcs.autorelease_pool_push] = t0
			addr.near @t0, mock_pool_pop
			mem64[procs + mtl.MetalProcs.autorelease_pool_pop] = t0

			// Setup MetalDev
			addr.near @dev, g_dev
			t0 = mem64[blob + 64] // MetalDev.mctx
			t1 := dev
			t1 += t0
			mem64[t1 + mtl.MetalCtx.procs] = procs
			movi @t0, 0xdead0001
			mem64[t1 + mtl.MetalCtx.device] = t0
			movi @t0, 0xdead0002
			mem64[t1 + mtl.MetalCtx.queue] = t0

			// Setup ResTable (slot 1 = PIPELINE -> g_pipe)
			addr.near @cur, g_slots
			t0 = mem64[blob + 56] // MetalDev.res_tbl
			t1 := dev
			t1 += t0
			mem64[t1 + bt.ResTable.slots] = cur
			t0 = 4
			mem32[t1 + bt.ResTable.cap] = t0:32
			mem32[t1 + bt.ResTable.bump] = t0:32
			// Slot 1 at g_slots + bt.ResSlot.SIZE
			t1 := cur
			t1 += bt.ResSlot.SIZE
			t0 = bt.ResKind.PIPELINE
			mem32[t1 + bt.ResSlot.kind] = t0:32
			t0 = 1
			mem32[t1 + bt.ResSlot.gen] = t0:32
			addr.near @t0, g_pipe
			mem64[t1 + bt.ResSlot.aux0] = t0
			// Pipe handle = (gen=1 << 32) | idx=1
			movi @pipe_h, 0x0000000100000001

			// Setup color0 slot 2 at g_slots + 2*ResSlot.SIZE
			t1 := cur
			t1 += bt.ResSlot.SIZE
			t1 += bt.ResSlot.SIZE
			movi @t0, 0xc0100001
			mem64[t1 + bt.ResSlot.aux0] = t0
			t0 = 64
			mem32[t1 + bt.ResSlot.w] = t0:32
			mem32[t1 + bt.ResSlot.h] = t0:32
			t0 = mem64[blob + 88] // MetalDev.pass_color0
			mem64[dev + t0] = t1

			// Setup MetalPipe.gpipe fields
			addr.near @t1, g_pipe
			t0 = mem64[blob + 104] // MetalPipe.gpipe
			t1 += t0
			movi @t0, 0x50500001
			mem64[t1 + mgfx.MetalGfxPipe.pso] = t0
			movi @t0, 0x50500002
			mem64[t1 + mgfx.MetalGfxPipe.dss] = t0
			movi @t0, 0x50500003
			mem64[t1 + mgfx.MetalGfxPipe.samp] = t0

			// Setup 2 slabs in g_slabs:
			// slab[0]: va=0x100000, sz=4096, mtl=0x1111 (VB)
			// slab[1]: va=0x200000, sz=1024, mtl=0x2222 (IB)
			addr.near @cur, g_slabs
			t0 = mem64[blob + 72] // MetalDev.slab_cap
			t1 = 4
			mem32[dev + t0] = t1:32
			t0 = mem64[blob + 80] // MetalDev.slab_ptr
			mem64[dev + t0] = cur

			movi @t0, 0x100000
			mem64[cur + 0] = t0
			movi @t0, 4096
			mem64[cur + 8] = t0
			movi @t0, 0x1111
			mem64[cur + 16] = t0

			t1 = mem64[blob + 48] // MetalSlabRec.SIZE
			cur += t1
			movi @t0, 0x200000
			mem64[cur + 0] = t0
			movi @t0, 1024
			mem64[cur + 8] = t0
			movi @t0, 0x2222
			mem64[cur + 16] = t0

			// Setup Cmd in IN_PASS state
			addr.near @cur, g_cmd
			addr.near @t0, g_ib
			mem64[cur + bt.Cmd.ib_cpu_va] = t0
			movi @t0, 4096
			mem64[cur + bt.Cmd.ib_cap] = t0
			t0 = bt.CmdState.IN_PASS
			mem32[cur + bt.Cmd.state] = t0:32

			// ---- Test 1: U16 indexed direct draw with non-zero VB/IB slab offsets, first_index=5, vertex_offset=-7, instances=3 ----
			invoke reset_rec
			addr.near @a0, g_draw
			invoke zero_draw
			mem64[a0 + bt.Draw.pipeline] = pipe_h
			movi @t0, 0x100040 // VB slab + 64
			mem64[a0 + bt.Draw.vb_va] = t0
			movi @t0, 0x200012 // IB slab + 18 (2-byte aligned)
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = bt.IndexType.U16
			mem32[a0 + bt.Draw.idx_type] = t0:32
			t0 = 36
			mem32[a0 + bt.Draw.count] = t0:32
			t0 = 3
			mem32[a0 + bt.Draw.instances] = t0:32
			movi @t0, -7
			mem32[a0 + bt.Draw.vertex_offset] = t0:32
			t0 = 32
			mem32[a0 + bt.Draw.vb_stride] = t0:32
			t0 = 5
			mem32[a0 + bt.Draw.first_index] = t0:32

			// Record via metal.draw
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 10
				invoke proc.exit
			end

			// Execute via metal._exec_draw
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 11
				invoke proc.exit
			end

			addr.near @t1, g_rec
			t0 = mem64[t1 + Rec.vb_calls]
			if t0 ~= 1 then
				a0 = 12
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.vb_buf]
			movi @a1, 0x1111
			if t0 ~= a1 then
				a0 = 13
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.vb_off]
			if t0 ~= 64 then
				a0 = 14
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.draw_idx_calls]
			if t0 ~= 1 then
				a0 = 15
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.draw_prim_calls]
			if t0 ~= 0 then
				a0 = 16
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.prim]
			if t0 ~= 3 then
				a0 = 17
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.idx_count]
			if t0 ~= 36 then
				a0 = 18
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.idx_type]
			if t0 ~= 0 then
				a0 = 19
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.idx_buf]
			movi @a1, 0x2222
			if t0 ~= a1 then
				a0 = 20
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.idx_off]
			if t0 ~= 28 then
				a0 = 21
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.inst_cnt]
			if t0 ~= 3 then
				a0 = 22
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.base_vertex]
			movi @a1, -7
			if t0 ~= a1 then
				a0 = 23
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.base_inst]
			if t0 ~= 0 then
				a0 = 24
				invoke proc.exit
			end

			// ---- Test 2: U32 indexed direct draw, instances=0 -> 1, vertex_offset=+12, first_index=7 ----
			invoke reset_rec
			addr.near @a0, g_draw
			invoke zero_draw
			mem64[a0 + bt.Draw.pipeline] = pipe_h
			movi @t0, 0x100000
			mem64[a0 + bt.Draw.vb_va] = t0
			movi @t0, 0x200010 // IB slab + 16
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = bt.IndexType.U32
			mem32[a0 + bt.Draw.idx_type] = t0:32
			t0 = 12
			mem32[a0 + bt.Draw.count] = t0:32
			t0 = 0 // defaults to 1
			mem32[a0 + bt.Draw.instances] = t0:32
			t0 = 12
			mem32[a0 + bt.Draw.vertex_offset] = t0:32
			t0 = 7
			mem32[a0 + bt.Draw.first_index] = t0:32

			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 30
				invoke proc.exit
			end

			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 31
				invoke proc.exit
			end

			addr.near @t1, g_rec
			t0 = mem64[t1 + Rec.draw_idx_calls]
			if t0 ~= 1 then
				a0 = 32
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.idx_type]
			if t0 ~= 1 then
				a0 = 33
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.idx_off]
			if t0 ~= 44 then
				a0 = 34
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.inst_cnt]
			if t0 ~= 1 then
				a0 = 35
				invoke proc.exit
			end
			t0 = mem64[t1 + Rec.base_vertex]
			if t0 ~= 12 then
				a0 = 36
				invoke proc.exit
			end

			// ---- Test 3: count == 0 at exact slab end -> OK, 0 draw calls ----
			invoke reset_rec
			addr.near @a0, g_draw
			invoke zero_draw
			mem64[a0 + bt.Draw.pipeline] = pipe_h
			movi @t0, 0x200000
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = bt.IndexType.U16
			mem32[a0 + bt.Draw.idx_type] = t0:32
			t0 = 0
			mem32[a0 + bt.Draw.count] = t0:32
			t0 = 512 // 512 * 2 == 1024 == slab.sz
			mem32[a0 + bt.Draw.first_index] = t0:32

			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 40
				invoke proc.exit
			end
			addr.near @t1, g_rec
			t0 = mem64[t1 + Rec.draw_idx_calls]
			if t0 ~= 0 then
				a0 = 41
				invoke proc.exit
			end

			// ---- Test 4: Recording-time guards (metal.draw & metal.draw_indirect) ----
			// 4a: U16 with ib_va == 0 -> INVALID
			addr.near @a0, g_draw
			invoke zero_draw
			t0 = bt.IndexType.U16
			mem32[a0 + bt.Draw.idx_type] = t0:32
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 50
				invoke proc.exit
			end

			// 4b: U16 misaligned ib_va -> INVALID
			addr.near @a0, g_draw
			movi @t0, 0x200001
			mem64[a0 + bt.Draw.ib_va] = t0
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 51
				invoke proc.exit
			end

			// 4c: U32 2-byte aligned ib_va -> INVALID
			addr.near @a0, g_draw
			t0 = bt.IndexType.U32
			mem32[a0 + bt.Draw.idx_type] = t0:32
			movi @t0, 0x200002
			mem64[a0 + bt.Draw.ib_va] = t0
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 52
				invoke proc.exit
			end

			// 4d: Unknown idx_type=99 -> UNSUPPORTED
			addr.near @a0, g_draw
			t0 = 99
			mem32[a0 + bt.Draw.idx_type] = t0:32
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.UNSUPPORTED
			if r0 ~= t1 then
				a0 = 53
				invoke proc.exit
			end

			// 4e: Indexed with first_vertex != 0 -> UNSUPPORTED
			addr.near @a0, g_draw
			invoke zero_draw
			t0 = bt.IndexType.U16
			mem32[a0 + bt.Draw.idx_type] = t0:32
			movi @t0, 0x200000
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = 1
			mem32[a0 + bt.Draw.first_vertex] = t0:32
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.UNSUPPORTED
			if r0 ~= t1 then
				a0 = 54
				invoke proc.exit
			end

			// 4f: Indexed with first_instance != 0 -> UNSUPPORTED
			addr.near @a0, g_draw
			t0 = 0
			mem32[a0 + bt.Draw.first_vertex] = t0:32
			t0 = 1
			mem32[a0 + bt.Draw.first_instance] = t0:32
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.UNSUPPORTED
			if r0 ~= t1 then
				a0 = 55
				invoke proc.exit
			end

			// 4g: Unindexed with first_index != 0 -> UNSUPPORTED
			addr.near @a0, g_draw
			invoke zero_draw
			t0 = 1
			mem32[a0 + bt.Draw.first_index] = t0:32
			a0 := cur
			addr.near @a1, g_draw
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.UNSUPPORTED
			if r0 ~= t1 then
				a0 = 56
				invoke proc.exit
			end

			// 4h: draw_indirect with idx_type=U16 -> UNSUPPORTED
			addr.near @a1, g_idraw
			movi @t0, 0x200000
			mem64[a1 + bt.IndirectDraw.args_va] = t0
			t0 = bt.IndexType.U16
			mem32[a1 + bt.IndirectDraw.idx_type] = t0:32
			a0 := cur
			t0 = mem64[blob + 8]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.UNSUPPORTED
			if r0 ~= t1 then
				a0 = 57
				invoke proc.exit
			end

			// ---- Test 5: Execution-time offset & span guards (_exec_draw) ----
			// 5a: ib_va not in any slab -> INVALID
			addr.near @a0, g_draw
			invoke zero_draw
			mem64[a0 + bt.Draw.pipeline] = pipe_h
			t0 = bt.IndexType.U16
			mem32[a0 + bt.Draw.idx_type] = t0:32
			movi @t0, 0x999000
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = 3
			mem32[a0 + bt.Draw.count] = t0:32
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 60
				invoke proc.exit
			end

			// 5b: span exceeds slab by 2 bytes (off=1020, count=3 U16 = 6B > 4B remaining) -> INVALID
			addr.near @a0, g_draw
			movi @t0, 0x2003fc
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = 3
			mem32[a0 + bt.Draw.count] = t0:32
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 61
				invoke proc.exit
			end

			// 5c: first_index overflow guard (first_index=0xffffffff, count=1) -> INVALID
			addr.near @a0, g_draw
			movi @t0, 0x200000
			mem64[a0 + bt.Draw.ib_va] = t0
			movi @t0, 0xffffffff
			mem32[a0 + bt.Draw.first_index] = t0:32
			t0 = 1
			mem32[a0 + bt.Draw.count] = t0:32
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 62
				invoke proc.exit
			end

			// 5d: vb_va not in any slab -> INVALID
			addr.near @a0, g_draw
			invoke zero_draw
			mem64[a0 + bt.Draw.pipeline] = pipe_h
			movi @t0, 0x888000
			mem64[a0 + bt.Draw.vb_va] = t0
			t0 = bt.IndexType.U16
			mem32[a0 + bt.Draw.idx_type] = t0:32
			movi @t0, 0x200000
			mem64[a0 + bt.Draw.ib_va] = t0
			t0 = 3
			mem32[a0 + bt.Draw.count] = t0:32
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 63
				invoke proc.exit
			end

			// 5e: vb_va misaligned (slab + 2) -> INVALID
			addr.near @a0, g_draw
			movi @t0, 0x100002
			mem64[a0 + bt.Draw.vb_va] = t0
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 64
				invoke proc.exit
			end

			// 5f: unindexed draw with non-zero vb_off -> UNSUPPORTED
			addr.near @a0, g_draw
			invoke zero_draw
			mem64[a0 + bt.Draw.pipeline] = pipe_h
			movi @t0, 0x100004
			mem64[a0 + bt.Draw.vb_va] = t0
			t0 = 3
			mem32[a0 + bt.Draw.count] = t0:32
			a0 := dev
			a1 := pipe_h
			addr.near @a2, g_draw
			t0 = mem64[blob + 16]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.UNSUPPORTED
			if r0 ~= t1 then
				a0 = 65
				invoke proc.exit
			end

			// ---- Test 6: Direct mgfx.draw_indexed_sync guards ----
			// Null idx_desc -> -1
			t0 = mem64[blob + 64]
			a0 := dev
			a0 += t0
			addr.near @a1, g_pipe
			t0 = mem64[blob + 104]
			a1 += t0
			addr.near @a2, g_mdd
			a3 = 0
			t0 = mem64[blob + 24]
			t0 += blob
			invoke_ind @t0
			movi @t1, -1
			if r0 ~= t1 then
				a0 = 70
				invoke proc.exit
			end

			// Misaligned vb_offset with vb == 0 -> -1
			addr.near @a3, g_mid
			addr.near @t0, g_mbuf
			movi @t1, 0x2222
			mem64[t0 + mtl.MetalBuf.mtl_buf] = t1
			t1 = 64
			mem64[t0 + mtl.MetalBuf.size] = t1
			mem64[a3 + mgfx.MetalIndexedDraw.idx_buf] = t0
			t1 = 0
			mem64[a3 + mgfx.MetalIndexedDraw.idx_offset] = t1
			mem32[a3 + mgfx.MetalIndexedDraw.idx_type] = t1:32
			t1 = 4
			mem64[a3 + mgfx.MetalIndexedDraw.vb_offset] = t1
			t0 = mem64[blob + 64]
			a0 := dev
			a0 += t0
			addr.near @a1, g_pipe
			t0 = mem64[blob + 104]
			a1 += t0
			addr.near @a2, g_mdd
			t0 = 0
			mem64[a2 + mgfx.MetalDrawDesc.vb] = t0
			t0 = 3
			mem32[a2 + mgfx.MetalDrawDesc.vcount] = t0:32
			t0 = mem64[blob + 24]
			t0 += blob
			invoke_ind @t0
			movi @t1, -1
			if r0 ~= t1 then
				a0 = 71
				invoke proc.exit
			end

			addr.near @a3, g_mid
			t1 = 64
			mem64[a3 + mgfx.MetalIndexedDraw.vb_offset] = t1
			addr.near @a2, g_mdd
			addr.near @t0, g_mbuf
			mem64[a2 + mgfx.MetalDrawDesc.vb] = t0
			addr.near @a1, g_pipe
			t0 = mem64[blob + 104]
			a1 += t0
			a0 := dev
			t0 = mem64[blob + 64]
			a0 += t0
			t0 = mem64[blob + 24]
			t0 += blob
			invoke_ind @t0
			movi @t1, -1
			if r0 ~= t1 then
				a0 = 72
				invoke proc.exit
			end

			a0 = 0
			invoke proc.exit
		end
	end

reset_rec:
	do
		let p @ abi.t0, i @ abi.t1, z @ abi.arg0
		addr.near @p, g_rec
		i = 0
		z = 0
		while i <u Rec.SIZE do
			mem64[p + i] = z
			i += 8
		end
		ret
	end

zero_draw:
	do
		let p @ abi.arg0, i @ abi.t0, z @ abi.t1
		i = 0
		z = 0
		while i <u bt.Draw.SIZE do
			mem64[p + i] = z
			i += 8
		end
		ret
	end

mock_create_dev:
	do
		let r0 @ abi.ret0
		movi @r0, 0x1000
		ret
	end

mock_get_class:
	do
		let r0 @ abi.ret0
		movi @r0, 0x1001
		ret
	end

mock_pool_push:
	do
		let r0 @ abi.ret0
		movi @r0, 0x2001
		ret
	end

mock_pool_pop:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end

_streq:
	do
		let a @ abi.arg0, b @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		.lp:
		t0:32 = mem8[a]
		t1:32 = mem8[b]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		if t0:32 == 0 then
			r0 = 1
			ret
		end
		a += 1
		b += 1
		goto .lp
	end

mock_sel_reg:
	do
		let s @ abi.s0, a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			s := a0
			addr.near @a1, s_set_vbuf
			invoke _streq
			if r0 ~= 0 then
				r0 = SEL_SET_VBUF
				goto .done
			end
			a0 := s
			addr.near @a1, s_draw_idx_inst
			invoke _streq
			if r0 ~= 0 then
				r0 = SEL_DRAW_IDX_INST
				goto .done
			end
			a0 := s
			addr.near @a1, s_draw_inst
			invoke _streq
			if r0 ~= 0 then
				r0 = SEL_DRAW_INST
				goto .done
			end
			r0 = SEL_OTHER
			.done:
		end
		ret
	end

mock_msg_send:
	if_arch x86_64
		cmp rsi, SEL_SET_VBUF
		je .ms_vbuf
		cmp rsi, SEL_DRAW_IDX_INST
		je .ms_didx
		cmp rsi, SEL_DRAW_INST
		je .ms_dprim
		mov rax, 0x3001
		ret
	.ms_vbuf:
		cmp r8, 5
		jne .ms_ret
		lea r10, [rel g_rec]
		add qword [r10 + Rec.vb_calls], 1
		mov [r10 + Rec.vb_buf], rdx
		mov [r10 + Rec.vb_off], rcx
		jmp .ms_ret
	.ms_didx:
		lea r10, [rel g_rec]
		add qword [r10 + Rec.draw_idx_calls], 1
		mov [r10 + Rec.prim], rdx
		mov [r10 + Rec.idx_count], rcx
		mov [r10 + Rec.idx_type], r8
		mov [r10 + Rec.idx_buf], r9
		mov r11, [rsp + 8]
		mov [r10 + Rec.idx_off], r11
		mov r11, [rsp + 16]
		mov [r10 + Rec.inst_cnt], r11
		mov r11, [rsp + 24]
		mov [r10 + Rec.base_vertex], r11
		mov r11, [rsp + 32]
		mov [r10 + Rec.base_inst], r11
		jmp .ms_ret
	.ms_dprim:
		lea r10, [rel g_rec]
		add qword [r10 + Rec.draw_prim_calls], 1
	.ms_ret:
		mov rax, 0x3001
		ret
	elseif_arch aarch64
		cmp x1, SEL_SET_VBUF
		b.eq .ms_vbuf
		cmp x1, SEL_DRAW_IDX_INST
		b.eq .ms_didx
		cmp x1, SEL_DRAW_INST
		b.eq .ms_dprim
		mov x0, 0x3001
		ret
	.ms_vbuf:
		cmp x4, 5
		b.ne .ms_ret
		adr x10, g_rec
		ldr x11, [x10, Rec.vb_calls]
		add x11, x11, 1
		str x11, [x10, Rec.vb_calls]
		str x2, [x10, Rec.vb_buf]
		str x3, [x10, Rec.vb_off]
		b .ms_ret
	.ms_didx:
		adr x10, g_rec
		ldr x11, [x10, Rec.draw_idx_calls]
		add x11, x11, 1
		str x11, [x10, Rec.draw_idx_calls]
		str x2, [x10, Rec.prim]
		str x3, [x10, Rec.idx_count]
		str x4, [x10, Rec.idx_type]
		str x5, [x10, Rec.idx_buf]
		str x6, [x10, Rec.idx_off]
		str x7, [x10, Rec.inst_cnt]
		ldr x11, [sp, 0]
		str x11, [x10, Rec.base_vertex]
		ldr x11, [sp, 8]
		str x11, [x10, Rec.base_inst]
		b .ms_ret
	.ms_dprim:
		adr x10, g_rec
		ldr x11, [x10, Rec.draw_prim_calls]
		add x11, x11, 1
		str x11, [x10, Rec.draw_prim_calls]
	.ms_ret:
		mov x0, 0x3001
		ret
	end

s_set_vbuf:      byte "setVertexBuffer:offset:atIndex:", 0
s_draw_idx_inst: byte "drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:", 0
s_draw_inst:     byte "drawPrimitives:vertexStart:vertexCount:instanceCount:", 0

emit proc.text

align 16
darwin_blob:
	incbin "$blob_path"

align 4096
_text_end:
align 16
g_rec:   fill Rec.SIZE, 0
g_procs: fill mtl.MetalProcs.SIZE, 0
g_dev:   fill 512, 0
g_pipe:  fill 256, 0
g_slots: fill 512, 0
g_slabs: fill 256, 0
g_cmd:   fill bt.Cmd.SIZE, 0
g_ib:    fill 4096, 0
g_draw:  fill bt.Draw.SIZE, 0
g_idraw: fill bt.IndirectDraw.SIZE, 0
g_mdd:   fill mgfx.MetalDrawDesc.SIZE, 0
g_mid:   fill mgfx.MetalIndexedDraw.SIZE, 0
g_mbuf:  fill mtl.MetalBuf.SIZE, 0

align 4096
_mem_end:
EOF

	"$KY" build --target "$host_abi" "$TMP/runner_${darwin_abi}.asm" -o "$out_bin"
	chmod +x "$out_bin"
	if [ -n "$runner" ]; then
		"$runner" "$out_bin"
	else
		"$out_bin"
	fi
	echo "PASS: ${darwin_abi} live mock-ObjC indexed direct draw harness exited 0!"
}

run_arch_test sysv_x64 darwin_x64 "$TMP/darwin_x64_blob.bin" ""
if command -v qemu-aarch64 >/dev/null 2>&1; then
	run_arch_test aapcs64 darwin_a64 "$TMP/darwin_a64_blob.bin" qemu-aarch64
else
	echo "SKIP: qemu-aarch64 not found; darwin_a64 static/build checks passed."
fi

echo "ALL BIFROST METAL INDEXED DIRECT DRAW TESTS PASSED!"
