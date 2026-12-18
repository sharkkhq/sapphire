// tools/defogger/commands/mem.asm — Register, memory examine (x/), disassembly, and where commands
// Regions: rodata, text

import "defogger/api/types.asm" as kapi
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/platform/linux/io.asm" as io
import "defogger/core/symmap.asm" as sym
import "defogger/core/provenance.asm" as prov
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/pe.asm" as pe
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/adapter_rsp.asm" as arsp
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn

if_arch x86
    bits 64
end

if_arch x86_64
    contract cmd_regs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2112
        stack_net 0
    end
    contract cmd_x
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1920
        stack_net 0
    end
    contract cmd_disas
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2560
        stack_net 0
    end
    contract cmd_where
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2560
        stack_net 0
    end
end

region rodata, align=8
s_err_reg:     byte "error: unknown register\n", 0
s_eq:          byte "=", 0
s_wfmt_f32:      byte "f32", 0
s_wfmt_i32:      byte "i32", 0
s_wfmt_all:      byte "all", 0
s_err_gpu_mem:   byte "gpu memory unavailable at ", 0
end

region text, align=16
cmd_regs:
    frame save rbx, r12, r13, r14, r15, locals(buf: u8[96]), align 16
        // [rsp+0..63]=TargetDesc, [rsp+64]=val
        mov r12, rdi                    // args_ptr
        mov r13, rsi                    // args_end

    // GPU wave selected?
    lea rdi, [st.g_gpu_ent]
    call gent.get_selected_wave
    test rax, rax
    jz .regs_cpu
    mov rbx, rax                    // GpuWaveEntity*
    mov eax, dword [st.g_dfg_loaded]
    mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    xor r14d, r14d                  // fmt = TWAVE_FMT_HEX
    xor r15d, r15d                  // show_all = 0
.regs_w_arg:
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .regs_w_go
    mov r12, rcx
    mov qword [rsp + 72], rax
    mov qword [rsp + 80], rdx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [s_wfmt_f32]
    call cmn.tok_is
    test rax, rax
    jz .regs_w_chk_i32
    mov r14d, ct.TWAVE_FMT_F32
    jmp .regs_w_arg
.regs_w_chk_i32:
    mov rdi, qword [rsp + 72]
    mov rsi, qword [rsp + 80]
    lea rdx, [s_wfmt_i32]
    call cmn.tok_is
    test rax, rax
    jz .regs_w_chk_all
    mov r14d, ct.TWAVE_FMT_I32
    jmp .regs_w_arg
.regs_w_chk_all:
    mov rdi, qword [rsp + 72]
    mov rsi, qword [rsp + 80]
    lea rdx, [s_wfmt_all]
    call cmn.tok_is
    test rax, rax
    jz .regs_w_arg
    mov r15d, 1
    jmp .regs_w_arg
.regs_w_go:
    lea rdi, [st.g_wave_ctx]
    mov rsi, rbx
    mov edx, r14d
    mov ecx, r15d
    call wi.print_regs
    jmp .ok

.regs_cpu:
    lea rdi, [st.g_target]
    mov rsi, rsp
    call disp.describe
    test rax, rax
    js .notgt

    // Check optional single-register name argument
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jnz .single_reg

    // Native x86-64: preserve exact M0/M1 regs formatting
    cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_NATIVE
    jne .remote_all
    mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
    call ptc.print_regs
    jmp .ok

.single_reg:
    mov r14, rax                    // name_ptr
    mov r15, rdx                    // name_len
    mov rdi, rsp
    mov rsi, r14
    mov rdx, r15
    call disp.find_reg_by_name
    test rax, rax
    js .bad_reg
    mov rbx, rax
    mov rdi, r14
    mov rsi, r15
    call io.write_str
    lea rdi, [s_eq]
    call io.write_cstr
    lea rdi, [st.g_target]
    mov rsi, rbx
    lea rdx, [rsp + 64]
    call disp.read_reg
    test rax, rax
    js .s_unavail
    mov rdi, qword [rsp + 64]
    call io.write_hex64
    call io.write_nl
    jmp .ok
.s_unavail:
    lea rdi, [cmn.s_unavail]
    call io.write_cstr
    call io.write_nl
    jmp .ok
.bad_reg:
    lea rdi, [s_err_reg]
    call io.write_cstr
    jmp .ok

.remote_all:
    mov r14d, dword [rsp + ct.TargetDesc.reg_count]
    cmp r14d, 40
    jbe .rc_ok
    mov r14d, 40
.rc_ok:
    xor r15d, r15d                  // reg index
    xor ebx, ebx                    // col counter (0..3)
.rlp:
    cmp r15d, r14d
    jae .rdone
    mov rax, qword [rsp + ct.TargetDesc.regs_ptr]
    imul rcx, r15, ct.TargetRegDesc.SIZE
    lea r12, [rax + rcx]
    // Show registers with bitsize <= 64
    cmp dword [r12 + ct.TargetRegDesc.bitsize], 64
    ja .rnx
    test ebx, ebx
    jz .no_sp
    lea rdi, [cmn.s_sp]
    call io.write_cstr
.no_sp:
    mov rdi, qword [r12 + ct.TargetRegDesc.name_ptr]
    mov esi, dword [r12 + ct.TargetRegDesc.name_len]
    call io.write_str
    lea rdi, [s_eq]
    call io.write_cstr
    lea rdi, [st.g_target]
    mov rsi, r15
    lea rdx, [rsp + 64]
    call disp.read_reg
    test rax, rax
    js .r_unav
    mov rdi, qword [rsp + 64]
    call io.write_hex64
    jmp .r_col
.r_unav:
    lea rdi, [cmn.s_unavail]
    call io.write_cstr
.r_col:
    inc ebx
    cmp ebx, 4
    jb .rnx
    call io.write_nl
    xor ebx, ebx
.rnx:
    inc r15d
    jmp .rlp
.rdone:
    test ebx, ebx
    jz .ok
    call io.write_nl
    jmp .ok
.notgt:
    lea rdi, [cmn.s_err_notgt]
    call io.write_cstr
.ok:
        xor eax, eax
    end
    ret

cmd_x:
    frame save rbx, r12, r13, r14, r15, locals(buf: u8[48]), align 16
        // [rsp+0]=count, [rsp+8]=elem_sz, [rsp+16]=addr, [rsp+24]=got, [rsp+32]=fault
        mov rbx, rdi                    // args_ptr
    mov r13, rsi                    // args_end
    // tok_ptr = rdx ("x/..."), tok_len = rcx
    cmp rcx, 3
    jb .usage
    lea rdi, [rdx + 2]
    lea rsi, [rcx - 2]
    call clip.parse_x_spec
    test rcx, rcx
    jz .usage
    mov qword [rsp + 0], rax        // count
    mov qword [rsp + 8], rdx        // elem_size

    mov rdi, rbx
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .usage
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov qword [rsp + 16], rax       // addr

    mov rcx, qword [rsp + 0]
    imul rcx, qword [rsp + 8]
    cmp rcx, 4096
    jbe .len_ok
    mov ecx, 4096
.len_ok:
    cmp dword [st.g_gpu_ent + gent.GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
    jne .x_cpu_rd
    lea rdi, [st.g_wave_ctx]
    mov rsi, qword [rsp + 16]
    lea rdx, [st.g_mem_buf]
    call wi.read_mem
    test rax, rax
    jle .x_gpu_unavail
    xor edx, edx
    jmp .x_rd_ok
.x_gpu_unavail:
    lea rdi, [s_err_gpu_mem]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    call io.write_hex64
    call io.write_nl
    jmp .ok
.x_cpu_rd:
    lea rdi, [st.g_target]
    mov rsi, qword [rsp + 16]
    lea rdx, [st.g_mem_buf]
    call disp.read_mem
    test rax, rax
    jg .x_rd_ok
    // Offline/fallback read from loaded PE module image
    mov rdi, qword [rsp + 16]
    lea rsi, [st.g_mem_buf]
    mov rdx, qword [rsp + 0]
    imul rdx, qword [rsp + 8]
    cmp rdx, 4096
    jbe .x_pe_len
    mov edx, 4096
.x_pe_len:
    call cmn.read_pe_va
    test rax, rax
    jle .mem_err
    xor edx, edx
.x_rd_ok:
    mov qword [rsp + 24], rax       // bytes read
    mov qword [rsp + 32], rdx       // fault

    mov rdi, qword [rsp + 16]
    call io.write_hex64
    lea rdi, [cmn.s_colon]
    call io.write_cstr

    mov r12, qword [rsp + 8]        // elem_size
    xor r14d, r14d                  // offset
    mov r15, qword [rsp + 24]       // total_got
.x_lp:
    lea rax, [r14 + r12]
    cmp rax, r15
    ja .x_end
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    lea rcx, [st.g_mem_buf]
    add rcx, r14
    do native
        let elem_sz @ r12
        match elem_sz
        when 1 goto .x1
        when 2 goto .x2
        when 4 goto .x4
        end
    end
    mov rdi, qword [rcx]
    call io.write_hex64
    jmp .x_nx
.x1:
    movzx edi, byte [rcx]
    call io.write_hex8
    jmp .x_nx
.x2:
    movzx edi, word [rcx]
    call io.write_hex32
    jmp .x_nx
.x4:
    mov edi, dword [rcx]
    call io.write_hex32
.x_nx:
    add r14, r12
    jmp .x_lp
.x_end:
    call io.write_nl
    mov rax, qword [rsp + 0]
    imul rax, qword [rsp + 8]
    cmp qword [rsp + 24], rax
    jae .ok
    lea rdi, [cmn.s_partial_1]
    call io.write_cstr
    mov rdi, qword [rsp + 24]
    call io.write_dec64
    lea rdi, [cmn.s_slash]
    call io.write_cstr
    mov rax, qword [rsp + 0]
    imul rax, qword [rsp + 8]
    mov rdi, rax
    call io.write_dec64
    lea rdi, [cmn.s_partial_2]
    call io.write_cstr
    mov rdi, qword [rsp + 16]
    add rdi, qword [rsp + 24]
    call io.write_hex64
    lea rdi, [cmn.s_rparen_nl]
    call io.write_cstr
    jmp .ok
.mem_err:
    lea rdi, [cmn.s_err_mem]
    call io.write_cstr
    jmp .ok
.bad_sym:
    lea rdi, [cmn.s_err_sym]
    call io.write_cstr
    jmp .ok
.usage:
    lea rdi, [cmn.s_err_usage]
    call io.write_cstr
.ok:
        xor eax, eax
    end
    ret

cmd_disas:
    frame save rbx, r12, r13, r14, r15, locals(buf: u8[320]), align 16
        // [rsp+0..63]=TargetDesc, [rsp+64..79]=insn_bytes, [rsp+80]=pc, [rsp+88]=count, [rsp+96]=target
        mov r12, rdi                    // args_ptr
    mov r13, rsi                    // args_end
    mov qword [rsp + 88], 10        // default count = 10

    // GPU wave selected?
    lea rdi, [st.g_gpu_ent]
    call gent.get_selected_wave
    test rax, rax
    jz .disas_cpu
    mov rbx, rax                    // GpuWaveEntity*
    mov eax, dword [st.g_dfg_loaded]
    mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    mov r14, qword [rbx + gent.GpuWaveEntity.pc]
    mov r15d, 8                     // default count = 8
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_w_go
    mov r12, rcx
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .disas_w_go
    cmp rax, 64
    jbe .disas_w_cnt
    mov r14, rax                    // address argument
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .disas_w_go
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .disas_w_go
.disas_w_cnt:
    mov r15d, eax
.disas_w_go:
    lea rdi, [st.g_wave_ctx]
    mov rsi, rbx
    mov rdx, r14
    mov ecx, r15d
    call wi.print_disas
    jmp .ok

.disas_cpu:
    lea rdi, [st.g_target]
    mov rsi, rsp
    call disp.describe
    test rax, rax
    js .notgt

    // Optional addr/sym arg
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .use_pc
    mov r12, rcx
    mov rdi, rax
    mov rsi, rdx
    call cmn.resolve_addr
    test rdx, rdx
    jz .bad_sym
    mov qword [rsp + 80], rax
    // Optional count arg
    mov rdi, r12
    mov rsi, r13
    call clip.next_tok
    test rdx, rdx
    jz .have_addr
    mov rdi, rax
    mov rsi, rdx
    call clip.parse_u64
    test rdx, rdx
    jz .have_addr
    test rax, rax
    jz .have_addr
    mov qword [rsp + 88], rax
    jmp .have_addr

.use_pc:
    lea rdi, [st.g_target]
    lea rsi, [rsp + 80]
    call disp.read_pc
    test rax, rax
    js .notgt
    cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_RSP
    jne .have_addr
    lea rdi, [st.g_rsp_ad]
    mov rsi, qword [rsp + 80]
    call arsp.rsp_effective_pc
    mov qword [rsp + 80], rax

.have_addr:
    mov r14, qword [rsp + 80]       // cur_addr
    mov r15, qword [rsp + 88]       // remaining count

.d_lp:
    test r15, r15
    jz .ok
    mov rdi, r14
    call cmn.print_sym_if_exact
    lea rdi, [st.g_target]
    mov rsi, r14
    lea rdx, [rsp + 64]
    mov ecx, 16
    call disp.read_mem
    test rax, rax
    jg .d_read_ok
    mov rdi, r14
    lea rsi, [rsp + 64]
    mov edx, 16
    call cmn.read_pe_va
    test rax, rax
    jle .ok
.d_read_ok:
    mov qword [rsp + 104], rax
    mov ebx, dword [rsp + ct.TargetDesc.arch]
    cmp ebx, ct.TARCH_X86_64
    jne .d_arch_ok
    mov rdi, r14
    call pe.module_kind_va
    cmp eax, pe.MOD_PE32
    je .d_set32
    call cmn.target_x86_bits
    cmp eax, 32
    jne .d_arch_ok
.d_set32:
    mov ebx, ct.TARCH_X86_32
.d_arch_ok:
    mov qword [rsp + 304], 64
    cmp ebx, ct.TARCH_X86_32
    jne .d_bits_ok
    mov qword [rsp + 304], 32
.d_bits_ok:
    mov rdx, qword [rsp + 104]
    mov edi, ebx
    lea rsi, [rsp + 64]
    mov rcx, r14
    lea r8, [st.g_dec_buf]
    mov r9d, 255
    call dec.decode_insn_isa
    mov rbx, rdx                    // insn_len
    mov qword [rsp + 96], rcx       // branch_target
    push rax                        // formatted_len

    // Print "  0x<addr>: <mnemonic>"
    lea rdi, [cmn.s_sp2]
    call io.write_cstr
    mov rdi, r14
    call io.write_hex64
    lea rdi, [cmn.s_colon_sp]
    call io.write_cstr
    pop rsi
    lea rdi, [st.g_dec_buf]
    call io.write_str

    // Branch target annotation if present
    mov rax, qword [rsp + 96]
    test rax, rax
    jz .no_bt
    lea rdi, [cmn.s_branch_arrow]
    call io.write_cstr
    mov rdi, qword [rsp + 96]
    call io.write_hex64
.no_bt:
    // ABI annotation for ret N / indirect vtable calls
    cmp dword [st.g_abi_mode], kapi.ABI_SYSV
    je .no_hint
    lea rdi, [rsp + 64]
    mov rsi, qword [rsp + 104]
    mov rdx, r14
    lea rcx, [rsp + 112]
    mov r8, qword [rsp + 304]
    call dec.decode_structured_bits
    test eax, eax
    jnz .no_hint
    lea rdi, [rsp + 112]
    mov rsi, r14
    call cmn.print_abi_hint
.no_hint:
    // Provenance annotation if loaded
    cmp dword [st.g_dfg_loaded], 0
    je .no_pr
    mov rdi, r14
    call cmn.print_dfg_loc_inline
.no_pr:
    call io.write_nl

    test rbx, rbx
    jnz .adv
    mov ebx, 1
    cmp dword [rsp + ct.TargetDesc.arch], ct.TARCH_AARCH64
    jne .adv
    mov ebx, 4
.adv:
    add r14, rbx
    dec r15
    jmp .d_lp

.bad_sym:
    lea rdi, [cmn.s_err_sym]
    call io.write_cstr
    jmp .ok
.notgt:
    lea rdi, [cmn.s_err_notgt]
    call io.write_cstr
.ok:
        xor eax, eax
    end
    ret

cmd_where:
    frame save rbx, r12, locals(buf: u8[112]), align 16
        // [rsp+0..63]=TargetDesc, [rsp+64..79]=bytes, [rsp+80]=pc
    // GPU wave selected?
    lea rdi, [st.g_gpu_ent]
    call gent.get_selected_wave
    test rax, rax
    jz .where_cpu
    mov rbx, rax
    mov eax, dword [st.g_dfg_loaded]
    mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
    lea rdi, [st.g_wave_ctx]
    mov rsi, rbx
    call wi.print_where
    jmp .ok

.where_cpu:
    lea rdi, [st.g_target]
    mov rsi, rsp
    call disp.describe
    test rax, rax
    js .notgt
    lea rdi, [st.g_target]
    lea rsi, [rsp + 80]
    call disp.read_pc
    test rax, rax
    js .notgt
    mov r12, qword [rsp + 80]

    mov rdi, r12
    call io.write_hex64
    // Symbol lookup (.defogger or --map)
    cmp dword [st.g_dfg_loaded], 0
    je .w_sym
    mov rdx, r12
    sub rdx, qword [st.g_load_bias]
    lea rdi, [st.g_dfg_view]
    xor esi, esi
    call sidecar.find_sym_by_addr
    test rax, rax
    jz .w_sym
    mov rcx, r12
    sub rcx, qword [st.g_load_bias]
    sub rcx, qword [rax + sidecar.SYM_ADDR]
    push rcx
    mov esi, dword [rax + sidecar.SYM_QUAL_STR]
    lea rdi, [st.g_dfg_view]
    call sidecar.get_string
    pop rdx
    test rax, rax
    jz .w_sym
    push rdx
    push rax
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    pop rdi
    call io.write_cstr
    pop rdx
    test rdx, rdx
    jz .w_loc
    push rdx
    lea rdi, [cmn.s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64
    jmp .w_loc

.w_sym:
    lea rdi, [st.g_symtab]
    mov rsi, r12
    call sym.find_by_addr
    test rax, rax
    jz .w_loc
    push rdx
    push rax
    lea rdi, [cmn.s_sp]
    call io.write_cstr
    pop rax
    mov rdi, qword [rax + kapi.SymEntry.name_ptr]
    mov esi, dword [rax + kapi.SymEntry.name_len]
    call io.write_str
    pop rdx
    test rdx, rdx
    jz .w_loc
    push rdx
    lea rdi, [cmn.s_plus]
    call io.write_cstr
    pop rdi
    call io.write_hex64

.w_loc:
    cmp dword [st.g_dfg_loaded], 0
    je .w_list_prov
    mov rdi, r12
    call cmn.print_dfg_loc_inline
    jmp .w_nl
.w_list_prov:
    lea rdi, [st.g_provtab]
    mov rsi, r12
    call prov.lookup_addr
    test rdx, rdx
    jz .w_nl
    lea rdi, [st.g_provtab]
    mov rsi, rax
    call prov.get_entry
    test rax, rax
    jz .w_nl
    push rax
    lea rdi, [cmn.s_semi_sp]
    call io.write_cstr
    pop rax
    push rax
    mov rdi, qword [rax + kapi.ProvEntry.file_ptr]
    mov esi, dword [rax + kapi.ProvEntry.file_len]
    call io.write_str
    lea rdi, [cmn.s_colon]
    call io.write_cstr
    pop rax
    mov edi, dword [rax + kapi.ProvEntry.line_num]
    call io.write_dec64
.w_nl:
    call io.write_nl

    // Read & decode current instruction
    lea rdi, [st.g_target]
    mov rsi, r12
    lea rdx, [rsp + 64]
    mov ecx, 16
    call disp.read_mem
    test rax, rax
    jle .ok
    mov rbx, rax
    lea rdi, [cmn.s_bytes_pfx]
    call io.write_cstr
    lea rdi, [rsp + 64]
    mov rsi, rbx
    lea rdx, [st.g_dec_buf]
    mov ecx, 255
    call dec.format_raw_bytes
    lea rdi, [st.g_dec_buf]
    mov rsi, rax
    call io.write_str
    call io.write_nl

    mov qword [rsp + 96], rbx
    mov ebx, dword [rsp + ct.TargetDesc.arch]
    cmp ebx, ct.TARCH_X86_64
    jne .w_arch_ok
    mov rdi, r12
    call pe.module_kind_va
    cmp eax, pe.MOD_PE32
    je .w_set32
    call cmn.target_x86_bits
    cmp eax, 32
    jne .w_arch_ok
.w_set32:
    mov ebx, ct.TARCH_X86_32
.w_arch_ok:
    mov edi, ebx
    lea rsi, [rsp + 64]
    mov rdx, qword [rsp + 96]
    mov rcx, r12
    lea r8, [st.g_dec_buf]
    mov r9d, 255
    call dec.decode_insn_isa
    test rax, rax
    jz .ok
    push rax
    lea rdi, [cmn.s_arrow_pc]
    call io.write_cstr
    mov rdi, r12
    call io.write_hex64
    lea rdi, [cmn.s_colon_sp]
    call io.write_cstr
    pop rsi
    lea rdi, [st.g_dec_buf]
    call io.write_str
    call io.write_nl
    jmp .ok
.notgt:
    lea rdi, [cmn.s_err_notgt]
    call io.write_cstr
.ok:
        xor eax, eax
    end
    ret

end
