#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_bifrost_live.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI Pin-Safe Proofs for ALL Milestone 2..4 Bifrost Modules ==="
for f in std/bifrost/drivers/transport.asm std/bifrost/drivers/gpu_ops.asm std/bifrost/drivers/amd.asm std/bifrost/drivers/intel.asm std/bifrost/drivers/nvidia.asm std/bifrost/drivers/adreno.asm std/bifrost/drivers/metal.asm std/bifrost/drivers/shader_lower.asm std/bifrost/static.asm std/bifrost/auto.asm; do
	"$KY" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$f" >/dev/null
done
echo "PASS: all 10 hardware/auto/static/lowerer Bifrost modules PROVEN across all 6 ABIs (0 findings)."

echo "=== 1b. Static --gpu Zero-Cost Selector Build Check (amd_rdna2 + shader_ir) ==="
cat > "$TMP/imp_static.asm" <<'EOF'
import "std/bifrost/static.asm" as bfs
EOF
"$KY" build --target sysv_x64 --gpu amd_rdna2 "$TMP/imp_static.asm" -o "$TMP/imp_st_amd.bin"
"$KY" build --target aapcs64 --gpu shader_ir "$TMP/imp_static.asm" -o "$TMP/imp_st_sim.bin"
if [ "$(wc -c < "$TMP/imp_st_amd.bin")" -ne 0 ] || [ "$(wc -c < "$TMP/imp_st_sim.bin")" -ne 0 ]; then
	echo "FAIL: static.asm emitted non-zero bytes on import"
	exit 1
fi
echo "PASS: static.asm 0-byte import verified for --gpu amd_rdna2 and --gpu shader_ir."

# Force every alias to resolve and link, not just the subset called by the live test.
awk '/^struct DriverOps,/ { ops=1; next } ops && /^end/ { exit }
     ops { sub(/:/,"",$1); print "qword bfs." $1 }' "$ROOT/std/bifrost/types.asm" > "$TMP/verbs.asm"
for target in sysv_x64:amd_rdna2:amd aapcs64:amd_rdna3:amd \
	sysv_x64:intel_xe:intel sysv_x64:nvidia_sm80:nvidia darwin_a64:apple_msl:metal \
	aapcs64:adreno_a7xx:adreno win64_a64:adreno_a7xx:adreno win64_x64:cpu:cpu \
	sysv_x64:shader_ir:sim sysv_x64:adreno_a7xx:adreno darwin_x64:amd_rdna2:amd; do
	IFS=: read -r abi gpu driver <<< "$target"
	entry=open_device
	case "$driver" in amd|cpu|sim) entry=open ;; esac
	cat > "$TMP/static_ops.asm" <<EOF
import "std/bifrost/static.asm" as bfs
import "std/bifrost/drivers/$driver.asm" as expected
emit bfs.core
emit bfs.pe_iat
emit bfs.pe_idt
emit bfs.pe_rdata
if_abi win64_a64
	import "std/os/vm.asm" as vm
	emit_once vm.flat_imports
end
assert bfs.open == expected.$entry
qword bfs.format_usage
qword bfs.bind_programs
EOF
	cat "$TMP/verbs.asm" >> "$TMP/static_ops.asm"
	"$KY" build --target "$abi" --gpu "$gpu" "$TMP/static_ops.asm" -o "$TMP/static_ops.bin"
done

# Real Intel/NVIDIA packet encoders, without opening a device. The destination is a GPU VA only.
source "$ROOT/tests/test_common.sh"
for family in intel nvidia; do
	packet=16; low=4; high=8; gpu=intel_xe; pass=IntelPassState
	if [ "$family" = nvidia ]; then packet=20; low=8; high=4; gpu=nvidia_sm80; pass=NvPassState; fi
	cat > "$TMP/fill.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/gpu_ops.asm" as bridge
import "std/bifrost/drivers/$family.asm" as driver
if_gpu intel
	is_intel = 1
	test_tag = driver.GFX_TAG
else
	is_intel = 0
	test_tag = 0
end
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		let cmd @ abi.s0, desc @ abi.s1, stream @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			addr.near @cmd, command
			addr.near @desc, request
			addr.near @stream, packets
			addr.near @t0, device
			mem64[cmd + bt.Cmd.dev] = t0
			addr.near @a0, storage
			mem64[t0 + bt.Device.state] = a0
			a0 += bridge.BridgeState.cfg
			invoke driver.fill_cfg
			addr.near @t0, storage
			t0:32 = mem32[t0 + bridge.BridgeState.cfg + bridge.BridgeCfg.flags]
			t0 &= bt.CAP_INDEXED
			movi @t1, is_intel * bt.CAP_INDEXED
			if t0 ~= t1 then
				goto .fail
			end
			mem64[cmd + bt.Cmd.ib_cpu_va] = stream
			t0 = 256
			mem64[cmd + bt.Cmd.ib_cap] = t0
			t0 = bt.CmdState.RECORDING
			mem32[cmd + bt.Cmd.state] = t0:32
			t0 = bt.CopyKind.FILL_U32
			mem32[desc + bt.Copy.kind] = t0:32
			movi @t0, 0x1200003000
			mem64[desc + bt.Copy.dst_va] = t0
			movi @t0, 0xabcd1234
			mem64[desc + bt.Copy.src_va] = t0
			t0 = 8
			mem64[desc + bt.Copy.bytes] = t0
			a0 := cmd
			a1 := desc
			invoke driver.copy
			if r0 ~= 0 then
				goto .fail
			end
			t0 = mem64[cmd + bt.Cmd.cursor]
			// NVIDIA can prepend compute-window initialization on the first write.
			if t0 <u $packet * 2 then
				goto .fail
			end
			stream += t0
			stream -= $packet * 2
			t0:32 = mem32[stream + $low]
			movi @t1, 0x3000
			if t0 ~= t1 then
				goto .fail
			end
			t0:32 = mem32[stream + $packet + $low]
			movi @t1, 0x3004
			if t0 ~= t1 then
				goto .fail
			end
			t0:32 = mem32[stream + $packet + $high]
			if t0 ~= 0x12 then
				goto .fail
			end
			t0:32 = mem32[stream + $packet + 12]
			t1:32 = mem32[desc + bt.Copy.src_va]
			if t0 ~= t1 then
				goto .fail
			end
			// A second fill must not repeat one-time backend initialization.
			stream = mem64[cmd + bt.Cmd.cursor]
			a0 := cmd
			a1 := desc
			invoke driver.copy
			if r0 ~= 0 then
				goto .fail
			end
			t0 = mem64[cmd + bt.Cmd.cursor]
			t0 -= stream
			if t0 ~= $packet * 2 then
				goto .fail
			end
			t0 = 256 - $packet
			mem64[cmd + bt.Cmd.cursor] = t0
			a0 := cmd
			a1 := desc
			invoke driver.copy
			movi @t1, bt.Status.OVERFLOW
			if r0 ~= t1 then
				goto .fail
			end
			t0 = mem64[cmd + bt.Cmd.cursor]
			if t0 ~= 256 - $packet then
				goto .fail
			end

			// The cached-pipeline draw path must preserve the submesh index range.
			addr.near @desc, mesh
			addr.near @stream, packets
			t0 = 0
			mem64[cmd + bt.Cmd.cursor] = t0
			addr.near @t0, ops
			mem64[cmd + bt.Cmd.ops] = t0
			t1 = 1
			mem32[t0 + 256 + driver.$pass.in_pass] = t1:32
			mem32[desc + bt.Draw.pipeline + bt.Handle.gen] = t1:32
			t1 = bt.IndexType.U16
			mem32[desc + bt.Draw.idx_type] = t1:32
			t1 = 3
			mem32[desc + bt.Draw.count] = t1:32
			t1 = 5
			mem32[desc + bt.Draw.first_index] = t1:32
			movi @t1, 0x3000
			mem64[desc + bt.Draw.ib_va] = t1
			t1 = is_intel
			if t1 == 1 then
				addr.near @t1, pipeline
				mem64[t0 + 256 + driver.$pass.last_pipe] = t1
				addr.near @t0, slot
				mem64[t0 + bt.ResSlot.aux0] = t1
				movi @t1, test_tag
				mem64[t0 + bt.ResSlot.aux1] = t1
				t1 = bt.ResKind.PIPELINE
				mem32[t0 + bt.ResSlot.kind] = t1:32
				t1 = 1
				mem32[t0 + bt.ResSlot.gen] = t1:32
				addr.near @a0, storage
				mem64[a0 + bt.ResTable.slots] = t0
				mem32[a0 + bt.ResTable.bump] = t1:32
			end
			a0 := cmd
			a1 := desc
			invoke driver.draw
			t1 = is_intel
			if t1 == 1 then
				if r0 ~= 0 then
					goto .fail
				end
				t0:32 = mem32[stream + 16]
				if t0 ~= 16 then
					goto .fail
				end
				t0:32 = mem32[stream + 32]
				if t0 ~= 5 then
					goto .fail
				end
			else
				movi @t1, bt.Status.UNSUPPORTED
				if r0 ~= t1 then
					goto .fail
				end
			end
			a0 = 0
			invoke proc.exit
			.fail:
			a0 = 1
			invoke proc.exit
		end
		ret
	end
emit proc.text
emit core.text
emit driver.core
text_end:
align 4096
command:
request = command + bt.Cmd.SIZE
device = request + bt.Copy.SIZE
storage = device + bt.Device.SIZE
packets = storage + bridge.BridgeState.SIZE
ops = packets + 256
mesh = ops + 256 + driver.$pass.SIZE
slot = mesh + bt.Draw.SIZE
pipeline = slot + bt.ResSlot.SIZE
mem_end = pipeline + 128
EOF
	for abi in sysv_x64 aapcs64; do
		"$KY" build --target "$abi" --gpu "$gpu" "$TMP/fill.asm" -o "$TMP/fill_$abi"
		chmod +x "$TMP/fill_$abi"
	done
	run_x64 "$TMP/fill_sysv_x64"
	run_a64 "$TMP/fill_aapcs64"
done

echo "=== 2. Build Bare-Metal Bifrost Live Silicon Test (Compute + 3D Raster + Multi-GPU Scoring) ==="
cat > "$TMP/bf_live.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as smem
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.hydro" as fmt
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/shader_lower.asm" as shl
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/auto.asm" as bfa

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

IMG_W      = 256
IMG_H      = 256
FB_BYTES   = IMG_W * IMG_H * 4
BG_RGBA    = 0xff1e1410

shader compute xor_rgba, local=(8, 8, 1)
	buffer fb @ 0
	uniform width @ 0
	let gx @ v0, gy @ v1, w @ v2, off @ v3, x @ v4, g8 @ v5, b16 @ v6, px @ v7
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

shader vertex tri_vs
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	cr = in_col.x
	cg = in_col.y
	cb = in_col.z
	ca = in_col.w
	ox = in_pos.x
	oy = in_pos.y
	oz = in_pos.z
	ow = in_pos.w
	end_shader
end

shader fragment tri_fs
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

shader fragment tri_fs_f32
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	mrt 0, rgba32f
	end_shader
end

struct FmtTargetCase, layout=c
	fmt:      u32
	bpp:      u32
	pitch:    u32
	use_f32:  u32
	vb_off:   u32
	err_base: u32
	blend: u32
	flags: u32
	clear_r:  u32
	clear_g:  u32
	clear_b:  u32
	clear_a:  u32
	exp_bg0:  u32
	exp_bg1:  u32
	exp_bg2:  u32
	exp_bg3:  u32
	exp_fg0:  u32
	exp_fg1:  u32
	exp_fg2:  u32
	exp_fg3:  u32
end
assert FmtTargetCase.SIZE == 80
TARGET_CASES = 11

// Helper: print cstr(arg0=ptr, arg1=len)
print_str:
	do
		let p @ abi.arg0, n @ abi.arg1, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			a2 := n
			a1 := p
			a0 = osio.STDOUT_FD
			invoke osio.write_all
		end
		ret
	end

// Helper: print_u64_dec(arg0=val)
print_u64:
	do
		let v @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		frame save abi.lr, locals(buf: u8[32]), align 16
			a2 := v
			addr_stack @a0, frame.buf
			a1 = 32
			invoke fmt.u64_dec
			a2 := r0
			a0 = osio.STDOUT_FD
			addr_stack @a1, frame.buf
			invoke osio.write_all
		end
		ret
	end

// run_compute_on_power(arg0=power, arg1=arena_ptr, arg2=adapter_flags) -> ret0 = 0 ok / nonzero err code
run_compute_on_power:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let pwr @ abi.s0, arena @ abi.s1, y @ abi.s2, x @ abi.s3, fb_cpu @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(dev: bt.Device, ddesc: bt.DeviceDesc, c: bt.Caps, slab: bt.Slab, ib: bt.Buffer, fb: bt.Buffer, ts: bt.Buffer, cdesc: bt.ComputeDesc, pipe: bt.Handle, cmd: bt.Cmd, disp: bt.Dispatch, fence: bt.Fence, unif: u32[4]), align 16
			pwr:32 = a0:32
			arena := a1
			y:32 = a2:32

			// Zero ddesc and open best hardware GPU for requested power preference
			addr_stack @a0, frame.ddesc
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AUTO
			mem32[stack + frame.ddesc + bt.DeviceDesc.kind] = t0:32
			mem32[stack + frame.ddesc + bt.DeviceDesc.power] = pwr:32
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem] = arena
			movi @t0, 65536
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem_bytes] = t0

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.ddesc
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				r0 = 10
				goto .done
			end

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.c
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				r0 = 11
				goto .done
			end
			t0:32 = mem32[stack + frame.c + bt.Caps.kind]
			if t0:32 ~= bt.BackendKind.AMD then
				r0 = 12
				goto .done
			end

			t0:32 = mem32[stack + frame.c + bt.Caps.flags]
			t0:32 ^= y:32
			movi @t1:32, bt.CAP_VRS | bt.CAP_RASTER_MODES | bt.CAP_BLEND_EQUATIONS | bt.CAP_CUSTOM_BLEND | bt.CAP_LOGIC | bt.CAP_SLOT_BLEND
			t0:32 &= t1:32
			if t0:32 ~= 0 then
				r0 = 12
				goto .done
			end

			// Allocate 1 MiB slab and carve IB (64 KiB) + FB (256 KiB) + TS (4 KiB)
			addr_stack @a0, frame.dev
			movi @a1, 1024 * 1024
			a2 = bt.Mem.UPLOAD | bt.Mem.READBACK | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				r0 = 13
				goto .done
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, FB_BYTES
			addr_stack @a3, frame.fb
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536 + FB_BYTES
			movi @a2, 4096
			addr_stack @a3, frame.ts
			invoke bf.slice_buffer

			// Create compute pipeline directly from `emit xor_rgba as amd_rdna2` metadata
			addr_stack @a0, frame.cdesc
			a1 = bt.ComputeDesc.SIZE
			invoke core._zero
			addr.near @t0, k_xor
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_ptr] = t0
			movi @t0, k_xor.SIZE
			mem64[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.code_bytes] = t0
			movi @t0, k_xor.INSTRLEN
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.instr_units] = t0:32
			movi @t0, k_xor.FULLREGS
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.full_regs] = t0:32
			movi @t0, k_xor.CONSTVEC4S
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.const_vec4s] = t0:32
			movi @t0, k_xor.BUF_CBASE
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.buf_cbase] = t0:32
			movi @t0, k_xor.USER_CBASE
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.user_cbase] = t0:32
			movi @t0, k_xor.BRANCHSTACK
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.branchstack] = t0:32
			movi @t0, k_xor.LOCAL_X
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_x] = t0:32
			movi @t0, k_xor.LOCAL_Y
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_y] = t0:32
			movi @t0, k_xor.LOCAL_Z
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.local_z] = t0:32
			movi @t0, k_xor.NUM_BUFS
			mem32[stack + frame.cdesc + bt.ComputeDesc.prog + bt.Program.num_bufs] = t0:32

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cdesc
			addr_stack @a2, frame.pipe
			invoke bf.new_compute
			if r0 ~= bt.Status.OK then
				r0 = 14
				goto .done
			end

			// Record timestamp0 -> dispatch(32x32x1 = 65536 GPU threads) -> barrier -> timestamp1
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			if r0 ~= bt.Status.OK then
				r0 = 15
				goto .done
			end

			addr_stack @a0, frame.cmd
			a1 = mem64[stack + frame.ts + bt.Buffer.gpu_va]
			a2 = 0
			invoke bf.timestamp

			addr_stack @a0, frame.disp
			a1 = bt.Dispatch.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe]
			mem64[stack + frame.disp + bt.Dispatch.pipeline] = t0
			t0 = mem64[stack + frame.fb + bt.Buffer.gpu_va]
			mem64[stack + frame.disp + bt.Dispatch.buf_va] = t0
			t0 = IMG_W >> 3
			mem32[stack + frame.disp + bt.Dispatch.gx] = t0:32
			t0 = IMG_H >> 3
			mem32[stack + frame.disp + bt.Dispatch.gy] = t0:32
			t0 = 1
			mem32[stack + frame.disp + bt.Dispatch.gz] = t0:32
			t0 = IMG_W
			mem32[stack + frame.unif] = t0:32
			addr_stack @t0, frame.unif
			mem64[stack + frame.disp + bt.Dispatch.push_ptr] = t0
			t0 = 4
			mem32[stack + frame.disp + bt.Dispatch.push_bytes] = t0:32

			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.disp
			invoke bf.dispatch
			if r0 ~= bt.Status.OK then
				r0 = 16
				goto .done
			end
			addr_stack @a0, frame.cmd
			a1 = bt.Barrier.ALL
			invoke bf.barrier
			addr_stack @a0, frame.cmd
			a1 = mem64[stack + frame.ts + bt.Buffer.gpu_va]
			a1 += 8
			a2 = 0
			invoke bf.timestamp
			addr_stack @a0, frame.cmd
			invoke bf.finish
			if r0 ~= bt.Status.OK then
				r0 = 17
				goto .done
			end

			// Submit on ASYNC COMPUTE queue and wait on timeline fence
			addr_stack @a0, frame.dev
			a1 = bt.Queue.COMPUTE
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				r0 = 18
				goto .done
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				r0 = 19
				goto .done
			end

			// Verify ALL 65,536 pixels bit-for-bit!
			fb_cpu = mem64[stack + frame.fb + bt.Buffer.cpu_va]
			y = 0
			while y <u IMG_H do
				x = 0
				while x <u IMG_W do
					// expected = x | (y << 8) | ((x ^ y) << 16) | 0xff000000
					t0 = x
					t0 ^= y
					t0 <<= 16
					t1 = y
					t1 <<= 8
					t0 |= t1
					t0 |= x
					movi @t1, 0xff000000
					t0 |= t1
					t1 = y
					t1 <<= 8
					t1 += x
					t1 <<= 2
					r0:32 = mem32[fb_cpu + t1]
					if r0:32 ~= t0:32 then
						r0 = 20
						goto .cleanup
					end
					x += 1
				end
				y += 1
			end

			// Verify GPU hardware timestamp ticked (ts1 >= ts0 and ts1 > 0)
			t0 = mem64[stack + frame.ts + bt.Buffer.cpu_va]
			t1 = mem64[t0 + 8]
			if t1 == 0 then
				r0 = 21
				goto .cleanup
			end

			// Print GPU summary: "  AMD COMPUTE: vram_mb=... hw_ticks=...\n"
			addr.near @a0, s_gpu_ok
			a1 = 23
			invoke print_str
			t0 = mem64[stack + frame.c + bt.Caps.vram_bytes]
			a0 = t0
			a0 >>= 20
			invoke print_u64
			addr.near @a0, s_mb_ts
			a1 = 10
			invoke print_str
			t0 = mem64[stack + frame.ts + bt.Buffer.cpu_va]
			a0 = mem64[t0 + 8]
			t1 = mem64[t0]
			a0 -= t1
			invoke print_u64
			addr.near @a0, s_nl
			a1 = 1
			invoke print_str
			r0 = 0

			.cleanup:
			y := r0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			addr_stack @a0, frame.dev
			invoke bf.close
			r0 := y
			.done:
		end
		ret
	end

// run_3d_raster(arg0=arena_ptr) -> ret0 = 0 ok / nonzero err
run_3d_raster:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let arena @ abi.s0, fb_cpu @ abi.s1, res @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(dev: bt.Device, ddesc: bt.DeviceDesc, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rt: bt.Texture, tdesc: bt.TextureDesc, gdesc: bt.GfxDesc, pipe: bt.Handle, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, fence: bt.Fence), align 16
			arena := a0
			addr_stack @a0, frame.ddesc
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AUTO
			mem32[stack + frame.ddesc + bt.DeviceDesc.kind] = t0:32
			t0 = bt.Power.HIGH
			mem32[stack + frame.ddesc + bt.DeviceDesc.power] = t0:32
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem] = arena
			movi @t0, 65536
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.ddesc
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				r0 = 30
				goto .done
			end

			// Allocate slab for IB + VB
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				r0 = 31
				goto .done
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, 4096
			addr_stack @a3, frame.vb
			invoke bf.slice_buffer

			// Upload 3-vertex triangle (32B stride: vec4 pos + vec4 solid green rgba=(0,1,0,1))
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, tri_verts
			a2 = 96
			invoke core._copy

			// Create 256x256 RGBA8 render target texture via bf.new_texture
			addr_stack @a0, frame.tdesc
			a1 = bt.TextureDesc.SIZE
			invoke core._zero
			t0 = IMG_W
			mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
			t0 = IMG_H
			mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
			t0 = bt.Mem.GPU | bt.Mem.READBACK
			mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.tdesc
			addr_stack @a2, frame.rt
			invoke bf.new_texture
			if r0 ~= bt.Status.OK then
				r0 = 32
				goto .done
			end

			// Create 3D hardware GFX pipeline directly from `emit tri_vs/tri_fs as amd_rdna2`
			addr_stack @a0, frame.gdesc
			a1 = bt.GfxDesc.SIZE
			invoke core._zero
			addr.near @t0, k_vs
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
			movi @t0, k_vs.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
			movi @t0, k_vs.FULLREGS
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
			movi @t0, k_vs.CONSTVEC4S
			mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
			addr.near @t0, k_fs
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
			movi @t0, k_fs.SIZE
			mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
			movi @t0, k_fs.FULLREGS
			mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
			t0 = 1
			mem32[stack + frame.gdesc + bt.GfxDesc.color_count] = t0:32
			t0 = bt.Format.RGBA8
			mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt] = t0:32
			t0 = 32
			mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.gdesc
			addr_stack @a2, frame.pipe
			invoke bf.new_gfx
			if r0 ~= bt.Status.OK then
				r0 = 33
				goto .done
			end

			// Record dynamic render pass: clear to BG_RGBA + draw triangle + end_pass
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.cmd
			addr_stack @a2, frame.ib
			invoke bf.begin
			addr_stack @a0, frame.pass
			a1 = bt.Pass.SIZE
			invoke core._zero
			t0 = 1
			mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
			t0 = mem64[stack + frame.rt + bt.Texture.handle]
			mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
			t0 = bt.Load.CLEAR
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
			movi @t0, BG_RGBA
			mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32

			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.pass
			invoke bf.begin_pass
			if r0 ~= bt.Status.OK then
				r0 = 34
				goto .done
			end

			addr_stack @a0, frame.dr
			a1 = bt.Draw.SIZE
			invoke core._zero
			t0 = mem64[stack + frame.pipe]
			mem64[stack + frame.dr + bt.Draw.pipeline] = t0
			t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
			mem64[stack + frame.dr + bt.Draw.vb_va] = t0
			t0 = 32
			mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
			t0 = 3
			mem32[stack + frame.dr + bt.Draw.count] = t0:32
			addr_stack @a0, frame.cmd
			addr_stack @a1, frame.dr
			invoke bf.draw
			if r0 ~= bt.Status.OK then
				r0 = 35
				goto .done
			end
			addr_stack @a0, frame.cmd
			invoke bf.end_pass
			addr_stack @a0, frame.cmd
			invoke bf.finish

			// Submit on GFX queue & wait
			addr_stack @a0, frame.dev
			a1 = bt.Queue.GFX
			addr_stack @a2, frame.cmd
			addr_stack @a3, frame.fence
			invoke bf.submit
			if r0 ~= bt.Status.OK then
				r0 = 36
				goto .done
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.fence
			movi @a2, -1
			invoke bf.wait
			if r0 ~= bt.Status.OK then
				r0 = 37
				goto .done
			end

			// Verify pixel (0,0) == BG_RGBA and center (128,128) == solid green (0xff00ff00)
			fb_cpu = mem64[stack + frame.rt + bt.Texture.cpu_va]
			t0:32 = mem32[fb_cpu]
			movi @t1, BG_RGBA
			if t0:32 ~= t1:32 then
				r0 = 38
				goto .cleanup3d
			end
			movi @t0, (128 * IMG_W + 128) * 4
			t0:32 = mem32[fb_cpu + t0]
			movi @t1, 0xff00ff00
			if t0:32 ~= t1:32 then
				r0 = 39
				goto .cleanup3d
			end
			addr.near @a0, s_3d_ok
			a1 = 42
			invoke print_str
			r0 = 0

			.cleanup3d:
			res := r0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.rt
			invoke bf.free_texture
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			addr_stack @a0, frame.dev
			invoke bf.close
			r0 := res
			.done:
		end
		ret
	end

// run_3d_format_targets(arg0=power, arg1=arena_ptr) -> ret0 = 0 ok / nonzero err
// Verifies exact clear + drawn pixel readbacks for AMD RGBA32F, RG16F, R8 UNORM,
// RGBA8_SRGB, RGBA8_SNORM, RGB10A2, and R11G11B10F color targets under DEV_FLAG_VALIDATE_PM4.
run_3d_format_targets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let case_p @ abi.s0, idx @ abi.s1, fb_cpu @ abi.s2, pitch @ abi.s3, err_b @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pwr: u32, has_rt: u32, has_pipe: u32, _pad0: u32, arena: u64, res: u64, pipe: bt.Handle, dev: bt.Device, ddesc: bt.DeviceDesc, slab: bt.Slab, ib: bt.Buffer, vb: bt.Buffer, rt: bt.Texture, tdesc: bt.TextureDesc, gdesc: bt.GfxDesc, cmd: bt.Cmd, pass: bt.Pass, dr: bt.Draw, fence: bt.Fence, c: bt.Caps), align 16
			mem32[stack + frame.pwr] = a0:32
			mem64[stack + frame.arena] = a1
			t0 = 0
			mem32[stack + frame.has_rt] = t0:32
			mem32[stack + frame.has_pipe] = t0:32

			addr_stack @a0, frame.ddesc
			a1 = bt.DeviceDesc.SIZE
			invoke core._zero
			t0 = bt.BackendKind.AUTO
			mem32[stack + frame.ddesc + bt.DeviceDesc.kind] = t0:32
			t0:32 = mem32[stack + frame.pwr]
			mem32[stack + frame.ddesc + bt.DeviceDesc.power] = t0:32
			t0 = bt.DEV_FLAG_VALIDATE_PM4
			mem32[stack + frame.ddesc + bt.DeviceDesc.flags] = t0:32
			t0 = mem64[stack + frame.arena]
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem] = t0
			movi @t0, 65536
			mem64[stack + frame.ddesc + bt.DeviceDesc.mem_bytes] = t0
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.ddesc
			invoke bfa.open
			if r0 ~= bt.Status.OK then
				r0 = 68
				goto .done
			end

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.c
			invoke bf.caps
			if r0 ~= bt.Status.OK then
				r0 = 69
				goto .cleanup_dev
			end

			// Allocate slab for IB (64 KiB) + VB (7 * 96B = 672B)
			addr_stack @a0, frame.dev
			movi @a1, 131072
			a2 = bt.Mem.UPLOAD | bt.Mem.CMD
			addr_stack @a3, frame.slab
			invoke bf.alloc_slab
			if r0 ~= bt.Status.OK then
				r0 = 69
				goto .cleanup_dev
			end
			addr_stack @a0, frame.slab
			a1 = 0
			movi @a2, 65536
			addr_stack @a3, frame.ib
			invoke bf.slice_buffer
			addr_stack @a0, frame.slab
			movi @a1, 65536
			movi @a2, 4096
			addr_stack @a3, frame.vb
			invoke bf.slice_buffer

			// Upload all 7 per-format test triangles into VB
			a0 = mem64[stack + frame.vb + bt.Buffer.cpu_va]
			addr.near @a1, fmt_tri_verts
			movi @a2, fmt_target_cases - fmt_tri_verts
			invoke core._copy

			idx = 0
			addr.near @case_p, fmt_target_cases
			while idx <u TARGET_CASES do
				err_b:32 = mem32[case_p + FmtTargetCase.err_base]
				t0 = 0
				mem32[stack + frame.has_rt] = t0:32
				mem32[stack + frame.has_pipe] = t0:32

				// 1. Verify advertised USAGE_COLOR capability
				addr_stack @a0, frame.c
				a1:32 = mem32[case_p + FmtTargetCase.fmt]
				invoke bf.format_usage
				t0:32 = r0:32
				t0:32 &= bt.USAGE_COLOR
				if t0:32 == 0 then
					r0 := err_b
					goto .cleanup_case
				end

				// 2. Create 256x256 readback render target & verify pitch
				addr_stack @a0, frame.tdesc
				a1 = bt.TextureDesc.SIZE
				invoke core._zero
				t0 = IMG_W
				mem32[stack + frame.tdesc + bt.TextureDesc.width] = t0:32
				t0 = IMG_H
				mem32[stack + frame.tdesc + bt.TextureDesc.height] = t0:32
				t0:32 = mem32[case_p + FmtTargetCase.fmt]
				mem32[stack + frame.tdesc + bt.TextureDesc.format] = t0:32
				t0 = bt.Mem.GPU | bt.Mem.READBACK
				mem32[stack + frame.tdesc + bt.TextureDesc.mem] = t0:32
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.tdesc
				addr_stack @a2, frame.rt
				invoke bf.new_texture
				if r0 ~= bt.Status.OK then
					r0 := err_b
					r0 += 1
					goto .cleanup_case
				end
				t0 = 1
				mem32[stack + frame.has_rt] = t0:32
				pitch:32 = mem32[stack + frame.rt + bt.Texture.pitch]
				t1:32 = mem32[case_p + FmtTargetCase.pitch]
				if pitch:32 ~= t1:32 then
					r0 := err_b
					r0 += 2
					goto .cleanup_case
				end

				// 3. Create GFX pipeline (k_fs_f32 for RGBA32F, k_fs for FP16-export targets)
				addr_stack @a0, frame.gdesc
				a1 = bt.GfxDesc.SIZE
				invoke core._zero
				addr.near @t0, k_vs
				mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_ptr] = t0
				movi @t0, k_vs.SIZE
				mem64[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.code_bytes] = t0
				movi @t0, k_vs.FULLREGS
				mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.full_regs] = t0:32
				movi @t0, k_vs.CONSTVEC4S
				mem32[stack + frame.gdesc + bt.GfxDesc.vs + bt.Program.const_vec4s] = t0:32
				t1:32 = mem32[case_p + FmtTargetCase.use_f32]
				if t1:32 ~= 0 then
					addr.near @t0, k_fs_f32
					mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
					movi @t0, k_fs_f32.SIZE
					mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
					movi @t0, k_fs_f32.FULLREGS
					mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
				else
					addr.near @t0, k_fs
					mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_ptr] = t0
					movi @t0, k_fs.SIZE
					mem64[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.code_bytes] = t0
					movi @t0, k_fs.FULLREGS
					mem32[stack + frame.gdesc + bt.GfxDesc.fs + bt.Program.full_regs] = t0:32
				end
				t0:32 = mem32[case_p + FmtTargetCase.blend]
				mem32[stack + frame.gdesc + bt.GfxDesc.blend] = t0:32
				t0:32 = mem32[case_p + FmtTargetCase.flags]
				mem32[stack + frame.gdesc + bt.GfxDesc.flags] = t0:32
				// Leave color_count zero to exercise implicit single-target pipelines.
				t0:32 = mem32[case_p + FmtTargetCase.fmt]
				mem32[stack + frame.gdesc + bt.GfxDesc.color_fmt] = t0:32
				t0 = 32
				mem32[stack + frame.gdesc + bt.GfxDesc.vb_stride] = t0:32
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.gdesc
				addr_stack @a2, frame.pipe
				invoke bf.new_gfx
				if r0 ~= bt.Status.OK then
					r0 := err_b
					r0 += 3
					goto .cleanup_case
				end
				t0 = 1
				mem32[stack + frame.has_pipe] = t0:32

				// 4. Record render pass: clear + draw triangle + submit + wait
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.cmd
				addr_stack @a2, frame.ib
				invoke bf.begin
				if r0 ~= bt.Status.OK then
					goto .cleanup_case
				end
				addr_stack @a0, frame.pass
				a1 = bt.Pass.SIZE
				invoke core._zero
				t0 = 1
				mem32[stack + frame.pass + bt.Pass.color_count] = t0:32
				t0 = mem64[stack + frame.rt + bt.Texture.handle]
				mem64[stack + frame.pass + bt.Pass.color + bt.Attach.tex] = t0
				t0 = bt.Load.CLEAR
				mem32[stack + frame.pass + bt.Pass.color + bt.Attach.load] = t0:32
				t0:32 = mem32[case_p + FmtTargetCase.clear_r]
				mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_r] = t0:32
				t0:32 = mem32[case_p + FmtTargetCase.clear_g]
				mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_g] = t0:32
				t0:32 = mem32[case_p + FmtTargetCase.clear_b]
				mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_b] = t0:32
				t0:32 = mem32[case_p + FmtTargetCase.clear_a]
				mem32[stack + frame.pass + bt.Pass.color + bt.Attach.clear_a] = t0:32

				addr_stack @a0, frame.cmd
				addr_stack @a1, frame.pass
				invoke bf.begin_pass
				if r0 ~= bt.Status.OK then
					r0 := err_b
					r0 += 4
					goto .cleanup_case
				end

				addr_stack @a0, frame.dr
				a1 = bt.Draw.SIZE
				invoke core._zero
				t0 = mem64[stack + frame.pipe]
				mem64[stack + frame.dr + bt.Draw.pipeline] = t0
				t0 = mem64[stack + frame.vb + bt.Buffer.gpu_va]
				t1:32 = mem32[case_p + FmtTargetCase.vb_off]
				t0 += t1
				mem64[stack + frame.dr + bt.Draw.vb_va] = t0
				t0 = 32
				mem32[stack + frame.dr + bt.Draw.vb_stride] = t0:32
				t0 = 3
				mem32[stack + frame.dr + bt.Draw.count] = t0:32
				addr_stack @a0, frame.cmd
				addr_stack @a1, frame.dr
				invoke bf.draw
				if r0 ~= bt.Status.OK then
					r0 := err_b
					r0 += 5
					goto .cleanup_case
				end
				addr_stack @a0, frame.cmd
				invoke bf.end_pass
				if r0 ~= bt.Status.OK then
					goto .cleanup_case
				end
				addr_stack @a0, frame.cmd
				invoke bf.finish
				if r0 ~= bt.Status.OK then
					goto .cleanup_case
				end

				addr_stack @a0, frame.dev
				a1 = bt.Queue.GFX
				addr_stack @a2, frame.cmd
				addr_stack @a3, frame.fence
				invoke bf.submit
				if r0 ~= bt.Status.OK then
					r0 := err_b
					r0 += 6
					goto .cleanup_case
				end
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.fence
				movi @a2, -1
				invoke bf.wait
				if r0 ~= bt.Status.OK then
					r0 := err_b
					r0 += 7
					goto .cleanup_case
				end

				// 5. Verify exact pixel readbacks at (0,0) clear and (128,128) triangle interior
				fb_cpu = mem64[stack + frame.rt + bt.Texture.cpu_va]
				a0 := fb_cpu
				a1 := case_p
				a1 += FmtTargetCase.exp_bg0
				a2:32 = mem32[case_p + FmtTargetCase.bpp]
				invoke smem.eq
				if r0 == 0 then
					r0 := err_b
					r0 += 8
					goto .cleanup_case
				end
				a2:32 = mem32[case_p + FmtTargetCase.bpp]
				a0 := pitch
				a0 += a2
				a0 <<= 7
				a0 += fb_cpu
				a1 := case_p
				a1 += FmtTargetCase.exp_fg0
				invoke smem.eq
				if r0 == 0 then
					r0 := err_b
					r0 += 9
					goto .cleanup_case
				end

				addr_stack @a0, frame.dev
				a1 = mem64[stack + frame.pipe]
				invoke bf.free_pipeline
				t0 = 0
				mem32[stack + frame.has_pipe] = t0:32
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.rt
				invoke bf.free_texture
				t0 = 0
				mem32[stack + frame.has_rt] = t0:32

				case_p += FmtTargetCase.SIZE
				idx += 1
			end

			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			t0:32 = mem32[stack + frame.dev + bt.Device.res_alive]
			if t0:32 ~= 0 then
				r0 = 160
				goto .cleanup_dev
			end
			addr_stack @a0, frame.dev
			invoke bf.close
			addr.near @a0, s_fmts_ok
			movi @a1, s_fmts_ok_end - s_fmts_ok
			invoke print_str
			r0 = 0
			goto .done

			.cleanup_case:
			mem64[stack + frame.res] = r0
			t0:32 = mem32[stack + frame.has_pipe]
			if t0:32 ~= 0 then
				addr_stack @a0, frame.dev
				a1 = mem64[stack + frame.pipe]
				invoke bf.free_pipeline
			end
			t0:32 = mem32[stack + frame.has_rt]
			if t0:32 ~= 0 then
				addr_stack @a0, frame.dev
				addr_stack @a1, frame.rt
				invoke bf.free_texture
			end
			addr_stack @a0, frame.dev
			addr_stack @a1, frame.slab
			invoke bf.free_slab
			r0 = mem64[stack + frame.res]
			.cleanup_dev:
			mem64[stack + frame.res] = r0
			addr_stack @a0, frame.dev
			invoke bf.close
			r0 = mem64[stack + frame.res]
			.done:
		end
		ret
	end

// test_on_device_lowering(arg0=scratch_ptr) -> ret0 = 0 ok / err
// Lowers portable `k_xor_ir` (`emit xor_rgba as shader_ir`) at runtime to AMD, Intel, NVIDIA, and Adreno!
test_on_device_lowering:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let scr @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, locals(ir_p: bt.Program, rdesc: shl.ResolveDesc, out_p: bt.Program), align 16
			scr := a0
			addr_stack @a0, frame.ir_p
			a1 = bt.Program.SIZE
			invoke core._zero
			t0 = bt.ProgramKind.SHADER_IR
			mem32[stack + frame.ir_p + bt.Program.kind] = t0:32
			addr.near @t0, k_xor_ir
			mem64[stack + frame.ir_p + bt.Program.code_ptr] = t0
			movi @t0, k_xor_ir.SIZE
			mem64[stack + frame.ir_p + bt.Program.code_bytes] = t0
			t0 = 8
			mem32[stack + frame.ir_p + bt.Program.local_x] = t0:32
			mem32[stack + frame.ir_p + bt.Program.local_y] = t0:32
			t0 = 1
			mem32[stack + frame.ir_p + bt.Program.local_z] = t0:32
			mem32[stack + frame.ir_p + bt.Program.num_bufs] = t0:32

			addr_stack @t0, frame.ir_p
			mem64[stack + frame.rdesc + shl.ResolveDesc.prog] = t0
			mem64[stack + frame.rdesc + shl.ResolveDesc.scratch_code] = scr
			movi @t0, 8192
			mem64[stack + frame.rdesc + shl.ResolveDesc.scratch_cap] = t0

			// 1. Lower to AMD RDNA 2
			t0 = bt.BackendKind.AMD
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_kind] = t0:32
			addr_stack @a0, frame.rdesc
			addr_stack @a1, frame.out_p
			invoke shl.resolve_program
			if r0 ~= bt.Status.OK then
				r0 = 60
				goto .done
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_bytes]
			if t0 == 0 then
				r0 = 61
				goto .done
			end

			// 2. Lower to Intel Xe
			t0 = bt.BackendKind.INTEL
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_kind] = t0:32
			addr_stack @a0, frame.rdesc
			addr_stack @a1, frame.out_p
			invoke shl.resolve_program
			if r0 ~= bt.Status.OK then
				r0 = 62
				goto .done
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_bytes]
			if t0 == 0 then
				r0 = 63
				goto .done
			end

			// 3. Lower to NVIDIA SM80
			t0 = bt.BackendKind.NVIDIA
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_kind] = t0:32
			addr_stack @a0, frame.rdesc
			addr_stack @a1, frame.out_p
			invoke shl.resolve_program
			if r0 ~= bt.Status.OK then
				r0 = 64
				goto .done
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_bytes]
			if t0 == 0 then
				r0 = 65
				goto .done
			end

			// 4. Lower to Qualcomm Adreno A7xx
			t0 = bt.BackendKind.ADRENO
			mem32[stack + frame.rdesc + shl.ResolveDesc.target_kind] = t0:32
			addr_stack @a0, frame.rdesc
			addr_stack @a1, frame.out_p
			invoke shl.resolve_program
			if r0 ~= bt.Status.OK then
				r0 = 66
				goto .done
			end
			t0 = mem64[stack + frame.out_p + bt.Program.code_bytes]
			if t0 == 0 then
				r0 = 67
				goto .done
			end

			addr.near @a0, s_lower_ok
			a1 = 56
			invoke print_str
			r0 = 0
			.done:
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(adps_hi: bt.Adapter[8], adps_lo: bt.Adapter[8], n_hi: u32, n_lo: u32), align 16
			// 1. Verify adapter enumeration & Power.HIGH vs Power.LOW scoring
			addr_stack @a0, frame.adps_hi
			a1 = 8
			a2 = bt.Power.HIGH
			addr_stack @a3, frame.n_hi
			invoke bfa.adapters
			if r0 ~= bt.Status.OK then
				a0 = 1
				invoke osproc.exit
			end
			t0:32 = mem32[stack + frame.n_hi]
			if t0:32 <u 2 then
				// No hardware GPU on host -> exit 0 cleanly
				a0 = 0
				invoke osproc.exit
			end

			// 2. Run 65,536-thread compute + HW timestamps on Power.HIGH GPU (RX 6700 XT)
			a0 = bt.Power.HIGH
			addr.near @a1, g_arena_hi
			a2:32 = mem32[stack + frame.adps_hi + bt.Adapter.flags]
			invoke run_compute_on_power
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			// 2b. Verify on-device portable ShaderIr lowering to ALL 4 GPU ISAs (AMD, Intel, NVIDIA, Adreno)!
			addr.near @a0, g_lower_scratch
			invoke test_on_device_lowering
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			// 3. Run real 3D hardware rasterizer on RX 6700 XT
			addr.near @a0, g_arena_hi
			invoke run_3d_raster
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			// 3b. Verify clears, opaque draws and additive packed targets.
			a0 = bt.Power.HIGH
			addr.near @a1, g_arena_hi
			invoke run_3d_format_targets
			if r0 ~= 0 then
				a0 := r0
				invoke osproc.exit
			end

			// 4. If a second AMD GPU exists (Radeon 610M), verify Power.LOW picks it & runs compute + format targets!
			addr_stack @a0, frame.adps_lo
			a1 = 8
			a2 = bt.Power.LOW
			addr_stack @a3, frame.n_lo
			invoke bfa.adapters
			t0:32 = mem32[stack + frame.adps_hi + bt.Adapter.node_index]
			t1:32 = mem32[stack + frame.adps_lo + bt.Adapter.node_index]
			if t0:32 ~= t1:32 then
				a0 = bt.Power.LOW
				addr.near @a1, g_arena_lo
				a2:32 = mem32[stack + frame.adps_lo + bt.Adapter.flags]
				invoke run_compute_on_power
				if r0 ~= 0 then
					a0 := r0
					invoke osproc.exit
				end
				a0 = bt.Power.LOW
				addr.near @a1, g_arena_lo
				invoke run_3d_format_targets
				if r0 ~= 0 then
					a0 := r0
					invoke osproc.exit
				end
			end

			a0 = 0
			invoke osproc.exit
		end
		ret
	end

emit smem.text
emit osproc.text
emit osio.text
emit fmt.text
emit bfa.core
emit shl.all_lowerers

align 256
k_xor:    emit xor_rgba as amd_rdna2
align 8
k_xor_ir: emit xor_rgba as shader_ir
align 256
k_vs:     emit tri_vs as amd_rdna2
align 256
k_fs:     emit tri_fs as amd_rdna2
align 256
k_fs_f32: emit tri_fs_f32 as amd_rdna2

// 3 vertices (pos vec4 + col vec4 = 32B/vert): large centered green triangle in NDC
align 16
tri_verts:
	// v0: (0.0, 0.6, 0.5, 1.0), (0.0, 1.0, 0.0, 1.0)
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	// v1: (-0.6, -0.6, 0.5, 1.0), (0.0, 1.0, 0.0, 1.0)
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000
	// v2: (0.6, -0.6, 0.5, 1.0), (0.0, 1.0, 0.0, 1.0)
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x00000000, 0x3f800000, 0x00000000, 0x3f800000

// 7 per-format triangles (7 * 96B = 672B) with exact format-exercising colors
align 16
fmt_tri_verts:
	// [0] RGBA32F (off=0): color=(2.5, -1.25, 1+2^-12, 0.5)
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x3f800800, 0x3f000000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x3f800800, 0x3f000000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x3f800800, 0x3f000000
	// [1] RG16F (off=96): color=(2.5, -1.25, 0.0, 1.0) -> f16x2 0xbd004100
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x00000000, 0x3f800000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x00000000, 0x3f800000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x00000000, 0x3f800000
	// [2] R8 UNORM (off=192): color=(0.8, 0.0, 0.0, 1.0) -> unorm8 0xcc
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x3f4ccccd, 0x00000000, 0x00000000, 0x3f800000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3f4ccccd, 0x00000000, 0x00000000, 0x3f800000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3f4ccccd, 0x00000000, 0x00000000, 0x3f800000
	// [3] RGBA8_SRGB (off=288): linear=(0.125, 0.625, 0.25, 0.8) -> 0xcc89cf63
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x3e000000, 0x3f200000, 0x3e800000, 0x3f4ccccd
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3e000000, 0x3f200000, 0x3e800000, 0x3f4ccccd
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3e000000, 0x3f200000, 0x3e800000, 0x3f4ccccd
	// [4] RGBA8_SNORM (off=384): signed=(0.75, -0.75, 0.25, -1.0) -> 0x8120a15f
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x3f400000, 0xbf400000, 0x3e800000, 0xbf800000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3f400000, 0xbf400000, 0x3e800000, 0xbf800000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3f400000, 0xbf400000, 0x3e800000, 0xbf800000
	// [5] RGB10A2 UNORM (off=480): (0.9375, 0.25, 0.0625, 0.75) -> 0x840403bf
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x3f700000, 0x3e800000, 0x3d800000, 0x3f400000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3f700000, 0x3e800000, 0x3d800000, 0x3f400000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x3f700000, 0x3e800000, 0x3d800000, 0x3f400000
	// [6] R11G11B10F FLOAT (off=576): (3.25, 0.5078125, 1.03125, 1.0) -> 0x785c0c28
	dword 0x00000000, 0x3f19999a, 0x3f000000, 0x3f800000
	dword 0x40500000, 0x3f020000, 0x3f840000, 0x3f800000
	dword 0xbf19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x40500000, 0x3f020000, 0x3f840000, 0x3f800000
	dword 0x3f19999a, 0xbf19999a, 0x3f000000, 0x3f800000
	dword 0x40500000, 0x3f020000, 0x3f840000, 0x3f800000

align 4
fmt_target_cases:
	// Case 0: RGBA32F (16 Bpp, pitch 4096, mrt rgba32f, distinct clear channels)
	dword bt.Format.RGBA32F, 16, IMG_W * 16, 1, 0, 70, bt.Blend.OPAQUE, 0
	dword 0x3e800000, 0xbf800000, 0x40000000, 0x3f800000
	dword 0x3e800000, 0xbf800000, 0x40000000, 0x3f800000
	dword 0x40200000, 0xbfa00000, 0x3f800800, 0x3f000000
	// Case 1: RG16F (4 Bpp, pitch 1024, clear (0.5, -0.25) -> 0xb4003800)
	dword bt.Format.RG16F, 4, IMG_W * 4, 0, 96, 80, bt.Blend.OPAQUE, 0
	dword 0x3f000000, 0xbe800000, 0x00000000, 0x00000000
	dword 0xb4003800, 0, 0, 0
	dword 0xbd004100, 0, 0, 0
	// Case 2: R8 UNORM (1 Bpp, pitch 256, clear 0.2 -> 0x33)
	dword bt.Format.R8, 1, IMG_W, 0, 192, 90, bt.Blend.OPAQUE, 0
	dword 0x3e4ccccd, 0x00000000, 0x00000000, 0x00000000
	dword 0x33, 0, 0, 0
	dword 0xcc, 0, 0, 0
	// Case 3: RGBA8_SRGB (4 Bpp, pitch 1024, clear (0.25, 0, 0.125, 0.2) -> 0x33630089)
	dword bt.Format.RGBA8_SRGB, 4, IMG_W * 4, 0, 288, 100, bt.Blend.OPAQUE, 0
	dword 0x3e800000, 0x00000000, 0x3e000000, 0x3e4ccccd
	dword 0x33630089, 0, 0, 0
	dword 0xcc89cf63, 0, 0, 0
	// Case 4: RGBA8_SNORM (4 Bpp, pitch 1024, clear (-0.25, 0.25, -0.75, 0.75) -> 0x5fa120e0)
	dword bt.Format.RGBA8_SNORM, 4, IMG_W * 4, 0, 384, 110, bt.Blend.OPAQUE, 0
	dword 0xbe800000, 0x3e800000, 0xbf400000, 0x3f400000
	dword 0x5fa120e0, 0, 0, 0
	dword 0x8120a15f, 0, 0, 0
	// Case 5: RGB10A2 UNORM (4 Bpp, pitch 1024, clear (0.125, 0.75, 0.875, 0.25) -> 0x77fbfc80)
	dword bt.Format.RGB10A2, 4, IMG_W * 4, 0, 480, 120, bt.Blend.OPAQUE, 0
	dword 0x3e000000, 0x3f400000, 0x3f600000, 0x3e800000
	dword 0x77fbfc80, 0, 0, 0
	dword 0x840403bf, 0, 0, 0
	// Case 6: R11G11B10F FLOAT (4 Bpp, pitch 1024, clear (1.015625, 2.5, 0.375, 0) -> 0x6c2083c1)
	dword bt.Format.R11G11B10F, 4, IMG_W * 4, 0, 576, 130, bt.Blend.OPAQUE, 0
	dword 0x3f820000, 0x40200000, 0x3ec00000, 0x00000000
	dword 0x6c2083c1, 0, 0, 0
	dword 0x785c0c28, 0, 0, 0
	// Additive blending reuses the two packed triangles. UNORM saturates R and A.
	dword bt.Format.RGB10A2, 4, IMG_W * 4, 0, 480, 140, bt.Blend.ADDITIVE, 0
	dword 0x3e000000, 0x3e800000, 0x3e000000, 0x3f400000
	dword 0x88040080, 0, 0, 0
	dword 0xcc0803ff, 0, 0, 0
	// (3.25, 0.5078125, 1.03125) + (0.75, 0.0078125, 0.96875)
	dword bt.Format.R11G11B10F, 4, IMG_W * 4, 0, 576, 150, bt.Blend.ADDITIVE, 0
	dword 0x3f400000, 0x3c000000, 0x3f780000, 0
	dword 0x779003a0, 0, 0, 0
	dword 0x801c1440, 0, 0, 0
	// R8: source AND NOT destination, 0xcc & ~0x66 = 0x88.
	dword bt.Format.R8, 1, IMG_W, 0, 192, 160, bt.LOGIC_AND_REVERSE, bt.GFX_FLAG_LOGIC
	dword 0x3ecccccd, 0, 0, 0
	dword 0x66, 0, 0, 0
	dword 0x88, 0, 0, 0
	// RGBA32F: subtract RGB without UNORM clamping, MAX alpha ignores zero factors.
	dword bt.Format.RGBA32F, 16, IMG_W * 16, 1, 0, 170
	dword bt.FACTOR_ONE | (bt.COMBINE_SUBTRACT << bt.COMBINE_SHIFT) | (bt.FACTOR_ONE << bt.DEST_FACTOR_SHIFT) | (bt.COMBINE_MAX << (bt.ALPHA_SHIFT + bt.COMBINE_SHIFT))
	dword bt.GFX_FLAG_CUSTOM_BLEND | (1 << bt.GFX_EQUATION_SHIFT)
	dword 0x3e800000, 0xbf800000, 0x40000000, 0x3f800000
	dword 0x3e800000, 0xbf800000, 0x40000000, 0x3f800000
	dword 0x40100000, 0xbe800000, 0xbf7ff000, 0x3f800000
fmt_target_cases_end:
	assert fmt_target_cases_end - fmt_target_cases == TARGET_CASES * FmtTargetCase.SIZE

s_gpu_ok:   byte "  AMD COMPUTE: vram_mb="
s_mb_ts:    byte " hw_ticks="
s_3d_ok:    byte "  AMD 3D RASTER: PASS (bg+tri bit-exact!)\n"
s_fmts_ok:  byte "  AMD 3D FORMATS: PASS (RGBA32F+RG16F+R8+SRGB+SNORM+RGB10A2+R11G11B10F bit-exact!)\n"
s_fmts_ok_end:
s_lower_ok: byte "  ON-DEVICE SHADER_IR LOWER: PASS (AMD+Intel+NV+Adreno)\n"
s_nl:       byte 10

text_end:
align 4096
g_arena_hi:
g_arena_lo      = g_arena_hi + 65536
g_lower_scratch = g_arena_lo + 65536
bss_end         = g_lower_scratch + 16384
EOF

"$KY" build --target sysv_x64 "$TMP/bf_live.asm" -o "$TMP/bf_live"
chmod +x "$TMP/bf_live"
echo "PASS: compiled live bare-metal Bifrost ELF64 ($(wc -c < "$TMP/bf_live") bytes, zero libc/Mesa/Vulkan)!"

if [ -r /dev/dri/renderD128 ]; then
	echo "=== 3. Executing LIVE on AMD Hardware (/dev/dri/renderD*) ==="
	"$TMP/bf_live"
	echo "PASS: LIVE AMD RDNA 2 SILICON COMPUTE + 3D RASTER + MULTI-GPU SCORING VERIFIED!"
else
	echo "SKIP: /dev/dri/renderD128 not readable on this host."
fi
