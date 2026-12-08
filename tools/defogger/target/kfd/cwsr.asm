// tools/defogger/target/kfd/cwsr.asm — Pure freestanding GFX10.3 CWSR Context Save Area Parser
// Zero OS calls, zero libc, zero heap allocation; 100% offline testable.
//
// Layout citations:
//   1. Linux 7.2.15 include/uapi/linux/kfd_ioctl.h: struct kfd_context_save_area_header
//   2. Linux drivers/gpu/drm/amd/amdkfd/cwsr_trap_handler_gfx10.asm (CHIP_SIENNA_CICHLID / GFX10.3)
//   3. ROCm/ROCdbgapi src/architecture.cpp (gfx10_architecture_t::cwsr_record_t) & src/queue.cpp

import "defogger/target/kfd/abi.asm" as kabi

if_arch x86
    bits 64
end

if_arch x86_64
    contract cwsr_validate_header
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end

    contract cwsr_parse_control_stack
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end

    contract cwsr_decode_hwregs
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

    // cwsr_validate_header(hdr=rdi, area_size=rsi) -> rax = status
    cwsr_validate_header:
        test rdi, rdi
        jz .bad_arg
        cmp rsi, kabi.KfdCwsrHeader.SIZE
        jb .bad_hdr

        mov eax, dword [rdi + kabi.KfdCwsrHeader.control_stack_offset]
        mov ecx, dword [rdi + kabi.KfdCwsrHeader.control_stack_size]
        test ecx, 3
        jnz .bad_hdr
        lea rdx, [rax + rcx]
        cmp rdx, rsi
        ja .bad_hdr

        mov r8d, dword [rdi + kabi.KfdCwsrHeader.wave_state_offset]
        cmp r8, rsi
        ja .bad_hdr
        mov eax, dword [rdi + kabi.KfdCwsrHeader.wave_state_size]
        cmp rax, r8
        ja .bad_hdr
        sub r8, rax

        or ecx, eax
        jz .ok

        cmp rdx, r8
        jne .bad_hdr
    .ok:
        xor eax, eax
        ret
    .bad_arg:
        mov eax, kabi.CWSR_ERR_BAD_ARG
        ret
    .bad_hdr:
        mov eax, kabi.CWSR_ERR_BAD_HEADER
        ret

    // cwsr_parse_control_stack(hdr=rdi, ctl_words=rsi, base_va=rdx, out_waves=rcx, max_waves=r8, out_count=r9) -> rax = status
    cwsr_parse_control_stack:
        frame save rbx, r12, r13, r14, r15, locals(wave_begin: u64, out_ptr: u64, max_w: u64, out_cnt_ptr: u64, state0: u32, state1: u32), align 16
            test rdi, rdi
            jz .bad_arg
            test r9, r9
            jz .bad_arg
            mov dword [r9], 0

            mov [rsp + frame.out_ptr], rcx
            mov [rsp + frame.max_w], r8
            mov [rsp + frame.out_cnt_ptr], r9
            mov dword [rsp + frame.state0], 0
            mov dword [rsp + frame.state1], 0

            mov r12d, dword [rdi + kabi.KfdCwsrHeader.control_stack_size]
            test r12d, 3
            jnz .bad_hdr
            shr r12d, 2
            cmp r12, 2
            jbe .empty_ok

            test rsi, rsi
            jz .bad_arg

            mov eax, dword [rdi + kabi.KfdCwsrHeader.wave_state_offset]
            mov ecx, dword [rdi + kabi.KfdCwsrHeader.wave_state_size]
            cmp rcx, rax
            ja .bad_hdr
            lea r13, [rdx + rax]
            mov r10, r13
            sub r10, rcx
            mov [rsp + frame.wave_begin], r10

            mov r14, rsi
            mov ebx, 2
            xor r15d, r15d

        .loop:
            cmp rbx, r12
            jae .loop_done

            mov eax, dword [r14 + rbx * 4]

            bt eax, kabi.CWSR_RELAUNCH_EVENT_BIT
            jc .next_word

            bt eax, kabi.CWSR_RELAUNCH_STATE_BIT
            jc .handle_state

            cmp r15, [rsp + frame.max_w]
            jae .overflow

            mov rdi, r15
            shl rdi, 7
            add rdi, [rsp + frame.out_ptr]

            xor ecx, ecx
        .z_lp:
            mov qword [rdi + rcx * 8], 0
            inc ecx
            cmp ecx, 16
            jb .z_lp

            mov dword [rdi + kabi.KfdWaveInfo.wave_id], r15d
            mov dword [rdi + kabi.KfdWaveInfo.relaunch_wave], eax
            mov edx, [rsp + frame.state0]
            mov dword [rdi + kabi.KfdWaveInfo.relaunch_state], edx

            mov ecx, eax
            and ecx, 0x3FF
            mov dword [rdi + kabi.KfdWaveInfo.scoreboard_id], ecx

            mov ecx, eax
            shr ecx, 24
            and ecx, 3
            mov dword [rdi + kabi.KfdWaveInfo.se_id], ecx

            xor r8d, r8d
            bt eax, 12
            jnc .no_first
            or r8d, 1
        .no_first:
            bt eax, 29
            jnc .no_last
            or r8d, 2
        .no_last:
            mov dword [rdi + kabi.KfdWaveInfo.flags], r8d

            mov r9d, 64
            bt edx, 24
            jnc .w64
            mov r9d, 32
        .w64:
            mov dword [rdi + kabi.KfdWaveInfo.lane_count], r9d

            mov ecx, edx
            and ecx, 0x3F
            inc ecx
            cmp r9d, 32
            jne .vgpr_w64
            shl ecx, 3
            jmp .vgpr_done
        .vgpr_w64:
            shl ecx, 2
        .vgpr_done:
            mov dword [rdi + kabi.KfdWaveInfo.vgpr_count], ecx

            mov r10d, edx
            shr r10d, 26
            and r10d, 0xF
            shl r10d, 3
            mov dword [rdi + kabi.KfdWaveInfo.shared_vgpr_count], r10d

            mov dword [rdi + kabi.KfdWaveInfo.sgpr_count], kabi.CWSR_GFX10_SGPR_COUNT

            xor r11d, r11d
            test r8d, 1
            jz .no_lds
            mov r11d, edx
            shr r11d, 10
            and r11d, 0xFF
            shl r11d, 9
        .no_lds:
            mov dword [rdi + kabi.KfdWaveInfo.lds_size], r11d

            mov rax, r13
            sub rax, r11
            cmp rax, [rsp + frame.wave_begin]
            jb .corrupt

            sub rax, kabi.CWSR_GFX10_HWREG_BYTES
            cmp rax, [rsp + frame.wave_begin]
            jb .corrupt
            mov qword [rdi + kabi.KfdWaveInfo.hwregs_va], rax

            sub rax, kabi.CWSR_GFX10_SGPR_BYTES
            cmp rax, [rsp + frame.wave_begin]
            jb .corrupt
            mov qword [rdi + kabi.KfdWaveInfo.sgprs_va], rax

            mov r8, r10
            shl r8, 7
            sub rax, r8
            cmp rax, [rsp + frame.wave_begin]
            jb .corrupt

            mov r8, rcx
            mov r11, r9
            shl r11, 2
            imul r8, r11
            sub rax, r8
            cmp rax, [rsp + frame.wave_begin]
            jb .corrupt
            mov qword [rdi + kabi.KfdWaveInfo.vgprs_va], rax

            mov r13, rax
            inc r15
            jmp .next_word

        .handle_state:
            lea rcx, [rbx + 1]
            cmp rcx, r12
            jae .truncated
            mov [rsp + frame.state0], eax
            mov edx, dword [r14 + rcx * 4]
            mov [rsp + frame.state1], edx
            inc rbx

        .next_word:
            inc rbx
            jmp .loop

        .loop_done:
            cmp r13, [rsp + frame.wave_begin]
            jne .corrupt
            mov r9, [rsp + frame.out_cnt_ptr]
            mov dword [r9], r15d
            xor eax, eax
            jmp .ret

        .empty_ok:
            xor eax, eax
            jmp .ret
        .bad_arg:
            mov eax, kabi.CWSR_ERR_BAD_ARG
            jmp .ret
        .bad_hdr:
            mov eax, kabi.CWSR_ERR_BAD_HEADER
            jmp .ret
        .truncated:
            mov eax, kabi.CWSR_ERR_TRUNCATED
            jmp .ret
        .corrupt:
            mov eax, kabi.CWSR_ERR_CORRUPT_STACK
            jmp .ret
        .overflow:
            mov eax, kabi.CWSR_ERR_OVERFLOW
        .ret:
        end
        ret

    // cwsr_decode_hwregs(wave=rdi, hwregs_128b=rsi, sgprs_512b=rdx) -> rax = status
    cwsr_decode_hwregs:
        test rdi, rdi
        jz .bad_arg
        test rsi, rsi
        jz .bad_arg

        mov eax, dword [rsi + kabi.CWSR_HWREG_M0]
        mov dword [rdi + kabi.KfdWaveInfo.m0], eax

        mov eax, dword [rsi + kabi.CWSR_HWREG_PC_LO]
        mov ecx, dword [rsi + kabi.CWSR_HWREG_PC_HI]
        and ecx, 0xFFFF
        shl rcx, 32
        or rax, rcx
        mov qword [rdi + kabi.KfdWaveInfo.pc], rax

        mov eax, dword [rsi + kabi.CWSR_HWREG_EXEC_LO]
        mov ecx, dword [rsi + kabi.CWSR_HWREG_EXEC_HI]
        shl rcx, 32
        or rax, rcx
        mov qword [rdi + kabi.KfdWaveInfo.exec_mask], rax

        mov eax, dword [rsi + kabi.CWSR_HWREG_STATUS]
        mov dword [rdi + kabi.KfdWaveInfo.status], eax

        mov eax, dword [rsi + kabi.CWSR_HWREG_TRAPSTS]
        mov dword [rdi + kabi.KfdWaveInfo.trapsts], eax

        mov eax, dword [rsi + kabi.CWSR_HWREG_MODE]
        mov dword [rdi + kabi.KfdWaveInfo.mode], eax

        mov eax, dword [rsi + kabi.CWSR_HWREG_FLAT_SCRATCH_LO]
        mov ecx, dword [rsi + kabi.CWSR_HWREG_FLAT_SCRATCH_HI]
        shl rcx, 32
        or rax, rcx
        mov qword [rdi + kabi.KfdWaveInfo.flat_scratch], rax

        test rdx, rdx
        jz .no_sgprs
        mov eax, dword [rdx + 106 * 4]
        mov ecx, dword [rdx + 107 * 4]
        shl rcx, 32
        or rax, rcx
        mov qword [rdi + kabi.KfdWaveInfo.vcc], rax
    .no_sgprs:
        or dword [rdi + kabi.KfdWaveInfo.flags], 4
        xor eax, eax
        ret
    .bad_arg:
        mov eax, kabi.CWSR_ERR_BAD_ARG
        ret
end
end
