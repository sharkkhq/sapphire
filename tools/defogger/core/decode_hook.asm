// tools/defogger/core/decode_hook.asm — Pure disassembly hook wired to native x86 decoder (no OS calls)
// Dependencies: tools/defogger/arch/x86/{types,tables,decode,format}.asm
// Regions: text

import "defogger/arch/x86/types.asm" as t
import "defogger/arch/x86/decode.asm" as x86d
import "defogger/arch/x86/format.asm" as x86f
import "defogger/arch/a64/types.asm" as a64t
import "defogger/arch/a64/decode.asm" as a64d
import "defogger/arch/a64/format.asm" as a64f
import "defogger/target/common/types.asm" as ct

if_arch x86
    bits 64
end

if_arch x86_64
    contract decode_structured
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract decode_structured_bits
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract format_insn
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract decode_insn
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 448
        stack_net 0
    end
    contract decode_insn_isa
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax, rdx, rcx
        clobbers  rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract format_raw_bytes
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract classify_rwatch_trap
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
end

region text
if_arch x86_64
    // decode_structured(bytes=rdi, len=rsi, pc=rdx, insn_out=rcx) -> rax=X86_OK or X86_ERR_*
    decode_structured:
        mov r8d, 64

    // decode_structured_bits(bytes=rdi, len=rsi, pc=rdx, insn_out=rcx, bits=r8) -> rax=status
    // bits selects x86 decode mode: 16, 32, or 64.
    decode_structured_bits:
        sub rsp, 40             // X86DecodeCtx (32B) + align
        mov qword [rsp + t.X86DecodeCtx.bytes], rdi
        mov qword [rsp + t.X86DecodeCtx.avail], rsi
        mov qword [rsp + t.X86DecodeCtx.address], rdx
        mov byte [rsp + t.X86DecodeCtx.mode], r8b
        mov byte [rsp + t.X86DecodeCtx.flags], 0
        mov word [rsp + 26], 0
        mov dword [rsp + 28], 0
        mov rdi, rsp
        mov rsi, rcx
        call x86d.x86_decode
        add rsp, 40
        ret

    // format_insn(insn=rdi, out_buf=rsi, out_cap=rdx) -> rax=formatted_len
    format_insn:
        mov rcx, rdx
        mov rdx, rsi
        mov esi, t.X86_SYNTAX_INTEL
        call x86f.x86_format
        ret

    // decode_insn(bytes=rdi, len=rsi, pc=rdx, out_buf=rcx, out_cap=r8)
    //   -> (rax=formatted_len, rdx=insn_len_or_0_if_unknown)
    decode_insn:
        push rbx
        push r12
        sub rsp, 208            // [rsp+0..191]=X86Insn(192B), [rsp+192..207]=scratch
        mov rbx, rcx            // out_buf
        mov r12, r8             // out_cap
        mov rcx, rsp
        call decode_structured
        mov rdi, rsp
        mov rsi, rbx
        mov rdx, r12
        call format_insn
        xor edx, edx
        cmp byte [rsp + t.X86Insn.status], t.X86_OK
        jne .done
        movzx edx, byte [rsp + t.X86Insn.length]
    .done:
        add rsp, 208
        pop r12
        pop rbx
        ret

    // decode_insn_isa(arch=rdi, bytes=rsi, len=rdx, pc=rcx, out_buf=r8, out_cap=r9)
    //   -> (rax=formatted_len, rdx=insn_len_or_0, rcx=branch_target_or_0)
    // Dispatches by target ISA: TARCH_X86_16/32/64 -> x86 decoder; TARCH_AARCH64 -> a64 decoder.
    decode_insn_isa:
        push rbx
        push r12
        push r13
        sub rsp, 320            // [rsp+0..255]=X86Insn(192B) or A64Insn(256B), [rsp+256..287]=Ctx(32B)
        mov rbx, r8             // out_buf
        mov r12, r9             // out_cap
        mov r13, rdi            // arch

        cmp r13d, ct.TARCH_AARCH64
        je .isa_a64

        // x86 16/32/64
        mov al, 64
        cmp r13d, ct.TARCH_X86_16
        jne .chk32
        mov al, 16
        jmp .x86_go
    .chk32:
        cmp r13d, ct.TARCH_X86_32
        jne .x86_go
        mov al, 32
    .x86_go:
        mov qword [rsp + 256 + t.X86DecodeCtx.bytes], rsi
        mov qword [rsp + 256 + t.X86DecodeCtx.avail], rdx
        mov qword [rsp + 256 + t.X86DecodeCtx.address], rcx
        mov byte  [rsp + 256 + t.X86DecodeCtx.mode], al
        mov byte  [rsp + 256 + t.X86DecodeCtx.flags], 0
        mov word  [rsp + 256 + 26], 0
        mov dword [rsp + 256 + 28], 0
        lea rdi, [rsp + 256]
        mov rsi, rsp
        call x86d.x86_decode
        mov rdi, rsp
        mov esi, t.X86_SYNTAX_INTEL
        mov rdx, rbx
        mov rcx, r12
        call x86f.x86_format
        xor edx, edx
        xor ecx, ecx
        cmp byte [rsp + t.X86Insn.status], t.X86_OK
        jne .isa_done
        movzx edx, byte [rsp + t.X86Insn.length]
        test dword [rsp + t.X86Insn.prefixes], t.PFX_HAS_TARGET
        jz .isa_done
        mov rcx, qword [rsp + t.X86Insn.branch_target]
        jmp .isa_done

    .isa_a64:
        mov qword [rsp + 256 + a64t.A64DecodeCtx.bytes], rsi
        mov qword [rsp + 256 + a64t.A64DecodeCtx.avail], rdx
        mov qword [rsp + 256 + a64t.A64DecodeCtx.address], rcx
        mov qword [rsp + 256 + a64t.A64DecodeCtx.features], 0
        lea rdi, [rsp + 256]
        mov rsi, rsp
        call a64d.a64_decode
        mov rdi, rsp
        mov esi, a64t.A64_SYNTAX_LLVM
        mov rdx, rbx
        mov rcx, r12
        call a64f.a64_format
        xor edx, edx
        xor ecx, ecx
        cmp byte [rsp + a64t.A64Insn.status], a64t.A64_OK
        jne .isa_done
        movzx edx, byte [rsp + a64t.A64Insn.length]
        test word [rsp + a64t.A64Insn.insn_flags], a64t.IF_HAS_TARGET
        jz .isa_done
        mov rcx, qword [rsp + a64t.A64Insn.branch_target]

    .isa_done:
        add rsp, 320
        pop r13
        pop r12
        pop rbx
        ret

    // format_raw_bytes(bytes=rdi, len=rsi, out_buf=rdx, out_cap=rcx) -> rax=formatted_len
    format_raw_bytes:
        cmp rsi, 16
        jbe .len_ok
        mov esi, 16
    .len_ok:
        xor eax, eax            // out_pos = 0
        xor r9d, r9d            // byte index = 0
    .lp:
        cmp r9, rsi
        jae .done
        lea r10, [rax + 3]
        cmp r10, rcx
        ja .done
        test r9, r9
        jz .no_sp
        mov byte [rdx + rax], ' '
        inc rax
    .no_sp:
        movzx r10d, byte [rdi + r9]
        mov r11d, r10d
        shr r11d, 4
        cmp r11d, 10
        jb .hi_d
        add r11d, 'a' - 10
        jmp .hi_st
    .hi_d:
        add r11d, '0'
    .hi_st:
        mov byte [rdx + rax], r11b
        inc rax
        and r10d, 0xf
        cmp r10d, 10
        jb .lo_d
        add r10d, 'a' - 10
        jmp .lo_st
    .lo_d:
        add r10d, '0'
    .lo_st:
        mov byte [rdx + rax], r10b
        inc rax
        inc r9
        jmp .lp
    .done:
        ret

    // classify_rwatch_trap(bytes=rdi, buf_len=rsi, trap_rip=rdx, gp16=rcx, watch_addr=r8, watch_len=r9) -> rax
    // Classifies whether the trapping instruction ending at trap_rip read [watch_addr, watch_addr+watch_len).
    // Returns 1 if read (or read-modify-write, or unknown), 0 if write-only.
    // gp16 is u64[16] in x86 encoding order: RAX,RCX,RDX,RBX,RSP,RBP,RSI,RDI,R8..R15.
    classify_rwatch_trap:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 256            // [rsp+0..191]=X86Insn, [rsp+192]=bytes, [rsp+200]=buf_len, [rsp+208]=trap_rip,
                                // [rsp+216]=gp16, [rsp+224]=watch_addr, [rsp+232]=watch_end, [rsp+240]=fallback_rw
        mov qword [rsp + 192], rdi
        cmp rsi, 15
        jbe .len_ok
        mov esi, 15
    .len_ok:
        mov qword [rsp + 200], rsi
        mov qword [rsp + 208], rdx
        mov qword [rsp + 216], rcx
        mov qword [rsp + 224], r8
        add r9, r8
        mov qword [rsp + 232], r9
        mov qword [rsp + 240], 0        // fallback_rw = 0

        mov rbx, rsi                    // cand_len = buf_len down to 1
    .cand_lp:
        test rbx, rbx
        jz .no_exact
        mov rax, qword [rsp + 200]
        sub rax, rbx                    // start_off = buf_len - cand_len
        mov rdi, qword [rsp + 192]
        add rdi, rax                    // bytes + start_off
        mov rsi, rbx                    // avail = cand_len
        mov rdx, qword [rsp + 208]
        sub rdx, rbx                    // insn_pc = trap_rip - cand_len
        mov rcx, rsp                    // &X86Insn
        call decode_structured
        test eax, eax
        jnz .cand_nx
        movzx eax, byte [rsp + t.X86Insn.length]
        cmp rax, rbx
        jne .cand_nx
        movzx r12d, byte [rsp + t.X86Insn.mem_rw]
        test r12d, r12d
        jz .cand_nx

        // Record longest valid memory-accessing instruction as fallback
        cmp qword [rsp + 240], 0
        jne .chk_ops
        mov qword [rsp + 240], r12

    .chk_ops:
        // Inspect operands for OP_MEM overlapping [watch_addr, watch_end)
        movzx r13d, byte [rsp + t.X86Insn.op_count]
        xor r14d, r14d                  // op index
        xor r15d, r15d                  // exact_write_seen = 0
    .op_lp:
        cmp r14d, r13d
        jae .ops_done
        imul rax, r14, t.X86Operand.SIZE
        lea r8, [rsp + t.X86Insn.operands + rax]
        cmp byte [r8 + t.X86Operand.kind], t.OP_MEM
        jne .op_nx

        // Compute effective address in r9
        movzx eax, byte [r8 + t.X86Operand.mem_flags]
        test eax, t.MEM_RIP_REL
        jz .ea_sib
        mov r9, qword [r8 + t.X86Operand.rip_target]
        jmp .ea_ready
    .ea_sib:
        xor r9d, r9d
        mov r10, qword [rsp + 216]      // gp16
        movzx ecx, byte [r8 + t.X86Operand.mem_base]
        cmp ecx, 16
        jae .ea_idx
        add r9, qword [r10 + rcx * 8]
    .ea_idx:
        test eax, t.MEM_VSIB_XMM | t.MEM_VSIB_YMM | t.MEM_VSIB_ZMM
        jnz .ea_disp
        movzx ecx, byte [r8 + t.X86Operand.mem_index]
        cmp ecx, 16
        jae .ea_disp
        mov r11, qword [r10 + rcx * 8]
        movzx edx, byte [r8 + t.X86Operand.mem_scale]
        cmp edx, 2
        je .sc2
        cmp edx, 4
        je .sc4
        cmp edx, 8
        je .sc8
        jmp .sc_add
    .sc2:
        shl r11, 1
        jmp .sc_add
    .sc4:
        shl r11, 2
        jmp .sc_add
    .sc8:
        shl r11, 3
    .sc_add:
        add r9, r11
    .ea_disp:
        test eax, t.MEM_HAS_DISP
        jz .ea_ready
        add r9, qword [r8 + t.X86Operand.imm_or_disp]

    .ea_ready:
        // op_sz = op.size ? op.size : (insn.mem_size ? insn.mem_size : 1)
        movzx ecx, byte [r8 + t.X86Operand.size]
        test ecx, ecx
        jnz .sz_ok
        movzx ecx, byte [rsp + t.X86Insn.mem_size]
        test ecx, ecx
        jnz .sz_ok
        mov ecx, 1
    .sz_ok:
        lea r10, [r9 + rcx]             // ea_end = ea + op_sz
        // Overlap check: ea < watch_end && watch_addr < ea_end
        cmp r9, qword [rsp + 232]
        jae .op_nx
        cmp qword [rsp + 224], r10
        jae .op_nx

        // Overlaps watched range! Check access direction.
        movzx eax, byte [r8 + t.X86Operand.access]
        test eax, eax
        jnz .acc_ok
        mov eax, r12d                   // fallback to insn.mem_rw
    .acc_ok:
        test eax, t.ACC_READ
        jnz .ret_read
        mov r15d, 1                     // exact EA write-only observed
    .op_nx:
        inc r14d
        jmp .op_lp

    .ops_done:
        test r15d, r15d
        jnz .ret_write_only

    .cand_nx:
        dec rbx
        jmp .cand_lp

    .no_exact:
        mov rax, qword [rsp + 240]
        test rax, rax
        jz .ret_read                    // unknown -> conservative read
        test eax, t.ACC_READ
        jnz .ret_read
    .ret_write_only:
        xor eax, eax
        jmp .out
    .ret_read:
        mov eax, 1
    .out:
        add rsp, 256
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
