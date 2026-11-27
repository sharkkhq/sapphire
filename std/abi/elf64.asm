// std/abi/elf64.asm — Layer 0: ELF64 ABI structures and constants (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

// ---- ELF Identification ----
ELF_MAG0    = 0x7f
ELF_MAG1    = 'E'
ELF_MAG2    = 'L'
ELF_MAG3    = 'F'

ELFCLASS32  = 1
ELFCLASS64  = 2

ELFDATA2LSB = 1
ELFDATA2MSB = 2

EV_CURRENT  = 1

ELFOSABI_NONE  = 0
ELFOSABI_LINUX = 3

// ---- Object File Types (e_type) ----
ET_NONE = 0
ET_REL  = 1
ET_EXEC = 2
ET_DYN  = 3
ET_CORE = 4

// ---- Machine Types (e_machine) ----
EM_386     = 3
EM_X86_64  = 62
EM_AARCH64 = 183

// ---- Program Header Types (p_type) ----
PT_NULL    = 0
PT_LOAD    = 1
PT_DYNAMIC = 2
PT_INTERP  = 3
PT_NOTE    = 4
PT_PHDR    = 6
PT_TLS     = 7
PT_GNU_STACK = 0x6474e551

// ---- Program Header Flags (p_flags) ----
PF_X = 1
PF_W = 2
PF_R = 4

// ---- ELF64 File Header (64 bytes) ----
struct Elf64Ehdr
    e_ident:     u8[16]
    e_type:      u16
    e_machine:   u16
    e_version:   u32
    e_entry:     u64
    e_phoff:     u64
    e_shoff:     u64
    e_flags:     u32
    e_ehsize:    u16
    e_phentsize: u16
    e_phnum:     u16
    e_shentsize: u16
    e_shnum:     u16
    e_shstrndx:  u16
end
assert Elf64Ehdr.SIZE == 64
assert Elf64Ehdr.e_entry == 24
assert Elf64Ehdr.e_phoff == 32

// ---- ELF64 Program Header (56 bytes) ----
struct Elf64Phdr
    p_type:   u32
    p_flags:  u32
    p_offset: u64
    p_vaddr:  u64
    p_paddr:  u64
    p_filesz: u64
    p_memsz:  u64
    p_align:  u64
end
assert Elf64Phdr.SIZE == 56
assert Elf64Phdr.p_vaddr == 16
assert Elf64Phdr.p_align == 48

// ---- ELF64 Section Header (64 bytes) ----
struct Elf64Shdr
    sh_name:      u32
    sh_type:      u32
    sh_flags:     u64
    sh_addr:      u64
    sh_offset:    u64
    sh_size:      u64
    sh_link:      u32
    sh_info:      u32
    sh_addralign: u64
    sh_entsize:   u64
end
assert Elf64Shdr.SIZE == 64
