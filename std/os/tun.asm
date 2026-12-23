// std/os/tun.asm — Layer 2: Unified Cross-OS L3 TUN Facade (Linux / Darwin utun / Windows Wintun)
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `darwin_x64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)       -> std/os/tun_linux.asm (/dev/net/tun + TUNSETIFF)
//   - macOS  (`darwin_a64`, `darwin_x64`)  -> std/os/tun_darwin.asm (SYSPROTO_CONTROL utun)
//   - Win64  (`win64_x64`, `win64_a64`)    -> std/os/tun_win32.asm (dynamic wintun.dll)
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// `emit tun.text` is self-contained per platform (no std/ dependencies beyond
// `std/abi/*` constants). Packet I/O presents raw IPv4/IPv6 packets on every
// backend: Linux uses IFF_TUN|IFF_NO_PI, Darwin adds/strips the 4-byte utun
// address-family header internally, and Windows uses Wintun's L3 rings.
//
// Public API (<= 4 GP args, portable across all 6 ABIs):
//   open(tun: *Tun, cfg: *const TunConfig)       -> i64 (OK or negative ERR_*)
//   close(tun: *Tun)                             -> i64 (OK or ERR_*; idempotent)
//   read(tun: *Tun, dst: *u8, cap: usize)        -> isize (packet bytes or ERR_*)
//   write(tun: *Tun, src: *const u8, len: usize) -> isize (packet bytes or ERR_*)
//   name(tun: *const Tun, dst: *u8, cap: usize)  -> isize (length excluding NUL or ERR_*)
//   set_nonblock(tun: *Tun, enable: u32)         -> i64 (OK or ERR_*)
//   packet_family(packet: *const u8, len: usize) -> u32 (TUN_IPV4, TUN_IPV6 or 0)
//
// Lifetime: open rejects an already-open Tun with ERR_STATE and never leaks a
// partially opened OS handle; close is idempotent and clears the handle; any
// read/write/name/set_nonblock on a closed or invalid handle fails closed.

module_version 1, 0, 0

import "tun_types.asm" as types

alias OK              = types.OK
alias ERR_IO          = types.ERR_IO
alias ERR_CLOSED      = types.ERR_CLOSED
alias ERR_AGAIN       = types.ERR_AGAIN
alias ERR_NOMEM       = types.ERR_NOMEM
alias ERR_ACCESS      = types.ERR_ACCESS
alias ERR_STATE       = types.ERR_STATE
alias ERR_NO_DEVICE   = types.ERR_NO_DEVICE
alias ERR_INVAL       = types.ERR_INVAL
alias ERR_RANGE       = types.ERR_RANGE
alias ERR_UNSUPPORTED = types.ERR_UNSUPPORTED

alias STATE_CLOSED = types.STATE_CLOSED
alias STATE_OPEN   = types.STATE_OPEN

alias BACKEND_LINUX  = types.BACKEND_LINUX
alias BACKEND_DARWIN = types.BACKEND_DARWIN
alias BACKEND_WINTUN = types.BACKEND_WINTUN

alias TUN_NONBLOCK     = types.TUN_NONBLOCK // advise:ignore prefix-stutter
alias TUN_NAME_MAX     = types.TUN_NAME_MAX // advise:ignore prefix-stutter
alias TUN_MAX_PACKET   = types.TUN_MAX_PACKET // advise:ignore prefix-stutter
alias TUN_DEFAULT_RING = types.TUN_DEFAULT_RING // advise:ignore prefix-stutter
alias TUN_IPV4         = types.TUN_IPV4 // advise:ignore prefix-stutter
alias TUN_IPV6         = types.TUN_IPV6 // advise:ignore prefix-stutter

alias TunConfig = types.TunConfig
alias Tun = types.Tun

if_abi linux
	import "tun_linux.asm" as impl

	alias open          = impl.open
	alias close         = impl.close
	alias read          = impl.read
	alias write         = impl.write
	alias name          = impl.name
	alias set_nonblock  = impl.set_nonblock
	alias packet_family = impl.packet_family

	region text, align=16
		emit impl.text
	end
elseif_abi darwin
	import "tun_darwin.asm" as impl

	alias open          = impl.open
	alias close         = impl.close
	alias read          = impl.read
	alias write         = impl.write
	alias name          = impl.name
	alias set_nonblock  = impl.set_nonblock
	alias packet_family = impl.packet_family

	region text, align=16
		emit impl.text
	end
elseif_abi win64
	import "tun_win32.asm" as impl

	alias open          = impl.open
	alias close         = impl.close
	alias read          = impl.read
	alias write         = impl.write
	alias name          = impl.name
	alias set_nonblock  = impl.set_nonblock
	alias packet_family = impl.packet_family

	region text, align=16
		emit impl.text
	end

	region iat, align=8
		emit impl.iat
	end

	region idt, align=4
		emit impl.idt
	end

	region rdata, align=8
		emit impl.rdata
	end
end
