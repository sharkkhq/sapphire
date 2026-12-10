// Host executable spine (Linux ELF64 header or macOS Mach-O 64-bit header, global state pin, _start bootstrap)
// Supports Linux AArch64 (--target aapcs64), Linux x86-64 (--target sysv_x64), and macOS ARM64 (--target darwin_a64).

if_arch aarch64
elseif_arch x86
	bits 64
else
	assert 0
end

if_abi darwin_a64
	import "std/macho64_exe.asm" as mo_exe
	import "std/abi/darwin.asm" as dsys
else
	import "std/abi/elf64.asm" as elf
	import "std/abi/linux.asm" as lsys
end

pin state @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

if_abi darwin_a64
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
	elseif_arch x86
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

		mov rdi, rbx
		mov rsi, rbp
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
