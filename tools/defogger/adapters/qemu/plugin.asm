// tools/defogger/adapters/qemu/plugin.asm — Pure Kyogre x86-64 QEMU TCG Plugin (no libc, no GLib)
// Built via:
//   ./kyogre as --arch x86 --abi sysv_x64 --format elf64-obj -I . tools/defogger/adapters/qemu/plugin.asm -o libkdb_tcg.o
//   ld -shared libkdb_tcg.o -o libkdb_tcg.so
//
// Exports QEMU Plugin API v7 symbols: qemu_plugin_version (7), qemu_plugin_install.
// Calls QEMU host plugin API via C ABI externs; performs output I/O via raw Linux syscalls.
// Plugin arguments: out=<path>[,max=<N>]
// Emits 48-byte QemuTcgEvent records (tools/defogger/replay/schema.asm).
// Honest provenance: TCG instruction exec callbacks run BEFORE execution, so insn events
// are emitted as attempted (never falsely claiming architectural retirement); discontinuities
// are captured via qemu_plugin_register_vcpu_discon_cb.

import "std/abi/linux.asm" as sys
import "tools/defogger/replay/schema.asm" as sch

if_arch x86
    bits 64
end

QEMU_PLUGIN_API_VERSION = 7
QEMU_PLUGIN_CB_NO_REGS  = 0
QEMU_PLUGIN_MEM_RW      = 3
QEMU_PLUGIN_DISCON_ALL  = -1

PLUG_BUF_CAP            = 16384     // 16 KiB output buffer (~341 events per flush)
PLUG_DEFAULT_MAX_EVENTS = 8192

export qemu_plugin_version, object
export qemu_plugin_install, function

extern qemu_plugin_register_vcpu_tb_trans_cb, function
extern qemu_plugin_register_vcpu_insn_exec_cb, function
extern qemu_plugin_register_vcpu_mem_cb, function
extern qemu_plugin_register_vcpu_discon_cb, function
extern qemu_plugin_register_atexit_cb, function
extern qemu_plugin_tb_n_insns, function
extern qemu_plugin_tb_get_insn, function
extern qemu_plugin_insn_vaddr, function
extern qemu_plugin_mem_size_shift, function
extern qemu_plugin_mem_is_store, function
extern qemu_plugin_mem_get_value, function
extern qemu_plugin_get_hwaddr, function
extern qemu_plugin_hwaddr_is_io, function
extern qemu_plugin_hwaddr_phys_addr, function

region data, alloc, write, align=8
qemu_plugin_version:
    dword QEMU_PLUGIN_API_VERSION
    dword 0

g_out_fd:
    qword -1
g_max_events:
    qword PLUG_DEFAULT_MAX_EVENTS
g_emitted:
    qword 0
g_buf_pos:
    qword 0
g_lock:
    dword 0
    dword 0
end

region bss, alloc, write, nobits, align=16
g_buf:
    fill PLUG_BUF_CAP
end

region text, alloc, exec, align=16
if_arch x86_64
    // _plug_lock() — atomic spinlock on g_lock via lock bts
    _plug_lock:
        lea rdx, [rel g_lock]
    .pl_spin:
        lock bts qword [rdx], 0
        jc .pl_spin
        ret

    _plug_unlock:
        lea rdx, [rel g_lock]
        mov qword [rdx], 0
        ret

    // _plug_flush_locked() — write g_buf[0..g_buf_pos) to g_out_fd via raw SYS_WRITE
    _plug_flush_locked:
        push rbx
        push r12
        push r13
        mov rbx, qword [rel g_out_fd]
        test rbx, rbx
        js .pf_reset
        mov r12, qword [rel g_buf_pos]
        test r12, r12
        jz .pf_done
        lea r13, [rel g_buf]
    .pf_loop:
        test r12, r12
        jz .pf_reset
        mov rdi, rbx
        mov rsi, r13
        mov rdx, r12
        mov eax, sys.SYS_WRITE
        syscall
        cmp rax, -sys.EINTR
        je .pf_loop
        test rax, rax
        jle .pf_reset
        add r13, rax
        sub r12, rax
        jmp .pf_loop
    .pf_reset:
        mov qword [rel g_buf_pos], 0
    .pf_done:
        pop r13
        pop r12
        pop rbx
        ret

    // _plug_emit(rdi=QemuTcgEvent*) — append 48-byte event to g_buf under lock
    _plug_emit:
        push rbx
        push r12
        mov rbx, rdi
        call _plug_lock
        mov rax, qword [rel g_emitted]
        cmp rax, qword [rel g_max_events]
        jae .pe_unlock
        inc rax
        mov qword [rel g_emitted], rax

        mov r12, qword [rel g_buf_pos]
        lea rax, [r12 + sch.QemuTcgEvent.SIZE]
        cmp rax, PLUG_BUF_CAP
        jbe .pe_copy
        call _plug_flush_locked
        xor r12d, r12d
    .pe_copy:
        lea rdi, [rel g_buf]
        add rdi, r12
        mov rax, qword [rbx + 0]
        mov qword [rdi + 0], rax
        mov rax, qword [rbx + 8]
        mov qword [rdi + 8], rax
        mov rax, qword [rbx + 16]
        mov qword [rdi + 16], rax
        mov rax, qword [rbx + 24]
        mov qword [rdi + 24], rax
        mov rax, qword [rbx + 32]
        mov qword [rdi + 32], rax
        mov rax, qword [rbx + 40]
        mov qword [rdi + 40], rax
        add r12, sch.QemuTcgEvent.SIZE
        mov qword [rel g_buf_pos], r12
        mov rax, qword [rel g_emitted]
        cmp rax, qword [rel g_max_events]
        jb .pe_unlock
        call _plug_flush_locked
    .pe_unlock:
        call _plug_unlock
        pop r12
        pop rbx
        ret

    // _plug_parse_u64(rdi=cstr) -> rax=val
    _plug_parse_u64:
        xor eax, eax
    .pu_loop:
        movzx ecx, byte [rdi]
        cmp cl, '0'
        jb .pu_done
        cmp cl, '9'
        ja .pu_done
        sub cl, '0'
        imul rax, rax, 10
        add rax, rcx
        inc rdi
        jmp .pu_loop
    .pu_done:
        ret

    // vcpu_insn_exec_cb(edi=vcpu_index, rsi=userdata=pc)
    _cb_insn_exec:
        sub rsp, 56                     // 48B QemuTcgEvent + 8B align
        mov dword [rsp + sch.QemuTcgEvent.magic], sch.QEMU_EVT_MAGIC
        mov word  [rsp + sch.QemuTcgEvent.kind], sch.QEMU_EV_INSN
        mov word  [rsp + sch.QemuTcgEvent.flags], 0
        mov dword [rsp + sch.QemuTcgEvent.vcpu_id], edi
        mov dword [rsp + sch.QemuTcgEvent.reserved], 0
        mov qword [rsp + sch.QemuTcgEvent.pc], rsi
        mov qword [rsp + sch.QemuTcgEvent.addr], 0
        mov qword [rsp + sch.QemuTcgEvent.paddr], 0
        mov qword [rsp + sch.QemuTcgEvent.value], 0
        mov rdi, rsp
        call _plug_emit
        add rsp, 56
        ret

    // vcpu_mem_cb(edi=vcpu_index, esi=meminfo, rdx=vaddr, rcx=userdata=pc)
    _cb_mem_exec:
        push rbx
        push r12
        push r13
        push r14
        push r15
        // 5 pushes (40B) + ret (8B) + 80B = 128B (16-byte aligned for C ABI calls!)
        // [rsp+0..47]=QemuTcgEvent, [rsp+48..71]=qemu_plugin_mem_value(24B), [rsp+72]=hwaddr
        sub rsp, 80
        mov r12d, edi                   // vcpu_index
        mov r13d, esi                   // meminfo
        mov r14, rdx                    // vaddr
        mov r15, rcx                    // pc
        xor ebx, ebx                    // flags

        // Query is_store
        mov edi, r13d
        call qemu_plugin_mem_is_store
        test al, al
        jz .cm_sz
        or ebx, sch.QEMU_MEM_FL_STORE
    .cm_sz:
        // Query size_shift (placed in flags bits 4..7)
        mov edi, r13d
        call qemu_plugin_mem_size_shift
        and eax, 0x0f
        shl eax, 4
        or ebx, eax

        // Query mem value: 24-byte struct returned via hidden pointer in rdi!
        lea rdi, [rsp + 48]
        mov esi, r13d
        call qemu_plugin_mem_get_value
        mov rax, qword [rsp + 48 + 8]   // data.u64
        mov qword [rsp + sch.QemuTcgEvent.value], rax

        // Query hwaddr (physical address + IO flag)
        mov edi, r13d
        mov rsi, r14
        call qemu_plugin_get_hwaddr
        mov qword [rsp + sch.QemuTcgEvent.paddr], 0
        test rax, rax
        jz .cm_fill
        mov qword [rsp + 72], rax
        mov rdi, rax
        call qemu_plugin_hwaddr_is_io
        test al, al
        jz .cm_phys
        or ebx, sch.QEMU_MEM_FL_IO
    .cm_phys:
        mov rdi, qword [rsp + 72]
        call qemu_plugin_hwaddr_phys_addr
        mov qword [rsp + sch.QemuTcgEvent.paddr], rax
        or ebx, sch.QEMU_MEM_FL_PHYS

    .cm_fill:
        mov dword [rsp + sch.QemuTcgEvent.magic], sch.QEMU_EVT_MAGIC
        mov word  [rsp + sch.QemuTcgEvent.kind], sch.QEMU_EV_MEM
        mov word  [rsp + sch.QemuTcgEvent.flags], bx
        mov dword [rsp + sch.QemuTcgEvent.vcpu_id], r12d
        mov dword [rsp + sch.QemuTcgEvent.reserved], 0
        mov qword [rsp + sch.QemuTcgEvent.pc], r15
        mov qword [rsp + sch.QemuTcgEvent.addr], r14
        mov rdi, rsp
        call _plug_emit

        add rsp, 80
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // vcpu_discon_cb(edi=vcpu_index, esi=type, rdx=from_pc, rcx=to_pc, r8=userdata)
    _cb_discon:
        sub rsp, 56
        mov dword [rsp + sch.QemuTcgEvent.magic], sch.QEMU_EVT_MAGIC
        mov word  [rsp + sch.QemuTcgEvent.kind], sch.QEMU_EV_DISCON
        mov word  [rsp + sch.QemuTcgEvent.flags], si
        mov dword [rsp + sch.QemuTcgEvent.vcpu_id], edi
        mov dword [rsp + sch.QemuTcgEvent.reserved], 0
        mov qword [rsp + sch.QemuTcgEvent.pc], rdx
        mov qword [rsp + sch.QemuTcgEvent.addr], rcx
        mov qword [rsp + sch.QemuTcgEvent.paddr], 0
        mov qword [rsp + sch.QemuTcgEvent.value], 0
        mov rdi, rsp
        call _plug_emit
        add rsp, 56
        ret

    // vcpu_tb_trans_cb(rdi=tb, rsi=userdata)
    _cb_tb_trans:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi                    // tb
        call qemu_plugin_tb_n_insns
        mov r13, rax                    // n_insns
        xor r14d, r14d                  // i = 0
    .tb_loop:
        cmp r14, r13
        jae .tb_done
        mov rdi, r12
        mov rsi, r14
        call qemu_plugin_tb_get_insn
        mov r15, rax                    // insn
        mov rdi, r15
        call qemu_plugin_insn_vaddr
        mov rbx, rax                    // pc

        // Register insn exec callback (userdata = pc)
        mov rdi, r15
        lea rsi, [rel _cb_insn_exec]
        mov edx, QEMU_PLUGIN_CB_NO_REGS
        mov rcx, rbx
        call qemu_plugin_register_vcpu_insn_exec_cb

        // Register mem access callback (RW, userdata = pc)
        mov rdi, r15
        lea rsi, [rel _cb_mem_exec]
        mov edx, QEMU_PLUGIN_CB_NO_REGS
        mov ecx, QEMU_PLUGIN_MEM_RW
        mov r8, rbx
        call qemu_plugin_register_vcpu_mem_cb

        inc r14
        jmp .tb_loop
    .tb_done:
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // atexit_cb(rdi=id, rsi=userdata)
    _cb_atexit:
        push rbx
        call _plug_lock
        call _plug_flush_locked
        mov rbx, qword [rel g_out_fd]
        test rbx, rbx
        js .ae_unlock
        mov qword [rel g_out_fd], -1
        mov rdi, rbx
        mov eax, sys.SYS_CLOSE
        syscall
    .ae_unlock:
        call _plug_unlock
        pop rbx
        ret

    // int qemu_plugin_install(rdi=id, rsi=info, edx=argc, rcx=argv) -> eax=0_ok_or_neg
    qemu_plugin_install:
        push rbx
        push r12
        push r13
        push r14
        push r15
        mov r12, rdi                    // plugin id
        mov r13d, edx                   // argc
        mov r14, rcx                    // argv
        xor r15d, r15d                  // out_path_cstr = 0

        // Parse argv[0..argc): look for "out=<path>" and "max=<N>"
        xor ebx, ebx
    .qi_arg_loop:
        cmp ebx, r13d
        jae .qi_open
        mov rsi, qword [r14 + rbx * 8]
        test rsi, rsi
        jz .qi_arg_next
        // Check "out="
        cmp byte [rsi + 0], 'o'
        jne .qi_chk_max
        cmp byte [rsi + 1], 'u'
        jne .qi_chk_max
        cmp byte [rsi + 2], 't'
        jne .qi_chk_max
        cmp byte [rsi + 3], '='
        jne .qi_chk_max
        lea r15, [rsi + 4]
        jmp .qi_arg_next
    .qi_chk_max:
        cmp byte [rsi + 0], 'm'
        jne .qi_arg_next
        cmp byte [rsi + 1], 'a'
        jne .qi_arg_next
        cmp byte [rsi + 2], 'x'
        jne .qi_arg_next
        cmp byte [rsi + 3], '='
        jne .qi_arg_next
        lea rdi, [rsi + 4]
        call _plug_parse_u64
        test rax, rax
        jz .qi_arg_next
        mov qword [rel g_max_events], rax
    .qi_arg_next:
        inc ebx
        jmp .qi_arg_loop

    .qi_open:
        test r15, r15
        jz .qi_reg                      // no out= specified -> dry run
        mov rdi, sys.AT_FDCWD
        mov rsi, r15
        mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC
        mov r10d, 0x1a4                 // 0644
        mov eax, sys.SYS_OPENAT
        syscall
        test rax, rax
        js .qi_err
        mov qword [rel g_out_fd], rax

    .qi_reg:
        // Register TB translation callback
        mov rdi, r12
        lea rsi, [rel _cb_tb_trans]
        xor edx, edx
        call qemu_plugin_register_vcpu_tb_trans_cb

        // Register discontinuity callback
        mov rdi, r12
        mov esi, QEMU_PLUGIN_DISCON_ALL
        lea rdx, [rel _cb_discon]
        xor ecx, ecx
        call qemu_plugin_register_vcpu_discon_cb

        // Register atexit callback
        mov rdi, r12
        lea rsi, [rel _cb_atexit]
        xor edx, edx
        call qemu_plugin_register_atexit_cb

        xor eax, eax
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
    .qi_err:
        mov eax, -1
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbx
        ret
end
end
