#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_bifrost_metal_inline_compute.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Static contract & pin-safe proofs for Metal inline compute snapshots ==="
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/metal.asm" >/dev/null
"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/bifrost/drivers/features.asm" >/dev/null
echo "PASS: metal.asm and features.asm statically proven across all 6 ABIs."

echo "=== 2. Zero-byte import, capability parity & static link matrix (darwin_a64 & darwin_x64) ==="
cat > "$TMP/imp_zero.asm" <<'EOF'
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
assert 'INLINE_COMPUTE' in flags, f'METAL missing INLINE_COMPUTE in capabilities json: {flags}'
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
echo "PASS: 0-byte import, CAP_INLINE_COMPUTE parity, and static link matrix verified."

echo "=== 3. Dual-ABI live execution of darwin_x64 & darwin_a64 Metal inline compute push snapshots ==="
cat > "$TMP/darwin_blob.asm" <<'EOF'
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/metal.asm" as metal

align 16
blob_base:
	qword metal.dispatch - blob_base
	qword metal.submit - blob_base
	qword metal.MetalDev.res_tbl
	qword metal.MetalDev.mctx
	qword metal.MetalDev.const_buf
	qword metal.MetalDev.slab_cap
	qword metal.MetalDev.slab_ptr
	qword metal.MetalPipe.kernel
	qword metal.MetalPipe.local_x
	qword metal.MetalPipe.local_y
	qword metal.MetalPipe.local_z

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
	local out_bin="$TMP/metal_ic_${darwin_abi}"

	cat > "$TMP/runner_${darwin_abi}.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/bifrost/types.asm" as bt
import "std/gpu/apple/metal_rt.asm" as mtl

SEL_OTHER   = 1
SEL_SET_BUF = 101
SEL_DISP_TG = 102

struct Rec, layout=c
	dispatch_calls: u64
	cur_buf0:       u64
	offsets:        u64[5]
	cur_unif:       u64
	seen_buf0:      u64[4]
	seen_unif:      u64[4]
	snap:           u32[32]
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

			// Setup MetalDev + Device wrapper
			addr.near @dev, g_dev
			addr.near @t0, g_device
			mem64[t0 + bt.Device.state] = dev

			t0 = mem64[blob + 24] // MetalDev.mctx
			t1 := dev
			t1 += t0
			mem64[t1 + mtl.MetalCtx.procs] = procs
			movi @t0, 0xdead0001
			mem64[t1 + mtl.MetalCtx.device] = t0
			movi @t0, 0xdead0002
			mem64[t1 + mtl.MetalCtx.queue] = t0

			// Setup MetalDev.const_buf
			t0 = mem64[blob + 32] // MetalDev.const_buf
			t1 := dev
			t1 += t0
			movi @t0, 0x9999
			mem64[t1 + mtl.MetalBuf.mtl_buf] = t0
			addr.near @t0, g_const_mem
			mem64[t1 + mtl.MetalBuf.cpu_ptr] = t0
			movi @t0, 4096
			mem64[t1 + mtl.MetalBuf.size] = t0

			// Setup ResTable (slot 1 = PIPELINE -> g_pipe)
			addr.near @cur, g_slots
			t0 = mem64[blob + 16] // MetalDev.res_tbl
			t1 := dev
			t1 += t0
			mem64[t1 + bt.ResTable.slots] = cur
			t0 = 4
			mem32[t1 + bt.ResTable.cap] = t0:32
			mem32[t1 + bt.ResTable.bump] = t0:32

			t1 := cur
			t1 += bt.ResSlot.SIZE
			t0 = bt.ResKind.PIPELINE
			mem32[t1 + bt.ResSlot.kind] = t0:32
			t0 = 1
			mem32[t1 + bt.ResSlot.gen] = t0:32
			addr.near @t0, g_pipe
			mem64[t1 + bt.ResSlot.aux0] = t0
			movi @pipe_h, 0x0000000100000001

			// Setup MetalPipe compute kernel & workgroup size
			addr.near @cur, g_pipe
			t0 = mem64[blob + 56] // MetalPipe.kernel
			t1 := cur
			t1 += t0
			movi @t0, 0x50500001
			mem64[t1 + mtl.MetalKernel.pso] = t0
			t0 = mem64[blob + 64] // local_x
			t1 = 64
			mem32[cur + t0] = t1:32
			t0 = mem64[blob + 72] // local_y
			t1 = 1
			mem32[cur + t0] = t1:32
			t0 = mem64[blob + 80] // local_z
			mem32[cur + t0] = t1:32

			// Setup 1 slab: va=0x100000, sz=4096, mtl=0x1111
			addr.near @cur, g_slabs
			t0 = mem64[blob + 40] // MetalDev.slab_cap
			t1 = 2
			mem32[dev + t0] = t1:32
			t0 = mem64[blob + 48] // MetalDev.slab_ptr
			mem64[dev + t0] = cur
			movi @t0, 0x100000
			mem64[cur + 0] = t0
			movi @t0, 4096
			mem64[cur + 8] = t0
			movi @t0, 0x1111
			mem64[cur + 16] = t0

			// ---- Test 1: Single dispatch with 32B inline push, caller buffer clobbered before submit ----
			invoke reset_rec
			addr.near @cur, g_cmd
			invoke reset_cmd

			// Fill g_push with pattern A: 0x11111111 .. 0x88888888
			addr.near @a0, g_push
			movi @t0, 0x11111111
			mem32[a0 + 0] = t0:32
			movi @t0, 0x22222222
			mem32[a0 + 4] = t0:32
			movi @t0, 0x33333333
			mem32[a0 + 8] = t0:32
			movi @t0, 0x44444444
			mem32[a0 + 12] = t0:32
			movi @t0, 0x55555555
			mem32[a0 + 16] = t0:32
			movi @t0, 0x66666666
			mem32[a0 + 20] = t0:32
			movi @t0, 0x77777777
			mem32[a0 + 24] = t0:32
			movi @t0, 0x88888888
			mem32[a0 + 28] = t0:32

			addr.near @a0, g_disp
			invoke zero_disp
			mem64[a0 + bt.Dispatch.pipeline] = pipe_h
			movi @t0, 0x100040
			mem64[a0 + bt.Dispatch.buf_va + 0] = t0
			movi @t0, 0x100C00
			mem64[a0 + bt.Dispatch.buf_va + 24] = t0
			// An inline push takes precedence over a borrowed uniform range.
			mem64[a0 + bt.Dispatch.unif_va] = t0
			t0 = 4
			mem32[a0 + bt.Dispatch.gx] = t0:32
			t0 = 1
			mem32[a0 + bt.Dispatch.gy] = t0:32
			mem32[a0 + bt.Dispatch.gz] = t0:32
			addr.near @t0, g_push
			mem64[a0 + bt.Dispatch.push_ptr] = t0
			t0 = 32
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32

			// Record via metal.dispatch
			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 10
				invoke proc.exit
			end

			// Verify packet size is 16 + 80 + 32 = 128
			t0 = mem64[cur + bt.Cmd.cursor]
			if t0 ~= 128 then
				a0 = 11
				invoke proc.exit
			end

			// Clobber caller's g_push before submit!
			addr.near @a0, g_push
			movi @t0, 0xdeadbeef
			mem32[a0 + 0] = t0:32
			mem32[a0 + 4] = t0:32
			mem32[a0 + 8] = t0:32
			mem32[a0 + 12] = t0:32
			mem32[a0 + 16] = t0:32
			mem32[a0 + 20] = t0:32
			mem32[a0 + 24] = t0:32
			mem32[a0 + 28] = t0:32

			// Submit via metal.submit
			addr.near @a0, g_device
			a1 = 0
			a2 := cur
			addr.near @a3, g_fence
			t0 = mem64[blob + 8]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 12
				invoke proc.exit
			end

			addr.near @a0, g_rec
			t0 = mem64[a0 + Rec.dispatch_calls]
			if t0 ~= 1 then
				a0 = 13
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.offsets]
			if t0 ~= 64 then
				a0 = 81
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.offsets + 24]
			if t0 ~= 3072 then
				a0 = 82
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.offsets + 32]
			if t0 ~= 0 then
				a0 = 83
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.seen_buf0 + 0]
			movi @t1, 0x1111
			if t0 ~= t1 then
				a0 = 14
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.seen_unif + 0]
			movi @t1, 0x9999
			if t0 ~= t1 then
				a0 = 15
				invoke proc.exit
			end
			// Verify captured snapshot matches pattern A, not 0xdeadbeef
			t0:32 = mem32[a0 + Rec.snap + 0]
			movi @t1, 0x11111111
			if t0:32 ~= t1:32 then
				a0 = 16
				invoke proc.exit
			end
			t0:32 = mem32[a0 + Rec.snap + 12]
			movi @t1, 0x44444444
			if t0:32 ~= t1:32 then
				a0 = 17
				invoke proc.exit
			end
			t0:32 = mem32[a0 + Rec.snap + 28]
			movi @t1, 0x88888888
			if t0:32 ~= t1:32 then
				a0 = 18
				invoke proc.exit
			end

			// ---- Test 2: Back-to-back dispatches (20B unaligned + 32B + 0B no-push) reusing g_push ----
			invoke reset_rec
			addr.near @cur, g_cmd
			invoke reset_cmd

			// Dispatch #0: 20 bytes (pattern B: 0xa1..0xa5)
			addr.near @a0, g_push
			movi @t0, 0xa1000001
			mem32[a0 + 0] = t0:32
			movi @t0, 0xa2000002
			mem32[a0 + 4] = t0:32
			movi @t0, 0xa3000003
			mem32[a0 + 8] = t0:32
			movi @t0, 0xa4000004
			mem32[a0 + 12] = t0:32
			movi @t0, 0xa5000005
			mem32[a0 + 16] = t0:32

			addr.near @a0, g_disp
			invoke zero_disp
			mem64[a0 + bt.Dispatch.pipeline] = pipe_h
			addr.near @t0, g_push
			mem64[a0 + bt.Dispatch.push_ptr] = t0
			t0 = 20
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32

			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 20
				invoke proc.exit
			end
			// 16 + 80 + 20 = 116 -> rounded up to 8-byte alignment = 120
			t0 = mem64[cur + bt.Cmd.cursor]
			if t0 ~= 120 then
				a0 = 21
				invoke proc.exit
			end

			// Overwrite g_push with pattern C (32 bytes: 0xb1..0xb8) and record Dispatch #1
			addr.near @a0, g_push
			movi @t0, 0xb1000001
			mem32[a0 + 0] = t0:32
			movi @t0, 0xb2000002
			mem32[a0 + 4] = t0:32
			movi @t0, 0xb3000003
			mem32[a0 + 8] = t0:32
			movi @t0, 0xb4000004
			mem32[a0 + 12] = t0:32
			movi @t0, 0xb5000005
			mem32[a0 + 16] = t0:32
			movi @t0, 0xb6000006
			mem32[a0 + 20] = t0:32
			movi @t0, 0xb7000007
			mem32[a0 + 24] = t0:32
			movi @t0, 0xb8000008
			mem32[a0 + 28] = t0:32

			addr.near @a0, g_disp
			t0 = 32
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32
			// Use cur_pipe (pipeline = 0)
			t0 = 0
			mem64[a0 + bt.Dispatch.pipeline] = t0

			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 22
				invoke proc.exit
			end

			// Reject missing push storage before recording a no-push dispatch.
			addr.near @a0, g_push
			movi @t0, 0xcccccccc
			mem32[a0 + 0] = t0:32
			addr.near @a0, g_disp
			t0 = 0
			mem64[a0 + bt.Dispatch.push_ptr] = t0
			t0 = 32
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32

			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0:32 ~= t1:32 then
				a0 = 24
				invoke proc.exit
			end
			a0 := cur
			addr.near @a1, g_disp
			t0 = 0
			mem32[a1 + bt.Dispatch.push_bytes] = t0:32
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 23
				invoke proc.exit
			end

			// The fourth dispatch borrows a uniform slice, without an inline push.
			addr.near @a0, g_disp
			movi @t0, 0x100100
			mem64[a0 + bt.Dispatch.unif_va] = t0
			addr.near @t0, g_push
			mem64[a0 + bt.Dispatch.push_ptr] = t0
			t0 = 0
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32

			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 24
				invoke proc.exit
			end

			// Submit all 4 dispatches
			addr.near @a0, g_device
			a1 = 0
			a2 := cur
			addr.near @a3, g_fence
			t0 = mem64[blob + 8]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 25
				invoke proc.exit
			end

			addr.near @a0, g_rec
			t0 = mem64[a0 + Rec.dispatch_calls]
			if t0 ~= 4 then
				a0 = 26
				invoke proc.exit
			end
			// Dispatch 0 saw unif=0x9999 and pattern B
			t0 = mem64[a0 + Rec.seen_unif + 0]
			movi @t1, 0x9999
			if t0 ~= t1 then
				a0 = 27
				invoke proc.exit
			end
			t0:32 = mem32[a0 + Rec.snap + 0]
			movi @t1, 0xa1000001
			if t0:32 ~= t1:32 then
				a0 = 28
				invoke proc.exit
			end
			t0:32 = mem32[a0 + Rec.snap + 16]
			movi @t1, 0xa5000005
			if t0:32 ~= t1:32 then
				a0 = 29
				invoke proc.exit
			end
			// Dispatch 1 saw unif=0x9999 and pattern C (at Rec.snap + 32)
			t0 = mem64[a0 + Rec.seen_unif + 8]
			movi @t1, 0x9999
			if t0 ~= t1 then
				a0 = 30
				invoke proc.exit
			end
			t0:32 = mem32[a0 + Rec.snap + 32]
			movi @t1, 0xb1000001
			if t0:32 ~= t1:32 then
				a0 = 31
				invoke proc.exit
			end
			t0:32 = mem32[a0 + Rec.snap + 60]
			movi @t1, 0xb8000008
			if t0:32 ~= t1:32 then
				a0 = 32
				invoke proc.exit
			end
			// Dispatch 2 has no uniforms. Dispatch 3 binds the slab at offset 256.
			t0 = mem64[a0 + Rec.seen_unif + 16]
			if t0 ~= 0 then
				a0 = 33
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.offsets + 32]
			if t0 ~= 256 then
				a0 = 86
				invoke proc.exit
			end
			t0 = mem64[a0 + Rec.seen_unif + 24]
			movi @t1, 0x1111
			if t0 ~= t1 then
				a0 = 34
				invoke proc.exit
			end

			// A non-null VA one past the slab must not become an unbound argument.
			addr.near @cur, g_cmd
			invoke reset_cmd
			addr.near @a0, g_disp
			invoke zero_disp
			mem64[a0 + bt.Dispatch.pipeline] = pipe_h
			movi @t0, 0x101000
			mem64[a0 + bt.Dispatch.buf_va + 8] = t0
			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob]
			t0 += blob
			invoke_ind @t0
			if r0 ~= bt.Status.OK then
				a0 = 84
				invoke proc.exit
			end
			addr.near @a0, g_device
			a1 = 0
			a2 := cur
			addr.near @a3, g_fence
			t0 = mem64[blob + 8]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0:32 ~= t1:32 then
				a0 = 85
				invoke proc.exit
			end

			// ---- Test 3: push_bytes > MTL_CONST_BYTES (4096) leaves cursor unchanged ----
			addr.near @cur, g_cmd
			invoke reset_cmd
			addr.near @a0, g_disp
			invoke zero_disp
			mem64[a0 + bt.Dispatch.pipeline] = pipe_h
			addr.near @t0, g_big_push
			mem64[a0 + bt.Dispatch.push_ptr] = t0
			movi @t0, 8192
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32

			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.OVERFLOW
			if r0:32 ~= t1:32 then
				a0 = 40
				invoke proc.exit
			end
			t0 = mem64[cur + bt.Cmd.cursor]
			t1 = 0
			if t0 ~= t1 then
				a0 = 41
				invoke proc.exit
			end

			// ---- Test 4: IB overflow when inline push snapshot does not fit ----
			addr.near @cur, g_cmd
			invoke reset_cmd
			t0 = 112 // fits 96B base packet, NOT 128B with 32B snapshot
			mem64[cur + bt.Cmd.ib_cap] = t0
			movi @t0, 0x1234
			mem64[cur + bt.Cmd.cur_pipe] = t0

			addr.near @a0, g_disp
			invoke zero_disp
			mem64[a0 + bt.Dispatch.pipeline] = pipe_h
			addr.near @t0, g_push
			mem64[a0 + bt.Dispatch.push_ptr] = t0
			t0 = 32
			mem32[a0 + bt.Dispatch.push_bytes] = t0:32

			a0 := cur
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.OVERFLOW
			if r0 ~= t1 then
				a0 = 50
				invoke proc.exit
			end
			t0 = mem64[cur + bt.Cmd.cursor]
			if t0 ~= 0 then
				a0 = 51
				invoke proc.exit
			end
			t0:32 = mem32[cur + bt.Cmd.err]
			movi @t1, bt.Status.OVERFLOW
			if t0:32 ~= t1:32 then
				a0 = 52
				invoke proc.exit
			end
			// cur_pipe must remain unchanged on overflow
			t0 = mem64[cur + bt.Cmd.cur_pipe]
			movi @t1, 0x1234
			if t0 ~= t1 then
				a0 = 53
				invoke proc.exit
			end

			// ---- Test 5: Null cmd / null disp -> INVALID ----
			a0 = 0
			addr.near @a1, g_disp
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 60
				invoke proc.exit
			end
			a0 := cur
			a1 = 0
			t0 = mem64[blob + 0]
			t0 += blob
			invoke_ind @t0
			movi @t1, bt.Status.INVALID
			if r0 ~= t1 then
				a0 = 61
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

reset_cmd:
	do
		let cmd @ abi.arg0, t0 @ abi.t0, z @ abi.t1
		addr.near @cmd, g_cmd
		z = 0
		t0 = 0
		while t0 <u bt.Cmd.SIZE do
			mem64[cmd + t0] = z
			t0 += 8
		end
		addr.near @t0, g_ib
		mem64[cmd + bt.Cmd.ib_cpu_va] = t0
		movi @t0, 8192
		mem64[cmd + bt.Cmd.ib_cap] = t0
		t0 = bt.CmdState.RECORDING
		mem32[cmd + bt.Cmd.state] = t0:32
		ret
	end

zero_disp:
	do
		let p @ abi.arg0, i @ abi.t0, z @ abi.t1
		i = 0
		z = 0
		while i <u bt.Dispatch.SIZE do
			mem64[p + i] = z
			i += 8
		end
		ret
	end

_streq:
	do
		let p0 @ abi.arg0, p1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		.lp:
		t0:32 = mem8[p0]
		t1:32 = mem8[p1]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		if t0:32 == 0 then
			r0 = 1
			ret
		end
		p0 += 1
		p1 += 1
		goto .lp
	end

mock_create_dev:
mock_get_class:
mock_pool_push:
mock_pool_pop:
	do
		let r0 @ abi.ret0
		movi @r0, 0x2001
		ret
	end

mock_sel_reg:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, s @ abi.s0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			s := a0
			a0 := s
			addr.near @a1, s_set_buf
			invoke _streq
			if r0 ~= 0 then
				r0 = SEL_SET_BUF
				goto .done
			end
			a0 := s
			addr.near @a1, s_disp_tg
			invoke _streq
			if r0 ~= 0 then
				r0 = SEL_DISP_TG
				goto .done
			end
			r0 = SEL_OTHER
			.done:
		end
		ret
	end

mock_msg_send:
	if_arch x86_64
		cmp rsi, SEL_SET_BUF
		je .ms_set_buf
		cmp rsi, SEL_DISP_TG
		je .ms_disp_tg
		mov rax, 0x3001
		ret
	.ms_set_buf:
		lea r10, [rel g_rec]
		mov [r10 + Rec.offsets + r8 * 8], rcx
		cmp r8, 0
		jne .ms_chk_unif
		mov [r10 + Rec.cur_buf0], rdx
		jmp .ms_ret
	.ms_chk_unif:
		cmp r8, 4
		jne .ms_ret
		mov [r10 + Rec.cur_unif], rdx
		jmp .ms_ret
	.ms_disp_tg:
		lea r10, [rel g_rec]
		mov r11, [r10 + Rec.dispatch_calls]
		cmp r11, 4
		jae .ms_inc
		mov rax, [r10 + Rec.cur_buf0]
		mov [r10 + Rec.seen_buf0 + r11 * 8], rax
		mov rax, [r10 + Rec.cur_unif]
		mov [r10 + Rec.seen_unif + r11 * 8], rax
		// Copy 32B from g_const_mem into Rec.snap + r11*32
		mov rcx, r11
		shl rcx, 5
		lea r8, [r10 + Rec.snap]
		add r8, rcx
		lea r9, [rel g_const_mem]
		mov rax, [r9 + 0]
		mov [r8 + 0], rax
		mov rax, [r9 + 8]
		mov [r8 + 8], rax
		mov rax, [r9 + 16]
		mov [r8 + 16], rax
		mov rax, [r9 + 24]
		mov [r8 + 24], rax
	.ms_inc:
		add r11, 1
		mov [r10 + Rec.dispatch_calls], r11
		xor eax, eax
		mov [r10 + Rec.cur_buf0], rax
		mov [r10 + Rec.cur_unif], rax
	.ms_ret:
		mov rax, 0x3001
		ret
	elseif_arch aarch64
		cmp x1, SEL_SET_BUF
		b.eq .ms_set_buf
		cmp x1, SEL_DISP_TG
		b.eq .ms_disp_tg
		mov x0, 0x3001
		ret
	.ms_set_buf:
		adr x10, g_rec
		add x11, x10, Rec.offsets
		str x3, [x11, x4, lsl 3]
		cmp x4, 0
		b.ne .ms_chk_unif
		str x2, [x10, Rec.cur_buf0]
		b .ms_ret
	.ms_chk_unif:
		cmp x4, 4
		b.ne .ms_ret
		str x2, [x10, Rec.cur_unif]
		b .ms_ret
	.ms_disp_tg:
		adr x10, g_rec
		ldr x11, [x10, Rec.dispatch_calls]
		cmp x11, 4
		b.hs .ms_inc
		ldr x12, [x10, Rec.cur_buf0]
		add x13, x10, Rec.seen_buf0
		str x12, [x13, x11, lsl 3]
		ldr x12, [x10, Rec.cur_unif]
		add x13, x10, Rec.seen_unif
		str x12, [x13, x11, lsl 3]
		// Copy 32B from g_const_mem into Rec.snap + x11*32
		lsl x12, x11, 5
		add x13, x10, Rec.snap
		add x13, x13, x12
		adr x14, g_const_mem
		ldr x15, [x14, 0]
		str x15, [x13, 0]
		ldr x15, [x14, 8]
		str x15, [x13, 8]
		ldr x15, [x14, 16]
		str x15, [x13, 16]
		ldr x15, [x14, 24]
		str x15, [x13, 24]
	.ms_inc:
		add x11, x11, 1
		str x11, [x10, Rec.dispatch_calls]
		str xzr, [x10, Rec.cur_buf0]
		str xzr, [x10, Rec.cur_unif]
	.ms_ret:
		mov x0, 0x3001
		ret
	end

s_set_buf: byte "setBuffer:offset:atIndex:", 0
s_disp_tg: byte "dispatchThreadgroups:threadsPerThreadgroup:", 0

emit proc.text

align 16
darwin_blob:
	incbin "$blob_path"

align 4096
_text_end:
align 16
g_rec:       fill Rec.SIZE, 0
g_procs:     fill mtl.MetalProcs.SIZE, 0
g_device:    fill bt.Device.SIZE, 0
g_dev:       fill 512, 0
g_pipe:      fill 256, 0
g_slots:     fill 512, 0
g_slabs:     fill 256, 0
g_cmd:       fill bt.Cmd.SIZE, 0
g_disp:      fill bt.Dispatch.SIZE, 0
g_fence:     fill bt.Fence.SIZE, 0
g_push:      fill 64, 0
g_const_mem: fill 4096, 0
g_big_push:  fill 8192, 0
g_ib:        fill 8192, 0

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
	echo "PASS: ${darwin_abi} live mock-ObjC inline compute push snapshot harness exited 0!"
}

run_arch_test sysv_x64 darwin_x64 "$TMP/darwin_x64_blob.bin" ""
if command -v qemu-aarch64 >/dev/null 2>&1; then
	run_arch_test aapcs64 darwin_a64 "$TMP/darwin_a64_blob.bin" qemu-aarch64
else
	echo "SKIP: qemu-aarch64 not found; darwin_a64 static/build checks passed."
fi

echo "ALL BIFROST METAL INLINE COMPUTE SNAPSHOT TESTS PASSED!"
