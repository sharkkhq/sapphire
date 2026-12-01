// tools/kdb/capture/audit.asm — Tier A single-step audit recorder -> KTR v1
// Pure Kyogre x86-64 assembly. Consumes tools/kdb/{target/linux,arch/x86,trace}.
// Dependencies: std/abi/linux.asm, std/mem.asm, tools/kdb/api/{types,event}.asm,
//               tools/kdb/target/linux/{abi/ptrace_x64,ptrace,memory,xstate}.asm,
//               tools/kdb/platform/linux/sys.asm, tools/kdb/arch/x86/{types,decode}.asm,
//               tools/kdb/trace/{format,writer,linux_io}.asm, tools/kdb/replay/schema.asm
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "tools/kdb/api/types.asm" as kapi
import "tools/kdb/api/event.asm" as ev
import "tools/kdb/target/linux/abi/ptrace_x64.asm" as pt
import "tools/kdb/target/linux/ptrace.asm" as ptc
import "tools/kdb/target/linux/xstate.asm" as xs
import "tools/kdb/target/linux/memory.asm" as tmem
import "tools/kdb/platform/linux/sys.asm" as psys
import "tools/kdb/arch/x86/types.asm" as t
import "tools/kdb/arch/x86/decode.asm" as x86dec
import "tools/kdb/trace/format.asm" as fmt
import "tools/kdb/trace/lz4.asm" as lz4
import "tools/kdb/trace/writer.asm" as ktrw
import "tools/kdb/trace/linux_io.asm" as kio
import "tools/kdb/replay/schema.asm" as sch

if_arch x86
    bits 64
end

AUDIT_FEAT_SIMD = t.FEAT_X87 | t.FEAT_MMX | t.FEAT_SSE | t.FEAT_SSE2 | t.FEAT_SSE3 | t.FEAT_SSSE3 | t.FEAT_SSE41 | t.FEAT_SSE42 | t.FEAT_AVX | t.FEAT_AVX2 | t.FEAT_FMA3 | t.FEAT_AVX512F | t.FEAT_AVX512BW | t.FEAT_AVX512DQ | t.FEAT_AVX512VL

AUDIT_MAX_WRITES   = 2
AUDIT_DELTA_CAP    = 262144         // 256 KiB delta blob staging buffer
AUDIT_DELTA_FLUSH  = 229376         // flush threshold (~224 KiB)
AUDIT_IO_BUF_CAP   = 4096           // max syscall output buffer captured per delta
AUDIT_MAX_THREADS  = 16
AUDIT_MT_QUANTUM   = 32

struct AuditThread
    tid:             i32            // +0
    source_id:       u32            // +4
    alive:           u32            // +8
    pending_sig:     u32            // +12
    step_idx:        u64            // +16
    next_seq:        u64            // +24
    snap_epoch:      u64            // +32
    regs_prev:       u8[216]        // +40
    dirty_page_mask: u64[4]         // +256
end
assert AuditThread.SIZE == 288

struct AuditWriteDesc
    addr: u64
    len:  u64
end
assert AuditWriteDesc.SIZE == 16

struct AuditCfg
    prog_path:         u64          // +0  cstr path to target binary
    argv:              u64          // +8  char** argv for execve
    envp:              u64          // +16 char** envp for execve
    out_ktr_path:      u64          // +24 cstr path to output .ktr file
    keyframe_interval: u64          // +32 steps between keyframes (0 => 64)
    max_steps:         u64          // +40 safety cap (0 => 100000)
    work_buf:          u64          // +48 caller-supplied work arena (>= 1 MiB)
    work_cap:          u64          // +56 size of work_buf
end
assert AuditCfg.SIZE == 64

struct AuditStats
    steps:             u64          // +0  total steps recorded (all threads)
    elapsed_ns:        u64          // +8  wall-clock nanoseconds
    bytes_written:     u64          // +16 total .ktr bytes written
    events_written:    u64          // +24 total KtrEvent count
    keyframes_written: u64          // +32 number of keyframes emitted
    exit_code:         i32          // +40 normal exit code (or -1)
    fault_sig:         i32          // +44 fatal signal number (0 if clean exit)
    unknown_regions:   u32          // +48 count of DELTA_MEM_UNKNOWN emitted
    threads_recorded:  u32          // +52 number of threads recorded
end
assert AuditStats.SIZE == 56

// Internal recorder state (lives at start of work_buf, 16-byte aligned)
struct AuditState
    pid:               i32          // +0   active thread tid
    xstate_size:       u32          // +4
    step_idx:          u64          // +8   active thread step_idx
    next_seq:          u64          // +16  active thread next_seq
    snap_epoch:        u64          // +24  active thread snap_epoch
    kf_interval:       u64          // +32
    max_steps:         u64          // +40
    start_ns:          u64          // +48
    pending_sig:       u32          // +56
    tracked_cnt:       u32          // +60
    delta_buf:         u64          // +64  ptr to delta staging buffer (AUDIT_DELTA_CAP)
    delta_len:         u64          // +72  current byte length in delta_buf
    delta_steps:       u32          // +80  steps in current delta chunk
    unknown_cnt:       u32          // +84
    delta_first_step:  u64          // +88
    delta_last_step:   u64          // +96
    page_tmp:          u64          // +104 ptr to 4096B + 64B page snapshot staging
    pre_buf:           u64          // +112 ptr to 4096B preimage buffer
    post_buf:          u64          // +120 ptr to 4096B postimage buffer
    xstate_prev:       u64          // +128 ptr to active thread's 4096B prev xstate
    xstate_curr:       u64          // +136 ptr to 4096B curr xstate
    ktr_file:          u8[16]       // +144 KtrLinuxFile
    ktr_writer:        u8[128]      // +160 KtrWriter
    xlayout:           u8[64]       // +288 XstateLayout
    regs_prev:         u8[216]      // +352 UserRegsX64
    regs_curr:         u8[216]      // +568 UserRegsX64
    insn:              u8[192]      // +784 X86Insn
    tracked_pages:     u64[256]     // +976 page-aligned addresses
    // Extended streaming / compression / multi-thread state
    cur_source_id:     u32          // +3024 active thread KTR source_id
    cur_tid_idx:       u32          // +3028 active index in threads[]
    thread_count:      u32          // +3032 total threads seen
    alive_threads:     u32          // +3036 currently alive threads
    quantum_left:      u32          // +3040 steps remaining in current MT quantum
    total_kf_written:  u32          // +3044 total keyframes across all threads
    total_steps_all:   u64          // +3048 total steps across all threads
    lz4_buf:           u64          // +3056 ptr to 264 KiB LZ4 staging buffer
    code_cache_ptr:    u64          // +3064 ptr to 4096B code page cache
    code_cache_page:   u64          // +3072 cached code page address (0 = invalid)
    threads_ptr:       u64          // +3080 ptr to AuditThread[16]
    xstate_slots_ptr:  u64          // +3088 ptr to 16 * 4096B xstate slots
    dirty_page_mask:   u64[4]       // +3096 256-bit dirty page bitmask for tracked_pages[]
end
assert AuditState.SIZE == 3128

if_arch x86_64
    contract _audit_discover_xstate_size
        inputs    none
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 16
        stack_net 0
    end
    contract _audit_parse_hex
        inputs    rdi, rsi
        outputs   rax, rdx
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract audit_add_pages
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   none
        clobbers  rax, r9, r10, r11, flags
        stack_max 0
        stack_net 0
    end
    contract audit_read_maps
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 192
        stack_net 0
    end
    contract audit_resolve_ea
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract audit_detect_writes
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract audit_flush_deltas
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4800
        stack_net 0
    end
    contract _audit_mark_dirty
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _audit_save_cur_thread
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract _audit_load_thread
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract _audit_read_insn_cached
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 112
        stack_net 0
    end
    contract audit_write_keyframe
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4928
        stack_net 0
    end
    contract _audit_append_delta_reg
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _audit_append_delta_mem
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  r10, r11, flags
        stack_max 32
        stack_net 0
    end
    contract _audit_append_delta_xstate
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, r11, flags
        stack_max 24
        stack_net 0
    end
    contract _audit_append_delta_unk
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract _audit_append_delta_stop
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  r9, r10, flags
        stack_max 0
        stack_net 0
    end
    contract audit_record_run
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 5504
        stack_net 0
    end
end

region rodata, align=8
// Map x86 ModRM/SIB GP register index (0..15) to byte offset in pt.UserRegsX64
gp_to_uregs_off:
    word pt.UserRegsX64.rax     // 0: RAX
    word pt.UserRegsX64.rcx     // 1: RCX
    word pt.UserRegsX64.rdx     // 2: RDX
    word pt.UserRegsX64.rbx     // 3: RBX
    word pt.UserRegsX64.rsp     // 4: RSP
    word pt.UserRegsX64.rbp     // 5: RBP
    word pt.UserRegsX64.rsi     // 6: RSI
    word pt.UserRegsX64.rdi     // 7: RDI
    word pt.UserRegsX64.r8      // 8: R8
    word pt.UserRegsX64.r9      // 9: R9
    word pt.UserRegsX64.r10     // 10: R10
    word pt.UserRegsX64.r11     // 11: R11
    word pt.UserRegsX64.r12     // 12: R12
    word pt.UserRegsX64.r13     // 13: R13
    word pt.UserRegsX64.r14     // 14: R14
    word pt.UserRegsX64.r15     // 15: R15

s_proc_pfx: byte "/proc/", 0
s_maps_sfx: byte "/maps", 0
end

region text, align=16
if_arch x86_64
    // _audit_discover_xstate_size() -> rax=std_xstate_size (0 if no OSXSAVE)
    _audit_discover_xstate_size:
        push rbx
        mov eax, 1
        xor ecx, ecx
        cpuid
        bt ecx, 27
        jnc .dxs_none
        mov eax, 0xd
        xor ecx, ecx
        cpuid
        mov eax, ebx
        pop rbx
        ret
    .dxs_none:
        xor eax, eax
        pop rbx
        ret

    // _audit_parse_hex(rdi=ptr, rsi=end) -> (rax=val, rdx=next_ptr)
    _audit_parse_hex:
        xor eax, eax
        mov rdx, rdi
    .ph_loop:
        cmp rdx, rsi
        jae .ph_done
        movzx ecx, byte [rdx]
        cmp cl, '0'
        jb .ph_done
        cmp cl, '9'
        jbe .ph_dig
        cmp cl, 'a'
        jb .ph_up
        cmp cl, 'f'
        ja .ph_done
        sub cl, 'a' - 10
        jmp .ph_acc
    .ph_up:
        cmp cl, 'A'
        jb .ph_done
        cmp cl, 'F'
        ja .ph_done
        sub cl, 'A' - 10
        jmp .ph_acc
    .ph_dig:
        sub cl, '0'
    .ph_acc:
        shl rax, 4
        or rax, rcx
        inc rdx
        jmp .ph_loop
    .ph_done:
        ret

    // audit_add_pages(rdi=pages_arr, rsi=cnt_ptr, rdx=max_pages, rcx=start_addr, r8=len)
    audit_add_pages:
        test r8, r8
        jz .ap_done
        mov r9, rcx
        and r9, -4096                   // page_start
        lea r10, [rcx + r8]
        add r10, 4095
        and r10, -4096                  // page_end
    .ap_loop:
        cmp r9, r10
        jae .ap_done
        mov eax, dword [rsi]
        cmp rax, rdx
        jae .ap_done
        // Dedup scan
        xor r11d, r11d
    .ap_chk:
        cmp r11, rax
        jae .ap_ins
        cmp qword [rdi + r11 * 8], r9
        je .ap_next
        inc r11
        jmp .ap_chk
    .ap_ins:
        mov qword [rdi + rax * 8], r9
        inc eax
        mov dword [rsi], eax
    .ap_next:
        add r9, 4096
        jmp .ap_loop
    .ap_done:
        ret

    // audit_read_maps(rdi=pid, rsi=pages_arr, rdx=max_pages, rcx=scratch_4k) -> rax=page_count
    audit_read_maps:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 80                     // [rsp+0..63]=path, [rsp+64]=cnt(u32), [rsp+72]=fd
        mov r12, rsi                    // pages_arr
        mov r13, rdx                    // max_pages
        mov r14, rcx                    // scratch_4k
        mov dword [rsp + 64], 0

        // Build "/proc/<pid>/maps\0"
        mov byte [rsp + 0], '/'
        mov byte [rsp + 1], 'p'
        mov byte [rsp + 2], 'r'
        mov byte [rsp + 3], 'o'
        mov byte [rsp + 4], 'c'
        mov byte [rsp + 5], '/'
        lea rbx, [rsp + 6]
        // Convert pid (rdi) to decimal digits in reverse on stack [rsp+40..55]
        mov eax, edi
        lea r8, [rsp + 55]
        mov r9, r8
    .rm_dig:
        xor edx, edx
        mov ecx, 10
        div ecx
        add dl, '0'
        mov byte [r9], dl
        dec r9
        test eax, eax
        jnz .rm_dig
    .rm_cpy:
        inc r9
        mov al, byte [r9]
        mov byte [rbx], al
        inc rbx
        cmp r9, r8
        jb .rm_cpy
        mov byte [rbx + 0], '/'
        mov byte [rbx + 1], 'm'
        mov byte [rbx + 2], 'a'
        mov byte [rbx + 3], 'p'
        mov byte [rbx + 4], 's'
        mov byte [rbx + 5], 0

        // openat(AT_FDCWD, path, O_RDONLY, 0)
        mov rdi, sys.AT_FDCWD
        mov rsi, rsp
        xor edx, edx
        xor r10d, r10d
        mov eax, sys.SYS_OPENAT
        syscall
        test rax, rax
        js .rm_fail
        mov qword [rsp + 72], rax

        // Read up to 4095 bytes of /proc/<pid>/maps (sufficient for small/medium binaries)
        mov rdi, rax
        mov rsi, r14
        mov edx, 4095
        mov eax, sys.SYS_READ
        syscall
        mov r15, rax                    // bytes_read
        mov rdi, qword [rsp + 72]
        mov eax, sys.SYS_CLOSE
        syscall
        test r15, r15
        jle .rm_ret_cnt
        mov byte [r14 + r15], 0

        // Parse lines: "<start>-<end> <perms> ..."
        mov rbx, r14
        lea rbp, [r14 + r15]
    .rm_line:
        cmp rbx, rbp
        jae .rm_ret_cnt
        // Find end of line
        mov r15, rbx
    .rm_eol:
        cmp r15, rbp
        jae .rm_eol_ok
        cmp byte [r15], 10
        je .rm_eol_ok
        inc r15
        jmp .rm_eol
    .rm_eol_ok:
        // Parse start hex
        mov rdi, rbx
        mov rsi, r15
        call _audit_parse_hex
        mov r8, rax                     // start
        cmp rdx, r15
        jae .rm_next_line
        cmp byte [rdx], '-'
        jne .rm_next_line
        lea rdi, [rdx + 1]
        mov rsi, r15
        push r8
        call _audit_parse_hex
        pop r8
        mov r9, rax                     // end
        // Expect space then perms (4 chars: r w x p)
        lea r10, [rdx + 1]
        lea r11, [r10 + 4]
        cmp r11, r15
        ja .rm_next_line
        cmp byte [rdx], ' '
        jne .rm_next_line
        // Require writable private ('w' at +1, 'p' at +3)
        cmp byte [r10 + 1], 'w'
        jne .rm_next_line
        cmp byte [r10 + 3], 'p'
        jne .rm_next_line
        // Cap per-mapping pages to avoid huge stack/arena blowup (take top 16 pages of [stack])
        mov rax, r9
        sub rax, r8
        cmp rax, 65536
        jbe .rm_add
        // Keep last 64 KiB of large mapping (e.g. [stack] grows downward from top!)
        mov r8, r9
        sub r8, 65536
        mov eax, 65536
    .rm_add:
        mov rdi, r12
        lea rsi, [rsp + 64]
        mov rdx, r13
        mov rcx, r8
        mov r8, rax
        call audit_add_pages
    .rm_next_line:
        lea rbx, [r15 + 1]
        jmp .rm_line

    .rm_ret_cnt:
        mov eax, dword [rsp + 64]
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
    .rm_fail:
        xor eax, eax
        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // audit_resolve_ea(rdi=UserRegsX64*, rsi=X86Operand*) -> rax=effective_addr
    audit_resolve_ea:
        xor eax, eax
        // Check MEM_RIP_REL first
        test byte [rsi + t.X86Operand.mem_flags], t.MEM_RIP_REL
        jz .ea_base
        mov rax, qword [rsi + t.X86Operand.rip_target]
        jmp .ea_seg
    .ea_base:
        movzx ecx, byte [rsi + t.X86Operand.mem_base]
        cmp cl, t.REG_NONE
        je .ea_idx
        cmp cl, 16
        jae .ea_idx
        lea r8, [rel gp_to_uregs_off]
        movzx edx, word [r8 + rcx * 2]
        add rax, qword [rdi + rdx]
    .ea_idx:
        movzx ecx, byte [rsi + t.X86Operand.mem_index]
        cmp cl, t.REG_NONE
        je .ea_disp
        cmp cl, 16
        jae .ea_disp
        lea r8, [rel gp_to_uregs_off]
        movzx edx, word [r8 + rcx * 2]
        mov r9, qword [rdi + rdx]
        movzx ecx, byte [rsi + t.X86Operand.mem_scale]
        cmp cl, 2
        je .ea_s2
        cmp cl, 4
        je .ea_s4
        cmp cl, 8
        je .ea_s8
        jmp .ea_add_idx
    .ea_s2:
        shl r9, 1
        jmp .ea_add_idx
    .ea_s4:
        shl r9, 2
        jmp .ea_add_idx
    .ea_s8:
        shl r9, 3
    .ea_add_idx:
        add rax, r9
    .ea_disp:
        test byte [rsi + t.X86Operand.mem_flags], t.MEM_HAS_DISP
        jz .ea_seg
        add rax, qword [rsi + t.X86Operand.imm_or_disp]
    .ea_seg:
        movzx ecx, byte [rsi + t.X86Operand.mem_seg]
        cmp cl, t.SEG_FS
        je .ea_fs
        cmp cl, t.SEG_GS
        je .ea_gs
        ret
    .ea_fs:
        add rax, qword [rdi + pt.UserRegsX64.fs_base]
        ret
    .ea_gs:
        add rax, qword [rdi + pt.UserRegsX64.gs_base]
        ret

    // audit_detect_writes(rdi=UserRegsX64*, rsi=X86Insn*, rdx=AuditWriteDesc[2]) -> rax=write_count
    audit_detect_writes:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi                    // regs
        mov r13, rsi                    // insn
        mov r14, rdx                    // writes_out
        xor r15d, r15d                  // count = 0

        // 1. Explicit OP_MEM write operands
        movzx ebx, byte [r13 + t.X86Insn.op_count]
        cmp bl, t.X86_MAX_OPERANDS
        jbe .dw_oploop_init
        mov bl, t.X86_MAX_OPERANDS
    .dw_oploop_init:
        xor ecx, ecx
    .dw_oploop:
        cmp cl, bl
        jae .dw_implicit
        cmp r15d, AUDIT_MAX_WRITES
        jae .dw_done
        mov rax, rcx
        shl rax, 5                      // * 32 (X86Operand.SIZE)
        lea rsi, [r13 + t.X86Insn.operands + rax]
        cmp byte [rsi + t.X86Operand.kind], t.OP_MEM
        jne .dw_opnext
        test byte [rsi + t.X86Operand.access], t.ACC_WRITE
        jz .dw_opnext
        push rcx
        mov rdi, r12
        call audit_resolve_ea
        pop rcx
        // Compute write length
        mov rdx, rcx
        shl rdx, 5
        lea rsi, [r13 + t.X86Insn.operands + rdx]
        movzx r8d, byte [rsi + t.X86Operand.size]
        test r8d, r8d
        jnz .dw_have_len
        movzx r8d, byte [r13 + t.X86Insn.mem_size]
        test r8d, r8d
        jnz .dw_have_len
        mov r8d, 8
    .dw_have_len:
        cmp r8d, 64
        jbe .dw_store_exp
        mov r8d, 64
    .dw_store_exp:
        mov rdx, r15
        shl rdx, 4
        mov qword [r14 + rdx + AuditWriteDesc.addr], rax
        mov qword [r14 + rdx + AuditWriteDesc.len], r8
        inc r15d
    .dw_opnext:
        inc ecx
        jmp .dw_oploop

    .dw_implicit:
        cmp r15d, AUDIT_MAX_WRITES
        jae .dw_done
        // 2. Implicit CALL stack write: [rsp - 8], 8 bytes
        cmp byte [r13 + t.X86Insn.cf_class], t.CF_CALL
        jne .dw_chk_push
        mov rax, qword [r12 + pt.UserRegsX64.rsp]
        sub rax, 8
        mov rdx, r15
        shl rdx, 4
        mov qword [r14 + rdx + AuditWriteDesc.addr], rax
        mov qword [r14 + rdx + AuditWriteDesc.len], 8
        inc r15d
        jmp .dw_done

    .dw_chk_push:
        cmp byte [r13 + t.X86Insn.opcode_map], t.MAP_1B
        jne .dw_chk_0f_push
        movzx eax, byte [r13 + t.X86Insn.opcode]
        // PUSH r64: 0x50..0x57
        cmp al, 0x50
        jb .dw_chk_push_imm
        cmp al, 0x57
        jbe .dw_is_push
    .dw_chk_push_imm:
        cmp al, 0x68
        je .dw_is_push
        cmp al, 0x6A
        je .dw_is_push
        cmp al, 0x9C                    // PUSHFQ
        je .dw_is_push
        cmp al, 0xC8                    // ENTER
        je .dw_is_push
        cmp al, 0xFF
        jne .dw_chk_str
        movzx ecx, byte [r13 + t.X86Insn.modrm]
        shr ecx, 3
        and ecx, 7
        cmp cl, 6                       // FF /6 = PUSH r/m64
        je .dw_is_push
        jmp .dw_chk_str

    .dw_chk_0f_push:
        cmp byte [r13 + t.X86Insn.opcode_map], t.MAP_0F
        jne .dw_done
        movzx eax, byte [r13 + t.X86Insn.opcode]
        cmp al, 0xA0                    // PUSH FS
        je .dw_is_push
        cmp al, 0xA8                    // PUSH GS
        je .dw_is_push
        jmp .dw_done

    .dw_is_push:
        movzx r8d, byte [r13 + t.X86Insn.osize]
        test r8d, r8d
        jnz .dw_push_sz
        mov r8d, 8
    .dw_push_sz:
        mov rax, qword [r12 + pt.UserRegsX64.rsp]
        sub rax, r8
        mov rdx, r15
        shl rdx, 4
        mov qword [r14 + rdx + AuditWriteDesc.addr], rax
        mov qword [r14 + rdx + AuditWriteDesc.len], r8
        inc r15d
        jmp .dw_done

    .dw_chk_str:
        // STOSB (0xAA), STOSW/D/Q (0xAB), MOVSB (0xA4), MOVSW/D/Q (0xA5)
        cmp al, 0xAA
        je .dw_str_1
        cmp al, 0xA4
        je .dw_str_1
        cmp al, 0xAB
        je .dw_str_os
        cmp al, 0xA5
        je .dw_str_os
        jmp .dw_done
    .dw_str_1:
        mov r8d, 1
        jmp .dw_str_emit
    .dw_str_os:
        movzx r8d, byte [r13 + t.X86Insn.osize]
        test r8d, r8d
        jnz .dw_str_emit
        mov r8d, 8
    .dw_str_emit:
        mov rax, qword [r12 + pt.UserRegsX64.rdi]
        mov rdx, r15
        shl rdx, 4
        mov qword [r14 + rdx + AuditWriteDesc.addr], rax
        mov qword [r14 + rdx + AuditWriteDesc.len], r8
        inc r15d

    .dw_done:
        mov eax, r15d
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // _audit_append_delta_reg(rdi=AuditState*, rsi=reg_idx, rdx=old_val, rcx=new_val) -> rax=1_ok_or_0
    // Compact v2 encoding: 1B tag (= reg_idx < 27) + ULEB128(old_val ^ new_val)
    _audit_append_delta_reg:
        mov r8, qword [rdi + AuditState.delta_len]
        lea r9, [r8 + 11]               // max 1B tag + 10B uleb128
        cmp r9, AUDIT_DELTA_CAP
        ja .adr_fail
        mov r10, qword [rdi + AuditState.delta_buf]
        add r10, r8
        mov byte [r10], sil
        inc r10
        mov rax, rdx
        xor rax, rcx                    // xor_delta = old ^ new
    .adr_uleb:
        mov r9b, al
        shr rax, 7
        test rax, rax
        jz .adr_uleb_last
        or r9b, 0x80
        mov byte [r10], r9b
        inc r10
        jmp .adr_uleb
    .adr_uleb_last:
        mov byte [r10], r9b
        inc r10
        sub r10, qword [rdi + AuditState.delta_buf]
        mov qword [rdi + AuditState.delta_len], r10
        mov eax, 1
        ret
    .adr_fail:
        xor eax, eax
        ret

    // _audit_append_delta_mem(rdi=AuditState*, rsi=addr, rdx=len, rcx=old_ptr, r8=new_ptr, r9=mem_flags) -> rax=1_ok_or_0
    // Compact v2 encoding: 1B tag (0x80|DELTA_MEM) + u32 payload_bytes + KdbrDeltaMemHdr + [old+new unless DMEM_ZERO_PAGE]
    _audit_append_delta_mem:
        push rbx
        push r12
        mov r10, qword [rdi + AuditState.delta_len]
        mov eax, sch.KdbrDeltaMemHdr.SIZE
        test r9d, sch.DMEM_ZERO_PAGE
        jnz .adm_sz_ok
        lea rax, [rdx + rdx + sch.KdbrDeltaMemHdr.SIZE]
    .adm_sz_ok:
        lea r11, [r10 + 5 + rax]
        cmp r11, AUDIT_DELTA_CAP
        ja .adm_fail
        mov rbx, qword [rdi + AuditState.delta_buf]
        add rbx, r10
        mov byte  [rbx + 0], 0x80 | sch.DELTA_MEM
        mov dword [rbx + 1], eax
        mov qword [rbx + 5 + sch.KdbrDeltaMemHdr.addr], rsi
        mov dword [rbx + 5 + sch.KdbrDeltaMemHdr.len], edx
        mov dword [rbx + 5 + sch.KdbrDeltaMemHdr.mem_flags], r9d
        test r9d, sch.DMEM_ZERO_PAGE
        jnz .adm_ok
        lea r12, [rbx + 5 + sch.KdbrDeltaMemHdr.SIZE]
        // Copy old_bytes[len]
        xor eax, eax
    .adm_old:
        cmp rax, rdx
        jae .adm_new_init
        mov r10b, byte [rcx + rax]
        mov byte [r12 + rax], r10b
        inc rax
        jmp .adm_old
    .adm_new_init:
        add r12, rdx
        xor eax, eax
    .adm_new:
        cmp rax, rdx
        jae .adm_ok
        mov r10b, byte [r8 + rax]
        mov byte [r12 + rax], r10b
        inc rax
        jmp .adm_new
    .adm_ok:
        mov qword [rdi + AuditState.delta_len], r11
        mov eax, 1
        pop r12
        pop rbx
        ret
    .adm_fail:
        xor eax, eax
        pop r12
        pop rbx
        ret

    // _audit_append_delta_xstate(rdi=AuditState*, rsi=offset, rdx=len, rcx=old_ptr, r8=new_ptr) -> rax=1_ok_or_0
    _audit_append_delta_xstate:
        push rbx
        mov r9, qword [rdi + AuditState.delta_len]
        lea rax, [rdx + rdx + sch.KdbrDeltaXstateHdr.SIZE]
        lea r10, [r9 + 5 + rax]
        cmp r10, AUDIT_DELTA_CAP
        ja .adx_fail
        mov rbx, qword [rdi + AuditState.delta_buf]
        add rbx, r9
        mov byte  [rbx + 0], 0x80 | sch.DELTA_XSTATE
        mov dword [rbx + 1], eax
        mov dword [rbx + 5 + sch.KdbrDeltaXstateHdr.offset], esi
        mov dword [rbx + 5 + sch.KdbrDeltaXstateHdr.len], edx
        lea r11, [rbx + 5 + sch.KdbrDeltaXstateHdr.SIZE]
        xor eax, eax
    .adx_old:
        cmp rax, rdx
        jae .adx_new_init
        mov r9b, byte [rcx + rax]
        mov byte [r11 + rax], r9b
        inc rax
        jmp .adx_old
    .adx_new_init:
        add r11, rdx
        xor eax, eax
    .adx_new:
        cmp rax, rdx
        jae .adx_ok
        mov r9b, byte [r8 + rax]
        mov byte [r11 + rax], r9b
        inc rax
        jmp .adx_new
    .adx_ok:
        mov qword [rdi + AuditState.delta_len], r10
        mov eax, 1
        pop rbx
        ret
    .adx_fail:
        xor eax, eax
        pop rbx
        ret

    // _audit_append_delta_unk(rdi=AuditState*, rsi=addr, rdx=len, rcx=reason, r8=syscall_nr) -> rax=1_ok_or_0
    _audit_append_delta_unk:
        mov r9, qword [rdi + AuditState.delta_len]
        lea r10, [r9 + 5 + sch.KdbrDeltaMemUnknown.SIZE]
        cmp r10, AUDIT_DELTA_CAP
        ja .adu_fail
        mov rax, qword [rdi + AuditState.delta_buf]
        add rax, r9
        mov byte  [rax + 0], 0x80 | sch.DELTA_MEM_UNKNOWN
        mov dword [rax + 1], sch.KdbrDeltaMemUnknown.SIZE
        mov qword [rax + 5 + sch.KdbrDeltaMemUnknown.addr], rsi
        mov qword [rax + 5 + sch.KdbrDeltaMemUnknown.len], rdx
        mov dword [rax + 5 + sch.KdbrDeltaMemUnknown.reason], ecx
        mov dword [rax + 5 + sch.KdbrDeltaMemUnknown.syscall_nr], r8d
        mov qword [rdi + AuditState.delta_len], r10
        inc dword [rdi + AuditState.unknown_cnt]
        mov eax, 1
        ret
    .adu_fail:
        xor eax, eax
        ret

    // _audit_append_delta_stop(rdi=AuditState*, rsi=stop_kind, rdx=code, rcx=val0, r8=val1) -> rax=1_ok_or_0
    _audit_append_delta_stop:
        mov r9, qword [rdi + AuditState.delta_len]
        lea r10, [r9 + 5 + sch.KdbrDeltaStop.SIZE]
        cmp r10, AUDIT_DELTA_CAP
        ja .ads_fail
        mov rax, qword [rdi + AuditState.delta_buf]
        add rax, r9
        mov byte  [rax + 0], 0x80 | sch.DELTA_STOP_EVENT
        mov dword [rax + 1], sch.KdbrDeltaStop.SIZE
        mov dword [rax + 5 + sch.KdbrDeltaStop.stop_kind], esi
        mov dword [rax + 5 + sch.KdbrDeltaStop.code], edx
        mov qword [rax + 5 + sch.KdbrDeltaStop.val0], rcx
        mov qword [rax + 5 + sch.KdbrDeltaStop.val1], r8
        mov qword [rdi + AuditState.delta_len], r10
        mov eax, 1
        ret
    .ads_fail:
        xor eax, eax
        ret

    // _audit_mark_dirty(rdi=AuditState*, rsi=addr, rdx=len)
    // Marks tracked_pages overlapping [addr, addr+len) in dirty_page_mask.
    _audit_mark_dirty:
        test rdx, rdx
        jz .md_done
        mov r8, rsi
        and r8, -4096                   // p_start
        lea r9, [rsi + rdx + 4095]
        and r9, -4096                   // p_end
        mov r10d, dword [rdi + AuditState.tracked_cnt]
    .md_page:
        cmp r8, r9
        jae .md_done
        xor ecx, ecx
    .md_find:
        cmp ecx, r10d
        jae .md_next
        cmp qword [rdi + AuditState.tracked_pages + rcx * 8], r8
        je .md_hit
        inc ecx
        jmp .md_find
    .md_hit:
        mov eax, ecx
        shr eax, 6
        and ecx, 63
        bts qword [rdi + AuditState.dirty_page_mask + rax * 8], rcx
    .md_next:
        add r8, 4096
        jmp .md_page
    .md_done:
        ret

    // _audit_save_cur_thread(rdi=AuditState*)
    _audit_save_cur_thread:
        push rbx
        push r12
        mov rbx, rdi
        mov eax, dword [rbx + AuditState.cur_tid_idx]
        imul rax, rax, AuditThread.SIZE
        add rax, qword [rbx + AuditState.threads_ptr]
        mov r12, rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [r12 + AuditThread.tid], eax
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [r12 + AuditThread.source_id], eax
        mov eax, dword [rbx + AuditState.pending_sig]
        mov dword [r12 + AuditThread.pending_sig], eax
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [r12 + AuditThread.step_idx], rax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [r12 + AuditThread.next_seq], rax
        mov rax, qword [rbx + AuditState.snap_epoch]
        mov qword [r12 + AuditThread.snap_epoch], rax
        lea rdi, [r12 + AuditThread.regs_prev]
        lea rsi, [rbx + AuditState.regs_prev]
        mov edx, pt.UserRegsX64.SIZE
        call mem.copy
        mov rax, qword [rbx + AuditState.dirty_page_mask + 0]
        mov qword [r12 + AuditThread.dirty_page_mask + 0], rax
        mov rax, qword [rbx + AuditState.dirty_page_mask + 8]
        mov qword [r12 + AuditThread.dirty_page_mask + 8], rax
        mov rax, qword [rbx + AuditState.dirty_page_mask + 16]
        mov qword [r12 + AuditThread.dirty_page_mask + 16], rax
        mov rax, qword [rbx + AuditState.dirty_page_mask + 24]
        mov qword [r12 + AuditThread.dirty_page_mask + 24], rax
        pop r12
        pop rbx
        ret

    // _audit_load_thread(rdi=AuditState*, rsi=tid_idx)
    _audit_load_thread:
        push rbx
        push r12
        mov rbx, rdi
        mov dword [rbx + AuditState.cur_tid_idx], esi
        mov rcx, rsi
        shl rcx, 12                     // * 4096 xstate slot
        add rcx, qword [rbx + AuditState.xstate_slots_ptr]
        mov qword [rbx + AuditState.xstate_prev], rcx
        imul rax, rsi, AuditThread.SIZE
        add rax, qword [rbx + AuditState.threads_ptr]
        mov r12, rax
        mov eax, dword [r12 + AuditThread.tid]
        mov dword [rbx + AuditState.pid], eax
        mov eax, dword [r12 + AuditThread.source_id]
        mov dword [rbx + AuditState.cur_source_id], eax
        mov eax, dword [r12 + AuditThread.pending_sig]
        mov dword [rbx + AuditState.pending_sig], eax
        mov rax, qword [r12 + AuditThread.step_idx]
        mov qword [rbx + AuditState.step_idx], rax
        mov rax, qword [r12 + AuditThread.next_seq]
        mov qword [rbx + AuditState.next_seq], rax
        mov rax, qword [r12 + AuditThread.snap_epoch]
        mov qword [rbx + AuditState.snap_epoch], rax
        mov rax, qword [r12 + AuditThread.dirty_page_mask + 0]
        mov qword [rbx + AuditState.dirty_page_mask + 0], rax
        mov rax, qword [r12 + AuditThread.dirty_page_mask + 8]
        mov qword [rbx + AuditState.dirty_page_mask + 8], rax
        mov rax, qword [r12 + AuditThread.dirty_page_mask + 16]
        mov qword [rbx + AuditState.dirty_page_mask + 16], rax
        mov rax, qword [r12 + AuditThread.dirty_page_mask + 24]
        mov qword [rbx + AuditState.dirty_page_mask + 24], rax
        lea rdi, [rbx + AuditState.regs_prev]
        lea rsi, [r12 + AuditThread.regs_prev]
        mov edx, pt.UserRegsX64.SIZE
        call mem.copy
        pop r12
        pop rbx
        ret

    // _audit_read_insn_cached(rdi=AuditState*, rsi=rip, rdx=out_15b) -> rax=avail_bytes
    _audit_read_insn_cached:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx
        // If near page boundary (offset > 4080), fall back to direct read_mem
        mov rax, r12
        and eax, 4095
        cmp eax, 4080
        ja .ric_direct
        mov rcx, r12
        and rcx, -4096
        cmp rcx, qword [rbx + AuditState.code_cache_page]
        je .ric_hit
        // Refill 4096B code page cache
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, rcx
        mov rdx, qword [rbx + AuditState.code_cache_ptr]
        mov ecx, 4096
        call tmem.read_mem
        cmp rax, 4096
        jne .ric_direct
        mov rax, r12
        and rax, -4096
        mov qword [rbx + AuditState.code_cache_page], rax
    .ric_hit:
        mov rax, r12
        and eax, 4095
        mov rsi, qword [rbx + AuditState.code_cache_ptr]
        add rsi, rax
        mov rax, qword [rsi]
        mov qword [r13], rax
        mov rax, qword [rsi + 7]
        mov qword [r13 + 7], rax
        mov eax, 15
        pop r13
        pop r12
        pop rbx
        ret
    .ric_direct:
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, r12
        mov rdx, r13
        mov ecx, 15
        call tmem.read_mem
        test rax, rax
        jg .ric_ret
        xor eax, eax
    .ric_ret:
        pop r13
        pop r12
        pop rbx
        ret

    // audit_flush_deltas(rdi=AuditState*) -> rax=KTR_OK or err
    // Compresses delta body with LZ4 when beneficial; writes KDBR_DELTA_VERSION (v2).
    audit_flush_deltas:
        push rbx
        push r12
        push r13
        mov rbx, rdi
        cmp dword [rbx + AuditState.delta_steps], 0
        je .fd_ok

        mov r12, qword [rbx + AuditState.delta_buf]
        mov r13, qword [rbx + AuditState.delta_len]
        sub r13, sch.KdbrDeltaChunkHdr.SIZE         // raw_body_len

        // Fill common KdbrDeltaChunkHdr fields in delta_buf
        mov dword [r12 + sch.KdbrDeltaChunkHdr.magic], sch.KDBR_DELTA_MAGIC
        mov word  [r12 + sch.KdbrDeltaChunkHdr.version], sch.KDBR_DELTA_VERSION
        mov word  [r12 + sch.KdbrDeltaChunkHdr.flags], 0
        mov ecx, dword [rbx + AuditState.delta_steps]
        mov dword [r12 + sch.KdbrDeltaChunkHdr.step_count], ecx
        mov dword [r12 + sch.KdbrDeltaChunkHdr.reserved], r13d  // uncompressed body bytes
        mov rcx, qword [rbx + AuditState.delta_first_step]
        mov qword [r12 + sch.KdbrDeltaChunkHdr.first_step], rcx
        mov rcx, qword [rbx + AuditState.delta_last_step]
        mov qword [r12 + sch.KdbrDeltaChunkHdr.last_step], rcx

        // Try LZ4 compression of body [r12 + 32 .. r12 + 32 + r13) into lz4_buf + 32
        lea rdi, [r12 + sch.KdbrDeltaChunkHdr.SIZE]
        mov rsi, r13
        mov rdx, qword [rbx + AuditState.lz4_buf]
        add rdx, sch.KdbrDeltaChunkHdr.SIZE
        mov ecx, AUDIT_DELTA_CAP
        call lz4.lz4_compress_block
        test rax, rax
        js .fd_raw
        cmp rax, r13
        jae .fd_raw

        // LZ4 beat raw: copy 32B header to lz4_buf, set KDBR_DELTA_FL_LZ4
        mov rdx, qword [rbx + AuditState.lz4_buf]
        mov rcx, qword [r12 + 0]
        mov qword [rdx + 0], rcx
        mov rcx, qword [r12 + 8]
        mov qword [rdx + 8], rcx
        mov rcx, qword [r12 + 16]
        mov qword [rdx + 16], rcx
        mov rcx, qword [r12 + 24]
        mov qword [rdx + 24], rcx
        mov word [rdx + sch.KdbrDeltaChunkHdr.flags], sch.KDBR_DELTA_FL_LZ4

        lea rdi, [rbx + AuditState.ktr_writer]
        mov esi, fmt.KTR_CHUNK_BLOB
        mov edx, dword [rbx + AuditState.cur_source_id]
        mov rcx, qword [rbx + AuditState.lz4_buf]
        lea r8, [rax + sch.KdbrDeltaChunkHdr.SIZE]
        call ktrw.ktr_writer_write_meta
        jmp .fd_after

    .fd_raw:
        lea rdi, [rbx + AuditState.ktr_writer]
        mov esi, fmt.KTR_CHUNK_BLOB
        mov edx, dword [rbx + AuditState.cur_source_id]
        mov rcx, r12
        mov r8, qword [rbx + AuditState.delta_len]
        call ktrw.ktr_writer_write_meta

    .fd_after:
        test rax, rax
        js .fd_ret
        mov qword [rbx + AuditState.delta_len], sch.KdbrDeltaChunkHdr.SIZE
        mov dword [rbx + AuditState.delta_steps], 0
    .fd_ok:
        xor eax, eax
    .fd_ret:
        pop r13
        pop r12
        pop rbx
        ret

    // audit_write_keyframe(rdi=AuditState*) -> rax=KTR_OK or err
    // Emits KTR_CHUNK_REG_IMAGE + KTR_CHUNK_PAGE_IMAGE for each tracked page + EVT_SNAPSHOT.
    audit_write_keyframe:
        push rbx
        push r12
        push r13
        push r14
        sub rsp, 80                     // [rsp+0..63]=KtrEvent
        mov rbx, rdi

        // Flush pending deltas before keyframe so chunk ordering is clean
        mov rdi, rbx
        call audit_flush_deltas
        test rax, rax
        js .wk_ret

        // Build register snapshot payload in page_tmp (cap >= 4160 >= 40+16+216+2688=2960)
        mov r12, qword [rbx + AuditState.page_tmp]
        mov eax, dword [rbx + AuditState.pid]
        mov dword [r12 + ev.KtrSnapshotRegHdr.actor_id], eax
        mov dword [r12 + ev.KtrSnapshotRegHdr.isa_id], sch.KDBR_ISA_X86_64
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [r12 + ev.KtrSnapshotRegHdr.source_id], eax
        mov ecx, dword [rbx + AuditState.xstate_size]
        lea edx, [ecx + pt.UserRegsX64.SIZE + sch.KdbrRegSnapExt.SIZE]
        mov dword [r12 + ev.KtrSnapshotRegHdr.reg_bytes], edx
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [r12 + ev.KtrSnapshotRegHdr.source_seq], rax
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [r12 + ev.KtrSnapshotRegHdr.local_tick], rax
        mov rax, qword [rbx + AuditState.snap_epoch]
        mov qword [r12 + ev.KtrSnapshotRegHdr.snapshot_epoch], rax

        // Extension header at +40
        mov edx, sch.REG_KNOWN_GP | sch.REG_KNOWN_EXACT
        test ecx, ecx
        jz .wk_no_xs_mask
        or rdx, sch.REG_KNOWN_XSTATE
    .wk_no_xs_mask:
        mov qword [r12 + 40 + sch.KdbrRegSnapExt.known_mask], rdx
        mov dword [r12 + 40 + sch.KdbrRegSnapExt.xstate_bytes], ecx
        mov dword [r12 + 40 + sch.KdbrRegSnapExt.reserved], 0

        // Copy UserRegsX64 (216 bytes) at +56
        lea rdi, [r12 + 56]
        lea rsi, [rbx + AuditState.regs_prev]
        mov edx, pt.UserRegsX64.SIZE
        call mem.copy

        // Copy xstate bytes at +272
        mov r13d, dword [rbx + AuditState.xstate_size]
        test r13d, r13d
        jz .wk_emit_reg
        lea rdi, [r12 + 56 + pt.UserRegsX64.SIZE]
        mov rsi, qword [rbx + AuditState.xstate_prev]
        mov edx, r13d
        call mem.copy

    .wk_emit_reg:
        lea rdi, [rbx + AuditState.ktr_writer]
        mov esi, fmt.KTR_CHUNK_REG_IMAGE
        mov edx, dword [rbx + AuditState.cur_source_id]
        mov rcx, r12
        lea r8, [r13 + 56 + pt.UserRegsX64.SIZE]
        call ktrw.ktr_writer_write_meta
        test rax, rax
        js .wk_ret

        // Snapshot tracked writable pages:
        //   snap_epoch == 0: emit initial state of all tracked pages
        //   snap_epoch > 0:  emit ONLY pages marked dirty since last keyframe (zero redundant 4 KiB snapshots!)
        xor r13d, r13d
        mov r14d, dword [rbx + AuditState.tracked_cnt]
    .wk_page_loop:
        cmp r13d, r14d
        jae .wk_clear_dirty
        cmp qword [rbx + AuditState.snap_epoch], 0
        je .wk_page_do
        mov eax, r13d
        shr eax, 6
        mov ecx, r13d
        and ecx, 63
        bt qword [rbx + AuditState.dirty_page_mask + rax * 8], rcx
        jnc .wk_page_next
    .wk_page_do:
        mov rsi, qword [rbx + AuditState.tracked_pages + r13 * 8]
        mov edi, dword [rbx + AuditState.pid]
        lea rdx, [r12 + ev.KtrSnapshotPageHdr.SIZE]
        mov ecx, sch.KDBR_PAGE_SIZE
        call tmem.read_mem
        cmp rax, sch.KDBR_PAGE_SIZE
        jne .wk_page_next               // skip unmapped/unreadable pages

        // Check if page is all zeros -> SNAP_PAGE_ZERO optimization
        lea rdi, [r12 + ev.KtrSnapshotPageHdr.SIZE]
        mov ecx, 512                    // 4096 / 8 qwords
        xor eax, eax
    .wk_zchk:
        or rax, qword [rdi]
        add rdi, 8
        dec ecx
        jnz .wk_zchk

        mov dword [r12 + ev.KtrSnapshotPageHdr.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov dword [r12 + ev.KtrSnapshotPageHdr.mapping_epoch], 0
        mov rcx, qword [rbx + AuditState.tracked_pages + r13 * 8]
        mov qword [r12 + ev.KtrSnapshotPageHdr.page_addr], rcx
        mov rcx, qword [rbx + AuditState.snap_epoch]
        mov qword [r12 + ev.KtrSnapshotPageHdr.snapshot_epoch], rcx
        test rax, rax
        jz .wk_page_zero
        mov dword [r12 + ev.KtrSnapshotPageHdr.page_flags], ev.SNAP_PAGE_FULL
        mov dword [r12 + ev.KtrSnapshotPageHdr.data_bytes], sch.KDBR_PAGE_SIZE
        mov r8d, ev.KtrSnapshotPageHdr.SIZE + sch.KDBR_PAGE_SIZE
        jmp .wk_page_write
    .wk_page_zero:
        mov dword [r12 + ev.KtrSnapshotPageHdr.page_flags], ev.SNAP_PAGE_ZERO
        mov dword [r12 + ev.KtrSnapshotPageHdr.data_bytes], 0
        mov r8d, ev.KtrSnapshotPageHdr.SIZE
    .wk_page_write:
        lea rdi, [rbx + AuditState.ktr_writer]
        mov esi, fmt.KTR_CHUNK_PAGE_IMAGE
        mov edx, dword [rbx + AuditState.cur_source_id]
        mov rcx, r12
        call ktrw.ktr_writer_write_meta
        test rax, rax
        js .wk_ret
    .wk_page_next:
        inc r13d
        jmp .wk_page_loop

    .wk_clear_dirty:
        xor eax, eax
        mov qword [rbx + AuditState.dirty_page_mask + 0], rax
        mov qword [rbx + AuditState.dirty_page_mask + 8], rax
        mov qword [rbx + AuditState.dirty_page_mask + 16], rax
        mov qword [rbx + AuditState.dirty_page_mask + 24], rax

    .wk_emit_ev:
        // Emit EVT_SNAPSHOT into event stream
        mov rdi, rsp
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + ev.KtrEvent.kind], ev.EVT_SNAPSHOT
        mov word  [rsp + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + ev.KtrEvent.actor_id], eax
        mov dword [rsp + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + ev.KtrEvent.pc], rax
        mov rax, qword [rbx + AuditState.snap_epoch]
        mov qword [rsp + ev.KtrEvent.value], rax
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        mov rsi, rsp
        call ktrw.ktr_writer_append_event
        test rax, rax
        js .wk_ret
        inc qword [rbx + AuditState.snap_epoch]
        inc dword [rbx + AuditState.total_kf_written]
        xor eax, eax
    .wk_ret:
        add rsp, 80
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // audit_record_run(rdi=AuditCfg*, rsi=AuditStats*) -> rax=0_ok_or_neg_err
    audit_record_run:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        // Local frame (368 bytes):
        //   [rsp+0..63]    KtrWriterCfg
        //   [rsp+64..127]  KtrEvent
        //   [rsp+128..159] X86DecodeCtx
        //   [rsp+160..191] AuditWriteDesc[2]
        //   [rsp+192..207] insn_bytes[16]
        //   [rsp+208..335] siginfo_t[128]
        //   [rsp+336]      wstatus (u32)
        //   [rsp+340]      delta_count (u32)
        //   [rsp+344]      step_hdr_off (u64)
        //   [rsp+352]      syscall_pre_addr (u64)
        //   [rsp+360]      syscall_pre_len (u64)
        //   [rsp+368]      syscall_nr (u64)
        //   [rsp+376]      is_syscall (u32) / is_simd (u32)
        //   [rsp+384]      writes_cnt (u32) / write_ok_mask (u32)
        //   [rsp+392]      AuditStats*
        //   [rsp+400]      AuditCfg*
        sub rsp, 416
        mov qword [rsp + 400], rdi
        mov qword [rsp + 392], rsi

        // Zero AuditStats
        mov rdi, rsi
        mov esi, AuditStats.SIZE
        call mem.zero
        mov rdi, qword [rsp + 392]
        mov dword [rdi + AuditStats.exit_code], -1

        // Validate work_buf >= 1 MiB
        mov r12, qword [rsp + 400]
        cmp qword [r12 + AuditCfg.work_cap], 1048576
        jb .ar_err_inval

        // Partition work_buf (fits inside 1 MiB = 1,048,576B):
        //   +0       AuditState (3128B, aligned 4096)
        //   +4096    ev_buf (65536B = 1024 KtrEvents)
        //   +69632   enc_buf (327680B = 320 KiB)
        //   +397312  delta_buf (262144B = 256 KiB)
        //   +659456  lz4_buf (270336B = 264 KiB)
        //   +929792  page_tmp (8192B)
        //   +937984  pre_buf (4096B)
        //   +942080  post_buf (4096B)
        //   +946176  code_cache (4096B)
        //   +950272  threads (16 * 288 = 4608B, aligned 8192)
        //   +958464  xstate_curr (4096B)
        //   +962560  xstate_slots (16 * 4096 = 65536B)
        //   Total:   1,028,096B <= 1,048,576B
        mov rbx, qword [r12 + AuditCfg.work_buf]
        mov rdi, rbx
        mov esi, AuditState.SIZE
        call mem.zero

        lea rax, [rbx + 397312]
        mov qword [rbx + AuditState.delta_buf], rax
        mov qword [rbx + AuditState.delta_len], sch.KdbrDeltaChunkHdr.SIZE
        lea rax, [rbx + 659456]
        mov qword [rbx + AuditState.lz4_buf], rax
        lea rax, [rbx + 929792]
        mov qword [rbx + AuditState.page_tmp], rax
        lea rax, [rbx + 937984]
        mov qword [rbx + AuditState.pre_buf], rax
        lea rax, [rbx + 942080]
        mov qword [rbx + AuditState.post_buf], rax
        lea rax, [rbx + 946176]
        mov qword [rbx + AuditState.code_cache_ptr], rax
        mov qword [rbx + AuditState.code_cache_page], 0
        lea rax, [rbx + 950272]
        mov qword [rbx + AuditState.threads_ptr], rax
        mov rdi, rax
        mov esi, AUDIT_MAX_THREADS * AuditThread.SIZE
        call mem.zero
        lea rax, [rbx + 958464]
        mov qword [rbx + AuditState.xstate_curr], rax
        lea rax, [rbx + 962560]
        mov qword [rbx + AuditState.xstate_slots_ptr], rax
        mov qword [rbx + AuditState.xstate_prev], rax

        // Configure keyframe interval (default 4096) & max_steps (0 => unlimited streaming!)
        mov rax, qword [r12 + AuditCfg.keyframe_interval]
        test rax, rax
        jnz .ar_have_kf
        mov eax, 4096
    .ar_have_kf:
        mov qword [rbx + AuditState.kf_interval], rax
        mov rax, qword [r12 + AuditCfg.max_steps]
        test rax, rax
        jnz .ar_have_ms
        mov rax, -1                     // unlimited streaming
    .ar_have_ms:
        mov qword [rbx + AuditState.max_steps], rax

        // Discover host XSAVE size
        call _audit_discover_xstate_size
        cmp eax, sch.KDBR_MAX_XSTATE_BYTES
        jbe .ar_xs_ok
        mov eax, sch.KDBR_MAX_XSTATE_BYTES
    .ar_xs_ok:
        mov dword [rbx + AuditState.xstate_size], eax

        // Open output .ktr file
        mov rdi, qword [r12 + AuditCfg.out_ktr_path]
        mov esi, 1                      // O_RDWR | O_CREAT | O_TRUNC
        call kio.ktr_linux_open
        test rax, rax
        js .ar_err_io
        mov qword [rbx + AuditState.ktr_file + kio.KtrLinuxFile.fd], rax
        mov qword [rbx + AuditState.ktr_file + kio.KtrLinuxFile.write_pos], 0

        // Init KtrWriter
        lea rdi, [rsp + 0]
        mov esi, ktrw.KtrWriterCfg.SIZE
        call mem.zero
        lea rax, [rel kio.ktr_linux_io_vtable]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.io_vtable], rax
        lea rax, [rbx + AuditState.ktr_file]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.io_ctx], rax
        lea rax, [rbx + 4096]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.ev_buf], rax
        mov dword [rsp + 0 + ktrw.KtrWriterCfg.ev_cap], 1024
        lea rax, [rbx + 69632]
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.enc_buf], rax
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.enc_cap], 327680
        mov dword [rsp + 0 + ktrw.KtrWriterCfg.codec_mode], fmt.KTR_CODEC_COLUMNAR
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.session_id_lo], 0x4b44425245433031
        mov qword [rsp + 0 + ktrw.KtrWriterCfg.session_id_hi], 0x0000000000000001
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 0]
        call ktrw.ktr_writer_init
        test rax, rax
        js .ar_close_err

        // Launch child under ptrace(PTRACE_TRACEME)
        call psys.fork
        test rax, rax
        js .ar_close_err
        jz .ar_child

        // Parent: save child pid and wait for initial exec SIGTRAP
        mov dword [rbx + AuditState.pid], eax
        mov dword [rbx + AuditState.cur_source_id], sch.KDBR_SRC_AUDIT
        mov dword [rbx + AuditState.cur_tid_idx], 0
        mov dword [rbx + AuditState.thread_count], 1
        mov dword [rbx + AuditState.alive_threads], 1
        mov dword [rbx + AuditState.quantum_left], AUDIT_MT_QUANTUM
        mov rcx, qword [rbx + AuditState.threads_ptr]
        mov dword [rcx + AuditThread.tid], eax
        mov dword [rcx + AuditThread.source_id], sch.KDBR_SRC_AUDIT
        mov dword [rcx + AuditThread.alive], 1

        mov edi, eax
        lea rsi, [rsp + 336]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        test rax, rax
        js .ar_close_err

        // Set PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL | PTRACE_O_TRACECLONE
        mov edi, pt.PTRACE_SETOPTIONS
        mov esi, dword [rbx + AuditState.pid]
        xor edx, edx
        mov ecx, pt.PTRACE_O_TRACESYSGOOD | pt.PTRACE_O_EXITKILL | pt.PTRACE_O_TRACECLONE
        call psys.ptrace

        // Read initial /proc/<pid>/maps for writable private pages
        mov edi, dword [rbx + AuditState.pid]
        lea rsi, [rbx + AuditState.tracked_pages]
        mov edx, sch.KDBR_MAX_TRACKED_PAGES
        mov rcx, qword [rbx + AuditState.page_tmp]
        call audit_read_maps
        mov dword [rbx + AuditState.tracked_cnt], eax

        // Read initial GP regs & xstate
        mov edi, dword [rbx + AuditState.pid]
        lea rsi, [rbx + AuditState.regs_prev]
        call ptc.get_regs
        test rax, rax
        js .ar_kill_err

        mov edx, dword [rbx + AuditState.xstate_size]
        test edx, edx
        jz .ar_init_kf
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, qword [rbx + AuditState.xstate_prev]
        call xs.fetch_xstate
        test rax, rax
        jns .ar_init_kf
        mov dword [rbx + AuditState.xstate_size], 0

    .ar_init_kf:
        // Record start timestamp
        call kio.ktr_linux_now_ns
        mov qword [rbx + AuditState.start_ns], rax

        // Emit keyframe 0 (initial state before step 0)
        mov rdi, rbx
        call audit_write_keyframe
        test rax, rax
        js .ar_kill_err

        // ---- MAIN SINGLE-STEP AUDIT LOOP ----
    .ar_step_loop:
        mov rax, qword [rbx + AuditState.total_steps_all]
        cmp rax, qword [rbx + AuditState.max_steps]
        jae .ar_finish_kill

        // Flush delta buffer if near capacity or step count near KDBR_MAX_BLOB_STEPS
        cmp qword [rbx + AuditState.delta_len], AUDIT_DELTA_FLUSH
        jae .ar_do_flush
        cmp dword [rbx + AuditState.delta_steps], sch.KDBR_MAX_BLOB_STEPS - 4
        jb .ar_no_flush
    .ar_do_flush:
        mov rdi, rbx
        call audit_flush_deltas
        test rax, rax
        js .ar_kill_err
    .ar_no_flush:
        // Read up to 15 instruction bytes at current RIP (via 4 KiB code page cache)
        mov rdi, rbx
        mov rsi, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        lea rdx, [rsp + 192]
        call _audit_read_insn_cached
        mov r13, rax                    // avail bytes

    .ar_decode:
        lea rax, [rsp + 192]
        mov qword [rsp + 128 + t.X86DecodeCtx.bytes], rax
        mov qword [rsp + 128 + t.X86DecodeCtx.avail], r13
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 128 + t.X86DecodeCtx.address], rax
        mov byte  [rsp + 128 + t.X86DecodeCtx.mode], 64
        mov byte  [rsp + 128 + t.X86DecodeCtx.flags], 0
        lea rdi, [rsp + 128]
        lea rsi, [rbx + AuditState.insn]
        call x86dec.x86_decode

        // Check if syscall / SIMD
        mov dword [rsp + 376], 0        // is_syscall
        mov dword [rsp + 380], 0        // is_simd
        mov dword [rsp + 384], 0        // writes_cnt
        mov dword [rsp + 388], 0        // write_ok_mask
        mov qword [rsp + 352], 0        // syscall_pre_addr
        mov qword [rsp + 360], 0        // syscall_pre_len

        cmp byte [rbx + AuditState.insn + t.X86Insn.status], t.X86_OK
        jne .ar_do_step

        cmp byte [rbx + AuditState.insn + t.X86Insn.cf_class], t.CF_SYSCALL
        jne .ar_chk_simd
        mov dword [rsp + 376], 1
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rax]
        mov qword [rsp + 368], rax      // syscall_nr

        // Emit EVT_SYSCALL entry
        mov rdi, rsp
        add rdi, 64
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_SYSCALL
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_ATTEMPTED
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov rax, qword [rsp + 368]
        mov qword [rsp + 64 + ev.KtrEvent.value], rax
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event

        // Pre-read output buffer for known memory-writing syscalls
        mov rax, qword [rsp + 368]
        test rax, rax                   // sys.SYS_READ == 0
        jz .ar_sys_pre_read
        cmp rax, 22                     // SYS_PIPE
        je .ar_sys_pre_pipe
        cmp rax, 293                    // SYS_PIPE2
        je .ar_sys_pre_pipe
        cmp rax, sys.SYS_CLOCK_GETTIME
        je .ar_sys_pre_clk
        jmp .ar_do_step
    .ar_sys_pre_read:
        mov rsi, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rsi]
        mov rcx, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rdx]
        cmp rcx, AUDIT_IO_BUF_CAP
        jbe .ar_sys_pre_do
        mov ecx, AUDIT_IO_BUF_CAP
        jmp .ar_sys_pre_do
    .ar_sys_pre_pipe:
        mov rsi, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rdi]
        mov ecx, 8
        jmp .ar_sys_pre_do
    .ar_sys_pre_clk:
        mov rsi, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rsi]
        mov ecx, 16
    .ar_sys_pre_do:
        mov qword [rsp + 352], rsi
        mov qword [rsp + 360], rcx
        test rcx, rcx
        jz .ar_do_step
        mov edi, dword [rbx + AuditState.pid]
        mov rdx, qword [rbx + AuditState.pre_buf]
        call tmem.read_mem
        jmp .ar_do_step

    .ar_chk_simd:
        test dword [rbx + AuditState.insn + t.X86Insn.feature], AUDIT_FEAT_SIMD
        jz .ar_chk_mem
        mov dword [rsp + 380], 1

    .ar_chk_mem:
        lea rdi, [rbx + AuditState.regs_prev]
        lea rsi, [rbx + AuditState.insn]
        lea rdx, [rsp + 160]
        call audit_detect_writes
        mov dword [rsp + 384], eax
        // Read preimages of predicted memory writes into pre_buf (slot 0 at +0, slot 1 at +64)
        xor r14d, r14d
    .ar_pre_mem:
        cmp r14d, dword [rsp + 384]
        jae .ar_do_step
        mov rcx, r14
        shl rcx, 4
        mov rsi, qword [rsp + 160 + rcx + AuditWriteDesc.addr]
        mov r15, qword [rsp + 160 + rcx + AuditWriteDesc.len]
        mov edi, dword [rbx + AuditState.pid]
        mov rdx, qword [rbx + AuditState.pre_buf]
        mov rax, r14
        shl rax, 6
        add rdx, rax
        mov rcx, r15
        call tmem.read_mem
        cmp rax, r15
        jne .ar_pre_mem_next
        mov eax, 1
        mov ecx, r14d
        shl eax, cl
        or dword [rsp + 388], eax
    .ar_pre_mem_next:
        inc r14d
        jmp .ar_pre_mem

    .ar_do_step:
        // Execute PTRACE_SINGLESTEP
        mov edi, pt.PTRACE_SINGLESTEP
        mov esi, dword [rbx + AuditState.pid]
        xor edx, edx
        mov ecx, dword [rbx + AuditState.pending_sig]
        mov dword [rbx + AuditState.pending_sig], 0
        call psys.ptrace
        test rax, rax
        js .ar_finish_done

        // Wait for stop
        mov edi, dword [rbx + AuditState.pid]
        lea rsi, [rsp + 336]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
        test rax, rax
        js .ar_finish_done

        mov eax, dword [rsp + 336]
        mov ecx, eax
        and ecx, 0x7f
        jz .ar_exited                   // WIFEXITED: (status & 0x7f) == 0
        cmp cl, 0x7f
        jne .ar_signaled                // WIFSIGNALED

        // WIFSTOPPED: stop_sig = (status >> 8) & 0xff, event = (status >> 16)
        mov r15d, eax
        shr r15d, 8
        and r15d, 0xff
        mov ecx, eax
        shr ecx, 16
        cmp ecx, pt.PTRACE_EVENT_CLONE
        je .ar_handle_clone

        // Read post-step registers
        mov edi, dword [rbx + AuditState.pid]
        lea rsi, [rbx + AuditState.regs_curr]
        call ptc.get_regs
        test rax, rax
        js .ar_finish_done

        // Determine if instruction retired or faulted (skip GETSIGINFO on normal SIGTRAP!)
        cmp r15d, pt.SIGTRAP
        je .ar_retired_step

        // Non-SIGTRAP stop: fetch siginfo for fault/signal metadata
        mov edi, pt.PTRACE_GETSIGINFO
        mov esi, dword [rbx + AuditState.pid]
        xor edx, edx
        lea rcx, [rsp + 208]
        call psys.ptrace
        jmp .ar_fault_stop

    .ar_handle_clone:
        // PTRACE_EVENT_CLONE: fetch new_tid, wait for its initial SIGSTOP, register new thread stream!
        mov qword [rsp + 208], 0
        mov edi, pt.PTRACE_GETEVENTMSG
        mov esi, dword [rbx + AuditState.pid]
        xor edx, edx
        lea rcx, [rsp + 208]
        call psys.ptrace
        mov r14, qword [rsp + 208]      // new_tid
        test r14, r14
        jz .ar_clone_resume

        // Wait for new_tid's initial SIGSTOP
        mov edi, r14d
        lea rsi, [rsp + 336]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4

        // Register new thread if slot available
        mov eax, dword [rbx + AuditState.thread_count]
        cmp eax, AUDIT_MAX_THREADS
        jae .ar_clone_resume
        mov r13d, eax                   // new_slot
        inc dword [rbx + AuditState.thread_count]
        inc dword [rbx + AuditState.alive_threads]

        // Flush & save current thread before initializing new thread's keyframe 0
        mov rdi, rbx
        call audit_flush_deltas
        mov rdi, rbx
        call _audit_save_cur_thread

        imul rax, r13, AuditThread.SIZE
        add rax, qword [rbx + AuditState.threads_ptr]
        mov dword [rax + AuditThread.tid], r14d
        lea ecx, [r13d + sch.KDBR_SRC_AUDIT_BASE]
        mov dword [rax + AuditThread.source_id], ecx
        mov dword [rax + AuditThread.alive], 1
        mov dword [rax + AuditThread.pending_sig], 0
        mov qword [rax + AuditThread.step_idx], 0
        mov qword [rax + AuditThread.next_seq], 0
        mov qword [rax + AuditThread.snap_epoch], 0

        // Load new thread into AuditState, capture its initial regs/xstate & emit its keyframe 0
        mov r15d, dword [rbx + AuditState.cur_tid_idx]  // save parent slot
        mov rdi, rbx
        mov esi, r13d
        call _audit_load_thread
        mov edi, r14d
        lea rsi, [rbx + AuditState.regs_prev]
        call ptc.get_regs
        mov edx, dword [rbx + AuditState.xstate_size]
        test edx, edx
        jz .ar_cl_kf
        mov edi, r14d
        mov rsi, qword [rbx + AuditState.xstate_prev]
        call xs.fetch_xstate
    .ar_cl_kf:
        mov rdi, rbx
        call audit_write_keyframe
        mov rdi, rbx
        call _audit_save_cur_thread
        // Restore parent thread and continue single-stepping parent to finish clone syscall!
        mov rdi, rbx
        mov esi, r15d
        call _audit_load_thread

    .ar_clone_resume:
        jmp .ar_do_step

    .ar_retired_step:
        // ---- NORMAL RETIRED INSTRUCTION ----
        // Reserve KdbrStepHdrV2 (16 bytes) in delta_buf
        mov r14, qword [rbx + AuditState.delta_len]
        mov qword [rsp + 344], r14
        add qword [rbx + AuditState.delta_len], sch.KdbrStepHdrV2.SIZE
        mov dword [rsp + 340], 0        // delta_count = 0

        // 1. Diff all 27 u64 registers of UserRegsX64
        xor r13d, r13d
    .ar_diff_reg:
        cmp r13d, 27
        jae .ar_diff_mem
        mov rdx, qword [rbx + AuditState.regs_prev + r13 * 8]
        mov rcx, qword [rbx + AuditState.regs_curr + r13 * 8]
        cmp rdx, rcx
        je .ar_diff_reg_next
        mov rdi, rbx
        mov esi, r13d
        call _audit_append_delta_reg
        test eax, eax
        jz .ar_diff_reg_next
        inc dword [rsp + 340]
    .ar_diff_reg_next:
        inc r13d
        jmp .ar_diff_reg

    .ar_diff_mem:
        // 2. If syscall, handle syscall post-effects; else handle instruction writes
        cmp dword [rsp + 376], 0
        jne .ar_post_syscall

        xor r13d, r13d
    .ar_post_mem:
        cmp r13d, dword [rsp + 384]
        jae .ar_post_xstate
        mov rcx, r13
        shl rcx, 4
        mov r14, qword [rsp + 160 + rcx + AuditWriteDesc.addr]
        mov r15, qword [rsp + 160 + rcx + AuditWriteDesc.len]
        // Read postimage
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, r14
        mov rdx, qword [rbx + AuditState.post_buf]
        mov rax, r13
        shl rax, 6
        add rdx, rax
        mov rcx, r15
        call tmem.read_mem
        cmp rax, r15
        jne .ar_post_mem_next

        // Emit DELTA_MEM
        mov rcx, qword [rbx + AuditState.pre_buf]
        mov r8,  qword [rbx + AuditState.post_buf]
        mov rax, r13
        shl rax, 6
        add rcx, rax
        add r8, rax
        xor r9d, r9d
        mov eax, 1
        push rcx
        mov ecx, r13d
        shl eax, cl
        pop rcx
        test dword [rsp + 388], eax
        jnz .ar_pm_old_ok
        or r9d, sch.DMEM_OLD_UNKNOWN
    .ar_pm_old_ok:
        mov rdi, rbx
        mov rsi, r14
        mov rdx, r15
        call _audit_append_delta_mem
        test eax, eax
        jz .ar_pm_ev
        inc dword [rsp + 340]
        mov rdi, rbx
        mov rsi, r14
        mov rdx, r15
        call _audit_mark_dirty
    .ar_pm_ev:
        // Emit EVT_MEM_ACCESS (EVID_OBSERVED | EVID_COMPLETED | EVID_MEM_WRITE)
        mov rdi, rsp
        add rdi, 64
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED | ev.EVID_MEM_WRITE
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov qword [rsp + 64 + ev.KtrEvent.addr], r14
        // Load up to 8 bytes of new value
        mov r8, qword [rbx + AuditState.post_buf]
        mov rax, r13
        shl rax, 6
        add r8, rax
        mov rax, qword [r8]
        cmp r15, 1
        je .ar_pm_v1
        cmp r15, 2
        je .ar_pm_v2
        cmp r15, 4
        je .ar_pm_v4
        jmp .ar_pm_vset
    .ar_pm_v1:
        and rax, 0xff
        jmp .ar_pm_vset
    .ar_pm_v2:
        and rax, 0xffff
        jmp .ar_pm_vset
    .ar_pm_v4:
        mov eax, eax
    .ar_pm_vset:
        mov qword [rsp + 64 + ev.KtrEvent.value], rax
        // aux = (step_idx << 32) | (len & 0xffffffff)
        mov rax, qword [rbx + AuditState.step_idx]
        shl rax, 32
        mov ecx, r15d
        or rax, rcx
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event
    .ar_post_mem_next:
        inc r13d
        jmp .ar_post_mem

    .ar_post_syscall:
        mov r13, qword [rsp + 368]      // syscall_nr
        mov r14, qword [rbx + AuditState.regs_curr + pt.UserRegsX64.rax] // ret
        xor r15d, r15d                  // extra_evid_flags (EVID_PARTIAL if unknown)

        // Dispatch known syscalls
        test r13, r13                   // sys.SYS_READ == 0
        jz .ar_ps_read
        cmp r13, sys.SYS_WRITE
        je .ar_ps_known_nomem
        cmp r13, 22                     // SYS_PIPE
        je .ar_ps_pipe
        cmp r13, 293                    // SYS_PIPE2
        je .ar_ps_pipe
        cmp r13, sys.SYS_CLOCK_GETTIME
        je .ar_ps_clk
        cmp r13, sys.SYS_MMAP
        je .ar_ps_mmap
        cmp r13, sys.SYS_MUNMAP
        je .ar_ps_known_nomem
        cmp r13, sys.SYS_BRK
        je .ar_ps_known_nomem
        cmp r13, sys.SYS_CLOSE
        je .ar_ps_known_nomem
        cmp r13, sys.SYS_LSEEK
        je .ar_ps_known_nomem
        cmp r13, sys.SYS_MPROTECT
        je .ar_ps_known_nomem
        cmp r13, 39                     // SYS_GETPID
        je .ar_ps_known_nomem
        cmp r13, 56                     // SYS_CLONE
        je .ar_ps_known_nomem
        cmp r13, 24                     // SYS_SCHED_YIELD
        je .ar_ps_known_nomem
        cmp r13, 186                    // SYS_GETTID
        je .ar_ps_known_nomem
        cmp r13, sys.SYS_EXIT
        je .ar_ps_known_nomem
        cmp r13, sys.SYS_EXIT_GROUP
        je .ar_ps_known_nomem

        // Unknown syscall -> explicitly mark unknown memory effect!
        mov r15d, ev.EVID_PARTIAL
        mov rdi, rbx
        xor esi, esi
        mov rdx, -1
        mov ecx, sch.UNK_SYSCALL
        mov r8, r13
        call _audit_append_delta_unk
        test eax, eax
        jz .ar_ps_emit_exit
        inc dword [rsp + 340]
        jmp .ar_ps_emit_exit

    .ar_ps_read:
        test r14, r14
        jle .ar_ps_known_nomem
        mov rcx, r14
        cmp rcx, qword [rsp + 360]
        jbe .ar_ps_cap_buf
        mov rcx, qword [rsp + 360]
        jmp .ar_ps_cap_buf
    .ar_ps_pipe:
        test r14, r14
        js .ar_ps_known_nomem
        mov ecx, 8
        jmp .ar_ps_cap_buf
    .ar_ps_clk:
        test r14, r14
        js .ar_ps_known_nomem
        mov ecx, 16
    .ar_ps_cap_buf:
        // Read postimage [syscall_pre_addr, +rcx)
        push rcx
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, qword [rsp + 352 + 8]
        mov rdx, qword [rbx + AuditState.post_buf]
        call tmem.read_mem
        pop rcx
        cmp rax, rcx
        jne .ar_ps_known_nomem
        push rcx
        mov rdi, rbx
        mov rsi, qword [rsp + 352 + 8]
        mov rdx, rcx
        mov rcx, qword [rbx + AuditState.pre_buf]
        mov r8,  qword [rbx + AuditState.post_buf]
        xor r9d, r9d
        call _audit_append_delta_mem
        pop rcx
        test eax, eax
        jz .ar_ps_mem_ev
        inc dword [rsp + 340]
        mov rdi, rbx
        mov rsi, qword [rsp + 352]
        mov rdx, rcx
        push rcx
        call _audit_mark_dirty
        pop rcx
    .ar_ps_mem_ev:
        // Emit EVT_MEM_ACCESS for kernel write to user buffer
        push rcx
        mov rdi, rsp
        add rdi, 64 + 8
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        pop rcx
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_COMPLETED | ev.EVID_MEM_WRITE
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov rax, qword [rsp + 352]
        mov qword [rsp + 64 + ev.KtrEvent.addr], rax
        mov rax, qword [rbx + AuditState.post_buf]
        mov rax, qword [rax]
        mov qword [rsp + 64 + ev.KtrEvent.value], rax
        mov rax, qword [rbx + AuditState.step_idx]
        shl rax, 32
        or rax, rcx
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event
        jmp .ar_ps_known_nomem

    .ar_ps_mmap:
        // Invalidate code page cache on mmap
        mov qword [rbx + AuditState.code_cache_page], 0
        // If mmap succeeded (ret < 0xfffffffffffff000), add new pages to tracked_pages
        mov rax, 0xfffffffffffff000
        cmp r14, rax
        jae .ar_ps_known_nomem
        mov r8, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rsi]
        cmp r8, 65536
        jbe .ar_ps_mmap_add
        mov r8d, 65536
    .ar_ps_mmap_add:
        lea rdi, [rbx + AuditState.tracked_pages]
        lea rsi, [rbx + AuditState.tracked_cnt]
        mov edx, sch.KDBR_MAX_TRACKED_PAGES
        mov rcx, r14
        call audit_add_pages
        // Compact zero-page delta for newly mapped anonymous page (0 data bytes!)
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.r10]
        test eax, sys.MAP_ANONYMOUS
        jz .ar_ps_known_nomem
        mov rdi, rbx
        mov rsi, r14
        mov edx, 4096
        xor ecx, ecx
        xor r8d, r8d
        mov r9d, sch.DMEM_ZERO_PAGE
        call _audit_append_delta_mem
        test eax, eax
        jz .ar_ps_known_nomem
        inc dword [rsp + 340]
        mov rdi, rbx
        mov rsi, r14
        mov edx, 4096
        call _audit_mark_dirty

    .ar_ps_known_nomem:
    .ar_ps_emit_exit:
        // Emit EVT_SYSCALL exit
        mov rdi, rsp
        add rdi, 64
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_SYSCALL
        mov eax, ev.EVID_OBSERVED | ev.EVID_COMPLETED
        or eax, r15d
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ax
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov qword [rsp + 64 + ev.KtrEvent.value], r14
        mov rax, r13
        shl rax, 32
        mov ecx, dword [rbx + AuditState.step_idx]
        or rax, rcx
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event

    .ar_post_xstate:
        // 3. If SIMD instruction (or step 0, where Linux materializes post-execve PKRU in XSAVE)
        //    and xstate available, diff xstate in 16-byte slices
        cmp dword [rsp + 380], 0
        jne .ar_xs_run
        cmp qword [rbx + AuditState.step_idx], 0
        jne .ar_finalize_step
    .ar_xs_run:
        mov edx, dword [rbx + AuditState.xstate_size]
        test edx, edx
        jz .ar_finalize_step
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, qword [rbx + AuditState.xstate_curr]
        call xs.fetch_xstate
        test rax, rax
        js .ar_finalize_step

        xor r13d, r13d
        mov r14d, dword [rbx + AuditState.xstate_size]
    .ar_xs_loop:
        lea eax, [r13d + 8]
        cmp eax, r14d
        ja .ar_xs_copy
        mov rcx, qword [rbx + AuditState.xstate_prev]
        mov r8,  qword [rbx + AuditState.xstate_curr]
        mov rax, qword [rcx + r13]
        cmp rax, qword [r8 + r13]
        je .ar_xs_next
    .ar_xs_diff:
        mov rdi, rbx
        mov esi, r13d
        mov edx, 8
        add rcx, r13
        add r8, r13
        call _audit_append_delta_xstate
        test eax, eax
        jz .ar_xs_next
        inc dword [rsp + 340]
    .ar_xs_next:
        add r13d, 8
        jmp .ar_xs_loop
    .ar_xs_copy:
        mov rdi, qword [rbx + AuditState.xstate_prev]
        mov rsi, qword [rbx + AuditState.xstate_curr]
        mov edx, dword [rbx + AuditState.xstate_size]
        call mem.copy

    .ar_finalize_step:
        // Fill KdbrStepHdrV2 (16 bytes) at [delta_buf + step_hdr_off]
        mov r14, qword [rbx + AuditState.delta_buf]
        add r14, qword [rsp + 344]
        mov rax, qword [rbx + AuditState.step_idx]
        mov rcx, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [r14 + sch.KdbrStepHdrV2.pc], rcx
        mov ecx, sch.STEP_FL_RETIRED
        cmp dword [rsp + 376], 0
        je .ar_fs_ns
        or ecx, sch.STEP_FL_SYSCALL
    .ar_fs_ns:
        cmp dword [rsp + 380], 0
        je .ar_fs_nx
        or ecx, sch.STEP_FL_XSTATE
    .ar_fs_nx:
        mov word  [r14 + sch.KdbrStepHdrV2.flags], cx
        mov ecx, dword [rsp + 340]
        mov word  [r14 + sch.KdbrStepHdrV2.delta_count], cx
        mov rcx, qword [rbx + AuditState.delta_len]
        sub rcx, qword [rsp + 344]
        mov dword [r14 + sch.KdbrStepHdrV2.step_bytes], ecx

        // Update delta chunk tracking
        cmp dword [rbx + AuditState.delta_steps], 0
        jne .ar_fs_ds
        mov qword [rbx + AuditState.delta_first_step], rax
    .ar_fs_ds:
        mov qword [rbx + AuditState.delta_last_step], rax
        inc dword [rbx + AuditState.delta_steps]

        // Emit EVT_CPU_INSN (EVID_OBSERVED | EVID_RETIRED | EVID_COMPLETED)
        mov rdi, rsp
        add rdi, 64
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_CPU_INSN
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_RETIRED | ev.EVID_COMPLETED
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        movzx eax, byte [rbx + AuditState.insn + t.X86Insn.length]
        movzx ecx, byte [rbx + AuditState.insn + t.X86Insn.cf_class]
        shl ecx, 8
        or eax, ecx
        mov qword [rsp + 64 + ev.KtrEvent.value], rax
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event

        // Advance regs_prev = regs_curr, step_idx++, total_steps_all++
        lea rdi, [rbx + AuditState.regs_prev]
        lea rsi, [rbx + AuditState.regs_curr]
        mov edx, pt.UserRegsX64.SIZE
        call mem.copy
        inc qword [rbx + AuditState.step_idx]
        inc qword [rbx + AuditState.total_steps_all]

        // Periodic keyframe check: step_idx % kf_interval == 0
        mov rax, qword [rbx + AuditState.step_idx]
        xor edx, edx
        mov rcx, qword [rbx + AuditState.kf_interval]
        div rcx
        test rdx, rdx
        jnz .ar_mt_sched
        // Refresh xstate before keyframe if available
        mov edx, dword [rbx + AuditState.xstate_size]
        test edx, edx
        jz .ar_do_kf
        mov edi, dword [rbx + AuditState.pid]
        mov rsi, qword [rbx + AuditState.xstate_prev]
        call xs.fetch_xstate
    .ar_do_kf:
        mov rdi, rbx
        call audit_write_keyframe
        test rax, rax
        js .ar_kill_err

    .ar_mt_sched:
        // Round-robin switch across alive threads every AUDIT_MT_QUANTUM steps
        cmp dword [rbx + AuditState.alive_threads], 1
        jbe .ar_step_loop
        dec dword [rbx + AuditState.quantum_left]
        jnz .ar_step_loop
        mov dword [rbx + AuditState.quantum_left], AUDIT_MT_QUANTUM
        // Flush current thread's deltas & save state before switching
        mov rdi, rbx
        call audit_flush_deltas
        mov rdi, rbx
        call _audit_save_cur_thread
        // Find next alive thread slot
        mov ecx, dword [rbx + AuditState.cur_tid_idx]
        mov edx, dword [rbx + AuditState.thread_count]
    .ar_mt_next:
        inc ecx
        cmp ecx, edx
        jb .ar_mt_chk
        xor ecx, ecx
    .ar_mt_chk:
        imul rax, rcx, AuditThread.SIZE
        add rax, qword [rbx + AuditState.threads_ptr]
        cmp dword [rax + AuditThread.alive], 0
        je .ar_mt_next
        mov rdi, rbx
        mov esi, ecx
        call _audit_load_thread
        jmp .ar_step_loop

    .ar_fault_stop:
        // Instruction ATTEMPTED but NOT RETIRED (fault/signal r15d)!
        mov r14, qword [rbx + AuditState.delta_len]
        mov qword [rsp + 344], r14
        add qword [rbx + AuditState.delta_len], sch.KdbrStepHdrV2.SIZE
        mov dword [rsp + 340], 0

        // Record DELTA_STOP_EVENT with signal, si_addr, si_code
        mov rdi, rbx
        mov esi, sch.STOP_EV_SIGNAL
        mov edx, r15d
        mov rcx, qword [rsp + 208 + 16] // si_addr
        mov r8d, dword [rsp + 208 + 8]  // si_code
        call _audit_append_delta_stop
        test eax, eax
        jz .ar_fault_hdr
        inc dword [rsp + 340]
    .ar_fault_hdr:
        mov r14, qword [rbx + AuditState.delta_buf]
        add r14, qword [rsp + 344]
        mov rax, qword [rbx + AuditState.step_idx]
        mov rcx, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [r14 + sch.KdbrStepHdrV2.pc], rcx
        mov word  [r14 + sch.KdbrStepHdrV2.flags], sch.STEP_FL_FAULT
        mov ecx, dword [rsp + 340]
        mov word  [r14 + sch.KdbrStepHdrV2.delta_count], cx
        mov rcx, qword [rbx + AuditState.delta_len]
        sub rcx, qword [rsp + 344]
        mov dword [r14 + sch.KdbrStepHdrV2.step_bytes], ecx

        cmp dword [rbx + AuditState.delta_steps], 0
        jne .ar_fs_ds2
        mov qword [rbx + AuditState.delta_first_step], rax
    .ar_fs_ds2:
        mov qword [rbx + AuditState.delta_last_step], rax
        inc dword [rbx + AuditState.delta_steps]

        // Emit EVT_CPU_INSN with EVID_OBSERVED | EVID_ATTEMPTED (NOT EVID_RETIRED!)
        mov rdi, rsp
        add rdi, 64
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_CPU_INSN
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED | ev.EVID_ATTEMPTED
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov qword [rsp + 64 + ev.KtrEvent.value], r15
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event

        // Emit EVT_SIGNAL
        mov rdi, rsp
        add rdi, 64
        mov esi, ev.KtrEvent.SIZE
        call mem.zero
        mov word  [rsp + 64 + ev.KtrEvent.kind], ev.EVT_SIGNAL
        mov word  [rsp + 64 + ev.KtrEvent.evidence_flags], ev.EVID_OBSERVED
        mov eax, dword [rbx + AuditState.cur_source_id]
        mov dword [rsp + 64 + ev.KtrEvent.source_id], eax
        mov rax, qword [rbx + AuditState.next_seq]
        mov qword [rsp + 64 + ev.KtrEvent.source_seq], rax
        inc qword [rbx + AuditState.next_seq]
        mov rax, qword [rbx + AuditState.step_idx]
        mov qword [rsp + 64 + ev.KtrEvent.local_tick], rax
        mov eax, dword [rbx + AuditState.pid]
        mov dword [rsp + 64 + ev.KtrEvent.actor_id], eax
        mov dword [rsp + 64 + ev.KtrEvent.addr_space_id], ev.ADDR_SPACE_CPU_VIRT
        mov rax, qword [rbx + AuditState.regs_prev + pt.UserRegsX64.rip]
        mov qword [rsp + 64 + ev.KtrEvent.pc], rax
        mov rax, qword [rsp + 208 + 16] // si_addr
        mov qword [rsp + 64 + ev.KtrEvent.addr], rax
        mov qword [rsp + 64 + ev.KtrEvent.value], r15
        mov eax, dword [rsp + 208 + 8]  // si_code
        shl rax, 32
        mov ecx, dword [rbx + AuditState.step_idx]
        or rax, rcx
        mov qword [rsp + 64 + ev.KtrEvent.aux], rax
        lea rdi, [rbx + AuditState.ktr_writer]
        lea rsi, [rsp + 64]
        call ktrw.ktr_writer_append_event

        inc qword [rbx + AuditState.step_idx]
        inc qword [rbx + AuditState.total_steps_all]
        mov rdi, qword [rsp + 392]
        mov dword [rdi + AuditStats.fault_sig], r15d
        jmp .ar_finish_kill

    .ar_exited:
        // Record exit code; if other threads still alive, mark current dead and continue!
        mov ecx, eax
        shr ecx, 8
        and ecx, 0xff
        mov rdi, qword [rsp + 392]
        mov dword [rdi + AuditStats.exit_code], ecx
        mov rdi, rbx
        call audit_flush_deltas
        mov eax, dword [rbx + AuditState.cur_tid_idx]
        imul rax, rax, AuditThread.SIZE
        add rax, qword [rbx + AuditState.threads_ptr]
        mov dword [rax + AuditThread.alive], 0
        dec dword [rbx + AuditState.alive_threads]
        cmp dword [rbx + AuditState.alive_threads], 0
        je .ar_finish_done
        // Switch to another alive thread
        xor ecx, ecx
        mov edx, dword [rbx + AuditState.thread_count]
    .ar_ex_find:
        cmp ecx, edx
        jae .ar_finish_done
        imul rax, rcx, AuditThread.SIZE
        add rax, qword [rbx + AuditState.threads_ptr]
        cmp dword [rax + AuditThread.alive], 0
        jne .ar_ex_load
        inc ecx
        jmp .ar_ex_find
    .ar_ex_load:
        mov rdi, rbx
        mov esi, ecx
        call _audit_load_thread
        mov dword [rbx + AuditState.quantum_left], AUDIT_MT_QUANTUM
        jmp .ar_step_loop

    .ar_signaled:
        mov rdi, qword [rsp + 392]
        mov dword [rdi + AuditStats.fault_sig], ecx
        jmp .ar_finish_done

    .ar_finish_kill:
        mov edi, dword [rbx + AuditState.pid]
        mov esi, pt.SIGKILL
        call psys.kill
        mov edi, dword [rbx + AuditState.pid]
        lea rsi, [rsp + 336]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4

    .ar_finish_done:
        // Flush remaining deltas and finish KTR
        mov rdi, rbx
        call audit_flush_deltas
        lea rdi, [rbx + AuditState.ktr_writer]
        call ktrw.ktr_writer_finish

        call kio.ktr_linux_now_ns
        sub rax, qword [rbx + AuditState.start_ns]
        mov rdi, qword [rsp + 392]
        mov qword [rdi + AuditStats.elapsed_ns], rax
        mov rax, qword [rbx + AuditState.total_steps_all]
        mov qword [rdi + AuditStats.steps], rax
        mov rax, qword [rbx + AuditState.ktr_writer + ktrw.KtrWriter.bytes_written]
        mov qword [rdi + AuditStats.bytes_written], rax
        mov rax, qword [rbx + AuditState.ktr_writer + ktrw.KtrWriter.events_written]
        mov qword [rdi + AuditStats.events_written], rax
        mov eax, dword [rbx + AuditState.total_kf_written]
        mov qword [rdi + AuditStats.keyframes_written], rax
        mov eax, dword [rbx + AuditState.unknown_cnt]
        mov dword [rdi + AuditStats.unknown_regions], eax
        mov eax, dword [rbx + AuditState.thread_count]
        mov dword [rdi + AuditStats.threads_recorded], eax

        mov rdi, qword [rbx + AuditState.ktr_file + kio.KtrLinuxFile.fd]
        call kio.ktr_linux_close
        xor eax, eax
        add rsp, 416
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    .ar_child:
        xor edi, edi                    // pt.PTRACE_TRACEME == 0
        xor esi, esi
        xor edx, edx
        xor ecx, ecx
        call psys.ptrace
        mov r12, qword [rsp + 400]
        mov rdi, qword [r12 + AuditCfg.prog_path]
        mov rsi, qword [r12 + AuditCfg.argv]
        mov rdx, qword [r12 + AuditCfg.envp]
        call psys.execve
        // execve failed -> exit(127)
        mov edi, 127
        xor esi, esi
        xor edx, edx
        xor r10d, r10d
        xor r8d, r8d
        xor r9d, r9d
        mov eax, sys.SYS_EXIT_GROUP
        syscall

    .ar_kill_err:
        mov edi, dword [rbx + AuditState.pid]
        mov esi, pt.SIGKILL
        call psys.kill
        mov edi, dword [rbx + AuditState.pid]
        lea rsi, [rsp + 336]
        mov edx, pt.__WALL
        xor ecx, ecx
        call psys.wait4
    .ar_close_err:
        mov rdi, qword [rbx + AuditState.ktr_file + kio.KtrLinuxFile.fd]
        call kio.ktr_linux_close
    .ar_err_io:
        mov rax, sch.REV_ERR_IO
        jmp .ar_ret_err
    .ar_err_inval:
        mov rax, sch.REV_ERR_INVALID
    .ar_ret_err:
        add rsp, 416
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
