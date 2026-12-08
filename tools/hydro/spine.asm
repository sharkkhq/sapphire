// tools/hydro/spine.asm — Executable spine (Linux ELF64 or macOS Mach-O 64-bit), global state pin, _start bootstrap
// Supports AArch64 (--target aapcs64 / darwin_a64) and x86-64 (--target sysv_x64) with zero libc.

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
ehdr:
    emit mo_exe.hdr_minimal(entry=_start, base=ehdr, text_end=hydro.file_end, file_end=hydro.file_end, uuid0=0x72647968, uuid1=0x3436616f, uuid2=0x7261645f, uuid3=0x006e6977)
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

assert ehdr == 0x400000
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    dword elf.PT_LOAD           // PT_LOAD
    dword elf.PF_R | elf.PF_X   // PF_R | PF_X
    qword 0                     // p_offset
    qword ehdr                  // p_vaddr
    qword ehdr                  // p_paddr
    qword hydro.file_end - ehdr // p_filesz
    qword hydro.file_end - ehdr // p_memsz
    qword 0x1000                // p_align

assert $ - phdr == elf.Elf64Phdr.SIZE
end

// ---- Entry Point ----
align 4
_start:
if_abi darwin_a64
    mov x19, x0
    mov x20, x1

    // Mirror __TEXT to fixed org (0x200000000) for read-only qword pointer tables under MH_PIE
    movz x0, 0x2, lsl 32
    movz x1, (hydro.file_end - ehdr) & 0xffff
    movk x1, ((hydro.file_end - ehdr) >> 16) & 0xffff, lsl 16
    mov x2, dsys.PROT_READ | dsys.PROT_WRITE
    mov x3, dsys.MAP_PRIVATE | dsys.MAP_FIXED | dsys.MAP_ANON
    mov x4, -1
    mov x5, 0
    mov x16, dsys.SYS_MMAP
    svc 0x80
    b.cs .oom

    adrp x9, ehdr
    mov x10, x0
    movz x11, (hydro.file_end - ehdr) & 0xffff
    movk x11, ((hydro.file_end - ehdr) >> 16) & 0xffff, lsl 16
.hdar_cpy:
    ldr x12, [x9], 8
    str x12, [x10], 8
    subs x11, x11, 8
    b.gt .hdar_cpy

    movz x0, 0x2, lsl 32
    movz x1, (hydro.file_end - ehdr) & 0xffff
    movk x1, ((hydro.file_end - ehdr) >> 16) & 0xffff, lsl 16
    mov x2, dsys.PROT_READ
    mov x16, dsys.SYS_MPROTECT
    svc 0x80

    mov x0, 0
    mov x1, defs.ARENA_SLAB_INIT
    mov x2, dsys.PROT_READ | dsys.PROT_WRITE
    mov x3, dsys.MAP_PRIV_ANON
    mov x4, -1
    mov x5, 0
    mov x16, dsys.SYS_MMAP
    svc 0x80
    b.cs .oom

    mov x28, x0                         // advise:ignore pin-clobber
    add x1, x0, ((defs.State.SIZE + 15) & ~15)
    str x1, [x28, defs.State.arena_cur]
    mov x2, defs.ARENA_SLAB_INIT
    add x2, x0, x2
    str x2, [x28, defs.State.arena_end]

    bl sys.init_tables

    mov x0, x19
    mov x1, x20
    bl main.host_main
    b sys.exit
elseif_arch aarch64
    // Linux AArch64 ABI on entry: [sp] = argc, [sp+8] = argv[0], ...
    ldr x19, [sp]               // x19 = argc
    add x20, sp, 8              // x20 = argv

    // Allocate initial bump slab via mmap(NULL, ARENA_SLAB_INIT, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    mov x0, 0
    mov x1, defs.ARENA_SLAB_INIT
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, lsys.SYS_MMAP
    svc 0
    cmn x0, 4096
    b.hi .oom

    // Initialize State at base of zeroed mmap (pin state = x28)
    mov x28, x0                         // advise:ignore pin-clobber
    add x1, x0, ((defs.State.SIZE + 15) & ~15)
    str x1, [x28, defs.State.arena_cur]
    mov x2, defs.ARENA_SLAB_INIT
    add x2, x0, x2
    str x2, [x28, defs.State.arena_end]

    bl sys.init_tables

    // Call host_main(argc, argv) -> x0 = exit_code
    mov x0, x19
    mov x1, x20
    bl main.host_main
    b sys.exit
elseif_arch x86
    // Linux x86-64 ABI on entry: [rsp] = argc, [rsp+8] = argv[0], ...
    mov rbx, qword [rsp]        // rbx = argc
    lea rbp, [rsp + 8]          // rbp = argv
    and rsp, -16                // align rsp to 16 bytes before first call

    // Allocate initial bump slab via mmap(NULL, ARENA_SLAB_INIT, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    xor edi, edi
    mov esi, defs.ARENA_SLAB_INIT
    mov edx, 3
    mov r10d, 0x22              // arg3 is r10 on Linux x86-64 syscall
    mov r8, -1
    xor r9d, r9d
    mov eax, lsys.SYS_MMAP
    syscall
    cmp rax, -4096
    ja .oom

    // Initialize State at base of zeroed mmap (pin state = r15)
    mov r15, rax                        // advise:ignore pin-clobber
    lea rdx, [rax + ((defs.State.SIZE + 15) & ~15)]
    mov qword [r15 + defs.State.arena_cur], rdx
    mov edx, defs.ARENA_SLAB_INIT
    add rdx, rax
    mov qword [r15 + defs.State.arena_end], rdx

    call sys.init_tables

    // Call host_main(argc, argv) -> rax = exit_code
    mov rdi, rbx
    mov rsi, rbp
    call main.host_main
    mov rdi, rax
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
