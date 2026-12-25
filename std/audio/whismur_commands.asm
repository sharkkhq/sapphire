// std/audio/whismur_commands.asm — Layer 1: Freestanding Mixer Command Queue
// Dependencies: std/audio/types.asm (L0), std/audio/mixer.asm (L1), std/ds/spsc.asm (L1), std/atomic.asm (L1).
// Zero OS imports, zero syscalls, zero hidden mutable globals, 0 bytes on import, pure GP (--no-simd clean).
// Pin-safe: never touches abi.s5, r15, x28, or x18. All public routines take <= 4 GP arguments.
//
// The producer pushes commands through a single caller-owned SPSC ring (std/ds/spsc.asm) bound to
// one at.Mixer. The render thread calls drain(queue, mixer) to process at most queue.max_drain
// commands per render. Each command carries a caller-owned Completion slot: drain writes the
// status/result fields, then release-stores state = DONE; callers acquire-load state via
// completion_ready before reading status/result.

module_version 1, 0, 0

import "types.asm" as at
import "mixer.asm" as mx
import "../ds/spsc.asm" as spsc
import "../atomic.asm" as atom

// ============================================================================
// Constants, Enums & Caller-Owned Structs
// ============================================================================

_QUEUE_READY = 0x51554555

enum CompletionState
	PENDING = 0
	DONE = 1
end

enum CommandOp
	PLAY_PCM = 1
	PLAY_STREAM = 2
	PLAY_CALLBACK = 3
	STOP_VOICE = 4
	PAUSE_VOICE = 5
	GAIN_VOICE = 6
	PAN_VOICE = 7
	PITCH_VOICE = 8
	AUX_VOICE = 9
	CHANNEL_GAINS_VOICE = 10
	PRIORITY_VOICE = 11
	DELAY_VOICE = 12
	CONFIGURE_BUS = 13
	GAIN_BUS = 14
	FLAGS_BUS = 15
	EFFECT_BUS = 16
	METER_BUS = 17
	GAIN_MASTER = 18
	FLAGS_MASTER = 19
end

struct Completion, layout=c
	state:  u32     // +0  PENDING (0) -> DONE (1), release-published by drain
	status: i32     // +4  at.Status result (BUSY while pending)
	result: u64     // +8  play handle or 0 for controls
end
assert Completion.SIZE == 16
assert Completion.ALIGN == 8
assert Completion.state == 0
assert Completion.status == 4
assert Completion.result == 8

struct Command, layout=c
	op:         u32       // +0  CommandOp
	_pad:       u32       // +4
	completion: ptr       // +8  caller-owned Completion
	payload:    u8[80]    // +16 inline descriptor / VoiceCommand / BusCommand
end
assert Command.SIZE == 96
assert Command.ALIGN == 8
assert Command.op == 0
assert Command.completion == 8
assert Command.payload == 16

struct VoiceCommand, layout=c
	op:      u32      // +0   STOP_VOICE .. DELAY_VOICE
	_pad:    u32      // +4
	handle:  u64      // +8   at.Mixer voice handle
	value0:  u64      // +16  opcode-specific (integer bit pattern or pointer)
	value1:  u64      // +24  opcode-specific (integer bit pattern)
end
assert VoiceCommand.SIZE == 32
assert VoiceCommand.ALIGN == 8
assert VoiceCommand.op == 0
assert VoiceCommand.handle == 8
assert VoiceCommand.value0 == 16
assert VoiceCommand.value1 == 24

struct BusCommand, layout=c
	op:      u32      // +0   CONFIGURE_BUS .. FLAGS_MASTER
	_pad:    u32      // +4
	bus_id:  u32      // +8   target bus (ignored by master ops)
	_pad2:   u32      // +12
	value0:  u64      // +16  opcode-specific (integer bit pattern or pointer)
	value1:  u64      // +24  opcode-specific (integer bit pattern)
end
assert BusCommand.SIZE == 32
assert BusCommand.ALIGN == 8
assert BusCommand.op == 0
assert BusCommand.bus_id == 8
assert BusCommand.value0 == 16
assert BusCommand.value1 == 24

struct PlayCallbackDesc, layout=c
	cb_fn:      ptr     // +0  at.Mixer callback function ptr
	cb_ctx:     ptr     // +8  opaque callback context
	bus_and_ch: u64     // +16 bus_id in low 32, channel count in high 32
end
assert PlayCallbackDesc.SIZE == 24
assert PlayCallbackDesc.ALIGN == 8
assert Command.payload + at.PlayPcmDesc.SIZE <= Command.SIZE
assert Command.payload + at.PlayStreamDesc.SIZE <= Command.SIZE
assert Command.payload + PlayCallbackDesc.SIZE <= Command.SIZE
assert Command.payload + VoiceCommand.SIZE <= Command.SIZE
assert Command.payload + BusCommand.SIZE <= Command.SIZE
assert PlayCallbackDesc.cb_fn == 0
assert PlayCallbackDesc.cb_ctx == 8
assert PlayCallbackDesc.bus_and_ch == 16

// Queue must be 64-byte aligned (spsc.SpscRing cache-line separation; init rejects misalignment with INVALID).
struct Queue, layout=c
	ring:      spsc.SpscRing   // +0   SPSC ring with elem_size == Command.SIZE
	max_drain: u32             // +192 bounded commands per drain call
	ready:     u32             // +196 _QUEUE_READY once initialized
	_padding: u8[56] // preserve cache line alignment in arrays
end
assert Queue.SIZE == 256
assert Queue.ALIGN == 8
assert Queue.ring == 0
assert Queue.max_drain == 192
assert Queue.ready == 196

// ============================================================================
// Public Contracts
// ============================================================================

// hydro: function init(queue: *Queue, storage: *u8, cap_pow2: usize, max_drain: u32): i32
contract init
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// hydro: function submit(queue: *Queue, cmd: *const Command, completion: *Completion): i32
contract submit
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function submit_play_pcm(queue: *Queue, desc: *const at.PlayPcmDesc, completion: *Completion): i32
contract submit_play_pcm
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function submit_play_stream(queue: *Queue, desc: *const at.PlayStreamDesc, completion: *Completion): i32
contract submit_play_stream
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function submit_play_callback(queue: *Queue, desc: *const PlayCallbackDesc, completion: *Completion): i32
contract submit_play_callback
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function submit_voice(queue: *Queue, cmd: *const VoiceCommand, completion: *Completion): i32
contract submit_voice
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function submit_bus(queue: *Queue, cmd: *const BusCommand, completion: *Completion): i32
contract submit_bus
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function drain(queue: *Queue, mixer: *at.Mixer): usize
contract drain
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 448
	stack_net 0
end

// hydro: function completion_reset(comp: *Completion): i32
contract completion_reset
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function completion_ready(comp: *const Completion): bool
contract completion_ready
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function completion_status(comp: *const Completion): i32
contract completion_status
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// hydro: function completion_result(comp: *const Completion): u64
contract completion_result
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 48
	stack_net 0
end

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract _copy_bytes
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _prepare
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

contract _enqueue
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 288
	stack_net 0
end

contract _execute
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, flags
	stack_max 160
	stack_net 0
end

// ============================================================================
// Region: text
// ============================================================================

region text, align=16

// init(arg0=queue, arg1=storage, arg2=cap_pow2, arg3=max_drain) -> ret0=i32 at.Status
align 16
init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0
		let q_s @ abi.s0, storage_s @ abi.s1, cap_s @ abi.s2, drain_s @ abi.s3

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			q_s = a0
			storage_s = a1
			cap_s = a2
			drain_s:32 = a3:32

			if drain_s == 0 then
				drain_s = cap_s
			end

			// Mark unready until the ring and bounds are fully installed.
			t0 = 0
			mem32[q_s + Queue.ready] = t0:32

			a0 = q_s
			a0 += Queue.ring
			a1 = storage_s
			a2 = cap_s
			a3 = Command.SIZE
			invoke spsc.init
			if res == 0 then
				t0 = at.Status.INVALID
				res = t0
			else
				mem32[q_s + Queue.max_drain] = drain_s:32
				a0 = q_s
				a0 += Queue.ready
				movi @a1, _QUEUE_READY
				invoke atom.store_release_u32
				t0 = at.Status.OK
				res = t0
			end
		end
		ret
	end

// _copy_bytes(arg0=dst, arg1=src, arg2=len) -> void
align 16
_copy_bytes:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1

		if a2 == 0 then
			ret
		end
		t0 = 0
		while t0 <u a2 do
			t1 = mem8[a1 + t0]
			mem8[a0 + t0] = t1
			t0 += 1
		end
		ret
	end

// _prepare(arg0=cmd, arg1=op, arg2=payload) -> void
// Clears the Command, sets op, copies payload bytes in, clears completion.
align 16
_prepare:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let cmd_s @ abi.s0, op_s @ abi.s1, pay_s @ abi.s2, len_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			cmd_s = a0
			op_s = a1
			pay_s = a2
			len_s = 0

			t0 = 0
			t1 = 0
			while t0 <u Command.SIZE do
				mem8[cmd_s + t0] = t1
				t0 += 1
			end

			mem32[cmd_s + Command.op] = op_s:32
			mem64[cmd_s + Command.completion] = len_s

			if op_s == CommandOp.PLAY_PCM then
				len_s = at.PlayPcmDesc.SIZE
			elseif op_s == CommandOp.PLAY_STREAM then
				len_s = at.PlayStreamDesc.SIZE
			elseif op_s == CommandOp.PLAY_CALLBACK then
				len_s = PlayCallbackDesc.SIZE
			elseif op_s <=u CommandOp.DELAY_VOICE then
				if op_s >=u CommandOp.STOP_VOICE then
					len_s = VoiceCommand.SIZE
				end
			elseif op_s <=u CommandOp.FLAGS_MASTER then
				if op_s >=u CommandOp.CONFIGURE_BUS then
					len_s = BusCommand.SIZE
				end
			end

			if len_s ~= 0 then
				a0 = cmd_s
				a0 += Command.payload
				a1 = pay_s
				a2 = len_s
				invoke _copy_bytes
			end
		end
		ret
	end

// _enqueue(arg0=queue, arg1=cmd, arg2=completion) -> ret0=i32 at.Status
align 16
_enqueue:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let q_s @ abi.s0, cmd_s @ abi.s1, comp_s @ abi.s2

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(queued: Command), align 16
			q_s = a0
			cmd_s = a1
			comp_s = a2

			a0 = q_s
			a0 += Queue.ready
			invoke atom.load_acquire_u32
			movi @t1, _QUEUE_READY
			if res:32 ~= t1:32 then
				t0 = at.Status.INVALID
				res = t0
			else
				// Only the consumer can change free space before our push.
				a0 = q_s
				invoke spsc.is_full
				if res ~= 0 then
					res = at.Status.BUSY
				else
					a0 = comp_s
					invoke completion_reset
					addr_stack @a0, frame.queued
					a1 = cmd_s
					movi @a2, Command.SIZE
					invoke _copy_bytes
					t0 = comp_s
					addr_stack @t1, frame.queued
					mem64[t1 + Command.completion] = t0
					a0 = q_s
					a0 += Queue.ring
					addr_stack @a1, frame.queued
					invoke spsc.push
					if res == 0 then
						t0 = at.Status.BUSY
						res = t0
					else
						t0 = at.Status.OK
						res = t0
					end
				end
			end
		end
		ret
	end

// submit(arg0=queue, arg1=cmd, arg2=completion) -> ret0=i32 at.Status
align 16
submit:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		frame save abi.lr, align 16
			invoke _enqueue
		end
		ret
	end

// submit_play_pcm(arg0=queue, arg1=desc, arg2=completion) -> ret0=i32 at.Status
align 16
submit_play_pcm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let q_s @ abi.s0, comp_s @ abi.s1, desc_s @ abi.s2

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cmd: Command), align 16
			q_s = a0
			comp_s = a2
			desc_s = a1
			addr_stack @a0, frame.cmd
			a1 = CommandOp.PLAY_PCM
			a2 = desc_s
			invoke _prepare
			a0 = q_s
			addr_stack @a1, frame.cmd
			a2 = comp_s
			invoke _enqueue
		end
		ret
	end

// submit_play_stream(arg0=queue, arg1=desc, arg2=completion) -> ret0=i32 at.Status
align 16
submit_play_stream:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let q_s @ abi.s0, comp_s @ abi.s1, desc_s @ abi.s2

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cmd: Command), align 16
			q_s = a0
			comp_s = a2
			desc_s = a1
			addr_stack @a0, frame.cmd
			a1 = CommandOp.PLAY_STREAM
			a2 = desc_s
			invoke _prepare
			a0 = q_s
			addr_stack @a1, frame.cmd
			a2 = comp_s
			invoke _enqueue
		end
		ret
	end

// submit_play_callback(arg0=queue, arg1=desc, arg2=completion) -> ret0=i32 at.Status
align 16
submit_play_callback:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let q_s @ abi.s0, comp_s @ abi.s1, desc_s @ abi.s2

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cmd: Command), align 16
			q_s = a0
			comp_s = a2
			desc_s = a1
			addr_stack @a0, frame.cmd
			a1 = CommandOp.PLAY_CALLBACK
			a2 = desc_s
			invoke _prepare
			a0 = q_s
			addr_stack @a1, frame.cmd
			a2 = comp_s
			invoke _enqueue
		end
		ret
	end

// submit_voice(arg0=queue, arg1=cmd, arg2=completion) -> ret0=i32 at.Status
align 16
submit_voice:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0
		let q_s @ abi.s0, comp_s @ abi.s1, vcmd_s @ abi.s2

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a1 + VoiceCommand.op]
		if t0 <u CommandOp.STOP_VOICE then
			res = at.Status.INVALID
			ret
		end
		if t0 >u CommandOp.DELAY_VOICE then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cmd: Command), align 16
			q_s = a0
			comp_s = a2
			vcmd_s = a1
			addr_stack @a0, frame.cmd
			t0 = mem32[vcmd_s + VoiceCommand.op]
			a1 = t0
			a2 = vcmd_s
			invoke _prepare
			a0 = q_s
			addr_stack @a1, frame.cmd
			a2 = comp_s
			invoke _enqueue
		end
		ret
	end

// submit_bus(arg0=queue, arg1=cmd, arg2=completion) -> ret0=i32 at.Status
align 16
submit_bus:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, t0 @ abi.t0
		let q_s @ abi.s0, comp_s @ abi.s1, bcmd_s @ abi.s2

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a1 == 0 then
			res = at.Status.INVALID
			ret
		end
		if a2 == 0 then
			res = at.Status.INVALID
			ret
		end
		t0:32 = mem32[a1 + BusCommand.op]
		if t0 <u CommandOp.CONFIGURE_BUS then
			res = at.Status.INVALID
			ret
		end
		if t0 >u CommandOp.FLAGS_MASTER then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(cmd: Command), align 16
			q_s = a0
			comp_s = a2
			bcmd_s = a1
			addr_stack @a0, frame.cmd
			t0 = mem32[bcmd_s + BusCommand.op]
			a1 = t0
			a2 = bcmd_s
			invoke _prepare
			a0 = q_s
			addr_stack @a1, frame.cmd
			a2 = comp_s
			invoke _enqueue
		end
		ret
	end

// completion_reset(arg0=comp) -> ret0=i32 at.Status
align 16
completion_reset:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0, t0 @ abi.t0

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, align 16
			t0 = 0
			mem64[a0 + Completion.result] = t0
			t0 = at.Status.BUSY
			mem32[a0 + Completion.status] = t0:32
			a1 = CompletionState.PENDING
			invoke atom.store_release_u32
			t0 = at.Status.OK
			res = t0
		end
		ret
	end

// completion_ready(arg0=comp) -> ret0=bool
align 16
completion_ready:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0

		if a0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, align 16
			invoke atom.load_acquire_u32
			if res:32 == CompletionState.DONE then
				res = 1
			else
				res = 0
			end
		end
		ret
	end

// completion_status(arg0=comp) -> ret0=i32 at.Status (BUSY while pending or null)
align 16
completion_status:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0, t0 @ abi.t0
		let comp_s @ abi.s0

		if a0 == 0 then
			res = at.Status.INVALID
			ret
		end

		frame save abi.lr, abi.s0, align 16
			comp_s = a0
			invoke atom.load_acquire_u32
			if res:32 ~= CompletionState.DONE then
				t0 = at.Status.BUSY
				res = t0
			else
				t0 = smem32[comp_s + Completion.status]
				res = t0
			end
		end
		ret
	end

// completion_result(arg0=comp) -> ret0=u64 (0 while pending or null)
align 16
completion_result:
	do
		let a0 @ abi.arg0
		let res @ abi.ret0
		let comp_s @ abi.s0

		if a0 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, align 16
			comp_s = a0
			invoke atom.load_acquire_u32
			if res:32 ~= CompletionState.DONE then
				res = 0
			else
				res = mem64[comp_s + Completion.result]
			end
		end
		ret
	end

// drain(arg0=queue, arg1=mixer) -> ret0=usize processed count
align 16
drain:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let res @ abi.ret0, res1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let q_s @ abi.s0, mx_s @ abi.s1, done_s @ abi.s2, limit_s @ abi.s3

		if a0 == 0 then
			res = 0
			ret
		end
		if a1 == 0 then
			res = 0
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(cmd: Command, comp: u64), align 16
			q_s = a0
			mx_s = a1
			done_s = 0
			limit_s = 0

			a0 = q_s
			a0 += Queue.ready
			invoke atom.load_acquire_u32
			movi @t1, _QUEUE_READY
			if res:32 == t1:32 then
				limit_s = mem32[q_s + Queue.max_drain]
				if limit_s ~= 0 then
					while done_s <u limit_s do
						a0 = q_s
						a0 += Queue.ring
						addr_stack @a1, frame.cmd
						invoke spsc.pop
						if res == 0 then
							break
						end
						done_s += 1

						t0 = mem64[stack + frame.cmd + Command.completion]
						mem64[stack + frame.comp] = t0

						a0 = mx_s
						addr_stack @a1, frame.cmd
						invoke _execute
						t0 = res // status
						t1 = res1 // result
						a0 = mem64[stack + frame.comp]
						if a0 ~= 0 then
							mem32[a0 + Completion.status] = t0:32
							mem64[a0 + Completion.result] = t1
							a1 = CompletionState.DONE
							invoke atom.store_release_u32
						end
					end
				end
			end
			res = done_s
		end
		ret
	end

// _execute(arg0=mixer, arg1=cmd) -> (ret0=i32 at.Status, ret1=u64 result handle)
align 16
_execute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, res1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let mx_s @ abi.s0, cmd_s @ abi.s1

		frame save abi.lr, abi.s0, abi.s1, align 16
			mx_s = a0
			cmd_s = a1

			t0 = at.Status.UNSUPPORTED
			res = t0
			res1 = 0

			t0:32 = mem32[cmd_s + Command.op]
			if t0 <u CommandOp.STOP_VOICE then
				if t0 == CommandOp.PLAY_PCM then
					a0 = mx_s
					a1 = cmd_s
					a1 += Command.payload
					invoke mx.play_pcm
				elseif t0 == CommandOp.PLAY_STREAM then
					a0 = mx_s
					a1 = cmd_s
					a1 += Command.payload
					invoke mx.play_stream
				elseif t0 == CommandOp.PLAY_CALLBACK then
					t1 = cmd_s
					t1 += Command.payload
					a0 = mx_s
					a1 = mem64[t1 + PlayCallbackDesc.cb_fn]
					a2 = mem64[t1 + PlayCallbackDesc.cb_ctx]
					a3 = mem64[t1 + PlayCallbackDesc.bus_and_ch]
					invoke mx.play_callback
				else
					goto .done
				end
				if res == 0 then
					a0 = mx_s
					invoke mx.active_voice_count
					t0 = mem32[mx_s + at.Mixer.voice_cap]
					if res == t0 then
						res = at.Status.BUSY
					else
						res = at.Status.INVALID
					end
					res1 = 0
				else
					res1 = res
					res = at.Status.OK
				end
			elseif t0 <=u CommandOp.DELAY_VOICE then
				t1 = cmd_s
				t1 += Command.payload
				if t0 == CommandOp.STOP_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					invoke mx.voice_stop
					res1 = 0
				elseif t0 == CommandOp.PAUSE_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					invoke mx.voice_pause
					res1 = 0
				elseif t0 == CommandOp.GAIN_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					a3 = mem32[t1 + VoiceCommand.value1]
					invoke mx.voice_set_gain
					res1 = 0
				elseif t0 == CommandOp.PAN_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					a3 = mem32[t1 + VoiceCommand.value1]
					invoke mx.voice_set_pan
					res1 = 0
				elseif t0 == CommandOp.PITCH_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					invoke mx.voice_set_pitch
					res1 = 0
				elseif t0 == CommandOp.AUX_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					a3 = mem32[t1 + VoiceCommand.value1]
					invoke mx.voice_set_aux
					res1 = 0
				elseif t0 == CommandOp.CHANNEL_GAINS_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem64[t1 + VoiceCommand.value0]
					a3 = mem32[t1 + VoiceCommand.value1]
					invoke mx.voice_set_channel_gains
					res1 = 0
				elseif t0 == CommandOp.PRIORITY_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					invoke mx.voice_set_priority
					res1 = 0
				elseif t0 == CommandOp.DELAY_VOICE then
					a0 = mx_s
					a1 = mem64[t1 + VoiceCommand.handle]
					a2 = mem32[t1 + VoiceCommand.value0]
					invoke mx.voice_set_start_delay
					res1 = 0
				end
			elseif t0 >=u CommandOp.CONFIGURE_BUS then
				if t0 <=u CommandOp.FLAGS_MASTER then
					t1 = cmd_s
					t1 += Command.payload
					if t0 == CommandOp.CONFIGURE_BUS then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.bus_id]
						a2 = mem32[t1 + BusCommand.value0]
						a3 = mem32[t1 + BusCommand.value1]
						invoke mx.bus_configure
						res1 = 0
					elseif t0 == CommandOp.GAIN_BUS then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.bus_id]
						a2 = mem32[t1 + BusCommand.value0]
						a3 = mem32[t1 + BusCommand.value1]
						invoke mx.bus_set_gain
						res1 = 0
					elseif t0 == CommandOp.FLAGS_BUS then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.bus_id]
						a2 = mem32[t1 + BusCommand.value0]
						invoke mx.bus_set_flags
						res1 = 0
					elseif t0 == CommandOp.EFFECT_BUS then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.bus_id]
						a2 = mem64[t1 + BusCommand.value0]
						a3 = mem64[t1 + BusCommand.value1]
						invoke mx.bus_set_effect
						res1 = 0
					elseif t0 == CommandOp.METER_BUS then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.bus_id]
						a2 = mem64[t1 + BusCommand.value0]
						invoke mx.bus_get_meter
						res1 = 0
					elseif t0 == CommandOp.GAIN_MASTER then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.value0]
						invoke mx.set_master_gain
						res1 = 0
					elseif t0 == CommandOp.FLAGS_MASTER then
						a0 = mx_s
						a1 = mem32[t1 + BusCommand.value0]
						a2 = mem32[t1 + BusCommand.value1]
						invoke mx.set_master_flags
						res1 = 0
					end
				end
			end
			.done:
		end
		ret
	end

end
