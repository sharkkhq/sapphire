// tools/defogger/target/common/adapter_kdp.asm — Common target adapter for KDP v1 client
// Consumes tools/defogger/target/kdp/ without modifying it.
// Dependencies: tools/defogger/api/types.asm, tools/defogger/target/common/types.asm,
//               tools/defogger/target/kdp/{proto,codec,transport_unix,client}.asm, std/mem.asm
// Regions: text, rodata

import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/target/common/types.asm" as t
import "defogger/target/kdp/proto.asm" as kproto
import "defogger/target/kdp/transport_unix.asm" as kxport
import "defogger/target/kdp/client.asm" as kcli

if_arch x86
    bits 64
end

KDP_X64_REG_COUNT = 22
KDP_A64_REG_COUNT = 34

struct KdpAdapter
    cli:              u8[kcli.KdpClient.SIZE]          // +0
    connected:        u32                              // +2152
    arch:             u32                              // +2156 t.TARCH_*
    ptr_bytes:        u32                              // +2160
    reg_count:        u32                              // +2164
    pc_reg_idx:       u32                              // +2168
    sp_reg_idx:       u32                              // +2172
    next_bp_id:       u32                              // +2176
    regs_cache_valid: u32                              // +2180
    regs_avail_bytes: u32                              // +2184
    _pad0:            u32                              // +2188
    regs_buf:         u8[512]                          // +2192
    bps:              u8[t.TMAX_REMOTE_BPS * t.RemoteBpEntry.SIZE]
end

if_arch x86_64
    contract kdp_init_ops
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract kdp_connect_unix
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_describe
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract kdp_caps
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract kdp_stop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_resume
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_read_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_write_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_write_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract kdp_break_set
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_break_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_watch_set
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_watch_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_threads_list
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract kdp_thread_select
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract kdp_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract kdp_kill
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract _kdp_fill_stop
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
end

region rodata
    s_kdp_name_x64: byte "kdp-x86_64", 0
    s_kdp_name_a64: byte "kdp-aarch64", 0
    s_kdp_name_unk: byte "kdp-unknown", 0

    // x86-64 KDP bank 0 register names
    s_kx_rax:    byte "rax"
    s_kx_rbx:    byte "rbx"
    s_kx_rcx:    byte "rcx"
    s_kx_rdx:    byte "rdx"
    s_kx_rsi:    byte "rsi"
    s_kx_rdi:    byte "rdi"
    s_kx_rbp:    byte "rbp"
    s_kx_rsp:    byte "rsp"
    s_kx_r8:     byte "r8"
    s_kx_r9:     byte "r9"
    s_kx_r10:    byte "r10"
    s_kx_r11:    byte "r11"
    s_kx_r12:    byte "r12"
    s_kx_r13:    byte "r13"
    s_kx_r14:    byte "r14"
    s_kx_r15:    byte "r15"
    s_kx_rip:    byte "rip"
    s_kx_rflags: byte "rflags"
    s_kx_cs:     byte "cs"
    s_kx_ss:     byte "ss"
    s_kx_dr6:    byte "dr6"
    s_kx_dr7:    byte "dr7"

    // AArch64 KDP bank 0 register names
    s_ka_x0:  byte "x0"
    s_ka_x1:  byte "x1"
    s_ka_x2:  byte "x2"
    s_ka_x3:  byte "x3"
    s_ka_x4:  byte "x4"
    s_ka_x5:  byte "x5"
    s_ka_x6:  byte "x6"
    s_ka_x7:  byte "x7"
    s_ka_x8:  byte "x8"
    s_ka_x9:  byte "x9"
    s_ka_x10: byte "x10"
    s_ka_x11: byte "x11"
    s_ka_x12: byte "x12"
    s_ka_x13: byte "x13"
    s_ka_x14: byte "x14"
    s_ka_x15: byte "x15"
    s_ka_x16: byte "x16"
    s_ka_x17: byte "x17"
    s_ka_x18: byte "x18"
    s_ka_x19: byte "x19"
    s_ka_x20: byte "x20"
    s_ka_x21: byte "x21"
    s_ka_x22: byte "x22"
    s_ka_x23: byte "x23"
    s_ka_x24: byte "x24"
    s_ka_x25: byte "x25"
    s_ka_x26: byte "x26"
    s_ka_x27: byte "x27"
    s_ka_x28: byte "x28"
    s_ka_x29: byte "x29"
    s_ka_x30: byte "x30"
    s_ka_sp:  byte "sp"
    s_ka_pc:  byte "pc"
    s_ka_pst: byte "pstate"

    align 8
    kdp_x64_descs:
        qword s_kx_rax
        dword 3, 64, 0,  t.TREG_FLAG_GP,    0,   0
        qword s_kx_rbx
        dword 3, 64, 1,  t.TREG_FLAG_GP,    8,   0
        qword s_kx_rcx
        dword 3, 64, 2,  t.TREG_FLAG_GP,    16,  0
        qword s_kx_rdx
        dword 3, 64, 3,  t.TREG_FLAG_GP,    24,  0
        qword s_kx_rsi
        dword 3, 64, 4,  t.TREG_FLAG_GP,    32,  0
        qword s_kx_rdi
        dword 3, 64, 5,  t.TREG_FLAG_GP,    40,  0
        qword s_kx_rbp
        dword 3, 64, 6,  t.TREG_FLAG_GP,    48,  0
        qword s_kx_rsp
        dword 3, 64, 7,  t.TREG_FLAG_GP | t.TREG_FLAG_SP, 56, 0
        qword s_kx_r8
        dword 2, 64, 8,  t.TREG_FLAG_GP,    64,  0
        qword s_kx_r9
        dword 2, 64, 9,  t.TREG_FLAG_GP,    72,  0
        qword s_kx_r10
        dword 3, 64, 10, t.TREG_FLAG_GP,    80,  0
        qword s_kx_r11
        dword 3, 64, 11, t.TREG_FLAG_GP,    88,  0
        qword s_kx_r12
        dword 3, 64, 12, t.TREG_FLAG_GP,    96,  0
        qword s_kx_r13
        dword 3, 64, 13, t.TREG_FLAG_GP,    104, 0
        qword s_kx_r14
        dword 3, 64, 14, t.TREG_FLAG_GP,    112, 0
        qword s_kx_r15
        dword 3, 64, 15, t.TREG_FLAG_GP,    120, 0
        qword s_kx_rip
        dword 3, 64, 16, t.TREG_FLAG_PC,    128, 0
        qword s_kx_rflags
        dword 6, 64, 17, t.TREG_FLAG_FLAGS, 136, 0
        qword s_kx_cs
        dword 2, 64, 18, 0,                 144, 0
        qword s_kx_ss
        dword 2, 64, 19, 0,                 152, 0
        qword s_kx_dr6
        dword 3, 64, 20, 0,                 160, 0
        qword s_kx_dr7
        dword 3, 64, 21, 0,                 168, 0

    align 8
    kdp_a64_descs:
        qword s_ka_x0
        dword 2, 64, 0,  t.TREG_FLAG_GP,    0,   0
        qword s_ka_x1
        dword 2, 64, 1,  t.TREG_FLAG_GP,    8,   0
        qword s_ka_x2
        dword 2, 64, 2,  t.TREG_FLAG_GP,    16,  0
        qword s_ka_x3
        dword 2, 64, 3,  t.TREG_FLAG_GP,    24,  0
        qword s_ka_x4
        dword 2, 64, 4,  t.TREG_FLAG_GP,    32,  0
        qword s_ka_x5
        dword 2, 64, 5,  t.TREG_FLAG_GP,    40,  0
        qword s_ka_x6
        dword 2, 64, 6,  t.TREG_FLAG_GP,    48,  0
        qword s_ka_x7
        dword 2, 64, 7,  t.TREG_FLAG_GP,    56,  0
        qword s_ka_x8
        dword 2, 64, 8,  t.TREG_FLAG_GP,    64,  0
        qword s_ka_x9
        dword 2, 64, 9,  t.TREG_FLAG_GP,    72,  0
        qword s_ka_x10
        dword 3, 64, 10, t.TREG_FLAG_GP,    80,  0
        qword s_ka_x11
        dword 3, 64, 11, t.TREG_FLAG_GP,    88,  0
        qword s_ka_x12
        dword 3, 64, 12, t.TREG_FLAG_GP,    96,  0
        qword s_ka_x13
        dword 3, 64, 13, t.TREG_FLAG_GP,    104, 0
        qword s_ka_x14
        dword 3, 64, 14, t.TREG_FLAG_GP,    112, 0
        qword s_ka_x15
        dword 3, 64, 15, t.TREG_FLAG_GP,    120, 0
        qword s_ka_x16
        dword 3, 64, 16, t.TREG_FLAG_GP,    128, 0
        qword s_ka_x17
        dword 3, 64, 17, t.TREG_FLAG_GP,    136, 0
        qword s_ka_x18
        dword 3, 64, 18, t.TREG_FLAG_GP,    144, 0
        qword s_ka_x19
        dword 3, 64, 19, t.TREG_FLAG_GP,    152, 0
        qword s_ka_x20
        dword 3, 64, 20, t.TREG_FLAG_GP,    160, 0
        qword s_ka_x21
        dword 3, 64, 21, t.TREG_FLAG_GP,    168, 0
        qword s_ka_x22
        dword 3, 64, 22, t.TREG_FLAG_GP,    176, 0
        qword s_ka_x23
        dword 3, 64, 23, t.TREG_FLAG_GP,    184, 0
        qword s_ka_x24
        dword 3, 64, 24, t.TREG_FLAG_GP,    192, 0
        qword s_ka_x25
        dword 3, 64, 25, t.TREG_FLAG_GP,    200, 0
        qword s_ka_x26
        dword 3, 64, 26, t.TREG_FLAG_GP,    208, 0
        qword s_ka_x27
        dword 3, 64, 27, t.TREG_FLAG_GP,    216, 0
        qword s_ka_x28
        dword 3, 64, 28, t.TREG_FLAG_GP,    224, 0
        qword s_ka_x29
        dword 3, 64, 29, t.TREG_FLAG_GP,    232, 0
        qword s_ka_x30
        dword 3, 64, 30, t.TREG_FLAG_GP,    240, 0
        qword s_ka_sp
        dword 2, 64, 31, t.TREG_FLAG_GP | t.TREG_FLAG_SP, 248, 0
        qword s_ka_pc
        dword 2, 64, 32, t.TREG_FLAG_PC,    256, 0
        qword s_ka_pst
        dword 6, 64, 33, t.TREG_FLAG_FLAGS, 264, 0
end

region text
if_arch x86_64
    // kdp_init_ops(ops=rdi)
    kdp_init_ops:
        lea rax, [kdp_describe]
        mov qword [rdi + t.TargetOps.describe], rax
        lea rax, [kdp_caps]
        mov qword [rdi + t.TargetOps.caps], rax
        lea rax, [kdp_stop]
        mov qword [rdi + t.TargetOps.stop], rax
        lea rax, [kdp_resume]
        mov qword [rdi + t.TargetOps.resume], rax
        lea rax, [kdp_step]
        mov qword [rdi + t.TargetOps.step], rax
        lea rax, [kdp_read_reg]
        mov qword [rdi + t.TargetOps.read_reg], rax
        lea rax, [kdp_write_reg]
        mov qword [rdi + t.TargetOps.write_reg], rax
        lea rax, [kdp_read_mem]
        mov qword [rdi + t.TargetOps.read_mem], rax
        lea rax, [kdp_write_mem]
        mov qword [rdi + t.TargetOps.write_mem], rax
        lea rax, [kdp_break_set]
        mov qword [rdi + t.TargetOps.break_set], rax
        lea rax, [kdp_break_clear]
        mov qword [rdi + t.TargetOps.break_clear], rax
        lea rax, [kdp_watch_set]
        mov qword [rdi + t.TargetOps.watch_set], rax
        lea rax, [kdp_watch_clear]
        mov qword [rdi + t.TargetOps.watch_clear], rax
        lea rax, [kdp_threads_list]
        mov qword [rdi + t.TargetOps.threads_list], rax
        lea rax, [kdp_thread_select]
        mov qword [rdi + t.TargetOps.thread_select], rax
        lea rax, [kdp_detach]
        mov qword [rdi + t.TargetOps.detach], rax
        lea rax, [kdp_kill]
        mov qword [rdi + t.TargetOps.kill], rax
        ret

    // kdp_connect_unix(ad=rdi, path_cstr=rsi) -> rax (TERR_*)
    kdp_connect_unix:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi

        cmp dword [rbx + KdpAdapter.connected], 0
        je .not_prev
        mov edi, dword [rbx + KdpAdapter.cli + kcli.KdpClient.fd]
        call kxport.unix_close
        mov dword [rbx + KdpAdapter.connected], 0
    .not_prev:
        mov rdi, r12
        mov esi, 5000
        call kxport.unix_connect
        test rax, rax
        js .err_io
        mov r12d, eax                   // fd

        lea rdi, [rbx + KdpAdapter.cli]
        mov esi, r12d
        mov edx, 5000
        call kcli.client_init

        lea rdi, [rbx + KdpAdapter.bps]
        mov esi, t.TMAX_REMOTE_BPS * t.RemoteBpEntry.SIZE
        call mem.zero
        mov dword [rbx + KdpAdapter.next_bp_id], 1
        mov dword [rbx + KdpAdapter.regs_cache_valid], 0
        mov dword [rbx + KdpAdapter.regs_avail_bytes], 0

        lea rdi, [rbx + KdpAdapter.cli]
        call kcli.kdp_hello
        test rax, rax
        js .err_close

        lea rdi, [rbx + KdpAdapter.cli]
        call kcli.kdp_target_desc
        test rax, rax
        js .err_close

        mov eax, dword [rbx + KdpAdapter.cli + kcli.KdpClient.arch_id]
        cmp eax, kproto.KDP_ARCH_X86_64
        je .is_x64
        cmp eax, kproto.KDP_ARCH_AARCH64
        je .is_a64
        mov dword [rbx + KdpAdapter.arch], t.TARCH_UNKNOWN
        mov dword [rbx + KdpAdapter.ptr_bytes], 8
        mov dword [rbx + KdpAdapter.reg_count], 0
        mov dword [rbx + KdpAdapter.pc_reg_idx], t.TREG_IDX_NONE
        mov dword [rbx + KdpAdapter.sp_reg_idx], t.TREG_IDX_NONE
        jmp .ok
    .is_x64:
        mov dword [rbx + KdpAdapter.arch], t.TARCH_X86_64
        mov dword [rbx + KdpAdapter.ptr_bytes], 8
        mov dword [rbx + KdpAdapter.reg_count], KDP_X64_REG_COUNT
        mov dword [rbx + KdpAdapter.pc_reg_idx], 16
        mov dword [rbx + KdpAdapter.sp_reg_idx], 7
        jmp .ok
    .is_a64:
        mov dword [rbx + KdpAdapter.arch], t.TARCH_AARCH64
        mov dword [rbx + KdpAdapter.ptr_bytes], 8
        mov dword [rbx + KdpAdapter.reg_count], KDP_A64_REG_COUNT
        mov dword [rbx + KdpAdapter.pc_reg_idx], 32
        mov dword [rbx + KdpAdapter.sp_reg_idx], 31
    .ok:
        mov dword [rbx + KdpAdapter.connected], 1
        xor eax, eax
        pop r12
        pop rbx
        ret
    .err_close:
        mov edi, dword [rbx + KdpAdapter.cli + kcli.KdpClient.fd]
        call kxport.unix_close
    .err_io:
        mov rax, t.TERR_IO
        pop r12
        pop rbx
        ret

    // kdp_caps(ad=rdi) -> rax (TCAP_*)
    kdp_caps:
        mov eax, t.TCAP_SW_BP | t.TCAP_HW_BP | t.TCAP_WATCH_W | t.TCAP_WATCH_R | t.TCAP_WATCH_RW | t.TCAP_STEP | t.TCAP_CONT | t.TCAP_READ_REGS | t.TCAP_WRITE_REGS | t.TCAP_READ_MEM | t.TCAP_WRITE_MEM | t.TCAP_DETACH
        cmp dword [rdi + KdpAdapter.connected], 0
        je .done
        or rax, t.TCAP_ACTIVE | t.TCAP_STOPPED
    .done:
        ret

    // kdp_describe(ad=rdi, out_desc=rsi) -> rax (TERR_OK)
    kdp_describe:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        mov dword [r12 + t.TargetDesc.backend], t.TBACKEND_KDP
        mov eax, dword [rbx + KdpAdapter.arch]
        mov dword [r12 + t.TargetDesc.arch], eax
        mov eax, dword [rbx + KdpAdapter.ptr_bytes]
        mov dword [r12 + t.TargetDesc.ptr_bytes], eax
        mov eax, dword [rbx + KdpAdapter.cli + kcli.KdpClient.priv_level]
        mov dword [r12 + t.TargetDesc.priv_level], eax
        mov eax, dword [rbx + KdpAdapter.cli + kcli.KdpClient.hw_bp_slots]
        mov dword [r12 + t.TargetDesc.hw_bp_slots], eax
        mov eax, dword [rbx + KdpAdapter.cli + kcli.KdpClient.hw_wp_slots]
        mov dword [r12 + t.TargetDesc.hw_wp_slots], eax
        mov eax, dword [rbx + KdpAdapter.reg_count]
        mov dword [r12 + t.TargetDesc.reg_count], eax
        mov eax, dword [rbx + KdpAdapter.pc_reg_idx]
        mov dword [r12 + t.TargetDesc.pc_reg_idx], eax
        mov eax, dword [rbx + KdpAdapter.sp_reg_idx]
        mov dword [r12 + t.TargetDesc.sp_reg_idx], eax
        mov eax, dword [rbx + KdpAdapter.connected]
        test eax, eax
        jz .st_ok
        mov eax, kapi.TARGET_STOPPED
    .st_ok:
        mov dword [r12 + t.TargetDesc.state], eax
        cmp dword [rbx + KdpAdapter.arch], t.TARCH_X86_64
        je .d_x64
        cmp dword [rbx + KdpAdapter.arch], t.TARCH_AARCH64
        je .d_a64
        mov qword [r12 + t.TargetDesc.regs_ptr], 0
        lea rax, [s_kdp_name_unk]
        jmp .d_set
    .d_x64:
        lea rax, [kdp_x64_descs]
        mov qword [r12 + t.TargetDesc.regs_ptr], rax
        lea rax, [s_kdp_name_x64]
        jmp .d_set
    .d_a64:
        lea rax, [kdp_a64_descs]
        mov qword [r12 + t.TargetDesc.regs_ptr], rax
        lea rax, [s_kdp_name_a64]
    .d_set:
        mov qword [r12 + t.TargetDesc.name_ptr], rax
        mov rdi, rbx
        call kdp_caps
        mov qword [r12 + t.TargetDesc.caps], rax
        xor eax, eax
        pop r12
        pop rbx
        ret

    // _kdp_fill_stop(ad=rdi, out_stop=rsi)
    _kdp_fill_stop:
        test rsi, rsi
        jz .out
        mov eax, dword [rdi + KdpAdapter.cli + kcli.KdpClient.last_stop_reason]
        mov ecx, kapi.STOP_INTERRUPT
        cmp eax, kproto.KDP_STOP_SW_BP
        je .r_sw
        cmp eax, kproto.KDP_STOP_HW_BP
        je .r_hw
        cmp eax, kproto.KDP_STOP_STEP
        je .r_st
        cmp eax, kproto.KDP_STOP_WATCHPOINT
        je .r_wp
        cmp eax, kproto.KDP_STOP_APP_TRAP
        je .r_app
        jmp .r_set
    .r_sw:
        mov ecx, kapi.STOP_SW_BP
        jmp .r_set
    .r_hw:
        mov ecx, kapi.STOP_HW_BP
        jmp .r_set
    .r_st:
        mov ecx, kapi.STOP_STEP
        jmp .r_set
    .r_wp:
        mov ecx, kapi.STOP_WATCH
        jmp .r_set
    .r_app:
        mov ecx, kapi.STOP_APP_TRAP
    .r_set:
        mov dword [rsi + t.TargetStopInfo.reason], ecx
        mov dword [rsi + t.TargetStopInfo.signal], 5
        mov dword [rsi + t.TargetStopInfo.bp_id], 0
        mov dword [rsi + t.TargetStopInfo.tid], 0
        mov rax, qword [rdi + KdpAdapter.cli + kcli.KdpClient.last_stop_pc]
        mov qword [rsi + t.TargetStopInfo.pc], rax
        mov rax, qword [rdi + KdpAdapter.cli + kcli.KdpClient.last_stop_detail]
        mov qword [rsi + t.TargetStopInfo.detail], rax
        mov qword [rsi + t.TargetStopInfo.watch_addr], 0
        mov dword [rsi + t.TargetStopInfo.has_watch], 0

        // Match bp_id in local bps[] by remote_id or address
        xor ecx, ecx
    .bp_lp:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .out
        imul rdx, rcx, t.RemoteBpEntry.SIZE
        lea r8, [rdi + KdpAdapter.bps + rdx]
        cmp dword [r8 + t.RemoteBpEntry.id], 0
        je .bp_nx
        mov rax, qword [rsi + t.TargetStopInfo.pc]
        cmp qword [r8 + t.RemoteBpEntry.addr], rax
        je .bp_hit
        cmp dword [rsi + t.TargetStopInfo.reason], kapi.STOP_WATCH
        jne .bp_nx
        mov rax, qword [rsi + t.TargetStopInfo.detail]
        cmp eax, dword [r8 + t.RemoteBpEntry.remote_id]
        jne .bp_nx
    .bp_hit:
        inc dword [r8 + t.RemoteBpEntry.hits]
        mov eax, dword [r8 + t.RemoteBpEntry.id]
        mov dword [rsi + t.TargetStopInfo.bp_id], eax
        jmp .out
    .bp_nx:
        inc ecx
        jmp .bp_lp
    .out:
        ret

    // kdp_stop(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    kdp_stop:
        mov rax, t.TERR_UNSUPPORTED
        ret

    // kdp_resume(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    kdp_resume:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
        mov dword [rbx + KdpAdapter.regs_cache_valid], 0
        lea rdi, [rbx + KdpAdapter.cli]
        call kcli.kdp_continue
        test rax, rax
        js .io_err
        lea rdi, [rbx + KdpAdapter.cli]
        call kcli.client_wait_stop
        test rax, rax
        js .io_err
        mov rdi, rbx
        mov rsi, r12
        call _kdp_fill_stop
        xor eax, eax
        pop r12
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop r12
        pop rbx
        ret
    .io_err:
        mov rax, t.TERR_IO
        pop r12
        pop rbx
        ret

    // kdp_step(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    kdp_step:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
        mov dword [rbx + KdpAdapter.regs_cache_valid], 0
        lea rdi, [rbx + KdpAdapter.cli]
        mov esi, 1
        call kcli.kdp_step
        test rax, rax
        js .io_err
        lea rdi, [rbx + KdpAdapter.cli]
        call kcli.client_wait_stop
        test rax, rax
        js .io_err
        mov rdi, rbx
        mov rsi, r12
        call _kdp_fill_stop
        xor eax, eax
        pop r12
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop r12
        pop rbx
        ret
    .io_err:
        mov rax, t.TERR_IO
        pop r12
        pop rbx
        ret

    // kdp_read_reg(ad=rdi, reg_idx=rsi, out_val=rdx) -> rax (TERR_*)
    kdp_read_reg:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
        cmp r12d, dword [rbx + KdpAdapter.reg_count]
        jae .inval
        cmp dword [rbx + KdpAdapter.regs_cache_valid], 0
        jne .cached
        lea rdi, [rbx + KdpAdapter.cli]
        mov esi, kproto.KDP_BANK_CORE
        lea rdx, [rbx + KdpAdapter.regs_buf]
        mov ecx, 512
        call kcli.kdp_read_regs
        test rax, rax
        js .io_err
        mov dword [rbx + KdpAdapter.regs_avail_bytes], eax
        mov dword [rbx + KdpAdapter.regs_cache_valid], 1
    .cached:
        lea rax, [r12 * 8 + 8]
        cmp eax, dword [rbx + KdpAdapter.regs_avail_bytes]
        ja .unavail
        mov rax, qword [rbx + KdpAdapter.regs_buf + r12 * 8]
        mov qword [r13], rax
        xor eax, eax
        pop r13
        pop r12
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop r13
        pop r12
        pop rbx
        ret
    .inval:
        mov rax, t.TERR_INVAL
        pop r13
        pop r12
        pop rbx
        ret
    .unavail:
        mov rax, t.TERR_UNAVAIL
        pop r13
        pop r12
        pop rbx
        ret
    .io_err:
        mov rax, t.TERR_IO
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_write_reg(ad=rdi, reg_idx=rsi, val=rdx) -> rax (TERR_*)
    kdp_write_reg:
        push rbx
        sub rsp, 32
        mov rbx, rdi
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
        cmp esi, dword [rbx + KdpAdapter.reg_count]
        jae .inval
        mov dword [rbx + KdpAdapter.regs_cache_valid], 0
        // KDP_MSG_WRITE_REGS payload: stop_gen(8), bank(4), count(4), reg_idx(4), pad(4), val(8) = 32B
        mov rax, qword [rbx + KdpAdapter.cli + kcli.KdpClient.stop_gen]
        mov qword [rsp + 0], rax
        mov dword [rsp + 8], kproto.KDP_BANK_CORE
        mov dword [rsp + 12], 1
        mov dword [rsp + 16], esi
        mov dword [rsp + 20], 0
        mov qword [rsp + 24], rdx
        lea rdi, [rbx + KdpAdapter.cli]
        mov esi, kproto.KDP_MSG_WRITE_REGS
        xor edx, edx                    // KDP_STREAM_CONTROL = 0
        xor ecx, ecx
        mov r8, rsp
        mov r9d, 32
        call kcli.client_rpc
        test rax, rax
        js .io_err
        xor eax, eax
        jmp .out
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        jmp .out
    .inval:
        mov rax, t.TERR_INVAL
        jmp .out
    .io_err:
        mov rax, t.TERR_IO
    .out:
        add rsp, 32
        pop rbx
        ret

    // kdp_read_mem(ad=rdi, addr=rsi, buf=rdx, len=rcx) -> (rax=n_or_neg_terr, rdx=fault)
    kdp_read_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 24                     // [rsp+0]=fault_u32, [rsp+8]=total_read
        mov rbx, rdi
        mov r12, rsi                    // addr
        mov r13, rdx                    // buf
        mov r14, rcx                    // remaining len
        mov qword [rsp + 8], 0
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt

        // Chunk size = min(max_frame - 64, 256), clamped >= 64
        mov r15d, dword [rbx + KdpAdapter.cli + kcli.KdpClient.max_frame]
        cmp r15d, 128
        jae .mf_ok
        mov r15d, 128
    .mf_ok:
        sub r15d, 64
        cmp r15d, 256
        jbe .lp
        mov r15d, 256

    .lp:
        test r14, r14
        jz .done_ok
        mov ecx, r15d
        cmp r14, rcx
        jae .chk_ok
        mov ecx, r14d
    .chk_ok:
        mov dword [rsp + 0], 0
        lea rdi, [rbx + KdpAdapter.cli]
        mov rsi, r12
        mov rdx, r13
        mov r8, rsp
        call kcli.kdp_read_mem
        test rax, rax
        js .chk_fault
        add qword [rsp + 8], rax
        add r12, rax
        add r13, rax
        sub r14, rax
        cmp dword [rsp + 0], 0
        jne .done_fault
        test rax, rax
        jz .done_fault
        jmp .lp

    .chk_fault:
        cmp qword [rsp + 8], 0
        ja .done_fault
        mov rax, t.TERR_FAULT
        mov edx, 1
        jmp .out
    .done_fault:
        mov rax, qword [rsp + 8]
        mov edx, 1
        jmp .out
    .done_ok:
        mov rax, qword [rsp + 8]
        xor edx, edx
        jmp .out
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        xor edx, edx
    .out:
        add rsp, 24
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_write_mem(ad=rdi, addr=rsi, buf=rdx, len=rcx) -> rax (n_or_neg_terr)
    kdp_write_mem:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 24                     // [rsp+0]=fault(u32), [rsp+8]=total_written
        mov rbx, rdi
        mov r12, rsi                    // addr
        mov r13, rdx                    // buf
        mov r14, rcx                    // remaining len
        mov qword [rsp + 8], 0
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
    .lp:
        test r14, r14
        jz .done_ok
        mov ecx, 256
        cmp r14, 256
        jae .chk_ok
        mov ecx, r14d
    .chk_ok:
        mov dword [rsp + 0], 0
        lea rdi, [rbx + KdpAdapter.cli]
        mov rsi, r12
        mov rdx, r13
        mov r8, rsp
        call kcli.kdp_write_mem
        test rax, rax
        js .chk_fault
        add qword [rsp + 8], rax
        add r12, rax
        add r13, rax
        sub r14, rax
        cmp dword [rsp + 0], 0
        jne .done_fault
        test rax, rax
        jz .done_fault
        jmp .lp
    .chk_fault:
        cmp qword [rsp + 8], 0
        ja .done_fault
        mov rax, t.TERR_FAULT
        jmp .out
    .done_fault:
        mov rax, qword [rsp + 8]
        jmp .out
    .done_ok:
        mov rax, qword [rsp + 8]
        jmp .out
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
    .out:
        add rsp, 24
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_break_set(ad=rdi, kind=rsi, addr=rdx, out_id=rcx) -> rax (TERR_*)
    kdp_break_set:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi
        mov r12d, esi                   // kapi.BP_SW / BP_HW_EXEC
        mov r13, rdx                    // addr
        mov r14, rcx                    // out_id
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt

        xor ecx, ecx
    .find_sl:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .no_slots
        imul rax, rcx, t.RemoteBpEntry.SIZE
        lea r15, [rbx + KdpAdapter.bps + rax]
        cmp dword [r15 + t.RemoteBpEntry.id], 0
        je .sl_ok
        inc ecx
        jmp .find_sl
    .sl_ok:
        mov esi, kproto.KDP_BP_SW
        cmp r12d, kapi.BP_SW
        je .k_ok
        mov esi, kproto.KDP_BP_HW_EXEC
    .k_ok:
        mov edx, 1
        cmp dword [rbx + KdpAdapter.arch], t.TARCH_AARCH64
        jne .sz_ok
        mov edx, 4
    .sz_ok:
        lea rdi, [rbx + KdpAdapter.cli]
        mov rcx, r13
        xor r8d, r8d
        call kcli.kdp_bp_set
        cmp rax, -kproto.KDP_ERR_NO_SLOTS
        je .no_slots
        test rax, rax
        js .io_err

        mov ecx, eax                    // remote_id
        mov eax, dword [rbx + KdpAdapter.next_bp_id]
        inc dword [rbx + KdpAdapter.next_bp_id]
        mov dword [r15 + t.RemoteBpEntry.id], eax
        mov dword [r15 + t.RemoteBpEntry.kind], r12d
        mov qword [r15 + t.RemoteBpEntry.addr], r13
        mov qword [r15 + t.RemoteBpEntry.len], 1
        mov dword [r15 + t.RemoteBpEntry.remote_id], ecx
        mov dword [r15 + t.RemoteBpEntry.hits], 0
        test r14, r14
        jz .ok
        mov dword [r14], eax
    .ok:
        xor eax, eax
        jmp .out
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        jmp .out
    .no_slots:
        mov rax, t.TERR_NO_SLOTS
        jmp .out
    .io_err:
        mov rax, t.TERR_IO
    .out:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_break_clear(ad=rdi, bp_id=rsi) -> rax (TERR_*)
    kdp_break_clear:
        push rbx
        push r12
        mov rbx, rdi
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
        test esi, esi
        jz .not_found
        xor ecx, ecx
    .lp:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .not_found
        imul rax, rcx, t.RemoteBpEntry.SIZE
        lea r12, [rbx + KdpAdapter.bps + rax]
        cmp dword [r12 + t.RemoteBpEntry.id], esi
        je .found
        inc ecx
        jmp .lp
    .found:
        mov eax, dword [r12 + t.RemoteBpEntry.kind]
        mov esi, dword [r12 + t.RemoteBpEntry.remote_id]
        lea rdi, [rbx + KdpAdapter.cli]
        cmp eax, kapi.BP_SW
        je .clr_bp
        cmp eax, kapi.BP_HW_EXEC
        je .clr_bp
        call kcli.kdp_wp_clear
        jmp .clr_done
    .clr_bp:
        call kcli.kdp_bp_clear
    .clr_done:
        mov dword [r12 + t.RemoteBpEntry.id], 0
        mov dword [r12 + t.RemoteBpEntry.kind], 0
        test rax, rax
        js .io_err
        xor eax, eax
        pop r12
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop r12
        pop rbx
        ret
    .not_found:
        mov rax, t.TERR_NOT_FOUND
        pop r12
        pop rbx
        ret
    .io_err:
        mov rax, t.TERR_IO
        pop r12
        pop rbx
        ret

    // kdp_watch_set(ad=rdi, kind=rsi, addr=rdx, len=rcx, out_id=r8) -> rax (TERR_*)
    kdp_watch_set:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov rbx, rdi
        mov r12d, esi
        mov r13, rdx
        mov r14, rcx
        mov qword [rsp], r8
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt

        xor ecx, ecx
    .find_sl:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .no_slots
        imul rax, rcx, t.RemoteBpEntry.SIZE
        lea r15, [rbx + KdpAdapter.bps + rax]
        cmp dword [r15 + t.RemoteBpEntry.id], 0
        je .sl_ok
        inc ecx
        jmp .find_sl
    .sl_ok:
        mov esi, kproto.KDP_WP_WRITE
        cmp r12d, kapi.BP_HW_WATCH
        je .wk_ok
        mov esi, kproto.KDP_WP_READ
        cmp r12d, kapi.BP_HW_RWATCH
        je .wk_ok
        mov esi, kproto.KDP_WP_RW
    .wk_ok:
        lea rdi, [rbx + KdpAdapter.cli]
        mov edx, r14d
        mov rcx, r13
        call kcli.kdp_wp_set
        cmp rax, -kproto.KDP_ERR_NO_SLOTS
        je .no_slots
        test rax, rax
        js .io_err

        mov ecx, eax                    // remote_id
        mov eax, dword [rbx + KdpAdapter.next_bp_id]
        inc dword [rbx + KdpAdapter.next_bp_id]
        mov dword [r15 + t.RemoteBpEntry.id], eax
        mov dword [r15 + t.RemoteBpEntry.kind], r12d
        mov qword [r15 + t.RemoteBpEntry.addr], r13
        mov qword [r15 + t.RemoteBpEntry.len], r14
        mov dword [r15 + t.RemoteBpEntry.remote_id], ecx
        mov dword [r15 + t.RemoteBpEntry.hits], 0
        mov r8, qword [rsp]
        test r8, r8
        jz .ok
        mov dword [r8], eax
    .ok:
        xor eax, eax
        jmp .out
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        jmp .out
    .no_slots:
        mov rax, t.TERR_NO_SLOTS
        jmp .out
    .io_err:
        mov rax, t.TERR_IO
    .out:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // kdp_watch_clear(ad=rdi, wp_id=rsi) -> rax (TERR_*)
    kdp_watch_clear:
        jmp kdp_break_clear

    // kdp_threads_list(ad=rdi, out_tids=rsi, max_tids=rdx, out_cur=rcx) -> rax (cnt_or_neg_terr)
    kdp_threads_list:
        cmp dword [rdi + KdpAdapter.connected], 0
        je .no_tgt
        test rcx, rcx
        jz .no_cur
        mov dword [rcx], 0
    .no_cur:
        test rdx, rdx
        jz .z
        mov dword [rsi], 0
        mov eax, 1
        ret
    .z:
        xor eax, eax
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret

    // kdp_thread_select(ad=rdi, tid=rsi) -> rax (TERR_*)
    kdp_thread_select:
        cmp dword [rdi + KdpAdapter.connected], 0
        je .no_tgt
        test esi, esi
        jnz .not_found
        xor eax, eax
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        ret
    .not_found:
        mov rax, t.TERR_NOT_FOUND
        ret

    // kdp_detach(ad=rdi) -> rax (TERR_*)
    kdp_detach:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + KdpAdapter.connected], 0
        je .no_tgt
        lea rdi, [rbx + KdpAdapter.cli]
        call kcli.kdp_detach
        mov edi, dword [rbx + KdpAdapter.cli + kcli.KdpClient.fd]
        call kxport.unix_close
        mov dword [rbx + KdpAdapter.connected], 0
        xor eax, eax
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop rbx
        ret

    // kdp_kill(ad=rdi) -> rax (TERR_*)
    kdp_kill:
        jmp kdp_detach
end
end
