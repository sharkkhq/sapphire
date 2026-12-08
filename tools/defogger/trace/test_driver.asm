// tools/defogger/trace/test_driver.asm — Freestanding x86-64 KTR v1 / KIDX test & benchmark driver
// Built with: ./kyogre build --target sysv_x64 --prune tools/defogger/trace/test_driver.asm -o build/defogger/ktr_test

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/fmt.asm" as sfmt
import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/io.asm" as io
import "defogger/trace/crc.asm" as crc
import "defogger/trace/lz4.asm" as lz4
import "defogger/trace/codecs.asm" as codecs
import "defogger/trace/writer.asm" as wr
import "defogger/trace/reader.asm" as rdr
import "defogger/trace/index.asm" as idx
import "defogger/trace/linux_io.asm" as lio

bits 64
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

// ---- Read-only data ----
emit crc.rodata
emit codecs.rodata
emit lio.rodata

align 8
mem_io_vtable:
    qword mem_io_read_at
    qword mem_io_write_append
    qword mem_io_sync
    qword mem_io_size
    qword mem_io_truncate

s_crc_vec:      byte "123456789"
s_flag_bench:   byte "--bench", 0
s_flag_events:  byte "--events", 0
s_flag_dir:     byte "--dir", 0
s_def_dir:      byte "build/defogger", 0
s_ktr_a:        byte "/test_a.ktr", 0
s_ktr_b:        byte "/test_b.ktr", 0
s_idx_a:        byte "/test_a.kidx", 0
s_idx_b:        byte "/test_b.kidx", 0
s_ktr_scale:    byte "/scale.ktr", 0
s_idx_scale:    byte "/scale.kidx", 0

s_pass_crc:     byte "[PASS] crc32c SW/HW/incremental\n", 0
s_pass_codecs:  byte "[PASS] codecs RAW/RLE/VARINT_DELTA/COLUMNAR/LZ4 + v1.0 compat round-trip\n", 0
s_pass_lz4:     byte "[PASS] LZ4 block codec fuzzed round-trip (256 cases + malformed + determinism)\n", 0
s_lz4_cmp:      byte "[CODEC_CMP] events=4096 raw_bytes=262144 col_bytes=", 0
s_lz4_b:        byte " lz4_bytes=", 0
s_lz4_ce:       byte " col_enc_mb_s=", 0
s_lz4_cd:       byte " col_dec_mb_s=", 0
s_lz4_le:       byte " lz4_enc_mb_s=", 0
s_lz4_ld:       byte " lz4_dec_mb_s=", 0
s_pass_rt:      byte "[PASS] KTR round-trip + metadata/loss/snapshot + determinism\n", 0
s_pass_torn:    byte "[PASS] torn-tail recovery at every byte offset of last chunk\n", 0
s_pass_bad:     byte "[PASS] malformed headers & corrupted CRC/trailer rejected\n", 0
s_pass_idx:     byte "[PASS] KIDX rebuild determinism + LOD/seek/find/last_write vs brute-force\n", 0
s_pass_pager:   byte "[PASS] KIDX windowed pager (8 KiB window on multi-MB .kidx, exact parity)\n", 0
s_fail_pre:     byte "[FAIL] test=", 0
s_fail_code:    byte " code=", 0
s_nl:           byte "\n", 0

s_bench_hdr:    byte "[BENCH] events=", 0
s_b_bytes:      byte " ktr_bytes=", 0
s_b_bpe:        byte " bytes_per_ev=", 0
s_b_w_ms:       byte " write_ms=", 0
s_b_ev_s:       byte " ev_per_s=", 0
s_b_mb_s:       byte " mb_per_s=", 0
s_b_idx_ms:     byte " idx_ms=", 0
s_b_idx_b:      byte " kidx_bytes=", 0
s_b_seek_p50:   byte " seek_p50_us=", 0
s_b_seek_p99:   byte " seek_p99_us=", 0
s_b_spos_p50:   byte " spos_p50_us=", 0
s_b_spos_p99:   byte " spos_p99_us=", 0
s_b_fn_p50:     byte " fnext_p50_us=", 0
s_b_fn_p99:     byte " fnext_p99_us=", 0
s_b_lw_p50:     byte " lw_p50_us=", 0
s_b_lw_p99:     byte " lw_p99_us=", 0
s_b_lod_p50:    byte " lod_p50_us=", 0
s_b_lod_p99:    byte " lod_p99_us=", 0
s_b_lod_scan:   byte " lod_max_scanned=", 0
s_all_ok:       byte "[ALL TESTS PASSED]\n", 0

// ---- Emit library code ----
emit linux.text
emit mem.text
emit sfmt.text
emit crc.text
emit lz4.text
emit codecs.text
emit wr.text
emit rdr.text
emit idx.text
emit lio.text

// ---- In-memory I/O vtable for fast zero-syscall recovery/malformed tests ----
// struct MemFile { ptr:u64, size:u64, cap:u64 }
align 16
mem_io_read_at:
    // rdi=MemFile*, rsi=off, rdx=buf, rcx=len
    mov r8, qword [rdi + 8]         // size
    cmp rsi, r8
    jae .mir_eof
    mov r9, r8
    sub r9, rsi
    cmp rcx, r9
    cmova rcx, r9
    mov r10, qword [rdi + 0]
    add r10, rsi
    xor eax, eax
.mir_loop:
    cmp rax, rcx
    jae .mir_done
    mov r11b, byte [r10 + rax]
    mov byte [rdx + rax], r11b
    inc rax
    jmp .mir_loop
.mir_eof:
    xor eax, eax
.mir_done:
    ret

mem_io_write_append:
    // rdi=MemFile*, rsi=buf, rdx=len
    mov r8, qword [rdi + 8]         // size
    lea r9, [r8 + rdx]
    cmp r9, qword [rdi + 16]        // cap
    ja .miw_err
    mov r10, qword [rdi + 0]
    add r10, r8
    xor eax, eax
.miw_loop:
    cmp rax, rdx
    jae .miw_done
    mov r11b, byte [rsi + rax]
    mov byte [r10 + rax], r11b
    inc rax
    jmp .miw_loop
.miw_done:
    mov qword [rdi + 8], r9
    ret
.miw_err:
    mov rax, -1
    ret

mem_io_sync:
    xor eax, eax
    ret

mem_io_size:
    mov rax, qword [rdi + 8]
    ret

mem_io_truncate:
    // rdi=MemFile*, rsi=new_size
    cmp rsi, qword [rdi + 16]
    ja .mit_err
    mov qword [rdi + 8], rsi
    xor eax, eax
    ret
.mit_err:
    mov rax, -1
    ret

// ---- Helpers: stdout printing, string ops, xorshift64*, path join ----
print_cstr:
    // rdi=cstr
    push rdi
    xor edx, edx
.pc_len:
    cmp byte [rdi + rdx], 0
    je .pc_wr
    inc rdx
    jmp .pc_len
.pc_wr:
    pop rsi
    mov edi, sys.STDOUT
    call linux.write_all
    ret

print_u64:
    // rdi=val
    sub rsp, 32
    mov rdx, rdi
    mov rdi, rsp
    mov esi, 32
    call sfmt.u64_dec
    mov edi, sys.STDOUT
    mov rsi, rsp
    mov rdx, rax
    call linux.write_all
    add rsp, 32
    ret

cstr_eq:
    // rdi=a, rsi=b -> rax=1 if equal else 0
    xor ecx, ecx
.ceq_loop:
    mov al, byte [rdi + rcx]
    cmp al, byte [rsi + rcx]
    jne .ceq_no
    test al, al
    jz .ceq_yes
    inc rcx
    jmp .ceq_loop
.ceq_yes:
    mov eax, 1
    ret
.ceq_no:
    xor eax, eax
    ret

join_path:
    // rdi=dst, rsi=dir, rdx=suffix
    xor ecx, ecx
.jp_d:
    mov al, byte [rsi + rcx]
    test al, al
    jz .jp_s
    mov byte [rdi + rcx], al
    inc rcx
    jmp .jp_d
.jp_s:
    xor r8d, r8d
.jp_s2:
    mov al, byte [rdx + r8]
    mov byte [rdi + rcx], al
    test al, al
    jz .jp_done
    inc rcx
    inc r8
    jmp .jp_s2
.jp_done:
    ret

// Deterministic xorshift64* PRNG: rdi=u64* state -> rax=next_u64
rng_next:
    mov rax, qword [rdi]
    mov rcx, rax
    shr rcx, 12
    xor rax, rcx
    mov rcx, rax
    shl rcx, 25
    xor rax, rcx
    mov rcx, rax
    shr rcx, 27
    xor rax, rcx
    mov qword [rdi], rax
    mov rcx, 0x2545f4914f6cdd1d
    imul rax, rcx
    ret

// Synthetic event generator: gen_event(rdi=KtrEvent* out, rsi=u64 seq, rdx=u64* tick_state, rcx=u64* rng_state)
gen_event:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                    // out
    mov r12, rsi                    // seq
    mov r13, rdx                    // &tick
    mov r14, rcx                    // &rng

    mov rdi, r14
    call rng_next
    mov r8, rax                     // r1

    mov rdi, r14
    call rng_next
    mov r9, rax                     // r2

    // Advance tick monotonically by (1 + (r1 & 7))
    mov rax, r8
    and eax, 7
    inc eax
    add qword [r13], rax
    mov r10, qword [r13]

    // Choose kind: mostly CPU_INSN(1), BRANCH(2), MEM_ACCESS(3), occasional SYSCALL(4), SIGNAL(5), LOSS(16)
    mov rax, r8
    shr rax, 4
    and eax, 31
    cmp eax, 16
    jb .ge_insn
    cmp eax, 22
    jb .ge_branch
    cmp eax, 29
    jb .ge_mem
    cmp eax, 30
    je .ge_sys
    // rare EVT_LOSS
    mov word [rbx + ev.KtrEvent.kind], ev.EVT_LOSS
    mov word [rbx + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
    jmp .ge_common
.ge_insn:
    mov word [rbx + ev.KtrEvent.kind], ev.EVT_CPU_INSN
    mov word [rbx + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_RETIRED
    jmp .ge_common
.ge_branch:
    mov word [rbx + ev.KtrEvent.kind], ev.EVT_BRANCH
    mov word [rbx + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_RETIRED
    jmp .ge_common
.ge_mem:
    mov word [rbx + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
    mov ax, ev.EVID_OBSERVED | ev.EVID_COMPLETED
    test r8, 0x200
    jz .ge_mem_rd
    or ax, ev.EVID_MEM_WRITE
.ge_mem_rd:
    mov word [rbx + ev.KtrEvent.evidence_flags], ax
    jmp .ge_common
.ge_sys:
    mov word [rbx + ev.KtrEvent.kind], ev.EVT_SYSCALL
    mov word [rbx + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED

.ge_common:
    mov dword [rbx + ev.KtrEvent.source_id], 1
    mov qword [rbx + ev.KtrEvent.source_seq], r12
    mov qword [rbx + ev.KtrEvent.local_tick], r10
    // actor_id in 1..4
    mov eax, r8d
    shr eax, 12
    and eax, 3
    inc eax
    mov dword [rbx + ev.KtrEvent.actor_id], eax
    mov dword [rbx + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT

    // pc in 0x400000 .. 0x41ffff (32 code pages)
    mov rax, r8
    shr rax, 16
    and eax, 0x1fffc
    add rax, 0x400000
    mov qword [rbx + ev.KtrEvent.pc], rax

    // addr in 0x70000000 .. 0x7001ffff (32 data pages, 8-byte aligned)
    mov rax, r9
    and eax, 0x1fff8
    add rax, 0x70000000
    mov qword [rbx + ev.KtrEvent.addr], rax

    // value: varied u64 in [0..65535]
    mov rax, r9
    shr rax, 20
    and eax, 0xffff
    mov qword [rbx + ev.KtrEvent.value], rax

    // aux: access size = 8
    mov qword [rbx + ev.KtrEvent.aux], 8

    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// fail_exit(rdi=test_id, rsi=code)
fail_exit:
    push rsi
    push rdi
    lea rdi, [rel s_fail_pre]
    call print_cstr
    pop rdi
    call print_u64
    lea rdi, [rel s_fail_code]
    call print_cstr
    pop rdi
    call print_u64
    lea rdi, [rel s_nl]
    call print_cstr
    mov edi, 1
    call linux.exit

// Compare two Linux files byte-for-byte: cmp_files(rdi=path_a, rsi=path_b, rdx=buf_a, rcx=buf_b, r8=cap) -> rax=1 if identical else 0
cmp_files:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov r12, rdx                    // buf_a
    mov r13, rcx                    // buf_b
    mov r14, r8                     // cap
    mov rbx, rsi                    // path_b

    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .cf_no
    mov qword [rsp + 0], rax        // fd_a
    mov qword [rsp + 8], 0

    mov rdi, rbx
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .cf_close_a_no
    mov qword [rsp + 16], rax       // fd_b
    mov qword [rsp + 24], 0

    lea rdi, [rsp + 0]
    call lio.ktr_linux_size
    mov r15, rax                    // size_a
    lea rdi, [rsp + 16]
    call lio.ktr_linux_size
    cmp rax, r15
    jne .cf_close_both_no
    cmp r15, r14
    ja .cf_close_both_no

    lea rdi, [rsp + 0]
    xor esi, esi
    mov rdx, r12
    mov rcx, r15
    call lio.ktr_linux_read_at
    cmp rax, r15
    jne .cf_close_both_no

    lea rdi, [rsp + 16]
    xor esi, esi
    mov rdx, r13
    mov rcx, r15
    call lio.ktr_linux_read_at
    cmp rax, r15
    jne .cf_close_both_no

    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    call mem.eq
    push rax
    mov rdi, qword [rsp + 8]
    call lio.ktr_linux_close
    mov rdi, qword [rsp + 24]
    call lio.ktr_linux_close
    pop rax
    jmp .cf_ret

.cf_close_both_no:
    mov rdi, qword [rsp + 16]
    call lio.ktr_linux_close
.cf_close_a_no:
    mov rdi, qword [rsp + 0]
    call lio.ktr_linux_close
.cf_no:
    xor eax, eax
.cf_ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// Simple insertion sort on u64[n] for p50/p99 latency calculation: sort_u64(rdi=arr, rsi=n)
sort_u64:
    mov ecx, 1
.su_outer:
    cmp rcx, rsi
    jae .su_done
    mov rax, qword [rdi + rcx * 8]
    mov rdx, rcx
.su_inner:
    test rdx, rdx
    jz .su_ins
    mov r8, qword [rdi + rdx * 8 - 8]
    cmp r8, rax
    jbe .su_ins
    mov qword [rdi + rdx * 8], r8
    dec rdx
    jmp .su_inner
.su_ins:
    mov qword [rdi + rdx * 8], rax
    inc rcx
    jmp .su_outer
.su_done:
    ret

// ============================================================================
// TEST 1: CRC32C SW vs HW + standard vector + incremental
// ============================================================================
test_crc:
    push rbx
    push r12
    push r13
    sub rsp, 272

    // Standard iSCSI vector "123456789" -> 0xE3069283
    xor edi, edi
    lea rsi, [rel s_crc_vec]
    mov edx, 9
    call crc.crc32c_sw
    cmp eax, 0xe3069283
    jne .tc_fail1

    xor edi, edi
    lea rsi, [rel s_crc_vec]
    mov edx, 9
    call crc.crc32c
    cmp eax, 0xe3069283
    jne .tc_fail2

    // Incremental check: crc("1234") then crc("56789")
    xor edi, edi
    lea rsi, [rel s_crc_vec]
    mov edx, 4
    call crc.crc32c_sw
    mov edi, eax
    lea rsi, [rel s_crc_vec + 4]
    mov edx, 5
    call crc.crc32c_sw
    cmp eax, 0xe3069283
    jne .tc_fail3

    // Fill 256-byte buffer with deterministic pattern and compare SW vs HW for all lengths 0..256
    xor ecx, ecx
.tc_fill:
    cmp ecx, 256
    jae .tc_cmp
    mov eax, ecx
    imul eax, eax, 37
    xor eax, 0xa5
    mov byte [rsp + rcx], al
    inc ecx
    jmp .tc_fill

.tc_cmp:
    call crc.crc32c_has_hw
    test eax, eax
    jz .tc_ok
    xor ebx, ebx
.tc_len_loop:
    cmp ebx, 257
    jae .tc_ok
    xor edi, edi
    mov rsi, rsp
    mov rdx, rbx
    call crc.crc32c_sw
    mov r12d, eax
    xor edi, edi
    mov rsi, rsp
    mov rdx, rbx
    call crc.crc32c_hw
    cmp eax, r12d
    jne .tc_fail4
    inc ebx
    jmp .tc_len_loop

.tc_ok:
    lea rdi, [rel s_pass_crc]
    call print_cstr
    add rsp, 272
    pop r13
    pop r12
    pop rbx
    ret
.tc_fail1:
    mov edi, 1
    mov esi, eax
    call fail_exit
.tc_fail2:
    mov edi, 12
    mov esi, eax
    call fail_exit
.tc_fail3:
    mov edi, 13
    mov esi, eax
    call fail_exit
.tc_fail4:
    mov edi, 14
    mov esi, ebx
    call fail_exit

// ============================================================================
// TEST 2: All 4 codecs round-trip exactness
// ============================================================================
test_codecs:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov qword [rsp + 0], 1000       // tick
    mov rax, 0x123456789abcdef1
    mov qword [rsp + 8], rax        // rng

    // Generate 512 events into g_ev_a
    mov r12, qword [rel g_ev_a]
    xor ebx, ebx
.tco_gen:
    cmp ebx, 512
    jae .tco_modes
    mov rdi, rbx
    shl rdi, 6
    add rdi, r12
    mov rsi, rbx
    lea rdx, [rsp + 0]
    lea rcx, [rsp + 8]
    call gen_event
    inc ebx
    jmp .tco_gen

.tco_modes:
    xor ebx, ebx                    // codec_mode = 0..4
.tco_loop:
    cmp ebx, 5
    jae .tco_ok

    mov rdi, qword [rel g_ev_a]
    mov esi, 512
    mov edx, ebx
    mov rcx, qword [rel g_enc_buf]
    mov r8d, 1048576
    call codecs.columns_encode
    test rax, rax
    jle .tco_fail_enc
    mov r13, rax                    // stored_bytes

    // Zero g_ev_b before decode
    mov rdi, qword [rel g_ev_b]
    mov esi, 512 * 64
    call mem.zero

    mov rdi, qword [rel g_enc_buf]
    mov rsi, r13
    mov edx, ebx
    mov ecx, 1                      // source_id
    mov r8, qword [rel g_ev_b]
    mov r9d, 512
    call codecs.columns_decode
    cmp rax, 512
    jne .tco_fail_dec

    // Compare g_ev_a and g_ev_b byte-for-byte
    mov rdi, qword [rel g_ev_a]
    mov rsi, qword [rel g_ev_b]
    mov edx, 512 * 64
    call mem.eq
    test eax, eax
    jz .tco_fail_eq

    inc ebx
    jmp .tco_loop

.tco_ok:
    // Also verify v1.0 backward compatibility (flags=0, skip_count=0 -> v1.0 decode path)
    mov rdi, qword [rel g_ev_a]
    mov esi, 64
    mov edx, fmt.KTR_CODEC_COLUMNAR
    mov rcx, qword [rel g_enc_buf]
    mov r8d, 1048576
    call codecs.columns_encode
    test rax, rax
    jle .tco_fail_enc
    mov r13, rax
    mov rdi, qword [rel g_enc_buf]
    mov dword [rdi + fmt.KtrColBatchHdr.flags], 0
    mov dword [rdi + fmt.KtrColBatchHdr.skip_count], 0
    mov rdi, qword [rel g_ev_b]
    mov esi, 64 * 64
    call mem.zero
    mov rdi, qword [rel g_enc_buf]
    mov rsi, r13
    mov edx, fmt.KTR_CODEC_COLUMNAR
    mov ecx, 1
    mov r8, qword [rel g_ev_b]
    mov r9d, 64
    call codecs.columns_decode
    cmp rax, 64
    jne .tco_fail_dec
    mov rdi, qword [rel g_ev_a]
    mov rsi, qword [rel g_ev_b]
    mov edx, 64 * 64
    call mem.eq
    test eax, eax
    jz .tco_fail_eq

    lea rdi, [rel s_pass_codecs]
    call print_cstr

    // ---- LZ4 fuzzed round-trip (256 deterministic cases + determinism + malformed) ----
    mov rax, 0x51a7f00dcafe1234
    mov qword [rsp + 0], rax
    xor ebx, ebx
.tlz_loop:
    cmp ebx, 256
    jae .tlz_malformed
    // Pick length: first 8 cases test edge sizes 0,1,4,5,11,12,13,64; rest 1..4096
    test ebx, ebx
    jz .tlz_len0
    cmp ebx, 1
    je .tlz_len1
    cmp ebx, 2
    je .tlz_len4
    cmp ebx, 3
    je .tlz_len5
    cmp ebx, 4
    je .tlz_len11
    cmp ebx, 5
    je .tlz_len12
    lea rdi, [rsp + 0]
    call rng_next
    and eax, 4095
    inc eax
    mov r12, rax
    jmp .tlz_fill
.tlz_len0:  xor r12d, r12d
    jmp .tlz_fill
.tlz_len1:  mov r12d, 1
    jmp .tlz_fill
.tlz_len4:  mov r12d, 4
    jmp .tlz_fill
.tlz_len5:  mov r12d, 5
    jmp .tlz_fill
.tlz_len11: mov r12d, 11
    jmp .tlz_fill
.tlz_len12: mov r12d, 12
.tlz_fill:
    // Fill g_ev_a[0..r12) using pattern mode = ebx & 3 (0=runs, 1=repeating 16B, 2=sparse, 3=random)
    mov rdi, qword [rel g_ev_a]
    xor ecx, ecx
.tlz_flp:
    cmp rcx, r12
    jae .tlz_rt
    mov eax, ebx
    and eax, 3
    test eax, eax
    jz .tlz_p0
    cmp eax, 1
    je .tlz_p1
    cmp eax, 2
    je .tlz_p2
    push rcx
    push rdi
    lea rdi, [rsp + 16]
    call rng_next
    pop rdi
    pop rcx
    mov byte [rdi + rcx], al
    jmp .tlz_fnx
.tlz_p0:
    mov rax, rcx
    shr rax, 4
    mov byte [rdi + rcx], al
    jmp .tlz_fnx
.tlz_p1:
    mov rax, rcx
    and eax, 15
    xor eax, ebx
    mov byte [rdi + rcx], al
    jmp .tlz_fnx
.tlz_p2:
    xor eax, eax
    test cl, 7
    jnz .tlz_p2s
    mov eax, ecx
.tlz_p2s:
    mov byte [rdi + rcx], al
.tlz_fnx:
    inc rcx
    jmp .tlz_flp

.tlz_rt:
    // Compress #1 into g_enc_buf
    mov rdi, qword [rel g_ev_a]
    mov rsi, r12
    mov rdx, qword [rel g_enc_buf]
    mov ecx, 65536
    call lz4.lz4_compress_block
    test rax, rax
    js .tlz_fail1
    mov r13, rax

    // Compress #2 into g_enc_buf + 65536 and check determinism
    mov rdi, qword [rel g_ev_a]
    mov rsi, r12
    mov rdx, qword [rel g_enc_buf]
    add rdx, 65536
    mov ecx, 65536
    call lz4.lz4_compress_block
    cmp rax, r13
    jne .tlz_fail2
    test r13, r13
    jz .tlz_dec
    mov rdi, qword [rel g_enc_buf]
    mov rsi, rdi
    add rsi, 65536
    mov rdx, r13
    call mem.eq
    test eax, eax
    jz .tlz_fail2

.tlz_dec:
    mov rdi, qword [rel g_enc_buf]
    mov rsi, r13
    mov rdx, qword [rel g_ev_b]
    mov ecx, 65536
    call lz4.lz4_decompress_block
    cmp rax, r12
    jne .tlz_fail3
    test r12, r12
    jz .tlz_next
    mov rdi, qword [rel g_ev_a]
    mov rsi, qword [rel g_ev_b]
    mov rdx, r12
    call mem.eq
    test eax, eax
    jz .tlz_fail3

.tlz_next:
    inc ebx
    jmp .tlz_loop

.tlz_malformed:
    // Malformed 1: token=0x40 (4 literals) but only 2 bytes follow -> truncated
    mov rdi, qword [rel g_enc_buf]
    mov byte [rdi + 0], 0x40
    mov byte [rdi + 1], 0xaa
    mov byte [rdi + 2], 0xbb
    mov esi, 3
    mov rdx, qword [rel g_ev_b]
    mov ecx, 64
    call lz4.lz4_decompress_block
    test rax, rax
    jns .tlz_fail4

    // Malformed 2: zero match offset (token=0x10, 1 lit, off=0x0000) -> invalid
    mov rdi, qword [rel g_enc_buf]
    mov byte [rdi + 0], 0x10
    mov byte [rdi + 1], 0x41
    mov word [rdi + 2], 0
    mov esi, 4
    mov rdx, qword [rel g_ev_b]
    mov ecx, 64
    call lz4.lz4_decompress_block
    test rax, rax
    jns .tlz_fail4

    // Malformed 3: offset > produced (token=0x10, 1 lit, off=5) -> invalid
    mov rdi, qword [rel g_enc_buf]
    mov byte [rdi + 0], 0x10
    mov byte [rdi + 1], 0x41
    mov word [rdi + 2], 5
    mov esi, 4
    mov rdx, qword [rel g_ev_b]
    mov ecx, 64
    call lz4.lz4_decompress_block
    test rax, rax
    jns .tlz_fail4

    lea rdi, [rel s_pass_lz4]
    call print_cstr

    // ---- Benchmark COLUMNAR vs LZ4 on 4096 synthetic events (10 iterations) ----
    mov qword [rsp + 0], 1000
    mov rax, 0x13579bdf2468ace0
    mov qword [rsp + 8], rax

    xor ebx, ebx
.tlz_bgen:
    cmp ebx, 4096
    jae .tlz_bcol
    mov rdi, rbx
    shl rdi, 6
    add rdi, qword [rel g_ev_a]
    mov rsi, rbx
    lea rdx, [rsp + 0]
    lea rcx, [rsp + 8]
    call gen_event
    inc ebx
    jmp .tlz_bgen

.tlz_bcol:
    // Measure COLUMNAR encode (10x 4096 events = 2621440 raw bytes)
    call lio.ktr_linux_now_ns
    mov r12, rax
    xor ebx, ebx
.tlz_ce_lp:
    cmp ebx, 10
    jae .tlz_ce_dn
    mov rdi, qword [rel g_ev_a]
    mov esi, 4096
    mov edx, fmt.KTR_CODEC_COLUMNAR
    mov rcx, qword [rel g_enc_buf]
    mov r8d, 1048576
    call codecs.columns_encode
    mov r13, rax                    // col_bytes
    inc ebx
    jmp .tlz_ce_lp
.tlz_ce_dn:
    call lio.ktr_linux_now_ns
    sub rax, r12
    mov qword [rsp + 16], rax       // col_enc_ns

    // Measure COLUMNAR decode (10x)
    call lio.ktr_linux_now_ns
    mov r12, rax
    xor ebx, ebx
.tlz_cd_lp:
    cmp ebx, 10
    jae .tlz_cd_dn
    mov rdi, qword [rel g_enc_buf]
    mov rsi, r13
    mov edx, fmt.KTR_CODEC_COLUMNAR
    mov ecx, 1
    mov r8, qword [rel g_ev_b]
    mov r9d, 4096
    call codecs.columns_decode
    inc ebx
    jmp .tlz_cd_lp
.tlz_cd_dn:
    call lio.ktr_linux_now_ns
    sub rax, r12
    mov qword [rsp + 24], rax       // col_dec_ns

    // Print first half of [CODEC_CMP]
    lea rdi, [rel s_lz4_cmp]
    call print_cstr
    mov rdi, r13
    call print_u64

    // Measure LZ4 encode (10x)
    call lio.ktr_linux_now_ns
    mov r12, rax
    xor ebx, ebx
.tlz_le_lp:
    cmp ebx, 10
    jae .tlz_le_dn
    mov rdi, qword [rel g_ev_a]
    mov esi, 4096
    mov edx, fmt.KTR_CODEC_LZ4
    mov rcx, qword [rel g_enc_buf]
    mov r8d, 1048576
    call codecs.columns_encode
    mov r13, rax                    // lz4_bytes
    inc ebx
    jmp .tlz_le_lp
.tlz_le_dn:
    call lio.ktr_linux_now_ns
    sub rax, r12
    push rax                        // save lz4_enc_ns

    // Measure LZ4 decode (10x)
    call lio.ktr_linux_now_ns
    mov r12, rax
    xor ebx, ebx
.tlz_ld_lp:
    cmp ebx, 10
    jae .tlz_ld_dn
    mov rdi, qword [rel g_enc_buf]
    mov rsi, r13
    mov edx, fmt.KTR_CODEC_LZ4
    mov ecx, 1
    mov r8, qword [rel g_ev_b]
    mov r9d, 4096
    call codecs.columns_decode
    inc ebx
    jmp .tlz_ld_lp
.tlz_ld_dn:
    call lio.ktr_linux_now_ns
    sub rax, r12
    mov r12, rax                    // lz4_dec_ns

    lea rdi, [rel s_lz4_b]
    call print_cstr
    mov rdi, r13
    call print_u64

    // MB/s = (2621440 * 1000) / ns
    lea rdi, [rel s_lz4_ce]
    call print_cstr
    mov eax, 2621440000
    xor edx, edx
    mov rcx, qword [rsp + 24]       // +8 for pushed lz4_enc_ns -> [rsp+16+8]
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_lz4_cd]
    call print_cstr
    mov eax, 2621440000
    xor edx, edx
    mov rcx, qword [rsp + 32]       // [rsp+24+8]
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_lz4_le]
    call print_cstr
    pop rcx                         // lz4_enc_ns
    mov eax, 2621440000
    xor edx, edx
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_lz4_ld]
    call print_cstr
    mov eax, 2621440000
    xor edx, edx
    div r12
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_nl]
    call print_cstr

    // Regression: high-entropy 64-bit values & alternating RLE fields in v1.2 KTR_CODEC_COLUMNAR
    // must cleanly trigger per-block RAW fallback when uleb128_encode returns KTR_ERR_BUF_SMALL (-6).
    mov r12, qword [rel g_ev_a]
    mov r13, 0x123456789ABCDEF1
    xor ebx, ebx
.tco_hi_gen:
    cmp ebx, 256
    jae .tco_hi_enc
    mov rax, r13
    mov rcx, rax
    shr rcx, 12
    xor rax, rcx
    mov rcx, rax
    shl rcx, 25
    xor rax, rcx
    mov rcx, rax
    shr rcx, 27
    xor rax, rcx
    mov r13, rax
    mov rdi, rbx
    shl rdi, 6
    add rdi, r12
    mov edx, ebx
    and edx, 1
    inc edx
    mov word  [rdi + ev.KtrEvent.kind], dx
    mov word  [rdi + ev.KtrEvent.evidence_flags], dx
    mov dword [rdi + ev.KtrEvent.source_id], 1
    mov qword [rdi + ev.KtrEvent.source_seq], rbx
    mov qword [rdi + ev.KtrEvent.local_tick], rbx
    mov dword [rdi + ev.KtrEvent.actor_id], edx
    mov dword [rdi + ev.KtrEvent.addr_space_id], edx
    mov qword [rdi + ev.KtrEvent.pc], rax
    mov qword [rdi + ev.KtrEvent.addr], rax
    mov qword [rdi + ev.KtrEvent.value], rax
    mov qword [rdi + ev.KtrEvent.aux], rax
    inc ebx
    jmp .tco_hi_gen
.tco_hi_enc:
    mov rdi, qword [rel g_ev_a]
    mov esi, 256
    mov edx, fmt.KTR_CODEC_COLUMNAR
    mov rcx, qword [rel g_enc_buf]
    mov r8d, 1048576
    call codecs.columns_encode
    test rax, rax
    js .tco_fail_enc
    mov r13, rax
    mov rdi, qword [rel g_enc_buf]
    mov rsi, r13
    mov edx, fmt.KTR_CODEC_COLUMNAR
    mov ecx, 1
    mov r8, qword [rel g_ev_b]
    mov r9d, 256
    call codecs.columns_decode
    cmp rax, 256
    jne .tco_fail_dec
    mov rdi, qword [rel g_ev_a]
    mov rsi, qword [rel g_ev_b]
    mov edx, 256 * ev.KtrEvent.SIZE
    call mem.eq
    test rax, rax
    jz .tco_fail_eq

    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret
.tlz_fail1:
    mov edi, 24
    mov esi, ebx
    call fail_exit
.tlz_fail2:
    mov edi, 25
    mov esi, ebx
    call fail_exit
.tlz_fail3:
    mov edi, 26
    mov esi, ebx
    call fail_exit
.tlz_fail4:
    mov edi, 27
    xor esi, esi
    call fail_exit
.tco_fail_enc:
    mov edi, 21
    mov esi, ebx
    call fail_exit
.tco_fail_dec:
    mov edi, 22
    mov esi, ebx
    call fail_exit
.tco_fail_eq:
    mov edi, 23
    mov esi, ebx
    call fail_exit

// ============================================================================
// TEST 3: Streaming write/read round-trip + metadata/loss/snapshot + determinism
// ============================================================================
// Helper: write deterministic 2000-event + metadata trace to path in rdi
write_sample_trace:
    push rbx
    push r12
    push r13
    sub rsp, 336
    // [rsp+0..127]   = KtrWriter
    // [rsp+128..191] = KtrWriterCfg
    // [rsp+192..207] = KtrLinuxFile
    // [rsp+208..271] = KtrEvent / metadata scratch
    // [rsp+272]      = tick
    // [rsp+280]      = rng

    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .wst_err
    mov qword [rsp + 192 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 192 + lio.KtrLinuxFile.write_pos], 0

    lea rax, [rel lio.ktr_linux_io_vtable]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [rsp + 192]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_ctx], rax
    mov rax, qword [rel g_ev_b]
    mov qword [rsp + 128 + wr.KtrWriterCfg.ev_buf], rax
    mov rax, qword [rel g_enc_buf]
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_cap], 1048576
    mov rax, 0xdeadbeefcafebabe
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_lo], rax

    mov rax, 0x0123456789abcdef
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_hi], rax

    mov dword [rsp + 128 + wr.KtrWriterCfg.ev_cap], 128
    mov dword [rsp + 128 + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

    lea rdi, [rsp + 0]
    lea rsi, [rsp + 128]
    call wr.ktr_writer_init
    test rax, rax
    js .wst_err

    // Write a KtrClockCal metadata chunk
    lea rdi, [rsp + 208]
    mov esi, 64
    call mem.zero
    mov dword [rsp + 208 + ev.KtrClockCal.clock_a], 1
    mov qword [rsp + 208 + ev.KtrClockCal.tick_a], 1000
    mov dword [rsp + 208 + ev.KtrClockCal.clock_b], 2
    mov qword [rsp + 208 + ev.KtrClockCal.tick_b_min], 50000
    mov qword [rsp + 208 + ev.KtrClockCal.tick_b_max], 50020
    lea rdi, [rsp + 0]
    mov esi, fmt.KTR_CHUNK_CLOCK_CAL
    mov edx, 1
    lea rcx, [rsp + 208]
    mov r8d, ev.KtrClockCal.SIZE
    call wr.ktr_writer_write_meta
    test rax, rax
    js .wst_err

    // Write a KtrLossRecord with LOSS_COUNT_UNKNOWN
    lea rdi, [rsp + 208]
    mov esi, 48
    call mem.zero
    mov dword [rsp + 208 + ev.KtrLossRecord.source_id], 1
    mov dword [rsp + 208 + ev.KtrLossRecord.reason_code], ev.LOSS_REASON_RING_FULL
    mov qword [rsp + 208 + ev.KtrLossRecord.first_lost_seq], 0
    mov rax, ev.LOSS_COUNT_UNKNOWN
    mov qword [rsp + 208 + ev.KtrLossRecord.lost_count], rax
    lea rdi, [rsp + 0]
    mov esi, fmt.KTR_CHUNK_LOSS
    mov edx, 1
    lea rcx, [rsp + 208]
    mov r8d, ev.KtrLossRecord.SIZE
    call wr.ktr_writer_write_meta
    test rax, rax
    js .wst_err

    // Write 2000 deterministic events
    mov qword [rsp + 272], 1000
    mov rax, 0xdeadbeefcafebabe
    mov qword [rsp + 280], rax

    xor ebx, ebx
.wst_ev:
    cmp ebx, 2000
    jae .wst_snap
    lea rdi, [rsp + 208]
    mov rsi, rbx
    lea rdx, [rsp + 272]
    lea rcx, [rsp + 280]
    call gen_event
    lea rdi, [rsp + 0]
    lea rsi, [rsp + 208]
    call wr.ktr_writer_append_event
    test rax, rax
    js .wst_err
    inc ebx
    jmp .wst_ev

.wst_snap:
    // Write a KtrSnapshotRegHdr chunk
    lea rdi, [rsp + 208]
    mov esi, 40
    call mem.zero
    mov dword [rsp + 208 + ev.KtrSnapshotRegHdr.actor_id], 1
    mov dword [rsp + 208 + ev.KtrSnapshotRegHdr.isa_id], 1
    mov dword [rsp + 208 + ev.KtrSnapshotRegHdr.source_id], 1
    mov qword [rsp + 208 + ev.KtrSnapshotRegHdr.source_seq], 1999
    lea rdi, [rsp + 0]
    mov esi, fmt.KTR_CHUNK_REG_IMAGE
    mov edx, 1
    lea rcx, [rsp + 208]
    mov r8d, ev.KtrSnapshotRegHdr.SIZE
    call wr.ktr_writer_write_meta
    test rax, rax
    js .wst_err

    lea rdi, [rsp + 0]
    call wr.ktr_writer_finish
    test rax, rax
    js .wst_err

    mov rdi, qword [rsp + 192 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    xor eax, eax
    jmp .wst_ret
.wst_err:
    mov rax, -1
.wst_ret:
    add rsp, 336
    pop r13
    pop r12
    pop rbx
    ret

test_roundtrip_and_determinism:
    push rbx
    push r12
    push r13
    sub rsp, 320
    // [rsp+0..95]   = KtrReader
    // [rsp+96..191] = KtrChunkHeader
    // [rsp+192..207]= KtrLinuxFile
    // [rsp+208..271]= expected KtrEvent
    // [rsp+272]     = tick
    // [rsp+280]     = rng

    lea rdi, [rel g_path_a]
    mov rsi, qword [rel g_dir_ptr]
    lea rdx, [rel s_ktr_a]
    call join_path

    lea rdi, [rel g_path_b]
    mov rsi, qword [rel g_dir_ptr]
    lea rdx, [rel s_ktr_b]
    call join_path

    lea rdi, [rel g_path_a]
    call write_sample_trace
    test rax, rax
    js .trt_fail1

    lea rdi, [rel g_path_b]
    call write_sample_trace
    test rax, rax
    js .trt_fail2

    // Assert byte-for-byte determinism between trace_a and trace_b
    lea rdi, [rel g_path_a]
    lea rsi, [rel g_path_b]
    mov rdx, qword [rel g_work_buf]
    mov rcx, qword [rel g_work_buf]
    add rcx, 1048576
    mov r8d, 1048576
    call cmp_files
    test eax, eax
    jz .trt_fail3

    // Open trace_a and verify every single event matches fresh deterministic generation
    lea rdi, [rel g_path_a]
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .trt_fail4
    mov qword [rsp + 192 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 192 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 192]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    test rax, rax
    js .trt_fail5

    mov qword [rsp + 272], 1000
    mov rax, 0xdeadbeefcafebabe
    mov qword [rsp + 280], rax

    xor ebx, ebx                    // verified event count
    xor r12d, r12d                  // meta chunk count
.trt_next:
    lea rdi, [rsp + 0]
    lea rsi, [rsp + 96]
    mov rdx, qword [rel g_ev_a]
    mov ecx, 128
    call rdr.ktr_reader_next_chunk
    cmp rax, fmt.KTR_ERR_EOF
    je .trt_eof
    test rax, rax
    js .trt_fail6

    cmp word [rsp + 96 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_EVENT_COLUMNS
    jne .trt_meta
    mov r13, rax                    // decoded count
    xor ecx, ecx
.trt_cmp_ev:
    cmp rcx, r13
    jae .trt_next
    push rcx
    lea rdi, [rsp + 216]            // rsp+208 + 8 pushed
    mov rsi, rbx
    lea rdx, [rsp + 280]
    lea rcx, [rsp + 288]
    call gen_event
    pop rcx
    mov rdi, rcx
    shl rdi, 6
    add rdi, qword [rel g_ev_a]
    lea rsi, [rsp + 208]
    mov edx, 64
    push rcx
    call mem.eq
    pop rcx
    test eax, eax
    jz .trt_fail7
    inc rbx
    inc rcx
    jmp .trt_cmp_ev

.trt_meta:
    inc r12
    jmp .trt_next

.trt_eof:
    mov rdi, qword [rsp + 192 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    cmp rbx, 2000
    jne .trt_fail8
    cmp r12, 3
    jne .trt_fail9

    lea rdi, [rel s_pass_rt]
    call print_cstr
    add rsp, 320
    pop r13
    pop r12
    pop rbx
    ret
.trt_fail1: mov edi, 31
    mov esi, eax
    call fail_exit
.trt_fail2: mov edi, 32
    mov esi, eax
    call fail_exit
.trt_fail3: mov edi, 33
    xor esi, esi
    call fail_exit
.trt_fail4: mov edi, 34
    mov esi, eax
    call fail_exit
.trt_fail5: mov edi, 35
    mov esi, eax
    call fail_exit
.trt_fail6: mov edi, 36
    mov esi, eax
    call fail_exit
.trt_fail7: mov edi, 37
    mov esi, ebx
    call fail_exit
.trt_fail8: mov edi, 38
    mov esi, ebx
    call fail_exit
.trt_fail9: mov edi, 39
    mov esi, r12d
    call fail_exit

// ============================================================================
// TEST 4: Torn tail recovery at EVERY byte offset of the last chunk
// ============================================================================
test_torn_tail:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 368
    // [rsp+0..127]   = KtrWriter
    // [rsp+128..191] = KtrWriterCfg
    // [rsp+192..215] = MemFile base (24B)
    // [rsp+216..239] = MemFile copy (24B)
    // [rsp+240..335] = KtrReader (96B)
    // [rsp+336]      = tick
    // [rsp+344]      = rng

    // Write 3 chunks x 32 events = 96 events into in-memory buffer (g_work_buf)
    mov rax, qword [rel g_work_buf]
    mov qword [rsp + 192 + 0], rax
    mov qword [rsp + 192 + 8], 0
    mov qword [rsp + 192 + 16], 262144

    lea rax, [rel mem_io_vtable]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [rsp + 192]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_ctx], rax
    mov rax, qword [rel g_ev_b]
    mov qword [rsp + 128 + wr.KtrWriterCfg.ev_buf], rax
    mov rax, qword [rel g_enc_buf]
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_cap], 1048576
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_lo], 0x1111
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_hi], 0x2222
    mov dword [rsp + 128 + wr.KtrWriterCfg.ev_cap], 32
    mov dword [rsp + 128 + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

    lea rdi, [rsp + 0]
    lea rsi, [rsp + 128]
    call wr.ktr_writer_init
    test rax, rax
    js .ttt_fail1

    mov qword [rsp + 336], 500
    mov rax, 0x5555555555555555
    mov qword [rsp + 344], rax

    xor ebx, ebx
    xor r12d, r12d                  // chunk2_start_off
.ttt_gen:
    cmp ebx, 96
    jae .ttt_gen_done
    cmp ebx, 64
    jne .ttt_ev
    // Record exact byte offset where chunk 2 begins
    mov r12, qword [rsp + 192 + 8]
.ttt_ev:
    mov rdi, qword [rel g_ev_a]
    mov rsi, rbx
    lea rdx, [rsp + 336]
    lea rcx, [rsp + 344]
    call gen_event
    lea rdi, [rsp + 0]
    mov rsi, qword [rel g_ev_a]
    call wr.ktr_writer_append_event
    test rax, rax
    js .ttt_fail1
    inc ebx
    jmp .ttt_gen

.ttt_gen_done:
    mov r13, qword [rsp + 192 + 8]  // full file size (3 complete chunks)
    // Verify full file has 3 valid chunks
    lea rdi, [rsp + 240]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 192]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    test rax, rax
    js .ttt_fail2
    lea rdi, [rsp + 240]
    xor esi, esi
    call rdr.ktr_reader_validate_and_recover
    cmp rax, 3
    jne .ttt_fail3
    cmp rdx, r13
    jne .ttt_fail3

    // Now test EVERY byte offset cut in [chunk2_start + 1 .. full_size - 1]
    lea r14, [r12 + 1]
    mov r15, qword [rel g_work_buf]
    add r15, 262144                 // copy buffer
.ttt_cut_loop:
    cmp r14, r13
    jae .ttt_ok

    // Copy base[0..r14) into copy buffer
    mov rdi, r15
    mov rsi, qword [rel g_work_buf]
    mov rdx, r14
    call mem.copy

    mov qword [rsp + 216 + 0], r15
    mov qword [rsp + 216 + 8], r14
    mov qword [rsp + 216 + 16], 262144

    lea rdi, [rsp + 240]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 216]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    test rax, rax
    js .ttt_fail4

    lea rdi, [rsp + 240]
    mov esi, 1                      // do_truncate = 1
    call rdr.ktr_reader_validate_and_recover
    cmp rax, 2
    jne .ttt_fail5
    cmp rdx, r12
    jne .ttt_fail6
    cmp qword [rsp + 216 + 8], r12  // truncated cleanly to chunk2_start!
    jne .ttt_fail7

    inc r14
    jmp .ttt_cut_loop

.ttt_ok:
    lea rdi, [rel s_pass_torn]
    call print_cstr
    add rsp, 368
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ttt_fail1: mov edi, 41
    mov esi, eax
    call fail_exit
.ttt_fail2: mov edi, 42
    mov esi, eax
    call fail_exit
.ttt_fail3: mov edi, 43
    mov esi, eax
    call fail_exit
.ttt_fail4: mov edi, 44
    mov esi, r14d
    call fail_exit
.ttt_fail5: mov edi, 45
    mov esi, r14d
    call fail_exit
.ttt_fail6: mov edi, 46
    mov esi, r14d
    call fail_exit
.ttt_fail7: mov edi, 47
    mov esi, r14d
    call fail_exit

// ============================================================================
// TEST 5: Malformed headers & corrupted chunk/payload/trailer rejected
// ============================================================================
test_malformed:
    push rbx
    push r12
    sub rsp, 144
    // [rsp+0..23]   = MemFile
    // [rsp+24..119] = KtrReader (96B)
    // g_work_buf still holds the valid 3-chunk file from test_torn_tail!

    // 1. Truncated file (<128B) -> KTR_ERR_TRUNCATED
    mov rax, qword [rel g_work_buf]
    add rax, 524288
    mov rbx, rax
    mov qword [rsp + 0], rbx
    mov qword [rsp + 8], 64
    mov qword [rsp + 16], 262144
    lea rdi, [rsp + 24]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 0]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    cmp rax, fmt.KTR_ERR_TRUNCATED
    jne .tm_fail1

    // Copy 512 bytes of valid trace to rbx
    mov rdi, rbx
    mov rsi, qword [rel g_work_buf]
    mov edx, 512
    call mem.copy
    mov qword [rsp + 8], 512

    // 2. Bad magic -> KTR_ERR_BAD_MAGIC
    xor byte [rbx + 0], 0xff
    lea rdi, [rsp + 24]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 0]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    cmp rax, fmt.KTR_ERR_BAD_MAGIC
    jne .tm_fail2
    xor byte [rbx + 0], 0xff

    // 3. Bad version -> KTR_ERR_BAD_VERSION
    mov word [rbx + fmt.KtrFileHeader.version_major], 99
    lea rdi, [rsp + 24]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 0]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    cmp rax, fmt.KTR_ERR_BAD_VERSION
    jne .tm_fail3
    mov word [rbx + fmt.KtrFileHeader.version_major], 1

    // 4. Corrupted header byte -> KTR_ERR_BAD_CRC
    xor byte [rbx + 24], 0x01
    lea rdi, [rsp + 24]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 0]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    cmp rax, fmt.KTR_ERR_BAD_CRC
    jne .tm_fail4
    xor byte [rbx + 24], 0x01

    // 5. Corrupted chunk header byte -> validate_chunk_at returns KTR_ERR_BAD_CRC
    mov rdi, rbx
    mov rsi, qword [rel g_work_buf]
    mov edx, 4096
    call mem.copy
    mov qword [rsp + 8], 4096
    xor byte [rbx + 128 + 16], 0x01
    lea rdi, [rsp + 24]
    lea rsi, [rel mem_io_vtable]
    lea rdx, [rsp + 0]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    test rax, rax
    js .tm_fail5
    lea rdi, [rsp + 24]
    mov esi, 128
    xor edx, edx
    call rdr.ktr_reader_validate_chunk_at
    cmp rax, fmt.KTR_ERR_BAD_CRC
    jne .tm_fail5

    // 6. Corrupted chunk payload byte -> KTR_ERR_BAD_CRC
    xor byte [rbx + 128 + 16], 0x01
    xor byte [rbx + 128 + 96 + 4], 0x80
    lea rdi, [rsp + 24]
    mov esi, 128
    xor edx, edx
    call rdr.ktr_reader_validate_chunk_at
    cmp rax, fmt.KTR_ERR_BAD_CRC
    jne .tm_fail6

    lea rdi, [rel s_pass_bad]
    call print_cstr
    add rsp, 144
    pop r12
    pop rbx
    ret
.tm_fail1: mov edi, 51
    mov esi, eax
    call fail_exit
.tm_fail2: mov edi, 52
    mov esi, eax
    call fail_exit
.tm_fail3: mov edi, 53
    mov esi, eax
    call fail_exit
.tm_fail4: mov edi, 54
    mov esi, eax
    call fail_exit
.tm_fail5: mov edi, 55
    mov esi, eax
    call fail_exit
.tm_fail6: mov edi, 56
    mov esi, eax
    call fail_exit

// ============================================================================
// TEST 6: KIDX determinism + LOD / seek / find / last_write vs brute-force
// ============================================================================
test_index_and_queries:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 512
    // [rsp+0..95]    = KtrReader (96B)
    // [rsp+96..199]  = KidxReader (104B)
    // [rsp+200..215] = KtrLinuxFile ktr (16B)
    // [rsp+216..231] = KtrLinuxFile idx (16B)
    // [rsp+232..247] = KidxPos (16B)
    // [rsp+248..311] = KidxQuery (64B)
    // [rsp+312..343] = KidxLastWriteReq (32B)
    // [rsp+344..407] = out_event (64B)
    // [rsp+408]      = tick
    // [rsp+416]      = rng

    // Build paths for idx_a and idx_b
    lea rdi, [rel g_path_c]
    mov rsi, qword [rel g_dir_ptr]
    lea rdx, [rel s_idx_a]
    call join_path

    lea rdi, [rel g_path_d]
    mov rsi, qword [rel g_dir_ptr]
    lea rdx, [rel s_idx_b]
    call join_path

    // Open trace_a.ktr (2000 events + 3 metadata chunks from test 3)
    lea rdi, [rel g_path_a]
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .ti_fail1
    mov qword [rsp + 200 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 200 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 200]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 1048576
    call rdr.ktr_reader_open
    test rax, rax
    js .ti_fail1

    // Build idx_a.kidx
    lea rdi, [rel g_path_c]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .ti_fail2
    mov qword [rsp + 216 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 216 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 216]
    mov rcx, qword [rel g_work_buf]
    mov r8d, 16777216
    mov r9, qword [rel g_ev_b]
    call idx.kidx_build
    test rax, rax
    js .ti_fail2
    mov rdi, qword [rsp + 216 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    // Build idx_b.kidx (second build to verify determinism)
    lea rdi, [rel g_path_d]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .ti_fail3
    mov qword [rsp + 216 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 216 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 0]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 216]
    mov rcx, qword [rel g_work_buf]
    mov r8d, 16777216
    mov r9, qword [rel g_ev_b]
    call idx.kidx_build
    test rax, rax
    js .ti_fail3
    mov rdi, qword [rsp + 216 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    // Assert idx_a.kidx == idx_b.kidx byte-for-byte
    lea rdi, [rel g_path_c]
    lea rsi, [rel g_path_d]
    mov rdx, qword [rel g_work_buf]
    mov rcx, qword [rel g_work_buf]
    add rcx, 4194304
    mov r8d, 4194304
    call cmp_files
    test eax, eax
    jz .ti_fail4

    // Open idx_a.kidx into g_idx_mem
    lea rdi, [rel g_path_c]
    xor esi, esi
    call lio.ktr_linux_open
    test rax, rax
    js .ti_fail5
    mov qword [rsp + 216 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 216 + lio.KtrLinuxFile.write_pos], 0

    lea rdi, [rsp + 96]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 216]
    mov rcx, qword [rel g_idx_mem]
    mov r8d, 16777216
    call idx.kidx_open
    test rax, rax
    js .ti_fail5
    mov rdi, qword [rsp + 216 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    // Generate the exact 2000 reference events into g_ev_a for brute-force oracle comparisons
    mov qword [rsp + 408], 1000
    mov rax, 0xdeadbeefcafebabe
    mov qword [rsp + 416], rax

    xor ebx, ebx
.ti_gen_ref:
    cmp ebx, 2000
    jae .ti_check_lod
    mov rdi, rbx
    shl rdi, 6
    add rdi, qword [rel g_ev_a]
    mov rsi, rbx
    lea rdx, [rsp + 408]
    lea rcx, [rsp + 416]
    call gen_event
    inc ebx
    jmp .ti_gen_ref

    // ---- Oracle 1: LOD correctness vs brute force ----
.ti_check_lod:
    // Query [tick_min, tick_max+1) at width_px = 64 into g_work_buf
    mov r12, qword [rsp + 96 + idx.KidxReader.tick_min]
    mov r13, qword [rsp + 96 + idx.KidxReader.tick_max]
    inc r13
    lea rdi, [rsp + 96]
    mov rsi, r12
    mov rdx, r13
    mov ecx, 64
    mov r8, qword [rel g_work_buf]
    call idx.kidx_lod_query
    test rax, rax
    jle .ti_fail6

    // Sum total_count, loss_count, min_val, max_val across all 64 returned buckets
    mov r8, qword [rel g_work_buf]
    xor r9d, r9d                    // sum_total
    xor r10d, r10d                  // sum_loss
    mov r14, -1                     // lod_min
    xor r15d, r15d                  // lod_max
    xor ecx, ecx
.ti_sum_lod:
    cmp ecx, 64
    jae .ti_bf_lod
    mov rax, rcx
    shl rax, 6
    add r9, qword [r8 + rax + fmt.KidxLodBucket.total_count]
    mov edx, dword [r8 + rax + fmt.KidxLodBucket.loss_count]
    add r10, rdx
    mov rdx, qword [r8 + rax + fmt.KidxLodBucket.min_val]
    cmp rdx, r14
    cmovb r14, rdx
    mov rdx, qword [r8 + rax + fmt.KidxLodBucket.max_val]
    cmp rdx, r15
    cmova r15, rdx
    inc ecx
    jmp .ti_sum_lod

.ti_bf_lod:
    // Brute-force over g_ev_a[0..2000)
    mov r8, qword [rel g_ev_a]
    xor ebx, ebx                    // bf_loss
    mov rbp, -1                     // bf_min
    xor r11d, r11d                  // bf_max
    xor ecx, ecx
.ti_bf_loop:
    cmp ecx, 2000
    jae .ti_bf_cmp
    mov rax, rcx
    shl rax, 6
    cmp word [r8 + rax + ev.KtrEvent.kind], ev.EVT_LOSS
    jne .ti_bf_mm
    inc rbx
.ti_bf_mm:
    mov rdx, qword [r8 + rax + ev.KtrEvent.value]
    cmp rdx, rbp
    cmovb rbp, rdx
    cmp rdx, r11
    cmova r11, rdx
    inc ecx
    jmp .ti_bf_loop
.ti_bf_cmp:
    cmp r9, 2000
    jne .ti_fail6
    cmp r10, rbx
    jne .ti_fail6
    cmp r14, rbp
    jne .ti_fail6
    cmp r15, r11
    jne .ti_fail6

    // ---- Oracle 2: seek_time and seek_pos vs brute force ----
    xor ebx, ebx                    // probe i = 0..15 (seq = i * 123)
.ti_seek_loop:
    cmp ebx, 16
    jae .ti_check_find
    mov r12, rbx
    imul r12, r12, 123              // target_seq
    mov rax, r12
    shl rax, 6
    add rax, qword [rel g_ev_a]
    mov r13, qword [rax + ev.KtrEvent.local_tick]   // target_tick

    // seek_pos
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 0]
    mov edx, 1
    mov rcx, r12
    mov r8, qword [rel g_ev_b]
    lea r9, [rsp + 232]
    call idx.kidx_seek_pos
    test rax, rax
    js .ti_fail7
    // Read returned chunk and verify g_ev_b[pos.ev_idx].source_seq == r12
    mov rax, qword [rsp + 232 + idx.KidxPos.chunk_id]
    shl rax, 6
    add rax, qword [rsp + 96 + idx.KidxReader.chunk_dir]
    lea rdi, [rsp + 0]
    mov rsi, qword [rax + fmt.KidxChunkEntry.file_offset]
    xor edx, edx
    mov rcx, qword [rel g_ev_b]
    mov r8d, 4096
    call rdr.ktr_reader_read_chunk_at
    test rax, rax
    jle .ti_fail7
    mov rax, qword [rsp + 232 + idx.KidxPos.ev_idx]
    shl rax, 6
    add rax, qword [rel g_ev_b]
    cmp qword [rax + ev.KtrEvent.source_seq], r12
    jne .ti_fail7

    // seek_time
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 0]
    mov edx, 1
    mov rcx, r13
    mov r8, qword [rel g_ev_b]
    lea r9, [rsp + 232]
    call idx.kidx_seek_time
    test rax, rax
    js .ti_fail8
    mov rax, qword [rsp + 232 + idx.KidxPos.chunk_id]
    shl rax, 6
    add rax, qword [rsp + 96 + idx.KidxReader.chunk_dir]
    lea rdi, [rsp + 0]
    mov rsi, qword [rax + fmt.KidxChunkEntry.file_offset]
    xor edx, edx
    mov rcx, qword [rel g_ev_b]
    mov r8d, 4096
    call rdr.ktr_reader_read_chunk_at
    test rax, rax
    jle .ti_fail8
    mov rax, qword [rsp + 232 + idx.KidxPos.ev_idx]
    shl rax, 6
    add rax, qword [rel g_ev_b]
    cmp qword [rax + ev.KtrEvent.local_tick], r13
    jne .ti_fail8

    inc ebx
    jmp .ti_seek_loop

    // ---- Oracle 3: find_next & find_prev vs brute force ----
.ti_check_find:
    // Find first EVT_SYSCALL from (chunk=0, ev=0)
    lea rdi, [rsp + 248]
    mov esi, 64
    call mem.zero
    mov dword [rsp + 248 + idx.KidxQuery.kind_filter], ev.EVT_SYSCALL
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 248]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 344]
    lea r9, [rsp + 232]
    call idx.kidx_find_next
    test rax, rax
    js .ti_fail9

    // Brute-force first EVT_SYSCALL in g_ev_a[0..2000)
    mov r8, qword [rel g_ev_a]
    xor ecx, ecx
.ti_bf_fn:
    cmp ecx, 2000
    jae .ti_fail9
    mov rax, rcx
    shl rax, 6
    cmp word [r8 + rax + ev.KtrEvent.kind], ev.EVT_SYSCALL
    je .ti_bf_fn_chk
    inc ecx
    jmp .ti_bf_fn
.ti_bf_fn_chk:
    cmp qword [rsp + 344 + ev.KtrEvent.source_seq], rcx
    jne .ti_fail9

    // Find last EVT_SYSCALL using kidx_find_prev from (chunk=999, ev=999)
    mov qword [rsp + 248 + idx.KidxQuery.start_chunk], 999
    mov qword [rsp + 248 + idx.KidxQuery.start_ev], 999
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 248]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 344]
    lea r9, [rsp + 232]
    call idx.kidx_find_prev
    test rax, rax
    js .ti_fail10

    // Brute-force last EVT_SYSCALL in g_ev_a[1999..0]
    mov r8, qword [rel g_ev_a]
    mov ecx, 1999
.ti_bf_fp:
    mov rax, rcx
    shl rax, 6
    cmp word [r8 + rax + ev.KtrEvent.kind], ev.EVT_SYSCALL
    je .ti_bf_fp_chk
    test ecx, ecx
    jz .ti_fail10
    dec ecx
    jmp .ti_bf_fp
.ti_bf_fp_chk:
    cmp qword [rsp + 344 + ev.KtrEvent.source_seq], rcx
    jne .ti_fail10

    // ---- Oracle 4: last_write(addr) vs brute force ----
    // Pick 8 actual MEM_ACCESS write events from g_ev_a and query last_write for their exact addr
    mov r8, qword [rel g_ev_a]
    xor ebx, ebx                    // tested_count
    xor r12d, r12d                  // scan idx
.ti_lw_pick:
    cmp ebx, 8
    jae .ti_lw_miss
    cmp r12, 2000
    jae .ti_lw_miss
    mov rax, r12
    shl rax, 6
    cmp word [r8 + rax + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
    jne .ti_lw_next_pick
    test word [r8 + rax + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
    jz .ti_lw_next_pick

    mov r13, qword [r8 + rax + ev.KtrEvent.addr]    // target_addr
    // Brute-force latest write covering r13 across [0..2000)
    mov r14d, 1999
.ti_lw_bf:
    mov rax, r14
    shl rax, 6
    cmp word [r8 + rax + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
    jne .ti_lw_bf_dec
    test word [r8 + rax + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
    jz .ti_lw_bf_dec
    mov rcx, qword [r8 + rax + ev.KtrEvent.addr]
    cmp r13, rcx
    jb .ti_lw_bf_dec
    add rcx, 8
    cmp r13, rcx
    jb .ti_lw_bf_found
.ti_lw_bf_dec:
    test r14, r14
    jz .ti_fail11
    dec r14
    jmp .ti_lw_bf
.ti_lw_bf_found:
    // Query kidx_last_write with before_chunk = UINT64_MAX
    mov dword [rsp + 312 + idx.KidxLastWriteReq.addr_space], ev.ADDR_SPACE_CPU_VIRT
    mov dword [rsp + 312 + idx.KidxLastWriteReq.reserved], 0
    mov qword [rsp + 312 + idx.KidxLastWriteReq.target_addr], r13
    mov qword [rsp + 312 + idx.KidxLastWriteReq.before_chunk], -1
    mov qword [rsp + 312 + idx.KidxLastWriteReq.before_ev], -1
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 312]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 344]
    lea r9, [rsp + 232]
    call idx.kidx_last_write
    test rax, rax
    js .ti_fail11
    cmp qword [rsp + 344 + ev.KtrEvent.source_seq], r14
    jne .ti_fail11

    inc ebx
    mov r8, qword [rel g_ev_a]
.ti_lw_next_pick:
    add r12, 13
    jmp .ti_lw_pick

.ti_lw_miss:
    // Also verify non-existent address returns KTR_ERR_NOT_FOUND
    mov dword [rsp + 312 + idx.KidxLastWriteReq.addr_space], ev.ADDR_SPACE_CPU_VIRT
    mov eax, 0xdead0000
    mov qword [rsp + 312 + idx.KidxLastWriteReq.target_addr], rax

    mov qword [rsp + 312 + idx.KidxLastWriteReq.before_chunk], -1
    mov qword [rsp + 312 + idx.KidxLastWriteReq.before_ev], -1
    lea rdi, [rsp + 96]
    lea rsi, [rsp + 0]
    lea rdx, [rsp + 312]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 344]
    lea r9, [rsp + 232]
    call idx.kidx_last_write
    cmp rax, fmt.KTR_ERR_NOT_FOUND
    jne .ti_fail12

    mov rdi, qword [rsp + 200 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close

    lea rdi, [rel s_pass_idx]
    call print_cstr
    add rsp, 512
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
.ti_fail1:  mov edi, 61
    mov esi, eax
    call fail_exit
.ti_fail2:  mov edi, 62
    mov esi, eax
    call fail_exit
.ti_fail3:  mov edi, 63
    mov esi, eax
    call fail_exit
.ti_fail4:  mov edi, 64
    xor esi, esi
    call fail_exit
.ti_fail5:  mov edi, 65
    mov esi, eax
    call fail_exit
.ti_fail6:  mov edi, 66
    mov esi, eax
    call fail_exit
.ti_fail7:  mov edi, 67
    mov esi, ebx
    call fail_exit
.ti_fail8:  mov edi, 68
    mov esi, ebx
    call fail_exit
.ti_fail9:  mov edi, 69
    mov esi, eax
    call fail_exit
.ti_fail10: mov edi, 70
    mov esi, eax
    call fail_exit
.ti_fail11: mov edi, 71
    mov esi, ebx
    call fail_exit
.ti_fail12: mov edi, 72
    mov esi, eax
    call fail_exit

// ============================================================================
// SCALE TEST / BENCHMARK (default 1e6 events; --bench 1e8 events)
// ============================================================================
run_scale_bench:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 928
    // [rsp+0..127]   = KtrWriter
    // [rsp+128..191] = KtrWriterCfg
    // [rsp+192..287] = KtrReader (96B)
    // [rsp+288..391] = KidxReader (104B)
    // [rsp+392..407] = KtrLinuxFile ktr (16B)
    // [rsp+408..423] = KtrLinuxFile idx (16B)
    // [rsp+424..487] = KtrEvent (64B)
    // [rsp+488..503] = KidxPos (16B)
    // [rsp+504]      = t_start / elapsed
    // [rsp+512]      = tick
    // [rsp+520]      = rng
    // [rsp+528]      = write_ns
    // [rsp+536]      = ktr_bytes
    // [rsp+544]      = idx_ns
    // [rsp+552]      = kidx_bytes
    // [rsp+560]      = lod_max_scanned
    // [rsp+568]      = spos_p50_us
    // [rsp+576]      = spos_p99_us
    // [rsp+584]      = fn_p50_us
    // [rsp+592]      = fn_p99_us
    // [rsp+600]      = lw_p50_us
    // [rsp+608]      = lw_p99_us
    // [rsp+616..679] = KidxQuery (64B)
    // [rsp+680..711] = KidxLastWriteReq (32B)
    // [rsp+712..847] = KidxPager (136B)
    // [rsp+848..863] = KidxPos2 (16B)

    lea rdi, [rel g_path_a]
    mov rsi, qword [rel g_dir_ptr]
    lea rdx, [rel s_ktr_scale]
    call join_path

    lea rdi, [rel g_path_c]
    mov rsi, qword [rel g_dir_ptr]
    lea rdx, [rel s_idx_scale]
    call join_path

    // Open scale.ktr
    lea rdi, [rel g_path_a]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .sb_fail1
    mov qword [rsp + 392 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 392 + lio.KtrLinuxFile.write_pos], 0

    lea rax, [rel lio.ktr_linux_io_vtable]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_vtable], rax
    lea rax, [rsp + 392]
    mov qword [rsp + 128 + wr.KtrWriterCfg.io_ctx], rax
    mov rax, qword [rel g_ev_a]
    mov qword [rsp + 128 + wr.KtrWriterCfg.ev_buf], rax
    mov rax, qword [rel g_enc_buf]
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_buf], rax
    mov qword [rsp + 128 + wr.KtrWriterCfg.enc_cap], 2097152
    mov eax, 0xbec00001
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_lo], rax

    mov eax, 0xbec00002
    mov qword [rsp + 128 + wr.KtrWriterCfg.session_id_hi], rax

    mov dword [rsp + 128 + wr.KtrWriterCfg.ev_cap], 4096
    mov dword [rsp + 128 + wr.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR

    call lio.ktr_linux_now_ns
    mov qword [rsp + 504], rax

    lea rdi, [rsp + 0]
    lea rsi, [rsp + 128]
    call wr.ktr_writer_init
    test rax, rax
    js .sb_fail1

    mov qword [rsp + 512], 1000
    mov rax, 0x9e3779b97f4a7c15
    mov qword [rsp + 520], rax

    mov r12, qword [rel g_bench_events]
    xor ebx, ebx
.sb_wr_loop:
    cmp rbx, r12
    jae .sb_wr_fin
    lea rdi, [rsp + 424]
    mov rsi, rbx
    lea rdx, [rsp + 512]
    lea rcx, [rsp + 520]
    call gen_event
    lea rdi, [rsp + 0]
    lea rsi, [rsp + 424]
    call wr.ktr_writer_append_event
    test rax, rax
    js .sb_fail1
    inc rbx
    jmp .sb_wr_loop

.sb_wr_fin:
    lea rdi, [rsp + 0]
    call wr.ktr_writer_finish
    test rax, rax
    js .sb_fail1

    call lio.ktr_linux_now_ns
    sub rax, qword [rsp + 504]
    test rax, rax
    jnz .sb_wns_ok
    mov eax, 1
.sb_wns_ok:
    mov qword [rsp + 528], rax      // write_ns
    mov rax, qword [rsp + 0 + wr.KtrWriter.bytes_written]
    mov qword [rsp + 536], rax      // ktr_bytes

    // Open reader on scale.ktr and build scale.kidx
    lea rdi, [rsp + 192]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 392]
    mov rcx, qword [rel g_scratch_buf]
    mov r8d, 2097152
    call rdr.ktr_reader_open
    test rax, rax
    js .sb_fail2

    lea rdi, [rel g_path_c]
    mov esi, 1
    call lio.ktr_linux_open
    test rax, rax
    js .sb_fail3
    mov qword [rsp + 408 + lio.KtrLinuxFile.fd], rax
    mov qword [rsp + 408 + lio.KtrLinuxFile.write_pos], 0

    call lio.ktr_linux_now_ns
    mov qword [rsp + 504], rax

    lea rdi, [rsp + 192]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 408]
    mov rcx, qword [rel g_work_buf]
    mov r8d, 536870912
    mov r9, qword [rel g_ev_b]
    call idx.kidx_build
    test rax, rax
    js .sb_fail3

    call lio.ktr_linux_now_ns
    sub rax, qword [rsp + 504]
    mov qword [rsp + 544], rax      // idx_ns

    lea rdi, [rsp + 408]
    call lio.ktr_linux_size
    mov qword [rsp + 552], rax      // kidx_bytes

    // Open scale.kidx into g_idx_mem
    lea rdi, [rsp + 288]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 408]
    mov rcx, qword [rel g_idx_mem]
    mov r8d, 536870912
    call idx.kidx_open
    test rax, rax
    js .sb_fail4

    // Benchmark 200 random seek_time queries -> store latencies (ns) in g_work_buf[0..1600)
    mov rax, 0xabcdef0123456789
    mov qword [rsp + 520], rax

    mov r13, qword [rsp + 288 + idx.KidxReader.tick_min]
    mov r14, qword [rsp + 288 + idx.KidxReader.tick_max]
    sub r14, r13                    // span
    test r14, r14
    jnz .sb_span_ok
    mov r14d, 1
.sb_span_ok:
    xor ebx, ebx
.sb_seek_loop:
    cmp ebx, 200
    jae .sb_seek_sort
    lea rdi, [rsp + 520]
    call rng_next
    xor edx, edx
    div r14
    lea r15, [r13 + rdx]            // target_tick

    call lio.ktr_linux_now_ns
    mov rbp, rax

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    mov edx, 1
    mov rcx, r15
    mov r8, qword [rel g_ev_b]
    lea r9, [rsp + 488]
    call idx.kidx_seek_time
    test rax, rax
    js .sb_fail5

    call lio.ktr_linux_now_ns
    sub rax, rbp
    mov rdi, qword [rel g_work_buf]
    mov qword [rdi + rbx * 8], rax
    inc ebx
    jmp .sb_seek_loop

.sb_seek_sort:
    mov rdi, qword [rel g_work_buf]
    mov esi, 200
    call sort_u64
    mov rdi, qword [rel g_work_buf]
    mov rax, qword [rdi + 100 * 8]  // p50 ns
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov r12, rax                    // seek_p50_us (save in r12)
    mov rax, qword [rdi + 198 * 8]  // p99 ns
    xor edx, edx
    div rcx
    mov r15, rax                    // seek_p99_us (save in r15)

    // Benchmark 200 random seek_pos queries
    xor ebx, ebx
.sb_spos_loop:
    cmp ebx, 200
    jae .sb_spos_sort
    lea rdi, [rsp + 520]
    call rng_next
    mov rcx, qword [rel g_bench_events]
    xor edx, edx
    div rcx                         // rdx = target_seq
    mov rbp, rdx
    call lio.ktr_linux_now_ns
    mov qword [rsp + 504], rax

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    mov edx, 1
    mov rcx, rbp
    mov r8, qword [rel g_ev_b]
    lea r9, [rsp + 488]
    call idx.kidx_seek_pos
    test rax, rax
    js .sb_fail5

    call lio.ktr_linux_now_ns
    sub rax, qword [rsp + 504]
    mov rdi, qword [rel g_work_buf]
    mov qword [rdi + rbx * 8], rax
    inc ebx
    jmp .sb_spos_loop
.sb_spos_sort:
    mov rdi, qword [rel g_work_buf]
    mov esi, 200
    call sort_u64
    mov rdi, qword [rel g_work_buf]
    mov ecx, 1000
    mov rax, qword [rdi + 100 * 8]
    xor edx, edx
    div rcx
    mov qword [rsp + 568], rax      // spos_p50_us
    mov rax, qword [rdi + 198 * 8]
    xor edx, edx
    div rcx
    mov qword [rsp + 576], rax      // spos_p99_us

    // Benchmark 50 find_next queries (filter EVT_SYSCALL from random chunk)
    lea rdi, [rsp + 616]
    mov esi, 64
    call mem.zero
    mov dword [rsp + 616 + idx.KidxQuery.kind_filter], ev.EVT_SYSCALL
    xor ebx, ebx
.sb_fn_loop:
    cmp ebx, 50
    jae .sb_fn_sort
    lea rdi, [rsp + 520]
    call rng_next
    mov ecx, dword [rsp + 288 + idx.KidxReader.chunk_count]
    dec ecx
    xor edx, edx
    div rcx
    mov qword [rsp + 616 + idx.KidxQuery.start_chunk], rdx
    mov qword [rsp + 616 + idx.KidxQuery.start_ev], 0
    call lio.ktr_linux_now_ns
    mov qword [rsp + 504], rax

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    lea rdx, [rsp + 616]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 424]
    lea r9, [rsp + 488]
    call idx.kidx_find_next

    call lio.ktr_linux_now_ns
    sub rax, qword [rsp + 504]
    mov rdi, qword [rel g_work_buf]
    mov qword [rdi + rbx * 8], rax
    inc ebx
    jmp .sb_fn_loop
.sb_fn_sort:
    mov rdi, qword [rel g_work_buf]
    mov esi, 50
    call sort_u64
    mov rdi, qword [rel g_work_buf]
    mov ecx, 1000
    mov rax, qword [rdi + 25 * 8]
    xor edx, edx
    div rcx
    mov qword [rsp + 584], rax      // fn_p50_us
    mov rax, qword [rdi + 49 * 8]
    xor edx, edx
    div rcx
    mov qword [rsp + 592], rax      // fn_p99_us

    // Benchmark 50 last_write queries
    xor ebx, ebx
.sb_lw_loop:
    cmp ebx, 50
    jae .sb_lw_sort
    lea rdi, [rsp + 520]
    call rng_next
    and eax, 0x1fff8
    add rax, 0x70000000
    mov dword [rsp + 680 + idx.KidxLastWriteReq.addr_space], ev.ADDR_SPACE_CPU_VIRT
    mov dword [rsp + 680 + idx.KidxLastWriteReq.reserved], 0
    mov qword [rsp + 680 + idx.KidxLastWriteReq.target_addr], rax
    mov eax, dword [rsp + 288 + idx.KidxReader.chunk_count]
    dec eax
    mov qword [rsp + 680 + idx.KidxLastWriteReq.before_chunk], rax
    mov qword [rsp + 680 + idx.KidxLastWriteReq.before_ev], 4096
    call lio.ktr_linux_now_ns
    mov qword [rsp + 504], rax

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    lea rdx, [rsp + 680]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 424]
    lea r9, [rsp + 488]
    call idx.kidx_last_write

    call lio.ktr_linux_now_ns
    sub rax, qword [rsp + 504]
    mov rdi, qword [rel g_work_buf]
    mov qword [rdi + rbx * 8], rax
    inc ebx
    jmp .sb_lw_loop
.sb_lw_sort:
    mov rdi, qword [rel g_work_buf]
    mov esi, 50
    call sort_u64
    mov rdi, qword [rel g_work_buf]
    mov ecx, 1000
    mov rax, qword [rdi + 25 * 8]
    xor edx, edx
    div rcx
    mov qword [rsp + 600], rax      // lw_p50_us
    mov rax, qword [rdi + 49 * 8]
    xor edx, edx
    div rcx
    mov qword [rsp + 608], rax      // lw_p99_us

    // Benchmark 200 random lod_query(width_px=1024) -> latencies in g_work_buf[0..1600), buckets in g_work_buf+65536
    mov qword [rsp + 560], 0        // lod_max_scanned
    xor ebx, ebx
.sb_lod_loop:
    cmp ebx, 200
    jae .sb_lod_sort
    lea rdi, [rsp + 520]
    call rng_next
    mov r8, r14
    shr r8, 1
    test r8, r8
    jnz .sb_l_ok
    mov r8d, 1
.sb_l_ok:
    xor edx, edx
    div r8
    lea rbp, [r13 + rdx]            // t0
    lea r9, [rbp + r8]              // t1 = t0 + span/2

    push r9
    call lio.ktr_linux_now_ns
    mov qword [rsp + 512], rax      // save t_ns (note +8 offset? use rsp+504+8=512!)
    pop r9

    lea rdi, [rsp + 288]
    mov rsi, rbp
    mov rdx, r9
    mov ecx, 1024
    mov r8, qword [rel g_work_buf]
    add r8, 65536
    call idx.kidx_lod_query
    test rax, rax
    js .sb_fail6
    cmp rax, qword [rsp + 560]
    jbe .sb_lod_t
    mov qword [rsp + 560], rax
.sb_lod_t:
    call lio.ktr_linux_now_ns
    sub rax, qword [rsp + 504]
    mov rdi, qword [rel g_work_buf]
    mov qword [rdi + rbx * 8], rax
    inc ebx
    jmp .sb_lod_loop

.sb_lod_sort:
    mov rdi, qword [rel g_work_buf]
    mov esi, 200
    call sort_u64

    // Print benchmark summary line
    lea rdi, [rel s_bench_hdr]
    call print_cstr
    mov rdi, qword [rel g_bench_events]
    call print_u64

    lea rdi, [rel s_b_bytes]
    call print_cstr
    mov rdi, qword [rsp + 536]
    call print_u64

    lea rdi, [rel s_b_bpe]
    call print_cstr
    mov rax, qword [rsp + 536]
    xor edx, edx
    mov rcx, qword [rel g_bench_events]
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_w_ms]
    call print_cstr
    mov rax, qword [rsp + 528]
    xor edx, edx
    mov ecx, 1000000
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_ev_s]
    call print_cstr
    mov rax, qword [rel g_bench_events]
    mov ecx, 1000000000
    mul rcx
    mov rcx, qword [rsp + 528]
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_mb_s]
    call print_cstr
    mov rax, qword [rsp + 536]
    mov ecx, 1000
    mul rcx
    mov rcx, qword [rsp + 528]
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_idx_ms]
    call print_cstr
    mov rax, qword [rsp + 544]
    xor edx, edx
    mov ecx, 1000000
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_idx_b]
    call print_cstr
    mov rdi, qword [rsp + 552]
    call print_u64

    lea rdi, [rel s_b_seek_p50]
    call print_cstr
    mov rdi, r12
    call print_u64

    lea rdi, [rel s_b_seek_p99]
    call print_cstr
    mov rdi, r15
    call print_u64

    lea rdi, [rel s_b_spos_p50]
    call print_cstr
    mov rdi, qword [rsp + 568]
    call print_u64

    lea rdi, [rel s_b_spos_p99]
    call print_cstr
    mov rdi, qword [rsp + 576]
    call print_u64

    lea rdi, [rel s_b_fn_p50]
    call print_cstr
    mov rdi, qword [rsp + 584]
    call print_u64

    lea rdi, [rel s_b_fn_p99]
    call print_cstr
    mov rdi, qword [rsp + 592]
    call print_u64

    lea rdi, [rel s_b_lw_p50]
    call print_cstr
    mov rdi, qword [rsp + 600]
    call print_u64

    lea rdi, [rel s_b_lw_p99]
    call print_cstr
    mov rdi, qword [rsp + 608]
    call print_u64

    lea rdi, [rel s_b_lod_p50]
    call print_cstr
    mov rdi, qword [rel g_work_buf]
    mov rax, qword [rdi + 100 * 8]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_lod_p99]
    call print_cstr
    mov rdi, qword [rel g_work_buf]
    mov rax, qword [rdi + 198 * 8]
    xor edx, edx
    mov ecx, 1000
    div rcx
    mov rdi, rax
    call print_u64

    lea rdi, [rel s_b_lod_scan]
    call print_cstr
    mov rdi, qword [rsp + 560]
    call print_u64

    lea rdi, [rel s_nl]
    call print_cstr

    // Verify windowed KIDX pager (8 KiB window on scale.kidx) matches in-memory KidxReader
    lea rdi, [rsp + 712]
    lea rsi, [rel lio.ktr_linux_io_vtable]
    lea rdx, [rsp + 408]
    mov rcx, qword [rel g_work_buf]
    mov r8d, 8192
    call idx.kidx_pager_open
    test rax, rax
    js .sb_fail6

    xor ebx, ebx
.sb_pg_loop:
    cmp ebx, 50
    jae .sb_pg_ok
    lea rdi, [rsp + 520]
    call rng_next
    xor edx, edx
    div r14
    lea rbp, [r13 + rdx]            // target_tick

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    mov edx, 1
    mov rcx, rbp
    mov r8, qword [rel g_ev_b]
    lea r9, [rsp + 488]
    call idx.kidx_seek_time
    test rax, rax
    js .sb_fail6

    lea rdi, [rsp + 712]
    lea rsi, [rsp + 192]
    mov edx, 1
    mov rcx, rbp
    lea r8, [rsp + 848]
    call idx.kidx_pager_seek_time
    test rax, rax
    js .sb_fail6
    mov rax, qword [rsp + 488 + idx.KidxPos.chunk_id]
    cmp rax, qword [rsp + 848 + idx.KidxPos.chunk_id]
    jne .sb_fail6
    mov rax, qword [rsp + 488 + idx.KidxPos.ev_idx]
    cmp rax, qword [rsp + 848 + idx.KidxPos.ev_idx]
    jne .sb_fail6

    lea rdi, [rsp + 520]
    call rng_next
    mov rcx, qword [rel g_bench_events]
    xor edx, edx
    div rcx
    mov rbp, rdx                    // target_seq

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    mov edx, 1
    mov rcx, rbp
    mov r8, qword [rel g_ev_b]
    lea r9, [rsp + 488]
    call idx.kidx_seek_pos
    test rax, rax
    js .sb_fail6

    lea rdi, [rsp + 712]
    lea rsi, [rsp + 192]
    mov edx, 1
    mov rcx, rbp
    lea r8, [rsp + 848]
    call idx.kidx_pager_seek_pos
    test rax, rax
    js .sb_fail6
    mov rax, qword [rsp + 488 + idx.KidxPos.chunk_id]
    cmp rax, qword [rsp + 848 + idx.KidxPos.chunk_id]
    jne .sb_fail6
    mov rax, qword [rsp + 488 + idx.KidxPos.ev_idx]
    cmp rax, qword [rsp + 848 + idx.KidxPos.ev_idx]
    jne .sb_fail6

    // Pager find_next parity
    lea rdi, [rsp + 616]
    mov esi, 64
    call mem.zero
    mov dword [rsp + 616 + idx.KidxQuery.kind_filter], ev.EVT_SYSCALL
    lea rdi, [rsp + 520]
    call rng_next
    mov ecx, dword [rsp + 288 + idx.KidxReader.chunk_count]
    dec ecx
    xor edx, edx
    div rcx
    mov qword [rsp + 616 + idx.KidxQuery.start_chunk], rdx
    mov qword [rsp + 616 + idx.KidxQuery.start_ev], 0

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    lea rdx, [rsp + 616]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 424]
    lea r9, [rsp + 488]
    call idx.kidx_find_next
    mov rbp, rax

    lea rdi, [rsp + 712]
    lea rsi, [rsp + 192]
    lea rdx, [rsp + 616]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 424]
    lea r9, [rsp + 848]
    call idx.kidx_pager_find_next
    cmp rax, rbp
    jne .sb_fail6
    test rax, rax
    js .sb_pg_lw
    mov rax, qword [rsp + 488 + idx.KidxPos.chunk_id]
    cmp rax, qword [rsp + 848 + idx.KidxPos.chunk_id]
    jne .sb_fail6
    mov rax, qword [rsp + 488 + idx.KidxPos.ev_idx]
    cmp rax, qword [rsp + 848 + idx.KidxPos.ev_idx]
    jne .sb_fail6

.sb_pg_lw:
    // Pager last_write parity
    lea rdi, [rsp + 520]
    call rng_next
    and eax, 0x1fff8
    add rax, 0x70000000
    mov dword [rsp + 680 + idx.KidxLastWriteReq.addr_space], ev.ADDR_SPACE_CPU_VIRT
    mov dword [rsp + 680 + idx.KidxLastWriteReq.reserved], 0
    mov qword [rsp + 680 + idx.KidxLastWriteReq.target_addr], rax
    mov eax, dword [rsp + 288 + idx.KidxReader.chunk_count]
    dec eax
    mov qword [rsp + 680 + idx.KidxLastWriteReq.before_chunk], rax
    mov qword [rsp + 680 + idx.KidxLastWriteReq.before_ev], 4096

    lea rdi, [rsp + 288]
    lea rsi, [rsp + 192]
    lea rdx, [rsp + 680]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 424]
    lea r9, [rsp + 488]
    call idx.kidx_last_write
    mov rbp, rax

    lea rdi, [rsp + 712]
    lea rsi, [rsp + 192]
    lea rdx, [rsp + 680]
    mov rcx, qword [rel g_ev_b]
    lea r8, [rsp + 424]
    lea r9, [rsp + 848]
    call idx.kidx_pager_last_write
    cmp rax, rbp
    jne .sb_fail6
    test rax, rax
    js .sb_pg_nx
    mov rax, qword [rsp + 488 + idx.KidxPos.chunk_id]
    cmp rax, qword [rsp + 848 + idx.KidxPos.chunk_id]
    jne .sb_fail6
    mov rax, qword [rsp + 488 + idx.KidxPos.ev_idx]
    cmp rax, qword [rsp + 848 + idx.KidxPos.ev_idx]
    jne .sb_fail6

.sb_pg_nx:
    inc ebx
    jmp .sb_pg_loop
.sb_pg_ok:
    lea rdi, [rel s_pass_pager]
    call print_cstr

    // Close & unlink scale files
    mov rdi, qword [rsp + 392 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    mov rdi, qword [rsp + 408 + lio.KtrLinuxFile.fd]
    call lio.ktr_linux_close
    lea rdi, [rel g_path_a]
    call lio.ktr_linux_unlink
    lea rdi, [rel g_path_c]
    call lio.ktr_linux_unlink

    add rsp, 928
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
.sb_fail1: mov edi, 81
    mov esi, eax
    call fail_exit
.sb_fail2: mov edi, 82
    mov esi, eax
    call fail_exit
.sb_fail3: mov edi, 83
    mov esi, eax
    call fail_exit
.sb_fail4: mov edi, 84
    mov esi, eax
    call fail_exit
.sb_fail5: mov edi, 85
    mov esi, eax
    call fail_exit
.sb_fail6: mov edi, 86
    mov esi, eax
    call fail_exit

// ============================================================================
// Entry point _start
// ============================================================================
_start:
    // Defaults
    lea rax, [rel s_def_dir]
    mov qword [rel g_dir_ptr], rax
    mov qword [rel g_bench_events], 1000000

    // Parse argv: [rsp]=argc, [rsp+8]=argv[0], [rsp+16]=argv[1]...
    mov r12, qword [rsp]            // argc
    lea r13, [rsp + 8]              // argv
    mov r14d, 1                     // i = 1
.arg_loop:
    cmp r14, r12
    jae .args_done
    mov rdi, qword [r13 + r14 * 8]
    lea rsi, [rel s_flag_bench]
    call cstr_eq
    test eax, eax
    jz .arg_chk_ev
    mov qword [rel g_bench_events], 100000000
    inc r14
    jmp .arg_loop
.arg_chk_ev:
    mov rdi, qword [r13 + r14 * 8]
    lea rsi, [rel s_flag_events]
    call cstr_eq
    test eax, eax
    jz .arg_chk_dir
    inc r14
    cmp r14, r12
    jae .args_done
    mov rdi, qword [r13 + r14 * 8]
    // compute strlen
    xor esi, esi
.arg_ev_len:
    cmp byte [rdi + rsi], 0
    je .arg_ev_parse
    inc rsi
    jmp .arg_ev_len
.arg_ev_parse:
    call sfmt.parse_u64
    test rdx, rdx
    jz .arg_ev_next
    mov qword [rel g_bench_events], rax
.arg_ev_next:
    inc r14
    jmp .arg_loop
.arg_chk_dir:
    mov rdi, qword [r13 + r14 * 8]
    lea rsi, [rel s_flag_dir]
    call cstr_eq
    test eax, eax
    jz .arg_next
    inc r14
    cmp r14, r12
    jae .args_done
    mov rax, qword [r13 + r14 * 8]
    mov qword [rel g_dir_ptr], rax
.arg_next:
    inc r14
    jmp .arg_loop

.args_done:
    // Allocate anonymous buffers via mmap
    mov edi, 2097152                // 2 MiB g_ev_a (up to 32768 events)
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_ev_a], rax

    mov edi, 2097152                // 2 MiB g_ev_b
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_ev_b], rax

    mov edi, 2097152                // 2 MiB g_enc_buf
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_enc_buf], rax

    mov edi, 2097152                // 2 MiB g_scratch_buf
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_scratch_buf], rax

    mov edi, 536870912              // 512 MiB g_work_buf (virtual; touched lazily for 1e8 bench)
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_work_buf], rax

    mov edi, 536870912              // 512 MiB g_idx_mem (loaded KIDX image)
    call lio.ktr_linux_mmap_anon
    mov qword [rel g_idx_mem], rax

    // Run full test suite
    call test_crc
    call test_codecs
    call test_roundtrip_and_determinism
    call test_torn_tail
    call test_malformed
    call test_index_and_queries
    call run_scale_bench

    lea rdi, [rel s_all_ok]
    call print_cstr
    xor edi, edi
    call linux.exit

align 4096
text_end:
rw_start:
g_dir_ptr:      qword 0
g_bench_events: qword 0
g_ev_a:         qword 0
g_ev_b:         qword 0
g_enc_buf:      qword 0
g_scratch_buf:  qword 0
g_work_buf:     qword 0
g_idx_mem:      qword 0
file_end:
// BSS
g_path_a:       fill 256, 0
g_path_b:       fill 256, 0
g_path_c:       fill 256, 0
g_path_d:       fill 256, 0
emit crc.bss
mem_end:
