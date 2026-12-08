// tools/defogger/capture/perf/ring.asm — Layer 1: perf_event_open counting groups & mmap ring reader
// Dependencies: abi.asm, sys.asm
// Regions: rodata, text

import "defogger/capture/perf/abi.asm" as pabi
import "defogger/capture/perf/sys.asm" as psys

if_arch x86
    bits 64
end

if_arch x86_64
    // Callback signature for perf_ring_drain:
    // cb_fn(rdi=cb_ctx, rsi=PerfRing*, rdx=rec_buf*, rcx=rec_size) -> rax (0=continue, nonzero=stop)
    contract perf_ring_cb
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5120
        stack_net 0
    end

    contract perf_attr_zero
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract perf_stat_open_group
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 208
        stack_net 0
    end
    contract perf_stat_enable
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract perf_stat_disable
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract perf_stat_read_group
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract perf_stat_close_group
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract perf_ring_open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract perf_ring_enable
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract perf_ring_disable
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 16
        stack_net 0
    end
    contract perf_ring_close
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract perf_ring_drain
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5248
        stack_net 0
    end
    contract perf_build_lbr_attr
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 16
        stack_net 0
    end
    contract perf_build_ibs_op_attr
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rdi, flags
        stack_max 16
        stack_net 0
    end
    contract perf_build_ibs_fetch_attr
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rdi, flags
        stack_max 16
        stack_net 0
    end
    contract perf_probe_uncore
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
    contract perf_uncore_close
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
end

region rodata, align=8
// Table of 9 AMD Zen 4 (Family 19h) raw PMC event configs for counting mode
// Index matches PERF_CNT_* (0..8). Indices 0..5 = Group 0, Indices 6..8 = Group 1.
perf_stat_configs:
    qword pabi.AMD_EVT_CYCLES           // 0: cycles
    qword pabi.AMD_EVT_INSTRUCTIONS     // 1: instructions
    qword pabi.AMD_EVT_BRANCHES         // 2: branches
    qword pabi.AMD_EVT_BRANCH_MISSES    // 3: branch-misses
    qword pabi.AMD_EVT_L1D_MISS         // 4: L1D-miss (L2 reqs from L1)
    qword pabi.AMD_EVT_L2_MISS          // 5: L2-miss
    qword pabi.AMD_EVT_L3_MISS_DRAM     // 6: L3-miss (DRAM/IO fills)
    qword pabi.AMD_EVT_STALL_FE         // 7: stalled-cycles-frontend
    qword pabi.AMD_EVT_STALL_BE         // 8: stalled-cycles-backend (dispatch stall)

perf_sysfs_ibs_op:     byte "/sys/bus/event_source/devices/ibs_op/type", 0
perf_sysfs_ibs_fetch:  byte "/sys/bus/event_source/devices/ibs_fetch/type", 0
perf_sysfs_amd_l3:     byte "/sys/bus/event_source/devices/amd_l3/type", 0
perf_sysfs_amd_df:     byte "/sys/bus/event_source/devices/amd_df/type", 0
perf_sysfs_amd_uncore: byte "/sys/bus/event_source/devices/amd_uncore/type", 0
end

region text, align=16
if_arch x86_64
    // perf_attr_zero(rdi=PerfEventAttr*)
    perf_attr_zero:
        xor eax, eax
        mov ecx, 16                     // 128 bytes = 16 qwords
    .az_lp:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .az_lp
        ret

    // perf_stat_open_group(rdi=PerfStatGroup*, rsi=pid, rdx=core_only_6) -> rax=num_opened
    // Opens AMD Zen 4 PMC counting groups for child pid (disabled=1, exclude_kernel=1, exclude_hv=1).
    // Uses PERF_FORMAT_TOTAL_TIME_ENABLED|RUNNING|ID|GROUP so group reads report exact enabled/running.
    perf_stat_open_group:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 160                    // [rsp..rsp+128): PerfEventAttr, [rsp+128]: num_opened, [rsp+136]: target_cnt

        mov r12, rdi                    // PerfStatGroup*
        mov r13, rsi                    // pid

        // Zero PerfStatGroup (600 bytes = 75 qwords)
        xor eax, eax
        mov ecx, 75
        mov rdi, r12
    .so_zero:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .so_zero

        mov qword [r12 + pabi.PerfStatGroup.leader0_fd], -1
        mov qword [r12 + pabi.PerfStatGroup.leader1_fd], -1

        mov eax, pabi.PERF_CNT_MAX
        test rdx, rdx
        jz .so_cnt_ok
        mov eax, 4                      // core_only mode: 4 core counters fit Zen 4 PMCs even with NMI watchdog + sampler
    .so_cnt_ok:
        mov dword [r12 + pabi.PerfStatGroup.count], eax
        mov qword [rsp + 136], rax
        mov qword [rsp + 128], 0        // num_opened = 0

        xor r14d, r14d                  // i = 0
    .so_loop:
        cmp r14, qword [rsp + 136]
        jae .so_done

        // Compute slot pointer r15 = &group->slots[i * 64]
        mov rax, r14
        shl rax, 6
        lea r15, [r12 + pabi.PerfStatGroup.slots + rax]
        mov qword [r15 + pabi.PerfCounterSlot.fd], -1
        mov dword [r15 + pabi.PerfCounterSlot.counter_id], r14d

        // Determine group index (0 for i<4, 1 for i>=4)
        xor ebx, ebx                    // group_idx = 0
        cmp r14, 4
        jb .so_g0
        mov ebx, 1
    .so_g0:
        mov dword [r15 + pabi.PerfCounterSlot.group_idx], ebx

        // Build PerfEventAttr at [rsp]
        mov rdi, rsp
        call perf_attr_zero

        mov dword [rsp + pabi.PerfEventAttr.type], pabi.PERF_TYPE_RAW
        mov dword [rsp + pabi.PerfEventAttr.size], pabi.PerfEventAttr.SIZE
        lea rax, [perf_stat_configs]
        mov rax, qword [rax + r14 * 8]
        mov qword [rsp + pabi.PerfEventAttr.config], rax
        mov qword [rsp + pabi.PerfEventAttr.read_format], pabi.PERF_FORMAT_TOTAL_TIME_ENABLED | pabi.PERF_FORMAT_TOTAL_TIME_RUNNING | pabi.PERF_FORMAT_ID | pabi.PERF_FORMAT_GROUP

        // Load group_fd after perf_attr_zero (which clobbers rcx)
        mov rcx, qword [r12 + pabi.PerfStatGroup.leader0_fd]
        test ebx, ebx
        jz .so_gfd_ok
        mov rcx, qword [r12 + pabi.PerfStatGroup.leader1_fd]
    .so_gfd_ok:

        // Leader gets disabled=1; inherit=1 aggregates across child threads
        mov eax, pabi.PERF_ATTR_INHERIT | pabi.PERF_ATTR_EXCLUDE_KERNEL | pabi.PERF_ATTR_EXCLUDE_HV
        cmp rcx, -1
        jne .so_not_leader
        or eax, pabi.PERF_ATTR_DISABLED
    .so_not_leader:
        mov qword [rsp + pabi.PerfEventAttr.flags], rax

        // perf_event_open(attr=rsp, pid=r13, cpu=-1, group_fd=rcx, flags=PERF_FLAG_FD_CLOEXEC)
        mov rdi, rsp
        mov rsi, r13
        mov rdx, -1
        // rcx already holds group_fd
        mov r8d, pabi.PERF_FLAG_FD_CLOEXEC
        call psys.sys_perf_event_open
        test rax, rax
        js .so_open_fail

        // Success: record fd and leader if needed
        mov qword [r15 + pabi.PerfCounterSlot.fd], rax
        mov dword [r15 + pabi.PerfCounterSlot.available], 1
        inc qword [rsp + 128]

        test ebx, ebx
        jnz .so_chk_l1
        cmp qword [r12 + pabi.PerfStatGroup.leader0_fd], -1
        jne .so_next
        mov qword [r12 + pabi.PerfStatGroup.leader0_fd], rax
        jmp .so_next
    .so_chk_l1:
        cmp qword [r12 + pabi.PerfStatGroup.leader1_fd], -1
        jne .so_next
        mov qword [r12 + pabi.PerfStatGroup.leader1_fd], rax
        jmp .so_next

    .so_open_fail:
        mov qword [r15 + pabi.PerfCounterSlot.raw_value], rax
        mov dword [r15 + pabi.PerfCounterSlot.available], 0

    .so_next:
        inc r14
        jmp .so_loop

    .so_done:
        mov rax, qword [rsp + 128]
        add rsp, 160
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_stat_enable(rdi=PerfStatGroup*)
    perf_stat_enable:
        push rbx
        sub rsp, 16
        mov rbx, rdi

        mov rdi, qword [rbx + pabi.PerfStatGroup.leader0_fd]
        cmp rdi, 0
        jl .se_g1
        mov esi, pabi.PERF_EVENT_IOC_RESET
        mov edx, pabi.PERF_IOC_FLAG_GROUP
        call psys.sys_ioctl
        mov rdi, qword [rbx + pabi.PerfStatGroup.leader0_fd]
        mov esi, pabi.PERF_EVENT_IOC_ENABLE
        mov edx, pabi.PERF_IOC_FLAG_GROUP
        call psys.sys_ioctl
    .se_g1:
        mov rdi, qword [rbx + pabi.PerfStatGroup.leader1_fd]
        cmp rdi, 0
        jl .se_done
        mov esi, pabi.PERF_EVENT_IOC_RESET
        mov edx, pabi.PERF_IOC_FLAG_GROUP
        call psys.sys_ioctl
        mov rdi, qword [rbx + pabi.PerfStatGroup.leader1_fd]
        mov esi, pabi.PERF_EVENT_IOC_ENABLE
        mov edx, pabi.PERF_IOC_FLAG_GROUP
        call psys.sys_ioctl
    .se_done:
        add rsp, 16
        pop rbx
        ret

    // perf_stat_disable(rdi=PerfStatGroup*)
    perf_stat_disable:
        push rbx
        sub rsp, 16
        mov rbx, rdi

        mov rdi, qword [rbx + pabi.PerfStatGroup.leader0_fd]
        cmp rdi, 0
        jl .sd_g1
        mov esi, pabi.PERF_EVENT_IOC_DISABLE
        mov edx, pabi.PERF_IOC_FLAG_GROUP
        call psys.sys_ioctl
    .sd_g1:
        mov rdi, qword [rbx + pabi.PerfStatGroup.leader1_fd]
        cmp rdi, 0
        jl .sd_done
        mov esi, pabi.PERF_EVENT_IOC_DISABLE
        mov edx, pabi.PERF_IOC_FLAG_GROUP
        call psys.sys_ioctl
    .sd_done:
        add rsp, 16
        pop rbx
        ret

    // perf_stat_read_group(rdi=PerfStatGroup*) -> rax=0 on success
    // Reads group format {nr, time_enabled, time_running, (val, id)[nr]} for leader0 and leader1.
    // Records exact raw_value, time_enabled, time_running, multiplexed flag, and integer scaled_value.
    perf_stat_read_group:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 264                    // [rsp..rsp+256): read buffer (up to 14 entries)

        mov r12, rdi
        xor r13d, r13d                  // grp = 0..1

    .sr_grp_loop:
        cmp r13d, 2
        jae .sr_done

        // Pick leader fd and slot range [start, end)
        test r13d, r13d
        jnz .sr_pick_g1
        mov rdi, qword [r12 + pabi.PerfStatGroup.leader0_fd]
        xor r14d, r14d                  // start = 0
        mov r15d, 4                     // end = 4
        jmp .sr_do_read
    .sr_pick_g1:
        mov rdi, qword [r12 + pabi.PerfStatGroup.leader1_fd]
        mov r14d, 4                     // start = 4
        mov r15d, dword [r12 + pabi.PerfStatGroup.count]

    .sr_do_read:
        cmp rdi, 0
        jl .sr_next_grp

        mov rsi, rsp
        mov edx, 256
        call psys.sys_read
        cmp rax, 24
        jl .sr_next_grp

        // Header: [rsp+0]=nr, [rsp+8]=time_enabled, [rsp+16]=time_running
        mov rbx, qword [rsp]            // nr
        mov r8, qword [rsp + 8]         // time_enabled
        mov r9, qword [rsp + 16]        // time_running

        // Walk slots in [r14, r15) and assign values in order of available slots
        xor ecx, ecx                    // entry index k = 0
    .sr_slot_loop:
        cmp r14d, r15d
        jae .sr_next_grp
        cmp rcx, rbx
        jae .sr_next_grp

        mov eax, r14d
        shl rax, 6
        lea r10, [r12 + pabi.PerfStatGroup.slots + rax]
        cmp dword [r10 + pabi.PerfCounterSlot.available], 0
        je .sr_slot_skip

        // Entry k is at [rsp + 24 + k*16]: qword val, qword id
        mov rax, rcx
        shl rax, 4
        mov r11, qword [rsp + 24 + rax]         // raw_value
        mov rdx, qword [rsp + 32 + rax]         // perf_id
        mov qword [r10 + pabi.PerfCounterSlot.raw_value], r11
        mov qword [r10 + pabi.PerfCounterSlot.perf_id], rdx
        mov qword [r10 + pabi.PerfCounterSlot.time_enabled], r8
        mov qword [r10 + pabi.PerfCounterSlot.time_running], r9

        // Check multiplexing: time_running < time_enabled
        cmp r9, r8
        jb .sr_is_mux
        mov dword [r10 + pabi.PerfCounterSlot.multiplexed], 0
        mov qword [r10 + pabi.PerfCounterSlot.scaled_value], r11
        jmp .sr_slot_next

    .sr_is_mux:
        mov dword [r10 + pabi.PerfCounterSlot.multiplexed], 1
        test r9, r9
        jz .sr_mux_zero
        // scaled_value = (raw_value * time_enabled) / time_running (128-bit mul/div)
        mov rax, r11
        mul r8                          // rdx:rax = raw_value * time_enabled
        div r9                          // rax = scaled_value
        mov qword [r10 + pabi.PerfCounterSlot.scaled_value], rax
        jmp .sr_slot_next
    .sr_mux_zero:
        mov qword [r10 + pabi.PerfCounterSlot.scaled_value], 0

    .sr_slot_next:
        inc rcx
    .sr_slot_skip:
        inc r14d
        jmp .sr_slot_loop

    .sr_next_grp:
        inc r13d
        jmp .sr_grp_loop

    .sr_done:
        xor eax, eax
        add rsp, 264
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_stat_close_group(rdi=PerfStatGroup*)
    perf_stat_close_group:
        push rbx
        push r12
        sub rsp, 8
        mov r12, rdi
        xor ebx, ebx
    .sc_loop:
        cmp ebx, dword [r12 + pabi.PerfStatGroup.count]
        jae .sc_done
        mov eax, ebx
        shl rax, 6
        mov rdi, qword [r12 + pabi.PerfStatGroup.slots + rax + pabi.PerfCounterSlot.fd]
        cmp rdi, 0
        jl .sc_next
        call psys.sys_close
        mov eax, ebx
        shl rax, 6
        mov qword [r12 + pabi.PerfStatGroup.slots + rax + pabi.PerfCounterSlot.fd], -1
    .sc_next:
        inc ebx
        jmp .sc_loop
    .sc_done:
        mov qword [r12 + pabi.PerfStatGroup.leader0_fd], -1
        mov qword [r12 + pabi.PerfStatGroup.leader1_fd], -1
        add rsp, 8
        pop r12
        pop rbx
        ret

    // perf_ring_open(rdi=PerfRing*, rsi=PerfEventAttr*, rdx=pid, rcx=data_pages (power of 2), r8=source_id) -> rax=0 or -errno
    perf_ring_open:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 16

        mov r12, rdi                    // PerfRing*
        mov r13, rsi                    // PerfEventAttr*
        mov r14, rcx                    // data_pages
        mov r15, r8                     // source_id

        // Zero PerfRing (88 bytes = 11 qwords)
        xor eax, eax
        mov ecx, 11
        mov rdi, r12
    .ro_zero:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .ro_zero
        mov qword [r12 + pabi.PerfRing.fd], -1

        // perf_event_open(attr=r13, pid=rdx, cpu=-1, group_fd=-1, flags=PERF_FLAG_FD_CLOEXEC)
        mov rdi, r13
        mov rsi, rdx
        mov rdx, -1
        mov rcx, -1
        mov r8d, pabi.PERF_FLAG_FD_CLOEXEC
        call psys.sys_perf_event_open
        test rax, rax
        js .ro_ret

        mov rbx, rax                    // fd
        mov qword [r12 + pabi.PerfRing.fd], rbx

        // mmap_len = (1 + data_pages) * 4096
        lea rsi, [r14 + 1]
        shl rsi, 12
        mov qword [r12 + pabi.PerfRing.mmap_len], rsi

        // mmap(NULL, mmap_len, PROT_READ|PROT_WRITE, MAP_SHARED, fd, 0)
        xor edi, edi
        // rsi = mmap_len
        mov edx, pabi.PROT_READ | pabi.PROT_WRITE
        mov ecx, pabi.MAP_SHARED
        mov r8, rbx
        xor r9d, r9d
        call psys.sys_mmap
        cmp rax, -4096
        jae .ro_mmap_err

        mov qword [r12 + pabi.PerfRing.mmap_base], rax
        mov qword [r12 + pabi.PerfRing.data_off], 4096
        mov rcx, r14
        shl rcx, 12
        mov qword [r12 + pabi.PerfRing.data_size], rcx
        dec rcx
        mov qword [r12 + pabi.PerfRing.data_mask], rcx
        mov rcx, qword [r13 + pabi.PerfEventAttr.sample_type]
        mov qword [r12 + pabi.PerfRing.sample_type], rcx
        mov dword [r12 + pabi.PerfRing.source_id], r15d
        mov dword [r12 + pabi.PerfRing.active], 1

        xor eax, eax
        jmp .ro_ret

    .ro_mmap_err:
        mov r15, rax                    // save -errno
        mov rdi, rbx
        call psys.sys_close
        mov qword [r12 + pabi.PerfRing.fd], -1
        mov rax, r15

    .ro_ret:
        add rsp, 16
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_ring_enable(rdi=PerfRing*) -> rax
    perf_ring_enable:
        cmp dword [rdi + pabi.PerfRing.active], 0
        je .re_nop
        mov rdi, qword [rdi + pabi.PerfRing.fd]
        mov esi, pabi.PERF_EVENT_IOC_ENABLE
        xor edx, edx
        call psys.sys_ioctl
        ret
    .re_nop:
        xor eax, eax
        ret

    // perf_ring_disable(rdi=PerfRing*) -> rax
    perf_ring_disable:
        cmp dword [rdi + pabi.PerfRing.active], 0
        je .rd_nop
        mov rdi, qword [rdi + pabi.PerfRing.fd]
        mov esi, pabi.PERF_EVENT_IOC_DISABLE
        xor edx, edx
        call psys.sys_ioctl
        ret
    .rd_nop:
        xor eax, eax
        ret

    // perf_ring_close(rdi=PerfRing*)
    perf_ring_close:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        cmp dword [rbx + pabi.PerfRing.active], 0
        je .rc_chk_fd
        mov rdi, qword [rbx + pabi.PerfRing.mmap_base]
        mov rsi, qword [rbx + pabi.PerfRing.mmap_len]
        call psys.sys_munmap
        mov dword [rbx + pabi.PerfRing.active], 0
    .rc_chk_fd:
        mov rdi, qword [rbx + pabi.PerfRing.fd]
        cmp rdi, 0
        jl .rc_done
        call psys.sys_close
        mov qword [rbx + pabi.PerfRing.fd], -1
    .rc_done:
        add rsp, 16
        pop rbx
        ret

    // perf_ring_drain(rdi=PerfRing*, rsi=cb_fn, rdx=cb_ctx, rcx=scratch_buf, r8=scratch_cap) -> rax=records_drained
    // Implements strict perf mmap ring memory ordering:
    //   1. Load data_head, execute LFENCE (acquire barrier before reading ring payload).
    //   2. Copy each record (handling wraparound) into scratch_buf and invoke cb_fn.
    //   3. Execute MFENCE (release barrier before updating data_tail), then store data_tail.
    perf_ring_drain:
        push rbx
        push r12
        push r13
        push r14
        push r15
        push rbp
        sub rsp, 40                     // [rsp+0]=cb_fn, [rsp+8]=cb_ctx, [rsp+16]=scratch_buf, [rsp+24]=scratch_cap, [rsp+32]=drained

        mov r12, rdi                    // PerfRing*
        mov qword [rsp + 0], rsi        // cb_fn
        mov qword [rsp + 8], rdx        // cb_ctx
        mov qword [rsp + 16], rcx       // scratch_buf
        mov qword [rsp + 24], r8        // scratch_cap
        mov qword [rsp + 32], 0         // drained = 0

        cmp dword [r12 + pabi.PerfRing.active], 0
        je .dr_done

        mov r13, qword [r12 + pabi.PerfRing.mmap_base]
        mov r14, qword [r13 + pabi.MMAP_DATA_HEAD]  // head
        lfence                                      // acquire fence after reading data_head
        mov r15, qword [r13 + pabi.MMAP_DATA_TAIL]  // tail

        mov rbp, qword [r12 + pabi.PerfRing.data_off]
        add rbp, r13                                // rbp = data_base

    .dr_loop:
        cmp r15, r14
        jae .dr_publish

        // Read 8-byte PerfEventHeader (handling possible wrap at ring end)
        mov rbx, qword [r12 + pabi.PerfRing.data_mask]
        mov rdi, qword [rsp + 16]                   // scratch_buf
        xor ecx, ecx
    .dr_hdr_cp:
        cmp ecx, 8
        jae .dr_hdr_ok
        lea rax, [r15 + rcx]
        and rax, rbx
        mov al, byte [rbp + rax]
        mov byte [rdi + rcx], al
        inc ecx
        jmp .dr_hdr_cp

    .dr_hdr_ok:
        movzx eax, word [rdi + pabi.PerfEventHeader.size]
        cmp eax, 8
        jb .dr_publish                              // corrupted/zero size: stop safely
        mov r8, rax                                 // rec_size

        // Ensure remaining head - tail >= rec_size
        mov rax, r14
        sub rax, r15
        cmp rax, r8
        jb .dr_publish

        // Copy full record if it fits scratch_cap
        cmp r8, qword [rsp + 24]
        ja .dr_skip_rec

        // Fast path if contiguous (no wraparound)
        mov rax, r15
        and rax, rbx                                // start_off
        lea rcx, [rax + r8]
        cmp rcx, qword [r12 + pabi.PerfRing.data_size]
        ja .dr_wrap_cp

        // Contiguous copy
        lea rsi, [rbp + rax]
        mov rdi, qword [rsp + 16]
        mov rcx, r8
        rep movsb
        jmp .dr_invoke

    .dr_wrap_cp:
        // Byte-by-byte wraparound copy
        mov rdi, qword [rsp + 16]
        xor ecx, ecx
    .dr_wlp:
        cmp rcx, r8
        jae .dr_invoke
        lea rax, [r15 + rcx]
        and rax, rbx
        mov al, byte [rbp + rax]
        mov byte [rdi + rcx], al
        inc rcx
        jmp .dr_wlp

    .dr_invoke:
        // Save r8 (rec_size) in rbx across callback
        mov rbx, r8
        mov rdi, qword [rsp + 8]                    // cb_ctx
        mov rsi, r12                                // PerfRing*
        mov rdx, qword [rsp + 16]                   // scratch_buf
        mov rcx, r8                                 // rec_size
        mov rax, qword [rsp + 0]                    // cb_fn
        call rax                                    // advise:contract perf_ring_cb

        inc qword [rsp + 32]
        inc qword [r12 + pabi.PerfRing.records_read]
        add r15, rbx
        jmp .dr_loop

    .dr_skip_rec:
        add r15, r8
        jmp .dr_loop

    .dr_publish:
        // Release barrier before publishing updated data_tail
        mfence
        mov qword [r13 + pabi.MMAP_DATA_TAIL], r15

    .dr_done:
        mov rax, qword [rsp + 32]
        add rsp, 40
        pop rbp
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // perf_build_lbr_attr(rdi=PerfEventAttr*, rsi=sample_period, rdx=enable_lbr)
    // Configures cycles sampling with IP|TID|TIME|ADDR (+ BRANCH_STACK if enable_lbr!=0)
    // and CLOCK_MONOTONIC via use_clockid=1.
    perf_build_lbr_attr:
        push rbx
        mov rbx, rdi
        call perf_attr_zero
        mov dword [rbx + pabi.PerfEventAttr.type], pabi.PERF_TYPE_RAW
        mov dword [rbx + pabi.PerfEventAttr.size], pabi.PerfEventAttr.SIZE
        mov qword [rbx + pabi.PerfEventAttr.config], pabi.AMD_EVT_CYCLES
        mov qword [rbx + pabi.PerfEventAttr.sample_period], rsi
        mov eax, pabi.PERF_SAMPLE_IP | pabi.PERF_SAMPLE_TID | pabi.PERF_SAMPLE_TIME | pabi.PERF_SAMPLE_ADDR
        test rdx, rdx
        jz .bla_no_lbr
        or eax, pabi.PERF_SAMPLE_BRANCH_STACK
        mov qword [rbx + pabi.PerfEventAttr.branch_sample_type], pabi.PERF_SAMPLE_BRANCH_USER | pabi.PERF_SAMPLE_BRANCH_ANY
    .bla_no_lbr:
        mov qword [rbx + pabi.PerfEventAttr.sample_type], rax
        mov qword [rbx + pabi.PerfEventAttr.flags], pabi.PERF_ATTR_DISABLED | pabi.PERF_ATTR_EXCLUDE_KERNEL | pabi.PERF_ATTR_EXCLUDE_HV | pabi.PERF_ATTR_USE_CLOCKID
        mov dword [rbx + pabi.PerfEventAttr.wakeup_events], 1
        mov dword [rbx + pabi.PerfEventAttr.clockid], pabi.LINUX_CLOCK_MONOTONIC
        pop rbx
        ret

    // perf_build_ibs_op_attr(rdi=PerfEventAttr*, rsi=ibs_op_pmu_type, rdx=sample_period)
    // Configures AMD IBS Op PMU with exclude_kernel=1, swfilt=1 (config2=1) for paranoid=2,
    // no exclude_hv (rejected by IBS driver), CLOCK_MONOTONIC via use_clockid=1.
    perf_build_ibs_op_attr:
        push rbx
        mov rbx, rdi
        call perf_attr_zero
        mov dword [rbx + pabi.PerfEventAttr.type], esi
        mov dword [rbx + pabi.PerfEventAttr.size], pabi.PerfEventAttr.SIZE
        mov qword [rbx + pabi.PerfEventAttr.config], 0              // cycle-based op sampling
        // IBS op period must be multiple of 16
        and rdx, -16
        cmp rdx, 16000
        jae .bio_per_ok
        mov edx, 16000
    .bio_per_ok:
        mov qword [rbx + pabi.PerfEventAttr.sample_period], rdx
        mov qword [rbx + pabi.PerfEventAttr.sample_type], pabi.PERF_SAMPLE_IP | pabi.PERF_SAMPLE_TID | pabi.PERF_SAMPLE_TIME | pabi.PERF_SAMPLE_RAW
        mov qword [rbx + pabi.PerfEventAttr.flags], pabi.PERF_ATTR_DISABLED | pabi.PERF_ATTR_EXCLUDE_KERNEL | pabi.PERF_ATTR_USE_CLOCKID
        mov dword [rbx + pabi.PerfEventAttr.wakeup_events], 1
        mov qword [rbx + pabi.PerfEventAttr.config2], 1             // swfilt=1 (config2:0)
        mov dword [rbx + pabi.PerfEventAttr.clockid], pabi.LINUX_CLOCK_MONOTONIC
        pop rbx
        ret

    // perf_build_ibs_fetch_attr(rdi=PerfEventAttr*, rsi=ibs_fetch_pmu_type, rdx=sample_period)
    // Configures AMD IBS Fetch PMU with exclude_kernel=1, swfilt=1 (config2=1), rand_en=1 (config:57).
    perf_build_ibs_fetch_attr:
        push rbx
        mov rbx, rdi
        call perf_attr_zero
        mov dword [rbx + pabi.PerfEventAttr.type], esi
        mov dword [rbx + pabi.PerfEventAttr.size], pabi.PerfEventAttr.SIZE
        mov eax, 1
        shl rax, 57                                                 // rand_en = config:57
        mov qword [rbx + pabi.PerfEventAttr.config], rax
        and rdx, -16
        cmp rdx, 16000
        jae .bif_per_ok
        mov edx, 16000
    .bif_per_ok:
        mov qword [rbx + pabi.PerfEventAttr.sample_period], rdx
        mov qword [rbx + pabi.PerfEventAttr.sample_type], pabi.PERF_SAMPLE_IP | pabi.PERF_SAMPLE_TID | pabi.PERF_SAMPLE_TIME | pabi.PERF_SAMPLE_RAW
        mov qword [rbx + pabi.PerfEventAttr.flags], pabi.PERF_ATTR_DISABLED | pabi.PERF_ATTR_EXCLUDE_KERNEL | pabi.PERF_ATTR_USE_CLOCKID
        mov dword [rbx + pabi.PerfEventAttr.wakeup_events], 1
        mov qword [rbx + pabi.PerfEventAttr.config2], 1             // swfilt=1 (config2:0)
        mov dword [rbx + pabi.PerfEventAttr.clockid], pabi.LINUX_CLOCK_MONOTONIC
        pop rbx
        ret

    // perf_probe_uncore(rdi=PerfUncoreInfo*) -> rax=present_count (0..3; never fails if absent)
    perf_probe_uncore:
        push rbx
        push r12
        sub rsp, 136                    // [rsp..rsp+128): PerfEventAttr

        mov rbx, rdi
        mov dword [rbx + pabi.PerfUncoreInfo.l3_type], -1
        mov dword [rbx + pabi.PerfUncoreInfo.df_type], -1
        mov dword [rbx + pabi.PerfUncoreInfo.uncore_type], -1
        mov dword [rbx + pabi.PerfUncoreInfo.present_count], 0
        mov qword [rbx + pabi.PerfUncoreInfo.l3_fd], -1
        mov qword [rbx + pabi.PerfUncoreInfo.df_fd], -1
        mov qword [rbx + pabi.PerfUncoreInfo.l3_val], 0
        mov qword [rbx + pabi.PerfUncoreInfo.df_val], 0
        xor r12d, r12d                  // present_count

        // Probe amd_l3
        lea rdi, [perf_sysfs_amd_l3]
        call psys.perf_discover_pmu_type
        test rax, rax
        jle .pu_df
        mov dword [rbx + pabi.PerfUncoreInfo.l3_type], eax
        inc r12d
        // Attempt uncore open on CPU 0 (may return -EACCES at paranoid=2; never fail)
        mov rdi, rsp
        call perf_attr_zero
        mov eax, dword [rbx + pabi.PerfUncoreInfo.l3_type]
        mov dword [rsp + pabi.PerfEventAttr.type], eax
        mov dword [rsp + pabi.PerfEventAttr.size], pabi.PerfEventAttr.SIZE
        mov qword [rsp + pabi.PerfEventAttr.config], 0xFF04         // L3 cache access
        mov qword [rsp + pabi.PerfEventAttr.flags], pabi.PERF_ATTR_DISABLED
        mov rdi, rsp
        mov rsi, -1                     // system-wide (uncore requirement)
        xor edx, edx                    // cpu 0
        mov rcx, -1
        mov r8d, pabi.PERF_FLAG_FD_CLOEXEC
        call psys.sys_perf_event_open
        mov qword [rbx + pabi.PerfUncoreInfo.l3_fd], rax

    .pu_df:
        lea rdi, [perf_sysfs_amd_df]
        call psys.perf_discover_pmu_type
        test rax, rax
        jle .pu_unc
        mov dword [rbx + pabi.PerfUncoreInfo.df_type], eax
        inc r12d
        mov rdi, rsp
        call perf_attr_zero
        mov eax, dword [rbx + pabi.PerfUncoreInfo.df_type]
        mov dword [rsp + pabi.PerfEventAttr.type], eax
        mov dword [rsp + pabi.PerfEventAttr.size], pabi.PerfEventAttr.SIZE
        mov qword [rsp + pabi.PerfEventAttr.config], 0x07
        mov qword [rsp + pabi.PerfEventAttr.flags], pabi.PERF_ATTR_DISABLED
        mov rdi, rsp
        mov rsi, -1
        xor edx, edx
        mov rcx, -1
        mov r8d, pabi.PERF_FLAG_FD_CLOEXEC
        call psys.sys_perf_event_open
        mov qword [rbx + pabi.PerfUncoreInfo.df_fd], rax

    .pu_unc:
        lea rdi, [perf_sysfs_amd_uncore]
        call psys.perf_discover_pmu_type
        test rax, rax
        jle .pu_done
        mov dword [rbx + pabi.PerfUncoreInfo.uncore_type], eax
        inc r12d

    .pu_done:
        mov dword [rbx + pabi.PerfUncoreInfo.present_count], r12d
        mov rax, r12
        add rsp, 136
        pop r12
        pop rbx
        ret

    // perf_uncore_close(rdi=PerfUncoreInfo*)
    perf_uncore_close:
        push rbx
        sub rsp, 16
        mov rbx, rdi
        mov rdi, qword [rbx + pabi.PerfUncoreInfo.l3_fd]
        cmp rdi, 0
        jl .uc_df
        call psys.sys_close
        mov qword [rbx + pabi.PerfUncoreInfo.l3_fd], -1
    .uc_df:
        mov rdi, qword [rbx + pabi.PerfUncoreInfo.df_fd]
        cmp rdi, 0
        jl .uc_done
        call psys.sys_close
        mov qword [rbx + pabi.PerfUncoreInfo.df_fd], -1
    .uc_done:
        add rsp, 16
        pop rbx
        ret
end
end
