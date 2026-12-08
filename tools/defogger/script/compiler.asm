// tools/defogger/script/compiler.asm — Layer 1: Kscript lexer, parser, static checker & KSC1 emitter
// Dependencies: tools/defogger/script/types.asm, tools/defogger/script/verifier.asm, tools/defogger/trace/crc.asm
// Zero OS calls, zero global mutable state, deterministic.
// Regions: rodata, text

import "defogger/script/types.asm" as ks
import "defogger/script/verifier.asm" as ver
import "defogger/trace/crc.asm" as crc

if_arch x86
    bits 64
end

if_arch x86_64
    contract ks_compile
        inputs    rdi, rsi, rdx, rcx, r8, r9, r10, r11
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 320
        stack_net 0
    end
    contract c_tok_eq
        inputs    rdi, rsi, r12
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract c_memeq
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract c_cur_pc
        inputs    r12
        outputs   rax
        clobbers  flags
        stack_max 0
        stack_net 0
    end
    contract c_emit_insn
        inputs    rdi, rsi, rdx, rcx, r12
        outputs   rax
        clobbers  r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract c_patch_imm32
        inputs    rdi, rsi, r12
        outputs   none
        clobbers  rax, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract c_add_str
        inputs    rdi, rsi, r12
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract c_add_const
        inputs    rdi, rsi, rdx, r12
        outputs   rax
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
    contract c_lex_next
        inputs    r12
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract c_lex_unget
        inputs    r12
        outputs   none
        clobbers  rax, flags
        stack_max 0
        stack_net 0
    end
    contract c_pstack_push
        inputs    rdi, rsi, r12
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end
    contract c_compile_expr_step
        inputs    r12
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract c_compile_expr_driver
        inputs    rdi, r12
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract c_compile_expr_tok
        inputs    r12
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract c_compile_brace_block
        inputs    r12
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 144
        stack_net 0
    end
    contract c_compile_word_def
        inputs    r12
        outputs   rax
        clobbers  rbx, rbp, rcx, rdx, rsi, rdi, r8..r11, r14, r15, flags
        stack_max 208
        stack_net 0
    end
    contract c_compile_stmt
        inputs    r12
        outputs   rax
        clobbers  rbx, rbp, rcx, rdx, rsi, rdi, r8..r11, r14, r15, flags
        stack_max 256
        stack_net 0
    end
end

// Token kinds
TOK_EOF     = 0
TOK_IDENT   = 1
TOK_INT     = 2
TOK_STR     = 3
TOK_LBRACE  = 4
TOK_RBRACE  = 5
TOK_LPAREN  = 6
TOK_RPAREN  = 7
TOK_COMMA   = 8
TOK_COLON   = 9

// Caller-supplied compiler workspace layout (base = r12, 8-byte aligned):
//   [r12 + 0    .. 1023]   Fixed header: metadata, lexer tokens, C_TMP_BUF(256), C_PSTACK(256)
//   [r12 + 1024 .. ws_end] Dynamically partitioned into 16 units (unit = ((ws_cap - 1024) >> 4) & ~15):
//     words:    1*unit  (KsWordDesc, 24B each, capped at ks.KS_MAX_WORDS)
//     insns:    5*unit  (KsInsn, 8B each, capped at ks.KS_MAX_INSNS)
//     main_buf: 2*unit  (KsInsn, 8B each, capped at ks.KS_MAX_INSNS)
//     consts:   3*unit  (KsVal, 16B each, capped at ks.KS_MAX_CONSTS)
//     strs:     3*unit  (UTF-8 bytes, capped at ks.KS_MAX_STR_BYTES)
//     vdepths:  2*unit  (i16 verifier depths, always >= max(insns_cap, main_cap))
C_SRC_PTR     = 0
C_SRC_LEN     = 8
C_SRC_POS     = 16
C_LINE        = 24
C_COL         = 28
C_OUT_BUF     = 32
C_OUT_CAP     = 40
C_PROFILE     = 48
C_ERR_CODE    = 52
C_ERR_OUT     = 56
C_ERR_DETAIL  = 64
C_WORD_CNT    = 72
C_INSN_CNT    = 76
C_CONST_CNT   = 80
C_STR_LEN     = 84
C_CUR_WSTART  = 88
C_HAS_PEEK    = 92
C_MAIN_CNT    = 96
C_IN_MAIN     = 100
C_PSP         = 104
// Current token (40 bytes: 112..151)
C_TOK_KIND    = 112
C_TOK_LEN     = 116
C_TOK_PTR     = 120
C_TOK_VAL     = 128
C_TOK_IS_NEG  = 136
C_TOK_LINE    = 140
C_TOK_COL     = 144
C_TOK_OFF     = 148
// Lookahead token (40 bytes: 152..191)
C_PEEK_KIND   = 152
C_PEEK_LEN    = 156
C_PEEK_PTR    = 160
C_PEEK_VAL    = 168
C_PEEK_NEG    = 176
C_PEEK_LINE   = 180
C_PEEK_COL    = 184
C_PEEK_OFF    = 188
// Dynamic arena slice pointers & capacities (192..263)
C_WORDS_PTR   = 192
C_INSNS_PTR   = 200
C_MAIN_PTR    = 208
C_CONSTS_PTR  = 216
C_STRS_PTR    = 224
C_VDEPTHS_PTR = 232
C_WORDS_CAP   = 240
C_INSNS_CAP   = 244
C_MAIN_CAP    = 248
C_CONSTS_CAP  = 252
C_STRS_CAP    = 256
C_VDEPTHS_CAP = 260
// Fixed scratch & parser continuation stack
C_TMP_BUF     = 272     // 256 bytes scratch for filter string / event spec
C_PSTACK      = 528     // 32 x 8 bytes explicit parser continuation stack (kind:u32, aux:u32)
C_MAX_PDEPTH  = 32
C_HDR_SIZE    = 1024    // 16-byte aligned start of dynamic arena slices

// Explicit parser continuation frame kinds (zero recursion)
CFRAME_TOP_BRACE    = 1
CFRAME_MEM_PAREN    = 2
CFRAME_SYM_PAREN    = 3
CFRAME_ASSERT_BRACE = 4
CFRAME_IF_THEN      = 5
CFRAME_IF_ELSE      = 6
CFRAME_TIMES_BRACE  = 7

region rodata, align=8
c_zero4:        dword 0
c_main_name:    byte "__main__"
c_anon_name:    byte "__pred__"

// Keyword -> opcode lookup table: entries of (len:u8, op:u8, flags:u8, imm16:u8, name_bytes...)
// Handled via compact helper matching functions for clarity and speed.
s_dup:      byte "dup"
s_drop:     byte "drop"
s_swap:     byte "swap"
s_over:     byte "over"
s_rot:      byte "rot"
s_nip:      byte "nip"
s_add:      byte "+"
s_sub:      byte "-"
s_mul:      byte "*"
s_udiv:     byte "/u"
s_sdiv:     byte "/s"
s_umod:     byte "%u"
s_smod:     byte "%s"
s_neg:      byte "neg"
s_band:     byte "&"
s_bor:      byte "|"
s_bxor:     byte "^"
s_shl:      byte "<<"
s_shr:      byte ">>"
s_sar:      byte ">>s"
s_eq:       byte "="
s_ne:       byte "!="
s_ult:      byte "<u"
s_ule:      byte "<=u"
s_ugt:      byte ">u"
s_uge:      byte ">=u"
s_slt:      byte "<s"
s_sle:      byte "<=s"
s_sgt:      byte ">s"
s_sge:      byte ">=s"
s_land:     byte "and"
s_lor:      byte "or"
s_lnot:     byte "not"
s_known:    byte "known?"
s_true:     byte "true"
s_false:    byte "false"
s_unknown:  byte "unknown"
s_u8:       byte "u8"
s_u16:      byte "u16"
s_u32:      byte "u32"
s_u64:      byte "u64"
s_i64:      byte "i64"
s_bool:     byte "bool"
s_addr:     byte "addr"
s_reg_at:   byte "reg@"
s_mem_at:   byte "mem@"
s_mem8:     byte "mem8"
s_mem16:    byte "mem16"
s_mem32:    byte "mem32"
s_mem64:    byte "mem64"
s_sym:      byte "sym"
s_pc:       byte "pc"
s_thread:   byte "thread"
s_emit:     byte "emit"
s_print:    byte "print"
s_assert:   byte "assert"
s_if:       byte "if"
s_else:     byte "else"
s_times:    byte "times"
s_repeat:   byte "repeat"
s_each:     byte "each"
s_limit:    byte "limit"
s_b:        byte "b"
s_break:    byte "break"
s_watch:    byte "watch"
s_size:     byte "size"
s_p:        byte "p"
s_si:       byte "si"
s_step:     byte "step"
s_c:        byte "c"
s_continue: byte "continue"
s_open:     byte "open"
s_seek:     byte "seek"
s_diff:     byte "diff"
s_align:    byte "align"
s_map:      byte "map"
s_on:       byte "on"
s_query:    byte "query"
s_anchor:   byte "anchor"
s_dashdash: byte "--"
s_reg_pfx:  byte "reg."
s_ev_pfx:   byte "event."

// Special dotted event fields from architecture §7.2
s_losses_cnt:   byte "losses.count"
s_diff_unm:     byte "diff.unmatched"
s_diff_div:     byte "diff.observed_divergences"
s_pkt_dec:      byte "packet.decode"
s_regs:         byte "regs"
s_ct_rep:       byte "contract.report"

// Built-in x86-64 register names (parallel arrays: names and lengths)
r_rax:    byte "rax"
r_rbx:    byte "rbx"
r_rcx:    byte "rcx"
r_rdx:    byte "rdx"
r_rsi:    byte "rsi"
r_rdi:    byte "rdi"
r_rbp:    byte "rbp"
r_rsp:    byte "rsp"
r_r8:     byte "r8"
r_r9:     byte "r9"
r_r10:    byte "r10"
r_r11:    byte "r11"
r_r12:    byte "r12"
r_r13:    byte "r13"
r_r14:    byte "r14"
r_r15:    byte "r15"
r_rip:    byte "rip"
r_rflags: byte "rflags"

reg_name_ptrs:
    qword r_rax, r_rbx, r_rcx, r_rdx, r_rsi, r_rdi, r_rbp, r_rsp
    qword r_r8, r_r9, r_r10, r_r11, r_r12, r_r13, r_r14, r_r15
    qword r_rip, r_rflags
reg_name_lens:
    byte 3, 3, 3, 3, 3, 3, 3, 3
    byte 2, 2, 3, 3, 3, 3, 3, 3
    byte 3, 6

// Event field names after "event."
ef_kind:  byte "kind"
ef_pc:    byte "pc"
ef_addr:  byte "addr"
ef_value: byte "value"
ef_seq:   byte "seq"
ef_tick:  byte "tick"
ef_actor: byte "actor"
ef_aux:   byte "aux"

ev_name_ptrs:
    qword ef_kind, ef_pc, ef_addr, ef_value, ef_seq, ef_tick, ef_actor, ef_aux
ev_name_lens:
    byte 4, 2, 4, 5, 3, 4, 5, 3
end

region text, align=16
if_arch x86_64

// ---- String equality helper: cmp_tok(rdi=lit_ptr, rsi=lit_len) -> eax=1 if matches current token ----
c_tok_eq:
    cmp esi, [r12 + C_TOK_LEN]
    jne .cte_no
    mov rdx, [r12 + C_TOK_PTR]
    xor ecx, ecx
.cte_lp:
    cmp ecx, esi
    jae .cte_yes
    mov al, byte [rdi + rcx]
    cmp al, byte [rdx + rcx]
    jne .cte_no
    inc ecx
    jmp .cte_lp
.cte_yes:
    mov eax, 1
    ret
.cte_no:
    xor eax, eax
    ret

// Compare two byte slices: c_memeq(rdi=a, rsi=b, edx=len) -> eax=1/0
c_memeq:
    xor ecx, ecx
.cme_lp:
    cmp ecx, edx
    jae .cme_yes
    mov al, byte [rdi + rcx]
    cmp al, byte [rsi + rcx]
    jne .cme_no
    inc ecx
    jmp .cme_lp
.cme_yes:
    mov eax, 1
    ret
.cme_no:
    xor eax, eax
    ret

// ---- Emit helpers ----
// c_cur_pc() -> eax = current instruction index in active buffer
c_cur_pc:
    cmp dword [r12 + C_IN_MAIN], 0
    jne .ccp_main
    mov eax, [r12 + C_INSN_CNT]
    sub eax, [r12 + C_CUR_WSTART]
    ret
.ccp_main:
    mov eax, [r12 + C_MAIN_CNT]
    ret

// c_emit_insn(edi=op, esi=flags, edx=imm16, ecx=imm32) -> eax = local insn idx or negative err
c_emit_insn:
    cmp dword [r12 + C_IN_MAIN], 0
    jne .cei_main
    mov eax, [r12 + C_INSN_CNT]
    cmp eax, [r12 + C_INSNS_CAP]
    jae .cei_lim_insns
    mov r9, [r12 + C_INSNS_PTR]
    lea r8, [r9 + rax*8]
    mov byte  [r8 + ks.KsInsn.op], dil
    mov byte  [r8 + ks.KsInsn.flags], sil
    mov word  [r8 + ks.KsInsn.imm16], dx
    mov dword [r8 + ks.KsInsn.imm32], ecx
    inc dword [r12 + C_INSN_CNT]
    sub eax, [r12 + C_CUR_WSTART]
    ret
.cei_main:
    mov eax, [r12 + C_MAIN_CNT]
    cmp eax, [r12 + C_MAIN_CAP]
    jae .cei_lim_main
    mov r9, [r12 + C_MAIN_PTR]
    lea r8, [r9 + rax*8]
    mov byte  [r8 + ks.KsInsn.op], dil
    mov byte  [r8 + ks.KsInsn.flags], sil
    mov word  [r8 + ks.KsInsn.imm16], dx
    mov dword [r8 + ks.KsInsn.imm32], ecx
    inc dword [r12 + C_MAIN_CNT]
    ret
.cei_lim_insns:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_INSNS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    mov eax, ks.KS_ERR_LIMIT
    ret
.cei_lim_main:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_MAIN_INSNS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    mov eax, ks.KS_ERR_LIMIT
    ret

// c_patch_imm32(edi=local_idx, esi=new_imm32)
c_patch_imm32:
    cmp dword [r12 + C_IN_MAIN], 0
    jne .cpi_main
    add edi, [r12 + C_CUR_WSTART]
    mov r8, [r12 + C_INSNS_PTR]
    mov dword [r8 + rdi*8 + ks.KsInsn.imm32], esi
    ret
.cpi_main:
    mov r8, [r12 + C_MAIN_PTR]
    mov dword [r8 + rdi*8 + ks.KsInsn.imm32], esi
    ret

// c_add_str(rdi=ptr, esi=len) -> eax = str_off or negative err
c_add_str:
    mov eax, [r12 + C_STR_LEN]
    lea ecx, [eax + esi]
    cmp ecx, eax
    jb .cas_lim                             // u32 overflow check
    cmp ecx, [r12 + C_STRS_CAP]
    ja .cas_lim
    mov r8, [r12 + C_STRS_PTR]
    add r8, rax
    xor edx, edx
.cas_lp:
    cmp edx, esi
    jae .cas_done
    mov r9b, byte [rdi + rdx]
    mov byte [r8 + rdx], r9b
    inc edx
    jmp .cas_lp
.cas_done:
    mov [r12 + C_STR_LEN], ecx
    ret
.cas_lim:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_STRS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    mov eax, ks.KS_ERR_LIMIT
    ret

// c_add_const(edi=tag, esi=aux, rdx=val) -> eax = const_idx or negative err
c_add_const:
    mov eax, [r12 + C_CONST_CNT]
    cmp eax, [r12 + C_CONSTS_CAP]
    jae .cac_lim
    mov ecx, eax
    shl ecx, 4
    mov r8, [r12 + C_CONSTS_PTR]
    add r8, rcx
    mov dword [r8 + ks.KsVal.tag], edi
    mov dword [r8 + ks.KsVal.aux], esi
    mov qword [r8 + ks.KsVal.val], rdx
    inc dword [r12 + C_CONST_CNT]
    ret
.cac_lim:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_CONSTS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    mov eax, ks.KS_ERR_LIMIT
    ret

// ---- Lexer ----
// c_lex_next(): populates C_TOK_* (consumes peek if C_HAS_PEEK != 0)
c_lex_next:
    cmp dword [r12 + C_HAS_PEEK], 0
    je .lex_scan
    mov dword [r12 + C_HAS_PEEK], 0
    // Copy 40 bytes from C_PEEK_* to C_TOK_*
    mov rax, [r12 + C_PEEK_KIND]
    mov [r12 + C_TOK_KIND], rax
    mov rax, [r12 + C_PEEK_PTR]
    mov [r12 + C_TOK_PTR], rax
    mov rax, [r12 + C_PEEK_VAL]
    mov [r12 + C_TOK_VAL], rax
    mov rax, [r12 + C_PEEK_NEG]
    mov [r12 + C_TOK_IS_NEG], rax
    mov rax, [r12 + C_PEEK_COL]
    mov [r12 + C_TOK_COL], rax
    ret

.lex_scan:
    mov rsi, [r12 + C_SRC_PTR]
    mov r8,  [r12 + C_SRC_POS]
    mov r9,  [r12 + C_SRC_LEN]

.skip_ws:
    cmp r8, r9
    jae .lex_eof
    movzx eax, byte [rsi + r8]
    cmp al, ' '
    je .ws_inc
    cmp al, 9                               // '\t'
    je .ws_inc
    cmp al, 13                              // '\r'
    je .ws_inc
    cmp al, 10                              // '\n'
    je .ws_nl
    cmp al, '#'
    je .skip_comment
    jmp .tok_start
.ws_inc:
    inc r8
    inc dword [r12 + C_COL]
    jmp .skip_ws
.ws_nl:
    inc r8
    inc dword [r12 + C_LINE]
    mov dword [r12 + C_COL], 1
    jmp .skip_ws
.skip_comment:
    inc r8
    cmp r8, r9
    jae .lex_eof
    cmp byte [rsi + r8], 10
    jne .skip_comment
    jmp .ws_nl

.lex_eof:
    mov [r12 + C_SRC_POS], r8
    mov dword [r12 + C_TOK_KIND], TOK_EOF
    mov dword [r12 + C_TOK_LEN], 0
    ret

.tok_start:
    mov ecx, [r12 + C_LINE]
    mov [r12 + C_TOK_LINE], ecx
    mov ecx, [r12 + C_COL]
    mov [r12 + C_TOK_COL], ecx
    mov [r12 + C_TOK_OFF], r8d
    lea rdx, [rsi + r8]
    mov [r12 + C_TOK_PTR], rdx
    mov dword [r12 + C_TOK_IS_NEG], 0

    // Single-character delimiters
    cmp al, '{'
    je .tok_lbrace
    cmp al, '}'
    je .tok_rbrace
    cmp al, '('
    je .tok_lparen
    cmp al, ')'
    je .tok_rparen
    cmp al, ','
    je .tok_comma
    cmp al, '"'
    je .tok_str
    jmp .tok_word

.tok_lbrace:
    mov ecx, TOK_LBRACE
    jmp .tok_single
.tok_rbrace:
    mov ecx, TOK_RBRACE
    jmp .tok_single
.tok_lparen:
    mov ecx, TOK_LPAREN
    jmp .tok_single
.tok_rparen:
    mov ecx, TOK_RPAREN
    jmp .tok_single
.tok_comma:
    mov ecx, TOK_COMMA
.tok_single:
    inc r8
    inc dword [r12 + C_COL]
    mov [r12 + C_SRC_POS], r8
    mov [r12 + C_TOK_KIND], ecx
    mov dword [r12 + C_TOK_LEN], 1
    ret

.tok_str:
    inc r8                                  // skip opening '"'
    inc dword [r12 + C_COL]
    lea rdx, [rsi + r8]
    mov [r12 + C_TOK_PTR], rdx
    mov r10, r8
.str_lp:
    cmp r8, r9
    jae .str_unterm
    movzx eax, byte [rsi + r8]
    cmp al, '"'
    je .str_end
    cmp al, 10
    je .str_unterm
    inc r8
    inc dword [r12 + C_COL]
    jmp .str_lp
.str_end:
    mov rax, r8
    sub rax, r10
    mov [r12 + C_TOK_LEN], eax
    inc r8                                  // skip closing '"'
    inc dword [r12 + C_COL]
    mov [r12 + C_SRC_POS], r8
    mov dword [r12 + C_TOK_KIND], TOK_STR
    ret
.str_unterm:
    mov [r12 + C_SRC_POS], r8
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov dword [r12 + C_TOK_KIND], TOK_EOF
    ret

.tok_word:
    mov r10, r8
.word_lp:
    cmp r8, r9
    jae .word_end
    movzx eax, byte [rsi + r8]
    cmp al, ' '
    jbe .word_end
    cmp al, '{'
    je .word_end
    cmp al, '}'
    je .word_end
    cmp al, '('
    je .word_end
    cmp al, ')'
    je .word_end
    cmp al, ','
    je .word_end
    cmp al, '"'
    je .word_end
    cmp al, '#'
    je .word_end
    inc r8
    inc dword [r12 + C_COL]
    jmp .word_lp
.word_end:
    mov [r12 + C_SRC_POS], r8
    mov rcx, r8
    sub rcx, r10                            // len
    mov [r12 + C_TOK_LEN], ecx
    lea rdi, [rsi + r10]                    // start ptr

    // Check standalone ':'
    cmp ecx, 1
    jne .chk_int
    cmp byte [rdi], ':'
    jne .chk_int
    mov dword [r12 + C_TOK_KIND], TOK_COLON
    ret

.chk_int:
    // Check hex 0x... or decimal [0-9]... or -[0-9]...
    movzx eax, byte [rdi]
    cmp al, '-'
    je .chk_neg_int
    cmp al, '0'
    jb .is_ident
    cmp al, '9'
    ja .is_ident
    // Check 0x / 0X
    cmp ecx, 3
    jb .parse_dec
    cmp al, '0'
    jne .parse_dec
    movzx eax, byte [rdi + 1]
    cmp al, 'x'
    je .parse_hex
    cmp al, 'X'
    je .parse_hex
    jmp .parse_dec

.chk_neg_int:
    cmp ecx, 2
    jb .is_ident                            // bare '-' is sub operator
    movzx eax, byte [rdi + 1]
    cmp al, '0'
    jb .is_ident
    cmp al, '9'
    ja .is_ident
    mov dword [r12 + C_TOK_IS_NEG], 1
    inc rdi
    dec ecx
    jmp .parse_dec

.parse_hex:
    add rdi, 2
    sub ecx, 2
    xor rax, rax
    xor edx, edx
.hex_lp:
    cmp edx, ecx
    jae .int_ok
    movzx r10d, byte [rdi + rdx]
    cmp r10b, '0'
    jb .is_ident
    cmp r10b, '9'
    jbe .hex_dig
    cmp r10b, 'a'
    jb .hex_up
    cmp r10b, 'f'
    ja .is_ident
    sub r10b, 'a' - 10
    jmp .hex_acc
.hex_up:
    cmp r10b, 'A'
    jb .is_ident
    cmp r10b, 'F'
    ja .is_ident
    sub r10b, 'A' - 10
    jmp .hex_acc
.hex_dig:
    sub r10b, '0'
.hex_acc:
    shl rax, 4
    or rax, r10
    inc edx
    jmp .hex_lp

.parse_dec:
    xor rax, rax
    xor edx, edx
.dec_lp:
    cmp edx, ecx
    jae .dec_done
    movzx r10d, byte [rdi + rdx]
    cmp r10b, '0'
    jb .is_ident
    cmp r10b, '9'
    ja .is_ident
    sub r10b, '0'
    imul rax, rax, 10
    add rax, r10
    inc edx
    jmp .dec_lp
.dec_done:
    cmp dword [r12 + C_TOK_IS_NEG], 0
    je .int_ok
    neg rax
.int_ok:
    mov [r12 + C_TOK_VAL], rax
    mov dword [r12 + C_TOK_KIND], TOK_INT
    ret

.is_ident:
    mov dword [r12 + C_TOK_KIND], TOK_IDENT
    ret

// Save current token as peek (unget)
c_lex_unget:
    mov dword [r12 + C_HAS_PEEK], 1
    mov rax, [r12 + C_TOK_KIND]
    mov [r12 + C_PEEK_KIND], rax
    mov rax, [r12 + C_TOK_PTR]
    mov [r12 + C_PEEK_PTR], rax
    mov rax, [r12 + C_TOK_VAL]
    mov [r12 + C_PEEK_VAL], rax
    mov rax, [r12 + C_TOK_IS_NEG]
    mov [r12 + C_PEEK_NEG], rax
    mov rax, [r12 + C_TOK_COL]
    mov [r12 + C_PEEK_COL], rax
    ret

// ---- Push a parser continuation frame (edi=kind, esi=aux) -> eax=0 or KS_ERR_SYNTAX ----
c_pstack_push:
    mov eax, [r12 + C_PSP]
    cmp eax, C_MAX_PDEPTH
    jae .cps_ovf
    mov ecx, eax
    shl ecx, 3
    mov [r12 + C_PSTACK + rcx], edi
    mov [r12 + C_PSTACK + rcx + 4], esi
    inc eax
    mov [r12 + C_PSP], eax
    xor eax, eax
    ret
.cps_ovf:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_PDEPTH
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov eax, ks.KS_ERR_SYNTAX
    ret

// ---- Compile a single expression step (current token already loaded) ----
// Non-recursive: nested constructs push a continuation frame onto C_PSTACK.
// Returns eax = 0 on OK, <0 on error.
c_compile_expr_step:
    mov eax, [r12 + C_TOK_KIND]
    cmp eax, TOK_INT
    je .ce_int
    cmp eax, TOK_STR
    je .ce_str
    cmp eax, TOK_IDENT
    je .ce_ident
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov eax, ks.KS_ERR_SYNTAX
    ret

.ce_int:
    mov rax, [r12 + C_TOK_VAL]
    cmp dword [r12 + C_TOK_IS_NEG], 0
    jne .ce_int_i64
    // Unsigned: if fits in u32 -> OP_PUSH_I32, else OP_PUSH_CONST
    mov ecx, 0xffffffff
    cmp rax, rcx
    ja .ce_int_u64_const
    mov edi, ks.OP_PUSH_I32
    xor esi, esi
    xor edx, edx
    mov ecx, eax
    call c_emit_insn
    sar eax, 31
    ret
.ce_int_u64_const:
    xor edi, edi
    xor esi, esi
    mov rdx, rax
    call c_add_const
    test eax, eax
    js .ce_ret
    mov ecx, eax
    mov edi, ks.OP_PUSH_CONST
    xor esi, esi
    xor edx, edx
    call c_emit_insn
    sar eax, 31
    ret
.ce_int_i64:
    mov edi, ks.KS_VAL_I64
    xor esi, esi
    mov rdx, rax
    call c_add_const
    test eax, eax
    js .ce_ret
    mov ecx, eax
    mov edi, ks.OP_PUSH_CONST
    xor esi, esi
    xor edx, edx
    call c_emit_insn
    sar eax, 31
    ret

.ce_str:
    mov rdi, [r12 + C_TOK_PTR]
    mov esi, [r12 + C_TOK_LEN]
    call c_add_str
    test eax, eax
    js .ce_ret
    mov ecx, eax                            // str_off
    mov edx, [r12 + C_TOK_LEN]              // len
    mov edi, ks.OP_PUSH_STR
    xor esi, esi
    call c_emit_insn
    sar eax, 31
    ret

.ce_ident:
    // Check boolean / unknown literals
    lea rdi, [s_true]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .ce_true
    lea rdi, [s_false]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .ce_false
    lea rdi, [s_unknown]
    mov esi, 7
    call c_tok_eq
    test eax, eax
    jnz .ce_unknown

    // Check stack ops
    lea rdi, [s_dup]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_dup
    lea rdi, [s_drop]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_drop
    lea rdi, [s_swap]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_swap
    lea rdi, [s_over]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_over
    lea rdi, [s_rot]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_rot
    lea rdi, [s_nip]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_nip

    // Arithmetic & bitwise
    lea rdi, [s_add]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_add
    lea rdi, [s_sub]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_sub
    lea rdi, [s_mul]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_mul
    lea rdi, [s_udiv]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_udiv
    lea rdi, [s_sdiv]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_sdiv
    lea rdi, [s_umod]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_umod
    lea rdi, [s_smod]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_smod
    lea rdi, [s_neg]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_neg
    lea rdi, [s_band]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_band
    lea rdi, [s_bor]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_bor
    lea rdi, [s_bxor]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_bxor
    lea rdi, [s_shl]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_shl
    lea rdi, [s_shr]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_shr
    lea rdi, [s_sar]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_sar

    // Comparisons
    lea rdi, [s_eq]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .op_eq
    lea rdi, [s_ne]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_ne
    lea rdi, [s_ult]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_ult
    lea rdi, [s_ule]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_ule
    lea rdi, [s_ugt]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_ugt
    lea rdi, [s_uge]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_uge
    lea rdi, [s_slt]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_slt
    lea rdi, [s_sle]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_sle
    lea rdi, [s_sgt]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_sgt
    lea rdi, [s_sge]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_sge

    // Logic, known?, casts, addr
    lea rdi, [s_land]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_land
    lea rdi, [s_lor]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_lor
    lea rdi, [s_lnot]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_lnot
    lea rdi, [s_known]
    mov esi, 6
    call c_tok_eq
    test eax, eax
    jnz .op_known
    lea rdi, [s_u8]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_cast_u8
    lea rdi, [s_u16]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_cast_u16
    lea rdi, [s_u32]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_cast_u32
    lea rdi, [s_u64]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_cast_u64
    lea rdi, [s_i64]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .op_cast_i64
    lea rdi, [s_bool]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_cast_bool
    lea rdi, [s_addr]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_mk_addr

    // Target & host reads
    lea rdi, [s_reg_at]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_reg_dyn
    lea rdi, [s_mem_at]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_mem_dyn
    lea rdi, [s_mem8]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .ce_mem8
    lea rdi, [s_mem16]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .ce_mem16
    lea rdi, [s_mem32]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .ce_mem32
    lea rdi, [s_mem64]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .ce_mem64
    lea rdi, [s_sym]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .ce_sym
    lea rdi, [s_pc]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .op_pc
    lea rdi, [s_thread]
    mov esi, 6
    call c_tok_eq
    test eax, eax
    jnz .op_thread

    // Output, assert, control flow inside blocks
    lea rdi, [s_emit]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .op_emit
    lea rdi, [s_print]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .op_emit
    lea rdi, [s_assert]
    mov esi, 6
    call c_tok_eq
    test eax, eax
    jnz .ce_assert
    lea rdi, [s_if]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .ce_if
    lea rdi, [s_times]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .ce_times
    lea rdi, [s_repeat]
    mov esi, 6
    call c_tok_eq
    test eax, eax
    jnz .ce_times

    // Special dotted event fields from §7.2
    lea rdi, [s_losses_cnt]
    mov esi, 12
    call c_tok_eq
    test eax, eax
    jnz .ev_losses
    lea rdi, [s_diff_unm]
    mov esi, 14
    call c_tok_eq
    test eax, eax
    jnz .ev_diff_unm
    lea rdi, [s_diff_div]
    mov esi, 25
    call c_tok_eq
    test eax, eax
    jnz .ev_diff_div
    lea rdi, [s_pkt_dec]
    mov esi, 13
    call c_tok_eq
    test eax, eax
    jnz .ev_pkt_dec
    lea rdi, [s_regs]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .ev_regs
    lea rdi, [s_ct_rep]
    mov esi, 15
    call c_tok_eq
    test eax, eax
    jnz .ev_ct_rep

    // Check "reg.<name>" prefix
    cmp dword [r12 + C_TOK_LEN], 4
    jbe .chk_ev_pfx
    mov rdi, [r12 + C_TOK_PTR]
    lea rsi, [s_reg_pfx]
    mov edx, 4
    call c_memeq
    test eax, eax
    jnz .ce_reg_dot

.chk_ev_pfx:
    // Check "event.<name>" prefix
    cmp dword [r12 + C_TOK_LEN], 6
    jbe .chk_user_word
    mov rdi, [r12 + C_TOK_PTR]
    lea rsi, [s_ev_pfx]
    mov edx, 6
    call c_memeq
    test eax, eax
    jnz .ce_ev_dot

.chk_user_word:
    // Search previously defined words in C_WORDS_PTR (strict DAG -> no recursion!)
    mov r8d, [r12 + C_WORD_CNT]
    xor r9d, r9d
.uw_loop:
    cmp r9d, r8d
    jae .ce_undef
    imul rax, r9, ks.KsWordDesc.SIZE
    mov r10, [r12 + C_WORDS_PTR]
    add r10, rax
    movzx ecx, word [r10 + ks.KsWordDesc.name_len]
    cmp ecx, [r12 + C_TOK_LEN]
    jne .uw_next
    mov eax, [r10 + ks.KsWordDesc.name_off]
    mov rdi, [r12 + C_STRS_PTR]
    add rdi, rax
    mov rsi, [r12 + C_TOK_PTR]
    mov edx, ecx
    call c_memeq
    test eax, eax
    jnz .uw_found
.uw_next:
    inc r9d
    jmp .uw_loop
.uw_found:
    mov edi, ks.OP_CALL
    xor esi, esi
    xor edx, edx
    mov ecx, r9d
    call c_emit_insn
    sar eax, 31
    ret

.ce_undef:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_UNDEF_WORD
    mov eax, ks.KS_ERR_UNDEF_WORD
    ret

// ---- Simple 0-operand emitters ----
.ce_true:
    mov edi, ks.OP_PUSH_I32
    mov esi, ks.KS_VAL_BOOL
    xor edx, edx
    mov ecx, 1
    call c_emit_insn
    sar eax, 31
    ret
.ce_false:
    mov edi, ks.OP_PUSH_I32
    mov esi, ks.KS_VAL_BOOL
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret
.ce_unknown:
    mov edi, ks.OP_PUSH_I32
    mov esi, ks.KS_VAL_UNKNOWN
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

.op_dup:    mov edi, ks.OP_DUP
            jmp .emit0
.op_drop:   mov edi, ks.OP_DROP
            jmp .emit0
.op_swap:   mov edi, ks.OP_SWAP
            jmp .emit0
.op_over:   mov edi, ks.OP_OVER
            jmp .emit0
.op_rot:    mov edi, ks.OP_ROT
            jmp .emit0
.op_nip:    mov edi, ks.OP_NIP
            jmp .emit0
.op_add:    mov edi, ks.OP_ADD
            jmp .emit0
.op_sub:    mov edi, ks.OP_SUB
            jmp .emit0
.op_mul:    mov edi, ks.OP_MUL
            jmp .emit0
.op_udiv:   mov edi, ks.OP_UDIV
            jmp .emit0
.op_sdiv:   mov edi, ks.OP_SDIV
            jmp .emit0
.op_umod:   mov edi, ks.OP_UMOD
            jmp .emit0
.op_smod:   mov edi, ks.OP_SMOD
            jmp .emit0
.op_neg:    mov edi, ks.OP_NEG
            jmp .emit0
.op_band:   mov edi, ks.OP_BIT_AND
            jmp .emit0
.op_bor:    mov edi, ks.OP_BIT_OR
            jmp .emit0
.op_bxor:   mov edi, ks.OP_BIT_XOR
            jmp .emit0
.op_shl:    mov edi, ks.OP_SHL
            jmp .emit0
.op_shr:    mov edi, ks.OP_SHR
            jmp .emit0
.op_sar:    mov edi, ks.OP_SAR
            jmp .emit0
.op_eq:     mov edi, ks.OP_EQ
            jmp .emit0
.op_ne:     mov edi, ks.OP_NE
            jmp .emit0
.op_ult:    mov edi, ks.OP_ULT
            jmp .emit0
.op_ule:    mov edi, ks.OP_ULE
            jmp .emit0
.op_ugt:    mov edi, ks.OP_UGT
            jmp .emit0
.op_uge:    mov edi, ks.OP_UGE
            jmp .emit0
.op_slt:    mov edi, ks.OP_SLT
            jmp .emit0
.op_sle:    mov edi, ks.OP_SLE
            jmp .emit0
.op_sgt:    mov edi, ks.OP_SGT
            jmp .emit0
.op_sge:    mov edi, ks.OP_SGE
            jmp .emit0
.op_land:   mov edi, ks.OP_LAND
            jmp .emit0
.op_lor:    mov edi, ks.OP_LOR
            jmp .emit0
.op_lnot:   mov edi, ks.OP_LNOT
            jmp .emit0
.op_known:  mov edi, ks.OP_KNOWN
            jmp .emit0
.op_mk_addr: mov edi, ks.OP_MK_ADDR
            jmp .emit0
.op_reg_dyn: mov edi, ks.OP_REG_DYN
            jmp .emit0
.op_mem_dyn: mov edi, ks.OP_MEM_DYN
            jmp .emit0
.op_pc:     mov edi, ks.OP_PC
            jmp .emit0
.op_thread: mov edi, ks.OP_THREAD
            jmp .emit0
.op_emit:   mov edi, ks.OP_EMIT
.emit0:
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

.op_cast_u8:   mov esi, ks.KS_VAL_U8
               jmp .emit_cast
.op_cast_u16:  mov esi, ks.KS_VAL_U16
               jmp .emit_cast
.op_cast_u32:  mov esi, ks.KS_VAL_U32
               jmp .emit_cast
.op_cast_u64:  xor esi, esi
               jmp .emit_cast
.op_cast_i64:  mov esi, ks.KS_VAL_I64
               jmp .emit_cast
.op_cast_bool: mov esi, ks.KS_VAL_BOOL
.emit_cast:
    mov edi, ks.OP_CAST
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// ---- Event field helpers ----
.ev_losses:   mov edx, ks.KS_EV_LOSSES_COUNT
              jmp .emit_ev_id
.ev_diff_unm: mov edx, ks.KS_EV_DIFF_UNMATCHED
              jmp .emit_ev_id
.ev_diff_div: mov edx, ks.KS_EV_DIFF_DIVERGENCES
              jmp .emit_ev_id
.ev_pkt_dec:  mov edx, ks.KS_EV_PACKET_DECODE
              jmp .emit_ev_id
.ev_regs:     mov edx, ks.KS_EV_REGS
              jmp .emit_ev_id
.ev_ct_rep:   mov edx, ks.KS_EV_CONTRACT_REPORT
.emit_ev_id:
    mov edi, ks.OP_EVENT_FIELD
    xor esi, esi
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// ---- reg.<name> ----
.ce_reg_dot:
    mov r10, [r12 + C_TOK_PTR]
    add r10, 4                              // skip "reg."
    mov r11d, [r12 + C_TOK_LEN]
    sub r11d, 4
    xor r8d, r8d
.reg_search:
    cmp r8d, 18
    jae .reg_named
    lea r9, [reg_name_lens]
    movzx edx, byte [r9 + r8]
    cmp edx, r11d
    jne .reg_next
    lea r9, [reg_name_ptrs]
    mov rdi, [r9 + r8*8]
    mov rsi, r10
    call c_memeq
    test eax, eax
    jnz .reg_id_found
.reg_next:
    inc r8d
    jmp .reg_search
.reg_id_found:
    mov edi, ks.OP_REG_READ
    xor esi, esi
    mov edx, r8d
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret
.reg_named:
    mov rdi, r10
    mov esi, r11d
    call c_add_str
    test eax, eax
    js .ce_ret
    mov ecx, eax
    mov edi, ks.OP_REG_READ
    mov esi, r11d
    mov edx, ks.KS_REG_NAMED
    call c_emit_insn
    sar eax, 31
    ret

// ---- event.<field> ----
.ce_ev_dot:
    mov r10, [r12 + C_TOK_PTR]
    add r10, 6                              // skip "event."
    mov r11d, [r12 + C_TOK_LEN]
    sub r11d, 6
    xor r8d, r8d
.ev_search:
    cmp r8d, 8
    jae .ev_named
    lea r9, [ev_name_lens]
    movzx edx, byte [r9 + r8]
    cmp edx, r11d
    jne .ev_next
    lea r9, [ev_name_ptrs]
    mov rdi, [r9 + r8*8]
    mov rsi, r10
    call c_memeq
    test eax, eax
    jnz .ev_id_found
.ev_next:
    inc r8d
    jmp .ev_search
.ev_id_found:
    lea edx, [r8d + 1]                      // KS_EV_KIND=1 .. KS_EV_AUX=8
    jmp .emit_ev_id
.ev_named:
    mov rdi, r10
    mov esi, r11d
    call c_add_str
    test eax, eax
    js .ce_ret
    mov ecx, eax
    mov edi, ks.OP_EVENT_FIELD
    mov esi, r11d
    mov edx, ks.KS_EV_NAMED
    call c_emit_insn
    sar eax, 31
    ret

// ---- mem8/16/32/64 & sym (with optional call-syntax sugar `mem64(...)`, `sym("...")`) ----
.ce_mem8:  mov eax, 1
           jmp .ce_mem_common
.ce_mem16: mov eax, 2
           jmp .ce_mem_common
.ce_mem32: mov eax, 4
           jmp .ce_mem_common
.ce_mem64: mov eax, 8
.ce_mem_common:
    push rax
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LPAREN
    jne .mem_postfix
    mov edi, CFRAME_MEM_PAREN
    pop rsi                                 // size
    call c_pstack_push
    ret
.mem_postfix:
    call c_lex_unget
    pop rsi                                 // size
    mov edi, ks.OP_MEM_READ
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

.ce_sym:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LPAREN
    jne .sym_postfix
    mov edi, CFRAME_SYM_PAREN
    xor esi, esi
    call c_pstack_push
    ret
.sym_postfix:
    call c_lex_unget
    mov edi, ks.OP_SYM
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// ---- assert { expr } "msg" OR postfix `cond "msg" assert` ----
.ce_assert:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .assert_postfix
    mov edi, CFRAME_ASSERT_BRACE
    xor esi, esi
    call c_pstack_push
    ret
.assert_postfix:
    call c_lex_unget
    mov edi, ks.OP_ASSERT_DYN
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// ---- if { then_body } [else { else_body }] ----
.ce_if:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .ce_syn
    mov edi, ks.OP_JZ
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .ce_ret
    mov edi, CFRAME_IF_THEN
    mov esi, eax                            // jz_idx
    call c_pstack_push
    ret

// ---- count times { body } / count repeat { body } ----
.ce_times:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .ce_syn
    mov edi, ks.OP_LOOP_BEGIN
    xor esi, esi
    xor edx, edx                            // max_bound = 0 -> use budget.max_loop_iters
    xor ecx, ecx                            // end_idx placeholder
    call c_emit_insn
    test eax, eax
    js .ce_ret
    mov edi, CFRAME_TIMES_BRACE
    mov esi, eax                            // begin_idx
    call c_pstack_push
    ret

.ce_syn:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov eax, ks.KS_ERR_SYNTAX
.ce_ret:
    ret

// ---- Non-recursive explicit-stack expression/block compiler driver ----
// edi = 0 (single expression item, current token loaded), 1 (brace block, '{' consumed)
c_compile_expr_driver:
    mov dword [r12 + C_PSP], 0
    test edi, edi
    jnz .ced_init_brace
    call c_compile_expr_step
    test eax, eax
    js .ced_ret
    cmp dword [r12 + C_PSP], 0
    je .ced_ok
    jmp .ced_lp
.ced_init_brace:
    mov edi, CFRAME_TOP_BRACE
    xor esi, esi
    call c_pstack_push
    test eax, eax
    js .ced_ret

.ced_lp:
    call c_lex_next
    mov ecx, [r12 + C_PSP]
    dec ecx
    shl ecx, 3
    mov edx, [r12 + C_PSTACK + rcx]         // top frame kind
    mov eax, TOK_RBRACE
    cmp edx, CFRAME_MEM_PAREN
    je .ced_want_rp
    cmp edx, CFRAME_SYM_PAREN
    jne .ced_chk_delim
.ced_want_rp:
    mov eax, TOK_RPAREN
.ced_chk_delim:
    cmp dword [r12 + C_TOK_KIND], eax
    je .ced_close
    cmp dword [r12 + C_TOK_KIND], TOK_EOF
    je .ced_syn
    call c_compile_expr_step
    test eax, eax
    js .ced_ret
    jmp .ced_lp

.ced_close:
    // Pop top frame: edx = kind, eax = aux
    mov ecx, [r12 + C_PSP]
    dec ecx
    mov [r12 + C_PSP], ecx
    shl ecx, 3
    mov edx, [r12 + C_PSTACK + rcx]
    mov eax, [r12 + C_PSTACK + rcx + 4]

    cmp edx, CFRAME_TOP_BRACE
    je .ced_after_pop
    cmp edx, CFRAME_MEM_PAREN
    je .ced_fin_mem
    cmp edx, CFRAME_SYM_PAREN
    je .ced_fin_sym
    cmp edx, CFRAME_ASSERT_BRACE
    je .ced_fin_assert
    cmp edx, CFRAME_IF_THEN
    je .ced_fin_if_then
    cmp edx, CFRAME_IF_ELSE
    je .ced_fin_if_else
    cmp edx, CFRAME_TIMES_BRACE
    je .ced_fin_times
    jmp .ced_syn

.ced_fin_mem:
    mov esi, eax                            // size
    mov edi, ks.OP_MEM_READ
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .ced_ret
    jmp .ced_after_pop

.ced_fin_sym:
    mov edi, ks.OP_SYM
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .ced_ret
    jmp .ced_after_pop

.ced_fin_assert:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .ced_assert_nomsg
    mov rdi, [r12 + C_TOK_PTR]
    mov esi, [r12 + C_TOK_LEN]
    call c_add_str
    test eax, eax
    js .ced_ret
    mov ecx, eax
    mov edx, [r12 + C_TOK_LEN]
    mov edi, ks.OP_ASSERT
    xor esi, esi
    call c_emit_insn
    test eax, eax
    js .ced_ret
    jmp .ced_after_pop
.ced_assert_nomsg:
    call c_lex_unget
    mov edi, ks.OP_ASSERT
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .ced_ret
    jmp .ced_after_pop

.ced_fin_if_then:
    push rax                                // save jz_idx
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .ced_if_no_else
    lea rdi, [s_else]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jz .ced_if_no_else
    mov edi, ks.OP_JMP
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .ced_pop_err
    pop rdi                                 // jz_idx
    push rax                                // save jmp_idx
    call c_cur_pc
    mov esi, eax
    call c_patch_imm32
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .ced_pop_syn
    mov edi, CFRAME_IF_ELSE
    pop rsi                                 // jmp_idx
    call c_pstack_push
    test eax, eax
    js .ced_ret
    jmp .ced_after_pop
.ced_if_no_else:
    call c_lex_unget
    pop rdi                                 // jz_idx
    call c_cur_pc
    mov esi, eax
    call c_patch_imm32
    jmp .ced_after_pop

.ced_fin_if_else:
    push rax                                // jmp_idx
    call c_cur_pc
    mov esi, eax
    pop rdi
    call c_patch_imm32
    jmp .ced_after_pop

.ced_fin_times:
    push rax                                // begin_idx
    mov ecx, eax
    mov edi, ks.OP_LOOP_END
    xor esi, esi
    xor edx, edx
    call c_emit_insn
    test eax, eax
    js .ced_pop_err
    mov esi, eax                            // end_idx
    pop rdi                                 // begin_idx
    call c_patch_imm32

.ced_after_pop:
    cmp dword [r12 + C_PSP], 0
    jne .ced_lp
.ced_ok:
    xor eax, eax
.ced_ret:
    ret
.ced_pop_syn:
    pop rdi
.ced_syn:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov eax, ks.KS_ERR_SYNTAX
    ret
.ced_pop_err:
    pop rdi
    ret

// ---- Compile a single expression item (current token already loaded) ----
c_compile_expr_tok:
    xor edi, edi
    call c_compile_expr_driver
    ret

// ---- Compile block until matching '}' (opening '{' already consumed) ----
c_compile_brace_block:
    mov edi, 1
    call c_compile_expr_driver
    ret

// ---- Compile named word definition `: name ( in... -- out... ) { body }` ----
c_compile_word_def:
    mov eax, [r12 + C_WORD_CNT]
    inc eax                                 // leave room for __main__
    cmp eax, [r12 + C_WORDS_CAP]
    jae .cwd_lim

    // Word name
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cwd_syn
    mov rdi, [r12 + C_TOK_PTR]
    mov esi, [r12 + C_TOK_LEN]
    push rsi
    call c_add_str
    pop rsi
    test eax, eax
    js .cwd_ret
    mov r14d, eax                           // name_off
    mov r15d, esi                           // name_len

    // Stack effect `( in1 in2 -- out1 )`
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LPAREN
    jne .cwd_syn
    xor ebx, ebx                            // in_arity
.cwd_in_lp:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cwd_syn
    lea rdi, [s_dashdash]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .cwd_out_start
    inc ebx
    cmp ebx, ks.KS_MAX_STACK_HOST
    ja .cwd_syn
    jmp .cwd_in_lp
.cwd_out_start:
    xor ebp, ebp                            // out_arity
.cwd_out_lp:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_RPAREN
    je .cwd_body
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cwd_syn
    inc ebp
    cmp ebp, ks.KS_MAX_STACK_HOST
    ja .cwd_syn
    jmp .cwd_out_lp

.cwd_body:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cwd_syn

    // Switch emission to C_INSNS_OFF
    mov dword [r12 + C_IN_MAIN], 0
    mov eax, [r12 + C_INSN_CNT]
    mov [r12 + C_CUR_WSTART], eax
    push r14                                // name_off
    push r15                                // name_len
    push rbx                                // in_arity
    push rbp                                // out_arity

    call c_compile_brace_block
    test eax, eax
    js .cwd_pop4_err

    // Emit OP_RET
    mov edi, ks.OP_RET
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .cwd_pop4_err

    // Fill KsWordDesc
    pop rbp                                 // out_arity
    pop rbx                                 // in_arity
    pop r15                                 // name_len
    pop r14                                 // name_off
    mov eax, [r12 + C_WORD_CNT]
    imul rcx, rax, ks.KsWordDesc.SIZE
    mov r8, [r12 + C_WORDS_PTR]
    add r8, rcx
    mov dword [r8 + ks.KsWordDesc.name_off], r14d
    mov word  [r8 + ks.KsWordDesc.name_len], r15w
    mov byte  [r8 + ks.KsWordDesc.in_arity], bl
    mov byte  [r8 + ks.KsWordDesc.out_arity], bpl
    mov edx, [r12 + C_CUR_WSTART]
    mov dword [r8 + ks.KsWordDesc.code_off], edx
    mov ecx, [r12 + C_INSN_CNT]
    sub ecx, edx
    mov dword [r8 + ks.KsWordDesc.code_len], ecx
    mov dword [r8 + ks.KsWordDesc.flags], 0
    mov dword [r8 + ks.KsWordDesc.max_stack], 0
    inc dword [r12 + C_WORD_CNT]
    mov dword [r12 + C_IN_MAIN], 1
    xor eax, eax
    ret

.cwd_pop4_err:
    add rsp, 32
    mov dword [r12 + C_IN_MAIN], 1
    ret
.cwd_lim:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_WORDS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    mov eax, ks.KS_ERR_LIMIT
    ret
.cwd_syn:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov eax, ks.KS_ERR_SYNTAX
.cwd_ret:
    ret

// ---- Top-level statement compiler (host commands + expressions) ----
c_compile_stmt:
    mov eax, [r12 + C_TOK_KIND]
    cmp eax, TOK_COLON
    je c_compile_word_def
    cmp eax, TOK_LBRACE
    je c_compile_brace_block
    cmp eax, TOK_IDENT
    jne c_compile_expr_tok

    // Host commands (only check if host profile)
    cmp dword [r12 + C_PROFILE], ks.KS_PROFILE_PREDICATE
    je c_compile_expr_tok

    lea rdi, [s_b]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .cmd_break
    lea rdi, [s_break]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .cmd_break
    lea rdi, [s_watch]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .cmd_watch
    lea rdi, [s_p]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .cmd_p
    lea rdi, [s_si]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .cmd_step
    lea rdi, [s_step]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .cmd_step
    lea rdi, [s_c]
    mov esi, 1
    call c_tok_eq
    test eax, eax
    jnz .cmd_cont
    lea rdi, [s_continue]
    mov esi, 8
    call c_tok_eq
    test eax, eax
    jnz .cmd_cont
    lea rdi, [s_open]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .cmd_open
    lea rdi, [s_seek]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .cmd_seek
    lea rdi, [s_diff]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .cmd_diff
    lea rdi, [s_each]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jnz .cmd_each
    lea rdi, [s_on]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jnz .cmd_on
    lea rdi, [s_query]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .cmd_query
    jmp c_compile_expr_tok

// `b <loc> [if { pred }]`
.cmd_break:
    call c_lex_next
    mov eax, [r12 + C_TOK_KIND]
    cmp eax, TOK_IDENT
    je .brk_loc_str
    cmp eax, TOK_STR
    je .brk_loc_str
    cmp eax, TOK_INT
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    jmp .brk_chk_if
.brk_loc_str:
    mov rdi, [r12 + C_TOK_PTR]
    mov esi, [r12 + C_TOK_LEN]
    call c_add_str
    test eax, eax
    js .cs_ret
    mov ecx, eax
    mov edx, [r12 + C_TOK_LEN]
    mov edi, ks.OP_PUSH_STR
    xor esi, esi
    call c_emit_insn
    test eax, eax
    js .cs_ret
.brk_chk_if:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .brk_no_if
    lea rdi, [s_if]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jz .brk_no_if
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cs_syn
    // Compile predicate into an anonymous word ( -- bool ) and pass its word_idx!
    mov eax, [r12 + C_WORD_CNT]
    inc eax
    cmp eax, [r12 + C_WORDS_CAP]
    jae .cs_lim_words
    mov dword [r12 + C_IN_MAIN], 0
    mov ecx, [r12 + C_INSN_CNT]
    mov [r12 + C_CUR_WSTART], ecx
    call c_compile_brace_block
    test eax, eax
    js .brk_pred_err
    mov edi, ks.OP_RET
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .brk_pred_err
    lea rdi, [c_anon_name]
    mov esi, 8
    call c_add_str
    test eax, eax
    js .brk_pred_err
    mov r14d, eax
    mov r15d, [r12 + C_WORD_CNT]
    imul rcx, r15, ks.KsWordDesc.SIZE
    mov r8, [r12 + C_WORDS_PTR]
    add r8, rcx
    mov dword [r8 + ks.KsWordDesc.name_off], r14d
    mov word  [r8 + ks.KsWordDesc.name_len], 8
    mov byte  [r8 + ks.KsWordDesc.in_arity], 0
    mov byte  [r8 + ks.KsWordDesc.out_arity], 1
    mov edx, [r12 + C_CUR_WSTART]
    mov dword [r8 + ks.KsWordDesc.code_off], edx
    mov ecx, [r12 + C_INSN_CNT]
    sub ecx, edx
    mov dword [r8 + ks.KsWordDesc.code_len], ecx
    mov dword [r8 + ks.KsWordDesc.flags], ks.KS_WFLAG_PURE_PRED
    mov dword [r8 + ks.KsWordDesc.max_stack], 0
    inc dword [r12 + C_WORD_CNT]
    mov dword [r12 + C_IN_MAIN], 1
    // Push word_idx and emit OP_CMD(KS_CMD_BREAK, 2)
    mov edi, ks.OP_PUSH_I32
    xor esi, esi
    xor edx, edx
    mov ecx, r15d
    call c_emit_insn
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_CMD
    mov esi, 2
    mov edx, ks.KS_CMD_BREAK
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret
.brk_pred_err:
    mov dword [r12 + C_IN_MAIN], 1
    ret
.brk_no_if:
    call c_lex_unget
    mov edi, ks.OP_CMD
    mov esi, 1
    mov edx, ks.KS_CMD_BREAK
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `watch <mode> { expr } size <N>`
.cmd_watch:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cs_syn
    mov rdi, [r12 + C_TOK_PTR]
    mov esi, [r12 + C_TOK_LEN]
    call c_add_str
    test eax, eax
    js .cs_ret
    mov ecx, eax
    mov edx, [r12 + C_TOK_LEN]
    mov edi, ks.OP_PUSH_STR
    xor esi, esi
    call c_emit_insn
    test eax, eax
    js .cs_ret
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cs_syn
    call c_compile_brace_block
    test eax, eax
    js .cs_ret
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cs_syn
    lea rdi, [s_size]
    mov esi, 4
    call c_tok_eq
    test eax, eax
    jz .cs_syn
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_INT
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_CMD
    mov esi, 3
    mov edx, ks.KS_CMD_WATCH
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `p { expr }`
.cmd_p:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cs_syn
    call c_compile_brace_block
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_EMIT
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `si [N]` / `step [N]`
.cmd_step:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_INT
    jne .step_def
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    jmp .step_emit
.step_def:
    call c_lex_unget
    mov edi, ks.OP_PUSH_I32
    xor esi, esi
    xor edx, edx
    mov ecx, 1
    call c_emit_insn
    test eax, eax
    js .cs_ret
.step_emit:
    mov edi, ks.OP_CMD
    mov esi, 1
    mov edx, ks.KS_CMD_STEP
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `c` / `continue`
.cmd_cont:
    mov edi, ks.OP_CMD
    xor esi, esi
    mov edx, ks.KS_CMD_CONTINUE
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `open "file"`
.cmd_open:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_CMD
    mov esi, 1
    mov edx, ks.KS_CMD_OPEN
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `seek anchor("name", N)` or `seek { expr }`
.cmd_seek:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    je .seek_expr
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cs_syn
    lea rdi, [s_anchor]
    mov esi, 6
    call c_tok_eq
    test eax, eax
    jz .cs_syn
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LPAREN
    jne .cs_syn
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_COMMA
    jne .cs_syn
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_INT
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_RPAREN
    jne .cs_syn
    mov edi, ks.OP_CMD
    mov esi, 2
    mov edx, ks.KS_CMD_SEEK
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret
.seek_expr:
    call c_compile_brace_block
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_CMD
    mov esi, 1
    mov edx, ks.KS_CMD_SEEK
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

// `diff "a" "b" [align <ident>] [map "file"]`
.cmd_diff:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    mov r14d, 2                             // arg_count = 2
.diff_opt_lp:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .diff_end_opt
    lea rdi, [s_align]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jnz .diff_align
    lea rdi, [s_map]
    mov esi, 3
    call c_tok_eq
    test eax, eax
    jnz .diff_map
.diff_end_opt:
    call c_lex_unget
    mov edi, ks.OP_CMD
    mov esi, r14d
    mov edx, ks.KS_CMD_DIFF
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret
.diff_align:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cs_syn
    mov rdi, [r12 + C_TOK_PTR]
    mov esi, [r12 + C_TOK_LEN]
    call c_add_str
    test eax, eax
    js .cs_ret
    mov ecx, eax
    mov edx, [r12 + C_TOK_LEN]
    mov edi, ks.OP_PUSH_STR
    xor esi, esi
    call c_emit_insn
    test eax, eax
    js .cs_ret
    inc r14d
    jmp .diff_opt_lp
.diff_map:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    inc r14d
    jmp .diff_opt_lp

// `each ( <tokens...> limit N ) { body }`
.cmd_each:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LPAREN
    jne .cs_syn
    // Capture raw filter text inside (...) and extract `limit N`
    mov r14, [r12 + C_SRC_POS]              // start of filter text in src
    mov r15d, 1000                          // default limit
.each_scan:
    call c_lex_next
    mov eax, [r12 + C_TOK_KIND]
    cmp eax, TOK_RPAREN
    je .each_paren_done
    cmp eax, TOK_EOF
    je .cs_syn
    cmp eax, TOK_IDENT
    jne .each_scan
    lea rdi, [s_limit]
    mov esi, 5
    call c_tok_eq
    test eax, eax
    jz .each_scan
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_INT
    jne .cs_syn
    mov r15d, [r12 + C_TOK_VAL]
    jmp .each_scan
.each_paren_done:
    // Filter string is src[r14 .. C_TOK_OFF)
    mov eax, [r12 + C_TOK_OFF]
    sub eax, r14d
    mov rsi, [r12 + C_SRC_PTR]
    lea rdi, [rsi + r14]
    mov esi, eax
    push rsi
    call c_add_str
    pop rdx                                 // len
    test eax, eax
    js .cs_ret
    mov ecx, eax                            // str_off
    mov edi, ks.OP_PUSH_STR
    xor esi, esi
    call c_emit_insn
    test eax, eax
    js .cs_ret
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cs_syn
    mov edi, ks.OP_QUERY_BEGIN
    xor esi, esi
    mov edx, r15d                           // limit
    xor ecx, ecx                            // end_idx placeholder
    call c_emit_insn
    test eax, eax
    js .cs_ret
    push rax                                // begin_idx
    call c_compile_brace_block
    test eax, eax
    js .each_pop_err
    pop rcx                                 // begin_idx
    push rcx
    mov edi, ks.OP_QUERY_END
    xor esi, esi
    xor edx, edx
    call c_emit_insn
    test eax, eax
    js .each_pop_err
    mov esi, eax                            // end_idx
    pop rdi                                 // begin_idx
    call c_patch_imm32
    xor eax, eax
    ret
.each_pop_err:
    pop rdi
    ret

// `on <event_spec> [if { pred }] { body }`
.cmd_on:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .cs_syn
    mov r14d, [r12 + C_TOK_OFF]             // start of event spec
    // Optional `("arg")` attached to event spec
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LPAREN
    jne .on_no_paren
.on_skip_p:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_EOF
    je .cs_syn
    cmp dword [r12 + C_TOK_KIND], TOK_RPAREN
    jne .on_skip_p
    mov r15d, [r12 + C_SRC_POS]
    jmp .on_emit_cmd
.on_no_paren:
    call c_lex_unget
    mov r15d, [r12 + C_TOK_OFF]
.on_emit_cmd:
    mov eax, r15d
    sub eax, r14d
    mov rsi, [r12 + C_SRC_PTR]
    lea rdi, [rsi + r14]
    mov esi, eax
    push rsi
    call c_add_str
    pop rdx
    test eax, eax
    js .cs_ret
    mov ecx, eax
    mov edi, ks.OP_PUSH_STR
    xor esi, esi
    call c_emit_insn
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_CMD
    mov esi, 1
    mov edx, ks.KS_CMD_ON
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .cs_ret

    // Optional `if { pred }`
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_IDENT
    jne .on_body_check
    lea rdi, [s_if]
    mov esi, 2
    call c_tok_eq
    test eax, eax
    jz .on_body_check
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cs_syn
    call c_compile_brace_block
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_JZ
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .cs_ret
    push rax                                // save jz_idx
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .on_pop_syn
    call c_compile_brace_block
    test eax, eax
    js .each_pop_err
    pop rdi
    call c_cur_pc
    mov esi, eax
    call c_patch_imm32
    xor eax, eax
    ret
.on_pop_syn:
    pop rdi
    jmp .cs_syn
.on_body_check:
    cmp dword [r12 + C_TOK_KIND], TOK_LBRACE
    jne .cs_syn
    jmp c_compile_brace_block

// `query "filter"`
.cmd_query:
    call c_lex_next
    cmp dword [r12 + C_TOK_KIND], TOK_STR
    jne .cs_syn
    call c_compile_expr_tok
    test eax, eax
    js .cs_ret
    mov edi, ks.OP_CMD
    mov esi, 1
    mov edx, ks.KS_CMD_QUERY
    xor ecx, ecx
    call c_emit_insn
    sar eax, 31
    ret

.cs_lim_words:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_WORDS
.cs_lim:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    mov eax, ks.KS_ERR_LIMIT
    ret
.cs_syn:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    mov eax, ks.KS_ERR_SYNTAX
.cs_ret:
    ret

// ============================================================================
// ks_compile(rdi=src_ptr, rsi=src_len, rdx=out_buf, rcx=out_cap, r8=profile,
//            r9=err_out, r10=ws_ptr, r11=ws_cap) -> rax
// ============================================================================
ks_compile:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8                              // 6 pushes (48) + 8 ret + 8 = 64 (16B aligned)

    // Validate caller-supplied arena/workspace (must be non-null and >= KS_COMPILE_WS_MIN)
    test r10, r10
    jz .c_fail_arena
    // Align ws_ptr up to 8 bytes if unaligned
    mov rax, r10
    and eax, 7
    jz .ws_aligned
    mov ebx, 8
    sub ebx, eax
    cmp r11, rbx
    jb .c_fail_arena
    add r10, rbx
    sub r11, rbx
.ws_aligned:
    cmp r11, ks.KS_COMPILE_WS_MIN
    jb .c_fail_arena

    mov r12, r10                            // r12 = compiler workspace base
    mov [r12 + C_SRC_PTR], rdi
    mov [r12 + C_SRC_LEN], rsi
    mov qword [r12 + C_SRC_POS], 0
    mov dword [r12 + C_LINE], 1
    mov dword [r12 + C_COL], 1
    mov [r12 + C_OUT_BUF], rdx
    mov [r12 + C_OUT_CAP], rcx
    mov [r12 + C_PROFILE], r8d
    mov [r12 + C_ERR_OUT], r9
    mov qword [r12 + C_ERR_DETAIL], 0
    mov dword [r12 + C_WORD_CNT], 0
    mov dword [r12 + C_INSN_CNT], 0
    mov dword [r12 + C_CONST_CNT], 0
    mov dword [r12 + C_STR_LEN], 0
    mov dword [r12 + C_MAIN_CNT], 0
    mov dword [r12 + C_IN_MAIN], 1
    mov dword [r12 + C_HAS_PEEK], 0
    mov dword [r12 + C_ERR_CODE], 0
    mov dword [r12 + C_TOK_LINE], 1
    mov dword [r12 + C_TOK_COL], 1
    mov dword [r12 + C_TOK_OFF], 0

    // Partition dynamic arena [r12 + C_HDR_SIZE .. r12 + r11) into 16 aligned units:
    //   words: 1u, insns: 5u, main: 2u, consts: 3u, strs: 3u, vdepths: 2u
    mov rax, r11
    sub rax, C_HDR_SIZE
    shr rax, 4
    and rax, -16                            // rax = unit (multiple of 16 bytes)
    cmp rax, 64
    jb .c_fail_arena
    mov rbx, rax                            // rbx = unit

    // words: 1 * unit (KsWordDesc = 24B)
    lea r13, [r12 + C_HDR_SIZE]
    mov [r12 + C_WORDS_PTR], r13
    mov rax, rbx
    xor edx, edx
    mov r14d, ks.KsWordDesc.SIZE
    div r14                                 // rax = unit / 24
    cmp rax, ks.KS_MAX_WORDS
    jbe .cap_w_ok
    mov eax, ks.KS_MAX_WORDS
.cap_w_ok:
    mov [r12 + C_WORDS_CAP], eax
    add r13, rbx

    // insns: 5 * unit (KsInsn = 8B)
    mov [r12 + C_INSNS_PTR], r13
    lea rax, [rbx + rbx*4]                  // 5 * unit
    mov r14, rax
    shr rax, 3
    cmp rax, ks.KS_MAX_INSNS
    jbe .cap_i_ok
    mov eax, ks.KS_MAX_INSNS
.cap_i_ok:
    mov [r12 + C_INSNS_CAP], eax
    add r13, r14

    // main_buf: 2 * unit (KsInsn = 8B)
    mov [r12 + C_MAIN_PTR], r13
    lea rax, [rbx + rbx]                    // 2 * unit
    mov r14, rax
    shr rax, 3
    cmp rax, ks.KS_MAX_INSNS
    jbe .cap_m_ok
    mov eax, ks.KS_MAX_INSNS
.cap_m_ok:
    mov [r12 + C_MAIN_CAP], eax
    add r13, r14

    // consts: 3 * unit (KsVal = 16B)
    mov [r12 + C_CONSTS_PTR], r13
    lea rax, [rbx + rbx*2]                  // 3 * unit
    mov r14, rax
    shr rax, 4
    cmp rax, ks.KS_MAX_CONSTS
    jbe .cap_k_ok
    mov eax, ks.KS_MAX_CONSTS
.cap_k_ok:
    mov [r12 + C_CONSTS_CAP], eax
    add r13, r14

    // strs: 3 * unit (1B)
    mov [r12 + C_STRS_PTR], r13
    mov rax, r14                            // 3 * unit
    cmp rax, ks.KS_MAX_STR_BYTES
    jbe .cap_s_ok
    mov eax, ks.KS_MAX_STR_BYTES
.cap_s_ok:
    mov [r12 + C_STRS_CAP], eax
    add r13, r14

    // vdepths: 2 * unit (i16 = 2B; cap = unit >= max(insns_cap, main_cap))
    mov [r12 + C_VDEPTHS_PTR], r13
    mov rax, rbx
    cmp rax, ks.KS_MAX_INSNS
    jbe .cap_vd_ok
    mov eax, ks.KS_MAX_INSNS
.cap_vd_ok:
    mov [r12 + C_VDEPTHS_CAP], eax

    test rdi, rdi
    jz .c_fail_syn
    mov rdx, [r12 + C_OUT_BUF]
    test rdx, rdx
    jz .c_fail_buf
    cmp dword [r12 + C_PROFILE], ks.KS_PROFILE_PREDICATE
    ja .c_fail_prof

    // Main parse loop
.c_parse_lp:
    call c_lex_next
    cmp dword [r12 + C_ERR_CODE], 0
    jne .c_fail_recorded
    cmp dword [r12 + C_TOK_KIND], TOK_EOF
    je .c_parse_done
    call c_compile_stmt
    test eax, eax
    js .c_fail_recorded
    jmp .c_parse_lp

.c_parse_done:
    // Emit OP_HALT at end of __main__
    mov dword [r12 + C_IN_MAIN], 1
    mov edi, ks.OP_HALT
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    call c_emit_insn
    test eax, eax
    js .c_fail_recorded

    // Copy C_MAIN_PTR into C_INSNS_PTR and create __main__ word descriptor
    mov eax, [r12 + C_INSN_CNT]
    mov ecx, [r12 + C_MAIN_CNT]
    lea edx, [eax + ecx]
    cmp edx, [r12 + C_INSNS_CAP]
    ja .c_fail_lim_insns
    mov r14d, eax                           // main code_off
    mov rdi, [r12 + C_MAIN_PTR]
    mov rsi, [r12 + C_INSNS_PTR]
    xor r8d, r8d
.copy_main:
    cmp r8d, ecx
    jae .copy_main_done
    mov r9, [rdi + r8*8]
    lea r10d, [r14d + r8d]
    mov [rsi + r10*8], r9
    inc r8d
    jmp .copy_main
.copy_main_done:
    mov [r12 + C_INSN_CNT], edx

    // Add "__main__" name to string pool
    lea rdi, [c_main_name]
    mov esi, 8
    call c_add_str
    test eax, eax
    js .c_fail_recorded
    mov r15d, eax                           // name_off

    // Compute __main__ out_arity by checking profile (1 for predicate, or auto-detect for host!)
    xor ebx, ebx                            // depth = 0
    xor r8d, r8d
    mov r9d, [r12 + C_MAIN_CNT]
    lea r10, [ver.ks_op_stack_tbl]
    mov r11, [r12 + C_MAIN_PTR]
    mov rdi, [r12 + C_WORDS_PTR]
.main_depth_lp:
    cmp r8d, r9d
    jae .main_depth_done
    movzx eax, byte [r11 + r8*8 + ks.KsInsn.op]
    cmp eax, ks.OP_CALL
    je .md_call
    cmp eax, ks.OP_CMD
    je .md_cmd
    cmp eax, ks.OP_JMP
    je .md_skip_else
    movsx edx, byte [r10 + rax*2 + 1]
    add ebx, edx
    jmp .md_next
.md_call:
    mov edx, [r11 + r8*8 + ks.KsInsn.imm32]
    imul rdx, rdx, ks.KsWordDesc.SIZE
    movzx esi, byte [rdi + rdx + ks.KsWordDesc.in_arity]
    movzx ecx, byte [rdi + rdx + ks.KsWordDesc.out_arity]
    sub ecx, esi
    add ebx, ecx
    jmp .md_next
.md_cmd:
    movzx edx, byte [r11 + r8*8 + ks.KsInsn.flags]
    sub ebx, edx
    jmp .md_next
.md_skip_else:
    // Jump over else-arm so we don't double-count its stack delta!
    mov r8d, [r11 + r8*8 + ks.KsInsn.imm32]
    jmp .main_depth_lp
.md_next:
    inc r8d
    jmp .main_depth_lp
.main_depth_done:
    test ebx, ebx
    jns .md_nonneg
    xor ebx, ebx
.md_nonneg:
    // In predicate profile, out_arity MUST be 1
    cmp dword [r12 + C_PROFILE], ks.KS_PROFILE_PREDICATE
    jne .md_store
    mov ebx, 1
.md_store:
    mov eax, [r12 + C_WORD_CNT]
    cmp eax, [r12 + C_WORDS_CAP]
    jae .c_fail_lim_words
    mov r13d, eax                           // entry_word = word_cnt
    imul rcx, rax, ks.KsWordDesc.SIZE
    mov r8, [r12 + C_WORDS_PTR]
    add r8, rcx
    mov dword [r8 + ks.KsWordDesc.name_off], r15d
    mov word  [r8 + ks.KsWordDesc.name_len], 8
    mov byte  [r8 + ks.KsWordDesc.in_arity], 0
    mov byte  [r8 + ks.KsWordDesc.out_arity], bl
    mov dword [r8 + ks.KsWordDesc.code_off], r14d
    mov ecx, [r12 + C_MAIN_CNT]
    mov dword [r8 + ks.KsWordDesc.code_len], ecx
    mov dword [r8 + ks.KsWordDesc.flags], ks.KS_WFLAG_ENTRY
    mov dword [r8 + ks.KsWordDesc.max_stack], 0
    inc dword [r12 + C_WORD_CNT]

    // ---- Serialize KSC1 image into out_buf ----
    // Layout: Header(64) | Words(wc*24) | Code(ic*8) | Consts(cc*16) | Strs(sb)
    mov r14d, ks.KsImageHeader.SIZE         // word_table_off = 64
    mov eax, [r12 + C_WORD_CNT]
    imul eax, eax, ks.KsWordDesc.SIZE
    lea r15d, [r14d + eax]                  // code_off
    mov eax, [r12 + C_INSN_CNT]
    shl eax, 3
    lea ebx, [r15d + eax]                   // const_off
    mov eax, [r12 + C_CONST_CNT]
    shl eax, 4
    lea ebp, [ebx + eax]                    // str_off
    mov eax, [r12 + C_STR_LEN]
    lea ecx, [ebp + eax]                    // total_bytes

    mov rdi, [r12 + C_OUT_BUF]
    cmp rcx, [r12 + C_OUT_CAP]
    ja .c_fail_buf

    // Write KsImageHeader
    mov dword [rdi + ks.KsImageHeader.magic], ks.KS_IMG_MAGIC
    mov word  [rdi + ks.KsImageHeader.version], ks.KS_IMG_VERSION
    mov eax,  [r12 + C_PROFILE]
    mov word  [rdi + ks.KsImageHeader.profile], ax
    mov dword [rdi + ks.KsImageHeader.flags], 0
    mov dword [rdi + ks.KsImageHeader.total_bytes], ecx
    mov eax,  [r12 + C_WORD_CNT]
    mov dword [rdi + ks.KsImageHeader.word_count], eax
    mov eax,  [r12 + C_INSN_CNT]
    mov dword [rdi + ks.KsImageHeader.insn_count], eax
    mov eax,  [r12 + C_CONST_CNT]
    mov dword [rdi + ks.KsImageHeader.const_count], eax
    mov eax,  [r12 + C_STR_LEN]
    mov dword [rdi + ks.KsImageHeader.str_bytes], eax
    mov dword [rdi + ks.KsImageHeader.word_table_off], r14d
    mov dword [rdi + ks.KsImageHeader.code_off], r15d
    mov dword [rdi + ks.KsImageHeader.const_off], ebx
    mov dword [rdi + ks.KsImageHeader.str_off], ebp
    mov dword [rdi + ks.KsImageHeader.entry_word], r13d
    mov dword [rdi + ks.KsImageHeader.max_stack], ks.KS_MAX_STACK_PRED
    mov dword [rdi + ks.KsImageHeader.crc32c], 0
    mov dword [rdi + ks.KsImageHeader.reserved], 0

    // Copy word table
    mov eax, [r12 + C_WORD_CNT]
    imul eax, eax, ks.KsWordDesc.SIZE
    mov rsi, [r12 + C_WORDS_PTR]
    lea rdx, [rdi + r14]
    xor r8d, r8d
.ser_w:
    cmp r8d, eax
    jae .ser_c
    mov r9b, byte [rsi + r8]
    mov byte [rdx + r8], r9b
    inc r8d
    jmp .ser_w

.ser_c:
    mov eax, [r12 + C_INSN_CNT]
    shl eax, 3
    mov rsi, [r12 + C_INSNS_PTR]
    lea rdx, [rdi + r15]
    xor r8d, r8d
.ser_c_lp:
    cmp r8d, eax
    jae .ser_k
    mov r9b, byte [rsi + r8]
    mov byte [rdx + r8], r9b
    inc r8d
    jmp .ser_c_lp

.ser_k:
    mov eax, [r12 + C_CONST_CNT]
    shl eax, 4
    mov rsi, [r12 + C_CONSTS_PTR]
    lea rdx, [rdi + rbx]
    xor r8d, r8d
.ser_k_lp:
    cmp r8d, eax
    jae .ser_s
    mov r9b, byte [rsi + r8]
    mov byte [rdx + r8], r9b
    inc r8d
    jmp .ser_k_lp

.ser_s:
    mov eax, [r12 + C_STR_LEN]
    mov rsi, [r12 + C_STRS_PTR]
    lea rdx, [rdi + rbp]
    xor r8d, r8d
.ser_s_lp:
    cmp r8d, eax
    jae .ser_crc
    mov r9b, byte [rsi + r8]
    mov byte [rdx + r8], r9b
    inc r8d
    jmp .ser_s_lp

.ser_crc:
    // Compute CRC32C over entire image (crc32c field is currently 0)
    mov r14d, ecx                           // save total_bytes
    mov r15, rdi                            // save out_buf
    xor edi, edi
    mov rsi, r15
    mov edx, r14d
    call crc.crc32c_sw
    mov dword [r15 + ks.KsImageHeader.crc32c], eax

    // Run ks_verify_ws using the arena's vdepths slice (zero large stack frame)
    mov rdi, r15
    mov rsi, r14
    mov rdx, [r12 + C_ERR_OUT]
    mov rcx, [r12 + C_VDEPTHS_PTR]
    mov r8d, [r12 + C_VDEPTHS_CAP]
    call ver.ks_verify_ws
    test eax, eax
    js .c_done
    mov eax, r14d                           // return image byte length
    jmp .c_done

.c_fail_arena:
    mov eax, ks.KS_ERR_BUF_SMALL
    test r9, r9
    jz .c_done
    mov dword [r9 + ks.KsError.code], eax
    mov dword [r9 + ks.KsError.line], 0
    mov dword [r9 + ks.KsError.col], 0
    mov dword [r9 + ks.KsError.offset], 0
    mov qword [r9 + ks.KsError.detail], ks.KS_LIM_ARENA
    jmp .c_done

.c_fail_syn:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_SYNTAX
    jmp .c_fail_recorded
.c_fail_buf:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_BUF_SMALL
    jmp .c_fail_recorded
.c_fail_prof:
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_PROFILE
    jmp .c_fail_recorded
.c_fail_lim_insns:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_INSNS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
    jmp .c_fail_recorded
.c_fail_lim_words:
    mov qword [r12 + C_ERR_DETAIL], ks.KS_LIM_WORDS
    mov dword [r12 + C_ERR_CODE], ks.KS_ERR_LIMIT
.c_fail_recorded:
    mov eax, [r12 + C_ERR_CODE]
    mov rdx, [r12 + C_ERR_OUT]
    test rdx, rdx
    jz .c_done
    mov [rdx + ks.KsError.code], eax
    mov ecx, [r12 + C_TOK_LINE]
    mov [rdx + ks.KsError.line], ecx
    mov ecx, [r12 + C_TOK_COL]
    mov [rdx + ks.KsError.col], ecx
    mov ecx, [r12 + C_TOK_OFF]
    mov [rdx + ks.KsError.offset], ecx
    mov rcx, [r12 + C_ERR_DETAIL]
    mov [rdx + ks.KsError.detail], rcx

.c_done:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

end
end
