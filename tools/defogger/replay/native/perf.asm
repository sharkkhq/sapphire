// tools/defogger/replay/native/perf.asm — Zen 4 Retired Conditional Branch PMU counter helpers
// Dependencies: tools/defogger/platform/linux/sys.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               abi.asm, sys.asm
// Regions: text

import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/sys.asm" as rsys

if_arch x86
    bits 64
end

if_arch x86_64
    contract perf_open_rcb
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 168
        stack_net 0
    end
    contract perf_read_rcb
        inputs    rdi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r11, flags
        stack_max 48
        stack_net 0
    end
    contract perf_enable
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, r11, flags
        stack_max 8
        stack_net 0
    end
    contract perf_disable
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, r11, flags
        stack_max 8
        stack_net 0
    end
    contract perf_reset
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, r11, flags
        stack_max 8
        stack_net 0
    end
    contract perf_set_period
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, r11, flags
        stack_max 24
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // perf_open_rcb(tid=rdi, sample_period=rsi, use_sigtrap=rdx) -> rax=fd or -errno
    // Opens pinned user-only Zen 4 RCB counter (config=0x5100D1) on tracee TID.
    // If use_sigtrap != 0, sets remove_on_exec=1 and sigtrap=1 for synchronous TRAP_PERF stops.
    perf_open_rcb:
        push rbx
        push r12
        push r13
        sub rsp, 136                    // 128B perf_event_attr + 8B align
        mov rbx, rdi                    // tid
        mov r12, rsi                    // sample_period
        mov r13, rdx                    // use_sigtrap

        // Zero 128-byte perf_event_attr (16 qwords)
        xor eax, eax
        mov ecx, 16
        mov rdi, rsp
    .po_zero:
        mov qword [rdi], rax
        add rdi, 8
        dec ecx
        jnz .po_zero

        mov dword [rsp + 0], abi.PERF_TYPE_RAW
        mov dword [rsp + 4], abi.PERF_ATTR_SIZE
        mov qword [rsp + 8], abi.PERF_RCB_CONFIG
        mov qword [rsp + 16], r12       // sample_period (0 = counting only)
        mov qword [rsp + 24], 0         // sample_type
        mov qword [rsp + 32], abi.PERF_READ_FMT_TIME

        mov eax, abi.PERF_FLAG_BASE
        test r13, r13
        jz .po_no_sigtrap
        mov ecx, 1
        shl rcx, abi.PERF_BIT_REMOVE_EXEC
        or rax, rcx
        mov ecx, 1
        shl rcx, abi.PERF_BIT_SIGTRAP
        or rax, rcx
        mov dword [rsp + 48], 1         // wakeup_events = 1
    .po_no_sigtrap:
        mov qword [rsp + 40], rax

        // perf_event_open(attr=rsp, pid=tid, cpu=-1, group_fd=-1, flags=PERF_FLAG_FD_CLOEXEC)
        mov rdi, rsp
        mov rsi, rbx
        mov rdx, -1
        mov rcx, -1
        mov r8d, pt.PERF_FLAG_FD_CLOEXEC
        call psys.perf_event_open

        add rsp, 136
        pop r13
        pop r12
        pop rbx
        ret

    // perf_read_rcb(fd=rdi) -> (rax=rcb_count, rdx=0 if exact else -1 if multiplexed/error)
    perf_read_rcb:
        sub rsp, 40                     // 24B PerfReadVal + 16B align
        mov rsi, rsp
        mov edx, abi.PerfReadVal.SIZE
        call rsys.sys_read
        cmp rax, abi.PerfReadVal.SIZE
        jne .pr_err
        mov rax, qword [rsp + abi.PerfReadVal.value]
        mov rcx, qword [rsp + abi.PerfReadVal.time_enabled]
        cmp rcx, qword [rsp + abi.PerfReadVal.time_running]
        jne .pr_mux
        xor edx, edx
        add rsp, 40
        ret
    .pr_mux:
        // Never silently scale multiplexed counts for deterministic replay!
        mov rdx, -2
        add rsp, 40
        ret
    .pr_err:
        xor eax, eax
        mov rdx, -1
        add rsp, 40
        ret

    // perf_enable(fd=rdi) -> rax=0 or -errno
    perf_enable:
        mov esi, abi.PERF_IOC_ENABLE
        xor edx, edx
        call rsys.ioctl
        ret

    // perf_disable(fd=rdi) -> rax=0 or -errno
    perf_disable:
        mov esi, abi.PERF_IOC_DISABLE
        xor edx, edx
        call rsys.ioctl
        ret

    // perf_reset(fd=rdi) -> rax=0 or -errno
    perf_reset:
        mov esi, abi.PERF_IOC_RESET
        xor edx, edx
        call rsys.ioctl
        ret

    // perf_set_period(fd=rdi, period=rsi) -> rax=0 or -errno
    perf_set_period:
        push rsi
        mov esi, abi.PERF_IOC_PERIOD
        mov rdx, rsp
        call rsys.ioctl
        add rsp, 8
        ret
end
end
