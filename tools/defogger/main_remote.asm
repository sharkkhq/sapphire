// tools/defogger/main_remote.asm — Portable Remote & Offline Defogger Host Binary
// Targets: sysv_x64 (Linux ELF64), aapcs64 (Linux ELF64), darwin_a64 (macOS ARM64 Mach-O).
// Zero libc, zero PT_INTERP/DT_NEEDED. Gates Linux-only ptrace/KFD local backends cleanly.
// Provides: non-GPU KHD hardware register decoding, EVT_MMIO/EVT_DMA/EVT_PCIE_TLP decoding,
// PCAP/PCAPNG L2-L4 packet inspection & KTR->PCAP export, DMA/descriptor ring inspection
// (VirtIO, Intel/Realtek NIC, NVMe SQ/CQ, xHCI TRB), and portable QEMU RSP / KDP transport.

if_abi darwin_a64
	org 0x100000000
	import "std/macho64_exe.asm" as mo_exe
	import "std/abi/darwin.asm" as dsys
else
	org 0x400000
	import "std/elf64_exe.asm" as elf_exe
	import "std/abi/linux.asm" as lsys
	import "std/os/linux.asm" as linux
	import "std/net/http.asm" as http
	import "std/net/dns.asm" as dns
end

import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/io.asm" as io
import "std/os/fs.asm" as osfs
import "std/os/net.asm" as net
import "std/os/time.asm" as ostime
import "std/net/checksum.asm" as csum
import "std/net/ip.asm" as ip
import "std/net/pcap.asm" as pcap
import "std/net/wire.asm" as wire

import "defogger/api/event.asm" as ev
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup_portable.asm" as klook
import "defogger/descriptions/hw_regs.asm" as hwkhd
import "defogger/decode/hw_events.asm" as hwe
import "defogger/decode/pcap_inspect.asm" as pcap_ins
import "defogger/decode/ring_inspect.asm" as ring_ins

if_abi darwin_a64
	SA_FAM_WORD = 0x0210
else
	SA_FAM_WORD = 2
end

// ---- Executable Header ----
if_abi darwin_a64
	emit mo_exe.hdr_minimal_bss(entry=_start, file_end=file_end, bss_size=bss_end - bss_start, uuid0=0x676f6664, uuid1=0x6d657267, uuid2=0x3436616f, uuid3=0x31313123)
else
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)
end

// ---- Entry Point ----
align 16
_start:
	if_abi darwin_a64
		bl remote_main
		mov x16, dsys.SYS_EXIT
		svc 0x80
		brk 0
	elseif_arch aarch64
		ldr x0, [sp]
		add x1, sp, 8
		bl remote_main
		mov x8, lsys.SYS_EXIT_GROUP
		svc 0
		brk 0
	elseif_arch x86
		mov rdi, qword [rsp]
		lea rsi, [rsp + 8]
		and rsp, -16
		call remote_main
		mov rdi, rax
		mov eax, lsys.SYS_EXIT_GROUP
		syscall
		ud2
	end

// ============================================================================
// Contracts
// ============================================================================

contract remote_main
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract _parse_num
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract _parse_host_ipv4
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end

contract _cmd_hw
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 384
	stack_net 0
end

contract _cmd_mmio
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

contract _cmd_dma
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

contract _cmd_pcie
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 416
	stack_net 0
end

contract _cmd_events
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _cmd_pcap
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 832
	stack_net 0
end

contract _cmd_pcap_export
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _cmd_ring
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

contract _cmd_rsp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

contract _cmd_kdp
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 320
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

align 16

// _parse_num(zstr=arg0) -> (ret0=val, ret1=ok)
// Parses hex ("0x..." / "0X...") or unsigned decimal.
_parse_num:
	do
		let cur @ abi.arg0, acc @ abi.arg1, byte_val @ abi.arg2, d @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		if cur == 0 then
			rv0 = 0
			rv1 = 0
			ret
		end
		byte_val = mem8[cur]
		if byte_val == 0 then
			rv0 = 0
			rv1 = 0
			ret
		end

		acc = 0
		if byte_val == 48 then              // '0'
			t0 = mem8[cur + 1]
			if t0 == 120 then               // 'x'
				cur += 2
				goto .hex_lp
			end
			if t0 == 88 then                // 'X'
				cur += 2
				goto .hex_lp
			end
		end

		.dec_lp:
		byte_val = mem8[cur]
		if byte_val == 0 then
			rv0 := acc
			rv1 = 1
			ret
		end
		if byte_val <u 48 then
			rv0 = 0
			rv1 = 0
			ret
		end
		if byte_val >u 57 then
			rv0 = 0
			rv1 = 0
			ret
		end
		t0 = 10
		acc *= t0
		d = byte_val
		d -= 48
		acc += d
		cur += 1
		goto .dec_lp

		.hex_lp:
		byte_val = mem8[cur]
		if byte_val == 0 then
			rv0 := acc
			rv1 = 1
			ret
		end
		if byte_val >=u 48 then
			if byte_val <=u 57 then
				d = byte_val
				d -= 48
				goto .hex_add
			end
		end
		if byte_val >=u 97 then
			if byte_val <=u 102 then
				d = byte_val
				d -= 87
				goto .hex_add
			end
		end
		if byte_val >=u 65 then
			if byte_val <=u 70 then
				d = byte_val
				d -= 55
				goto .hex_add
			end
		end
		rv0 = 0
		rv1 = 0
		ret
		.hex_add:
		acc <<= 4
		acc |= d
		cur += 1
		goto .hex_lp
	end

// _parse_host_ipv4(zstr=arg0) -> (ret0=ipv4_be, ret1=ok)
// Accepts "localhost" (127.0.0.1) or dotted-quad IPv4 via std/net/ip.asm:parse_ipv4.
_parse_host_ipv4:
	do
		let host @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.lr, locals(out_ip: u64), align 16
			host := a0
			if host == 0 then
				rv0 = 0
				rv1 = 0
				goto .done
			end
			a0 := host
			addr.near @a1, s_localhost
			invoke str.eq
			if rv0 ~= 0 then
				movi @rv0, 0x0100007f
				rv1 = 1
				goto .done
			end
			a0 := host
			invoke str.len
			a1 := rv0
			a0 := host
			addr_stack @a2, frame.out_ip
			invoke ip.parse_ipv4
			if rv0 == 0 then
				rv0 = 0
				rv1 = 0
				goto .done
			end
			rv0:32 = mem32[stack + frame.out_ip]
			rv1 = 1
			.done:
		end
		ret
	end

// remote_main(argc=arg0, argv=arg1) -> ret0=exit_code
remote_main:
	do
		let argc @ abi.s0, argv @ abi.s1, bw @ abi.s2, sub @ abi.s3, rc @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(writer: io.BufWriter, tmp: u8[32]), align 16
			argc := a0
			argv := a1
			addr_stack @bw, frame.writer
			a0 := bw
			a1 = 1                          // STDOUT
			addr.near @a2, g_io_buf
			a3 = 4096
			invoke io.writer_init

			// Self-check embedded KHD image
			addr.near @a0, hwkhd.image
			movi @a1, hwkhd.image_end - hwkhd.image
			invoke klook.validate
			if rv ~= khd.OK then
				a0 := bw
				addr.near @a1, s_err_khd
				invoke io.writer_write_cstr
				rc = 3
				goto .flush_exit
			end

			if argc <u 2 then
				a0 := bw
				addr.near @a1, s_usage
				invoke io.writer_write_cstr
				rc = 0
				goto .flush_exit
			end

			sub = mem64[argv + 8]           // argv[1]

			// Check help flags
			a0 := sub
			addr.near @a1, s_opt_h
			invoke str.eq
			if rv ~= 0 then
				goto .do_help
			end
			a0 := sub
			addr.near @a1, s_opt_help
			invoke str.eq
			if rv ~= 0 then
				goto .do_help
			end
			a0 := sub
			addr.near @a1, s_cmd_help
			invoke str.eq
			if rv ~= 0 then
				goto .do_help
			end

			// Subcommand dispatch
			a0 := sub
			addr.near @a1, s_cmd_hw
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_hw
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_mmio
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_mmio
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_dma
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_dma
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_pcie
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_pcie
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_events
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_events
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_pcap
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_pcap
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_pcap_exp
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_pcap_export
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_ring
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_ring
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_rsp
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_rsp
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_kdp
			invoke str.eq
			if rv ~= 0 then
				a0 := bw
				a1 := argc
				a2 := argv
				invoke _cmd_kdp
				rc := rv
				goto .flush_exit
			end

			a0 := sub
			addr.near @a1, s_cmd_time
			invoke str.eq
			if rv ~= 0 then
				invoke ostime.clock_monotonic_ns
				a2 := rv
				addr_stack @a0, frame.tmp
				a1 = 32
				invoke fmt.u64_dec
				a2 := rv
				a0 := bw
				addr_stack @a1, frame.tmp
				invoke io.writer_write
				a0 := bw
				addr.near @a1, s_nl
				invoke io.writer_write_cstr
				rc = 0
				goto .flush_exit
			end

			// Gate Linux-only ptrace / KFD backends cleanly
			a0 := sub
			addr.near @a1, s_cmd_ptrace
			invoke str.eq
			if rv ~= 0 then
				goto .do_gated
			end
			a0 := sub
			addr.near @a1, s_cmd_kfd
			invoke str.eq
			if rv ~= 0 then
				goto .do_gated
			end

			a0 := bw
			addr.near @a1, s_err_cmd
			invoke io.writer_write_cstr
			a0 := bw
			a1 := sub
			invoke io.writer_write_cstr
			a0 := bw
			addr.near @a1, s_nl
			invoke io.writer_write_cstr
			rc = 2
			goto .flush_exit

			.do_gated:
			a0 := bw
			addr.near @a1, s_err_gated
			invoke io.writer_write_cstr
			rc = 1
			goto .flush_exit

			.do_help:
			a0 := bw
			addr.near @a1, s_usage
			invoke io.writer_write_cstr
			rc = 0

			.flush_exit:
			a0 := bw
			invoke io.writer_flush
			rv := rc
		end
		ret
	end

// _cmd_hw(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: hw list | hw <space> <offset|name> [value]
_cmd_hw:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2, sp_id @ abi.s3, reg @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5
		let t0 @ abi.t0, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(val: u64, has_val: u64, rem: u64, cur: u64), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 3 then
				a0 := bw
				addr.near @a1, s_use_hw
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			// hw list
			a0 = mem64[argv + 16]
			addr.near @a1, s_list
			invoke str.eq
			if rv ~= 0 then
				addr.near @a0, hwkhd.image
				a1 = khd.KIND_SPACE
				invoke klook.find_section
				if rv == 0 then
					rv = 1
					goto .done
				end
				t0:32 = mem32[rv + khd.KhdDirEntry.count]
				mem64[stack + frame.rem] = t0
				t0:32 = mem32[rv + khd.KhdDirEntry.offset]
				addr.near @a0, hwkhd.image
				a0 += t0
				mem64[stack + frame.cur] = a0
				.sp_lp:
				t0 = mem64[stack + frame.rem]
				if t0 == 0 then
					rv = 0
					goto .done
				end
				a1 = mem64[stack + frame.cur]
				a1:32 = mem32[a1 + khd.KhdSpace.name_off]
				addr.near @a0, hwkhd.image
				invoke klook.str_ptr
				if rv ~= 0 then
					a1 := rv
					a0 := bw
					invoke io.writer_write_cstr
					a0 := bw
					addr.near @a1, s_nl
					invoke io.writer_write_cstr
				end
				t0 = mem64[stack + frame.cur]
				t0 += khd.KhdSpace.SIZE
				mem64[stack + frame.cur] = t0
				t0 = mem64[stack + frame.rem]
				t0 -= 1
				mem64[stack + frame.rem] = t0
				goto .sp_lp
			end

			if argc <u 4 then
				a0 := bw
				addr.near @a1, s_use_hw
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			// Lookup space by name
			a0 = mem64[argv + 16]
			invoke str.len
			a2 := rv
			addr.near @a0, hwkhd.image
			a1 = mem64[argv + 16]
			invoke klook.find_space_by_name
			if rv == 0 then
				a0 := bw
				addr.near @a1, s_err_space
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			sp_id:32 = mem32[rv + khd.KhdSpace.space_id]

			// Parse argv[3] as offset or register name
			a0 = mem64[argv + 24]
			invoke _parse_num
			if rv1 ~= 0 then
				a2 := rv
				addr.near @a0, hwkhd.image
				a1 := sp_id
				movi @a3, khd.GEN_ALL
				invoke klook.find_reg
				reg := rv
			else
				a0 = mem64[argv + 24]
				invoke str.len
				a3 := rv
				addr.near @a0, hwkhd.image
				a1 := sp_id
				a2 = mem64[argv + 24]
				invoke klook.find_reg_by_name
				reg := rv
			end

			if reg == 0 then
				a0 := bw
				addr.near @a1, s_err_reg
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end

			t0 = 0
			mem64[stack + frame.val] = t0
			mem64[stack + frame.has_val] = t0
			if argc >=u 5 then
				a0 = mem64[argv + 32]
				invoke _parse_num
				if rv1 ~= 0 then
					mem64[stack + frame.val] = rv
					t0 = 1
					mem64[stack + frame.has_val] = t0
				end
			end

			addr.near @a0, hwkhd.image
			a1 := reg
			a2 = mem64[stack + frame.val]
			a3 = mem64[stack + frame.has_val]
			addr.near @a4, g_out_buf
			movi @a5, 65536
			invoke hwe.format_reg
			a2 := rv
			a0 := bw
			addr.near @a1, g_out_buf
			invoke io.writer_write
			rv = 0
			.done:
		end
		ret
	end

// _cmd_mmio(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: mmio <space> <R|W> <width> <offset> <value>
_cmd_mmio:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2, sp_id @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, locals(ke: ev.KtrEvent, width: u64), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 7 then
				a0 := bw
				addr.near @a1, s_use_mmio
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			addr_stack @a0, frame.ke
			a1 = ev.KtrEvent.SIZE
			invoke mem.zero

			// Space
			a0 = mem64[argv + 16]
			invoke str.len
			a2 := rv
			addr.near @a0, hwkhd.image
			a1 = mem64[argv + 16]
			invoke klook.find_space_by_name
			if rv ~= 0 then
				sp_id:32 = mem32[rv + khd.KhdSpace.space_id]
			else
				sp_id = 0
			end

			t0 = ev.EVT_MMIO
			mem16[stack + frame.ke + ev.KtrEvent.kind] = t0:32

			// R or W
			a0 = mem64[argv + 24]
			t0 = mem8[a0]
			if t0 == 87 then                // 'W'
				t0 = ev.EVID_OBSERVED | ev.EVID_MEM_WRITE
			elseif t0 == 119 then           // 'w'
				t0 = ev.EVID_OBSERVED | ev.EVID_MEM_WRITE
			else
				t0 = ev.EVID_OBSERVED
			end
			mem16[stack + frame.ke + ev.KtrEvent.evidence_flags] = t0:32

			a0 = mem64[argv + 32]
			invoke _parse_num
			mem64[stack + frame.width] = rv

			a0 = mem64[argv + 40]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.addr] = rv

			a0 = mem64[argv + 48]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.value] = rv

			t0 = sp_id
			t0 <<= 32
			a0:32 = mem32[stack + frame.width]
			t0 |= a0
			mem64[stack + frame.ke + ev.KtrEvent.aux] = t0

			addr_stack @a0, frame.ke
			addr.near @a1, hwkhd.image
			addr.near @a2, g_out_buf
			movi @a3, 65536
			invoke hwe.decode_event
			a2 := rv
			a0 := bw
			addr.near @a1, g_out_buf
			invoke io.writer_write
			rv = 0
			.done:
		end
		ret
	end

// _cmd_dma(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: dma <read|write> <bdf_hex> <iova_hex> <len> [aux_hex]
_cmd_dma:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(ke: ev.KtrEvent), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 6 then
				a0 := bw
				addr.near @a1, s_use_dma
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			addr_stack @a0, frame.ke
			a1 = ev.KtrEvent.SIZE
			invoke mem.zero

			t0 = ev.EVT_DMA
			mem16[stack + frame.ke + ev.KtrEvent.kind] = t0:32

			a0 = mem64[argv + 16]
			t0 = mem8[a0]
			if t0 == 119 then               // 'w'
				t0 = ev.EVID_OBSERVED | ev.EVID_MEM_WRITE
			elseif t0 == 87 then            // 'W'
				t0 = ev.EVID_OBSERVED | ev.EVID_MEM_WRITE
			else
				t0 = ev.EVID_OBSERVED
			end
			mem16[stack + frame.ke + ev.KtrEvent.evidence_flags] = t0:32

			a0 = mem64[argv + 24]
			invoke _parse_num
			mem32[stack + frame.ke + ev.KtrEvent.actor_id] = rv:32

			a0 = mem64[argv + 32]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.addr] = rv

			a0 = mem64[argv + 40]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.value] = rv

			if argc >=u 7 then
				a0 = mem64[argv + 48]
				invoke _parse_num
				mem64[stack + frame.ke + ev.KtrEvent.aux] = rv
			end

			addr_stack @a0, frame.ke
			addr.near @a1, hwkhd.image
			addr.near @a2, g_out_buf
			movi @a3, 65536
			invoke hwe.decode_event
			a2 := rv
			a0 := bw
			addr.near @a1, g_out_buf
			invoke io.writer_write
			rv = 0
			.done:
		end
		ret
	end

// _cmd_pcie(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: pcie <dw0_hex> <dw1_hex> <addr_hex> <data_hex>
_cmd_pcie:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.lr, locals(ke: ev.KtrEvent), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 6 then
				a0 := bw
				addr.near @a1, s_use_pcie
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			addr_stack @a0, frame.ke
			a1 = ev.KtrEvent.SIZE
			invoke mem.zero

			t0 = ev.EVT_PCIE_TLP
			mem16[stack + frame.ke + ev.KtrEvent.kind] = t0:32

			a0 = mem64[argv + 16]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.pc] = rv

			a0 = mem64[argv + 24]
			invoke _parse_num
			mem32[stack + frame.ke + ev.KtrEvent.actor_id] = rv:32

			a0 = mem64[argv + 32]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.addr] = rv

			a0 = mem64[argv + 40]
			invoke _parse_num
			mem64[stack + frame.ke + ev.KtrEvent.value] = rv

			addr_stack @a0, frame.ke
			addr.near @a1, hwkhd.image
			addr.near @a2, g_out_buf
			movi @a3, 65536
			invoke hwe.decode_event
			a2 := rv
			a0 := bw
			addr.near @a1, g_out_buf
			invoke io.writer_write
			rv = 0
			.done:
		end
		ret
	end

// _cmd_events(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: events <file>
_cmd_events:
	do
		let bw @ abi.s0, cur @ abi.s1, rem @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.lr, align 16
			bw := a0
			if a1 <u 3 then
				a0 := bw
				addr.near @a1, s_use_events
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			a0 = mem64[a2 + 16]
			addr.near @a1, g_in_buf
			movi @a2, 65536
			invoke osfs.read_file_buf
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_read
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end

			rem = rv
			rem >>= 6                       // 64-byte KtrEvent records
			addr.near @cur, g_in_buf
			while rem >u 0 do
				a0 := cur
				addr.near @a1, hwkhd.image
				addr.near @a2, g_out_buf
				movi @a3, 65536
				invoke hwe.decode_event
				a2 := rv
				a0 := bw
				addr.near @a1, g_out_buf
				invoke io.writer_write
				cur += ev.KtrEvent.SIZE
				rem -= 1
			end
			rv = 0
			.done:
		end
		ret
	end

// _cmd_pcap(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: pcap <file> [ktr_base_ns]
_cmd_pcap:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2, base_ns @ abi.s3, flen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 3 then
				a0 := bw
				addr.near @a1, s_use_pcap
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			base_ns = 0
			if argc >=u 4 then
				a0 = mem64[argv + 24]
				invoke _parse_num
				if rv1 ~= 0 then
					base_ns := rv
				end
			end

			a0 = mem64[argv + 16]
			addr.near @a1, g_in_buf
			movi @a2, 65536
			invoke osfs.read_file_buf
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_read
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			flen := rv

			addr.near @a0, g_in_buf
			a1 := flen
			a2 := base_ns
			addr.near @a3, g_out_buf
			movi @a4, 65536
			invoke pcap_ins.inspect_buffer
			a2 := rv
			a0 := bw
			addr.near @a1, g_out_buf
			invoke io.writer_write
			rv = 0
			.done:
		end
		ret
	end

// _cmd_pcap_export(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: pcap-export <events_file> <pkt_blob_file> <out_pcap>
_cmd_pcap_export:
	do
		let bw @ abi.s0, argv @ abi.s1, ev_cnt @ abi.s2, blob_len @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4, a5 @ abi.arg5, rv @ abi.ret0

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, align 16
			bw := a0
			argv := a2
			if a1 <u 5 then
				a0 := bw
				addr.near @a1, s_use_pexp
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			a0 = mem64[argv + 16]
			addr.near @a1, g_in_buf
			movi @a2, 65536
			invoke osfs.read_file_buf
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_read
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			ev_cnt = rv
			ev_cnt >>= 6

			a0 = mem64[argv + 24]
			addr.near @a1, g_aux_buf
			movi @a2, 65536
			invoke osfs.read_file_buf
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_read
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			blob_len := rv

			addr.near @a0, g_in_buf
			a1 := ev_cnt
			addr.near @a2, g_aux_buf
			a3 := blob_len
			addr.near @a4, g_out_buf
			movi @a5, 65536
			invoke pcap_ins.export_ktr_to_pcap
			if rv == 0 then
				a0 := bw
				addr.near @a1, s_err_write
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end

			a2 := rv
			a0 = mem64[argv + 32]
			addr.near @a1, g_out_buf
			invoke osfs.write_file_all
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_write
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end

			a0 := bw
			addr.near @a1, s_ok_pexp
			invoke io.writer_write_cstr
			rv = 0
			.done:
		end
		ret
	end

// _cmd_ring(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Usage: ring <virtio|intel|realtek|nvme-sq|nvme-cq|xhci> <file> [qsize]
_cmd_ring:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2, flen @ abi.s3, kind_str @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(qsize: u64), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 4 then
				a0 := bw
				addr.near @a1, s_use_ring
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end
			kind_str = mem64[argv + 16]

			a0 = mem64[argv + 24]
			addr.near @a1, g_in_buf
			movi @a2, 65536
			invoke osfs.read_file_buf
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_read
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			flen := rv

			a0 := kind_str
			addr.near @a1, s_rk_virtio
			invoke str.eq
			if rv ~= 0 then
				a0 = 8
				mem64[stack + frame.qsize] = a0
				if argc >=u 5 then
					a0 = mem64[argv + 32]
					invoke _parse_num
					if rv1 ~= 0 then
						mem64[stack + frame.qsize] = rv
					end
				end
				addr.near @a0, g_in_buf
				a1 := flen
				a2 = mem64[stack + frame.qsize]
				addr.near @a3, g_out_buf
				movi @a4, 65536
				invoke ring_ins.inspect_virtio
				goto .emit_out
			end

			a0 := kind_str
			addr.near @a1, s_rk_intel
			invoke str.eq
			if rv ~= 0 then
				addr.near @a0, g_in_buf
				a1 := flen
				a2 = 0
				addr.near @a3, g_out_buf
				movi @a4, 65536
				invoke ring_ins.inspect_nic
				goto .emit_out
			end

			a0 := kind_str
			addr.near @a1, s_rk_realtek
			invoke str.eq
			if rv ~= 0 then
				addr.near @a0, g_in_buf
				a1 := flen
				a2 = 1
				addr.near @a3, g_out_buf
				movi @a4, 65536
				invoke ring_ins.inspect_nic
				goto .emit_out
			end

			a0 := kind_str
			addr.near @a1, s_rk_nvme_sq
			invoke str.eq
			if rv ~= 0 then
				addr.near @a0, g_in_buf
				a1 := flen
				a2 = 0
				addr.near @a3, g_out_buf
				movi @a4, 65536
				invoke ring_ins.inspect_nvme
				goto .emit_out
			end

			a0 := kind_str
			addr.near @a1, s_rk_nvme_cq
			invoke str.eq
			if rv ~= 0 then
				addr.near @a0, g_in_buf
				a1 := flen
				a2 = 1
				addr.near @a3, g_out_buf
				movi @a4, 65536
				invoke ring_ins.inspect_nvme
				goto .emit_out
			end

			a0 := kind_str
			addr.near @a1, s_rk_xhci
			invoke str.eq
			if rv ~= 0 then
				addr.near @a0, g_in_buf
				a1 := flen
				addr.near @a2, g_out_buf
				movi @a3, 65536
				invoke ring_ins.inspect_xhci
				goto .emit_out
			end

			a0 := bw
			addr.near @a1, s_use_ring
			invoke io.writer_write_cstr
			rv = 2
			goto .done

			.emit_out:
			a2 := rv
			a0 := bw
			addr.near @a1, g_out_buf
			invoke io.writer_write
			rv = 0
			.done:
		end
		ret
	end

// _cmd_rsp(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Portable GDB RSP TCP transport probe: rsp <ipv4_hex_or_loopback> <port> [payload]
_cmd_rsp:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2, sock @ abi.s3, plen @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, locals(ip_be: u64, port: u64, pkt: u8[256], csum: u64), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 4 then
				a0 := bw
				addr.near @a1, s_use_rsp
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			// Parse host IPv4 or "localhost" from argv[2]
			a0 = mem64[argv + 16]
			invoke _parse_host_ipv4
			if rv1 == 0 then
				a0 := bw
				addr.near @a1, s_err_host
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end
			mem64[stack + frame.ip_be] = rv

			a0 = mem64[argv + 24]
			invoke _parse_num
			if rv1 == 0 then
				a0 := bw
				addr.near @a1, s_use_rsp
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end
			mem64[stack + frame.port] = rv

			// Frame RSP packet: $<payload>#<xx>
			if argc >=u 5 then
				a0 = mem64[argv + 32]
			else
				addr.near @a0, s_rsp_default
			end
			a1 := a0
			invoke str.len
			if rv >u 240 then
				rv = 240
			end
			plen := rv
			addr_stack @a0, frame.pkt
			t0 = 36                         // '$'
			mem8[a0] = t0:32
			a0 += 1
			if argc >=u 5 then
				a1 = mem64[argv + 32]
			else
				addr.near @a1, s_rsp_default
			end
			a2 := plen
			invoke mem.copy

			// Compute 8-bit checksum
			t0 = 0
			t1 = 0
			addr_stack @a0, frame.pkt
			a0 += 1
			while t1 <u plen do
				a1 = mem8[a0 + t1]
				t0 += a1
				t1 += 1
			end
			t0 &= 0xff
			addr_stack @a0, frame.pkt
			a0 += plen
			a0 += 1
			a2 = 35                         // '#'
			mem8[a0] = a2:32
			addr.near @a2, s_hex
			t1 = t0
			t1 >>= 4
			t1 &= 15
			t1 = mem8[a2 + t1]
			mem8[a0 + 1] = t1:32
			t1 = t0
			t1 &= 15
			t1 = mem8[a2 + t1]
			mem8[a0 + 2] = t1:32
			plen += 4

			a0 = mem64[stack + frame.ip_be]
			a1 = mem64[stack + frame.port]
			invoke net.tcp_connect
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_conn
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			sock := rv

			a0 := sock
			addr_stack @a1, frame.pkt
			a2 := plen
			invoke net.send_all

			a0 := sock
			addr.near @a1, g_out_buf
			a2 = 4096
			invoke net.recv_some
			if rv >s 0 then
				a2 := rv
				a0 := bw
				addr.near @a1, g_out_buf
				invoke io.writer_write
				a0 := bw
				addr.near @a1, s_nl
				invoke io.writer_write_cstr
			end

			a0 := sock
			invoke net.close
			rv = 0
			.done:
		end
		ret
	end

// _cmd_kdp(bw=arg0, argc=arg1, argv=arg2) -> exit_code
// Portable KDP UDP VERSION probe: kdp <ipv4> <port>
_cmd_kdp:
	do
		let bw @ abi.s0, argc @ abi.s1, argv @ abi.s2, sock @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv @ abi.ret0, rv1 @ abi.ret1

		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.lr, locals(sa: u8[16], req: u8[16], ip_be: u64), align 16
			bw := a0
			argc := a1
			argv := a2
			if argc <u 4 then
				a0 := bw
				addr.near @a1, s_use_kdp
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			a0 = mem64[argv + 16]
			invoke _parse_host_ipv4
			if rv1 == 0 then
				a0 := bw
				addr.near @a1, s_err_host
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end
			mem64[stack + frame.ip_be] = rv

			a0 = mem64[argv + 24]
			invoke _parse_num
			if rv1 == 0 then
				a0 := bw
				addr.near @a1, s_use_kdp
				invoke io.writer_write_cstr
				rv = 2
				goto .done
			end

			// Zero sockaddr_in (16 bytes) and fill AF_INET + big-endian port + parsed IPv4
			a1 := rv
			addr_stack @a0, frame.sa
			t0 = 0
			mem64[a0] = t0
			mem64[a0 + 8] = t0
			t0 = SA_FAM_WORD
			mem16[a0] = t0:32
			t0 = a1
			t0 >>= 8
			t0 &= 0xff
			mem8[a0 + 2] = t0:32
			t0 = a1
			t0 &= 0xff
			mem8[a0 + 3] = t0:32
			t0:32 = mem32[stack + frame.ip_be]
			mem32[a0 + 4] = t0:32

			// Minimal KDP VERSION request header (8 bytes): req=4 (KDP_VERSION), seq=1, len=8, key=0
			addr_stack @a0, frame.req
			t0 = 0
			mem64[a0] = t0
			t0 = 4                          // KDP_VERSION
			mem8[a0] = t0:32
			t0 = 1                          // seq
			mem8[a0 + 1] = t0:32
			t0 = 8                          // len
			mem16[a0 + 2] = t0:32

			invoke net.udp_socket
			if rv <s 0 then
				a0 := bw
				addr.near @a1, s_err_conn
				invoke io.writer_write_cstr
				rv = 1
				goto .done
			end
			sock := rv

			a0 := sock
			addr_stack @a1, frame.req
			a2 = 8
			addr_stack @a3, frame.sa
			invoke net.udp_sendto

			a0 := sock
			invoke net.close
			a0 := bw
			addr.near @a1, s_ok_kdp
			invoke io.writer_write_cstr
			rv = 0
			.done:
		end
		ret
	end

// ---- Emit Module Text Regions ----
emit mem.text
emit str.text
emit fmt.text
emit io.text
if_abi linux
	emit linux.text
	emit linux.ipc
	emit linux.net
	emit http.text
	emit dns.text
end
emit osfs.text
emit net.text
emit ostime.text
emit csum.text
emit ip.text
emit pcap.text
emit wire.text
emit klook.text
emit hwe.text
emit pcap_ins.text
emit ring_ins.text

// ---- Emit Module Read-Only Data Regions ----
emit ip.rodata
emit hwkhd.khd_image
emit hwe.rodata
emit pcap_ins.rodata
emit ring_ins.rodata

// ---- CLI Strings ----
align 8
s_hex:         byte "0123456789abcdef", 0
s_nl:          byte "\n", 0
s_opt_h:       byte "-h", 0
s_opt_help:    byte "--help", 0
s_cmd_help:    byte "help", 0
s_cmd_hw:      byte "hw", 0
s_cmd_mmio:    byte "mmio", 0
s_cmd_dma:     byte "dma", 0
s_cmd_pcie:    byte "pcie", 0
s_cmd_events:  byte "events", 0
s_cmd_pcap:    byte "pcap", 0
s_cmd_pcap_exp: byte "pcap-export", 0
s_cmd_ring:    byte "ring", 0
s_cmd_rsp:     byte "rsp", 0
s_cmd_kdp:     byte "kdp", 0
s_cmd_time:    byte "time", 0
s_cmd_ptrace:  byte "ptrace", 0
s_cmd_kfd:     byte "kfd", 0
s_list:        byte "list", 0
s_rk_virtio:   byte "virtio", 0
s_rk_intel:    byte "intel", 0
s_rk_realtek:  byte "realtek", 0
s_rk_nvme_sq:  byte "nvme-sq", 0
s_rk_nvme_cq:  byte "nvme-cq", 0
s_rk_xhci:     byte "xhci", 0
s_rsp_default: byte "qSupported", 0
s_localhost:   byte "localhost", 0
s_err_host:    byte "error: invalid IPv4 host address\n", 0
s_usage:
	byte "Usage: defogger-remote <subcommand> [args...]\n"
	byte "Subcommands:\n"
	byte "  hw list | hw <space> <offset|name> [val]     Decode non-GPU KHD registers\n"
	byte "  mmio <space> <R|W> <width> <off> <val>       Decode EVT_MMIO with KHD lookup\n"
	byte "  dma <read|write> <bdf> <iova> <len> [aux]    Decode EVT_DMA record\n"
	byte "  pcie <dw0> <dw1> <addr> <data>               Decode EVT_PCIE_TLP record\n"
	byte "  events <file>                                Decode binary KtrEvent stream\n"
	byte "  pcap <file> [ktr_base_ns]                    Dissect PCAP/PCAPNG L2-L4 packets\n"
	byte "  pcap-export <ev_file> <blob_file> <out.pcap> Export KTR packet records to PCAP\n"
	byte "  ring <virtio|intel|realtek|nvme-sq|nvme-cq|xhci> <file> [qsize]\n"
	byte "  rsp <host> <port> [pkt]                      QEMU GDB RSP TCP probe\n"
	byte "  kdp <host> <port>                            Apple KDP UDP version probe\n"
	byte "  time                                         Print monotonic clock (ns)\n", 0
s_use_hw:      byte "usage: defogger-remote hw list | hw <space> <offset|name> [val]\n", 0
s_use_mmio:    byte "usage: defogger-remote mmio <space> <R|W> <width> <off> <val>\n", 0
s_use_dma:     byte "usage: defogger-remote dma <read|write> <bdf> <iova> <len> [aux]\n", 0
s_use_pcie:    byte "usage: defogger-remote pcie <dw0> <dw1> <addr> <data>\n", 0
s_use_events:  byte "usage: defogger-remote events <file>\n", 0
s_use_pcap:    byte "usage: defogger-remote pcap <file> [ktr_base_ns]\n", 0
s_use_pexp:    byte "usage: defogger-remote pcap-export <ev_file> <blob_file> <out.pcap>\n", 0
s_use_ring:    byte "usage: defogger-remote ring <virtio|intel|realtek|nvme-sq|nvme-cq|xhci> <file> [qsize]\n", 0
s_use_rsp:     byte "usage: defogger-remote rsp <host> <port> [pkt]\n", 0
s_use_kdp:     byte "usage: defogger-remote kdp <host> <port>\n", 0
s_err_khd:     byte "error: embedded KHD table validation failed\n", 0
s_err_cmd:     byte "error: unknown subcommand: ", 0
s_err_gated:   byte "error: local ptrace/KFD backends are only available in the native Linux sysv_x64 build\n", 0
s_err_space:   byte "error: unknown hardware space\n", 0
s_err_reg:     byte "error: unknown hardware register\n", 0
s_err_read:    byte "error: failed to read input file\n", 0
s_err_write:   byte "error: failed to write output file\n", 0
s_err_conn:    byte "error: remote transport connection failed\n", 0
s_ok_pexp:     byte "exported PCAP successfully\n", 0
s_ok_kdp:      byte "sent KDP VERSION probe\n", 0

if_abi darwin_a64
	align 0x4000
	file_end:
	else
		align 0x1000
	text_end:
end

// ---- Zero-Initialized BSS (non-executable) ----
bss_start:
region bss_data, nobits
g_io_buf:
	reserve u8[4096]
g_in_buf:
	reserve u8[65536]
g_aux_buf:
	reserve u8[65536]
g_out_buf:
	reserve u8[65536]
end
emit bss_data
bss_end:
