// tools/defogger/replay/qemu.asm — QEMU icount record/replay RSP reverse-debugging helpers
// Pure Kyogre x86-64 assembly. Consumes tools/defogger/target/rsp/{types,proto,client}.asm.
// Adds reverse-step (`bs`) and reverse-continue (`bc`) over QEMU's gdbstub in rr=replay mode.
// Regions: rodata, text

import "tools/defogger/target/rsp/types.asm" as t
import "tools/defogger/target/rsp/proto.asm" as proto
import "tools/defogger/target/rsp/client.asm" as rspc

if_arch x86
    bits 64
end

if_arch x86_64
    contract qemu_rsp_reverse_step
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1360
        stack_net 0
    end
    contract qemu_rsp_reverse_continue
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1360
        stack_net 0
    end
end

region rodata, align=4
s_bs: byte "bs"
s_bc: byte "bc"
end

region text, align=16
if_arch x86_64
    // qemu_rsp_reverse_step(rdi=RspCtx*, rsi=RspStopInfo*) -> rax=0 or <0
    // Sends GDB RSP 'bs' packet to QEMU gdbstub in -icount rr=replay mode.
    qemu_rsp_reverse_step:
        push rbx
        push r12
        mov r12, rdi
        mov rbx, rsi
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        mov rdi, r12
        lea rsi, [rel s_bs]
        mov edx, 2
        xor ecx, ecx
        call proto.send_packet
        cmp rax, 0
        jl .qrs_done
        mov rdi, r12
        mov rsi, rbx
        call rspc.rsp_recv_stop
    .qrs_done:
        pop r12
        pop rbx
        ret

    // qemu_rsp_reverse_continue(rdi=RspCtx*, rsi=RspStopInfo*) -> rax=0 or <0
    // Sends GDB RSP 'bc' packet to QEMU gdbstub in -icount rr=replay mode.
    qemu_rsp_reverse_continue:
        push rbx
        push r12
        mov r12, rdi
        mov rbx, rsi
        mov dword [r12 + t.RspCtx.state], t.RSP_STATE_RUNNING
        mov rdi, r12
        lea rsi, [rel s_bc]
        mov edx, 2
        xor ecx, ecx
        call proto.send_packet
        cmp rax, 0
        jl .qrc_done
        mov rdi, r12
        mov rsi, rbx
        call rspc.rsp_recv_stop
    .qrc_done:
        pop r12
        pop rbx
        ret
end
end
