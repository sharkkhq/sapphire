// tools/defogger/replay/native/trace_io.asm — Trace directory manifest & KTR v1 record writer/reader
// Dependencies: std/abi/linux.asm, std/str.asm, tools/defogger/api/event.asm,
//               tools/defogger/trace/{format,crc,writer,reader,linux_io}.asm, abi.asm, sys.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/str.asm" as str
import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/crc.asm" as crc
import "defogger/trace/writer.asm" as wr
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/linux_io.asm" as lio
import "defogger/replay/native/abi.asm" as abi
import "defogger/replay/native/sys.asm" as rsys

if_arch x86
    bits 64
end

if_arch x86_64
    contract join_path
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract write_manifest
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 392
        stack_net 0
    end
    contract read_manifest
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 408
        stack_net 0
    end
    contract rr_emit_event
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract rr_emit_blob_chunk
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
end

region rodata, align=8
s_manifest_name: byte "/manifest.bin", 0
s_events_name:   byte "/events.ktr", 0
end

region text, align=16
if_arch x86_64
    // join_path(dir=rdi, suffix=rsi, out_buf=rdx) -> rax=total_len
    join_path:
        xor ecx, ecx
    .jp_dir:
        mov al, byte [rdi + rcx]
        test al, al
        jz .jp_sfx
        mov byte [rdx + rcx], al
        inc rcx
        jmp .jp_dir
    .jp_sfx:
        xor r8d, r8d
    .jp_sfx_l:
        mov al, byte [rsi + r8]
        test al, al
        jz .jp_done
        mov byte [rdx + rcx], al
        inc rcx
        inc r8
        jmp .jp_sfx_l
    .jp_done:
        mov byte [rdx + rcx], 0
        mov rax, rcx
        ret

    // write_manifest(trace_dir=rdi, manifest=rsi, argv_buf=rdx, argv_bytes=rcx) -> rax=0 or -1
    write_manifest:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 312                    // 304B path buf + 8B align
        mov r14, rdi                    // trace_dir
        mov rbx, rsi                    // RrManifest*
        mov r12, rdx                    // argv_buf
        mov r13, rcx                    // argv_bytes

        // Compute CRC32C over manifest [0..444)
        xor edi, edi
        mov rsi, rbx
        mov edx, abi.RrManifest.manifest_crc32c
        call crc.crc32c
        mov dword [rbx + abi.RrManifest.manifest_crc32c], eax

        // Build "<trace_dir>/manifest.bin"
        mov rdi, r14
        lea rsi, [rel s_manifest_name]
        mov rdx, rsp
        call join_path

        // Open O_WRONLY | O_CREAT | O_TRUNC, 0644
        mov rdi, sys.AT_FDCWD
        mov rsi, rsp
        mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC
        mov ecx, 0x1a4
        call rsys.sys_openat
        test rax, rax
        js .wm_err
        mov r14, rax                    // fd

        // Write 448-byte RrManifest
        mov rdi, r14
        mov rsi, rbx
        mov edx, abi.RrManifest.SIZE
        call rsys.sys_write
        cmp rax, abi.RrManifest.SIZE
        jne .wm_close_err

        // Write argv_bytes if > 0
        test r13, r13
        jz .wm_ok_close
        mov rdi, r14
        mov rsi, r12
        mov rdx, r13
        call rsys.sys_write
        cmp rax, r13
        jne .wm_close_err

    .wm_ok_close:
        mov rdi, r14
        call rsys.sys_close
        xor eax, eax
        jmp .wm_ret
    .wm_close_err:
        mov rdi, r14
        call rsys.sys_close
    .wm_err:
        mov rax, -1
    .wm_ret:
        add rsp, 312
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // read_manifest(trace_dir=rdi, out_manifest=rsi, out_argv_buf=rdx, argv_cap=rcx) -> rax=0 or -1/-2(bad crc)
    read_manifest:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 320                    // 304B path buf + 16B align
        mov r14, rdi                    // trace_dir
        mov rbx, rsi                    // out_manifest
        mov r12, rdx                    // out_argv_buf
        mov r13, rcx                    // argv_cap

        mov rdi, r14
        lea rsi, [rel s_manifest_name]
        mov rdx, rsp
        call join_path

        mov rdi, sys.AT_FDCWD
        mov rsi, rsp
        xor edx, edx                    // O_RDONLY = 0
        xor ecx, ecx
        call rsys.sys_openat
        test rax, rax
        js .rm_err
        mov r15, rax                    // fd

        mov rdi, r15
        mov rsi, rbx
        mov edx, abi.RrManifest.SIZE
        call rsys.sys_read
        cmp rax, abi.RrManifest.SIZE
        jne .rm_close_err

        // Check magic & version
        cmp dword [rbx + abi.RrManifest.magic], abi.RR_MANIFEST_MAGIC
        jne .rm_close_bad
        cmp dword [rbx + abi.RrManifest.version], abi.RR_MANIFEST_VERSION
        jne .rm_close_bad

        // Verify CRC32C
        xor edi, edi
        mov rsi, rbx
        mov edx, abi.RrManifest.manifest_crc32c
        call crc.crc32c
        cmp eax, dword [rbx + abi.RrManifest.manifest_crc32c]
        jne .rm_close_bad

        // Read argv_bytes if > 0
        mov r8d, dword [rbx + abi.RrManifest.argv_bytes]
        test r8, r8
        jz .rm_ok_close
        cmp r8, r13
        ja .rm_close_err
        mov rdi, r15
        mov rsi, r12
        mov rdx, r8
        call rsys.sys_read
        mov r8d, dword [rbx + abi.RrManifest.argv_bytes]
        cmp rax, r8
        jne .rm_close_err

    .rm_ok_close:
        mov rdi, r15
        call rsys.sys_close
        xor eax, eax
        jmp .rm_ret
    .rm_close_bad:
        mov rdi, r15
        call rsys.sys_close
        mov rax, -2
        jmp .rm_ret
    .rm_close_err:
        mov rdi, r15
        call rsys.sys_close
    .rm_err:
        mov rax, -1
    .rm_ret:
        add rsp, 320
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rr_emit_event(writer=rdi, rec_hdr=rsi, mem_buf=rdx, pack_buf=rcx, actor_tid=r8) -> rax=0 or err
    // Appends KtrEvent to KTR_CHUNK_EVENT_COLUMNS AND writes RrRecordHdr+mem_buf as KTR_CHUNK_NONDET_INPUT.
    rr_emit_event:
        push rbx
        push r12
        push r13
        push r14
        push r15
        sub rsp, 72                     // 64B KtrEvent + 8B align
        mov rbx, rdi                    // KtrWriter*
        mov r12, rsi                    // RrRecordHdr*
        mov r13, rdx                    // mem_buf
        mov r14, rcx                    // pack_buf
        mov r15, r8                     // actor_tid

        // Map RR_EV_* -> EVT_*
        mov eax, dword [r12 + abi.RrRecordHdr.ev_type]
        mov ecx, ev.EVT_SNAPSHOT
        cmp eax, abi.RR_EV_SYSCALL
        je .re_k_sys
        cmp eax, abi.RR_EV_SIGNAL
        je .re_k_sig
        cmp eax, abi.RR_EV_RDTSC
        je .re_k_dbg
        cmp eax, abi.RR_EV_RDTSCP
        je .re_k_dbg
        cmp eax, abi.RR_EV_CPUID
        je .re_k_dbg
        jmp .re_k_set
    .re_k_sys:
        mov ecx, ev.EVT_SYSCALL
        jmp .re_k_set
    .re_k_sig:
        mov ecx, ev.EVT_SIGNAL
        jmp .re_k_set
    .re_k_dbg:
        mov ecx, ev.EVT_DEBUG_ACTION
    .re_k_set:
        mov word  [rsp + ev.KtrEvent.kind], cx
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED
        mov dword [rsp + ev.KtrEvent.source_id], 1
        mov rax, qword [r12 + abi.RrRecordHdr.ev_index]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        mov rax, qword [r12 + abi.RrRecordHdr.rcb_count]
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov dword [rsp + ev.KtrEvent.actor_id], r15d
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [r12 + abi.RrRecordHdr.regs + 128]   // UserRegsX64.rip = 128
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [r12 + abi.RrRecordHdr.aux1]
        mov qword [rsp + ev.KtrEvent.addr], rax
        mov rax, qword [r12 + abi.RrRecordHdr.syscall_nr]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov rax, qword [r12 + abi.RrRecordHdr.aux0]
        mov qword [rsp + ev.KtrEvent.aux], rax

        // Append KtrEvent
        mov rdi, rbx
        mov rsi, rsp
        call wr.ktr_writer_append_event
        test rax, rax
        js .re_ret

        // Pack RrRecordHdr (288 bytes = 36 qwords) into pack_buf
        xor ecx, ecx
    .re_cp_hdr:
        mov rax, qword [r12 + rcx]
        mov qword [r14 + rcx], rax
        add rcx, 8
        cmp rcx, abi.RrRecordHdr.SIZE
        jb .re_cp_hdr

        // Append mem_len bytes from mem_buf into pack_buf + 288 (unless RR_FLAG_MEM_STREAMED!)
        xor r8d, r8d
        test dword [r12 + abi.RrRecordHdr.flags], abi.RR_FLAG_MEM_STREAMED
        jnz .re_write_meta
        mov r8, qword [r12 + abi.RrRecordHdr.mem_len]
        xor ecx, ecx
    .re_cp_mem:
        cmp rcx, r8
        jae .re_write_meta
        mov al, byte [r13 + rcx]
        mov byte [r14 + abi.RrRecordHdr.SIZE + rcx], al
        inc rcx
        jmp .re_cp_mem

    .re_write_meta:
        add r8, abi.RrRecordHdr.SIZE
        mov rdi, rbx
        mov esi, fmt.KTR_CHUNK_NONDET_INPUT
        mov edx, 1
        mov rcx, r14
        call wr.ktr_writer_write_meta

    .re_ret:
        add rsp, 72
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // rr_emit_blob_chunk(writer=rdi, data_ptr=rsi, data_len=rdx) -> rax=0 or err
    rr_emit_blob_chunk:
        mov r8, rdx
        mov rcx, rsi
        mov esi, fmt.KTR_CHUNK_BLOB
        mov edx, 1
        call wr.ktr_writer_write_meta
        ret
end
end
