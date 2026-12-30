// tools/defogger/replay/kdbrec.asm — Standalone pure-assembly record/replay CLI driver
// Pure Sapphire x86-64 W^X ELF64 executable, zero libc.
// Usage:
//   kdbrec record [--keyframe N] [--max-steps N] -o <out.ktr> -- <prog> [args...]
//   kdbrec replay <trace.ktr> [-e|-ex "<cmd>"]...
//   kdbrec qemu-ingest <events.bin> <out.ktr>
//   kdbrec qemu-ctl --unix <sock> [-e|-ex "<cmd>"]...

bits 64
org 0x400000

import "std/abi/linux.asm" as sys
import "std/abi/elf64.asm" as elf
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as sfmt
import "std/crypto/sha256.hydro" as sha
import "defogger/api/event.asm" as ev
import "defogger/target/linux/abi/ptrace_x64.asm" as pt
import "defogger/platform/linux/sys.asm" as psys
import "defogger/platform/linux/io.asm" as pio
import "defogger/core/effects.asm" as eff
import "defogger/target/linux/memory.asm" as tmem
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/target/linux/xstate.asm" as xs
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/linux/trace_actions.asm" as tact
import "defogger/arch/x86/tables.asm" as tbl
import "defogger/arch/x86/decode.asm" as x86dec
import "defogger/arch/x86/format.asm" as x86fmt
import "defogger/arch/a64/tables.asm" as a64tbl
import "defogger/arch/a64/decode.asm" as a64dec
import "defogger/arch/a64/format.asm" as a64fmt
import "defogger/core/decode_hook.asm" as dec
import "defogger/target/rsp/proto.asm" as rspp
import "defogger/target/rsp/client.asm" as rspc
import "defogger/target/rsp/transport_linux.asm" as rsptr
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as ktrw
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as kidx
import "defogger/trace/linux_io.asm" as kio
import "defogger/replay/schema.asm" as sch
import "defogger/replay/delta_codec.asm" as dcod
import "defogger/capture/audit.asm" as aud
import "defogger/replay/reverse.asm" as rev
import "defogger/replay/verify.asm" as ver
import "defogger/replay/controller.asm" as ctrl
import "defogger/replay/commands.asm" as rcmd
import "defogger/adapters/qemu/ingest.asm" as qing
import "defogger/replay/qemu.asm" as qrev
import "defogger/replay/qemu_ctl.asm" as qctl

if_arch x86
    bits 64
end

if_arch x86_64
    contract _wr_str
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 0
        stack_net 0
    end
    contract _wr_cstr
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r11, flags
        stack_max 16
        stack_net 0
    end
    contract _wr_u64_dec
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 48
        stack_net 0
    end
    contract _wr_i64_dec
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 80
        stack_net 0
    end
    contract _wr_u64_hex
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8, r11, flags
        stack_max 48
        stack_net 0
    end
    contract _cstr_eq
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _parse_num
        inputs    rdi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract _exec_replay_cmd
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1024
        stack_net 0
    end
end

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

align 8
s_usage:      byte "usage: defogger-rec record|replay|qemu-ingest|qemu-ctl ...", 10, 0
s_cmd_rec:    byte "record", 0
s_cmd_rep:    byte "replay", 0
s_cmd_qing:   byte "qemu-ingest", 0
s_cmd_qctl:   byte "qemu-ctl", 0
s_opt_kf:     byte "--keyframe", 0
s_opt_ms:     byte "--max-steps", 0
s_opt_o:      byte "-o", 0
s_opt_dd:     byte "--", 0
s_opt_e: byte "-e", 0
s_opt_ex:     byte "-ex", 0

s_rec_ok:     byte "RECORD_OK steps=", 0
s_rec_kf:     byte " keyframes=", 0
s_rec_ev:     byte " events=", 0
s_rec_bytes:  byte " bytes=", 0
s_rec_ns:     byte " elapsed_ns=", 0
s_rec_sps:    byte " steps_per_sec=", 0
s_rec_bpi:    byte " bytes_per_insn=", 0
s_rec_exit:   byte " exit=", 0
s_rec_fault:  byte " fault_sig=", 0
s_rec_unk:    byte " unknown_regions=", 0
s_rec_thr:    byte " threads=", 0
s_rec_fail:   byte "RECORD_ERR code=", 0

s_exact_ref:  byte "EXACTNESS_REFUSED err=", 0
s_when_pfx:   byte "WHEN step=", 0
s_when_of:    byte "/", 0
s_when_pc:    byte " pc=0x", 0
s_when_ex:    byte " exact=", 0
s_goto_ok:    byte "GOTO_OK step=", 0
s_goto_err:   byte "GOTO_ERR err=", 0
s_rsi_ok:     byte "RSI_OK step=", 0
s_si_ok:      byte "SI_OK step=", 0
s_rc_ok:      byte "RC_OK step=", 0
s_rc_reason:  byte " reason=", 0
s_rc_id:      byte " id=", 0
s_rc_nf:      byte "RC_NOT_FOUND", 10, 0
s_bp_ok:      byte "BP_OK id=", 0
s_watch_ok:   byte "WATCH_OK id=", 0
s_lw_ok:      byte "LAST_WRITE step=", 0
s_lw_val:     byte " val=0x", 0
s_lw_nf:      byte "LAST_WRITE_NOT_FOUND", 10, 0
s_ver_ok:     byte "VERIFY_OK checked_steps=", 0
s_ver_fail:   byte "VERIFY_FAIL err=", 0
s_ver_at:     byte " at_step=", 0
s_mem_pfx:    byte "MEM 0x", 0
s_mem_eq:     byte "=", 0
s_mem_unk:    byte "MEM_UNKNOWN err=", 0
s_regs_rax:   byte "REGS rip=0x", 0
s_regs_rax2:  byte " rax=0x", 0
s_regs_rbx:   byte " rbx=0x", 0
s_regs_rcx:   byte " rcx=0x", 0
s_regs_rdx:   byte " rdx=0x", 0
s_regs_rsp:   byte " rsp=0x", 0
s_regs_rsi:   byte " rsi=0x", 0
s_regs_rdi:   byte " rdi=0x", 0
s_xs_pfx:     byte "XSTATE xmm0_lo=0x", 0
s_xs_hi:      byte " xmm0_hi=0x", 0
s_cmd_unk:    byte "CMD_UNKNOWN", 10, 0

s_qi_ok:      byte "QEMU_INGEST_OK total=", 0
s_qi_insn:    byte " insn=", 0
s_qi_mem:     byte " mem=", 0
s_qi_dis:     byte " discon=", 0
s_qi_crc:     byte " crc32c=0x", 0
s_qi_fail:    byte "QEMU_INGEST_ERR code=", 0

s_nl:         byte 10
s_hex_digits: byte "0123456789abcdef"

align 16
if_arch x86_64
    _wr_str:
        mov rdx, rsi
        mov rsi, rdi
        mov edi, sys.STDOUT
        mov eax, sys.SYS_WRITE
        syscall
        ret

    _wr_cstr:
        xor esi, esi
    .wc_len:
        cmp byte [rdi + rsi], 0
        je .wc_go
        inc rsi
        jmp .wc_len
    .wc_go:
        jmp _wr_str

    _wr_u64_dec:
        sub rsp, 32
        mov rax, rdi
        lea r8, [rsp + 31]
        mov rcx, r8
    .wd_loop:
        xor edx, edx
        mov esi, 10
        div rsi
        add dl, '0'
        mov byte [rcx], dl
        dec rcx
        test rax, rax
        jnz .wd_loop
        lea rdi, [rcx + 1]
        mov rsi, r8
        sub rsi, rcx
        call _wr_str
        add rsp, 32
        ret

    _wr_i64_dec:
        sub rsp, 16
        test rdi, rdi
        jns .wid_pos
        neg rdi
        mov qword [rsp + 0], rdi
        mov byte [rsp + 8], '-'
        lea rdi, [rsp + 8]
        mov esi, 1
        call _wr_str
        mov rdi, qword [rsp + 0]
    .wid_pos:
        call _wr_u64_dec
        add rsp, 16
        ret

    _wr_u64_hex:
        sub rsp, 32
        mov rax, rdi
        lea r8, [rel s_hex_digits]
        mov ecx, 16
    .wh_loop:
        dec ecx
        mov rdx, rax
        and edx, 0x0f
        mov dl, byte [r8 + rdx]
        mov byte [rsp + rcx], dl
        shr rax, 4
        test ecx, ecx
        jnz .wh_loop
        // Strip leading zeros (keep at least 1 digit)
        xor ecx, ecx
    .wh_strip:
        cmp ecx, 15
        jae .wh_emit
        cmp byte [rsp + rcx], '0'
        jne .wh_emit
        inc ecx
        jmp .wh_strip
    .wh_emit:
        lea rdi, [rsp + rcx]
        mov esi, 16
        sub esi, ecx
        call _wr_str
        add rsp, 32
        ret

    _cstr_eq:
        xor ecx, ecx
    .ce_loop:
        mov al, byte [rdi + rcx]
        mov dl, byte [rsi + rcx]
        cmp al, dl
        jne .ce_no
        test al, al
        jz .ce_yes
        inc rcx
        jmp .ce_loop
    .ce_yes:
        mov eax, 1
        ret
    .ce_no:
        xor eax, eax
        ret

    // _parse_num(rdi=ptr) -> (rax=val, rdx=next_ptr); supports 0x hex or decimal
    _parse_num:
        mov rdx, rdi
        // Skip leading spaces
    .pn_sp:
        cmp byte [rdx], ' '
        jne .pn_chk
        inc rdx
        jmp .pn_sp
    .pn_chk:
        xor eax, eax
        cmp byte [rdx], '0'
        jne .pn_dec
        cmp byte [rdx + 1], 'x'
        je .pn_hex
        cmp byte [rdx + 1], 'X'
        jne .pn_dec
    .pn_hex:
        add rdx, 2
    .pn_hloop:
        movzx ecx, byte [rdx]
        cmp cl, '0'
        jb .pn_done
        cmp cl, '9'
        jbe .pn_hd
        cmp cl, 'a'
        jb .pn_hu
        cmp cl, 'f'
        ja .pn_done
        sub cl, 'a' - 10
        jmp .pn_hacc
    .pn_hu:
        cmp cl, 'A'
        jb .pn_done
        cmp cl, 'F'
        ja .pn_done
        sub cl, 'A' - 10
        jmp .pn_hacc
    .pn_hd:
        sub cl, '0'
    .pn_hacc:
        shl rax, 4
        or rax, rcx
        inc rdx
        jmp .pn_hloop
    .pn_dec:
        movzx ecx, byte [rdx]
        cmp cl, '0'
        jb .pn_done
        cmp cl, '9'
        ja .pn_done
        sub cl, '0'
        imul rax, rax, 10
        add rax, rcx
        inc rdx
        jmp .pn_dec
    .pn_done:
        ret

    // _exec_replay_cmd(rdi=RevSession*, rsi=cmd_cstr) -> rax=0_ok_or_neg
    _exec_replay_cmd:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        sub rsp, 160                    // [rsp+0..63]=KtrEvent, [rsp+64..127]=mem_buf, [rsp+128..143]=u64/u32 outs
        mov rbx, rdi                    // RevSession*
        mov r12, rsi                    // cmd_cstr

        // Skip leading spaces
    .ec_sp:
        cmp byte [r12], ' '
        jne .ec_tok
        inc r12
        jmp .ec_sp
    .ec_tok:
        // Find token length (up to space or NUL)
        xor r13d, r13d
    .ec_tlen:
        mov al, byte [r12 + r13]
        test al, al
        jz .ec_tdone
        cmp al, ' '
        je .ec_tdone
        inc r13d
        jmp .ec_tlen
    .ec_tdone:
        lea r14, [r12 + r13]            // args ptr

        // First try kdbr_lookup_cmd from commands.asm!
        mov rdi, r12
        mov rsi, r13
        call rcmd.lookup
        cmp eax, rcmd.KDBR_CMD_WHEN
        je .ec_when
        cmp eax, rcmd.KDBR_CMD_GOTO
        je .ec_goto
        cmp eax, rcmd.KDBR_CMD_RSI
        je .ec_rsi
        cmp eax, rcmd.KDBR_CMD_SI
        je .ec_si
        cmp eax, rcmd.KDBR_CMD_RC
        je .ec_rc
        cmp eax, rcmd.KDBR_CMD_LAST_WRITE
        je .ec_lw
        cmp eax, rcmd.KDBR_CMD_VERIFY
        je .ec_verify

        // Local CLI inspection commands: bp, watch, regs, mem, xstate
        cmp r13d, 2
        jne .ec_chk_watch
        cmp byte [r12 + 0], 'b'
        jne .ec_chk_watch
        cmp byte [r12 + 1], 'p'
        je .ec_bp
    .ec_chk_watch:
        cmp r13d, 5
        jne .ec_chk_regs
        cmp byte [r12 + 0], 'w'
        jne .ec_chk_regs
        cmp byte [r12 + 1], 'a'
        je .ec_watch
    .ec_chk_regs:
        cmp r13d, 4
        jne .ec_chk_mem
        cmp byte [r12 + 0], 'r'
        jne .ec_chk_mem
        cmp byte [r12 + 1], 'e'
        je .ec_regs
    .ec_chk_mem:
        cmp r13d, 3
        jne .ec_chk_xs
        cmp byte [r12 + 0], 'm'
        jne .ec_chk_xs
        cmp byte [r12 + 1], 'e'
        je .ec_mem
    .ec_chk_xs:
        cmp r13d, 6
        jne .ec_unknown
        cmp byte [r12 + 0], 'x'
        jne .ec_unknown
        cmp byte [r12 + 1], 's'
        je .ec_xstate

    .ec_unknown:
        lea rdi, [rel s_cmd_unk]
        call _wr_cstr
        xor eax, eax
        jmp .ec_ret

    .ec_when:
        lea rdi, [rel s_when_pfx]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
        call _wr_u64_dec
        lea rdi, [rel s_when_of]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.total_steps]
        call _wr_u64_dec
        lea rdi, [rel s_when_pc]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
        call _wr_u64_hex
        lea rdi, [rel s_when_ex]
        call _wr_cstr
        mov edi, dword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.exact]
        call _wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_goto:
        mov rdi, r14
        call _parse_num
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        mov rsi, rax
        call rev.goto_step
        test rax, rax
        js .ec_goto_fail
        lea rdi, [rel s_goto_ok]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
        call _wr_u64_dec
        lea rdi, [rel s_when_pc]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
        call _wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret
    .ec_goto_fail:
        push rax
        lea rdi, [rel s_goto_err]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        mov rax, -1
        jmp .ec_ret

    .ec_rsi:
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        call rev.step_backward
        test rax, rax
        js .ec_goto_fail
        lea rdi, [rel s_rsi_ok]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
        call _wr_u64_dec
        lea rdi, [rel s_when_pc]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
        call _wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_si:
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        call rev.step_forward
        test rax, rax
        js .ec_goto_fail
        lea rdi, [rel s_si_ok]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
        call _wr_u64_dec
        lea rdi, [rel s_when_pc]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
        call _wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_bp:
        mov rdi, r14
        call _parse_num
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        mov esi, rev.REV_BP_EXEC
        mov rdx, rax
        xor ecx, ecx
        call rev.add_breakpoint
        push rax
        lea rdi, [rel s_bp_ok]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_watch:
        mov rdi, r14
        call _parse_num
        mov r12, rax                    // addr
        mov rdi, rdx
        call _parse_num
        test rax, rax
        jnz .ec_wlen
        mov eax, 8
    .ec_wlen:
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        mov esi, rev.REV_BP_WATCH
        mov rdx, r12
        mov rcx, rax
        call rev.add_breakpoint
        push rax
        lea rdi, [rel s_watch_ok]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_rc:
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        lea rsi, [rsp + 128]            // reason
        lea rdx, [rsp + 132]            // id
        call rev.continue_backward
        test rax, rax
        js .ec_rc_miss
        lea rdi, [rel s_rc_ok]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_step]
        call _wr_u64_dec
        lea rdi, [rel s_when_pc]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
        call _wr_u64_hex
        lea rdi, [rel s_rc_reason]
        call _wr_cstr
        mov edi, dword [rsp + 128]
        call _wr_u64_dec
        lea rdi, [rel s_rc_id]
        call _wr_cstr
        mov edi, dword [rsp + 132]
        call _wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret
    .ec_rc_miss:
        lea rdi, [rel s_rc_nf]
        call _wr_cstr
        xor eax, eax
        jmp .ec_ret

    .ec_lw:
        mov rdi, r14
        call _parse_num
        cmp dword [rbx + ctrl.RevSession.kidx_ready], 0
        je .ec_lw_miss
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        lea rsi, [rbx + ctrl.RevSession.kidx_rdr]
        mov rdx, rax
        mov rcx, qword [rbx + ctrl.RevSession.ev_buf]
        lea r8, [rsp + 0]               // out_event_64
        lea r9, [rsp + 128]             // out_step
        call rev.last_write
        test rax, rax
        js .ec_lw_miss
        lea rdi, [rel s_lw_ok]
        call _wr_cstr
        mov rdi, qword [rsp + 128]
        call _wr_u64_dec
        lea rdi, [rel s_when_pc]
        call _wr_cstr
        mov rdi, qword [rsp + 0 + ev.KtrEvent.pc]
        call _wr_u64_hex
        lea rdi, [rel s_lw_val]
        call _wr_cstr
        mov rdi, qword [rsp + 0 + ev.KtrEvent.value]
        call _wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret
    .ec_lw_miss:
        lea rdi, [rel s_lw_nf]
        call _wr_cstr
        xor eax, eax
        jmp .ec_ret

    .ec_verify:
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        mov rsi, qword [rbx + ctrl.RevSession.oracle_buf]
        mov rdx, qword [rbx + ctrl.RevSession.oracle_cap]
        lea rcx, [rsp + 128]            // out_checked
        lea r8,  [rsp + 136]            // out_fail
        call ver.verify_roundtrip
        test rax, rax
        js .ec_ver_err
        lea rdi, [rel s_ver_ok]
        call _wr_cstr
        mov rdi, qword [rsp + 128]
        call _wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret
    .ec_ver_err:
        push rax
        lea rdi, [rel s_ver_fail]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_ver_at]
        call _wr_cstr
        mov rdi, qword [rsp + 136]
        call _wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        mov rax, -1
        jmp .ec_ret

    .ec_regs:
        lea rdi, [rel s_regs_rax]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rip]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rax2]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rax]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rbx]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rbx]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rcx]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rcx]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rdx]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rdx]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rsp]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rsp]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rsi]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rsi]
        call _wr_u64_hex
        lea rdi, [rel s_regs_rdi]
        call _wr_cstr
        mov rdi, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_regs + pt.UserRegsX64.rdi]
        call _wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_xstate:
        lea rdi, [rel s_xs_pfx]
        call _wr_cstr
        mov rax, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_xstate]
        mov rdi, qword [rax + pt.XSAVE_XMM_OFF]
        call _wr_u64_hex
        lea rdi, [rel s_xs_hi]
        call _wr_cstr
        mov rax, qword [rbx + ctrl.RevSession.rev_ctx + rev.RevCtx.cur_xstate]
        mov rdi, qword [rax + pt.XSAVE_XMM_OFF + 8]
        call _wr_u64_hex
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret

    .ec_mem:
        mov rdi, r14
        call _parse_num
        mov r12, rax                    // addr
        mov rdi, rdx
        call _parse_num
        test rax, rax
        jnz .ec_mlen
        mov eax, 8
    .ec_mlen:
        cmp rax, 64
        jbe .ec_mread
        mov eax, 64
    .ec_mread:
        mov r13, rax                    // len
        lea rdi, [rbx + ctrl.RevSession.rev_ctx]
        mov rsi, r12
        lea rdx, [rsp + 64]
        mov rcx, r13
        call rev.read_mem
        test rax, rax
        js .ec_mem_err
        lea rdi, [rel s_mem_pfx]
        call _wr_cstr
        mov rdi, r12
        call _wr_u64_hex
        lea rdi, [rel s_mem_eq]
        call _wr_cstr
        // Print hex bytes
        xor ebp, ebp
    .ec_mh_loop:
        cmp rbp, r13
        jae .ec_mh_done
        movzx eax, byte [rsp + 64 + rbp]
        lea r8, [rel s_hex_digits]
        mov edx, eax
        shr edx, 4
        mov dl, byte [r8 + rdx]
        mov byte [rsp + 144], dl
        and eax, 0x0f
        mov al, byte [r8 + rax]
        mov byte [rsp + 145], al
        lea rdi, [rsp + 144]
        mov esi, 2
        call _wr_str
        inc rbp
        jmp .ec_mh_loop
    .ec_mh_done:
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        xor eax, eax
        jmp .ec_ret
    .ec_mem_err:
        push rax
        lea rdi, [rel s_mem_unk]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        mov rax, -1

    .ec_ret:
        add rsp, 160
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    _start:
        // SysV Linux ELF entry: [rsp]=argc, [rsp+8]=argv[0], ...
        mov r12, qword [rsp]            // argc
        lea r13, [rsp + 8]              // argv
        lea r14, [r13 + r12 * 8 + 8]    // envp
        and rsp, -16
        sub rsp, 128

        cmp r12, 2
        jb .usage_exit

        mov rdi, qword [r13 + 8]        // argv[1]
        lea rsi, [rel s_cmd_rec]
        call _cstr_eq
        test eax, eax
        jnz .mode_record

        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_cmd_rep]
        call _cstr_eq
        test eax, eax
        jnz .mode_replay

        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_cmd_qing]
        call _cstr_eq
        test eax, eax
        jnz .mode_qemu_ingest

        mov rdi, qword [r13 + 8]
        lea rsi, [rel s_cmd_qctl]
        call _cstr_eq
        test eax, eax
        jnz .mode_qemu_ctl
        jmp .usage_exit

    // ---- MODE 1: kdbrec record [--keyframe N] [--max-steps N] -o <out.ktr> -- <prog> [args...] ----
    .mode_record:
        lea rdi, [rel g_audit_cfg]
        mov esi, aud.AuditCfg.SIZE
        call mem.zero
        mov qword [rel g_audit_cfg + aud.AuditCfg.envp], r14
        mov ebx, 2                      // arg index
    .mr_arg:
        cmp rbx, r12
        jae .usage_exit
        mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_kf]
        call _cstr_eq
        test eax, eax
        jnz .mr_kf
        mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_ms]
        call _cstr_eq
        test eax, eax
        jnz .mr_ms
        mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_o]
        call _cstr_eq
        test eax, eax
        jnz .mr_o
        mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_dd]
        call _cstr_eq
        test eax, eax
        jnz .mr_prog
        inc rbx
        jmp .mr_arg
    .mr_kf:
        inc rbx
        cmp rbx, r12
        jae .usage_exit
        mov rdi, qword [r13 + rbx * 8]
        call _parse_num
        mov qword [rel g_audit_cfg + aud.AuditCfg.keyframe_interval], rax
        inc rbx
        jmp .mr_arg
    .mr_ms:
        inc rbx
        cmp rbx, r12
        jae .usage_exit
        mov rdi, qword [r13 + rbx * 8]
        call _parse_num
        mov qword [rel g_audit_cfg + aud.AuditCfg.max_steps], rax
        inc rbx
        jmp .mr_arg
    .mr_o:
        inc rbx
        cmp rbx, r12
        jae .usage_exit
        mov rax, qword [r13 + rbx * 8]
        mov qword [rel g_audit_cfg + aud.AuditCfg.out_ktr_path], rax
        inc rbx
        jmp .mr_arg
    .mr_prog:
        inc rbx
        cmp rbx, r12
        jae .usage_exit
        mov rax, qword [r13 + rbx * 8]
        mov qword [rel g_audit_cfg + aud.AuditCfg.prog_path], rax
        lea rax, [r13 + rbx * 8]
        mov qword [rel g_audit_cfg + aud.AuditCfg.argv], rax

        cmp qword [rel g_audit_cfg + aud.AuditCfg.out_ktr_path], 0
        je .usage_exit

        // Allocate 2 MiB arena
        mov edi, 2097152
        call kio.mmap_anon
        test rax, rax
        js .exit_fail
        mov qword [rel g_audit_cfg + aud.AuditCfg.work_buf], rax
        mov qword [rel g_audit_cfg + aud.AuditCfg.work_cap], 2097152

        lea rdi, [rel g_audit_cfg]
        lea rsi, [rel g_audit_stats]
        call aud.audit_record_run
        test rax, rax
        js .mr_err

        // Print RECORD_OK summary with steps/s and bytes/insn
        lea rdi, [rel s_rec_ok]
        call _wr_cstr
        mov rdi, qword [rel g_audit_stats + aud.AuditStats.steps]
        call _wr_u64_dec
        lea rdi, [rel s_rec_kf]
        call _wr_cstr
        mov rdi, qword [rel g_audit_stats + aud.AuditStats.keyframes_written]
        call _wr_u64_dec
        lea rdi, [rel s_rec_ev]
        call _wr_cstr
        mov rdi, qword [rel g_audit_stats + aud.AuditStats.events_written]
        call _wr_u64_dec
        lea rdi, [rel s_rec_bytes]
        call _wr_cstr
        mov rdi, qword [rel g_audit_stats + aud.AuditStats.bytes_written]
        call _wr_u64_dec
        lea rdi, [rel s_rec_ns]
        call _wr_cstr
        mov rdi, qword [rel g_audit_stats + aud.AuditStats.elapsed_ns]
        call _wr_u64_dec
        lea rdi, [rel s_rec_sps]
        call _wr_cstr
        // steps_per_sec = steps * 1e9 / max(1, elapsed_ns)
        mov rax, qword [rel g_audit_stats + aud.AuditStats.steps]
        mov ecx, 1000000000
        mul rcx
        mov rcx, qword [rel g_audit_stats + aud.AuditStats.elapsed_ns]
        test rcx, rcx
        jnz .mr_div_sps
        mov ecx, 1
    .mr_div_sps:
        div rcx
        mov rdi, rax
        call _wr_u64_dec
        lea rdi, [rel s_rec_bpi]
        call _wr_cstr
        mov rax, qword [rel g_audit_stats + aud.AuditStats.bytes_written]
        xor edx, edx
        mov rcx, qword [rel g_audit_stats + aud.AuditStats.steps]
        test rcx, rcx
        jnz .mr_div_bpi
        mov ecx, 1
    .mr_div_bpi:
        div rcx
        mov rdi, rax
        call _wr_u64_dec
        lea rdi, [rel s_rec_exit]
        call _wr_cstr
        movsxd rdi, dword [rel g_audit_stats + aud.AuditStats.exit_code]
        call _wr_i64_dec
        lea rdi, [rel s_rec_fault]
        call _wr_cstr
        movsxd rdi, dword [rel g_audit_stats + aud.AuditStats.fault_sig]
        call _wr_i64_dec
        lea rdi, [rel s_rec_unk]
        call _wr_cstr
        mov edi, dword [rel g_audit_stats + aud.AuditStats.unknown_regions]
        call _wr_u64_dec
        lea rdi, [rel s_rec_thr]
        call _wr_cstr
        mov edi, dword [rel g_audit_stats + aud.AuditStats.threads_recorded]
        call _wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        jmp .exit_ok

    .mr_err:
        push rax
        lea rdi, [rel s_rec_fail]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        jmp .exit_fail

    // ---- MODE 2: kdbrec replay <trace.ktr> [-e|-ex "<cmd>"]... ----
    .mode_replay:
        cmp r12, 3
        jb .usage_exit
        mov edi, ctrl.CTRL_MIN_ARENA
        call kio.mmap_anon
        test rax, rax
        js .exit_fail
        mov r15, rax                    // arena

        lea rdi, [rel g_session]
        mov rsi, qword [r13 + 16]       // trace.ktr path
        mov rdx, r15
        mov ecx, ctrl.CTRL_MIN_ARENA
        call ctrl.open
        test rax, rax
        js .mp_refused

		// Execute each -e or -ex "<cmd>"
        mov ebx, 3
        xor ebp, ebp                    // any_err = 0
    .mp_loop:
        cmp rbx, r12
        jae .mp_done
        mov rdi, qword [r13 + rbx * 8]
		lea rsi, [rel s_opt_e]
		call _cstr_eq
		test eax, eax
		jnz .mp_command
		mov rdi, qword [r13 + rbx * 8]
        lea rsi, [rel s_opt_ex]
        call _cstr_eq
        test eax, eax
        jz .mp_next
	.mp_command:
        inc rbx
        cmp rbx, r12
        jae .mp_done
        lea rdi, [rel g_session]
        mov rsi, qword [r13 + rbx * 8]
        call _exec_replay_cmd
        test rax, rax
        jns .mp_next
        mov ebp, 1
    .mp_next:
        inc rbx
        jmp .mp_loop
    .mp_done:
        lea rdi, [rel g_session]
        call ctrl.close
        test ebp, ebp
        jnz .exit_fail
        jmp .exit_ok

    .mp_refused:
        push rax
        lea rdi, [rel s_exact_ref]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        mov edi, 2
        mov eax, sys.SYS_EXIT_GROUP
        syscall

    // ---- MODE 3: kdbrec qemu-ingest <events.bin> <out.ktr> ----
    .mode_qemu_ingest:
        cmp r12, 4
        jb .usage_exit
        mov edi, 1048576
        call kio.mmap_anon
        test rax, rax
        js .exit_fail
        mov rdx, rax
        mov rdi, qword [r13 + 16]       // in_raw
        mov rsi, qword [r13 + 24]       // out_ktr
        mov ecx, 1048576
        lea r8, [rel g_qi_stats]
        call qing.qemu_ingest_file
        test rax, rax
        js .mq_err

        lea rdi, [rel s_qi_ok]
        call _wr_cstr
        mov rdi, qword [rel g_qi_stats + qing.QemuIngestStats.total_events]
        call _wr_u64_dec
        lea rdi, [rel s_qi_insn]
        call _wr_cstr
        mov rdi, qword [rel g_qi_stats + qing.QemuIngestStats.insn_events]
        call _wr_u64_dec
        lea rdi, [rel s_qi_mem]
        call _wr_cstr
        mov rdi, qword [rel g_qi_stats + qing.QemuIngestStats.mem_events]
        call _wr_u64_dec
        lea rdi, [rel s_qi_dis]
        call _wr_cstr
        mov rdi, qword [rel g_qi_stats + qing.QemuIngestStats.discon_events]
        call _wr_u64_dec
        lea rdi, [rel s_qi_crc]
        call _wr_cstr
        mov edi, dword [rel g_qi_stats + qing.QemuIngestStats.event_crc32c]
        call _wr_u64_hex
        lea rdi, [rel s_rec_bytes]
        call _wr_cstr
        mov rdi, qword [rel g_qi_stats + qing.QemuIngestStats.bytes_written]
        call _wr_u64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        jmp .exit_ok

    .mq_err:
        push rax
        lea rdi, [rel s_qi_fail]
        call _wr_cstr
        pop rdi
        call _wr_i64_dec
        lea rdi, [rel s_nl]
        mov esi, 1
        call _wr_str
        jmp .exit_fail

    .mode_qemu_ctl:
        lea rdi, [rel g_qctl_work]
        mov rsi, r12
        mov rdx, r13
        call qctl.run
        test eax, eax
        jnz .exit_fail
        jmp .exit_ok

    .usage_exit:
        lea rdi, [rel s_usage]
        call _wr_cstr
    .exit_fail:
        mov edi, 1
        mov eax, sys.SYS_EXIT_GROUP
        syscall
    .exit_ok:
        xor edi, edi
        mov eax, sys.SYS_EXIT_GROUP
        syscall
end

emit linux.text
emit linux.ipc
emit linux.net
emit mem.text
emit str.text
emit sfmt.text
emit sha.text
emit psys.text
emit pio.text
emit eff.text
emit tmem.text
emit bpt.text
emit xs.text
emit ptc.text
emit clip.text
emit tact.text
emit tact.rodata
emit x86dec.text
emit x86fmt.text
emit x86fmt.rodata
emit tbl.rodata
emit a64tbl.rodata
emit a64dec.text
emit a64fmt.rodata
emit a64fmt.text
emit dec.text
emit rspp.text
emit rspc.text
emit rspc.rodata
emit rsptr.text
emit crc.text
emit crc.rodata
emit lz4.text
emit codecs.text
emit codecs.rodata
emit ktrw.text
emit rdr.text
emit kidx.text
emit kio.text
emit kio.rodata
emit dcod.text
emit aud.text
emit aud.rodata
emit rev.text
emit ver.text
emit ctrl.text
emit ctrl.rodata
emit rcmd.text
emit rcmd.rodata
emit qing.text
emit qrev.text
emit qrev.rodata
emit qctl.text
emit qctl.rodata

align 4096
text_end:

rw_start:
    qword 0
file_end:
emit pio.bss
    emit crc.bss
emit tact.bss
crc_bss_end:

region bss, address=crc_bss_end
g_audit_cfg:   reserve u8[64], align=8
g_audit_stats: reserve u8[56], align=8
g_session:     reserve u8[656], align=8
g_qi_stats:    reserve u8[48], align=8
g_qctl_work:   reserve qctl.QemuCtlWork, align=16
bss_end:       reserve u8[1], align=1
end
