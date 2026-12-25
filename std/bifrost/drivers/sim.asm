// std/bifrost/drivers/sim.asm — Layer 1: Freestanding Deterministic Virtual GPU & VAPOR Fault-Injection Backend
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Dependencies: std/bifrost/types.asm (Layer 0), std/bifrost/core.asm (Layer 1), std/mem.asm (Layer 1).
// Zero OS imports, zero syscalls, zero float/SIMD, zero global mutable state, zero raw-pointer hashing.
// Emits 0 bytes on import. Pin-safe (never touches r15/x28/x18), <= 4 GP args, // hydro: annotated.

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "features.asm" as features
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/profiles.asm" as prof

// Canonical ASLR-independent virtual GPU VA base (never hashes raw host pointers)
VA_BASE = 0x100000000

// Fault injection target bitmask (SimFaults.inject_mask)
enum FaultOp
	ALLOC = 1
	SUBMIT = 2
	WAIT = 4
	ACQUIRE = 8
	PRESENT = 16
	RESIZE = 32
	CREATE = 64
end

FAULT_ALLOC   = 1
FAULT_SUBMIT  = 2
FAULT_WAIT    = 4
FAULT_ACQUIRE = 8
FAULT_PRESENT = 16
FAULT_RESIZE  = 32
FAULT_CREATE  = 64

// Queue stall bitmask (SimFaults.stall_mask)
enum StallMask
	GFX = 1
	COMPUTE = 2
	COMPOSITOR = 4
end

STALL_GFX        = 1
STALL_COMPUTE    = 2
STALL_COMPOSITOR = 4

// Hardware cache dirty bits tracked for barrier hazard detection
DIRTY_COMPUTE = 1
DIRTY_GFX = 2
DIRTY_INDIRECT = 4
DIRTY_HOST = 8

// Invariant failure codes returned by check_invariants()
enum InvCode
	OK = 0
	HAZARD = 101
	UAF = 102
	FENCE_REGRESS = 103
	VRAM_OVERFLOW = 104
	ALIVE_MISMATCH = 105
end

INV_OK             = 0
INV_HAZARD         = 101 // advise:ignore enum-opportunity
INV_UAF            = 102
INV_FENCE_REGRESS  = 103
INV_VRAM_OVERFLOW  = 104
INV_ALIVE_MISMATCH = 105

// Pipeline kind tags stored in ResSlot.aux0
PIPE_COMPUTE = 1
PIPE_GFX = 2

// Virtual queue submission entry (64 bytes, 1 cache line, caller-sized array inside DeviceDesc.mem)
struct SimQueueEntry, layout=c
	seq: u64
	complete_at_ns: u64
	wait_seq: u64
	cmd_hash: u64
	queue: u32
	wait_queue: u32
	active: u32
	aborted: u32
	cmd_bytes: u64
	_pad0: u64
end
assert SimQueueEntry.SIZE == 64
assert SimQueueEntry.complete_at_ns == 8
assert SimQueueEntry.queue == 32
assert SimQueueEntry.active == 40

// VAPOR-programmable GPU fault injection block (88 bytes)
struct SimFaults, layout=c
	inject_mask: u32
	inject_err: i32
	stall_mask: u32
	toxic_pressure: u32
	latency_ns: u64
	jitter_ns: u64
	clock_skew_ns: i64
	crash_at_submit: u32
	corrupt_unsynced: u32
	partition_queues: u32
	strict_hazards: u32
	rng_state: u64
	_pad0: u64
	_pad1: u64
	_pad2: u64
end
assert SimFaults.SIZE == 88
assert SimFaults.latency_ns == 16
assert SimFaults.clock_skew_ns == 32
assert SimFaults.crash_at_submit == 40

// SIM texture metadata record (32 bytes; indexed by handle id, stride 32)
struct SimTex, layout=c
	width: u32
	height: u32
	format: u32
	samples: u32 // normalized: 0 -> 1
	layers: u32  // normalized: 0 -> 1
	_pad0: u32
	_pad1: u64
end
assert SimTex.SIZE == 32
assert SimTex.format == 8
assert SimTex.samples == 12
assert SimTex.layers == 16

// SIM graphics pipeline signature record (64 bytes; indexed by handle id, stride 64)
struct SimPipe, layout=c
	color_fmt: u32[4]
	depth_fmt: u32
	stencil_fmt: u32
	samples: u32
	color_count: u32
	view_mask: u32
	stream_count: u32
	_pad0: u64
	_pad1: u64
	_pad2: u64
end
assert SimPipe.SIZE == 64
assert SimPipe.depth_fmt == 16
assert SimPipe.stencil_fmt == 20
assert SimPipe.samples == 24
assert SimPipe.color_count == 28
assert SimPipe.view_mask == 32
assert SimPipe.stream_count == 36

// Active render-pass target signature recorded by begin_pass (40 bytes)
struct SimPassSig, layout=c
	color_fmt: u32[4]
	depth_fmt: u32
	stencil_fmt: u32
	samples: u32
	color_count: u32
	view_mask: u32
	flags: u32
end
assert SimPassSig.SIZE == 40
assert SimPassSig.depth_fmt == 16
assert SimPassSig.samples == 24
assert SimPassSig.color_count == 28
assert SimPassSig.view_mask == 32

// Deterministic virtual GPU device state (carved from caller DeviceDesc.mem; 432 bytes)
struct SimState, layout=c
	res_tbl: bt.ResTable
	faults: SimFaults
	vram_cpu_base: u64
	vram_cap: u64
	vram_used: u64
	queue_ptr: u64
	queue_cap: u32
	queue_count: u32
	now_ns: u64
	gfx_submitted: u64
	gfx_completed: u64
	cs_submitted: u64
	cs_completed: u64
	cmd_hash: u64
	submit_count: u64
	draw_count: u64
	dispatch_count: u64
	barrier_count: u64
	copy_count: u64
	dirty_mask: u32
	hazard_count: u32
	uaf_count: u32
	recover_count: u32
	slab_alive: u32
	buf_alive: u32
	tex_alive: u32
	pipe_alive: u32
	last_hash_in: u64
	_pad0: u64
	_pad1: u64
	tex_ptr: u64    // SimTex[res_cap] carved from caller memory
	pipe_ptr: u64   // SimPipe[res_cap] carved from caller memory
	pass_sig: SimPassSig
	dyn: bt.DynamicState
	in_pass: u32
	_pad2: u32
	_pad3: u64
	_pad4: u64
end
assert SimState.SIZE == 432
assert SimState.faults == 32
assert SimState.vram_cpu_base == 120
assert SimState.now_ns == 160
assert SimState.dirty_mask == 248
assert SimState.slab_alive == 264
assert SimState.tex_ptr == 304
assert SimState.pipe_ptr == 312
assert SimState.pass_sig == 320
assert SimState.dyn == 360
assert SimState.in_pass == 408

// ---- Public Contracts (all <= 4 GP args, pin-safe across all 6 ABIs) ----

// hydro: function get_ops(out_ops: *bt.DriverOps)
contract get_ops
	inputs    abi.arg0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function open(dev: *bt.Device, desc: *const bt.DeviceDesc): i32
contract open
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function close(dev: *bt.Device): i32
contract close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function caps(dev: *const bt.Device, out_caps: *bt.Caps): i32
contract caps
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function alloc_slab(dev: *bt.Device, bytes: u64, mem_flags: u32, out_slab: *bt.Slab): i32
contract alloc_slab
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function free_slab(dev: *bt.Device, slab: *bt.Slab): i32
contract free_slab
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function sync_host(dev: *bt.Device, slab: *const bt.Slab, offset: u64, len: u64): i32
contract sync_host
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function new_buffer(dev: *bt.Device, desc: *const bt.BufferDesc, out_buf: *bt.Buffer): i32
contract new_buffer
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 304
	stack_net 0
end

// hydro: function free_buffer(dev: *bt.Device, buf: *bt.Buffer): i32
contract free_buffer
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 144
	stack_net 0
end

// hydro: function new_texture(dev: *bt.Device, desc: *const bt.TextureDesc, out_tex: *bt.Texture): i32
contract new_texture
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

// hydro: function free_texture(dev: *bt.Device, tex: *bt.Texture): i32
contract free_texture
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 144
	stack_net 0
end

// hydro: function new_compute(dev: *bt.Device, desc: *const bt.ComputeDesc, out_pipe: *bt.Handle): i32
contract new_compute
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 144
	stack_net 0
end

// hydro: function new_gfx(dev: *bt.Device, desc: *const bt.GfxDesc, out_pipe: *bt.Handle): i32
contract new_gfx
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

// hydro: function free_pipeline(dev: *bt.Device, handle: u64): i32
contract free_pipeline
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function begin(dev: *bt.Device, cmd: *bt.Cmd, ib: *const bt.Buffer): i32
contract begin
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function finish(cmd: *bt.Cmd): i32
contract finish
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function bind(cmd: *bt.Cmd, handle: u64): i32
contract bind
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function constants(cmd: *bt.Cmd, stage: u32, src: *const u8, bytes: u32): i32
contract constants
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function begin_pass(cmd: *bt.Cmd, pass: *const bt.Pass): i32
contract begin_pass
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 320
	stack_net 0
end

// hydro: function viewport(cmd: *bt.Cmd, vp: *const bt.Viewport): i32
contract viewport
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function scissor(cmd: *bt.Cmd, rect: *const bt.Rect): i32
contract scissor
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function draw(cmd: *bt.Cmd, desc: *const bt.Draw): i32
contract draw
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 512
	stack_net 0
end

// hydro: function draw_indirect(cmd: *bt.Cmd, desc: *const bt.IndirectDraw): i32
contract draw_indirect
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 512
	stack_net 0
end

// hydro: function end_pass(cmd: *bt.Cmd): i32
contract end_pass
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function dispatch(cmd: *bt.Cmd, desc: *const bt.Dispatch): i32
contract dispatch
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 512
	stack_net 0
end

// hydro: function dispatch_indirect(cmd: *bt.Cmd, buf_va: u64, offset: u64): i32
contract dispatch_indirect
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function copy(cmd: *bt.Cmd, desc: *const bt.Copy): i32
contract copy
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function barrier(cmd: *bt.Cmd, mask: u32): i32
contract barrier
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function timestamp(cmd: *bt.Cmd, dst_va: u64, flags: u32): i32
contract timestamp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// hydro: function submit(dev: *bt.Device, queue: u32, cmd: *bt.Cmd, out_fence: *bt.Fence): i32
contract submit
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 336
	stack_net 0
end

// hydro: function submit_batch(dev: *bt.Device, desc: *const bt.Submit, out_fence: *bt.Fence): i32
contract submit_batch
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 208
	stack_net 0
end

// hydro: function wait(dev: *bt.Device, fence: *bt.Fence, timeout_ns: u64): i32
contract wait
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 176
	stack_net 0
end

// hydro: function poll(dev: *bt.Device, fence: *bt.Fence): i32
contract poll
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ---- VAPOR Simulation & Inspection Contracts ----

// hydro: function advance(dev: *bt.Device, now_ns: u64): i32
contract advance
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 96
	stack_net 0
end

// hydro: function trigger_lost(dev: *bt.Device): i32
contract trigger_lost
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function recover(dev: *bt.Device): i32
contract recover
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 64
	stack_net 0
end

// hydro: function faults_ptr(dev: *bt.Device): *SimFaults
contract faults_ptr
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

// hydro: function state_ptr(dev: *const bt.Device): *const SimState
contract state_ptr
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

// hydro: function snap_hash(dev: *const bt.Device): u64
contract snap_hash
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 80
	stack_net 0
end

// hydro: function check_invariants(dev: *const bt.Device): i32
contract check_invariants
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function set_dynamic_state(cmd: *bt.Cmd, state: *const bt.DynamicState): i32
contract set_dynamic_state
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

// hydro: function resolve_msaa(cmd: *bt.Cmd, desc: *const bt.ResolveDesc): i32
contract resolve_msaa
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 144
	stack_net 0
end

// Internal helpers
contract _hash_mix
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

contract _emit_pkt
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Live texture metadata record for a handle (0 when the handle is dead, stale or foreign)
contract _sim_tex
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

// Validate an MSAA resolve destination handle + mode against a multisampled source
contract _check_resolve
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 144
	stack_net 0
end

// Compare a pipeline signature record with the active pass target signature
contract _sig_match
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// Validate a counted VertexBinding array
contract _check_streams
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// _hash_mix(h: arg0, val: arg1) -> ret0 (SplitMix64-style deterministic integer mix)
_hash_mix:
	do
		let h @ abi.arg0, v @ abi.arg1, t0 @ abi.t0, r0 @ abi.ret0
		r0 := h
		r0 ^= v
		movi @t0, 0x9e3779b97f4a7c15
		r0 += t0
		t0 = r0
		t0 >>= 30
		r0 ^= t0
		movi @t0, 0xbf58476d1ce4e5b9
		r0 *= t0
		t0 = r0
		t0 >>= 27
		r0 ^= t0
		movi @t0, 0x94d049bb133111eb
		r0 *= t0
		t0 = r0
		t0 >>= 31
		r0 ^= t0
		ret
	end

// _emit_pkt(cmd: arg0, op: arg1, payload_bytes: arg2) -> ret0 = Status.OK / Status.OVERFLOW
// Appends an 8-byte header + payload_bytes (rounded up to 8B) into cmd's IB buffer.
_emit_pkt:
	do
		let cmd @ abi.arg0, op @ abi.arg1, plen @ abi.arg2, scr @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		t0:32 = mem32[cmd + bt.Cmd.err]
		if t0:32 ~= 0 then
			r0 = smem32[cmd + bt.Cmd.err]
			ret
		end
		t0 = plen
		t0 += 15
		t0 &= -8
		t1 = mem64[cmd + bt.Cmd.cursor]
		scr = mem64[cmd + bt.Cmd.ib_cap]
		if t1 >u scr then
			scr = bt.Status.OVERFLOW
			mem32[cmd + bt.Cmd.err] = scr:32
			r0 := scr
			ret
		end
		scr -= t1
		if t0 >u scr then
			scr = bt.Status.OVERFLOW
			mem32[cmd + bt.Cmd.err] = scr:32
			r0 := scr
			ret
		end
		scr = mem64[cmd + bt.Cmd.ib_cpu_va]
		if scr ~= 0 then
			scr += t1
			mem32[scr] = op:32
			mem32[scr + 4] = plen:32
		end
		t1 += t0
		mem64[cmd + bt.Cmd.cursor] = t1
		r0 = bt.Status.OK
		ret
	end

// _sim_tex(st: arg0, handle: arg1) -> ret0 = *SimTex of a live texture (0 otherwise)
_sim_tex:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let st @ abi.s0, h @ abi.s1
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			st := a0
			h := a1
			a0 := st
			a1 := h
			a2 = bt.ResKind.TEXTURE
			invoke core.table_get
			if r0 == 0 then
				goto .done
			end
			// SimTex records are indexed by the low 32 handle id bits (stride 32)
			t0 = h
			t0 <<= 32
			t0 >>= 27
			r0 = mem64[st + SimState.tex_ptr]
			r0 += t0
			.done:
		end
		ret
	end

// _check_resolve(st: arg0, src: arg1 = *SimTex, dst_handle: arg2, mode: arg3) -> ret0
_check_resolve:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let st @ abi.s0, src @ abi.s1, mode @ abi.s2, dst @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			st := a0
			src := a1
			mode := a3
			if src == 0 then
				goto .bad
			end
			if a2 == 0 then
				goto .bad
			end
			// ResolveMode.NONE is never routed here; AVERAGE..SAMPLE0 only
			if mode:32 <u 1 then
				goto .bad
			end
			if mode:32 >u 4 then
				goto .bad
			end
			// Only multisampled sources can be resolved
			t0:32 = mem32[src + SimTex.samples]
			if t0:32 <=u 1 then
				goto .bad
			end
			// Destination must match the source extent & format at single-sample
			a0 := st
			a1 := a2
			invoke _sim_tex
			if r0 == 0 then
				goto .bad
			end
			dst := r0
			t0:32 = mem32[dst + SimTex.samples]
			if t0:32 ~= 1 then
				goto .bad
			end
			t0:32 = mem32[dst + SimTex.format]
			t1:32 = mem32[src + SimTex.format]
			if t0:32 ~= t1:32 then
				goto .bad
			end
			t0:32 = mem32[dst + SimTex.width]
			t1:32 = mem32[src + SimTex.width]
			if t0:32 ~= t1:32 then
				goto .bad
			end
			t0:32 = mem32[dst + SimTex.height]
			t1:32 = mem32[src + SimTex.height]
			if t0:32 ~= t1:32 then
				goto .bad
			end
			// AVERAGE is undefined for R32U and depth formats
			if mode:32 == bt.ResolveMode.AVERAGE then
				t0:32 = mem32[src + SimTex.format]
				if t0:32 == bt.Format.R32U then
					goto .bad
				end
				if t0:32 == bt.Format.D32F then
					goto .bad
				end
				if t0:32 == bt.Format.D32F_S8 then
					goto .bad
				end
			end
			r0 = bt.Status.OK
			goto .done
			.bad:
			r0 = bt.Status.INVALID
			.done:
		end
		ret
	end

// _sig_match(pipe: arg0 = *SimPipe, sig: arg1 = *SimPassSig) -> ret0 = 1 when compatible
_sig_match:
	do
		let p @ abi.arg0, s @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if p == 0 then
			r0 = 0
			ret
		end
		if s == 0 then
			r0 = 0
			ret
		end
		t0:32 = mem32[p + SimPipe.color_count]
		t1:32 = mem32[s + SimPassSig.color_count]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		t0:32 = mem32[p + SimPipe.depth_fmt]
		t1:32 = mem32[s + SimPassSig.depth_fmt]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		t0:32 = mem32[p + SimPipe.stencil_fmt]
		t1:32 = mem32[s + SimPassSig.stencil_fmt]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		t0:32 = mem32[p + SimPipe.samples]
		t1:32 = mem32[s + SimPassSig.samples]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		t0:32 = mem32[p + SimPipe.view_mask]
		t1:32 = mem32[s + SimPassSig.view_mask]
		if t0:32 ~= t1:32 then
			r0 = 0
			ret
		end
		// Every color target format (unused slots are zero on both sides)
		t0 = mem64[p + SimPipe.color_fmt]
		t1 = mem64[s + SimPassSig.color_fmt]
		if t0 ~= t1 then
			r0 = 0
			ret
		end
		t0 = mem64[p + SimPipe.color_fmt + 8]
		t1 = mem64[s + SimPassSig.color_fmt + 8]
		if t0 ~= t1 then
			r0 = 0
			ret
		end
		r0 = 1
		ret
	end

// _check_streams(ptr: arg0 = *const VertexBinding, count: arg1) -> ret0 = Status
_check_streams:
	do
		let ptr @ abi.arg0, left @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if left:32 == 0 then
			r0 = bt.Status.OK
			ret
		end
		if ptr == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		// SIM max_vertex_streams == 8
		if left:32 >u 8 then
			r0 = bt.Status.INVALID
			ret
		end
		.lp:
		t0 = mem64[ptr + bt.VertexBinding.size_bytes]
		if t0 ~= 0 then
			t1 = mem64[ptr + bt.VertexBinding.va]
			if t1 == 0 then
				r0 = bt.Status.INVALID
				ret
			end
		end
		ptr += bt.VertexBinding.SIZE
		left:32 -= 1
		if left:32 ~= 0 then
			goto .lp
		end
		r0 = bt.Status.OK
		ret
	end

get_ops:
	do
		let out @ abi.arg0, fn_p @ abi.t0
		if out == 0 then
			ret
		end
		addr.near @fn_p, open
		mem64[out + bt.DriverOps.open] = fn_p
		addr.near @fn_p, close
		mem64[out + bt.DriverOps.close] = fn_p
		addr.near @fn_p, caps
		mem64[out + bt.DriverOps.caps] = fn_p
		addr.near @fn_p, alloc_slab
		mem64[out + bt.DriverOps.alloc_slab] = fn_p
		addr.near @fn_p, free_slab
		mem64[out + bt.DriverOps.free_slab] = fn_p
		addr.near @fn_p, sync_host
		mem64[out + bt.DriverOps.sync_host] = fn_p
		addr.near @fn_p, new_buffer
		mem64[out + bt.DriverOps.new_buffer] = fn_p
		addr.near @fn_p, free_buffer
		mem64[out + bt.DriverOps.free_buffer] = fn_p
		addr.near @fn_p, new_texture
		mem64[out + bt.DriverOps.new_texture] = fn_p
		addr.near @fn_p, free_texture
		mem64[out + bt.DriverOps.free_texture] = fn_p
		addr.near @fn_p, new_compute
		mem64[out + bt.DriverOps.new_compute] = fn_p
		addr.near @fn_p, new_gfx
		mem64[out + bt.DriverOps.new_gfx] = fn_p
		addr.near @fn_p, free_pipeline
		mem64[out + bt.DriverOps.free_pipeline] = fn_p
		addr.near @fn_p, begin
		mem64[out + bt.DriverOps.begin] = fn_p
		addr.near @fn_p, finish
		mem64[out + bt.DriverOps.finish] = fn_p
		addr.near @fn_p, bind
		mem64[out + bt.DriverOps.bind] = fn_p
		addr.near @fn_p, constants
		mem64[out + bt.DriverOps.constants] = fn_p
		addr.near @fn_p, begin_pass
		mem64[out + bt.DriverOps.begin_pass] = fn_p
		addr.near @fn_p, viewport
		mem64[out + bt.DriverOps.viewport] = fn_p
		addr.near @fn_p, scissor
		mem64[out + bt.DriverOps.scissor] = fn_p
		addr.near @fn_p, draw
		mem64[out + bt.DriverOps.draw] = fn_p
		addr.near @fn_p, draw_indirect
		mem64[out + bt.DriverOps.draw_indirect] = fn_p
		addr.near @fn_p, end_pass
		mem64[out + bt.DriverOps.end_pass] = fn_p
		addr.near @fn_p, dispatch
		mem64[out + bt.DriverOps.dispatch] = fn_p
		addr.near @fn_p, dispatch_indirect
		mem64[out + bt.DriverOps.dispatch_indirect] = fn_p
		addr.near @fn_p, copy
		mem64[out + bt.DriverOps.copy] = fn_p
		addr.near @fn_p, barrier
		mem64[out + bt.DriverOps.barrier] = fn_p
		addr.near @fn_p, timestamp
		mem64[out + bt.DriverOps.timestamp] = fn_p
		addr.near @fn_p, submit
		mem64[out + bt.DriverOps.submit] = fn_p
		addr.near @fn_p, submit_batch
		mem64[out + bt.DriverOps.submit_batch] = fn_p
		addr.near @fn_p, wait
		mem64[out + bt.DriverOps.wait] = fn_p
		addr.near @fn_p, poll
		mem64[out + bt.DriverOps.poll] = fn_p
		addr.near @fn_p, set_dynamic_state
		mem64[out + bt.DriverOps.set_dynamic_state] = fn_p
		addr.near @fn_p, resolve_msaa
		mem64[out + bt.DriverOps.resolve_msaa] = fn_p
		addr.near @fn_p, prof.probe_sim
		mem64[out + bt.DriverOps.silicon_profile] = fn_p
		ret
	end

open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, st @ abi.s2, cur @ abi.s3, cap @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1

			t0 = mem64[desc + bt.DeviceDesc.mem]
			t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Need at least SimState + 16 ResSlots + 16 QueueEntries + 4096B virtual VRAM
			movi @r0, 4096 + 2048
			if t1 <u r0 then
				r0 = bt.Status.OOM
				goto .done
			end

			// Zero SimState header
			st := t0
			a0 := st
			movi @a1, SimState.SIZE
			invoke core._zero

			// Populate Device fields (preserve ops if caller already set it)
			mem64[dev + bt.Device.state] = st
			mem64[dev + bt.Device.mem] = st
			t1 = mem64[desc + bt.DeviceDesc.mem_bytes]
			mem64[dev + bt.Device.mem_bytes] = t1
			t0 = bt.BackendKind.SIM
			mem32[dev + bt.Device.kind] = t0:32
			t0:32 = mem32[desc + bt.DeviceDesc.flags]
			mem32[dev + bt.Device.flags] = t0:32
			t0 = mem64[desc + bt.DeviceDesc.user_ctx]
			mem64[dev + bt.Device.user_ctx] = t0
			t0 = 0
			mem32[dev + bt.Device.lost] = t0:32

			// Compute caller-requested ResTable capacity (zero artificial cap!)
			cap = 0
			t0:32 = mem32[desc + bt.DeviceDesc.max_buffers]
			cap += t0
			t0:32 = mem32[desc + bt.DeviceDesc.max_textures]
			cap += t0
			t0:32 = mem32[desc + bt.DeviceDesc.max_pipelines]
			cap += t0
			t0:32 = mem32[desc + bt.DeviceDesc.max_slabs]
			cap += t0
			if cap == 0 then
				// Default: use 1/8 of caller memory for resource slots (at least 16)
				cap = t1
				cap >>= 9
				if cap <u 16 then
					cap = 16
				end
			end

			// Place ResSlot[cap] (64 B), SimTex[cap] (32 B) & SimPipe[cap] (64 B) after SimState
			cur = SimState.SIZE
			cur += 63
			cur &= -64
			t0 = cap
			t0 <<= 6
			t1 = cap
			t1 <<= 5
			t0 += t1
			t1 = cap
			t1 <<= 6
			t0 += t1
			t1 = cur
			t1 += t0
			r0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			if t1 >=u r0 then
				r0 = bt.Status.OOM
				goto .done
			end

			a0 := st
			a1 = st
			a1 += cur
			a2 := cap
			invoke core.table_init
			if r0 ~= bt.Status.OK then
				goto .done
			end
			mem64[dev + bt.Device.res_table] = st
			mem32[dev + bt.Device.res_cap] = cap:32
			t0 = 0
			mem32[dev + bt.Device.res_alive] = t0:32
			t0 = 1
			mem32[dev + bt.Device.next_gen] = t0:32

			// Carve & zero SimTex[cap] and SimPipe[cap] metadata arrays after ResSlot[cap]
			t0 = cap
			t0 <<= 6
			a0 = st
			a0 += cur
			a0 += t0
			mem64[st + SimState.tex_ptr] = a0
			t0 = cap
			t0 <<= 5
			a1 = a0
			a1 += t0
			mem64[st + SimState.pipe_ptr] = a1
			a2 = cap
			a2 <<= 6
			a1 = cap
			a1 <<= 5
			a1 += a2
			invoke core._zero

			// Advance cur past ResSlot[cap] + SimTex[cap] + SimPipe[cap], then carve the queue ring
			t0 = cap
			t0 <<= 6
			cur += t0
			t0 = cap
			t0 <<= 5
			cur += t0
			t0 = cap
			t0 <<= 6
			cur += t0
			cur += 63
			cur &= -64

			cap = 64
			t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			t0 -= cur
			// Reserve at least half of remaining bytes for virtual VRAM
			t1 = cap
			t1 <<= 6
			r0 = t0
			r0 >>= 1
			if t1 >u r0 then
				cap = 16
				t1 = cap
				t1 <<= 6
				if t1 >=u t0 then
					r0 = bt.Status.OOM
					goto .done
				end
			end

			a0 = st
			a0 += cur
			a1 := t1
			invoke core._zero
			t0 = st
			t0 += cur
			mem64[st + SimState.queue_ptr] = t0
			mem32[st + SimState.queue_cap] = cap:32
			t0 = 0
			mem32[st + SimState.queue_count] = t0:32

			// Advance cur past queue ring; remainder is virtual VRAM slab space (64B aligned)
			t1 = cap
			t1 <<= 6
			cur += t1
			cur += 63
			cur &= -64
			t0 = mem64[desc + bt.DeviceDesc.mem_bytes]
			if cur >=u t0 then
				r0 = bt.Status.OOM
				goto .done
			end
			mem64[dev + bt.Device.mem_used] = cur
			t1 = st
			t1 += cur
			mem64[st + SimState.vram_cpu_base] = t1
			t0 -= cur
			mem64[st + SimState.vram_cap] = t0
			t1 = 0
			mem64[st + SimState.vram_used] = t1

			// Seed canonical initial cmd_hash & PRNG state
			movi @t0, 0x424946524F535431
			mem64[st + SimState.cmd_hash] = t0
			movi @t0, 0x5641504F5253494D
			mem64[st + SimState.faults + SimFaults.rng_state] = t0
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

close:
	do
		let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0 = 0
		mem64[dev + bt.Device.state] = t0
		mem32[dev + bt.Device.lost] = t0:32
		r0 = bt.Status.OK
		ret
	end

caps:
	do
		let dev @ abi.arg0, out @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		if out == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t1 = mem64[dev + bt.Device.state]
		if t1 == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0 = bt.BackendKind.SIM
		mem32[out + bt.Caps.kind] = t0:32
		movi @t0, 0x53415048
		mem32[out + bt.Caps.vendor_id] = t0:32
		t0 = 1
		mem32[out + bt.Caps.device_id] = t0:32
		movi @t0, features.SIM
		mem32[out + bt.Caps.flags] = t0:32
		t0 = mem64[t1 + SimState.vram_cap]
		mem64[out + bt.Caps.vram_bytes] = t0
		movi @t0, 1000000000
		mem64[out + bt.Caps.clock_hz] = t0
		t0 = 32
		mem32[out + bt.Caps.wave_size] = t0:32
		t0 = 1024
		mem32[out + bt.Caps.max_wg_size] = t0:32
		t0 = 4
		mem32[out + bt.Caps.max_mrts] = t0:32
		t0 = 256
		mem32[out + bt.Caps.max_push_bytes] = t0:32
		t0 = 64
		mem32[out + bt.Caps.min_buf_align] = t0:32
		t0 = 256
		mem32[out + bt.Caps.tex_pitch_align] = t0:32
		t0 = 128
		mem32[out + bt.Caps.shader_align] = t0:32
		t0 = 1
		mem32[out + bt.Caps.max_anisotropy] = t0:32
		r0 = bt.Status.OK
		ret
	end

alloc_slab:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, st @ abi.s1, bytes @ abi.s2, out @ abi.s3, mflags @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h: bt.Handle), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a3 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			bytes := a1
			mflags := a2
			out := a3
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end

			// Check VAPOR injected alloc fault
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.ALLOC
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.OOM
				end
				goto .done
			end

			// Align requested size up to 64 bytes (overflow-checked)
			movi @t0, 63
			t1 = bytes
			t1 += t0
			if t1 <u bytes then
				r0 = bt.Status.OOM
				goto .done
			end
			t1 &= -64
			bytes := t1

			// Effective VRAM ceiling reduced by Toxic pressure (each point shrinks by 1%)
			t0 = mem64[st + SimState.vram_cap]
			t1:32 = mem32[st + SimState.faults + SimFaults.toxic_pressure]
			if t1:32 >=u 100 then
				r0 = bt.Status.OOM
				goto .done
			end
			if t1:32 >u 0 then
				r0 = t0
				r0 >>= 7
				r0 *= t1
				if r0 >=u t0 then
					r0 = bt.Status.OOM
					goto .done
				end
				t0 -= r0
			end

			t1 = mem64[st + SimState.vram_used]
			if t1 >u t0 then
				r0 = bt.Status.OOM
				goto .done
			end
			t0 -= t1
			if bytes >u t0 then
				r0 = bt.Status.OOM
				goto .done
			end

			// Allocate tracked ResSlot for slab lifecycle & leak accounting
			a0 := st
			a1 = bt.ResKind.SLAB
			addr_stack @a2, frame.h
			invoke core.table_alloc
			if r0 ~= bt.Status.OK then
				goto .done
			end

			t1 = mem64[st + SimState.vram_used]
			t0 = t1
			t0 += bytes
			mem64[st + SimState.vram_used] = t0

			// Populate Slab with deterministic canonical gpu_va = VA_BASE + off
			movi @r0, VA_BASE
			r0 += t1
			mem64[out + bt.Slab.gpu_va] = r0
			r0 = mem64[st + SimState.vram_cpu_base]
			r0 += t1
			mem64[out + bt.Slab.cpu_va] = r0
			mem64[out + bt.Slab.size] = bytes
			t0:32 = mem32[stack + frame.h + bt.Handle.id]
			mem32[out + bt.Slab.handle] = t0:32
			t0:32 = mem32[stack + frame.h + bt.Handle.gen]
			mem32[out + bt.Slab.aux] = t0:32
			mem32[out + bt.Slab.mem] = mflags:32
			t0 = bt.BackendKind.SIM
			mem32[out + bt.Slab.tag] = t0:32
			mem64[out + bt.Slab.owner] = dev

			// Store slab metadata inside ResSlot
			a0 := st
			a1 = mem64[stack + frame.h]
			a2 = bt.ResKind.SLAB
			invoke core.table_get
			if r0 ~= 0 then
				t0 = mem64[out + bt.Slab.gpu_va]
				mem64[r0 + bt.ResSlot.va] = t0
				t0 = mem64[out + bt.Slab.cpu_va]
				mem64[r0 + bt.ResSlot.cpu_va] = t0
				mem64[r0 + bt.ResSlot.size] = bytes
			end

			t0:32 = mem32[st + SimState.slab_alive]
			t0:32 += 1
			mem32[st + SimState.slab_alive] = t0:32
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

free_slab:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, st @ abi.s1, slab @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			slab := a1
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Pack (handle=id, aux=gen) into 64-bit Handle
			t0:32 = mem32[slab + bt.Slab.handle]
			t1:32 = mem32[slab + bt.Slab.aux]
			t1 <<= 32
			t0 |= t1
			a0 := st
			a1 := t0
			a2 = bt.ResKind.SLAB
			invoke core.table_free
			if r0 ~= bt.Status.OK then
				t0:32 = mem32[st + SimState.uaf_count]
				t0:32 += 1
				mem32[st + SimState.uaf_count] = t0:32
				goto .done
			end
			t0 = 0
			mem64[slab + bt.Slab.gpu_va] = t0
			mem64[slab + bt.Slab.cpu_va] = t0
			mem64[slab + bt.Slab.size] = t0
			mem32[slab + bt.Slab.aux] = t0:32
			t0:32 = mem32[st + SimState.slab_alive]
			if t0:32 >u 0 then
				t0:32 -= 1
				mem32[st + SimState.slab_alive] = t0:32
			end
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

sync_host:
	do
		let dev @ abi.arg0, slab @ abi.arg1, off @ abi.arg2, len @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		if slab == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0 = mem64[dev + bt.Device.state]
		if t0 == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t1 = mem64[slab + bt.Slab.size]
		if off >u t1 then
			r0 = bt.Status.INVALID
			ret
		end
		t1 -= off
		if len >u t1 then
			r0 = bt.Status.INVALID
			ret
		end
		// Clear DIRTY_HOST bit once host sync is explicitly performed
		t1:32 = mem32[t0 + SimState.dirty_mask]
		movi @r0, 0xFFFFFFFF ^ DIRTY_HOST
		t1:32 &= r0:32
		mem32[t0 + SimState.dirty_mask] = t1:32
		r0 = bt.Status.OK
		ret
	end

new_buffer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, slab_p @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_slab: bt.Slab, h: bt.Handle), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1
			out := a2
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.CREATE
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.OOM
				end
				goto .done
			end

			t0 = mem64[desc + bt.BufferDesc.size]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end

			// If caller passed an existing Slab, slice offset 0; else allocate backing slab
			slab_p = mem64[desc + bt.BufferDesc.slab]
			if slab_p == 0 then
				a0 := dev
				a1 := t0
				a2:32 = mem32[desc + bt.BufferDesc.mem]
				addr_stack @a3, frame.tmp_slab
				invoke alloc_slab
				if r0 ~= bt.Status.OK then
					goto .done
				end
				addr_stack @slab_p, frame.tmp_slab
			else
				t1 = mem64[slab_p + bt.Slab.size]
				if t0 >u t1 then
					r0 = bt.Status.OOM
					goto .done
				end
			end

			// Track buffer in ResTable
			a0 := st
			a1 = bt.ResKind.BUFFER
			addr_stack @a2, frame.h
			invoke core.table_alloc
			if r0 ~= bt.Status.OK then
				// Roll back owned slab on ResTable OOM
				t0 = mem64[desc + bt.BufferDesc.slab]
				if t0 == 0 then
					a0 := dev
					addr_stack @a1, frame.tmp_slab
					invoke free_slab
				end
				r0 = bt.Status.OOM
				goto .done
			end

			t0 = mem64[slab_p + bt.Slab.gpu_va]
			mem64[out + bt.Buffer.gpu_va] = t0
			t0 = mem64[slab_p + bt.Slab.cpu_va]
			mem64[out + bt.Buffer.cpu_va] = t0
			t0 = mem64[desc + bt.BufferDesc.size]
			mem64[out + bt.Buffer.size] = t0
			t1 = 0
			mem64[out + bt.Buffer.offset] = t1
			t0 = mem64[stack + frame.h]
			mem64[out + bt.Buffer.handle] = t0
			t1:32 = mem32[desc + bt.BufferDesc.mem]
			mem32[out + bt.Buffer.mem] = t1:32
			t1 = 0
			mem32[out + bt.Buffer._pad0] = t1:32

			// Populate ResSlot (aux0 holds owned slab handle if we allocated tmp_slab)
			a0 := st
			a1 = mem64[stack + frame.h]
			a2 = bt.ResKind.BUFFER
			invoke core.table_get
			if r0 ~= 0 then
				t0 = mem64[out + bt.Buffer.gpu_va]
				mem64[r0 + bt.ResSlot.va] = t0
				t0 = mem64[out + bt.Buffer.cpu_va]
				mem64[r0 + bt.ResSlot.cpu_va] = t0
				t0 = mem64[out + bt.Buffer.size]
				mem64[r0 + bt.ResSlot.size] = t0
				t0 = mem64[desc + bt.BufferDesc.slab]
				if t0 == 0 then
					t0:32 = mem32[stack + frame.tmp_slab + bt.Slab.handle]
					t1:32 = mem32[stack + frame.tmp_slab + bt.Slab.aux]
					t1 <<= 32
					t0 |= t1
					mem64[r0 + bt.ResSlot.aux0] = t0
				end
			end

			// Copy optional initial data directly into mapped buffer memory
			t0 = mem64[desc + bt.BufferDesc.init_data]
			t1 = mem64[desc + bt.BufferDesc.init_bytes]
			if t0 ~= 0 then
				if t1 >u 0 then
					r0 = mem64[out + bt.Buffer.size]
					if t1 >u r0 then
						t1 := r0
					end
					a0 = mem64[out + bt.Buffer.cpu_va]
					a1 := t0
					a2 := t1
					invoke core._copy
				end
			end

			t0:32 = mem32[st + SimState.buf_alive]
			t0:32 += 1
			mem32[st + SimState.buf_alive] = t0:32
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

free_buffer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, st @ abi.s1, buf @ abi.s2, owned @ abi.s3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			buf := a1
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end

			// Look up slot first so we can release any internally owned slab too
			a0 := st
			a1 = mem64[buf + bt.Buffer.handle]
			a2 = bt.ResKind.BUFFER
			invoke core.table_get
			if r0 == 0 then
				t0:32 = mem32[st + SimState.uaf_count]
				t0:32 += 1
				mem32[st + SimState.uaf_count] = t0:32
				r0 = bt.Status.INVALID
				goto .done
			end
			owned = mem64[r0 + bt.ResSlot.aux0]

			a0 := st
			a1 = mem64[buf + bt.Buffer.handle]
			a2 = bt.ResKind.BUFFER
			invoke core.table_free
			if r0 ~= bt.Status.OK then
				goto .done
			end
			if owned ~= 0 then
				a0 := st
				a1 := owned
				a2 = bt.ResKind.SLAB
				invoke core.table_free
				if r0 == bt.Status.OK then
					t0:32 = mem32[st + SimState.slab_alive]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[st + SimState.slab_alive] = t0:32
					end
				end
			end
			t0 = 0
			mem64[buf + bt.Buffer.handle] = t0
			mem64[buf + bt.Buffer.gpu_va] = t0
			mem64[buf + bt.Buffer.cpu_va] = t0
			mem64[buf + bt.Buffer.size] = t0
			t0:32 = mem32[st + SimState.buf_alive]
			if t0:32 >u 0 then
				t0:32 -= 1
				mem32[st + SimState.buf_alive] = t0:32
			end
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

new_texture:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, pitch @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_slab: bt.Slab, h: bt.Handle, total: u64, slab_p: u64), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1
			out := a2
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.CREATE
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.OOM
				end
				goto .done
			end

			t0:32 = mem32[desc + bt.TextureDesc.width]
			t1:32 = mem32[desc + bt.TextureDesc.height]
			if t0:32 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if t1:32 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Native sample count: 0 or 1 = single-sample, 2 or 4 = MSAA (SIM max 4x)
			t0:32 = mem32[desc + bt.TextureDesc.samples]
			if t0:32 == 0 then
				t0 = 1
			end
			if t0:32 ~= 1 then
				if t0:32 ~= 2 then
					if t0:32 ~= 4 then
						r0 = bt.Status.INVALID
						goto .done
					end
				end
			end
			// Array layers are normalized (0 -> 1) when the SIM record is stored
			a0:32 = mem32[desc + bt.TextureDesc.format]
			invoke core.format_info
			if r0 ~= 0 then
				r0:32 = mem8[r0 + bt.FormatInfo.bytes_per_block]
			end
			if r0:32 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end

			// 256-byte aligned pitch = align_up(width * bpp, 256)
			t0:32 = mem32[desc + bt.TextureDesc.width]
			pitch = t0
			pitch *= r0
			pitch += 255
			pitch &= -256

			t1:32 = mem32[desc + bt.TextureDesc.height]
			t0 = pitch
			t0 *= t1
			mem64[stack + frame.total] = t0

			t1 = mem64[desc + bt.TextureDesc.slab]
			if t1 == 0 then
				a0 := dev
				a1 := t0
				a2:32 = mem32[desc + bt.TextureDesc.mem]
				addr_stack @a3, frame.tmp_slab
				invoke alloc_slab
				if r0 ~= bt.Status.OK then
					goto .done
				end
				addr_stack @t1, frame.tmp_slab
			else
				r0 = mem64[t1 + bt.Slab.size]
				if t0 >u r0 then
					r0 = bt.Status.OOM
					goto .done
				end
			end
			mem64[stack + frame.slab_p] = t1

			a0 := st
			a1 = bt.ResKind.TEXTURE
			addr_stack @a2, frame.h
			invoke core.table_alloc
			if r0 ~= bt.Status.OK then
				t0 = mem64[desc + bt.TextureDesc.slab]
				if t0 == 0 then
					a0 := dev
					addr_stack @a1, frame.tmp_slab
					invoke free_slab
				end
				r0 = bt.Status.OOM
				goto .done
			end

			t1 = mem64[stack + frame.slab_p]
			t0 = mem64[t1 + bt.Slab.gpu_va]
			mem64[out + bt.Texture.gpu_va] = t0
			t0 = mem64[t1 + bt.Slab.cpu_va]
			mem64[out + bt.Texture.cpu_va] = t0
			t0 = mem64[stack + frame.h]
			mem64[out + bt.Texture.handle] = t0
			t0:32 = mem32[desc + bt.TextureDesc.width]
			mem32[out + bt.Texture.width] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.height]
			mem32[out + bt.Texture.height] = t0:32
			mem32[out + bt.Texture.pitch] = pitch:32
			t0:32 = mem32[desc + bt.TextureDesc.format]
			mem32[out + bt.Texture.format] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.mem]
			mem32[out + bt.Texture.mem] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.mip_levels]
			if t0:32 == 0 then
				t0 = 1
			end
			mem32[out + bt.Texture.mip_levels] = t0:32

			a0 := st
			a1 = mem64[stack + frame.h]
			a2 = bt.ResKind.TEXTURE
			invoke core.table_get
			if r0 ~= 0 then
				t0 = mem64[out + bt.Texture.gpu_va]
				mem64[r0 + bt.ResSlot.va] = t0
				t0 = mem64[out + bt.Texture.cpu_va]
				mem64[r0 + bt.ResSlot.cpu_va] = t0
				t0 = mem64[stack + frame.total]
				mem64[r0 + bt.ResSlot.size] = t0
				t0:32 = mem32[out + bt.Texture.width]
				mem32[r0 + bt.ResSlot.w] = t0:32
				t0:32 = mem32[out + bt.Texture.height]
				mem32[r0 + bt.ResSlot.h] = t0:32
				t0:32 = mem32[out + bt.Texture.format]
				mem64[r0 + bt.ResSlot.aux1] = t0
				t0 = mem64[desc + bt.TextureDesc.slab]
				if t0 == 0 then
					t0:32 = mem32[stack + frame.tmp_slab + bt.Slab.handle]
					t1:32 = mem32[stack + frame.tmp_slab + bt.Slab.aux]
					t1 <<= 32
					t0 |= t1
					mem64[r0 + bt.ResSlot.aux0] = t0
				end
			end

			t0:32 = mem32[st + SimState.tex_alive]
			t0:32 += 1
			mem32[st + SimState.tex_alive] = t0:32
			// Record SIM texture metadata (samples/layers/format/extent) indexed by handle id
			t0 = mem64[stack + frame.h]
			t0 <<= 32
			t0 >>= 27
			t1 = mem64[st + SimState.tex_ptr]
			t1 += t0
			t0:32 = mem32[desc + bt.TextureDesc.width]
			mem32[t1 + SimTex.width] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.height]
			mem32[t1 + SimTex.height] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.format]
			mem32[t1 + SimTex.format] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.samples]
			if t0:32 == 0 then
				t0 = 1
			end
			mem32[t1 + SimTex.samples] = t0:32
			t0:32 = mem32[desc + bt.TextureDesc.layers]
			if t0:32 == 0 then
				t0 = 1
			end
			mem32[t1 + SimTex.layers] = t0:32
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

free_texture:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, st @ abi.s1, tex @ abi.s2, owned @ abi.s3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			tex := a1
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end

			a0 := st
			a1 = mem64[tex + bt.Texture.handle]
			a2 = bt.ResKind.TEXTURE
			invoke core.table_get
			if r0 == 0 then
				t0:32 = mem32[st + SimState.uaf_count]
				t0:32 += 1
				mem32[st + SimState.uaf_count] = t0:32
				r0 = bt.Status.INVALID
				goto .done
			end
			owned = mem64[r0 + bt.ResSlot.aux0]

			a0 := st
			a1 = mem64[tex + bt.Texture.handle]
			a2 = bt.ResKind.TEXTURE
			invoke core.table_free
			if r0 ~= bt.Status.OK then
				goto .done
			end
			if owned ~= 0 then
				a0 := st
				a1 := owned
				a2 = bt.ResKind.SLAB
				invoke core.table_free
				if r0 == bt.Status.OK then
					t0:32 = mem32[st + SimState.slab_alive]
					if t0:32 >u 0 then
						t0:32 -= 1
						mem32[st + SimState.slab_alive] = t0:32
					end
				end
			end
			t0 = 0
			mem64[tex + bt.Texture.handle] = t0
			mem64[tex + bt.Texture.gpu_va] = t0
			mem64[tex + bt.Texture.cpu_va] = t0
			t0:32 = mem32[st + SimState.tex_alive]
			if t0:32 >u 0 then
				t0:32 -= 1
				mem32[st + SimState.tex_alive] = t0:32
			end
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

new_compute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1
			out := a2
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.CREATE
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.OOM
				end
				goto .done
			end

			a0 := st
			a1 = bt.ResKind.PIPELINE
			a2 := out
			invoke core.table_alloc
			if r0 ~= bt.Status.OK then
				goto .done
			end
			a0 := st
			a1 = mem64[out]
			a2 = bt.ResKind.PIPELINE
			invoke core.table_get
			if r0 ~= 0 then
				t0 = PIPE_COMPUTE
				mem64[r0 + bt.ResSlot.aux0] = t0
				t0 = mem64[desc + bt.ComputeDesc.prog + bt.Program.code_bytes]
				mem64[r0 + bt.ResSlot.size] = t0
			end
			t0:32 = mem32[st + SimState.pipe_alive]
			t0:32 += 1
			mem32[st + SimState.pipe_alive] = t0:32
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

new_gfx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, ex @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pipe: SimPipe, sig: u64, fmts: u64, probe: u32), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1
			out := a2
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.CREATE
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.OOM
				end
				goto .done
			end

			// Build the signature in a zeroed record: compact GfxDesc defaults first
			addr_stack @a0, frame.pipe
			a1 = SimPipe.SIZE
			invoke core._zero

			// Color count must be 0..4 (0 = depth-only pass)
			t0:32 = mem32[desc + bt.GfxDesc.color_count]
			if t0:32 >u 4 then
				r0 = bt.Status.INVALID
				goto .done
			end
			mem32[stack + frame.probe] = t0:32
			mem32[stack + frame.pipe + SimPipe.color_count] = t0:32
			addr_stack @a0, frame.pipe
			a1 = desc
			a1 += bt.GfxDesc.color_fmt
			a2 = 16
			invoke core._copy
			t0:32 = mem32[desc + bt.GfxDesc.depth_fmt]
			mem32[stack + frame.pipe + SimPipe.depth_fmt] = t0:32
			// compact packed depth/stencil carries its stencil component
			if t0:32 == bt.Format.D32F_S8 then
				mem32[stack + frame.pipe + SimPipe.stencil_fmt] = t0:32
			end
			t0 = 1
			mem32[stack + frame.pipe + SimPipe.samples] = t0:32

			ex = mem64[desc + bt.GfxDesc.state_ex]
			if ex == 0 then
				goto .commit
			end

			// Declared FS color outputs must fit SIM max_color_attachments (4)
			t0:32 = mem32[ex + bt.GfxStateEx.shader_color_outputs]
			if t0:32 >u 4 then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end

			// Optional explicit TargetSignature replaces the compact signature
			t0 = mem64[ex + bt.GfxStateEx.target_sig_ptr]
			if t0 == 0 then
				goto .sig_done
			end
			mem64[stack + frame.sig] = t0
			t1:32 = mem32[t0 + bt.TargetSignature.color_count]
			if t1:32 >u 4 then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			mem32[stack + frame.probe] = t1:32
			mem32[stack + frame.pipe + SimPipe.color_count] = t1:32
			t1 = 0
			mem32[stack + frame.pipe + SimPipe.stencil_fmt] = t1:32
			t0 = mem64[stack + frame.sig]
			t1:32 = mem32[t0 + bt.TargetSignature.depth_fmt]
			mem32[stack + frame.pipe + SimPipe.depth_fmt] = t1:32
			if t1:32 == bt.Format.D32F_S8 then
				mem32[stack + frame.pipe + SimPipe.stencil_fmt] = t1:32
			end
			t1:32 = mem32[t0 + bt.TargetSignature.stencil_fmt]
			if t1:32 ~= 0 then
				mem32[stack + frame.pipe + SimPipe.stencil_fmt] = t1:32
			end
			// Signature sample count: 0 or 1 = single-sample, 2 or 4 = MSAA
			t1:32 = mem32[t0 + bt.TargetSignature.samples]
			if t1:32 == 0 then
				t1 = 1
			end
			if t1:32 ~= 1 then
				if t1:32 ~= 2 then
					if t1:32 ~= 4 then
						r0 = bt.Status.INVALID
						goto .done
					end
				end
			end
			mem32[stack + frame.pipe + SimPipe.samples] = t1:32
			t1:32 = mem32[t0 + bt.TargetSignature.view_mask]
			mem32[stack + frame.pipe + SimPipe.view_mask] = t1:32
			// Explicit per-target formats come from *const u32 color_fmts_ptr
			a0 = mem64[t0 + bt.TargetSignature.color_fmts_ptr]
			mem64[stack + frame.fmts] = a0
			t1:32 = mem32[stack + frame.probe]
			if t1:32 ~= 0 then
				if a0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
			end
			a3 = 0
			.fmt_lp:
			if a3:32 >=u 4 then
				goto .sig_done
			end
			t0 = 0
			t1:32 = mem32[stack + frame.probe]
			if a3:32 <u t1:32 then
				a0 = mem64[stack + frame.fmts]
				t1 = a3
				t1 <<= 2
				a0 += t1
				t0:32 = mem32[a0]
			end
			addr_stack @a1, frame.pipe
			t1 = a3
			t1 <<= 2
			a1 += t1
			mem32[a1] = t0:32
			a3:32 += 1
			goto .fmt_lp
			.sig_done:
			// Vertex input layout (optional): counted streams & attributes
			t0 = mem64[ex + bt.GfxStateEx.vertex_layout_ptr]
			if t0 == 0 then
				goto .vl_done
			end
			t1:32 = mem32[t0 + bt.VertexLayout.stream_count]
			if t1:32 >u 8 then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			mem32[stack + frame.pipe + SimPipe.stream_count] = t1:32
			t1:32 = mem32[t0 + bt.VertexLayout.attrib_count]
			if t1:32 >u 16 then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			.vl_done:
			// SIM does not advertise GCAP_LOGIC_OP
			t0 = mem64[ex + bt.GfxStateEx.blend_ptr]
			if t0 ~= 0 then
				t1:32 = mem32[t0 + bt.BlendState.logic_op_enable]
				if t1:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
			end
			// SIM does not advertise GCAP_CONSERVATIVE_RASTER
			t0 = mem64[ex + bt.GfxStateEx.raster_ptr]
			if t0 ~= 0 then
				t1:32 = mem32[t0 + bt.RasterState.conservative]
				if t1:32 ~= 0 then
					r0 = bt.Status.UNSUPPORTED
					goto .done
				end
			end
			// Native multisample state (optional)
			t0 = mem64[ex + bt.GfxStateEx.msaa_ptr]
			if t0 == 0 then
				goto .commit
			end
			t1:32 = mem32[t0 + bt.MultisampleState.samples]
			if t1:32 == 0 then
				t1 = 1
			end
			if t1:32 ~= 1 then
				if t1:32 ~= 2 then
					if t1:32 ~= 4 then
						r0 = bt.Status.INVALID
						goto .done
					end
				end
			end
			t0:32 = mem32[stack + frame.pipe + SimPipe.samples]
			if t0:32 <=u 1 then
				mem32[stack + frame.pipe + SimPipe.samples] = t1:32
			elseif t1:32 >u 1 then
				// Two multisampled declarations must agree
				if t0:32 ~= t1:32 then
					r0 = bt.Status.INVALID
					goto .done
				end
			end

			.commit:
			a0 := st
			a1 = bt.ResKind.PIPELINE
			a2 := out
			invoke core.table_alloc
			if r0 ~= bt.Status.OK then
				goto .done
			end
			a0 := st
			a1 = mem64[out]
			a2 = bt.ResKind.PIPELINE
			invoke core.table_get
			if r0 ~= 0 then
				t0 = PIPE_GFX
				mem64[r0 + bt.ResSlot.aux0] = t0
				t0:32 = mem32[stack + frame.pipe + SimPipe.color_count]
				mem64[r0 + bt.ResSlot.aux1] = t0
			end
			// Store the pipeline signature record indexed by pipeline handle id
			t0 = mem64[out]
			t0 <<= 32
			t0 >>= 26
			a0 = mem64[st + SimState.pipe_ptr]
			a0 += t0
			addr_stack @a1, frame.pipe
			a2 = SimPipe.SIZE
			invoke core._copy
			t0:32 = mem32[st + SimState.pipe_alive]
			t0:32 += 1
			mem32[st + SimState.pipe_alive] = t0:32
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

free_pipeline:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, st @ abi.s1
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			a0 := st
			a2 = bt.ResKind.PIPELINE
			invoke core.table_free
			if r0 ~= bt.Status.OK then
				t0:32 = mem32[st + SimState.uaf_count]
				t0:32 += 1
				mem32[st + SimState.uaf_count] = t0:32
				goto .done
			end
			t0:32 = mem32[st + SimState.pipe_alive]
			if t0:32 >u 0 then
				t0:32 -= 1
				mem32[st + SimState.pipe_alive] = t0:32
			end
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.alive]
			mem32[dev + bt.Device.res_alive] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

begin:
	do
		let dev @ abi.arg0, cmd @ abi.arg1, ib @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		if cmd == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		if ib == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0:32 = mem32[dev + bt.Device.lost]
		if t0:32 ~= 0 then
			r0 = bt.Status.LOST
			ret
		end
		t0 = mem64[ib + bt.Buffer.size]
		if t0 <u 16 then
			r0 = bt.Status.INVALID
			ret
		end
		mem64[cmd + bt.Cmd.dev] = dev
		t1 = mem64[dev + bt.Device.ops]
		mem64[cmd + bt.Cmd.ops] = t1
		t1 = mem64[ib + bt.Buffer.gpu_va]
		mem64[cmd + bt.Cmd.ib_gpu_va] = t1
		t1 = mem64[ib + bt.Buffer.cpu_va]
		mem64[cmd + bt.Cmd.ib_cpu_va] = t1
		mem64[cmd + bt.Cmd.ib_cap] = t0
		t0 = 0
		mem64[cmd + bt.Cmd.cursor] = t0
		mem64[cmd + bt.Cmd.cur_pipe] = t0
		mem32[cmd + bt.Cmd.flags] = t0:32
		mem32[cmd + bt.Cmd.err] = t0:32
		mem64[cmd + bt.Cmd.aux0] = t0
		mem64[cmd + bt.Cmd.aux1] = t0
		t0 = bt.CmdState.RECORDING
		mem32[cmd + bt.Cmd.state] = t0:32
		r0 = bt.Status.OK
		ret
	end

finish:
	do
		let cmd @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if cmd == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0:32 = mem32[cmd + bt.Cmd.state]
		if t0:32 ~= bt.CmdState.RECORDING then
			r0 = bt.Status.INVALID
			ret
		end
		t1:32 = mem32[cmd + bt.Cmd.err]
		if t1:32 ~= 0 then
			r0 = smem32[cmd + bt.Cmd.err]
			ret
		end
		t0 = bt.CmdState.FINISHED
		mem32[cmd + bt.Cmd.state] = t0:32
		r0 = bt.Status.OK
		ret
	end

bind:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, h @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			h := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 == bt.CmdState.IDLE then
				r0 = bt.Status.INVALID
				goto .done
			end
			if t0:32 == bt.CmdState.FINISHED then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]
			a0 := st
			a1 := h
			a2 = bt.ResKind.PIPELINE
			invoke core.table_get
			if r0 == 0 then
				t0:32 = mem32[st + SimState.uaf_count]
				t0:32 += 1
				mem32[st + SimState.uaf_count] = t0:32
				r0 = bt.Status.INVALID
				goto .done
			end
			// 1-compare redundant bind elision
			t0 = mem64[cmd + bt.Cmd.cur_pipe]
			if t0 == h then
				r0 = bt.Status.OK
				goto .done
			end
			mem64[cmd + bt.Cmd.cur_pipe] = h
			a0 := cmd
			a1 = 1
			a2 = 8
			invoke _emit_pkt
			.done:
		end
		ret
	end

constants:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, st @ abi.s1
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a3:32 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a3:32 >u 256 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 == bt.CmdState.IDLE then
				r0 = bt.Status.INVALID
				goto .done
			end
			if t0:32 == bt.CmdState.FINISHED then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]
			a0 = mem64[st + SimState.cmd_hash]
			a1:32 = a3:32
			invoke _hash_mix
			mem64[st + SimState.cmd_hash] = r0
			a0 := cmd
			a1 = 2
			a2:32 = a3:32
			invoke _emit_pkt
			.done:
		end
		ret
	end

begin_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, pass @ abi.s1, st @ abi.s2, idx @ abi.s3, cnt @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sig: SimPassSig, ex: u64, att: u64, cur: u64, rec: u64, samples: u32), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			pass := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.RECORDING then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end

			// Hazard check: compute wrote without Barrier.TO_GFX before GFX pass
			t0:32 = mem32[st + SimState.dirty_mask]
			t0:32 &= DIRTY_COMPUTE
			if t0:32 ~= 0 then
				t1:32 = mem32[st + SimState.hazard_count]
				t1:32 += 1
				mem32[st + SimState.hazard_count] = t1:32
				t1:32 = mem32[st + SimState.faults + SimFaults.strict_hazards]
				if t1:32 ~= 0 then
					r0 = bt.Status.HAZARD
					goto .done
				end
			end

			// Reset the dynamic-state snapshot to its documented beginning-of-pass values
			t0 = st
			t0 += SimState.dyn
			t1 = 0
			mem32[t0 + bt.DynamicState.stencil_ref_front] = t1:32
			mem32[t0 + bt.DynamicState.stencil_ref_back] = t1:32
			mem64[t0 + bt.DynamicState.blend_const] = t1
			mem64[t0 + bt.DynamicState.blend_const + 8] = t1
			mem32[t0 + bt.DynamicState.depth_bounds_min] = t1:32
			mem32[t0 + bt.DynamicState.depth_bias_const] = t1:32
			mem32[t0 + bt.DynamicState.depth_bias_slope] = t1:32
			mem32[t0 + bt.DynamicState.depth_bias_clamp] = t1:32
			movi @t1, 0x3f800000
			mem32[t0 + bt.DynamicState.depth_bounds_max] = t1:32
			mem32[t0 + bt.DynamicState.line_width] = t1:32

			// Build the active pass target signature from scratch
			addr_stack @a0, frame.sig
			a1 = SimPassSig.SIZE
			invoke core._zero
			t0 = 0
			mem32[stack + frame.samples] = t0:32
			mem64[stack + frame.ex] = t0
			t0 = mem64[pass + bt.Pass.pass_ex]
			if t0 ~= 0 then
				mem64[stack + frame.ex] = t0
				goto .ext_pass
			end

			// ---- Compact Pass: Attach[4] + optional depth texture ----
			t0:32 = mem32[pass + bt.Pass.flags]
			t0:32 &= bt.PASS_FLG_LOCAL_READ
			if t0:32 ~= 0 then
				goto .unsupported
			end
			cnt:32 = mem32[pass + bt.Pass.color_count]
			if cnt:32 >u 4 then
				goto .bad
			end
			mem32[stack + frame.sig + SimPassSig.color_count] = cnt:32
			idx = 0
			.c_lp:
			if idx:32 >=u cnt:32 then
				goto .c_depth
			end
			t0 = idx
			t0 <<= 5
			t0 += pass
			a0 := st
			a1 = mem64[t0 + bt.Attach.tex]
			invoke _sim_tex
			if r0 == 0 then
				t1:32 = mem32[st + SimState.uaf_count]
				t1:32 += 1
				mem32[st + SimState.uaf_count] = t1:32
				goto .bad
			end
			// color_fmt[idx] = attachment format
			a1 = idx
			a1 <<= 2
			addr_stack @a2, frame.sig
			a2 += a1
			t1:32 = mem32[r0 + SimTex.format]
			mem32[a2 + SimPassSig.color_fmt] = t1:32
			// Every attachment of one pass must share a sample count
			t1:32 = mem32[stack + frame.samples]
			a1:32 = mem32[r0 + SimTex.samples]
			if t1:32 == 0 then
				mem32[stack + frame.samples] = a1:32
			elseif t1:32 ~= a1:32 then
				goto .bad
			end
			idx:32 += 1
			goto .c_lp

			.c_depth:
			t0 = mem64[pass + bt.Pass.depth_tex]
			if t0 == 0 then
				goto .commit
			end
			a0 := st
			a1 := t0
			invoke _sim_tex
			if r0 == 0 then
				t1:32 = mem32[st + SimState.uaf_count]
				t1:32 += 1
				mem32[st + SimState.uaf_count] = t1:32
				goto .bad
			end
			t1:32 = mem32[r0 + SimTex.format]
			mem32[stack + frame.sig + SimPassSig.depth_fmt] = t1:32
			if t1:32 == bt.Format.D32F_S8 then
				mem32[stack + frame.sig + SimPassSig.stencil_fmt] = t1:32
			end
			t1:32 = mem32[stack + frame.samples]
			a1:32 = mem32[r0 + SimTex.samples]
			if t1:32 == 0 then
				mem32[stack + frame.samples] = a1:32
			elseif t1:32 ~= a1:32 then
				goto .bad
			end
			goto .commit

			// ---- Extended PassEx: ColorAttachEx[color_count] + DepthStencilAttachEx ----
			.ext_pass:
			t0 = mem64[stack + frame.ex]
			t1:32 = mem32[t0 + bt.PassEx.flags]
			t1:32 &= bt.PASS_FLG_LOCAL_READ
			if t1:32 ~= 0 then
				goto .unsupported
			end
			t1:32 = mem32[t0 + bt.PassEx.viewport_count]
			if t1:32 >u 16 then
				goto .bad
			end
			t1:32 = mem32[t0 + bt.PassEx.scissor_count]
			if t1:32 >u 16 then
				goto .bad
			end
			t1:32 = mem32[t0 + bt.PassEx.view_mask]
			mem32[stack + frame.sig + SimPassSig.view_mask] = t1:32
			cnt:32 = mem32[t0 + bt.PassEx.color_count]
			if cnt:32 >u 4 then
				goto .bad
			end
			mem32[stack + frame.sig + SimPassSig.color_count] = cnt:32
			t0 = mem64[t0 + bt.PassEx.colors_ptr]
			if cnt:32 ~= 0 then
				if t0 == 0 then
					goto .bad
				end
			end
			mem64[stack + frame.att] = t0
			idx = 0
			.e_lp:
			if idx:32 >=u cnt:32 then
				goto .e_depth
			end
			t0 = idx
			t0 <<= 6
			t1 = mem64[stack + frame.att]
			t0 += t1
			mem64[stack + frame.cur] = t0
			a0 := st
			a1 = mem64[t0 + bt.ColorAttachEx.tex]
			invoke _sim_tex
			if r0 == 0 then
				t1:32 = mem32[st + SimState.uaf_count]
				t1:32 += 1
				mem32[st + SimState.uaf_count] = t1:32
				goto .bad
			end
			mem64[stack + frame.rec] = r0
			// SIM does not advertise GCAP_LOCAL_ATTACH_READ
			t0 = mem64[stack + frame.cur]
			t1:32 = mem32[t0 + bt.ColorAttachEx.flags]
			t1:32 &= bt.PASS_FLG_LOCAL_READ
			if t1:32 ~= 0 then
				goto .unsupported
			end
			// color_fmt[idx] = attachment format
			a1 = idx
			a1 <<= 2
			addr_stack @a2, frame.sig
			a2 += a1
			t1:32 = mem32[r0 + SimTex.format]
			mem32[a2 + SimPassSig.color_fmt] = t1:32
			// Every attachment of one pass must share a sample count
			t1:32 = mem32[stack + frame.samples]
			a1:32 = mem32[r0 + SimTex.samples]
			if t1:32 == 0 then
				mem32[stack + frame.samples] = a1:32
			elseif t1:32 ~= a1:32 then
				goto .bad
			end
			// Optional MSAA resolve destination for this color attachment
			t0 = mem64[stack + frame.cur]
			t1:32 = mem32[t0 + bt.ColorAttachEx.resolve_mode]
			if t1:32 == 0 then
				goto .e_next
			end
			a0 := st
			a1 = mem64[stack + frame.rec]
			a2 = mem64[t0 + bt.ColorAttachEx.resolve_tex]
			a3:32 = t1:32
			invoke _check_resolve
			if r0 ~= bt.Status.OK then
				goto .bad
			end
			.e_next:
			idx:32 += 1
			goto .e_lp

			.e_depth:
			t0 = mem64[stack + frame.ex]
			t0 = mem64[t0 + bt.PassEx.depth_stencil_ptr]
			if t0 == 0 then
				goto .commit
			end
			mem64[stack + frame.cur] = t0
			a1 = mem64[t0 + bt.DepthStencilAttachEx.tex]
			if a1 == 0 then
				goto .commit
			end
			a0 := st
			invoke _sim_tex
			if r0 == 0 then
				t1:32 = mem32[st + SimState.uaf_count]
				t1:32 += 1
				mem32[st + SimState.uaf_count] = t1:32
				goto .bad
			end
			mem64[stack + frame.rec] = r0
			t0 = mem64[stack + frame.cur]
			t1:32 = mem32[t0 + bt.DepthStencilAttachEx.flags]
			t1:32 &= bt.PASS_FLG_LOCAL_READ
			if t1:32 ~= 0 then
				goto .unsupported
			end
			t1:32 = mem32[r0 + SimTex.format]
			mem32[stack + frame.sig + SimPassSig.depth_fmt] = t1:32
			if t1:32 == bt.Format.D32F_S8 then
				mem32[stack + frame.sig + SimPassSig.stencil_fmt] = t1:32
			end
			t1:32 = mem32[stack + frame.samples]
			a1:32 = mem32[r0 + SimTex.samples]
			if t1:32 == 0 then
				mem32[stack + frame.samples] = a1:32
			elseif t1:32 ~= a1:32 then
				goto .bad
			end
			// Depth resolve destination
			t0 = mem64[stack + frame.cur]
			t1:32 = mem32[t0 + bt.DepthStencilAttachEx.depth_resolve_mode]
			if t1:32 == 0 then
				goto .ds_stencil
			end
			a0 := st
			a1 = mem64[stack + frame.rec]
			a2 = mem64[t0 + bt.DepthStencilAttachEx.resolve_tex]
			a3:32 = t1:32
			invoke _check_resolve
			if r0 ~= bt.Status.OK then
				goto .bad
			end
			// Stencil resolve destination
			.ds_stencil:
			t0 = mem64[stack + frame.cur]
			t1:32 = mem32[t0 + bt.DepthStencilAttachEx.stencil_resolve_mode]
			if t1:32 == 0 then
				goto .commit
			end
			a0 := st
			a1 = mem64[stack + frame.rec]
			a2 = mem64[t0 + bt.DepthStencilAttachEx.resolve_tex]
			a3:32 = t1:32
			invoke _check_resolve
			if r0 ~= bt.Status.OK then
				goto .bad
			end

			.commit:
			// A pass needs at least one live attachment and a uniform sample count
			t0:32 = mem32[stack + frame.samples]
			if t0:32 == 0 then
				goto .bad
			end
			mem32[stack + frame.sig + SimPassSig.samples] = t0:32
			// Publish the active pass target signature
			a0 = st
			a0 += SimState.pass_sig
			addr_stack @a1, frame.sig
			a2 = SimPassSig.SIZE
			invoke core._copy
			a0 := cmd
			a1 = 3
			a2 = 32
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end
			t0 = 1
			mem32[st + SimState.in_pass] = t0:32
			t0 = bt.CmdState.IN_PASS
			mem32[cmd + bt.Cmd.state] = t0:32
			t0:32 = mem32[cmd + bt.Cmd.flags]
			t0:32 |= bt.CMD_FLAG_HAS_GFX
			mem32[cmd + bt.Cmd.flags] = t0:32
			a0 = mem64[st + SimState.cmd_hash]
			a1 := cnt
			invoke _hash_mix
			mem64[st + SimState.cmd_hash] = r0
			r0 = bt.Status.OK
			goto .done
			.bad:
			r0 = bt.Status.INVALID
			goto .done
			.unsupported:
			r0 = bt.Status.UNSUPPORTED
			.done:
		end
		ret
	end

set_dynamic_state:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, src @ abi.s1, st @ abi.s2, dev @ abi.s3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			src := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 == bt.CmdState.IDLE then
				r0 = bt.Status.INVALID
				goto .done
			end
			if t0:32 == bt.CmdState.FINISHED then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := t0
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			// Snapshot the caller's dynamic state into the device model
			t0 = st
			t0 += SimState.dyn
			a0 := t0
			a1 := src
			a2 = bt.DynamicState.SIZE
			invoke core._copy
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

resolve_msaa:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2, src @ abi.s3, dst @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				goto .bad
			end
			if a1 == 0 then
				goto .bad
			end
			cmd := a0
			desc := a1
			// A resolve is a standalone transfer, never nested inside a render pass
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.RECORDING then
				goto .bad
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			if t0 == 0 then
				goto .bad
			end
			st = mem64[t0 + bt.Device.state]
			if st == 0 then
				goto .bad
			end
			t1:32 = mem32[t0 + bt.Device.lost]
			if t1:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t1:32 = mem32[st + SimState.in_pass]
			if t1:32 ~= 0 then
				goto .bad
			end
			// Source and destination must be distinct live textures
			t0 = mem64[desc + bt.ResolveDesc.src_tex]
			t1 = mem64[desc + bt.ResolveDesc.dst_tex]
			if t0 == 0 then
				goto .bad
			end
			if t1 == 0 then
				goto .bad
			end
			if t0 == t1 then
				goto .bad
			end
			a0 := st
			a1 := t0
			invoke _sim_tex
			if r0 == 0 then
				goto .bad
			end
			src := r0
			a0 := st
			a1 = mem64[desc + bt.ResolveDesc.dst_tex]
			invoke _sim_tex
			if r0 == 0 then
				goto .bad
			end
			dst := r0
			// src: multisampled, dst: single-sample, identical format
			t0:32 = mem32[src + SimTex.samples]
			if t0:32 <=u 1 then
				goto .bad
			end
			t0:32 = mem32[dst + SimTex.samples]
			if t0:32 ~= 1 then
				goto .bad
			end
			t0:32 = mem32[src + SimTex.format]
			t1:32 = mem32[dst + SimTex.format]
			if t0:32 ~= t1:32 then
				goto .bad
			end
			// Resolve rect must be non-empty and fit both textures
			t0:32 = mem32[desc + bt.ResolveDesc.width]
			if t0:32 == 0 then
				goto .bad
			end
			t1:32 = mem32[src + SimTex.width]
			if t0:32 >u t1:32 then
				goto .bad
			end
			t1:32 = mem32[dst + SimTex.width]
			if t0:32 >u t1:32 then
				goto .bad
			end
			t0:32 = mem32[desc + bt.ResolveDesc.height]
			if t0:32 == 0 then
				goto .bad
			end
			t1:32 = mem32[src + SimTex.height]
			if t0:32 >u t1:32 then
				goto .bad
			end
			t1:32 = mem32[dst + SimTex.height]
			if t0:32 >u t1:32 then
				goto .bad
			end
			// ResolveMode: AVERAGE..SAMPLE0, never AVERAGE on integer/depth formats
			t0:32 = mem32[desc + bt.ResolveDesc.mode]
			if t0:32 <u 1 then
				goto .bad
			end
			if t0:32 >u 4 then
				goto .bad
			end
			if t0:32 == bt.ResolveMode.AVERAGE then
				t1:32 = mem32[src + SimTex.format]
				if t1:32 == bt.Format.R32U then
					goto .bad
				end
				if t1:32 == bt.Format.D32F then
					goto .bad
				end
				if t1:32 == bt.Format.D32F_S8 then
					goto .bad
				end
			end
			r0 = bt.Status.OK
			goto .done
			.bad:
			r0 = bt.Status.INVALID
			.done:
		end
		ret
	end

viewport:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.IN_PASS then
				r0 = bt.Status.INVALID
				goto .done
			end
			a0 := cmd
			a1 = 4
			a2 = 16
			invoke _emit_pkt
			.done:
		end
		ret
	end

scissor:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.IN_PASS then
				r0 = bt.Status.INVALID
				goto .done
			end
			a0 := cmd
			a1 = 5
			a2 = 16
			invoke _emit_pkt
			.done:
		end
		ret
	end

draw:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			desc := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.IN_PASS then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]

			t1 = mem64[desc + bt.Draw.bindings]
			if t1 ~= 0 then
				a0 := t0
				a1 := t1
				a2 = 0
				a3 = 0
				invoke core.validate_table_for_use
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end

			// Optional inline pipeline bind (with redundant-bind elision)
			t0 = mem64[desc + bt.Draw.pipeline]
			if t0 ~= 0 then
				a0 := cmd
				a1 := t0
				invoke bind
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end

			// Verify bound pipeline exists and is GFX
			t0 = mem64[cmd + bt.Cmd.cur_pipe]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			a0 := st
			a1 := t0
			a2 = bt.ResKind.PIPELINE
			invoke core.table_get
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[r0 + bt.ResSlot.aux0]
			if t0 ~= PIPE_GFX then
				r0 = bt.Status.INVALID
				goto .done
			end

			// Pipeline state must match the active pass target signature
			t0 = mem64[cmd + bt.Cmd.cur_pipe]
			t0 <<= 32
			t0 >>= 26
			a0 = mem64[st + SimState.pipe_ptr]
			a0 += t0
			a1 = st
			a1 += SimState.pass_sig
			invoke _sig_match
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Counted vertex streams must be fully bound
			a0 = mem64[desc + bt.Draw.streams_ptr]
			a1:32 = mem32[desc + bt.Draw.stream_count]
			invoke _check_streams
			if r0 ~= bt.Status.OK then
				goto .done
			end
			// Zero-work draws are valid no-ops once state has been validated
			t0:32 = mem32[desc + bt.Draw.count]
			if t0:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end
			t0:32 = mem32[desc + bt.Draw.instances]
			if t0:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end

			a0 := cmd
			a1 = 6
			a2 = 24
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end

			// Mark GFX & host dirty domains and fold canonical draw signature
			t0:32 = mem32[st + SimState.dirty_mask]
			movi @t1, DIRTY_GFX | DIRTY_HOST
			t0:32 |= t1:32
			mem32[st + SimState.dirty_mask] = t0:32
			t1 = mem64[st + SimState.draw_count]
			t1 += 1
			mem64[st + SimState.draw_count] = t1
			a0 = mem64[st + SimState.cmd_hash]
			a1:32 = mem32[desc + bt.Draw.count]
			invoke _hash_mix
			mem64[st + SimState.cmd_hash] = r0
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

draw_indirect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			desc := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.IN_PASS then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[desc + bt.IndirectDraw.args_va]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]

			t1 = mem64[desc + bt.IndirectDraw.bindings]
			if t1 ~= 0 then
				a0 := t0
				a1 := t1
				a2 = 0
				a3 = 0
				invoke core.validate_table_for_use
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end

			// Hazard check: compute wrote indirect args without Barrier.TO_INDIRECT!
			t0:32 = mem32[st + SimState.dirty_mask]
			t0:32 &= DIRTY_INDIRECT
			if t0:32 ~= 0 then
				t1:32 = mem32[st + SimState.hazard_count]
				t1:32 += 1
				mem32[st + SimState.hazard_count] = t1:32
				t1:32 = mem32[st + SimState.faults + SimFaults.strict_hazards]
				if t1:32 ~= 0 then
					r0 = bt.Status.HAZARD
					goto .done
				end
			end

			t0 = mem64[desc + bt.IndirectDraw.pipeline]
			if t0 ~= 0 then
				a0 := cmd
				a1 := t0
				invoke bind
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end
			t0 = mem64[cmd + bt.Cmd.cur_pipe]
			a0 := st
			a1 := t0
			a2 = bt.ResKind.PIPELINE
			invoke core.table_get
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[r0 + bt.ResSlot.aux0]
			if t0 ~= PIPE_GFX then
				r0 = bt.Status.INVALID
				goto .done
			end

			// Pipeline state must match the active pass target signature
			t0 = mem64[cmd + bt.Cmd.cur_pipe]
			t0 <<= 32
			t0 >>= 26
			a0 = mem64[st + SimState.pipe_ptr]
			a0 += t0
			a1 = st
			a1 += SimState.pass_sig
			invoke _sig_match
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Counted vertex streams must be fully bound
			a0 = mem64[desc + bt.IndirectDraw.streams_ptr]
			a1:32 = mem32[desc + bt.IndirectDraw.stream_count]
			invoke _check_streams
			if r0 ~= bt.Status.OK then
				goto .done
			end
			// Zero-work indirect draws are valid no-ops once state has been validated
			t0:32 = mem32[desc + bt.IndirectDraw.max_draws]
			if t0:32 == 0 then
				r0 = bt.Status.OK
				goto .done
			end

			a0 := cmd
			a1 = 7
			a2 = 24
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end
			t0:32 = mem32[st + SimState.dirty_mask]
			movi @t1, DIRTY_GFX | DIRTY_HOST
			t0:32 |= t1:32
			mem32[st + SimState.dirty_mask] = t0:32
			t1 = mem64[st + SimState.draw_count]
			t1 += 1
			mem64[st + SimState.draw_count] = t1
			a0 = mem64[st + SimState.cmd_hash]
			a1:32 = mem32[desc + bt.IndirectDraw.max_draws]
			invoke _hash_mix
			mem64[st + SimState.cmd_hash] = r0
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

end_pass:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.IN_PASS then
				r0 = bt.Status.INVALID
				goto .done
			end
			a0 := cmd
			a1 = 8
			a2 = 8
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end
			t0 = bt.CmdState.RECORDING
			mem32[cmd + bt.Cmd.state] = t0:32
			// The device is no longer inside an active pass
			t0 = mem64[cmd + bt.Cmd.dev]
			if t0 ~= 0 then
				t0 = mem64[t0 + bt.Device.state]
				if t0 ~= 0 then
					t1 = 0
					mem32[t0 + SimState.in_pass] = t1:32
				end
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

dispatch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			desc := a1
			t0:32 = mem32[desc + bt.Dispatch.flags]
			t0:32 &= bt.DISPATCH_BIND_ONLY
			if t0:32 ~= 0 then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			// Dispatch is illegal inside an active graphics render pass
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.RECORDING then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[desc + bt.Dispatch.gx]
			if t0:32 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]

			t1 = mem64[desc + bt.Dispatch.bindings]
			if t1 ~= 0 then
				a0 := t0
				a1 := t1
				a2 = 0
				a3 = 0
				invoke core.validate_table_for_use
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end

			// Hazard check: GFX rendered without Barrier.TO_COMPUTE before compute reads!
			t0:32 = mem32[st + SimState.dirty_mask]
			t0:32 &= DIRTY_GFX
			if t0:32 ~= 0 then
				t1:32 = mem32[st + SimState.hazard_count]
				t1:32 += 1
				mem32[st + SimState.hazard_count] = t1:32
				t1:32 = mem32[st + SimState.faults + SimFaults.strict_hazards]
				if t1:32 ~= 0 then
					r0 = bt.Status.HAZARD
					goto .done
				end
			end

			t0 = mem64[desc + bt.Dispatch.pipeline]
			if t0 ~= 0 then
				a0 := cmd
				a1 := t0
				invoke bind
				if r0 ~= bt.Status.OK then
					goto .done
				end
			end
			t0 = mem64[cmd + bt.Cmd.cur_pipe]
			a0 := st
			a1 := t0
			a2 = bt.ResKind.PIPELINE
			invoke core.table_get
			if r0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[r0 + bt.ResSlot.aux0]
			if t0 ~= PIPE_COMPUTE then
				r0 = bt.Status.INVALID
				goto .done
			end

			a0 := cmd
			a1 = 9
			a2 = 32
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end
			t0:32 = mem32[st + SimState.dirty_mask]
			movi @t1, DIRTY_COMPUTE | DIRTY_INDIRECT | DIRTY_HOST
			t0:32 |= t1:32
			mem32[st + SimState.dirty_mask] = t0:32
			t1 = mem64[st + SimState.dispatch_count]
			t1 += 1
			mem64[st + SimState.dispatch_count] = t1
			a0 = mem64[st + SimState.cmd_hash]
			a1:32 = mem32[desc + bt.Dispatch.gx]
			invoke _hash_mix
			mem64[st + SimState.cmd_hash] = r0
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

dispatch_indirect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, st @ abi.s1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.RECORDING then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]
			t0:32 = mem32[st + SimState.dirty_mask]
			t0:32 &= DIRTY_INDIRECT
			if t0:32 ~= 0 then
				t1:32 = mem32[st + SimState.hazard_count]
				t1:32 += 1
				mem32[st + SimState.hazard_count] = t1:32
				t1:32 = mem32[st + SimState.faults + SimFaults.strict_hazards]
				if t1:32 ~= 0 then
					r0 = bt.Status.HAZARD
					goto .done
				end
			end
			a0 := cmd
			a1 = 10
			a2 = 16
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end
			t0:32 = mem32[st + SimState.dirty_mask]
			movi @t1, DIRTY_COMPUTE | DIRTY_INDIRECT | DIRTY_HOST
			t0:32 |= t1:32
			mem32[st + SimState.dirty_mask] = t0:32
			t1 = mem64[st + SimState.dispatch_count]
			t1 += 1
			mem64[st + SimState.dispatch_count] = t1
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

copy:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, desc @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			desc := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.RECORDING then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[desc + bt.Copy.bytes]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]

			t0:32 = mem32[desc + bt.Copy.kind]
			if t0:32 == bt.CopyKind.FILL_U32 then
				r0 = bt.Status.INVALID
				t0 = mem64[desc + bt.Copy.dst_va]
				movi @t1, VA_BASE
				if t0 <u t1 then
					goto .done
				end
				t0 -= t1
				t1 = mem64[st + SimState.vram_cap]
				if t0 >u t1 then
					goto .done
				end
				t1 -= t0
				a2 = mem64[desc + bt.Copy.bytes]
				if a2 >u t1 then
					goto .done
				end
				t0 |= a2
				t0 &= 3
				if t0 ~= 0 then
					goto .done
				end
			end

			a0 := cmd
			a1 = 11
			a2 = 24
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end

			// Execute real in-memory copy when VAs fall inside virtual VRAM
			t0:32 = mem32[desc + bt.Copy.kind]
			if t0:32 == bt.CopyKind.FILL_U32 then
				a0 = mem64[desc + bt.Copy.dst_va]
				movi @t0, VA_BASE
				a0 -= t0
				t0 = mem64[st + SimState.vram_cpu_base]
				a0 += t0
				t0:32 = mem32[desc + bt.Copy.src_va]
				t1 = mem64[desc + bt.Copy.bytes]
				while t1 ~= 0 do
					mem32[a0] = t0:32
					a0 += 4
					t1 -= 4
				end
			elseif t0:32 == bt.CopyKind.BUF_TO_BUF then
				t0 = mem64[desc + bt.Copy.src_va]
				t1 = mem64[desc + bt.Copy.dst_va]
				movi @a1, VA_BASE
				if t0 >=u a1 then
					if t1 >=u a1 then
						t0 -= a1
						t1 -= a1
						a2 = mem64[desc + bt.Copy.bytes]
						a1 = t0
						a1 += a2
						a0 = mem64[st + SimState.vram_cap]
						if a1 <=u a0 then
							a1 = t1
							a1 += a2
							if a1 <=u a0 then
								a1 = mem64[st + SimState.vram_cpu_base]
								a0 = a1
								a0 += t1
								a1 += t0
								invoke core._copy
							end
						end
					end
				end
			end

			t0 = mem64[st + SimState.copy_count]
			t0 += 1
			mem64[st + SimState.copy_count] = t0
			t0:32 = mem32[st + SimState.dirty_mask]
			t0:32 |= DIRTY_HOST
			mem32[st + SimState.dirty_mask] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

barrier:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, mask @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			mask := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 ~= bt.CmdState.RECORDING then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]

			a0 := cmd
			a1 = 12
			a2 = 8
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end

			// Clear exact hardware dirty domains satisfied by mask
			t0:32 = mem32[st + SimState.dirty_mask]
			t1:32 = mask:32
			t1:32 &= bt.Barrier.TO_GFX | bt.Barrier.COMPUTE
			if t1:32 ~= 0 then
				movi @r0, 0xFFFFFFFF ^ DIRTY_COMPUTE
				t0:32 &= r0:32
			end
			t1:32 = mask:32
			t1:32 &= bt.Barrier.TO_INDIRECT
			if t1:32 ~= 0 then
				movi @r0, 0xFFFFFFFF ^ DIRTY_INDIRECT
				t0:32 &= r0:32
			end
			t1:32 = mask:32
			t1:32 &= bt.Barrier.TO_COMPUTE | bt.Barrier.GFX
			if t1:32 ~= 0 then
				movi @r0, 0xFFFFFFFF ^ DIRTY_GFX
				t0:32 &= r0:32
			end
			t1:32 = mask:32
			t1:32 &= bt.Barrier.TO_HOST
			if t1:32 ~= 0 then
				movi @r0, 0xFFFFFFFF ^ DIRTY_HOST
				t0:32 &= r0:32
			end
			mem32[st + SimState.dirty_mask] = t0:32

			t1 = mem64[st + SimState.barrier_count]
			t1 += 1
			mem64[st + SimState.barrier_count] = t1
			a0 = mem64[st + SimState.cmd_hash]
			a1:32 = mask:32
			invoke _hash_mix
			mem64[st + SimState.cmd_hash] = r0
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

timestamp:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let cmd @ abi.s0, dst @ abi.s1, st @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			cmd := a0
			dst := a1
			t0:32 = mem32[cmd + bt.Cmd.state]
			if t0:32 == bt.CmdState.IDLE then
				r0 = bt.Status.INVALID
				goto .done
			end
			if t0:32 == bt.CmdState.FINISHED then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0 = mem64[cmd + bt.Cmd.dev]
			st = mem64[t0 + bt.Device.state]

			a0 := cmd
			a1 = 13
			a2 = 8
			invoke _emit_pkt
			if r0 ~= bt.Status.OK then
				goto .done
			end

			// Write saturating skewed virtual GPU timestamp if dst_va is in virtual VRAM
			movi @r0, VA_BASE
			if dst >=u r0 then
				t0 = dst
				t0 -= r0
				t1 = mem64[st + SimState.vram_cap]
				if t0 <u t1 then
					t1 -= t0
					if t1 >=u 8 then
						t1 = mem64[st + SimState.now_ns]
						r0 = mem64[st + SimState.faults + SimFaults.clock_skew_ns]
						if r0 >=s 0 then
							t1 += r0
						else
							r0 = -r0
							if t1 >u r0 then
								t1 -= r0
							else
								t1 = 0
							end
						end
						r0 = mem64[st + SimState.vram_cpu_base]
						r0 += t0
						mem64[r0] = t1
					end
				end
			end
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

submit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let dev @ abi.s0, q @ abi.s1, cmd @ abi.s2, out @ abi.s3
		let t0 @ abi.t0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(sub: bt.Submit, cmd_p: u64), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a3 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			q := a1
			cmd := a2
			out := a3
			mem64[stack + frame.cmd_p] = cmd
			addr_stack @t0, frame.cmd_p
			mem64[stack + frame.sub + bt.Submit.cmds] = t0
			t0 = 1
			mem32[stack + frame.sub + bt.Submit.cmd_count] = t0:32
			mem32[stack + frame.sub + bt.Submit.queue] = q:32
			t0 = 0
			mem64[stack + frame.sub + bt.Submit.wait_fences] = t0
			mem32[stack + frame.sub + bt.Submit.wait_count] = t0:32
			mem32[stack + frame.sub + bt.Submit.shared_bo] = t0:32
			mem32[stack + frame.sub + bt.Submit.flags] = t0:32
			mem32[stack + frame.sub + bt.Submit._pad0] = t0:32
			a0 := dev
			addr_stack @a1, frame.sub
			a2 := out
			invoke submit_batch
			.done:
		end
		ret
	end

submit_batch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, desc @ abi.s1, out @ abi.s2, st @ abi.s3, slot @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(seq: u64, wait_s: u64, wait_q: u32, idx: u32), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a2 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			desc := a1
			out := a2
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end

			// Check VAPOR Disable submit fault
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.SUBMIT
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.IO
				end
				goto .done
			end

			// Check VAPOR WillOWisp crash-at-submit countdown
			t0:32 = mem32[st + SimState.faults + SimFaults.crash_at_submit]
			if t0:32 >u 0 then
				t0:32 -= 1
				mem32[st + SimState.faults + SimFaults.crash_at_submit] = t0:32
				if t0:32 == 0 then
					t1 = 1
					mem32[dev + bt.Device.lost] = t1:32
					r0 = bt.Status.LOST
					goto .done
				end
			end

			// Validate queue & command array
			t0:32 = mem32[desc + bt.Submit.queue]
			if t0:32 >u bt.Queue.COMPUTE then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[desc + bt.Submit.cmd_count]
			if t0:32 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t1 = mem64[desc + bt.Submit.cmds]
			if t1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end

			// Verify every command buffer in batch is FINISHED with 0 sticky error
			t0 = 0
			mem32[stack + frame.idx] = t0:32
			.chk_cmd:
			t0:32 = mem32[stack + frame.idx]
			t1:32 = mem32[desc + bt.Submit.cmd_count]
			if t0:32 <u t1:32 then
				r0 = mem64[desc + bt.Submit.cmds]
				t0 <<= 3
				r0 += t0
				t1 = mem64[r0]
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[t1 + bt.Cmd.state]
				if t0:32 ~= bt.CmdState.FINISHED then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0:32 = mem32[t1 + bt.Cmd.err]
				if t0:32 ~= 0 then
					r0 = smem32[t1 + bt.Cmd.err]
					goto .done
				end
				// Ring-safety guard: reject GFX-only packets submitted to Queue.COMPUTE!
				t0:32 = mem32[desc + bt.Submit.queue]
				if t0:32 == bt.Queue.COMPUTE then
					t0:32 = mem32[t1 + bt.Cmd.flags]
					t0:32 &= bt.CMD_FLAG_HAS_GFX
					if t0:32 ~= 0 then
						r0 = bt.Status.INVALID
						goto .done
					end
				end
				t0:32 = mem32[stack + frame.idx]
				t0:32 += 1
				mem32[stack + frame.idx] = t0:32
				goto .chk_cmd
			end

			// Optional cross-queue wait fence (take first wait fence)
			t0 = 0
			mem64[stack + frame.wait_s] = t0
			mem32[stack + frame.wait_q] = t0:32
			t0:32 = mem32[desc + bt.Submit.wait_count]
			if t0:32 >u 0 then
				t1 = mem64[desc + bt.Submit.wait_fences]
				if t1 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				t0 = mem64[t1 + bt.Fence.value]
				mem64[stack + frame.wait_s] = t0
				t0:32 = mem32[t1 + bt.Fence.queue]
				mem32[stack + frame.wait_q] = t0:32
			end

			// Find a free entry in caller-sized virtual queue ring
			t0 = 0
			mem32[stack + frame.idx] = t0:32
			slot = 0
			.find_q:
			t0:32 = mem32[stack + frame.idx]
			t1:32 = mem32[st + SimState.queue_cap]
			if t0:32 <u t1:32 then
				r0 = t0
				r0 <<= 6
				t1 = mem64[st + SimState.queue_ptr]
				r0 += t1
				t1:32 = mem32[r0 + SimQueueEntry.active]
				if t1:32 == 0 then
					slot := r0
					goto .got_q
				end
				t0:32 += 1
				mem32[stack + frame.idx] = t0:32
				goto .find_q
			end
			r0 = bt.Status.BUSY
			goto .done

			.got_q:
			// Assign monotonic per-queue timeline fence sequence
			t0:32 = mem32[desc + bt.Submit.queue]
			if t0:32 == bt.Queue.GFX then
				t1 = mem64[st + SimState.gfx_submitted]
				t1 += 1
				mem64[st + SimState.gfx_submitted] = t1
			else
				t1 = mem64[st + SimState.cs_submitted]
				t1 += 1
				mem64[st + SimState.cs_submitted] = t1
			end
			mem64[stack + frame.seq] = t1
			mem64[slot + SimQueueEntry.seq] = t1
			mem32[slot + SimQueueEntry.queue] = t0:32

			// Compute deterministic completion time = now_ns + latency_ns + jitter
			t0 = mem64[st + SimState.now_ns]
			t1 = mem64[st + SimState.faults + SimFaults.latency_ns]
			t0 += t1
			mem64[slot + SimQueueEntry.complete_at_ns] = t0
			t1 = mem64[st + SimState.faults + SimFaults.jitter_ns]
			if t1 >u 0 then
				a0 = mem64[st + SimState.faults + SimFaults.rng_state]
				a1 = mem64[stack + frame.seq]
				invoke _hash_mix
				mem64[st + SimState.faults + SimFaults.rng_state] = r0
				t1 = mem64[st + SimState.faults + SimFaults.jitter_ns]
				t1 &= r0
				t0 = mem64[slot + SimQueueEntry.complete_at_ns]
				t0 += t1
				mem64[slot + SimQueueEntry.complete_at_ns] = t0
			end
			t0 = mem64[stack + frame.wait_s]
			mem64[slot + SimQueueEntry.wait_seq] = t0
			t0:32 = mem32[stack + frame.wait_q]
			mem32[slot + SimQueueEntry.wait_queue] = t0:32
			t0 = mem64[st + SimState.cmd_hash]
			mem64[slot + SimQueueEntry.cmd_hash] = t0
			t0 = 1
			mem32[slot + SimQueueEntry.active] = t0:32
			t0 = 0
			mem32[slot + SimQueueEntry.aborted] = t0:32

			t0:32 = mem32[st + SimState.queue_count]
			t0:32 += 1
			mem32[st + SimState.queue_count] = t0:32
			t0 = mem64[st + SimState.submit_count]
			t0 += 1
			mem64[st + SimState.submit_count] = t0

			// Populate caller's timeline Fence
			t0 = mem64[stack + frame.seq]
			mem64[out + bt.Fence.value] = t0
			t0 = 0
			mem64[out + bt.Fence.cpu_va] = t0
			mem32[out + bt.Fence.sync_obj] = t0:32
			t0:32 = mem32[desc + bt.Submit.queue]
			mem32[out + bt.Fence.queue] = t0:32
			t0 = bt.BackendKind.SIM
			mem32[out + bt.Fence.tag] = t0:32
			t0 = 0
			mem32[out + bt.Fence.status] = t0:32

			// Immediate completion if latency_ns == 0, jitter_ns == 0, queue unstalled, and no pending wait
			a0 := dev
			a1 = mem64[st + SimState.now_ns]
			invoke advance
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

poll:
	do
		let dev @ abi.arg0, fence @ abi.arg1
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		if fence == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0:32 = mem32[dev + bt.Device.lost]
		if t0:32 ~= 0 then
			r0 = bt.Status.LOST
			ret
		end
		t0 = mem64[dev + bt.Device.state]
		if t0 == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t1:32 = mem32[fence + bt.Fence.queue]
		if t1:32 == bt.Queue.GFX then
			t1 = mem64[t0 + SimState.gfx_completed]
		else
			t1 = mem64[t0 + SimState.cs_completed]
		end
		t0 = mem64[fence + bt.Fence.value]
		if t1 >=u t0 then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

wait:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let dev @ abi.s0, fence @ abi.s1, tout @ abi.s2, st @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			fence := a1
			tout := a2
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end
			t0:32 = mem32[st + SimState.faults + SimFaults.inject_mask]
			t0:32 &= FaultOp.WAIT
			if t0:32 ~= 0 then
				r0 = smem32[st + SimState.faults + SimFaults.inject_err]
				if r0 == 0 then
					r0 = bt.Status.TIMEOUT
				end
				goto .done
			end

			// Check already completed
			a0 := dev
			a1 := fence
			invoke poll
			if r0 == 1 then
				// If WillOWisp corrupt_unsynced is armed and host barrier was omitted, report HAZARD!
				t0:32 = mem32[st + SimState.faults + SimFaults.corrupt_unsynced]
				if t0:32 ~= 0 then
					t1:32 = mem32[st + SimState.dirty_mask]
					t1:32 &= DIRTY_HOST
					if t1:32 ~= 0 then
						t1:32 = mem32[st + SimState.hazard_count]
						t1:32 += 1
						mem32[st + SimState.hazard_count] = t1:32
						r0 = bt.Status.HAZARD
						goto .done
					end
				end
				r0 = bt.Status.OK
				goto .done
			end
			if r0 <s 0 then
				goto .done
			end

			// If timeout_ns == 0, non-blocking poll miss -> TIMEOUT
			if tout == 0 then
				r0 = bt.Status.TIMEOUT
				goto .done
			end

			// Advance virtual clock up to saturating now_ns + timeout_ns
			t0 = mem64[st + SimState.now_ns]
			t1 = t0
			t1 += tout
			if t1 <u t0 then
				movi @t1, 0xFFFFFFFFFFFFFFFF
			end
			a0 := dev
			a1 := t1
			invoke advance
			a0 := dev
			a1 := fence
			invoke poll
			if r0 == 1 then
				r0 = bt.Status.OK
			elseif r0 == 0 then
				r0 = bt.Status.TIMEOUT
			end
			.done:
		end
		ret
	end

// ============================================================================
// VAPOR Simulation Stepping, Fault Controls, Recovery & Zero-Pointer SnapHash
// ============================================================================

advance:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let dev @ abi.s0, st @ abi.s1, now @ abi.s2, idx @ abi.s3, progressed @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			now := a1
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Causal clock never rewinds
			t0 = mem64[st + SimState.now_ns]
			if now >u t0 then
				mem64[st + SimState.now_ns] = now
			else
				now := t0
			end
			t0:32 = mem32[dev + bt.Device.lost]
			if t0:32 ~= 0 then
				r0 = bt.Status.LOST
				goto .done
			end

			// Iterate to fixed point so chained GFX <-> Compute wait fences retire cleanly
			.pass:
			progressed = 0
			idx = 0
			.lp:
			t0:32 = mem32[st + SimState.queue_cap]
			if idx:32 >=u t0:32 then
				if progressed ~= 0 then
					goto .pass
				end
				r0 = bt.Status.OK
				goto .done
			end
			r0 = idx
			r0 <<= 6
			t1 = mem64[st + SimState.queue_ptr]
			r0 += t1
			t1:32 = mem32[r0 + SimQueueEntry.active]
			if t1:32 == 0 then
				goto .nx
			end
			// Check due time
			t1 = mem64[r0 + SimQueueEntry.complete_at_ns]
			if t1 >u now then
				goto .nx
			end
			// Check queue stall (ThunderWave)
			t0:32 = mem32[r0 + SimQueueEntry.queue]
			t1:32 = mem32[st + SimState.faults + SimFaults.stall_mask]
			if t0:32 == bt.Queue.GFX then
				t1:32 &= StallMask.GFX
			else
				t1:32 &= StallMask.COMPUTE
			end
			if t1:32 ~= 0 then
				goto .nx
			end
			// Check optional cross-queue wait fence dependency
			t1 = mem64[r0 + SimQueueEntry.wait_seq]
			if t1 >u 0 then
				// Whirlpool partition blocks cross-queue fence visibility
				t0:32 = mem32[st + SimState.faults + SimFaults.partition_queues]
				if t0:32 ~= 0 then
					goto .nx
				end
				t0:32 = mem32[r0 + SimQueueEntry.wait_queue]
				if t0:32 == bt.Queue.GFX then
					t0 = mem64[st + SimState.gfx_completed]
				else
					t0 = mem64[st + SimState.cs_completed]
				end
				if t0 <u t1 then
					goto .nx
				end
			end
			// Enforce in-order completion per queue (seq == completed + 1)
			t0:32 = mem32[r0 + SimQueueEntry.queue]
			if t0:32 == bt.Queue.GFX then
				t1 = mem64[st + SimState.gfx_completed]
				t1 += 1
				t0 = mem64[r0 + SimQueueEntry.seq]
				if t0 ~= t1 then
					goto .nx
				end
				mem64[st + SimState.gfx_completed] = t0
			else
				t1 = mem64[st + SimState.cs_completed]
				t1 += 1
				t0 = mem64[r0 + SimQueueEntry.seq]
				if t0 ~= t1 then
					goto .nx
				end
				mem64[st + SimState.cs_completed] = t0
			end
			// Retire entry
			t0 = 0
			mem32[r0 + SimQueueEntry.active] = t0:32
			t1:32 = mem32[st + SimState.queue_count]
			if t1:32 >u 0 then
				t1:32 -= 1
				mem32[st + SimState.queue_count] = t1:32
			end
			progressed = 1
			.nx:
			idx:32 += 1
			goto .lp
			.done:
		end
		ret
	end

trigger_lost:
	do
		let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
		if dev == 0 then
			r0 = bt.Status.INVALID
			ret
		end
		t0 = 1
		mem32[dev + bt.Device.lost] = t0:32
		r0 = bt.Status.OK
		ret
	end

recover:
	do
		let a0 @ abi.arg0, dev @ abi.s0, st @ abi.s1, idx @ abi.s2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			dev := a0
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			// Clear lost status and transient faults
			t0 = 0
			mem32[dev + bt.Device.lost] = t0:32
			mem32[st + SimState.faults + SimFaults.inject_mask] = t0:32
			mem32[st + SimState.faults + SimFaults.inject_err] = t0:32
			mem32[st + SimState.faults + SimFaults.stall_mask] = t0:32
			mem32[st + SimState.faults + SimFaults.partition_queues] = t0:32
			mem32[st + SimState.faults + SimFaults.crash_at_submit] = t0:32
			mem32[st + SimState.faults + SimFaults.toxic_pressure] = t0:32
			mem32[st + SimState.dirty_mask] = t0:32

			// Drain & abort any stale in-flight queue entries
			idx = 0
			.dr:
			t0:32 = mem32[st + SimState.queue_cap]
			if idx:32 <u t0:32 then
				r0 = idx
				r0 <<= 6
				t1 = mem64[st + SimState.queue_ptr]
				r0 += t1
				t1 = 0
				mem32[r0 + SimQueueEntry.active] = t1:32
				idx:32 += 1
				goto .dr
			end
			t0 = 0
			mem32[st + SimState.queue_count] = t0:32
			t0 = mem64[st + SimState.gfx_submitted]
			mem64[st + SimState.gfx_completed] = t0
			t0 = mem64[st + SimState.cs_submitted]
			mem64[st + SimState.cs_completed] = t0
			t0:32 = mem32[st + SimState.recover_count]
			t0:32 += 1
			mem32[st + SimState.recover_count] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

faults_ptr:
	do
		let dev @ abi.arg0, t0 @ abi.t0, r0 @ abi.ret0
		if dev == 0 then
			r0 = 0
			ret
		end
		t0 = mem64[dev + bt.Device.state]
		if t0 == 0 then
			r0 = 0
			ret
		end
		r0 = t0
		r0 += SimState.faults
		ret
	end

state_ptr:
	do
		let dev @ abi.arg0, r0 @ abi.ret0
		if dev == 0 then
			r0 = 0
			ret
		end
		r0 = mem64[dev + bt.Device.state]
		ret
	end

// snap_hash(dev) -> u64 canonical ZERO-POINTER state digest (bit-identical x86_64 & aarch64)
snap_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let dev @ abi.s0, st @ abi.s1, h @ abi.s2, idx @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			if a0 == 0 then
				r0 = 0
				goto .done
			end
			dev := a0
			st = mem64[dev + bt.Device.state]
			if st == 0 then
				r0 = 0
				goto .done
			end

			movi @h, 0xCBF29CE484222325
			a0 := h
			a1:32 = mem32[dev + bt.Device.lost]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.vram_used]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.gfx_submitted]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.gfx_completed]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.cs_submitted]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.cs_completed]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.cmd_hash]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.submit_count]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.draw_count]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.dispatch_count]
			invoke _hash_mix
			h := r0

			a0 := h
			a1 = mem64[st + SimState.barrier_count]
			invoke _hash_mix
			h := r0

			a0 := h
			a1:32 = mem32[st + SimState.hazard_count]
			invoke _hash_mix
			h := r0

			a0 := h
			a1:32 = mem32[st + SimState.uaf_count]
			invoke _hash_mix
			h := r0

			a0 := h
			a1:32 = mem32[st + SimState.recover_count]
			invoke _hash_mix
			h := r0

			// Fold canonical (kind, gen, size) of every live resource slot — NEVER cpu_va!
			idx = 0
			.rlp:
			t0:32 = mem32[st + SimState.res_tbl + bt.ResTable.bump]
			if idx:32 <u t0:32 then
				t1 = idx
				t1 <<= 6
				r0 = mem64[st + SimState.res_tbl + bt.ResTable.slots]
				r0 += t1
				t1:32 = mem32[r0 + bt.ResSlot.flags]
				t1:32 &= 1
				if t1:32 ~= 0 then
					a1:32 = mem32[r0 + bt.ResSlot.gen]
					a1 <<= 32
					t1:32 = mem32[r0 + bt.ResSlot.kind]
					a1 |= t1
					a0 := h
					invoke _hash_mix
					h := r0
					t1 = idx
					t1 <<= 6
					t0 = mem64[st + SimState.res_tbl + bt.ResTable.slots]
					t0 += t1
					a0 := h
					a1 = mem64[t0 + bt.ResSlot.size]
					invoke _hash_mix
					h := r0
				end
				idx:32 += 1
				goto .rlp
			end
			r0 := h
			.done:
		end
		ret
	end

check_invariants:
	do
		let dev @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		if dev == 0 then
			r0 = InvCode.OK
			ret
		end
		t0 = mem64[dev + bt.Device.state]
		if t0 == 0 then
			r0 = InvCode.OK
			ret
		end
		t1:32 = mem32[t0 + SimState.hazard_count]
		if t1:32 ~= 0 then
			r0 = InvCode.HAZARD
			ret
		end
		t1:32 = mem32[t0 + SimState.uaf_count]
		if t1:32 ~= 0 then
			r0 = InvCode.UAF
			ret
		end
		// Completed timeline must never exceed submitted timeline
		t1 = mem64[t0 + SimState.gfx_completed]
		r0 = mem64[t0 + SimState.gfx_submitted]
		if t1 >u r0 then
			r0 = InvCode.FENCE_REGRESS
			ret
		end
		t1 = mem64[t0 + SimState.cs_completed]
		r0 = mem64[t0 + SimState.cs_submitted]
		if t1 >u r0 then
			r0 = InvCode.FENCE_REGRESS
			ret
		end
		// VRAM usage must never exceed capacity
		t1 = mem64[t0 + SimState.vram_used]
		r0 = mem64[t0 + SimState.vram_cap]
		if t1 >u r0 then
			r0 = InvCode.VRAM_OVERFLOW
			ret
		end
		// Sum of per-kind live counters must match ResTable.alive exactly
		r0:32 = mem32[t0 + SimState.slab_alive]
		t1:32 = mem32[t0 + SimState.buf_alive]
		r0:32 += t1:32
		t1:32 = mem32[t0 + SimState.tex_alive]
		r0:32 += t1:32
		t1:32 = mem32[t0 + SimState.pipe_alive]
		r0:32 += t1:32
		t1:32 = mem32[t0 + SimState.res_tbl + bt.ResTable.alive]
		if r0:32 ~= t1:32 then
			r0 = InvCode.ALIVE_MISMATCH
			ret
		end
		r0 = InvCode.OK
		ret
	end

end

region core, align=16
	emit_once text
	emit_once prof.text
end
