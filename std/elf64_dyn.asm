// std/elf64_dyn.asm — Layer 1: Zero-Linker Linux ELF64 Dynamic Executable Header & Tables
// Dependencies: Layer 0 (std/abi/elf64.asm).
// Emits 0 bytes on import. Targets: `aapcs64`, `sysv_x64`.
//
// Enables pure Sapphire ELF64 binaries (zero C linker, zero crt1.o) to:
//   1. Declare PT_INTERP (/lib/ld-linux-aarch64.so.1 or /lib64/ld-linux-x86-64.so.2)
//   2. Import GOT symbols (dlopen/dlsym/dlclose/dlerror from libc.so.6) via .rela.dyn
//   3. Export arbitrary global functions & data objects via .dynsym + .hash so dlopen()'d
//      shared libraries (.so / CPython abi3 extensions) resolve back into the host binary!

module_version 1, 0, 0

import "abi/elf64.asm" as elf

// ---- ELF64 Dynamic Tags (d_tag) ----
DT_NULL     = 0
DT_NEEDED   = 1
DT_HASH     = 4
DT_STRTAB   = 5
DT_SYMTAB   = 6
DT_RELA     = 7
DT_RELASZ   = 8
DT_RELAENT  = 9
DT_STRSZ    = 10
DT_SYMENT   = 11

// ---- ELF64 Symbol Binding / Type ----
STB_GLOBAL  = 1
STT_OBJECT  = 1
STT_FUNC    = 2
ELF64_SYM_GLOBAL_FUNC = (STB_GLOBAL << 4) | STT_FUNC
ELF64_SYM_GLOBAL_OBJ  = (STB_GLOBAL << 4) | STT_OBJECT

// ---- ELF64 Relocations ----
R_X86_64_GLOB_DAT  = 6
R_AARCH64_GLOB_DAT = 1025

if_arch aarch64
	ELF_R_GLOB_DAT = R_AARCH64_GLOB_DAT
elseif_arch x86
	ELF_R_GLOB_DAT = R_X86_64_GLOB_DAT
else
	ELF_R_GLOB_DAT = 0
end

// ---- POSIX dlopen() Flags ----
RTLD_LAZY   = 1
RTLD_NOW    = 2
RTLD_LOCAL  = 0
RTLD_GLOBAL = 0x100

// ---- ELF64 Dynamic Header (64B Ehdr + 6 * 56B Phdr = 400B) ----
// Phdrs: PT_PHDR, PT_INTERP, PT_LOAD(RX), PT_LOAD(RW), PT_DYNAMIC, PT_GNU_STACK.
region wx_dyn(entry, interp_start, interp_end, dyn_start, dyn_end, text_end, data_end, mem_end, base=0x400000, machine=elf.ELF_HOST_MACHINE, page_align=0x10000)
	byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
	byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
	fill 8, 0
	word elf.ET_EXEC
	word machine
	dword elf.EV_CURRENT
	qword entry
	qword elf.Elf64Ehdr.SIZE            // e_phoff = 64
	qword 0                             // e_shoff = 0
	dword 0                             // e_flags = 0
	word elf.Elf64Ehdr.SIZE             // e_ehsize = 64
	word elf.Elf64Phdr.SIZE             // e_phentsize = 56
	word 6                              // e_phnum = 6
	word 0, 0, 0

// Phdr[0]: PT_PHDR
	dword elf.PT_PHDR
	dword elf.PF_R
	qword elf.Elf64Ehdr.SIZE
	qword base + elf.Elf64Ehdr.SIZE
	qword base + elf.Elf64Ehdr.SIZE
	qword 6 * elf.Elf64Phdr.SIZE
	qword 6 * elf.Elf64Phdr.SIZE
	qword 8

// Phdr[1]: PT_INTERP
	dword elf.PT_INTERP
	dword elf.PF_R
	qword interp_start - base
	qword interp_start
	qword interp_start
	qword interp_end - interp_start
	qword interp_end - interp_start
	qword 1

// Phdr[2]: PT_LOAD[0] Read + Execute (.interp, .hash, .dynsym, .dynstr, .rela.dyn, .text, .rodata)
	dword elf.PT_LOAD
	dword elf.PF_R | elf.PF_X
	qword 0
	qword base
	qword base
	qword text_end - base
	qword text_end - base
	qword page_align

// Phdr[3]: PT_LOAD[1] Read + Write (.dynamic, .got, .data, .bss)
	dword elf.PT_LOAD
	dword elf.PF_R | elf.PF_W
	qword (text_end - base + page_align - 1) & ~(page_align - 1)
	qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
	qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
	qword data_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
	qword mem_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
	qword page_align

// Phdr[4]: PT_DYNAMIC
	dword elf.PT_DYNAMIC
	dword elf.PF_R | elf.PF_W
	qword dyn_start - base
	qword dyn_start
	qword dyn_start
	qword dyn_end - dyn_start
	qword dyn_end - dyn_start
	qword 8

// Phdr[5]: PT_GNU_STACK (NX)
	dword elf.PT_GNU_STACK
	dword elf.PF_R | elf.PF_W
	qword 0, 0, 0, 0, 0, 16
end

// ---- Dynamic Linker Path (.interp) ----
region interp
	if_arch aarch64
		byte "/lib/ld-linux-aarch64.so.1", 0
	elseif_arch x86
		byte "/lib64/ld-linux-x86-64.so.2", 0
	end
end

// ---- Standard 5-Entry .dynsym Prefix (STN_UNDEF + dlopen/dlsym/dlclose/dlerror) ----
region sym_dl_imports(off_dlopen, off_dlsym, off_dlclose, off_dlerror)
	fill 24, 0
	dword off_dlopen
	byte ELF64_SYM_GLOBAL_FUNC, 0
	word 0
	qword 0, 0
	dword off_dlsym
	byte ELF64_SYM_GLOBAL_FUNC, 0
	word 0
	qword 0, 0
	dword off_dlclose
	byte ELF64_SYM_GLOBAL_FUNC, 0
	word 0
	qword 0, 0
	dword off_dlerror
	byte ELF64_SYM_GLOBAL_FUNC, 0
	word 0
	qword 0, 0
end

// ---- Standard 4-Entry .rela.dyn Table for GOT slots (syms 1..4) ----
region rela_dl_imports(got_dlopen, got_dlsym, got_dlclose, got_dlerror)
	qword got_dlopen,  (1 << 32) | ELF_R_GLOB_DAT, 0
	qword got_dlsym,   (2 << 32) | ELF_R_GLOB_DAT, 0
	qword got_dlclose, (3 << 32) | ELF_R_GLOB_DAT, 0
	qword got_dlerror, (4 << 32) | ELF_R_GLOB_DAT, 0
end

// ---- .dynamic Table for libc.so.6 (10 entries = 160 bytes) ----
region dynamic_libc(needed_off, hash_addr, strtab_addr, strtab_sz, symtab_addr, rela_addr, rela_sz)
	qword DT_NEEDED,  needed_off
	qword DT_HASH,    hash_addr
	qword DT_STRTAB,  strtab_addr
	qword DT_STRSZ,   strtab_sz
	qword DT_SYMTAB,  symtab_addr
	qword DT_SYMENT,  24
	qword DT_RELA,    rela_addr
	qword DT_RELASZ,  rela_sz
	qword DT_RELAENT, 24
	qword DT_NULL,    0
end
