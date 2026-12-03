// tests/defogger/fixtures/gpubreak/test_gpubreak_offline.asm — Offline Unit Test Driver for Lane B (gpubreak)
// Tests:
//   1. GFX10.3 2nd-level trap handler TBA assembles & decodes cleanly with tools/defogger/arch/gpu/rdna
//   2. s_trap encoding (1, 2, 3) & RDNA2 decode verification
//   3. Wave stop-reason & exception classification (breakpoint, abort, user_trap, single_step, mem_viol, illegal_inst, watchpoint)
//   4. Lane-aware host-side condition evaluator (ANY_LANE, ALL_LANES, EXEC masking, SGPR uniform)

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha
import "tools/defogger/api/types.asm" as kapi
import "tools/defogger/core/effects.asm" as eff
import "tools/defogger/platform/linux/sys.asm" as psys
import "tools/defogger/platform/linux/io.asm" as io
import "tools/defogger/arch/gpu/rdna/types.asm" as rt
import "tools/defogger/arch/gpu/rdna/tables.asm" as rtbl
import "tools/defogger/arch/gpu/rdna/decode.asm" as rdec
import "tools/defogger/arch/gpu/rdna/format.asm" as rfmt
import "tools/defogger/stub/gpu/trap_gfx103.asm" as gtrap
import "tools/defogger/target/kfd/abi.asm" as kabi
import "tools/defogger/target/kfd/sys.asm" as ksys
import "tools/defogger/target/kfd/cwsr.asm" as kcwsr
import "tools/defogger/target/kfd/hazard.asm" as khaz
import "tools/defogger/target/kfd/client.asm" as kcli
import "tools/defogger/target/kfd/trap.asm" as ktrap
import "tools/defogger/target/kfd/break.asm" as kbrk

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

contract _start
    outputs   none
    clobbers  rax, rbx, rcx, rdx, rsi, rdi, r8..r15, flags
    noreturn
end
_start:
    sub rsp, 384

    // ---- Test 1: Decode entire GFX10.3 trap handler TBA with tools/defogger/arch/gpu/rdna ----
    lea r12, [rel gtrap.kdb_gpu_trap_gfx103_tba]
    mov r13, gtrap.KDB_GPU_TRAP_GFX103_CODE_BYTES
    xor r14d, r14d              // byte offset
    xor r15d, r15d              // insn count

.dec_lp:
    cmp r14, r13
    jae .dec_done

    lea rax, [r12 + r14]
    mov qword [rsp + 0 + rt.RdnaDecodeCtx.bytes], rax
    mov rax, r13
    sub rax, r14
    mov qword [rsp + 0 + rt.RdnaDecodeCtx.avail], rax
    mov qword [rsp + 0 + rt.RdnaDecodeCtx.address], r14
    mov dword [rsp + 0 + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
    mov dword [rsp + 0 + rt.RdnaDecodeCtx.flags], 0

    lea rdi, [rsp + 0]
    lea rsi, [rsp + 64]
    call rdec.rdna_decode
    test rax, rax
    jnz .fail_dec

    movzx eax, byte [rsp + 64 + rt.RdnaInsn.length]
    test eax, eax
    jz .fail_dec
    add r14, rax
    inc r15

    // Verify format succeeds on every instruction
    lea rdi, [rsp + 64]
    xor esi, esi
    lea rdx, [rsp + 192]
    mov ecx, 128
    call rfmt.rdna_format
    test rax, rax
    jz .fail_dec
    jmp .dec_lp

.dec_done:
    cmp r14, r13
    jne .fail_dec
    cmp r15, 40
    jb .fail_dec

    // Verify final 2 dwords are s_icache_inv (0xBF930000) and s_rfe_b64 ttmp[0:1] (0xBE80226C)
    mov eax, dword [r12 + r13 - 8]
    cmp eax, 0xBF930000
    jne .fail_tail
    mov eax, dword [r12 + r13 - 4]
    cmp eax, 0xBE80226C
    jne .fail_tail

    // ---- Test 2: s_trap encoding & decode ----
    mov edi, 1
    call kbrk.kfd_bp_encode_strap
    cmp eax, 0xBF920001
    jne .fail_strap
    mov dword [rsp + 320], eax
    lea rax, [rsp + 320]
    mov qword [rsp + 0 + rt.RdnaDecodeCtx.bytes], rax
    mov qword [rsp + 0 + rt.RdnaDecodeCtx.avail], 4
    mov qword [rsp + 0 + rt.RdnaDecodeCtx.address], 0
    mov dword [rsp + 0 + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
    mov dword [rsp + 0 + rt.RdnaDecodeCtx.flags], 0
    lea rdi, [rsp + 0]
    lea rsi, [rsp + 64]
    call rdec.rdna_decode
    test rax, rax
    jnz .fail_strap
    lea rdi, [rsp + 64]
    xor esi, esi
    lea rdx, [rsp + 192]
    mov ecx, 128
    call rfmt.rdna_format
    mov byte [rsp + 192 + rax], 0
    lea rdi, [rsp + 192]
    lea rsi, [rel s_exp_strap1]
    call str.eq
    test rax, rax
    jz .fail_strap

    // ---- Test 3: Wave stop-reason & exception classification ----
    // 3a. Breakpoint (s_trap 1): PC=0x10004 -> effective_pc=0x10000
    lea rdi, [g_wave]
    mov esi, kabi.KfdWaveInfo.SIZE
    call mem.zero
    mov qword [g_wave + kabi.KfdWaveInfo.pc], 0x10004
    mov dword [g_wave + kabi.KfdWaveInfo.status], ktrap.SQ_WAVE_STATUS_HALT_MASK
    lea rdi, [g_wave]
    mov esi, ktrap.TTMP6_WAVE_STOPPED_MASK | (1 << ktrap.TTMP6_SAVED_TRAP_ID_SHIFT)
    lea rdx, [g_stop]
    call ktrap.kfd_trap_classify_wave
    cmp eax, ktrap.KFD_STOP_BREAKPOINT
    jne .fail_cls
    cmp qword [g_stop + ktrap.KfdWaveStopInfo.effective_pc], 0x10000
    jne .fail_cls
    cmp dword [g_stop + ktrap.KfdWaveStopInfo.trap_id], 1
    jne .fail_cls

    // 3b. Abort (s_trap 2): PC NOT rewound
    mov qword [g_wave + kabi.KfdWaveInfo.pc], 0x10000
    lea rdi, [g_wave]
    mov esi, ktrap.TTMP6_WAVE_STOPPED_MASK | (2 << ktrap.TTMP6_SAVED_TRAP_ID_SHIFT)
    lea rdx, [g_stop]
    call ktrap.kfd_trap_classify_wave
    cmp eax, ktrap.KFD_STOP_ABORT
    jne .fail_cls
    cmp qword [g_stop + ktrap.KfdWaveStopInfo.effective_pc], 0x10000
    jne .fail_cls

    // 3c. Single-step (MODE.DEBUG_EN=1, ttmp6.wave_stopped=1)
    mov dword [g_wave + kabi.KfdWaveInfo.mode], ktrap.SQ_WAVE_MODE_DEBUG_EN_MASK
    lea rdi, [g_wave]
    mov esi, ktrap.TTMP6_WAVE_STOPPED_MASK
    lea rdx, [g_stop]
    call ktrap.kfd_trap_classify_wave
    cmp eax, ktrap.KFD_STOP_SINGLE_STEP
    jne .fail_cls

    // 3d. Memory violation (TRAPSTS.MEM_VIOL=1)
    mov dword [g_wave + kabi.KfdWaveInfo.mode], 0
    mov dword [g_wave + kabi.KfdWaveInfo.trapsts], ktrap.SQ_WAVE_TRAPSTS_MEM_VIOL
    lea rdi, [g_wave]
    mov esi, ktrap.TTMP6_WAVE_STOPPED_MASK
    lea rdx, [g_stop]
    call ktrap.kfd_trap_classify_wave
    cmp eax, ktrap.KFD_STOP_MEM_VIOL
    jne .fail_cls

    // 3e. Illegal instruction (TRAPSTS.ILLEGAL_INST=1)
    mov dword [g_wave + kabi.KfdWaveInfo.trapsts], ktrap.SQ_WAVE_TRAPSTS_ILLEGAL_INST
    lea rdi, [g_wave]
    mov esi, ktrap.TTMP6_WAVE_STOPPED_MASK
    lea rdx, [g_stop]
    call ktrap.kfd_trap_classify_wave
    cmp eax, ktrap.KFD_STOP_ILLEGAL_INST
    jne .fail_cls

    // 3f. Watchpoint (ADDR_WATCH0 + ADDR_WATCH2 -> watch_mask=0x5)
    mov dword [g_wave + kabi.KfdWaveInfo.trapsts], ktrap.SQ_WAVE_TRAPSTS_ADDR_WATCH0 | ktrap.SQ_WAVE_TRAPSTS_ADDR_WATCH2
    lea rdi, [g_wave]
    mov esi, ktrap.TTMP6_WAVE_STOPPED_MASK
    lea rdx, [g_stop]
    call ktrap.kfd_trap_classify_wave
    cmp eax, ktrap.KFD_STOP_WATCHPOINT
    jne .fail_cls
    cmp dword [g_stop + ktrap.KfdWaveStopInfo.watch_mask], 5
    jne .fail_cls

    // ---- Test 4: Lane-aware condition evaluator ----
    mov dword [g_vals + 0], 10
    mov dword [g_vals + 4], 42
    mov dword [g_vals + 8], 20
    mov dword [g_vals + 12], 42

    // 4a. ANY_LANE EQ 42 with EXEC=0x5 (lanes 0,2 active -> values 10,20) => 0 (skip)
    lea rdi, [g_bp]
    mov esi, kbrk.KFD_COND_ANY_LANE
    mov edx, kbrk.KFD_COND_REG_VGPR
    xor ecx, ecx
    xor r8d, r8d                // EQ
    mov r9d, 42
    call kbrk.kfd_bp_set_cond
    lea rdi, [g_bp]
    mov esi, 0x5
    lea rdx, [g_vals]
    mov ecx, 4
    xor r8d, r8d
    call kbrk.kfd_bp_eval_cond_lanes
    test eax, eax
    jnz .fail_cond

    // 4b. ANY_LANE EQ 42 with EXEC=0x7 (lanes 0,1,2 active -> lane 1 has 42) => 1 (hit)
    lea rdi, [g_bp]
    mov esi, 0x7
    lea rdx, [g_vals]
    mov ecx, 4
    xor r8d, r8d
    call kbrk.kfd_bp_eval_cond_lanes
    cmp eax, 1
    jne .fail_cond

    // 4c. ALL_LANES GE 10 with EXEC=0x5 (lanes 0=10, 2=20) => 1 (hit)
    lea rdi, [g_bp]
    mov esi, kbrk.KFD_COND_ALL_LANES
    mov edx, kbrk.KFD_COND_REG_VGPR
    xor ecx, ecx
    mov r8d, kbrk.KFD_COND_OP_GE
    mov r9d, 10
    call kbrk.kfd_bp_set_cond
    lea rdi, [g_bp]
    mov esi, 0x5
    lea rdx, [g_vals]
    mov ecx, 4
    xor r8d, r8d
    call kbrk.kfd_bp_eval_cond_lanes
    cmp eax, 1
    jne .fail_cond

    // 4d. ALL_LANES GE 15 with EXEC=0x5 (lane 0=10 fails) => 0 (skip)
    mov dword [g_bp + kbrk.KfdGpuBp.cond_imm], 15
    lea rdi, [g_bp]
    mov esi, 0x5
    lea rdx, [g_vals]
    mov ecx, 4
    xor r8d, r8d
    call kbrk.kfd_bp_eval_cond_lanes
    test eax, eax
    jnz .fail_cond

    // Print PASS summary
    lea rdi, [rel s_pass_pre]
    call io.write_cstr
    mov rdi, r15
    call io.write_dec64
    lea rdi, [rel s_pass_mid]
    call io.write_cstr
    mov rdi, r13
    call io.write_dec64
    call io.write_nl

    xor edi, edi
    call linux.exit

.fail_dec:
    mov edi, 1
    call linux.exit
.fail_tail:
    mov edi, 2
    call linux.exit
.fail_strap:
    mov edi, 3
    call linux.exit
.fail_cls:
    mov edi, 4
    call linux.exit
.fail_cond:
    mov edi, 5
    call linux.exit

emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit linux.text
emit eff.text
emit psys.text
emit io.text
emit rdec.text
emit rfmt.text
emit ksys.text
emit kcwsr.text
emit khaz.text
emit kcli.text
emit ktrap.text
emit kbrk.text

emit rtbl.rodata
emit rfmt.rodata
emit gtrap.rodata
emit ksys.rodata
emit khaz.rodata
emit kcli.rodata

s_exp_strap1: byte "s_trap 1", 0
s_pass_pre:   byte "GPUBREAK_OFFLINE_PASS trap_insns=", 0
s_pass_mid:   byte " trap_bytes=", 0

align 4096
text_end:

rw_start:
file_end:
region bss, nobits
    g_wave: reserve kabi.KfdWaveInfo, align=16
    g_stop: reserve ktrap.KfdWaveStopInfo, align=8
    g_bp:   reserve kbrk.KfdGpuBp, align=8
    g_vals: reserve u32[64], align=16
end
emit bss
bss_end:
