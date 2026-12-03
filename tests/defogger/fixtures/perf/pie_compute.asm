// tests/defogger/fixtures/perf/pie_compute.asm — PIE (ET_DYN, org 0) fixture for ASLR load-bias attribution
// Assembled at org 0 with ET_DYN so Linux loads it at a randomized ASLR address.

bits 64
org 0

ehdr:
    byte 0x7f, "E", "L", "F"
    byte 2, 1, 1, 0                 // ELFCLASS64, ELFDATA2LSB, EV_CURRENT, ELFOSABI_NONE
    qword 0                         // padding
    word 3                          // e_type = ET_DYN (PIE)
    word 0x3e                       // e_machine = EM_X86_64
    dword 1                         // e_version
    qword _start                    // e_entry (offset from load base)
    qword 64                        // e_phoff
    qword 0                         // e_shoff
    dword 0                         // e_flags
    word 64                         // e_ehsize
    word 56                         // e_phentsize
    word 1                          // e_phnum
    word 0, 0, 0                    // e_shentsize, e_shnum, e_shstrndx

phdr:
    dword 1                         // p_type = PT_LOAD
    dword 5                         // p_flags = PF_R | PF_X
    qword 0                         // p_offset
    qword 0                         // p_vaddr
    qword 0                         // p_paddr
    qword file_end                  // p_filesz
    qword file_end                  // p_memsz
    qword 4096                      // p_align

_start:
    mov r8, 1
    mov r9, 2
    mov r10, 3
    mov ecx, 25000000
.pie_loop:
    add r8, 7                       // PIE_HOT_LINE
    xor r8, r9
    add r9, r10
    add r10, 11
    dec ecx
    jnz .pie_loop

    xor edi, edi
    mov eax, 60                     // SYS_exit
    syscall

align 4096
file_end:
