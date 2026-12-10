// Sapphire Assembler Core — Conditionals, Structs, Enums, Asserts, Regions & Includes

align 4
// ---- Phase 1 & 2 Helpers (-I, -D, conditionals, struct, enum, assert) ----

// add_inc_dir(x0=dir_cstr)
add_inc_dir:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x1, [x28, sapphire.ST_INC_DIRS]
    cbnz x1, .have_arr
    mov x0, 64 * 8
    bl sys.alloc
    str x0, [x28, sapphire.ST_INC_DIRS]
    mov x1, x0
.have_arr:
    ldr x2, [x28, sapphire.ST_INC_LEN]
    cmp x2, 64
    b.ge .ret
    str x19, [x1, x2, lsl 3]
    add x2, x2, 1
    str x2, [x28, sapphire.ST_INC_LEN]
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// add_cli_define(x0=spec "NAME" or "NAME=VAL") -> x0=1/0
add_cli_define:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // spec
    // Find '=' in spec
    mov x20, 0                  // eq_ptr = 0
    mov x1, x19
.find_eq:
    ldrb w2, [x1]
    cbz w2, .eq_done
    cmp w2, '='
    b.eq .got_eq
    add x1, x1, 1
    b .find_eq
.got_eq:
    mov x20, x1
.eq_done:
    cbnz x20, .has_val
    // NAME -> val = 1
    mov x21, x19                // name
    mov x22, 1                  // val.lo
    mov x23, 0                  // val.hi
    b .val_ok
.has_val:
    sub x2, x20, x19            // name_len
    cbz x2, .fail
    add x0, x2, 1
    str x2, [sp, -16]!
    bl sys.alloc
    ldr x2, [sp], 16
    mov x21, x0
    mov x3, x19
.cp_n:
    ldrb w4, [x3], 1
    strb w4, [x0], 1
    sub x2, x2, 1
    cbnz x2, .cp_n
    strb wzr, [x0]
    add x0, x20, 1
    bl sys.parse_i64
    cbz x1, .fail
    mov x22, x0
    asr x23, x0, 63             // sign-extend to 128-bit
.val_ok:
    mov x0, x21
    bl sys.is_valid_ident
    cbz x0, .fail
    mov x0, x21
    bl core.is_reserved
    cbnz x0, .fail

    ldr x4, [x28, sapphire.ST_CLI_DEFS]
    cbnz x4, .have_defs
    mov x0, 128 * 24
    bl sys.alloc
    str x0, [x28, sapphire.ST_CLI_DEFS]
    mov x4, x0
.have_defs:
    // Update existing or append
    ldr x5, [x28, sapphire.ST_CLI_DEF_LEN]
    mov x6, 0
.upd_lp:
    cmp x6, x5
    b.ge .append
    mov x7, 24
    madd x8, x6, x7, x4
    ldr x0, [x8]
    mov x1, x21
    stp x4, x5, [sp, -16]!
    stp x6, x8, [sp, -16]!
    bl sys.streq
    ldp x6, x8, [sp], 16
    ldp x4, x5, [sp], 16
    cbnz x0, .overwrite
    add x6, x6, 1
    b .upd_lp
.overwrite:
    str x22, [x8, 8]
    str x23, [x8, 16]
    mov x0, 1
    b .ret
.append:
    cmp x5, 128
    b.ge .fail
    mov x7, 24
    madd x8, x5, x7, x4
    str x21, [x8]
    str x22, [x8, 8]
    str x23, [x8, 16]
    add x5, x5, 1
    str x5, [x28, sapphire.ST_CLI_DEF_LEN]
    mov x0, 1
    b .ret
.fail:
    mov x0, 0
.ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// find_cli_define(x0=name) -> x0=lo, x1=hi, x2=found(1/0)
find_cli_define:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    ldr x20, [x28, sapphire.ST_CLI_DEFS]
    ldr x21, [x28, sapphire.ST_CLI_DEF_LEN]
    mov x22, 0
.lp:
    cmp x22, x21
    b.ge .no
    mov x4, 24
    madd x5, x22, x4, x20
    ldr x0, [x5]
    mov x1, x19
    str x5, [sp, -16]!
    bl sys.streq
    ldr x5, [sp], 16
    cbnz x0, .yes
    add x22, x22, 1
    b .lp
.yes:
    ldr x0, [x5, 8]
    ldr x1, [x5, 16]
    mov x2, 1
    b .ret
.no:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// make_tag_variant_path(x0=path, x1=tag4_cstr("_abi"|"_gpu"), x2=val_cstr) -> x0=variant_path or 0
// Builds <dir>/<stem><tag4><val><ext> unless basename already contains "_abi" or "_gpu".
make_tag_variant_path:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // path
    mov x26, x1                 // tag4_cstr
    mov x20, x2                 // val_cstr
    cbz x20, .mav_none

    // Find basename start (x21) and end (x22)
    mov x21, x19
    mov x22, x19
.mav_sl:
    ldrb w2, [x22]
    cbz w2, .mav_sl_done
    cmp w2, '/'
    b.ne .mav_sl_nx
    add x21, x22, 1
.mav_sl_nx:
    add x22, x22, 1
    b .mav_sl
.mav_sl_done:
    // Reject if basename already contains "_abi" or "_gpu" (explicit suffixed escape)
    mov x23, x21
.mav_chk:
    add x3, x23, 4
    cmp x3, x22
    b.hi .mav_chk_ok
    ldrb w4, [x23, 0]
    cmp w4, '_'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 1]
    orr w4, w4, 32
    cmp w4, 'a'
    b.eq .mav_chk_bi
    cmp w4, 'g'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 2]
    orr w4, w4, 32
    cmp w4, 'p'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 3]
    orr w4, w4, 32
    cmp w4, 'u'
    b.eq .mav_none
    b .mav_chk_nx
.mav_chk_bi:
    ldrb w4, [x23, 2]
    orr w4, w4, 32
    cmp w4, 'b'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 3]
    orr w4, w4, 32
    cmp w4, 'i'
    b.eq .mav_none
.mav_chk_nx:
    add x23, x23, 1
    b .mav_chk
.mav_chk_ok:
    // Find last '.' in basename (strictly after basename start) -> split point x23
    mov x23, x22
    mov x3, x21
.mav_dot:
    cmp x3, x22
    b.ge .mav_dot_done
    ldrb w4, [x3]
    cmp w4, '.'
    b.ne .mav_dot_nx
    cmp x3, x21
    b.eq .mav_dot_nx
    mov x23, x3
.mav_dot_nx:
    add x3, x3, 1
    b .mav_dot
.mav_dot_done:
    mov x0, x20
    bl sys.strlen
    mov x24, x0                 // val_len
    sub x25, x22, x19           // path_len
    add x0, x25, x24
    add x0, x0, 5
    bl sys.alloc
    mov x25, x0                 // dst

    // Copy [path .. split)
    sub x2, x23, x19
    mov x3, 0
.mav_c1:
    cmp x3, x2
    b.ge .mav_c1_d
    ldrb w4, [x19, x3]
    strb w4, [x25, x3]
    add x3, x3, 1
    b .mav_c1
.mav_c1_d:
    add x5, x25, x2             // out cursor
    // Copy 4-byte tag
    ldrb w4, [x26, 0]
    strb w4, [x5], 1
    ldrb w4, [x26, 1]
    strb w4, [x5], 1
    ldrb w4, [x26, 2]
    strb w4, [x5], 1
    ldrb w4, [x26, 3]
    strb w4, [x5], 1
    // Copy val_cstr
    mov x3, 0
.mav_c2:
    cmp x3, x24
    b.ge .mav_c2_d
    ldrb w4, [x20, x3]
    strb w4, [x5], 1
    add x3, x3, 1
    b .mav_c2
.mav_c2_d:
    // Copy [split .. end]
    mov x3, x23
.mav_c3:
    cmp x3, x22
    b.ge .mav_c3_d
    ldrb w4, [x3], 1
    strb w4, [x5], 1
    b .mav_c3
.mav_c3_d:
    strb wzr, [x5]
    mov x0, x25
    b .mav_ret
.mav_none:
    mov x0, 0
.mav_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
s_tag_abi: byte "_abi", 0
s_tag_gpu: byte "_gpu", 0

align 4
// make_gpu_abi_combo_path(x0=rel, x1=gpu_name, x2=abi_name) -> x0=combo_path or 0
// Builds <dir>/<stem>_gpu<gpu>_abi<abi><ext> unless basename already has _abi/_gpu.
make_gpu_abi_combo_path:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // rel
    mov x20, x1                 // gpu_name
    mov x21, x2                 // abi_name
    cbz x20, .mgc_no
    cbz x21, .mgc_no
    mov x0, x20
    bl sys.strlen
    mov x22, x0
    mov x0, x21
    bl sys.strlen
    add x0, x0, x22
    add x0, x0, 6               // "_abi" + nul + slack
    bl sys.alloc
    mov x22, x0                 // "<gpu>_abi<abi>"
    mov x1, x20
    bl frames.buf_cstr
    adr x1, s_tag_abi
    bl frames.buf_cstr
    mov x1, x21
    bl frames.buf_cstr
    mov x0, x19
    adr x1, s_tag_gpu
    mov x2, x22
    bl make_tag_variant_path
    b .mgc_ret
.mgc_no:
    mov x0, 0
.mgc_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// probe_dir_variants(x0=dir_or_0, x1=cands_ptr(4x ptr: combo, gpu, abi, plain)) -> x0=found_path or 0, x1=is_variant(0/1)
probe_dir_variants:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // dir (0 = absolute)
    mov x20, x1                 // cands[4]
    mov x21, 0                  // i = 0..3
.pdv_lp:
    cmp x21, 4
    b.ge .pdv_none
    ldr x1, [x20, x21, lsl 3]
    cbz x1, .pdv_nx
    cbz x19, .pdv_abs
    mov x0, x19
    bl sys.path_join
    mov x22, x0
    b .pdv_read
.pdv_abs:
    mov x22, x1
.pdv_read:
    mov x0, x22
    bl sys.read_file
    cbnz x0, .pdv_hit
.pdv_nx:
    add x21, x21, 1
    b .pdv_lp
.pdv_hit:
    mov x0, x22
    cmp x21, 3
    cset x1, lt                 // is_variant = (i < 3)
    b .pdv_ret
.pdv_none:
    mov x0, 0
    mov x1, 0
.pdv_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// resolve_inc_path(x0=cur_file, x1=rel) -> x0=resolved_path, x1=logical_path_or_0
// Per search dir (cur_dir, then -I in order), probes:
//   1. <stem>_gpu<gpu>_abi<abi><ext>  2. <stem>_gpu<gpu><ext>  3. <stem>_abi<abi><ext>  4. <stem><ext>
resolve_inc_path:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    // [sp, 72..103] = cands[4]: {combo, gpu, abi, rel}
    mov x19, x0                 // cur_file
    mov x20, x1                 // rel
    str xzr, [sp, 72]
    str xzr, [sp, 80]
    str xzr, [sp, 88]
    str x20, [sp, 96]

    ldr x1, [x28, sapphire.ST_GPU_NAME]
    ldr x2, [x28, sapphire.ST_ABI_NAME]
    cbz x1, .rip_no_gpu
    cbz x2, .rip_only_gpu
    mov x0, x20
    bl make_gpu_abi_combo_path
    str x0, [sp, 72]
.rip_only_gpu:
    mov x0, x20
    adr x1, s_tag_gpu
    ldr x2, [x28, sapphire.ST_GPU_NAME]
    bl make_tag_variant_path
    str x0, [sp, 80]
.rip_no_gpu:
    ldr x2, [x28, sapphire.ST_ABI_NAME]
    cbz x2, .rip_chk_abs
    mov x0, x20
    adr x1, s_tag_abi
    bl make_tag_variant_path
    str x0, [sp, 88]

.rip_chk_abs:
    ldrb w2, [x20]
    cmp w2, '/'
    b.ne .try_rel
    mov x0, 0
    add x1, sp, 72
    bl probe_dir_variants
    cbz x0, .abs_fallback
    cbz x1, .ret_plain
    mov x1, x20
    b .ret
.abs_fallback:
    mov x0, x20
.ret_plain:
    mov x1, 0
    b .ret

.try_rel:
    mov x0, x19
    bl sys.path_dirname
    mov x25, x0                 // cur_dir
    add x1, sp, 72
    bl probe_dir_variants
    cbnz x0, .found_hit

    // Search -I dirs
    ldr x22, [x28, sapphire.ST_INC_LEN]
    mov x23, 0
.inc_lp:
    cmp x23, x22
    b.ge .rel_fallback
    ldr x4, [x28, sapphire.ST_INC_DIRS]
    ldr x0, [x4, x23, lsl 3]
    add x1, sp, 72
    bl probe_dir_variants
    cbnz x0, .found_hit
    add x23, x23, 1
    b .inc_lp

.rel_fallback:
    mov x0, x25
    mov x1, x20
    bl sys.path_join
    mov x1, 0
    b .ret
.found_hit:
    // x0=found_path, x1=is_variant(0/1)
    mov x2, 0
    cmp x1, 0
    csel x1, x20, x2, ne
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// is_cmp_op(x0=tok_kind) -> x0=1/0
is_cmp_op:
    cmp x0, sapphire.TOK_EQEQ
    b.eq .yes
    cmp x0, sapphire.TOK_NEQ
    b.eq .yes
    cmp x0, sapphire.TOK_LT
    b.eq .yes
    cmp x0, sapphire.TOK_LE
    b.eq .yes
    cmp x0, sapphire.TOK_GT
    b.eq .yes
    cmp x0, sapphire.TOK_GE
    b.eq .yes
    mov x0, 0
    ret
.yes:
    mov x0, 1
    ret

// eval_cmp_i128(x0=a.lo, x1=a.hi, x2=op, x3=b.lo, x4=b.hi) -> x0=1/0
eval_cmp_i128:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x2                 // op
    mov x2, x3
    mov x3, x4
    bl sys.i128_cmp
    cmp x19, sapphire.TOK_EQEQ
    b.eq .ceq
    cmp x19, sapphire.TOK_NEQ
    b.eq .cne
    cmp x19, sapphire.TOK_LT
    b.eq .clt
    cmp x19, sapphire.TOK_LE
    b.eq .cle
    cmp x19, sapphire.TOK_GT
    b.eq .cgt
    cmp x0, 0
    cset x0, ge
    b .ret
.ceq: cmp x0, 0
    cset x0, eq
    b .ret
.cne: cmp x0, 0
    cset x0, ne
    b .ret
.clt: cmp x0, 0
    cset x0, lt
    b .ret
.cle: cmp x0, 0
    cset x0, le
    b .ret
.cgt: cmp x0, 0
    cset x0, gt
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// eval_arch_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=cur_bits, x5=line) -> x0=1/0
eval_arch_cond:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4                 // cur_bits
    mov x24, x5                 // line
    ldr x6, [x21]
    cmp x6, x20
    b.ge .bad
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .bad
    ldr x19, [x0, sapphire.TK_TEXT]
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]

    ldr x20, [x28, sapphire.ST_ARCH]
    mov x0, x19
    adr x1, .ar_x86
    bl sys.strcaseeq
    cbnz x0, .m_x86
    mov x0, x19
    adr x1, .ar_x86_16
    bl sys.strcaseeq
    cbnz x0, .m_x16
    mov x0, x19
    adr x1, .ar_x86_32
    bl sys.strcaseeq
    cbnz x0, .m_x32
    mov x0, x19
    adr x1, .ar_x86_64
    bl sys.strcaseeq
    cbnz x0, .m_x64
    mov x0, x19
    adr x1, .ar_amd64
    bl sys.strcaseeq
    cbnz x0, .m_x64
    mov x0, x19
    adr x1, .ar_a64
    bl sys.strcaseeq
    cbnz x0, .m_a64
    mov x0, x19
    adr x1, .ar_arm64
    bl sys.strcaseeq
    cbnz x0, .m_a64
.bad:
    mov x0, x22
    mov x1, x24
    adr x2, .m_bad_arch_c
    bl sys.diag_err
    mov x0, 0
    b .ret
.m_x86:
    cmp x20, sapphire.ARCH_X86
    cset x0, eq
    b .ret
.m_x16:
    cmp x20, sapphire.ARCH_X86
    b.ne .no
    cmp x23, 16
    cset x0, eq
    b .ret
.m_x32:
    cmp x20, sapphire.ARCH_X86
    b.ne .no
    cmp x23, 32
    cset x0, eq
    b .ret
.m_x64:
    cmp x20, sapphire.ARCH_X86
    b.ne .no
    cmp x23, 64
    cset x0, eq
    b .ret
.m_a64:
    cmp x20, sapphire.ARCH_AARCH64
    cset x0, eq
    b .ret
.no:
    mov x0, 0
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.ar_x86:      byte "x86", 0
.ar_x86_16:   byte "x86_16", 0
.ar_x86_32:   byte "x86_32", 0
.ar_x86_64:   byte "x86_64", 0
.ar_amd64:    byte "amd64", 0
.ar_a64:      byte "aarch64", 0
.ar_arm64:    byte "arm64", 0
.m_bad_arch_c: byte "unknown target in if_arch/elseif_arch", 0

align 4
// eval_abi_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=line) -> x0=1/0
eval_abi_cond:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x3                 // file
    mov x20, x4                 // line
    mov x21, x2                 // pos_ptr
    ldr x6, [x21]
    cmp x6, x1
    b.ge .eac_bad
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .eac_bad
    ldr x0, [x0, sapphire.TK_TEXT]
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    bl sapphire.lookup_abi_tag
    cmp x0, 0
    b.lt .eac_bad
    ldr x22, [x28, sapphire.ST_ABI]
    cmp x0, 6
    b.le .eac_exact
    // Family bitmasks indexed by (tag - 10): 10=sysv(1,3), 11=win64(2,4), 12=darwin(5,6), 13=lp64(1,3,5,6), 14=llp64(2,4)
    sub x0, x0, 10
    adr x1, .eac_fam_masks
    ldrb w2, [x1, x0]
    mov w3, 1
    lsl w3, w3, w22
    tst w2, w3
    cset x0, ne
    b .eac_ret
.eac_exact:
    cmp x22, x0
    cset x0, eq
    b .eac_ret
.eac_bad:
    mov x0, x19
    mov x1, x20
    adr x2, .m_bad_abi_c
    bl sys.diag_err
    mov x0, 0
.eac_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.eac_fam_masks:
    byte (1<<1)|(1<<3), (1<<2)|(1<<4), (1<<5)|(1<<6), (1<<1)|(1<<3)|(1<<5)|(1<<6), (1<<2)|(1<<4)
.m_bad_abi_c:    byte "unknown ABI target in if_abi/elseif_abi", 0

align 4
// eval_gpu_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=line) -> x0=1/0
eval_gpu_cond:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x3
    mov x20, x4
    mov x21, x2
    ldr x6, [x21]
    cmp x6, x1
    b.ge .egc_bad
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .egc_bad
    ldr x0, [x0, sapphire.TK_TEXT]
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    bl sapphire.lookup_gpu_tag
    cmp x0, 0
    b.lt .egc_bad
    ldr x22, [x28, sapphire.ST_GPU]
    cmp x0, 5
    b.le .egc_exact
    // 10 = amd/rdna (GPU_AMD_RDNA2 | GPU_AMD_RDNA3)
    cmp x22, sapphire.GPU_AMD_RDNA2
    b.eq .egc_yes
    cmp x22, sapphire.GPU_AMD_RDNA3
    cset x0, eq
    b .egc_ret
.egc_yes:
    mov x0, 1
    b .egc_ret
.egc_exact:
    cmp x22, x0
    cset x0, eq
    b .egc_ret
.egc_bad:
    mov x0, x19
    mov x1, x20
    adr x2, .m_bad_gpu_c
    bl sys.diag_err
    mov x0, 0
.egc_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.m_bad_gpu_c:    byte "unknown GPU target in if_gpu/elseif_gpu", 0

align 4
// eval_const_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod_idx, x5=cur_scope) -> x0=1/0
eval_const_cond:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4                 // mod_idx
    mov x24, x5                 // cur_scope

    bl expr.parse
    cbz x0, .fail
    mov x1, x23
    mov x2, x24
    bl core.eval_layout_int
    cbz x2, .fail
    mov x25, x0                 // lhs.lo
    mov x26, x1                 // lhs.hi

    ldr x6, [x21]
    cmp x6, x20
    b.ge .truthy
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    mov x0, x4
    str x4, [sp, -16]!
    bl is_cmp_op
    ldr x4, [sp], 16
    cbz x0, .truthy

    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    ldr x4, [sp], 16
    cbz x0, .fail
    str x4, [sp, -16]!
    mov x1, x23
    mov x2, x24
    bl core.eval_layout_int
    ldr x4, [sp], 16
    cbz x2, .fail
    mov x3, x0                  // rhs.lo
    mov x2, x4                  // op
    mov x4, x1                  // rhs.hi
    mov x0, x25                 // lhs.lo
    mov x1, x26                 // lhs.hi
    bl eval_cmp_i128
    b .ret

.truthy:
    orr x0, x25, x26
    cmp x0, 0
    cset x0, ne
    b .ret
.fail:
    mov x0, 0
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// is_end_closed_opener(x0=word, x1=next_is_eol) -> x0=1/0
is_end_closed_opener:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    cbz x20, .not_do
    adr x1, .op_do
    bl sys.streq
    cbnz x0, .yes
.not_do:
    mov x0, x19
    adr x1, .op_struct
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_enum
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_region
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_contract
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_frame
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_shader
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_dll_imp
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_if
    bl sys.streq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_while
    bl sys.streq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_match
    bl sys.streq
    cbnz x0, .yes
    mov x0, 0
    b .ret
.yes:
    mov x0, 1
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.op_do:     byte "do", 0
.op_struct: byte "struct", 0
.op_enum:   byte "enum", 0
.op_region:   byte "region", 0
.op_contract: byte "contract", 0
.op_frame:    byte "frame", 0
.op_shader:   byte "shader", 0
.op_dll_imp:  byte "dll_import", 0
.op_if:       byte "if", 0
.op_while:  byte "while", 0
.op_match:  byte "match", 0

align 4
// add_const_int(x0=mod, x1=scope, x2=bits, x3=name, x4=lo, x5=hi, x6=file, x7=line)
add_const_int:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // mod
    mov x20, x1                 // scope
    mov x21, x2                 // bits
    mov x22, x3                 // name
    mov x23, x4                 // lo
    mov x24, x5                 // hi
    mov x25, x6                 // file
    mov x26, x7                 // line

    mov x0, x19
    mov x1, x22
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .no_dup
    mov x0, x25
    mov x1, x26
    adr x2, .m_dup_ci
    bl sys.diag_err
    b .ret
.no_dup:
    mov x0, x23
    mov x1, x24
    mov x2, x26
    mov x3, x25
    bl expr.make_int
    str x0, [sp, -16]!          // save Expr*

    mov x0, sapphire.SYM_CONST
    mov x1, x22
    mov x2, x19
    mov x3, x20
    mov x4, x25
    mov x5, x26
    bl core.add_sym
    bl core.sym_ptr                  // x0 = Sym*
    ldr x11, [sp], 16           // Expr*
    str x11, [x0, sapphire.SM_ADDR]
    mov x9, -1
    str x9,  [x0, sapphire.SM_ADDR_DEF]
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_dup_ci: byte "duplicate struct/enum constant name in module", 0

align 4
// lookup_prim_type(x0=type_name, x1=cur_bits) -> x0=size (1/2/4/8, or 0 if not primitive)
// Supports u8..u64, i8..i64, f32, f64, ptr, usize, isize, c_long, c_ulong.
lookup_prim_type:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // name
    mov x20, x1                 // cur_bits
    adr x2, .lpt_tbl
.lpt_lp:
    ldr x1, [x2, 0]
    cbz x1, .lpt_no
    str x2, [sp, -16]!
    mov x0, x19
    bl sys.streq
    ldr x2, [sp], 16
    cbnz x0, .lpt_hit
    add x2, x2, 16
    b .lpt_lp
.lpt_hit:
    ldr x0, [x2, 8]
    cmp x0, 16
    b.lt .lpt_ret               // fixed size 1, 2, 4, 8
    cmp x0, 16
    b.eq .lpt_ptr               // ptr/usize/isize -> cur_bits / 8
    // 17: c_long / c_ulong -> 4 on LLP64 (win64_x64/win64_a64), else cur_bits / 8
    ldr x3, [x28, sapphire.ST_ABI]
    cmp x3, sapphire.ABI_WIN64_X64
    b.eq .lpt_4
    cmp x3, sapphire.ABI_WIN64_A64
    b.eq .lpt_4
.lpt_ptr:
    lsr x0, x20, 3
    cbnz x0, .lpt_ret
    mov x0, 8
    b .lpt_ret
.lpt_4:
    mov x0, 4
    b .lpt_ret
.lpt_no:
    mov x0, 0
.lpt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.pt_u8:     byte "u8", 0
.pt_i8:     byte "i8", 0
.pt_u16:    byte "u16", 0
.pt_i16:    byte "i16", 0
.pt_u32:    byte "u32", 0
.pt_i32:    byte "i32", 0
.pt_f32:    byte "f32", 0
.pt_u64:    byte "u64", 0
.pt_i64:    byte "i64", 0
.pt_f64:    byte "f64", 0
.pt_ptr:    byte "ptr", 0
.pt_usize:  byte "usize", 0
.pt_isize:  byte "isize", 0
.pt_clong:  byte "c_long", 0
.pt_culong: byte "c_ulong", 0
align 8
.lpt_tbl:
    qword .pt_u8, 1, .pt_i8, 1, .pt_u16, 2, .pt_i16, 2
    qword .pt_u32, 4, .pt_i32, 4, .pt_f32, 4
    qword .pt_u64, 8, .pt_i64, 8, .pt_f64, 8
    qword .pt_ptr, 16, .pt_usize, 16, .pt_isize, 16
    qword .pt_clong, 17, .pt_culong, 17, 0, 0

align 4
// parse_struct_decl(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
parse_struct_decl:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x0, x1, [sp, 96]        // [sp,96]=mod, [sp,104]=scope
    // [sp,112]=is_c_layout (0=packed, 1=c/abi), [sp,120]=max_align, [sp,128]=cur_field_align
    str xzr, [sp, 112]
    mov x8, 1
    str x8, [sp, 120]
    str x8, [sp, 128]
    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file
    mov x23, x2                 // bits
    mov x27, x7                 // kw_line

    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_hdr
    ldr x24, [x0, sapphire.TK_TEXT] // sname
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x24
    bl core.is_reserved
    cbnz x0, .err_hdr
    ldr x0, [sp, 96]
    mov x1, x24
    bl core.find_mod_in_scope
    cmp x0, 0
    b.ge .err_hdr

    // Optional `, packed` or `, layout=c|abi|packed`
    ldr x8, [x21]
    cmp x8, x20
    b.ge .st_hdr_eol
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COMMA
    b.ne .st_hdr_eol
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_hdr
    ldr x10, [x0, sapphire.TK_TEXT]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x10
    adr x1, .s_packed
    str x10, [sp, -16]!
    bl sys.strcaseeq
    ldr x10, [sp], 16
    cbnz x0, .st_hdr_eol        // packed -> is_c_layout remains 0
    mov x0, x10
    adr x1, .s_layout
    bl sys.strcaseeq
    cbz x0, .err_hdr
    // Expect '=' <c|abi|packed>
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_EQ
    b.ne .err_hdr
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_hdr
    ldr x10, [x0, sapphire.TK_TEXT]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x10
    adr x1, .s_lay_c
    str x10, [sp, -16]!
    bl sys.strcaseeq
    ldr x10, [sp], 16
    cbnz x0, .st_set_c
    mov x0, x10
    adr x1, .s_lay_abi
    str x10, [sp, -16]!
    bl sys.strcaseeq
    ldr x10, [sp], 16
    cbnz x0, .st_set_c
    mov x0, x10
    adr x1, .s_packed
    bl sys.strcaseeq
    cbz x0, .err_hdr
    b .st_hdr_eol
.st_set_c:
    mov x8, 1
    str x8, [sp, 112]
.st_hdr_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    mov x25, 0                  // off = 0
.st_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_eof
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x26, x0                 // t0
    ldr x9, [x26, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_EOF
    b.eq .err_eof
    cmp x9, sapphire.TOK_NEWLINE
    b.ne .st_item
    add x8, x8, 1
    str x8, [x21]
    b .st_lp

.st_item:
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_field
    ldr x10, [x26, sapphire.TK_TEXT]
    // Check `end`
    mov x0, x10
    adr x1, .s_end
    bl sys.streq
    cbnz x0, .st_done

    // Check `pad <expr>` or `align <expr>` (when next tok != ':')
    ldr x8, [x21]
    add x8, x8, 1
    cmp x8, x20
    b.ge .chk_pad_al
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COLON
    b.eq .st_field
.chk_pad_al:
    ldr x0, [x26, sapphire.TK_TEXT]
    adr x1, .s_pad
    bl sys.strcaseeq
    cbnz x0, .st_pad
    ldr x0, [x26, sapphire.TK_TEXT]
    adr x1, .s_align
    bl sys.strcaseeq
    cbz x0, .err_field

    // align <pow2>
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .st_skip
    ldr x1, [sp, 96]
    ldr x2, [sp, 104]
    bl core.eval_layout_int
    cbz x2, .st_eol
    cbnz x1, .err_al
    cbz x0, .err_al
    sub x3, x0, 1
    tst x0, x3
    b.ne .err_al
    add x25, x25, x3
    bic x25, x25, x3
    ldr x4, [sp, 120]
    cmp x0, x4
    csel x4, x0, x4, hi
    str x4, [sp, 120]
    b .st_eol
.err_al:
    mov x0, x22
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_st_al
    bl sys.diag_err
    b .st_eol

.st_pad:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .st_skip
    ldr x1, [sp, 96]
    ldr x2, [sp, 104]
    bl core.eval_layout_int
    cbz x2, .st_eol
    cbnz x1, .err_pad
    add x25, x25, x0
    b .st_eol
.err_pad:
    mov x0, x22
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_st_pad
    bl sys.diag_err
    b .st_eol

.st_field:
    // Consume field_name + ':'
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]
    cmp x8, x20
    b.ge .err_field
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_field
    ldr x10, [x0, sapphire.TK_TEXT] // type name
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    str x10, [sp, -16]!         // save type name

    // Primitive types via shared lookup_prim_type
    mov x0, x10
    mov x1, x23                 // cur_bits
    bl lookup_prim_type
    cbz x0, .st_nested
    add sp, sp, 16              // drop saved type name
    mov x10, x0                 // elem_sz
    str x0, [sp, 128]           // cur_field_align = elem_sz
    b .chk_arr

.st_nested:
    // Nested struct type: Type or mod.Type -> resolve Type.SIZE (+ optional Type.ALIGN)
    ldr x10, [sp], 16           // tn
    ldr x11, [sp, 96]           // target_mod = cur mod
    ldr x8, [x21]
    add x9, x8, 1
    cmp x9, x20
    b.ge .nested_local
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_DOT
    b.ne .nested_pop_loc
    mov x0, x19
    ldr x1, [x21]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .nested_pop_loc
    ldr x12, [x0, sapphire.TK_TEXT] // nested type name
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]
    ldr x1, [sp], 16            // mod name
    str x12, [sp, -16]!
    ldr x0, [sp, 96 + 16]       // current mod
    bl core.find_mod_in_scope
    ldr x10, [sp], 16
    mov x11, x0
    cmp x11, 0
    b.lt .err_type
    b .nested_lookup
.nested_pop_loc:
    ldr x10, [sp], 16
.nested_local:
    ldr x11, [sp, 96]
.nested_lookup:
    stp x10, x11, [sp, -16]!    // save (type_name, target_mod) for optional ALIGN lookup
    mov x0, x10
    adr x1, .s_SIZE
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [sp, 8]             // target_mod
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .err_type_pop
    bl core.sym_ptr
    ldr x4, [x0, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_CONST
    b.ne .err_type_pop
    ldr x0, [x0, sapphire.SM_ADDR]
    ldr x1, [sp, 8]
    mov x2, -1
    bl core.eval_layout_int
    cbz x2, .st_skip_pop
    cbnz x1, .err_type_pop
    mov x10, x0                 // elem_sz
    // Optional Type.ALIGN lookup (default 1)
    mov x4, 1
    str x4, [sp, 128 + 16]      // cur_field_align = 1
    ldr x0, [sp, 0]             // type_name
    adr x1, .s_ALIGN
    str x10, [sp, -16]!
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [sp, 8 + 16]        // target_mod
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .nest_al_done
    bl core.sym_ptr
    ldr x4, [x0, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_CONST
    b.ne .nest_al_done
    ldr x0, [x0, sapphire.SM_ADDR]
    ldr x1, [sp, 8 + 16]
    mov x2, -1
    bl core.eval_layout_int
    cbz x2, .nest_al_done
    cbnz x1, .nest_al_done
    cbz x0, .nest_al_done
    str x0, [sp, 128 + 32]      // cur_field_align = Type.ALIGN
.nest_al_done:
    ldr x10, [sp], 16
    add sp, sp, 16
    b .chk_arr
.err_type_pop:
    add sp, sp, 16
    b .err_type
.st_skip_pop:
    add sp, sp, 16
    b .st_skip

.chk_arr:
    // Optional `[count]`
    mov x11, 1                  // count = 1
    ldr x8, [x21]
    cmp x8, x20
    b.ge .add_fld
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x10, [sp], 16
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_LBRACKET
    b.ne .add_fld
    add x8, x8, 1
    str x8, [x21]
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    ldr x10, [sp], 16
    cbz x0, .st_skip
    str x10, [sp, -16]!
    ldr x1, [sp, 96 + 16]
    ldr x2, [sp, 104 + 16]
    bl core.eval_layout_int
    ldr x10, [sp], 16
    cbz x2, .st_skip
    cbnz x1, .err_field
    mov x11, x0                 // count
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_field
    stp x10, x11, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldp x10, x11, [sp], 16
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_RBRACKET
    b.ne .err_field
    add x8, x8, 1
    str x8, [x21]

.add_fld:
    // Apply natural field alignment when `layout=c` / `layout=abi`
    ldr x4, [sp, 112]
    cbz x4, .af_no_al
    ldr x5, [sp, 128]           // cur_field_align
    sub x6, x5, 1
    add x25, x25, x6
    bic x25, x25, x6
    ldr x7, [sp, 120]           // max_align
    cmp x5, x7
    csel x7, x5, x7, hi
    str x7, [sp, 120]
.af_no_al:
    mul x12, x10, x11           // field_bytes
    str x12, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    mov x0, x24                 // sname
    ldr x1, [x26, sapphire.TK_TEXT]
    bl sys.str_join_dot
    mov x3, x0                  // "sname.field"
    str x3, [sp, -16]!
    ldr x0, [sp, 96 + 32]
    ldr x1, [sp, 104 + 32]
    mov x2, x23
    mov x4, x25                 // off
    mov x5, 0
    mov x6, x22
    ldr x7, [x26, sapphire.TK_LINE]
    bl add_const_int
    ldr x3, [sp], 16
    ldr x0, [x28, sapphire.ST_COLLECT_ADV]
    cbz x0, .af_no_cb
    ldr x0, [sp, 96 + 16]       // mod_idx
    mov x1, x24                 // sname
    mov x2, x3                  // "sname.field"
    mov x3, x25                 // off
    mov x4, x22                 // file
    ldr x5, [x26, sapphire.TK_LINE]
    bl advise_contracts.maybe_record_cb_field
.af_no_cb:
    ldr x12, [sp], 16
    add x25, x25, x12
    b .st_lp

.st_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    b .st_lp

.st_done:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    // Tail-pad struct size to max_align when `layout=c` / `layout=abi`
    ldr x4, [sp, 112]
    cbz x4, .st_emit_sz
    ldr x5, [sp, 120]
    sub x6, x5, 1
    add x25, x25, x6
    bic x25, x25, x6
.st_emit_sz:
    mov x0, x24
    adr x1, .s_SIZE
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    mov x2, x23
    mov x4, x25                 // total size
    mov x5, 0
    mov x6, x22
    mov x7, x27
    bl add_const_int
    // Emit <Struct>.ALIGN (1 for packed, max_align for layout=c/explicit align)
    mov x0, x24
    adr x1, .s_ALIGN
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    mov x2, x23
    ldr x4, [sp, 120]
    mov x5, 0
    mov x6, x22
    mov x7, x27
    bl add_const_int
    b .ret

.err_type:
    mov x0, x22
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_st_type
    bl sys.diag_err
    b .st_skip
.err_field:
    mov x0, x22
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_st_fld
    bl sys.diag_err
.st_skip:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .st_lp
.err_hdr:
    mov x0, x22
    mov x1, x27
    adr x2, .m_st_hdr
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .ret
.err_eof:
    mov x0, x22
    mov x1, x27
    adr x2, .m_st_eof
    bl sys.diag_err
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
.s_end:    byte "end", 0
.s_pad:    byte "pad", 0
.s_align:  byte "align", 0
.s_SIZE:   byte "SIZE", 0
.s_ALIGN:  byte "ALIGN", 0
.s_packed: byte "packed", 0
.s_layout: byte "layout", 0
.s_lay_c:  byte "c", 0
.s_lay_abi: byte "abi", 0
.m_st_hdr:  byte "malformed or reserved struct name", 0
.m_st_fld:  byte "malformed field inside struct", 0
.m_st_type: byte "unknown field type inside struct", 0
.m_st_pad:  byte "invalid pad count inside struct", 0
.m_st_al:   byte "align inside struct requires a positive power of two", 0
.m_st_eof:  byte "unterminated struct before EOF", 0

align 4
// parse_enum_decl(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
parse_enum_decl:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x0, x1, [sp, 96]        // [sp,96]=mod, [sp,104]=scope
    stp x2, x7, [sp, 112]       // [sp,112]=bits, [sp,120]=kw_line
    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file

    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_hdr
    ldr x23, [x0, sapphire.TK_TEXT] // ename
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x23
    bl core.is_reserved
    cbnz x0, .err_hdr
    ldr x0, [sp, 96]
    mov x1, x23
    bl core.find_mod_in_scope
    cmp x0, 0
    b.ge .err_hdr
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    mov x24, 0                  // next_val.lo
    mov x25, 0                  // next_val.hi
    mov x27, 0                  // count
.en_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_eof
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x26, x0                 // t0
    ldr x9, [x26, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_EOF
    b.eq .err_eof
    cmp x9, sapphire.TOK_NEWLINE
    b.ne .en_item
    add x8, x8, 1
    str x8, [x21]
    b .en_lp

.en_item:
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_item
    ldr x0, [x26, sapphire.TK_TEXT]
    adr x1, .e_end
    bl sys.streq
    cbnz x0, .en_done

    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .en_add
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_EQ
    b.ne .en_add
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .en_skip
    ldr x1, [sp, 96]
    ldr x2, [sp, 104]
    bl core.eval_layout_int
    cbz x2, .en_eol
    mov x24, x0
    mov x25, x1
.en_add:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    mov x0, x23                 // ename
    ldr x1, [x26, sapphire.TK_TEXT]
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    ldr x2, [sp, 112]
    mov x4, x24
    mov x5, x25
    mov x6, x22
    ldr x7, [x26, sapphire.TK_LINE]
    bl add_const_int
    adds x24, x24, 1
    adc  x25, x25, xzr
    add  x27, x27, 1
    b .en_lp
.en_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    b .en_lp

.en_done:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    mov x0, x23
    adr x1, .e_COUNT
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    ldr x2, [sp, 112]
    mov x4, x27
    mov x5, 0
    mov x6, x22
    ldr x7, [sp, 120]
    bl add_const_int
    b .ret

.err_item:
    mov x0, x22
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_en_item
    bl sys.diag_err
.en_skip:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .en_lp
.err_hdr:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_en_hdr
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .ret
.err_eof:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_en_eof
    bl sys.diag_err
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret
.e_end:     byte "end", 0
.e_COUNT:   byte "COUNT", 0
.m_en_hdr:  byte "malformed or reserved enum name", 0
.m_en_item: byte "malformed entry inside enum", 0
.m_en_eof:  byte "unterminated enum before EOF", 0

align 4
// record_assert(x0=mod, x1=scope, x2=lhs, x3=op, x4=rhs, x5=line, x6=file, x7=no_dollar)
record_assert:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5
    mov x25, x6
    mov x26, x7                 // no_dollar

    ldr x0, [x28, sapphire.ST_ACT_REG]
    cmp x0, 0
    b.lt .as_main_sink
    bl core.reg_ptr
    mov x27, x0                 // Region*
    ldr x7, [x27, sapphire.RG_ASRT_LEN]
    ldr x8, [x27, sapphire.RG_ASRT_CAP]
    cmp x7, x8
    b.lt .as_reg_have
    lsl x9, x8, 1
    mov x10, 32
    cmp x8, 0
    csel x9, x10, x9, eq
    lsl x0, x9, 6
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x27, sapphire.RG_ASSERTS]
    ldr x2, [x27, sapphire.RG_ASRT_LEN]
    lsl x2, x2, 6
    cbz x2, .as_reg_nocopy
    mov x3, x11
.as_reg_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .as_reg_cpy
.as_reg_nocopy:
    str x11, [x27, sapphire.RG_ASSERTS]
    str x9,  [x27, sapphire.RG_ASRT_CAP]
.as_reg_have:
    ldr x7, [x27, sapphire.RG_ASRT_LEN]
    ldr x8, [x27, sapphire.RG_ASSERTS]
    add x8, x8, x7, lsl 6
    str x19, [x8, sapphire.AS_MOD]
    str x20, [x8, sapphire.AS_SCOPE]
    ldr x9,  [x27, sapphire.RG_STMT_LEN]
    mov x10, -1
    cmp x26, 0
    csel x9, x10, x9, ne
    str x9,  [x8, sapphire.AS_STMT]
    str x21, [x8, sapphire.AS_LHS]
    str x22, [x8, sapphire.AS_OP]
    str x23, [x8, sapphire.AS_RHS]
    str x24, [x8, sapphire.AS_LINE]
    str x25, [x8, sapphire.AS_FILE]
    add x7, x7, 1
    str x7, [x27, sapphire.RG_ASRT_LEN]
    b .as_ret

.as_main_sink:
    ldr x7, [x28, sapphire.ST_ASSERT_LEN]
    ldr x8, [x28, sapphire.ST_ASSERT_CAP]
    cmp x7, x8
    b.lt .as_have
    lsl x9, x8, 1
    mov x10, 32
    cmp x8, 0
    csel x9, x10, x9, eq
    lsl x0, x9, 6
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x28, sapphire.ST_ASSERTS]
    ldr x2, [x28, sapphire.ST_ASSERT_LEN]
    lsl x2, x2, 6
    cbz x2, .as_nocopy
    mov x3, x11
.as_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .as_cpy
.as_nocopy:
    str x11, [x28, sapphire.ST_ASSERTS]
    str x9,  [x28, sapphire.ST_ASSERT_CAP]
.as_have:
    ldr x7, [x28, sapphire.ST_ASSERT_LEN]
    ldr x8, [x28, sapphire.ST_ASSERTS]
    add x8, x8, x7, lsl 6
    str x19, [x8, sapphire.AS_MOD]
    str x20, [x8, sapphire.AS_SCOPE]
    ldr x9,  [x28, sapphire.ST_STMT_LEN]
    mov x10, -1
    cmp x26, 0
    csel x9, x10, x9, ne
    str x9,  [x8, sapphire.AS_STMT]
    str x21, [x8, sapphire.AS_LHS]
    str x22, [x8, sapphire.AS_OP]
    str x23, [x8, sapphire.AS_RHS]
    str x24, [x8, sapphire.AS_LINE]
    str x25, [x8, sapphire.AS_FILE]
    add x7, x7, 1
    str x7, [x28, sapphire.ST_ASSERT_LEN]

.as_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// validate_asserts()
validate_asserts:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]

    ldr x19, [x28, sapphire.ST_ASSERT_LEN]
    cbz x19, .va_ret
    ldr x20, [x28, sapphire.ST_ASSERTS]
    mov x21, 0
.va_lp:
    cmp x21, x19
    b.ge .va_ret
    add x22, x20, x21, lsl 6
    ldr x1, [x22, sapphire.AS_MOD]
    str x1, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x22, sapphire.AS_SCOPE]
    str x1, [x28, sapphire.ST_CUR_SCOPE]
    ldr x1, [x22, sapphire.AS_FILE]
    str x1, [x28, sapphire.ST_CUR_FILE]
    ldr x0, [x22, sapphire.AS_STMT]
    cmp x0, 0
    b.lt .va_no_dol
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    ldr x2, [x28, sapphire.ST_STMT_LEN]
    ldr x3, [x28, sapphire.ST_ORG]
    cmp x0, x2
    b.ge .va_end_dol
    bl core.stmt_ptr
    ldr x4, [x0, sapphire.SN_OFFSET]
    add x3, x3, x4
    ldr x4, [x0, sapphire.SN_FRAME_ID]
    str x4, [x28, sapphire.ST_EVAL_FRAME]
    b .va_set_dol
.va_end_dol:
    ldr x4, [x28, sapphire.ST_OUT_LEN]
    add x3, x3, x4
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
.va_set_dol:
    str x3, [x28, sapphire.ST_CUR_DOLLAR]
    b .va_eval
.va_no_dol:
    mov x3, 1
    str x3, [x28, sapphire.ST_DOLLAR_INV]
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
.va_eval:
    ldr x0, [x22, sapphire.AS_LHS]
    bl expr.eval
    cbz x3, .va_nx
    mov x23, x0                 // lhs.lo
    mov x24, x1                 // lhs.hi
    ldr x25, [x22, sapphire.AS_OP]
    cbnz x25, .va_cmp
    orr x4, x23, x24
    cbnz x4, .va_nx
    b .va_fail
.va_cmp:
    ldr x0, [x22, sapphire.AS_RHS]
    bl expr.eval
    cbz x3, .va_nx
    mov x3, x0                  // rhs.lo
    mov x4, x1                  // rhs.hi
    mov x0, x23                 // lhs.lo
    mov x1, x24                 // lhs.hi
    mov x2, x25                 // op
    bl eval_cmp_i128
    cbnz x0, .va_nx
.va_fail:
    ldr x0, [x22, sapphire.AS_FILE]
    ldr x1, [x22, sapphire.AS_LINE]
    adr x2, .m_asrt_fail
    bl sys.diag_err
.va_nx:
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    add x21, x21, 1
    b .va_lp
.va_ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_asrt_fail: byte "assertion failed", 0

align 4
// ---- Region Lookup & Emission Helpers ----
// find_region(x0=mod_idx, x1=name) -> x0=rid or -1
find_region:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, 0
    ldr x22, [x28, sapphire.ST_REG_LEN]
.fr_lp:
    cmp x21, x22
    b.ge .fr_no
    mov x0, x21
    bl core.reg_ptr
    ldr x2, [x0, sapphire.RG_MOD]
    cmp x2, x19
    b.ne .fr_nx
    ldr x1, [x0, sapphire.RG_NAME]
    mov x0, x20
    bl sys.streq
    cbnz x0, .fr_yes
.fr_nx:
    add x21, x21, 1
    b .fr_lp
.fr_yes:
    mov x0, x21
    b .fr_ret
.fr_no:
    mov x0, -1
.fr_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// find_or_create_region(x0=mod_idx, x1=name) -> x0=rid
find_or_create_region:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    bl find_region
    cmp x0, 0
    b.ge .foc_ret
    ldr x2, [x28, sapphire.ST_REG_LEN]
    cmp x2, core.REG_MAX
    b.lt .foc_cap_ok
    adr x0, core.s_lim_reg_max
    b core.fatal_limit
.foc_cap_ok:
    add x3, x2, 1
    str x3, [x28, sapphire.ST_REG_LEN]
    mov x0, x2
    str x2, [sp, -16]!
    bl core.reg_ptr
    str x19, [x0, sapphire.RG_MOD]
    str x20, [x0, sapphire.RG_NAME]
    mov x4, 1
    str x4, [x0, sapphire.RG_ALIGN]
    ldr x0, [sp], 16
.foc_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// emit_region_into_current(x0=rid)
emit_region_into_current:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    str x0, [sp, -16]!          // save rid on stack

    bl core.reg_ptr
    mov x19, x0                 // Region* r
    mov x1, 1
    str x1, [x19, sapphire.RG_EMITTED]
    bl core.mark_org_blocked

    // Honor region align=N on emit (raw mode & enclosing region)
    ldr x9, [x19, sapphire.RG_ALIGN]
    cmp x9, 1
    b.ls .es_no_align
    ldr x10, [x19, sapphire.RG_STMT_LEN]
    cbz x10, .es_no_align
    ldr x11, [x28, sapphire.ST_ACT_REG]
    cmp x11, 0
    b.lt .es_add_al
    mov x0, x11
    str x9, [sp, -16]!
    bl core.reg_ptr
    ldr x9, [sp], 16
    ldr x12, [x0, sapphire.RG_ALIGN]
    cmp x9, x12
    b.ls .es_add_al
    str x9, [x0, sapphire.RG_ALIGN]
.es_add_al:
    ldr x24, [x19, sapphire.RG_STMTS]
    mov x0, sapphire.STMT_ALIGN
    ldr x1, [x24, sapphire.SN_FILE]
    ldr x2, [x24, sapphire.SN_LINE]
    ldr x3, [x24, sapphire.SN_MOD]
    mov x4, -1
    ldr x5, [x24, sapphire.SN_BITS]
    str x9, [sp, -16]!
    bl core.add_stmt
    ldr x9, [sp], 16
    str x9, [x0, sapphire.SN_ARG1]
    str xzr, [x0, sapphire.SN_ARG2]
    ldr x11, [x28, sapphire.ST_ACT_REG]
    cmp x11, 0
    b.ge .es_no_align
    ldr x12, [sp]               // saved rid
    str x12, [x0, sapphire.SN_SRC_REG]
.es_no_align:
    add sp, sp, 16              // pop saved rid

    bl core.cur_stmt_count
    mov x20, x0                 // base = cur_stmt_count()

    // Splice r->stmts[0..stmt_len)
    ldr x21, [x19, sapphire.RG_STMTS]
    ldr x22, [x19, sapphire.RG_STMT_LEN]
    mov x23, 0
.es_lp:
    cmp x23, x22
    b.ge .es_done
    mov x4, sapphire.SN_SIZE
    madd x24, x23, x4, x21      // src Stmt*
    ldr x0, [x24, sapphire.SN_KIND]
    ldr x1, [x24, sapphire.SN_FILE]
    ldr x2, [x24, sapphire.SN_LINE]
    ldr x3, [x24, sapphire.SN_MOD]
    ldr x4, [x24, sapphire.SN_SCOPE]
    ldr x5, [x24, sapphire.SN_BITS]
    bl core.add_stmt
    // x0=dst Stmt*, x1=new_idx; copy remaining fields (offset..arg3)
    ldr x6, [x24, sapphire.SN_OFFSET]
    str x6, [x0, sapphire.SN_OFFSET]
    ldr x6, [x24, sapphire.SN_SIZE_B]
    str x6, [x0, sapphire.SN_SIZE_B]
    ldr x6, [x24, sapphire.SN_ARG1]
    str x6, [x0, sapphire.SN_ARG1]
    ldr x7, [x24, sapphire.SN_ARG2]
    str x7, [x0, sapphire.SN_ARG2]
    ldr x8, [x24, sapphire.SN_ARG3]
    str x8, [x0, sapphire.SN_ARG3]
    ldr x8, [x24, sapphire.SN_SRC_REG]
    str x8, [x0, sapphire.SN_SRC_REG]
    ldr x8, [x24, sapphire.SN_FRAME_ID]
    str x8, [x0, sapphire.SN_FRAME_ID]
    ldr x8, [x24, sapphire.SN_SUGAR]
    str x8, [x0, sapphire.SN_SUGAR]
    ldr x8, [x24, sapphire.SN_MECH_CALL]
    str x8, [x0, sapphire.SN_MECH_CALL]
    stp x0, x1, [sp, -32]!
    str x6, [sp, 16]
    ldr x0, [x24, sapphire.SN_EXP_ID]
    ldr x1, [x28, sapphire.ST_CUR_EXP]
    bl debug_info.clone_exp_under
    mov x8, x0
    ldr x6, [sp, 16]
    ldp x0, x1, [sp], 32
    str x8, [x0, sapphire.SN_EXP_ID]
    // If STMT_LABEL or STMT_ANCHOR with valid sym_idx:
    //   when emitting into an active region, re-home sym->SM_REG_IDX = ST_ACT_REG
    //   for STMT_ANCHOR, update sym->SM_ADDR_DEF = new_idx
    ldr x9, [x24, sapphire.SN_KIND]
    cbz x9, .es_upd_sym         // STMT_LABEL == 0
    cmp x9, sapphire.STMT_ANCHOR
    b.ne .es_nx
.es_upd_sym:
    cmp x6, 0
    b.lt .es_nx
    mov x25, x1                 // new_idx
    mov x0, x6
    bl core.sym_ptr
    ldr x10, [x28, sapphire.ST_ACT_REG]
    cmp x10, 0
    b.lt .es_chk_anc
    str x10, [x0, sapphire.SM_REG_IDX]
.es_chk_anc:
    ldr x9, [x24, sapphire.SN_KIND]
    cmp x9, sapphire.STMT_ANCHOR
    b.ne .es_nx
    str x25, [x0, sapphire.SM_ADDR_DEF]
.es_nx:
    add x23, x23, 1
    b .es_lp
.es_done:
    str xzr, [x19, sapphire.RG_STMT_LEN]

    // Splice r->asserts[0..asrt_len)
    ldr x21, [x19, sapphire.RG_ASSERTS]
    ldr x22, [x19, sapphire.RG_ASRT_LEN]
    mov x23, 0
.ea_lp:
    cmp x23, x22
    b.ge .ea_done
    add x24, x21, x23, lsl 6
    ldr x0, [x24, sapphire.AS_MOD]
    ldr x1, [x24, sapphire.AS_SCOPE]
    ldr x2, [x24, sapphire.AS_LHS]
    ldr x3, [x24, sapphire.AS_OP]
    ldr x4, [x24, sapphire.AS_RHS]
    ldr x5, [x24, sapphire.AS_LINE]
    ldr x6, [x24, sapphire.AS_FILE]
    mov x7, 0
    bl record_assert
    // Fix up the just-recorded AssertCheck's AS_STMT to (src.AS_STMT >= 0 ? src.AS_STMT + base : -1)
    ldr x9, [x24, sapphire.AS_STMT]
    cmp x9, 0
    b.lt .ea_fix_set
    add x9, x9, x20
.ea_fix_set:
    ldr x0, [x28, sapphire.ST_ACT_REG]
    cmp x0, 0
    b.lt .ea_fix_main
    bl core.reg_ptr
    ldr x7, [x0, sapphire.RG_ASRT_LEN]
    sub x7, x7, 1
    ldr x8, [x0, sapphire.RG_ASSERTS]
    add x8, x8, x7, lsl 6
    str x9, [x8, sapphire.AS_STMT]
    b .ea_nx
.ea_fix_main:
    ldr x7, [x28, sapphire.ST_ASSERT_LEN]
    sub x7, x7, 1
    ldr x8, [x28, sapphire.ST_ASSERTS]
    add x8, x8, x7, lsl 6
    str x9, [x8, sapphire.AS_STMT]
.ea_nx:
    add x23, x23, 1
    b .ea_lp
.ea_done:
    str xzr, [x19, sapphire.RG_ASRT_LEN]

    // Splice r->mcases[0..mcase_len)
    ldr x21, [x19, sapphire.RG_MCASES]
    ldr x22, [x19, sapphire.RG_MCASE_LEN]
    mov x23, 0
.em_lp:
    cmp x23, x22
    b.ge .em_done
    add x24, x21, x23, lsl 6
    ldr x0, [x24, sapphire.MC_MID]
    ldr x1, [x24, sapphire.MC_MOD]
    ldr x2, [x24, sapphire.MC_SCOPE]
    ldr x3, [x24, sapphire.MC_IS_ZERO]
    ldr x4, [x24, sapphire.MC_EXPR]
    ldr x5, [x24, sapphire.MC_LINE]
    ldr x6, [x24, sapphire.MC_FILE]
    bl core_emit.record_match_case
    ldr x9, [x24, sapphire.MC_STMT_IDX]
    add x9, x9, x20
    ldr x0, [x28, sapphire.ST_ACT_REG]
    cmp x0, 0
    b.lt .em_fix_main
    bl core.reg_ptr
    ldr x7, [x0, sapphire.RG_MCASE_LEN]
    sub x7, x7, 1
    ldr x8, [x0, sapphire.RG_MCASES]
    add x8, x8, x7, lsl 6
    str x9, [x8, sapphire.MC_STMT_IDX]
    b .em_nx
.em_fix_main:
    ldr x7, [x28, sapphire.ST_MCASE_LEN]
    sub x7, x7, 1
    ldr x8, [x28, sapphire.ST_MCASES]
    add x8, x8, x7, lsl 6
    str x9, [x8, sapphire.MC_STMT_IDX]
.em_nx:
    add x23, x23, 1
    b .em_lp
.em_done:
    str xzr, [x19, sapphire.RG_MCASE_LEN]

    // Splice r->marms[0..marm_len) with +base (x20) rebasing for direct-match-dispatch
    ldr x21, [x19, sapphire.RG_MARMS]
    ldr x22, [x19, sapphire.RG_MARM_LEN]
    cbz x21, .em_marm_done
    cbz x22, .em_marm_done
    mov x23, 0
.em_marm_lp:
    cmp x23, x22
    b.ge .em_marm_done
    lsl x24, x23, 6
    add x24, x21, x24           // src MatchArmMeta*
    ldr x0, [x28, sapphire.ST_ACT_REG]
    cmp x0, 0
    b.lt .em_marm_main
    bl core.reg_ptr
    mov x25, x0
    ldr x8, [x25, sapphire.RG_MARMS]
    cbnz x8, .em_marm_rh
    mov x0, 1024 * sapphire.MAM_SIZE
    bl sys.alloc
    str x0, [x25, sapphire.RG_MARMS]
    mov x8, x0
.em_marm_rh:
    ldr x9, [x25, sapphire.RG_MARM_LEN]
    cmp x9, 1024
    b.ge .em_marm_nx
    add x10, x9, 1
    str x10, [x25, sapphire.RG_MARM_LEN]
    b .em_marm_cp
.em_marm_main:
    ldr x8, [x28, sapphire.ST_MARMS]
    cbnz x8, .em_marm_mh
    mov x0, 1024 * sapphire.MAM_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_MARMS]
    mov x8, x0
.em_marm_mh:
    ldr x9, [x28, sapphire.ST_MARM_LEN]
    cmp x9, 1024
    b.ge .em_marm_nx
    add x10, x9, 1
    str x10, [x28, sapphire.ST_MARM_LEN]
.em_marm_cp:
    lsl x9, x9, 6
    add x8, x8, x9
    ldr x1, [x24, sapphire.MAM_FILE]
    str x1, [x8,  sapphire.MAM_FILE]
    ldr x1, [x24, sapphire.MAM_LINE]
    str x1, [x8,  sapphire.MAM_LINE]
    ldr x1, [x24, sapphire.MAM_CMP_START]
    add x1, x1, x20
    str x1, [x8,  sapphire.MAM_CMP_START]
    ldr x1, [x24, sapphire.MAM_BODY_START]
    add x1, x1, x20
    str x1, [x8,  sapphire.MAM_BODY_START]
    ldr x1, [x24, sapphire.MAM_BODY_END]
    add x1, x1, x20
    str x1, [x8,  sapphire.MAM_BODY_END]
    ldr x1, [x24, sapphire.MAM_HAS_EXIT]
    str x1, [x8,  sapphire.MAM_HAS_EXIT]
    ldr x2, [x24, sapphire.MAM_EXIT_IDX]
    cbz x1, .em_marm_ex0
    add x2, x2, x20
.em_marm_ex0:
    str x2, [x8,  sapphire.MAM_EXIT_IDX]
    ldr x1, [x24, sapphire.MAM_MOD]
    str x1, [x8,  sapphire.MAM_MOD]
.em_marm_nx:
    add x23, x23, 1
    b .em_marm_lp
.em_marm_done:
    str xzr, [x19, sapphire.RG_MARM_LEN]

    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// parse_reserve_type(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod) -> x0=size, x1=align, x2=ok
align 4
parse_reserve_type:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prt_fail
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    mov x24, x0
    ldr x5, [x24, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .prt_fail
    ldr x25, [x24, sapphire.TK_TEXT]
    add x4, x4, 1
    str x4, [x21]
    mov x0, x25
    mov x1, 64
    bl lookup_prim_type
    cbz x0, .prt_struct
    mov x24, x0
    mov x25, x0
    b .prt_array
.prt_struct:
    ldr x4, [x21]
    mov x6, x23
    mov x7, x25
    add x8, x4, 1
    cmp x8, x20
    b.ge .prt_unqual
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_DOT
    b.ne .prt_unqual
    mov x0, x19
    add x1, x4, 1
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .prt_fail
    ldr x7, [x0, sapphire.TK_TEXT]
    mov x0, x23
    mov x1, x25
    bl core.find_mod_in_scope
    mov x6, x0
    add x4, x4, 2
    str x4, [x21]
.prt_unqual:
    mov x0, x7
    adr x1, .prt_s_size
    bl sys.str_join_dot
    mov x1, x0
    mov x0, x6
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .prt_fail
    mov x24, x0
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_CONST
    b.ne .prt_fail
    ldr x0, [x0, sapphire.SM_ADDR]
    bl expr.eval
    cbz x3, .prt_fail
    mov x24, x0
    mov x25, 8
.prt_array:
    mov x6, 1
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prt_done
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_LBRACKET
    b.ne .prt_done
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .prt_fail
    mov x1, x23
    mov x2, 0
    bl core.eval_layout_int
    cbz x2, .prt_fail
    cbnz x1, .prt_fail
    cbz x0, .prt_fail
    mov x6, x0
    ldr x4, [x21]
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RBRACKET
    b.ne .prt_fail
    add x4, x4, 1
    str x4, [x21]
.prt_done:
    mul x0, x24, x6
    mov x1, x25
    mov x2, 1
    b .prt_ret
.prt_fail:
    mov x0, 0
    mov x1, 1
    mov x2, 0
.prt_ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.prt_u8: byte "u8",0
.prt_i8: byte "i8",0
.prt_u16: byte "u16",0
.prt_i16: byte "i16",0
.prt_u32: byte "u32",0
.prt_i32: byte "i32",0
.prt_f32: byte "f32",0
.prt_u64: byte "u64",0
.prt_i64: byte "i64",0
.prt_f64: byte "f64",0
.prt_s_size: byte "SIZE",0
align 4

// bind_region_params(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=rid, x5=caller_mod, x6=caller_scope) -> x0=ok
align 4
bind_region_params:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5
    mov x25, x6
    ldr x4, [x21]
    cmp x4, x20
    b.ge .brp_no_args
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_LPAREN
    b.ne .brp_no_args
    add x4, x4, 1
    str x4, [x21]
.brp_loop:
    ldr x4, [x21]
    cmp x4, x20
    b.ge .brp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RPAREN
    b.eq .brp_close
    cmp x5, sapphire.TOK_IDENT
    b.ne .brp_err
    mov x26, x0                 // token*
    ldr x27, [x26, sapphire.TK_TEXT]
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EQ
    b.ne .brp_err
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .brp_err
    mov x6, x0                 // arg Expr*
    mov x0, x23
    bl core.reg_ptr
    ldr x7, [x0, sapphire.RG_PARAMS]
    ldr x8, [x0, sapphire.RG_PARAM_LEN]
    mov x9, 0
.brp_find:
    cmp x9, x8
    b.ge .brp_unknown
    mov x10, sapphire.RP_SIZE
    madd x11, x9, x10, x7
    ldr x0, [x11, sapphire.RP_NAME]
    mov x1, x27
    bl sys.streq
    cbnz x0, .brp_bind
    add x9, x9, 1
    b .brp_find
.brp_bind:
    mov x10, sapphire.RP_SIZE
    madd x11, x9, x10, x7
    ldr x0, [x11, sapphire.RP_ARG]
    cbnz x0, .brp_err
    str x6, [x11, sapphire.RP_ARG]
    str x24, [x11, sapphire.RP_ARG_MOD]
    str x25, [x11, sapphire.RP_ARG_SCOPE]
    ldr x0, [x28, sapphire.ST_ACT_REG]
    str x0, [x11, sapphire.RP_ARG_REGION]
    ldr x4, [x21]
    cmp x4, x20
    b.ge .brp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RPAREN
    b.eq .brp_loop
    cmp x5, sapphire.TOK_COMMA
    b.ne .brp_err
    add x4, x4, 1
    str x4, [x21]
    b .brp_loop
.brp_close:
    add x4, x4, 1
    str x4, [x21]
.brp_no_args:
    mov x0, x23
    bl core.reg_ptr
    ldr x7, [x0, sapphire.RG_PARAMS]
    ldr x8, [x0, sapphire.RG_PARAM_LEN]
    mov x9, 0
.brp_req:
    cmp x9, x8
    b.ge .brp_ok
    mov x10, sapphire.RP_SIZE
    madd x11, x9, x10, x7
    ldr x0, [x11, sapphire.RP_ARG]
    cbnz x0, .brp_req_nx
    ldr x0, [x11, sapphire.RP_DEFAULT]
    cbz x0, .brp_err
.brp_req_nx:
    add x9, x9, 1
    b .brp_req
.brp_ok:
    mov x0, 1
    b .brp_ret
.brp_unknown:
.brp_err:
    mov x0, x22
    mov x1, 1
    adr x2, .m_brp
    bl sys.diag_err
    mov x0, 0
.brp_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.m_brp: byte "invalid or incomplete region emit arguments", 0
align 4

// parse_region_params(x0=toks, x1=ntoks, x2=pos_ptr, x3=file) -> x0=params, x1=count
align 4
parse_region_params:
    ldr x4, [x2]
    cmp x4, x1
    b.ge .prp_none
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_LPAREN
    b.ne .prp_none_frame
    add x4, x4, 1
    str x4, [x21]
    mov x0, 14336
    bl sys.alloc
    mov x23, x0
    mov x24, 0
.prp_loop:
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RPAREN
    b.eq .prp_done
    cmp x5, sapphire.TOK_IDENT
    b.ne .prp_err
    ldr x6, [x0, sapphire.TK_TEXT]
    cmp x24, 256
    b.ge .prp_err
    mov x9, 0
.prp_dup_lp:
    cmp x9, x24
    b.ge .prp_dup_done
    mov x7, sapphire.RP_SIZE
    madd x8, x9, x7, x23
    str x6, [sp, -16]!
    ldr x0, [x8, sapphire.RP_NAME]
    mov x1, x6
    bl sys.streq
    ldr x6, [sp], 16
    cbnz x0, .prp_err
    add x9, x9, 1
    b .prp_dup_lp
.prp_dup_done:
    mov x7, sapphire.RP_SIZE
    madd x8, x24, x7, x23
    str x6, [x8, sapphire.RP_NAME]
    str xzr, [x8, sapphire.RP_DEFAULT]
    str xzr, [x8, sapphire.RP_ARG]
    mov x6, -1
    str x6, [x8, sapphire.RP_ARG_MOD]
    str x6, [x8, sapphire.RP_ARG_SCOPE]
    str x6, [x8, sapphire.RP_ARG_REGION]
    str xzr, [x8, sapphire.RP_EVAL]
    add x4, x4, 1
    str x4, [x21]
    cmp x4, x20
    b.ge .prp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EQ
    b.ne .prp_after_name
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .prp_err
    mov x7, sapphire.RP_SIZE
    madd x8, x24, x7, x23
    str x0, [x8, sapphire.RP_DEFAULT]
.prp_after_name:
    add x24, x24, 1
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RPAREN
    b.eq .prp_loop
    cmp x5, sapphire.TOK_COMMA
    b.ne .prp_err
    add x4, x4, 1
    str x4, [x21]
    b .prp_loop
.prp_done:
    add x4, x4, 1
    str x4, [x21]
    mov x0, x23
    mov x1, x24
    b .prp_ret
.prp_none_frame:
    mov x0, 0
    mov x1, 0
.prp_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.prp_none:
    mov x0, 0
    mov x1, 0
    ret
.prp_err:
    mov x0, x22
    mov x1, 1
    adr x2, .m_prp
    bl sys.diag_err
    mov x0, 0
    mov x1, 0
    b .prp_ret
.m_prp: byte "invalid parameter list in 'region'", 0
align 4

// ---- Region Attributes (align=N, requires=feat1+feat2, alloc/write/exec/nobits) ----
// parse_region_attrs(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod_idx, x5=cur_scope)
//   -> x0=ok(1/0), x1=reqs_mask, x2=align_val, x3=has_attrs(1/0), x4=elf_attrs
align 4
parse_region_attrs:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    str xzr, [sp, 88]           // [sp, 88] = elf_attrs
    str xzr, [sp, 96]           // [sp, 96] = address expression

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // mod_idx
    mov x24, x5                 // cur_scope
    mov x25, 0                  // reqs_mask
    mov x26, 1                  // align_val
    mov x27, 0                  // has_attrs

.pra_loop:
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_ok
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_COMMA
    b.ne .pra_ok
    // consume ','
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    cmp x1, x20
    b.ge .pra_err_attr
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_IDENT
    b.ne .pra_err_attr
    ldr x9, [x0, sapphire.TK_TEXT]
    ldr x10, [x0, sapphire.TK_LINE]
    stp x9, x10, [sp, -16]!     // save [sp]=attr_name, [sp+8]=attr_line
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    mov x27, 1

    // Check 'requires'
    mov x0, x9
    adr x1, .ka_requires
    bl sys.strcaseeq
    cbnz x0, .pra_requires

    // Check 'align'
    ldr x0, [sp]
    adr x1, .ka_align
    bl sys.strcaseeq
    cbnz x0, .pra_align

    // Check 'address'
    ldr x0, [sp]
    adr x1, .ka_address
    bl sys.strcaseeq
    cbnz x0, .pra_address

    // Check ELF attributes (alloc/write/exec/nobits) -> allowed only in FMT_ELF64_OBJ
    ldr x0, [sp]
    adr x1, .ka_alloc
    bl sys.strcaseeq
    mov x11, sapphire.REG_ATTR_ALLOC
    cbnz x0, .pra_elf_bit
    ldr x0, [sp]
    adr x1, .ka_write
    bl sys.strcaseeq
    mov x11, sapphire.REG_ATTR_WRITE
    cbnz x0, .pra_elf_bit
    ldr x0, [sp]
    adr x1, .ka_exec
    bl sys.strcaseeq
    mov x11, sapphire.REG_ATTR_EXEC
    cbnz x0, .pra_elf_bit
    ldr x0, [sp]
    adr x1, .ka_nobits
    bl sys.strcaseeq
    cbnz x0, .pra_nobits
    add sp, sp, 16
    b .pra_err_attr
.pra_nobits:
    add sp, sp, 16
    ldr x4, [sp, 88]
    orr x4, x4, sapphire.REG_ATTR_NOBITS
    str x4, [sp, 88]
    b .pra_loop
.pra_elf_bit:
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .pra_err_elf
    add sp, sp, 16
    ldr x4, [sp, 88]
    orr x4, x4, x11
    str x4, [sp, 88]
    b .pra_loop

.pra_requires:
    add sp, sp, 16
    ldr x4, [sp, 88]
    orr x4, x4, sapphire.REG_ATTR_HAS_REQUIRES
    str x4, [sp, 88]
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_req
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_EQ
    b.ne .pra_err_req
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
.pra_req_item:
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_req
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_IDENT
    b.ne .pra_err_req
    ldr x9, [x0, sapphire.TK_TEXT]
    ldr x10, [x0, sapphire.TK_LINE]
    stp x9, x10, [sp, -16]!
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]

    // Match feature token and validate architecture
    mov x0, x9
    adr x1, kf_asimd
    bl sys.strcaseeq
    cbz x0, .chk_sse2
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_ASIMD
    b .pra_req_more
.chk_sse2:
    ldr x0, [sp]
    adr x1, kf_sse2
    bl sys.strcaseeq
    cbz x0, .chk_sse41
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_SSE2
    b .pra_req_more
.chk_sse41:
    ldr x0, [sp]
    adr x1, kf_sse41
    bl sys.strcaseeq
    cbz x0, .chk_avx
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_SSE41
    b .pra_req_more
.chk_avx:
    ldr x0, [sp]
    adr x1, kf_avx
    bl sys.strcaseeq
    cbz x0, .chk_avx2
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_AVX
    b .pra_req_more
.chk_avx2:
    ldr x0, [sp]
    adr x1, kf_avx2
    bl sys.strcaseeq
    cbz x0, .chk_fma3
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_AVX2
    b .pra_req_more
.chk_fma3:
    ldr x0, [sp]
    adr x1, kf_fma3
    bl sys.strcaseeq
    cbz x0, .chk_shani
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_FMA3
    b .pra_req_more
.chk_shani:
    ldr x0, [sp]
    adr x1, kf_shani
    bl sys.strcaseeq
    cbz x0, .pra_err_feat_pop
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, sapphire.CPU_FEAT_SHANI
.pra_req_more:
    add sp, sp, 16
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_loop
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_PLUS
    b.ne .pra_loop
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    b .pra_req_item

.pra_align:
    add sp, sp, 16
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_align
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_EQ
    b.ne .pra_err_align
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .pra_fail
    mov x1, x23
    mov x2, x24
    bl core.eval_layout_int
    cbz x2, .pra_fail
    cbnz x1, .pra_err_align
    cbz x0, .pra_err_align
    sub x3, x0, 1
    tst x0, x3
    b.ne .pra_err_align
    mov x26, x0
    b .pra_loop

.pra_address:
    add sp, sp, 16
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.eq .pra_err_addr_obj
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_attr
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, sapphire.TK_KIND]
    cmp x2, sapphire.TOK_EQ
    b.ne .pra_err_attr
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .pra_fail
    str x0, [sp, 96]
    ldr x4, [sp, 88]
    orr x4, x4, sapphire.REG_ATTR_ADDRESS
    str x4, [sp, 88]
    b .pra_loop

.pra_ok:
    mov x0, 1
    mov x1, x25
    mov x2, x26
    mov x3, x27
    ldr x4, [sp, 88]
    ldr x5, [sp, 96]
    b .pra_ret
.pra_err_elf:
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x0, x22
    adr x2, .m_ra_elf
    bl sys.diag_err
    b .pra_fail
.pra_err_arch_pop:
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x0, x22
    adr x2, .m_ra_arch
    bl sys.diag_err
    b .pra_fail
.pra_err_feat_pop:
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x0, x22
    adr x2, .m_ra_feat
    bl sys.diag_err
    b .pra_fail
.pra_err_req:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_feat
    bl sys.diag_err
    b .pra_fail
.pra_err_addr_obj:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_addr_obj
    bl sys.diag_err
    b .pra_fail
.pra_err_align:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_align
    bl sys.diag_err
    b .pra_fail
.pra_err_attr:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_attr
    bl sys.diag_err
.pra_fail:
    mov x0, 0
    mov x1, 0
    mov x2, 1
    mov x3, 0
    mov x4, 0
    mov x5, 0
.pra_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

.ka_requires: byte "requires", 0
.ka_align:    byte "align", 0
.ka_address:  byte "address", 0
.ka_alloc:    byte "alloc", 0
.ka_write:    byte "write", 0
.ka_exec:     byte "exec", 0
.ka_nobits:   byte "nobits", 0
.m_ra_elf:    byte "region attributes (alloc/write/exec) cannot be represented in flat-binary output", 0
.m_ra_arch:   byte "CPU feature in 'requires=' is not valid for target architecture", 0
.m_ra_feat:   byte "unknown or invalid CPU feature in 'requires='", 0
.m_ra_align:  byte "'region' align must be a positive power of two", 0
.m_ra_addr_obj: byte "address regions are for raw address spaces; use a 'nobits' region for elf64-obj", 0
.m_ra_attr:   byte "unknown region attribute", 0
kf_asimd:     byte "asimd", 0
kf_sse2:      byte "sse2", 0
kf_sse41:     byte "sse41", 0
kf_avx:       byte "avx", 0
kf_avx2:      byte "avx2", 0
kf_fma3:      byte "fma3", 0
kf_shani:     byte "shani", 0

