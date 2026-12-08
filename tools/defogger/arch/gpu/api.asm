// tools/defogger/arch/gpu/api.asm — Layer 1: Unified `gpu disas` Dispatch API (for kdb CLI wiring)
// Dependencies: tools/defogger/arch/gpu/{rdna,ir3,spirv}/{types,tables,decode,format}.asm
// Zero OS calls, zero libc, zero heap allocation, 0 bytes emitted on import.

import "defogger/arch/gpu/rdna/types.asm" as rt
import "defogger/arch/gpu/rdna/decode.asm" as rd
import "defogger/arch/gpu/rdna/format.asm" as rf
import "defogger/arch/gpu/ir3/types.asm" as it
import "defogger/arch/gpu/ir3/decode.asm" as id
import "defogger/arch/gpu/ir3/format.asm" as ifmt
import "defogger/arch/gpu/spirv/types.asm" as st
import "defogger/arch/gpu/spirv/decode.asm" as sd
import "defogger/arch/gpu/spirv/format.asm" as sf

bits 64

// ---- Unified GPU ISA Selector (GpuDisasCtx.isa) ----
GPU_ISA_RDNA2_1030 = 1      // AMD RDNA2 gfx1030
GPU_ISA_RDNA2_1032 = 2      // AMD RDNA2 gfx1032 (Navi 22)
GPU_ISA_RDNA2_1036 = 3      // AMD RDNA2 gfx1036 (Raphael)
GPU_ISA_RDNA3_1100 = 4      // AMD RDNA3 gfx1100
GPU_ISA_ADRENO_IR3 = 5      // Adreno A7xx ir3
GPU_ISA_SPIRV      = 6      // SPIR-V 1.x

// ---- Unified Disassembly Request Context (32 bytes) ----
struct GpuDisasCtx
    bytes:   u64            // Pointer to raw shader bytes (for SPIR-V: current insn word ptr)
    avail:   u64            // Remaining bytes available
    address: u64            // Virtual address (or byte offset)
    isa:     u32            // GPU_ISA_*
    flags:   u32            // ISA-specific flags (e.g. RDNA_FLAG_WAVE64)
end
assert GpuDisasCtx.SIZE == 32

// ---- Unified Disassembly Output Metadata (32 bytes) ----
struct GpuDisasMeta
    status:        u8       // 0 = OK, nonzero = ISA-specific error
    length:        u8       // Bytes consumed (4, 8, 12, 16, 20, or wc*4 for SPIR-V)
    cf_class:      u8       // ISA-specific control-flow class
    mem_class:     u8       // ISA-specific memory class
    mem_rw:        u8       // Read/Write/Atomic bitmask
    wait_counters: u8       // RDNA waitcnt counter bitmask (VM|LGKM|EXP|VS)
    text_len:      u16      // Formatted text length written to out_buf
    branch_target: u64      // Resolved branch target if any
    raw0:          u64      // Primary raw word(s)
    extra:         u64      // ISA-specific packed metadata
end
assert GpuDisasMeta.SIZE == 32

// ============================================================================
// Machine-Checkable Contract (SysV AMD64 ABI)
// ============================================================================

contract gpu_disas_one
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 528
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text
    align 16

// gpu_disas_one(rdi=GpuDisasCtx*, rsi=out_buf, rdx=out_cap, rcx=GpuDisasMeta*(nullable)) -> rax=status (0=OK)
gpu_disas_one:
    frame save rbx, rbp, r12, r13, r14, r15 align 16
        sub rsp, 288                    // [rsp+0..255] = insn union (RdnaInsn 256 / Ir3Insn 192 / SpvInsn 128), [rsp+256..287] = sub-ctx (32B)
        test rdi, rdi
        jz .bad_ctx
        mov r12, rdi                    // ctx
        mov r13, rsi                    // out_buf
        mov r14, rdx                    // out_cap
        mov r15, rcx                    // meta (nullable)

        test r15, r15
        jz .no_zmeta
        xor eax, eax
        mov qword [r15], rax
        mov qword [r15 + 8], rax
        mov qword [r15 + 16], rax
        mov qword [r15 + 24], rax
.no_zmeta:
        mov eax, dword [r12 + GpuDisasCtx.isa]
        cmp eax, GPU_ISA_RDNA2_1030
        je .do_rdna
        cmp eax, GPU_ISA_RDNA2_1032
        je .do_rdna
        cmp eax, GPU_ISA_RDNA2_1036
        je .do_rdna
        cmp eax, GPU_ISA_RDNA3_1100
        je .do_rdna
        cmp eax, GPU_ISA_ADRENO_IR3
        je .do_ir3
        jmp .bad_ctx

        // ---- RDNA2 / RDNA3 ----
.do_rdna:
        mov edx, rt.RDNA_ARCH_GFX1030
        cmp eax, GPU_ISA_RDNA2_1032
        jne .chk_1036
        mov edx, rt.RDNA_ARCH_GFX1032
        jmp .rdna_go
.chk_1036:
        cmp eax, GPU_ISA_RDNA2_1036
        jne .chk_1100
        mov edx, rt.RDNA_ARCH_GFX1036
        jmp .rdna_go
.chk_1100:
        cmp eax, GPU_ISA_RDNA3_1100
        jne .rdna_go
        mov edx, rt.RDNA_ARCH_GFX1100
.rdna_go:
        lea rdi, [rsp + 256]
        mov rax, qword [r12 + GpuDisasCtx.bytes]
        mov qword [rdi + rt.RdnaDecodeCtx.bytes], rax
        mov rax, qword [r12 + GpuDisasCtx.avail]
        mov qword [rdi + rt.RdnaDecodeCtx.avail], rax
        mov rax, qword [r12 + GpuDisasCtx.address]
        mov qword [rdi + rt.RdnaDecodeCtx.address], rax
        mov dword [rdi + rt.RdnaDecodeCtx.arch], edx
        mov eax, dword [r12 + GpuDisasCtx.flags]
        mov dword [rdi + rt.RdnaDecodeCtx.flags], eax

        mov rsi, rsp
        call rd.rdna_decode
        mov ebx, eax                    // status

        xor ebp, ebp
        test r13, r13
        jz .rdna_meta
        mov rdi, rsp
        xor esi, esi
        mov rdx, r13
        mov rcx, r14
        call rf.rdna_format
        mov ebp, eax
.rdna_meta:
        test r15, r15
        jz .ret_ebx
        mov byte [r15 + GpuDisasMeta.status], bl
        mov al, byte [rsp + rt.RdnaInsn.length]
        mov byte [r15 + GpuDisasMeta.length], al
        mov al, byte [rsp + rt.RdnaInsn.cf_class]
        mov byte [r15 + GpuDisasMeta.cf_class], al
        mov al, byte [rsp + rt.RdnaInsn.mem_class]
        mov byte [r15 + GpuDisasMeta.mem_class], al
        mov al, byte [rsp + rt.RdnaInsn.mem_rw]
        mov byte [r15 + GpuDisasMeta.mem_rw], al
        mov al, byte [rsp + rt.RdnaInsn.wait_counters]
        mov byte [r15 + GpuDisasMeta.wait_counters], al
        mov word [r15 + GpuDisasMeta.text_len], bp
        mov rax, qword [rsp + rt.RdnaInsn.branch_target]
        mov qword [r15 + GpuDisasMeta.branch_target], rax
        mov eax, dword [rsp + rt.RdnaInsn.raw0]
        mov qword [r15 + GpuDisasMeta.raw0], rax
        jmp .ret_ebx

        // ---- Adreno A7xx ir3 ----
.do_ir3:
        lea rdi, [rsp + 256]
        mov rax, qword [r12 + GpuDisasCtx.bytes]
        mov qword [rdi + it.Ir3DecodeCtx.bytes], rax
        mov rax, qword [r12 + GpuDisasCtx.avail]
        mov qword [rdi + it.Ir3DecodeCtx.avail], rax
        mov rax, qword [r12 + GpuDisasCtx.address]
        mov qword [rdi + it.Ir3DecodeCtx.address], rax
        mov dword [rdi + it.Ir3DecodeCtx.gen], 700
        mov eax, dword [r12 + GpuDisasCtx.flags]
        mov dword [rdi + it.Ir3DecodeCtx.flags], eax

        mov rsi, rsp
        call id.ir3_decode
        mov ebx, eax

        xor ebp, ebp
        test r13, r13
        jz .ir3_meta
        mov rdi, rsp
        xor esi, esi
        mov rdx, r13
        mov rcx, r14
        call ifmt.ir3_format
        mov ebp, eax
.ir3_meta:
        test r15, r15
        jz .ret_ebx
        mov byte [r15 + GpuDisasMeta.status], bl
        mov al, byte [rsp + it.Ir3Insn.length]
        mov byte [r15 + GpuDisasMeta.length], al
        mov al, byte [rsp + it.Ir3Insn.cf_class]
        mov byte [r15 + GpuDisasMeta.cf_class], al
        mov al, byte [rsp + it.Ir3Insn.mem_class]
        mov byte [r15 + GpuDisasMeta.mem_class], al
        mov al, byte [rsp + it.Ir3Insn.mem_rw]
        mov byte [r15 + GpuDisasMeta.mem_rw], al
        mov word [r15 + GpuDisasMeta.text_len], bp
        mov rax, qword [rsp + it.Ir3Insn.branch_target]
        mov qword [r15 + GpuDisasMeta.branch_target], rax
        mov rax, qword [rsp + it.Ir3Insn.raw]
        mov qword [r15 + GpuDisasMeta.raw0], rax

.ret_ebx:
        mov eax, ebx
        jmp .done
.bad_ctx:
        mov eax, 4
.done:
        add rsp, 288
    end
    ret
end
