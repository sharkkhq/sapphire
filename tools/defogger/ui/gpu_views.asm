// tools/defogger/ui/gpu_views.asm — Layer 1: Pure Additive GPU Shader & Calibrated-Timeline View Helpers
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Used by model_offline.asm (defogger-tui & defogger-gui) to render RDNA2 shader disassembly + .defogger SHADER_RANGES
// source provenance when a GPU event (EVT_CMD_PACKET / EVT_GPU_WAVE) is selected on the unified timeline.

if_arch x86_64
else
    assert 0
end

bits 64

import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/decode.asm" as rd
import "defogger/arch/gpu/rdna/format.asm" as rf
import "defogger/ui/model.asm" as mdl
import "defogger/ui/path_elide.asm" as pe

GPU_UI_MAX_INSNS = 256

// Caller-owned GPU shader view descriptor (72 bytes)
struct GpuShaderViewCfg
    dfg_view:   u64            // +0  DefoggerView* (0 if none)
    code_ptr:    u64            // +8  RDNA2 shader machine code bytes
    code_len:    u64            // +16 byte length of shader code
    base_va:     u64            // +24 GPU VA of shader start
    cur_pc:      u64            // +32 selected wave/event PC
    src_buf:     u64            // +40 optional source file text buffer
    src_len:     u64            // +48 source file text length
    insn_offs:   u64            // +56 u32[GPU_UI_MAX_INSNS] byte offsets
    shader_id:   u32            // +64 .defogger SHADERS index or DFG_NONE
    insn_cnt:    u32            // +68 indexed RDNA2 instruction count
end
assert GpuShaderViewCfg.SIZE == 72

contract gpu_ui_index_rdna
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

contract gpu_ui_get_shader_row
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

region text, align=16

// gpu_ui_index_rdna(code_ptr=rdi, code_len=rsi, out_offs=rdx, max_insns=ecx) -> rax = insn_count
gpu_ui_index_rdna:
    frame save rbx, r12, r13, r14, r15, locals(dctx: rt.RdnaDecodeCtx, dinsn: rt.RdnaInsn), align 16
        mov rbx, rdi                // code_ptr
        mov r12, rsi                // code_len
        mov r13, rdx                // out_offs
        mov r14d, ecx               // max_insns
        xor r15d, r15d              // count = 0
        xor ecx, ecx                // byte_off = 0

        test rbx, rbx
        jz .done
        test r13, r13
        jz .done
    .lp:
        cmp r15d, r14d
        jae .done
        lea rax, [rcx + 4]
        cmp rax, r12
        ja .done

        mov dword [r13 + r15 * 4], ecx
        push rcx

        lea rax, [rbx + rcx]
        mov qword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.bytes], rax
        mov rax, r12
        sub rax, rcx
        mov qword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.avail], rax
        mov qword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.address], rcx
        mov dword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
        mov dword [rsp + 8 + frame.dctx + rt.RdnaDecodeCtx.flags], 0

        lea rdi, [rsp + 8 + frame.dctx]
        lea rsi, [rsp + 8 + frame.dinsn]
        call rd.rdna_decode

        pop rcx
        movzx eax, byte [rsp + frame.dinsn + rt.RdnaInsn.length]
        test eax, eax
        jnz .adv
        mov eax, 4
    .adv:
        add rcx, rax
        inc r15d
        jmp .lp

    .done:
        mov eax, r15d
    end
    ret

// gpu_ui_get_shader_row(cfg=rdi, row_idx=rsi, out_row=rdx) -> rax (1=ok, 0=eof)
// Populates UiSourceRow with RDNA2 disassembly + .defogger SHADER_RANGES file:line + source text.
gpu_ui_get_shader_row:
    frame save rbx, r12, r13, r14, locals(dctx: rt.RdnaDecodeCtx, dinsn: rt.RdnaInsn), align 16
        mov rbx, rdi                // GpuShaderViewCfg*
        mov r12, rsi                // row_idx
        mov r14, rdx                // UiSourceRow*

        // Zero UiSourceRow (256 bytes = 32 qwords)
        xor eax, eax
        mov ecx, 32
        mov r8, r14
    .z_lp:
        mov qword [r8], rax
        add r8, 8
        dec ecx
        jnz .z_lp

        cmp r12d, dword [rbx + GpuShaderViewCfg.insn_cnt]
        jae .eof
        mov r8, qword [rbx + GpuShaderViewCfg.insn_offs]
        test r8, r8
        jz .eof

        mov r13d, dword [r8 + r12 * 4] // byte_off

        mov r9, qword [rbx + GpuShaderViewCfg.code_ptr]
        add r9, r13
        mov r10, qword [rbx + GpuShaderViewCfg.code_len]
        sub r10, r13
        mov r11, qword [rbx + GpuShaderViewCfg.base_va]
        add r11, r13

        mov qword [r14 + mdl.UiSourceRow.addr], r11
        cmp r11, qword [rbx + GpuShaderViewCfg.cur_pc]
        jne .dec
        mov dword [r14 + mdl.UiSourceRow.is_cursor], 1

    .dec:
        mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.bytes], r9
        mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.avail], r10
        mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.address], r11
        mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
        mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.flags], 0

        mov r12, r9                 // save raw bytes ptr (r12 no longer needed)
        lea rdi, [rsp + frame.dctx]
        lea rsi, [rsp + frame.dinsn]
        call rd.rdna_decode

        movzx ecx, byte [rsp + frame.dinsn + rt.RdnaInsn.length]
        test ecx, ecx
        jnz .len_ok
        mov ecx, 4
    .len_ok:
        cmp ecx, 16
        jbe .cp_bytes
        mov ecx, 16
    .cp_bytes:
        mov dword [r14 + mdl.UiSourceRow.insn_len], ecx
        xor edx, edx
    .b_lp:
        cmp edx, ecx
        jae .fmt
        mov al, byte [r12 + rdx]
        mov byte [r14 + mdl.UiSourceRow.raw_bytes + rdx], al
        inc edx
        jmp .b_lp

    .fmt:
        lea rdi, [rsp + frame.dinsn]
        xor esi, esi
        lea rdx, [r14 + mdl.UiSourceRow.disasm]
        mov ecx, 75
        call rf.rdna_format
        mov dword [r14 + mdl.UiSourceRow.disasm_len], eax

        // Lookup .defogger SHADER_RANGES provenance for (shader_id, byte_off=r13d)
        mov rdi, qword [rbx + GpuShaderViewCfg.dfg_view]
        test rdi, rdi
        jz .ok
        mov esi, dword [rbx + GpuShaderViewCfg.shader_id]
        cmp esi, sidecar.DFG_NONE
        je .ok
        mov edx, r13d
        call sidecar.gpu_addr_to_origin
        test rax, rax
        jz .ok
        mov r12, rax                // ShaderRange*

        mov ecx, dword [r12 + sidecar.SHRNG_LINE]
        test ecx, ecx
        jz .ok
        mov dword [r14 + mdl.UiSourceRow.has_prov], 1
        mov dword [r14 + mdl.UiSourceRow.file_line], ecx

        // Copy elided file name from .defogger FILES
        mov eax, dword [r12 + sidecar.SHRNG_FILE_ID]
        cmp eax, sidecar.DFG_NONE
        je .src_line
        mov rdi, qword [rbx + GpuShaderViewCfg.dfg_view]
        cmp rax, qword [rdi + sidecar.DefoggerView.files_cnt]
        jae .src_line
        imul rax, rax, sidecar.DFG_FILE_SZ
        add rax, qword [rdi + sidecar.DefoggerView.files_ptr]
        mov esi, dword [rax + sidecar.FILE_PATH_STR]
        call sidecar.get_string
        test rax, rax
        jz .src_line
        // ui_elide_path(rdi=dst, rsi=dst_cap, rdx=src, rcx=src_len=-1, r8=max_cols)
        lea rdi, [r14 + mdl.UiSourceRow.file_name]
        mov esi, 43
        mov rdx, rax
        mov rcx, -1
        mov r8d, 43
        call pe.ui_elide_path
        mov dword [r14 + mdl.UiSourceRow.file_len], eax

    .src_line:
        // Extract 1-based line from src_buf if available
        mov r8, qword [rbx + GpuShaderViewCfg.src_buf]
        test r8, r8
        jz .ok
        mov r9, qword [rbx + GpuShaderViewCfg.src_len]
        mov ecx, dword [r14 + mdl.UiSourceRow.file_line]
        test ecx, ecx
        jz .ok
        xor r10d, r10d              // pos
        mov r11d, 1                 // cur_line = 1
    .sl_scan:
        cmp r11d, ecx
        je .sl_copy
        cmp r10, r9
        jae .ok
        mov al, byte [r8 + r10]
        inc r10
        cmp al, 10
        jne .sl_scan
        inc r11d
        jmp .sl_scan
    .sl_copy:
        xor edx, edx
    .sl_cp:
        cmp edx, 79
        jae .sl_done
        cmp r10, r9
        jae .sl_done
        mov al, byte [r8 + r10]
        cmp al, 10
        je .sl_done
        cmp al, 13
        je .sl_done
        mov byte [r14 + mdl.UiSourceRow.src_text + rdx], al
        inc edx
        inc r10
        jmp .sl_cp
    .sl_done:
        mov dword [r14 + mdl.UiSourceRow.src_len], edx

    .ok:
        mov eax, 1
        jmp .ret
    .eof:
        xor eax, eax
    .ret:
    end
    ret

end
