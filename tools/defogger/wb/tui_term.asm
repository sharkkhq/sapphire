// tools/defogger/wb/tui_term.asm — Cross-OS Terminal Shim for `defogger-wb tui`
// On Linux (`sysv_x64`, `aapcs64`): zero-byte aliases to `std/tui/term_linux.asm`.
// On non-Linux (`darwin_a64`, `darwin_x64`, `win64_*`): clean portable stubs so
// `defogger-wb` builds and runs headless TUI rendering on every target.
// Emits 0 bytes on import. Regions: rodata, data, text.

module_version 1, 0, 0

struct TermLinuxCtx, layout=c
	fd_in:     i32
	fd_out:    i32
	is_raw:    u32
	is_tty:    u32
	orig_tios: u8[60]
	_pad0:     u32
end
assert TermLinuxCtx.SIZE == 80

if_abi linux
	import "std/tui/term_linux.asm" as impl

	// hydro: function take_winch(): u64
	alias take_winch  = impl.take_winch
	// hydro: function enter(ctx: *TermLinuxCtx, fd_in: i32, fd_out: i32): i64
	alias enter       = impl.enter
	// hydro: function leave(ctx: *TermLinuxCtx)
	alias leave       = impl.leave
	// hydro: function winsize(ctx: *TermLinuxCtx, out_cols: *u32, out_rows: *u32): i64
	alias winsize     = impl.winsize
	// hydro: function poll_read(fd_in: i32, buf: *u8, cap: usize, timeout_ms: i64): isize
	alias poll_read   = impl.poll_read
	// hydro: function write_frame(fd_out: i32, buf: *const u8, len: usize): isize
	alias write_frame = impl.write_frame

	region rodata, align=8
		emit impl.rodata
	end

	region data, align=8
		emit impl.data
	end

	region text, align=16
		emit impl.text
	end
else
	// hydro: function take_winch(): u64
	contract take_winch
		inputs    none
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function enter(ctx: *TermLinuxCtx, fd_in: i32, fd_out: i32): i64
	contract enter
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function leave(ctx: *TermLinuxCtx)
	contract leave
		inputs    abi.arg0
		outputs   none
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function winsize(ctx: *TermLinuxCtx, out_cols: *u32, out_rows: *u32): i64
	contract winsize
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// hydro: function poll_read(fd_in: i32, buf: *u8, cap: usize, timeout_ms: i64): isize
	contract poll_read
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	// hydro: function write_frame(fd_out: i32, buf: *const u8, len: usize): isize
	contract write_frame
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  flags
		stack_max 0
		stack_net 0
	end

	region rodata, align=8
	end

	region data, align=8
	end

	region text, align=16

	take_winch:
		do
			let res @ abi.ret0
			res = 0
			ret
		end

	enter:
		do
			let ctx @ abi.arg0, fd_in @ abi.arg1, fd_out @ abi.arg2
			let z @ abi.t0, res @ abi.ret0
			if ctx ~= 0 then
				mem32[ctx + TermLinuxCtx.fd_in] = fd_in:32
				mem32[ctx + TermLinuxCtx.fd_out] = fd_out:32
				z = 0
				mem32[ctx + TermLinuxCtx.is_raw] = z:32
				mem32[ctx + TermLinuxCtx.is_tty] = z:32
			end
			res = -1
			ret
		end

	leave:
		do
			ret
		end

	winsize:
		do
			let out_c @ abi.arg1, out_r @ abi.arg2
			let tmp @ abi.t0, res @ abi.ret0
			if out_c ~= 0 then
				tmp = 80
				mem32[out_c] = tmp:32
			end
			if out_r ~= 0 then
				tmp = 24
				mem32[out_r] = tmp:32
			end
			res = -1
			ret
		end

	poll_read:
		do
			let res @ abi.ret0
			res = -1
			ret
		end

	write_frame:
		do
			let res @ abi.ret0
			res = -1
			ret
		end
	end
end
