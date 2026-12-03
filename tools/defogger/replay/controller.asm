// tools/defogger/replay/controller.asm — High-level replay session controller (KTR + in-memory KIDX)
// Pure Kyogre x86-64 assembly.
// Dependencies: std/mem.asm, tools/defogger/trace/{format,io,reader,index,linux_io}.asm,
//               tools/defogger/replay/{schema,reverse}.asm
// Regions: rodata, text

import "std/mem.asm" as mem
import "tools/defogger/trace/format.asm" as fmt
import "tools/defogger/trace/io.asm" as io
import "tools/defogger/trace/reader.asm" as rdr
import "tools/defogger/trace/index.asm" as kidx
import "tools/defogger/trace/linux_io.asm" as kio
import "tools/defogger/replay/schema.asm" as sch
import "tools/defogger/replay/reverse.asm" as rev

if_arch x86
    bits 64
end

CTRL_MIN_ARENA = 8388608            // 8 MiB: 4 MiB RevCtx + 1 MiB KIDX + 2 MiB kidx build + 1 MiB oracle/ev_buf

struct CtrlMemIo
    base: u64
    cap:  u64
    size: u64
end
assert CtrlMemIo.SIZE == 24

struct RevSession
    rev_ctx:    u8[512]             // +0   RevCtx
    kidx_rdr:   u8[104]             // +512 KidxReader
    ktr_file:   u8[16]              // +616 KtrLinuxFile
    kidx_mem:   u8[24]              // +632 CtrlMemIo
    ev_buf:     u64                 // +656 ptr to 64 KiB event buffer
    oracle_buf: u64                 // +664 ptr to 1 MiB verifier oracle buffer
    oracle_cap: u64                 // +672
    kidx_ready: u32                 // +680 1 if KidxReader open
    reserved:   u32                 // +684
end
assert RevSession.SIZE == 688

if_arch x86_64
    contract _ctrl_mem_read_at
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _ctrl_mem_write_append
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _ctrl_mem_sync
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _ctrl_mem_size
        inputs    rdi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract _ctrl_mem_truncate
        inputs    rdi, rsi
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract ctrl_open
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1408
        stack_net 0
    end
    contract ctrl_close
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdi, r11, flags
        stack_max 16
        stack_net 0
    end
end

region rodata, align=8
ctrl_mem_io_vtable:
    qword _ctrl_mem_read_at
    qword _ctrl_mem_write_append
    qword _ctrl_mem_sync
    qword _ctrl_mem_size
    qword _ctrl_mem_truncate
end

region text, align=16
if_arch x86_64
    // _ctrl_mem_read_at(rdi=CtrlMemIo*, rsi=offset, rdx=buf, rcx=len) -> rax=bytes_read
    _ctrl_mem_read_at:
        mov r8, qword [rdi + CtrlMemIo.size]
        cmp rsi, r8
        jae .cmr_eof
        sub r8, rsi
        cmp rcx, r8
        cmovb r8, rcx
        mov r9, qword [rdi + CtrlMemIo.base]
        add r9, rsi
        xor eax, eax
    .cmr_loop:
        cmp rax, r8
        jae .cmr_done
        mov r10b, byte [r9 + rax]
        mov byte [rdx + rax], r10b
        inc rax
        jmp .cmr_loop
    .cmr_done:
        ret
    .cmr_eof:
        xor eax, eax
        ret

    // _ctrl_mem_write_append(rdi=CtrlMemIo*, rsi=buf, rdx=len) -> rax=bytes_written or -1
    _ctrl_mem_write_append:
        mov r8, qword [rdi + CtrlMemIo.size]
        lea r9, [r8 + rdx]
        cmp r9, qword [rdi + CtrlMemIo.cap]
        ja .cmw_err
        mov r10, qword [rdi + CtrlMemIo.base]
        add r10, r8
        xor eax, eax
    .cmw_loop:
        cmp rax, rdx
        jae .cmw_done
        mov r8b, byte [rsi + rax]
        mov byte [r10 + rax], r8b
        inc rax
        jmp .cmw_loop
    .cmw_done:
        mov qword [rdi + CtrlMemIo.size], r9
        ret
    .cmw_err:
        mov rax, -1
        ret

    _ctrl_mem_sync:
        xor eax, eax
        ret

    _ctrl_mem_size:
        mov rax, qword [rdi + CtrlMemIo.size]
        ret

    _ctrl_mem_truncate:
        cmp rsi, qword [rdi + CtrlMemIo.cap]
        ja .cmt_err
        mov qword [rdi + CtrlMemIo.size], rsi
        xor eax, eax
        ret
    .cmt_err:
        mov rax, -1
        ret

    // ctrl_open(rdi=RevSession*, rsi=ktr_path_cstr, rdx=arena_buf, rcx=arena_cap) -> rax=REV_OK or neg_err
    ctrl_open:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi                    // path
        mov r13, rdx                    // arena_buf
        mov r14, rcx                    // arena_cap

        cmp r14, CTRL_MIN_ARENA
        jb .co_inval

        mov rdi, rbx
        mov esi, RevSession.SIZE
        call mem.zero

        // Open .ktr file read-write (O_RDWR = 0)
        mov rdi, r12
        xor esi, esi
        call kio.ktr_linux_open
        test rax, rax
        js .co_io_err
        mov qword [rbx + RevSession.ktr_file + kio.KtrLinuxFile.fd], rax
        mov qword [rbx + RevSession.ktr_file + kio.KtrLinuxFile.write_pos], 0

        // Arena layout (8 MiB):
        //   +0        RevCtx work_buf (4 MiB)
        //   +4194304  KIDX in-memory image (1 MiB)
        //   +5242880  KIDX build scratch arena (2 MiB)
        //   +7340032  ev_buf (64 KiB)
        //   +7405568  oracle_buf (983040B ~ 960 KiB)
        lea rax, [r13 + 7340032]
        mov qword [rbx + RevSession.ev_buf], rax
        lea rax, [r13 + 7405568]
        mov qword [rbx + RevSession.oracle_buf], rax
        mov qword [rbx + RevSession.oracle_cap], 983040

        // Open RevCtx (validates full file + step continuity; refuses if corrupt/inexact)
        lea rdi, [rbx + RevSession.rev_ctx]
        lea rsi, [rel kio.ktr_linux_io_vtable]
        lea rdx, [rbx + RevSession.ktr_file]
        mov rcx, r13
        mov r8d, 4194304
        call rev.rev_open
        test rax, rax
        js .co_fail_close

        // Build in-memory KIDX sidecar for O(log P) last-write & seek queries
        lea rax, [r13 + 4194304]
        mov qword [rbx + RevSession.kidx_mem + CtrlMemIo.base], rax
        mov qword [rbx + RevSession.kidx_mem + CtrlMemIo.cap], 1048576
        mov qword [rbx + RevSession.kidx_mem + CtrlMemIo.size], 0

        lea rdi, [rbx + RevSession.rev_ctx + rev.RevCtx.ktr_reader]
        lea rsi, [rel ctrl_mem_io_vtable]
        lea rdx, [rbx + RevSession.kidx_mem]
        lea rcx, [r13 + 5242880]
        mov r8d, 2097152
        mov r9, qword [rbx + RevSession.ev_buf]
        call kidx.kidx_build
        test rax, rax
        js .co_ok                       // non-fatal if KIDX empty

        lea rdi, [rbx + RevSession.kidx_rdr]
        lea rsi, [rel ctrl_mem_io_vtable]
        lea rdx, [rbx + RevSession.kidx_mem]
        lea rcx, [r13 + 4194304]
        mov r8d, 1048576
        call kidx.kidx_open
        test rax, rax
        js .co_ok
        mov dword [rbx + RevSession.kidx_ready], 1

    .co_ok:
        xor eax, eax
        jmp .co_ret
    .co_fail_close:
        push rax
        mov rdi, qword [rbx + RevSession.ktr_file + kio.KtrLinuxFile.fd]
        call kio.ktr_linux_close
        mov qword [rbx + RevSession.ktr_file + kio.KtrLinuxFile.fd], -1
        pop rax
        jmp .co_ret
    .co_io_err:
        mov rax, sch.REV_ERR_IO
        jmp .co_ret
    .co_inval:
        mov rax, sch.REV_ERR_INVALID
    .co_ret:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ctrl_close(rdi=RevSession*)
    ctrl_close:
        mov rax, qword [rdi + RevSession.ktr_file + kio.KtrLinuxFile.fd]
        test rax, rax
        js .cc_done
        mov rdi, rax
        call kio.ktr_linux_close
    .cc_done:
        ret
end
end
