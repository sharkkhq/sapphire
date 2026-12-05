// Host executable spine (Linux ELF64 header or macOS Mach-O 64-bit header, global state pin, _start bootstrap)
// Supports Linux AArch64 (--target aapcs64), Linux x86-64 (--target sysv_x64), and macOS ARM64 (--target darwin_a64).

if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

if_abi darwin_a64
    import "std/abi/macho64.asm" as mo
    import "std/abi/darwin.asm" as dsys
else
    import "std/abi/elf64.asm" as elf
    import "std/abi/linux.asm" as lsys
end

pin state @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

if_abi darwin_a64
// ---- Mach-O 64-bit ARM64 Executable Header ----
ehdr:
    dword mo.MH_MAGIC_64
    dword mo.CPU_TYPE_ARM64
    dword mo.CPU_SUBTYPE_ARM64_ALL
    dword mo.MH_EXECUTE
    dword 8                     // ncmds
    dword mach_cmds_end - mach_cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE
    dword 0

mach_cmds_start:
    // 1. LC_SEGMENT_64 __PAGEZERO (72 bytes)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

    // 2. LC_SEGMENT_64 __TEXT + __text section (152 bytes)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, kyogre.file_end - ehdr, 0, kyogre.file_end - ehdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - ehdr), kyogre.file_end - _start
    dword _start - ehdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    // 3. LC_SEGMENT_64 __LINKEDIT (72 bytes; codesign appends LC_CODE_SIGNATURE here)
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (kyogre.file_end - ehdr), mo.ARM64_PAGE_SIZE, kyogre.file_end - ehdr, 0
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    // 4. LC_LOAD_DYLINKER (32 bytes)
    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    // 5. LC_LOAD_DYLIB /usr/lib/libSystem.B.dylib (56 bytes)
    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f0000, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    // 6. LC_BUILD_VERSION (24 bytes, macOS 14.0)
    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    // 7. LC_UUID (24 bytes, deterministic for fixed-point byte identity)
    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x61346572, 0x61643436, 0x6e697772

    // 8. LC_MAIN (24 bytes)
    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - ehdr, 0

mach_cmds_end:
    fill 64, 0                  // headerpad room for codesign LC_CODE_SIGNATURE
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
    qword kyogre.file_end - ehdr // p_filesz
    qword kyogre.file_end - ehdr // p_memsz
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

    // Mirror __TEXT to fixed org (0x200000000) so read-only qword string tables work under MH_PIE ASLR
    movz x0, 0x2, lsl 32
    movz x1, (kyogre.file_end - ehdr) & 0xffff
    movk x1, ((kyogre.file_end - ehdr) >> 16) & 0xffff, lsl 16
    mov x2, dsys.PROT_READ | dsys.PROT_WRITE
    mov x3, dsys.MAP_PRIVATE | dsys.MAP_FIXED | dsys.MAP_ANON
    mov x4, -1
    mov x5, 0
    mov x16, dsys.SYS_MMAP
    svc 0x80
    b.cs .oom

    adrp x9, ehdr
    mov x10, x0
    movz x11, (kyogre.file_end - ehdr) & 0xffff
    movk x11, ((kyogre.file_end - ehdr) >> 16) & 0xffff, lsl 16
.dar_cpy:
    ldr x12, [x9], 8
    str x12, [x10], 8
    subs x11, x11, 8
    b.gt .dar_cpy

    // Lock shadow data mirror read-only
    movz x0, 0x2, lsl 32
    movz x1, (kyogre.file_end - ehdr) & 0xffff
    movk x1, ((kyogre.file_end - ehdr) >> 16) & 0xffff, lsl 16
    mov x2, dsys.PROT_READ
    mov x16, dsys.SYS_MPROTECT
    svc 0x80

    // Allocate the bump arena via mmap(NULL, ARENA_SIZE, PROT_RW, MAP_PRIV_ANON, -1, 0)
    mov x0, 0
    mov x1, kyogre.ARENA_SIZE
    mov x2, dsys.PROT_READ | dsys.PROT_WRITE
    mov x3, dsys.MAP_PRIV_ANON
    mov x4, -1
    mov x5, 0
    mov x16, dsys.SYS_MMAP
    svc 0x80
    b.cs .oom

    // Initialize State at base of mmap
    mov x28, x0                 // advise:ignore pin-clobber
    add x1, x0, kyogre.ST_SIZE
    str x1, [x28, kyogre.ST_ARENA_CUR]
    mov x2, kyogre.ARENA_SIZE
    add x2, x0, x2
    str x2, [x28, kyogre.ST_ARENA_END]
    mov x2, -1
    str x2, [x28, kyogre.ST_EVAL_REGION]

    // Allocate output buffer and tmp buffer
    mov x0, kyogre.OUT_CAP
    bl sys.alloc
    str x0, [x28, kyogre.ST_OUT_BUF]
    mov x0, kyogre.OUT_CAP
    str x0, [x28, kyogre.ST_OUT_CAP]
    mov x0, 4096
    bl sys.alloc
    str x0, [x28, kyogre.ST_TMP_BUF]

    mov x0, x19
    mov x1, x20
    bl kyogre.host_main
    mov x0, 0
    b sys.exit
elseif_arch aarch64
    // Linux AArch64 ABI on entry: [sp] = argc, [sp+8] = argv[0], ...
    ldr x19, [sp]               // x19 = argc
    add x20, sp, 8              // x20 = argv

    // Allocate the bump arena via mmap(NULL, ARENA_SIZE, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    mov x0, 0
    mov x1, kyogre.ARENA_SIZE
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
    add x1, x0, kyogre.ST_SIZE
    str x1, [x28, kyogre.ST_ARENA_CUR]
    mov x2, kyogre.ARENA_SIZE
    add x2, x0, x2
    str x2, [x28, kyogre.ST_ARENA_END]
    mov x2, -1
    str x2, [x28, kyogre.ST_EVAL_REGION]

    // Allocate output buffer and tmp buffer
    mov x0, kyogre.OUT_CAP
    bl sys.alloc
    str x0, [x28, kyogre.ST_OUT_BUF]
    mov x0, kyogre.OUT_CAP
    str x0, [x28, kyogre.ST_OUT_CAP]
    mov x0, 4096
    bl sys.alloc
    str x0, [x28, kyogre.ST_TMP_BUF]

    mov x0, x19
    mov x1, x20
    bl kyogre.host_main
    mov x0, 0
    b sys.exit
elseif_arch x86
    // Linux x86-64 ABI on entry: [rsp] = argc, [rsp+8] = argv[0], ...
    mov rbx, qword [rsp]        // rbx = argc
    lea rbp, [rsp + 8]          // rbp = argv
    and rsp, -16                // align rsp to 16 bytes before first call

    // Allocate the bump arena via mmap(NULL, ARENA_SIZE, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    xor edi, edi
    mov rsi, kyogre.ARENA_SIZE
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
    lea rdx, [rax + kyogre.ST_SIZE]
    mov qword [r15 + kyogre.ST_ARENA_CUR], rdx
    mov rdx, kyogre.ARENA_SIZE
    add rdx, rax
    mov qword [r15 + kyogre.ST_ARENA_END], rdx
    mov qword [r15 + kyogre.ST_EVAL_REGION], -1

    // Allocate output buffer and tmp buffer
    mov rdi, kyogre.OUT_CAP
    call sys.alloc
    mov qword [r15 + kyogre.ST_OUT_BUF], rax
    mov rax, kyogre.OUT_CAP
    mov qword [r15 + kyogre.ST_OUT_CAP], rax
    mov edi, 4096
    call sys.alloc
    mov qword [r15 + kyogre.ST_TMP_BUF], rax

    mov rdi, rbx
    mov rsi, rbp
    call kyogre.host_main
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
