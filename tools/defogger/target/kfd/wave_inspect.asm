// tools/defogger/target/kfd/wave_inspect.asm — Unified GPU Wave Inspection, Auto Shader Association & Provenance
// Pure Kyogre x86-64 assembly, caller-owned state, contract-verified.
// Provides first-class GPU wave views for `info threads`, `thread`, `regs`, `where`, `list`, `disas`, `x`.

import "std/mem.asm" as mem
import "std/str.asm" as str
import "defogger/platform/linux/io.asm" as io
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/decode.asm" as rd
import "defogger/arch/gpu/rdna/format.asm" as rf
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/capture/gpu/state.asm" as gst
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/cwsr.asm" as cwsr
import "defogger/target/kfd/client.asm" as kfd

if_arch x86
    bits 64
end

// Caller-owned wave inspection context (80 bytes)
struct WaveInspectCtx
    kfd_sess:     u64           // +0  KfdSession*
    gpu_ent:      u64           // +8  GpuEntityTable*
    dfg_view:    u64           // +16 DefoggerView* (0 if none)
    gpucap_sess:  u64           // +24 GpuCapSession* (0 if none)
    offline_mem:  u64           // +32 optional offline memory buffer (0 if live)
    offline_len:  u64           // +40 offline memory length
    offline_va:   u64           // +48 base VA of offline memory buffer
    print_src_fn: u64           // +56 optional fn(rdi=DefoggerFile*, esi=line, edx=single_line) -> rax
    scratch_ptr:  u64           // +64 caller-owned 4096-byte page scratch buffer
    has_dfg:     u32           // +72 1 if dfg_view valid
    _pad0:        u32           // +76
end
assert WaveInspectCtx.SIZE == 80

if_arch x86_64
    contract wave_print_src_cb
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1024
        stack_net 0
    end

    contract wave_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 224
        stack_net 0
    end

    contract wave_auto_associate_shader
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 832
        stack_net 0
    end

    contract wave_load_offline_cwsr
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 960
        stack_net 0
    end

    contract wave_print_threads
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 960
        stack_net 0
    end

    contract wave_print_regs
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1920
        stack_net 0
    end

    contract wave_print_where
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end

    contract wave_print_list
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1152
        stack_net 0
    end

    contract wave_print_disas
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
end

region rodata, align=8
wi_star:       byte "* W", 0
wi_sp2:        byte "  W", 0
wi_gpu:        byte " gpu=", 0
wi_q:          byte " q=", 0
wi_se:         byte " se=", 0
wi_simd:       byte " simd=", 0
wi_slot:       byte " slot=", 0
wi_w:          byte " w", 0
wi_exec:       byte " exec=", 0
wi_pc:         byte " pc=", 0
wi_plus:       byte "+", 0
wi_lparen:     byte " (", 0
wi_rparen:     byte ")", 0
wi_colon:      byte ":", 0
wi_colon_sp:   byte ": ", 0
wi_sp:         byte " ", 0
wi_eq:         byte "=", 0
wi_arrow:      byte "=> ", 0
wi_indent:     byte "   ", 0

wi_hdr_wave:   byte "wave W", 0
wi_hdr_lanes:  byte " lanes=", 0
wi_hdr_sh:     byte " shader=", 0
wi_r_pc:       byte "  PC=", 0
wi_r_exec:     byte " EXEC=", 0
wi_r_vcc:      byte " VCC=", 0
wi_r_m0:       byte " M0=", 0
wi_r_status:   byte "  STATUS=", 0
wi_r_mode:     byte " MODE=", 0
wi_r_trapsts:  byte " TRAPSTS=", 0
wi_r_hwid:     byte " HW_ID=", 0
wi_r_fscr:     byte " FLAT_SCRATCH=", 0
wi_r_ttmp:     byte "  TTMP", 0
wi_r_sgpr_hdr: byte "SGPRs:", 10, 0
wi_r_vgpr_hdr: byte "VGPRs (lane table", 0
wi_r_filt_ex:  byte ", EXEC-filtered", 0
wi_r_filt_all: byte ", all lanes", 0
wi_r_fmt_hex:  byte ", hex):", 10, 0
wi_r_fmt_f32:  byte ", f32):", 10, 0
wi_r_fmt_i32:  byte ", i32):", 10, 0
wi_r_s_pfx:    byte "  s", 0
wi_r_v_pfx:    byte "  v", 0
wi_r_lane_pfx: byte " L", 0
wi_r_off:      byte "(off)", 0
wi_r_unavail:  byte "  <unavailable>", 10, 0
wi_r_ir_open:  byte " [ir:v", 0
wi_r_alias:    byte " alias:", 0
wi_r_close:    byte "]", 0
wi_r_no_act:   byte " (no active lanes)", 0

wi_where_at:   byte " at ", 0
wi_gen_tag:    byte " ; [generated]", 0
wi_mrg_tag:    byte " ; [merged]", 0
wi_semi_sp:    byte " ; ", 0
wi_err_mem:    byte "gpu: memory unavailable at ", 0
wi_err_nosrc:  byte "gpu: no shader source associated with wave PC ", 0
end

region text, align=16
if_arch x86_64

    // Internal helper: print .defogger SHADER_REGS provenance tag if present for (dfg_view, shader_id, byte_off, hw_class, hw_reg)
    contract _wi_print_reg_prov
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    _wi_print_reg_prov:
        frame save rbx, r12, align 16
            test rdi, rdi
            jz .done
            cmp esi, sidecar.DFG_NONE
            je .done
            mov rbx, rdi                // DefoggerView*
            call gent.gpu_entity_find_reg_provenance
            test rax, rax
            jz .done
            mov r12, rax                // ShaderReg*

            lea rdi, [rel wi_r_ir_open]
            call io.write_cstr
            movzx edi, word [r12 + sidecar.SHREG_VREG]
            call io.write_dec64

            mov esi, dword [r12 + sidecar.SHREG_ALIAS_STR]
            test esi, esi
            jz .close
            mov rdi, rbx
            call sidecar.get_string
            test rax, rax
            jz .close
            push rax
            lea rdi, [rel wi_r_alias]
            call io.write_cstr
            pop rdi
            call io.write_cstr
        .close:
            lea rdi, [rel wi_r_close]
            call io.write_cstr
        .done:
        end
        ret

    // Internal helper: print " <shader_name>+<off>" if wave has shader_id != DFG_NONE
    contract _wi_print_shader_loc
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    _wi_print_shader_loc:
        frame save rbx, r12, r13, align 16
            mov rbx, rdi                // WaveInspectCtx*
            mov r12, rsi                // GpuWaveEntity*
            cmp dword [rbx + WaveInspectCtx.has_dfg], 0
            je .done
            mov esi, dword [r12 + gent.GpuWaveEntity.shader_id]
            cmp esi, sidecar.DFG_NONE
            je .done
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            test rdi, rdi
            jz .done
            call sidecar.shader_get
            test rax, rax
            jz .done
            mov r13, rax

            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            mov esi, dword [r13 + sidecar.SH_NAME_STR]
            call sidecar.get_string
            test rax, rax
            jz .done
            push rax
            lea rdi, [rel wi_sp]
            call io.write_cstr
            pop rdi
            call io.write_cstr
            lea rdi, [rel wi_plus]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.shader_off]
            call io.write_dec64

            // Also lookup file:line via gpu_addr_to_origin
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            mov esi, dword [r12 + gent.GpuWaveEntity.shader_id]
            mov edx, dword [r12 + gent.GpuWaveEntity.shader_off]
            call sidecar.gpu_addr_to_origin
            test rax, rax
            jz .done
            mov r13, rax
            mov eax, dword [r13 + sidecar.SHRNG_FILE_ID]
            cmp eax, sidecar.DFG_NONE
            je .done
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            cmp rax, qword [rdi + sidecar.DefoggerView.files_cnt]
            jae .done
            imul rax, rax, sidecar.DFG_FILE_SZ
            add rax, qword [rdi + sidecar.DefoggerView.files_ptr]
            mov esi, dword [rax + sidecar.FILE_PATH_STR]
            call sidecar.get_string
            test rax, rax
            jz .done
            push rax
            lea rdi, [rel wi_lparen]
            call io.write_cstr
            pop rdi
            call io.write_cstr
            lea rdi, [rel wi_colon]
            call io.write_cstr
            mov edi, dword [r13 + sidecar.SHRNG_LINE]
            call io.write_dec64
            lea rdi, [rel wi_rparen]
            call io.write_cstr
        .done:
        end
        ret

    // wave_read_mem(ctx=rdi, va=rsi, out_buf=rdx, len=rcx) -> rax = bytes_read or -1 (unavail)
    // Reads GPU-visible memory via: (1) offline buffer if set, (2) gpucap BO CPU mapping/snapshot,
    // (3) KFD inferior CPU mapping. Returns -1 when unavailable (never fabricates bytes).
    wave_read_mem:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi                // ctx
            mov r12, rsi                // va
            mov r13, rdx                // out_buf
            mov r14, rcx                // len
            test r14, r14
            jz .zero

            // 1. Offline memory window
            mov rax, qword [rbx + WaveInspectCtx.offline_mem]
            test rax, rax
            jz .chk_gpucap
            mov r8, qword [rbx + WaveInspectCtx.offline_va]
            mov r9, qword [rbx + WaveInspectCtx.offline_len]
            cmp r12, r8
            jb .chk_gpucap
            mov r10, r12
            sub r10, r8                 // offset in offline_mem
            cmp r10, r9
            jae .chk_gpucap
            mov r11, r9
            sub r11, r10                // avail
            cmp r11, r14
            jbe .off_cp
            mov r11, r14
        .off_cp:
            mov rdi, r13
            lea rsi, [rax + r10]
            mov rdx, r11
            push r11
            call mem.copy
            pop rax
            jmp .done

        .chk_gpucap:
            // 2. gpucap tracked GPU VA -> BO -> CPU VA or BO snapshot
            mov r15, qword [rbx + WaveInspectCtx.gpucap_sess]
            test r15, r15
            jz .chk_kfd
            mov rdi, r15
            mov rsi, r12
            call gst.gpu_va_lookup
            test rax, rax
            jz .chk_kfd
            // rax = GpuVaEntry*
            mov r8, r12
            sub r8, qword [rax + gst.GpuVaEntry.gpu_va]
            add r8, qword [rax + gst.GpuVaEntry.bo_offset] // bo_off
            mov esi, dword [rax + gst.GpuVaEntry.bo_handle]
            mov rdi, r15
            push r8
            call gst.gpu_bo_find
            pop r8
            test rax, rax
            jz .unavail
            // Check BO visibility / availability
            mov ecx, dword [rax + gst.GpuBoEntry.flags]
            test ecx, gst.GPU_BO_F_UNAVAILABLE
            jnz .unavail
            // If offline snapshot present in bo_pool, read from it
            test ecx, gst.GPU_BO_F_HAS_SNAP
            jz .chk_bo_cpu
            mov edx, dword [rax + gst.GpuBoEntry.snap_len]
            cmp r8, rdx
            jae .chk_bo_cpu
            sub rdx, r8
            cmp rdx, r14
            jbe .snap_cp
            mov rdx, r14
        .snap_cp:
            mov esi, dword [rax + gst.GpuBoEntry.snap_off]
            add rsi, qword [r15 + gst.GpuCapSession.bo_pool_ptr]
            add rsi, r8
            mov rdi, r13
            push rdx
            call mem.copy
            pop rax
            jmp .done

        .chk_bo_cpu:
            test ecx, gst.GPU_BO_F_CPU_MAPPED
            jz .unavail
            test ecx, gst.GPU_BO_F_CPU_VISIBLE
            jz .unavail
            mov r9, qword [rax + gst.GpuBoEntry.cpu_va]
            test r9, r9
            jz .unavail
            add r9, r8                  // tracee CPU VA
            mov rdi, qword [rbx + WaveInspectCtx.kfd_sess]
            test rdi, rdi
            jz .unavail
            cmp dword [rdi + kfd.KfdSession.attached], 0
            je .unavail
            mov edi, dword [rdi + kfd.KfdSession.pid]
            mov rsi, r9
            mov rdx, r13
            mov rcx, r14
            call kfd.kfd_read_tracee_mem
            test rax, rax
            jz .unavail
            jmp .done

        .chk_kfd:
            // 3. KFD inferior CPU mapping (SVM / unified VA)
            mov rdi, qword [rbx + WaveInspectCtx.kfd_sess]
            test rdi, rdi
            jz .unavail
            cmp dword [rdi + kfd.KfdSession.attached], 0
            je .unavail
            mov edi, dword [rdi + kfd.KfdSession.pid]
            mov rsi, r12
            mov rdx, r13
            mov rcx, r14
            call kfd.kfd_read_tracee_mem
            test rax, rax
            jz .unavail
            jmp .done

        .zero:
            xor eax, eax
            jmp .done
        .unavail:
            mov rax, -1
        .done:
        end
        ret

    // wave_auto_associate_shader(ctx=rdi, wave=rsi) -> rax = GpuShaderMapEntry* or 0
    // Automatically maps wave.pc -> .defogger SHADERS entry by content SHA-256 hash without manual registration.
    wave_auto_associate_shader:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi                // WaveInspectCtx*
            mov r12, rsi                // GpuWaveEntity*
            mov r13, qword [rbx + WaveInspectCtx.gpu_ent]
            test r13, r13
            jz .none

            mov r14, qword [r12 + gent.GpuWaveEntity.pc]
            test r14, r14
            jz .none

            // Fast path: already in shader_maps[]
            mov rdi, r13
            mov rsi, r14
            call gent.gpu_entity_lookup_shader_by_pc
            test rax, rax
            jnz .apply

            // Need precomputed .defogger shader hashes + scratch buffer
            cmp dword [r13 + gent.GpuEntityTable.dfg_hash_count], 0
            je .none
            mov r15, qword [rbx + WaveInspectCtx.scratch_ptr]
            test r15, r15
            jz .none

            // Read containing 4 KiB page around wave.pc (aligned down to 4096)
            mov rsi, r14
            and rsi, -4096
            push rsi                    // read_va
            mov rdi, rbx
            mov rdx, r15
            mov ecx, 4096
            call wave_read_mem
            pop rcx                     // read_va
            test rax, rax
            jg .try_match

            // Fallback: read directly starting at wave.pc (in case page start is unmapped)
            mov rdi, rbx
            mov rsi, r14
            mov rdx, r15
            mov ecx, 2048
            call wave_read_mem
            test rax, rax
            jle .none
            mov rcx, r14

        .try_match:
            mov rdi, r13
            mov rsi, r15
            mov rdx, rax                // got_len
            // rcx = read_va
            mov r8, r14                 // target_pc
            call gent.gpu_entity_match_bytes
            test rax, rax
            jz .none

        .apply:
            mov ecx, dword [rax + gent.GpuShaderMapEntry.shader_id]
            mov dword [r12 + gent.GpuWaveEntity.shader_id], ecx
            mov rdx, qword [rax + gent.GpuShaderMapEntry.base_va]
            mov qword [r12 + gent.GpuWaveEntity.shader_base_va], rdx
            mov rcx, r14
            sub rcx, rdx
            mov dword [r12 + gent.GpuWaveEntity.shader_off], ecx
            mov ecx, dword [rax + gent.GpuShaderMapEntry.match_kind]
            mov dword [r12 + gent.GpuWaveEntity.match_kind], ecx
            jmp .done

        .none:
            xor eax, eax
        .done:
        end
        ret

    // wave_load_offline_cwsr(ctx=rdi, cwsr_buf=rsi, cwsr_len=rdx, base_va=rcx) -> rax = wave_count or -1
    // Parses an offline GFX10.3 CWSR buffer into KfdSession + GpuEntityTable and auto-associates shaders.
    wave_load_offline_cwsr:
        frame save rbx, r12, r13, r14, r15, locals(wcnt: u32, _p: u32), align 16
            mov rbx, rdi                // ctx
            mov r12, rsi                // cwsr_buf
            mov r13, rdx                // cwsr_len
            mov r14, rcx                // base_va

            mov rdi, r12
            mov rsi, r13
            call cwsr.cwsr_validate_header
            test eax, eax
            jnz .err

            // Record offline memory window
            mov qword [rbx + WaveInspectCtx.offline_mem], r12
            mov qword [rbx + WaveInspectCtx.offline_len], r13
            mov qword [rbx + WaveInspectCtx.offline_va], r14

            mov r15, qword [rbx + WaveInspectCtx.kfd_sess]
            test r15, r15
            jz .err

            // Parse control stack into kfd_sess.waves[]
            mov eax, dword [r12 + kabi.KfdCwsrHeader.control_stack_offset]
            lea rsi, [r12 + rax]
            mov rdi, r12
            mov rdx, r14
            lea rcx, [r15 + kfd.KfdSession.waves]
            mov r8d, kfd.KFD_MAX_WAVES
            lea r9, [rsp + frame.wcnt]
            call cwsr.cwsr_parse_control_stack
            test eax, eax
            jnz .err

            mov eax, dword [rsp + frame.wcnt]
            mov dword [r15 + kfd.KfdSession.wave_count], eax

            // Decode HWREGs + VCC for each parsed wave from cwsr_buf
            xor ecx, ecx
        .dec_lp:
            cmp ecx, dword [rsp + frame.wcnt]
            jae .sync
            push rcx
            imul rax, rcx, kabi.KfdWaveInfo.SIZE
            lea rdi, [r15 + kfd.KfdSession.waves + rax]
            mov r8, qword [rdi + kabi.KfdWaveInfo.hwregs_va]
            sub r8, r14
            cmp r8, r13
            jae .dec_nx
            lea rsi, [r12 + r8]
            xor edx, edx
            mov r9, qword [rdi + kabi.KfdWaveInfo.sgprs_va]
            sub r9, r14
            cmp r9, r13
            jae .do_dec
            lea rdx, [r12 + r9]
        .do_dec:
            call cwsr.cwsr_decode_hwregs
        .dec_nx:
            pop rcx
            inc ecx
            jmp .dec_lp

        .sync:
            mov rdi, qword [rbx + WaveInspectCtx.gpu_ent]
            test rdi, rdi
            jz .err
            mov rsi, r15
            call gent.gpu_entity_sync_kfd
            mov r14d, eax               // wave_count

            // Auto-associate shaders for every wave
            xor r13d, r13d
        .sh_lp:
            cmp r13d, r14d
            jae .ok
            mov rdi, qword [rbx + WaveInspectCtx.gpu_ent]
            imul rax, r13, gent.GpuWaveEntity.SIZE
            lea rsi, [rdi + gent.GpuEntityTable.waves + rax]
            mov rdi, rbx
            call wave_auto_associate_shader
            inc r13d
            jmp .sh_lp

        .ok:
            mov eax, r14d
            jmp .done
        .err:
            mov rax, -1
        .done:
        end
        ret

    // wave_print_threads(ctx=rdi) -> rax = waves_printed
    // Prints all GPU waves in unified `info threads` format.
    wave_print_threads:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi                // ctx
            mov r12, qword [rbx + WaveInspectCtx.gpu_ent]
            test r12, r12
            jz .zero
            mov r13d, dword [r12 + gent.GpuEntityTable.wave_count]
            test r13d, r13d
            jz .zero

            xor r14d, r14d
        .lp:
            cmp r14d, r13d
            jae .ret_cnt

            imul rax, r14, gent.GpuWaveEntity.SIZE
            lea r15, [r12 + gent.GpuEntityTable.waves + rax]

            // Ensure shader auto-associated
            cmp dword [r15 + gent.GpuWaveEntity.shader_id], sidecar.DFG_NONE
            jne .print_row
            mov rdi, rbx
            mov rsi, r15
            call wave_auto_associate_shader

        .print_row:
            // Star marker if this wave is currently selected
            cmp dword [r12 + gent.GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
            jne .not_sel
            cmp dword [r12 + gent.GpuEntityTable.selected_wave_idx], r14d
            jne .not_sel
            lea rdi, [rel wi_star]
            jmp .p_mk
        .not_sel:
            lea rdi, [rel wi_sp2]
        .p_mk:
            call io.write_cstr
            mov edi, r14d
            call io.write_dec64

            lea rdi, [rel wi_gpu]
            call io.write_cstr
            mov edi, dword [r15 + gent.GpuWaveEntity.gpu_id]
            call io.write_dec64

            lea rdi, [rel wi_q]
            call io.write_cstr
            mov edi, dword [r15 + gent.GpuWaveEntity.queue_id]
            call io.write_dec64

            lea rdi, [rel wi_se]
            call io.write_cstr
            mov edi, dword [r15 + gent.GpuWaveEntity.se_id]
            call io.write_dec64

            lea rdi, [rel wi_simd]
            call io.write_cstr
            mov edi, dword [r15 + gent.GpuWaveEntity.simd_id]
            call io.write_dec64

            lea rdi, [rel wi_slot]
            call io.write_cstr
            mov edi, dword [r15 + gent.GpuWaveEntity.slot_id]
            call io.write_dec64

            lea rdi, [rel wi_w]
            call io.write_cstr
            mov edi, dword [r15 + gent.GpuWaveEntity.lane_count]
            call io.write_dec64

            lea rdi, [rel wi_exec]
            call io.write_cstr
            mov rdi, qword [r15 + gent.GpuWaveEntity.exec_mask]
            call io.write_hex64

            lea rdi, [rel wi_pc]
            call io.write_cstr
            mov rdi, qword [r15 + gent.GpuWaveEntity.pc]
            call io.write_hex64

            mov rdi, rbx
            mov rsi, r15
            call _wi_print_shader_loc
            call io.write_nl

            inc r14d
            jmp .lp

        .ret_cnt:
            mov eax, r13d
            jmp .done
        .zero:
            xor eax, eax
        .done:
        end
        ret

    // wave_print_regs(ctx=rdi, wave=rsi, fmt=edx, show_all=ecx) -> rax = 0
    // Prints special regs (PC, EXEC, VCC, M0, STATUS, MODE, TRAPSTS, HW_ID, FLAT_SCRATCH, TTMP0..15),
    // SGPRs, and VGPRs as a lane table (EXEC-filtered or all lanes, hex/f32/i32) with SHADER_REGS provenance.
    wave_print_regs:
        frame save rbx, r12, r13, r14, r15, locals(hw_buf: u8[128], sgpr_buf: u8[512], vgpr_buf: u8[256], fbuf: u8[32], fmt: u32, show_all: u32, sh_id: u32, sh_off: u32), align 16
            mov rbx, rdi                // ctx
            mov r12, rsi                // GpuWaveEntity*
            mov dword [rsp + frame.fmt], edx
            mov dword [rsp + frame.show_all], ecx

            // Auto-associate shader first so SHADER_REGS provenance is available
            mov rdi, rbx
            mov rsi, r12
            call wave_auto_associate_shader

            mov eax, dword [r12 + gent.GpuWaveEntity.shader_id]
            mov dword [rsp + frame.sh_id], eax
            mov eax, dword [r12 + gent.GpuWaveEntity.shader_off]
            mov dword [rsp + frame.sh_off], eax

            // Header
            lea rdi, [rel wi_hdr_wave]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.wave_id]
            call io.write_dec64
            lea rdi, [rel wi_q]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.queue_id]
            call io.write_dec64
            lea rdi, [rel wi_se]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.se_id]
            call io.write_dec64
            lea rdi, [rel wi_simd]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.simd_id]
            call io.write_dec64
            lea rdi, [rel wi_slot]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.slot_id]
            call io.write_dec64
            lea rdi, [rel wi_hdr_lanes]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.lane_count]
            call io.write_dec64
            mov rdi, rbx
            mov rsi, r12
            call _wi_print_shader_loc
            call io.write_nl

            // Special registers line 1: PC, EXEC, VCC, M0
            lea rdi, [rel wi_r_pc]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.pc]
            call io.write_hex64
            lea rdi, [rel wi_r_exec]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.exec_mask]
            call io.write_hex64
            lea rdi, [rel wi_r_vcc]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.vcc]
            call io.write_hex64
            lea rdi, [rel wi_r_m0]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.m0]
            call io.write_hex32
            call io.write_nl

            // Special registers line 2: STATUS, MODE, TRAPSTS, HW_ID, FLAT_SCRATCH
            lea rdi, [rel wi_r_status]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.status]
            call io.write_hex32
            lea rdi, [rel wi_r_mode]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.mode]
            call io.write_hex32
            lea rdi, [rel wi_r_trapsts]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.trapsts]
            call io.write_hex32
            lea rdi, [rel wi_r_hwid]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.hw_id]
            call io.write_hex32
            lea rdi, [rel wi_r_fscr]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.flat_scratch]
            call io.write_hex64
            call io.write_nl

            // TTMP0..TTMP15 from HWREG block (+0x40..+0x7C)
            mov rsi, qword [r12 + gent.GpuWaveEntity.hwregs_va]
            test rsi, rsi
            jz .sgprs
            mov rdi, rbx
            lea rdx, [rsp + frame.hw_buf]
            mov ecx, kabi.CWSR_GFX10_HWREG_BYTES
            call wave_read_mem
            cmp rax, kabi.CWSR_GFX10_HWREG_BYTES
            jl .sgprs
            xor r13d, r13d
        .ttmp_lp:
            cmp r13d, 16
            jae .sgprs
            mov eax, dword [rsp + frame.hw_buf + kabi.CWSR_TTMP_BASE + r13 * 4]
            // Always print TTMP0..3, and any non-zero TTMP4..15
            cmp r13d, 4
            jb .ttmp_p
            test eax, eax
            jz .ttmp_nx
        .ttmp_p:
            push rax
            lea rdi, [rel wi_r_ttmp]
            call io.write_cstr
            mov edi, r13d
            call io.write_dec64
            lea rdi, [rel wi_eq]
            call io.write_cstr
            pop rdi
            call io.write_hex32
            call io.write_nl
        .ttmp_nx:
            inc r13d
            jmp .ttmp_lp

        .sgprs:
            lea rdi, [rel wi_r_sgpr_hdr]
            call io.write_cstr
            mov rsi, qword [r12 + gent.GpuWaveEntity.sgprs_va]
            test rsi, rsi
            jz .sgpr_unavail
            mov rdi, rbx
            lea rdx, [rsp + frame.sgpr_buf]
            mov ecx, kabi.CWSR_GFX10_SGPR_BYTES
            call wave_read_mem
            cmp rax, 64
            jl .sgpr_unavail

            // Print s0..s15 with SHADER_REGS provenance (hw_class=1 for SGPR)
            xor r13d, r13d
        .sgpr_lp:
            cmp r13d, 16
            jae .vgprs
            lea rdi, [rel wi_r_s_pfx]
            call io.write_cstr
            mov edi, r13d
            call io.write_dec64
            lea rdi, [rel wi_eq]
            call io.write_cstr
            mov edi, dword [rsp + frame.sgpr_buf + r13 * 4]
            call io.write_hex32

            cmp dword [rbx + WaveInspectCtx.has_dfg], 0
            je .sgpr_nl
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            mov esi, dword [rsp + frame.sh_id]
            mov edx, dword [rsp + frame.sh_off]
            mov ecx, 1                  // hw_class = SGPR
            mov r8d, r13d
            call _wi_print_reg_prov
        .sgpr_nl:
            call io.write_nl
            inc r13d
            jmp .sgpr_lp

        .sgpr_unavail:
            lea rdi, [rel wi_r_unavail]
            call io.write_cstr

        .vgprs:
            // VGPR lane table header
            lea rdi, [rel wi_r_vgpr_hdr]
            call io.write_cstr
            cmp dword [rsp + frame.show_all], 0
            jne .vh_all
            lea rdi, [rel wi_r_filt_ex]
            jmp .vh_f
        .vh_all:
            lea rdi, [rel wi_r_filt_all]
        .vh_f:
            call io.write_cstr
            mov eax, dword [rsp + frame.fmt]
            cmp eax, ct.TWAVE_FMT_F32
            je .vh_f32
            cmp eax, ct.TWAVE_FMT_I32
            je .vh_i32
            lea rdi, [rel wi_r_fmt_hex]
            jmp .vh_end
        .vh_f32:
            lea rdi, [rel wi_r_fmt_f32]
            jmp .vh_end
        .vh_i32:
            lea rdi, [rel wi_r_fmt_i32]
        .vh_end:
            call io.write_cstr

            mov rax, qword [r12 + gent.GpuWaveEntity.vgprs_va]
            test rax, rax
            jz .vgpr_unavail

            mov r14d, dword [r12 + gent.GpuWaveEntity.vgpr_count]
            cmp r14d, 16
            jbe .vc_ok
            mov r14d, 16
        .vc_ok:
            test r14d, r14d
            jz .vgpr_unavail

            // lane_bytes = lane_count * 4 (128 for w32, 256 for w64)
            mov r15d, dword [r12 + gent.GpuWaveEntity.lane_count]
            cmp r15d, 64
            je .lc_ok
            mov r15d, 32
        .lc_ok:
            xor r13d, r13d              // vgpr index v = 0..r14d-1
        .vgpr_lp:
            cmp r13d, r14d
            jae .done

            // Read vgprs_va + v * (lane_count * 4)
            mov eax, r15d
            shl eax, 2                  // lane_bytes
            mov ecx, eax
            imul rax, r13
            mov rsi, qword [r12 + gent.GpuWaveEntity.vgprs_va]
            add rsi, rax
            mov rdi, rbx
            lea rdx, [rsp + frame.vgpr_buf]
            call wave_read_mem
            mov ecx, r15d
            shl ecx, 2
            cmp rax, rcx
            jl .vgpr_unavail

            // Print "  v<n> [ir:vX alias:Y]:"
            lea rdi, [rel wi_r_v_pfx]
            call io.write_cstr
            mov edi, r13d
            call io.write_dec64

            cmp dword [rbx + WaveInspectCtx.has_dfg], 0
            je .vg_col
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            mov esi, dword [rsp + frame.sh_id]
            mov edx, dword [rsp + frame.sh_off]
            xor ecx, ecx                // hw_class = 0 (VGPR)
            mov r8d, r13d
            call _wi_print_reg_prov
        .vg_col:
            lea rdi, [rel wi_colon]
            call io.write_cstr

            // Print lanes 0..r15d-1 (filtered by EXEC unless show_all != 0)
            xor ecx, ecx                // lane idx
            xor r8d, r8d                // printed count
        .lane_lp:
            cmp ecx, r15d
            jae .lane_done
            mov rax, qword [r12 + gent.GpuWaveEntity.exec_mask]
            bt rax, rcx
            setc dl                     // dl = 1 if active
            test dl, dl
            jnz .lane_emit
            cmp dword [rsp + frame.show_all], 0
            je .lane_nx
        .lane_emit:
            push rcx
            push rdx
            push r8
            lea rdi, [rel wi_r_lane_pfx]
            call io.write_cstr
            mov edi, dword [rsp + 16]   // lane
            call io.write_dec64
            lea rdi, [rel wi_eq]
            call io.write_cstr

            mov ecx, dword [rsp + 16]
            mov edi, dword [rsp + 24 + frame.vgpr_buf + rcx * 4]
            mov eax, dword [rsp + 24 + frame.fmt]
            cmp eax, ct.TWAVE_FMT_F32
            je .l_f32
            cmp eax, ct.TWAVE_FMT_I32
            je .l_i32
            call io.write_hex32
            jmp .l_act
        .l_f32:
            lea rsi, [rsp + 24 + frame.fbuf]
            call gent.gpu_fmt_f32
            lea rdi, [rsp + 24 + frame.fbuf]
            call io.write_cstr
            jmp .l_act
        .l_i32:
            lea rsi, [rsp + 24 + frame.fbuf]
            call gent.gpu_fmt_i32
            lea rdi, [rsp + 24 + frame.fbuf]
            call io.write_cstr
        .l_act:
            pop r8
            pop rdx
            pop rcx
            test dl, dl
            jnz .l_inc
            push rcx
            push r8
            lea rdi, [rel wi_r_off]
            call io.write_cstr
            pop r8
            pop rcx
        .l_inc:
            inc r8d
        .lane_nx:
            inc ecx
            jmp .lane_lp

        .lane_done:
            test r8d, r8d
            jnz .lane_nl
            lea rdi, [rel wi_r_no_act]
            call io.write_cstr
        .lane_nl:
            call io.write_nl
            inc r13d
            jmp .vgpr_lp

        .vgpr_unavail:
            lea rdi, [rel wi_r_unavail]
            call io.write_cstr

        .done:
            xor eax, eax
        end
        ret

    // wave_print_where(ctx=rdi, wave=rsi) -> rax = 0
    wave_print_where:
        frame save rbx, r12, r13, locals(code_buf: u8[16], dctx: rt.RdnaDecodeCtx, dinsn: rt.RdnaInsn, fmt_buf: u8[160]), align 16
            mov rbx, rdi                // ctx
            mov r12, rsi                // GpuWaveEntity*

            mov rdi, rbx
            mov rsi, r12
            call wave_auto_associate_shader

            // Print "wave W<id> pc=<hex64> <shader>+<off> (<file>:<line>)\n"
            lea rdi, [rel wi_hdr_wave]
            call io.write_cstr
            mov edi, dword [r12 + gent.GpuWaveEntity.wave_id]
            call io.write_dec64
            lea rdi, [rel wi_pc]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.pc]
            call io.write_hex64
            mov rdi, rbx
            mov rsi, r12
            call _wi_print_shader_loc
            call io.write_nl

            // Print source line if .defogger + print_src_fn available
            cmp dword [rbx + WaveInspectCtx.has_dfg], 0
            je .disas_one
            mov rax, qword [rbx + WaveInspectCtx.print_src_fn]
            test rax, rax
            jz .disas_one
            mov esi, dword [r12 + gent.GpuWaveEntity.shader_id]
            cmp esi, sidecar.DFG_NONE
            je .disas_one
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            mov edx, dword [r12 + gent.GpuWaveEntity.shader_off]
            call sidecar.gpu_addr_to_origin
            test rax, rax
            jz .disas_one
            mov r13, rax
            mov eax, dword [r13 + sidecar.SHRNG_FILE_ID]
            cmp eax, sidecar.DFG_NONE
            je .disas_one
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            cmp rax, qword [rdi + sidecar.DefoggerView.files_cnt]
            jae .disas_one
            mov esi, dword [r13 + sidecar.SHRNG_LINE]
            test esi, esi
            jz .disas_one
            imul rax, rax, sidecar.DFG_FILE_SZ
            add rax, qword [rdi + sidecar.DefoggerView.files_ptr]
            mov rdi, rax
            mov edx, 1                  // single line
            mov r8, qword [rbx + WaveInspectCtx.print_src_fn]
            call r8                     // advise:contract wave_print_src_cb

        .disas_one:
            // Decode single RDNA2 instruction at wave.pc
            mov rdi, rbx
            mov rsi, qword [r12 + gent.GpuWaveEntity.pc]
            lea rdx, [rsp + frame.code_buf]
            mov ecx, 8
            call wave_read_mem
            cmp rax, 4
            jl .done

            lea rcx, [rsp + frame.code_buf]
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.bytes], rcx
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.avail], rax
            mov rcx, qword [r12 + gent.GpuWaveEntity.pc]
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.address], rcx
            mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
            xor eax, eax
            cmp dword [r12 + gent.GpuWaveEntity.lane_count], 64
            jne .w32
            mov eax, rt.RDNA_FLAG_WAVE64
        .w32:
            mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.flags], eax

            lea rdi, [rsp + frame.dctx]
            lea rsi, [rsp + frame.dinsn]
            call rd.rdna_decode

            lea rdi, [rsp + frame.dinsn]
            xor esi, esi
            lea rdx, [rsp + frame.fmt_buf]
            mov ecx, 160
            call rf.rdna_format
            push rax
            lea rdi, [rel wi_arrow]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.pc]
            call io.write_hex64
            lea rdi, [rel wi_colon_sp]
            call io.write_cstr
            pop rsi
            lea rdi, [rsp + frame.fmt_buf]
            call io.write_str
            call io.write_nl

        .done:
            xor eax, eax
        end
        ret

    // wave_print_list(ctx=rdi, wave=rsi) -> rax = 1 if printed, 0 if no source
    wave_print_list:
        frame save rbx, r12, r13, align 16
            mov rbx, rdi
            mov r12, rsi

            mov rdi, rbx
            mov rsi, r12
            call wave_auto_associate_shader

            cmp dword [rbx + WaveInspectCtx.has_dfg], 0
            je .no_src
            mov rax, qword [rbx + WaveInspectCtx.print_src_fn]
            test rax, rax
            jz .no_src
            mov esi, dword [r12 + gent.GpuWaveEntity.shader_id]
            cmp esi, sidecar.DFG_NONE
            je .no_src
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            mov edx, dword [r12 + gent.GpuWaveEntity.shader_off]
            call sidecar.gpu_addr_to_origin
            test rax, rax
            jz .no_src
            mov r13, rax
            mov eax, dword [r13 + sidecar.SHRNG_FILE_ID]
            cmp eax, sidecar.DFG_NONE
            je .no_src
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            cmp rax, qword [rdi + sidecar.DefoggerView.files_cnt]
            jae .no_src
            mov esi, dword [r13 + sidecar.SHRNG_LINE]
            test esi, esi
            jz .no_src
            imul rax, rax, sidecar.DFG_FILE_SZ
            add rax, qword [rdi + sidecar.DefoggerView.files_ptr]
            mov rdi, rax
            xor edx, edx                // window mode
            mov r8, qword [rbx + WaveInspectCtx.print_src_fn]
            call r8                     // advise:contract wave_print_src_cb
            mov eax, 1
            jmp .done

        .no_src:
            lea rdi, [rel wi_err_nosrc]
            call io.write_cstr
            mov rdi, qword [r12 + gent.GpuWaveEntity.pc]
            call io.write_hex64
            call io.write_nl
            xor eax, eax
        .done:
        end
        ret

    // wave_print_disas(ctx=rdi, wave=rsi, start_va=rdx, count=ecx) -> rax = insns_printed
    wave_print_disas:
        frame save rbx, r12, r13, r14, r15, locals(code_buf: u8[256], dctx: rt.RdnaDecodeCtx, dinsn: rt.RdnaInsn, fmt_buf: u8[160], got_len: u64, printed: u32, _p: u32), align 16
            mov rbx, rdi                // ctx
            mov r12, rsi                // wave
            mov r13, rdx                // start_va
            mov r14d, ecx               // count
            mov dword [rsp + frame.printed], 0

            test r13, r13
            jnz .va_ok
            mov r13, qword [r12 + gent.GpuWaveEntity.pc]
        .va_ok:
            test r14d, r14d
            jnz .cnt_ok
            mov r14d, 8
        .cnt_ok:
            cmp r14d, 32
            jbe .cnt_ok2
            mov r14d, 32
        .cnt_ok2:

            // Auto-associate shader for provenance annotations
            mov rdi, rbx
            mov rsi, r12
            call wave_auto_associate_shader

            // Read up to count * 8 bytes (max 256)
            mov ecx, r14d
            shl ecx, 3
            cmp ecx, 256
            jbe .rd_go
            mov ecx, 256
        .rd_go:
            mov rdi, rbx
            mov rsi, r13
            lea rdx, [rsp + frame.code_buf]
            call wave_read_mem
            cmp rax, 4
            jl .err_mem
            mov qword [rsp + frame.got_len], rax

            xor r15d, r15d              // byte offset in code_buf
        .lp:
            test r14d, r14d
            jz .done
            lea rax, [r15 + 4]
            cmp rax, qword [rsp + frame.got_len]
            ja .done

            lea rax, [rsp + frame.code_buf + r15]
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.bytes], rax
            mov rax, qword [rsp + frame.got_len]
            sub rax, r15
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.avail], rax
            lea rax, [r13 + r15]
            mov qword [rsp + frame.dctx + rt.RdnaDecodeCtx.address], rax
            mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
            xor eax, eax
            cmp dword [r12 + gent.GpuWaveEntity.lane_count], 64
            jne .w32
            mov eax, rt.RDNA_FLAG_WAVE64
        .w32:
            mov dword [rsp + frame.dctx + rt.RdnaDecodeCtx.flags], eax

            lea rdi, [rsp + frame.dctx]
            lea rsi, [rsp + frame.dinsn]
            call rd.rdna_decode

            lea rdi, [rsp + frame.dinsn]
            xor esi, esi
            lea rdx, [rsp + frame.fmt_buf]
            mov ecx, 160
            call rf.rdna_format
            push rax                    // [rsp] = text_len

            // Cursor prefix "=> " or "   "
            lea rax, [r13 + r15]
            cmp rax, qword [r12 + gent.GpuWaveEntity.pc]
            jne .no_arr
            lea rdi, [rel wi_arrow]
            jmp .p_arr
        .no_arr:
            lea rdi, [rel wi_indent]
        .p_arr:
            call io.write_cstr

            lea rdi, [r13 + r15]
            call io.write_hex64
            lea rdi, [rel wi_colon_sp]
            call io.write_cstr
            pop rsi
            lea rdi, [rsp + frame.fmt_buf]
            call io.write_str

            // Annotate with .defogger SHADER_RANGES provenance if available
            cmp dword [rbx + WaveInspectCtx.has_dfg], 0
            je .dis_nl
            mov esi, dword [r12 + gent.GpuWaveEntity.shader_id]
            cmp esi, sidecar.DFG_NONE
            je .dis_nl
            lea rdx, [r13 + r15]
            mov r8, qword [r12 + gent.GpuWaveEntity.shader_base_va]
            cmp rdx, r8
            jb .dis_nl
            sub rdx, r8
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            call sidecar.gpu_addr_to_origin
            test rax, rax
            jz .dis_nl
            mov r8, rax                 // ShaderRange*
            mov ecx, dword [r8 + sidecar.SHRNG_FLAGS]
            test ecx, 1                 // SHRNG_FLG_GENERATED
            jz .chk_src
            lea rdi, [rel wi_gen_tag]
            call io.write_cstr
            jmp .dis_nl
        .chk_src:
            mov eax, dword [r8 + sidecar.SHRNG_FILE_ID]
            cmp eax, sidecar.DFG_NONE
            je .dis_nl
            mov rdi, qword [rbx + WaveInspectCtx.dfg_view]
            cmp rax, qword [rdi + sidecar.DefoggerView.files_cnt]
            jae .dis_nl
            imul rax, rax, sidecar.DFG_FILE_SZ
            add rax, qword [rdi + sidecar.DefoggerView.files_ptr]
            mov esi, dword [rax + sidecar.FILE_PATH_STR]
            push r8
            call sidecar.get_string
            pop r8
            test rax, rax
            jz .dis_nl
            push r8
            push rax
            lea rdi, [rel wi_semi_sp]
            call io.write_cstr
            pop rdi
            call io.write_cstr
            lea rdi, [rel wi_colon]
            call io.write_cstr
            pop r8
            mov edi, dword [r8 + sidecar.SHRNG_LINE]
            call io.write_dec64

        .dis_nl:
            call io.write_nl
            inc dword [rsp + frame.printed]

            movzx eax, byte [rsp + frame.dinsn + rt.RdnaInsn.length]
            test eax, eax
            jnz .adv
            mov eax, 4
        .adv:
            add r15, rax
            dec r14d
            jmp .lp

        .err_mem:
            lea rdi, [rel wi_err_mem]
            call io.write_cstr
            mov rdi, r13
            call io.write_hex64
            call io.write_nl
        .done:
            mov eax, dword [rsp + frame.printed]
        end
        ret
end
end
