// std/os/tun_win32.asm — Layer 2: Windows L3 TUN backend (dynamic Wintun)
// Targets: `win64_x64`, `win64_a64`. Dependencies: std/abi/win32.asm only.
// Emits 0 bytes on import. Caller emits `text`, `iat`, `idt` and `rdata`.
// Loads `wintun.dll` at open() so a missing driver/DLL fails cleanly instead
// of preventing the executable from starting. Wintun packets are released on
// every read path and sent through WintunAllocateSendPacket/WintunSendPacket.

module_version 1, 0, 0

if_abi win64
	import "../abi/win32.asm" as w32
	import "tun_types.asm" as t

	_WINTUN_MIN_RING = 0x20000
	_WINTUN_MAX_RING = 0x4000000

	_E_FILE_NOT_FOUND  = w32.ERROR_FILE_NOT_FOUND
	_E_PATH_NOT_FOUND  = w32.ERROR_PATH_NOT_FOUND
	_E_ACCESS_DENIED   = w32.ERROR_ACCESS_DENIED
	_E_NOT_ENOUGH_MEM  = w32.ERROR_NOT_ENOUGH_MEMORY
	_E_HANDLE_EOF      = w32.ERROR_HANDLE_EOF
	_E_INVALID_PARAM   = w32.ERROR_INVALID_PARAMETER
	_E_BUFFER_OVERFLOW = 111
	_E_NO_MORE_ITEMS   = 259
	_E_MOD_NOT_FOUND   = 126
	_E_ALREADY_EXISTS  = w32.ERROR_ALREADY_EXISTS

	// Native slot indices in Tun.native (slot 0 = HMODULE, 1..10 = Wintun APIs).
	_N_CREATE     = 1
	_N_OPEN       = 2
	_N_CLOSE      = 3
	_N_START      = 4
	_N_END        = 5
	_N_GET_EVENT  = 6
	_N_RECEIVE    = 7
	_N_RELEASE    = 8
	_N_ALLOC_SEND = 9
	_N_SEND       = 10

	// ---- Callback contracts for Win32 / Wintun indirect calls ----

	contract iat_LoadLibraryA
		callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract iat_GetProcAddress
		callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract iat_FreeLibrary
		callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract iat_GetLastError
		callback
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract iat_WaitForSingleObject
		callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _cb1_ret
		callback
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _cb2_ret
		callback
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _cb3_ret
		callback
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	// ---- Public contracts ----

	// hydro: function open(tun: *t.Tun, cfg: *const t.TunConfig): i64
	contract open
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 704
		stack_net 0
	end

	// hydro: function close(tun: *t.Tun): i64
	contract close
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 320
		stack_net 0
	end

	// hydro: function read(tun: *t.Tun, dst: *u8, cap: usize): isize
	contract read
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 256
		stack_net 0
	end

	// hydro: function write(tun: *t.Tun, src: *const u8, len: usize): isize
	contract write
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 192
		stack_net 0
	end

	// hydro: function name(tun: *const t.Tun, dst: *u8, cap: usize): isize
	contract name
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 96
		stack_net 0
	end

	// hydro: function set_nonblock(tun: *t.Tun, enable: u32): i64
	contract set_nonblock
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 64
		stack_net 0
	end

	// hydro: function packet_family(packet: *const u8, len: usize): u32
	contract packet_family
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.t0, flags
		stack_max 0
		stack_net 0
	end

	// ---- Internal contracts ----

	contract _win_load_library
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract _win_get_proc
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract _win_free_library
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract _win_get_last_error
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 96
		stack_net 0
	end

	contract _win_wait
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract _map_window_error
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _clear_tun
		inputs    abi.arg0
		outputs   none
		clobbers  abi.t0, abi.t1, flags
		stack_max 0
		stack_net 0
	end

	contract _utf8_to_wide
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 128
		stack_net 0
	end

	contract _resolve_into
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 192
		stack_net 0
	end

	contract _release
		inputs    abi.arg0
		outputs   none
		clobbers  abi.volatile, flags
		stack_max 224
		stack_net 0
	end

	// ---- Implementation ----

	region text, align=16

	align 16
	_win_load_library:
		do
			let a0 @ abi.arg0
			let t1 @ abi.t1
			frame save abi.lr, outargs 32, align 16
				addr @t1, iat_LoadLibraryA
				t1 = mem64[t1]
				invoke_ind @t1 // advise:contract iat_LoadLibraryA
			end
			ret
		end

	align 16
	_win_get_proc:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let t1 @ abi.t1
			frame save abi.lr, outargs 32, align 16
				addr @t1, iat_GetProcAddress
				t1 = mem64[t1]
				invoke_ind @t1 // advise:contract iat_GetProcAddress
			end
			ret
		end

	align 16
	_win_free_library:
		do
			let a0 @ abi.arg0
			let t1 @ abi.t1
			frame save abi.lr, outargs 32, align 16
				addr @t1, iat_FreeLibrary
				t1 = mem64[t1]
				invoke_ind @t1 // advise:contract iat_FreeLibrary
			end
			ret
		end

	align 16
	_win_get_last_error:
		do
			let t1 @ abi.t1
			frame save abi.lr, outargs 32, align 16
				addr @t1, iat_GetLastError
				t1 = mem64[t1]
				invoke_ind @t1 // advise:contract iat_GetLastError
			end
			ret
		end

	align 16
	_win_wait:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let t1 @ abi.t1
			frame save abi.lr, outargs 32, align 16
				addr @t1, iat_WaitForSingleObject
				t1 = mem64[t1]
				invoke_ind @t1 // advise:contract iat_WaitForSingleObject
			end
			ret
		end

	align 16
	_map_window_error:
		do
			let e @ abi.arg0, rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			t1 = e
			movi @t0, _E_ACCESS_DENIED
			if t1:32 == t0:32 then
				movi @rv, t.ERR_ACCESS
				ret
			end
			movi @t0, _E_FILE_NOT_FOUND
			if t1:32 == t0:32 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			movi @t0, _E_PATH_NOT_FOUND
			if t1:32 == t0:32 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			movi @t0, _E_MOD_NOT_FOUND
			if t1:32 == t0:32 then
				movi @rv, t.ERR_NO_DEVICE
				ret
			end
			movi @t0, _E_NOT_ENOUGH_MEM
			if t1:32 == t0:32 then
				movi @rv, t.ERR_NOMEM
				ret
			end
			movi @t0, _E_INVALID_PARAM
			if t1:32 == t0:32 then
				movi @rv, t.ERR_INVAL
				ret
			end
			movi @t0, _E_ALREADY_EXISTS
			if t1:32 == t0:32 then
				movi @rv, t.ERR_STATE
				ret
			end
			movi @t0, _E_BUFFER_OVERFLOW
			if t1:32 == t0:32 then
				movi @rv, t.ERR_AGAIN
				ret
			end
			movi @t0, _E_NO_MORE_ITEMS
			if t1:32 == t0:32 then
				movi @rv, t.ERR_AGAIN
				ret
			end
			movi @rv, t.ERR_IO
			ret
		end

	align 16
	_clear_tun:
		do
			let p @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
			if p == 0 then
				ret
			end
			t0 = 0
			t1 = 0
			while t0 <u t.Tun.SIZE do
				mem64[p + t0] = t1
				t0 += 8
			end
			ret
		end

	// Convert UTF-8 bytes to NUL-terminated UTF-16LE. `cap` is the total u16
	// slot capacity including the trailing NUL. Returns code units or ERR_*.
	align 16
	_utf8_to_wide:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let src @ abi.s0, len @ abi.s1, dst @ abi.s2, cap @ abi.s3, count @ abi.s4
			frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(i: u64, cp: u64), align 16
				src = a0
				len = a1
				dst = a2
				cap = a3
				count = 0
				if dst == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				if src == 0 then
					if len ~= 0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
				end
				t0 = 0
				mem64[stack + frame.i] = t0
				.loop_in:
				t0 = mem64[stack + frame.i]
				if t0 >=u len then
					goto .loop_done
				end
				t0 = mem8[src + t0]
				if t0:32 <u 0x80 then
					mem64[stack + frame.cp] = t0
					t0 = mem64[stack + frame.i]
					t0 += 1
					mem64[stack + frame.i] = t0
					goto .encoded
				end
				if t0:32 >=u 0xC2 then
					if t0:32 <=u 0xDF then
						t1 = len
						a0 = mem64[stack + frame.i]
						t1 -= a0
						if t1 <u 2 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t0 &= 0x1F
						t0 <<= 6
						mem64[stack + frame.cp] = t0
						t1 = mem64[stack + frame.i]
						t1 += 1
						t0 = mem8[src + t1]
						if t0:32 <u 0x80 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t0:32 >u 0xBF then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t0 &= 0x3F
						t1 = mem64[stack + frame.cp]
						t1 |= t0
						mem64[stack + frame.cp] = t1
						t0 = mem64[stack + frame.i]
						t0 += 2
						mem64[stack + frame.i] = t0
						goto .encoded
					end
				end
				if t0:32 >=u 0xE0 then
					if t0:32 <=u 0xEF then
						t1 = len
						a0 = mem64[stack + frame.i]
						t1 -= a0
						if t1 <u 3 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t1 = mem64[stack + frame.i]
						t1 += 1
						t1 = mem8[src + t1]
						if t1:32 <u 0x80 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t1:32 >u 0xBF then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t0:32 == 0xE0 then
							if t1:32 <u 0xA0 then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
						end
						if t0:32 == 0xED then
							if t1:32 >=u 0xA0 then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
						end
						t0 &= 0x0F
						t0 <<= 12
						mem64[stack + frame.cp] = t0
						t1 &= 0x3F
						t1 <<= 6
						t0 = mem64[stack + frame.cp]
						t0 |= t1
						mem64[stack + frame.cp] = t0
						t1 = mem64[stack + frame.i]
						t1 += 2
						t1 = mem8[src + t1]
						if t1:32 <u 0x80 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t1:32 >u 0xBF then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t1 &= 0x3F
						t0 = mem64[stack + frame.cp]
						t0 |= t1
						mem64[stack + frame.cp] = t0
						t0 = mem64[stack + frame.i]
						t0 += 3
						mem64[stack + frame.i] = t0
						goto .encoded
					end
				end
				if t0:32 >=u 0xF0 then
					if t0:32 <=u 0xF4 then
						t1 = len
						a0 = mem64[stack + frame.i]
						t1 -= a0
						if t1 <u 4 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t1 = mem64[stack + frame.i]
						t1 += 1
						t1 = mem8[src + t1]
						if t1:32 <u 0x80 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t1:32 >u 0xBF then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t0:32 == 0xF0 then
							if t1:32 <u 0x90 then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
						end
						if t0:32 == 0xF4 then
							if t1:32 >u 0x8F then
								movi @rv, t.ERR_INVAL
								goto .ret
							end
						end
						t0 &= 0x07
						t0 <<= 18
						mem64[stack + frame.cp] = t0
						t1 &= 0x3F
						t1 <<= 12
						t0 = mem64[stack + frame.cp]
						t0 |= t1
						mem64[stack + frame.cp] = t0
						t1 = mem64[stack + frame.i]
						t1 += 2
						t1 = mem8[src + t1]
						if t1:32 <u 0x80 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t1:32 >u 0xBF then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t1 &= 0x3F
						t1 <<= 6
						t0 = mem64[stack + frame.cp]
						t0 |= t1
						mem64[stack + frame.cp] = t0
						t1 = mem64[stack + frame.i]
						t1 += 3
						t1 = mem8[src + t1]
						if t1:32 <u 0x80 then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						if t1:32 >u 0xBF then
							movi @rv, t.ERR_INVAL
							goto .ret
						end
						t1 &= 0x3F
						t0 = mem64[stack + frame.cp]
						t0 |= t1
						mem64[stack + frame.cp] = t0
						t0 = mem64[stack + frame.i]
						t0 += 4
						mem64[stack + frame.i] = t0
						goto .encoded
					end
				end
				movi @rv, t.ERR_INVAL
				goto .ret
				.encoded:
				t0 = mem64[stack + frame.cp]
				movi @t1, 0x10000
				if t0 <u t1 then
					t1 = count
					t1 += 1
					if t1 >=u cap then
						movi @rv, t.ERR_RANGE
						goto .ret
					end
					t1 = count
					t1 <<= 1
					mem16[dst + t1] = t0:32
					count += 1
				else
					t1 = count
					t1 += 2
					if t1 >=u cap then
						movi @rv, t.ERR_RANGE
						goto .ret
					end
					mem64[stack + frame.cp] = t0
					movi @t1, 0x10000
					t0 -= t1
					t1 = t0
					t1 >>= 10
					movi @t0, 0xD800
					t1 += t0
					t0 = count
					t0 <<= 1
					mem16[dst + t0] = t1:32
					t1 = mem64[stack + frame.cp]
					movi @t0, 0x10000
					t1 -= t0
					t1 &= 0x3FF
					movi @t0, 0xDC00
					t1 += t0
					t0 = count
					t0 <<= 1
					t0 += 2
					mem16[dst + t0] = t1:32
					count += 2
				end
				goto .loop_in
				.loop_done:
				t0 = count
				t0 <<= 1
				t1 = 0
				mem16[dst + t0] = t1:32
				rv = count
				.ret:
			end
			ret
		end

	align 16
	_resolve_into:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0
			let tun @ abi.s0, idx @ abi.s1, fn @ abi.s2
			frame save abi.lr, abi.s0, abi.s1, abi.s2, outargs 32, align 16
				tun = a0
				idx = a2
				a0 = mem64[tun + t.Tun.native]
				invoke _win_get_proc
				if rv == 0 then
					goto .ret
				end
				fn = rv
				t0 = idx
				t0 <<= 3
				a0 = tun
				a0 += t.Tun.native
				a0 += t0
				mem64[a0] = fn
				rv = fn
				.ret:
			end
			ret
		end

	align 16
	_release:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, session @ abi.s1, adapter @ abi.s2, module @ abi.s3
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, outargs 32, align 16
				if a0 == 0 then
					goto .ret
				end
				tun = a0
				session = mem64[tun + t.Tun.session]
				if session ~= 0 then
					t1 = mem64[tun + t.Tun.native + 40]
					if t1 ~= 0 then
						a0 = session
						invoke_ind @t1 // advise:contract _cb1_ret
					end
					t0 = 0
					mem64[tun + t.Tun.session] = t0
				end
				adapter = mem64[tun + t.Tun.handle]
				if adapter ~= 0 then
					t1 = mem64[tun + t.Tun.native + 24]
					if t1 ~= 0 then
						a0 = adapter
						invoke_ind @t1 // advise:contract _cb1_ret
					end
					t0 = 0
					mem64[tun + t.Tun.handle] = t0
				end
				module = mem64[tun + t.Tun.native]
				if module ~= 0 then
					a0 = module
					invoke _win_free_library
					t0 = 0
					mem64[tun + t.Tun.native] = t0
				end
				t0 = 0
				mem64[tun + t.Tun.event] = t0
				.ret:
			end
			ret
		end

	align 16
	open:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, cfg @ abi.s1, cap @ abi.s2, status @ abi.s3
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, outargs 32, locals(w_name: u16[64], w_type: u16[64]), align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 == t1 then
					movi @rv, t.ERR_STATE
					goto .ret
				end
				a0 = tun
				invoke _clear_tun

				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				cfg = a1

				t0 = mem32[cfg + t.TunConfig.flags]
				t1 = t0
				t1 &= t.TUN_NONBLOCK
				if t1 ~= t0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end

				t0 = mem32[cfg + t.TunConfig.name_len]
				if t0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				movi @t1, t.TUN_NAME_MAX
				if t0 >u t1 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				a0 = mem64[cfg + t.TunConfig.name]
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				a1 = t0
				addr_stack @a2, frame.w_name
				a3 = 64
				invoke _utf8_to_wide
				if rv <s 0 then
					goto .ret
				end

				t0 = mem32[cfg + t.TunConfig.tunnel_type_len]
				if t0 == 0 then
					addr.near @a0, _s_default_tunnel
					a1 = 8
				else
					movi @t1, t.TUN_NAME_MAX
					if t0 >u t1 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					a0 = mem64[cfg + t.TunConfig.tunnel_type]
					if a0 == 0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					a1 = t0
				end
				addr_stack @a2, frame.w_type
				a3 = 64
				invoke _utf8_to_wide
				if rv <s 0 then
					goto .ret
				end

				cap = mem32[cfg + t.TunConfig.ring_capacity]
				if cap == 0 then
					movi @cap, t.TUN_DEFAULT_RING
				else
					movi @t0, _WINTUN_MIN_RING
					if cap <u t0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					movi @t0, _WINTUN_MAX_RING
					if cap >u t0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
					t0 = cap
					t0 -= 1
					t1 = cap
					t1 &= t0
					if t1 ~= 0 then
						movi @rv, t.ERR_INVAL
						goto .ret
					end
				end

				addr.near @a0, _s_wintun_dll
				invoke _win_load_library
				if rv == 0 then
					invoke _win_get_last_error
					a0 := rv
					invoke _map_window_error
					goto .ret
				end
				mem64[tun + t.Tun.native] = rv

				a0 = tun
				addr.near @a1, _s_fn_create
				a2 = _N_CREATE
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_open
				a2 = _N_OPEN
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_close
				a2 = _N_CLOSE
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_start
				a2 = _N_START
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_end
				a2 = _N_END
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_get_event
				a2 = _N_GET_EVENT
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_receive
				a2 = _N_RECEIVE
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_release
				a2 = _N_RELEASE
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_alloc_send
				a2 = _N_ALLOC_SEND
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end
				a0 = tun
				addr.near @a1, _s_fn_send
				a2 = _N_SEND
				invoke _resolve_into
				if rv == 0 then
					movi @status, t.ERR_UNSUPPORTED
					goto .release_fail
				end

				// Prefer an existing adapter; create it when absent.
				addr_stack @a0, frame.w_name
				t1 = mem64[tun + t.Tun.native + 16]
				invoke_ind @t1 // advise:contract _cb1_ret
				if rv == 0 then
					addr_stack @a0, frame.w_name
					addr_stack @a1, frame.w_type
					a2 = 0
					t1 = mem64[tun + t.Tun.native + 8]
					invoke_ind @t1 // advise:contract _cb3_ret
					if rv == 0 then
						invoke _win_get_last_error
						a0 := rv
						invoke _map_window_error
						status = rv
						goto .release_fail
					end
				end
				mem64[tun + t.Tun.handle] = rv

				a0 = mem64[tun + t.Tun.handle]
				a1 = cap
				t1 = mem64[tun + t.Tun.native + 32]
				invoke_ind @t1 // advise:contract _cb2_ret
				if rv == 0 then
					invoke _win_get_last_error
					a0 := rv
					invoke _map_window_error
					status = rv
					goto .release_fail
				end
				mem64[tun + t.Tun.session] = rv

				a0 = mem64[tun + t.Tun.session]
				t1 = mem64[tun + t.Tun.native + 48]
				invoke_ind @t1 // advise:contract _cb1_ret
				if rv == 0 then
					movi @status, t.ERR_IO
					goto .release_fail
				end
				mem64[tun + t.Tun.event] = rv

				t0 = mem32[cfg + t.TunConfig.name_len]
				a2 = mem64[cfg + t.TunConfig.name]
				a0 = tun
				a0 += t.Tun.name
				t1 = 0
				while t1 <u t0 do
					a1 = mem8[a2 + t1]
					mem8[a0 + t1] = a1:32
					t1 += 1
				end

				t0 = mem32[cfg + t.TunConfig.flags]
				mem32[tun + t.Tun.flags] = t0:32
				movi @t0, t.BACKEND_WINTUN
				mem32[tun + t.Tun.backend] = t0:32
				movi @t0, t.STATE_OPEN
				mem32[tun + t.Tun.state] = t0:32
				movi @rv, t.OK
				goto .ret
				.release_fail:
				a0 = tun
				invoke _release
				a0 = tun
				invoke _clear_tun
				rv = status
				.ret:
			end
			ret
		end

	align 16
	close:
		do
			let a0 @ abi.arg0
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0
			frame save abi.lr, abi.s0, outargs 32, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				if t0 == t.STATE_CLOSED then
					movi @rv, t.OK
					goto .ret
				end
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				a0 = tun
				invoke _release
				a0 = tun
				invoke _clear_tun
				movi @rv, t.OK
				.ret:
			end
			ret
		end

	align 16
	read:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, dst @ abi.s1, cap @ abi.s2, packet @ abi.s3, size @ abi.s4
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, outargs 32, locals(size_out: u32), align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				if a2 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				dst = a1
				cap = a2
				.recv_loop:
				t0 = 0
				mem32[stack + frame.size_out] = t0:32
				a0 = mem64[tun + t.Tun.session]
				addr_stack @a1, frame.size_out
				t1 = mem64[tun + t.Tun.native + 56]
				invoke_ind @t1 // advise:contract _cb2_ret
				if rv ~= 0 then
					packet = rv
					size = mem32[stack + frame.size_out]
					if size >u cap then
						a0 = mem64[tun + t.Tun.session]
						a1 = packet
						t1 = mem64[tun + t.Tun.native + 64]
						invoke_ind @t1 // advise:contract _cb2_ret
						movi @rv, t.ERR_RANGE
						goto .ret
					end
					t0 = 0
					while t0 <u size do
						t1 = mem8[packet + t0]
						mem8[dst + t0] = t1:32
						t0 += 1
					end
					a0 = mem64[tun + t.Tun.session]
					a1 = packet
					t1 = mem64[tun + t.Tun.native + 64]
					invoke_ind @t1 // advise:contract _cb2_ret
					rv = size
					goto .ret
				end
				invoke _win_get_last_error
				movi @t0, _E_NO_MORE_ITEMS
				if rv:32 == t0:32 then // DWORD return: upper 32 bits are undefined
					t0 = mem32[tun + t.Tun.flags]
					t0 &= t.TUN_NONBLOCK
					if t0 ~= 0 then
						movi @rv, t.ERR_AGAIN
						goto .ret
					end
					a0 = mem64[tun + t.Tun.event]
					movi @a1, 0xffffffff
					invoke _win_wait
					if rv == 0 then
						goto .recv_loop
					end
					movi @rv, t.ERR_IO
					goto .ret
				end
				movi @t0, _E_HANDLE_EOF
				if rv:32 == t0:32 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				a0 := rv
				invoke _map_window_error
				.ret:
			end
			ret
		end

	align 16
	write:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, src @ abi.s1, len @ abi.s2, packet @ abi.s3
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, outargs 32, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				if a2 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				movi @t0, t.TUN_MAX_PACKET
				if a2 >u t0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				src = a1
				len = a2

				a0 = mem64[tun + t.Tun.session]
				a1 = len
				t1 = mem64[tun + t.Tun.native + 72]
				invoke_ind @t1 // advise:contract _cb2_ret
				if rv == 0 then
					invoke _win_get_last_error
					movi @t0, _E_BUFFER_OVERFLOW
					if rv:32 == t0:32 then // DWORD return: upper 32 bits are undefined
						movi @rv, t.ERR_AGAIN
						goto .ret
					end
					movi @t0, _E_HANDLE_EOF
					if rv:32 == t0:32 then
						movi @rv, t.ERR_CLOSED
						goto .ret
					end
					a0 := rv
					invoke _map_window_error
					goto .ret
				end
				packet = rv
				t0 = 0
				while t0 <u len do
					t1 = mem8[src + t0]
					mem8[packet + t0] = t1:32
					t0 += 1
				end
				a0 = mem64[tun + t.Tun.session]
				a1 = packet
				t1 = mem64[tun + t.Tun.native + 80]
				invoke_ind @t1 // advise:contract _cb2_ret
				rv = len
				.ret:
			end
			ret
		end

	align 16
	name:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, dst @ abi.s1, cap @ abi.s2, namelen @ abi.s3
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				if a1 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				dst = a1
				cap = a2
				a3 = tun
				a3 += t.Tun.name
				namelen = 0
				while namelen <u t.TUN_NAME_MAX do
					t0 = mem8[a3 + namelen]
					if t0:32 == 0 then
						break
					end
					namelen += 1
				end
				t0 = namelen
				t0 += 1
				if cap <u t0 then
					movi @rv, t.ERR_RANGE
					goto .ret
				end
				t0 = 0
				while t0 <u namelen do
					t1 = mem8[a3 + t0]
					mem8[dst + t0] = t1:32
					t0 += 1
				end
				t1 = 0
				mem8[dst + namelen] = t1:32
				rv = namelen
				.ret:
			end
			ret
		end

	align 16
	set_nonblock:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1
			let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
			let tun @ abi.s0, en @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				if a0 == 0 then
					movi @rv, t.ERR_INVAL
					goto .ret
				end
				tun = a0
				t0 = mem32[tun + t.Tun.state]
				movi @t1, t.STATE_OPEN
				if t0 ~= t1 then
					movi @rv, t.ERR_CLOSED
					goto .ret
				end
				en:32 = a1:32
				t0 = mem32[tun + t.Tun.flags]
				if en ~= 0 then
					t0 |= t.TUN_NONBLOCK
				else
					movi @t1, ~t.TUN_NONBLOCK
					t0 &= t1
				end
				mem32[tun + t.Tun.flags] = t0:32
				movi @rv, t.OK
				.ret:
			end
			ret
		end

	align 16
	packet_family:
		do
			let p @ abi.arg0, n @ abi.arg1, rv @ abi.ret0, t0 @ abi.t0
			if p == 0 then
				movi @rv, 0
				ret
			end
			if n == 0 then
				movi @rv, 0
				ret
			end
			t0 = mem8[p]
			t0 >>= 4
			if t0:32 == 4 then
				if n <u 20 then
					movi @rv, 0
					ret
				end
				movi @rv, t.TUN_IPV4
				ret
			end
			if t0:32 == 6 then
				if n <u 40 then
					movi @rv, 0
					ret
				end
				movi @rv, t.TUN_IPV6
				ret
			end
			movi @rv, 0
			ret
		end

	end

	dll_import k32, "KERNEL32.dll"
		LoadLibraryA
		GetProcAddress
		FreeLibrary
		GetLastError
		WaitForSingleObject
	end

	region iat, align=8
		emit k32_iat
	end

	region idt, align=4
		emit k32_idt
	end

	region rdata, align=8
		emit k32_rdata
	_s_wintun_dll:       cstr "wintun.dll"
	_s_default_tunnel:   cstr "Sapphire"
	_s_fn_create:        cstr "WintunCreateAdapter"
	_s_fn_open:          cstr "WintunOpenAdapter"
	_s_fn_close:         cstr "WintunCloseAdapter"
	_s_fn_start:         cstr "WintunStartSession"
	_s_fn_end:           cstr "WintunEndSession"
	_s_fn_get_event:     cstr "WintunGetReadWaitEvent"
	_s_fn_receive:       cstr "WintunReceivePacket"
	_s_fn_release:       cstr "WintunReleaseReceivePacket"
	_s_fn_alloc_send:    cstr "WintunAllocateSendPacket"
	_s_fn_send:          cstr "WintunSendPacket"
	end
end
