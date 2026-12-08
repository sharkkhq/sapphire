// tools/defogger/core/effects.asm — Pure target-mutation effect ledger (no OS calls)
// Dependencies: tools/defogger/api/types.asm
// Regions: text

import "defogger/api/types.asm" as kapi

if_arch x86
    bits 64
end

if_arch x86_64
    contract init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract record
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract get
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // init(ledger=rdi, entries_buf=rsi, cap=rdx)
    init:
        mov qword [rdi + kapi.EffectLedger.entries], rsi
        mov dword [rdi + kapi.EffectLedger.cap], edx
        xor eax, eax
        mov dword [rdi + kapi.EffectLedger.count], eax
        mov dword [rdi + kapi.EffectLedger.total], eax
        ret

    // record(ledger=rdi, kind=rsi, addr=rdx, old_val=rcx, new_val=r8) -> rax=seq
    record:
        mov eax, dword [rdi + kapi.EffectLedger.total]
        inc eax
        mov dword [rdi + kapi.EffectLedger.total], eax
        mov r9d, dword [rdi + kapi.EffectLedger.count]
        cmp r9d, dword [rdi + kapi.EffectLedger.cap]
        jae .full
        // slot = entries + count * 32
        mov r10, qword [rdi + kapi.EffectLedger.entries]
        shl r9, 5
        add r10, r9
        mov dword [r10 + kapi.EffectEntry.seq], eax
        mov dword [r10 + kapi.EffectEntry.kind], esi
        mov qword [r10 + kapi.EffectEntry.addr], rdx
        mov qword [r10 + kapi.EffectEntry.old_val], rcx
        mov qword [r10 + kapi.EffectEntry.new_val], r8
        inc dword [rdi + kapi.EffectLedger.count]
    .full:
        ret

    // get(ledger=rdi, idx=rsi) -> (rax=entry_ptr, rdx=ok)
    get:
        mov ecx, dword [rdi + kapi.EffectLedger.count]
        cmp rsi, rcx
        jae .none
        mov rax, qword [rdi + kapi.EffectLedger.entries]
        mov rcx, rsi
        shl rcx, 5
        add rax, rcx
        mov edx, 1
        ret
    .none:
        xor eax, eax
        xor edx, edx
        ret
end
end
