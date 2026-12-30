// tools/defogger/contract/report.asm — Runtime Contract Diagnostic & Provenance Reporter
// Prints precise violation/inconclusive/ok diagnostics with source provenance and expansion chain.
// Dependencies: contract/types.asm, provenance/sidecar.asm, platform/linux/io.asm
// Regions: text, rodata

import "defogger/contract/types.asm" as ct
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/platform/linux/io.asm" as io

if_arch x86
    bits 64
end

if_arch x86_64
    contract print_provenance
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 176
        stack_net 0
    end
    contract print_finding
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end
    contract print_report
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 264
        stack_net 0
    end
end

region rodata, align=8
if_arch x86_64
    s_status_ok:    byte "[OBSERVED_OK] ", 0
    s_status_viol:  byte "[VIOLATION] ", 0
    s_status_inc:   byte "[INCONCLUSIVE] ", 0
    s_act:          byte "act#", 0
    s_sp:           byte " ", 0
    s_colon:        byte ":", 0
    s_lp:           byte " (", 0
    s_rp:           byte ")", 0
    s_at:           byte " at ", 0
    s_via:          byte " via ", 0
    s_unknown_sym:  byte "<unknown>", 0

    // Violation descriptions
    s_v_gp:         byte "gp-clobber reg=", 0
    s_v_vec:        byte "vec-clobber reg=", 0
    s_v_flags:      byte "flags-clobber", 0
    s_v_snet:       byte "stack_net-mismatch", 0
    s_v_smax:       byte "stack_max-exceeded", 0
    s_v_tier:       byte "cpu-tier-violation", 0
    s_v_noret:      byte "noreturn-returned", 0
    s_v_undef:      byte "output-undefined reg=", 0
    s_v_fpcr:       byte "fpcr-clobber", 0
    s_v_fpsr:       byte "fpsr-clobber", 0

    // Inconclusive reasons
    s_i_unwind:     byte "reason=unwind/longjmp", 0
    s_i_rec:        byte "reason=recursion-depth-limit", 0
    s_i_sig:        byte "reason=target-signal/crash", 0
    s_i_undef:      byte "reason=no-dataflow", 0
    s_i_other:      byte "reason=unknown", 0

    // Field labels
    s_exp:          byte " expected=", 0
    s_actv:         byte " actual=", 0
    s_ent:          byte " entry=", 0
    s_ext:          byte " exit=", 0
    s_peak_exact:   byte " stack_peak=", 0
    s_peak_lb:      byte " stack_peak_lower_bound>=", 0
    s_ev_exact:     byte " [exact-trace]", 0
    s_ev_live:      byte " [entry-exit]", 0
    s_ev_lb:        byte " [poison-lower-bound]", 0
    s_ev_out_inc:   byte " [outputs-defined=inconclusive]", 0

    // Vector prefixes
    s_xmm:          byte "xmm", 0
    s_ymm:          byte "ymm", 0
    s_zmm:          byte "zmm", 0
    s_a64_v:        byte "v", 0
    s_a64_z:        byte "z", 0
    s_a64_p:        byte "p", 0
    s_a64_x:        byte "x", 0
    s_a64_sp:       byte "sp", 0

    // Summary labels
    s_sum_hdr:      byte "contract summary: activations=", 0
    s_sum_ok:       byte " ok=", 0
    s_sum_viol:     byte " violations=", 0
    s_sum_inc:      byte " inconclusive=", 0
    s_sum_tail:     byte " tail_calls=", 0
    s_sum_rec:      byte " max_recursion=", 0
    s_sum_uw:       byte " unwinds=", 0

    // GP register names
    s_r0:  byte "rax", 0
    s_r1:  byte "rcx", 0
    s_r2:  byte "rdx", 0
    s_r3:  byte "rbx", 0
    s_r4:  byte "rsp", 0
    s_r5:  byte "rbp", 0
    s_r6:  byte "rsi", 0
    s_r7:  byte "rdi", 0
    s_r8:  byte "r8", 0
    s_r9:  byte "r9", 0
    s_r10: byte "r10", 0
    s_r11: byte "r11", 0
    s_r12: byte "r12", 0
    s_r13: byte "r13", 0
    s_r14: byte "r14", 0
    s_r15: byte "r15", 0

    align 8
    tbl_gp_names:
        qword s_r0, s_r1, s_r2, s_r3, s_r4, s_r5, s_r6, s_r7
        qword s_r8, s_r9, s_r10, s_r11, s_r12, s_r13, s_r14, s_r15
end
end

region text, align=16
if_arch x86_64

// print_provenance(rdi=DefoggerView*, rsi=va, rdx=load_bias)
// Prints " at <file>:<line>" and walks EXPANSIONS chain (" via <file>:<line>").
print_provenance:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // DefoggerView*
    mov r12, rsi                // va
    sub r12, rdx                // static_addr = va - load_bias

    test rbx, rbx
    jz .pp_done

    mov rdi, rbx
    xor esi, esi                // section_id = 0 (raw/flat)
    mov rdx, r12                // static_addr
    call sidecar.addr_to_range
    test rax, rax
    jz .pp_done
    mov r13, rax                // Range*

    mov r14d, dword [r13 + sidecar.RNG_FILE_ID]
    cmp r14d, sidecar.DFG_NONE
    je .pp_done
    cmp r14, qword [rbx + sidecar.DefoggerView.files_cnt]
    jae .pp_done

    lea rdi, [s_at]
    call io.write_cstr

    // File path
    imul rax, r14, sidecar.DFG_FILE_SZ
    add rax, qword [rbx + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax + 0]    // path_str
    mov rdi, rbx
    call sidecar.get_string
    test rax, rax
    jz .pp_line
    mov rdi, rax
    call io.write_cstr
.pp_line:
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r13 + sidecar.RNG_LINE]
    call io.write_dec64

    // Walk expansion chain (bounded to 16 hops)
    mov r14d, dword [r13 + sidecar.RNG_EXP_ID]
    xor r15d, r15d              // depth = 0
.pp_exp_lp:
    test r14d, r14d
    jz .pp_done
    cmp r15d, 16
    jae .pp_done
    mov rdi, rbx
    mov esi, r14d
    call sidecar.expansion_get
    test rax, rax
    jz .pp_done
    mov r13, rax                // Expansion*

    mov eax, dword [r13 + sidecar.EXP_FILE_ID]
    cmp eax, sidecar.DFG_NONE
    je .pp_exp_nx
    cmp rax, qword [rbx + sidecar.DefoggerView.files_cnt]
    jae .pp_exp_nx

    push rax
    lea rdi, [s_via]
    call io.write_cstr
    pop rax
    imul rax, rax, sidecar.DFG_FILE_SZ
    add rax, qword [rbx + sidecar.DefoggerView.files_ptr]
    mov esi, dword [rax + 0]
    mov rdi, rbx
    call sidecar.get_string
    test rax, rax
    jz .pp_exp_ln
    mov rdi, rax
    call io.write_cstr
.pp_exp_ln:
    lea rdi, [s_colon]
    call io.write_cstr
    mov edi, dword [r13 + sidecar.EXP_LINE]
    call io.write_dec64

.pp_exp_nx:
    mov r14d, dword [r13 + sidecar.EXP_PARENT]
    inc r15d
    jmp .pp_exp_lp

.pp_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// print_finding(rdi=DefoggerView*, rsi=ContractFinding*, rdx=load_bias)
print_finding:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                // DefoggerView*
    mov r12, rsi                // ContractFinding*
    mov r13, rdx                // load_bias

    // Status prefix
    mov eax, dword [r12 + ct.ContractFinding.status]
    cmp eax, ct.STATUS_OBSERVED_OK
    je .pf_st_ok
    cmp eax, ct.STATUS_VIOLATION
    je .pf_st_viol
    lea rdi, [s_status_inc]
    jmp .pf_st_pr
.pf_st_ok:
    lea rdi, [s_status_ok]
    jmp .pf_st_pr
.pf_st_viol:
    lea rdi, [s_status_viol]
.pf_st_pr:
    call io.write_cstr

    // act#<id> <sym_name>
    lea rdi, [s_act]
    call io.write_cstr
    mov edi, dword [r12 + ct.ContractFinding.act_id]
    call io.write_dec64
    lea rdi, [s_sp]
    call io.write_cstr

    // Resolve contract symbol name
    mov rax, qword [r12 + ct.ContractFinding.contract_ptr]
    test rax, rax
    jz .pf_unk_sym
    test rbx, rbx
    jz .pf_unk_sym
    mov esi, dword [rax + sidecar.CT_NAME_STR]
    mov rdi, rbx
    call sidecar.get_string
    test rax, rax
    jz .pf_unk_sym
    mov rdi, rax
    call io.write_cstr
    jmp .pf_body
.pf_unk_sym:
    lea rdi, [s_unknown_sym]
    call io.write_cstr

.pf_body:
    mov eax, dword [r12 + ct.ContractFinding.status]
    test eax, eax               // ct.STATUS_OBSERVED_OK == 0
    jz .pf_body_ok
    cmp eax, ct.STATUS_INCONCLUSIVE
    je .pf_body_inc

    // VIOLATION details
    lea rdi, [s_sp]
    call io.write_cstr
    mov eax, dword [r12 + ct.ContractFinding.viol_kind]
    cmp eax, ct.VIOL_GP_CLOBBER
    je .pf_v_gp
    cmp eax, ct.VIOL_VEC_CLOBBER
    je .pf_v_vec
    cmp eax, ct.VIOL_FLAGS_CLOBBER
    je .pf_v_flags
    cmp eax, ct.VIOL_STACK_NET
    je .pf_v_snet
    cmp eax, ct.VIOL_STACK_MAX
    je .pf_v_smax
    cmp eax, ct.VIOL_CPU_TIER
    je .pf_v_tier
    cmp eax, ct.VIOL_NORETURN_RETURNED
    je .pf_v_noret
    cmp eax, ct.VIOL_OUTPUT_UNDEF
    je .pf_v_undef
    cmp eax, ct.VIOL_FPCR_CLOBBER
    je .pf_v_fpcr
    cmp eax, ct.VIOL_FPSR_CLOBBER
    je .pf_v_fpsr
    jmp .pf_evid

.pf_v_gp:
    lea rdi, [s_v_gp]
    call io.write_cstr
    test rbx, rbx
    jz .pf_v_gp_x64
    cmp byte [rbx + sidecar.DefoggerView.arch], ct.ARCH_AARCH64
    jne .pf_v_gp_x64
    mov eax, dword [r12 + ct.ContractFinding.reg_id]
    cmp eax, 31
    je .pf_v_gp_a64_sp
    lea rdi, [s_a64_x]
    call io.write_cstr
    mov edi, dword [r12 + ct.ContractFinding.reg_id]
    call io.write_dec64
    jmp .pf_v_gp_vals
.pf_v_gp_a64_sp:
    lea rdi, [s_a64_sp]
    call io.write_cstr
    jmp .pf_v_gp_vals
.pf_v_gp_x64:
    mov eax, dword [r12 + ct.ContractFinding.reg_id]
    and eax, 15
    lea rcx, [tbl_gp_names]
    mov rdi, qword [rcx + rax * 8]
    call io.write_cstr
.pf_v_gp_vals:
    lea rdi, [s_ent]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_hex64
    lea rdi, [s_ext]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_hex64
    jmp .pf_evid

.pf_v_vec:
    lea rdi, [s_v_vec]
    call io.write_cstr
    mov eax, dword [r12 + ct.ContractFinding.vec_width]
    cmp eax, ct.VEC_W_YMM
    je .pf_v_ymm
    cmp eax, ct.VEC_W_ZMM
    je .pf_v_zmm
    cmp eax, ct.VEC_W_A64_D
    je .pf_v_a64v
    cmp eax, ct.VEC_W_A64_V
    je .pf_v_a64v
    cmp eax, ct.VEC_W_SVE_Z
    je .pf_v_svez
    cmp eax, ct.VEC_W_SVE_P
    je .pf_v_svep
    lea rdi, [s_xmm]
    jmp .pf_v_vp
.pf_v_ymm:
    lea rdi, [s_ymm]
    jmp .pf_v_vp
.pf_v_zmm:
    lea rdi, [s_zmm]
    jmp .pf_v_vp
.pf_v_a64v:
    lea rdi, [s_a64_v]
    jmp .pf_v_vp
.pf_v_svez:
    lea rdi, [s_a64_z]
    jmp .pf_v_vp
.pf_v_svep:
    lea rdi, [s_a64_p]
.pf_v_vp:
    call io.write_cstr
    mov edi, dword [r12 + ct.ContractFinding.reg_id]
    call io.write_dec64
    lea rdi, [s_ent]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_hex64
    lea rdi, [s_ext]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_hex64
    jmp .pf_evid

.pf_v_flags:
    lea rdi, [s_v_flags]
    call io.write_cstr
    lea rdi, [s_ent]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_hex64
    lea rdi, [s_ext]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_hex64
    jmp .pf_evid

.pf_v_snet:
    lea rdi, [s_v_snet]
    call io.write_cstr
    lea rdi, [s_exp]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_i64
    lea rdi, [s_actv]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_i64
    jmp .pf_evid

.pf_v_smax:
    lea rdi, [s_v_smax]
    call io.write_cstr
    lea rdi, [s_exp]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_dec64
    lea rdi, [s_actv]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_dec64
    jmp .pf_evid

.pf_v_tier:
    lea rdi, [s_v_tier]
    call io.write_cstr
    lea rdi, [s_exp]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_hex64
    lea rdi, [s_actv]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_hex64
    jmp .pf_evid

.pf_v_noret:
    lea rdi, [s_v_noret]
    call io.write_cstr
    jmp .pf_evid

.pf_v_undef:
    lea rdi, [s_v_undef]
    call io.write_cstr
    mov eax, dword [r12 + ct.ContractFinding.vec_width]
    test eax, eax
    jnz .pf_v_undef_vec
    test rbx, rbx
    jz .pf_v_undef_x64
    cmp byte [rbx + sidecar.DefoggerView.arch], ct.ARCH_AARCH64
    jne .pf_v_undef_x64
    lea rdi, [s_a64_x]
    call io.write_cstr
    mov edi, dword [r12 + ct.ContractFinding.reg_id]
    call io.write_dec64
    jmp .pf_evid
.pf_v_undef_x64:
    mov eax, dword [r12 + ct.ContractFinding.reg_id]
    and eax, 15
    lea rcx, [tbl_gp_names]
    mov rdi, qword [rcx + rax * 8]
    call io.write_cstr
    jmp .pf_evid
.pf_v_undef_vec:
    cmp eax, ct.VEC_W_A64_V
    je .pf_v_undef_a64v
    cmp eax, ct.VEC_W_YMM
    je .pf_v_undef_ymm
    cmp eax, ct.VEC_W_ZMM
    je .pf_v_undef_zmm
    lea rdi, [s_xmm]
    jmp .pf_v_undef_vp
.pf_v_undef_a64v:
    lea rdi, [s_a64_v]
    jmp .pf_v_undef_vp
.pf_v_undef_ymm:
    lea rdi, [s_ymm]
    jmp .pf_v_undef_vp
.pf_v_undef_zmm:
    lea rdi, [s_zmm]
.pf_v_undef_vp:
    call io.write_cstr
    mov edi, dword [r12 + ct.ContractFinding.reg_id]
    call io.write_dec64
    jmp .pf_evid

.pf_v_fpcr:
    lea rdi, [s_v_fpcr]
    call io.write_cstr
    lea rdi, [s_ent]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_hex64
    lea rdi, [s_ext]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_hex64
    jmp .pf_evid

.pf_v_fpsr:
    lea rdi, [s_v_fpsr]
    call io.write_cstr
    lea rdi, [s_ent]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.expected]
    call io.write_hex64
    lea rdi, [s_ext]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_hex64
    jmp .pf_evid

.pf_body_ok:
    mov eax, dword [r12 + ct.ContractFinding.evid_flags]
    test eax, ct.EVID_EXACT_TRACE
    jnz .pf_ok_exact
    test eax, ct.EVID_POISON_LB
    jz .pf_evid
    lea rdi, [s_peak_lb]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_dec64
    jmp .pf_evid
.pf_ok_exact:
    lea rdi, [s_peak_exact]
    call io.write_cstr
    mov rdi, qword [r12 + ct.ContractFinding.actual]
    call io.write_dec64
    jmp .pf_evid

.pf_body_inc:
    lea rdi, [s_sp]
    call io.write_cstr
    mov eax, dword [r12 + ct.ContractFinding.inc_reason]
    cmp eax, ct.INC_UNWIND_LONGJMP
    je .pf_i_uw
    cmp eax, ct.INC_RECURSION_OVERFLOW
    je .pf_i_rec
    cmp eax, ct.INC_TARGET_SIGNAL
    je .pf_i_sig
    cmp eax, ct.INC_UNDEF_NO_DATAFLOW
    je .pf_i_und
    lea rdi, [s_i_other]
    jmp .pf_i_pr
.pf_i_uw:
    lea rdi, [s_i_unwind]
    jmp .pf_i_pr
.pf_i_rec:
    lea rdi, [s_i_rec]
    jmp .pf_i_pr
.pf_i_sig:
    lea rdi, [s_i_sig]
    jmp .pf_i_pr
.pf_i_und:
    lea rdi, [s_i_undef]
.pf_i_pr:
    call io.write_cstr

.pf_evid:
    mov r14d, dword [r12 + ct.ContractFinding.evid_flags]
    test r14d, ct.EVID_EXACT_TRACE
    jz .pf_ev_chk_live
    lea rdi, [s_ev_exact]
    call io.write_cstr
    jmp .pf_prov
.pf_ev_chk_live:
    test r14d, ct.EVID_ENTRY_EXIT
    jz .pf_prov
    lea rdi, [s_ev_live]
    call io.write_cstr
    test r14d, ct.EVID_POISON_LB
    jz .pf_ev_out
    lea rdi, [s_ev_lb]
    call io.write_cstr
.pf_ev_out:
    // If live entry/exit AND contract declares outputs without dataflow, be honest!
    mov rax, qword [r12 + ct.ContractFinding.contract_ptr]
    test rax, rax
    jz .pf_prov
    mov rcx, qword [rax + sidecar.CT_OUT_GP]
    or rcx, qword [rax + sidecar.CT_OUT_VEC]
    test rcx, rcx
    jz .pf_prov
    test r14d, ct.EVID_DATAFLOW_OUT
    jnz .pf_prov
    lea rdi, [s_ev_out_inc]
    call io.write_cstr

.pf_prov:
    // Print source provenance + expansion chain for pc (or entry_va if pc == 0)
    mov rsi, qword [r12 + ct.ContractFinding.pc]
    test rsi, rsi
    jnz .pf_do_prov
    mov rsi, qword [r12 + ct.ContractFinding.entry_va]
.pf_do_prov:
    test rsi, rsi
    jz .pf_nl
    mov rdi, rbx
    mov rdx, r13
    call print_provenance
.pf_nl:
    call io.write_nl

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// print_report(rdi=ContractEngine*)
print_report:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                // eng
    mov r12, qword [rbx + ct.ContractEngine.dfg_view]
    mov r13, qword [rbx + ct.ContractEngine.load_bias]

    xor r14d, r14d
.pr_lp:
    cmp r14d, dword [rbx + ct.ContractEngine.finds_cnt]
    jae .pr_sum
    mov rax, r14
    imul rax, ct.ContractFinding.SIZE
    add rax, qword [rbx + ct.ContractEngine.finds_buf]
    mov rdi, r12
    mov rsi, rax
    mov rdx, r13
    call print_finding
    inc r14d
    jmp .pr_lp

.pr_sum:
    lea rdi, [s_sum_hdr]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.total_activations]
    call io.write_dec64
    lea rdi, [s_sum_ok]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.completed_ok]
    call io.write_dec64
    lea rdi, [s_sum_viol]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.violations]
    call io.write_dec64
    lea rdi, [s_sum_inc]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.inconclusive]
    call io.write_dec64
    lea rdi, [s_sum_tail]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.tail_calls]
    call io.write_dec64
    lea rdi, [s_sum_rec]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.max_recursion]
    call io.write_dec64
    lea rdi, [s_sum_uw]
    call io.write_cstr
    mov rdi, qword [rbx + ct.ContractEngine.stats + ct.ContractStats.unwinds]
    call io.write_dec64
    call io.write_nl

    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
