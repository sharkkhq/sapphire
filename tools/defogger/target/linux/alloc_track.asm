// Defogger Linux allocation tracking module. Imported code emits zero bytes;
// the live executable owns storage and wires command/stop callbacks.

import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/ds/bytebuf.asm" as bb
import "std/ds/hashmap.asm" as hm
import "std/os/linux.asm" as linux
import "defogger/platform/linux/io.asm" as io
import "defogger/api/types.asm" as kapi
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt

TRACK_INITIAL_BYTES = 4096
TRACK_INITIAL_INDEX_CAP = 256
enum EndpointKind
	ALLOC = 1
	FREE = 2
	RESERVE = 3
	COMMIT = 4
end
TRACK_FAIL_STOP = 1
TRACK_FAIL_LOG = 2
TRACK_RESULT_ZERO = 0
TRACK_RESULT_MAP_FAILED = 1
TRACK_RESULT_NONZERO = 2
TRACK_EVENT_NONE = 0
TRACK_EVENT_RESUME = 1
TRACK_ADDR_WIDTH_32 = 4
TRACK_ADDR_WIDTH_64 = 8

struct TrackEndpoint
	address: u64
	kind: u32
	arg_index: u32
	result_rule: u32
end
assert TrackEndpoint.SIZE == 20

struct TrackCall
	caller: u64
	argument: u64
	entry_sp: u64
	kind: u32
	tid: u32
	bp_id: u32
	result_rule: u32
end
assert TrackCall.SIZE == 40

struct TrackLive
	address: u64
	size: u64
	caller: u64
end
assert TrackLive.SIZE == 24

struct TrackCaller
	address: u64
	count: u64
	bytes: u64
end
assert TrackCaller.SIZE == 24

struct TrackSession
	hooks: kapi.ProfileHooks
	endpoints: u8[bb.ByteBuf.SIZE]
	calls: u8[bb.ByteBuf.SIZE]
	live: u8[bb.ByteBuf.SIZE]
	callers: u8[bb.ByteBuf.SIZE]
	live_index_data: u8[bb.ByteBuf.SIZE]
	caller_index_data: u8[bb.ByteBuf.SIZE]
	live_index: u8[hm.HashMap.SIZE]
	caller_index: u8[hm.HashMap.SIZE]
	active: u32
	reap_returns: u32
	failure_policy: u32
	pending_count: u64
	live_count: u64
	dropped: u64
	failures: u64
	storage_errors: u64
	ctx_ptr: u64
	resolve_cb: u64
	backtrace_cb: u64
end

if_arch x86_64
	// The live image binds these to cmn.resolve_addr and stacktrace.cmd_backtrace.
	// The low-level event module cannot import its command layer.
	contract resolve_cb
		callback
		inputs rdi, rsi
		outputs rax, rdx
		clobbers rcx, rsi, rdi, r8..r11, flags
		stack_max 848
		stack_net 0
	end
	contract backtrace_cb
		callback
		inputs rdi, rsi, rdx, rcx
		outputs rax
		clobbers rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 5600
		stack_net 0
	end
	contract bind
		inputs rdi, rsi, rdx, rcx
		outputs none
		clobbers rax, flags
		stack_max 0
		stack_net 0
	end
	contract destroy
		inputs rdi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 160
		stack_net 0
	end
	contract _array_push
		inputs rdi, rsi, rdx
		outputs rax, rdx
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 160
		stack_net 0
	end
	contract _index_grow
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 320
		stack_net 0
	end
	contract _index_put
		inputs rdi, rsi, rdx, rcx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 384
		stack_net 0
	end
	contract _index_init
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract init
		inputs rdi
		outputs none
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 24
		stack_net 0
	end
	contract _span_cstr
		inputs rdi, rsi, rdx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 32
		stack_net 0
	end
	contract kind
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 56
		stack_net 0
	end
	contract resolve
		inputs rdi, rsi
		outputs rax, rdx
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 864
		stack_net 0
	end
	contract find_endpoint
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, r8, r9, flags
		stack_max 0
		stack_net 0
	end
	contract find_live
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract _caller_add
		inputs rdi, rsi, rdx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 448
		stack_net 0
	end
	contract _caller_remove
		inputs rdi, rsi, rdx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 144
		stack_net 0
	end
	contract remember_live
		inputs rdi, rsi, rdx, rcx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 496
		stack_net 0
	end
	contract forget_live
		inputs rdi, rsi
		outputs rax
		clobbers abi.volatile_gp, flags
		stack_max 192
		stack_net 0
	end
	contract set_failure
		inputs rdi, rsi, rdx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract report
		inputs rdi
		outputs none
		clobbers abi.volatile_gp, flags
		stack_max 168
		stack_net 0
	end
	contract cmd_alloc
		inputs rdi, rsi, rdx, rcx
		outputs rax
		clobbers abi.volatile_gp, flags
		stack_max 960
		stack_net 0
	end
	contract argument
		inputs rdi, rsi, rdx, rcx
		outputs rax, rdx
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract disarm
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 192
		stack_net 0
	end
	contract pending_return
		inputs rdi, rsi
		outputs rax
		clobbers rax, rcx, rdx, r8, flags
		stack_max 0
		stack_net 0
	end
	contract arm
		inputs rdi
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 256
		stack_net 0
	end
	contract _failure_result
		inputs rdi, rsi
		outputs rax
		clobbers rax, flags
		stack_max 0
		stack_net 0
	end
	contract read_return
		inputs rdi, rsi, rdx
		outputs rax, rdx
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 96
		stack_net 0
	end
	contract capture_entry
		inputs rdi, rsi, rdx, rcx, r8
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end
	contract on_thread_exit
		inputs rdi, rsi
		outputs none
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end
	contract session_end
		inputs rdi
		outputs none
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 0
		stack_net 0
	end
	contract on_stop
		inputs rdi, rsi, rdx, rcx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 5744
		stack_net 0
	end
	contract on_return
		inputs rdi, rsi, rdx
		outputs rax
		clobbers rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 5680
		stack_net 0
	end
end

region rodata, align=8
s_alloc: byte "alloc", 0
s_free: byte "free", 0
s_reserve: byte "reserve", 0
s_commit: byte "commit", 0
s_add: byte "add", 0
s_start: byte "start", 0
s_stop: byte "stop", 0
s_report: byte "report", 0
s_reset: byte "reset", 0
s_fail: byte "fail", 0
s_log: byte "log", 0
s_policy_stop: byte "stop", 0
s_arg: byte "arg=", 0
s_rule: byte "fail=", 0
s_rule_zero: byte "zero", 0
s_rule_map_failed: byte "map_failed", 0
s_rule_nonzero: byte "nonzero", 0
s_added: byte "allocation endpoint ", 0
s_started: byte "allocation tracking started\n", 0
s_stopped: byte "allocation tracking stopped\n", 0
s_reset_ok: byte "allocation tracking reset\n", 0
s_header: byte "live allocations grouped by caller:\n", 0
s_caller: byte "caller=", 0
s_count: byte " count=", 0
s_bytes: byte " bytes=", 0
s_none: byte "no live allocations", 0
s_summary: byte " (pending=", 0
s_summary_live: byte " live=", 0
s_summary_drop: byte " dropped=", 0
s_summary_fail: byte " failures=", 0
s_summary_storage: byte " storage_errors=", 0
s_summary_end: byte ")\n", 0
s_drop_ret: byte "allocation: cannot read return address\n", 0
s_drop_arg: byte "allocation: cannot read argument\n", 0
s_failure: byte "allocation failure: caller=", 0
s_log_only: byte " (logged; continuing)\n", 0
s_stop_now: byte " (stopping)\n", 0
s_usage: byte "usage: allocation add <alloc|free|reserve|commit> <address> [arg=<n>] [fail=zero|map_failed|nonzero] | start | stop | report | reset | fail <stop|log>\n", 0
s_bad: byte "error: invalid allocation tracking command or argument\n", 0
s_oom: byte "error: allocation tracker host storage operation failed\n", 0
s_active: byte "error: allocation tracking configuration locked while active\n", 0
s_no_endpoints: byte "error: allocation tracking has no endpoints\n", 0
s_arm: byte "error: endpoint already has a debugger breakpoint; tracker did not take ownership\n", 0
s_unmapped: byte "error: cannot set allocation breakpoint at target address", 10, 0
s_bp_limit: byte "error: debugger breakpoint pool exhausted (inherent MAX_BREAKPOINTS limit)\n", 0
s_delete: byte "error: failed to delete tracker-owned breakpoint\n", 0
end

region bss, nobits, align=16
g_session: reserve TrackSession, align=16
end

region deps, align=16
	emit bb.text
	emit bb.linux
	emit hm.text
end

region text, align=16
if_arch x86_64
	bind:
		lea rax, [on_stop]
		mov qword [rdi + kapi.ProfileHooks.on_stop], rax
		lea rax, [on_thread_exit]
		mov qword [rdi + kapi.ProfileHooks.on_exit], rax
		mov qword [rsi + kapi.TargetCtx.profiler], rdi
		mov qword [rdi + TrackSession.ctx_ptr], rsi
		mov qword [rdi + TrackSession.resolve_cb], rdx
		mov qword [rdi + TrackSession.backtrace_cb], rcx
		ret

		// Append a fixed-size record to a VM-backed ByteBuf. Return its pointer or 0.
	_array_push:
		frame save rbx, r12, r13, r14, r15, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			cmp qword [rbx + bb.ByteBuf.data], 0
			jne .have
			mov rdi, rbx
			mov esi, TRACK_INITIAL_BYTES
			call bb.init_mmap
			test rax, rax
			jz .fail
		.have:
			mov rdi, rbx
			mov rsi, r13
			call bb.ensure_capacity_mmap
			test rax, rax
			jz .fail
			mov r14, qword [rbx + bb.ByteBuf.len]
			mov rdi, qword [rbx + bb.ByteBuf.data]
			add rdi, r14
			mov r15, rdi
			mov rsi, r12
			mov rdx, r13
			call mem.copy
			mov r14, qword [rbx + bb.ByteBuf.len]
			add r14, r13
			mov qword [rbx + bb.ByteBuf.len], r14
			mov rax, r15
			mov edx, 1
			jmp .out
		.fail:
			xor eax, eax
			xor edx, edx
		.out:
		end
		ret

	_index_init:
		frame save rbx, r12, align 16
			mov rbx, rdi
			mov r12, rsi
			cmp qword [rbx + hm.HashMap.entries], 0
			jne .ok
			mov rdi, r12
			mov esi, TRACK_INITIAL_INDEX_CAP * hm.HmEntry.SIZE
			call bb.init_mmap
			test rax, rax
			jz .fail
			mov rdi, rbx
			mov rsi, qword [r12 + bb.ByteBuf.data]
			mov edx, TRACK_INITIAL_INDEX_CAP
			call hm.init
			test rax, rax
			jz .fail
		.ok:
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_index_grow:
		frame save rbx, r12, r13, r14, locals(next: bb.ByteBuf, old_data: u64, old_cap: u64), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, qword [rbx + hm.HashMap.cap_mask]
			inc r13
			shl r13, 1
			test r13, r13
			jz .fail
			mov rax, qword [r12 + bb.ByteBuf.data]
			mov qword [rsp + frame.old_data], rax
			mov rax, qword [r12 + bb.ByteBuf.cap]
			mov qword [rsp + frame.old_cap], rax
			lea rdi, [rsp]
			mov rsi, r13
			imul rsi, rsi, hm.HmEntry.SIZE
			jo .fail
			call bb.init_mmap
			test rax, rax
			jz .fail
			mov rdi, rbx
			mov rsi, qword [rsp + bb.ByteBuf.data]
			mov rdx, r13
			call hm.rehash
			test rax, rax
			jz .free_new
			mov rdi, r12
			mov rsi, rsp
			mov edx, bb.ByteBuf.SIZE
			call mem.copy
			mov rdi, qword [rsp + frame.old_data]
			mov rsi, qword [rsp + frame.old_cap]
			call linux.munmap
			mov eax, 1
			jmp .out
		.free_new:
			mov rdi, rsp
			call bb.destroy_mmap
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_index_put:
		frame save rbx, r12, r13, r14, align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov r14, rcx
			mov rdi, rbx
			mov rsi, r12
			call _index_init
			test rax, rax
			jz .fail
			mov rax, qword [rbx + hm.HashMap.cap_mask]
			inc rax
			mov rcx, qword [rbx + hm.HashMap.len]
			shl rcx, 1
			cmp rcx, rax
			jb .put
			mov rdi, rbx
			mov rsi, r12
			call _index_grow
			test rax, rax
			jz .fail
		.put:
			mov rdi, rbx
			mov rsi, r13
			mov rdx, r14
			call hm.put
			test rdx, rdx
			jz .fail
			mov eax, 1
			jmp .out
		.fail:
			xor eax, eax
		.out:
		end
		ret

	init:
		push rbx
		mov rbx, rdi
		mov esi, TrackSession.SIZE
		call mem.zero
		mov dword [rbx + TrackSession.failure_policy], TRACK_FAIL_STOP
		pop rbx
		ret

	destroy:
		frame save rbx, align 16
			mov rbx, rdi
			lea rdi, [rbx + TrackSession.endpoints]
			call bb.destroy_mmap
			lea rdi, [rbx + TrackSession.calls]
			call bb.destroy_mmap
			lea rdi, [rbx + TrackSession.live]
			call bb.destroy_mmap
			lea rdi, [rbx + TrackSession.callers]
			call bb.destroy_mmap
			lea rdi, [rbx + TrackSession.live_index_data]
			call bb.destroy_mmap
			lea rdi, [rbx + TrackSession.caller_index_data]
			call bb.destroy_mmap
			mov rdi, rbx
			mov esi, TrackSession.SIZE
			call mem.zero
			mov dword [rbx + TrackSession.failure_policy], TRACK_FAIL_STOP
			mov eax, 1
		end
		ret

	_span_cstr:
		push rbx
		push r12
		push r13
		mov rbx, rdi
		mov r12, rsi
		mov r13, rdx
		mov rdi, r13
		call str.len
		mov rdi, rbx
		mov rsi, r12
		mov rdx, r13
		mov rcx, rax
		call str.span_eq
		pop r13
		pop r12
		pop rbx
		ret

	kind:
		push rbx
		push r12
		mov rbx, rdi
		mov r12, rsi
		mov rdi, rbx
		mov rsi, r12
		lea rdx, [s_alloc]
		call _span_cstr
		test rax, rax
		jnz .alloc
		mov rdi, rbx
		mov rsi, r12
		lea rdx, [s_free]
		call _span_cstr
		test rax, rax
		jnz .free
		mov rdi, rbx
		mov rsi, r12
		lea rdx, [s_reserve]
		call _span_cstr
		test rax, rax
		jnz .reserve
		mov rdi, rbx
		mov rsi, r12
		lea rdx, [s_commit]
		call _span_cstr
		test rax, rax
		jnz .commit
		xor eax, eax
		jmp .out
	.alloc: mov eax, EndpointKind.ALLOC
	jmp .out
	.free: mov eax, EndpointKind.FREE
	jmp .out
	.reserve: mov eax, EndpointKind.RESERVE
	jmp .out
	.commit: mov eax, EndpointKind.COMMIT
	.out:
		pop r12
		pop rbx
		ret

	resolve:
		frame align 16
			mov rax, qword [g_session + TrackSession.resolve_cb]
			call rax // advise:contract resolve_cb
		end
		ret

	find_endpoint:
		mov rcx, qword [rdi + TrackSession.endpoints + bb.ByteBuf.len]
		mov r8, qword [rdi + TrackSession.endpoints + bb.ByteBuf.data]
	.lp:
		test rcx, rcx
		jz .none
		sub rcx, TrackEndpoint.SIZE
		cmp qword [r8 + rcx + TrackEndpoint.address], rsi
		je .hit
		jmp .lp
	.hit:
		lea rax, [r8 + rcx]
		ret
	.none:
		xor eax, eax
		ret

	find_live:
		mov r8, rdi
		cmp qword [r8 + TrackSession.live_index + hm.HashMap.entries], 0
		jne .indexed
		mov rcx, qword [r8 + TrackSession.live + bb.ByteBuf.len]
		mov r9, qword [r8 + TrackSession.live + bb.ByteBuf.data]
	.linear:
		test rcx, rcx
		jz .none
		sub rcx, TrackLive.SIZE
		cmp qword [r9 + rcx + TrackLive.address], rsi
		jne .linear
		lea rax, [r9 + rcx]
		ret
	.indexed:
		lea rdi, [r8 + TrackSession.live_index]
		call hm.get
		test rdx, rdx
		jz .none
		mov rcx, qword [r8 + TrackSession.live + bb.ByteBuf.data]
		lea rax, [rcx + rax]
		ret
	.none:
		xor eax, eax
		ret

	_caller_add:
		frame save rbx, r12, r13, locals(rec: TrackCaller), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			lea rdi, [rbx + TrackSession.caller_index]
			lea rsi, [rbx + TrackSession.caller_index_data]
			call _index_init
			test rax, rax
			jz .fail
			lea rdi, [rbx + TrackSession.caller_index]
			mov rsi, r12
			call hm.get
			test rdx, rdx
			jz .new
			mov rcx, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			add rcx, rax
			mov rax, qword [rcx + TrackCaller.bytes]
			add rax, r13
			jc .fail
			mov qword [rcx + TrackCaller.bytes], rax
			inc qword [rcx + TrackCaller.count]
			mov eax, 1
			jmp .out
		.new:
			mov qword [rsp + TrackCaller.address], r12
			mov qword [rsp + TrackCaller.count], 1
			mov qword [rsp + TrackCaller.bytes], r13
			lea rdi, [rbx + TrackSession.callers]
			mov rsi, rsp
			mov edx, TrackCaller.SIZE
			call _array_push
			test rdx, rdx
			jz .fail
			sub rax, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			lea rdi, [rbx + TrackSession.caller_index]
			lea rsi, [rbx + TrackSession.caller_index_data]
			mov rdx, r12
			mov rcx, rax
			call _index_put
			test rax, rax
			jnz .ok
			sub qword [rbx + TrackSession.callers + bb.ByteBuf.len], TrackCaller.SIZE
		.fail:
			xor eax, eax
			jmp .out
		.ok:
			mov eax, 1
		.out:
		end
		ret

	_caller_remove:
		frame save rbx, r12, r13, locals(off: u64), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			lea rdi, [rbx + TrackSession.caller_index]
			mov rsi, r12
			call hm.get
			test rdx, rdx
			jz .none
			mov qword [rsp], rax
			mov rcx, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			add rcx, rax
			dec qword [rcx + TrackCaller.count]
			sub qword [rcx + TrackCaller.bytes], r13
			cmp qword [rcx + TrackCaller.count], 0
			jne .ok
			lea rdi, [rbx + TrackSession.caller_index]
			mov rsi, r12
			call hm.remove
			mov rax, qword [rbx + TrackSession.callers + bb.ByteBuf.len]
			sub rax, TrackCaller.SIZE
			mov rdi, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			add rdi, qword [rsp]
			mov rsi, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			add rsi, rax
			mov edx, TrackCaller.SIZE
			call mem.copy
			mov rax, qword [rbx + TrackSession.callers + bb.ByteBuf.len]
			sub rax, TrackCaller.SIZE
			mov qword [rbx + TrackSession.callers + bb.ByteBuf.len], rax
			mov rcx, qword [rsp]
			cmp rcx, rax
			je .ok
			mov rdi, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			add rdi, rcx
			mov rdx, qword [rdi + TrackCaller.address]
			lea rdi, [rbx + TrackSession.caller_index]
			mov rsi, rdx
			mov rdx, rcx
			call hm.put
		.ok:
			mov eax, 1
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

	remember_live:
		frame save rbx, locals(rec: TrackLive), align 16
			mov rbx, rdi
			mov qword [rsp + TrackLive.address], rsi
			mov qword [rsp + TrackLive.size], rdx
			mov qword [rsp + TrackLive.caller], rcx
			// A wrapper may return the same pointer as a nested allocator.
			call forget_live
			lea rdi, [rbx + TrackSession.live]
			mov rsi, rsp
			mov edx, TrackLive.SIZE
			call _array_push
			test rdx, rdx
			jnz .live_index
			inc qword [rbx + TrackSession.storage_errors]
			lea rdi, [s_oom]
			call io.write_cstr
			xor eax, eax
			jmp .out
		.live_index:
			sub rax, qword [rbx + TrackSession.live + bb.ByteBuf.data]
			lea rdi, [rbx + TrackSession.live_index]
			lea rsi, [rbx + TrackSession.live_index_data]
			mov rdx, qword [rsp + TrackLive.address]
			mov rcx, rax
			call _index_put
			test rax, rax
			jnz .caller
			sub qword [rbx + TrackSession.live + bb.ByteBuf.len], TrackLive.SIZE
			jmp .storage_fail
		.caller:
			mov rdi, rbx
			mov rsi, qword [rsp + TrackLive.caller]
			mov rdx, qword [rsp + TrackLive.size]
			call _caller_add
			test rax, rax
			jnz .ok
			sub qword [rbx + TrackSession.live + bb.ByteBuf.len], TrackLive.SIZE
			lea rdi, [rbx + TrackSession.live_index]
			mov rsi, qword [rsp + TrackLive.address]
			call hm.remove
		.storage_fail:
			inc qword [rbx + TrackSession.storage_errors]
			lea rdi, [s_oom]
			call io.write_cstr
			xor eax, eax
			jmp .out
		.ok:
			inc qword [rbx + TrackSession.live_count]
			mov eax, 1
		.out:
		end
		ret

	forget_live:
		frame save rbx, r12, r13, locals(off: u64, address: u64), align 16
			mov rbx, rdi
			mov r12, rsi
			call find_live
			test rax, rax
			jz .none
			mov rdi, rax
			mov r8, qword [rdi + TrackLive.address]
			mov qword [rsp + 8], r8
			mov r12, qword [rdi + TrackLive.caller]
			mov r13, qword [rdi + TrackLive.size]
			sub rax, qword [rbx + TrackSession.live + bb.ByteBuf.data]
			mov qword [rsp], rax
			lea rdi, [rbx + TrackSession.live_index]
			mov rsi, qword [rsp + 8]
			call hm.remove
			mov rax, qword [rbx + TrackSession.live + bb.ByteBuf.len]
			sub rax, TrackLive.SIZE
			mov rdi, qword [rbx + TrackSession.live + bb.ByteBuf.data]
			add rdi, qword [rsp]
			mov rsi, qword [rbx + TrackSession.live + bb.ByteBuf.data]
			add rsi, rax
			mov edx, TrackLive.SIZE
			call mem.copy
			mov rax, qword [rbx + TrackSession.live + bb.ByteBuf.len]
			sub rax, TrackLive.SIZE
			mov qword [rbx + TrackSession.live + bb.ByteBuf.len], rax
			mov rcx, qword [rsp]
			cmp rcx, rax
			je .caller_update
			mov rdi, qword [rbx + TrackSession.live + bb.ByteBuf.data]
			add rdi, rcx
			mov rsi, qword [rdi + TrackLive.address]
			lea rdi, [rbx + TrackSession.live_index]
			mov rdx, rcx
			call hm.put
		.caller_update:
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			call _caller_remove
			dec qword [rbx + TrackSession.live_count]
			mov eax, 1
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

	set_failure:
		push r12
		push r13
		push r14
		mov r12, rdi
		mov r13, rsi
		mov r14, rdx
		mov rdi, r13
		mov rsi, r14
		lea rdx, [s_log]
		call _span_cstr
		test rax, rax
		jnz .log
		mov rdi, r13
		mov rsi, r14
		lea rdx, [s_policy_stop]
		call _span_cstr
		test rax, rax
		jz .invalid
		mov dword [r12 + TrackSession.failure_policy], TRACK_FAIL_STOP
		mov eax, 1
		jmp .out
	.log:
		mov dword [r12 + TrackSession.failure_policy], TRACK_FAIL_LOG
		mov eax, 1
		jmp .out
	.invalid:
		xor eax, eax
	.out:
		pop r14
		pop r13
		pop r12
		ret

		// argument(tid=rdi, regs=rsi, index=rdx, compat32=rcx) -> rax=value,rdx=ok
	argument:
		push rbx
		push r12
		push r13
		mov rbx, rdi
		mov r12, rsi
		mov r13, rdx
		test rcx, rcx
		jnz .arg32
		cmp r13, 5
		ja .fail
		cmp r13, 0
		jne .a1
		mov rax, qword [r12 + pt.UserRegsX64.rdi]
		jmp .ok
	.a1:
		cmp r13, 1
		jne .a2
		mov rax, qword [r12 + pt.UserRegsX64.rsi]
		jmp .ok
	.a2:
		cmp r13, 2
		jne .a3
		mov rax, qword [r12 + pt.UserRegsX64.rdx]
		jmp .ok
	.a3:
		cmp r13, 3
		jne .a4
		mov rax, qword [r12 + pt.UserRegsX64.rcx]
		jmp .ok
	.a4:
		cmp r13, 4
		jne .a5
		mov rax, qword [r12 + pt.UserRegsX64.r8]
		jmp .ok
	.a5:
		mov rax, qword [r12 + pt.UserRegsX64.r9]
		jmp .ok
	.arg32:
		mov rsi, qword [r12 + pt.UserRegsX64.rsp]
		inc r13
		lea rsi, [rsi + r13 * 4]
		mov eax, 0xfffffffc
		cmp rsi, rax
		ja .fail
		sub rsp, 16
		mov rdi, rbx
		mov rdx, rsp
		mov ecx, 4
		call tmem.read_mem
		cmp rax, 4
		jne .stack_fail
		mov eax, dword [rsp]
		add rsp, 16
		jmp .ok
	.stack_fail:
		add rsp, 16
	.fail:
		xor eax, eax
		xor edx, edx
		jmp .out
	.ok:
		mov edx, 1
	.out:
		pop r13
		pop r12
		pop rbx
		ret

		// Use the same ownership field as the breakpoint manager. No auxiliary
		// allocation can fail between arming a breakpoint and claiming it.
	disarm:
		frame save rbx, r12, r13, r14, align 16
			mov r14, rsi // Nonzero: retire only orphaned returns, excluding this stop.
			mov rbx, rdi
			mov r12, qword [rbx + TrackSession.ctx_ptr]
			cmp dword [r12 + kapi.TargetCtx.pid], 0
			je .clear
			mov r13, qword [r12 + kapi.TargetCtx.bp_table]
		.lp:
			mov rax, qword [r12 + kapi.TargetCtx.bp_table]
			add rax, kapi.MAX_BREAKPOINTS * kapi.BpEntry.SIZE
			cmp r13, rax
			jae .clear
			cmp dword [r13 + kapi.BpEntry.kind], kapi.BP_SW
			jne .next
			cmp byte [r13 + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
			jne .next
			test r14, r14
			jz .delete
			cmp r13, r14
			je .next
			mov rdi, rbx
			mov rsi, qword [r13 + kapi.BpEntry.addr]
			call find_endpoint
			test rax, rax
			jnz .next
			mov rdi, rbx
			mov esi, dword [r13 + kapi.BpEntry.id]
			call pending_return
			test rax, rax
			jnz .next
		.delete:
			mov rdi, r12
			mov esi, dword [r13 + kapi.BpEntry.id]
			call bpt.delete_bp
			test eax, eax
			jz .failed
		.next:
			add r13, kapi.BpEntry.SIZE
			jmp .lp
		.failed:
			lea rdi, [s_delete]
			call io.write_cstr
			xor eax, eax
			jmp .out
		.clear:
			mov dword [rbx + TrackSession.reap_returns], 0
			test r14, r14
			jnz .ok
			mov rdi, rbx
			call session_end
		.ok:
			mov eax, 1
		.out:
		end
		ret

	pending_return:
		mov rcx, qword [rdi + TrackSession.calls + bb.ByteBuf.len]
		mov r8, qword [rdi + TrackSession.calls + bb.ByteBuf.data]
	.lp:
		test rcx, rcx
		jz .none
		sub rcx, TrackCall.SIZE
		cmp dword [r8 + rcx + TrackCall.bp_id], esi
		je .yes
		jmp .lp
	.yes:
		mov eax, 1
		ret
	.none:
		xor eax, eax
		ret

		// Arm only addresses that have no existing user breakpoint. Acquired BPs are
		// tagged in the native breakpoint table; rollback never deletes peers.
	arm:
		frame save rbx, r12, r13, locals(off: u64), align 16
			mov rbx, rdi
			mov r12, qword [rbx + TrackSession.ctx_ptr]
			cmp dword [rbx + TrackSession.active], 0
			jne .active
			cmp dword [r12 + kapi.TargetCtx.pid], 0
			je .fail
			cmp qword [rbx + TrackSession.endpoints + bb.ByteBuf.len], 0
			je .empty
			xor r13d, r13d
		.lp:
			cmp r13, qword [rbx + TrackSession.endpoints + bb.ByteBuf.len]
			jae .ok
			mov rcx, qword [rbx + TrackSession.endpoints + bb.ByteBuf.data]
			add rcx, r13
			mov qword [rsp], r13
			mov rdi, r12
			mov rsi, qword [rcx + TrackEndpoint.address]
			call bpt.add_sw
			test rdx, rdx
			jnz .added
			mov rdi, r12
			mov rcx, qword [rbx + TrackSession.endpoints + bb.ByteBuf.data]
			add rcx, qword [rsp]
			mov rsi, qword [rcx + TrackEndpoint.address]
			call bpt.find_sw_by_addr
			test rax, rax
			jnz .occupied
			mov rcx, qword [r12 + kapi.TargetCtx.bp_table]
			mov edx, kapi.MAX_BREAKPOINTS
			lea rdi, [s_unmapped]
		.check_pool:
			cmp dword [rcx + kapi.BpEntry.kind], kapi.BP_FREE
			je .arm_error
			add rcx, kapi.BpEntry.SIZE
			dec edx
			jnz .check_pool
			lea rdi, [s_bp_limit]
		.arm_error:
			call io.write_cstr
			jmp .rollback
		.occupied:
			lea rdi, [s_arm]
			call io.write_cstr
			jmp .rollback
		.added:
			mov rdi, r12
			mov esi, eax
			call bpt.find_by_id
			test rax, rax
			jz .rollback
			mov byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
			add r13, TrackEndpoint.SIZE
			jmp .lp
		.ok:
			// Start a fresh interval only after every endpoint was installed.
			lea rdi, [rbx + TrackSession.live_index]
			call hm.clear
			lea rdi, [rbx + TrackSession.caller_index]
			call hm.clear
			mov qword [rbx + TrackSession.live + bb.ByteBuf.len], 0
			mov qword [rbx + TrackSession.callers + bb.ByteBuf.len], 0
			mov qword [rbx + TrackSession.live_count], 0
			mov qword [rbx + TrackSession.failures], 0
			mov qword [rbx + TrackSession.dropped], 0
			mov qword [rbx + TrackSession.storage_errors], 0
			mov dword [rbx + TrackSession.reap_returns], 0
			mov dword [rbx + TrackSession.active], 1
			mov eax, 1
			jmp .out
		.rollback:
			mov rdi, rbx
			xor esi, esi
			call disarm
			jmp .fail
		.empty:
			lea rdi, [s_no_endpoints]
			call io.write_cstr
			jmp .fail
		.active:
			lea rdi, [s_active]
			call io.write_cstr
		.fail:
			xor eax, eax
		.out:
		end
		ret

	_failure_result:
		cmp rsi, TRACK_RESULT_MAP_FAILED
		jne .nonzero
		cmp rdi, -1
		je .yes
		cmp qword [g_session + TrackSession.ctx_ptr], 0
		je .no
		mov rax, qword [g_session + TrackSession.ctx_ptr]
		cmp dword [rax + kapi.TargetCtx.compat32], 0
		je .no
		cmp edi, -1
		je .yes
	.no:
		xor eax, eax
		ret
	.nonzero:
		cmp rsi, TRACK_RESULT_NONZERO
		jne .zero
		test rdi, rdi
		jnz .yes
		xor eax, eax
		ret
	.zero:
		test rdi, rdi
		jz .yes
		xor eax, eax
		ret
	.yes:
		mov eax, 1
		ret

		// read_return(tid=rdi, stack=rsi, width=stored in lower 32 of rdx) -> rax=value,rdx=ok
	read_return:
		push rbx
		push r12
		mov rbx, rdi
		mov r12, rsi
		cmp edx, TRACK_ADDR_WIDTH_32
		je .width_ok
		cmp edx, TRACK_ADDR_WIDTH_64
		jne .fail
	.width_ok:
		sub rsp, 24
		mov qword [rsp + 8], rdx
		mov edi, ebx
		mov rsi, r12
		mov rdx, rsp
		mov ecx, dword [rsp + 8]
		call tmem.read_mem
		cmp rax, qword [rsp + 8]
		jne .read_fail
		cmp dword [rsp + 8], TRACK_ADDR_WIDTH_32
		je .read32
		mov rax, qword [rsp]
		mov edx, 1
		add rsp, 24
		jmp .out
	.read32:
		mov eax, dword [rsp]
		mov edx, 1
		add rsp, 24
		jmp .out
	.read_fail:
		add rsp, 24
	.fail:
		xor eax, eax
		xor edx, edx
	.out:
		pop r12
		pop rbx
		ret

		// capture_entry(session=rdi, tid=rsi, argument=rdx, endpoint=rcx, caller=r8)
	capture_entry:
		frame save rbx, locals(rec: TrackCall), align 16
			mov rbx, rdi
			cmp dword [rbx + TrackSession.active], 0
			je .skip
			mov qword [rsp + TrackCall.caller], r8
			mov qword [rsp + TrackCall.argument], rdx
			mov qword [rsp + TrackCall.entry_sp], 0
			mov eax, dword [rcx + TrackEndpoint.kind]
			mov dword [rsp + TrackCall.kind], eax
			mov dword [rsp + TrackCall.tid], esi
			mov dword [rsp + TrackCall.bp_id], 0
			mov dword [rsp + TrackCall.result_rule], TRACK_RESULT_ZERO
			lea rdi, [rbx + TrackSession.calls]
			mov rsi, rsp
			mov edx, TrackCall.SIZE
			call _array_push
			test rdx, rdx
			jz .storage_fail
			inc qword [rbx + TrackSession.pending_count]
			jmp .out
		.storage_fail:
			inc qword [rbx + TrackSession.storage_errors]
			xor eax, eax
			jmp .out
		.skip:
			xor eax, eax
		.out:
		end
		ret

		// A zero TID signals the end of the address space. Keep its report available.
	on_thread_exit:
		test esi, esi
		jnz .thread
		// Endpoints are runtime addresses. They must never cross an exec,
		// detach or process exit, even if the next PID happens to match.
		mov qword [rdi + TrackSession.endpoints + bb.ByteBuf.len], 0
		jmp session_end
	.thread:
		frame save rbx, r12, locals(off: u64), align 16
			mov rbx, rdi
			mov r12d, esi
			xor eax, eax
			mov qword [rsp], rax
		.lp:
			mov rcx, qword [rsp]
			cmp rcx, qword [rbx + TrackSession.calls + bb.ByteBuf.len]
			jae .out
			mov rax, qword [rbx + TrackSession.calls + bb.ByteBuf.data]
			add rax, rcx
			cmp dword [rax + TrackCall.tid], r12d
			jne .next
			mov rdx, qword [rbx + TrackSession.calls + bb.ByteBuf.len]
			sub rdx, TrackCall.SIZE
			mov rdi, rax
			mov rsi, qword [rbx + TrackSession.calls + bb.ByteBuf.data]
			add rsi, rdx
			mov edx, TrackCall.SIZE
			call mem.copy
			mov rdx, qword [rbx + TrackSession.calls + bb.ByteBuf.len]
			sub rdx, TrackCall.SIZE
			mov qword [rbx + TrackSession.calls + bb.ByteBuf.len], rdx
			dec qword [rbx + TrackSession.pending_count]
			mov dword [rbx + TrackSession.reap_returns], 1
			jmp .lp
		.next:
			add qword [rsp], TrackCall.SIZE
			jmp .lp
		.out:
		end
		ret

	session_end:
		mov dword [rdi + TrackSession.active], 0
		mov qword [rdi + TrackSession.calls + bb.ByteBuf.len], 0
		mov qword [rdi + TrackSession.pending_count], 0
		ret

		// Called only for owned stops with peers already stopped.
	on_stop:
		push rbx
		push r12
		push r13
		push r14
		push r15
		sub rsp, 16
		cmp dword [rdi + TrackSession.active], 0
		je .none
		mov r12, rdi
		mov r13, rsi
		mov r14, rdx
		mov r15, rcx
		cmp dword [r12 + TrackSession.reap_returns], 0
		je .classify
		mov rsi, r15
		call disarm
		test eax, eax
		jnz .classify
		mov eax, kapi.PROFILE_STOP
		jmp .out
	.classify:
		mov rdi, r12
		mov rsi, qword [r15 + kapi.BpEntry.addr]
		call find_endpoint
		test rax, rax
		jnz .entry
	.owned_return:
		mov rdi, r12
		mov esi, dword [r13 + kapi.TargetCtx.pid]
		mov rdx, r14
		call on_return
		mov dword [rsp + 8], eax
		mov rdi, r12
		mov esi, dword [r15 + kapi.BpEntry.id]
		call pending_return
		test rax, rax
		jnz .have_pending
		mov byte [r15 + kapi.BpEntry.one_shot], 1
	.have_pending:
		mov eax, dword [rsp + 8]
		jmp .out
	.entry:
		mov rbx, rax
		mov esi, dword [r13 + kapi.TargetCtx.pid]
		mov rdi, rsi
		mov rsi, qword [r14 + pt.UserRegsX64.rsp]
		mov edx, 8
		cmp dword [r13 + kapi.TargetCtx.compat32], 0
		je .read_ret
		mov edx, 4
	.read_ret:
		call read_return
		test rdx, rdx
		jz .drop_ret
		mov qword [rsp], rax
		mov edi, dword [r13 + kapi.TargetCtx.pid]
		mov rsi, r14
		mov edx, dword [rbx + TrackEndpoint.arg_index]
		mov ecx, dword [r13 + kapi.TargetCtx.compat32]
		call argument
		test rdx, rdx
		jz .drop_arg
		mov r8, qword [rsp]
		mov rdx, rax
		mov rdi, r12
		mov esi, dword [r13 + kapi.TargetCtx.pid]
		mov rcx, rbx
		cmp dword [rbx + TrackEndpoint.kind], EndpointKind.FREE
		jne .capture
		mov rsi, rdx
		call forget_live
		jmp .resume
	.capture:
		call capture_entry
		test rax, rax
		jz .resume
		mov qword [rsp + 8], rax
		mov rcx, qword [r14 + pt.UserRegsX64.rsp]
		add rcx, 8
		cmp dword [r13 + kapi.TargetCtx.compat32], 0
		je .store_return_sp
		sub rcx, 4
	.store_return_sp:
		mov qword [rax + TrackCall.entry_sp], rcx
		// A tail call into another configured endpoint has no second
		// return. Retain the outer request, including its size and policy.
		mov rdi, qword [r12 + TrackSession.calls + bb.ByteBuf.data]
		mov esi, dword [r13 + kapi.TargetCtx.pid]
		mov rdx, qword [rsp]
	.same_frame:
		cmp rdi, rax
		jae .distinct
		cmp dword [rdi + TrackCall.tid], esi
		jne .next_frame
		cmp qword [rdi + TrackCall.entry_sp], rcx
		jne .next_frame
		cmp qword [rdi + TrackCall.caller], rdx
		jne .next_frame
		sub qword [r12 + TrackSession.calls + bb.ByteBuf.len], TrackCall.SIZE
		dec qword [r12 + TrackSession.pending_count]
		jmp .resume
	.next_frame:
		add rdi, TrackCall.SIZE
		jmp .same_frame
	.distinct:
		mov ecx, dword [rbx + TrackEndpoint.result_rule]
		mov dword [rax + TrackCall.result_rule], ecx
		mov rdi, r13
		mov rsi, qword [rsp]
		call bpt.add_sw
		test rdx, rdx
		jnz .new_return
		mov rdi, r13
		mov rsi, qword [rsp]
		call bpt.find_sw_by_addr
		test rax, rax
		jz .reject_return
		cmp byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
		jne .reject_return
		mov rdi, r12
		mov rsi, qword [rsp]
		call find_endpoint
		test rax, rax
		jnz .reject_return
		mov rdi, r13
		mov rsi, qword [rsp]
		call bpt.find_sw_by_addr
		jmp .return_entry
	.new_return:
		mov rdi, r13
		mov esi, eax
		call bpt.find_by_id
	.return_entry:
		test rax, rax
		jz .reject_return
		mov byte [rax + kapi.BpEntry.owner_type], kapi.OWNER_ALLOCATION
		mov edx, dword [rax + kapi.BpEntry.id]
		mov rcx, qword [rsp + 8]
		mov dword [rcx + TrackCall.bp_id], edx
		jmp .resume
	.reject_return:
		sub qword [r12 + TrackSession.calls + bb.ByteBuf.len], TrackCall.SIZE
		dec qword [r12 + TrackSession.pending_count]
		inc qword [r12 + TrackSession.dropped]
	.resume:
		mov eax, TRACK_EVENT_RESUME
		jmp .out
	.drop_ret:
		lea rdi, [s_drop_ret]
		call io.write_cstr
		jmp .drop
	.drop_arg:
		lea rdi, [s_drop_arg]
		call io.write_cstr
	.drop:
		inc qword [r12 + TrackSession.dropped]
		mov eax, TRACK_EVENT_RESUME
		jmp .out
	.none:
		xor eax, eax
	.out:
		add rsp, 16
		pop r15
		pop r14
		pop r13
		pop r12
		pop rbx
		ret

		// on_return(session=rdi, tid=rsi, regs=rdx) -> event
		// The integration invokes this after the debugger identifies a return-address
		// breakpoint. Match the most recent call with the same TID, return PC and stack pointer.
	on_return:
		frame save rbx, r12, r13, r14, r15, locals(off: u64, event: u64), align 16
			cmp dword [rdi + TrackSession.active], 0
			je .none
			mov rbx, rdi
			mov r12d, esi
			mov r13, rdx
			mov r14, qword [rbx + TrackSession.calls + bb.ByteBuf.data]
			mov r15, qword [rbx + TrackSession.calls + bb.ByteBuf.len]
		.scan:
			test r15, r15
			jz .none
			sub r15, TrackCall.SIZE
			cmp dword [r14 + r15 + TrackCall.tid], r12d
			jne .scan
			mov rdx, qword [r13 + pt.UserRegsX64.rip]
			cmp qword [r14 + r15 + TrackCall.caller], rdx
			jne .scan
			mov rax, qword [r14 + r15 + TrackCall.entry_sp]
			mov rdx, qword [r13 + pt.UserRegsX64.rsp]
			cmp rax, rdx
			jne .scan
			mov rdi, qword [r13 + pt.UserRegsX64.rax]
			mov esi, dword [r14 + r15 + TrackCall.result_rule]
			call _failure_result
			test eax, eax
			jz .success
		.failure:
			inc qword [rbx + TrackSession.failures]
			lea rdi, [s_failure]
			call io.write_cstr
			mov rdi, qword [r14 + r15 + TrackCall.caller]
			call io.write_hex64
			call io.write_nl
			mov eax, TRACK_EVENT_RESUME
			cmp dword [rbx + TrackSession.failure_policy], TRACK_FAIL_STOP
			jne .failure_done
			mov eax, kapi.PROFILE_STOP
		.failure_done:
			mov qword [rsp + 8], rax
			mov rax, qword [rbx + TrackSession.backtrace_cb]
			test rax, rax
			jz .no_backtrace
			xor edi, edi
			xor esi, esi
			xor edx, edx
			xor ecx, ecx
			call rax // advise:contract backtrace_cb
		.no_backtrace:
			lea rdi, [s_log_only]
			cmp dword [rbx + TrackSession.failure_policy], TRACK_FAIL_STOP
			jne .failure_suffix
			lea rdi, [s_stop_now]
		.failure_suffix:
			call io.write_cstr
			jmp .remove
		.success:
			cmp dword [r14 + r15 + TrackCall.kind], EndpointKind.COMMIT
			je .success_done
			mov rdi, rbx
			mov rsi, qword [r13 + pt.UserRegsX64.rax]
			mov rdx, qword [r14 + r15 + TrackCall.argument]
			mov rcx, qword [r14 + r15 + TrackCall.caller]
			call remember_live
		.success_done:
			mov qword [rsp + 8], TRACK_EVENT_RESUME
		.remove:
			mov rdx, qword [rbx + TrackSession.calls + bb.ByteBuf.len]
			sub rdx, TrackCall.SIZE
			lea rdi, [r14 + r15]
			mov rsi, r14
			add rsi, rdx
			mov edx, TrackCall.SIZE
			call mem.copy
			mov rax, qword [rbx + TrackSession.calls + bb.ByteBuf.len]
			sub rax, TrackCall.SIZE
			mov qword [rbx + TrackSession.calls + bb.ByteBuf.len], rax
			dec qword [rbx + TrackSession.pending_count]
			mov rax, qword [rsp + 8]
			jmp .out
		.none:
			xor eax, eax
		.out:
		end
		ret

	report:
		frame save rbx, r12, r13, align 16
			mov rbx, rdi
			cmp qword [rbx + TrackSession.live + bb.ByteBuf.len], 0
			jne .have
			lea rdi, [s_none]
			call io.write_cstr
			jmp .summary
		.have:
			lea rdi, [s_header]
			call io.write_cstr
			xor r12d, r12d
		.print_lp:
			cmp r12, qword [rbx + TrackSession.callers + bb.ByteBuf.len]
			jae .summary
			mov r13, qword [rbx + TrackSession.callers + bb.ByteBuf.data]
			add r13, r12
			lea rdi, [s_caller]
			call io.write_cstr
			mov rdi, qword [r13 + TrackCaller.address]
			call io.write_hex64
			lea rdi, [s_count]
			call io.write_cstr
			mov rdi, qword [r13 + TrackCaller.count]
			call io.write_dec64
			lea rdi, [s_bytes]
			call io.write_cstr
			mov rdi, qword [r13 + TrackCaller.bytes]
			call io.write_dec64
			call io.write_nl
			add r12, TrackCaller.SIZE
			jmp .print_lp
		.summary:
			lea rdi, [s_summary]
			call io.write_cstr
			mov rdi, qword [rbx + TrackSession.pending_count]
			call io.write_dec64
			lea rdi, [s_summary_live]
			call io.write_cstr
			mov rdi, qword [rbx + TrackSession.live_count]
			call io.write_dec64
			lea rdi, [s_summary_drop]
			call io.write_cstr
			mov rdi, qword [rbx + TrackSession.dropped]
			call io.write_dec64
			lea rdi, [s_summary_fail]
			call io.write_cstr
			mov rdi, qword [rbx + TrackSession.failures]
			call io.write_dec64
			lea rdi, [s_summary_storage]
			call io.write_cstr
			mov rdi, qword [rbx + TrackSession.storage_errors]
			call io.write_dec64
			lea rdi, [s_summary_end]
			call io.write_cstr
		end
		ret

	cmd_alloc:
		mov rdx, rsi
		mov rsi, rdi
		lea rdi, [g_session]
		frame save rbx, r12, r13, r14, r15, locals(endpoint: TrackEndpoint), align 16
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r12, rcx
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_start]
			call _span_cstr
			test rax, rax
			jnz .start
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_stop]
			call _span_cstr
			test rax, rax
			jnz .stop
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_report]
			call _span_cstr
			test rax, rax
			jnz .report
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_reset]
			call _span_cstr
			test rax, rax
			jnz .reset
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_fail]
			call _span_cstr
			test rax, rax
			jnz .fail
			mov rdi, r14
			mov rsi, r15
			lea rdx, [s_add]
			call _span_cstr
			test rax, rax
			jz .bad
			cmp dword [rbx + TrackSession.active], 0
			jne .active
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r12, rcx
			mov rdi, rax
			mov rsi, rdx
			call kind
			test rax, rax
			jz .bad
			mov r14d, eax
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov r12, rcx
			mov rdi, rax
			mov rsi, rdx
			call resolve
			test rdx, rdx
			jz .bad
			test rax, rax
			jz .bad
			mov qword [rsp + TrackEndpoint.address], rax
			mov dword [rsp + TrackEndpoint.kind], r14d
			mov dword [rsp + TrackEndpoint.arg_index], 0
			mov dword [rsp + TrackEndpoint.result_rule], TRACK_RESULT_ZERO
			cmp r14d, EndpointKind.COMMIT
			jne .opt_tok
			mov dword [rsp + TrackEndpoint.result_rule], TRACK_RESULT_NONZERO
		.opt_tok:
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .add_store
			mov r12, rcx
			mov r14, rax
			mov r15, rdx
			mov rdi, r14
			mov rsi, r15
			cmp r15, 4
			jb .try_rule
			mov esi, 4
			lea rdx, [s_arg]
			call _span_cstr
			test rax, rax
			jz .try_rule
			lea rdi, [r14 + 4]
			lea rsi, [r15 - 4]
			call clip.parse_u64
			test rdx, rdx
			jz .bad_add
			mov rcx, rax
			shr rcx, 32
			jnz .bad
			mov rcx, qword [rbx + TrackSession.ctx_ptr]
			cmp dword [rcx + kapi.TargetCtx.compat32], 0
			jne .store_arg
			cmp eax, 5
			ja .bad
		.store_arg:
			mov dword [rsp + TrackEndpoint.arg_index], eax
			jmp .opt_tok
		.try_rule:
			cmp r15, 6
			jb .bad_add
			mov rdi, r14
			mov esi, 5
			lea rdx, [s_rule]
			call _span_cstr
			test rax, rax
			jz .bad_add
			lea rdi, [r14 + 5]
			mov rsi, r15
			sub rsi, 5
			lea rdx, [s_rule_zero]
			call _span_cstr
			test rax, rax
			jnz .rule_zero
			lea rdi, [r14 + 5]
			mov rsi, r15
			sub rsi, 5
			lea rdx, [s_rule_map_failed]
			call _span_cstr
			test rax, rax
			jnz .rule_map
			lea rdi, [r14 + 5]
			mov rsi, r15
			sub rsi, 5
			lea rdx, [s_rule_nonzero]
			call _span_cstr
			test rax, rax
			jz .bad_add
			cmp dword [rsp + TrackEndpoint.kind], EndpointKind.COMMIT
			jne .bad_add
			mov dword [rsp + TrackEndpoint.result_rule], TRACK_RESULT_NONZERO
			jmp .opt_tok
		.rule_zero:
			mov dword [rsp + TrackEndpoint.result_rule], TRACK_RESULT_ZERO
			jmp .opt_tok
		.rule_map:
			mov dword [rsp + TrackEndpoint.result_rule], TRACK_RESULT_MAP_FAILED
			jmp .opt_tok
		.add_store:
			mov r12, qword [rsp + TrackEndpoint.address]
			mov rdi, rbx
			mov rsi, r12
			call find_endpoint
			test rax, rax
			jnz .bad
			lea rdi, [rbx + TrackSession.endpoints]
			mov rsi, rsp
			mov edx, TrackEndpoint.SIZE
			call _array_push
			test rdx, rdx
			jz .oom
			lea rdi, [s_added]
			call io.write_cstr
			mov rdi, r12
			call io.write_hex64
			call io.write_nl
			jmp .ok
		.bad_add:
			jmp .bad
		.start:
			mov rdi, rbx
			call arm
			test rax, rax
			jnz .start_ok
			jmp .bad
		.start_ok:
			lea rdi, [s_started]
			call io.write_cstr
			jmp .ok
		.stop:
			mov rdi, rbx
			xor esi, esi
			call disarm
			test rax, rax
			jz .ok
			lea rdi, [s_stopped]
			call io.write_cstr
			jmp .ok
		.reset:
			mov rdi, rbx
			xor esi, esi
			call disarm
			test rax, rax
			jz .ok
			mov r12, qword [rbx + TrackSession.ctx_ptr]
			mov r13, qword [rbx + TrackSession.resolve_cb]
			mov r14, qword [rbx + TrackSession.backtrace_cb]
			mov rdi, rbx
			call destroy
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			mov rcx, r14
			call bind
			lea rdi, [s_reset_ok]
			call io.write_cstr
			jmp .ok
		.report:
			mov rdi, rbx
			call report
			jmp .ok
		.fail:
			mov rdi, r12
			mov rsi, r13
			call clip.next_tok
			test rdx, rdx
			jz .usage
			mov rdi, rbx
			mov rsi, rax
			call set_failure
			test rax, rax
			jz .bad
			jmp .ok
		.oom:
			inc qword [rbx + TrackSession.storage_errors]
			lea rdi, [s_oom]
			call io.write_cstr
			jmp .ok
		.usage:
			lea rdi, [s_usage]
			call io.write_cstr
			jmp .ok
		.active:
			lea rdi, [s_active]
			call io.write_cstr
			jmp .ok
		.bad:
			lea rdi, [s_bad]
			call io.write_cstr
		.ok:
			xor eax, eax
		end
		ret
end
end
