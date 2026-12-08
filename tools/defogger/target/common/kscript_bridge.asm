// tools/defogger/target/common/kscript_bridge.asm — Kscript host bridge: bindings, W^X native JIT, KSP1 slots
// Consumes tools/defogger/script/ without modifying it.
// Dependencies: tools/defogger/script/{types,compiler,verifier,vm,pred_stub,pred_jit}.asm,
//               tools/defogger/target/common/{types,dispatch}.asm, tools/defogger/target/linux/abi/ptrace_x64.asm,
//               tools/defogger/platform/linux/sys.asm, std/mem.asm
// Regions: text, rodata

import "std/mem.asm" as mem
import "defogger/script/types.asm" as ks
import "defogger/script/compiler.asm" as ksc
import "defogger/script/verifier.asm" as ksv
import "defogger/script/vm.asm" as ksvm
import "defogger/script/pred_stub.asm" as ksp
import "defogger/script/pred_jit.asm" as ksj
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys

if_arch x86
    bits 64
end

KS_MAX_BP_CONDS = 16
KS_IMG_BUF_CAP  = 32768

// Linux mmap/mprotect constants
PROT_READ       = 1
PROT_WRITE      = 2
PROT_EXEC       = 4
MAP_PRIVATE     = 2
MAP_ANONYMOUS   = 32

struct BpKscriptSlot
    bp_id:   u32                // +0  0 = unused
    ksp_len: u32                // +4  compact KSP1 bytecode length (<= 256)
    jit_ptr: u64                // +8  W^X RX page with native x86-64 code (0 if none)
    jit_len: u32                // +16 native code length
    _pad0:   u32                // +20
    ksp_buf: u8[256]            // +24 KSP1 bytecode (exposed for KDP stub push)
end
assert BpKscriptSlot.SIZE == 280
assert BpKscriptSlot.ksp_buf == 24

struct KsHostCtx
    target_handle:  u64         // +0  pointer to ct.TargetHandle
    regs_snap:      u64         // +8  optional native UserRegsX64* during BP eval (0 otherwise)
    sym_cb:         u64         // +16 fn(ptr=rdi, len=rsi) -> (rax=addr, rdx=ok)
    emit_cb:        u64         // +24 fn(ptr=rdi, len=rsi) -> none
    cmd_cb:         u64         // +32 fn(cmd_id=rdi, args=rsi, argc=rdx, out_val=rcx) -> rax
    bindings:       u8[ks.KsBindings.SIZE]          // +40 (80B)
    slots:          u8[KS_MAX_BP_CONDS * BpKscriptSlot.SIZE] // +120 (4480B)
    img_buf:        u8[KS_IMG_BUF_CAP]              // +4600 (32768B)
    compile_ws:     u8[ks.KS_COMPILE_WS_DEFAULT]    // +37368 (65536B)
end
assert KsHostCtx.bindings == 40
assert KsHostCtx.slots == 120
assert KsHostCtx.img_buf == 4600
assert KsHostCtx.compile_ws == 37368

if_arch x86_64
    contract ks_sym_cb
        callback
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract ks_emit_cb
        callback
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract ks_cmd_cb
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2048
        stack_net 0
    end
    contract ks_jit_pred_fn
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1216
        stack_net 0
    end
    contract ks_host_init
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, rcx, rsi, rdi, r8, flags
        stack_max 48
        stack_net 0
    end
    contract ks_host_set_bp_cond
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2656
        stack_net 0
    end
    contract ks_host_clear_bp_cond
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract ks_host_get_bp_ksp
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract ks_host_eval_bp_cond
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1344
        stack_net 0
    end
    contract ks_host_run_script
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4680
        stack_net 0
    end
    contract _ks_reg_read
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract _ks_mem_read
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract _ks_sym_lookup
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract _ks_get_pc
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 576
        stack_net 0
    end
    contract _ks_get_thread
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 512
        stack_net 0
    end
    contract _ks_emit
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract _ks_cmd
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 2112
        stack_net 0
    end
end

region rodata
    // Map KS_REG_RAX..KS_REG_RFLAGS (0..17) to Linux UserRegsX64 offsets
    align 2
    ks_to_uregs_off:
        word pt.UserRegsX64.rax, pt.UserRegsX64.rbx, pt.UserRegsX64.rcx, pt.UserRegsX64.rdx
        word pt.UserRegsX64.rsi, pt.UserRegsX64.rdi, pt.UserRegsX64.rbp, pt.UserRegsX64.rsp
        word pt.UserRegsX64.r8,  pt.UserRegsX64.r9,  pt.UserRegsX64.r10, pt.UserRegsX64.r11
        word pt.UserRegsX64.r12, pt.UserRegsX64.r13, pt.UserRegsX64.r14, pt.UserRegsX64.r15
        word pt.UserRegsX64.rip, pt.UserRegsX64.eflags

    // Canonical names for KS_REG_RAX..KS_REG_RFLAGS (for looking up in TargetDesc on RSP/KDP)
    s_kr_0:  byte "rax"
    s_kr_1:  byte "rbx"
    s_kr_2:  byte "rcx"
    s_kr_3:  byte "rdx"
    s_kr_4:  byte "rsi"
    s_kr_5:  byte "rdi"
    s_kr_6:  byte "rbp"
    s_kr_7:  byte "rsp"
    s_kr_8:  byte "r8"
    s_kr_9:  byte "r9"
    s_kr_10: byte "r10"
    s_kr_11: byte "r11"
    s_kr_12: byte "r12"
    s_kr_13: byte "r13"
    s_kr_14: byte "r14"
    s_kr_15: byte "r15"
    s_kr_16: byte "rip"
    s_kr_17: byte "rflags"

    align 8
    ks_reg_name_ptrs:
        qword s_kr_0, s_kr_1, s_kr_2, s_kr_3, s_kr_4, s_kr_5, s_kr_6, s_kr_7
        qword s_kr_8, s_kr_9, s_kr_10, s_kr_11, s_kr_12, s_kr_13, s_kr_14, s_kr_15
        qword s_kr_16, s_kr_17
    ks_reg_name_lens:
        byte 3, 3, 3, 3, 3, 3, 3, 3, 2, 2, 3, 3, 3, 3, 3, 3, 3, 6
end

region text
if_arch x86_64
    // ks_host_init(hctx=rdi, target_handle=rsi, sym_cb=rdx, emit_cb=rcx, cmd_cb=r8)
    ks_host_init:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        mov r14, rcx
        mov r15, r8

        lea rdi, [rbx + KsHostCtx.slots]
        mov esi, KS_MAX_BP_CONDS * BpKscriptSlot.SIZE
        call mem.zero

        mov qword [rbx + KsHostCtx.target_handle], r12
        mov qword [rbx + KsHostCtx.regs_snap], 0
        mov qword [rbx + KsHostCtx.sym_cb], r13
        mov qword [rbx + KsHostCtx.emit_cb], r14
        mov qword [rbx + KsHostCtx.cmd_cb], r15

        lea rdi, [rbx + KsHostCtx.bindings]
        mov qword [rdi + ks.KsBindings.ctx], rbx
        lea rax, [_ks_reg_read]
        mov qword [rdi + ks.KsBindings.reg_read], rax
        lea rax, [_ks_mem_read]
        mov qword [rdi + ks.KsBindings.mem_read], rax
        lea rax, [_ks_sym_lookup]
        mov qword [rdi + ks.KsBindings.sym_lookup], rax
        lea rax, [_ks_get_pc]
        mov qword [rdi + ks.KsBindings.get_pc], rax
        lea rax, [_ks_get_thread]
        mov qword [rdi + ks.KsBindings.get_thread], rax
        mov qword [rdi + ks.KsBindings.event_field], 0
        lea rax, [_ks_emit]
        mov qword [rdi + ks.KsBindings.emit_cb], rax
        lea rax, [_ks_cmd]
        mov qword [rdi + ks.KsBindings.cmd_cb], rax
        mov qword [rdi + ks.KsBindings.query_cb], 0

        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _ks_reg_read(hctx=rdi, reg_id=rsi, name_ptr=rdx, name_len=rcx, out_val=r8) -> rax (0)
    _ks_reg_read:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 80                     // [rsp+0..63]=TargetDesc, [rsp+64]=val
        mov rbx, rdi                    // hctx
        mov r12, rsi                    // reg_id
        mov r13, rdx                    // name_ptr
        mov r14, rcx                    // name_len
        mov r15, r8                     // out_val

        // Fast path: native UserRegsX64 snapshot during BP condition eval
        mov rax, qword [rbx + KsHostCtx.regs_snap]
        test rax, rax
        jz .via_target
        cmp r12d, 18
        jae .via_target
        lea rcx, [ks_to_uregs_off]
        movzx edx, word [rcx + r12 * 2]
        mov rax, qword [rax + rdx]
        mov dword [r15 + ks.KsVal.tag], ks.KS_VAL_U64
        mov dword [r15 + ks.KsVal.aux], 0
        mov qword [r15 + ks.KsVal.val], rax
        xor eax, eax
        jmp .out

    .via_target:
        mov rdi, qword [rbx + KsHostCtx.target_handle]
        test rdi, rdi
        jz .unavail
        mov rsi, rsp
        call disp.tgt_describe
        test rax, rax
        js .unavail

        // Resolve name_ptr / name_len if reg_id < 18
        cmp r12d, ks.KS_REG_NAMED
        je .by_name
        cmp r12d, 18
        jae .unavail
        lea rax, [ks_reg_name_ptrs]
        mov r13, qword [rax + r12 * 8]
        lea rax, [ks_reg_name_lens]
        movzx r14d, byte [rax + r12]
    .by_name:
        mov rdi, rsp
        mov rsi, r13
        mov rdx, r14
        call disp.tgt_find_reg_by_name
        test rax, rax
        js .unavail
        mov rdi, qword [rbx + KsHostCtx.target_handle]
        mov rsi, rax
        lea rdx, [rsp + 64]
        call disp.tgt_read_reg
        test rax, rax
        js .unavail
        mov rax, qword [rsp + 64]
        mov dword [r15 + ks.KsVal.tag], ks.KS_VAL_U64
        mov dword [r15 + ks.KsVal.aux], 0
        mov qword [r15 + ks.KsVal.val], rax
        xor eax, eax
        jmp .out

    .unavail:
        mov dword [r15 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
        mov dword [r15 + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
        mov qword [r15 + ks.KsVal.val], 0
        xor eax, eax
    .out:
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _ks_mem_read(hctx=rdi, space_id=rsi, addr=rdx, size=rcx, out_val=r8) -> rax (0)
    _ks_mem_read:
        push rbx
        push r12
        push r13
        sub rsp, 16                     // [rsp+0..7]=tmp8
        mov rbx, rcx                    // size (1/2/4/8)
        mov r12, r8                     // out_val
        mov r13, qword [rdi + KsHostCtx.target_handle]
        test r13, r13
        jz .unreadable
        mov qword [rsp], 0
        mov rdi, r13
        mov rsi, rdx                    // addr
        mov rdx, rsp                    // buf
        mov rcx, rbx                    // size
        call disp.tgt_read_mem
        cmp rax, rbx
        jne .unreadable
        test rdx, rdx
        jnz .unreadable

        mov rax, qword [rsp]
        xor ecx, ecx                    // KS_VAL_U64 = 0
        cmp ebx, 1
        je .t8
        cmp ebx, 2
        je .t16
        cmp ebx, 4
        je .t32
        jmp .st
    .t8:
        mov ecx, ks.KS_VAL_U8
        and eax, 0xff
        jmp .st
    .t16:
        mov ecx, ks.KS_VAL_U16
        and eax, 0xffff
        jmp .st
    .t32:
        mov ecx, ks.KS_VAL_U32
        mov eax, eax
    .st:
        mov dword [r12 + ks.KsVal.tag], ecx
        mov dword [r12 + ks.KsVal.aux], 0
        mov qword [r12 + ks.KsVal.val], rax
        xor eax, eax
        jmp .out

    .unreadable:
        mov dword [r12 + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
        mov dword [r12 + ks.KsVal.aux], ks.KS_UNK_UNREADABLE
        mov qword [r12 + ks.KsVal.val], 0
        xor eax, eax
    .out:
        add rsp, 16
        pop r13
        pop r12
        pop rbx
        ret

    // _ks_sym_lookup(hctx=rdi, name_ptr=rsi, name_len=rdx, out_val=rcx) -> rax (0)
    _ks_sym_lookup:
        push rbx
        mov rbx, rcx                    // out_val
        mov r8, qword [rdi + KsHostCtx.sym_cb]
        test r8, r8
        jz .not_found
        mov rdi, rsi
        mov rsi, rdx
        call r8                         // advise:contract ks_sym_cb
        test rdx, rdx
        jz .not_found
        mov dword [rbx + ks.KsVal.tag], ks.KS_VAL_ADDR
        mov dword [rbx + ks.KsVal.aux], 0
        mov qword [rbx + ks.KsVal.val], rax
        xor eax, eax
        pop rbx
        ret
    .not_found:
        mov dword [rbx + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
        mov dword [rbx + ks.KsVal.aux], ks.KS_UNK_SYM_NOT_FOUND
        mov qword [rbx + ks.KsVal.val], 0
        xor eax, eax
        pop rbx
        ret

    // _ks_get_pc(hctx=rdi, out_val=rsi) -> rax (0)
    _ks_get_pc:
        push rbx
        sub rsp, 16
        mov rbx, rsi
        mov rdi, qword [rdi + KsHostCtx.target_handle]
        test rdi, rdi
        jz .unk
        mov rsi, rsp
        call disp.tgt_read_pc
        test rax, rax
        js .unk
        mov rax, qword [rsp]
        mov dword [rbx + ks.KsVal.tag], ks.KS_VAL_ADDR
        mov dword [rbx + ks.KsVal.aux], 0
        mov qword [rbx + ks.KsVal.val], rax
        xor eax, eax
        add rsp, 16
        pop rbx
        ret
    .unk:
        mov dword [rbx + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
        mov dword [rbx + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_REG
        mov qword [rbx + ks.KsVal.val], 0
        xor eax, eax
        add rsp, 16
        pop rbx
        ret

    // _ks_get_thread(hctx=rdi, out_val=rsi) -> rax (0)
    _ks_get_thread:
        push rbx
        sub rsp, 32                     // [rsp+0]=tids[4], [rsp+16]=cur_tid
        mov rbx, rsi
        mov rdi, qword [rdi + KsHostCtx.target_handle]
        test rdi, rdi
        jz .unk
        mov dword [rsp + 16], -1
        mov rsi, rsp
        mov edx, 4
        lea rcx, [rsp + 16]
        call disp.tgt_threads_list
        test rax, rax
        js .unk
        movsxd rax, dword [rsp + 16]
        mov dword [rbx + ks.KsVal.tag], ks.KS_VAL_U64
        mov dword [rbx + ks.KsVal.aux], 0
        mov qword [rbx + ks.KsVal.val], rax
        xor eax, eax
        add rsp, 32
        pop rbx
        ret
    .unk:
        mov dword [rbx + ks.KsVal.tag], ks.KS_VAL_UNKNOWN
        mov dword [rbx + ks.KsVal.aux], ks.KS_UNK_UNAVAIL_FIELD
        mov qword [rbx + ks.KsVal.val], 0
        xor eax, eax
        add rsp, 32
        pop rbx
        ret

    // _ks_emit(hctx=rdi, buf_ptr=rsi, buf_len=rdx) -> rax (0)
    _ks_emit:
        mov r8, qword [rdi + KsHostCtx.emit_cb]
        test r8, r8
        jz .done
        mov rdi, rsi
        mov rsi, rdx
        call r8                         // advise:contract ks_emit_cb
    .done:
        xor eax, eax
        ret

    // _ks_cmd(hctx=rdi, cmd_id=rsi, args_ptr=rdx, arg_count=rcx, out_val=r8) -> rax (0 or <0)
    _ks_cmd:
        mov r9, qword [rdi + KsHostCtx.cmd_cb]
        test r9, r9
        jz .noop
        mov rdi, rsi
        mov rsi, rdx
        mov rdx, rcx
        mov rcx, r8
        call r9                         // advise:contract ks_cmd_cb
        ret
    .noop:
        xor eax, eax
        ret

    // ks_host_clear_bp_cond(hctx=rdi, bp_id=esi)
    ks_host_clear_bp_cond:
        push rbx
        push r12
        mov rbx, rdi
        mov r12d, esi
        xor ecx, ecx
    .lp:
        cmp ecx, KS_MAX_BP_CONDS
        jae .out
        imul rax, rcx, BpKscriptSlot.SIZE
        lea r8, [rbx + KsHostCtx.slots + rax]
        cmp dword [r8 + BpKscriptSlot.bp_id], r12d
        jne .nx
        mov dword [r8 + BpKscriptSlot.bp_id], 0
        mov dword [r8 + BpKscriptSlot.ksp_len], 0
        mov rdi, qword [r8 + BpKscriptSlot.jit_ptr]
        mov qword [r8 + BpKscriptSlot.jit_ptr], 0
        mov dword [r8 + BpKscriptSlot.jit_len], 0
        test rdi, rdi
        jz .out
        mov esi, 4096
        call psys.munmap
        jmp .out
    .nx:
        inc ecx
        jmp .lp
    .out:
        pop r12
        pop rbx
        ret

    // ks_host_get_bp_ksp(hctx=rdi, bp_id=esi, out_len=rdx) -> rax (ksp_ptr or 0)
    // Interface for pushing KSP1 predicate bytecode to KDP stubs (lane I).
    ks_host_get_bp_ksp:
        xor ecx, ecx
    .lp:
        cmp ecx, KS_MAX_BP_CONDS
        jae .none
        imul r8, rcx, BpKscriptSlot.SIZE
        lea r9, [rdi + KsHostCtx.slots + r8]
        cmp dword [r9 + BpKscriptSlot.bp_id], esi
        je .found
        inc ecx
        jmp .lp
    .found:
        test rdx, rdx
        jz .no_len
        mov eax, dword [r9 + BpKscriptSlot.ksp_len]
        mov dword [rdx], eax
    .no_len:
        lea rax, [r9 + BpKscriptSlot.ksp_buf]
        ret
    .none:
        xor eax, eax
        ret

    // ks_host_set_bp_cond(hctx=rdi, bp_id=esi, src_ptr=rdx, src_len=rcx, is_native=r8d) -> rax (0 or <0)
    ks_host_set_bp_cond:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48                     // [rsp+0..23]=KsError, [rsp+24]=is_native, [rsp+32]=img_len
        mov rbx, rdi                    // hctx
        mov r12d, esi                   // bp_id
        mov r13, rdx                    // src_ptr
        mov r14, rcx                    // src_len
        mov dword [rsp + 24], r8d       // is_native

        // Compile predicate source -> KSC1 image
        mov rdi, r13
        mov rsi, r14
        lea rdx, [rbx + KsHostCtx.img_buf]
        mov ecx, KS_IMG_BUF_CAP
        mov r8d, ks.KS_PROFILE_PREDICATE
        mov r9, rsp
        lea r10, [rbx + KsHostCtx.compile_ws]
        mov r11d, ks.KS_COMPILE_WS_DEFAULT
        call ksc.ks_compile
        test rax, rax
        js .out
        mov qword [rsp + 32], rax       // img_len

        // Clear any previous condition for this bp_id
        mov rdi, rbx
        mov esi, r12d
        call ks_host_clear_bp_cond

        // Find free slot
        xor ecx, ecx
    .sl_lp:
        cmp ecx, KS_MAX_BP_CONDS
        jae .err_limit
        imul rax, rcx, BpKscriptSlot.SIZE
        lea r15, [rbx + KsHostCtx.slots + rax]
        cmp dword [r15 + BpKscriptSlot.bp_id], 0
        je .sl_ok
        inc ecx
        jmp .sl_lp
    .sl_ok:
        // Compile KSC1 entry word -> compact KSP1 bytecode
        lea rdi, [rbx + KsHostCtx.img_buf]
        mov rsi, qword [rsp + 32]
        mov edx, dword [rdi + ks.KsImageHeader.entry_word]
        lea rcx, [r15 + BpKscriptSlot.ksp_buf]
        mov r8d, 256
        call ksp.ks_pred_compile_stub
        test rax, rax
        js .out
        mov dword [r15 + BpKscriptSlot.ksp_len], eax
        mov dword [r15 + BpKscriptSlot.bp_id], r12d
        mov qword [r15 + BpKscriptSlot.jit_ptr], 0
        mov dword [r15 + BpKscriptSlot.jit_len], 0

        // When target is native, emit host native x86-64 predicate into W^X page
        cmp dword [rsp + 24], 0
        je .done_ok
        xor edi, edi
        mov esi, 4096
        mov edx, PROT_READ | PROT_WRITE
        mov ecx, MAP_PRIVATE | MAP_ANONYMOUS
        mov r8, -1
        xor r9d, r9d
        call psys.mmap
        test rax, rax
        js .done_ok                     // fallback to KSP1 VM if mmap unavailable
        mov r13, rax                    // page

        lea rdi, [r15 + BpKscriptSlot.ksp_buf]
        mov esi, dword [r15 + BpKscriptSlot.ksp_len]
        mov rdx, r13
        mov ecx, 4096
        call ksj.ks_pred_compile_x64
        test rax, rax
        js .unmap_fb
        mov r14, rax                    // code_len

        // W^X: switch page to PROT_READ | PROT_EXEC
        mov rdi, r13
        mov esi, 4096
        mov edx, PROT_READ | PROT_EXEC
        call psys.mprotect
        test rax, rax
        js .unmap_fb
        mov qword [r15 + BpKscriptSlot.jit_ptr], r13
        mov dword [r15 + BpKscriptSlot.jit_len], r14d
        jmp .done_ok

    .unmap_fb:
        mov rdi, r13
        mov esi, 4096
        call psys.munmap
    .done_ok:
        xor eax, eax
        jmp .out
    .err_limit:
        mov rax, ks.KS_ERR_LIMIT
    .out:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ks_host_eval_bp_cond(hctx=rdi, bp_id=esi, regs_snap=rdx) -> rax (1=hit/stop, 0=skip)
    ks_host_eval_bp_cond:
        push rbx
        push r12
        sub rsp, 40                     // [rsp+0..31]=KsBudget
        mov rbx, rdi
        xor ecx, ecx
    .lp:
        cmp ecx, KS_MAX_BP_CONDS
        jae .ret_hit                    // no condition -> hit
        imul rax, rcx, BpKscriptSlot.SIZE
        lea r12, [rbx + KsHostCtx.slots + rax]
        cmp dword [r12 + BpKscriptSlot.bp_id], esi
        je .found
        inc ecx
        jmp .lp
    .found:
        // Set temporary native regs snapshot
        mov qword [rbx + KsHostCtx.regs_snap], rdx
        // Prepare budget
        mov qword [rsp + ks.KsBudget.fuel_max], 10000
        mov dword [rsp + ks.KsBudget.mem_reads_max], 64
        mov dword [rsp + ks.KsBudget.mem_bytes_max], 512
        mov dword [rsp + ks.KsBudget.output_bytes_max], 0
        mov dword [rsp + ks.KsBudget.max_loop_iters], 0
        mov qword [rsp + ks.KsBudget.reserved], 0

        mov r8, qword [r12 + BpKscriptSlot.jit_ptr]
        test r8, r8
        jz .use_vm
        lea rdi, [rbx + KsHostCtx.bindings]
        mov rsi, rsp
        call r8                         // advise:contract ks_jit_pred_fn
        jmp .eval_done
    .use_vm:
        lea rdi, [r12 + BpKscriptSlot.ksp_buf]
        mov esi, dword [r12 + BpKscriptSlot.ksp_len]
        lea rdx, [rbx + KsHostCtx.bindings]
        mov rcx, rsp
        call ksp.ks_pred_eval
    .eval_done:
        mov qword [rbx + KsHostCtx.regs_snap], 0
        cmp eax, ks.KSP_RES_TRUE
        je .ret_hit
        xor eax, eax
        jmp .out
    .ret_hit:
        mov eax, 1
    .out:
        add rsp, 40
        pop r12
        pop rbx
        ret

    // ks_host_run_script(hctx=rdi, src_ptr=rsi, src_len=rdx, res_out=rcx, err_out=r8) -> rax (KS_OK or <0)
    ks_host_run_script:
        push rbx
        push r12
        push r13
        sub rsp, 40                     // [rsp+0..31]=KsBudget
        mov rbx, rdi                    // hctx
        mov r12, rcx                    // res_out
        mov r13, r8                     // err_out

        mov rdi, rsi
        mov rsi, rdx
        lea rdx, [rbx + KsHostCtx.img_buf]
        mov ecx, KS_IMG_BUF_CAP
        mov r8d, ks.KS_PROFILE_HOST
        mov r9, r13
        lea r10, [rbx + KsHostCtx.compile_ws]
        mov r11d, ks.KS_COMPILE_WS_DEFAULT
        call ksc.ks_compile
        test rax, rax
        js .out

        mov qword [rsp + ks.KsBudget.fuel_max], 100000
        mov dword [rsp + ks.KsBudget.mem_reads_max], 4096
        mov dword [rsp + ks.KsBudget.mem_bytes_max], 65536
        mov dword [rsp + ks.KsBudget.output_bytes_max], 65536
        mov dword [rsp + ks.KsBudget.max_loop_iters], 4096
        mov qword [rsp + ks.KsBudget.reserved], 0

        lea rdi, [rbx + KsHostCtx.img_buf]
        mov rsi, rax                    // img_len
        lea rdx, [rbx + KsHostCtx.bindings]
        mov rcx, rsp
        mov r8, r12
        call ksvm.ks_run
        movsxd rax, eax
    .out:
        add rsp, 40
        pop r13
        pop r12
        pop rbx
        ret
end
end
