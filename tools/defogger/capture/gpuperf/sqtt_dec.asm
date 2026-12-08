// tools/defogger/capture/gpuperf/sqtt_dec.asm — Layer 1: Freestanding AMD RDNA2 (GFX10.3) SQTT
// Hardware Thread Trace Bitstream Decoder & .defogger GPU Provenance Attribution.
// Zero OS calls.
// Citations:
//   - ROCm/rocm-systems projects/rocprof-trace-decoder/source/gfx10/{gfx10token.h,gfx10token.cpp,gfx10wave.cpp}

import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/capture/gpuperf/abi.asm" as gpabi

if_arch x86
    bits 64
end

if_arch x86_64
    contract _sqtt_read_win64
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 8
        stack_net 0
    end
    contract _sqtt_classify_tok
        inputs    rdi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _sqtt_map_einst
        inputs    rdi
        outputs   rax, rdx
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract sqtt_decode_stream
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract sqtt_attrib_dfg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

// _sqtt_read_win64(rdi=buf_ptr, rsi=buf_len, rdx=bit_pos) -> rax=u64 window
// bit_pos is always a multiple of 4. Bounds-safe at EOF (zero-pads past buf_len).
_sqtt_read_win64:
    mov rcx, rdx
    shr rcx, 3                      // byte_idx = bit_pos >> 3
    cmp rcx, rsi
    jae .rw_eof
    // Fast path: byte_idx + 9 <= buf_len
    lea r8, [rcx + 9]
    cmp r8, rsi
    ja .rw_slow
    mov rax, qword [rdi + rcx]
    test edx, 4
    jz .rw_done
    shr rax, 4
    movzx r8, byte [rdi + rcx + 8]
    shl r8, 60
    or rax, r8
.rw_done:
    ret
.rw_slow:
    xor eax, eax
    xor r8d, r8d                    // byte_off = 0..7
.rw_slp:
    cmp r8d, 8
    jae .rw_sh
    lea r9, [rcx + r8]
    cmp r9, rsi
    jae .rw_sh
    movzx r9, byte [rdi + r9]
    push rcx
    mov ecx, r8d
    shl ecx, 3
    shl r9, cl
    pop rcx
    or rax, r9
    inc r8d
    jmp .rw_slp
.rw_sh:
    test edx, 4
    jz .rw_done
    shr rax, 4
    lea r9, [rcx + 8]
    cmp r9, rsi
    jae .rw_done
    movzx r9, byte [rdi + r9]
    shl r9, 60
    or rax, r9
    ret
.rw_eof:
    xor eax, eax
    ret

// _sqtt_classify_tok(rdi=u64 window) -> rax=SQTT_TOK_*, edx=packed(bit_len:8 | time_begin:8<<8 | time_end:8<<16)
// Exact GFX10.3 prefix table from ROCm/rocm-systems gfx10token.cpp:bit_encodings[].
_sqtt_classify_tok:
    mov ecx, edi
    and ecx, 0xff

    // Check 3-bit prefixes first (0b010 = INST, 0b011 = VALU_INST)
    mov eax, ecx
    and eax, 0x07
    cmp eax, 0x02
    je .ct_inst
    cmp eax, 0x03
    je .ct_valu

    // Check 4-bit prefixes (0b0000=NOP, 0b1000=TIME, 0b1001=REG, 0b1101=IMM_ONE)
    mov eax, ecx
    and eax, 0x0f
    cmp eax, 0x00
    je .ct_nop
    cmp eax, 0x08
    je .ct_time
    cmp eax, 0x09
    je .ct_reg
    cmp eax, 0x0d
    je .ct_imm_one

    // Check 5-bit prefixes
    mov eax, ecx
    and eax, 0x1f
    cmp eax, 0x04                   // 0b00100 = IMMEDIATE
    je .ct_immediate
    cmp eax, 0x14                   // 0b10100 = WAVE_READY
    je .ct_wave_rdy
    cmp eax, 0x0c                   // 0b01100 = WAVE_START
    je .ct_wstart
    cmp eax, 0x1c                   // 0b11100 = WAVE_START_EXT
    je .ct_wstart_ext
    cmp eax, 0x05                   // 0b00101 = WAVE_ALLOC
    je .ct_walloc
    cmp eax, 0x15                   // 0b10101 = WAVE_END
    je .ct_wend
    cmp eax, 0x06                   // 0b00110 = SHADER_DATA
    je .ct_sdata
    cmp eax, 0x16                   // 0b10110 = SHADER_DATA_SHORT
    je .ct_sdata_s

    // Check 8-bit prefixes (0b01100001=EVENT, 0b11100001=EVENT_SYNC)
    cmp ecx, 0x61
    je .ct_event
    cmp ecx, 0xe1
    je .ct_event_sync

    // Check 7-bit prefixes
    mov eax, ecx
    and eax, 0x7f
    cmp eax, 0x01                   // 0b0000001 = TIMESTAMP
    je .ct_ts
    cmp eax, 0x11                   // 0b0010001 = HEADER
    je .ct_hdr
    cmp eax, 0x21                   // 0b0100001 = NEW_PC_GFX10
    je .ct_new_pc
    cmp eax, 0x31                   // 0b0110001 = UTIL_COUNTER
    je .ct_util
    cmp eax, 0x51                   // 0b1010001 = MISC_GFX10
    je .ct_misc
    cmp eax, 0x71                   // 0b1110001 = REG_INIT
    je .ct_reg_init

    // Unknown -> advance 4 bits
    mov eax, gpabi.SQTT_TOK_UNKNOWN
    mov edx, 4
    ret

.ct_inst:
    mov eax, gpabi.SQTT_TOK_INST
    mov edx, 20 | (4 << 8) | (7 << 16)
    ret
.ct_valu:
    mov eax, gpabi.SQTT_TOK_VALU_INST
    mov edx, 12 | (3 << 8) | (6 << 16)
    ret
.ct_nop:
    mov eax, gpabi.SQTT_TOK_NOP
    mov edx, 4
    ret
.ct_time:
    mov eax, gpabi.SQTT_TOK_TIME
    mov edx, 8 | (4 << 8) | (8 << 16)
    ret
.ct_reg:
    mov eax, gpabi.SQTT_TOK_REG
    mov edx, 64 | (4 << 8) | (7 << 16)
    ret
.ct_imm_one:
    mov eax, gpabi.SQTT_TOK_IMM_ONE
    mov edx, 12 | (4 << 8) | (7 << 16)
    ret
.ct_immediate:
    mov eax, gpabi.SQTT_TOK_IMMEDIATE
    mov edx, 24 | (5 << 8) | (8 << 16)
    ret
.ct_wave_rdy:
    mov eax, gpabi.SQTT_TOK_WAVE_READY
    mov edx, 24 | (5 << 8) | (8 << 16)
    ret
.ct_wstart:
    mov eax, gpabi.SQTT_TOK_WAVE_START
    mov edx, 32 | (5 << 8) | (7 << 16)
    ret
.ct_wstart_ext:
    mov eax, gpabi.SQTT_TOK_WAVE_START_EXT
    mov edx, 48 | (5 << 8) | (7 << 16)
    ret
.ct_walloc:
    mov eax, gpabi.SQTT_TOK_WAVE_ALLOC
    mov edx, 20 | (5 << 8) | (8 << 16)
    ret
.ct_wend:
    mov eax, gpabi.SQTT_TOK_WAVE_END
    mov edx, 20 | (5 << 8) | (8 << 16)
    ret
.ct_sdata:
    mov eax, gpabi.SQTT_TOK_SHADER_DATA
    mov edx, 52 | (5 << 8) | (8 << 16)
    ret
.ct_sdata_s:
    mov eax, gpabi.SQTT_TOK_SHADER_DATA_SHORT
    mov edx, 28 | (5 << 8) | (8 << 16)
    ret
.ct_event:
    mov eax, gpabi.SQTT_TOK_EVENT
    mov edx, 24 | (8 << 8) | (11 << 16)
    ret
.ct_event_sync:
    mov eax, gpabi.SQTT_TOK_EVENT_SYNC
    mov edx, 32 | (8 << 8) | (11 << 16)
    ret
.ct_ts:
    mov eax, gpabi.SQTT_TOK_TIMESTAMP
    mov edx, 64 | (16 << 8) | (64 << 16)
    ret
.ct_hdr:
    mov eax, gpabi.SQTT_TOK_HEADER
    mov edx, 64
    ret
.ct_new_pc:
    mov eax, gpabi.SQTT_TOK_NEW_PC
    mov edx, 64 | (8 << 8) | (11 << 16)
    ret
.ct_util:
    mov eax, gpabi.SQTT_TOK_UTIL_COUNTER
    mov edx, 64 | (7 << 8) | (9 << 16)
    ret
.ct_misc:
    mov eax, gpabi.SQTT_TOK_MISC
    mov edx, 24 | (7 << 8) | (16 << 16)
    ret
.ct_reg_init:
    mov eax, gpabi.SQTT_TOK_REG_INIT
    mov edx, 64 | (7 << 8) | (10 << 16)
    ret

// _sqtt_map_einst(edi=einst_code 0..127) -> eax=SQTT_CAT_*, edx=base_cycles
// Exact GFX10 EINST mapping from ROCm/rocm-systems gfx10wave.cpp
_sqtt_map_einst:
    mov edx, 1
    cmp edi, 0                      // salu
    je .me_salu
    cmp edi, 1                      // smem_rd
    je .me_smem
    cmp edi, 2                      // smem_wr
    je .me_smem
    cmp edi, 5                      // branch_taken(3), branch_not_taken(4), jump(5)
    jbe .me_branch
    cmp edi, 6                      // trap
    je .me_msg
    cmp edi, 7                      // salu_no_exec
    je .me_salu
    cmp edi, 9                      // fatal_halt(8), message(9)
    jbe .me_msg
    cmp edi, 18                     // valu_1..vinterp (10..18)
    jbe .me_valu
    cmp edi, 19                     // barrier
    je .me_immed
    cmp edi, 21                     // expreq_gds(20), expreq_gfx(21)
    jbe .me_export
    cmp edi, 30
    jb .me_none
    cmp edi, 34                     // flat_rd..flat_wr_5 (30..34)
    jbe .me_flat
    cmp edi, 40                     // sgmem_rd..sgmem_wr_5 (35..40)
    jbe .me_vmem
    cmp edi, 46                     // lds_rd..lds_wr_5 (41..46)
    jbe .me_lds
    cmp edi, 78                     // buf/img rd/wr/sample (47..78)
    jbe .me_vmem
    cmp edi, 110                    // lds_dir_load(110), lds_param_load(111)
    jb .me_none
    cmp edi, 111
    jbe .me_lds
    cmp edi, 113                    // subv_loop_begin/end (112..113)
    jbe .me_salu
.me_none:
    xor eax, eax
    xor edx, edx
    ret
.me_salu:
    mov eax, gpabi.SQTT_CAT_SALU
    ret
.me_smem:
    mov eax, gpabi.SQTT_CAT_SMEM
    ret
.me_branch:
    mov eax, gpabi.SQTT_CAT_BRANCH
    ret
.me_msg:
    mov eax, gpabi.SQTT_CAT_MSG
    ret
.me_valu:
    mov eax, gpabi.SQTT_CAT_VALU
    cmp edi, 11                     // valut_4
    je .me_c4
    cmp edi, 14                     // valub_4
    je .me_c4
    cmp edi, 15                     // valub_16
    je .me_c16
    ret
.me_c4:
    mov edx, 4
    ret
.me_c16:
    mov edx, 16
    ret
.me_immed:
    mov eax, gpabi.SQTT_CAT_IMMED
    ret
.me_export:
    mov eax, gpabi.SQTT_CAT_EXPORT
    ret
.me_flat:
    mov eax, gpabi.SQTT_CAT_FLAT
    ret
.me_vmem:
    mov eax, gpabi.SQTT_CAT_VMEM
    ret
.me_lds:
    mov eax, gpabi.SQTT_CAT_LDS
    ret

// sqtt_decode_stream(rdi=SqttDecodeState*) -> rax=total_tokens_decoded
// Caller initializes buf_ptr, buf_len, shader_base_va, waves_ptr/cap, insts_ptr/cap,
// and scratch pointers (active_wave_map=i32[32], wave_stall_start=u64[32], wave_cur_pc=u64[32]).
sqtt_decode_stream:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    // Locals:
    //   [rsp+0]  = SqttDecodeState* st
    //   [rsp+8]  = bit_pos (u64)
    //   [rsp+16] = total_bits (u64)
    //   [rsp+24] = current token window (u64)
    //   [rsp+32] = tok_type (u32)
    //   [rsp+36] = tok_bit_len (u32)
    mov qword [rsp + 0], rdi
    mov rbx, rdi

    // Reset output counters in SqttDecodeState
    xor eax, eax
    mov dword [rbx + gpabi.SqttDecodeState.waves_count], eax
    mov dword [rbx + gpabi.SqttDecodeState.insts_count], eax
    mov dword [rbx + gpabi.SqttDecodeState.tt_version], eax
    mov dword [rbx + gpabi.SqttDecodeState.dropped_packets], eax
    mov qword [rbx + gpabi.SqttDecodeState.total_tokens], rax
    mov qword [rbx + gpabi.SqttDecodeState.global_time], rax
    mov qword [rbx + gpabi.SqttDecodeState.first_ts], rax
    mov qword [rbx + gpabi.SqttDecodeState.last_ts], rax
    mov qword [rbx + gpabi.SqttDecodeState.total_stalls], rax

    // Zero cat_counts[12] & simd_cur_occ[4] & simd_peak_occ[4]
    xor ecx, ecx
.sd_zcat:
    cmp ecx, 12
    jae .sd_zsimd
    mov qword [rbx + gpabi.SqttDecodeState.cat_counts + rcx*8], 0
    inc ecx
    jmp .sd_zcat
.sd_zsimd:
    xor ecx, ecx
.sd_zs2:
    cmp ecx, 4
    jae .sd_zmap
    mov dword [rbx + gpabi.SqttDecodeState.simd_cur_occ + rcx*4], 0
    mov dword [rbx + gpabi.SqttDecodeState.simd_peak_occ + rcx*4], 0
    inc ecx
    jmp .sd_zs2

.sd_zmap:
    // Initialize active_wave_map[0..31] = -1, stall_start = 0, cur_pc = shader_base_va
    mov r12, qword [rbx + gpabi.SqttDecodeState.active_wave_map]
    mov r13, qword [rbx + gpabi.SqttDecodeState.wave_stall_start]
    mov r14, qword [rbx + gpabi.SqttDecodeState.wave_cur_pc]
    mov r15, qword [rbx + gpabi.SqttDecodeState.shader_base_va]
    xor ecx, ecx
.sd_zm_lp:
    cmp ecx, 32
    jae .sd_start_loop
    test r12, r12
    jz .sd_zm_no1
    mov dword [r12 + rcx*4], -1
.sd_zm_no1:
    test r13, r13
    jz .sd_zm_no2
    mov qword [r13 + rcx*8], 0
.sd_zm_no2:
    test r14, r14
    jz .sd_zm_no3
    mov qword [r14 + rcx*8], r15
.sd_zm_no3:
    inc ecx
    jmp .sd_zm_lp

.sd_start_loop:
    mov qword [rsp + 8], 0          // bit_pos = 0
    mov rax, qword [rbx + gpabi.SqttDecodeState.buf_len]
    shl rax, 3                      // total_bits = buf_len * 8
    mov qword [rsp + 16], rax

.sd_tok_loop:
    mov rdx, qword [rsp + 8]        // bit_pos
    cmp rdx, qword [rsp + 16]
    jae .sd_done

    mov rdi, qword [rbx + gpabi.SqttDecodeState.buf_ptr]
    mov rsi, qword [rbx + gpabi.SqttDecodeState.buf_len]
    call _sqtt_read_win64
    mov qword [rsp + 24], rax       // win64

    mov rdi, rax
    call _sqtt_classify_tok         // eax=tok_type, edx=len|tb<<8|te<<16
    mov dword [rsp + 32], eax
    mov ecx, edx
    and ecx, 0xff
    mov dword [rsp + 36], ecx       // bit_len

    // Check remaining bits >= bit_len
    mov r8, qword [rsp + 8]
    add r8, rcx
    cmp r8, qword [rsp + 16]
    ja .sd_done

    // Advance bit_pos
    mov qword [rsp + 8], r8

    // Fast skip NOP
    cmp eax, gpabi.SQTT_TOK_NOP
    je .sd_tok_loop

    inc qword [rbx + gpabi.SqttDecodeState.total_tokens]

    // Update global_time from token's [time_begin..time_end)
    mov r9d, edx
    shr r9d, 8
    and r9d, 0xff                   // tb
    mov r10d, edx
    shr r10d, 16
    and r10d, 0xff                  // te
    cmp r10d, r9d
    jbe .sd_dispatch

    cmp eax, gpabi.SQTT_TOK_TIMESTAMP
    je .sd_handle_ts

    // Delta time = (win64 >> tb) & ((1 << (te - tb)) - 1)
    mov r11, qword [rsp + 24]
    mov ecx, r9d
    shr r11, cl
    mov ecx, r10d
    sub ecx, r9d
    mov r8d, 1
    shl r8, cl
    dec r8
    and r11, r8
    add qword [rbx + gpabi.SqttDecodeState.global_time], r11
    jmp .sd_dispatch

.sd_handle_ts:
    // TIMESTAMP: type = (win64 >> 14) & 3; time = win64 >> 16
    mov r11, qword [rsp + 24]
    mov r8, r11
    shr r8, 14
    and r8d, 3
    shr r11, 16
    test r8d, r8d
    jnz .sd_ts_rt
    // type == 0: absolute shader clock
    mov qword [rbx + gpabi.SqttDecodeState.global_time], r11
.sd_ts_rt:
    cmp qword [rbx + gpabi.SqttDecodeState.first_ts], 0
    jne .sd_ts_last
    mov qword [rbx + gpabi.SqttDecodeState.first_ts], r11
.sd_ts_last:
    mov qword [rbx + gpabi.SqttDecodeState.last_ts], r11
    jmp .sd_tok_loop

.sd_dispatch:
    mov eax, dword [rsp + 32]
    cmp eax, gpabi.SQTT_TOK_HEADER
    je .sd_do_header
    cmp eax, gpabi.SQTT_TOK_MISC
    je .sd_do_misc
    cmp eax, gpabi.SQTT_TOK_WAVE_START
    je .sd_do_wstart
    cmp eax, gpabi.SQTT_TOK_WAVE_START_EXT
    je .sd_do_wstart
    cmp eax, gpabi.SQTT_TOK_WAVE_END
    je .sd_do_wend
    cmp eax, gpabi.SQTT_TOK_NEW_PC
    je .sd_do_new_pc
    cmp eax, gpabi.SQTT_TOK_WAVE_READY
    je .sd_do_wave_rdy
    cmp eax, gpabi.SQTT_TOK_VALU_INST
    je .sd_do_valu
    cmp eax, gpabi.SQTT_TOK_IMM_ONE
    je .sd_do_imm_one
    cmp eax, gpabi.SQTT_TOK_IMMEDIATE
    je .sd_do_immediate
    cmp eax, gpabi.SQTT_TOK_INST
    je .sd_do_inst
    jmp .sd_tok_loop

.sd_do_header:
    // version = (win64 >> 7) & 0x3f
    mov rax, qword [rsp + 24]
    shr rax, 7
    and eax, 0x3f
    mov dword [rbx + gpabi.SqttDecodeState.tt_version], eax
    jmp .sd_tok_loop

.sd_do_misc:
    // fields = (win64 >> 16) & 0xff; bit 0 = packet_lost on gfx10
    mov rax, qword [rsp + 24]
    shr rax, 16
    test eax, 1
    jz .sd_tok_loop
    mov dword [rbx + gpabi.SqttDecodeState.dropped_packets], 1
    jmp .sd_tok_loop

.sd_do_wstart:
    // gfx10 wstart_type: sa[7], simd[9:8], wgp[12:10], wid[17:13]
    mov r11, qword [rsp + 24]
    mov r8d, r11d
    shr r8d, 7
    and r8d, 1                      // sa
    mov r9d, r11d
    shr r9d, 8
    and r9d, 3                      // simd (0..3)
    mov r10d, r11d
    shr r10d, 10
    and r10d, 7                     // wgp
    mov ecx, r11d
    shr ecx, 13
    and ecx, 0x1f                   // wid (0..31)

    // Update per-SIMD occupancy
    mov eax, dword [rbx + gpabi.SqttDecodeState.simd_cur_occ + r9*4]
    inc eax
    mov dword [rbx + gpabi.SqttDecodeState.simd_cur_occ + r9*4], eax
    cmp eax, dword [rbx + gpabi.SqttDecodeState.simd_peak_occ + r9*4]
    jbe .sd_ws_rec
    mov dword [rbx + gpabi.SqttDecodeState.simd_peak_occ + r9*4], eax

.sd_ws_rec:
    mov eax, dword [rbx + gpabi.SqttDecodeState.waves_count]
    cmp eax, dword [rbx + gpabi.SqttDecodeState.waves_cap]
    jae .sd_tok_loop
    mov r12, qword [rbx + gpabi.SqttDecodeState.waves_ptr]
    test r12, r12
    jz .sd_tok_loop

    // Record wave_idx in active_wave_map[wid]
    mov r13, qword [rbx + gpabi.SqttDecodeState.active_wave_map]
    test r13, r13
    jz .sd_ws_nomap
    mov dword [r13 + rcx*4], eax
.sd_ws_nomap:
    mov r14, qword [rbx + gpabi.SqttDecodeState.wave_stall_start]
    test r14, r14
    jz .sd_ws_nostall
    mov qword [r14 + rcx*8], 0
.sd_ws_nostall:
    mov r15, qword [rbx + gpabi.SqttDecodeState.wave_cur_pc]
    test r15, r15
    jz .sd_ws_nopc
    mov rdx, qword [rbx + gpabi.SqttDecodeState.shader_base_va]
    mov qword [r15 + rcx*8], rdx
.sd_ws_nopc:

    // Fill SqttWaveRec[eax] (64 bytes)
    mov rdx, rax
    shl rdx, 6
    add rdx, r12
    inc eax
    mov dword [rbx + gpabi.SqttDecodeState.waves_count], eax

    mov r11, qword [rbx + gpabi.SqttDecodeState.global_time]
    mov qword [rdx + gpabi.SqttWaveRec.start_cycle], r11
    mov qword [rdx + gpabi.SqttWaveRec.end_cycle], 0
    mov r11, qword [rbx + gpabi.SqttDecodeState.shader_base_va]
    mov qword [rdx + gpabi.SqttWaveRec.first_pc], r11
    mov byte [rdx + gpabi.SqttWaveRec.wgp], r10b
    mov byte [rdx + gpabi.SqttWaveRec.simd], r9b
    mov byte [rdx + gpabi.SqttWaveRec.wid], cl
    mov byte [rdx + gpabi.SqttWaveRec.sa], r8b
    mov byte [rdx + gpabi.SqttWaveRec.completed], 0
    mov dword [rdx + gpabi.SqttWaveRec.inst_count], 0
    mov dword [rdx + gpabi.SqttWaveRec.valu_count], 0
    mov dword [rdx + gpabi.SqttWaveRec.salu_count], 0
    mov dword [rdx + gpabi.SqttWaveRec.vmem_count], 0
    mov dword [rdx + gpabi.SqttWaveRec.lds_count], 0
    mov dword [rdx + gpabi.SqttWaveRec.waitcnt_count], 0
    mov qword [rdx + gpabi.SqttWaveRec.stall_cycles], 0
    jmp .sd_tok_loop

.sd_do_wend:
    // gfx10 wend_type: sa[8], simd[10:9], wgp[13:11], wid[19:15]
    mov r11, qword [rsp + 24]
    mov r9d, r11d
    shr r9d, 9
    and r9d, 3                      // simd
    mov ecx, r11d
    shr ecx, 15
    and ecx, 0x1f                   // wid

    // Decrement simd_cur_occ[simd] if > 0
    mov eax, dword [rbx + gpabi.SqttDecodeState.simd_cur_occ + r9*4]
    test eax, eax
    jz .sd_we_find
    dec eax
    mov dword [rbx + gpabi.SqttDecodeState.simd_cur_occ + r9*4], eax

.sd_we_find:
    mov r13, qword [rbx + gpabi.SqttDecodeState.active_wave_map]
    test r13, r13
    jz .sd_tok_loop
    mov eax, dword [r13 + rcx*4]
    test eax, eax
    js .sd_tok_loop
    mov dword [r13 + rcx*4], -1
    mov r12, qword [rbx + gpabi.SqttDecodeState.waves_ptr]
    test r12, r12
    jz .sd_tok_loop
    shl rax, 6
    add rax, r12
    mov r11, qword [rbx + gpabi.SqttDecodeState.global_time]
    mov qword [rax + gpabi.SqttWaveRec.end_cycle], r11
    mov byte [rax + gpabi.SqttWaveRec.completed], 1
    jmp .sd_tok_loop

.sd_do_new_pc:
    // gfx10 new_pc_type: wave[15:11], pc[61:16] (dword PC -> byte PC = pc << 2)
    mov r11, qword [rsp + 24]
    mov ecx, r11d
    shr ecx, 11
    and ecx, 0x1f                   // wid
    mov rax, r11
    shr rax, 16
    mov r8, 0x00003fffffffffff
    and rax, r8
    shl rax, 2                      // byte PC
    mov r15, qword [rbx + gpabi.SqttDecodeState.wave_cur_pc]
    test r15, r15
    jz .sd_tok_loop
    mov qword [r15 + rcx*8], rax
    // Also update wave's first_pc if it was 0
    mov r13, qword [rbx + gpabi.SqttDecodeState.active_wave_map]
    test r13, r13
    jz .sd_tok_loop
    mov edx, dword [r13 + rcx*4]
    test edx, edx
    js .sd_tok_loop
    mov r12, qword [rbx + gpabi.SqttDecodeState.waves_ptr]
    test r12, r12
    jz .sd_tok_loop
    shl rdx, 6
    add rdx, r12
    cmp qword [rdx + gpabi.SqttWaveRec.first_pc], 0
    jne .sd_tok_loop
    mov qword [rdx + gpabi.SqttWaveRec.first_pc], rax
    jmp .sd_tok_loop

.sd_do_wave_rdy:
    // gfx10 wave_ready_type: waves_mask[23:8] (16-bit mask of ready/stalled waves)
    mov r11, qword [rsp + 24]
    shr r11d, 8
    and r11d, 0xffff
    mov r14, qword [rbx + gpabi.SqttDecodeState.wave_stall_start]
    test r14, r14
    jz .sd_tok_loop
    mov r8, qword [rbx + gpabi.SqttDecodeState.global_time]
    test r8, r8
    jnz .sd_wr_t
    mov r8d, 1                      // avoid 0 sentinel
.sd_wr_t:
    xor ecx, ecx
.sd_wr_lp:
    cmp ecx, 16
    jae .sd_tok_loop
    bt r11d, ecx
    jnc .sd_wr_nxt
    cmp qword [r14 + rcx*8], 0
    jne .sd_wr_nxt
    mov qword [r14 + rcx*8], r8
.sd_wr_nxt:
    inc ecx
    jmp .sd_wr_lp

.sd_do_valu:
    // valu_inst_type: wid[11:7]
    mov r11, qword [rsp + 24]
    mov ecx, r11d
    shr ecx, 7
    and ecx, 0x1f                   // wid
    mov r8d, gpabi.SQTT_CAT_VALU    // category
    mov r9d, 1                      // base duration
    mov r10d, 10                    // einst = valu_1
    jmp .sd_record_inst

.sd_do_imm_one:
    // immed_one_type: wid[11:7] (waitcnt / barrier / s_nop)
    mov r11, qword [rsp + 24]
    mov ecx, r11d
    shr ecx, 7
    and ecx, 0x1f                   // wid
    mov r8d, gpabi.SQTT_CAT_IMMED
    mov r9d, 1
    mov r10d, 19                    // barrier/immed
    jmp .sd_record_inst

.sd_do_immediate:
    // immediate_type: waves[23:8] (16-bit mask of waves issuing waitcnt/immed)
    mov r11, qword [rsp + 24]
    shr r11d, 8
    and r11d, 0xffff
    xor ecx, ecx
.sd_imm_lp:
    cmp ecx, 16
    jae .sd_tok_loop
    bt r11d, ecx
    jnc .sd_imm_nxt
    inc qword [rbx + gpabi.SqttDecodeState.cat_counts + gpabi.SQTT_CAT_IMMED * 8]
.sd_imm_nxt:
    inc ecx
    jmp .sd_imm_lp

.sd_do_inst:
    // gfx10 inst_type: wid[12:8], inst[19:13]
    mov r11, qword [rsp + 24]
    mov ecx, r11d
    shr ecx, 8
    and ecx, 0x1f                   // wid
    mov edi, r11d
    shr edi, 13
    and edi, 0x7f                   // einst
    mov r10d, edi
    call _sqtt_map_einst            // eax=cat, edx=base_cycles
    test eax, eax
    jz .sd_tok_loop
    mov r8d, eax
    mov r9d, edx
    // fallthrough to .sd_record_inst

.sd_record_inst:
    // Inputs: ecx=wid, r8d=category, r9d=base_dur, r10d=einst
    inc qword [rbx + gpabi.SqttDecodeState.cat_counts + r8*8]

    // Compute stall_cycles if wave_stall_start[wid] != 0
    xor r12d, r12d                  // stall = 0
    mov r14, qword [rbx + gpabi.SqttDecodeState.wave_stall_start]
    test r14, r14
    jz .sd_ri_nostall
    mov rax, qword [r14 + rcx*8]
    test rax, rax
    jz .sd_ri_nostall
    mov qword [r14 + rcx*8], 0
    mov rdx, qword [rbx + gpabi.SqttDecodeState.global_time]
    cmp rdx, rax
    jbe .sd_ri_nostall
    sub rdx, rax
    mov r12, rdx                    // stall_cycles
    add qword [rbx + gpabi.SqttDecodeState.total_stalls], r12
.sd_ri_nostall:

    // Look up active wave_idx for wid
    mov r13d, -1
    mov rax, qword [rbx + gpabi.SqttDecodeState.active_wave_map]
    test rax, rax
    jz .sd_ri_nowave
    mov r13d, dword [rax + rcx*4]
    test r13d, r13d
    js .sd_ri_nowave
    mov rax, qword [rbx + gpabi.SqttDecodeState.waves_ptr]
    test rax, rax
    jz .sd_ri_nowave
    mov rdx, r13
    shl rdx, 6
    add rdx, rax
    inc dword [rdx + gpabi.SqttWaveRec.inst_count]
    add qword [rdx + gpabi.SqttWaveRec.stall_cycles], r12
    cmp r8d, gpabi.SQTT_CAT_VALU
    jne .sd_ri_c1
    inc dword [rdx + gpabi.SqttWaveRec.valu_count]
    jmp .sd_ri_nowave
.sd_ri_c1:
    cmp r8d, gpabi.SQTT_CAT_SALU
    jne .sd_ri_c2
    inc dword [rdx + gpabi.SqttWaveRec.salu_count]
    jmp .sd_ri_nowave
.sd_ri_c2:
    cmp r8d, gpabi.SQTT_CAT_VMEM
    jne .sd_ri_c3
    inc dword [rdx + gpabi.SqttWaveRec.vmem_count]
    jmp .sd_ri_nowave
.sd_ri_c3:
    cmp r8d, gpabi.SQTT_CAT_LDS
    jne .sd_ri_c4
    inc dword [rdx + gpabi.SqttWaveRec.lds_count]
    jmp .sd_ri_nowave
.sd_ri_c4:
    cmp r8d, gpabi.SQTT_CAT_IMMED
    jne .sd_ri_nowave
    inc dword [rdx + gpabi.SqttWaveRec.waitcnt_count]

.sd_ri_nowave:
    // Append SqttInstRec if insts_count < insts_cap
    mov eax, dword [rbx + gpabi.SqttDecodeState.insts_count]
    cmp eax, dword [rbx + gpabi.SqttDecodeState.insts_cap]
    jae .sd_tok_loop
    mov r15, qword [rbx + gpabi.SqttDecodeState.insts_ptr]
    test r15, r15
    jz .sd_tok_loop

    // slot = insts_ptr + eax * 48
    mov rdx, rax
    imul rdx, rdx, gpabi.SqttInstRec.SIZE
    add rdx, r15
    inc eax
    mov dword [rbx + gpabi.SqttDecodeState.insts_count], eax

    mov rax, qword [rbx + gpabi.SqttDecodeState.global_time]
    mov qword [rdx + gpabi.SqttInstRec.cycle], rax
    // PC from wave_cur_pc[wid]
    xor eax, eax
    mov r15, qword [rbx + gpabi.SqttDecodeState.wave_cur_pc]
    test r15, r15
    jz .sd_ri_pc_ok
    mov rax, qword [r15 + rcx*8]
    // Advance sequential PC estimate by 4 bytes (corrected whenever NEW_PC arrives)
    add qword [r15 + rcx*8], 4
.sd_ri_pc_ok:
    mov qword [rdx + gpabi.SqttInstRec.pc], rax
    add r9d, r12d
    mov dword [rdx + gpabi.SqttInstRec.duration], r9d
    mov dword [rdx + gpabi.SqttInstRec.stall_cycles], r12d
    mov word [rdx + gpabi.SqttInstRec.wave_idx], r13w
    mov byte [rdx + gpabi.SqttInstRec.category], r8b
    mov byte [rdx + gpabi.SqttInstRec.einst], r10b
    mov dword [rdx + gpabi.SqttInstRec.dfg_file_id], 0xffffffff
    mov dword [rdx + gpabi.SqttInstRec.dfg_line], 0
    jmp .sd_tok_loop

.sd_done:
    mov rax, qword [rbx + gpabi.SqttDecodeState.total_tokens]
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// sqtt_attrib_dfg(rdi=SqttDecodeState*, rsi=DefoggerView*, edx=shader_id) -> rax=attributed_count
// Maps each decoded SqttInstRec.pc (minus shader_base_va) to .defogger source file_id & line.
sqtt_attrib_dfg:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                    // SqttDecodeState*
    mov r12, rsi                    // DefoggerView*
    mov r13d, edx                   // shader_id
    xor r14d, r14d                  // idx = 0
    xor r15d, r15d                  // attrib_count = 0

    mov rax, qword [rbx + gpabi.SqttDecodeState.insts_ptr]
    test rax, rax
    jz .ak_done
    test r12, r12
    jz .ak_done

.ak_loop:
    cmp r14d, dword [rbx + gpabi.SqttDecodeState.insts_count]
    jae .ak_done
    mov rcx, r14
    imul rcx, rcx, gpabi.SqttInstRec.SIZE
    add rcx, qword [rbx + gpabi.SqttDecodeState.insts_ptr]
    mov rdx, qword [rcx + gpabi.SqttInstRec.pc]
    mov rax, qword [rbx + gpabi.SqttDecodeState.shader_base_va]
    cmp rdx, rax
    jb .ak_next
    sub rdx, rax                    // byte_off within shader blob

    push rcx
    mov rdi, r12
    mov esi, r13d
    // edx = byte_off
    call sidecar.gpu_addr_to_origin    // rax = DefoggerShaderRange* or 0
    pop rcx
    test rax, rax
    jz .ak_next
    mov edx, dword [rax + sidecar.SHRNG_FILE_ID]
    mov r8d, dword [rax + sidecar.SHRNG_LINE]
    mov dword [rcx + gpabi.SqttInstRec.dfg_file_id], edx
    mov dword [rcx + gpabi.SqttInstRec.dfg_line], r8d
    test r8d, r8d
    jz .ak_next
    inc r15d

.ak_next:
    inc r14d
    jmp .ak_loop

.ak_done:
    mov eax, r15d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
