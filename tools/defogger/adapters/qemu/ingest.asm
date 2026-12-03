// tools/defogger/adapters/qemu/ingest.asm — Ingest QEMU TCG plugin binary stream into KTR v1
// Pure Kyogre x86-64 assembly.
// Dependencies: std/abi/linux.asm, std/mem.asm, tools/defogger/api/event.asm,
//               tools/defogger/trace/{format,crc,writer,linux_io}.asm, tools/defogger/replay/schema.asm
// Regions: text

import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "tools/defogger/api/event.asm" as ev
import "tools/defogger/trace/format.asm" as fmt
import "tools/defogger/trace/crc.asm" as crc
import "tools/defogger/trace/writer.asm" as ktrw
import "tools/defogger/trace/linux_io.asm" as kio
import "tools/defogger/replay/schema.asm" as sch

if_arch x86
    bits 64
end

struct QemuIngestStats
    total_events:  u64              // +0
    insn_events:   u64              // +8
    mem_events:    u64              // +16
    discon_events: u64              // +24
    event_crc32c:  u32              // +32 deterministic CRC32C over all KtrEvents
    reserved:      u32              // +36
    bytes_written: u64              // +40
end
assert QemuIngestStats.SIZE == 48

if_arch x86_64
    contract qemu_ingest_file
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5120
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // qemu_ingest_file(rdi=in_raw_path, rsi=out_ktr_path, rdx=work_buf(>=512K), rcx=work_cap, r8=QemuIngestStats*) -> rax=0 or neg_err
    qemu_ingest_file:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        // [rsp+0..63]    KtrWriterCfg
        // [rsp+64..127]  KtrEvent
        // [rsp+128..143] KtrLinuxFile
        // [rsp+144..271] KtrWriter
        // [rsp+272..319] QemuTcgEvent (48B)
        // [rsp+320]      in_fd
        // [rsp+328]      QemuIngestStats*
        // [rsp+336]      running crc32c (u32)
        // [rsp+344]      seq (u64)
        sub rsp, 368
        mov r12, rdi                    // in_raw_path
        mov r13, rsi                    // out_ktr_path
        mov rbx, rdx                    // work_buf
        mov qword [rsp + 328], r8

        cmp rcx, 524288
        jb .qi_inval

        // Zero stats
        mov rdi, r8
        mov esi, QemuIngestStats.SIZE
        call mem.zero

        // Open input raw event stream (O_RDONLY)
        mov rdi, sys.AT_FDCWD
        mov rsi, r12
        xor edx, edx
        xor r10d, r10d
        mov eax, sys.SYS_OPENAT
        syscall
        test rax, rax
        js .qi_io_err
        mov qword [rsp + 320], rax

        // Open output .ktr file
        mov rdi, r13
        mov esi, 1
        call kio.ktr_linux_open
        test rax, rax
        js .qi_close_in
        mov qword [rsp + 128 + kio.KtrLinuxFile.fd], rax
        mov qword [rsp + 128 + kio.KtrLinuxFile.write_pos], 0

        // Init KtrWriter (ev_buf at work+0 [64K], enc_buf at work+65536 [384K])
        lea rdi, [rsp + 0]
        mov esi, ktrw.KtrWriterCfg.SIZE
        call mem.zero
        lea rax, [rel kio.ktr_linux_io_vtable]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.io_vtable], rax
        lea rax, [rsp + 128]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.io_ctx], rax
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.ev_buf], rbx
        mov dword [rsp + 0 + ktrw.KtrWriterCfg.ev_cap], 1024
        lea rax, [rbx + 65536]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.enc_buf], rax
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.enc_cap], 393216
        mov dword [rsp + 0 + ktrw.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR
        mov rax, 0x51454d5554434731
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.session_id_lo], rax
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.session_id_hi], 0x0000000000000001
        lea rdi, [rsp + 144]
        lea rsi, [rsp + 0]
        call ktrw.ktr_writer_init
        test rax, rax
        js .qi_close_both

        mov dword [rsp + 336], 0        // crc = 0
        mov qword [rsp + 344], 0        // seq = 0

        // Read 48-byte QemuTcgEvent records in a loop
    .qi_loop:
        // Read exactly 48 bytes (handle short reads on pipes)
        xor r14d, r14d
    .qi_read_full:
        cmp r14d, sch.QemuTcgEvent.SIZE
        jae .qi_have_rec
        mov rdi, qword [rsp + 320]
        lea rsi, [rsp + 272 + r14]
        mov edx, sch.QemuTcgEvent.SIZE
        sub edx, r14d
        mov eax, sys.SYS_READ
        syscall
        cmp rax, -sys.EINTR
        je .qi_read_full
        test rax, rax
        jle .qi_eof
        add r14, rax
        jmp .qi_read_full

    .qi_have_rec:
        cmp dword [rsp + 272 + sch.QemuTcgEvent.magic], sch.QEMU_EVT_MAGIC
        jne .qi_loop

        // Zero KtrEvent at [rsp+64..127]
        lea rdi, [rsp + 64]
        mov esi, ev.KtrEvent.SIZE
        call mem.zero

        mov dword [rsp + 64 + ev.KtrEvent.source_id], sch.KDBR_SRC_QEMU_TCG
        mov rax, qword [rsp + 344]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        inc qword [rsp + 344]
        mov eax, dword [rsp + 272 + sch.QemuTcgEvent.vcpu_id]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rsp + 272 + sch.QemuTcgEvent.pc]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov rax, qword [rsp + 272 + sch.QemuTcgEvent.addr]
        mov qword [rsp + 64 + ev.KtrEvent.addr], rax
        mov rax, qword [rsp + 272 + sch.QemuTcgEvent.value]
        mov qword [rsp + 64 + ev.KtrEvent.value], rax

        movzx eax, word [rsp + 272 + sch.QemuTcgEvent.kind]
        mov r15, qword [rsp + 328]
        cmp eax, sch.QEMU_EV_INSN
        je .qi_k_insn
        cmp eax, sch.QEMU_EV_MEM
        je .qi_k_mem
        cmp eax, sch.QEMU_EV_DISCON
        je .qi_k_discon
        jmp .qi_loop

    .qi_k_insn:
        // Honest provenance: TCG pre-exec callback => ATTEMPTED (not RETIRED!)
        mov word [rsp + 64 + ev.KtrEvent.kind], ev.EVT_CPU_INSN
        mov word [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_ATTEMPTED
        inc qword [r15 + QemuIngestStats.insn_events]
        jmp .qi_emit

    .qi_k_mem:
        movzx ecx, word [rsp + 272 + sch.QemuTcgEvent.flags]
        mov edx, ev.EVT_MEM_ACCESS
        test ecx, sch.QEMU_MEM_FL_IO
        jz .qi_m_not_io
        mov edx, ev.EVT_MMIO
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_MMIO_BAR
    .qi_m_not_io:
        mov word [rsp + 64 + ev.KtrEvent.kind], dx
        mov edx, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        test ecx, sch.QEMU_MEM_FL_STORE
        jz .qi_m_not_st
        or edx, ev.EVID_MEM_WRITE
    .qi_m_not_st:
        mov word [rsp + 64 + ev.KtrEvent.evidence_flags], dx
        // size = 1 << ((flags >> 4) & 0xf)
        mov eax, ecx
        shr eax, 4
        and eax, 0x0f
        mov ecx, eax
        mov eax, 1
        shl eax, cl
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        inc qword [r15 + QemuIngestStats.mem_events]
        jmp .qi_emit

    .qi_k_discon:
        mov word [rsp + 64 + ev.KtrEvent.kind], ev.EVT_INTERRUPT
        mov word [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        movzx eax, word [rsp + 272 + sch.QemuTcgEvent.flags]
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        inc qword [r15 + QemuIngestStats.discon_events]

    .qi_emit:
        inc qword [r15 + QemuIngestStats.total_events]
        // Update deterministic CRC32C over the 64-byte KtrEvent
        mov edi, dword [rsp + 336]
        lea rsi, [rsp + 64]
        mov edx, ev.KtrEvent.SIZE
        call crc.crc32c
        mov dword [rsp + 336], eax

        lea rdi, [rsp + 144]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event
        test rax, rax
        js .qi_close_both
        jmp .qi_loop

    .qi_eof:
        lea rdi, [rsp + 144]
        call ktrw.ktr_writer_finish

        mov r15, qword [rsp + 328]
        mov eax, dword [rsp + 336]
        mov dword [r15 + QemuIngestStats.event_crc32c], eax
        mov rax, qword [rsp + 144 + ktrw.KtrWriter.bytes_written]
        mov qword [r15 + QemuIngestStats.bytes_written], rax

        mov rdi, qword [rsp + 128 + kio.KtrLinuxFile.fd]
        call kio.ktr_linux_close
        mov rdi, qword [rsp + 320]
        mov eax, sys.SYS_CLOSE
        syscall
        xor eax, eax
        jmp .qi_ret

    .qi_close_both:
        mov rdi, qword [rsp + 128 + kio.KtrLinuxFile.fd]
        call kio.ktr_linux_close
    .qi_close_in:
        mov rdi, qword [rsp + 320]
        mov eax, sys.SYS_CLOSE
        syscall
    .qi_io_err:
        mov rax, sch.REV_ERR_IO
        jmp .qi_ret
    .qi_inval:
        mov rax, sch.REV_ERR_INVALID
    .qi_ret:
        add rsp, 368
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
