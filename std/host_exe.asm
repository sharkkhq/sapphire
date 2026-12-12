// std/host_exe.asm — Layer 2: Unified Cross-OS Host Executable Façade
// Targets: `sysv_x64`, `aapcs64` (Linux ELF64), `darwin_a64`, `darwin_x64` (macOS Mach-O 64),
//          `win64_x64`, `win64_a64` (Windows PE32+).
// Dependencies: std/elf64_exe.asm, std/macho64_exe.asm, std/abi/macho64.asm, std/pe64_exe.asm, std/abi/pe64.asm.
// Emits 0 bytes on import. Pin-safe (never touches r15/x28).
//
// Entry convention (`start_main(entry_fn)`):
//   - Linux & Darwin: passes OS-supplied `(argc: u64, argv: **const u8, envp: **const u8)` to `entry_fn`
//     and terminates with its `i64` return value (`SYS_EXIT_GROUP` / XNU `SYS_EXIT`).
//   - Win64: passes `(0, 0, 0)` as `(argc, argv, envp)` (Windows delivers raw command line via
//     `GetCommandLineA` rather than a POSIX stack vector) and terminates via `KERNEL32.dll!ExitProcess`.
//
// Zero-boilerplate CLI / test binary pattern (~5 lines):
//   import "std/host_exe.asm" as host
//   org host.ORG_BASE
//   emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
//   emit host.start_main(entry_fn=main)
//   ... main(argc, argv, envp) -> exit_code ...
//   align host.PAGE_SIZE
//   text_end:
//   emit host.footer
//   mem_end:

module_version 1, 0, 0

if_abi linux
	import "elf64_exe.asm" as elf_exe

	IMAGE_BASE = 0x400000
	ORG_BASE   = 0x400000
	PAGE_SIZE  = 0x1000

	region header_wx(entry, text_end, mem_end)
		emit elf_exe.wx(entry=entry, text_end=text_end, mem_end=mem_end, base=IMAGE_BASE)
	end

	region header(entry, text_end, data_start, data_end, mem_end)
		emit elf_exe.wx_data(entry=entry, text_end=text_end, data_end=data_end, mem_end=mem_end, base=IMAGE_BASE)
	end

	region start_main(entry_fn)
	_start:
		emit elf_exe.start_main(entry_fn=entry_fn)
	end

	region footer
	end
elseif_abi darwin
	import "abi/macho64.asm" as mo
	import "macho64_exe.asm" as mo_exe

	IMAGE_BASE = 0x100000000
	ORG_BASE   = 0x100000000

	if_arch aarch64
		_HOST_MO_CPU_TYPE    = mo.CPU_TYPE_ARM64
		_HOST_MO_CPU_SUBTYPE = mo.CPU_SUBTYPE_ARM64_ALL
		PAGE_SIZE            = mo.ARM64_PAGE_SIZE
	else
		_HOST_MO_CPU_TYPE    = mo.CPU_TYPE_X86_64
		_HOST_MO_CPU_SUBTYPE = mo.CPU_SUBTYPE_X86_64_ALL
		PAGE_SIZE            = mo.X86_64_PAGE_SIZE
	end

	region header_wx(entry, text_end, mem_end)
		emit mo_exe.hdr_minimal_bss(entry=entry, file_end=text_end, bss_size=(((mem_end - text_end) + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)) + (((((mem_end - text_end) | -(mem_end - text_end)) >> 63) & 1) ^ 1) * PAGE_SIZE, base=IMAGE_BASE, text_end=text_end)
	end

	// 9-load-command Mach-O 64 header with strict W^X split:
	//   __TEXT (VM_PROT_RX): IMAGE_BASE .. data_start
	//   __DATA (VM_PROT_RW): file-backed __data (data_start .. data_end) + S_ZEROFILL __bss (data_end .. mem_end)
	//   __LINKEDIT (VM_PROT_READ): non-overlapping VM after __DATA, fileoff = data_end - IMAGE_BASE
	region header(entry, text_end, data_start, data_end, mem_end)
	_host_mo_hdr:
		dword mo.MH_MAGIC_64, _HOST_MO_CPU_TYPE, _HOST_MO_CPU_SUBTYPE, mo.MH_EXECUTE
		dword 9, .cmds_end - .cmds_start
		dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
	.cmds_start:
		// Seg 0: __PAGEZERO
		dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
		byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
		qword 0, mo.PAGEZERO_SIZE, 0, 0
		dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

		// Seg 1: __TEXT + __text (RX only, strictly IMAGE_BASE .. data_start)
		dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
		byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		qword mo.TEXT_VMADDR, data_start - IMAGE_BASE, 0, data_start - IMAGE_BASE
		dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
		byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		qword mo.TEXT_VMADDR + (entry - IMAGE_BASE), text_end - entry
		dword entry - IMAGE_BASE, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

		// Seg 2: __DATA + __data (file-backed RW) + __bss (S_ZEROFILL RW)
		dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE * 2
		byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		qword mo.TEXT_VMADDR + (data_start - IMAGE_BASE)
		qword (data_end - data_start) + ((((mem_end - data_end) + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)) + ((((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * PAGE_SIZE))
		qword data_start - IMAGE_BASE, data_end - data_start
		dword mo.VM_PROT_RW, mo.VM_PROT_RW, 2, 0
		// Section 0: __data (file-backed)
		byte "__data", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		qword mo.TEXT_VMADDR + (data_start - IMAGE_BASE), data_end - data_start
		dword data_start - IMAGE_BASE, 3, 0, 0, mo.S_REGULAR, 0, 0, 0
		// Section 1: __bss (S_ZEROFILL)
		byte "__bss", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
		qword mo.TEXT_VMADDR + (data_end - IMAGE_BASE), mem_end - data_end
		dword 0, 4, 0, 0, mo.S_ZEROFILL, 0, 0, 0

		// Seg 3: __LINKEDIT (non-overlapping VM after __DATA+__bss; fileoff at data_end)
		dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
		byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
		qword mo.TEXT_VMADDR + (data_start - IMAGE_BASE) + (data_end - data_start) + ((((mem_end - data_end) + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)) + ((((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * PAGE_SIZE))
		qword PAGE_SIZE
		qword data_end - IMAGE_BASE, 0
		dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

		dword mo.LC_LOAD_DYLINKER, 32, 12
		byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

		dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
		byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

		dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
		dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

		dword mo.LC_UUID, mo.UUID_CMD_SIZE
		dword 0x676f796b, 0x74736f68, 0x6578655f, 0x34366164

		dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
		qword entry - IMAGE_BASE, 0
	.cmds_end:
		assert (.cmds_end - .cmds_start) == (mo.SEGMENT_CMD_64_SIZE * 4 + mo.SECTION_64_SIZE * 3 + 32 + 56 + mo.BUILD_VER_CMD_SIZE + mo.UUID_CMD_SIZE + mo.ENTRY_POINT_CMD_SIZE)
		fill 64, 0
	end

	region start_main(entry_fn)
	_start:
		emit mo_exe.start_main(entry_fn=entry_fn)
	end

	region footer
	end
elseif_abi win64
	import "abi/pe64.asm" as pe
	import "pe64_exe.asm" as pe_exe

	IMAGE_BASE = 0x140000000
	ORG_BASE   = 0
	PAGE_SIZE  = 0x1000

	dll_import _host_k32, "KERNEL32.dll"
		ExitProcess
	end

	region header(entry, text_end, data_start, data_end, mem_end)
		emit pe_exe.headers(machine=pe.PE_HOST_MACHINE, entry=entry, text_start=0x1000, text_end=text_end, rdata_start=_host_rdata_start, rdata_end=_host_rdata_end, data_start=data_start, data_vsize=(((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000, import_rva=_host_idt_start, import_size=_host_idt_end - _host_idt_start, iat_rva=_host_iat_start, iat_size=_host_iat_end - _host_iat_start, image_base=IMAGE_BASE, subsystem=pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, data_raw_size=data_end - data_start)
	end

	region header_wx(entry, text_end, mem_end)
	_host_wx_dos:
		word pe.IMAGE_DOS_SIGNATURE
		fill 58, 0
		dword _host_wx_pe
	_host_wx_pe:
		dword pe.IMAGE_NT_SIGNATURE
		word pe.PE_HOST_MACHINE, 3
		dword 0, 0, 0
		word pe.IMAGE_OPT_HDR64_SIZE
		word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE
	_host_wx_opt:
		word pe.IMAGE_NT_OPTIONAL_PE32P
		byte 14, 0
		dword text_end - 0x1000, _host_rdata_end - _host_rdata_start, (((mem_end - _host_rdata_end) + 0xFFF) & ~0xFFF) + (((((mem_end - _host_rdata_end) | -(mem_end - _host_rdata_end)) >> 63) & 1) ^ 1) * 0x1000
		dword entry, 0x1000
		qword IMAGE_BASE
		dword 0x1000, pe.PE_FILE_ALIGN
		word 6, 0, 0, 0, 6, 0
		dword 0, _host_rdata_end + ((((mem_end - _host_rdata_end) + 0xFFF) & ~0xFFF) + (((((mem_end - _host_rdata_end) | -(mem_end - _host_rdata_end)) >> 63) & 1) ^ 1) * 0x1000), 0x1000, 0
		word pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, pe.PE_DLLCHAR_DEFAULT
		qword 0x200000, 0x4000, 0x100000, 0x1000
		dword 0, 16
		dword 0, 0
		dword _host_idt_start, _host_idt_end - _host_idt_start
		dword 0, 0
		dword 0, 0
		dword 0, 0
		dword 0, 0
		fill 6 * 8, 0
		dword _host_iat_start, _host_iat_end - _host_iat_start
		fill 3 * 8, 0
		byte ".text", 0, 0, 0
		dword text_end - 0x1000, 0x1000, text_end - 0x1000, 0x1000, 0, 0
		word 0, 0
		dword pe.SCN_TEXT
		byte ".rdata", 0, 0
		dword _host_rdata_end - _host_rdata_start, _host_rdata_start, _host_rdata_end - _host_rdata_start, _host_rdata_start, 0, 0
		word 0, 0
		dword pe.SCN_RDATA
		byte ".data", 0, 0, 0
		dword (((mem_end - _host_rdata_end) + 0xFFF) & ~0xFFF) + (((((mem_end - _host_rdata_end) | -(mem_end - _host_rdata_end)) >> 63) & 1) ^ 1) * 0x1000, _host_rdata_end, 0, 0, 0, 0
		word 0, 0
		dword pe.SCN_BSS
		padto 0x1000
	end

	region start_main(entry_fn)
	_start:
		if_arch aarch64
			mov x0, 0
			mov x1, 0
			mov x2, 0
			mov x9, sp
			and x9, x9, -16
			mov sp, x9
			bl entry_fn
			tail [iat_ExitProcess] using x8
		elseif_arch x86_64
			xor ecx, ecx
			xor edx, edx
			xor r8d, r8d
			and rsp, -16
			sub rsp, 32
			call entry_fn
			mov ecx, eax
			call [iat_ExitProcess]
		else
			assert 0
		end
	end

	region footer
	_host_rdata_start:
	_host_iat_start:
		emit _host_k32_iat
	_host_iat_end:
	_host_idt_start:
		emit _host_k32_idt
		fill 20, 0
	_host_idt_end:
		emit _host_k32_rdata
		align 0x1000
	_host_rdata_end:
	end
end
