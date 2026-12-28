// tools/defogger/replay/gpu/commands.asm — Layer 2: CLI Dispatcher for GPU Replay, Reverse & Differential
// Subcommands (under `gpu` in defogger or top-level in standalone `defogger-gpurep`):
//   plan        <capture.ktr> [--submit <n>] [--dispatch <k> --khd <file.khd>]
//   replay      <capture.ktr> [--dev <renderD*>] [--submit <n>] [--dispatch <k> --khd <file.khd>] [--repeat <N>] [--no-verify] [--dry-run]
//   goto        submit <capture.ktr> <n> [--dev <renderD*>] [--dry-run]
//   diff-replay <capture.ktr> --dev-a <renderD*> --dev-b <renderD*> [--submit <n>] [--khd <file.khd>] [--defogger <file.defogger>] [--type u8|u32|i32|f32|u64] [--ulp <n>]
//   diff-cap    <cap_a.ktr> <cap_b.ktr> --khd <file.khd> [--submit <n>] [--defogger <file.defogger>] [--type u8|u32|i32|f32|u64] [--ulp <n>]
// Zero libc, zero global mutable state, 0 bytes emitted on import.

if_arch x86
    bits 64
end

import "std/str.hydro" as str
import "std/os/linux.asm" as linux
import "std/abi/linux.asm" as sys
import "defogger/platform/linux/io.asm" as io
import "defogger/trace/format.asm" as kfmt
import "defogger/trace/reader.asm" as krd
import "defogger/trace/linux_io.asm" as lio
import "defogger/desc/schema.asm" as khd
import "defogger/desc/lookup.asm" as klook
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/diff/types.asm" as dt
import "defogger/diff/gpu_diff.asm" as gdiff
import "defogger/diff/gpu_bufdiff.asm" as gbd
import "defogger/replay/gpu/schema.asm" as rsch
import "defogger/replay/gpu/plan.asm" as gplan
import "defogger/replay/gpu/extract.asm" as __PROT___PROT_EXET_U____
import "defogger/replay/gpu/exec.asm" as __PROT___PROT_EXEEC_U____

// Caller-owned runtime context for GPU replay/diff commands (160 bytes)
struct GpuRepCliCtx
    plan_a:         u64             // +0   GpuReplayPlan* (primary)
    plan_b:         u64             // +8   GpuReplayPlan* (secondary for diff-cap)
    ib_pool_a:      u64             // +16  256 KiB
    ib_pool_a_cap:  u64             // +24
    bo_pool_a:      u64             // +32  1 MiB
    bo_pool_a_cap:  u64             // +40
    ib_pool_b:      u64             // +48  256 KiB
    ib_pool_b_cap:  u64             // +56
    bo_pool_b:      u64             // +64  1 MiB
    bo_pool_b_cap:  u64             // +72
    ktr_scratch:    u64             // +80  16 KiB KtrReader scratch
    ktr_scratch_cap:u64             // +88
    khd_buf:        u64             // +96  256 KiB
    khd_cap:        u64             // +104
    dfg_buf:       u64             // +112 256 KiB
    dfg_cap:       u64             // +120
    aux_buf_a:      u64             // +128 256 KiB (diff-replay BO snapshot A / extracted IB)
    aux_buf_b:      u64             // +136 256 KiB (diff-replay BO snapshot B)
    aux_cap:        u64             // +144
    pkt_buf:        u64             // +152 GpuDiffPacket[512] * 2 (~64 KiB)
end
assert GpuRepCliCtx.SIZE == 160

if_arch x86_64
    contract _gr_parse_u64
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _gr_parse_elem_type
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract _gr_read_file
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract _gr_load_ktr_plan
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 768
        stack_net 0
    end
    contract _gr_print_val_err
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract _gr_cmd_plan
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8704
        stack_net 0
    end
    contract _gr_cmd_replay
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5376
        stack_net 0
    end
    contract _gr_cmd_goto
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1792
        stack_net 0
    end
    contract _gr_cmd_diff_replay
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9248
        stack_net 0
    end
    contract _gr_cmd_diff_cap
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9248
        stack_net 0
    end
    contract dispatch_argv
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 9504
        stack_net 0
    end
end

region rodata, align=8
s_gr_plan:        byte "plan", 0
s_gr_replay:      byte "replay", 0
s_gr_goto:        byte "goto", 0
s_gr_submit_kw:   byte "submit", 0
s_gr_diff_rep:    byte "diff-replay", 0
s_gr_diff_cap:    byte "diff-cap", 0

s_opt_dev:        byte "--dev", 0
s_opt_dev_a:      byte "--dev-a", 0
s_opt_dev_b:      byte "--dev-b", 0
s_opt_submit:     byte "--submit", 0
s_opt_dispatch:   byte "--dispatch", 0
s_opt_khd:        byte "--khd", 0
s_opt_dfg:       byte "--defogger", 0
s_opt_repeat:     byte "--repeat", 0
s_opt_type:       byte "--type", 0
s_opt_ulp:        byte "--ulp", 0
s_opt_dry:        byte "--dry-run", 0
s_opt_nover:      byte "--no-verify", 0
s_def_dev:        byte "/dev/dri/renderD128", 0

s_ty_u8:          byte "u8", 0
s_ty_u32:         byte "u32", 0
s_ty_i32:         byte "i32", 0
s_ty_f32:         byte "f32", 0
s_ty_u64:         byte "u64", 0

s_err_load:       byte "gpureplay: failed to load KTR capture", 10, 0
s_err_khd:        byte "gpureplay: failed to load KHD file", 10, 0
s_err_unavail:    byte "[REFUSED] BO unavailable at capture: handle=", 0
s_err_vacoll:     byte "[REFUSED] GPU VA collision: va_a=", 0
s_err_vacoll_b:   byte " va_b=", 0
s_err_nosub:      byte "[REFUSED] requested submit not found in capture", 10, 0
s_err_nodisp:     byte "[REFUSED] requested dispatch not found in IB", 10, 0
s_err_drm:        byte "gpureplay: DRM device open/ioctl failed", 10, 0
s_err_timeout:    byte "gpureplay: bounded WAIT_CS deadline exceeded", 10, 0
s_err_usage:      byte "usage: gpu plan|replay|goto|diff-replay|diff-cap ...", 10, 0

s_plan_hdr:       byte "[GPU_PLAN] device=", 0
s_plan_bos:       byte " bos=", 0
s_plan_vas:       byte " vas=", 0
s_plan_subs:      byte " submits=", 0
s_plan_ibs:       byte " ibs=", 0
s_plan_snaps:     byte " snaps=", 0
s_plan_ok:        byte " status=valid", 10, 0
s_disp_line:      byte "  dispatch #", 0
s_disp_shva:      byte " shader_va=", 0
s_disp_grid:      byte " grid=", 0
s_disp_x:         byte "x", 0
s_disp_regs:      byte " tracked_regs=", 0
s_ext_ok:         byte "[GPU_EXTRACT] dispatch=#", 0
s_ext_bytes:      byte " ib_bytes=", 0
s_ext_regs:       byte " tracked_regs=", 0

s_rep_run:        byte "[GPU_REPLAY] run=", 0
s_rep_dev:        byte " dev=", 0
s_rep_sub:        byte " submit=", 0
s_rep_ns:         byte " elapsed_ns=", 0
s_rep_ver_ok:     byte " verify=bit-exact bytes=", 0
s_rep_ver_skip:   byte " verify=skipped", 10, 0
s_rep_ver_mis:    byte " verify=MISMATCH bo=", 0
s_rep_off:        byte " off=", 0
s_rep_dry:        byte "[GPU_REPLAY] dry-run ok", 10, 0

s_goto_ok:        byte "[GPU_GOTO] submit=", 0
s_goto_dry:       byte " mode=dry-run", 10, 0
s_goto_live:      byte " status=ok verified_bytes=", 0

s_dr_match:       byte "[GPU_DIFF_REPLAY_MATCH] dev_a=", 0
s_dr_devb:        byte " dev_b=", 0
s_dr_bos:         byte " bos=", 0
s_dr_bytes:       byte " bytes=", 0
s_dr_ulp:         byte " max_ulp=", 0
s_buf_diff:       byte "[GPU_BUF_DIFF] bo=", 0
s_buf_va:         byte " va=", 0
s_buf_idx:        byte " first_idx=", 0
s_buf_boff:       byte " byte_off=", 0
s_buf_va_v:       byte " val_a=", 0
s_buf_vb_v:       byte " val_b=", 0
s_buf_ulp:        byte " ulp=", 0
s_buf_cnt:        byte " total_diffs=", 0
s_attr_disp:      byte "  writer: dispatch=#", 0
s_attr_slot:      byte " buf_slot=", 0
s_attr_sh:        byte " shader=", 0
s_attr_src:       byte " source=", 0
s_attr_colon:     byte ":", 0
s_dc_hdr:         byte "[GPU_DIFF_CAP] submit=", 0
s_dc_match:       byte "[GPU_DIFF_CAP_MATCH] packets and outputs identical", 10, 0
s_dc_diff:        byte "[GPU_DIFF_CAP_DIFF] pkt_diffs=", 0
s_dc_bdiffs:      byte " buf_diffs=", 0
s_nl:             byte 10, 0
end

region text, align=16
if_arch x86_64

// _gr_parse_u64(rdi=cstr) -> rax=u64 (decimal or 0x hex)
_gr_parse_u64:
    xor eax, eax
    xor r8d, r8d
    test rdi, rdi
    jz .pu_done
    mov cl, byte [rdi]
    cmp cl, '0'
    jne .pu_dec
    mov dl, byte [rdi + 1]
    cmp dl, 'x'
    je .pu_hex_s
    cmp dl, 'X'
    jne .pu_dec
.pu_hex_s:
    mov r8d, 2
.pu_hex:
    movzx ecx, byte [rdi + r8]
    test ecx, ecx
    jz .pu_done
    cmp ecx, '0'
    jb .pu_done
    cmp ecx, '9'
    jbe .pu_hd
    cmp ecx, 'a'
    jb .pu_hu
    cmp ecx, 'f'
    jbe .pu_hl
    jmp .pu_done
.pu_hu:
    cmp ecx, 'A'
    jb .pu_done
    cmp ecx, 'F'
    ja .pu_done
    sub ecx, 'A' - 10
    jmp .pu_ha
.pu_hl:
    sub ecx, 'a' - 10
    jmp .pu_ha
.pu_hd:
    sub ecx, '0'
.pu_ha:
    shl rax, 4
    or rax, rcx
    inc r8
    jmp .pu_hex
.pu_dec:
    movzx ecx, byte [rdi + r8]
    test ecx, ecx
    jz .pu_done
    cmp ecx, '0'
    jb .pu_done
    cmp ecx, '9'
    ja .pu_done
    sub ecx, '0'
    imul rax, rax, 10
    add rax, rcx
    inc r8
    jmp .pu_dec
.pu_done:
    ret

// _gr_parse_elem_type(rdi=cstr) -> rax=BUF_ELEM_* (default BUF_ELEM_U32)
_gr_parse_elem_type:
    push rbx
    mov rbx, rdi
    lea rsi, [rel s_ty_u8]
    call str.eq
    test rax, rax
    jnz .et_u8
    mov rdi, rbx
    lea rsi, [rel s_ty_i32]
    call str.eq
    test rax, rax
    jnz .et_i32
    mov rdi, rbx
    lea rsi, [rel s_ty_f32]
    call str.eq
    test rax, rax
    jnz .et_f32
    mov rdi, rbx
    lea rsi, [rel s_ty_u64]
    call str.eq
    test rax, rax
    jnz .et_u64
    mov eax, rsch.BUF_ELEM_U32
    pop rbx
    ret
.et_u8:
    mov eax, rsch.BUF_ELEM_U8
    pop rbx
    ret
.et_i32:
    mov eax, rsch.BUF_ELEM_I32
    pop rbx
    ret
.et_f32:
    mov eax, rsch.BUF_ELEM_F32
    pop rbx
    ret
.et_u64:
    mov eax, rsch.BUF_ELEM_U64
    pop rbx
    ret

// _gr_read_file(rdi=path, rsi=buf, rdx=cap) -> rax=bytes_read or -1
_gr_read_file:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rsi
    mov r13, rdx
    mov rsi, rdi
    mov rdi, sys.AT_FDCWD
    mov edx, sys.O_RDONLY | sys.O_CLOEXEC
    xor ecx, ecx
    call linux.openat
    test rax, rax
    js .rf_err
    mov rbx, rax
    xor r14d, r14d
.rf_lp:
    cmp r14, r13
    jae .rf_done
    mov rdi, rbx
    lea rsi, [r12 + r14]
    mov rdx, r13
    sub rdx, r14
    call linux.read
    test rax, rax
    jle .rf_done
    add r14, rax
    jmp .rf_lp
.rf_done:
    mov rdi, rbx
    call linux.close
    mov rax, r14
    jmp .rf_ret
.rf_err:
    mov rax, -1
.rf_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gr_load_ktr_plan(rdi=GpuRepCliCtx*, rsi=path, rdx=GpuReplayPlan*, rcx=ib_pool, r8=bo_pool, r9=ib_cap_packed) -> rax=GREP_OK or err
// Initializes plan (with ctx->ib_pool_a_cap / bo_pool_a_cap) and loads all KGRP chunks from KTR file at path.
_gr_load_ktr_plan:
    push rbx
    push r12
    push r13
    sub rsp, 240                // [rsp+0..95]=KtrReader(96B), [rsp+96..119]=KtrLinuxFile(24B)
    mov rbx, rdi                // ctx
    mov r12, rsi                // path
    mov r13, rdx                // plan

    mov rdi, r13
    mov rsi, rcx                // ib_pool
    mov rdx, qword [rbx + GpuRepCliCtx.ib_pool_a_cap]
    mov rcx, r8                 // bo_pool
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_a_cap]
    call gplan.init

    // Open KTR file read-only into KtrLinuxFile at [rsp+96]
    mov rdi, sys.AT_FDCWD
    mov rsi, r12
    mov edx, sys.O_RDONLY | sys.O_CLOEXEC
    xor ecx, ecx
    call linux.openat
    test rax, rax
    js .lkp_err
    mov qword [rsp + 96 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 96 + lio.KtrLinuxFile.write_pos], 0

    // Open KtrReader
    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 96]
    mov rcx, qword [rbx + GpuRepCliCtx.ktr_scratch]
    mov r8, qword [rbx + GpuRepCliCtx.ktr_scratch_cap]
    call krd.open
    test rax, rax
    jnz .lkp_close_err

    mov rdi, r13
    lea rsi, [rsp + 0]
    call gplan.load_trace
    push rax
    mov rdi, qword [rsp + 104 + lio.KtrLinuxFile.fd]
    call linux.close
    pop rax
    jmp .lkp_ret

.lkp_close_err:
    mov rdi, qword [rsp + 96 + lio.KtrLinuxFile.fd]
    call linux.close
.lkp_err:
    mov rax, rsch.GREP_ERR_IO
.lkp_ret:
    add rsp, 240
    pop r13
    pop r12
    pop rbx
    ret

// _gr_print_val_err(rdi=GpuReplayPlan*, rsi=err_code)
_gr_print_val_err:
    push rbx
    mov rbx, rdi
    cmp rsi, rsch.GREP_ERR_BO_UNAVAIL
    je .pve_unavail
    cmp rsi, rsch.GREP_ERR_VA_COLLISION
    je .pve_vacoll
    cmp rsi, rsch.GREP_ERR_NO_SUBMIT
    je .pve_nosub
    cmp rsi, rsch.GREP_ERR_NO_DISPATCH
    je .pve_nodisp
    cmp rsi, rsch.GREP_ERR_TIMEOUT
    je .pve_to
    lea rdi, [rel s_err_drm]
    call io.write_cstr
    pop rbx
    ret
.pve_unavail:
    lea rdi, [rel s_err_unavail]
    call io.write_cstr
    mov edi, dword [rbx + rsch.GpuReplayPlan.err_bo_handle]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    pop rbx
    ret
.pve_vacoll:
    lea rdi, [rel s_err_vacoll]
    call io.write_cstr
    mov rdi, qword [rbx + rsch.GpuReplayPlan.err_va_a]
    call io.write_hex64
    lea rdi, [rel s_err_vacoll_b]
    call io.write_cstr
    mov rdi, qword [rbx + rsch.GpuReplayPlan.err_va_b]
    call io.write_hex64
    lea rdi, [rel s_nl]
    call io.write_cstr
    pop rbx
    ret
.pve_nosub:
    lea rdi, [rel s_err_nosub]
    call io.write_cstr
    pop rbx
    ret
.pve_nodisp:
    lea rdi, [rel s_err_nodisp]
    call io.write_cstr
    pop rbx
    ret
.pve_to:
    lea rdi, [rel s_err_timeout]
    call io.write_cstr
    pop rbx
    ret

// _gr_cmd_plan(rdi=ctx, rsi=argc, rdx=argv) -> rax=0 ok, non-zero err
// argv[0] = "plan", argv[1] = capture.ktr, opts: --submit <n>, --dispatch <k>, --khd <file.khd>
_gr_cmd_plan:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 3776               // [rsp+0..3583]=GpuDispatchInfo[32] (3584B), [rsp+3584..3615]=GpuExtractCfg(32B), [rsp+3616..3743]=locals
    mov rbx, rdi                // ctx
    mov r12, rsi                // argc
    mov r13, rdx                // argv

    cmp r12, 2
    jb .pl_usage
    mov rax, qword [r13 + 8]    // ktr_path
    mov qword [rsp + 3616], rax
    mov dword [rsp + 3624], -1  // submit_filter = -1 (all)
    mov dword [rsp + 3628], -1  // dispatch_idx = -1 (none)
    mov qword [rsp + 3632], 0   // khd_path = NULL

    mov r14d, 2
.pl_opt:
    cmp r14, r12
    jae .pl_run
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_submit]
    call str.eq
    test rax, rax
    jnz .pl_o_sub
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dispatch]
    call str.eq
    test rax, rax
    jnz .pl_o_disp
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_khd]
    call str.eq
    test rax, rax
    jnz .pl_o_khd
    inc r14
    jmp .pl_opt
.pl_o_sub:
    inc r14
    cmp r14, r12
    jae .pl_run
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 3624], eax
    inc r14
    jmp .pl_opt
.pl_o_disp:
    inc r14
    cmp r14, r12
    jae .pl_run
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 3628], eax
    inc r14
    jmp .pl_opt
.pl_o_khd:
    inc r14
    cmp r14, r12
    jae .pl_run
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3632], rax
    inc r14
    jmp .pl_opt

.pl_run:
    mov rdi, rbx
    mov rsi, qword [rsp + 3616]
    mov rdx, qword [rbx + GpuRepCliCtx.plan_a]
    mov rcx, qword [rbx + GpuRepCliCtx.ib_pool_a]
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_a]
    xor r9d, r9d
    call _gr_load_ktr_plan
    test rax, rax
    jnz .pl_load_err

    mov r15, qword [rbx + GpuRepCliCtx.plan_a]
    mov rdi, r15
    mov esi, dword [rsp + 3624]
    call gplan.validate
    test rax, rax
    jz .pl_valid
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .pl_ret

.pl_valid:
    lea rdi, [rel s_plan_hdr]
    call io.write_cstr
    mov edi, dword [r15 + rsch.GpuReplayPlan.device_id]
    call io.write_hex64
    lea rdi, [rel s_plan_bos]
    call io.write_cstr
    mov edi, dword [r15 + rsch.GpuReplayPlan.bo_cnt]
    call io.write_dec64
    lea rdi, [rel s_plan_vas]
    call io.write_cstr
    mov edi, dword [r15 + rsch.GpuReplayPlan.va_cnt]
    call io.write_dec64
    lea rdi, [rel s_plan_subs]
    call io.write_cstr
    mov edi, dword [r15 + rsch.GpuReplayPlan.submit_cnt]
    call io.write_dec64
    lea rdi, [rel s_plan_ibs]
    call io.write_cstr
    mov edi, dword [r15 + rsch.GpuReplayPlan.ib_cnt]
    call io.write_dec64
    lea rdi, [rel s_plan_snaps]
    call io.write_cstr
    mov edi, dword [r15 + rsch.GpuReplayPlan.snap_cnt]
    call io.write_dec64
    lea rdi, [rel s_plan_ok]
    call io.write_cstr

    // If --khd supplied, scan dispatches on target submit (default 0)
    mov rdi, qword [rsp + 3632]
    test rdi, rdi
    jz .pl_ok
    mov rsi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov rdx, qword [rbx + GpuRepCliCtx.khd_cap]
    call _gr_read_file
    test rax, rax
    jle .pl_khd_err

    // Select submit (default 0)
    mov eax, dword [rsp + 3624]
    cmp eax, -1
    jne .pl_s_ok
    xor eax, eax
.pl_s_ok:
    cmp eax, dword [r15 + rsch.GpuReplayPlan.submit_cnt]
    jae .pl_ok
    imul rax, rax, rsch.GpuReplaySubmit.SIZE
    lea rcx, [r15 + rsch.GpuReplayPlan.submits]
    add rcx, rax
    cmp dword [rcx + rsch.GpuReplaySubmit.num_ibs], 0
    je .pl_ok
    mov eax, dword [rcx + rsch.GpuReplaySubmit.first_ib]
    imul rax, rax, rsch.GpuReplayIb.SIZE
    lea rdx, [r15 + rsch.GpuReplayPlan.ibs]
    add rdx, rax                // primary GpuReplayIb*
    mov r8d, dword [rdx + rsch.GpuReplayIb.pool_off]
    add r8, qword [r15 + rsch.GpuReplayPlan.ib_pool_ptr]
    mov r9d, dword [rdx + rsch.GpuReplayIb.pool_len]
    mov qword [rsp + 3640], r8  // ib_ptr
    mov qword [rsp + 3648], r9  // ib_len

    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, r8
    mov rcx, r9
    mov r8, rsp                 // GpuDispatchInfo[32]
    mov r9d, 32
    call __PROT___PROT_EXET_U____.scan_dispatches
    mov r14d, eax               // disp_cnt
    xor r12d, r12d
.pl_disp_lp:
    cmp r12d, r14d
    jae .pl_try_ext
    imul r13, r12, rsch.GpuDispatchInfo.SIZE
    add r13, rsp
    lea rdi, [rel s_disp_line]
    call io.write_cstr
    mov edi, dword [r13 + rsch.GpuDispatchInfo.dispatch_idx]
    call io.write_dec64
    lea rdi, [rel s_disp_shva]
    call io.write_cstr
    mov rdi, qword [r13 + rsch.GpuDispatchInfo.shader_gpu_va]
    call io.write_hex64
    lea rdi, [rel s_disp_grid]
    call io.write_cstr
    mov edi, dword [r13 + rsch.GpuDispatchInfo.grid_x]
    call io.write_dec64
    lea rdi, [rel s_disp_x]
    call io.write_cstr
    mov edi, dword [r13 + rsch.GpuDispatchInfo.grid_y]
    call io.write_dec64
    lea rdi, [rel s_disp_x]
    call io.write_cstr
    mov edi, dword [r13 + rsch.GpuDispatchInfo.grid_z]
    call io.write_dec64
    lea rdi, [rel s_disp_regs]
    call io.write_cstr
    mov edi, dword [r13 + rsch.GpuDispatchInfo.tracked_regs]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    inc r12d
    jmp .pl_disp_lp

.pl_try_ext:
    mov eax, dword [rsp + 3628]
    cmp eax, -1
    je .pl_ok
    mov dword [rsp + 3584 + __PROT___PROT_EXET_U____.GpuExtractCfg.target_idx], eax
    mov dword [rsp + 3584 + __PROT___PROT_EXET_U____.GpuExtractCfg._pad0], 0
    mov rax, qword [rbx + GpuRepCliCtx.aux_buf_a]
    mov qword [rsp + 3584 + __PROT___PROT_EXET_U____.GpuExtractCfg.out_ib_buf], rax
    mov rax, qword [rbx + GpuRepCliCtx.aux_cap]
    mov qword [rsp + 3584 + __PROT___PROT_EXET_U____.GpuExtractCfg.out_ib_cap], rax
    mov qword [rsp + 3584 + __PROT___PROT_EXET_U____.GpuExtractCfg.out_info], rsp
    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, qword [rsp + 3640]
    mov rcx, qword [rsp + 3648]
    lea r8, [rsp + 3584]
    call __PROT___PROT_EXET_U____.extract_dispatch
    test rax, rax
    js .pl_ext_err
    mov r14, rax
    lea rdi, [rel s_ext_ok]
    call io.write_cstr
    mov edi, dword [rsp + 3628]
    call io.write_dec64
    lea rdi, [rel s_ext_bytes]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [rel s_ext_regs]
    call io.write_cstr
    mov edi, dword [rsp + rsch.GpuDispatchInfo.tracked_regs]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    jmp .pl_ok

.pl_ext_err:
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .pl_ret
.pl_khd_err:
    lea rdi, [rel s_err_khd]
    call io.write_cstr
    mov eax, 1
    jmp .pl_ret
.pl_load_err:
    lea rdi, [rel s_err_load]
    call io.write_cstr
    mov eax, 1
    jmp .pl_ret
.pl_usage:
    lea rdi, [rel s_err_usage]
    call io.write_cstr
    mov eax, 2
    jmp .pl_ret
.pl_ok:
    xor eax, eax
.pl_ret:
    add rsp, 3776
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gr_cmd_replay(rdi=ctx, rsi=argc, rdx=argv) -> rax=0 ok, non-zero err
_gr_cmd_replay:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 368                // [rsp+0..63]=GpuReplayDev, [rsp+64..175]=GpuDispatchInfo(112B), [rsp+176..207]=GpuExtractCfg(32B), [rsp+208..351]=locals
    mov rbx, rdi                // ctx
    mov r12, rsi                // argc
    mov r13, rdx                // argv

    cmp r12, 2
    jb .rp_usage
    mov rax, qword [r13 + 8]    // ktr_path
    mov qword [rsp + 208], rax
    lea rax, [rel s_def_dev]
    mov qword [rsp + 216], rax  // dev_path
    mov dword [rsp + 224], -1   // submit_filter = -1 (all)
    mov dword [rsp + 228], -1   // dispatch_idx = -1
    mov qword [rsp + 232], 0    // khd_path = NULL
    mov dword [rsp + 240], 1    // repeat = 1
    mov dword [rsp + 244], 0    // dry_run = 0
    mov dword [rsp + 248], 0    // no_verify = 0
    mov dword [rsp + 252], 0    // extracted_ib_bytes = 0

    mov r14d, 2
.rp_opt:
    cmp r14, r12
    jae .rp_load
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dev]
    call str.eq
    test rax, rax
    jnz .rp_o_dev
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_submit]
    call str.eq
    test rax, rax
    jnz .rp_o_sub
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dispatch]
    call str.eq
    test rax, rax
    jnz .rp_o_disp
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_khd]
    call str.eq
    test rax, rax
    jnz .rp_o_khd
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_repeat]
    call str.eq
    test rax, rax
    jnz .rp_o_rep
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dry]
    call str.eq
    test rax, rax
    jnz .rp_o_dry
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_nover]
    call str.eq
    test rax, rax
    jnz .rp_o_nover
    inc r14
    jmp .rp_opt
.rp_o_dev:
    inc r14
    cmp r14, r12
    jae .rp_load
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 216], rax
    inc r14
    jmp .rp_opt
.rp_o_sub:
    inc r14
    cmp r14, r12
    jae .rp_load
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 224], eax
    inc r14
    jmp .rp_opt
.rp_o_disp:
    inc r14
    cmp r14, r12
    jae .rp_load
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 228], eax
    inc r14
    jmp .rp_opt
.rp_o_khd:
    inc r14
    cmp r14, r12
    jae .rp_load
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 232], rax
    inc r14
    jmp .rp_opt
.rp_o_rep:
    inc r14
    cmp r14, r12
    jae .rp_load
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    test eax, eax
    jnz .rp_rep_nz
    mov eax, 1
.rp_rep_nz:
    mov dword [rsp + 240], eax
    inc r14
    jmp .rp_opt
.rp_o_dry:
    mov dword [rsp + 244], 1
    inc r14
    jmp .rp_opt
.rp_o_nover:
    mov dword [rsp + 248], 1
    inc r14
    jmp .rp_opt

.rp_load:
    mov rdi, rbx
    mov rsi, qword [rsp + 208]
    mov rdx, qword [rbx + GpuRepCliCtx.plan_a]
    mov rcx, qword [rbx + GpuRepCliCtx.ib_pool_a]
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_a]
    xor r9d, r9d
    call _gr_load_ktr_plan
    test rax, rax
    jnz .rp_load_err

    mov r15, qword [rbx + GpuRepCliCtx.plan_a]
    mov rdi, r15
    mov esi, dword [rsp + 224]
    call gplan.validate
    test rax, rax
    jz .rp_val_ok
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .rp_ret

.rp_val_ok:
    // Optional single-dispatch extraction
    cmp dword [rsp + 228], -1
    je .rp_chk_dry
    mov rdi, qword [rsp + 232]
    test rdi, rdi
    jz .rp_khd_err
    mov rsi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov rdx, qword [rbx + GpuRepCliCtx.khd_cap]
    call _gr_read_file
    test rax, rax
    jle .rp_khd_err

    mov eax, dword [rsp + 224]
    cmp eax, -1
    jne .rp_esub_ok
    xor eax, eax
    mov dword [rsp + 224], 0
.rp_esub_ok:
    imul rax, rax, rsch.GpuReplaySubmit.SIZE
    lea rcx, [r15 + rsch.GpuReplayPlan.submits]
    add rcx, rax
    mov eax, dword [rcx + rsch.GpuReplaySubmit.first_ib]
    imul rax, rax, rsch.GpuReplayIb.SIZE
    lea rdx, [r15 + rsch.GpuReplayPlan.ibs]
    add rdx, rax
    mov r8d, dword [rdx + rsch.GpuReplayIb.pool_off]
    add r8, qword [r15 + rsch.GpuReplayPlan.ib_pool_ptr]
    mov r9d, dword [rdx + rsch.GpuReplayIb.pool_len]

    mov eax, dword [rsp + 228]
    mov dword [rsp + 176 + __PROT___PROT_EXET_U____.GpuExtractCfg.target_idx], eax
    mov dword [rsp + 176 + __PROT___PROT_EXET_U____.GpuExtractCfg._pad0], 0
    mov rax, qword [rbx + GpuRepCliCtx.aux_buf_a]
    mov qword [rsp + 176 + __PROT___PROT_EXET_U____.GpuExtractCfg.out_ib_buf], rax
    mov rax, qword [rbx + GpuRepCliCtx.aux_cap]
    mov qword [rsp + 176 + __PROT___PROT_EXET_U____.GpuExtractCfg.out_ib_cap], rax
    lea rax, [rsp + 64]
    mov qword [rsp + 176 + __PROT___PROT_EXET_U____.GpuExtractCfg.out_info], rax

    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, r8
    mov rcx, r9
    lea r8, [rsp + 176]
    call __PROT___PROT_EXET_U____.extract_dispatch
    test rax, rax
    js .rp_ext_err
    mov dword [rsp + 252], eax

.rp_chk_dry:
    cmp dword [rsp + 244], 0
    je .rp_live
    lea rdi, [rel s_rep_dry]
    call io.write_cstr
    xor eax, eax
    jmp .rp_ret

.rp_live:
    // Open render node & recreate BOs at captured VAs
    mov rdi, rsp
    mov rsi, qword [rsp + 216]
    call __PROT___PROT_EXEEC_U____.open
    test rax, rax
    jnz .rp_drm_err

    mov rdi, rsp
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.recreate_bos
    test rax, rax
    jnz .rp_close_err

    // If extracted dispatch IB, upload into scratch BO
    mov ecx, dword [rsp + 252]
    test ecx, ecx
    jz .rp_runs_init
    mov rdi, qword [rsp + __PROT___PROT_EXEEC_U____.GpuReplayDev.scratch_cpu_va]
    test rdi, rdi
    jz .rp_close_err
    mov rsi, qword [rbx + GpuRepCliCtx.aux_buf_a]
    xor edx, edx
.rp_up_sc:
    cmp edx, ecx
    jae .rp_runs_init
    mov al, byte [rsi + rdx]
    mov byte [rdi + rdx], al
    inc edx
    jmp .rp_up_sc

.rp_runs_init:
    mov dword [rsp + 256], 0    // rep_i = 0
    mov dword [rsp + 260], 0    // any_mismatch = 0
.rp_rep_lp:
    mov eax, dword [rsp + 256]
    cmp eax, dword [rsp + 240]
    jae .rp_live_done

    // Determine submit range [sub_start..sub_end]
    mov eax, dword [rsp + 224]
    cmp eax, -1
    je .rp_all_subs
    mov dword [rsp + 264], eax  // sub_cur
    mov dword [rsp + 268], eax  // sub_end
    jmp .rp_sub_lp
.rp_all_subs:
    mov dword [rsp + 264], 0
    mov eax, dword [r15 + rsch.GpuReplayPlan.submit_cnt]
    dec eax
    mov dword [rsp + 268], eax

.rp_sub_lp:
    mov r14d, dword [rsp + 264]
    cmp r14d, dword [rsp + 268]
    ja .rp_rep_nx

    // Restore pre-submit BO state
    mov rdi, rsp
    mov rsi, r15
    mov edx, r14d
    call __PROT___PROT_EXEEC_U____.restore_submit

    // Submit & wait (either full IB or extracted dispatch scratch IB)
    xor ecx, ecx
    xor r8d, r8d
    cmp dword [rsp + 252], 0
    je .rp_do_sub
    mov rcx, qword [rsp + __PROT___PROT_EXEEC_U____.GpuReplayDev.scratch_gpu_va]
    mov r8d, dword [rsp + 252]
.rp_do_sub:
    mov rdi, rsp
    mov rsi, r15
    mov edx, r14d
    lea r9, [rsp + 272]         // elapsed_ns
    call __PROT___PROT_EXEEC_U____.submit_wait
    test rax, rax
    jnz .rp_close_err

    // Print run summary
    lea rdi, [rel s_rep_run]
    call io.write_cstr
    mov edi, dword [rsp + 256]
    call io.write_dec64
    lea rdi, [rel s_rep_dev]
    call io.write_cstr
    mov edi, dword [rsp + __PROT___PROT_EXEEC_U____.GpuReplayDev.device_id]
    call io.write_hex64
    lea rdi, [rel s_rep_sub]
    call io.write_cstr
    mov edi, r14d
    call io.write_dec64
    lea rdi, [rel s_rep_ns]
    call io.write_cstr
    mov rdi, qword [rsp + 272]
    call io.write_dec64

    // Verify post-submit BOs unless --no-verify or single-dispatch extract
    cmp dword [rsp + 248], 0
    jne .rp_vskip
    cmp dword [rsp + 252], 0
    jne .rp_vskip

    mov rdi, rsp
    mov rsi, r15
    mov edx, r14d
    lea rcx, [rsp + 280]        // checked_bytes
    lea r8, [rsp + 288]         // mismatch_bo
    lea r9, [rsp + 296]         // mismatch_off
    call __PROT___PROT_EXEEC_U____.verify_post
    test rax, rax
    jnz .rp_vmis

    lea rdi, [rel s_rep_ver_ok]
    call io.write_cstr
    mov rdi, qword [rsp + 280]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    jmp .rp_sub_nx

.rp_vmis:
    mov dword [rsp + 260], 1
    lea rdi, [rel s_rep_ver_mis]
    call io.write_cstr
    mov rdi, qword [rsp + 288]
    call io.write_dec64
    lea rdi, [rel s_rep_off]
    call io.write_cstr
    mov rdi, qword [rsp + 296]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    jmp .rp_sub_nx

.rp_vskip:
    lea rdi, [rel s_rep_ver_skip]
    call io.write_cstr

.rp_sub_nx:
    inc dword [rsp + 264]
    jmp .rp_sub_lp

.rp_rep_nx:
    inc dword [rsp + 256]
    jmp .rp_rep_lp

.rp_live_done:
    mov rdi, rsp
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close
    mov eax, dword [rsp + 260]
    jmp .rp_ret

.rp_close_err:
    push rax
    mov rdi, rsp
    add rdi, 8
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close
    pop rax
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .rp_ret
.rp_ext_err:
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .rp_ret
.rp_drm_err:
    lea rdi, [rel s_err_drm]
    call io.write_cstr
    mov eax, 1
    jmp .rp_ret
.rp_khd_err:
    lea rdi, [rel s_err_khd]
    call io.write_cstr
    mov eax, 1
    jmp .rp_ret
.rp_load_err:
    lea rdi, [rel s_err_load]
    call io.write_cstr
    mov eax, 1
    jmp .rp_ret
.rp_usage:
    lea rdi, [rel s_err_usage]
    call io.write_cstr
    mov eax, 2
.rp_ret:
    add rsp, 368
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gr_cmd_goto(rdi=ctx, rsi=argc, rdx=argv) -> rax=0 ok, non-zero err
// Usage: goto submit <capture.ktr> <n> [--dev <renderD*>] [--dry-run]
_gr_cmd_goto:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 160                // [rsp+0..63]=GpuReplayDev, [rsp+64..143]=locals
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp r12, 4
    jb .gt_usage
    mov rdi, qword [r13 + 8]
    lea rsi, [rel s_gr_submit_kw]
    call str.eq
    test rax, rax
    jz .gt_usage

    mov rax, qword [r13 + 16]
    mov qword [rsp + 64], rax   // ktr_path
    mov rdi, qword [r13 + 24]
    call _gr_parse_u64
    mov dword [rsp + 72], eax   // target_submit
    lea rax, [rel s_def_dev]
    mov qword [rsp + 80], rax   // dev_path
    mov dword [rsp + 88], 0     // dry_run

    mov r14d, 4
.gt_opt:
    cmp r14, r12
    jae .gt_run
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dev]
    call str.eq
    test rax, rax
    jnz .gt_o_dev
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dry]
    call str.eq
    test rax, rax
    jnz .gt_o_dry
    inc r14
    jmp .gt_opt
.gt_o_dev:
    inc r14
    cmp r14, r12
    jae .gt_run
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 80], rax
    inc r14
    jmp .gt_opt
.gt_o_dry:
    mov dword [rsp + 88], 1
    inc r14
    jmp .gt_opt

.gt_run:
    mov rdi, rbx
    mov rsi, qword [rsp + 64]
    mov rdx, qword [rbx + GpuRepCliCtx.plan_a]
    mov rcx, qword [rbx + GpuRepCliCtx.ib_pool_a]
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_a]
    xor r9d, r9d
    call _gr_load_ktr_plan
    test rax, rax
    jnz .gt_load_err

    mov r15, qword [rbx + GpuRepCliCtx.plan_a]
    mov rdi, r15
    mov esi, dword [rsp + 72]
    call gplan.validate
    test rax, rax
    jz .gt_val_ok
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .gt_ret

.gt_val_ok:
    cmp dword [rsp + 88], 0
    je .gt_live
    mov eax, dword [rsp + 72]
    mov dword [r15 + rsch.GpuReplayPlan.cur_submit], eax
    lea rdi, [rel s_goto_ok]
    call io.write_cstr
    mov edi, dword [rsp + 72]
    call io.write_dec64
    lea rdi, [rel s_goto_dry]
    call io.write_cstr
    xor eax, eax
    jmp .gt_ret

.gt_live:
    mov rdi, rsp
    mov rsi, qword [rsp + 80]
    call __PROT___PROT_EXEEC_U____.open
    test rax, rax
    jnz .gt_drm_err
    mov rdi, rsp
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.recreate_bos
    test rax, rax
    jnz .gt_close_err
    mov rdi, rsp
    mov rsi, r15
    mov edx, dword [rsp + 72]
    call __PROT___PROT_EXEEC_U____.goto_submit
    test rax, rax
    jnz .gt_close_err

    mov rdi, rsp
    mov rsi, r15
    mov edx, dword [rsp + 72]
    lea rcx, [rsp + 96]         // checked_bytes
    lea r8, [rsp + 104]
    lea r9, [rsp + 112]
    call __PROT___PROT_EXEEC_U____.verify_post
    push rax
    mov rdi, rsp
    add rdi, 8
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close
    pop rax
    test rax, rax
    jnz .gt_mis

    lea rdi, [rel s_goto_ok]
    call io.write_cstr
    mov edi, dword [rsp + 72]
    call io.write_dec64
    lea rdi, [rel s_goto_live]
    call io.write_cstr
    mov rdi, qword [rsp + 96]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    xor eax, eax
    jmp .gt_ret

.gt_mis:
    mov eax, 1
    jmp .gt_ret
.gt_close_err:
    push rax
    mov rdi, rsp
    add rdi, 8
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close
    pop rax
    mov rdi, r15
    mov rsi, rax
    call _gr_print_val_err
    mov eax, 1
    jmp .gt_ret
.gt_drm_err:
    lea rdi, [rel s_err_drm]
    call io.write_cstr
    mov eax, 1
    jmp .gt_ret
.gt_load_err:
    lea rdi, [rel s_err_load]
    call io.write_cstr
    mov eax, 1
    jmp .gt_ret
.gt_usage:
    lea rdi, [rel s_err_usage]
    call io.write_cstr
    mov eax, 2
.gt_ret:
    add rsp, 160
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gr_cmd_diff_replay(rdi=ctx, rsi=argc, rdx=argv) -> rax=0 match, 1 diff, 2 usage/err
// Runs the same capture on --dev-a and --dev-b, diffs all writable BOs with elem type + ULP tolerance,
// and attributes first differing element to writing dispatch + .defogger shader source line.
_gr_cmd_diff_replay:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4528               // [rsp+0..63]=devA, [rsp+64..127]=devB, [rsp+128..207]=GpuBufDiffResult(80B), [rsp+208..3791]=GpuDispatchInfo[32](3584B), [rsp+3920..4223]=locals, [rsp+4224..4487]=DefoggerView(264B)
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp r12, 2
    jb .dr_usage
    mov rax, qword [r13 + 8]
    mov qword [rsp + 3920], rax // ktr_path
    mov qword [rsp + 3928], 0   // dev_a
    mov qword [rsp + 3936], 0   // dev_b
    mov dword [rsp + 3944], 0   // submit_id = 0
    mov qword [rsp + 3952], 0   // khd_path
    mov qword [rsp + 3960], 0   // dfg_path
    mov dword [rsp + 3968], rsch.BUF_ELEM_U32
    mov dword [rsp + 3972], 0   // ulp_tol = 0
    mov dword [rsp + 3976], 0   // disp_cnt = 0
    mov dword [rsp + 3980], 0   // has_dfg = 0

    mov r14d, 2
.dr_opt:
    cmp r14, r12
    jae .dr_go
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dev_a]
    call str.eq
    test rax, rax
    jnz .dr_o_da
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dev_b]
    call str.eq
    test rax, rax
    jnz .dr_o_db
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_submit]
    call str.eq
    test rax, rax
    jnz .dr_o_sub
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_khd]
    call str.eq
    test rax, rax
    jnz .dr_o_khd
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dfg]
    call str.eq
    test rax, rax
    jnz .dr_o_dfg
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_type]
    call str.eq
    test rax, rax
    jnz .dr_o_ty
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_ulp]
    call str.eq
    test rax, rax
    jnz .dr_o_ulp
    inc r14
    jmp .dr_opt
.dr_o_da:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3928], rax
    inc r14
    jmp .dr_opt
.dr_o_db:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3936], rax
    inc r14
    jmp .dr_opt
.dr_o_sub:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 3944], eax
    inc r14
    jmp .dr_opt
.dr_o_khd:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3952], rax
    inc r14
    jmp .dr_opt
.dr_o_dfg:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3960], rax
    inc r14
    jmp .dr_opt
.dr_o_ty:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_elem_type
    mov dword [rsp + 3968], eax
    inc r14
    jmp .dr_opt
.dr_o_ulp:
    inc r14
    cmp r14, r12
    jae .dr_go
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 3972], eax
    inc r14
    jmp .dr_opt

.dr_go:
    cmp qword [rsp + 3928], 0
    je .dr_usage
    cmp qword [rsp + 3936], 0
    je .dr_usage

    // Load plan
    mov rdi, rbx
    mov rsi, qword [rsp + 3920]
    mov rdx, qword [rbx + GpuRepCliCtx.plan_a]
    mov rcx, qword [rbx + GpuRepCliCtx.ib_pool_a]
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_a]
    xor r9d, r9d
    call _gr_load_ktr_plan
    test rax, rax
    jnz .dr_err
    mov r15, qword [rbx + GpuRepCliCtx.plan_a]
    mov rdi, r15
    mov esi, dword [rsp + 3944]
    call gplan.validate
    test rax, rax
    jnz .dr_err

    // Optional KHD dispatch scan for writer attribution
    mov rdi, qword [rsp + 3952]
    test rdi, rdi
    jz .dr_chk_dfg
    mov rsi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov rdx, qword [rbx + GpuRepCliCtx.khd_cap]
    call _gr_read_file
    test rax, rax
    jle .dr_chk_dfg
    mov eax, dword [rsp + 3944]
    imul rax, rax, rsch.GpuReplaySubmit.SIZE
    lea rcx, [r15 + rsch.GpuReplayPlan.submits]
    mov eax, dword [rcx + rax + rsch.GpuReplaySubmit.first_ib]
    imul rax, rax, rsch.GpuReplayIb.SIZE
    lea rdx, [r15 + rsch.GpuReplayPlan.ibs]
    add rdx, rax
    mov r8d, dword [rdx + rsch.GpuReplayIb.pool_off]
    add r8, qword [r15 + rsch.GpuReplayPlan.ib_pool_ptr]
    mov r9d, dword [rdx + rsch.GpuReplayIb.pool_len]
    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, r8
    mov rcx, r9
    lea r8, [rsp + 208]
    mov r9d, 32
    call __PROT___PROT_EXET_U____.scan_dispatches
    mov dword [rsp + 3976], eax

.dr_chk_dfg:
    mov rdi, qword [rsp + 3960]
    test rdi, rdi
    jz .dr_run_a
    mov rsi, qword [rbx + GpuRepCliCtx.dfg_buf]
    mov rdx, qword [rbx + GpuRepCliCtx.dfg_cap]
    call _gr_read_file
    test rax, rax
    jle .dr_run_a
    mov rdx, rax
    lea rdi, [rsp + 4224]
    mov rsi, qword [rbx + GpuRepCliCtx.dfg_buf]
    call sidecar.parse
    test rax, rax
    jnz .dr_run_a
    mov dword [rsp + 3980], 1

.dr_run_a:
    // Run on dev A -> copy writable BOs into aux_buf_a
    mov rdi, rsp
    mov rsi, qword [rsp + 3928]
    call __PROT___PROT_EXEEC_U____.open
    test rax, rax
    jnz .dr_err
    mov rdi, rsp
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.recreate_bos
    test rax, rax
    jnz .dr_close_a_err
    mov rdi, rsp
    mov rsi, r15
    mov edx, dword [rsp + 3944]
    call __PROT___PROT_EXEEC_U____.goto_submit
    test rax, rax
    jnz .dr_close_a_err

    // Copy all writable BOs sequentially into aux_buf_a (recording total bytes)
    xor r12d, r12d              // bo_i
    xor r13d, r13d              // aux_off
    mov qword [rsp + 3984], 0   // writable_bo_cnt
.dr_cpa:
    cmp r12d, dword [r15 + rsch.GpuReplayPlan.bo_cnt]
    jae .dr_cpa_done
    imul rax, r12, rsch.GpuReplayBo.SIZE
    lea rcx, [r15 + rsch.GpuReplayPlan.bos]
    add rcx, rax
    cmp dword [rcx + rsch.GpuReplayBo.is_writable], 0
    je .dr_cpa_nx
    cmp dword [rcx + rsch.GpuReplayBo.is_mapped_live], 0
    je .dr_cpa_nx
    mov rdx, qword [rcx + rsch.GpuReplayBo.replay_cpu_len]
    lea r8, [r13 + rdx]
    cmp r8, qword [rbx + GpuRepCliCtx.aux_cap]
    ja .dr_cpa_done
    mov rsi, qword [rcx + rsch.GpuReplayBo.replay_cpu_va]
    mov rdi, qword [rbx + GpuRepCliCtx.aux_buf_a]
    add rdi, r13
    xor r9d, r9d
.dr_cpa_b:
    cmp r9, rdx
    jae .dr_cpa_b_end
    mov r10b, byte [rsi + r9]
    mov byte [rdi + r9], r10b
    inc r9
    jmp .dr_cpa_b
.dr_cpa_b_end:
    add r13, rdx
    inc qword [rsp + 3984]
.dr_cpa_nx:
    inc r12d
    jmp .dr_cpa
.dr_cpa_done:
    mov qword [rsp + 3992], r13 // total_bytes
    mov rdi, rsp
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close

    // Run on dev B -> copy writable BOs into aux_buf_b
    lea rdi, [rsp + 64]
    mov rsi, qword [rsp + 3936]
    call __PROT___PROT_EXEEC_U____.open
    test rax, rax
    jnz .dr_err
    lea rdi, [rsp + 64]
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.recreate_bos
    test rax, rax
    jnz .dr_close_b_err
    lea rdi, [rsp + 64]
    mov rsi, r15
    mov edx, dword [rsp + 3944]
    call __PROT___PROT_EXEEC_U____.goto_submit
    test rax, rax
    jnz .dr_close_b_err

    xor r12d, r12d
    xor r13d, r13d
.dr_cpb:
    cmp r12d, dword [r15 + rsch.GpuReplayPlan.bo_cnt]
    jae .dr_cpb_done
    imul rax, r12, rsch.GpuReplayBo.SIZE
    lea rcx, [r15 + rsch.GpuReplayPlan.bos]
    add rcx, rax
    cmp dword [rcx + rsch.GpuReplayBo.is_writable], 0
    je .dr_cpb_nx
    cmp dword [rcx + rsch.GpuReplayBo.is_mapped_live], 0
    je .dr_cpb_nx
    mov rdx, qword [rcx + rsch.GpuReplayBo.replay_cpu_len]
    lea r8, [r13 + rdx]
    cmp r8, qword [rbx + GpuRepCliCtx.aux_cap]
    ja .dr_cpb_done
    mov rsi, qword [rcx + rsch.GpuReplayBo.replay_cpu_va]
    mov rdi, qword [rbx + GpuRepCliCtx.aux_buf_b]
    add rdi, r13
    xor r9d, r9d
.dr_cpb_b:
    cmp r9, rdx
    jae .dr_cpb_b_end
    mov r10b, byte [rsi + r9]
    mov byte [rdi + r9], r10b
    inc r9
    jmp .dr_cpb_b
.dr_cpb_b_end:
    add r13, rdx
.dr_cpb_nx:
    inc r12d
    jmp .dr_cpb
.dr_cpb_done:
    lea rdi, [rsp + 64]
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close

    // Diff aux_buf_a vs aux_buf_b using gpu_buf_diff!
    mov rdi, qword [rbx + GpuRepCliCtx.aux_buf_a]
    mov rsi, qword [rbx + GpuRepCliCtx.aux_buf_b]
    mov rdx, qword [rsp + 3992]
    mov ecx, dword [rsp + 3968]
    mov r8d, dword [rsp + 3972]
    lea r9, [rsp + 128]
    call gbd.gpu_buf_diff
    test rax, rax
    jnz .dr_has_diff

    lea rdi, [rel s_dr_match]
    call io.write_cstr
    mov edi, dword [rsp + __PROT___PROT_EXEEC_U____.GpuReplayDev.device_id]
    call io.write_hex64
    lea rdi, [rel s_dr_devb]
    call io.write_cstr
    mov edi, dword [rsp + 64 + __PROT___PROT_EXEEC_U____.GpuReplayDev.device_id]
    call io.write_hex64
    lea rdi, [rel s_dr_bos]
    call io.write_cstr
    mov rdi, qword [rsp + 3984]
    call io.write_dec64
    lea rdi, [rel s_dr_bytes]
    call io.write_cstr
    mov rdi, qword [rsp + 3992]
    call io.write_dec64
    lea rdi, [rel s_dr_ulp]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.max_ulp_dist]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    xor eax, eax
    jmp .dr_ret

.dr_has_diff:
    lea rdi, [rel s_buf_diff]
    call io.write_cstr
    xor edi, edi
    call io.write_dec64
    lea rdi, [rel s_buf_idx]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.first_diff_idx]
    call io.write_dec64
    lea rdi, [rel s_buf_boff]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.first_diff_byte]
    call io.write_dec64
    lea rdi, [rel s_buf_va_v]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.first_val_a]
    call io.write_hex64
    lea rdi, [rel s_buf_vb_v]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.first_val_b]
    call io.write_hex64
    lea rdi, [rel s_buf_ulp]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.first_ulp_dist]
    call io.write_dec64
    lea rdi, [rel s_buf_cnt]
    call io.write_cstr
    mov rdi, qword [rsp + 128 + rsch.GpuBufDiffResult.diff_count]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr

    // Attribute writer dispatch & shader line if available
    cmp dword [rsp + 3976], 0
    je .dr_ret1
    lea rdi, [rsp + 208]
    mov esi, dword [rsp + 3976]
    mov rdx, qword [r15 + rsch.GpuReplayPlan.bos + rsch.GpuReplayBo.first_gpu_va]
    mov rcx, qword [r15 + rsch.GpuReplayPlan.bos + rsch.GpuReplayBo.size]
    call gbd.gpu_diff_find_writer_dispatch
    test rax, rax
    js .dr_ret1
    mov r14, rax
    mov r12, rdx
    lea rdi, [rel s_attr_disp]
    call io.write_cstr
    mov rdi, r14
    call io.write_dec64
    lea rdi, [rel s_attr_slot]
    call io.write_cstr
    mov rdi, r12
    call io.write_dec64
    cmp dword [rsp + 3980], 0
    je .dr_attr_nl
    lea rdi, [rsp + 4224]
    xor esi, esi
    lea rdx, [rsp + 4000]
    lea rcx, [rsp + 4008]
    call gbd.gpu_diff_resolve_dfg_shader
    test rax, rax
    jz .dr_attr_nl
    mov r13, rax
    cmp qword [rsp + 4000], 0
    je .dr_attr_src
    lea rdi, [rel s_attr_sh]
    call io.write_cstr
    mov rdi, qword [rsp + 4000]
    call io.write_cstr
.dr_attr_src:
    cmp qword [rsp + 4008], 0
    je .dr_attr_nl
    lea rdi, [rel s_attr_src]
    call io.write_cstr
    mov rdi, qword [rsp + 4008]
    call io.write_cstr
    lea rdi, [rel s_attr_colon]
    call io.write_cstr
    mov rdi, r13
    call io.write_dec64
.dr_attr_nl:
    lea rdi, [rel s_nl]
    call io.write_cstr
.dr_ret1:
    mov eax, 1
    jmp .dr_ret

.dr_close_a_err:
    mov rdi, rsp
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close
    jmp .dr_err
.dr_close_b_err:
    lea rdi, [rsp + 64]
    mov rsi, r15
    call __PROT___PROT_EXEEC_U____.close
.dr_err:
    lea rdi, [rel s_err_drm]
    call io.write_cstr
    mov eax, 2
    jmp .dr_ret
.dr_usage:
    lea rdi, [rel s_err_usage]
    call io.write_cstr
    mov eax, 2
.dr_ret:
    add rsp, 4528
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// _gr_cmd_diff_cap(rdi=ctx, rsi=argc, rdx=argv) -> rax=0 identical, 1 diff, 2 err
// Usage: diff-cap <cap_a.ktr> <cap_b.ktr> --khd <file.khd> [--submit <n>] [--defogger <file.defogger>] [--type ...] [--ulp <n>]
_gr_cmd_diff_cap:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4528               // [rsp+0..79]=GpuBufDiffResult(80B), [rsp+80..3663]=GpuDispatchInfo[32](3584B), [rsp+3792..4223]=locals, [rsp+4224..4487]=DefoggerView(264B)
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    cmp r12, 3
    jb .dc_usage
    mov rax, qword [r13 + 8]
    mov qword [rsp + 3792], rax // cap_a
    mov rax, qword [r13 + 16]
    mov qword [rsp + 3800], rax // cap_b
    mov qword [rsp + 3808], 0   // khd_path
    mov qword [rsp + 3816], 0   // dfg_path
    mov dword [rsp + 3824], 0   // submit_id = 0
    mov dword [rsp + 3828], rsch.BUF_ELEM_U32
    mov dword [rsp + 3832], 0   // ulp_tol = 0
    mov dword [rsp + 3836], 0   // has_dfg = 0
    mov dword [rsp + 3840], 0   // disp_cnt = 0

    mov r14d, 3
.dc_opt:
    cmp r14, r12
    jae .dc_go
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_khd]
    call str.eq
    test rax, rax
    jnz .dc_o_khd
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_dfg]
    call str.eq
    test rax, rax
    jnz .dc_o_dfg
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_submit]
    call str.eq
    test rax, rax
    jnz .dc_o_sub
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_type]
    call str.eq
    test rax, rax
    jnz .dc_o_ty
    mov rdi, qword [r13 + r14*8]
    lea rsi, [rel s_opt_ulp]
    call str.eq
    test rax, rax
    jnz .dc_o_ulp
    inc r14
    jmp .dc_opt
.dc_o_khd:
    inc r14
    cmp r14, r12
    jae .dc_go
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3808], rax
    inc r14
    jmp .dc_opt
.dc_o_dfg:
    inc r14
    cmp r14, r12
    jae .dc_go
    mov rax, qword [r13 + r14*8]
    mov qword [rsp + 3816], rax
    inc r14
    jmp .dc_opt
.dc_o_sub:
    inc r14
    cmp r14, r12
    jae .dc_go
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 3824], eax
    inc r14
    jmp .dc_opt
.dc_o_ty:
    inc r14
    cmp r14, r12
    jae .dc_go
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_elem_type
    mov dword [rsp + 3828], eax
    inc r14
    jmp .dc_opt
.dc_o_ulp:
    inc r14
    cmp r14, r12
    jae .dc_go
    mov rdi, qword [r13 + r14*8]
    call _gr_parse_u64
    mov dword [rsp + 3832], eax
    inc r14
    jmp .dc_opt

.dc_go:
    // Load KHD (required for semantic PM4 alignment)
    mov rdi, qword [rsp + 3808]
    test rdi, rdi
    jz .dc_khd_err
    mov rsi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov rdx, qword [rbx + GpuRepCliCtx.khd_cap]
    call _gr_read_file
    test rax, rax
    jle .dc_khd_err

    // Optional .defogger
    mov rdi, qword [rsp + 3816]
    test rdi, rdi
    jz .dc_load_ab
    mov rsi, qword [rbx + GpuRepCliCtx.dfg_buf]
    mov rdx, qword [rbx + GpuRepCliCtx.dfg_cap]
    call _gr_read_file
    test rax, rax
    jle .dc_load_ab
    mov rdx, rax
    lea rdi, [rsp + 4224]
    mov rsi, qword [rbx + GpuRepCliCtx.dfg_buf]
    call sidecar.parse
    test rax, rax
    jnz .dc_load_ab
    mov dword [rsp + 3836], 1

.dc_load_ab:
    mov rdi, rbx
    mov rsi, qword [rsp + 3792]
    mov rdx, qword [rbx + GpuRepCliCtx.plan_a]
    mov rcx, qword [rbx + GpuRepCliCtx.ib_pool_a]
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_a]
    xor r9d, r9d
    call _gr_load_ktr_plan
    test rax, rax
    jnz .dc_load_err

    mov rdi, rbx
    mov rsi, qword [rsp + 3800]
    mov rdx, qword [rbx + GpuRepCliCtx.plan_b]
    mov rcx, qword [rbx + GpuRepCliCtx.ib_pool_b]
    mov r8, qword [rbx + GpuRepCliCtx.bo_pool_b]
    xor r9d, r9d
    call _gr_load_ktr_plan
    test rax, rax
    jnz .dc_load_err

    mov r14, qword [rbx + GpuRepCliCtx.plan_a]
    mov r15, qword [rbx + GpuRepCliCtx.plan_b]
    mov eax, dword [rsp + 3824]
    cmp eax, dword [r14 + rsch.GpuReplayPlan.submit_cnt]
    jae .dc_load_err
    cmp eax, dword [r15 + rsch.GpuReplayPlan.submit_cnt]
    jae .dc_load_err

    lea rdi, [rel s_dc_hdr]
    call io.write_cstr
    mov edi, dword [rsp + 3824]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr

    // 1. KHD Semantic PM4 Packet Diff on primary IB of submit_id
    mov eax, dword [rsp + 3824]
    imul rcx, rax, rsch.GpuReplaySubmit.SIZE
    mov edx, dword [r14 + rsch.GpuReplayPlan.submits + rcx + rsch.GpuReplaySubmit.first_ib]
    imul rdx, rdx, rsch.GpuReplayIb.SIZE
    mov r8d, dword [r14 + rsch.GpuReplayPlan.ibs + rdx + rsch.GpuReplayIb.pool_off]
    add r8, qword [r14 + rsch.GpuReplayPlan.ib_pool_ptr]
    mov r9d, dword [r14 + rsch.GpuReplayPlan.ibs + rdx + rsch.GpuReplayIb.pool_len]
    mov qword [rsp + 3848], r8  // ib_a_ptr
    mov qword [rsp + 3856], r9  // ib_a_len

    mov edx, dword [r15 + rsch.GpuReplayPlan.submits + rcx + rsch.GpuReplaySubmit.first_ib]
    imul rdx, rdx, rsch.GpuReplayIb.SIZE
    mov r10d, dword [r15 + rsch.GpuReplayPlan.ibs + rdx + rsch.GpuReplayIb.pool_off]
    add r10, qword [r15 + rsch.GpuReplayPlan.ib_pool_ptr]
    mov r11d, dword [r15 + rsch.GpuReplayPlan.ibs + rdx + rsch.GpuReplayIb.pool_len]
    mov qword [rsp + 3864], r10 // ib_b_ptr
    mov qword [rsp + 3872], r11 // ib_b_len

    // Scan dispatches in IB A for writer attribution
    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, r8
    mov rcx, r9
    lea r8, [rsp + 80]
    mov r9d, 32
    call __PROT___PROT_EXET_U____.scan_dispatches
    mov dword [rsp + 3840], eax

    // Parse IB A -> pkt_buf[0..511], IB B -> pkt_buf[512..1023]
    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, qword [rsp + 3848]
    mov rcx, qword [rsp + 3856]
    mov r8, qword [rbx + GpuRepCliCtx.pkt_buf]
    mov r9d, 512
    call gdiff.gpu_parse_stream
    mov qword [rsp + 3880], rax // cnt_a

    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov esi, khd.GEN_AMD_GFX103
    mov rdx, qword [rsp + 3864]
    mov rcx, qword [rsp + 3872]
    mov r8, qword [rbx + GpuRepCliCtx.pkt_buf]
    add r8, 512 * dt.GpuDiffPacket.SIZE
    mov r9d, 512
    call gdiff.gpu_parse_stream
    mov qword [rsp + 3888], rax // cnt_b

    mov rdi, qword [rbx + GpuRepCliCtx.khd_buf]
    mov rsi, qword [rbx + GpuRepCliCtx.pkt_buf]
    mov rdx, qword [rsp + 3880]
    mov rcx, qword [rbx + GpuRepCliCtx.pkt_buf]
    add rcx, 512 * dt.GpuDiffPacket.SIZE
    mov r8, qword [rsp + 3888]
    xor r9d, r9d
    call gdiff.gpu_diff_streams
    mov qword [rsp + 3896], rax // pkt_diffs

    // 2. Output BO post-submit snapshot diff across all writable BOs in plan_a
    mov qword [rsp + 3904], 0   // total_buf_diffs
    xor r12d, r12d              // bo_i
.dc_bo_lp:
    cmp r12d, dword [r14 + rsch.GpuReplayPlan.bo_cnt]
    jae .dc_summary
    imul r13, r12, rsch.GpuReplayBo.SIZE
    lea rax, [r14 + rsch.GpuReplayPlan.bos]
    add r13, rax                // GpuReplayBo* in plan_a
    cmp dword [r13 + rsch.GpuReplayBo.is_writable], 0
    je .dc_bo_nx

    mov rdi, r14
    mov esi, dword [rsp + 3824]
    mov edx, dword [r13 + rsch.GpuReplayBo.cap_handle]
    mov ecx, 1                  // is_post = 1
    call gplan.find_snapshot
    test rax, rax
    jz .dc_bo_nx
    mov qword [rsp + 3912], rax // snap_a

    mov rdi, r15
    mov esi, dword [rsp + 3824]
    mov edx, dword [r13 + rsch.GpuReplayBo.cap_handle]
    mov ecx, 1
    call gplan.find_snapshot
    test rax, rax
    jz .dc_bo_nx
    mov r8, rax                 // snap_b
    mov r9, qword [rsp + 3912]  // snap_a

    mov edx, dword [r9 + rsch.GpuBoSnap.pool_len]
    cmp edx, dword [r8 + rsch.GpuBoSnap.pool_len]
    jbe .dc_len_ok
    mov edx, dword [r8 + rsch.GpuBoSnap.pool_len]
.dc_len_ok:
    test edx, edx
    jz .dc_bo_nx

    mov edi, dword [r9 + rsch.GpuBoSnap.pool_off]
    add rdi, qword [r14 + rsch.GpuReplayPlan.bo_pool_ptr]
    mov esi, dword [r8 + rsch.GpuBoSnap.pool_off]
    add rsi, qword [r15 + rsch.GpuReplayPlan.bo_pool_ptr]
    mov ecx, dword [rsp + 3828]
    mov r8d, dword [rsp + 3832]
    mov r9, rsp                 // GpuBufDiffResult
    call gbd.gpu_buf_diff
    test rax, rax
    jz .dc_bo_nx

    add qword [rsp + 3904], rax
    lea rdi, [rel s_buf_diff]
    call io.write_cstr
    mov edi, dword [r13 + rsch.GpuReplayBo.cap_handle]
    call io.write_dec64
    lea rdi, [rel s_buf_va]
    call io.write_cstr
    mov rdi, qword [r13 + rsch.GpuReplayBo.first_gpu_va]
    call io.write_hex64
    lea rdi, [rel s_buf_idx]
    call io.write_cstr
    mov rdi, qword [rsp + rsch.GpuBufDiffResult.first_diff_idx]
    call io.write_dec64
    lea rdi, [rel s_buf_boff]
    call io.write_cstr
    mov rdi, qword [rsp + rsch.GpuBufDiffResult.first_diff_byte]
    call io.write_dec64
    lea rdi, [rel s_buf_va_v]
    call io.write_cstr
    mov rdi, qword [rsp + rsch.GpuBufDiffResult.first_val_a]
    call io.write_hex64
    lea rdi, [rel s_buf_vb_v]
    call io.write_cstr
    mov rdi, qword [rsp + rsch.GpuBufDiffResult.first_val_b]
    call io.write_hex64
    lea rdi, [rel s_buf_ulp]
    call io.write_cstr
    mov rdi, qword [rsp + rsch.GpuBufDiffResult.first_ulp_dist]
    call io.write_dec64
    lea rdi, [rel s_buf_cnt]
    call io.write_cstr
    mov rdi, qword [rsp + rsch.GpuBufDiffResult.diff_count]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr

    // Attribute writer dispatch & .defogger shader source line
    cmp dword [rsp + 3840], 0
    je .dc_bo_nx
    lea rdi, [rsp + 80]
    mov esi, dword [rsp + 3840]
    mov rdx, qword [r13 + rsch.GpuReplayBo.first_gpu_va]
    mov rcx, qword [r13 + rsch.GpuReplayBo.size]
    call gbd.gpu_diff_find_writer_dispatch
    test rax, rax
    js .dc_bo_nx
    mov qword [rsp + 3920], rax // disp_idx
    mov qword [rsp + 3928], rdx // slot
    lea rdi, [rel s_attr_disp]
    call io.write_cstr
    mov rdi, qword [rsp + 3920]
    call io.write_dec64
    lea rdi, [rel s_attr_slot]
    call io.write_cstr
    mov rdi, qword [rsp + 3928]
    call io.write_dec64
    cmp dword [rsp + 3836], 0
    je .dc_attr_nl
    lea rdi, [rsp + 4224]
    xor esi, esi
    lea rdx, [rsp + 3936]
    lea rcx, [rsp + 3944]
    call gbd.gpu_diff_resolve_dfg_shader
    test rax, rax
    jz .dc_attr_nl
    mov qword [rsp + 3952], rax
    cmp qword [rsp + 3936], 0
    je .dc_attr_src
    lea rdi, [rel s_attr_sh]
    call io.write_cstr
    mov rdi, qword [rsp + 3936]
    call io.write_cstr
.dc_attr_src:
    cmp qword [rsp + 3944], 0
    je .dc_attr_nl
    lea rdi, [rel s_attr_src]
    call io.write_cstr
    mov rdi, qword [rsp + 3944]
    call io.write_cstr
    lea rdi, [rel s_attr_colon]
    call io.write_cstr
    mov rdi, qword [rsp + 3952]
    call io.write_dec64
.dc_attr_nl:
    lea rdi, [rel s_nl]
    call io.write_cstr

.dc_bo_nx:
    inc r12d
    jmp .dc_bo_lp

.dc_summary:
    mov rax, qword [rsp + 3896]
    or rax, qword [rsp + 3904]
    jnz .dc_has_diff
    lea rdi, [rel s_dc_match]
    call io.write_cstr
    xor eax, eax
    jmp .dc_ret
.dc_has_diff:
    lea rdi, [rel s_dc_diff]
    call io.write_cstr
    mov rdi, qword [rsp + 3896]
    call io.write_dec64
    lea rdi, [rel s_dc_bdiffs]
    call io.write_cstr
    mov rdi, qword [rsp + 3904]
    call io.write_dec64
    lea rdi, [rel s_nl]
    call io.write_cstr
    mov eax, 1
    jmp .dc_ret

.dc_khd_err:
    lea rdi, [rel s_err_khd]
    call io.write_cstr
    mov eax, 2
    jmp .dc_ret
.dc_load_err:
    lea rdi, [rel s_err_load]
    call io.write_cstr
    mov eax, 2
    jmp .dc_ret
.dc_usage:
    lea rdi, [rel s_err_usage]
    call io.write_cstr
    mov eax, 2
.dc_ret:
    add rsp, 4528
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// gpurep_try_dispatch_argv(rdi=GpuRepCliCtx*, rsi=argc, rdx=argv) -> rax = -1 if not a gpureplay subcmd, else exit_code (>= 0)
dispatch_argv:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    test r12, r12
    jz .td_unhandled
    mov rdi, qword [r13]
    lea rsi, [rel s_gr_plan]
    call str.eq
    test rax, rax
    jnz .td_plan

    mov rdi, qword [r13]
    lea rsi, [rel s_gr_replay]
    call str.eq
    test rax, rax
    jnz .td_replay

    mov rdi, qword [r13]
    lea rsi, [rel s_gr_goto]
    call str.eq
    test rax, rax
    jnz .td_goto

    mov rdi, qword [r13]
    lea rsi, [rel s_gr_diff_rep]
    call str.eq
    test rax, rax
    jnz .td_diff_rep

    mov rdi, qword [r13]
    lea rsi, [rel s_gr_diff_cap]
    call str.eq
    test rax, rax
    jnz .td_diff_cap

.td_unhandled:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

.td_plan:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _gr_cmd_plan
    jmp .td_ret
.td_replay:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _gr_cmd_replay
    jmp .td_ret
.td_goto:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _gr_cmd_goto
    jmp .td_ret
.td_diff_rep:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _gr_cmd_diff_replay
    jmp .td_ret
.td_diff_cap:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _gr_cmd_diff_cap
.td_ret:
    pop r13
    pop r12
    pop rbx
    ret

end
end
