// tools/hydro/spine.asm — ELF64 executable spine, global state pin, _start bootstrap
// Supports AArch64 (--abi aapcs64) and x86-64 (--abi sysv_x64) with zero libc.

if_arch aarch64
elseif_arch x86
    bits 64
else
    assert 0
end

import "../../std/abi/elf64.asm" as elf
import "../../std/abi/linux.asm" as lsys

pin state @ sysv_x64:r15, aapcs64:x28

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

// ---- Entry Point ----
align 4
_start:
if_arch aarch64
    // Linux AArch64 ABI on entry: [sp] = argc, [sp+8] = argv[0], ...
    ldr x19, [sp]               // x19 = argc
    add x20, sp, 8              // x20 = argv

    // Allocate the bump arena via mmap(NULL, ARENA_SIZE, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    mov x0, 0
    mov x1, defs.ARENA_SIZE
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, lsys.SYS_MMAP
    svc 0
    cmn x0, 4096
    b.hi .oom

    // Initialize State at base of zeroed mmap (pin state = x28)
    mov x28, x0
    add x1, x0, ((defs.State.SIZE + 15) & ~15)
    str x1, [x28, defs.State.arena_cur]
    mov x2, defs.ARENA_SIZE
    add x2, x0, x2
    str x2, [x28, defs.State.arena_end]

    // Pre-allocate output buffer
    mov x0, defs.OUT_CAP
    bl sys.alloc
    str x0, [x28, defs.State.out_buf]
    mov x0, defs.OUT_CAP
    str x0, [x28, defs.State.out_cap]
    str xzr, [x28, defs.State.out_len]

    // Pre-allocate token table
    mov x0, defs.MAX_TOKS * defs.Token.SIZE
    bl sys.alloc
    str x0, [x28, defs.State.toks]
    mov x0, defs.MAX_TOKS
    str x0, [x28, defs.State.tok_cap]

    // Pre-allocate AST node table (reserve node 0 as NK_NONE)
    mov x0, defs.MAX_NODES * defs.AstNode.SIZE
    bl sys.alloc
    str x0, [x28, defs.State.nodes]
    mov x0, defs.MAX_NODES
    str x0, [x28, defs.State.node_cap]
    mov x0, 1
    str x0, [x28, defs.State.node_cnt]

    // Pre-allocate type descriptor table
    mov x0, defs.MAX_TYPES * defs.TypeDesc.SIZE
    bl sys.alloc
    str x0, [x28, defs.State.types]
    mov x0, defs.MAX_TYPES
    str x0, [x28, defs.State.type_cap]

    // Pre-allocate symbol table (reserve sym 0 as SYMK_NONE)
    mov x0, defs.MAX_SYMS * defs.Sym.SIZE
    bl sys.alloc
    str x0, [x28, defs.State.syms]
    mov x0, defs.MAX_SYMS
    str x0, [x28, defs.State.sym_cap]
    mov x0, 1
    str x0, [x28, defs.State.sym_cnt]

    // Pre-allocate symbol hash table and scope start stack (zeroed from anon mmap)
    mov x0, defs.SYM_HT_BUCKETS * 8
    bl sys.alloc
    str x0, [x28, defs.State.sym_ht]
    mov x0, defs.MAX_SCOPE_DEPTH * 8
    bl sys.alloc
    str x0, [x28, defs.State.scope_starts]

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

    // Allocate the bump arena via mmap(NULL, ARENA_SIZE, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
    xor edi, edi
    mov esi, defs.ARENA_SIZE
    mov edx, 3
    mov r10d, 0x22              // arg3 is r10 on Linux x86-64 syscall
    mov r8, -1
    xor r9d, r9d
    mov eax, lsys.SYS_MMAP
    syscall
    cmp rax, -4096
    ja .oom

    // Initialize State at base of zeroed mmap (pin state = r15)
    mov r15, rax
    lea rdx, [rax + ((defs.State.SIZE + 15) & ~15)]
    mov qword [r15 + defs.State.arena_cur], rdx
    mov edx, defs.ARENA_SIZE
    add rdx, rax
    mov qword [r15 + defs.State.arena_end], rdx

    // Pre-allocate output buffer
    mov edi, defs.OUT_CAP
    call sys.alloc
    mov qword [r15 + defs.State.out_buf], rax
    mov eax, defs.OUT_CAP
    mov qword [r15 + defs.State.out_cap], rax
    mov qword [r15 + defs.State.out_len], 0

    // Pre-allocate token table
    mov edi, defs.MAX_TOKS * defs.Token.SIZE
    call sys.alloc
    mov qword [r15 + defs.State.toks], rax
    mov eax, defs.MAX_TOKS
    mov qword [r15 + defs.State.tok_cap], rax

    // Pre-allocate AST node table (reserve node 0 as NK_NONE)
    mov edi, defs.MAX_NODES * defs.AstNode.SIZE
    call sys.alloc
    mov qword [r15 + defs.State.nodes], rax
    mov eax, defs.MAX_NODES
    mov qword [r15 + defs.State.node_cap], rax
    mov qword [r15 + defs.State.node_cnt], 1

    // Pre-allocate type descriptor table
    mov edi, defs.MAX_TYPES * defs.TypeDesc.SIZE
    call sys.alloc
    mov qword [r15 + defs.State.types], rax
    mov eax, defs.MAX_TYPES
    mov qword [r15 + defs.State.type_cap], rax

    // Pre-allocate symbol table (reserve sym 0 as SYMK_NONE)
    mov edi, defs.MAX_SYMS * defs.Sym.SIZE
    call sys.alloc
    mov qword [r15 + defs.State.syms], rax
    mov eax, defs.MAX_SYMS
    mov qword [r15 + defs.State.sym_cap], rax
    mov qword [r15 + defs.State.sym_cnt], 1

    // Pre-allocate symbol hash table and scope start stack (zeroed from anon mmap)
    mov edi, defs.SYM_HT_BUCKETS * 8
    call sys.alloc
    mov qword [r15 + defs.State.sym_ht], rax
    mov edi, defs.MAX_SCOPE_DEPTH * 8
    call sys.alloc
    mov qword [r15 + defs.State.scope_starts], rax

    // Call host_main(argc, argv) -> rax = exit_code
    mov rdi, rbx
    mov rsi, rbp
    call main.host_main
    mov rdi, rax
    jmp sys.exit
end

.oom:
    do portable
        let fd @ abi.arg0, msg @ abi.arg1
        fd = 2
        addr.near @msg, .msg_oom
        invoke sys.write_cstr
        fd = 2
        tail_invoke sys.exit
    end
.msg_oom: byte "fatal: mmap failed\n", 0
