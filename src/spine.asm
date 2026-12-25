// Host executable header, global state pin and bootstrap.

if_arch aarch64
elseif_arch x86
	bits 64
else
	assert 0
end

if_abi darwin_a64
	import "std/macho64_exe.asm" as mo_exe
	import "std/abi/darwin.asm" as dsys
elseif_abi linux
	import "std/abi/elf64.asm" as elf
	import "std/abi/linux.asm" as lsys
end

pin state @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_a64:x28

if_abi win64_a64
	import "std/host_exe.asm" as host
	contract iat_ExitProcess
		callback
		inputs abi.arg0
		outputs none
		clobbers abi.volatile, flags
		noreturn
	end
	contract iat_PeekNamedPipe
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetTickCount64
		callback
		inputs none
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_CancelSynchronousIo
		callback
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetLastError
		callback
		inputs none
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetCurrentProcessId
		callback
		inputs none
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetModuleFileNameA
		callback
		inputs abi.arg0, abi.arg1, abi.arg2
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetFullPathNameA
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetTempFileNameA
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_CreateFileA
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x6
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_CreateProcessA
		callback
		inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, x6, x7
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_WaitForSingleObject
		callback
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_TerminateProcess
		callback
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetExitCodeProcess
		callback
		inputs abi.arg0, abi.arg1
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
	contract iat_GetStdHandle
		callback
		inputs abi.arg0
		outputs abi.ret0
		clobbers abi.volatile, flags
		stack_net 0
	end
end
if_const cli_defined(SAP_WINDOWS_X64)
	WINDOWS = 1
elseif_abi win64_a64
	WINDOWS = 1
else
	WINDOWS = 0
end
if_const WINDOWS
	import "std/abi/pe64.asm" as pe
	dll_import kernel, "KERNEL32.dll"
		ExitProcess
		VirtualAlloc
		VirtualFree
		GetTickCount64
		PeekNamedPipe
		CancelSynchronousIo
		GetCommandLineW
		GetACP
		GetFullPathNameA
		GetModuleFileNameA
		GetLastError
		GetCurrentProcessId
		GetTempFileNameA
		CreateFileA
		CreateProcessA
		WaitForSingleObject
		TerminateProcess
		GetExitCodeProcess
		GetStdHandle
		WideCharToMultiByte
	end
	dll_import shell, "SHELL32.dll"
		CommandLineToArgvW
	end
end
if_const WINDOWS
	// ---- Windows PE32+ Header (.text/.rdata/.data/.rsrc with UTF-8 activeCodePage manifest) ----
dos_hdr:
	word pe.IMAGE_DOS_SIGNATURE
	fill 58, 0
	dword pe_hdr
pe_hdr:
	dword pe.IMAGE_NT_SIGNATURE
	word pe.PE_HOST_MACHINE, 4
	dword 0, 0, 0
	word pe.IMAGE_OPT_HDR64_SIZE
	word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE
opt_hdr:
	word pe.IMAGE_NT_OPTIONAL_PE32P
	byte 14, 0
	dword sapphire.iat_start - 0x1000, sapphire.file_end - sapphire.iat_start, 0
	dword _start, 0x1000
	qword pe.PE_IMAGE_BASE
	dword 0x1000, pe.PE_FILE_ALIGN
	word 6, 0, 0, 0, 6, 0
	dword 0, sapphire.file_end, 0x1000, 0
	word pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, pe.PE_DLLCHAR_DEFAULT
	qword 0x200000, 0x40000, 0x100000, 0x1000
	dword 0, 16
	dword 0, 0
	dword sapphire.idt_start, sapphire.idt_end - sapphire.idt_start
	dword sapphire.rsrc_start, sapphire.rsrc_end - sapphire.rsrc_start
	fill 9 * 8, 0
	dword sapphire.iat_start, sapphire.iat_end - sapphire.iat_start
	fill 3 * 8, 0
	byte ".text", 0, 0, 0
	dword sapphire.iat_start - 0x1000, 0x1000, sapphire.iat_start - 0x1000, 0x1000, 0, 0
	word 0, 0
	dword pe.SCN_TEXT
	byte ".rdata", 0, 0
	dword sapphire.data_start - sapphire.iat_start, sapphire.iat_start, sapphire.data_start - sapphire.iat_start, sapphire.iat_start, 0, 0
	word 0, 0
	dword pe.SCN_RDATA
	byte ".data", 0, 0, 0
	dword sapphire.rsrc_start - sapphire.data_start, sapphire.data_start, sapphire.rsrc_start - sapphire.data_start, sapphire.data_start, 0, 0
	word 0, 0
	dword pe.SCN_DATA
	byte ".rsrc", 0, 0, 0
	dword sapphire.rsrc_end - sapphire.rsrc_start, sapphire.rsrc_start, sapphire.file_end - sapphire.rsrc_start, sapphire.rsrc_start, 0, 0
	word 0, 0
	dword pe.SCN_RSRC
	padto 0x1000
elseif_abi darwin_a64
	// ---- Mach-O 64-bit ARM64 Executable Header ----
	ehdr:
		emit mo_exe.hdr_minimal(entry=_start, base=ehdr, text_end=sapphire.file_end, file_end=sapphire.file_end, uuid0=0x676f796b, uuid1=0x61346572, uuid2=0x61643436, uuid3=0x6e697772)
	else
		// ---- ELF64 Header ----
	ehdr:
		byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
		byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
		fill 8, 0
		word elf.ET_EXEC            // ET_EXEC
		if_arch aarch64
			word elf.EM_AARCH64         // EM_AARCH64
		elseif_arch x86
			word elf.EM_X86_64          // EM_X86_64
		end
		dword elf.EV_CURRENT        // EV_CURRENT
		qword _start                // e_entry
		qword phdr - ehdr           // e_phoff
		qword 0                     // e_shoff
		dword 0                     // e_flags
		word elf.Elf64Ehdr.SIZE     // e_ehsize
		word elf.Elf64Phdr.SIZE     // e_phentsize
		word 1                      // e_phnum
		word 0, 0, 0

		assert $ - ehdr == elf.Elf64Ehdr.SIZE

	phdr:
		dword elf.PT_LOAD           // PT_LOAD
		dword elf.PF_R | elf.PF_X   // PF_R | PF_X
		qword 0                     // p_offset
		qword ehdr                  // p_vaddr
		qword ehdr                  // p_paddr
		qword sapphire.file_end - ehdr // p_filesz
		qword sapphire.file_end - ehdr // p_memsz
		qword 0x1000                // p_align

		assert $ - phdr == elf.Elf64Phdr.SIZE
end

// ---- Entry Point ----
align 4
_start:
	if_abi darwin_a64
		// Darwin LC_MAIN entry: x0 = argc, x1 = argv, x2 = envp, x3 = apple
		mov x19, x0
		mov x20, x1

		// Allocate initial bump slab via mmap(NULL, ARENA_SLAB_INIT, PROT_RW, MAP_PRIV_ANON, -1, 0)
		mov x0, 0
		mov x1, sapphire.ARENA_SLAB_INIT
		mov x2, dsys.PROT_READ | dsys.PROT_WRITE
		mov x3, dsys.MAP_PRIV_ANON
		mov x4, -1
		mov x5, 0
		mov x16, dsys.SYS_MMAP
		svc 0x80
		b.cs .oom

		// Initialize State at base of mmap
		mov x28, x0                 // advise:ignore pin-clobber
		add x1, x0, sapphire.ST_SIZE
		str x1, [x28, sapphire.ST_ARENA_CUR]
		mov x2, sapphire.ARENA_SLAB_INIT
		add x2, x0, x2
		str x2, [x28, sapphire.ST_ARENA_END]
		mov x2, -1
		str x2, [x28, sapphire.ST_EVAL_REGION]

		// Allocate growable output buffer via dedicated mmap and tmp buffer from arena
		mov x0, sapphire.OUT_INIT_CAP
		bl sys.mmap_anon
		str x0, [x28, sapphire.ST_OUT_BUF]
		str x0, [x28, sapphire.ST_OUT_MMAP]
		mov x0, sapphire.OUT_INIT_CAP
		str x0, [x28, sapphire.ST_OUT_CAP]
		mov x0, 4096
		bl sys.alloc
		str x0, [x28, sapphire.ST_TMP_BUF]

		mov x0, x19
		mov x1, x20
		bl sapphire.host_main
		mov x0, 0
		b sys.exit
	elseif_arch aarch64
		if_abi win64_a64
			mov x0, sapphire.ARENA_SLAB_INIT
			bl sys.mmap_anon
		else
		// Linux AArch64 ABI on entry: [sp] = argc, [sp+8] = argv[0], ...
		ldr x19, [sp]               // x19 = argc
		add x20, sp, 8              // x20 = argv

		// Allocate initial bump slab via mmap(NULL, ARENA_SLAB_INIT, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
		mov x0, 0
		mov x1, sapphire.ARENA_SLAB_INIT
		mov x2, 3
		mov x3, 0x22
		mov x4, -1
		mov x5, 0
		mov x8, lsys.SYS_MMAP
		svc 0
		cmn x0, 4096
		b.hi .oom
		end

		// Initialize State at base of mmap
		mov x28, x0                 // advise:ignore pin-clobber
		add x1, x0, sapphire.ST_SIZE
		str x1, [x28, sapphire.ST_ARENA_CUR]
		mov x2, sapphire.ARENA_SLAB_INIT
		add x2, x0, x2
		str x2, [x28, sapphire.ST_ARENA_END]
		mov x2, -1
		str x2, [x28, sapphire.ST_EVAL_REGION]

		// Allocate growable output buffer via dedicated mmap and tmp buffer from arena
		mov x0, sapphire.OUT_INIT_CAP
		bl sys.mmap_anon
		str x0, [x28, sapphire.ST_OUT_BUF]
		str x0, [x28, sapphire.ST_OUT_MMAP]
		mov x0, sapphire.OUT_INIT_CAP
		str x0, [x28, sapphire.ST_OUT_CAP]
		mov x0, 4096
		bl sys.alloc
		str x0, [x28, sapphire.ST_TMP_BUF]

		if_abi win64_a64
			call [iat_GetACP] using x8
			mov w24, w0
			call [iat_GetCommandLineW] using x8
			sub sp, sp, 16
			mov x1, sp
			call [iat_CommandLineToArgvW] using x8
			ldr w19, [sp]
			add sp, sp, 16
			cbz x0, .args_error
			mov x20, x0
			mov x21, 0
		.args_loop:
			cmp x21, x19
			b.hs .args_done
			ldr x22, [x20, x21, lsl 3]
			mov x4, 0
			mov x5, 0
			bl .encode_arg
			cbz w0, .args_error
			mov w23, w0
			mov x0, x23
			bl sys.alloc
			str x0, [x20, x21, lsl 3]
			mov x4, x0
			mov x5, x23
			bl .encode_arg
			cbz w0, .args_error
			add x21, x21, 1
			b .args_loop
		.encode_arg:
			// The filesystem facade uses ANSI APIs. Reject lossy conversions.
			mov w0, w24
			mov w1, 0x400
			mov x2, x22
			mov w3, -1
			mov x6, 0
			mov w7, 65001
			cmp w0, w7
			b.eq .unicode_page
			mov w7, 54936
			cmp w0, w7
			b.eq .unicode_page
			frame save x30, locals(used_default: u32), align 16
				add x7, sp, frame.used_default
				str wzr, [x7]
				call [iat_WideCharToMultiByte] using x8
				ldr w1, [sp, frame.used_default]
				cbnz w1, .args_error
			end
			ret
		.unicode_page:
			mov w1, 0x80
			mov x7, 0
			tail [iat_WideCharToMultiByte] using x8
		.args_error:
			mov x0, 2
			adr x1, .bad_args
			bl sys.write_cstr
			mov x0, 2
			b sys.exit
		.bad_args: byte "fatal: cannot represent command line in Windows code page\n", 0
		align 4
		.args_done:
		end
		mov x0, x19
		mov x1, x20
		bl sapphire.host_main
		mov x0, 0
		b sys.exit
	elseif_arch x86
		if_const cli_defined(SAP_WINDOWS_X64)
			and rsp, -16
			mov edi, sapphire.ARENA_SLAB_INIT
			call sys.mmap_anon
		else
		// Linux x86-64 ABI on entry: [rsp] = argc, [rsp+8] = argv[0], ...
		mov rbx, qword [rsp]        // rbx = argc
		lea rbp, [rsp + 8]          // rbp = argv
		and rsp, -16                // align rsp to 16 bytes before first call

		// Allocate initial bump slab via mmap(NULL, ARENA_SLAB_INIT, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
		xor edi, edi
		mov esi, sapphire.ARENA_SLAB_INIT
		mov edx, 3
		mov r10d, 0x22              // arg3 is r10 on Linux x86-64 syscall
		mov r8, -1
		xor r9d, r9d
		mov eax, lsys.SYS_MMAP
		syscall
		cmp rax, -4096
		ja .oom
		end

		// Initialize State at base of mmap (pin state = r15)
		mov r15, rax                // advise:ignore pin-clobber
		lea rdx, [rax + sapphire.ST_SIZE]
		mov qword [r15 + sapphire.ST_ARENA_CUR], rdx
		mov edx, sapphire.ARENA_SLAB_INIT
		add rdx, rax
		mov qword [r15 + sapphire.ST_ARENA_END], rdx
		mov qword [r15 + sapphire.ST_EVAL_REGION], -1

		// Allocate growable output buffer via dedicated mmap and tmp buffer from arena
		mov edi, sapphire.OUT_INIT_CAP
		call sys.mmap_anon
		mov qword [r15 + sapphire.ST_OUT_BUF], rax
		mov qword [r15 + sapphire.ST_OUT_MMAP], rax
		mov eax, sapphire.OUT_INIT_CAP
		mov qword [r15 + sapphire.ST_OUT_CAP], rax
		mov edi, 4096
		call sys.alloc
		mov qword [r15 + sapphire.ST_TMP_BUF], rax

		if_const cli_defined(SAP_WINDOWS_X64)
			call wx.arguments
			mov rdi, rax
			mov rsi, rdx
		else
			mov rdi, rbx
			mov rsi, rbp
		end
		call sapphire.host_main
		xor edi, edi
		jmp sys.exit
	end

.oom:
	do
		let fd @ abi.arg0, msg @ abi.arg1
		fd = 2
		addr.near @msg, .msg_oom
		invoke sys.write_cstr
		fd = 2
		tail_invoke sys.exit
	end
.msg_oom: byte "fatal: mmap failed\n", 0
