// tools/defogger/core/pe.asm — First-class PE32/PE32+ module loader, export/import model,
// /proc/<pid>/maps discovery, MSVC demangling, and module symbol expression resolver.
// Dependencies: std/abi/linux.asm, std/os/linux.asm, std/os/linux_fs.asm, std/mem.hydro,
//               std/str.hydro, std/fmt.hydro, defogger/platform/linux/io.asm, defogger/core/cli_parse.asm
// Regions: bss, rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/os/linux_fs.asm" as lfs
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip

if_arch x86
    bits 64
end

// ---- Module kinds ----
MOD_UNKNOWN = 0
MOD_PE32    = 1
MOD_PE32P   = 2
MOD_ELF32   = 3
MOD_ELF64   = 4

PE_SIG      = 0x00004550
PE_MAGIC32  = 0x10b
PE_MAGIC64  = 0x20b
PE_DOS_MZ   = 0x5a4d

alias rva_to_file_off = rva_to_off

// ---- Dynamic vector (page-aligned mmap/mremap backing) ----
struct PeVec
    ptr: u64                    // +0  base pointer (mmap'd)
    len: u64                    // +8  element count
    cap: u64                    // +16 byte capacity (page multiple)
end
assert PeVec.SIZE == 24

// ---- Export Entry (40 bytes) ----
struct ExportEntry
    name_ptr:  u64              // +0  pointer into mapped PE image (or 0)
    name_len:  u32              // +8
    rva:       u32              // +12
    ordinal:   u32              // +16
    _pad0:     u32              // +20
    fwd_ptr:   u64              // +24 forwarder string pointer (or 0)
    fwd_len:   u32              // +32
    _pad1:     u32              // +36
end
assert ExportEntry.SIZE == 40
assert ExportEntry.rva == 12
assert ExportEntry.ordinal == 16
assert ExportEntry.fwd_ptr == 24

// ---- Import Entry (40 bytes) ----
struct ImportEntry
    dll_ptr:    u64             // +0  DLL name pointer (into mapped PE image)
    dll_len:    u32             // +8
    _pad0:      u32             // +12
    name_ptr:   u64             // +16 function name pointer (0 if by ordinal)
    name_len:   u32             // +24
    iat_rva:    u32             // +28 IAT slot RVA
    ordinal:    u32             // +32 ordinal (if by_ordinal)
    by_ordinal: u32             // +36 1 if imported by ordinal
end
assert ImportEntry.SIZE == 40
assert ImportEntry.name_ptr == 16
assert ImportEntry.iat_rva == 28

// ---- Module Entry (224 bytes) ----
struct ModuleEntry
    path:           u64         // +0  page allocation holding NUL-terminated path
    path_len:       u32         // +8
    path_cap:       u32         // +12 allocation size (page multiple)
    base:           u64         // +16 loaded base VA
    vend:           u64         // +24 mapped end VA
    size:           u64         // +32 module size in bytes
    kind:           u32         // +40 MOD_*
    pe_loaded:      u32         // +44 1 if PE headers/exports/imports parsed
    image_base:     u64         // +48 PE OptionalHeader.ImageBase
    entry_rva:      u32         // +56 PE AddressOfEntryPoint
    size_of_image:  u32         // +60 PE SizeOfImage
    image_file:     u64         // +64 mmap'd file bytes (PE only)
    image_size:     u64         // +72 mapped file length
    coff_off:       u64         // +80 file offset of COFF header
    opt_off:        u64         // +88 file offset of Optional Header
    sec_off:        u64         // +96 file offset of section headers
    opt_magic:      u32         // +104 0x10b / 0x20b
    num_sections:   u32         // +108
    num_rva_dirs:   u32         // +112
    size_of_headers:u32         // +116
    exp_dir_rva:    u32         // +120
    exp_dir_size:   u32         // +124
    imp_dir_rva:    u32         // +128
    imp_dir_size:   u32         // +132
    reloc_rva:      u32         // +136
    reloc_size:     u32         // +140
    tls_rva:        u32         // +144
    tls_size:       u32         // +148
    ordinal_base:   u32         // +152
    num_names:      u32         // +156
    exports:        u8[PeVec.SIZE]   // +160
    imports:        u8[PeVec.SIZE]   // +184
    flags:          u32         // +208 (1=from maps, 2=explicit pe load)
    _pad2:          u32         // +212
    machine:        u32         // +216 COFF Machine (0x014c i386 / 0x8664 AMD64)
    _pad4:          u32         // +220
    elf_phoff:      u64         // +224 ELF64 e_phoff
    elf_phnum:      u32         // +232 ELF64 e_phnum
    elf_phentsize:  u32         // +236 ELF64 e_phentsize
    elf_shoff:      u64         // +240 ELF64 e_shoff
    elf_shnum:      u32         // +248 ELF64 e_shnum
    elf_shentsize:  u32         // +252 ELF64 e_shentsize
    elf_shstrndx:   u32         // +256 ELF64 e_shstrndx
    elf_type:       u32         // +260 ELF64 e_type
end
assert ModuleEntry.SIZE == 264
assert ModuleEntry.base == 16
assert ModuleEntry.kind == 40
assert ModuleEntry.exports == 160
assert ModuleEntry.imports == 184

struct PeState
    mods: u8[PeVec.SIZE]        // +0 PeVec of ModuleEntry
end
assert PeState.SIZE == 24

if_arch x86_64
    // ---- Internal helpers ----
    contract _vec_reserve
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _vec_push
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract _alloc_str
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract _cstr_len_bounded
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _ci_eq
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _basename_ci_eq
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract _parse_hex
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract parse_mapping
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _read_dynamic
        inputs    rdi
        outputs   rax, rdx, rcx
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract _build_proc_path
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _module_push_owned
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 432
        stack_net 0
    end
    contract _module_new_copy
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 480
        stack_net 0
    end
    contract _parse_exports
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract _parse_imports
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract _parse_pe
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 624
        stack_net 0
    end
    contract _parse_elf
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract _pid_match_rank
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end

    // ---- Public API ----
    contract clear
        inputs    none
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract module_find_path
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract module_find_name
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract module_find_export
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, r8, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract module_find_export_ordinal
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract resolve_expr
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract find_module_va
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract module_kind_va
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, r8, r9, r10, flags
        stack_max 16
        stack_net 0
    end
    contract nearest_export
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract write_va_sym
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract rva_to_off
        inputs    rdi, rsi
        outputs   rax
        clobbers  rax, rcx, rdx, r8, r9, r11, flags
        stack_max 40
        stack_net 0
    end
    contract file_off_to_rva
        inputs    rdi, rsi
        outputs   rax
        clobbers  rax, rcx, rdx, r8, r9, r11, flags
        stack_max 40
        stack_net 0
    end
    contract va_to_rva
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract rva_to_va
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract demangle
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract module_load_pe
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 688
        stack_net 0
    end
    contract module_load_image
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 680
        stack_net 0
    end
    contract load_file
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 792
        stack_net 0
    end
    contract discover_pid
        inputs    rdi
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 912
        stack_net 0
    end
    contract dominant_kind
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 48
        stack_net 0
    end
    contract find_pid_name
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9200
        stack_net 0
    end
    contract print_pid_tree
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2480
        stack_net 0
    end
end

region bss, nobits, align=16
if_arch x86_64
    _g_pe: reserve PeState, align=16
end
end

region rodata, align=8
if_arch x86_64
    _s_procdir:     byte "/proc", 0
    _s_proc:        byte "/proc/", 0
    _s_comm:        byte "comm", 0
    _s_cmdline:     byte "cmdline", 0
    _s_maps:        byte "maps", 0
    _s_status:      byte "status", 0
    _s_sb1:         byte " (", 0
    _s_sb2:         byte "!", 0
    _s_sb3:         byte "#", 0
    _s_sb4:         byte "+", 0
    _s_sb5:         byte ")", 0
    _s_colon2:      byte "::", 0
    _s_dash:        byte "-", 0
    _s_space:       byte " ", 0
    _s_ppid:        byte "PPid:", 0
    _s_mz:          byte "MZ", 0
    _s_elf:         byte 0x7f, 'E', 'L', 'F', 0
end
end

region text
if_arch x86_64
    // _vec_reserve(vec=rdi, need_bytes=rsi) -> rax=1/0
    _vec_reserve:
        frame save rbx, r12, r13, r14, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, qword [rbx + PeVec.cap]
            cmp r12, r13
            jbe .ok
            mov r14, r13
            test r14, r14
            jnz .grow_lp
            mov r14d, 4096
        .grow_lp:
            cmp r14, r12
            jae .rounded
            test r14, r14
            js .fail
            shl r14, 1
            jmp .grow_lp
        .rounded:
            add r14, 4095
            jc .fail
            and r14, -4096
            mov rdi, qword [rbx + PeVec.ptr]
            test rdi, rdi
            jnz .do_remap
            mov rdi, r14
            mov esi, sys.PROT_READ | sys.PROT_WRITE
            call linux.mmap_anon
            test rax, rax
            js .fail
            mov qword [rbx + PeVec.ptr], rax
            mov qword [rbx + PeVec.cap], r14
            mov eax, 1
            jmp .out
        .do_remap:
            mov rsi, qword [rbx + PeVec.cap]
            mov rdx, r14
            mov ecx, sys.MREMAP_MAYMOVE
            call linux.mremap
            test rax, rax
            js .fail
            mov qword [rbx + PeVec.ptr], rax
            mov qword [rbx + PeVec.cap], r14
        .ok:
            mov eax, 1
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _vec_push(vec=rdi, elem_size=rsi, src=rdx) -> rax=new_element_ptr or 0
    _vec_push:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, rdx
            mov r14, qword [rbx + PeVec.len]
            lea r15, [r14 + 1]
            imul r15, r12
            mov rdi, rbx
            mov rsi, r15
            call _vec_reserve
            test rax, rax
            jz .fail
            mov rax, qword [rbx + PeVec.ptr]
            mov rcx, r14
            imul rcx, r12
            add rax, rcx
            mov r15, rax
            lea rdx, [r14 + 1]
            mov qword [rbx + PeVec.len], rdx
            mov rdi, r15
            mov rsi, r13
            mov rdx, r12
            call mem.copy
            mov rax, r15
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _alloc_str(src=rdi, len=rsi) -> (rax=page ptr or 0, rdx=page cap)
    _alloc_str:
        frame save rbx, r12, r13, r14, align 16
            mov rbx, rdi
            mov r12, rsi
            lea r13, [r12 + 1]
            add r13, 4095
            and r13, -4096
            mov rdi, r13
            mov esi, sys.PROT_READ | sys.PROT_WRITE
            call linux.mmap_anon
            test rax, rax
            js .fail
            mov r14, rax
            mov rdi, r14
            mov rsi, rbx
            mov rdx, r12
            call mem.copy
            mov byte [r14 + r12], 0
            mov rax, r14
            mov rdx, r13
            jmp .out
        .fail:
            xor eax, eax
            xor edx, edx
        .out:
        end
        ret

    // _cstr_len_bounded(ptr=rdi, end=rsi) -> rax=len
    _cstr_len_bounded:
        mov rax, rdi
    .lp:
        cmp rax, rsi
        jae .fin_len
        cmp byte [rax], 0
        je .fin_len
        inc rax
        jmp .lp
    .fin_len:
        sub rax, rdi
        ret

    // _ci_eq(p1=rdi, l1=rsi, p2=rdx, l2=rcx) -> rax=1/0
    _ci_eq:
        xor eax, eax
        cmp rsi, rcx
        jne .no
        xor r8d, r8d
    .lp:
        cmp r8, rsi
        jae .yes
        movzx r9d, byte [rdi + r8]
        movzx r10d, byte [rdx + r8]
        cmp r9b, 'A'
        jb .l1
        cmp r9b, 'Z'
        ja .l1
        add r9b, 32
    .l1:
        cmp r10b, 'A'
        jb .l2
        cmp r10b, 'Z'
        ja .l2
        add r10b, 32
    .l2:
        cmp r9b, r10b
        jne .no
        inc r8
        jmp .lp
    .yes:
        mov eax, 1
    .no:
        ret

    // _basename_ci_eq(path=rdi, plen=rsi, query=rdx, qlen=rcx) -> rax=1/0
    _basename_ci_eq:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, rdx
            mov r14, rcx
        xor r15d, r15d
        xor ecx, ecx
    .find_sep:
        cmp rcx, r12
        jae .sep_done
        movzx eax, byte [rbx + rcx]
        cmp al, '/'
        je .sep_set
        cmp al, 92
        jne .sep_nx
    .sep_set:
        lea r15, [rcx + 1]
    .sep_nx:
        inc rcx
        jmp .find_sep
    .sep_done:
        lea rdi, [rbx + r15]
        mov rsi, r12
        sub rsi, r15
        mov rdx, r13
        mov rcx, r14
        call _ci_eq
        test rax, rax
        jnz .yes
        // Try stem (strip extension) if query has no '.'
        xor ecx, ecx
    .q_has_dot:
        cmp rcx, r14
        jae .try_stem
        cmp byte [r13 + rcx], '.'
        je .try_full_suffix
        inc rcx
        jmp .q_has_dot
    .try_stem:
        // basename = [rbx+r15, r12); find last '.'
        mov r8, r12
    .stem_lp:
        cmp r8, r15
        jbe .try_full_suffix
        dec r8
        cmp byte [rbx + r8], '.'
        jne .stem_lp
        lea rdi, [rbx + r15]
        mov rsi, r8
        sub rsi, r15
        mov rdx, r13
        mov rcx, r14
        call _ci_eq
        test rax, rax
        jnz .yes
    .try_full_suffix:
        cmp r14, r12
        ja .no
        mov r8, r12
        sub r8, r14
        // Equal length only removes the need for a separator. Compare the
        // actual bytes before selecting a module or attaching to a process.
        jz .suffix_cmp
        movzx eax, byte [rbx + r8 - 1]
        cmp al, '/'
        je .suffix_cmp
        cmp al, 92
        jne .no
    .suffix_cmp:
        lea rdi, [rbx + r8]
        mov rsi, r14
        mov rdx, r13
        mov rcx, r14
        call _ci_eq
        test rax, rax
        jnz .yes
    .no:
        xor eax, eax
        jmp .out
    .yes:
        mov eax, 1
    .out:
        end
        ret

    // _parse_hex(ptr=rdi, end=rsi) -> (rax=val, rdx=next_ptr or 0)
    _parse_hex:
        xor eax, eax
        xor r8d, r8d            // digit count
        mov r9, rdi
    .lp:
        cmp r9, rsi
        jae .done
        movzx ecx, byte [r9]
        cmp cl, '0'
        jb .done
        cmp cl, '9'
        jbe .dec
        cmp cl, 'a'
        jb .up
        cmp cl, 'f'
        jbe .lo
        jmp .done
    .up:
        cmp cl, 'A'
        jb .done
        cmp cl, 'F'
        ja .done
        sub cl, 'A' - 10
        jmp .acc
    .lo:
        sub cl, 'a' - 10
        jmp .acc
    .dec:
        sub cl, '0'
    .acc:
        shl rax, 4
        or rax, rcx
        inc r8d
        inc r9
        jmp .lp
    .done:
        test r8d, r8d
        jz .bad
        mov rdx, r9
        ret
    .bad:
        xor edx, edx
        ret

    // parse_mapping(start=rdi, end=rsi, out=rdx) -> rax=1 file, 2 special/anonymous, 0 invalid; rdx=permissions
    // out: +0=start, +8=end, +16=offset, +24=path_ptr, +32=path_len
    parse_mapping:
        frame save rbx, r12, r13, r14, align 16
            mov r12, rsi
            mov r13, rdx
            mov r14, rdi
            mov rdi, r14
            mov rsi, r12
            call _parse_hex
            test rdx, rdx
            jz .fail
            mov qword [r13 + 0], rax
            cmp byte [rdx], '-'
            jne .fail
            lea r14, [rdx + 1]
            mov rdi, r14
            mov rsi, r12
            call _parse_hex
            test rdx, rdx
            jz .fail
            mov qword [r13 + 8], rax
            mov r14, rdx
            // skip whitespace after range
        .sk1:
            cmp r14, r12
            jae .fail
            movzx eax, byte [r14]
            cmp al, ' '
            je .sk1_i
            cmp al, 9
            jne .field_perms
        .sk1_i:
            inc r14
            jmp .sk1
        .field_perms:
            lea rax, [r14 + 4]
            cmp rax, r12
            ja .fail
            mov ebx, dword [r14]
            // skip perms token
        .fp_lp:
            cmp r14, r12
            jae .fail
            movzx eax, byte [r14]
            cmp al, ' '
            je .fp_done
            cmp al, 9
            je .fp_done
            inc r14
            jmp .fp_lp
        .fp_done:
            // skip whitespace
        .sk2:
            cmp r14, r12
            jae .fail
            movzx eax, byte [r14]
            cmp al, ' '
            je .sk2_i
            cmp al, 9
            jne .parse_off
        .sk2_i:
            inc r14
            jmp .sk2
        .parse_off:
            mov rdi, r14
            mov rsi, r12
            call _parse_hex
            test rdx, rdx
            jz .fail
            mov qword [r13 + 16], rax
            mov r14, rdx
            // skip field4 (dev)
        .sk3:
            cmp r14, r12
            jae .fail
            movzx eax, byte [r14]
            cmp al, ' '
            je .sk3_i
            cmp al, 9
            jne .field_dev
        .sk3_i:
            inc r14
            jmp .sk3
        .field_dev:
        .fd_lp:
            cmp r14, r12
            jae .fail
            movzx eax, byte [r14]
            cmp al, ' '
            je .fd_done
            cmp al, 9
            je .fd_done
            inc r14
            jmp .fd_lp
        .fd_done:
        .sk4:
            cmp r14, r12
            jae .fail
            movzx eax, byte [r14]
            cmp al, ' '
            je .sk4_i
            cmp al, 9
            jne .field_ino
        .sk4_i:
            inc r14
            jmp .sk4
        .field_ino:
        .fi_lp:
            cmp r14, r12
            jae .path_empty
            movzx eax, byte [r14]
            cmp al, ' '
            je .fi_done
            cmp al, 9
            je .fi_done
            inc r14
            jmp .fi_lp
        .fi_done:
        .sk5:
            cmp r14, r12
            jae .path_empty
            movzx eax, byte [r14]
            cmp al, ' '
            je .sk5_i
            cmp al, 9
            jne .have_path
        .sk5_i:
            inc r14
            jmp .sk5
        .have_path:
            mov r8, r12
        .trim:
            cmp r8, r14
            jbe .path_empty
            movzx eax, byte [r8 - 1]
            cmp al, ' '
            je .tr_dec
            cmp al, 9
            je .tr_dec
            cmp al, 13
            jne .path_ok
        .tr_dec:
            dec r8
            jmp .trim
        .path_empty:
            mov r8, r14
        .path_ok:
            mov qword [r13 + 24], r14
            mov rax, r8
            sub rax, r14
            mov qword [r13 + 32], rax
            mov edx, ebx
            test rax, rax
            jz .special
            cmp byte [r14], '['
            je .special
            mov eax, 1
            jmp .out
        .special:
            mov eax, 2
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _read_dynamic(path=rdi) -> (rax=buf or 0, rdx=len)
    _read_dynamic:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi
            mov rdi, sys.AT_FDCWD
            mov rsi, rbx
            mov edx, sys.O_RDONLY | sys.O_CLOEXEC
            xor ecx, ecx
            call linux.openat
            test rax, rax
            js .fail0
            mov r15, rax            // fd
            mov edi, 65536
            mov esi, sys.PROT_READ | sys.PROT_WRITE
            call linux.mmap_anon
            test rax, rax
            js .close_fail
            mov r12, rax            // buf
            mov r13d, 65536 // cap
            xor r14d, r14d          // len
        .rd_lp:
            cmp r14, r13
            jb .have_space
            mov rdi, r12
            mov rsi, r13
            mov rdx, r13
            shl rdx, 1
            mov ecx, sys.MREMAP_MAYMOVE
            call linux.mremap
            test rax, rax
            js .unmap_fail
            mov r12, rax
            shl r13, 1
        .have_space:
            mov rdi, r15
            lea rsi, [r12 + r14]
            mov rdx, r13
            sub rdx, r14
            call linux.read
            test rax, rax
            js .unmap_fail
            jz .done
            add r14, rax
            jmp .rd_lp
        .done:
            mov rdi, r15
            call linux.close
            test r14, r14
            jz .empty_fail
            mov rax, r12
            mov rdx, r14
            mov rcx, r13
            jmp .out
        .empty_fail:
            mov rdi, r12
            mov rsi, r13
            call linux.munmap
            jmp .fail0
        .unmap_fail:
            mov rdi, r12
            mov rsi, r13
            call linux.munmap
        .close_fail:
            mov rdi, r15
            call linux.close
        .fail0:
            xor eax, eax
            xor edx, edx
            xor ecx, ecx
        .out:
        end
        ret

    // _build_proc_path(pid=rdi, suffix_cstr=rsi, out=rdx) -> rax=1/0
    _build_proc_path:
        frame save rbx, r12, r13, align 16
            mov r13, rdi
            mov r12, rsi
            mov rbx, rdx
            mov byte [rbx + 0], '/'
            mov byte [rbx + 1], 'p'
            mov byte [rbx + 2], 'r'
            mov byte [rbx + 3], 'o'
            mov byte [rbx + 4], 'c'
            mov byte [rbx + 5], '/'
            lea rdi, [rbx + 6]
            mov esi, 24
            mov rdx, r13
            call fmt.u64_dec
            test rdx, rdx
            jz .fail
            lea r8, [rbx + 6 + rax]
            mov byte [r8], '/'
            inc r8
            xor ecx, ecx
        .cp:
            mov al, byte [r12 + rcx]
            mov byte [r8 + rcx], al
            test al, al
            jz .done
            inc ecx
            cmp ecx, 128
            jb .cp
            mov byte [r8 + 127], 0
        .done:
            mov eax, 1
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _module_push_owned(path=rdi, path_len=rsi, path_cap=rdx, base=rcx, end=r8, flags=r9d)
    //   -> rax=ModuleEntry* or 0
    _module_push_owned:
        frame save rbx, r12, r13, r14, r15, locals(ent: u8[264]), align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, rdx
            mov r14, rcx
            mov r15, r8
            mov dword [rsp + ModuleEntry.flags], r9d
            // zero local entry ModuleEntry.SIZE bytes (flags written after zeroing)
            xor eax, eax
            xor ecx, ecx
        .z_lp:
            mov qword [rsp + rcx], rax
            add rcx, 8
            cmp rcx, ModuleEntry.SIZE
            jb .z_lp
            mov qword [rsp + ModuleEntry.path], rbx
            mov dword [rsp + ModuleEntry.path_len], r12d
            mov dword [rsp + ModuleEntry.path_cap], r13d
            mov qword [rsp + ModuleEntry.base], r14
            mov qword [rsp + ModuleEntry.vend], r15
            mov rax, r15
            sub rax, r14
            jns .sz_ok
            xor eax, eax
        .sz_ok:
            mov qword [rsp + ModuleEntry.size], rax
            mov dword [rsp + ModuleEntry.flags], r9d
            lea rdi, [_g_pe]
            mov esi, ModuleEntry.SIZE
            lea rdx, [rsp]
            call _vec_push
        .out:
        end
        ret

    // _module_new_copy(path=rdi, path_len=rsi, base=rdx, end=rcx, flags=r8d) -> rax=ModuleEntry*
    _module_new_copy:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, rdx
            mov r14, rcx
            mov r15d, r8d
            mov rdi, rbx
            mov rsi, r12
            call _alloc_str
            test rax, rax
            jz .fail
            mov rdi, rax            // path ptr
            mov rsi, r12            // path len
            mov rcx, r13
            mov r8, r14
            mov r9d, r15d
            call _module_push_owned
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // clear() — unmap all dynamically owned module data and reset table length
    clear:
        frame save rbx, r12, r13, r14, r15, align 16
            lea rbx, [_g_pe]
            mov r12, qword [rbx + PeVec.ptr]
            mov r13, qword [rbx + PeVec.len]
            test r12, r12
            jz .done
            xor r14d, r14d
        .lp:
            cmp r14, r13
            jae .done
            imul rax, r14, ModuleEntry.SIZE
            lea r15, [r12 + rax]
            mov rdi, qword [r15 + ModuleEntry.path]
            test rdi, rdi
            jz .no_path
            mov esi, dword [r15 + ModuleEntry.path_cap]
            test esi, esi
            jz .no_path
            call linux.munmap
        .no_path:
            mov rdi, qword [r15 + ModuleEntry.image_file]
            test rdi, rdi
            jz .no_img
            mov rsi, qword [r15 + ModuleEntry.image_size]
            test rsi, rsi
            jz .no_img
            call linux.munmap
        .no_img:
            mov rdi, qword [r15 + ModuleEntry.exports + PeVec.ptr]
            test rdi, rdi
            jz .no_exp
            mov rsi, qword [r15 + ModuleEntry.exports + PeVec.cap]
            test rsi, rsi
            jz .no_exp
            call linux.munmap
        .no_exp:
            mov rdi, qword [r15 + ModuleEntry.imports + PeVec.ptr]
            test rdi, rdi
            jz .nx
            mov rsi, qword [r15 + ModuleEntry.imports + PeVec.cap]
            test rsi, rsi
            jz .nx
            call linux.munmap
        .nx:
            inc r14
            jmp .lp
        .done:
            mov qword [rbx + PeVec.len], 0
        end
        ret

    // module_find_path(path=rdi, path_len=rsi) -> ModuleEntry* or 0
    module_find_path:
        mov r8, qword [_g_pe + PeVec.ptr]
        test r8, r8
        jz .none
        mov r9, qword [_g_pe + PeVec.len]
        xor ecx, ecx
    .lp:
        cmp rcx, r9
        jae .none
        imul rax, rcx, ModuleEntry.SIZE
        lea r10, [r8 + rax]
        cmp dword [r10 + ModuleEntry.path_len], esi
        jne .nx
        mov r11, qword [r10 + ModuleEntry.path]
        xor edx, edx
    .cmp:
        cmp rdx, rsi
        jae .hit
        mov al, byte [r11 + rdx]
        cmp al, byte [rdi + rdx]
        jne .nx
        inc rdx
        jmp .cmp
    .hit:
        mov rax, r10
        ret
    .nx:
        inc rcx
        jmp .lp
    .none:
        xor eax, eax
        ret

    // module_find_name(name=rdi, name_len=rsi) -> ModuleEntry* or 0
    module_find_name:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[16]), align 16
            mov r12, rdi
            mov r13, rsi
            mov r14, qword [_g_pe + PeVec.ptr]
            mov r15, qword [_g_pe + PeVec.len]
            xor ebx, ebx
        .lp:
            cmp rbx, r15
            jae .none
            imul rax, rbx, ModuleEntry.SIZE
            lea r8, [r14 + rax]
            mov qword [rsp + 0], r8
            mov rdi, qword [r8 + ModuleEntry.path]
            mov esi, dword [r8 + ModuleEntry.path_len]
            mov rdx, r12
            mov rcx, r13
            call _basename_ci_eq
            test rax, rax
            jnz .hit
            inc rbx
            jmp .lp
        .hit:
            mov rax, qword [rsp + 0]
            jmp .out
        .none:
            xor eax, eax
        .out:
        end
        ret

    // module_find_export(mod=rdi, name= rsi, name_len=rdx) -> ExportEntry* or 0
    module_find_export:
        mov r8, qword [rdi + ModuleEntry.exports + PeVec.ptr]
        mov r9, qword [rdi + ModuleEntry.exports + PeVec.len]
        test r8, r8
        jz .none
        xor ecx, ecx
    .lp:
        cmp rcx, r9
        jae .none
        imul rax, rcx, ExportEntry.SIZE
        lea r10, [r8 + rax]
        mov r11, qword [r10 + ExportEntry.name_ptr]
        test r11, r11
        jz .nx
        mov eax, dword [r10 + ExportEntry.name_len]
        cmp rax, rdx
        jne .nx
        xor eax, eax
    .cmp:
        cmp rax, rdx
        jae .hit
        movzx r8d, byte [r11 + rax]
        cmp r8b, byte [rsi + rax]
        jne .cmp_no
        inc rax
        jmp .cmp
    .cmp_no:
        mov r8, qword [rdi + ModuleEntry.exports + PeVec.ptr]
        inc rcx
        jmp .lp
    .hit:
        mov rax, r10
        ret
    .nx:
        inc rcx
        jmp .lp
    .none:
        xor eax, eax
        ret

    // module_find_export_ordinal(mod=rdi, ord=rsi) -> ExportEntry* or 0
    module_find_export_ordinal:
        mov r8, qword [rdi + ModuleEntry.exports + PeVec.ptr]
        mov r9, qword [rdi + ModuleEntry.exports + PeVec.len]
        xor ecx, ecx
    .lp:
        cmp rcx, r9
        jae .none
        imul rax, rcx, ExportEntry.SIZE
        lea r10, [r8 + rax]
        cmp dword [r10 + ExportEntry.ordinal], esi
        je .hit
        inc rcx
        jmp .lp
    .hit:
        mov rax, r10
        ret
    .none:
        xor eax, eax
        ret

    // resolve_expr(ptr=rdi, len=rsi) -> (rax=va, rdx=ok)
    // Accepts @<module>, @<module>+0x<rva>, @<module>!<export>, <module>!<export>, module!#ord
    resolve_expr:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[64]), align 16
            mov rbx, rdi
            mov r12, rsi
            lea r13, [rdi + rsi]    // end
            mov r14, rdi
            cmp r14, r13
            jae .fail
            cmp byte [r14], '@'
            jne .scan_delim
            inc r14
        .scan_delim:
            mov r15, r14
        .scan_lp:
            cmp r15, r13
            jae .no_delim
            movzx eax, byte [r15]
            cmp al, '+'
            je .have_delim
            cmp al, '!'
            je .have_delim
            inc r15
            jmp .scan_lp
        .no_delim:
            // @module (bare) only
            mov rdi, r14
            mov rsi, r13
            sub rsi, r14
            call module_find_name
            test rax, rax
            jz .fail
            mov rax, qword [rax + ModuleEntry.base]
            mov edx, 1
            jmp .out
        .have_delim:
            mov qword [rsp + 0], rax  // delim char (low byte)
            // module name = [r14, r15)
            mov rdi, r14
            mov rsi, r15
            sub rsi, r14
            test rsi, rsi
            jz .fail
            call module_find_name
            test rax, rax
            jz .fail
            mov qword [rsp + 8], rax  // ModuleEntry*
            cmp byte [rsp + 0], '+'
            je .do_plus
            // '!' export
            lea r14, [r15 + 1]
            cmp r14, r13
            jae .fail
            cmp byte [r14], '#'
            je .do_ord
            mov rdi, qword [rsp + 8]
            mov rsi, r14
            mov rdx, r13
            sub rdx, r14
            call module_find_export
            test rax, rax
            jz .fail
            jmp .have_export
        .do_ord:
            inc r14
            mov rdi, r14
            mov rsi, r13
            sub rsi, r14
            call clip.parse_u64
            test rdx, rdx
            jz .fail
            mov rdi, qword [rsp + 8]
            mov rsi, rax
            call module_find_export_ordinal
            test rax, rax
            jz .fail
        .have_export:
            mov rcx, qword [rsp + 8]
            mov rcx, qword [rcx + ModuleEntry.base]
            mov edx, dword [rax + ExportEntry.rva]
            add rcx, rdx
            mov rax, rcx
            mov edx, 1
            jmp .out
        .do_plus:
            lea r14, [r15 + 1]
            cmp r14, r13
            jae .fail
            mov rdi, r14
            mov rsi, r13
            sub rsi, r14
            call clip.parse_u64
            test rdx, rdx
            jz .fail
            mov rcx, qword [rsp + 8]
            mov rcx, qword [rcx + ModuleEntry.base]
            add rax, rcx
            mov edx, 1
            jmp .out
        .fail:
            xor eax, eax
            xor edx, edx
        .out:
        end
        ret

    // find_module_va(va=rdi) -> ModuleEntry* or 0
    find_module_va:
        mov r8, qword [_g_pe + PeVec.ptr]
        test r8, r8
        jz .none
        mov r9, qword [_g_pe + PeVec.len]
        xor ecx, ecx
    .lp:
        cmp rcx, r9
        jae .none
        imul rax, rcx, ModuleEntry.SIZE
        lea r10, [r8 + rax]
        mov rdx, qword [r10 + ModuleEntry.base]
        cmp rdi, rdx
        jb .nx
        mov rax, qword [r10 + ModuleEntry.size]
        test rax, rax
        jnz .have_sz
        mov rax, qword [r10 + ModuleEntry.vend]
        sub rax, rdx
    .have_sz:
        add rdx, rax
        cmp rdi, rdx
        jb .hit
    .nx:
        inc rcx
        jmp .lp
    .hit:
        mov rax, r10
        ret
    .none:
        xor eax, eax
        ret

    // module_kind_va(va=rdi) -> rax=MOD_* for module containing va (0 if none)
    module_kind_va:
        call find_module_va
        test rax, rax
        jz .none
        mov eax, dword [rax + ModuleEntry.kind]
        ret
    .none:
        xor eax, eax
        ret

    // nearest_export(mod=rdi, rva=rsi) -> ExportEntry* or 0 (largest export.rva <= rva)
    nearest_export:
        mov r8, qword [rdi + ModuleEntry.exports + PeVec.ptr]
        mov r9, qword [rdi + ModuleEntry.exports + PeVec.len]
        xor eax, eax            // best ptr
        xor edx, edx            // best rva (flag none)
        xor ecx, ecx
    .lp:
        cmp rcx, r9
        jae .done
        imul r10, rcx, ExportEntry.SIZE
        lea r11, [r8 + r10]
        mov r10d, dword [r11 + ExportEntry.rva]
        cmp r10, rsi
        ja .nx
        test rax, rax
        jz .take
        cmp r10, rdx
        jbe .nx
    .take:
        mov rax, r11
        mov rdx, r10
    .nx:
        inc rcx
        jmp .lp
    .done:
        ret

    // write_va_sym(va=rdi) -> rax=1 if module symbol printed
    write_va_sym:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[16]), align 16
            mov r12, rdi            // va
            call find_module_va
            test rax, rax
            jz .none
            mov rbx, rax            // ModuleEntry*
            mov eax, dword [rbx + ModuleEntry.kind]
            cmp eax, MOD_PE32
            je .is_pe
            cmp eax, MOD_PE32P
            jne .none
        .is_pe:
            mov r13, r12
            sub r13, qword [rbx + ModuleEntry.base]   // rva
            mov r14, qword [rbx + ModuleEntry.path]
            mov r15d, dword [rbx + ModuleEntry.path_len]
            xor r8d, r8d
            xor ecx, ecx            // basename start
        .bn_lp:
            cmp r8, r15
            jae .bn_done
            movzx eax, byte [r14 + r8]
            cmp al, '/'
            je .bn_sep
            cmp al, 92
            jne .bn_nx
        .bn_sep:
            lea rcx, [r8 + 1]
        .bn_nx:
            inc r8
            jmp .bn_lp
        .bn_done:
            mov qword [rsp + 0], rcx
            lea rdi, [_s_sb1]
            call io.write_cstr
            mov rcx, qword [rsp + 0]
            lea rdi, [r14 + rcx]
            mov rsi, r15
            sub rsi, rcx
            call io.write_str
            mov rdi, rbx
            mov rsi, r13
            call nearest_export
            test rax, rax
            jz .plain
            mov r14, rax            // ExportEntry*
            lea rdi, [_s_sb2]
            call io.write_cstr
            mov rdi, qword [r14 + ExportEntry.name_ptr]
            test rdi, rdi
            jz .by_ord
            mov esi, dword [r14 + ExportEntry.name_len]
            call io.write_str
            jmp .off
        .by_ord:
            lea rdi, [_s_sb3]
            call io.write_cstr
            mov edi, dword [r14 + ExportEntry.ordinal]
            call io.write_dec64
        .off:
            mov rax, r13
            mov edx, dword [r14 + ExportEntry.rva]
            sub rax, rdx
            test rax, rax
            jz .close
            mov qword [rsp + 8], rax
            lea rdi, [_s_sb4]
            call io.write_cstr
            mov rdi, qword [rsp + 8]
            call io.write_hex32x
            jmp .close
        .plain:
            lea rdi, [_s_sb4]
            call io.write_cstr
            mov rdi, r13
            call io.write_hex32x
        .close:
            lea rdi, [_s_sb5]
            call io.write_cstr
            mov eax, 1
            jmp .out
        .none:
            xor eax, eax
        .out:
        end
        ret

    // rva_to_off(mod=rdi, rva=rsi) -> rax=file offset or -1
    rva_to_off:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, qword [rbx + ModuleEntry.image_file]
            test r13, r13
            jz .fail
            mov eax, dword [rbx + ModuleEntry.size_of_headers]
            test eax, eax
            jz .scan
            cmp r12, rax
            jae .scan
            cmp r12, qword [rbx + ModuleEntry.image_size]
            jae .fail
            mov rax, r12
            jmp .out
        .scan:
            mov r14, qword [rbx + ModuleEntry.sec_off]
            add r14, r13
            mov r15d, dword [rbx + ModuleEntry.num_sections]
            xor ecx, ecx
        .lp:
            cmp rcx, r15
            jae .fail
            imul rdx, rcx, 40
            lea r11, [r14 + rdx]
            mov eax, dword [r11 + 12]       // VirtualAddress
            cmp r12, rax
            jb .nx
            mov edx, dword [r11 + 8]        // VirtualSize
            mov r8d, dword [r11 + 16]       // SizeOfRawData
            cmp rdx, r8
            jae .span_ok
            mov rdx, r8
        .span_ok:
            add rax, rdx
            cmp r12, rax
            jae .nx
            mov eax, dword [r11 + 12]
            mov rdx, r12
            sub rdx, rax                    // delta
            mov eax, dword [r11 + 16]       // raw size
            cmp rdx, rax
            jae .fail
            mov eax, dword [r11 + 20]       // PointerToRawData
            add rax, rdx
            cmp rax, qword [rbx + ModuleEntry.image_size]
            jae .fail
            jmp .out
        .nx:
            inc rcx
            jmp .lp
        .fail:
            mov rax, -1
        .out:
        end
        ret

    // file_off_to_rva(mod=rdi, off=rsi) -> rax=rva or -1
    file_off_to_rva:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, qword [rbx + ModuleEntry.image_file]
            test r13, r13
            jz .fail
            mov eax, dword [rbx + ModuleEntry.size_of_headers]
            test eax, eax
            jz .scan
            cmp r12, rax
            jae .scan
            mov rax, r12
            jmp .out
        .scan:
            mov r14, qword [rbx + ModuleEntry.sec_off]
            add r14, r13
            mov r15d, dword [rbx + ModuleEntry.num_sections]
            xor ecx, ecx
        .lp:
            cmp rcx, r15
            jae .fail
            imul rdx, rcx, 40
            lea r11, [r14 + rdx]
            mov eax, dword [r11 + 20]       // raw off
            cmp r12, rax
            jb .nx
            mov edx, dword [r11 + 16]       // raw size
            add rax, rdx
            cmp r12, rax
            jae .nx
            mov rax, r12
            mov eax, dword [r11 + 20]
            sub r12, rax
            mov eax, dword [r11 + 12]
            add rax, r12
            jmp .out
        .nx:
            inc rcx
            jmp .lp
        .fail:
            mov rax, -1
        .out:
        end
        ret

    // va_to_rva(mod=rdi, va=rsi) -> rax=rva or -1
    va_to_rva:
        mov rax, rsi
        mov rcx, qword [rdi + ModuleEntry.base]
        cmp rax, rcx
        jb .fail
        sub rax, rcx
        mov ecx, dword [rdi + ModuleEntry.size_of_image]
        test ecx, ecx
        jnz .chk
        mov rcx, qword [rdi + ModuleEntry.size]
    .chk:
        test rcx, rcx
        jz .ok
        cmp rax, rcx
        jae .fail
    .ok:
        ret
    .fail:
        mov rax, -1
        ret

    // rva_to_va(mod=rdi, rva=rsi) -> rax=base+rva
    rva_to_va:
        mov rax, qword [rdi + ModuleEntry.base]
        add rax, rsi
        ret

    // demangle(in=rdi, in_len=rsi, out=rdx, out_cap=rcx) -> rax=written len
    demangle:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[256]), align 16
            // [rsp+0..127]=seg_ptrs[16], [rsp+128..191]=seg_lens[16] (u32), [rsp+192]=count
            mov rbx, rdi            // in
            mov r12, rsi            // in_len
            mov r13, rdx            // out
            mov r14, rcx            // out_cap
            test r14, r14
            jz .zero
            mov qword [rsp + 192], 0
            test r12, r12
            jz .copy_raw
            cmp byte [rbx], '?'
            jne .copy_raw
            // parse segments after '?'
            lea r8, [rbx + 1]       // p
            lea r9, [rbx + r12]     // end
            xor r10d, r10d          // count
        .seg_lp:
            cmp r8, r9
            jae .seg_done
            cmp byte [r8], '@'
            je .seg_done
            cmp r10d, 16
            jae .seg_done
            mov r11, r8             // seg start
        .seg_scan:
            cmp r8, r9
            jae .seg_end
            cmp byte [r8], '@'
            je .seg_end
            inc r8
            jmp .seg_scan
        .seg_end:
            mov rax, r8
            sub rax, r11            // seg len
            // store ptr/len
            mov rcx, r10
            shl rcx, 3
            mov qword [rsp + rcx], r11
            mov rcx, r10
            shl rcx, 2
            mov dword [rsp + 128 + rcx], eax
            inc r10d
            cmp r8, r9
            jae .seg_done
            inc r8                  // skip '@'
            jmp .seg_lp
        .seg_done:
            mov qword [rsp + 192], r10
            test r10d, r10d
            jz .copy_raw
            xor r15d, r15d          // out_len
            // emit reversed segments
            mov ecx, r10d
        .out_seg_lp:
            dec ecx
            // copy segment ecx
            mov r8, rcx
            shl r8, 3
            mov r9, qword [rsp + r8]
            mov r8, rcx
            shl r8, 2
            mov r10d, dword [rsp + 128 + r8]
            xor r11d, r11d
        .cseg:
            cmp r11d, r10d
            jae .after_seg
            lea rax, [r15 + 1]
            cmp rax, r14
            jae .fin
            mov al, byte [r9 + r11]
            mov byte [r13 + r15], al
            inc r15
            inc r11d
            jmp .cseg
        .after_seg:
            test ecx, ecx
            jz .fin
            lea rax, [r15 + 2]
            cmp rax, r14
            jae .fin
            mov byte [r13 + r15], ':'
            mov byte [r13 + r15 + 1], ':'
            add r15, 2
            jmp .out_seg_lp
        .fin:
            mov byte [r13 + r15], 0
            mov rax, r15
            jmp .out
        .copy_raw:
            mov rax, r14
            dec rax                 // max chars (leave NUL)
            cmp r12, rax
            jbe .cr_len
            mov r12, rax
        .cr_len:
            xor ecx, ecx
            cmp rcx, r12
            // simple copy
        .cr_lp:
            cmp rcx, r12
            jae .cr_done
            mov al, byte [rbx + rcx]
            mov byte [r13 + rcx], al
            inc rcx
            jmp .cr_lp
        .cr_done:
            mov byte [r13 + r12], 0
            mov rax, r12
            jmp .out
        .zero:
            xor eax, eax
        .out:
        end
        ret

    // _parse_exports(mod=rdi) -> rax=1/0
    _parse_exports:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[160]), align 16
            // [0]=mod, [8]=img, [16]=img_end, [24]=exp_rva, [32]=exp_size,
            // [40]=num_funcs, [48]=num_names, [56]=funcs_rva, [64]=names_rva,
            // [72]=ords_rva, [80]=base_ord, [88]=funcs_off, [96]=names_off,
            // [104]=ords_off, [112]=i, [120]=j, [128]=fwd_ptr, [136]=fwd_len
            mov rbx, rdi
            mov qword [rsp + 0], rbx
            mov r12, qword [rbx + ModuleEntry.image_file]
            mov qword [rsp + 8], r12
            mov r13, qword [rbx + ModuleEntry.image_size]
            add r13, r12
            mov qword [rsp + 16], r13
            mov rax, qword [rbx + ModuleEntry.exports + PeVec.len]
            // reset exports length; keep vector allocation
            mov qword [rbx + ModuleEntry.exports + PeVec.len], 0
            mov eax, dword [rbx + ModuleEntry.exp_dir_rva]
            mov qword [rsp + 24], rax
            mov eax, dword [rbx + ModuleEntry.exp_dir_size]
            mov qword [rsp + 32], rax
            test rax, rax
            jz .ok
            cmp qword [rsp + 24], 0
            je .ok
            test r12, r12
            jz .fail
            mov rdi, rbx
            mov rsi, qword [rsp + 24]
            call rva_to_off
            cmp rax, -1
            je .fail
            mov r14, rax            // exp_off
            lea rcx, [rax + 40]
            cmp rcx, qword [rbx + ModuleEntry.image_size]
            ja .fail
            lea r15, [r12 + r14]    // IMAGE_EXPORT_DIRECTORY*
            mov eax, dword [r15 + 16]   // Base
            mov qword [rsp + 80], rax
            mov eax, dword [r15 + 20]   // NumberOfFunctions
            mov qword [rsp + 40], rax
            mov eax, dword [r15 + 24]   // NumberOfNames
            mov qword [rsp + 48], rax
            mov eax, dword [r15 + 28]   // AddressOfFunctions
            mov qword [rsp + 56], rax
            mov eax, dword [r15 + 32]   // AddressOfNames
            mov qword [rsp + 64], rax
            mov eax, dword [r15 + 36]   // AddressOfNameOrdinals
            mov qword [rsp + 72], rax
            mov eax, dword [rsp + 80]
            mov dword [rbx + ModuleEntry.ordinal_base], eax
            mov eax, dword [rsp + 48]
            mov dword [rbx + ModuleEntry.num_names], eax
            cmp qword [rsp + 40], 0
            je .ok
            mov rdi, rbx
            mov rsi, qword [rsp + 56]
            call rva_to_off
            cmp rax, -1
            je .fail
            mov qword [rsp + 88], rax
            mov rcx, qword [rsp + 40]
            shl rcx, 2
            add rcx, rax
            cmp rcx, qword [rbx + ModuleEntry.image_size]
            ja .fail
            cmp qword [rsp + 48], 0
            je .no_names_arrays
            mov rdi, rbx
            mov rsi, qword [rsp + 64]
            call rva_to_off
            cmp rax, -1
            je .fail
            mov qword [rsp + 96], rax
            mov rcx, qword [rsp + 48]
            shl rcx, 2
            add rcx, rax
            cmp rcx, qword [rbx + ModuleEntry.image_size]
            ja .fail
            mov rdi, rbx
            mov rsi, qword [rsp + 72]
            call rva_to_off
            cmp rax, -1
            je .fail
            mov qword [rsp + 104], rax
            mov rcx, qword [rsp + 48]
            shl rcx, 1
            add rcx, rax
            cmp rcx, qword [rbx + ModuleEntry.image_size]
            ja .fail
        .no_names_arrays:
            // Reserve exports array for NumberOfFunctions entries
            mov rsi, qword [rsp + 40]
            imul rsi, rsi, ExportEntry.SIZE
            lea rdi, [rbx + ModuleEntry.exports]
            call _vec_reserve
            test rax, rax
            jz .fail
            mov qword [rsp + 112], 0
        .func_lp:
            mov rax, qword [rsp + 112]
            cmp rax, qword [rsp + 40]
            jae .func_done
            mov r14, rax            // i
            shl rax, 2
            add rax, qword [rsp + 88]
            mov r8, qword [rsp + 8]
            mov eax, dword [r8 + rax]
            mov r15, rax            // func_rva (zero-extended)
            mov r9, qword [rbx + ModuleEntry.exports + PeVec.ptr]
            imul rdx, r14, ExportEntry.SIZE
            lea r10, [r9 + rdx]
            xor r11d, r11d
            mov qword [r10 + 0], r11
            mov qword [r10 + 8], r11
            mov qword [r10 + 16], r11
            mov qword [r10 + 24], r11
            mov qword [r10 + 32], r11
            mov dword [r10 + ExportEntry.rva], r15d
            mov eax, dword [rsp + 80]
            add eax, r14d
            mov dword [r10 + ExportEntry.ordinal], eax
            // forwarded export check
            mov rdx, qword [rsp + 24]
            cmp r15, rdx
            jb .no_fwd
            mov rax, qword [rsp + 32]
            add rdx, rax
            cmp r15, rdx
            jae .no_fwd
            mov rdi, rbx
            mov rsi, r15
            call rva_to_off
            cmp rax, -1
            je .no_fwd
            mov r8, qword [rsp + 8]
            lea r9, [r8 + rax]
            mov qword [rsp + 128], r9
            mov rdi, r9
            mov rsi, qword [rsp + 16]
            call _cstr_len_bounded
            test rax, rax
            jz .no_fwd
            mov qword [rsp + 136], rax
            mov r9, qword [rbx + ModuleEntry.exports + PeVec.ptr]
            imul rdx, r14, ExportEntry.SIZE
            lea r10, [r9 + rdx]
            mov rax, qword [rsp + 128]
            mov qword [r10 + ExportEntry.fwd_ptr], rax
            mov rax, qword [rsp + 136]
            mov dword [r10 + ExportEntry.fwd_len], eax
        .no_fwd:
            inc qword [rsp + 112]
            jmp .func_lp
        .func_done:
            mov rax, qword [rsp + 40]
            mov qword [rbx + ModuleEntry.exports + PeVec.len], rax
            mov qword [rsp + 120], 0
        .names_lp:
            mov rax, qword [rsp + 120]
            cmp rax, qword [rsp + 48]
            jae .compact
            mov rcx, rax
            shl rcx, 2
            add rcx, qword [rsp + 96]
            mov r8, qword [rsp + 8]
            mov eax, dword [r8 + rcx]
            mov r14, rax            // name_rva
            mov rcx, qword [rsp + 120]
            shl rcx, 1
            add rcx, qword [rsp + 104]
            mov r8, qword [rsp + 8]
            movzx eax, word [r8 + rcx]
            mov r15, rax            // ordinal index
            cmp r15, qword [rsp + 40]
            jae .names_nx
            mov rdi, rbx
            mov rsi, r14
            call rva_to_off
            cmp rax, -1
            je .names_nx
            mov r8, qword [rsp + 8]
            lea r9, [r8 + rax]
            mov qword [rsp + 128], r9
            mov rdi, r9
            mov rsi, qword [rsp + 16]
            call _cstr_len_bounded
            mov r9, qword [rbx + ModuleEntry.exports + PeVec.ptr]
            imul rdx, r15, ExportEntry.SIZE
            lea r10, [r9 + rdx]
            mov rcx, qword [rsp + 128]
            mov qword [r10 + ExportEntry.name_ptr], rcx
            mov dword [r10 + ExportEntry.name_len], eax
        .names_nx:
            inc qword [rsp + 120]
            jmp .names_lp
        .compact:
            xor r14d, r14d          // write idx
            xor r15d, r15d          // read idx
            mov r9, qword [rbx + ModuleEntry.exports + PeVec.ptr]
        .comp_lp:
            cmp r15, qword [rsp + 40]
            jae .comp_done
            imul rdx, r15, ExportEntry.SIZE
            lea r10, [r9 + rdx]
            cmp dword [r10 + ExportEntry.rva], 0
            je .comp_nx
            cmp r14, r15
            je .comp_inc
            imul rcx, r14, ExportEntry.SIZE
            lea r11, [r9 + rcx]
            mov rax, qword [r10 + 0]
            mov qword [r11 + 0], rax
            mov rax, qword [r10 + 8]
            mov qword [r11 + 8], rax
            mov rax, qword [r10 + 16]
            mov qword [r11 + 16], rax
            mov rax, qword [r10 + 24]
            mov qword [r11 + 24], rax
            mov rax, qword [r10 + 32]
            mov qword [r11 + 32], rax
        .comp_inc:
            inc r14
        .comp_nx:
            inc r15
            jmp .comp_lp
        .comp_done:
            mov qword [rbx + ModuleEntry.exports + PeVec.len], r14
        .ok:
            mov eax, 1
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _parse_imports(mod=rdi) -> rax=1/0
    _parse_imports:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[208]), align 16
            // [0]=mod, [8]=img, [16]=img_end, [24]=imp_rva, [32]=imp_size,
            // [40]=desc_off, [48]=name_rva, [56]=first_rva, [64]=ilt_rva,
            // [72]=thunk_rva, [80]=thunk_off, [88]=idx, [96]=thunk_size,
            // [104]=iat_rva, [112]=val, [120]=dll_ptr, [128]=dll_len,
            // [136]=name_ptr, [144]=name_len, [152]=ordinal, [160..199]=entry temp
            mov rbx, rdi
            mov qword [rsp + 0], rbx
            mov qword [rbx + ModuleEntry.imports + PeVec.len], 0
            mov r12, qword [rbx + ModuleEntry.image_file]
            mov qword [rsp + 8], r12
            mov r13, qword [rbx + ModuleEntry.image_size]
            add r13, r12
            mov qword [rsp + 16], r13
            mov eax, dword [rbx + ModuleEntry.imp_dir_rva]
            mov qword [rsp + 24], rax
            mov eax, dword [rbx + ModuleEntry.imp_dir_size]
            mov qword [rsp + 32], rax
            test rax, rax
            jz .ok
            cmp qword [rsp + 24], 0
            je .ok
            test r12, r12
            jz .fail
            mov rdi, rbx
            mov rsi, qword [rsp + 24]
            call rva_to_off
            cmp rax, -1
            je .fail
            mov qword [rsp + 40], rax
            mov qword [rsp + 96], 4
            cmp dword [rbx + ModuleEntry.opt_magic], PE_MAGIC64
            jne .ts_ok
            mov qword [rsp + 96], 8
        .ts_ok:
        .desc_lp:
            mov r14, qword [rsp + 40]
            lea rax, [r14 + 20]
            cmp rax, qword [rbx + ModuleEntry.image_size]
            ja .ok
            mov r12, qword [rsp + 8]
            lea r15, [r12 + r14]
            mov eax, dword [r15 + 0]
            mov qword [rsp + 64], rax
            mov eax, dword [r15 + 12]
            mov qword [rsp + 48], rax
            mov eax, dword [r15 + 16]
            mov qword [rsp + 56], rax
            mov rax, qword [rsp + 64]
            or rax, qword [rsp + 48]
            or rax, qword [rsp + 56]
            jz .ok
            cmp qword [rsp + 48], 0
            je .desc_nx
            cmp qword [rsp + 56], 0
            je .desc_nx
            mov rdi, rbx
            mov rsi, qword [rsp + 48]
            call rva_to_off
            cmp rax, -1
            je .desc_nx
            mov r8, qword [rsp + 8]
            lea r9, [r8 + rax]
            mov qword [rsp + 120], r9
            mov rdi, r9
            mov rsi, qword [rsp + 16]
            call _cstr_len_bounded
            mov qword [rsp + 128], rax
            mov rax, qword [rsp + 64]
            test rax, rax
            jnz .have_tr
            mov rax, qword [rsp + 56]
        .have_tr:
            mov qword [rsp + 72], rax
            mov rdi, rbx
            mov rsi, rax
            call rva_to_off
            cmp rax, -1
            je .desc_nx
            mov qword [rsp + 80], rax
            mov qword [rsp + 88], 0
        .thunk_lp:
            mov rax, qword [rsp + 88]
            imul rax, qword [rsp + 96]
            add rax, qword [rsp + 80]
            mov rcx, rax
            add rcx, qword [rsp + 96]
            cmp rcx, qword [rbx + ModuleEntry.image_size]
            ja .desc_nx
            mov r8, qword [rsp + 8]
            add r8, rax
            cmp qword [rsp + 96], 8
            je .read64
            mov eax, dword [r8]
            mov r14, rax
            jmp .val_ok
        .read64:
            mov r14, qword [r8]
        .val_ok:
            test r14, r14
            jz .desc_nx
            mov rax, qword [rsp + 88]
            imul rax, qword [rsp + 96]
            add rax, qword [rsp + 56]
            mov dword [rsp + 104], eax
            // zero temp ImportEntry (40B)
            xor ecx, ecx
            mov qword [rsp + 160], rcx
            mov qword [rsp + 168], rcx
            mov qword [rsp + 176], rcx
            mov qword [rsp + 184], rcx
            mov qword [rsp + 192], rcx
            mov rax, qword [rsp + 120]
            mov qword [rsp + 160 + ImportEntry.dll_ptr], rax
            mov eax, dword [rsp + 128]
            mov dword [rsp + 160 + ImportEntry.dll_len], eax
            mov eax, dword [rsp + 104]
            mov dword [rsp + 160 + ImportEntry.iat_rva], eax
            cmp qword [rsp + 96], 8
            je .chk_ord64
            test r14d, 0x80000000
            jnz .by_ord32
            jmp .by_name
        .by_ord32:
            and r14d, 0xffff
            mov dword [rsp + 160 + ImportEntry.ordinal], r14d
            mov dword [rsp + 160 + ImportEntry.by_ordinal], 1
            jmp .push_imp
        .chk_ord64:
            bt r14, 63
            jc .by_ord64
            jmp .by_name
        .by_ord64:
            and r14, 0xffff
            mov dword [rsp + 160 + ImportEntry.ordinal], r14d
            mov dword [rsp + 160 + ImportEntry.by_ordinal], 1
            jmp .push_imp
        .by_name:
            mov eax, r14d
            mov rdi, rbx
            mov rsi, rax
            call rva_to_off
            cmp rax, -1
            je .push_imp
            lea rcx, [rax + 2]
            cmp rcx, qword [rbx + ModuleEntry.image_size]
            ja .push_imp
            mov r8, qword [rsp + 8]
            lea r9, [r8 + rax + 2]
            mov qword [rsp + 136], r9
            mov rdi, r9
            mov rsi, qword [rsp + 16]
            call _cstr_len_bounded
            mov qword [rsp + 144], rax
            mov rax, qword [rsp + 136]
            mov qword [rsp + 160 + ImportEntry.name_ptr], rax
            mov eax, dword [rsp + 144]
            mov dword [rsp + 160 + ImportEntry.name_len], eax
        .push_imp:
            lea rdi, [rbx + ModuleEntry.imports]
            mov esi, ImportEntry.SIZE
            lea rdx, [rsp + 160]
            call _vec_push
            test rax, rax
            jz .fail
            inc qword [rsp + 88]
            jmp .thunk_lp
        .desc_nx:
            add qword [rsp + 40], 20
            jmp .desc_lp
        .ok:
            mov eax, 1
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _parse_elf(mod=rdi) -> rax=1/0 — parse ELF64 headers, program/section tables
    _parse_elf:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[64]), align 16
            mov rbx, rdi
            mov r12, qword [rbx + ModuleEntry.image_file]
            mov r13, qword [rbx + ModuleEntry.image_size]
            cmp r13, 64
            jb .fail
            cmp byte [r12 + 0], 0x7f
            jne .fail
            cmp byte [r12 + 1], 'E'
            jne .fail
            cmp byte [r12 + 2], 'L'
            jne .fail
            cmp byte [r12 + 3], 'F'
            jne .fail
            movzx eax, byte [r12 + 4]
            cmp eax, 2
            jne .fail
            mov dword [rbx + ModuleEntry.kind], MOD_ELF64
            movzx eax, word [r12 + 16]
            mov dword [rbx + ModuleEntry.elf_type], eax
            movzx eax, word [r12 + 18]
            mov dword [rbx + ModuleEntry.machine], eax
            mov rax, qword [r12 + 32]
            mov qword [rbx + ModuleEntry.elf_phoff], rax
            movzx eax, word [r12 + 54]
            mov dword [rbx + ModuleEntry.elf_phentsize], eax
            movzx eax, word [r12 + 56]
            mov dword [rbx + ModuleEntry.elf_phnum], eax
            mov rax, qword [r12 + 40]
            mov qword [rbx + ModuleEntry.elf_shoff], rax
            movzx eax, word [r12 + 58]
            mov dword [rbx + ModuleEntry.elf_shentsize], eax
            movzx eax, word [r12 + 60]
            mov dword [rbx + ModuleEntry.elf_shnum], eax
            movzx eax, word [r12 + 62]
            mov dword [rbx + ModuleEntry.elf_shstrndx], eax
            mov dword [rbx + ModuleEntry.pe_loaded], 0
            xor eax, eax
            mov dword [rbx + ModuleEntry.exp_dir_rva], eax
            mov dword [rbx + ModuleEntry.exp_dir_size], eax
            mov dword [rbx + ModuleEntry.imp_dir_rva], eax
            mov dword [rbx + ModuleEntry.imp_dir_size], eax
            mov dword [rbx + ModuleEntry.reloc_rva], eax
            mov dword [rbx + ModuleEntry.reloc_size], eax
            mov dword [rbx + ModuleEntry.tls_rva], eax
            mov dword [rbx + ModuleEntry.tls_size], eax
            mov dword [rbx + ModuleEntry.size_of_headers], eax
            mov qword [rsp + 0], -1
            mov qword [rsp + 8], 0
            mov qword [rsp + 16], 0
        .ph_lp:
            mov rax, qword [rsp + 16]
            mov ecx, dword [rbx + ModuleEntry.elf_phnum]
            cmp rax, rcx
            jae .ph_done
            mov ecx, dword [rbx + ModuleEntry.elf_phentsize]
            cmp ecx, 56
            jb .ph_nx
            imul rax, rcx
            jo .ph_nx
            mov r8, qword [rbx + ModuleEntry.elf_phoff]
            add r8, rax
            jc .ph_nx
            cmp r8, r13
            ja .ph_nx
            mov r9, r13
            sub r9, r8
            cmp r9, 56
            jb .ph_nx
            lea r14, [r12 + r8]
            cmp dword [r14 + 0], 1
            jne .ph_nx
            mov r10, qword [r14 + 16]
            mov r11, qword [r14 + 40]
            test r11, r11
            jz .ph_nx
            mov rax, qword [rsp + 0]
            cmp r10, rax
            jae .min_ok
            mov qword [rsp + 0], r10
        .min_ok:
            add r11, r10
            jc .ph_nx
            cmp r11, qword [rsp + 8]
            jbe .ph_nx
            mov qword [rsp + 8], r11
        .ph_nx:
            inc qword [rsp + 16]
            jmp .ph_lp
        .ph_done:
            mov rax, qword [rsp + 0]
            cmp rax, -1
            je .fail
            and rax, -4096
            mov qword [rbx + ModuleEntry.image_base], rax
            mov rcx, qword [rsp + 8]
            sub rcx, rax
            add rcx, 4095
            jc .fail
            and rcx, -4096
            mov dword [rbx + ModuleEntry.size_of_image], ecx
            mov rdx, qword [r12 + 24]
            cmp rdx, rax
            jb .entry_zero
            sub rdx, rax
            mov dword [rbx + ModuleEntry.entry_rva], edx
            jmp .entry_done
        .entry_zero:
            mov dword [rbx + ModuleEntry.entry_rva], 0
        .entry_done:
            mov eax, 1
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // _parse_pe(mod=rdi) -> rax=1/0
    _parse_pe:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[64]), align 16
            mov rbx, rdi
            mov r12, qword [rbx + ModuleEntry.image_file]
            mov r13, qword [rbx + ModuleEntry.image_size]
            mov dword [rbx + ModuleEntry.pe_loaded], 0
            xor eax, eax
            mov dword [rbx + ModuleEntry.exp_dir_rva], eax
            mov dword [rbx + ModuleEntry.exp_dir_size], eax
            mov dword [rbx + ModuleEntry.imp_dir_rva], eax
            mov dword [rbx + ModuleEntry.imp_dir_size], eax
            mov dword [rbx + ModuleEntry.reloc_rva], eax
            mov dword [rbx + ModuleEntry.reloc_size], eax
            mov dword [rbx + ModuleEntry.tls_rva], eax
            mov dword [rbx + ModuleEntry.tls_size], eax
            cmp r13, 64
            jb .fail
            cmp word [r12], PE_DOS_MZ
            jne .fail
            mov eax, dword [r12 + 0x3c]
            lea rcx, [rax + 24]
            cmp rcx, r13
            ja .fail
            lea r15, [r12 + rax]
            cmp dword [r15], PE_SIG
            jne .fail
            add rax, 4
            mov qword [rbx + ModuleEntry.coff_off], rax
            lea rcx, [rax + 20]
            cmp rcx, r13
            ja .fail
            movzx edx, word [r12 + rax]
            mov dword [rbx + ModuleEntry.machine], edx
            movzx edx, word [r12 + rax + 2]
            mov dword [rbx + ModuleEntry.num_sections], edx
            movzx ecx, word [r12 + rax + 16]
            mov qword [rsp + 0], rcx
            lea rsi, [rax + 20]
            mov qword [rbx + ModuleEntry.opt_off], rsi
            lea rdx, [rsi + rcx]
            cmp rdx, r13
            ja .fail
            cmp qword [rsp + 0], 2
            jb .fail
            movzx edx, word [r12 + rsi]
            cmp edx, PE_MAGIC32
            je .m32
            cmp edx, PE_MAGIC64
            je .m64
            jmp .fail
        .m32:
            cmp qword [rsp + 0], 96
            jb .fail
            mov dword [rbx + ModuleEntry.kind], MOD_PE32
            mov dword [rbx + ModuleEntry.opt_magic], edx
            mov eax, dword [r12 + rsi + 16]
            mov dword [rbx + ModuleEntry.entry_rva], eax
            mov eax, dword [r12 + rsi + 28]
            mov qword [rbx + ModuleEntry.image_base], rax
            mov eax, dword [r12 + rsi + 56]
            mov dword [rbx + ModuleEntry.size_of_image], eax
            mov eax, dword [r12 + rsi + 60]
            mov dword [rbx + ModuleEntry.size_of_headers], eax
            mov eax, dword [r12 + rsi + 92]
            mov dword [rbx + ModuleEntry.num_rva_dirs], eax
            mov r8d, 96
            jmp .dirs
        .m64:
            cmp qword [rsp + 0], 112
            jb .fail
            mov dword [rbx + ModuleEntry.kind], MOD_PE32P
            mov dword [rbx + ModuleEntry.opt_magic], edx
            mov eax, dword [r12 + rsi + 16]
            mov dword [rbx + ModuleEntry.entry_rva], eax
            mov rax, qword [r12 + rsi + 24]
            mov qword [rbx + ModuleEntry.image_base], rax
            mov eax, dword [r12 + rsi + 56]
            mov dword [rbx + ModuleEntry.size_of_image], eax
            mov eax, dword [r12 + rsi + 60]
            mov dword [rbx + ModuleEntry.size_of_headers], eax
            mov eax, dword [r12 + rsi + 108]
            mov dword [rbx + ModuleEntry.num_rva_dirs], eax
            mov r8d, 112
        .dirs:
            mov rsi, qword [rbx + ModuleEntry.opt_off]
            lea r9, [r12 + rsi]
            add r9, r8
            mov eax, dword [rbx + ModuleEntry.num_rva_dirs]
            mov rcx, qword [rsp + 0]
            sub rcx, r8
            shr rcx, 3
            cmp rax, rcx
            jbe .cnt_ok
            mov eax, ecx
        .cnt_ok:
            mov dword [rbx + ModuleEntry.num_rva_dirs], eax
            cmp eax, 1
            jb .no_exp
            mov ecx, dword [r9 + 0]
            mov dword [rbx + ModuleEntry.exp_dir_rva], ecx
            mov ecx, dword [r9 + 4]
            mov dword [rbx + ModuleEntry.exp_dir_size], ecx
        .no_exp:
            cmp eax, 2
            jb .no_imp
            mov ecx, dword [r9 + 8]
            mov dword [rbx + ModuleEntry.imp_dir_rva], ecx
            mov ecx, dword [r9 + 12]
            mov dword [rbx + ModuleEntry.imp_dir_size], ecx
        .no_imp:
            cmp eax, 6
            jb .no_reloc
            mov ecx, dword [r9 + 40]
            mov dword [rbx + ModuleEntry.reloc_rva], ecx
            mov ecx, dword [r9 + 44]
            mov dword [rbx + ModuleEntry.reloc_size], ecx
        .no_reloc:
            cmp eax, 10
            jb .no_tls
            mov ecx, dword [r9 + 72]
            mov dword [rbx + ModuleEntry.tls_rva], ecx
            mov ecx, dword [r9 + 76]
            mov dword [rbx + ModuleEntry.tls_size], ecx
        .no_tls:
            mov rdx, qword [rsp + 0]
            add rdx, qword [rbx + ModuleEntry.opt_off]
            mov qword [rbx + ModuleEntry.sec_off], rdx
            mov eax, dword [rbx + ModuleEntry.num_sections]
            imul rax, rax, 40
            lea rcx, [rdx + rax]
            cmp rcx, r13
            ja .fail
            mov rdi, rbx
            call _parse_exports
            test eax, eax
            jz .fail
            mov rdi, rbx
            call _parse_imports
            test eax, eax
            jz .fail
            mov eax, 1
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // module_load_pe(index=rdi) -> rax=1/0
    module_load_pe:
        call module_load_image
        ret

    // module_load_image(index=rdi) -> rax=1/0
    module_load_image:
        frame save rbx, r12, r13, r14, align 16
            mov r12, rdi
            mov rax, qword [_g_pe + PeVec.ptr]
            test rax, rax
            jz .fail
            cmp r12, qword [_g_pe + PeVec.len]
            jae .fail
            imul rcx, r12, ModuleEntry.SIZE
            lea rbx, [rax + rcx]
            cmp dword [rbx + ModuleEntry.pe_loaded], 0
            jne .ok
            mov rdi, qword [rbx + ModuleEntry.path]
            xor esi, esi
            call lfs.mmap_file_ro
            test rax, rax
            jle .fail
            test rdx, rdx
            jz .fail
            mov qword [rbx + ModuleEntry.image_file], rax
            mov qword [rbx + ModuleEntry.image_size], rdx
            cmp rdx, 4
            jb .unmap_fail
            cmp word [rax], PE_DOS_MZ
            je .parse_as_pe
            cmp byte [rax + 0], 0x7f
            jne .unmap_fail
            cmp byte [rax + 1], 'E'
            jne .unmap_fail
            cmp byte [rax + 2], 'L'
            jne .unmap_fail
            cmp byte [rax + 3], 'F'
            jne .unmap_fail
            mov rdi, rbx
            call _parse_elf
            jmp .parse_done
        .parse_as_pe:
            mov rdi, rbx
            call _parse_pe
        .parse_done:
            test eax, eax
            jz .unmap_fail
            mov dword [rbx + ModuleEntry.pe_loaded], 1
            cmp qword [rbx + ModuleEntry.base], 0
            jne .have_base
            mov rax, qword [rbx + ModuleEntry.image_base]
            test rax, rax
            jnz .base_set
            mov eax, 0x400000
        .base_set:
            mov qword [rbx + ModuleEntry.base], rax
        .have_base:
            mov eax, dword [rbx + ModuleEntry.size_of_image]
            test eax, eax
            jz .ok
            mov qword [rbx + ModuleEntry.size], rax
            add rax, qword [rbx + ModuleEntry.base]
            mov qword [rbx + ModuleEntry.vend], rax
        .ok:
            mov eax, 1
            jmp .out
        .unmap_fail:
            mov rdi, qword [rbx + ModuleEntry.exports + PeVec.ptr]
            test rdi, rdi
            jz .uf_imp
            mov rsi, qword [rbx + ModuleEntry.exports + PeVec.cap]
            call linux.munmap
            mov qword [rbx + ModuleEntry.exports + PeVec.ptr], 0
            mov qword [rbx + ModuleEntry.exports + PeVec.len], 0
            mov qword [rbx + ModuleEntry.exports + PeVec.cap], 0
        .uf_imp:
            mov rdi, qword [rbx + ModuleEntry.imports + PeVec.ptr]
            test rdi, rdi
            jz .uf_img
            mov rsi, qword [rbx + ModuleEntry.imports + PeVec.cap]
            call linux.munmap
            mov qword [rbx + ModuleEntry.imports + PeVec.ptr], 0
            mov qword [rbx + ModuleEntry.imports + PeVec.len], 0
            mov qword [rbx + ModuleEntry.imports + PeVec.cap], 0
        .uf_img:
            mov rdi, qword [rbx + ModuleEntry.image_file]
            mov rsi, qword [rbx + ModuleEntry.image_size]
            call linux.munmap
            mov qword [rbx + ModuleEntry.image_file], 0
            mov qword [rbx + ModuleEntry.image_size], 0
            mov dword [rbx + ModuleEntry.pe_loaded], 0
            mov dword [rbx + ModuleEntry.kind], MOD_UNKNOWN
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // load_file(path=rdi, path_len=rsi, base_arg=rdx) -> rax=ModuleEntry* or 0
    load_file:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[64]), align 16
            mov rbx, rdi
            mov r12, rsi
            mov r13, rdx
            mov rdi, rbx
            mov rsi, r12
            call _alloc_str
            test rax, rax
            jz .fail
            mov r14, rax            // owned path ptr
            mov r15, rdx            // path cap
            mov rdi, r14
            mov rsi, r12
            call module_find_path
            test rax, rax
            jz .new_mod
            mov rbx, rax            // existing ModuleEntry*
            mov rdi, r14
            mov rsi, r15
            call linux.munmap
            test r13, r13
            jz .ex_chk_loaded
            mov qword [rbx + ModuleEntry.base], r13
            mov rax, qword [rbx + ModuleEntry.size]
            test rax, rax
            jz .ex_chk_loaded
            add rax, r13
            mov qword [rbx + ModuleEntry.vend], rax
        .ex_chk_loaded:
            cmp dword [rbx + ModuleEntry.pe_loaded], 0
            jne .ex_ret
            // compute module index
            mov rcx, qword [_g_pe + PeVec.ptr]
            mov rax, rbx
            sub rax, rcx
            xor edx, edx
            mov ecx, ModuleEntry.SIZE
            div rcx
            mov rdi, rax
            call module_load_image
            test eax, eax
            jz .fail
            mov rax, rbx
            jmp .out
        .ex_ret:
            mov rax, rbx
            jmp .out
        .new_mod:
            mov rdi, r14
            mov rsi, r12
            mov rdx, r15
            mov rcx, r13
            xor r8d, r8d
            mov r9d, 2
            call _module_push_owned
            test rax, rax
            jz .unmap_new_fail
            mov rbx, rax
            mov rdi, qword [_g_pe + PeVec.len]
            dec rdi
            call module_load_image
            test eax, eax
            jz .rollback
            mov rax, rbx
            jmp .out
        .rollback:
            mov rax, qword [_g_pe + PeVec.len]
            dec rax
            mov qword [_g_pe + PeVec.len], rax
            mov rdi, r14
            mov rsi, r15
            call linux.munmap
            jmp .fail
        .unmap_new_fail:
            mov rdi, r14
            mov rsi, r15
            call linux.munmap
        .fail:
            xor eax, eax
        .out:
        end
        ret

    // discover_pid(pid=rdi) -> rax=module_count or 0
    discover_pid:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[176]), align 16
            // [0..47]=proc path, [48]=maps ptr, [56]=maps len,
            // [64..103]=maps fields (start,end,off,path_ptr,path_len),
            // [104]=pid, [112]=next_line, [120]=candidate_base, [128]=index
            mov qword [rsp + 104], rdi
            lea rsi, [_s_maps]
            lea rdx, [rsp + 0]
            call _build_proc_path
            test eax, eax
            jz .zero
            lea rdi, [rsp + 0]
            call _read_dynamic
            test rax, rax
            jz .zero
            mov qword [rsp + 48], rax
            mov qword [rsp + 56], rdx
            mov qword [rsp + 136], rcx
            call clear
            mov r12, qword [rsp + 48]
            mov rdx, qword [rsp + 56]
            lea r13, [r12 + rdx]
        .line_lp:
            cmp r12, r13
            jae .parse_done
            mov r14, r12            // line start
            mov r15, r12
        .eol_lp:
            cmp r15, r13
            jae .eol_found
            cmp byte [r15], 10
            je .eol_found
            inc r15
            jmp .eol_lp
        .eol_found:
            lea rax, [r15 + 1]
            cmp r15, r13
            jb .next_ok
            mov rax, r13
        .next_ok:
            mov qword [rsp + 112], rax
            mov rdi, r14
            mov rsi, r15
            lea rdx, [rsp + 64]
            call parse_mapping
            cmp eax, 1
            jne .next_line
            mov rax, qword [rsp + 64]
            mov rcx, qword [rsp + 80]
            cmp rax, rcx
            jb .next_line
            sub rax, rcx
            mov qword [rsp + 120], rax
            mov rdi, qword [rsp + 88]
            mov rsi, qword [rsp + 96]
            call module_find_path
            test rax, rax
            jz .new_mod
            mov rbx, rax
            mov rcx, qword [rsp + 120]
            cmp rcx, qword [rbx + ModuleEntry.base]
            jae .base_ok
            mov qword [rbx + ModuleEntry.base], rcx
        .base_ok:
            mov rcx, qword [rsp + 72]
            cmp rcx, qword [rbx + ModuleEntry.vend]
            jbe .end_ok
            mov qword [rbx + ModuleEntry.vend], rcx
        .end_ok:
            mov rax, qword [rbx + ModuleEntry.vend]
            sub rax, qword [rbx + ModuleEntry.base]
            jns .sz_ok
            xor eax, eax
        .sz_ok:
            mov qword [rbx + ModuleEntry.size], rax
            jmp .next_line
        .new_mod:
            mov rdi, qword [rsp + 88]
            mov rsi, qword [rsp + 96]
            mov rdx, qword [rsp + 120]
            mov rcx, qword [rsp + 72]
            mov r8d, 1
            call _module_new_copy
        .next_line:
            mov r12, qword [rsp + 112]
            jmp .line_lp
        .parse_done:
            mov rdi, qword [rsp + 48]
            mov rsi, qword [rsp + 136]
            call linux.munmap
            // Classify / auto-load each discovered module
            mov qword [rsp + 128], 0
        .cls_lp:
            mov rax, qword [rsp + 128]
            cmp rax, qword [_g_pe + PeVec.len]
            jae .cls_done
            mov rcx, qword [_g_pe + PeVec.ptr]
            imul rdx, rax, ModuleEntry.SIZE
            lea rbx, [rcx + rdx]
            cmp dword [rbx + ModuleEntry.pe_loaded], 0
            jne .cls_nx
            mov rdi, qword [rbx + ModuleEntry.path]
            lea rsi, [rsp + 0]
            mov edx, 16
            call io.read_file
            test rdx, rdx
            jz .cls_nx
            cmp rax, 5
            jb .cls_nx
            cmp word [rsp + 0], PE_DOS_MZ
            jne .cls_elf
            mov rdi, qword [rsp + 128]
            call module_load_pe
            jmp .cls_nx
        .cls_elf:
            cmp byte [rsp + 0], 0x7f
            jne .cls_nx
            cmp byte [rsp + 1], 'E'
            jne .cls_nx
            cmp byte [rsp + 2], 'L'
            jne .cls_nx
            cmp byte [rsp + 3], 'F'
            jne .cls_nx
            mov rax, qword [rsp + 128]
            mov rcx, qword [_g_pe + PeVec.ptr]
            imul rdx, rax, ModuleEntry.SIZE
            lea rbx, [rcx + rdx]
            xor eax, eax
            cmp byte [rsp + 4], 1
            jne .cls_elf2
            mov eax, MOD_ELF32
            jmp .cls_set
        .cls_elf2:
            cmp byte [rsp + 4], 2
            jne .cls_set
            mov eax, MOD_ELF64
        .cls_set:
            mov dword [rbx + ModuleEntry.kind], eax
        .cls_nx:
            inc qword [rsp + 128]
            jmp .cls_lp
        .cls_done:
            // Compact out non-ELF/non-PE mappings (e.g. ld.so.cache)
            xor r12d, r12d          // write idx
            xor r14d, r14d          // read idx
            mov r13, qword [_g_pe + PeVec.len]
            mov r15, qword [_g_pe + PeVec.ptr]
            test r15, r15
            jz .done
        .comp_lp:
            cmp r14, r13
            jae .comp_end
            imul rax, r14, ModuleEntry.SIZE
            lea rbx, [r15 + rax]
            cmp dword [rbx + ModuleEntry.kind], MOD_UNKNOWN
            jne .comp_keep
            mov rdi, qword [rbx + ModuleEntry.path]
            test rdi, rdi
            jz .comp_nx
            mov esi, dword [rbx + ModuleEntry.path_cap]
            call linux.munmap
            jmp .comp_nx
        .comp_keep:
            cmp r12, r14
            je .comp_inc_w
            imul rcx, r12, ModuleEntry.SIZE
            lea r9, [r15 + rcx]
            xor ecx, ecx
        .comp_cp:
            mov rax, qword [rbx + rcx]
            mov qword [r9 + rcx], rax
            add rcx, 8
            cmp rcx, ModuleEntry.SIZE
            jb .comp_cp
        .comp_inc_w:
            inc r12
        .comp_nx:
            inc r14
            jmp .comp_lp
        .comp_end:
            mov qword [_g_pe + PeVec.len], r12
        .done:
            mov rax, qword [_g_pe + PeVec.len]
            jmp .out
        .zero:
            xor eax, eax
        .out:
        end
        ret

    // dominant_kind() -> rax=MOD_PE32/MOD_PE32P if any PE module loaded, preferring .exe
    dominant_kind:
        frame save rbx, r12, r13, r14, r15, align 16
            mov r12, qword [_g_pe + PeVec.ptr]
            mov r13, qword [_g_pe + PeVec.len]
            xor r14d, r14d          // first PE kind
            xor r15d, r15d          // exe PE kind
            test r12, r12
            jz .done
            xor ebx, ebx
        .lp:
            cmp rbx, r13
            jae .done
            imul rax, rbx, ModuleEntry.SIZE
            lea r8, [r12 + rax]
            mov edx, dword [r8 + ModuleEntry.kind]
            cmp edx, MOD_PE32
            je .is_pe
            cmp edx, MOD_PE32P
            jne .nx
        .is_pe:
            test r14d, r14d
            jnz .chk_exe
            mov r14d, edx
        .chk_exe:
            mov r9d, dword [r8 + ModuleEntry.path_len]
            cmp r9, 4
            jb .nx
            mov r10, qword [r8 + ModuleEntry.path]
            lea r11, [r10 + r9 - 4]
            cmp byte [r11], '.'
            jne .nx
            movzx eax, byte [r11 + 1]
            or eax, 32
            cmp al, 'e'
            jne .nx
            movzx eax, byte [r11 + 2]
            or eax, 32
            cmp al, 'x'
            jne .nx
            movzx eax, byte [r11 + 3]
            or eax, 32
            cmp al, 'e'
            jne .nx
            test r15d, r15d
            jnz .nx
            mov r15d, edx
        .nx:
            inc rbx
            jmp .lp
        .done:
            mov eax, r15d
            test eax, eax
            jnz .out
            mov eax, r14d
        .out:
        end
        ret

    // _pid_match_rank(pid=rdi, query=rsi, qlen=rdx) -> rax=rank (0=none,1=maps,2=cmdline,3=comm)
    _pid_match_rank:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[4304]), align 16
            // [0..4095]=filebuf, [4096..4159]=pathbuf,
            // [4160]=pid, [4168]=query, [4176]=qlen, [4184]=rank,
            // [4192]=maps_ptr, [4200]=maps_len, [4208]=cur, [4216]=end,
            // [4224]=next_line, [4232]=line_start, [4240..4279]=maps fields
            mov r14, rdi
            mov r12, rsi
            mov r13, rdx
            mov qword [rsp + 4160], rdi
            mov qword [rsp + 4168], rsi
            mov qword [rsp + 4176], rdx
            mov qword [rsp + 4184], 0
            // 1. comm
            mov rdi, r14
            lea rsi, [_s_comm]
            lea rdx, [rsp + 4096]
            call _build_proc_path
            test eax, eax
            jz .try_cmdline
            lea rdi, [rsp + 4096]
            lea rsi, [rsp + 0]
            mov edx, 4096
            call io.read_file
            test rdx, rdx
            jz .try_cmdline
            test rax, rax
            jz .try_cmdline
            mov r15, rax
        .comm_trim:
            test r15, r15
            jz .try_cmdline
            movzx eax, byte [rsp + r15 - 1]
            cmp al, 10
            je .comm_dec
            cmp al, 13
            jne .comm_cmp
        .comm_dec:
            dec r15
            jmp .comm_trim
        .comm_cmp:
            lea rdi, [rsp + 0]
            mov rsi, r15
            mov rdx, r12
            mov rcx, r13
            call _basename_ci_eq
            test rax, rax
            jz .try_cmdline
            mov qword [rsp + 4184], 3
            jmp .done
        .try_cmdline:
            mov rdi, r14
            lea rsi, [_s_cmdline]
            lea rdx, [rsp + 4096]
            call _build_proc_path
            test eax, eax
            jz .try_maps
            lea rdi, [rsp + 4096]
            lea rsi, [rsp + 0]
            mov edx, 4096
            call io.read_file
            test rdx, rdx
            jz .try_maps
            test rax, rax
            jz .try_maps
            mov r15, rax            // total len
            xor ebx, ebx            // pos
        .cmd_tok:
            cmp rbx, r15
            jae .try_maps
            mov rcx, rbx            // token start
        .cmd_scan:
            cmp rbx, r15
            jae .cmd_have
            cmp byte [rsp + rbx], 0
            je .cmd_have
            inc rbx
            jmp .cmd_scan
        .cmd_have:
            mov rsi, rbx
            sub rsi, rcx
            test rsi, rsi
            jz .cmd_next
            lea rdi, [rsp + rcx]
            mov rdx, r12
            mov rcx, r13
            call _basename_ci_eq
            test rax, rax
            jz .cmd_next
            mov qword [rsp + 4184], 2
            jmp .done
        .cmd_next:
            cmp rbx, r15
            jae .try_maps
            inc rbx
            jmp .cmd_tok
        .try_maps:
            mov rdi, r14
            lea rsi, [_s_maps]
            lea rdx, [rsp + 4096]
            call _build_proc_path
            test eax, eax
            jz .done
            lea rdi, [rsp + 4096]
            call _read_dynamic
            test rax, rax
            jz .done
            mov qword [rsp + 4192], rax
            mov qword [rsp + 4200], rdx
            mov qword [rsp + 4280], rcx
            mov rbx, rax
            mov qword [rsp + 4208], rbx
            lea rcx, [rbx + rdx]
            mov qword [rsp + 4216], rcx
        .map_lp:
            mov rbx, qword [rsp + 4208]
            cmp rbx, qword [rsp + 4216]
            jae .maps_done
            mov qword [rsp + 4232], rbx
            mov rcx, rbx
        .map_eol:
            cmp rcx, qword [rsp + 4216]
            jae .map_eol_found
            cmp byte [rcx], 10
            je .map_eol_found
            inc rcx
            jmp .map_eol
        .map_eol_found:
            lea rax, [rcx + 1]
            cmp rcx, qword [rsp + 4216]
            jb .map_next_ok
            mov rax, qword [rsp + 4216]
        .map_next_ok:
            mov qword [rsp + 4224], rax
            mov rdi, qword [rsp + 4232]
            mov rsi, rcx
            lea rdx, [rsp + 4240]
            call parse_mapping
            cmp eax, 1
            jne .map_adv
            mov rdi, qword [rsp + 4240 + 24]
            mov rsi, qword [rsp + 4240 + 32]
            mov rdx, r12
            mov rcx, r13
            call _basename_ci_eq
            test rax, rax
            jz .map_adv
            mov qword [rsp + 4184], 1
            jmp .maps_done
        .map_adv:
            mov rax, qword [rsp + 4224]
            mov qword [rsp + 4208], rax
            jmp .map_lp
        .maps_done:
            mov rdi, qword [rsp + 4192]
            mov rsi, qword [rsp + 4280]
            call linux.munmap
        .done:
            mov rax, qword [rsp + 4184]
        end
        ret

    // find_pid_name(query=rdi, qlen=rsi) -> (rax=best_pid or 0, rdx=best_rank_count)
    find_pid_name:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[4224]), align 16
            // [0..4095]=dirents, [4096]=fd, [4104]=pos, [4112]=end,
            // [4120]=self_pid, [4128]=count, [4136]=best_pid, [4144]=best_rank,
            // [4152]=cur_pid
            mov rbx, rdi
            mov r12, rsi
            mov qword [rsp + 4104], 0
            mov qword [rsp + 4128], 0
            mov qword [rsp + 4136], 0
            mov dword [rsp + 4144], 0
            call linux.getpid
            mov qword [rsp + 4120], rax
            mov rdi, sys.AT_FDCWD
            lea rsi, [_s_procdir]
            mov edx, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
            xor ecx, ecx
            call linux.openat
            test rax, rax
            js .fail
            mov qword [rsp + 4096], rax
        .get_dents:
            mov rdi, qword [rsp + 4096]
            lea rsi, [rsp + 0]
            mov edx, 4096
            call lfs.getdents64
            test rax, rax
            jle .close_done
            mov qword [rsp + 4104], 0
            // pos = rsp base; store absolute pointer? store offset instead
            // Use absolute: [4104] = cur ptr, [4112] = end ptr
            lea rcx, [rsp + 0]
            mov qword [rsp + 4104], rcx
            lea rcx, [rcx + rax]
            mov qword [rsp + 4112], rcx
        .ent_lp:
            mov r13, qword [rsp + 4104]
            cmp r13, qword [rsp + 4112]
            jae .get_dents
            movzx eax, word [r13 + 16]
            test eax, eax
            jz .get_dents
            lea r14, [r13 + 19]     // name
            movzx ecx, byte [r14]
            cmp cl, '0'
            jb .ent_nx
            cmp cl, '9'
            ja .ent_nx
            xor r15d, r15d
            mov r8, r14
        .pid_parse:
            movzx ecx, byte [r8]
            test cl, cl
            jz .pid_ok
            cmp cl, '0'
            jb .ent_nx
            cmp cl, '9'
            ja .ent_nx
            imul r15d, r15d, 10
            sub cl, '0'
            add r15d, ecx
            inc r8
            jmp .pid_parse
        .pid_ok:
            cmp r15, qword [rsp + 4120]
            je .ent_nx
            mov qword [rsp + 4152], r15
            mov rdi, r15
            mov rsi, rbx
            mov rdx, r12
            call _pid_match_rank
            test eax, eax
            jz .ent_nx
            mov r10d, eax           // rank
            mov r9, qword [rsp + 4152]
            mov r8d, dword [rsp + 4144]
            cmp r10d, r8d
            ja .new_best
            jb .ent_nx
            inc qword [rsp + 4128]
            jmp .ent_nx
        .new_best:
            mov qword [rsp + 4128], 1
            mov dword [rsp + 4144], r10d
            mov qword [rsp + 4136], r9
        .ent_nx:
            mov r13, qword [rsp + 4104]
            movzx eax, word [r13 + 16]
            add r13, rax
            mov qword [rsp + 4104], r13
            jmp .ent_lp
        .close_done:
            mov rdi, qword [rsp + 4096]
            call linux.close
            mov rax, qword [rsp + 4136]
            mov rdx, qword [rsp + 4128]
            jmp .out
        .fail:
            xor eax, eax
            xor edx, edx
        .out:
        end
        ret

    // print_pid_tree(pid=rdi) — prints "pid=<p> ppid=<pp> comm=<name>\n"
    print_pid_tree:
        frame save rbx, r12, r13, r14, locals(scratch: u8[2304]), align 16
            // [0..511]=comm, [512..1535]=status, [1536..1599]=pathbuf
            mov r12, rdi
            mov rdi, r12
            lea rsi, [_s_comm]
            lea rdx, [rsp + 1536]
            call _build_proc_path
            test eax, eax
            jz .fail
            lea rdi, [rsp + 1536]
            lea rsi, [rsp + 0]
            mov edx, 512
            call io.read_file
            mov r14, rax
            test rdx, rdx
            jz .comm_none
            test r14, r14
            jz .comm_none
        .trim:
            test r14, r14
            jz .comm_none
            movzx eax, byte [rsp + r14 - 1]
            cmp al, 10
            je .dec
            cmp al, 13
            jne .comm_ok
        .dec:
            dec r14
            jmp .trim
        .comm_none:
            xor r14d, r14d
        .comm_ok:
            mov r13d, 0 // ppid = 0
            mov rdi, r12
            lea rsi, [_s_status]
            lea rdx, [rsp + 1536]
            call _build_proc_path
            test eax, eax
            jz .print
            lea rdi, [rsp + 1536]
            lea rsi, [rsp + 512]
            mov edx, 1024
            call io.read_file
            test rdx, rdx
            jz .print
            mov rbx, rax            // status len
            xor ecx, ecx
        .srch_lp:
            cmp rcx, rbx
            jae .print
            // check line start for "PPid:"
            test rcx, rcx
            je .line_start
            cmp byte [rsp + 512 + rcx - 1], 10
            jne .srch_nx
        .line_start:
            lea r8, [rcx + 5]
            cmp r8, rbx
            ja .print
            cmp byte [rsp + 512 + rcx + 0], 'P'
            jne .srch_nx
            cmp byte [rsp + 512 + rcx + 1], 'P'
            jne .srch_nx
            cmp byte [rsp + 512 + rcx + 2], 'i'
            jne .srch_nx
            cmp byte [rsp + 512 + rcx + 3], 'd'
            jne .srch_nx
            cmp byte [rsp + 512 + rcx + 4], ':'
            jne .srch_nx
            lea r8, [rcx + 5]
        .ws_skip:
            cmp r8, rbx
            jae .print
            movzx eax, byte [rsp + 512 + r8]
            cmp al, ' '
            je .ws_inc
            cmp al, 9
            jne .parse_pp
        .ws_inc:
            inc r8
            jmp .ws_skip
        .parse_pp:
            xor r13d, r13d
        .pp_lp:
            cmp r8, rbx
            jae .print
            movzx eax, byte [rsp + 512 + r8]
            cmp al, '0'
            jb .print
            cmp al, '9'
            ja .print
            imul r13d, r13d, 10
            sub al, '0'
            add r13d, eax
            inc r8
            jmp .pp_lp
        .srch_nx:
            inc rcx
            jmp .srch_lp
        .print:
            lea rdi, [.s_pid]
            call io.write_cstr
            mov rdi, r12
            call io.write_dec64
            lea rdi, [.s_ppid]
            call io.write_cstr
            mov rdi, r13
            call io.write_dec64
            lea rdi, [.s_comm]
            call io.write_cstr
            lea rdi, [rsp + 0]
            mov rsi, r14
            call io.write_str
            call io.write_nl
            jmp .out
        .fail:
            xor eax, eax
        .out:
        end
        ret

        .s_pid:  byte "pid=", 0
        .s_ppid: byte " ppid=", 0
        .s_comm: byte " comm=", 0
end
end
