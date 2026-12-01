// tools/kdb/capture/gpuperf/pm4_emit.asm — Layer 1: Freestanding AMD GFX10.3 PM4 Builders
// for Performance Counters, SQTT (Thread Trace), SPM (Streaming Perf Monitor) & Counter Math.
// Zero OS calls; operates purely on caller-owned AmdPm4Stream and memory buffers.
// Citations:
//   - Mesa 26.x src/amd/common/ac_sqtt.c (ac_sqtt_emit_start/stop/wait)
//   - Mesa 26.x src/amd/common/ac_spm.c (ac_emit_spm_setup/start/stop)
//   - Mesa 26.x src/amd/vulkan/radv_perfcounter.c & src/amd/common/ac_perfcounter_gfx10.c

import "../../../../std/gpu/amd/pm4.asm" as apm4
import "../../../../std/gpu/amd/pm4_regs.asm" as apm4r
import "../../descriptions/amd_perf_regs.asm" as apreg
import "abi.asm" as gpabi

if_arch x86
    bits 64
end

if_arch x86_64
    contract _gp_emit_dw
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _gp_emit_copy_data
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _gp_emit_wait_reg_mem
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract gpuperf_pm4_counters_begin
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract gpuperf_pm4_counters_end
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract gpuperf_pm4_sqtt_start
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract gpuperf_pm4_sqtt_stop
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract gpuperf_pm4_spm_start
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
    contract gpuperf_pm4_spm_stop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end
    contract gpuperf_compute_metrics
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, r8..r11, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
// Counter readback table: 13 LO register byte offsets for GPUPERF_SLOT_0..12
gp_slot_lo_regs:
    dword apreg.GRBM_PERFCOUNTER0_LO
    dword apreg.SQ_PERFCOUNTER0_LO
    dword apreg.SQ_PERFCOUNTER1_LO
    dword apreg.SQ_PERFCOUNTER2_LO
    dword apreg.SQ_PERFCOUNTER3_LO
    dword apreg.TCP_PERFCOUNTER0_LO
    dword apreg.TCP_PERFCOUNTER1_LO
    dword apreg.GL1C_PERFCOUNTER0_LO
    dword apreg.GL1C_PERFCOUNTER1_LO
    dword apreg.GL2C_PERFCOUNTER0_LO
    dword apreg.GL2C_PERFCOUNTER1_LO
    dword apreg.TA_PERFCOUNTER0_LO
    dword apreg.SPI_PERFCOUNTER0_LO
end

region text, align=16
if_arch x86_64

// _gp_emit_dw(rdi=AmdPm4Stream*, esi=u32 dw) -> rax=0 ok, -1 full
_gp_emit_dw:
    mov rcx, qword [rdi + apm4.AmdPm4Stream.dwords]
    cmp rcx, qword [rdi + apm4.AmdPm4Stream.cap]
    jae .full
    mov rdx, qword [rdi + apm4.AmdPm4Stream.base]
    mov dword [rdx + rcx*4], esi
    inc rcx
    mov qword [rdi + apm4.AmdPm4Stream.dwords], rcx
    xor eax, eax
    ret
.full:
    mov rax, -1
    ret

// _gp_emit_copy_data(rdi=stream*, esi=ctrl, rdx=src64, rcx=dst64, r8d=reserved) -> rax=0 ok, -1 full
// Emits 6-dword PKT3_COPY_DATA (count=4)
_gp_emit_copy_data:
    mov r9, qword [rdi + apm4.AmdPm4Stream.dwords]
    lea r10, [r9 + 6]
    cmp r10, qword [rdi + apm4.AmdPm4Stream.cap]
    ja .cd_full
    mov r10, qword [rdi + apm4.AmdPm4Stream.base]
    // PKT3(PKT3_COPY_DATA=0x40, count=4) = 0xc0044000
    mov dword [r10 + r9*4 + 0], 0xc0044000
    mov dword [r10 + r9*4 + 4], esi
    mov dword [r10 + r9*4 + 8], edx
    mov rax, rdx
    shr rax, 32
    mov dword [r10 + r9*4 + 12], eax
    mov dword [r10 + r9*4 + 16], ecx
    mov rax, rcx
    shr rax, 32
    mov dword [r10 + r9*4 + 20], eax
    add r9, 6
    mov qword [rdi + apm4.AmdPm4Stream.dwords], r9
    xor eax, eax
    ret
.cd_full:
    mov rax, -1
    ret

// _gp_emit_wait_reg_mem(rdi=stream*, esi=func, edx=reg_byte_off, ecx=ref, r8d=mask) -> rax=0 ok, -1 full
// Emits 7-dword PKT3_WAIT_REG_MEM (count=5) polling reg_byte_off>>2
_gp_emit_wait_reg_mem:
    mov r9, qword [rdi + apm4.AmdPm4Stream.dwords]
    lea r10, [r9 + 7]
    cmp r10, qword [rdi + apm4.AmdPm4Stream.cap]
    ja .wr_full
    mov r10, qword [rdi + apm4.AmdPm4Stream.base]
    // PKT3(PKT3_WAIT_REG_MEM=0x3c, count=5) = 0xc0053c00
    mov dword [r10 + r9*4 + 0], 0xc0053c00
    mov dword [r10 + r9*4 + 4], esi
    mov eax, edx
    shr eax, 2
    mov dword [r10 + r9*4 + 8], eax
    mov dword [r10 + r9*4 + 12], 0
    mov dword [r10 + r9*4 + 16], ecx
    mov dword [r10 + r9*4 + 20], r8d
    mov dword [r10 + r9*4 + 24], 4          // poll interval
    add r9, 7
    mov qword [rdi + apm4.AmdPm4Stream.dwords], r9
    xor eax, eax
    ret
.wr_full:
    mov rax, -1
    ret

// gpuperf_pm4_counters_begin(rdi=AmdPm4Stream*, rsi=sample_buf_va, edx=is_compute) -> rax=0 ok, -1 err
// Programs all 13 GFX10.3 perf counters (GRBM, SQ, TCP, GL1C, GL2C, TA, SPI), enables counting,
// and writes ts_begin to sample_buf_va + GpuPerfCounterBuf.ts_begin (104).
gpuperf_pm4_counters_begin:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx

    // Broadcast all SE/SA/instances
    mov rdi, rbx
    mov esi, apreg.GRBM_GFX_INDEX
    mov edx, gpabi.GRBM_GFX_INDEX_BROADCAST
    call apm4.amd_pm4_emit_set_uconfig_reg1
    test rax, rax
    js .cb_fail

    // Disable & reset perfmon
    mov rdi, rbx
    mov esi, apreg.CP_PERFMON_CNTL
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1
    test rax, rax
    js .cb_fail

    // GRBM_PERFCOUNTER0_SELECT = GUI_ACTIVE (2)
    mov rdi, rbx
    mov esi, apreg.GRBM_PERFCOUNTER0_SELECT
    mov edx, gpabi.GRBM_SEL_GUI_ACTIVE
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // SQ_PERFCOUNTER_CTRL = all shader stages (0x7f)
    mov rdi, rbx
    mov esi, apreg.SQ_PERFCOUNTER_CTRL
    mov edx, 0x7f
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // SQ_PERFCOUNTER0..3: WAVES, VALU, SALU, VMEM_LOAD
    mov rdi, rbx
    mov esi, apreg.SQ_PERFCOUNTER0_SELECT
    mov edx, gpabi.SQ_SEL_WAVES
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.SQ_PERFCOUNTER1_SELECT
    mov edx, gpabi.SQ_SEL_INSTS_VALU
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.SQ_PERFCOUNTER2_SELECT
    mov edx, gpabi.SQ_SEL_INSTS_SALU
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.SQ_PERFCOUNTER3_SELECT
    mov edx, gpabi.SQ_SEL_INSTS_FLAT
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // TCP (L0): REQ, REQ_MISS
    mov rdi, rbx
    mov esi, apreg.TCP_PERFCOUNTER0_SELECT
    mov edx, gpabi.TCP_SEL_REQ
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.TCP_PERFCOUNTER1_SELECT
    mov edx, gpabi.TCP_SEL_REQ_MISS
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // GL1C (L1): REQ, REQ_MISS
    mov rdi, rbx
    mov esi, apreg.GL1C_PERFCOUNTER0_SELECT
    mov edx, gpabi.GL1C_SEL_REQ
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.GL1C_PERFCOUNTER1_SELECT
    mov edx, gpabi.GL1C_SEL_REQ_MISS
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // GL2C (L2 / TCC): REQ, MISS_GFX103
    mov rdi, rbx
    mov esi, apreg.GL2C_PERFCOUNTER0_SELECT
    mov edx, gpabi.GL2C_SEL_REQ
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.GL2C_PERFCOUNTER1_SELECT
    mov edx, gpabi.GL2C_SEL_MISS_GFX103
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // TA & SPI
    mov rdi, rbx
    mov esi, apreg.TA_PERFCOUNTER0_SELECT
    mov edx, gpabi.TA_SEL_TA_BUSY
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.SPI_PERFCOUNTER0_SELECT
    mov edx, gpabi.SPI_SEL_CSN_BUSY
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // Enable windowed compute perf counters (COMPUTE_PERFCOUNT_ENABLE = 1)
    mov rdi, rbx
    mov esi, apreg.COMPUTE_PERFCOUNT_ENABLE
    mov edx, 1
    mov ecx, r13d
    call apm4.amd_pm4_emit_set_sh_reg1
    test r13d, r13d
    jnz .cb_start_cp
    // On GFX queue, also emit PERFCOUNTER_START event
    mov rdi, rbx
    mov esi, gpabi.PM4_EV_PERFCOUNTER_START
    xor edx, edx
    xor ecx, ecx
    call apm4.amd_pm4_emit_event_write

.cb_start_cp:
    // CP_PERFMON_CNTL = START_COUNTING (1)
    mov rdi, rbx
    mov esi, apreg.CP_PERFMON_CNTL
    mov edx, gpabi.CP_PERFMON_START
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // Record begin GPU timestamp at sample_buf_va + 104
    mov rdi, rbx
    mov esi, 0x00200528                     // BOTTOM_OF_PIPE_TS | EVENT_INDEX=5 | GL2_WB
    mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP
    lea rcx, [r12 + gpabi.GpuPerfCounterBuf.ts_begin]
    xor r8d, r8d
    xor r9d, r9d
    call apm4.amd_pm4_emit_release_mem
    test rax, rax
    js .cb_fail

    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.cb_fail:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_pm4_counters_end(rdi=AmdPm4Stream*, rsi=sample_buf_va, edx=is_compute) -> rax=0 ok, -1 err
// Flushes CS, samples & stops counters, reads all 13 64-bit counters via COPY_DATA(PERF->TC_L2),
// restores perfmon state, and writes ts_end to sample_buf_va + 112.
gpuperf_pm4_counters_end:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx

    // CS_PARTIAL_FLUSH (event 0x07, index 4)
    mov rdi, rbx
    mov esi, 0x07
    mov edx, 4
    xor ecx, ecx
    call apm4.amd_pm4_emit_event_write

    // Sample counters
    mov rdi, rbx
    mov esi, gpabi.PM4_EV_PERFCOUNTER_SAMPLE
    xor edx, edx
    xor ecx, ecx
    call apm4.amd_pm4_emit_event_write

    // Stop counting & enable sample latch
    mov rdi, rbx
    mov esi, apreg.CP_PERFMON_CNTL
    mov edx, gpabi.CP_PERFMON_STOP_SAMPLE
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // Read all 13 64-bit counter registers via COPY_DATA(SRC=PERF, DST=TC_L2, COUNT_64, WR_CONFIRM)
    xor r14d, r14d
    lea r15, [rel gp_slot_lo_regs]
.ce_loop:
    cmp r14d, gpabi.GPUPERF_SLOT_COUNT
    jae .ce_done_reads
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_PERF | (gpabi.PM4_COPY_DATA_DST_TC_L2 << 8) | gpabi.PM4_COPY_DATA_COUNT_64 | gpabi.PM4_COPY_DATA_WR_CONFIRM
    mov edx, dword [r15 + r14*4]
    shr edx, 2
    lea rcx, [r12 + r14*8]
    xor r8d, r8d
    call _gp_emit_copy_data
    test rax, rax
    js .ce_fail
    inc r14d
    jmp .ce_loop

.ce_done_reads:
    // Disable compute perf counters
    mov rdi, rbx
    mov esi, apreg.COMPUTE_PERFCOUNT_ENABLE
    xor edx, edx
    mov ecx, r13d
    call apm4.amd_pm4_emit_set_sh_reg1

    // Reset CP_PERFMON_CNTL
    mov rdi, rbx
    mov esi, apreg.CP_PERFMON_CNTL
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // Write end GPU timestamp at sample_buf_va + 112
    mov rdi, rbx
    mov esi, 0x00200528
    mov edx, apm4r.EOP_DATA_SEL_TIMESTAMP
    lea rcx, [r12 + gpabi.GpuPerfCounterBuf.ts_end]
    xor r8d, r8d
    xor r9d, r9d
    call apm4.amd_pm4_emit_release_mem
    test rax, rax
    js .ce_fail

    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ce_fail:
    mov rax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_pm4_sqtt_start(rdi=AmdPm4Stream*, rsi=sqtt_data_va, edx=sqtt_buf_bytes, ecx=wgp_sel, r8d=is_compute) -> rax
// Ports Mesa 26.x src/amd/common/ac_sqtt.c:ac_sqtt_emit_start + radv_begin_sqtt for GFX10.3.
gpuperf_pm4_sqtt_start:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                    // stream
    mov r12, rsi                    // sqtt_data_va
    mov r13d, edx                   // sqtt_buf_bytes
    mov r14d, ecx                   // wgp_sel
    mov r15d, r8d                   // is_compute

    // 1. Inhibit clockgating (RLC_PERFMON_CLK_CNTL = 1)
    mov rdi, rbx
    mov esi, apreg.RLC_PERFMON_CLK_CNTL
    mov edx, 1
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // 2. Enable SQG top/bop events (SPI_CONFIG_CNTL)
    mov rdi, rbx
    mov esi, apreg.SPI_CONFIG_CNTL
    mov edx, gpabi.SPI_CONFIG_CNTL_SQTT_ON
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // 3. Select SE0, SA0, instance broadcast
    mov rdi, rbx
    mov esi, apreg.GRBM_GFX_INDEX
    mov edx, 0x40000000             // INSTANCE_BROADCAST_WRITES=1, SE=0, SA=0
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // 4. Program SQ_THREAD_TRACE_BUF0_SIZE (0x8d04) via COPY_DATA(IMM->PERF)
    //    value = ((shifted_size & 0x3fffff) << 8) | ((shifted_va >> 32) & 0xf)
    mov rax, r12
    shr rax, 44                     // (va >> 12) >> 32
    and eax, 0xf
    mov edx, r13d
    shr edx, 12
    and edx, 0x3fffff
    shl edx, 8
    or edx, eax
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_IMM | (gpabi.PM4_COPY_DATA_DST_PERF << 8)
    mov ecx, apreg.SQ_THREAD_TRACE_BUF0_SIZE >> 2
    xor r8d, r8d
    call _gp_emit_copy_data
    test rax, rax
    js .ss_fail

    // 5. Program SQ_THREAD_TRACE_BUF0_BASE (0x8d00) = va >> 12
    mov rdx, r12
    shr rdx, 12
    mov edx, edx
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_IMM | (gpabi.PM4_COPY_DATA_DST_PERF << 8)
    mov ecx, apreg.SQ_THREAD_TRACE_BUF0_BASE >> 2
    xor r8d, r8d
    call _gp_emit_copy_data

    // 6. Program SQ_THREAD_TRACE_MASK (0x8d14): WTYPE=0x7f<<10 | SA=0 | WGP=wgp_sel<<4 | SIMD=0
    mov edx, r14d
    and edx, 0xf
    shl edx, 4
    or edx, (0x7f << 10)
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_IMM | (gpabi.PM4_COPY_DATA_DST_PERF << 8)
    mov ecx, apreg.SQ_THREAD_TRACE_MASK >> 2
    xor r8d, r8d
    call _gp_emit_copy_data

    // 7. Program SQ_THREAD_TRACE_TOKEN_MASK (0x8d18)
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_IMM | (gpabi.PM4_COPY_DATA_DST_PERF << 8)
    mov edx, gpabi.SQTT_GFX103_TOKEN_MASK_INST
    mov ecx, apreg.SQ_THREAD_TRACE_TOKEN_MASK >> 2
    xor r8d, r8d
    call _gp_emit_copy_data

    // 8. Program SQ_THREAD_TRACE_CTRL (0x8d1c) = ON (must be last)
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_IMM | (gpabi.PM4_COPY_DATA_DST_PERF << 8)
    mov edx, gpabi.SQTT_GFX103_CTRL_ON
    mov ecx, apreg.SQ_THREAD_TRACE_CTRL >> 2
    xor r8d, r8d
    call _gp_emit_copy_data

    // 9. Restore global broadcast
    mov rdi, rbx
    mov esi, apreg.GRBM_GFX_INDEX
    mov edx, gpabi.GRBM_GFX_INDEX_BROADCAST
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // 10. Start thread trace (COMPUTE_THREAD_TRACE_ENABLE or EVENT_WRITE THREAD_TRACE_START)
    test r15d, r15d
    jz .ss_gfx_start
    mov rdi, rbx
    mov esi, apreg.COMPUTE_THREAD_TRACE_ENABLE
    mov edx, 1
    mov ecx, 1
    call apm4.amd_pm4_emit_set_sh_reg1
    jmp .ss_ok
.ss_gfx_start:
    mov rdi, rbx
    mov esi, gpabi.PM4_EV_THREAD_TRACE_START
    xor edx, edx
    xor ecx, ecx
    call apm4.amd_pm4_emit_event_write
.ss_ok:
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ss_fail:
    mov rax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_pm4_sqtt_stop(rdi=AmdPm4Stream*, rsi=info_va, edx=is_compute) -> rax
// Ports Mesa 26.x src/amd/common/ac_sqtt.c:ac_sqtt_emit_stop + ac_sqtt_emit_wait for GFX10.3.
// Copies WPTR, STATUS, DROPPED_CNTR to info_va + 0, +4, +8.
gpuperf_pm4_sqtt_stop:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx

    // 1. Stop thread trace
    test r13d, r13d
    jz .st_gfx_stop
    mov rdi, rbx
    mov esi, apreg.COMPUTE_THREAD_TRACE_ENABLE
    xor edx, edx
    mov ecx, 1
    call apm4.amd_pm4_emit_set_sh_reg1
    jmp .st_finish_ev
.st_gfx_stop:
    mov rdi, rbx
    mov esi, gpabi.PM4_EV_THREAD_TRACE_STOP
    xor edx, edx
    xor ecx, ecx
    call apm4.amd_pm4_emit_event_write

.st_finish_ev:
    // 2. Emit THREAD_TRACE_FINISH (0x37)
    mov rdi, rbx
    mov esi, gpabi.PM4_EV_THREAD_TRACE_FINISH
    xor edx, edx
    xor ecx, ecx
    call apm4.amd_pm4_emit_event_write

    // 3. Select SE0, SA0, instance broadcast
    mov rdi, rbx
    mov esi, apreg.GRBM_GFX_INDEX
    mov edx, 0x40000000
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // 4. Disable CTRL mode
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_IMM | (gpabi.PM4_COPY_DATA_DST_PERF << 8)
    mov edx, gpabi.SQTT_GFX103_CTRL_OFF
    mov ecx, apreg.SQ_THREAD_TRACE_CTRL >> 2
    xor r8d, r8d
    call _gp_emit_copy_data

    // 5. WAIT_REG_MEM until SQ_THREAD_TRACE_STATUS.BUSY (bit 25) == 0
    mov rdi, rbx
    mov esi, gpabi.PM4_WAIT_REG_MEM_EQ
    mov edx, apreg.SQ_THREAD_TRACE_STATUS
    xor ecx, ecx
    mov r8d, apreg.SQ_THREAD_TRACE_STATUS_BUSY_MASK
    call _gp_emit_wait_reg_mem
    test rax, rax
    js .st_fail

    // 6. Copy WPTR, STATUS, DROPPED_CNTR to info_va + 0/4/8
    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_PERF | (gpabi.PM4_COPY_DATA_DST_TC_L2 << 8) | gpabi.PM4_COPY_DATA_WR_CONFIRM
    mov edx, apreg.SQ_THREAD_TRACE_WPTR >> 2
    mov rcx, r12
    xor r8d, r8d
    call _gp_emit_copy_data

    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_PERF | (gpabi.PM4_COPY_DATA_DST_TC_L2 << 8) | gpabi.PM4_COPY_DATA_WR_CONFIRM
    mov edx, apreg.SQ_THREAD_TRACE_STATUS >> 2
    lea rcx, [r12 + 4]
    xor r8d, r8d
    call _gp_emit_copy_data

    mov rdi, rbx
    mov esi, gpabi.PM4_COPY_DATA_SRC_PERF | (gpabi.PM4_COPY_DATA_DST_TC_L2 << 8) | gpabi.PM4_COPY_DATA_WR_CONFIRM
    mov edx, apreg.SQ_THREAD_TRACE_DROPPED_CNTR >> 2
    lea rcx, [r12 + 8]
    xor r8d, r8d
    call _gp_emit_copy_data

    // 7. Restore broadcast, clockgating & SPI_CONFIG_CNTL
    mov rdi, rbx
    mov esi, apreg.GRBM_GFX_INDEX
    mov edx, gpabi.GRBM_GFX_INDEX_BROADCAST
    call apm4.amd_pm4_emit_set_uconfig_reg1

    mov rdi, rbx
    mov esi, apreg.SPI_CONFIG_CNTL
    mov edx, gpabi.SPI_CONFIG_CNTL_SQTT_OFF
    call apm4.amd_pm4_emit_set_uconfig_reg1

    mov rdi, rbx
    mov esi, apreg.RLC_PERFMON_CLK_CNTL
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1

    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.st_fail:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_pm4_spm_start(rdi=AmdPm4Stream*, rsi=spm_ring_va, edx=spm_ring_bytes, ecx=sample_interval, r8d=is_compute) -> rax
// Ports Mesa 26.x src/amd/common/ac_spm.c:ac_emit_spm_setup + ac_emit_spm_start for GFX10.3.
// Programs 1 global muxsel line (32 bytes/sample): 64-bit GPU timestamp + 12x 16-bit counter slots.
gpuperf_pm4_spm_start:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx
    mov r14d, ecx
    mov r15d, r8d

    // Inhibit clockgating (do not reset discrete PERFMON_STATE if already counting)
    mov rdi, rbx
    mov esi, apreg.RLC_PERFMON_CLK_CNTL
    mov edx, 1
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // RLC_SPM_PERFMON_CNTL = (interval << 16) | ring_mode(0)
    mov edx, r14d
    shl edx, 16
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_CNTL
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // RING_BASE_LO, RING_BASE_HI, RING_SIZE
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_RING_BASE_LO
    mov edx, r12d
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_RING_BASE_HI
    mov rax, r12
    shr rax, 32
    and eax, 0xffff
    mov edx, eax
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_RING_SIZE
    mov edx, r13d
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // ACCUM_MODE=0, SEGMENT_SIZE=0, SE3TO0=0, GLB_SEGMENT_SIZE=(total=1 | global=1<<8)
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_ACCUM_MODE
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_SEGMENT_SIZE
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_SE3TO0_SEGMENT_SIZE
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_PERFMON_GLB_SEGMENT_SIZE
    mov edx, 0x0101
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // Upload 1 global muxsel line (8 dwords) via WRITE_DATA(NO_INCR) to RLC_SPM_GLOBAL_MUXSEL_DATA
    mov rdi, rbx
    mov esi, apreg.GRBM_GFX_INDEX
    mov edx, gpabi.GRBM_GFX_INDEX_BROADCAST
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_GLOBAL_MUXSEL_ADDR
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1

    // PKT3(WRITE_DATA=0x37, count=2+8=10) = 0xc00a3700
    mov rdi, rbx
    mov esi, 0xc00a3700
    call _gp_emit_dw
    test rax, rax
    js .spm_fail
    // ctrl: DST_SEL=0 (REG), ADDR_INCR=1<<16 (NO_INCR), WR_CONFIRM=1<<20
    mov rdi, rbx
    mov esi, 0x00110000
    call _gp_emit_dw
    mov rdi, rbx
    mov esi, apreg.RLC_SPM_GLOBAL_MUXSEL_DATA >> 2
    call _gp_emit_dw
    mov rdi, rbx
    xor esi, esi
    call _gp_emit_dw
    // 4x 0xf0f0 = 64-bit global timestamp in dwords 0..1
    mov rdi, rbx
    mov esi, 0xf0f0f0f0
    call _gp_emit_dw
    mov rdi, rbx
    mov esi, 0xf0f0f0f0
    call _gp_emit_dw
    // Remaining 6 dwords = 0 (unused muxsel slots)
    mov r14d, 6
.spm_z:
    mov rdi, rbx
    xor esi, esi
    call _gp_emit_dw
    dec r14d
    jnz .spm_z

    // Start SPM: CP_PERFMON_CNTL = PERFMON_START(1) | SPM_START(1 << 4)
    mov rdi, rbx
    mov esi, apreg.CP_PERFMON_CNTL
    mov edx, gpabi.CP_PERFMON_START | (1 << 4)
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.COMPUTE_PERFCOUNT_ENABLE
    mov edx, 1
    mov ecx, r15d
    call apm4.amd_pm4_emit_set_sh_reg1

    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.spm_fail:
    mov rax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpuperf_pm4_spm_stop(rdi=AmdPm4Stream*, esi=is_compute) -> rax
gpuperf_pm4_spm_stop:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi

    mov rdi, rbx
    mov esi, apreg.COMPUTE_PERFCOUNT_ENABLE
    xor edx, edx
    mov ecx, r12d
    call apm4.amd_pm4_emit_set_sh_reg1
    mov rdi, rbx
    mov esi, apreg.CP_PERFMON_CNTL
    mov edx, gpabi.CP_PERFMON_START | (2 << 4) // keep discrete counting, SPM_STOP
    call apm4.amd_pm4_emit_set_uconfig_reg1
    mov rdi, rbx
    mov esi, apreg.RLC_PERFMON_CLK_CNTL
    xor edx, edx
    call apm4.amd_pm4_emit_set_uconfig_reg1

    xor eax, eax
    pop r12
    pop rbx
    ret

// gpuperf_compute_metrics(rdi=GpuPerfCounterBuf*, rsi=GpuPerfMetrics*, edx=evidence_class)
// Pure integer fixed-point counter math: cache hit ratios (0..1000 = 0.0%..100.0%),
// duration_ns (100 MHz -> *10), VALU/VMEM ratio, and qualitative bound classification.
gpuperf_compute_metrics:
    mov dword [rsi + gpabi.GpuPerfMetrics.evidence_class], edx

    // Basic counters
    mov rax, qword [rdi + gpabi.GPUPERF_SLOT_GRBM_ACTIVE * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.gpu_cycles], rax
    mov rax, qword [rdi + gpabi.GPUPERF_SLOT_SQ_WAVES * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.waves], rax
    mov r8, qword [rdi + gpabi.GPUPERF_SLOT_SQ_VALU * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.valu_insts], r8
    mov rax, qword [rdi + gpabi.GPUPERF_SLOT_SQ_SALU * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.salu_insts], rax
    mov r9, qword [rdi + gpabi.GPUPERF_SLOT_SQ_VMEM_LD * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.vmem_insts], r9

    // Duration in ns: (ts_end - ts_begin) * 10 (100 MHz GPU counter)
    mov rax, qword [rdi + gpabi.GpuPerfCounterBuf.ts_end]
    mov rcx, qword [rdi + gpabi.GpuPerfCounterBuf.ts_begin]
    cmp rax, rcx
    jb .cm_dur_zero
    sub rax, rcx
    imul rax, rax, 10
    jmp .cm_dur_store
.cm_dur_zero:
    xor eax, eax
.cm_dur_store:
    mov qword [rsi + gpabi.GpuPerfMetrics.duration_ns], rax

    // L0 (TCP) hit rate: ((req - min(miss, req)) * 1000) / req
    mov r10, qword [rdi + gpabi.GPUPERF_SLOT_TCP_REQ * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.l0_req], r10
    mov r11, qword [rdi + gpabi.GPUPERF_SLOT_TCP_MISS * 8]
    xor eax, eax
    test r10, r10
    jz .cm_l0_done
    cmp r11, r10
    cmova r11, r10
    mov rax, r10
    sub rax, r11
    imul rax, rax, 1000
    xor edx, edx
    div r10
.cm_l0_done:
    mov dword [rsi + gpabi.GpuPerfMetrics.l0_hit_x10], eax

    // L1 (GL1C) hit rate
    mov r10, qword [rdi + gpabi.GPUPERF_SLOT_GL1C_REQ * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.l1_req], r10
    mov r11, qword [rdi + gpabi.GPUPERF_SLOT_GL1C_MISS * 8]
    xor eax, eax
    test r10, r10
    jz .cm_l1_done
    cmp r11, r10
    cmova r11, r10
    mov rax, r10
    sub rax, r11
    imul rax, rax, 1000
    xor edx, edx
    div r10
.cm_l1_done:
    mov dword [rsi + gpabi.GpuPerfMetrics.l1_hit_x10], eax

    // L2 (GL2C) hit rate
    mov r10, qword [rdi + gpabi.GPUPERF_SLOT_GL2C_REQ * 8]
    mov qword [rsi + gpabi.GpuPerfMetrics.l2_req], r10
    mov r11, qword [rdi + gpabi.GPUPERF_SLOT_GL2C_MISS * 8]
    xor eax, eax
    test r10, r10
    jz .cm_l2_done
    cmp r11, r10
    cmova r11, r10
    mov rax, r10
    sub rax, r11
    imul rax, rax, 1000
    xor edx, edx
    div r10
.cm_l2_done:
    mov dword [rsi + gpabi.GpuPerfMetrics.l2_hit_x10], eax

    // valu_to_mem_x10 = (valu_insts * 10) / max(1, vmem_insts)
    mov rcx, r9
    test rcx, rcx
    jnz .cm_have_vmem
    mov ecx, 1
.cm_have_vmem:
    mov rax, r8
    imul rax, rax, 10
    xor edx, edx
    div rcx
    mov dword [rsi + gpabi.GpuPerfMetrics.valu_to_mem_x10], eax

    // Qualitative bottleneck classification:
    //   if valu == 0 && vmem == 0 && l2_req == 0 -> IDLE
    //   else if valu >= 8 * max(1, vmem) && l0_req < valu -> ALU-bound
    //   else if vmem > 0 && (valu < 4 * vmem || l2_req >= valu) -> MEM-bound
    //   else -> BALANCED
    xor ecx, ecx
    mov r10, r8
    or r10, r9
    or r10, qword [rsi + gpabi.GpuPerfMetrics.l2_req]
    jz .cm_store_bound

    // Check MEM-bound first if TA (texture/memory address unit) is busy >= 50% of active GPU cycles
    mov r10, qword [rdi + gpabi.GPUPERF_SLOT_TA_BUSY * 8]
    shl r10, 1
    mov r11, qword [rsi + gpabi.GpuPerfMetrics.gpu_cycles]
    test r11, r11
    jz .cm_chk_ratio
    cmp r10, r11
    jae .cm_mem
.cm_chk_ratio:
    // Check ALU-bound: valu_to_mem_x10 >= 80 (8.0x VALU per VMEM)
    cmp eax, 80
    jae .cm_alu
    // Check MEM-bound: valu_to_mem_x10 <= 40 (<= 4.0x VALU per VMEM) or l2_req > valu
    cmp eax, 40
    jbe .cm_mem
    mov r10, qword [rsi + gpabi.GpuPerfMetrics.l2_req]
    cmp r10, r8
    ja .cm_mem
    mov ecx, gpabi.GPUPERF_BOUND_BALANCED
    jmp .cm_store_bound
.cm_alu:
    mov ecx, gpabi.GPUPERF_BOUND_ALU
    jmp .cm_store_bound
.cm_mem:
    mov ecx, gpabi.GPUPERF_BOUND_MEM
.cm_store_bound:
    mov dword [rsi + gpabi.GpuPerfMetrics.bound_class], ecx
    ret
end
end
