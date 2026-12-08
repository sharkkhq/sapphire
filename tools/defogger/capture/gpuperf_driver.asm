// tools/defogger/capture/gpuperf_driver.asm — Standalone freestanding `defogger-gpuperf` ELF64 driver
// Pure Kyogre x86-64 assembly — zero libc, zero external runtime dependencies.
// Usage:
//   defogger-gpuperf stat|record|report|export [opts...]
//   defogger-gpuperf decode-sqtt <sqtt.bin> [--defogger <file.defogger>] [--shader-id N] [--shader-base 0x...]
//   defogger-gpuperf decode-spm <spm.bin> [--sample-size 32]
//   defogger-gpuperf bench --mode alu|mem [--dev /dev/dri/renderD128] [--pstate standard|peak|none]
//                    [--sqtt] [--spm] [-o <out.ktr>] [--dump-sqtt <sqtt.bin>] [--dump-spm <spm.bin>]
//   defogger-gpuperf audit [--dev /dev/dri/renderD128]
//   defogger-gpuperf selftest

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha
import "std/os/linux.asm" as linux
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/compute.asm" as acs
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as io
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/core/effects.asm" as eff
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as wr
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/linux_io.asm" as lio
import "defogger/export/perfetto.asm" as pf
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/decode/pm4.asm" as pm4dec
import "defogger/capture/gpuperf/abi.asm" as gpabi
import "defogger/capture/gpuperf/pm4_emit.asm" as gppm4
import "defogger/capture/gpuperf/sqtt_dec.asm" as sqtt
import "defogger/capture/gpuperf/spm_dec.asm" as spm
import "defogger/capture/gpuperf/ktr_emit.asm" as gpktr
import "defogger/capture/gpuperf/guard.asm" as gpguard
import "defogger/capture/gpuperf/live.asm" as gplive
import "defogger/capture/gpuperf/report.asm" as gprep
import "defogger/capture/gpuperf/commands.asm" as gpcmds
import "defogger/capture/gpuperf/rgp_fmt.asm" as rgpf
import "defogger/capture/gpuperf/rgp_writer.asm" as rgpw

// ---- Kyogre Portable Compute Shaders (compiled directly to AMD RDNA2 + .defogger provenance) ----
// 1. ALU-bound kernel: u_iters (64) iterations of 8 dependent FMAs/adds per thread, 1 final store
//    (high VALU/VMEM ratio -> classified ALU-BOUND).
shader compute gp_alu_cs, local=(64, 1, 1)
    buffer  out_buf @ 0
    uniform u_iters @ 0

    let gid @ v0, i @ v1, n @ v2, a @ v3, b @ v4, c @ v5, d @ v6, k1 @ v7, k2 @ v8, off @ v9
    gid = global_id.x
    n   = u_iters
    a   = u32_to_f32(gid)
    k1  = 0.0001
    a   = fmul(a, k1)
    b   = 1.000123
    c   = 0.999871
    d   = 0.5
    k1  = 1.00001
    k2  = 0.00037
    i   = 0
    while u32 i < n do
        a = fma(a, c, k2)
        b = fma(b, c, a)
        d = fma(d, k1, b)
        a = fma(d, c, k2)
        b = fma(a, k1, d)
        d = fadd(d, k1)
        a = fma(a, d, b)
        b = fma(b, d, k2)
        i = i + 1
    end
    d   = fadd(a, b)
    n   = f32_to_u32(d)
    off = gid & 1023
    off = off << 2
    store32 out_buf[off], n
    end_shader
end

// 2. Memory-bound kernel: u_iters (64) iterations of 4 strided global loads across 16 KiB of buf0
//    (strictly within 20 KiB buf0 [0x20006000..0x2000b000)) + 1 store to buf1.
//    (low VALU/VMEM ratio, heavy TCP/GL1C/GL2C traffic -> classified MEM-BOUND).
shader compute gp_mem_cs, local=(64, 1, 1)
    buffer  src_buf @ 0
    buffer  dst_buf @ 1
    uniform u_iters @ 0

    let gid @ v0, i @ v1, n @ v2, off0 @ v3, off1 @ v4, off2 @ v5, off3 @ v6
    let acc @ v7, r0 @ v8, r1 @ v9, r2 @ v10, r3 @ v11
    gid  = global_id.x
    n    = u_iters
    off0 = gid & 1023
    off0 = off0 << 2
    off1 = off0 + 4096
    off2 = off0 + 8192
    off3 = off0 + 12288
    acc  = 0
    i    = 0
    while u32 i < n do
        r0  = load32 src_buf[off0]
        r1  = load32 src_buf[off1]
        r2  = load32 src_buf[off2]
        r3  = load32 src_buf[off3]
        acc = acc ^ r0
        acc = acc ^ r1
        acc = acc ^ r2
        acc = acc ^ r3
        i   = i + 1
    end
    store32 dst_buf[off0], acc
    end_shader
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

align 16

contract _parse_hex_or_dec
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end
_parse_hex_or_dec:
    xor eax, eax
    xor r8d, r8d
    test rdi, rdi
    jz .phd_done
    cmp byte [rdi], '0'
    jne .phd_dec
    cmp byte [rdi + 1], 'x'
    je .phd_hex
    cmp byte [rdi + 1], 'X'
    je .phd_hex
.phd_dec:
    movzx ecx, byte [rdi + r8]
    test ecx, ecx
    jz .phd_done
    sub ecx, '0'
    cmp ecx, 9
    ja .phd_done
    imul rax, rax, 10
    add rax, rcx
    inc r8
    jmp .phd_dec
.phd_hex:
    mov r8d, 2
.phd_hlp:
    movzx ecx, byte [rdi + r8]
    test ecx, ecx
    jz .phd_done
    cmp ecx, '0'
    jb .phd_done
    cmp ecx, '9'
    jbe .phd_hd
    cmp ecx, 'a'
    jb .phd_hu
    cmp ecx, 'f'
    jbe .phd_hl
    jmp .phd_done
.phd_hu:
    cmp ecx, 'A'
    jb .phd_done
    cmp ecx, 'F'
    ja .phd_done
    sub ecx, 'A' - 10
    jmp .phd_ha
.phd_hl:
    sub ecx, 'a' - 10
    jmp .phd_ha
.phd_hd:
    sub ecx, '0'
.phd_ha:
    shl rax, 4
    or rax, rcx
    inc r8
    jmp .phd_hlp
.phd_done:
    ret

contract _write_file_all
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end
_write_file_all:
    push rbx
    push r12
    push r13
    mov r12, rsi                    // buf
    mov r13, rdx                    // len
    mov rsi, rdi                    // path
    mov eax, 257                    // openat
    mov edi, -100
    mov edx, 0x241                  // O_WRONLY|O_CREAT|O_TRUNC
    mov r10d, 0x1a4                 // 0644
    syscall
    test rax, rax
    js .wf_ret
    mov ebx, eax
    mov eax, 1                      // write
    mov edi, ebx
    mov rsi, r12
    mov rdx, r13
    syscall
    mov r12, rax
    mov eax, 3                      // close
    mov edi, ebx
    syscall
    cmp r12, r13
    jne .wf_err
    xor eax, eax
    jmp .wf_ret
.wf_err:
    mov rax, -1
.wf_ret:
    pop r13
    pop r12
    pop rbx
    ret

// _run_selftest() -> rax=0 ok, 1 fail (100% offline: counter math, SQTT decoder, SPM decoder, KTR + Perfetto round-trip)
contract _run_selftest
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 6400
    stack_net 0
end
_run_selftest:
    push rbx
    push r12
    sub rsp, 256
    // 1. Test counter math: ALU-bound vs MEM-bound
    lea rdi, [g_st_cnt_buf]
    xor eax, eax
    mov ecx, 16
    rep stosq
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_GRBM_ACTIVE * 8], 10000
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_SQ_WAVES * 8], 64
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_SQ_VALU * 8], 16384
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_SQ_SALU * 8], 512
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_SQ_VMEM_LD * 8], 64
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_TCP_REQ * 8], 100
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_TCP_MISS * 8], 10
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_GL2C_REQ * 8], 20
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_GL2C_MISS * 8], 2
    mov qword [g_st_cnt_buf + gpabi.GpuPerfCounterBuf.ts_begin], 1000
    mov qword [g_st_cnt_buf + gpabi.GpuPerfCounterBuf.ts_end], 2000

    lea rdi, [g_st_cnt_buf]
    lea rsi, [g_st_metrics]
    mov edx, gpabi.GPUPERF_EVID_EXACT_DISPATCH
    call gppm4.gpuperf_compute_metrics
    cmp dword [g_st_metrics + gpabi.GpuPerfMetrics.bound_class], gpabi.GPUPERF_BOUND_ALU
    jne .st_fail
    cmp dword [g_st_metrics + gpabi.GpuPerfMetrics.l0_hit_x10], 900
    jne .st_fail
    cmp qword [g_st_metrics + gpabi.GpuPerfMetrics.duration_ns], 10000
    jne .st_fail

    // Switch to MEM-bound profile
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_SQ_VALU * 8], 256
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_SQ_VMEM_LD * 8], 4096
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_GL2C_REQ * 8], 4096
    mov qword [g_st_cnt_buf + gpabi.GPUPERF_SLOT_GL2C_MISS * 8], 2048
    lea rdi, [g_st_cnt_buf]
    lea rsi, [g_st_metrics]
    mov edx, gpabi.GPUPERF_EVID_DEVICE_GLOBAL
    call gppm4.gpuperf_compute_metrics
    cmp dword [g_st_metrics + gpabi.GpuPerfMetrics.bound_class], gpabi.GPUPERF_BOUND_MEM
    jne .st_fail
    cmp dword [g_st_metrics + gpabi.GpuPerfMetrics.l2_hit_x10], 500
    jne .st_fail

    // 2. Test SPM ring decoder on synthetic 2-sample ring (96 bytes)
    lea rdi, [g_scratch]
    xor eax, eax
    mov ecx, 16
    rep stosq
    mov dword [g_scratch + 0], 64           // 2 samples * 32B
    mov qword [g_scratch + 32], 100000      // ts0
    mov word [g_scratch + 40], 42           // c0
    mov qword [g_scratch + 64], 100064      // ts1
    mov word [g_scratch + 72], 58           // c0
    lea rdi, [g_scratch]
    mov esi, 128
    mov edx, 32
    lea rcx, [g_spm_samples]
    mov r8d, 64
    lea r9, [g_spm_res]
    call spm.spm_decode_ring
    cmp eax, 2
    jne .st_fail
    cmp qword [g_spm_res + gpabi.SpmDecodeResult.sum_c0], 100
    jne .st_fail

    // 3. Test SQTT decoder on synthetic token stream (HEADER + TIMESTAMP + WAVE_START + VALU_INST + WAVE_END)
    lea rdi, [g_scratch]
    // Token 0 (64b): HEADER (0x11) with version=1 (1<<7 = 0x80) -> 0x0000000028900091
    mov eax, 0x28900091
    mov qword [rdi + 0], rax
    // Token 1 (64b): TIMESTAMP (0x01) type=0 time=0x1000 -> (0x1000 << 16) | 0x01
    mov eax, 0x10000001
    mov qword [rdi + 8], rax
    // Token 2 (32b): WAVE_START (0x0c) tm=2(2<<5), sa=0, simd=1(1<<8), wgp=0, wid=3(3<<13)
    mov eax, 0x0c | (2 << 5) | (1 << 8) | (3 << 13)
    mov dword [rdi + 16], eax
    // Token 3 (12b) + Token 4 (20b) = 32b:
    //   VALU_INST (0x03) tm=1(1<<3), wid=3(3<<7) = 0x018b (12 bits)
    //   WAVE_END  (0x15) tm=4(4<<5), simd=1(1<<9), wid=3(3<<15) = 0x00018295 (20 bits)
    mov eax, 0x018b | (0x00018295 << 12)
    mov dword [rdi + 20], eax

    lea rbx, [g_sqtt_state]
    mov qword [rbx + gpabi.SqttDecodeState.buf_ptr], rdi
    mov qword [rbx + gpabi.SqttDecodeState.buf_len], 24
    mov qword [rbx + gpabi.SqttDecodeState.shader_base_va], 0x20005000
    lea rax, [g_sqtt_waves]
    mov qword [rbx + gpabi.SqttDecodeState.waves_ptr], rax
    mov dword [rbx + gpabi.SqttDecodeState.waves_cap], gpabi.SQTT_MAX_WAVES
    lea rax, [g_sqtt_insts]
    mov qword [rbx + gpabi.SqttDecodeState.insts_ptr], rax
    mov dword [rbx + gpabi.SqttDecodeState.insts_cap], gpabi.SQTT_MAX_INSTS
    lea rax, [g_sqtt_wmap]
    mov qword [rbx + gpabi.SqttDecodeState.active_wave_map], rax
    lea rax, [g_sqtt_stall]
    mov qword [rbx + gpabi.SqttDecodeState.wave_stall_start], rax
    lea rax, [g_sqtt_pc]
    mov qword [rbx + gpabi.SqttDecodeState.wave_cur_pc], rax
    mov rdi, rbx
    call sqtt.sqtt_decode_stream
    cmp dword [rbx + gpabi.SqttDecodeState.tt_version], 1
    jne .st_fail
    cmp dword [rbx + gpabi.SqttDecodeState.waves_count], 1
    jne .st_fail
    cmp dword [rbx + gpabi.SqttDecodeState.simd_peak_occ + 4], 1
    jne .st_fail
    cmp dword [rbx + gpabi.SqttDecodeState.insts_count], 1
    jne .st_fail
    cmp byte [g_sqtt_waves + gpabi.SqttWaveRec.completed], 1
    jne .st_fail

    // 4. Test PM4 alignment & bounds validation (Mesa ac_spm.c:2084-2086, ac_sqtt.c:727)
    lea rdi, [rsp + 0]              // AmdPm4Stream (24B)
    lea rsi, [g_scratch]
    mov edx, 1024
    call apm4.amd_pm4_init
    // Unaligned SPM ring VA must be rejected
    lea rdi, [rsp + 0]
    mov esi, 0x20020004
    mov edx, 0x10000
    mov ecx, 64
    mov r8d, 1
    call gppm4.gpuperf_pm4_spm_start
    test rax, rax
    jns .st_fail
    // SPM sample_interval < 32 must be rejected
    lea rdi, [rsp + 0]
    mov esi, 0x20020000
    mov edx, 0x10000
    mov ecx, 16
    mov r8d, 1
    call gppm4.gpuperf_pm4_spm_start
    test rax, rax
    jns .st_fail
    // Zero-sized SQTT buffer must be rejected
    lea rdi, [rsp + 0]
    mov esi, 0x20010000
    xor edx, edx
    xor ecx, ecx
    mov r8d, 1
    call gppm4.gpuperf_pm4_sqtt_start
    test rax, rax
    jns .st_fail
    // Emergency teardown must succeed on valid stream
    lea rdi, [rsp + 0]
    mov esi, 1
    call gppm4.gpuperf_pm4_emergency_teardown
    test rax, rax
    js .st_fail

    // 5. Test deterministic RGP (.rgp) writer (offline, synthetic SQTT + SPM + shader)
    lea rdi, [g_rgp_asic]
    mov esi, 1                      // gfx1036 preset
    call rgpw.rgp_fill_asic_preset_gfx103
    lea rdi, [g_rgp_desc]
    xor eax, eax
    mov ecx, rgpf.RgpCaptureDesc.SIZE >> 3
    rep stosq
    lea rax, [g_rgp_asic]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.asic_ptr], rax
    lea rax, [g_rgp_se]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.se_traces_ptr], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.num_se_traces], 1
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.inst_trace_se_mask], 1
    lea rax, [g_scratch]
    mov qword [g_rgp_se + rgpf.RgpSeTrace.data_ptr], rax
    mov dword [g_rgp_se + rgpf.RgpSeTrace.data_len], 32
    mov dword [g_rgp_se + rgpf.RgpSeTrace.shader_engine_index], 0
    mov dword [g_rgp_se + rgpf.RgpSeTrace.compute_unit_index], 0
    lea rax, [rel shader_alu_rdna2]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_ptr], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_size], shader_alu_rdna2_end - shader_alu_rdna2
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_vgpr_count], 16
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_sgpr_count], 32
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_wave_size], 32
    mov eax, 0x20005000
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_base_va], rax
    mov rax, 0x1122334455667788
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.pipeline_hash_lo], rax
    mov rax, 0x99aabbccddeeff00
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.pipeline_hash_hi], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.year_since_1900], 126
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.month_0_11], 11
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.day_in_month], 1

    lea rdi, [g_rgp_desc]
    lea rsi, [g_rgp_out]
    mov edx, 262144
    call rgpw.rgp_write_file
    cmp rax, 1600
    jb .st_fail
    cmp dword [g_rgp_out + 0], rgpf.RGP_FILE_MAGIC_NUMBER
    jne .st_fail
    cmp dword [g_rgp_out + 4], rgpf.RGP_FILE_VERSION_MAJOR
    jne .st_fail
    cmp dword [g_rgp_out + 8], rgpf.RGP_FILE_VERSION_MINOR
    jne .st_fail

    lea rdi, [rel s_st_pass]
    call io.write_cstr
    xor eax, eax
    add rsp, 256
    pop r12
    pop rbx
    ret
.st_fail:
    lea rdi, [rel s_st_fail]
    call io.write_cstr
    mov eax, 1
    add rsp, 256
    pop r12
    pop rbx
    ret

contract _start
    noreturn
    inputs    none
    outputs   none
    clobbers  rax..r15, flags
    stack_max 32768
    stack_net 0
end
_start:
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    lea r14, [r13 + r12*8 + 8]      // envp

    cmp r12, 2
    jb .main_usage

    mov rbx, qword [r13 + 8]        // argv[1]

    // selftest
    mov rdi, rbx
    lea rsi, [rel s_cmd_selftest]
    call str.eq
    test eax, eax
    jz .chk_dump_pm4
    call _run_selftest
    mov edi, eax
    jmp .main_exit

.chk_dump_pm4:
    // Offline KHD-decoded PM4 golden dump: defogger-gpuperf dump-pm4 <spm|sqtt|teardown> <amd_perf_pm4.khd>
    mov rdi, rbx
    lea rsi, [rel s_cmd_dump_pm4]
    call str.eq
    test eax, eax
    jz .chk_test_guards
    cmp r12, 4
    jb .main_usage
    // Read KHD binary into g_dfg_buf (up to 64 KiB)
    mov rdi, qword [r13 + 24]
    lea rsi, [g_dfg_buf]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .main_err
    mov r15, rax                    // khd_len

    // Init PM4 stream in g_ktr_encbuf (4096 dwords = 16 KiB)
    lea rdi, [g_pm4_stream]
    lea rsi, [g_ktr_encbuf]
    mov edx, 4096
    call apm4.amd_pm4_init

    mov rdi, qword [r13 + 16]
    lea rsi, [rel s_pm4_mode_spm]
    call str.eq
    test eax, eax
    jnz .dp_emit_spm
    mov rdi, qword [r13 + 16]
    lea rsi, [rel s_pm4_mode_sqtt]
    call str.eq
    test eax, eax
    jnz .dp_emit_sqtt
    mov rdi, qword [r13 + 16]
    lea rsi, [rel s_pm4_mode_td]
    call str.eq
    test eax, eax
    jnz .dp_emit_td
    jmp .main_usage

.dp_emit_spm:
    lea rdi, [g_pm4_stream]
    mov esi, 0x20020000             // 64 KiB aligned ring VA
    mov edx, 0x10000                // 64 KiB ring size
    mov ecx, 64                     // 64 sclk interval
    mov r8d, 1                      // is_compute
    call gppm4.gpuperf_pm4_spm_start
    test rax, rax
    js .main_err
    lea rdi, [g_pm4_stream]
    mov esi, 1
    call gppm4.gpuperf_pm4_spm_stop
    test rax, rax
    js .main_err
    jmp .dp_decode

.dp_emit_sqtt:
    lea rdi, [g_pm4_stream]
    mov esi, 0x20010000             // 4 KiB aligned SQTT VA
    mov edx, 0x10000                // 64 KiB SQTT size
    xor ecx, ecx                    // wgp_sel = 0
    mov r8d, 1                      // is_compute
    call gppm4.gpuperf_pm4_sqtt_start
    test rax, rax
    js .main_err
    lea rdi, [g_pm4_stream]
    mov esi, 0x20004100             // info VA
    mov edx, 1
    call gppm4.gpuperf_pm4_sqtt_stop
    test rax, rax
    js .main_err
    jmp .dp_decode

.dp_emit_td:
    lea rdi, [g_pm4_stream]
    mov esi, 1
    call gppm4.gpuperf_pm4_emergency_teardown
    test rax, rax
    js .main_err

.dp_decode:
    lea rdi, [g_pm4_stream]
    call apm4.amd_pm4_len_bytes
    mov rbx, rax                    // pm4_bytes

    lea rdi, [g_pm4_opts]
    lea rax, [g_dfg_buf]
    mov qword [rdi + pm4dec.Pm4DecodeOpts.khd_base], rax
    mov qword [rdi + pm4dec.Pm4DecodeOpts.khd_len], r15
    mov dword [rdi + pm4dec.Pm4DecodeOpts.vendor], khd.KHD_VENDOR_AMD
    mov dword [rdi + pm4dec.Pm4DecodeOpts.gen_mask], khd.KHD_GEN_AMD_GFX103
    mov dword [rdi + pm4dec.Pm4DecodeOpts.view_mask], pm4dec.PM4_VIEW_ALL
    mov dword [rdi + pm4dec.Pm4DecodeOpts.max_ib_depth], 0
    mov qword [rdi + pm4dec.Pm4DecodeOpts.ib_resolver], 0
    mov qword [rdi + pm4dec.Pm4DecodeOpts.ib_ctx], 0
    mov qword [rdi + pm4dec.Pm4DecodeOpts.reserved], 0

    lea rsi, [g_ktr_encbuf]
    mov rdx, rbx
    lea rcx, [g_scratch]
    mov r8d, 65535
    lea r9, [g_pm4_stats]
    call pm4dec.pm4_decode_stream
    mov rdx, qword [g_pm4_stats + pm4dec.Pm4DecodeStats.bytes_written]
    mov eax, 1                      // SYS_WRITE stdout
    mov edi, 1
    lea rsi, [g_scratch]
    syscall
    xor edi, edi
    jmp .main_exit

.chk_test_guards:
    // Offline guard unit-test hook: defogger-gpuperf test-guards <sysfs_root> <render_path> <vmid_res> <vmid_fd> <drm_fd>
    mov rdi, rbx
    lea rsi, [rel s_cmd_test_guards]
    call str.eq
    test eax, eax
    jz .chk_audit
    cmp r12, 7
    jb .main_usage
    mov rdi, qword [r13 + 32]
    call _parse_hex_or_dec
    mov ebx, eax                    // vmid_res
    mov rdi, qword [r13 + 40]
    call _parse_hex_or_dec
    mov r15d, eax                   // vmid_fd
    mov rdi, qword [r13 + 48]
    call _parse_hex_or_dec
    mov r9d, eax                    // drm_fd
    mov rdi, qword [r13 + 24]       // render_path
    mov rsi, qword [r13 + 16]       // sysfs_root
    mov rdx, r14                    // envp
    mov ecx, ebx                    // vmid_res
    mov r8d, r15d                   // vmid_fd
    call gpguard.gpuperf_guard_check_all
    test rax, rax
    js .tg_refused
    lea rdi, [rel s_tg_ok]
    call io.write_cstr
    xor edi, edi
    jmp .main_exit
.tg_refused:
    mov rbx, rax
    lea rdi, [rel s_tg_err]
    call io.write_cstr
    mov rdi, rbx
    call gpguard.gpuperf_guard_err_str
    mov rdi, rax
    call io.write_cstr
    call io.write_nl
    mov edi, 1
    jmp .main_exit

.chk_audit:
    mov rdi, rbx
    lea rsi, [rel s_cmd_audit]
    call str.eq
    test eax, eax
    jz .chk_dec_sqtt
    // Probe KFD PROFILER_PMC on node 1 (57311) & node 2 (6471)
    mov edi, 57311
    call gplive.gpuperf_live_probe_kfd_pmc
    mov r15, rax
    lea rdi, [rel s_aud_kfd1]
    call io.write_cstr
    mov rdi, r15
    neg rdi
    call io.write_dec64
    call io.write_nl
    mov edi, 6471
    call gplive.gpuperf_live_probe_kfd_pmc
    mov r15, rax
    lea rdi, [rel s_aud_kfd2]
    call io.write_cstr
    mov rdi, r15
    neg rdi
    call io.write_dec64
    call io.write_nl
    xor edi, edi
    jmp .main_exit

.chk_dec_sqtt:
    mov rdi, rbx
    lea rsi, [rel s_cmd_dec_sqtt]
    call str.eq
    test eax, eax
    jz .chk_dec_spm
    cmp r12, 3
    jb .main_usage
    // Read SQTT binary file into g_scratch (up to 64 KiB)
    mov rdi, qword [r13 + 16]
    lea rsi, [g_scratch]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .main_err
    mov r15, rax                    // sqtt_len

    // Parse optional --defogger <file>, --shader-id N, --shader-base 0x...
    mov qword [g_opt_dfg], 0
    mov dword [g_opt_shid], 0
    mov qword [g_opt_shbase], 0
    mov ecx, 3
.ds_opt_lp:
    cmp rcx, r12
    jae .ds_run
    mov rbx, qword [r13 + rcx*8]
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_dfg]
    call str.eq
    pop rcx
    test eax, eax
    jz .ds_chk_sid
    inc rcx
    cmp rcx, r12
    jae .ds_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_opt_dfg], rax
    inc rcx
    jmp .ds_opt_lp
.ds_chk_sid:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_shid]
    call str.eq
    pop rcx
    test eax, eax
    jz .ds_chk_sbase
    inc rcx
    cmp rcx, r12
    jae .ds_run
    push rcx
    mov rdi, qword [r13 + rcx*8]
    call _parse_hex_or_dec
    pop rcx
    mov dword [g_opt_shid], eax
    inc rcx
    jmp .ds_opt_lp
.ds_chk_sbase:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_shbase]
    call str.eq
    pop rcx
    test eax, eax
    jz .ds_opt_nxt
    inc rcx
    cmp rcx, r12
    jae .ds_run
    push rcx
    mov rdi, qword [r13 + rcx*8]
    call _parse_hex_or_dec
    pop rcx
    mov qword [g_opt_shbase], rax
.ds_opt_nxt:
    inc rcx
    jmp .ds_opt_lp

.ds_run:
    lea rbx, [g_sqtt_state]
    lea rax, [g_scratch]
    mov qword [rbx + gpabi.SqttDecodeState.buf_ptr], rax
    mov qword [rbx + gpabi.SqttDecodeState.buf_len], r15
    mov rax, qword [g_opt_shbase]
    mov qword [rbx + gpabi.SqttDecodeState.shader_base_va], rax
    lea rax, [g_sqtt_waves]
    mov qword [rbx + gpabi.SqttDecodeState.waves_ptr], rax
    mov dword [rbx + gpabi.SqttDecodeState.waves_cap], gpabi.SQTT_MAX_WAVES
    lea rax, [g_sqtt_insts]
    mov qword [rbx + gpabi.SqttDecodeState.insts_ptr], rax
    mov dword [rbx + gpabi.SqttDecodeState.insts_cap], gpabi.SQTT_MAX_INSTS
    lea rax, [g_sqtt_wmap]
    mov qword [rbx + gpabi.SqttDecodeState.active_wave_map], rax
    lea rax, [g_sqtt_stall]
    mov qword [rbx + gpabi.SqttDecodeState.wave_stall_start], rax
    lea rax, [g_sqtt_pc]
    mov qword [rbx + gpabi.SqttDecodeState.wave_cur_pc], rax
    mov rdi, rbx
    call sqtt.sqtt_decode_stream

    // Optional .defogger GPU provenance attribution
    mov rdi, qword [g_opt_dfg]
    test rdi, rdi
    jz .ds_print
    lea rsi, [g_dfg_buf]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .ds_print
    lea rdi, [g_dfg_view]
    lea rsi, [g_dfg_buf]
    mov rdx, rax
    call sidecar.parse
    test rax, rax
    jnz .ds_print
    mov rdi, rbx
    lea rsi, [g_dfg_view]
    mov edx, dword [g_opt_shid]
    call sqtt.sqtt_attrib_dfg
.ds_print:
    mov rdi, rbx
    call gprep.gpuperf_format_sqtt
    xor edi, edi
    jmp .main_exit

.chk_dec_spm:
    mov rdi, rbx
    lea rsi, [rel s_cmd_dec_spm]
    call str.eq
    test eax, eax
    jz .chk_export_rgp
    cmp r12, 3
    jb .main_usage
    mov rdi, qword [r13 + 16]
    lea rsi, [g_scratch]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .main_err
    lea rdi, [g_scratch]
    mov rsi, rax
    mov edx, 32
    lea rcx, [g_spm_samples]
    mov r8d, 512
    lea r9, [g_spm_res]
    call spm.spm_decode_ring
    lea rdi, [g_spm_res]
    call gprep.gpuperf_format_spm
    xor edi, edi
    jmp .main_exit

.chk_export_rgp:
    // Offline (or optional --dev AMDGPU_INFO) RGP exporter:
    //   defogger-gpuperf export-rgp <sqtt.bin> -o <out.rgp> [--spm <spm.bin>] [--shader <shader.bin>]
    //              [--shader-base 0x...] [--asic gfx1032|gfx1036] [--dev /dev/dri/renderD*]
    mov rdi, rbx
    lea rsi, [rel s_cmd_exp_rgp]
    call str.eq
    test eax, eax
    jz .chk_bench
    cmp r12, 5
    jb .main_usage

    // Read SQTT binary into g_scratch (up to 64 KiB)
    mov rdi, qword [r13 + 16]
    lea rsi, [g_scratch]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .main_err
    mov qword [g_rgp_sqtt_len], rax

    // Defaults
    mov qword [g_rgp_out_path], 0
    mov qword [g_rgp_spm_path], 0
    mov qword [g_rgp_sh_path], 0
    mov qword [g_rgp_dev_path], 0
    mov eax, 0x20005000
    mov qword [g_opt_shbase], rax
    mov dword [g_rgp_is_1036], 0

    mov ecx, 3
.er_opt_lp:
    cmp rcx, r12
    jae .er_run
    mov rbx, qword [r13 + rcx*8]
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_o]
    call str.eq
    pop rcx
    test eax, eax
    jz .er_c2
    inc rcx
    cmp rcx, r12
    jae .er_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_rgp_out_path], rax
    inc rcx
    jmp .er_opt_lp
.er_c2:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_spm]
    call str.eq
    pop rcx
    test eax, eax
    jz .er_c3
    inc rcx
    cmp rcx, r12
    jae .er_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_rgp_spm_path], rax
    inc rcx
    jmp .er_opt_lp
.er_c3:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_rgp_sh]
    call str.eq
    pop rcx
    test eax, eax
    jz .er_c4
    inc rcx
    cmp rcx, r12
    jae .er_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_rgp_sh_path], rax
    inc rcx
    jmp .er_opt_lp
.er_c4:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_shbase]
    call str.eq
    pop rcx
    test eax, eax
    jz .er_c5
    inc rcx
    cmp rcx, r12
    jae .er_run
    push rcx
    mov rdi, qword [r13 + rcx*8]
    call _parse_hex_or_dec
    pop rcx
    mov qword [g_opt_shbase], rax
    inc rcx
    jmp .er_opt_lp
.er_c5:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_rgp_asic]
    call str.eq
    pop rcx
    test eax, eax
    jz .er_c6
    inc rcx
    cmp rcx, r12
    jae .er_run
    push rcx
    mov rdi, qword [r13 + rcx*8]
    lea rsi, [rel s_asic_1036]
    call str.eq
    pop rcx
    mov dword [g_rgp_is_1036], eax
    inc rcx
    jmp .er_opt_lp
.er_c6:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_dev]
    call str.eq
    pop rcx
    test eax, eax
    jz .er_nxt
    inc rcx
    cmp rcx, r12
    jae .er_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_rgp_dev_path], rax
.er_nxt:
    inc rcx
    jmp .er_opt_lp

.er_run:
    cmp qword [g_rgp_out_path], 0
    je .main_usage

    // Populate ASIC info: offline preset or live AMDGPU_INFO if --dev provided
    lea rdi, [g_rgp_asic]
    mov esi, dword [g_rgp_is_1036]
    call rgpw.rgp_fill_asic_preset_gfx103
    mov rsi, qword [g_rgp_dev_path]
    test rsi, rsi
    jz .er_desc
    mov eax, 257                    // openat(AT_FDCWD, dev, O_RDWR|O_CLOEXEC, 0)
    mov edi, -100
    mov edx, 0x80002
    xor r10d, r10d
    syscall
    test rax, rax
    js .er_desc
    mov ebx, eax
    mov edi, ebx
    lea rsi, [g_rgp_asic]
    call rgpw.rgp_query_asic_info
    mov eax, 3                      // close
    mov edi, ebx
    syscall

.er_desc:
    lea rdi, [g_rgp_desc]
    xor eax, eax
    mov ecx, rgpf.RgpCaptureDesc.SIZE >> 3
    rep stosq
    lea rax, [g_rgp_asic]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.asic_ptr], rax
    lea rax, [g_rgp_se]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.se_traces_ptr], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.num_se_traces], 1
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.inst_trace_se_mask], 1
    lea rax, [g_scratch]
    mov qword [g_rgp_se + rgpf.RgpSeTrace.data_ptr], rax
    mov rax, qword [g_rgp_sqtt_len]
    mov dword [g_rgp_se + rgpf.RgpSeTrace.data_len], eax
    mov dword [g_rgp_se + rgpf.RgpSeTrace.shader_engine_index], 0
    mov dword [g_rgp_se + rgpf.RgpSeTrace.compute_unit_index], 0
    mov rax, qword [g_opt_shbase]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_base_va], rax
    mov rax, 0x4b44425f52475031
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.pipeline_hash_lo], rax
    mov eax, 1
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.pipeline_hash_hi], rax
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.api_pso_hash], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_vgpr_count], 16
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_sgpr_count], 32
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_wave_size], 32
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.year_since_1900], 126
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.month_0_11], 11
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.day_in_month], 1

    // Optional shader binary (else use built-in ALU RDNA2 shader)
    mov rdi, qword [g_rgp_sh_path]
    test rdi, rdi
    jz .er_def_sh
    lea rsi, [g_rgp_sh_buf]
    mov edx, 8192
    call io.read_file
    test rdx, rdx
    jz .main_err
    lea rcx, [g_rgp_sh_buf]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_ptr], rcx
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_size], eax
    jmp .er_chk_spm
.er_def_sh:
    lea rcx, [rel shader_alu_rdna2]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_ptr], rcx
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_size], shader_alu_rdna2_end - shader_alu_rdna2

.er_chk_spm:
    mov rdi, qword [g_rgp_spm_path]
    test rdi, rdi
    jz .er_write
    lea rsi, [g_rgp_spm_buf]
    mov edx, 65536
    call io.read_file
    test rdx, rdx
    jz .main_err
    lea rcx, [g_rgp_spm_buf]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_ring_ptr], rcx
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_ring_len], eax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_sample_size], 32
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_sample_interval], 64
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_num_counters], 1

.er_write:
    lea rdi, [g_rgp_desc]
    lea rsi, [g_rgp_out]
    mov edx, 262144
    call rgpw.rgp_write_file
    test rax, rax
    js .main_err
    mov rdi, qword [g_rgp_out_path]
    lea rsi, [g_rgp_out]
    mov rdx, rax
    call _write_file_all
    test rax, rax
    js .main_err
    lea rdi, [rel s_rgp_ok]
    call io.write_cstr
    xor edi, edi
    jmp .main_exit

.chk_bench:
    mov rdi, rbx
    lea rsi, [rel s_cmd_bench]
    call str.eq
    test eax, eax
    jz .dispatch_cli
    // Parse bench options: --dev, --mode alu|mem, --sqtt, --spm, --pstate, -o <ktr>, --dump-sqtt, --dump-spm
    lea rax, [rel s_b_def_dev]
    mov qword [g_b_dev], rax
    mov dword [g_b_mode], 0         // 0=alu, 1=mem
    mov dword [g_b_flags], 0        // bit0=sqtt, bit1=spm
    mov dword [g_b_pstate], 0
    mov qword [g_b_ktr], 0
    mov qword [g_b_dsqtt], 0
    mov qword [g_b_dspm], 0
    mov qword [g_b_rgp], 0
    mov ecx, 2
.bn_opt_lp:
    cmp rcx, r12
    jae .bn_run
    mov rbx, qword [r13 + rcx*8]
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_dev]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c2
    inc rcx
    cmp rcx, r12
    jae .bn_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_b_dev], rax
    inc rcx
    jmp .bn_opt_lp
.bn_c2:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_mode]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c3
    inc rcx
    cmp rcx, r12
    jae .bn_run
    push rcx
    mov rdi, qword [r13 + rcx*8]
    lea rsi, [rel s_mode_mem]
    call str.eq
    pop rcx
    mov dword [g_b_mode], eax
    inc rcx
    jmp .bn_opt_lp
.bn_c3:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_sqtt]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c4
    or dword [g_b_flags], 1
    inc rcx
    jmp .bn_opt_lp
.bn_c4:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_spm]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c5
    or dword [g_b_flags], 2
    inc rcx
    jmp .bn_opt_lp
.bn_c5:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_o]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c6
    inc rcx
    cmp rcx, r12
    jae .bn_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_b_ktr], rax
    inc rcx
    jmp .bn_opt_lp
.bn_c6:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_dsqtt]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c7
    inc rcx
    cmp rcx, r12
    jae .bn_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_b_dsqtt], rax
    inc rcx
    jmp .bn_opt_lp
.bn_c7:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_dspm]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c8
    inc rcx
    cmp rcx, r12
    jae .bn_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_b_dspm], rax
    inc rcx
    jmp .bn_opt_lp
.bn_c8:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_pstate]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_c9
    inc rcx
    cmp rcx, r12
    jae .bn_run
    push rcx
    mov rdi, qword [r13 + rcx*8]
    lea rsi, [rel s_ps_std]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_nxt
    mov dword [g_b_pstate], gpabi.AMDGPU_CTX_STABLE_PSTATE_STANDARD
    inc rcx
    jmp .bn_opt_lp
.bn_c9:
    push rcx
    mov rdi, rbx
    lea rsi, [rel s_opt_b_rgp]
    call str.eq
    pop rcx
    test eax, eax
    jz .bn_nxt
    inc rcx
    cmp rcx, r12
    jae .bn_run
    mov rax, qword [r13 + rcx*8]
    mov qword [g_b_rgp], rax
.bn_nxt:
    inc rcx
    jmp .bn_opt_lp

.bn_run:
    // Pre-open fail-closed guard for live SQTT/SPM: refuse BEFORE opening /dev/dri/renderD*
    // if KDB_GPU_PROFILING_ACK=issue-4-fixed is missing or target GPU drives a display!
    test dword [g_b_flags], 3
    jz .bn_open_dev
    mov rdi, r14
    call gpguard.gpuperf_guard_check_ack
    test rax, rax
    js .bn_guard_refuse
    mov rdi, qword [g_b_dev]
    xor esi, esi                    // /sys/class/drm
    call gpguard.gpuperf_guard_check_display_sysfs
    test rax, rax
    js .bn_guard_refuse

.bn_open_dev:
    lea rdi, [g_live_dev]
    mov rsi, qword [g_b_dev]
    mov edx, dword [g_b_pstate]
    call gplive.gpuperf_live_open
    test rax, rax
    js .main_err
    lea rdi, [g_live_dev]
    mov rsi, r14
    call gplive.gpuperf_live_set_envp

    // Pick ALU-bound or MEM-bound Kyogre-compiled RDNA2 compute shader
    lea rsi, [rel shader_alu_rdna2]
    mov edx, shader_alu_rdna2_end - shader_alu_rdna2
    mov r9d, shader_alu_rdna2.FULLREGS
    cmp dword [g_b_mode], 0
    je .bn_go_sh
    lea rsi, [rel shader_mem_rdna2]
    mov edx, shader_mem_rdna2_end - shader_mem_rdna2
    mov r9d, shader_mem_rdna2.FULLREGS
.bn_go_sh:
    lea rdi, [g_live_dev]
    mov ecx, 128                    // grid_x = 128 workgroups (256 Wave32s; hits all SEs/WGPs; gid&1023 bounds off <= 16380 < 20480)
    mov r8d, dword [g_b_flags]
    call gplive.gpuperf_live_profile_shader
    test rax, rax
    js .bn_profile_err

    // Copy counter buffer out before closing
    mov rsi, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    add rsi, gplive.GP_OFF_CNTRS
    lea rdi, [g_st_cnt_buf]
    mov ecx, 16
    rep movsq

    // Compute & print exact per-dispatch metrics
    lea rdi, [g_st_cnt_buf]
    lea rsi, [g_st_metrics]
    mov edx, gpabi.GPUPERF_EVID_EXACT_DISPATCH
    call gppm4.gpuperf_compute_metrics
    lea rdi, [g_st_metrics]
    lea rsi, [g_st_cnt_buf]
    call gprep.gpuperf_format_metrics

    // If SQTT enabled, decode & optionally dump
    test dword [g_b_flags], 1
    jz .bn_chk_spm
    mov rax, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    mov r15d, dword [rax + gplive.GP_OFF_SQTT_INFO]     // WPTR in 32B units
    shl r15, 5                                          // bytes written
    cmp r15, gplive.GP_SQTT_BUF_SIZE
    jbe .bn_sq_len_ok
    mov r15d, gplive.GP_SQTT_BUF_SIZE
.bn_sq_len_ok:
    mov rdi, qword [g_b_dsqtt]
    test rdi, rdi
    jz .bn_sq_dec
    mov rsi, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    add rsi, gplive.GP_OFF_SQTT_BUF
    mov rdx, r15
    call _write_file_all
.bn_sq_dec:
    lea rbx, [g_sqtt_state]
    mov rax, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    add rax, gplive.GP_OFF_SQTT_BUF
    mov qword [rbx + gpabi.SqttDecodeState.buf_ptr], rax
    mov qword [rbx + gpabi.SqttDecodeState.buf_len], r15
    mov rax, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_gpuva]
    add rax, gplive.GP_OFF_SHADER
    mov qword [rbx + gpabi.SqttDecodeState.shader_base_va], rax
    lea rax, [g_sqtt_waves]
    mov qword [rbx + gpabi.SqttDecodeState.waves_ptr], rax
    mov dword [rbx + gpabi.SqttDecodeState.waves_cap], gpabi.SQTT_MAX_WAVES
    lea rax, [g_sqtt_insts]
    mov qword [rbx + gpabi.SqttDecodeState.insts_ptr], rax
    mov dword [rbx + gpabi.SqttDecodeState.insts_cap], gpabi.SQTT_MAX_INSTS
    lea rax, [g_sqtt_wmap]
    mov qword [rbx + gpabi.SqttDecodeState.active_wave_map], rax
    lea rax, [g_sqtt_stall]
    mov qword [rbx + gpabi.SqttDecodeState.wave_stall_start], rax
    lea rax, [g_sqtt_pc]
    mov qword [rbx + gpabi.SqttDecodeState.wave_cur_pc], rax
    mov rdi, rbx
    call sqtt.sqtt_decode_stream
    mov rdi, rbx
    call gprep.gpuperf_format_sqtt

.bn_chk_spm:
    test dword [g_b_flags], 2
    jz .bn_chk_ktr
    mov rax, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    add rax, gplive.GP_OFF_SPM_RING
    mov r15d, dword [rax]
    add r15, 32
    cmp r15, gplive.GP_SPM_RING_SIZE
    jbe .bn_spm_len_ok
    mov r15d, gplive.GP_SPM_RING_SIZE
.bn_spm_len_ok:
    mov rdi, qword [g_b_dspm]
    test rdi, rdi
    jz .bn_spm_dec
    mov rsi, rax
    mov rdx, r15
    call _write_file_all
.bn_spm_dec:
    mov rdi, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    add rdi, gplive.GP_OFF_SPM_RING
    mov esi, gplive.GP_SPM_RING_SIZE
    mov edx, 32
    lea rcx, [g_spm_samples]
    mov r8d, 512
    lea r9, [g_spm_res]
    call spm.spm_decode_ring
    lea rdi, [g_spm_res]
    call gprep.gpuperf_format_spm

.bn_chk_ktr:
    // Optional live RGP (.rgp) export using real AMDGPU_INFO from g_live_dev.drm_fd
    cmp qword [g_b_rgp], 0
    je .bn_do_ktr
    test dword [g_b_flags], 1
    jz .bn_do_ktr
    mov edi, dword [g_live_dev + gplive.GpuPerfLiveDev.drm_fd]
    lea rsi, [g_rgp_asic]
    call rgpw.rgp_query_asic_info
    lea rdi, [g_rgp_desc]
    xor eax, eax
    mov ecx, rgpf.RgpCaptureDesc.SIZE >> 3
    rep stosq
    lea rax, [g_rgp_asic]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.asic_ptr], rax
    lea rax, [g_rgp_se]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.se_traces_ptr], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.num_se_traces], 1
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.inst_trace_se_mask], 1
    mov rax, qword [g_sqtt_state + gpabi.SqttDecodeState.buf_ptr]
    mov qword [g_rgp_se + rgpf.RgpSeTrace.data_ptr], rax
    mov rax, qword [g_sqtt_state + gpabi.SqttDecodeState.buf_len]
    mov dword [g_rgp_se + rgpf.RgpSeTrace.data_len], eax
    mov rax, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_gpuva]
    add rax, gplive.GP_OFF_SHADER
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_base_va], rax
    lea rcx, [rel shader_alu_rdna2]
    mov edx, shader_alu_rdna2_end - shader_alu_rdna2
    cmp dword [g_b_mode], 0
    je .bn_rgp_sh_ok
    lea rcx, [rel shader_mem_rdna2]
    mov edx, shader_mem_rdna2_end - shader_mem_rdna2
.bn_rgp_sh_ok:
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_ptr], rcx
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_code_size], edx
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_vgpr_count], 16
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_sgpr_count], 32
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.shader_wave_size], 32
    mov rax, 0x4b44425f4c495645
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.pipeline_hash_lo], rax
    mov eax, 2
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.pipeline_hash_hi], rax
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.api_pso_hash], rax
    mov rax, qword [g_st_cnt_buf + gpabi.GpuPerfCounterBuf.ts_begin]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.queue_gpu_ts_begin], rax
    mov rax, qword [g_st_cnt_buf + gpabi.GpuPerfCounterBuf.ts_end]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.queue_gpu_ts_end], rax
    mov rax, qword [g_rgp_asic + rgpf.RgpAsicInfo.cal_cpu_timestamp]
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.queue_cpu_ts], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.year_since_1900], 126
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.month_0_11], 11
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.day_in_month], 1
    test dword [g_b_flags], 2
    jz .bn_rgp_write
    mov rax, qword [g_live_dev + gplive.GpuPerfLiveDev.bo_cpu]
    add rax, gplive.GP_OFF_SPM_RING
    mov qword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_ring_ptr], rax
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_ring_len], gplive.GP_SPM_RING_SIZE
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_sample_size], 32
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_sample_interval], 64
    mov dword [g_rgp_desc + rgpf.RgpCaptureDesc.spm_num_counters], 1
.bn_rgp_write:
    lea rdi, [g_rgp_desc]
    lea rsi, [g_rgp_out]
    mov edx, 262144
    call rgpw.rgp_write_file
    test rax, rax
    js .bn_close_err
    mov rdi, qword [g_b_rgp]
    lea rsi, [g_rgp_out]
    mov rdx, rax
    call _write_file_all
    test rax, rax
    js .bn_close_err
    lea rdi, [rel s_rgp_ok]
    call io.write_cstr

.bn_do_ktr:
    mov rdi, qword [g_b_ktr]
    test rdi, rdi
    jz .bn_close_ok
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .bn_close_err
    mov qword [g_ktr_file + lio.KtrLinuxFile.fd], rax
    mov qword [g_ktr_file + lio.KtrLinuxFile.write_pos], 0
    lea rax, [rel lio.ktr_linux_io_vtable]
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [g_ktr_file]
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.io_ctx], rax
    lea rax, [g_ktr_evbuf]
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.ev_buf], rax
    lea rax, [g_ktr_encbuf]
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.enc_buf], rax
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.enc_cap], 16384
    mov rax, 0x4750555045524632
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.session_id_lo], rax
    mov qword [g_ktr_cfg + wr.KtrWriterCfg.session_id_hi], 1
    mov dword [g_ktr_cfg + wr.KtrWriterCfg.ev_cap], 64
    mov dword [g_ktr_cfg + wr.KtrWriterCfg.codec_mode], 1
    lea rdi, [g_ktr_wr]
    lea rsi, [g_ktr_cfg]
    call wr.ktr_writer_init
    lea rdi, [g_ktr_ctx]
    lea rsi, [g_ktr_wr]
    mov edx, 10
    call gpktr.gpuperf_ktr_init
    lea rdi, [g_ktr_ctx]
    lea rsi, [g_st_cnt_buf]
    mov edx, gpabi.GPUPERF_EVID_EXACT_DISPATCH
    mov ecx, 1
    call gpktr.gpuperf_ktr_emit_counters
    test dword [g_b_flags], 1
    jz .bn_ktr_spm
    lea rdi, [g_ktr_ctx]
    lea rsi, [g_sqtt_state]
    call gpktr.gpuperf_ktr_emit_sqtt
.bn_ktr_spm:
    test dword [g_b_flags], 2
    jz .bn_ktr_fin
    lea rdi, [g_ktr_ctx]
    lea rsi, [g_spm_samples]
    mov edx, dword [g_spm_res + gpabi.SpmDecodeResult.num_samples]
    mov ecx, 64
    call gpktr.gpuperf_ktr_emit_spm
.bn_ktr_fin:
    lea rdi, [g_ktr_wr]
    call wr.ktr_writer_finish
    mov rdi, qword [g_ktr_file + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

.bn_close_ok:
    lea rdi, [g_live_dev]
    call gplive.gpuperf_live_close
    xor edi, edi
    jmp .main_exit

.bn_profile_err:
    mov rbx, rax
    lea rdi, [g_live_dev]
    call gplive.gpuperf_live_close
    cmp rbx, -1000
    jg .main_err
    mov rax, rbx
.bn_guard_refuse:
    mov rdi, rax
    call gpguard.gpuperf_guard_err_str
    mov rdi, rax
    call io.write_cstr
    call io.write_nl
    jmp .main_err

.bn_close_err:
    lea rdi, [g_live_dev]
    call gplive.gpuperf_live_close
    jmp .main_err

.dispatch_cli:
    lea rdi, [r12 - 1]
    lea rsi, [r13 + 8]
    mov rdx, r14
    lea rcx, [g_scratch]
    call gpcmds.gpuperf_dispatch_argv
    mov edi, eax
    jmp .main_exit

.main_usage:
    lea rdi, [rel s_drv_usage]
    call io.write_cstr
    mov edi, 1
    jmp .main_exit
.main_err:
    mov edi, 1
.main_exit:
    mov eax, 231                    // exit_group
    syscall

emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit apm4.text
emit acs.text
emit psys.text
emit io.text
emit sidecar.text
emit eff.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit rdr.text
emit lio.text
emit pf.text
emit klook.text
emit pm4dec.text
emit gppm4.text
emit sqtt.text
emit spm.text
emit gpktr.text
emit gpguard.text
emit gplive.text
emit gprep.text
emit gpcmds.text
emit rgpw.text

align 8
s_cmd_selftest:    byte "selftest", 0
s_cmd_dump_pm4:    byte "dump-pm4", 0
s_cmd_test_guards: byte "test-guards", 0
s_pm4_mode_spm:    byte "spm", 0
s_pm4_mode_sqtt:   byte "sqtt", 0
s_pm4_mode_td:     byte "teardown", 0
s_tg_ok:           byte "GUARD_OK", 10, 0
s_tg_err:          byte "GUARD_ERR: ", 0
s_cmd_audit:       byte "audit", 0
s_cmd_dec_sqtt: byte "decode-sqtt", 0
s_cmd_dec_spm:  byte "decode-spm", 0
s_cmd_exp_rgp:  byte "export-rgp", 0
s_cmd_bench:    byte "bench", 0
s_opt_dfg:     byte "--defogger", 0
s_opt_shid:     byte "--shader-id", 0
s_opt_shbase:   byte "--shader-base", 0
s_opt_rgp_sh:   byte "--shader", 0
s_opt_rgp_asic: byte "--asic", 0
s_asic_1036:    byte "gfx1036", 0
s_opt_b_rgp:    byte "--export-rgp", 0
s_rgp_ok:       byte "RGP_EXPORT_OK", 10, 0
s_opt_b_dev:    byte "--dev", 0
s_opt_b_mode:   byte "--mode", 0
s_opt_b_sqtt:   byte "--sqtt", 0
s_opt_b_spm:    byte "--spm", 0
s_opt_b_o:      byte "-o", 0
s_opt_b_dsqtt:  byte "--dump-sqtt", 0
s_opt_b_dspm:   byte "--dump-spm", 0
s_opt_b_pstate: byte "--pstate", 0
s_mode_mem:     byte "mem", 0
s_ps_std:       byte "standard", 0
s_b_def_dev:    byte "/dev/dri/renderD128", 0
s_st_pass:      byte "GPUPERF_SELFTEST_PASS", 10, 0
s_st_fail:      byte "GPUPERF_SELFTEST_FAIL", 10, 0
s_aud_kfd1:     byte "kfd_profiler_pmc(gpu_id=57311) errno=", 0
s_aud_kfd2:     byte "kfd_profiler_pmc(gpu_id=6471) errno=", 0
s_drv_usage:    byte "usage: defogger-gpuperf selftest | audit | bench | decode-sqtt | decode-spm | export-rgp | stat | record | report | export", 10, 0

// ---- Compiler-Emitted RDNA2 (GFX10.3) Wave32 Compute Shaders ----
align 16
shader_alu_rdna2:
    emit gp_alu_cs as amd_rdna2
shader_alu_rdna2_end:

align 16
shader_mem_rdna2:
    emit gp_mem_cs as amd_rdna2
shader_mem_rdna2_end:

emit crc.rodata
emit codecs.rodata
emit lio.rodata
emit pf.rodata
emit gppm4.rodata
emit gpktr.rodata
emit gpguard.rodata
emit gplive.rodata
emit gprep.rodata
emit gpcmds.rodata
emit rgpw.rodata
text_end:

align 4096
rw_start:
    emit gplive.data
file_end:
region bss, nobits, align=16
g_pm4_stream:  reserve apm4.AmdPm4Stream, align=8
g_pm4_opts:    reserve pm4dec.Pm4DecodeOpts, align=8
g_pm4_stats:   reserve pm4dec.Pm4DecodeStats, align=8
g_live_dev:    reserve gplive.GpuPerfLiveDev, align=8
g_st_cnt_buf:  reserve gpabi.GpuPerfCounterBuf, align=8
g_st_metrics:  reserve gpabi.GpuPerfMetrics, align=8
g_sqtt_state:  reserve gpabi.SqttDecodeState, align=8
g_sqtt_waves:  reserve gpabi.SqttWaveRec[gpabi.SQTT_MAX_WAVES], align=8
g_sqtt_insts:  reserve gpabi.SqttInstRec[gpabi.SQTT_MAX_INSTS], align=8
g_sqtt_wmap:   reserve i32[32], align=8
g_sqtt_stall:  reserve u64[32], align=8
g_sqtt_pc:     reserve u64[32], align=8
g_spm_samples: reserve gpabi.SpmSampleRec[512], align=8
g_spm_res:     reserve gpabi.SpmDecodeResult, align=8
g_dfg_view:   reserve sidecar.DefoggerView, align=8
g_dfg_buf:    reserve u8[65536], align=16
g_scratch:     reserve u8[65536], align=16
g_ktr_file:    reserve lio.KtrLinuxFile, align=8
g_ktr_cfg:     reserve wr.KtrWriterCfg, align=8
g_ktr_wr:      reserve wr.KtrWriter, align=8
g_ktr_ctx:     reserve gpktr.GpuPerfKtrCtx, align=8
g_ktr_evbuf:   reserve u8[4096], align=16
g_ktr_encbuf:  reserve u8[16384], align=16
g_opt_dfg:    reserve u64, align=8
g_opt_shid:    reserve u32, align=4
g_opt_shbase:  reserve u64, align=8
g_b_dev:       reserve u64, align=8
g_b_mode:      reserve u32, align=4
g_b_flags:     reserve u32, align=4
g_b_pstate:    reserve u32, align=4
g_b_ktr:       reserve u64, align=8
g_b_dsqtt:      reserve u64, align=8
g_b_dspm:       reserve u64, align=8
g_b_rgp:        reserve u64, align=8
g_rgp_asic:     reserve rgpf.RgpAsicInfo, align=8
g_rgp_desc:     reserve rgpf.RgpCaptureDesc, align=8
g_rgp_se:       reserve rgpf.RgpSeTrace, align=8
g_rgp_sqtt_len: reserve u64, align=8
g_rgp_out_path: reserve u64, align=8
g_rgp_spm_path: reserve u64, align=8
g_rgp_sh_path:  reserve u64, align=8
g_rgp_dev_path: reserve u64, align=8
g_rgp_is_1036:  reserve u32, align=4
g_rgp_sh_buf:   reserve u8[8192], align=16
g_rgp_spm_buf:  reserve u8[65536], align=16
g_rgp_out:      reserve u8[262144], align=16
end
emit bss
emit crc.bss
bss_end:
