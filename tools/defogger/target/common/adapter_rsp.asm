// tools/defogger/target/common/adapter_rsp.asm — Common target adapter for GDB RSP client
// Consumes tools/defogger/target/rsp/ without modifying it.
// Dependencies: tools/defogger/api/types.asm, tools/defogger/target/common/types.asm,
//               tools/defogger/target/rsp/{types,proto,xml,client,transport_linux}.asm, std/mem.asm
// Regions: text, rodata

import "std/mem.asm" as mem
import "defogger/api/types.asm" as kapi
import "defogger/target/common/types.asm" as t
import "defogger/target/rsp/types.asm" as rt
import "defogger/target/rsp/proto.asm" as rproto
import "defogger/target/rsp/xml.asm" as rxml
import "defogger/target/rsp/client.asm" as rcli
import "defogger/target/rsp/transport_linux.asm" as rtr

if_arch x86
    bits 64
end

RSP_AD_RX_CAP  = 8192
RSP_AD_PKT_CAP = 8192
RSP_AD_TX_CAP  = 8192
RSP_AD_XML_CAP = 65536
RSP_AD_STR_CAP = 8192
RSP_AD_G_CAP   = 2048
RSP_AD_G_AVAIL = 256

struct RspAdapter
    ctx:              u8[rt.RspCtx.SIZE]               // +0
    vt:               u8[rt.RspTransport.SIZE]         // +112
    tr:               u8[rtr.LinuxTransport.SIZE]      // +136
    regtab:           u8[rt.RspRegTable.SIZE]          // +144
    stop_reply:       u8[rt.RspStopReply.SIZE]         // +208
    connected:        u32                              // +752
    arch:             u32                              // +756  t.TARCH_*
    ptr_bytes:        u32                              // +760
    reg_count:        u32                              // +764
    pc_reg_idx:       u32                              // +768
    sp_reg_idx:       u32                              // +772
    next_bp_id:       u32                              // +776
    regs_cache_valid: u32                              // +780
    g_len:            u32                              // +784
    arch_override:    u32                              // +788  0=auto, or TARCH_*
    effective_arch:   u32                              // +792  auto-detected or overridden TARCH_*
    cr0_reg_idx:      u32                              // +796  index of "cr0" in common_regs (or TREG_IDX_NONE)
    cs_reg_idx:       u32                              // +800  index of "cs" in common_regs (or TREG_IDX_NONE)
    _pad0:            u32                              // +804
    memmap:           u8[rt.RspMemMap.SIZE]            // +808
    mem_regions:      u8[rt.RSP_MAX_MEM_REGIONS * rt.RspMemRegion.SIZE]
    rx_buf:           u8[RSP_AD_RX_CAP]
    pkt_buf:          u8[RSP_AD_PKT_CAP]
    tx_buf:           u8[RSP_AD_TX_CAP]
    xml_buf:          u8[RSP_AD_XML_CAP]
    rsp_regs:         u8[t.TMAX_REGS * rt.RspRegDesc.SIZE]
    rsp_strs:         u8[RSP_AD_STR_CAP]
    common_regs:      u8[t.TMAX_REGS * t.TargetRegDesc.SIZE]
    g_buf:            u8[RSP_AD_G_CAP]
    g_avail:          u8[RSP_AD_G_AVAIL]
    bps:              u8[t.TMAX_REMOTE_BPS * t.RemoteBpEntry.SIZE]
end

if_arch x86_64
    contract rsp_init_ops
        inputs    rdi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract rsp_connect_remote
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1760
        stack_net 0
    end
    contract rsp_describe
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract rsp_caps
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract rsp_stop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
    contract rsp_resume
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
    contract rsp_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
    contract rsp_read_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract rsp_write_reg
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_read_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_write_mem
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_break_set
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_break_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_watch_set
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_watch_clear
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_threads_list
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_thread_select
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_detach
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract rsp_kill
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract _rsp_fill_stop_info
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract rsp_set_arch_override
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract rsp_refresh_x86_mode
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 544
        stack_net 0
    end
    contract rsp_effective_pc
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 560
        stack_net 0
    end
    contract rsp_adapter_set_nonstop
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 352
        stack_net 0
    end
    contract rsp_adapter_reverse_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
    contract rsp_adapter_reverse_continue
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1536
        stack_net 0
    end
end

region rodata
    s_rsp_name: byte "rsp-remote", 0
end

region text
if_arch x86_64
    // rsp_init_ops(ops=rdi)
    rsp_init_ops:
        lea rax, [rsp_describe]
        mov qword [rdi + t.TargetOps.describe], rax
        lea rax, [rsp_caps]
        mov qword [rdi + t.TargetOps.caps], rax
        lea rax, [rsp_stop]
        mov qword [rdi + t.TargetOps.stop], rax
        lea rax, [rsp_resume]
        mov qword [rdi + t.TargetOps.resume], rax
        lea rax, [rsp_step]
        mov qword [rdi + t.TargetOps.step], rax
        lea rax, [rsp_read_reg]
        mov qword [rdi + t.TargetOps.read_reg], rax
        lea rax, [rsp_write_reg]
        mov qword [rdi + t.TargetOps.write_reg], rax
        lea rax, [rsp_read_mem]
        mov qword [rdi + t.TargetOps.read_mem], rax
        lea rax, [rsp_write_mem]
        mov qword [rdi + t.TargetOps.write_mem], rax
        lea rax, [rsp_break_set]
        mov qword [rdi + t.TargetOps.break_set], rax
        lea rax, [rsp_break_clear]
        mov qword [rdi + t.TargetOps.break_clear], rax
        lea rax, [rsp_watch_set]
        mov qword [rdi + t.TargetOps.watch_set], rax
        lea rax, [rsp_watch_clear]
        mov qword [rdi + t.TargetOps.watch_clear], rax
        lea rax, [rsp_threads_list]
        mov qword [rdi + t.TargetOps.threads_list], rax
        lea rax, [rsp_thread_select]
        mov qword [rdi + t.TargetOps.thread_select], rax
        lea rax, [rsp_detach]
        mov qword [rdi + t.TargetOps.detach], rax
        lea rax, [rsp_kill]
        mov qword [rdi + t.TargetOps.kill], rax
        ret

    // rsp_connect_remote(adapter=rdi, spec_ptr=rsi, spec_len=rdx) -> rax (TERR_*)
    // spec: "unix:<path>" or "[host:]<port>" (loopback TCP)
    rsp_connect_remote:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 288                    // [rsp+0..255]=NUL path buffer
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx

        // If already connected, close existing fd
        cmp dword [rbx + RspAdapter.connected], 0
        je .not_prev
        lea rdi, [rbx + RspAdapter.tr]
        call rtr.close_fn
        mov dword [rbx + RspAdapter.connected], 0
    .not_prev:
        // Reset metadata and bp table
        mov dword [rbx + RspAdapter.connected], 0
        mov dword [rbx + RspAdapter.arch], t.TARCH_UNKNOWN
        mov dword [rbx + RspAdapter.arch_override], 0
        mov dword [rbx + RspAdapter.effective_arch], t.TARCH_UNKNOWN
        mov dword [rbx + RspAdapter.ptr_bytes], 8
        mov dword [rbx + RspAdapter.reg_count], 0
        mov dword [rbx + RspAdapter.pc_reg_idx], t.TREG_IDX_NONE
        mov dword [rbx + RspAdapter.sp_reg_idx], t.TREG_IDX_NONE
        mov dword [rbx + RspAdapter.cr0_reg_idx], t.TREG_IDX_NONE
        mov dword [rbx + RspAdapter.cs_reg_idx], t.TREG_IDX_NONE
        mov dword [rbx + RspAdapter.next_bp_id], 1
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        mov dword [rbx + RspAdapter.g_len], 0
        lea rdi, [rbx + RspAdapter.memmap]
        lea rsi, [rbx + RspAdapter.mem_regions]
        mov edx, rt.RSP_MAX_MEM_REGIONS
        call rxml.memmap_init
        lea rdi, [rbx + RspAdapter.bps]
        mov esi, t.TMAX_REMOTE_BPS * t.RemoteBpEntry.SIZE
        call mem.zero

        lea rdi, [rbx + RspAdapter.vt]
        call rtr.init_vtable
        mov dword [rbx + RspAdapter.tr + rtr.LinuxTransport.fd], -1
        mov dword [rbx + RspAdapter.tr + rtr.LinuxTransport.log_fd], -1

        // Check "unix:" prefix
        cmp r13, 6
        jb .try_tcp
        cmp byte [r12 + 0], 'u'
        jne .try_tcp
        cmp byte [r12 + 1], 'n'
        jne .try_tcp
        cmp byte [r12 + 2], 'i'
        jne .try_tcp
        cmp byte [r12 + 3], 'x'
        jne .try_tcp
        cmp byte [r12 + 4], ':'
        jne .try_tcp

        // Copy unix path to stack buffer with NUL
        lea rsi, [r12 + 5]
        lea rcx, [r13 - 5]
        cmp rcx, 255
        jae .err_inval
        mov rdi, rsp
        xor edx, edx
    .cp_u:
        cmp rdx, rcx
        jae .cp_u_done
        movzx eax, byte [rsi + rdx]
        mov byte [rdi + rdx], al
        inc rdx
        jmp .cp_u
    .cp_u_done:
        mov byte [rdi + rdx], 0
        lea rdi, [rbx + RspAdapter.tr]
        mov rsi, rsp
        call rtr.connect_unix
        test rax, rax
        js .err_io
        jmp .connected_sock

    .try_tcp:
        // Find last ':' in spec; parse decimal port after it (or whole spec if no ':')
        mov rcx, r13
        xor r8d, r8d                    // port_start = 0
    .find_col:
        test rcx, rcx
        jz .parse_port
        dec rcx
        cmp byte [r12 + rcx], ':'
        jne .find_col
        lea r8, [rcx + 1]
    .parse_port:
        cmp r8, r13
        jae .err_inval
        xor eax, eax
    .port_lp:
        cmp r8, r13
        jae .port_ok
        movzx edx, byte [r12 + r8]
        cmp dl, '0'
        jb .err_inval
        cmp dl, '9'
        ja .err_inval
        imul rax, rax, 10
        sub dl, '0'
        add rax, rdx
        inc r8
        jmp .port_lp
    .port_ok:
        test rax, rax
        jz .err_inval
        cmp rax, 65535
        ja .err_inval
        lea rdi, [rbx + RspAdapter.tr]
        mov esi, eax
        call rtr.connect_tcp_loopback
        test rax, rax
        js .err_io

    .connected_sock:
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.vt]
        lea rdx, [rbx + RspAdapter.tr]
        call rcli.rsp_init

        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.rx_buf]
        mov edx, RSP_AD_RX_CAP
        lea rcx, [rbx + RspAdapter.pkt_buf]
        mov r8d, RSP_AD_PKT_CAP
        call rcli.rsp_set_rx_pkt

        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.tx_buf]
        mov edx, RSP_AD_TX_CAP
        call rcli.rsp_set_tx

        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.stop_reply]
        call rcli.rsp_handshake
        test rax, rax
        js .err_io_close

        // Fetch target.xml
        lea rdi, [rbx + RspAdapter.regtab]
        lea rsi, [rbx + RspAdapter.rsp_regs]
        mov edx, t.TMAX_REGS
        lea rcx, [rbx + RspAdapter.rsp_strs]
        mov r8d, RSP_AD_STR_CAP
        call rxml.regtab_init

        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.regtab]
        lea rdx, [rbx + RspAdapter.xml_buf]
        mov ecx, RSP_AD_XML_CAP
        call rxml.fetch_target_xml
        // Even if target.xml isn't supported, continue with whatever regtab has

        // Map architecture
        mov eax, dword [rbx + RspAdapter.regtab + rt.RspRegTable.arch_id]
        cmp eax, rt.RSP_ARCH_AARCH64
        je .arch_a64
        cmp eax, rt.RSP_ARCH_I386
        je .arch_i386
        cmp eax, rt.RSP_ARCH_X86_64
        je .arch_x64
        mov dword [rbx + RspAdapter.arch], t.TARCH_X86_64
        mov dword [rbx + RspAdapter.ptr_bytes], 8
        jmp .build_regs
    .arch_a64:
        mov dword [rbx + RspAdapter.arch], t.TARCH_AARCH64
        mov dword [rbx + RspAdapter.ptr_bytes], 8
        jmp .build_regs
    .arch_i386:
        mov dword [rbx + RspAdapter.arch], t.TARCH_X86_32
        mov dword [rbx + RspAdapter.ptr_bytes], 4
        jmp .build_regs
    .arch_x64:
        mov dword [rbx + RspAdapter.arch], t.TARCH_X86_64
        mov dword [rbx + RspAdapter.ptr_bytes], 8

    .build_regs:
        // Convert RspRegDesc[0..n-1] -> TargetRegDesc[0..n-1]
        mov r14d, dword [rbx + RspAdapter.regtab + rt.RspRegTable.regs_count]
        cmp r14d, t.TMAX_REGS
        jbe .rc_ok
        mov r14d, t.TMAX_REGS
    .rc_ok:
        mov dword [rbx + RspAdapter.reg_count], r14d
        xor r15d, r15d
    .reg_lp:
        cmp r15d, r14d
        jae .regs_done
        imul rax, r15, rt.RspRegDesc.SIZE
        lea r8, [rbx + RspAdapter.rsp_regs + rax]
        imul rax, r15, t.TargetRegDesc.SIZE
        lea r9, [rbx + RspAdapter.common_regs + rax]

        mov eax, dword [r8 + rt.RspRegDesc.name_off]
        lea r10, [rbx + RspAdapter.rsp_strs + rax]
        mov qword [r9 + t.TargetRegDesc.name_ptr], r10
        movzx r11d, word [r8 + rt.RspRegDesc.name_len]
        mov dword [r9 + t.TargetRegDesc.name_len], r11d
        mov eax, dword [r8 + rt.RspRegDesc.bitsize]
        mov dword [r9 + t.TargetRegDesc.bitsize], eax
        mov eax, dword [r8 + rt.RspRegDesc.regnum]
        mov dword [r9 + t.TargetRegDesc.reg_id], eax
        mov eax, dword [r8 + rt.RspRegDesc.g_offset]
        mov dword [r9 + t.TargetRegDesc.offset], eax
        mov dword [r9 + t.TargetRegDesc.flags], t.TREG_FLAG_GP
        mov dword [r9 + 28], 0

        // Detect PC ("rip", "eip", "pc"), SP ("rsp", "esp", "sp"), CR0 ("cr0"), CS ("cs")
        cmp r11d, 2
        je .chk_len2
        cmp r11d, 3
        jne .reg_nx
        cmp byte [r10 + 0], 'c'
        jne .chk_pc3
        cmp byte [r10 + 1], 'r'
        jne .chk_pc3
        cmp byte [r10 + 2], '0'
        jne .chk_pc3
        mov dword [rbx + RspAdapter.cr0_reg_idx], r15d
        jmp .reg_nx
    .chk_pc3:
        cmp byte [r10 + 1], 'i'
        jne .chk_sp3
        cmp byte [r10 + 2], 'p'
        jne .reg_nx
        cmp byte [r10 + 0], 'r'
        je .is_pc
        cmp byte [r10 + 0], 'e'
        je .is_pc
        jmp .reg_nx
    .chk_sp3:
        cmp byte [r10 + 1], 's'
        jne .reg_nx
        cmp byte [r10 + 2], 'p'
        jne .reg_nx
        cmp byte [r10 + 0], 'r'
        je .is_sp
        cmp byte [r10 + 0], 'e'
        je .is_sp
        jmp .reg_nx
    .chk_len2:
        cmp byte [r10 + 0], 'p'
        jne .chk_sp2
        cmp byte [r10 + 1], 'c'
        je .is_pc
        jmp .reg_nx
    .chk_sp2:
        cmp byte [r10 + 0], 's'
        jne .chk_cs2
        cmp byte [r10 + 1], 'p'
        je .is_sp
        jmp .reg_nx
    .chk_cs2:
        cmp byte [r10 + 0], 'c'
        jne .reg_nx
        cmp byte [r10 + 1], 's'
        jne .reg_nx
        mov dword [rbx + RspAdapter.cs_reg_idx], r15d
        jmp .reg_nx
    .is_pc:
        mov dword [r9 + t.TargetRegDesc.flags], t.TREG_FLAG_PC
        mov dword [rbx + RspAdapter.pc_reg_idx], r15d
        jmp .reg_nx
    .is_sp:
        mov dword [r9 + t.TargetRegDesc.flags], t.TREG_FLAG_GP | t.TREG_FLAG_SP
        mov dword [rbx + RspAdapter.sp_reg_idx], r15d
    .reg_nx:
        inc r15d
        jmp .reg_lp

    .regs_done:
        mov eax, dword [rbx + RspAdapter.arch]
        mov dword [rbx + RspAdapter.effective_arch], eax

        // Fetch qXfer:memory-map:read if peer advertised support
        test dword [rbx + RspAdapter.ctx + rt.RspCtx.features], rt.RSP_FEAT_XFER_MEMMAP
        jz .skip_memmap
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.memmap]
        lea rdx, [rbx + RspAdapter.xml_buf]
        mov ecx, RSP_AD_XML_CAP
        call rxml.fetch_memory_map
    .skip_memmap:
        mov dword [rbx + RspAdapter.connected], 1
        // Auto-detect x86 real mode (CR0.PE == 0) if cr0 exposed
        mov rdi, rbx
        call rsp_refresh_x86_mode
        xor eax, eax
        jmp .out
    .err_io_close:
        lea rdi, [rbx + RspAdapter.tr]
        call rtr.close_fn
    .err_io:
        mov rax, t.TERR_IO
        jmp .out
    .err_inval:
        mov rax, t.TERR_INVAL
    .out:
        add rsp, 288
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_caps(ad=rdi) -> rax (TCAP_*)
    rsp_caps:
        mov eax, t.TCAP_SW_BP | t.TCAP_HW_BP | t.TCAP_WATCH_W | t.TCAP_WATCH_R | t.TCAP_WATCH_RW | t.TCAP_STEP | t.TCAP_CONT | t.TCAP_STOP | t.TCAP_READ_REGS | t.TCAP_WRITE_REGS | t.TCAP_READ_MEM | t.TCAP_WRITE_MEM | t.TCAP_THREADS | t.TCAP_DETACH | t.TCAP_KILL
        cmp dword [rdi + RspAdapter.connected], 0
        je .done
        cmp dword [rdi + RspAdapter.memmap + rt.RspMemMap.count], 0
        je .no_mm
        or rax, t.TCAP_MAPS
    .no_mm:
        mov edx, dword [rdi + RspAdapter.ctx + rt.RspCtx.features]
        test edx, rt.RSP_FEAT_REV_STEP
        jz .no_rs
        or rax, t.TCAP_REVERSE_STEP
    .no_rs:
        test edx, rt.RSP_FEAT_REV_CONT
        jz .no_rc
        or rax, t.TCAP_REVERSE_CONT
    .no_rc:
        test edx, rt.RSP_FEAT_NONSTOP
        jz .no_ns
        or rax, t.TCAP_NONSTOP
    .no_ns:
        mov ecx, dword [rdi + RspAdapter.ctx + rt.RspCtx.state]
        cmp ecx, rt.RSP_STATE_NONE
        je .done
        cmp ecx, rt.RSP_STATE_EXITED
        je .done
        or rax, t.TCAP_ACTIVE
        cmp ecx, rt.RSP_STATE_STOPPED
        jne .done
        or rax, t.TCAP_STOPPED
    .done:
        ret

    // rsp_describe(ad=rdi, out_desc=rsi) -> rax (TERR_OK)
    rsp_describe:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        mov dword [r12 + t.TargetDesc.backend], t.TBACKEND_RSP
        mov eax, dword [rbx + RspAdapter.effective_arch]
        test eax, eax
        jnz .have_ea
        mov eax, dword [rbx + RspAdapter.arch]
    .have_ea:
        mov dword [r12 + t.TargetDesc.arch], eax
        mov ecx, 8
        cmp eax, t.TARCH_X86_16
        jne .chk_pb32
        mov ecx, 2
        jmp .set_pb
    .chk_pb32:
        cmp eax, t.TARCH_X86_32
        jne .set_pb
        mov ecx, 4
    .set_pb:
        mov dword [r12 + t.TargetDesc.ptr_bytes], ecx
        mov dword [r12 + t.TargetDesc.priv_level], 0
        mov dword [r12 + t.TargetDesc.hw_bp_slots], 4
        mov dword [r12 + t.TargetDesc.hw_wp_slots], 4
        mov eax, dword [rbx + RspAdapter.reg_count]
        mov dword [r12 + t.TargetDesc.reg_count], eax
        mov eax, dword [rbx + RspAdapter.pc_reg_idx]
        mov dword [r12 + t.TargetDesc.pc_reg_idx], eax
        mov eax, dword [rbx + RspAdapter.sp_reg_idx]
        mov dword [r12 + t.TargetDesc.sp_reg_idx], eax
        mov eax, dword [rbx + RspAdapter.ctx + rt.RspCtx.state]
        mov dword [r12 + t.TargetDesc.state], eax
        lea rax, [rbx + RspAdapter.common_regs]
        mov qword [r12 + t.TargetDesc.regs_ptr], rax
        lea rax, [s_rsp_name]
        mov qword [r12 + t.TargetDesc.name_ptr], rax
        mov rdi, rbx
        call rsp_caps
        mov qword [r12 + t.TargetDesc.caps], rax
        xor eax, eax
        pop r12
        pop rbx
        ret

    // _rsp_fill_stop_info(ad=rdi, out_stop=rsi)
    _rsp_fill_stop_info:
        push rbx
        push r12
        sub rsp, 16
        mov rbx, rdi
        mov r12, rsi
        test r12, r12
        jz .out
        mov eax, dword [rbx + RspAdapter.stop_reply + rt.RspStopReply.kind]
        mov ecx, kapi.STOP_SIGNAL
        cmp eax, rt.RSP_STOP_SWBREAK
        je .k_sw
        cmp eax, rt.RSP_STOP_HWBREAK
        je .k_hw
        cmp eax, rt.RSP_STOP_WATCH_WRITE
        je .k_wp
        cmp eax, rt.RSP_STOP_WATCH_READ
        je .k_wp
        cmp eax, rt.RSP_STOP_WATCH_ACCESS
        je .k_wp
        cmp eax, rt.RSP_STOP_EXITED
        je .k_ex
        cmp eax, rt.RSP_STOP_TERMINATED
        je .k_kl
        jmp .k_set
    .k_sw:
        mov ecx, kapi.STOP_SW_BP
        jmp .k_set
    .k_hw:
        mov ecx, kapi.STOP_HW_BP
        jmp .k_set
    .k_wp:
        mov ecx, kapi.STOP_WATCH
        jmp .k_set
    .k_ex:
        mov ecx, kapi.STOP_EXITED
        jmp .k_set
    .k_kl:
        mov ecx, kapi.STOP_KILLED
    .k_set:
        mov dword [r12 + t.TargetStopInfo.reason], ecx
        mov eax, dword [rbx + RspAdapter.stop_reply + rt.RspStopReply.signal]
        mov dword [r12 + t.TargetStopInfo.signal], eax
        mov dword [r12 + t.TargetStopInfo.bp_id], 0
        mov eax, dword [rbx + RspAdapter.stop_reply + rt.RspStopReply.tid]
        mov dword [r12 + t.TargetStopInfo.tid], eax
        mov rax, qword [rbx + RspAdapter.stop_reply + rt.RspStopReply.watch_addr]
        mov qword [r12 + t.TargetStopInfo.watch_addr], rax
        mov eax, dword [rbx + RspAdapter.stop_reply + rt.RspStopReply.has_watch]
        mov dword [r12 + t.TargetStopInfo.has_watch], eax
        mov qword [r12 + t.TargetStopInfo.detail], 0
        mov qword [r12 + t.TargetStopInfo.pc], 0

        // If stopped, read PC and match bp_id if applicable
        cmp dword [rbx + RspAdapter.ctx + rt.RspCtx.state], rt.RSP_STATE_STOPPED
        jne .out
        mov esi, dword [rbx + RspAdapter.pc_reg_idx]
        cmp esi, t.TREG_IDX_NONE
        je .out
        mov rdi, rbx
        mov rdx, rsp
        call rsp_read_reg
        test rax, rax
        js .out
        mov rax, qword [rsp]
        mov qword [r12 + t.TargetStopInfo.pc], rax
        // Match against local bps[] table by address
        xor ecx, ecx
    .bp_m:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .out
        imul rdx, rcx, t.RemoteBpEntry.SIZE
        lea r8, [rbx + RspAdapter.bps + rdx]
        cmp dword [r8 + t.RemoteBpEntry.id], 0
        je .bp_mnx
        cmp qword [r8 + t.RemoteBpEntry.addr], rax
        jne .bp_mnx
        inc dword [r8 + t.RemoteBpEntry.hits]
        mov edx, dword [r8 + t.RemoteBpEntry.id]
        mov dword [r12 + t.TargetStopInfo.bp_id], edx
        cmp dword [r12 + t.TargetStopInfo.reason], kapi.STOP_SIGNAL
        jne .out
        mov edx, dword [r8 + t.RemoteBpEntry.kind]
        cmp edx, kapi.BP_SW
        je .set_sw
        cmp edx, kapi.BP_HW_EXEC
        je .set_hw
        jmp .out
    .set_sw:
        mov dword [r12 + t.TargetStopInfo.reason], kapi.STOP_SW_BP
        jmp .out
    .set_hw:
        mov dword [r12 + t.TargetStopInfo.reason], kapi.STOP_HW_BP
        jmp .out
    .bp_mnx:
        inc ecx
        jmp .bp_m
    .out:
        add rsp, 16
        pop r12
        pop rbx
        ret

    // rsp_stop(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    rsp_stop:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.stop_reply]
        call rcli.rsp_interrupt
        test rax, rax
        js .io_err
        mov rdi, rbx
        mov rsi, r12
        call _rsp_fill_stop_info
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

    // rsp_resume(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    rsp_resume:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.stop_reply]
        call rcli.rsp_continue
        test rax, rax
        js .io_err
        mov rdi, rbx
        mov rsi, r12
        call _rsp_fill_stop_info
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

    // rsp_step(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    rsp_step:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.stop_reply]
        call rcli.rsp_step
        test rax, rax
        js .io_err
        mov rdi, rbx
        mov rsi, r12
        call _rsp_fill_stop_info
        test r12, r12
        jz .ok
        cmp dword [r12 + t.TargetStopInfo.reason], kapi.STOP_SIGNAL
        jne .ok
        cmp dword [r12 + t.TargetStopInfo.signal], 5
        jne .ok
        mov dword [r12 + t.TargetStopInfo.reason], kapi.STOP_STEP
    .ok:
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

    // rsp_read_reg(ad=rdi, reg_idx=rsi, out_val=rdx) -> rax (TERR_*)
    rsp_read_reg:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 24                     // [rsp+0..15]=tmp reg bytes
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        cmp r12d, dword [rbx + RspAdapter.reg_count]
        jae .inval

        imul rax, r12, t.TargetRegDesc.SIZE
        lea r14, [rbx + RspAdapter.common_regs + rax]
        mov eax, dword [r14 + t.TargetRegDesc.bitsize]
        add eax, 7
        shr eax, 3                      // byte_len
        test eax, eax
        jz .unavail
        cmp eax, 8
        ja .try_p_reg                   // >64-bit reg: read via p or report first 8B
        mov ecx, eax                    // rcx = byte_len (1..8)

        // Check if g_offset is known
        mov edx, dword [r14 + t.TargetRegDesc.offset]
        cmp edx, rt.RSP_REG_GOFF_UNKNOWN
        je .try_p_reg

        // Refresh g cache if invalid
        cmp dword [rbx + RspAdapter.regs_cache_valid], 0
        jne .g_ready
        push rcx
        push rdx
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.g_buf]
        mov edx, RSP_AD_G_CAP
        lea rcx, [rbx + RspAdapter.g_avail]
        call rcli.rsp_read_all_regs
        pop rdx
        pop rcx
        test rax, rax
        js .try_p_reg
        mov dword [rbx + RspAdapter.g_len], eax
        mov dword [rbx + RspAdapter.regs_cache_valid], 1
    .g_ready:
        lea eax, [edx + ecx]
        cmp eax, dword [rbx + RspAdapter.g_len]
        ja .try_p_reg

        // Check availability bitmap for every byte in [edx .. edx+ecx)
        xor r8d, r8d
    .av_lp:
        cmp r8d, ecx
        jae .av_ok
        lea r9d, [edx + r8d]
        mov r10d, r9d
        shr r10d, 3
        and r9d, 7
        movzx r11d, byte [rbx + RspAdapter.g_avail + r10]
        bt r11d, r9d
        jnc .unavail                    // Unknown stays unknown!
        inc r8d
        jmp .av_lp
    .av_ok:
        // Assemble little-endian value from g_buf[edx .. edx+ecx)
        xor eax, eax
        mov r8d, ecx
    .rd_lp:
        dec r8d
        shl rax, 8
        lea r9d, [edx + r8d]
        movzx r10d, byte [rbx + RspAdapter.g_buf + r9]
        or rax, r10
        test r8d, r8d
        jnz .rd_lp
        mov qword [r13], rax
        xor eax, eax
        jmp .out

    .try_p_reg:
        mov qword [rsp + 0], 0
        mov qword [rsp + 8], 0
        lea rdi, [rbx + RspAdapter.ctx]
        mov esi, dword [r14 + t.TargetRegDesc.reg_id]
        mov rdx, rsp
        mov ecx, 16
        call rcli.rsp_read_reg
        cmp rax, rt.RSP_ERR_UNAVAIL
        je .unavail
        test rax, rax
        js .unavail
        mov rax, qword [rsp + 0]
        mov qword [r13], rax
        xor eax, eax
        jmp .out

    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        jmp .out
    .inval:
        mov rax, t.TERR_INVAL
        jmp .out
    .unavail:
        mov rax, t.TERR_UNAVAIL
    .out:
        add rsp, 24
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_write_reg(ad=rdi, reg_idx=rsi, val=rdx) -> rax (TERR_*)
    rsp_write_reg:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        cmp esi, dword [rbx + RspAdapter.reg_count]
        jae .inval
        mov qword [rsp], rdx
        imul rax, rsi, t.TargetRegDesc.SIZE
        lea r8, [rbx + RspAdapter.common_regs + rax]
        mov ecx, dword [r8 + t.TargetRegDesc.bitsize]
        add ecx, 7
        shr ecx, 3
        cmp ecx, 8
        jbe .len_ok
        mov ecx, 8
    .len_ok:
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        mov esi, dword [r8 + t.TargetRegDesc.reg_id]
        mov rdx, rsp
        call rcli.rsp_write_reg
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
        add rsp, 16
        pop rbx
        ret

    // rsp_read_mem(ad=rdi, addr=rsi, buf=rdx, len=rcx) -> (rax=n_or_neg_terr, rdx=fault)
    rsp_read_mem:
        push rbx
        mov rbx, rcx
        cmp dword [rdi + RspAdapter.connected], 0
        je .no_tgt
        // rsp_read_mem(ctx=rdi, addr=rsi, len=rdx, out_buf=rcx)
        lea rdi, [rdi + RspAdapter.ctx]
        mov r8, rdx                     // out_buf
        mov rdx, rcx                    // len
        mov rcx, r8                     // out_buf
        call rcli.rsp_read_mem
        test rax, rax
        js .fault
        xor edx, edx
        cmp rax, rbx
        jae .ok
        mov edx, 1
    .ok:
        pop rbx
        ret
    .fault:
        mov rax, t.TERR_FAULT
        mov edx, 1
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        xor edx, edx
        pop rbx
        ret

    // rsp_write_mem(ad=rdi, addr=rsi, buf=rdx, len=rcx) -> rax (n_or_neg_terr)
    // Respects qXfer:memory-map:read regions: refuses writes to ROM/flash regions.
    rsp_write_mem:
        push rbx
        push r12
        push r13
        push r14
        mov r12, rdi
        mov r13, rsi
        mov r14, rdx
        mov rbx, rcx
        cmp dword [r12 + RspAdapter.connected], 0
        je .no_tgt
        cmp dword [r12 + RspAdapter.memmap + rt.RspMemMap.count], 0
        je .do_wr
        lea rdi, [r12 + RspAdapter.memmap]
        mov rsi, r13
        call rxml.memmap_find_region
        test rax, rax
        jz .do_wr
        mov ecx, dword [rax + rt.RspMemRegion.kind]
        cmp ecx, rt.RSP_MEM_ROM
        je .fault
        cmp ecx, rt.RSP_MEM_FLASH
        je .fault
    .do_wr:
        lea rdi, [r12 + RspAdapter.ctx]
        mov rsi, r13
        mov rdx, r14
        mov rcx, rbx
        call rcli.rsp_write_mem
        test rax, rax
        js .fault
        mov rax, rbx
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .fault:
        mov rax, t.TERR_FAULT
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rsp_break_set(ad=rdi, kind=rsi, addr=rdx, out_id=rcx) -> rax (TERR_*)
    rsp_break_set:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi
        mov r12d, esi                   // kapi.BP_SW or BP_HW_EXEC
        mov r13, rdx                    // addr
        mov r14, rcx                    // out_id
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt

        // Find free slot in bps[]
        xor ecx, ecx
    .find_sl:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .no_slots
        imul rax, rcx, t.RemoteBpEntry.SIZE
        lea r15, [rbx + RspAdapter.bps + rax]
        cmp dword [r15 + t.RemoteBpEntry.id], 0
        je .sl_ok
        inc ecx
        jmp .find_sl
    .sl_ok:
        xor esi, esi                    // RSP_BP_SW = 0
        cmp r12d, kapi.BP_SW
        je .kind_ok
        mov esi, rt.RSP_BP_HW
    .kind_ok:
        mov ecx, 1
        cmp dword [rbx + RspAdapter.arch], t.TARCH_AARCH64
        jne .sz_ok
        mov ecx, 4
    .sz_ok:
        lea rdi, [rbx + RspAdapter.ctx]
        mov rdx, r13
        call rcli.rsp_insert_bp
        cmp rax, rt.RSP_ERR_UNSUPPORTED
        je .unsup
        test rax, rax
        js .io_err

        mov eax, dword [rbx + RspAdapter.next_bp_id]
        inc dword [rbx + RspAdapter.next_bp_id]
        mov dword [r15 + t.RemoteBpEntry.id], eax
        mov dword [r15 + t.RemoteBpEntry.kind], r12d
        mov qword [r15 + t.RemoteBpEntry.addr], r13
        mov qword [r15 + t.RemoteBpEntry.len], 1
        cmp dword [rbx + RspAdapter.arch], t.TARCH_AARCH64
        jne .len_st
        mov qword [r15 + t.RemoteBpEntry.len], 4
    .len_st:
        mov dword [r15 + t.RemoteBpEntry.remote_id], 0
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
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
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

    // rsp_break_clear(ad=rdi, bp_id=rsi) -> rax (TERR_*)
    rsp_break_clear:
        push rbx
        push r12
        mov rbx, rdi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        test esi, esi
        jz .not_found
        xor ecx, ecx
    .lp:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .not_found
        imul rax, rcx, t.RemoteBpEntry.SIZE
        lea r12, [rbx + RspAdapter.bps + rax]
        cmp dword [r12 + t.RemoteBpEntry.id], esi
        je .found
        inc ecx
        jmp .lp
    .found:
        mov eax, dword [r12 + t.RemoteBpEntry.kind]
        xor esi, esi                    // RSP_BP_SW = 0
        cmp eax, kapi.BP_SW
        je .rm_call
        mov esi, rt.RSP_BP_HW
        cmp eax, kapi.BP_HW_EXEC
        je .rm_call
        mov esi, rt.RSP_WP_WRITE
        cmp eax, kapi.BP_HW_WATCH
        je .rm_call
        mov esi, rt.RSP_WP_READ
        cmp eax, kapi.BP_HW_RWATCH
        je .rm_call
        mov esi, rt.RSP_WP_ACCESS
    .rm_call:
        lea rdi, [rbx + RspAdapter.ctx]
        mov rdx, qword [r12 + t.RemoteBpEntry.addr]
        mov rcx, qword [r12 + t.RemoteBpEntry.len]
        call rcli.rsp_remove_bp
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

    // rsp_watch_set(ad=rdi, kind=rsi, addr=rdx, len=rcx, out_id=r8) -> rax (TERR_*)
    rsp_watch_set:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16
        mov rbx, rdi
        mov r12d, esi                   // kapi.BP_HW_WATCH/RWATCH/AWATCH
        mov r13, rdx                    // addr
        mov r14, rcx                    // len
        mov qword [rsp], r8             // out_id
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt

        xor ecx, ecx
    .find_sl:
        cmp ecx, t.TMAX_REMOTE_BPS
        jae .no_slots
        imul rax, rcx, t.RemoteBpEntry.SIZE
        lea r15, [rbx + RspAdapter.bps + rax]
        cmp dword [r15 + t.RemoteBpEntry.id], 0
        je .sl_ok
        inc ecx
        jmp .find_sl
    .sl_ok:
        mov esi, rt.RSP_WP_WRITE
        cmp r12d, kapi.BP_HW_WATCH
        je .wk_ok
        mov esi, rt.RSP_WP_READ
        cmp r12d, kapi.BP_HW_RWATCH
        je .wk_ok
        mov esi, rt.RSP_WP_ACCESS
    .wk_ok:
        lea rdi, [rbx + RspAdapter.ctx]
        mov rdx, r13
        mov rcx, r14
        call rcli.rsp_insert_bp
        cmp rax, rt.RSP_ERR_UNSUPPORTED
        je .unsup
        test rax, rax
        js .io_err

        mov eax, dword [rbx + RspAdapter.next_bp_id]
        inc dword [rbx + RspAdapter.next_bp_id]
        mov dword [r15 + t.RemoteBpEntry.id], eax
        mov dword [r15 + t.RemoteBpEntry.kind], r12d
        mov qword [r15 + t.RemoteBpEntry.addr], r13
        mov qword [r15 + t.RemoteBpEntry.len], r14
        mov dword [r15 + t.RemoteBpEntry.remote_id], 0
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
    .unsup:
        mov rax, t.TERR_UNSUPPORTED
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

    // rsp_watch_clear(ad=rdi, wp_id=rsi) -> rax (TERR_*)
    rsp_watch_clear:
        jmp rsp_break_clear

    // rsp_threads_list(ad=rdi, out_tids=rsi, max_tids=rdx, out_cur=rcx) -> rax (cnt_or_neg_terr)
    rsp_threads_list:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rcx
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        test r12, r12
        jz .no_cur
        mov eax, dword [rbx + RspAdapter.ctx + rt.RspCtx.cur_tid]
        mov dword [r12], eax
    .no_cur:
        lea rdi, [rbx + RspAdapter.ctx]
        call rcli.rsp_list_threads
        test rax, rax
        js .io_err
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

    // rsp_thread_select(ad=rdi, tid=rsi) -> rax (TERR_*)
    rsp_thread_select:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        mov esi, 'g'
        mov rdx, r12
        call rcli.rsp_set_thread
        test rax, rax
        js .io_err
        lea rdi, [rbx + RspAdapter.ctx]
        mov esi, 'c'
        mov rdx, r12
        call rcli.rsp_set_thread
        mov dword [rbx + RspAdapter.ctx + rt.RspCtx.cur_tid], r12d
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

    // rsp_detach(ad=rdi) -> rax (TERR_*)
    rsp_detach:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        lea rdi, [rbx + RspAdapter.ctx]
        call rcli.rsp_detach
        lea rdi, [rbx + RspAdapter.tr]
        call rtr.close_fn
        mov dword [rbx + RspAdapter.connected], 0
        mov dword [rbx + RspAdapter.ctx + rt.RspCtx.state], rt.RSP_STATE_NONE
        xor eax, eax
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop rbx
        ret

    // rsp_kill(ad=rdi) -> rax (TERR_*)
    rsp_kill:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + RspAdapter.connected], 0
        je .no_tgt
        lea rdi, [rbx + RspAdapter.ctx]
        call rcli.rsp_kill
        lea rdi, [rbx + RspAdapter.tr]
        call rtr.close_fn
        mov dword [rbx + RspAdapter.connected], 0
        mov dword [rbx + RspAdapter.ctx + rt.RspCtx.state], rt.RSP_STATE_NONE
        xor eax, eax
        pop rbx
        ret
    .no_tgt:
        mov rax, t.TERR_NO_TARGET
        pop rbx
        ret

    // rsp_set_arch_override(ad=rdi, arch=rsi)
    // arch: 0=auto, or TARCH_X86_16 / TARCH_X86_32 / TARCH_X86_64 / TARCH_AARCH64
    rsp_set_arch_override:
        mov dword [rdi + RspAdapter.arch_override], esi
        test esi, esi
        jz .sao_auto
        mov dword [rdi + RspAdapter.effective_arch], esi
        ret
    .sao_auto:
        mov eax, dword [rdi + RspAdapter.arch]
        mov dword [rdi + RspAdapter.effective_arch], eax
        ret

    // rsp_refresh_x86_mode(ad=rdi) -> rax = effective TARCH_*
    // Auto-detects 16-bit x86 real mode when CR0.PE == 0 (if target.xml exposes cr0).
    rsp_refresh_x86_mode:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        mov eax, dword [rbx + RspAdapter.arch_override]
        test eax, eax
        jnz .rxm_set
        mov eax, dword [rbx + RspAdapter.arch]
        cmp eax, t.TARCH_AARCH64
        je .rxm_set
        test eax, eax
        jz .rxm_set
        mov esi, dword [rbx + RspAdapter.cr0_reg_idx]
        cmp esi, t.TREG_IDX_NONE
        je .rxm_set
        cmp dword [rbx + RspAdapter.connected], 0
        je .rxm_set
        cmp dword [rbx + RspAdapter.ctx + rt.RspCtx.state], rt.RSP_STATE_STOPPED
        jne .rxm_set
        mov rdi, rbx
        lea rdx, [rsp]
        call rsp_read_reg
        test rax, rax
        js .rxm_base
        mov rax, qword [rsp]
        test rax, 1                     // CR0.PE (bit 0)
        jnz .rxm_base
        mov eax, t.TARCH_X86_16
        jmp .rxm_set
    .rxm_base:
        mov eax, dword [rbx + RspAdapter.arch]
    .rxm_set:
        mov dword [rbx + RspAdapter.effective_arch], eax
        add rsp, 16
        pop rbx
        ret

    // rsp_effective_pc(ad=rdi, raw_pc=rsi) -> rax = linear PC
    // In 16-bit real mode (TARCH_X86_16), linearizes (CS << 4) + (IP & 0xFFFF) when CS is exposed.
    rsp_effective_pc:
        push rbx
        push r12
        sub rsp, 16
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.effective_arch], t.TARCH_X86_16
        jne .epc_raw
        cmp r12, 0x10000
        jae .epc_raw
        mov esi, dword [rbx + RspAdapter.cs_reg_idx]
        cmp esi, t.TREG_IDX_NONE
        je .epc_raw
        mov rdi, rbx
        lea rdx, [rsp]
        call rsp_read_reg
        test rax, rax
        js .epc_raw
        mov rax, qword [rsp]
        and rax, 0xFFFF
        shl rax, 4
        and r12, 0xFFFF
        add rax, r12
        jmp .epc_done
    .epc_raw:
        mov rax, r12
    .epc_done:
        add rsp, 16
        pop r12
        pop rbx
        ret

    // rsp_adapter_set_nonstop(ad=rdi, enable=rsi) -> rax (TERR_*)
    rsp_adapter_set_nonstop:
        push rbx
        mov rbx, rdi
        cmp dword [rbx + RspAdapter.connected], 0
        je .ns_notgt
        lea rdi, [rbx + RspAdapter.ctx]
        call rcli.rsp_set_nonstop
        cmp rax, rt.RSP_ERR_UNSUPPORTED
        je .ns_unsup
        test rax, rax
        js .ns_io
        xor eax, eax
        pop rbx
        ret
    .ns_notgt:
        mov rax, t.TERR_NO_TARGET
        pop rbx
        ret
    .ns_unsup:
        mov rax, t.TERR_UNSUPPORTED
        pop rbx
        ret
    .ns_io:
        mov rax, t.TERR_IO
        pop rbx
        ret

    // rsp_adapter_reverse_step(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    rsp_adapter_reverse_step:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.connected], 0
        je .rs_notgt
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.stop_reply]
        call rcli.rsp_reverse_step
        cmp rax, rt.RSP_ERR_UNSUPPORTED
        je .rs_unsup
        test rax, rax
        js .rs_io
        mov rdi, rbx
        call rsp_refresh_x86_mode
        mov rdi, rbx
        mov rsi, r12
        call _rsp_fill_stop_info
        xor eax, eax
        pop r12
        pop rbx
        ret
    .rs_notgt:
        mov rax, t.TERR_NO_TARGET
        pop r12
        pop rbx
        ret
    .rs_unsup:
        mov rax, t.TERR_UNSUPPORTED
        pop r12
        pop rbx
        ret
    .rs_io:
        mov rax, t.TERR_IO
        pop r12
        pop rbx
        ret

    // rsp_adapter_reverse_continue(ad=rdi, out_stop=rsi) -> rax (TERR_*)
    rsp_adapter_reverse_continue:
        push rbx
        push r12
        mov rbx, rdi
        mov r12, rsi
        cmp dword [rbx + RspAdapter.connected], 0
        je .rc_notgt
        mov dword [rbx + RspAdapter.regs_cache_valid], 0
        lea rdi, [rbx + RspAdapter.ctx]
        lea rsi, [rbx + RspAdapter.stop_reply]
        call rcli.rsp_reverse_continue
        cmp rax, rt.RSP_ERR_UNSUPPORTED
        je .rc_unsup
        test rax, rax
        js .rc_io
        mov rdi, rbx
        call rsp_refresh_x86_mode
        mov rdi, rbx
        mov rsi, r12
        call _rsp_fill_stop_info
        xor eax, eax
        pop r12
        pop rbx
        ret
    .rc_notgt:
        mov rax, t.TERR_NO_TARGET
        pop r12
        pop rbx
        ret
    .rc_unsup:
        mov rax, t.TERR_UNSUPPORTED
        pop r12
        pop rbx
        ret
    .rc_io:
        mov rax, t.TERR_IO
        pop r12
        pop rbx
        ret
end
end
