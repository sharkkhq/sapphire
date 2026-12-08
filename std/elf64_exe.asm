// std/elf64_exe.asm — Layer 1: Reusable Linux ELF64 Strict W^X Executable Header Templates
// Dependencies: Layer 0 (std/abi/elf64.asm).
// Emits 0 bytes on import. Instantiate parameterized `region` templates explicitly at file offset 0 (`org 0x400000`).
// Mirrors std/pe64_exe.asm and std/macho64_exe.asm: zero linker, zero C runtime, auto-selected machine type
// (`EM_X86_64` vs `EM_AARCH64` via `elf.ELF_HOST_MACHINE`), and automatic page-aligned segment math so
// ELF `p_offset % page_align == p_vaddr % page_align` always holds.

import "abi/elf64.asm" as elf

// Re-export header sizes for caller assertions
WX_HEADER_SIZE  = elf.ELF64_WX_HEADER_SIZE   // 232 bytes: Ehdr + RX + RW + PT_GNU_STACK
WX3_HEADER_SIZE = elf.ELF64_WX3_HEADER_SIZE  // 288 bytes: Ehdr + RX + RO + RW + PT_GNU_STACK

// ---- 1. 2-Segment W^X ELF64 Header (RX code/rodata + zero-filled RW BSS + NX stack) ----
// Emits 232 bytes. Callers only supply 3 required args: entry, text_end, mem_end.
// Preconditions:
//   - base is aligned to page_align (default 0x400000, page_align=0x1000)
//   - BSS symbols start at or after page-aligned text_end (i.e. `align 0x1000` before BSS)
//   - mem_end >= base + ((text_end - base + page_align - 1) & ~(page_align - 1))
region wx(entry, text_end, mem_end, base=0x400000, machine=elf.ELF_HOST_MACHINE, page_align=0x1000)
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
    word 3                              // e_phnum = 3 (RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK)
    word 0, 0, 0
    // PT_LOAD[0]: Read + Execute (code & read-only data)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword base
    qword base
    qword text_end - base
    qword text_end - base
    qword page_align
    // PT_LOAD[1]: Read + Write (zero-initialized BSS; non-executable)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W
    qword (text_end - base + page_align - 1) & ~(page_align - 1)
    qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
    qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
    qword 0
    qword mem_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
    qword page_align
    // PT_GNU_STACK: Read + Write (non-executable stack)
    dword elf.PT_GNU_STACK
    dword elf.PF_R | elf.PF_W
    qword 0, 0, 0, 0, 0, 16
end

// ---- 2. 2-Segment W^X ELF64 Header with Initialized RW Data + BSS + NX stack ----
// Emits 232 bytes. RW segment has initialized file data from page-aligned text_end up to data_end,
// followed by zero-filled BSS up to mem_end.
// Preconditions:
//   - base is aligned to page_align (default 0x400000, page_align=0x1000)
//   - Initialized RW data starts on a page_align boundary (`align 0x1000` before or after text_end)
//   - rw_vaddr <= data_end <= mem_end
region wx_data(entry, text_end, data_end, mem_end, base=0x400000, machine=elf.ELF_HOST_MACHINE, page_align=0x1000)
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
    word 3                              // e_phnum = 3 (RX PT_LOAD + RW PT_LOAD + NX PT_GNU_STACK)
    word 0, 0, 0
    // PT_LOAD[0]: Read + Execute (code & read-only data)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword base
    qword base
    qword text_end - base
    qword text_end - base
    qword page_align
    // PT_LOAD[1]: Read + Write (initialized .data + zero-initialized .bss; non-executable)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W
    qword (text_end - base + page_align - 1) & ~(page_align - 1)
    qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
    qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
    qword data_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
    qword mem_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
    qword page_align
    // PT_GNU_STACK: Read + Write (non-executable stack)
    dword elf.PT_GNU_STACK
    dword elf.PF_R | elf.PF_W
    qword 0, 0, 0, 0, 0, 16
end

// ---- 3. 3-Segment Strict W^X ELF64 Header (RX + RO + RW + NX stack) ----
// Emits 288 bytes. Separates .text (PF_R|PF_X), .rodata (PF_R), and .data/.bss (PF_R|PF_W)
// onto strictly page-disjoint segments in ascending virtual-address order.
// Preconditions:
//   - base is aligned to page_align (default 0x400000, page_align=0x1000; use 0x10000 for 64 KiB AArch64 kernels)
//   - .rodata starts at page-aligned text_end; .data starts at page-aligned ro_end
//   - ro_vaddr <= ro_end and rw_vaddr <= data_end <= mem_end
region wx3(entry, text_end, ro_end, data_end, mem_end, base=0x400000, machine=elf.ELF_HOST_MACHINE, page_align=0x1000)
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
    word 4                              // e_phnum = 4 (RX + RO + RW + NX PT_GNU_STACK)
    word 0, 0, 0
    // PT_LOAD[0]: Read + Execute (.text + ELF headers)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword base
    qword base
    qword text_end - base
    qword text_end - base
    qword page_align
    // PT_LOAD[1]: Read-Only (.rodata; explicitly non-writable and non-executable)
    dword elf.PT_LOAD
    dword elf.PF_R
    qword (text_end - base + page_align - 1) & ~(page_align - 1)
    qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
    qword base + ((text_end - base + page_align - 1) & ~(page_align - 1))
    qword ro_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
    qword ro_end - (base + ((text_end - base + page_align - 1) & ~(page_align - 1)))
    qword page_align
    // PT_LOAD[2]: Read + Write (.data + nobits .bss; non-executable)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W
    qword (ro_end - base + page_align - 1) & ~(page_align - 1)
    qword base + ((ro_end - base + page_align - 1) & ~(page_align - 1))
    qword base + ((ro_end - base + page_align - 1) & ~(page_align - 1))
    qword data_end - (base + ((ro_end - base + page_align - 1) & ~(page_align - 1)))
    qword mem_end - (base + ((ro_end - base + page_align - 1) & ~(page_align - 1)))
    qword page_align
    // PT_GNU_STACK: Read + Write (non-executable stack)
    dword elf.PT_GNU_STACK
    dword elf.PF_R | elf.PF_W
    qword 0, 0, 0, 0, 0, 16
end
