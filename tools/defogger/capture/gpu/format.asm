// tools/defogger/capture/gpu/format.asm — Layer 1: Pure freestanding formatters for gpu submits/ib/timeline/bo
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Dependencies: std/fmt.asm, tools/defogger/target/linux/drm_abi.asm, tools/defogger/decode/pm4.asm, tools/defogger/capture/gpu/state.asm.

if_arch x86
    bits 64
end

import "std/fmt.asm" as fmt
import "std/abi/drm.asm" as drm
import "defogger/target/linux/drm_abi.asm" as dabi
import "defogger/decode/pm4.asm" as pm4
import "defogger/capture/gpu/state.asm" as gst

// Internal output cursor (24 bytes)
struct GpuOutBuf
    ptr: u64
    cap: u64
    pos: u64
end
assert GpuOutBuf.SIZE == 24

if_arch x86_64
    contract _gb_ch
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _gb_cstr
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _gb_dec
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _gb_hex0x
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 96
        stack_net 0
    end
    contract _gb_hex32
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _gb_ip_name
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _gb_fence_name
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract gpu_fmt_submits
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract gpu_fmt_ib
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1600
        stack_net 0
    end
    contract gpu_fmt_timeline
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract gpu_fmt_bo
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
end

region rodata, align=8
s_ip_gfx:       byte "GFX", 0
s_ip_comp:      byte "COMPUTE", 0
s_ip_dma:       byte "DMA", 0
s_ip_unk:       byte "IP?", 0
s_fn_pend:      byte "pending", 0
s_fn_sig:       byte "signaled", 0
s_fn_unobs:     byte "unobserved", 0

s_hdr_sub:      byte "submits=", 0
s_hdr_bos:      byte " bos=", 0
s_hdr_vas:      byte " vas=", 0
s_hdr_ctxs:     byte " ctxs=", 0
s_hdr_ioctls:   byte " ioctls=", 0
s_hdr_cals:     byte " cals=", 0
s_sub_pfx:      byte "  #", 0
s_sub_ctx:      byte " ctx=", 0
s_sub_q:        byte " queue=", 0
s_sub_seq:      byte " seq=", 0
s_sub_ibs:      byte " ibs=", 0
s_sub_bytes:    byte " bytes=", 0
s_sub_fence:    byte " fence=", 0
s_sub_eop:      byte " eop_ts=", 0
s_none:         byte "none", 0

s_ib_bad:       byte "error: invalid submit index", 10, 0
s_ib_hdr1:      byte "submit #", 0
s_ib_hdr2:      byte " ib #", 0
s_ib_va:        byte " va=", 0
s_ib_unavail:   byte "  [unavailable: BO not CPU-visible or unmapped]", 10, 0
s_ib_nokhd:     byte "  [khd not loaded; raw dwords]", 10, 0
s_ib_dec1:      byte "  [decoded: ok=", 0
s_ib_dec2:      byte " err=", 0
s_ib_dec3:      byte " ib_followed=", 0
s_ib_dec4:      byte "]", 10, 0

s_tl_cal_none:  byte "calibration: unavailable", 10, 0
s_tl_cal1:      byte "calibration: samples=", 0
s_tl_cal2:      byte " freq_khz=", 0
s_tl_cal3:      byte " best_half_err_ns=", 0
s_tl_cal4:      byte " method=", 0
s_tl_m_info:    byte "info_ts", 0
s_tl_m_tracee:  byte "tracee", 0
s_tl_enter:     byte " cpu_enter=", 0
s_tl_exit:      byte " cpu_exit=", 0
s_tl_dur:       byte " ioctl_ns=", 0
s_tl_done:      byte " fence_done=", 0
s_tl_cal_cpu:   byte " cal_cpu_ns=", 0

s_bo_notmap:    byte "bo: gpu_va ", 0
s_bo_notmap2:   byte " not mapped", 10, 0
s_bo_hdr:       byte "bo: handle=", 0
s_bo_sz:        byte " size=", 0
s_bo_dom:       byte " domains=", 0
s_bo_fl:        byte " flags=", 0
s_bo_gva:       byte " gpu_va=", 0
s_bo_cva:       byte " cpu_va=", 0
s_bo_unav:      byte "unavailable", 0
s_bo_bytes_un:  byte "  bytes: unavailable (NO_CPU_ACCESS or unmapped)", 10, 0
s_bo_bytes_hd:  byte "  bytes:", 0
s_0x:           byte "0x", 0
s_hex_digits:   byte "0123456789abcdef"
end

region text, align=16
if_arch x86_64
    // _gb_ch(rdi=GpuOutBuf*, sil=ch)
    _gb_ch:
        mov rax, qword [rdi + GpuOutBuf.pos]
        cmp rax, qword [rdi + GpuOutBuf.cap]
        jae .ch_done
        mov rcx, qword [rdi + GpuOutBuf.ptr]
        mov byte [rcx + rax], sil
        inc rax
        mov qword [rdi + GpuOutBuf.pos], rax
    .ch_done:
        ret

    // _gb_cstr(rdi=GpuOutBuf*, rsi=cstr)
    _gb_cstr:
        mov rax, qword [rdi + GpuOutBuf.pos]
        mov rcx, qword [rdi + GpuOutBuf.cap]
        mov rdx, qword [rdi + GpuOutBuf.ptr]
    .cs_lp:
        mov r8b, byte [rsi]
        test r8b, r8b
        jz .cs_done
        cmp rax, rcx
        jae .cs_done
        mov byte [rdx + rax], r8b
        inc rax
        inc rsi
        jmp .cs_lp
    .cs_done:
        mov qword [rdi + GpuOutBuf.pos], rax
        ret

    // _gb_dec(rdi=GpuOutBuf*, rsi=u64 val)
    _gb_dec:
        push rbx
        mov rbx, rdi
        mov rdx, rsi                // val
        mov rdi, qword [rbx + GpuOutBuf.ptr]
        mov rax, qword [rbx + GpuOutBuf.pos]
        mov rsi, qword [rbx + GpuOutBuf.cap]
        cmp rax, rsi
        jae .gd_done
        add rdi, rax                // buf = ptr + pos
        sub rsi, rax                // cap = cap - pos
        call fmt.u64_dec
        test rdx, rdx
        jz .gd_done
        add qword [rbx + GpuOutBuf.pos], rax
    .gd_done:
        pop rbx
        ret

    // _gb_hex0x(rdi=GpuOutBuf*, rsi=u64 val)
    _gb_hex0x:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        lea rsi, [rel s_0x]
        call _gb_cstr
        mov rdi, qword [rbx + GpuOutBuf.ptr]
        mov rax, qword [rbx + GpuOutBuf.pos]
        mov rsi, qword [rbx + GpuOutBuf.cap]
        cmp rax, rsi
        jae .gh_done
        add rdi, rax
        sub rsi, rax
        mov rdx, r12
        call fmt.u64_hex
        test rdx, rdx
        jz .gh_done
        add qword [rbx + GpuOutBuf.pos], rax
    .gh_done:
        pop r12
        pop rbx
        ret

    // _gb_hex32(rdi=GpuOutBuf*, esi=u32 val) — emits 8 fixed hex chars
    _gb_hex32:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12d, esi
        mov r13d, 28
    .h32_lp:
        mov eax, r12d
        mov ecx, r13d
        shr eax, cl
        and eax, 0xf
        lea r8, [rel s_hex_digits]
        mov sil, byte [r8 + rax]
        mov rdi, rbx
        call _gb_ch
        sub r13d, 4
        jns .h32_lp
        pop r13
        pop r12
        pop rbx
        ret

    // _gb_ip_name(rdi=GpuOutBuf*, esi=ip_type)
    _gb_ip_name:
        test esi, esi
        jz .ip_gfx
        cmp esi, drm.AMDGPU_HW_IP_COMPUTE
        je .ip_comp
        cmp esi, drm.AMDGPU_HW_IP_DMA
        je .ip_dma
        lea rsi, [rel s_ip_unk]
        jmp _gb_cstr
    .ip_gfx:
        lea rsi, [rel s_ip_gfx]
        jmp _gb_cstr
    .ip_comp:
        lea rsi, [rel s_ip_comp]
        jmp _gb_cstr
    .ip_dma:
        lea rsi, [rel s_ip_dma]
        jmp _gb_cstr

    // _gb_fence_name(rdi=GpuOutBuf*, esi=fence_status)
    _gb_fence_name:
        cmp esi, dabi.GPU_FENCE_SIGNALED
        je .fn_s
        cmp esi, dabi.GPU_FENCE_UNOBSERVED
        je .fn_u
        lea rsi, [rel s_fn_pend]
        jmp _gb_cstr
    .fn_s:
        lea rsi, [rel s_fn_sig]
        jmp _gb_cstr
    .fn_u:
        lea rsi, [rel s_fn_unobs]
        jmp _gb_cstr

    // gpu_fmt_submits(rdi=session, rsi=out_buf, rdx=out_cap) -> rax=bytes_written
    gpu_fmt_submits:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32                 // [rsp+0..23]=GpuOutBuf
        mov rbx, rdi                // session
        mov qword [rsp + GpuOutBuf.ptr], rsi
        mov qword [rsp + GpuOutBuf.cap], rdx
        mov qword [rsp + GpuOutBuf.pos], 0

        // Summary header line
        mov rdi, rsp
        lea rsi, [rel s_hdr_sub]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rbx + gst.GpuCapSession.submit_cnt]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_hdr_bos]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rbx + gst.GpuCapSession.bo_cnt]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_hdr_vas]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rbx + gst.GpuCapSession.va_cnt]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_hdr_ctxs]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rbx + gst.GpuCapSession.ctx_cnt]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_hdr_ioctls]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [rbx + gst.GpuCapSession.ioctl_total]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_hdr_cals]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rbx + gst.GpuCapSession.cal_cnt]
        call _gb_dec
        mov rdi, rsp
        mov sil, 10
        call _gb_ch

        // Per-submit rows
        mov r12d, dword [rbx + gst.GpuCapSession.submit_cnt]
        xor r13d, r13d
    .fs_lp:
        cmp r13d, r12d
        jae .fs_done
        imul r14, r13, gst.GpuSubmitEntry.SIZE
        lea rax, [rbx + gst.GpuCapSession.submits]
        add r14, rax

        // Sum IB bytes for this submit
        xor r15d, r15d
        mov ecx, dword [r14 + gst.GpuSubmitEntry.first_ib]
        mov edx, dword [r14 + gst.GpuSubmitEntry.num_ibs]
    .fs_ibsum:
        test edx, edx
        jz .fs_row
        cmp ecx, dword [rbx + gst.GpuCapSession.ib_cnt]
        jae .fs_row
        imul rax, rcx, gst.GpuIbRef.SIZE
        lea r8, [rbx + gst.GpuCapSession.ibs]
        add r15d, dword [r8 + rax + gst.GpuIbRef.ib_bytes]
        inc ecx
        dec edx
        jmp .fs_ibsum

    .fs_row:
        mov rdi, rsp
        lea rsi, [rel s_sub_pfx]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.submit_id]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_ctx]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.ctx_id]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_q]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.ip_type]
        call _gb_ip_name
        mov rdi, rsp
        mov sil, ':'
        call _gb_ch
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.ring]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_seq]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.seq]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_ibs]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.num_ibs]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_bytes]
        call _gb_cstr
        mov rdi, rsp
        mov esi, r15d
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_fence]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.fence_status]
        call _gb_fence_name
        mov rdi, rsp
        lea rsi, [rel s_sub_eop]
        call _gb_cstr
        cmp dword [r14 + gst.GpuSubmitEntry.gpu_eop_valid], 0
        je .fs_noeop
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.gpu_eop_ts]
        call _gb_dec
        jmp .fs_nl
    .fs_noeop:
        mov rdi, rsp
        lea rsi, [rel s_none]
        call _gb_cstr
    .fs_nl:
        mov rdi, rsp
        mov sil, 10
        call _gb_ch
        inc r13d
        jmp .fs_lp

    .fs_done:
        mov rax, qword [rsp + GpuOutBuf.pos]
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_fmt_ib(rdi=session, esi=submit_idx, edx=view_mask, rcx=out_buf, r8=out_cap) -> rax=bytes_written
    gpu_fmt_ib:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 160                // [rsp+0..23]=GpuOutBuf, [rsp+32..87]=Pm4DecodeOpts(56B), [rsp+96..143]=Pm4DecodeStats(48B), [rsp+144]=view_mask, [rsp+152]=submit*
        mov rbx, rdi                // session
        mov r12d, esi               // submit_idx
        mov dword [rsp + 144], edx  // view_mask
        mov qword [rsp + GpuOutBuf.ptr], rcx
        mov qword [rsp + GpuOutBuf.cap], r8
        mov qword [rsp + GpuOutBuf.pos], 0

        cmp r12d, dword [rbx + gst.GpuCapSession.submit_cnt]
        jb .fi_valid
        mov rdi, rsp
        lea rsi, [rel s_ib_bad]
        call _gb_cstr
        jmp .fi_done

    .fi_valid:
        imul rax, r12, gst.GpuSubmitEntry.SIZE
        lea r9, [rbx + gst.GpuCapSession.submits]
        add rax, r9
        mov qword [rsp + 152], rax

        mov r13d, dword [rax + gst.GpuSubmitEntry.first_ib]
        mov r14d, dword [rax + gst.GpuSubmitEntry.num_ibs]
        xor r15d, r15d              // local ib idx k
    .fi_lp:
        cmp r15d, r14d
        jae .fi_done
        mov eax, r13d
        add eax, r15d
        cmp eax, dword [rbx + gst.GpuCapSession.ib_cnt]
        jae .fi_done
        imul rax, rax, gst.GpuIbRef.SIZE
        lea r9, [rbx + gst.GpuCapSession.ibs]
        add r9, rax                 // GpuIbRef*
        push r9

        // Header line
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_ib_hdr1]
        call _gb_cstr
        mov rdi, rsp
        add rdi, 8
        mov esi, r12d
        call _gb_dec
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_ib_hdr2]
        call _gb_cstr
        mov rdi, rsp
        add rdi, 8
        mov esi, r15d
        call _gb_dec
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_ib_va]
        call _gb_cstr
        mov r9, qword [rsp]
        mov rdi, rsp
        add rdi, 8
        mov rsi, qword [r9 + gst.GpuIbRef.va_start]
        call _gb_hex0x
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_sub_bytes]
        call _gb_cstr
        mov r9, qword [rsp]
        mov rdi, rsp
        add rdi, 8
        mov esi, dword [r9 + gst.GpuIbRef.ib_bytes]
        call _gb_dec
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_sub_q]
        call _gb_cstr
        mov r9, qword [rsp]
        mov rdi, rsp
        add rdi, 8
        mov esi, dword [r9 + gst.GpuIbRef.ip_type]
        call _gb_ip_name
        mov rdi, rsp
        add rdi, 8
        mov sil, ':'
        call _gb_ch
        mov r9, qword [rsp]
        mov rdi, rsp
        add rdi, 8
        mov esi, dword [r9 + gst.GpuIbRef.ring]
        call _gb_dec
        mov rdi, rsp
        add rdi, 8
        mov sil, 10
        call _gb_ch

        pop r9                      // GpuIbRef*
        cmp dword [r9 + gst.GpuIbRef.cap_status], dabi.GPU_CAP_UNAVAILABLE
        je .fi_unavail
        cmp dword [r9 + gst.GpuIbRef.pool_len], 0
        je .fi_unavail

        // Check if KHD is loaded
        cmp qword [rbx + gst.GpuCapSession.khd_base], 0
        je .fi_raw_fallback

        // Setup Pm4DecodeOpts at [rsp+32]
        mov rax, qword [rbx + gst.GpuCapSession.khd_base]
        mov qword [rsp + 32 + pm4.Pm4DecodeOpts.khd_base], rax
        mov rax, qword [rbx + gst.GpuCapSession.khd_len]
        mov qword [rsp + 32 + pm4.Pm4DecodeOpts.khd_len], rax
        mov eax, dword [rbx + gst.GpuCapSession.vendor_id]
        mov dword [rsp + 32 + pm4.Pm4DecodeOpts.vendor], eax
        mov eax, dword [rbx + gst.GpuCapSession.gen_mask]
        mov dword [rsp + 32 + pm4.Pm4DecodeOpts.gen_mask], eax
        mov eax, dword [rsp + 144]
        mov dword [rsp + 32 + pm4.Pm4DecodeOpts.view_mask], eax
        mov dword [rsp + 32 + pm4.Pm4DecodeOpts.max_ib_depth], pm4.PM4_DEFAULT_IB_DEPTH
        lea rax, [rel gst.gpu_ib_resolver]
        mov qword [rsp + 32 + pm4.Pm4DecodeOpts.ib_resolver], rax
        mov qword [rsp + 32 + pm4.Pm4DecodeOpts.ib_ctx], rbx
        mov qword [rsp + 32 + pm4.Pm4DecodeOpts.reserved], 0

        // Remaining output buffer space
        mov rcx, qword [rsp + GpuOutBuf.ptr]
        mov rax, qword [rsp + GpuOutBuf.pos]
        add rcx, rax
        mov r8, qword [rsp + GpuOutBuf.cap]
        sub r8, rax

        mov esi, dword [r9 + gst.GpuIbRef.pool_off]
        add rsi, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        mov edx, dword [r9 + gst.GpuIbRef.pool_len]
        lea rdi, [rsp + 32]
        lea r9, [rsp + 96]
        call pm4.pm4_decode_stream

        mov rax, qword [rsp + 96 + pm4.Pm4DecodeStats.bytes_written]
        add qword [rsp + GpuOutBuf.pos], rax

        // Emit decode stats summary line
        mov rdi, rsp
        lea rsi, [rel s_ib_dec1]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rsp + 96 + pm4.Pm4DecodeStats.packets_ok]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_ib_dec2]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rsp + 96 + pm4.Pm4DecodeStats.packets_err]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_ib_dec3]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rsp + 96 + pm4.Pm4DecodeStats.ib_followed]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_ib_dec4]
        call _gb_cstr
        jmp .fi_next

    .fi_unavail:
        mov rdi, rsp
        lea rsi, [rel s_ib_unavail]
        call _gb_cstr
        jmp .fi_next

    .fi_raw_fallback:
        push r9
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_ib_nokhd]
        call _gb_cstr
        pop r9
        mov eax, dword [r9 + gst.GpuIbRef.pool_off]
        add rax, qword [rbx + gst.GpuCapSession.ib_pool_ptr]
        mov ecx, dword [r9 + gst.GpuIbRef.pool_len]
        shr ecx, 2
        push rax
        push rcx
        xor edx, edx
    .fi_raw_lp:
        cmp edx, dword [rsp]
        jae .fi_raw_done
        push rdx
        mov rdi, rsp
        add rdi, 24
        mov sil, ' '
        call _gb_ch
        mov rax, qword [rsp + 16]
        mov rdx, qword [rsp]
        mov esi, dword [rax + rdx*4]
        mov rdi, rsp
        add rdi, 24
        call _gb_hex32
        pop rdx
        inc edx
        jmp .fi_raw_lp
    .fi_raw_done:
        add rsp, 16
        mov rdi, rsp
        mov sil, 10
        call _gb_ch

    .fi_next:
        inc r15d
        jmp .fi_lp

    .fi_done:
        mov rax, qword [rsp + GpuOutBuf.pos]
        add rsp, 160
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_fmt_timeline(rdi=session, rsi=out_buf, rdx=out_cap) -> rax=bytes_written
    gpu_fmt_timeline:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 96                 // [rsp+0..23]=GpuOutBuf, [rsp+32..79]=best GpuCalSample(48B), [rsp+80]=has_cal
        mov rbx, rdi
        mov qword [rsp + GpuOutBuf.ptr], rsi
        mov qword [rsp + GpuOutBuf.cap], rdx
        mov qword [rsp + GpuOutBuf.pos], 0
        mov qword [rsp + 80], 0

        mov rdi, rbx
        lea rsi, [rsp + 32]
        call gst.gpu_cal_get_best
        test rax, rax
        jz .tl_no_cal
        mov qword [rsp + 80], 1

        mov rdi, rsp
        lea rsi, [rel s_tl_cal1]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rbx + gst.GpuCapSession.cal_cnt]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_tl_cal2]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [rsp + 32 + gst.GpuCalSample.freq_khz]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_tl_cal3]
        call _gb_cstr
        mov rdi, rsp
        cmp dword [rbx + gst.GpuCapSession.cal_fit_valid], 0
        je .tl_err_raw
        mov rsi, qword [rbx + gst.GpuCapSession.cal_half_err_ns]
        jmp .tl_err_pr
    .tl_err_raw:
        mov rsi, qword [rsp + 32 + gst.GpuCalSample.half_err_ns]
    .tl_err_pr:
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_tl_cal4]
        call _gb_cstr
        cmp dword [rsp + 32 + gst.GpuCalSample.method], dabi.GPU_CAL_METHOD_INFO_TS
        je .tl_m1
        lea rsi, [rel s_tl_m_tracee]
        jmp .tl_m_pr
    .tl_m1:
        lea rsi, [rel s_tl_m_info]
    .tl_m_pr:
        mov rdi, rsp
        call _gb_cstr
        mov rdi, rsp
        mov sil, 10
        call _gb_ch
        jmp .tl_rows

    .tl_no_cal:
        mov rdi, rsp
        lea rsi, [rel s_tl_cal_none]
        call _gb_cstr

    .tl_rows:
        mov r12d, dword [rbx + gst.GpuCapSession.submit_cnt]
        xor r13d, r13d
    .tl_lp:
        cmp r13d, r12d
        jae .tl_done
        imul r14, r13, gst.GpuSubmitEntry.SIZE
        lea rax, [rbx + gst.GpuCapSession.submits]
        add r14, rax

        mov rdi, rsp
        lea rsi, [rel s_sub_pfx]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.submit_id]
        call _gb_dec
        mov rdi, rsp
        mov sil, ' '
        call _gb_ch
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.ip_type]
        call _gb_ip_name
        mov rdi, rsp
        mov sil, ':'
        call _gb_ch
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.ring]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_seq]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.seq]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_tl_enter]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.cpu_enter_ns]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_tl_exit]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.cpu_exit_ns]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_tl_dur]
        call _gb_cstr
        mov rsi, qword [r14 + gst.GpuSubmitEntry.cpu_exit_ns]
        sub rsi, qword [r14 + gst.GpuSubmitEntry.cpu_enter_ns]
        mov rdi, rsp
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_fence]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuSubmitEntry.fence_status]
        call _gb_fence_name
        mov rdi, rsp
        lea rsi, [rel s_tl_done]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.fence_done_ns]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_sub_eop]
        call _gb_cstr
        cmp dword [r14 + gst.GpuSubmitEntry.gpu_eop_valid], 0
        je .tl_noeop
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuSubmitEntry.gpu_eop_ts]
        call _gb_dec
        cmp qword [rsp + 80], 0
        je .tl_nl
        mov rdi, rsp
        lea rsi, [rel s_tl_cal_cpu]
        call _gb_cstr
        lea rdi, [rsp + 32]
        mov rsi, qword [r14 + gst.GpuSubmitEntry.gpu_eop_ts]
        call gst.gpu_cal_gpu_to_cpu_ns
        mov rdi, rsp
        mov rsi, rax
        call _gb_dec
        jmp .tl_nl
    .tl_noeop:
        mov rdi, rsp
        lea rsi, [rel s_none]
        call _gb_cstr
    .tl_nl:
        mov rdi, rsp
        mov sil, 10
        call _gb_ch
        inc r13d
        jmp .tl_lp

    .tl_done:
        mov rax, qword [rsp + GpuOutBuf.pos]
        add rsp, 96
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // gpu_fmt_bo(rdi=session, rsi=gpu_va, rdx=out_buf, rcx=out_cap) -> rax=bytes_written
    gpu_fmt_bo:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32                 // [rsp+0..23]=GpuOutBuf
        mov rbx, rdi                // session
        mov r12, rsi                // gpu_va
        mov qword [rsp + GpuOutBuf.ptr], rdx
        mov qword [rsp + GpuOutBuf.cap], rcx
        mov qword [rsp + GpuOutBuf.pos], 0

        mov rdi, rbx
        mov rsi, r12
        call gst.gpu_va_lookup
        test rax, rax
        jnz .bo_found

        mov rdi, rsp
        lea rsi, [rel s_bo_notmap]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, r12
        call _gb_hex0x
        mov rdi, rsp
        lea rsi, [rel s_bo_notmap2]
        call _gb_cstr
        jmp .bo_done

    .bo_found:
        mov r13, rax                // GpuVaEntry*
        mov esi, dword [r13 + gst.GpuVaEntry.bo_handle]
        mov rdi, rbx
        call gst.gpu_bo_find
        test rax, rax
        jz .bo_done
        mov r14, rax                // GpuBoEntry*

        mov rdi, rsp
        lea rsi, [rel s_bo_hdr]
        call _gb_cstr
        mov rdi, rsp
        mov esi, dword [r14 + gst.GpuBoEntry.handle]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_bo_sz]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuBoEntry.size]
        call _gb_dec
        mov rdi, rsp
        lea rsi, [rel s_bo_dom]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuBoEntry.domains]
        call _gb_hex0x
        mov rdi, rsp
        lea rsi, [rel s_bo_fl]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuBoEntry.domain_flags]
        call _gb_hex0x
        mov rdi, rsp
        lea rsi, [rel s_bo_gva]
        call _gb_cstr
        mov rdi, rsp
        mov rsi, qword [r13 + gst.GpuVaEntry.gpu_va]
        call _gb_hex0x
        mov rdi, rsp
        lea rsi, [rel s_bo_cva]
        call _gb_cstr
        test dword [r14 + gst.GpuBoEntry.flags], gst.GPU_BO_F_UNAVAILABLE
        jnz .bo_cva_un
        cmp qword [r14 + gst.GpuBoEntry.cpu_va], 0
        je .bo_cva_un
        mov rdi, rsp
        mov rsi, qword [r14 + gst.GpuBoEntry.cpu_va]
        call _gb_hex0x
        jmp .bo_cva_nl
    .bo_cva_un:
        mov rdi, rsp
        lea rsi, [rel s_bo_unav]
        call _gb_cstr
    .bo_cva_nl:
        mov rdi, rsp
        mov sil, 10
        call _gb_ch

        // Dump up to 16 dwords from BO snapshot at offset (gpu_va - va_start + bo_offset)
        test dword [r14 + gst.GpuBoEntry.flags], gst.GPU_BO_F_HAS_SNAP
        jz .bo_no_snap
        mov r15, r12
        sub r15, qword [r13 + gst.GpuVaEntry.gpu_va]
        add r15, qword [r13 + gst.GpuVaEntry.bo_offset]
        mov ecx, dword [r14 + gst.GpuBoEntry.snap_len]
        cmp r15, rcx
        jae .bo_no_snap
        sub rcx, r15
        shr rcx, 2                  // remaining dwords
        test rcx, rcx
        jz .bo_no_snap
        cmp rcx, 16
        jbe .bo_dw_ok
        mov ecx, 16
    .bo_dw_ok:
        push rcx
        mov rdi, rsp
        add rdi, 8
        lea rsi, [rel s_bo_bytes_hd]
        call _gb_cstr
        pop rcx
        mov eax, dword [r14 + gst.GpuBoEntry.snap_off]
        add rax, qword [rbx + gst.GpuCapSession.bo_pool_ptr]
        add rax, r15                // data ptr
        mov r15, rax
        xor r12d, r12d
    .bo_dw_lp:
        cmp r12, rcx
        jae .bo_dw_end
        push rcx
        mov rdi, rsp
        add rdi, 8
        mov sil, ' '
        call _gb_ch
        mov rdi, rsp
        add rdi, 8
        mov esi, dword [r15 + r12*4]
        call _gb_hex32
        pop rcx
        inc r12
        jmp .bo_dw_lp
    .bo_dw_end:
        mov rdi, rsp
        mov sil, 10
        call _gb_ch
        jmp .bo_done

    .bo_no_snap:
        mov rdi, rsp
        lea rsi, [rel s_bo_bytes_un]
        call _gb_cstr

    .bo_done:
        mov rax, qword [rsp + GpuOutBuf.pos]
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
