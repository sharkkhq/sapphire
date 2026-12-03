// tools/defogger/replay/commands.asm — Command registration table for lane A (tools/defogger/main.asm)
// Pure Kyogre x86-64 assembly. Zero OS calls.
// Integration hook for lane A:
//   import "tools/defogger/replay/commands.asm" as rcmd
//   Iterate rcmd.kdbr_cmd_table[0..rcmd.KDBR_CMD_COUNT) or call rcmd.kdbr_lookup_cmd(name_ptr, name_len)
//   to dispatch KDBR_CMD_* commands into tools/defogger/{capture/audit,replay/{reverse,verify,controller}}.asm.
// Regions: rodata, text

if_arch x86
    bits 64
end

KDBR_CMD_NONE       = 0
KDBR_CMD_RECORD     = 1
KDBR_CMD_RSI        = 2
KDBR_CMD_RC         = 3
KDBR_CMD_LAST_WRITE = 4
KDBR_CMD_GOTO       = 5
KDBR_CMD_WHEN       = 6
KDBR_CMD_VERIFY     = 7
KDBR_CMD_SI         = 8
KDBR_CMD_COUNT      = 8
KDBR_REG_COUNT      = 9

struct KdbrCmdEntry
    name_ptr:  u64                  // +0  primary command name
    name_len:  u32                  // +8
    alias_len: u32                  // +12
    alias_ptr: u64                  // +16 short alias (or 0)
    help_ptr:  u64                  // +24 short help text
    help_len:  u32                  // +32
    cmd_id:    u32                  // +36 KDBR_CMD_*
end
assert KdbrCmdEntry.SIZE == 40

if_arch x86_64
    contract _cmd_eq
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  r8, flags
        stack_max 0
        stack_net 0
    end
    contract kdbr_lookup_cmd
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, flags
        stack_max 32
        stack_net 0
    end
    contract kdbr_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
s_cmd_record:     byte "record", 0
s_als_record:     byte "rec", 0
s_arg_record:     byte "start|stop|<out.ktr> -- <prog>", 0
s_hlp_record:     byte "Record single-step audit trace to KTR", 0

s_cmd_rsi:        byte "reverse-stepi", 0
s_als_rsi:        byte "rsi", 0
s_arg_rsi:        byte "[N]", 0
s_hlp_rsi:        byte "Step one instruction backward in recorded KTR", 0

s_cmd_rc:         byte "reverse-continue", 0
s_als_rc:         byte "rc", 0
s_hlp_rc:         byte "Continue backward to previous breakpoint/watchpoint/fault", 0

s_cmd_lw:         byte "last-write", 0
s_als_lw:         byte "lw", 0
s_arg_lw:         byte "<addr>", 0
s_hlp_lw:         byte "Find last instruction writing <addr> via KIDX", 0

s_cmd_goto:       byte "goto", 0
s_als_goto:       byte "g", 0
s_arg_goto:       byte "<step>", 0
s_hlp_goto:       byte "Reconstruct exact state at step <pos>", 0

s_cmd_when:       byte "when", 0
s_als_when:       byte "w", 0
s_hlp_when:       byte "Show current step position, PC, and exactness status", 0

s_cmd_verify:     byte "verify", 0
s_als_verify:     byte "v", 0
s_hlp_verify:     byte "Verify backward reconstruction matches forward oracle at every step", 0

s_cmd_si:         byte "stepi", 0
s_als_si:         byte "si", 0
s_hlp_si:         byte "Step one instruction forward in recorded KTR", 0

s_cmd_open:       byte "open", 0
s_arg_open:       byte "<trace.ktr>", 0
s_hlp_open:       byte "Open recorded KTR trace for reverse inspection", 0

s_cmd_rr:         byte "rr", 0
s_arg_rr:         byte "record|replay|check <dir> [prog...]", 0
s_hlp_rr:         byte "Native rr-style record/replay (Zen4 retired-branch PMU)", 0

align 8
// Template descriptors (56B CmdDesc layout, handler filled by kdbr_fill_cmd_descs)
kdbr_reg_meta:
    qword s_cmd_record, s_als_record, s_arg_record, s_hlp_record
    qword s_cmd_rsi,    s_als_rsi,    s_arg_rsi,    s_hlp_rsi
    qword s_cmd_rc,     s_als_rc,     0,            s_hlp_rc
    qword s_cmd_lw,     s_als_lw,     s_arg_lw,     s_hlp_lw
    qword s_cmd_goto,   s_als_goto,   s_arg_goto,   s_hlp_goto
    qword s_cmd_when,   s_als_when,   0,            s_hlp_when
    qword s_cmd_verify, s_als_verify, 0,            s_hlp_verify
    qword s_cmd_open,   0,            s_arg_open,   s_hlp_open
    qword s_cmd_rr,     0,            s_arg_rr,     s_hlp_rr

align 8
kdbr_cmd_table:
    // 1: record / rec
    qword s_cmd_record
    dword 6, 3
    qword s_als_record
    qword s_hlp_record
    dword 37, KDBR_CMD_RECORD
    // 2: reverse-stepi / rsi
    qword s_cmd_rsi
    dword 13, 3
    qword s_als_rsi
    qword s_hlp_rsi
    dword 45, KDBR_CMD_RSI
    // 3: reverse-continue / rc
    qword s_cmd_rc
    dword 16, 2
    qword s_als_rc
    qword s_hlp_rc
    dword 57, KDBR_CMD_RC
    // 4: last-write / lw
    qword s_cmd_lw
    dword 10, 2
    qword s_als_lw
    qword s_hlp_lw
    dword 45, KDBR_CMD_LAST_WRITE
    // 5: goto / g
    qword s_cmd_goto
    dword 4, 1
    qword s_als_goto
    qword s_hlp_goto
    dword 37, KDBR_CMD_GOTO
    // 6: when / w
    qword s_cmd_when
    dword 4, 1
    qword s_als_when
    qword s_hlp_when
    dword 52, KDBR_CMD_WHEN
    // 7: verify / v
    qword s_cmd_verify
    dword 6, 1
    qword s_als_verify
    qword s_hlp_verify
    dword 66, KDBR_CMD_VERIFY
    // 8: stepi / si
    qword s_cmd_si
    dword 5, 2
    qword s_als_si
    qword s_hlp_si
    dword 44, KDBR_CMD_SI
end

region text, align=16
if_arch x86_64
    // _cmd_eq(rdi=a_ptr, rsi=a_len, rdx=b_ptr, rcx=b_len) -> rax=1_if_eq_else_0
    _cmd_eq:
        cmp rsi, rcx
        jne .ce_no
        xor eax, eax
    .ce_loop:
        cmp rax, rsi
        jae .ce_yes
        mov r8b, byte [rdi + rax]
        cmp r8b, byte [rdx + rax]
        jne .ce_no
        inc rax
        jmp .ce_loop
    .ce_yes:
        mov eax, 1
        ret
    .ce_no:
        xor eax, eax
        ret

    // kdbr_lookup_cmd(rdi=name_ptr, rsi=name_len) -> rax=KDBR_CMD_* (or 0 if not found)
    kdbr_lookup_cmd:
        push rbx
        push r12
        push r13
        mov r12, rdi
        mov r13, rsi
        lea rbx, [rel kdbr_cmd_table]
        xor r9d, r9d
    .lc_loop:
        cmp r9d, KDBR_CMD_COUNT
        jae .lc_none
        mov r10, r9
        imul r10, r10, KdbrCmdEntry.SIZE
        add r10, rbx
        // Check primary name
        mov rdi, r12
        mov rsi, r13
        mov rdx, qword [r10 + KdbrCmdEntry.name_ptr]
        mov ecx, dword [r10 + KdbrCmdEntry.name_len]
        call _cmd_eq
        test eax, eax
        jnz .lc_hit
        // Check short alias
        mov rdi, r12
        mov rsi, r13
        mov rdx, qword [r10 + KdbrCmdEntry.alias_ptr]
        mov ecx, dword [r10 + KdbrCmdEntry.alias_len]
        call _cmd_eq
        test eax, eax
        jnz .lc_hit
        inc r9d
        jmp .lc_loop
    .lc_hit:
        mov eax, dword [r10 + KdbrCmdEntry.cmd_id]
        pop r13
        pop r12
        pop rbx
        ret
    .lc_none:
        xor eax, eax
        pop r13
        pop r12
        pop rbx
        ret

    // kdbr_fill_cmd_descs(out_descs=rdi, handlers_u64_arr=rsi) -> rax = KDBR_REG_COUNT
    // Populates KDBR_REG_COUNT 56-byte core/cmd_table.CmdDesc entries for cmd_reg_add.
    kdbr_fill_cmd_descs:
        lea r8, [rel kdbr_reg_meta]
        xor ecx, ecx
    .kf_lp:
        cmp ecx, KDBR_REG_COUNT
        jae .kf_done
        mov rax, rcx
        shl rax, 5                  // * 32 (4 qwords in meta)
        imul r9, rcx, 56            // CmdDesc.SIZE == 56
        mov rdx, qword [r8 + rax + 0]
        mov qword [rdi + r9 + 0], rdx
        mov rdx, qword [r8 + rax + 8]
        mov qword [rdi + r9 + 8], rdx
        mov rdx, qword [r8 + rax + 16]
        mov qword [rdi + r9 + 16], rdx
        mov rdx, qword [r8 + rax + 24]
        mov qword [rdi + r9 + 24], rdx
        mov rdx, qword [rsi + rcx * 8]
        mov qword [rdi + r9 + 32], rdx  // handler
        mov qword [rdi + r9 + 40], 0    // req_caps = TCAP_NONE
        mov qword [rdi + r9 + 48], 0    // flags = 0, pad = 0
        inc ecx
        jmp .kf_lp
    .kf_done:
        mov eax, KDBR_REG_COUNT
        ret
end
end
