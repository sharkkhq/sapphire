// tests/defogger/fixtures/kfd/test_cwsr_driver.asm — Offline unit test driver for KFD ABI, GFX10.3 CWSR parser, and RDNA2 wave disas
// Pure Kyogre x86-64 assembly, zero libc, zero GPU hardware access required.
// Registered in tests/defogger/test_advise_gate.sh.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha
import "tools/defogger/platform/linux/io.asm" as io
import "tools/defogger/target/kfd/abi.asm" as kabi
import "tools/defogger/target/kfd/cwsr.asm" as cwsr
import "tools/defogger/arch/gpu/rdna/types.asm" as rt
import "tools/defogger/arch/gpu/rdna/tables.asm" as rdnatbl
import "tools/defogger/arch/gpu/rdna/decode.asm" as rd
import "tools/defogger/arch/gpu/rdna/format.asm" as rf

// Compile-time ABI assertions (verified against Linux 7.2.15 kfd_ioctl.h)
assert kabi.AMDKFD_IOC_GET_VERSION == 0x80084B01
assert kabi.AMDKFD_IOC_CREATE_QUEUE == 0xC0604B02
assert kabi.AMDKFD_IOC_DESTROY_QUEUE == 0xC0084B03
assert kabi.AMDKFD_IOC_SET_TRAP_HANDLER == 0x40184B13
assert kabi.AMDKFD_IOC_ACQUIRE_VM == 0x40084B15
assert kabi.AMDKFD_IOC_ALLOC_MEMORY_OF_GPU == 0xC0284B16
assert kabi.AMDKFD_IOC_MAP_MEMORY_TO_GPU == 0xC0184B18
assert kabi.AMDKFD_IOC_RUNTIME_ENABLE == 0xC0104B25
assert kabi.AMDKFD_IOC_DBG_TRAP == 0xC0204B26
assert kabi.KfdDbgTrapArgs.SIZE == 32
assert kabi.KfdDbgDeviceInfoEntry.SIZE == 128
assert kabi.KfdQueueSnapshotEntry.SIZE == 64
assert kabi.KfdCwsrHeader.SIZE == 40
assert kabi.KfdWaveInfo.SIZE == 128

// Tiny RDNA2 compute shader for offline wave-PC disassembly verification
shader compute test_stamp, local=(1, 1, 1)
    buffer  out @ 0
    uniform val @ 0
    let v0_val @ v0, v1_off @ v1
    v0_val = val
    v1_off = 0
    store32 out[v1_off], v0_val
    end_shader
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    noreturn
end

_start:
    sub rsp, 64

    // ---- Test 1: cwsr_validate_header positive & negative cases ----
    // 1a. NULL header -> BAD_ARG
    xor edi, edi
    mov esi, 4096
    call cwsr.cwsr_validate_header
    cmp eax, kabi.CWSR_ERR_BAD_ARG
    jne .fail_1

    // 1b. Area too small -> BAD_HEADER
    lea rdi, [g_hdr]
    mov esi, 39
    call cwsr.cwsr_validate_header
    cmp eax, kabi.CWSR_ERR_BAD_HEADER
    jne .fail_1

    // 1c. Empty valid header -> OK
    lea rdi, [g_hdr]
    mov esi, kabi.KfdCwsrHeader.SIZE
    call mem.zero
    lea rdi, [g_hdr]
    mov esi, 4096
    call cwsr.cwsr_validate_header
    test eax, eax
    jnz .fail_1

    // 1d. Unaligned control_stack_size -> BAD_HEADER
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_offset], 64
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_size], 6
    lea rdi, [g_hdr]
    mov esi, 4096
    call cwsr.cwsr_validate_header
    cmp eax, kabi.CWSR_ERR_BAD_HEADER
    jne .fail_1

    // 1e. Non-contiguous control_stack_end != wave_area_begin -> BAD_HEADER
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_offset], 64
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_size], 32
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_offset], 4096
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_size], 1024
    lea rdi, [g_hdr]
    mov esi, 4096
    call cwsr.cwsr_validate_header
    cmp eax, kabi.CWSR_ERR_BAD_HEADER
    jne .fail_1

    // 1f. Valid contiguous header -> OK
    // ctl=[0x1000..0x1020), wave=[0x1020..0x2920) (wave_size = 6400 = 0x1900)
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_offset], 0x1000
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_size], 32
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_offset], 0x2920
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_size], 6400
    lea rdi, [g_hdr]
    mov esi, 0x4000
    call cwsr.cwsr_validate_header
    test eax, eax
    jnz .fail_1

    // ---- Test 2: cwsr_parse_control_stack Wave32 2-wave workgroup fixture ----
    // 8 dwords (32 bytes):
    //   [0],[1] = 2 PM4 header words (skipped)
    //   [2]     = state0: bit31=1 | w32(1<<24) | lds_blocks=2(2<<10 => 1024B) | vgpr_blocks=1 (=> (1+1)*8=16 VGPRs)
    //   [3]     = state1: 0
    //   [4]     = event word: bit30=1 (skipped)
    //   [5]     = wave0: first_wave(1<<12) | se_id=2(2<<24) | scoreboard=7
    //   [6]     = wave1: last_wave(1<<29)  | se_id=2(2<<24) | scoreboard=8
    //   [7]     = event word: bit30=1 (skipped)
    mov dword [g_ctl + 0],  0xC0001000
    mov dword [g_ctl + 4],  0x00000000
    mov dword [g_ctl + 8],  (1 << 31) | (1 << 24) | (2 << 10) | 1
    mov dword [g_ctl + 12], 0
    mov dword [g_ctl + 16], (1 << 30) | 0x55
    mov dword [g_ctl + 20], (1 << 12) | (2 << 24) | 7
    mov dword [g_ctl + 24], (1 << 29) | (2 << 24) | 8
    mov dword [g_ctl + 28], (1 << 30) | 0xAA

    lea rdi, [g_hdr]
    lea rsi, [g_ctl]
    mov rdx, 0x700000000000             // base_va
    lea rcx, [g_waves]
    mov r8d, 8
    lea r9, [g_wcnt]
    call cwsr.cwsr_parse_control_stack
    test eax, eax
    jnz .fail_2

    cmp dword [g_wcnt], 2
    jne .fail_2

    // Verify wave 0: first_wave=1, lane_count=32, vgpr_count=16, sgpr_count=128, lds_size=1024, se_id=2, scoreboard=7
    // wave_area_end = 0x700000002920
    // wave0: lds_addr = 0x2920 - 1024 = 0x2520
    //        hwregs   = 0x2520 - 128  = 0x24A0
    //        sgprs    = 0x24A0 - 512  = 0x22A0
    //        vgprs    = 0x22A0 - 2048 = 0x1AA0
    cmp dword [g_waves + kabi.KfdWaveInfo.lane_count], 32
    jne .fail_2
    cmp dword [g_waves + kabi.KfdWaveInfo.vgpr_count], 16
    jne .fail_2
    cmp dword [g_waves + kabi.KfdWaveInfo.sgpr_count], 128
    jne .fail_2
    cmp dword [g_waves + kabi.KfdWaveInfo.lds_size], 1024
    jne .fail_2
    cmp dword [g_waves + kabi.KfdWaveInfo.se_id], 2
    jne .fail_2
    cmp dword [g_waves + kabi.KfdWaveInfo.scoreboard_id], 7
    jne .fail_2
    cmp dword [g_waves + kabi.KfdWaveInfo.flags], 1
    jne .fail_2
    mov rax, 0x7000000024A0
    cmp qword [g_waves + kabi.KfdWaveInfo.hwregs_va], rax
    jne .fail_2
    mov rax, 0x7000000022A0
    cmp qword [g_waves + kabi.KfdWaveInfo.sgprs_va], rax
    jne .fail_2
    mov rax, 0x700000001AA0
    cmp qword [g_waves + kabi.KfdWaveInfo.vgprs_va], rax
    jne .fail_2

    // Verify wave 1: first_wave=0, last_wave=1 (flags=2), lds_size=0
    // wave1: hwregs = 0x1AA0 - 128  = 0x1A20
    //        sgprs  = 0x1A20 - 512  = 0x1820
    //        vgprs  = 0x1820 - 2048 = 0x1020 (== wave_area_begin!)
    cmp dword [g_waves + 128 + kabi.KfdWaveInfo.lds_size], 0
    jne .fail_2
    cmp dword [g_waves + 128 + kabi.KfdWaveInfo.flags], 2
    jne .fail_2
    mov rax, 0x700000001A20
    cmp qword [g_waves + 128 + kabi.KfdWaveInfo.hwregs_va], rax
    jne .fail_2
    mov rax, 0x700000001020
    cmp qword [g_waves + 128 + kabi.KfdWaveInfo.vgprs_va], rax
    jne .fail_2

    // ---- Test 3: Wave64 + shared VGPRs + negative overflow/corrupt checks ----
    // state0: bit31=1 | w32=0 | shared_vgpr_blocks=1 (=> 8 shared VGPRs = 1024B) | vgpr_blocks=1 (=> (1+1)*4=8 VGPRs = 2048B)
    // total wave size = 128 + 512 + 1024 + 2048 = 3712 (0xE80)
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_offset], 0x1000
    mov dword [g_hdr + kabi.KfdCwsrHeader.control_stack_size], 20
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_offset], 0x1E94
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_size], 3712
    mov dword [g_ctl + 0],  0xC0001000
    mov dword [g_ctl + 4],  0
    mov dword [g_ctl + 8],  (1 << 31) | (1 << 26) | 1
    mov dword [g_ctl + 12], 0
    mov dword [g_ctl + 16], (1 << 12) | (1 << 29) | 3

    lea rdi, [g_hdr]
    lea rsi, [g_ctl]
    mov rdx, 0x500000000000
    lea rcx, [g_waves]
    mov r8d, 8
    lea r9, [g_wcnt]
    call cwsr.cwsr_parse_control_stack
    test eax, eax
    jnz .fail_3
    cmp dword [g_wcnt], 1
    jne .fail_3
    cmp dword [g_waves + kabi.KfdWaveInfo.lane_count], 64
    jne .fail_3
    cmp dword [g_waves + kabi.KfdWaveInfo.vgpr_count], 8
    jne .fail_3
    cmp dword [g_waves + kabi.KfdWaveInfo.shared_vgpr_count], 8
    jne .fail_3

    // Overflow check: max_waves = 0 -> CWSR_ERR_OVERFLOW
    lea rdi, [g_hdr]
    lea rsi, [g_ctl]
    mov rdx, 0x500000000000
    lea rcx, [g_waves]
    xor r8d, r8d
    lea r9, [g_wcnt]
    call cwsr.cwsr_parse_control_stack
    cmp eax, kabi.CWSR_ERR_OVERFLOW
    jne .fail_3

    // Corrupt stack check: wrong wave_state_size -> CWSR_ERR_CORRUPT_STACK
    mov dword [g_hdr + kabi.KfdCwsrHeader.wave_state_size], 4000
    lea rdi, [g_hdr]
    lea rsi, [g_ctl]
    mov rdx, 0x500000000000
    lea rcx, [g_waves]
    mov r8d, 8
    lea r9, [g_wcnt]
    call cwsr.cwsr_parse_control_stack
    cmp eax, kabi.CWSR_ERR_CORRUPT_STACK
    jne .fail_3

    // ---- Test 4: cwsr_decode_hwregs (with bit 31 FIRST_WAVE masked off PC_HI + VCC from s106/s107) ----
    lea rdi, [g_hw]
    mov esi, 128
    call mem.zero
    lea rdi, [g_sgpr]
    mov esi, 512
    call mem.zero

    mov dword [g_hw + kabi.CWSR_HWREG_M0], 0x11223344
    lea rax, [rel test_stamp_code]
    mov dword [g_hw + kabi.CWSR_HWREG_PC_LO], eax
    shr rax, 32
    or eax, 0x80000000                  // set S_SAVE_PC_HI_FIRST_WAVE_MASK (must be masked off!)
    mov dword [g_hw + kabi.CWSR_HWREG_PC_HI], eax
    mov dword [g_hw + kabi.CWSR_HWREG_EXEC_LO], 0xFFFFFFFF
    mov dword [g_hw + kabi.CWSR_HWREG_EXEC_HI], 0
    mov dword [g_hw + kabi.CWSR_HWREG_STATUS], 0x00002040
    mov dword [g_hw + kabi.CWSR_HWREG_TRAPSTS], 0x00000400
    mov dword [g_hw + kabi.CWSR_HWREG_MODE], 0x00000800
    mov dword [g_hw + kabi.CWSR_HWREG_FLAT_SCRATCH_LO], 0x56789ABC
    mov dword [g_hw + kabi.CWSR_HWREG_FLAT_SCRATCH_HI], 0x00001234
    mov dword [g_sgpr + 106 * 4], 0xAAAAAAAA
    mov dword [g_sgpr + 107 * 4], 0x55555555

    lea rdi, [g_waves]
    lea rsi, [g_hw]
    lea rdx, [g_sgpr]
    call cwsr.cwsr_decode_hwregs
    test eax, eax
    jnz .fail_4

    lea rax, [rel test_stamp_code]
    cmp qword [g_waves + kabi.KfdWaveInfo.pc], rax
    jne .fail_4
    mov eax, 0xFFFFFFFF
    cmp qword [g_waves + kabi.KfdWaveInfo.exec_mask], rax
    jne .fail_4
    cmp dword [g_waves + kabi.KfdWaveInfo.status], 0x00002040
    jne .fail_4
    cmp dword [g_waves + kabi.KfdWaveInfo.m0], 0x11223344
    jne .fail_4
    mov rax, 0x55555555AAAAAAAA
    cmp qword [g_waves + kabi.KfdWaveInfo.vcc], rax
    jne .fail_4

    // ---- Test 5: Decode first RDNA2 instruction at decoded wave.pc ----
    mov rax, qword [g_waves + kabi.KfdWaveInfo.pc]
    mov qword [g_dctx + rt.RdnaDecodeCtx.bytes], rax
    mov qword [g_dctx + rt.RdnaDecodeCtx.avail], test_stamp_code_end - test_stamp_code
    mov qword [g_dctx + rt.RdnaDecodeCtx.address], rax
    mov dword [g_dctx + rt.RdnaDecodeCtx.arch], rt.RDNA_ARCH_GFX1032
    mov dword [g_dctx + rt.RdnaDecodeCtx.flags], 0

    lea rdi, [g_dctx]
    lea rsi, [g_dinsn]
    call rd.rdna_decode
    test eax, eax
    jnz .fail_5

    lea rdi, [g_dinsn]
    xor esi, esi
    lea rdx, [g_fmt]
    mov ecx, 160
    call rf.rdna_format
    test eax, eax
    jz .fail_5

    // Print PASS summary with decoded instruction
    push rax
    lea rdi, [rel s_pass]
    call io.write_cstr
    pop rsi
    lea rdi, [g_fmt]
    call io.write_str
    call io.write_nl

    xor edi, edi
    call linux.exit

.fail_1:
    mov edi, 11
    call linux.exit
.fail_2:
    mov edi, 12
    call linux.exit
.fail_3:
    mov edi, 13
    call linux.exit
.fail_4:
    mov edi, 14
    call linux.exit
.fail_5:
    mov edi, 15
    call linux.exit

emit linux.text
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit io.text
emit cwsr.text
emit rd.text
emit rf.text
emit rdnatbl.rodata
emit rf.rodata

align 256
test_stamp_code:
    emit test_stamp as amd_rdna2
test_stamp_code_end:

s_pass: byte "CWSR_OFFLINE_PASS insn0=", 0
text_end:

align 4096
rw_start:
file_end:
region bss, nobits
    g_hdr:   reserve kabi.KfdCwsrHeader, align=8
    g_ctl:   reserve u32[32], align=8
    g_waves: reserve kabi.KfdWaveInfo[8], align=16
    g_wcnt:  reserve u32, align=4
    g_hw:    reserve u8[128], align=16
    g_sgpr:  reserve u8[512], align=16
    g_dctx:  reserve rt.RdnaDecodeCtx, align=8
    g_dinsn: reserve rt.RdnaInsn, align=16
    g_fmt:   reserve u8[160], align=16
end
emit bss
bss_end:
