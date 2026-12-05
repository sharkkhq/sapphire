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

// ---- Reusable Parameterized W^X ELF64 Executable Header (232 bytes: Ehdr + RX + RW + NX-Stack) ----
// Emits 0 bytes on import. Usage:
//   ehdr:
//       emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)
// Precondition: text_end / rw_start are 0x1000-aligned so RX and RW never share a memory page!
ELF64_WX_HEADER_SIZE  = Elf64Ehdr.SIZE + 3 * Elf64Phdr.SIZE
ELF64_WX3_HEADER_SIZE = Elf64Ehdr.SIZE + 4 * Elf64Phdr.SIZE
assert ELF64_WX_HEADER_SIZE  == 232
assert ELF64_WX3_HEADER_SIZE == 288

if_arch aarch64
    ELF_HOST_MACHINE = EM_AARCH64
elseif_arch x86
    ELF_HOST_MACHINE = EM_X86_64
else
    ELF_HOST_MACHINE = EM_X86_64
end

region elf64_wx_header(entry, base, rx_size, rw_off, rw_vaddr, rw_filesz, rw_memsz, machine=ELF_HOST_MACHINE)
    byte ELF_MAG0, ELF_MAG1, ELF_MAG2, ELF_MAG3
    byte ELFCLASS64, ELFDATA2LSB, EV_CURRENT, ELFOSABI_NONE
    fill 8, 0
    word ET_EXEC
    word machine
    dword EV_CURRENT
    qword entry
    qword Elf64Ehdr.SIZE        // e_phoff = 64
    qword 0                     // e_shoff = 0
    dword 0                     // e_flags = 0
    word Elf64Ehdr.SIZE         // e_ehsize = 64
    word Elf64Phdr.SIZE         // e_phentsize = 56
    word 3                      // e_phnum = 3 (RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK)
    word 0, 0, 0
    // PT_LOAD[0]: Read + Execute (code & read-only data)
    dword PT_LOAD
    dword PF_R | PF_X
    qword 0
    qword base
    qword base
    qword rx_size
    qword rx_size
    qword 0x1000
    // PT_LOAD[1]: Read + Write (mutable data & zero-initialized BSS; non-executable!)
    dword PT_LOAD
    dword PF_R | PF_W
    qword rw_off
    qword rw_vaddr
    qword rw_vaddr
    qword rw_filesz
    qword rw_memsz
    qword 0x1000
    // PT_GNU_STACK: Read + Write (non-executable stack)
    dword PT_GNU_STACK
    dword PF_R | PF_W
    qword 0, 0, 0, 0, 0, 16
end

// ---- Reusable 3-Segment Strict W^X ELF64 Header (288 bytes: Ehdr + RX + RO + RW + NX-Stack) ----
// Emits 0 bytes on import. Usage:
//   ehdr:
//       emit elf.elf64_wx3_header(entry=_start, base=ehdr, rx_size=text_end - ehdr,
//           ro_off=ro_start - ehdr, ro_vaddr=ro_start, ro_size=ro_end - ro_start,
//           rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)
// Preconditions:
//   - base, ro_start, and rw_start are aligned to page_align (0x1000 default; use 0x10000 for 64 KiB AArch64 kernels)
//   - PT_LOAD segments are strictly page-disjoint in ascending virtual-address order (base < ro_vaddr < rw_vaddr)
//   - p_offset % page_align == p_vaddr % page_align for every PT_LOAD segment, and rw_filesz <= rw_memsz.
region elf64_wx3_header(entry, base, rx_size, ro_off, ro_vaddr, ro_size, rw_off, rw_vaddr, rw_filesz, rw_memsz, machine=ELF_HOST_MACHINE, page_align=0x1000)
    byte ELF_MAG0, ELF_MAG1, ELF_MAG2, ELF_MAG3
    byte ELFCLASS64, ELFDATA2LSB, EV_CURRENT, ELFOSABI_NONE
    fill 8, 0
    word ET_EXEC
    word machine
    dword EV_CURRENT
    qword entry
    qword Elf64Ehdr.SIZE        // e_phoff = 64
    qword 0                     // e_shoff = 0
    dword 0                     // e_flags = 0
    word Elf64Ehdr.SIZE         // e_ehsize = 64
    word Elf64Phdr.SIZE         // e_phentsize = 56
    word 4                      // e_phnum = 4 (RX + RO + RW + NX PT_GNU_STACK)
    word 0, 0, 0
    // PT_LOAD[0]: Read + Execute (.text + ELF headers)
    dword PT_LOAD
    dword PF_R | PF_X
    qword 0
    qword base
    qword base
    qword rx_size
    qword rx_size
    qword page_align
    // PT_LOAD[1]: Read-Only (.rodata; explicitly non-writable and non-executable)
    dword PT_LOAD
    dword PF_R
    qword ro_off
    qword ro_vaddr
    qword ro_vaddr
    qword ro_size
    qword ro_size
    qword page_align
    // PT_LOAD[2]: Read + Write (.data + nobits .bss; non-executable)
    dword PT_LOAD
    dword PF_R | PF_W
    qword rw_off
    qword rw_vaddr
    qword rw_vaddr
    qword rw_filesz
    qword rw_memsz
    qword page_align
    // PT_GNU_STACK: Read + Write (non-executable stack)
    dword PT_GNU_STACK
    dword PF_R | PF_W
    qword 0, 0, 0, 0, 0, 16
end
