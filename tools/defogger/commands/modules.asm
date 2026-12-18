// tools/defogger/commands/modules.asm — modules / exports / imports / pe CLI commands
// Regions: rodata, text

import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/cli_parse.asm" as clip
import "defogger/core/pe.asm" as pe
import "defogger/core/abi.asm" as abi
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn

if_arch x86
    bits 64
end

if_arch x86_64
    contract _kind_str
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _contains_ci
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rcx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract _filter_match
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract _print_mod_line
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 120
        stack_net 0
    end
    contract cmd_modules
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 960
        stack_net 0
    end
    contract cmd_exports
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1248
        stack_net 0
    end
    contract cmd_imports
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 768
        stack_net 0
    end
    contract cmd_pe
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1480
        stack_net 0
    end
end

region rodata, align=8
if_arch x86_64
    s_k_pe32:      byte "PE32", 0
    s_k_pe32p:     byte "PE32+", 0
    s_k_elf32:     byte "ELF32", 0
    s_k_elf64:     byte "ELF64", 0
    s_k_unknown:   byte "unknown", 0
    s_base_eq:     byte "base=", 0
    s_vend_eq:     byte " vend=", 0
    s_size_eq:     byte " size=", 0
    s_kind_eq:     byte " kind=", 0
    s_exports_eq:  byte " exports=", 0
    s_imports_eq:  byte " imports=", 0
    s_path_eq:     byte " path=", 0
    s_no_mods:     byte "no modules loaded\n", 0
    s_err_nomod:   byte "error: no active target\n", 0
    s_c_refresh:   byte "refresh", 0
    s_c_load:      byte "load", 0
    s_c_info:      byte "info", 0
    s_c_demangle:  byte "demangle", 0
    s_err_modnf:   byte "error: module not found\n", 0
    s_err_nope:    byte "error: module has no PE exports/imports\n", 0
    s_no_exports:  byte "no exports\n", 0
    s_no_matching: byte "no matching exports\n", 0
    s_no_imports:  byte "no imports\n", 0
    s_no_mimp:     byte "no matching imports\n", 0
    s_no_pe:       byte "error: failed to load PE file\n", 0
    s_space:       byte " ", 0
    s_loaded_pfx:  byte "loaded: ", 0
    s_rva_eq:      byte "rva=", 0
    s_va_eq:       byte " va=", 0
    s_ord_eq:      byte " ord=", 0
    s_name_eq:     byte " name=", 0
    s_unnamed:     byte "<unnamed>", 0
    s_dem_eq:      byte " [demangled: ", 0
    s_fwd_eq:      byte " fwd=", 0
    s_iat_eq:      byte "iat=", 0
    s_bang:        byte "!", 0
    s_hash:        byte "#", 0
    s_pe_usage:    byte "usage: pe load <path> [base] | pe info <module> | pe demangle <name>\n", 0
    s_pe_hdr:      byte "module ", 0
    s_pe_kind:     byte "\n  kind=", 0
    s_pe_machine:  byte " machine=0x", 0
    s_pe_base:     byte " base=", 0
    s_pe_ibase:    byte " image_base=", 0
    s_pe_entry:    byte " entry_rva=", 0
    s_pe_soi:      byte " size_of_image=", 0
    s_pe_secs:     byte " sections=", 0
    s_pe_dirs:     byte "\n  dirs: export=", 0
    s_pe_imp:      byte " import=", 0
    s_pe_rel:      byte " basereloc=", 0
    s_pe_tls:      byte " tls=", 0
    s_pe_slash:    byte "/", 0
    s_pe_cnts:     byte "\n  exports=", 0
    s_pe_impcnt:   byte " imports=", 0
    s_pe_sec:      byte "\n  section ", 0
    s_pe_va:       byte " va=0x", 0
    s_pe_vs:       byte " vsize=0x", 0
    s_pe_raw:      byte " raw=0x", 0
    s_pe_at:       byte "@0x", 0
    s_pe_chars:    byte " chars=0x", 0
    s_pe_noload:   byte "error: module headers not loaded\n", 0
end
end

region text, align=16
if_arch x86_64
    _kind_str:
        mov eax, edi
        cmp eax, pe.MOD_PE32
        je .pe32
        cmp eax, pe.MOD_PE32P
        je .pe32p
        cmp eax, pe.MOD_ELF32
        je .elf32
        cmp eax, pe.MOD_ELF64
        je .elf64
        lea rax, [s_k_unknown]
        ret
    .pe32:
        lea rax, [s_k_pe32]
        ret
    .pe32p:
        lea rax, [s_k_pe32p]
        ret
    .elf32:
        lea rax, [s_k_elf32]
        ret
    .elf64:
        lea rax, [s_k_elf64]
        ret

    // _contains_ci(hay=rdi, hlen=rsi, needle=rdx, nlen=rcx) -> rax=1/0
    _contains_ci:
        test rcx, rcx
        jz .yes
        cmp rcx, rsi
        ja .no
        xor r8d, r8d            // start offset
    .start_lp:
        mov rax, rsi
        sub rax, rcx
        cmp r8, rax
        ja .no
        xor r9d, r9d
    .cmp_lp:
        cmp r9, rcx
        jae .yes
        lea r10, [r8 + r9]
        movzx eax, byte [rdi + r10]
        movzx r11d, byte [rdx + r9]
        cmp al, 'A'
        jb .l1
        cmp al, 'Z'
        ja .l1
        add al, 32
    .l1:
        cmp r11b, 'A'
        jb .l2
        cmp r11b, 'Z'
        ja .l2
        add r11b, 32
    .l2:
        cmp al, r11b
        jne .nx_start
        inc r9
        jmp .cmp_lp
    .nx_start:
        inc r8
        jmp .start_lp
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // _filter_match(name=rdi, nlen=rsi, filt=rdx, flen=rcx) -> rax=1/0
    _filter_match:
        test rcx, rcx
        jz .yes
        test rdi, rdi
        jz .no
        call _contains_ci
        ret
    .yes:
        mov eax, 1
        ret
    .no:
        xor eax, eax
        ret

    // _print_mod_line(mod=rdi)
    _print_mod_line:
        frame save rbx, align 16
            mov rbx, rdi
            lea rdi, [s_base_eq]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.base]
            call io.write_hex64
            lea rdi, [s_vend_eq]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.vend]
            call io.write_hex64
            lea rdi, [s_size_eq]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.size]
            call io.write_hex64
            lea rdi, [s_kind_eq]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.kind]
            call _kind_str
            mov rdi, rax
            call io.write_cstr
            lea rdi, [s_exports_eq]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.exports + pe.PeVec.len]
            call io.write_dec64
            lea rdi, [s_imports_eq]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.imports + pe.PeVec.len]
            call io.write_dec64
            lea rdi, [s_path_eq]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.path]
            mov esi, dword [rbx + pe.ModuleEntry.path_len]
            call io.write_str
            call io.write_nl
        end
        ret

    cmd_modules:
        frame save rbx, r12, r13, r14, r15, align 16
            mov r12, rdi
            mov r13, rsi
            mov rdi, r12
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .list
            mov rdi, rax
            mov rsi, rdx
            lea rdx, [s_c_refresh]
            call cmn.tok_is
            test rax, rax
            jz .list
            mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
            test edi, edi
            jz .no_tgt
            call pe.discover_pid
            call cmn.auto_select_abi
            jmp .list
        .no_tgt:
            lea rdi, [s_err_nomod]
            call io.write_cstr
            xor eax, eax
            jmp .out
        .list:
            mov r14, qword [pe._g_pe + pe.PeVec.len]
            test r14, r14
            jnz .have
            lea rdi, [s_no_mods]
            call io.write_cstr
            jmp .ok
        .have:
            xor ebx, ebx
        .lp:
            cmp rbx, r14
            jae .ok
            mov rax, qword [pe._g_pe + pe.PeVec.ptr]
            imul rdx, rbx, pe.ModuleEntry.SIZE
            lea rdi, [rax + rdx]
            call _print_mod_line
            inc rbx
            jmp .lp
        .ok:
            xor eax, eax
        .out:
        end
        ret

    cmd_exports:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[512]), align 16
            // [0..255]=demangle output buffer
            mov r12, rdi
            mov r13, rsi
            mov rdi, r12
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .usage
            mov rbx, rcx            // after module token
            mov r14, rax            // module name ptr
            mov r15, rdx            // module name len
            // optional filter token
            mov qword [rsp + 256], 0
            mov qword [rsp + 264], 0
            mov rdi, rbx
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .have_filter
            mov qword [rsp + 256], rax
            mov qword [rsp + 264], rdx
        .have_filter:
            mov rdi, r14
            mov rsi, r15
            call pe.module_find_name
            test rax, rax
            jz .mod_nf
            mov rbx, rax            // ModuleEntry*
            cmp dword [rbx + pe.ModuleEntry.pe_loaded], 0
            jne .loaded
            // attempt on-demand load
            mov rcx, qword [pe._g_pe + pe.PeVec.ptr]
            mov rax, rbx
            sub rax, rcx
            xor edx, edx
            mov ecx, pe.ModuleEntry.SIZE
            div rcx
            mov rdi, rax
            call pe.module_load_pe
            test eax, eax
            jz .no_pe
        .loaded:
            mov r14, qword [rbx + pe.ModuleEntry.exports + pe.PeVec.len]
            test r14, r14
            jnz .loop_init
            lea rdi, [s_no_exports]
            call io.write_cstr
            jmp .ok
        .loop_init:
            xor r15d, r15d
            xor ecx, ecx            // matched count (use stack? use [rsp+272])
            mov qword [rsp + 272], 0
        .lp:
            cmp r15, r14
            jae .done_lp
            mov rax, qword [rbx + pe.ModuleEntry.exports + pe.PeVec.ptr]
            imul rdx, r15, pe.ExportEntry.SIZE
            lea r13, [rax + rdx]    // ExportEntry* (r13 was args_end no longer needed)
            mov rdi, qword [r13 + pe.ExportEntry.name_ptr]
            mov esi, dword [r13 + pe.ExportEntry.name_len]
            mov rdx, qword [rsp + 256]
            mov rcx, qword [rsp + 264]
            call _filter_match
            test rax, rax
            jz .nx
            inc qword [rsp + 272]
            lea rdi, [s_rva_eq]
            call io.write_cstr
            mov edi, dword [r13 + pe.ExportEntry.rva]
            call io.write_hex32x
            lea rdi, [s_va_eq]
            call io.write_cstr
            mov edi, dword [r13 + pe.ExportEntry.rva]
            add rdi, qword [rbx + pe.ModuleEntry.base]
            call io.write_hex64
            lea rdi, [s_ord_eq]
            call io.write_cstr
            mov edi, dword [r13 + pe.ExportEntry.ordinal]
            call io.write_dec64
            lea rdi, [s_name_eq]
            call io.write_cstr
            mov rdi, qword [r13 + pe.ExportEntry.name_ptr]
            test rdi, rdi
            jz .unnamed
            mov esi, dword [r13 + pe.ExportEntry.name_len]
            test esi, esi
            jz .unnamed
            call io.write_str
            // demangle if MSVC-mangled (?...)
            mov rdi, qword [r13 + pe.ExportEntry.name_ptr]
            mov esi, dword [r13 + pe.ExportEntry.name_len]
            test rdi, rdi
            jz .fwd
            test esi, esi
            jz .fwd
            cmp byte [rdi], '?'
            jne .fwd
            mov esi, dword [r13 + pe.ExportEntry.name_len]
            lea rdx, [rsp + 0]
            mov ecx, 255
            call pe.demangle
            test rax, rax
            jz .fwd
            mov qword [rsp + 280], rax
            lea rdi, [s_dem_eq]
            call io.write_cstr
            lea rdi, [rsp + 0]
            mov rsi, qword [rsp + 280]
            call io.write_str
            lea rdi, [cmn.s_rb]
            call io.write_cstr
            jmp .fwd
        .unnamed:
            lea rdi, [s_unnamed]
            call io.write_cstr
        .fwd:
            mov rdi, qword [r13 + pe.ExportEntry.fwd_ptr]
            test rdi, rdi
            jz .nl
            mov esi, dword [r13 + pe.ExportEntry.fwd_len]
            test esi, esi
            jz .nl
            lea rdi, [s_fwd_eq]
            call io.write_cstr
            mov rdi, qword [r13 + pe.ExportEntry.fwd_ptr]
            mov esi, dword [r13 + pe.ExportEntry.fwd_len]
            call io.write_str
        .nl:
            call io.write_nl
        .nx:
            inc r15
            jmp .lp
        .done_lp:
            cmp qword [rsp + 272], 0
            jne .ok
            lea rdi, [s_no_matching]
            call io.write_cstr
            jmp .ok
        .mod_nf:
            lea rdi, [s_err_modnf]
            call io.write_cstr
            jmp .ok
        .no_pe:
            lea rdi, [s_err_nope]
            call io.write_cstr
            jmp .ok
        .usage:
            lea rdi, [cmn.s_err_usage]
            call io.write_cstr
        .ok:
            xor eax, eax
        end
        ret

    cmd_imports:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[32]), align 16
            mov r12, rdi
            mov r13, rsi
            mov rdi, r12
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .usage
            mov rbx, rcx
            mov r14, rax
            mov r15, rdx
            mov qword [rsp + 0], 0
            mov qword [rsp + 8], 0
            mov rdi, rbx
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .have_filter
            mov qword [rsp + 0], rax
            mov qword [rsp + 8], rdx
        .have_filter:
            mov rdi, r14
            mov rsi, r15
            call pe.module_find_name
            test rax, rax
            jz .mod_nf
            mov rbx, rax
            cmp dword [rbx + pe.ModuleEntry.pe_loaded], 0
            jne .loaded
            mov rcx, qword [pe._g_pe + pe.PeVec.ptr]
            mov rax, rbx
            sub rax, rcx
            xor edx, edx
            mov ecx, pe.ModuleEntry.SIZE
            div rcx
            mov rdi, rax
            call pe.module_load_pe
            test eax, eax
            jz .no_pe
        .loaded:
            mov r14, qword [rbx + pe.ModuleEntry.imports + pe.PeVec.len]
            test r14, r14
            jnz .loop_init
            lea rdi, [s_no_imports]
            call io.write_cstr
            jmp .ok
        .loop_init:
            xor r15d, r15d
            mov qword [rsp + 16], 0
        .lp:
            cmp r15, r14
            jae .done_lp
            mov rax, qword [rbx + pe.ModuleEntry.imports + pe.PeVec.ptr]
            imul rdx, r15, pe.ImportEntry.SIZE
            lea r13, [rax + rdx]
            // filter on function name, or DLL name when ordinal / unnamed
            cmp qword [rsp + 8], 0
            je .pass
            mov rdi, qword [r13 + pe.ImportEntry.name_ptr]
            mov esi, dword [r13 + pe.ImportEntry.name_len]
            test rdi, rdi
            jnz .has_name
            mov rdi, qword [r13 + pe.ImportEntry.dll_ptr]
            mov esi, dword [r13 + pe.ImportEntry.dll_len]
        .has_name:
            mov rdx, qword [rsp + 0]
            mov rcx, qword [rsp + 8]
            call _filter_match
            test rax, rax
            jz .nx
        .pass:
            inc qword [rsp + 16]
            lea rdi, [s_iat_eq]
            call io.write_cstr
            mov edi, dword [r13 + pe.ImportEntry.iat_rva]
            add rdi, qword [rbx + pe.ModuleEntry.base]
            call io.write_hex64
            lea rdi, [s_space]
            call io.write_cstr
            mov rdi, qword [r13 + pe.ImportEntry.dll_ptr]
            mov esi, dword [r13 + pe.ImportEntry.dll_len]
            call io.write_str
            lea rdi, [s_bang]
            call io.write_cstr
            cmp dword [r13 + pe.ImportEntry.by_ordinal], 0
            je .by_name
            lea rdi, [s_hash]
            call io.write_cstr
            mov edi, dword [r13 + pe.ImportEntry.ordinal]
            call io.write_dec64
            jmp .nl
        .by_name:
            mov rdi, qword [r13 + pe.ImportEntry.name_ptr]
            test rdi, rdi
            jz .nl
            mov esi, dword [r13 + pe.ImportEntry.name_len]
            call io.write_str
        .nl:
            call io.write_nl
        .nx:
            inc r15
            jmp .lp
        .done_lp:
            cmp qword [rsp + 16], 0
            jne .ok
            lea rdi, [s_no_mimp]
            call io.write_cstr
            jmp .ok
        .mod_nf:
            lea rdi, [s_err_modnf]
            call io.write_cstr
            jmp .ok
        .no_pe:
            lea rdi, [s_err_nope]
            call io.write_cstr
            jmp .ok
        .usage:
            lea rdi, [cmn.s_err_usage]
            call io.write_cstr
        .ok:
            xor eax, eax
        end
        ret

    cmd_pe:
        frame save rbx, r12, r13, r14, r15, locals(scratch: u8[640]), align 16
            mov r12, rdi
            mov r13, rsi
            mov rdi, r12
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .usage
            mov rbx, rcx
            mov r14, rax
            mov r15, rdx
            mov rdi, r14
            mov rsi, r15
            lea rdx, [s_c_load]
            call cmn.tok_is
            test rax, rax
            jnz .do_load
            mov rdi, r14
            mov rsi, r15
            lea rdx, [s_c_info]
            call cmn.tok_is
            test rax, rax
            jnz .do_info
            mov rdi, r14
            mov rsi, r15
            lea rdx, [s_c_demangle]
            call cmn.tok_is
            test rax, rax
            jnz .do_demangle
            jmp .usage
        .do_load:
            mov rdi, rbx
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .usage
            mov qword [rsp + 0], rax
            mov qword [rsp + 8], rdx
            mov qword [rsp + 16], 0
            mov rbx, rcx
            mov rdi, rbx
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .load_go
            mov rdi, rax
            mov rsi, rdx
            call clip.parse_u64
            test rdx, rdx
            jz .usage
            mov qword [rsp + 16], rax
        .load_go:
            mov rdi, qword [rsp + 0]
            mov rsi, qword [rsp + 8]
            mov rdx, qword [rsp + 16]
            call pe.load_file
            test rax, rax
            jz .no_pe
            mov rbx, rax
            lea rdi, [s_loaded_pfx]
            call io.write_cstr
            mov rdi, rbx
            call _print_mod_line
            // auto-select ABI from PE bitness if not explicit
            cmp dword [st.g_abi_explicit], 0
            jne .ok
            mov edi, dword [st.g_ctx + kapi.TargetCtx.compat32]
            mov esi, dword [rbx + pe.ModuleEntry.kind]
            call abi.default_for
            mov dword [st.g_abi_mode], eax
            mov dword [st.g_ctx + kapi.TargetCtx.abi_mode], eax
            jmp .ok
        .do_info:
            mov rdi, rbx
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .usage
            mov rdi, rax
            mov rsi, rdx
            call pe.module_find_name
            test rax, rax
            jz .mod_nf
            mov rbx, rax
            cmp dword [rbx + pe.ModuleEntry.pe_loaded], 0
            jne .info_go
            mov rcx, qword [pe._g_pe + pe.PeVec.ptr]
            mov rax, rbx
            sub rax, rcx
            xor edx, edx
            mov ecx, pe.ModuleEntry.SIZE
            div rcx
            mov rdi, rax
            call pe.module_load_pe
            test eax, eax
            jz .noload
        .info_go:
            lea rdi, [s_pe_hdr]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.path]
            mov esi, dword [rbx + pe.ModuleEntry.path_len]
            call io.write_str
            lea rdi, [s_pe_kind]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.kind]
            call _kind_str
            mov rdi, rax
            call io.write_cstr
            lea rdi, [s_pe_machine]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.machine]
            call io.write_hex32
            lea rdi, [s_pe_base]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.base]
            call io.write_hex64
            lea rdi, [s_pe_ibase]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.image_base]
            call io.write_hex64
            lea rdi, [s_pe_entry]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.entry_rva]
            call io.write_hex32x
            lea rdi, [s_pe_soi]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.size_of_image]
            call io.write_hex32x
            lea rdi, [s_pe_secs]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.num_sections]
            call io.write_dec64
            lea rdi, [s_pe_dirs]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.exp_dir_rva]
            call io.write_hex32x
            lea rdi, [s_pe_slash]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.exp_dir_size]
            call io.write_hex32x
            lea rdi, [s_pe_imp]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.imp_dir_rva]
            call io.write_hex32x
            lea rdi, [s_pe_slash]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.imp_dir_size]
            call io.write_hex32x
            lea rdi, [s_pe_rel]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.reloc_rva]
            call io.write_hex32x
            lea rdi, [s_pe_slash]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.reloc_size]
            call io.write_hex32x
            lea rdi, [s_pe_tls]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.tls_rva]
            call io.write_hex32x
            lea rdi, [s_pe_slash]
            call io.write_cstr
            mov edi, dword [rbx + pe.ModuleEntry.tls_size]
            call io.write_hex32x
            lea rdi, [s_pe_cnts]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.exports + pe.PeVec.len]
            call io.write_dec64
            lea rdi, [s_pe_impcnt]
            call io.write_cstr
            mov rdi, qword [rbx + pe.ModuleEntry.imports + pe.PeVec.len]
            call io.write_dec64
            // sections
            xor r15d, r15d
        .sec_lp:
            cmp r15d, dword [rbx + pe.ModuleEntry.num_sections]
            jae .sec_done
            lea rdi, [s_pe_sec]
            call io.write_cstr
            mov rdi, r15
            call io.write_dec64
            // name 8 bytes at sec_off + idx*40
            mov r14, qword [rbx + pe.ModuleEntry.image_file]
            mov rax, qword [rbx + pe.ModuleEntry.sec_off]
            imul rcx, r15, 40
            add rax, rcx
            add r14, rax
            // copy name into local buffer rsp+32..39, nul, trim trailing zero
            mov ecx, 8
            xor edx, edx
        .nm_cp:
            cmp edx, 8
            jae .nm_done
            mov al, byte [r14 + rdx]
            mov byte [rsp + 32 + rdx], al
            inc edx
            jmp .nm_cp
        .nm_done:
            mov byte [rsp + 40], 0
            // trim NULs? write_cstr stops at first NUL naturally
            lea rdi, [cmn.s_sp]
            call io.write_cstr
            lea rdi, [rsp + 32]
            call io.write_cstr
            lea rdi, [s_pe_va]
            call io.write_cstr
            mov eax, dword [r14 + 12]
            lea rdi, [rsp + 48]
            // print hex without 0x prefix using write_hex32? easier: io.write_hex32
            mov edi, dword [r14 + 12]
            call io.write_hex32
            lea rdi, [s_pe_vs]
            call io.write_cstr
            mov edi, dword [r14 + 8]
            call io.write_hex32
            lea rdi, [s_pe_raw]
            call io.write_cstr
            mov edi, dword [r14 + 16]
            call io.write_hex32
            lea rdi, [s_pe_at]
            call io.write_cstr
            mov edi, dword [r14 + 20]
            call io.write_hex32
            lea rdi, [s_pe_chars]
            call io.write_cstr
            mov edi, dword [r14 + 36]
            call io.write_hex32
            inc r15d
            jmp .sec_lp
        .sec_done:
            call io.write_nl
            jmp .ok
        .do_demangle:
            mov rdi, rbx
            mov rsi, r13
            call clip.next_tok
            test rdx, rdx
            jz .usage
            mov rdi, rax
            mov rsi, rdx
            lea rdx, [rsp + 0]
            mov ecx, 512
            call pe.demangle
            lea rdi, [rsp + 0]
            mov rsi, rax
            call io.write_str
            call io.write_nl
            jmp .ok
        .mod_nf:
            lea rdi, [s_err_modnf]
            call io.write_cstr
            jmp .ok
        .no_pe:
            lea rdi, [s_no_pe]
            call io.write_cstr
            jmp .ok
        .noload:
            lea rdi, [s_pe_noload]
            call io.write_cstr
            jmp .ok
        .usage:
            lea rdi, [s_pe_usage]
            call io.write_cstr
        .ok:
            xor eax, eax
        end
        ret
end
end
