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

// Named-entry GUI spine: emit header_gui(entry=gui_entry, ...), the platform startup,
// application text, gui_data, optional initialized data, and gui_end, in that order.
// The root sets org host.ORG_BASE; no format headers or platform import tables are needed.
// gui_data_end is the start of BSS; pass gui_data_end + bss_size as mem_end.

// ---- Portable Executable Subsystem Constants (All 6 ABIs) ----
SUBSYSTEM_GUI     = 2
SUBSYSTEM_CUI     = 3
SUBSYSTEM_CONSOLE = 3

if_abi linux
	import "abi/elf64.asm" as elf
	import "elf64_exe.asm" as elf_exe

	IMAGE_BASE = 0x400000
	ORG_BASE   = 0x400000
	PAGE_SIZE  = 0x1000

	region header_wx(entry, text_end, mem_end, subsystem=SUBSYSTEM_CUI)
		emit elf_exe.wx(entry=entry, text_end=text_end, mem_end=mem_end, base=IMAGE_BASE)
	end

	region header(entry, text_end, data_start, data_end, mem_end, subsystem=SUBSYSTEM_CUI)
		emit elf_exe.wx_data(entry=entry, text_end=text_end, data_end=data_end, mem_end=mem_end, base=IMAGE_BASE)
	end

	region header_custom(entry, text_end, rodata_end, data_start, data_end, mem_end, page_align=PAGE_SIZE)
		emit elf_exe.wx3(entry=entry, text_end=text_end, ro_end=rodata_end, data_end=data_end, mem_end=mem_end, base=IMAGE_BASE, page_align=page_align)
	end

	region header_gui(entry, text_end, data_start, data_end, mem_end)
		byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
		byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
		fill 8, 0
		word elf.ET_EXEC
		word elf.ELF_HOST_MACHINE
		dword elf.EV_CURRENT
		qword entry
		qword elf.Elf64Ehdr.SIZE
		qword 0
		dword 0
		word elf.Elf64Ehdr.SIZE
		word elf.Elf64Phdr.SIZE
		word 3
		word 0, 0, 0
		dword elf.PT_LOAD
		dword elf.PF_R | elf.PF_X
		qword 0
		qword IMAGE_BASE
		qword IMAGE_BASE
		qword text_end - IMAGE_BASE
		qword text_end - IMAGE_BASE
		qword PAGE_SIZE
		dword elf.PT_LOAD
		dword elf.PF_R | elf.PF_W
		qword (text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
		qword IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1))
		qword IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1))
		qword data_end - (IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)))
		qword mem_end - (IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)))
		qword PAGE_SIZE
		dword elf.PT_GNU_STACK
		dword elf.PF_R | elf.PF_W
		qword 0, 0, 0, 0, 0, 16
	end

	region header_gui_metal(entry, text_end, data_start, data_end, mem_end)
		byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
		byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
		fill 8, 0
		word elf.ET_EXEC
		word elf.ELF_HOST_MACHINE
		dword elf.EV_CURRENT
		qword entry
		qword elf.Elf64Ehdr.SIZE
		qword 0
		dword 0
		word elf.Elf64Ehdr.SIZE
		word elf.Elf64Phdr.SIZE
		word 3
		word 0, 0, 0
		dword elf.PT_LOAD
		dword elf.PF_R | elf.PF_X
		qword 0
		qword IMAGE_BASE
		qword IMAGE_BASE
		qword text_end - IMAGE_BASE
		qword text_end - IMAGE_BASE
		qword PAGE_SIZE
		dword elf.PT_LOAD
		dword elf.PF_R | elf.PF_W
		qword (text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
		qword IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1))
		qword IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1))
		qword data_end - (IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)))
		qword mem_end - (IMAGE_BASE + ((text_end - IMAGE_BASE + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)))
		qword PAGE_SIZE
		dword elf.PT_GNU_STACK
		dword elf.PF_R | elf.PF_W
		qword 0, 0, 0, 0, 0, 16
	end

	region start_main(entry_fn)
	_start:
		emit elf_exe.start_main(entry_fn=entry_fn)
	end

	region footer
	end

	region rdata_gui
	end

	region gui_iat
	end

	region gui_idt
	end

	region gui_rdata
	end

	region got_gui
	end

	region got_gui_metal
	end

	region linkedit_gui
	end

	region linkedit_gui_metal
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

	region header_wx(entry, text_end, mem_end, subsystem=SUBSYSTEM_CUI)
		emit mo_exe.hdr_minimal_bss(entry=entry, file_end=text_end, bss_size=(((mem_end - text_end) + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)) + (((((mem_end - text_end) | -(mem_end - text_end)) >> 63) & 1) ^ 1) * PAGE_SIZE, base=IMAGE_BASE, text_end=text_end)
	end

	// 10-load-command Mach-O 64 header with strict W^X split:
	//   __TEXT (VM_PROT_RX): IMAGE_BASE .. data_start
	//   __DATA (VM_PROT_RW): file-backed __data (data_start .. data_end) + S_ZEROFILL __bss (data_end .. mem_end)
	//   __LINKEDIT (VM_PROT_READ): non-overlapping VM after __DATA, fileoff = data_end - IMAGE_BASE
	region header(entry, text_end, data_start, data_end, mem_end, subsystem=SUBSYSTEM_CUI)
	_host_mo_hdr:
		dword mo.MH_MAGIC_64, _HOST_MO_CPU_TYPE, _HOST_MO_CPU_SUBTYPE, mo.MH_EXECUTE
		dword 10, .cmds_end - .cmds_start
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
		dword mo.LC_DYLD_INFO_ONLY, mo.DYLD_INFO_CMD_SIZE
		fill mo.DYLD_INFO_CMD_SIZE - 8, 0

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
		assert (.cmds_end - .cmds_start) == (mo.SEGMENT_CMD_64_SIZE * 4 + mo.SECTION_64_SIZE * 3 + mo.DYLD_INFO_CMD_SIZE + 32 + 56 + mo.BUILD_VER_CMD_SIZE + mo.UUID_CMD_SIZE + mo.ENTRY_POINT_CMD_SIZE)
		fill 64, 0
	end

	// Turnkey Desktop GUI Mach-O 64 headers (Chained Fixups + __DATA,__data + __DATA,__bss + 64B headerpad)
	region header_gui(entry, text_end, data_start, data_end, mem_end)
		emit mo_exe.hdr_cocoa_bss(entry=entry, base=IMAGE_BASE, text_end=text_end, data_seg=data_start, linkedit_seg=_host_gui_le_start, linkedit_end=_host_gui_le_end, bss_size=mem_end - data_end, data_end=data_end)
	end

	region header_gui_metal(entry, text_end, data_start, data_end, mem_end)
		emit mo_exe.hdr_metal_cocoa_bss(entry=entry, base=IMAGE_BASE, text_end=text_end, data_seg=data_start, linkedit_seg=_host_gui_metal_le_start, linkedit_end=_host_gui_metal_le_end, bss_size=mem_end - data_end, data_end=data_end)
	end

	region start_main(entry_fn)
	_start:
		emit mo_exe.start_main(entry_fn=entry_fn)
	end

	region footer
	end

	region rdata_gui
	end

	region gui_iat
	end

	region gui_idt
	end

	region gui_rdata
	end

	// Unpadded GOT blocks emitted at `data_start:` so user `.data` globals can follow on the same page
	region got_gui
	_host_gui_got_start:
		// DarwinProcs (+0..+104)
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1
		if_arch x86_64
			qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2
			qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 17
		else
			qword mo.DYLD_CHAINED_BIND64 | (4 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2
			qword 0
		end
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 8
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 9
		qword mo.DYLD_CHAINED_BIND64 | (6 << mo.DYLD_CHAINED_NEXT_SHIFT) | 10
		qword 0
		qword 0
		// MacExtProcs (+112..+152)
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 11
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 12
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 13
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 14
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 15
		qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 16
	end

	region got_gui_metal
	_host_gui_metal_got_start:
		// MetalProcs (+0..+40)
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5
		// DarwinProcs (+48..+152)
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2
		if_arch x86_64
			qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3
			qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 18
		else
			qword mo.DYLD_CHAINED_BIND64 | (4 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3
			qword 0
		end
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 8
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 9
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 10
		qword mo.DYLD_CHAINED_BIND64 | (6 << mo.DYLD_CHAINED_NEXT_SHIFT) | 11
		qword 0
		qword 0
		// MacExtProcs (+160..+200)
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 12
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 13
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 14
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 15
		qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 16
		qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 17
	end

	region linkedit_gui
	_host_gui_le_start:
		emit mo_exe.fixups_cocoa(base=IMAGE_BASE, data_seg=_host_gui_got_start, linkedit_seg=_host_gui_le_start)
	_host_gui_le_end:
	end

	region linkedit_gui_metal
	_host_gui_metal_le_start:
		emit mo_exe.fixups_metal_cocoa(base=IMAGE_BASE, data_seg=_host_gui_metal_got_start, linkedit_seg=_host_gui_metal_le_start)
	_host_gui_metal_le_end:
	end
elseif_abi win64
	import "abi/pe64.asm" as pe
	import "pe64_exe.asm" as pe_exe

	IMAGE_BASE = 0x140000000
	ORG_BASE   = 0
	PAGE_SIZE  = 0x1000

	dll_import k32, "KERNEL32.dll"
		ExitProcess
	end

	dll_import _host_gui_u32, "USER32.dll"
		RegisterClassExA
		CreateWindowExA
		DefWindowProcA
		ShowWindow
		PeekMessageA
		TranslateMessage
		DispatchMessageA
		PostQuitMessage
		DestroyWindow
		GetDC
		ReleaseDC
		ReleaseCapture
		SendMessageA
		IsZoomed
		LoadCursorA
		SetCursor
		SetWindowTextA
		SetWindowLongPtrA
		GetWindowLongPtrA
	end

	dll_import _host_gui_g32, "GDI32.dll"
		SetDIBitsToDevice
		StretchDIBits
	end

	// pe_exe rounds raw section sizes to FileAlignment; align file-backed data before data_end if needed.
	region header(entry, text_end, data_start, data_end, mem_end, subsystem=SUBSYSTEM_CUI, rdata_start=_host_rdata_start, rdata_end=_host_rdata_end, import_rva=_host_idt_start, import_size=_host_idt_end - _host_idt_start, iat_rva=_host_iat_start, iat_size=_host_iat_end - _host_iat_start)
		emit pe_exe.headers(machine=pe.PE_HOST_MACHINE, entry=entry, text_start=0x1000, text_end=text_end, rdata_start=rdata_start, rdata_end=rdata_end, data_start=data_start, data_vsize=(((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000, import_rva=import_rva, import_size=import_size, iat_rva=iat_rva, iat_size=iat_size, image_base=IMAGE_BASE, subsystem=subsystem, data_raw_size=data_end - data_start)
	end

	region header_gui(entry, text_end, data_start, data_end, mem_end, rdata_start=_host_gui_rdata_start, rdata_end=_host_gui_rdata_end, import_rva=_host_gui_idt_start, import_size=_host_gui_idt_end - _host_gui_idt_start, iat_rva=_host_gui_iat_start, iat_size=_host_gui_iat_end - _host_gui_iat_start, heap_reserve=0x100000, heap_commit=0x1000)
	_host_gui_dos:
		word pe.IMAGE_DOS_SIGNATURE
		fill 58, 0
		dword _host_gui_pe
	_host_gui_pe:
		dword pe.IMAGE_NT_SIGNATURE
		word pe.PE_HOST_MACHINE, 3
		dword 0, 0, 0
		word pe.IMAGE_OPT_HDR64_SIZE
		word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE
	_host_gui_opt:
		word pe.IMAGE_NT_OPTIONAL_PE32P
		byte 14, 0
		dword text_end - 0x1000, rdata_end - rdata_start, (((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000
		dword entry, 0x1000
		qword IMAGE_BASE
		dword 0x1000, pe.PE_FILE_ALIGN
		word 6, 0, 0, 0, 6, 0
		dword 0, data_start + ((((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000), 0x1000, 0
		word pe.IMAGE_SUBSYSTEM_WINDOWS_GUI, pe.PE_DLLCHAR_DEFAULT
		qword 0x200000, 0x40000, heap_reserve, heap_commit
		dword 0, 16
		dword 0, 0
		dword import_rva, import_size
		dword 0, 0
		dword 0, 0
		dword 0, 0
		dword 0, 0
		fill 6 * 8, 0
		dword iat_rva, iat_size
		fill 3 * 8, 0
		byte ".text", 0, 0, 0
		dword text_end - 0x1000, 0x1000, text_end - 0x1000, 0x1000, 0, 0
		word 0, 0
		dword pe.SCN_TEXT
		byte ".rdata", 0, 0
		dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
		word 0, 0
		dword pe.SCN_RDATA
		byte ".data", 0, 0, 0
		dword (((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000, data_start, data_end - data_start, data_start, 0, 0
		word 0, 0
		dword pe.SCN_DATA
		padto 0x1000
	end

	region header_gui_metal(entry, text_end, data_start, data_end, mem_end, rdata_start=_host_gui_rdata_start, rdata_end=_host_gui_rdata_end, import_rva=_host_gui_idt_start, import_size=_host_gui_idt_end - _host_gui_idt_start, iat_rva=_host_gui_iat_start, iat_size=_host_gui_iat_end - _host_gui_iat_start)
	_host_gm_dos:
		word pe.IMAGE_DOS_SIGNATURE
		fill 58, 0
		dword _host_gm_pe
	_host_gm_pe:
		dword pe.IMAGE_NT_SIGNATURE
		word pe.PE_HOST_MACHINE, 3
		dword 0, 0, 0
		word pe.IMAGE_OPT_HDR64_SIZE
		word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE
	_host_gm_opt:
		word pe.IMAGE_NT_OPTIONAL_PE32P
		byte 14, 0
		dword text_end - 0x1000, rdata_end - rdata_start, (((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000
		dword entry, 0x1000
		qword IMAGE_BASE
		dword 0x1000, pe.PE_FILE_ALIGN
		word 6, 0, 0, 0, 6, 0
		dword 0, data_start + ((((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000), 0x1000, 0
		word pe.IMAGE_SUBSYSTEM_WINDOWS_GUI, pe.PE_DLLCHAR_DEFAULT
		qword 0x200000, 0x40000, 0x100000, 0x1000
		dword 0, 16
		dword 0, 0
		dword import_rva, import_size
		dword 0, 0
		dword 0, 0
		dword 0, 0
		dword 0, 0
		fill 6 * 8, 0
		dword iat_rva, iat_size
		fill 3 * 8, 0
		byte ".text", 0, 0, 0
		dword text_end - 0x1000, 0x1000, text_end - 0x1000, 0x1000, 0, 0
		word 0, 0
		dword pe.SCN_TEXT
		byte ".rdata", 0, 0
		dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
		word 0, 0
		dword pe.SCN_RDATA
		byte ".data", 0, 0, 0
		dword (((mem_end - data_start) + 0xFFF) & ~0xFFF) + (((((mem_end - data_start) | -(mem_end - data_start)) >> 63) & 1) ^ 1) * 0x1000, data_start, data_end - data_start, data_start, 0, 0
		word 0, 0
		dword pe.SCN_DATA
		padto 0x1000
	end

	region header_wx(entry, text_end, mem_end, subsystem=SUBSYSTEM_CUI, rdata_start=_host_rdata_start, rdata_end=_host_rdata_end, import_rva=_host_idt_start, import_size=_host_idt_end - _host_idt_start, iat_rva=_host_iat_start, iat_size=_host_iat_end - _host_iat_start)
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
		dword text_end - 0x1000, rdata_end - rdata_start, (((mem_end - rdata_end) + 0xFFF) & ~0xFFF) + (((((mem_end - rdata_end) | -(mem_end - rdata_end)) >> 63) & 1) ^ 1) * 0x1000
		dword entry, 0x1000
		qword IMAGE_BASE
		dword 0x1000, pe.PE_FILE_ALIGN
		word 6, 0, 0, 0, 6, 0
		dword 0, rdata_end + ((((mem_end - rdata_end) + 0xFFF) & ~0xFFF) + (((((mem_end - rdata_end) | -(mem_end - rdata_end)) >> 63) & 1) ^ 1) * 0x1000), 0x1000, 0
		word subsystem, pe.PE_DLLCHAR_DEFAULT
		qword 0x200000, 0x4000, 0x100000, 0x1000
		dword 0, 16
		dword 0, 0
		dword import_rva, import_size
		dword 0, 0
		dword 0, 0
		dword 0, 0
		dword 0, 0
		fill 6 * 8, 0
		dword iat_rva, iat_size
		fill 3 * 8, 0
		byte ".text", 0, 0, 0
		dword text_end - 0x1000, 0x1000, text_end - 0x1000, 0x1000, 0, 0
		word 0, 0
		dword pe.SCN_TEXT
		byte ".rdata", 0, 0
		dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
		word 0, 0
		dword pe.SCN_RDATA
		byte ".data", 0, 0, 0
		dword (((mem_end - rdata_end) + 0xFFF) & ~0xFFF) + (((((mem_end - rdata_end) | -(mem_end - rdata_end)) >> 63) & 1) ^ 1) * 0x1000, rdata_end, 0, 0, 0, 0
		word 0, 0
		dword pe.SCN_BSS
		padto 0x1000
	end

	region start_main(entry_fn)
	_start:
		if_arch aarch64
			stp x29, x30, [sp, -16]!
			mov x29, sp
			mov x0, 0
			mov x1, 0
			mov x2, 0
			bl entry_fn
			ldp x29, x30, [sp], 16
			ret
		elseif_arch x86_64
			sub rsp, 40
			xor ecx, ecx
			xor edx, edx
			xor r8d, r8d
			call entry_fn
			add rsp, 40
			ret
		else
			assert 0
		end
	end

	region start_gui(entry_fn)
	_gui_start:
		if_arch aarch64
			stp x29, x30, [sp, -16]!
			mov x29, sp
			mov x0, 0
			mov x1, 0
			mov x2, 0
			bl entry_fn
			call [_host_rg_k32_iat] using x8
		elseif_arch x86_64
			sub rsp, 40
			xor ecx, ecx
			xor edx, edx
			xor r8d, r8d
			call entry_fn
			mov ecx, eax
			call [_host_rg_k32_iat]
		end
	end

	region footer
	_host_rdata_start:
	_host_iat_start:
	_host_ft_k32_iat:
		qword _host_ft_k32_hn
		qword 0
	_host_iat_end:
	_host_idt_start:
		dword _host_ft_k32_ilt, 0, 0, _host_ft_k32_name, _host_ft_k32_iat
		fill 20, 0
	_host_idt_end:
		align 8
	_host_ft_k32_ilt:
		qword _host_ft_k32_hn
		qword 0
	_host_ft_k32_hn:
		word 0
		byte "ExitProcess", 0
		align 2
	_host_ft_k32_name:
		byte "KERNEL32.dll", 0
		align 0x1000
	_host_rdata_end:
	end

	region gui_iat
	_host_gui_k32_iat:
		qword _host_gui_k32_hn
		qword 0
		emit _host_gui_u32_iat
		emit _host_gui_g32_iat
	end

	region gui_idt
		dword _host_gui_k32_ilt, 0, 0, _host_gui_k32_name, _host_gui_k32_iat
		emit _host_gui_u32_idt
		emit _host_gui_g32_idt
	end

	region gui_rdata
	align 8
	_host_gui_k32_ilt:
		qword _host_gui_k32_hn
		qword 0
	_host_gui_k32_hn:
		word 0
		byte "ExitProcess", 0
		align 2
	_host_gui_k32_name:
		byte "KERNEL32.dll", 0
		emit _host_gui_u32_rdata
		emit _host_gui_g32_rdata
	end

	region rdata_gui
	_host_gui_rdata_start:
	_host_gui_iat_start:
	_host_rg_k32_iat:
		qword _host_rg_k32_hn
		qword 0
	_host_rg_u32_iat:
		qword _host_rg_u32_hn0, _host_rg_u32_hn1, _host_rg_u32_hn2, _host_rg_u32_hn3
		qword _host_rg_u32_hn4, _host_rg_u32_hn5, _host_rg_u32_hn6, _host_rg_u32_hn7
		qword _host_rg_u32_hn8, _host_rg_u32_hn9, _host_rg_u32_hn10, _host_rg_u32_hn11
		qword _host_rg_u32_hn12, _host_rg_u32_hn13, _host_rg_u32_hn14, _host_rg_u32_hn15
		qword _host_rg_u32_hn16, _host_rg_u32_hn17, _host_rg_u32_hn18
		qword 0
	_host_rg_g32_iat:
		qword _host_rg_g32_hn0, _host_rg_g32_hn1
		qword 0
	_host_gui_iat_end:
	_host_gui_idt_start:
		dword _host_rg_k32_ilt, 0, 0, _host_rg_k32_name, _host_rg_k32_iat
		dword _host_rg_u32_ilt, 0, 0, _host_rg_u32_name, _host_rg_u32_iat
		dword _host_rg_g32_ilt, 0, 0, _host_rg_g32_name, _host_rg_g32_iat
		fill 20, 0
	_host_gui_idt_end:
		align 8
	_host_rg_k32_ilt:
		qword _host_rg_k32_hn
		qword 0
	_host_rg_u32_ilt:
		qword _host_rg_u32_hn0, _host_rg_u32_hn1, _host_rg_u32_hn2, _host_rg_u32_hn3
		qword _host_rg_u32_hn4, _host_rg_u32_hn5, _host_rg_u32_hn6, _host_rg_u32_hn7
		qword _host_rg_u32_hn8, _host_rg_u32_hn9, _host_rg_u32_hn10, _host_rg_u32_hn11
		qword _host_rg_u32_hn12, _host_rg_u32_hn13, _host_rg_u32_hn14, _host_rg_u32_hn15
		qword _host_rg_u32_hn16, _host_rg_u32_hn17, _host_rg_u32_hn18
		qword 0
	_host_rg_g32_ilt:
		qword _host_rg_g32_hn0, _host_rg_g32_hn1
		qword 0
	_host_rg_k32_hn:
		word 0
		byte "ExitProcess", 0
		align 2
	_host_rg_k32_name:
		byte "KERNEL32.dll", 0
		align 2
	_host_rg_u32_hn0:
		word 0
		byte "RegisterClassExA", 0
		align 2
	_host_rg_u32_hn1:
		word 0
		byte "CreateWindowExA", 0
		align 2
	_host_rg_u32_hn2:
		word 0
		byte "DefWindowProcA", 0
		align 2
	_host_rg_u32_hn3:
		word 0
		byte "ShowWindow", 0
		align 2
	_host_rg_u32_hn4:
		word 0
		byte "PeekMessageA", 0
		align 2
	_host_rg_u32_hn5:
		word 0
		byte "TranslateMessage", 0
		align 2
	_host_rg_u32_hn6:
		word 0
		byte "DispatchMessageA", 0
		align 2
	_host_rg_u32_hn7:
		word 0
		byte "PostQuitMessage", 0
		align 2
	_host_rg_u32_hn8:
		word 0
		byte "DestroyWindow", 0
		align 2
	_host_rg_u32_hn9:
		word 0
		byte "GetDC", 0
		align 2
	_host_rg_u32_hn10:
		word 0
		byte "ReleaseDC", 0
		align 2
	_host_rg_u32_hn11:
		word 0
		byte "ReleaseCapture", 0
		align 2
	_host_rg_u32_hn12:
		word 0
		byte "SendMessageA", 0
		align 2
	_host_rg_u32_hn13:
		word 0
		byte "IsZoomed", 0
		align 2
	_host_rg_u32_hn14:
		word 0
		byte "LoadCursorA", 0
		align 2
	_host_rg_u32_hn15:
		word 0
		byte "SetCursor", 0
		align 2
	_host_rg_u32_hn16:
		word 0
		byte "SetWindowTextA", 0
		align 2
	_host_rg_u32_hn17:
		word 0
		byte "SetWindowLongPtrA", 0
		align 2
	_host_rg_u32_hn18:
		word 0
		byte "GetWindowLongPtrA", 0
		align 2
	_host_rg_u32_name:
		byte "USER32.dll", 0
		align 2
	_host_rg_g32_hn0:
		word 0
		byte "SetDIBitsToDevice", 0
		align 2
	_host_rg_g32_hn1:
		word 0
		byte "StretchDIBits", 0
		align 2
	_host_rg_g32_name:
		byte "GDI32.dll", 0
		align 0x1000
	_host_gui_rdata_end:
	end

	region got_gui
	end

	region got_gui_metal
	end

	region linkedit_gui
	end

	region linkedit_gui_metal
	end
end

if_abi win64
	alias gui_entry = _gui_start
else
	alias gui_entry = _start
end

region gui_data
align PAGE_SIZE
gui_text_end:
	emit rdata_gui
gui_data_start:
	emit got_gui
end

region gui_end
align PAGE_SIZE
gui_data_end:
	emit linkedit_gui
end
