// tools/hydro/parser.asm — LL(1) decl/stmt parser + Pratt expression parser + AST dumper
// Pure portable Sapphire assembly (do portable, frame, contract; never uses abi.s5).

// ---- Contracts ----

contract node_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract cur_tok
    inputs    state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract peek_kind
    inputs    state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract peek_kw
    inputs    state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract peek_line
    inputs    state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract advance
    inputs    state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract leave_depth
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract infix_info
    inputs    state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract skip_semis
    inputs    state
    clobbers  abi.ret0, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

contract kind_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract alloc_node
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract expect
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract expect_kw
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract enter_depth
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract emit_indent
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract type_expr
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract primary
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract postfix
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract expr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract block
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract if_stmt
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract const_if_stmt
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract const_if_top
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract stmt
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract func_decl
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract shader_decl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract shader_emit_tail
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract top_decl
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract module
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract dump_list
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract dump_ast
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract parse_u16_dec
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_require_ver
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract parse_region_attrs
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract derive_path_alias
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract parse_asm_role
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract parse_fn_contract
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 2048
    stack_net 0
end

contract asm_target_name
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end
contract parse_asm_portable
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

// ---- String Constants ----

s_assert:     byte "assert", 0
s_sizeof:     byte "sizeof", 0
s_alignof:    byte "alignof", 0
s_offsetof:   byte "offsetof", 0
s_abi_c:      byte "c", 0
s_abi_asm:    byte "asm", 0
s_compute:    byte "compute", 0
s_vertex:     byte "vertex", 0
s_fragment:   byte "fragment", 0
s_texture:    byte "texture", 0
s_texture2d:  byte "texture2d", 0
s_mrt:        byte "mrt", 0
s_input_kw:   byte "input", 0
s_output_kw:  byte "output", 0
s_union_kw:   byte "union", 0
s_embed: byte "embed", 0
s_embed_byte: byte "u8", 0
s_embed_len: byte "usize", 0
m_embed: byte "expected top-level embed name \"relative/path\", align=positive-power-of-two", 0
s_defer_kw:   byte "defer", 0
s_reg_kw:     byte "reg", 0
m_reg_pair:   byte "reg local does not support destructuring", 0
s_s5_reg:     byte "s5", 0
s_type_kw:    byte "type", 0
s_link_kw: byte "link", 0
s_image_kw: byte "image", 0
s_image_entry: byte "entry", 0
s_image_align: byte "align", 0
s_image_imports: byte "imports", 0
s_image_import_start: byte "import_start", 0
s_image_import_end: byte "import_end", 0
s_image_iat_start: byte "iat_start", 0
s_image_iat_end: byte "iat_end", 0
m_image_field: byte "unknown or duplicate image field", 0
m_image_entry: byte "image requires entry", 0
m_image_value: byte "expected image symbol or integer alignment", 0
m_image_top: byte "image must be declared at module scope", 0
m_image_align: byte "image alignment must be a positive power of two and at most 0x400000", 0
k_image: byte "IMAGE", 0
s_from_kw:    byte "from", 0
s_reexp_pfx:  byte "__hydro_reexp_", 0
m_empty_reexp:    byte "empty export list in 'export from'", 0
m_wildcard_reexp: byte "wildcard re-export is not allowed; list exported names explicitly", 0
s_inline_kw:   byte "inline", 0
s_noinline_kw: byte "noinline", 0
s_ns_kw:      byte "namespace", 0
s_mod_ver_kw: byte "module_version", 0
s_require_kw: byte "require", 0
s_max_vregs:  byte "max_vregs", 0
s_shared:     byte "shared", 0
s_uniform:    byte "uniform", 0
s_align_dir:  byte "align", 0
s_buffer:     byte "buffer", 0
s_readonly:   byte "readonly", 0
s_writeonly:  byte "writeonly", 0
s_gpu:        byte "gpu", 0
s_target:     byte "target", 0
s_packed:     byte "packed", 0
s_portable:   byte "portable", 0
m_contract:   byte "invalid function contract", 0
s_span:       byte "span", 0
s_distinct:   byte "distinct", 0
s_stack_max:  byte "stack_max", 0
s_spills:     byte "spills", 0
s_calls:      byte "calls", 0
s_none:       byte "none", 0
s_requires:   byte "requires", 0
s_ensures:    byte "ensures", 0
s_writes:     byte "writes", 0
s_reads:      byte "reads", 0
s_disjoint:   byte "disjoint", 0
s_allocations: byte "allocations", 0
s_syscalls:   byte "syscalls", 0
s_trusted:    byte "trusted", 0
s_secret:     byte "secret", 0
s_secret_mem: byte "secret_mem", 0
s_invariant:  byte "invariant", 0
s_decreases:  byte "decreases", 0
s_assume:     byte "assume", 0
s_memory:     byte "memory", 0
s_read:       byte "read", 0
s_rw:         byte "rw", 0
s_x86_64:    byte "x86_64", 0
s_x86:       byte "x86", 0
s_aarch64:   byte "aarch64", 0
s_sysv_x64:  byte "sysv_x64", 0
s_win64_x64: byte "win64_x64", 0
s_darwin_x64: byte "darwin_x64", 0
s_aapcs64:   byte "aapcs64", 0
s_win64_a64: byte "win64_a64", 0
s_darwin_a64: byte "darwin_a64", 0
k_ty_span:    byte "TY_SPAN", 0
k_fn_contract: byte "FN_CONTRACT", 0
k_subspan:    byte "SUBSPAN", 0
k_span_ctor:  byte "SPAN_CTOR", 0
k_asm_target: byte "ASM_TARGET", 0
s_out_kw:     byte "out", 0
s_clobber_kw: byte "clobber", 0
s_abi_kw:     byte "abi", 0
s_r_arg0:     byte "arg0", 0
s_r_arg1:     byte "arg1", 0
s_r_arg2:     byte "arg2", 0
s_r_arg3:     byte "arg3", 0
s_r_arg4:     byte "arg4", 0
s_r_arg5:     byte "arg5", 0
s_r_ret0:     byte "ret0", 0
s_r_ret1:     byte "ret1", 0
s_r_t0:       byte "t0", 0
s_r_t1:       byte "t1", 0
s_r_vol:      byte "volatile", 0
s_r_vol_gp:   byte "volatile_gp", 0

m_node_oom:   byte "AST node pool exhausted", 0
m_depth:      byte "maximum parse recursion depth exceeded", 0
keep_prefix: byte "// advise:ignore prefix-stutter", 0
keep_c_name: byte "// advise:ignore c-ism-naming", 0
keep_both: byte "// advise:ignore prefix-stutter, c-ism-naming", 0
m_exp_ident:  byte "expected identifier", 0
m_exp_type:   byte "expected type", 0
m_exp_expr:   byte "expected expression", 0
m_exp_lparen: byte "expected '('", 0
m_exp_rparen: byte "expected ')'", 0
m_exp_rbrack: byte "expected ']'", 0
m_exp_lbrack: byte "expected '['", 0
m_exp_at:     byte "expected '@'", 0
m_exp_compute: byte "expected 'compute', 'vertex', or 'fragment' after 'shader'", 0
m_too_many_fnp: byte "function pointer type supports at most 7 parameters", 0
m_exp_tex2d:    byte "expected 'texture2d' after ':' in texture binding", 0
m_exp_abi_s5:   byte "expected 's5' after 'abi.' in pin declaration", 0
m_exp_sh_loc: byte "shader compute requires local=(lx, ly, lz) clause", 0
m_bad_sh_hdr: byte "unknown shader header clause", 0
m_exp_emit:   byte "expected 'emit' after label ':'", 0
m_exp_target: byte "expected 'target' after 'gpu.'", 0
m_exp_lbrace: byte "expected '{'", 0
m_exp_rbrace: byte "expected '}'", 0
m_exp_zero:   byte "expected '0' after '..'", 0
m_exp_colon:  byte "expected ':'", 0
m_exp_comma:  byte "expected ','", 0
m_exp_eq:     byte "expected '='", 0
m_exp_then:   byte "expected 'then'", 0
m_exp_do:     byte "expected 'do'", 0
m_exp_end:    byte "expected 'end'", 0
m_exp_in:     byte "expected 'in'", 0
m_exp_as:     byte "expected 'as'", 0
m_exp_dot:    byte "expected '.'", 0
m_exp_ddlt:   byte "expected '..<'", 0
m_exp_fn:     byte "expected 'function'", 0
m_exp_str:    byte "expected string literal", 0
m_exp_raw:    byte "expected raw [=[...]=] payload", 0
m_exp_assert: byte "expected 'assert', 'if', or 'for' after 'const' inside block", 0
m_bad_export: byte "export ABI must be \"c\"", 0
m_bad_extern: byte "extern ABI must be \"c\" or \"asm\"", 0
m_bad_top:    byte "unexpected token at module scope", 0
m_mv_in_reg:  byte "'module_version' is not allowed inside a 'region' block", 0
m_mv_dup:     byte "duplicate 'module_version' declaration in module", 0
m_mv_int:     byte "expected u16 version integer (0..65535) in 'module_version'", 0
m_req_caret:  byte "expected '^<major>.<minor>[.<patch>]' after 'require' in 'import'", 0
m_req_ver:    byte "invalid version in 'import ... require' (expected ^<major>.<minor>[.<patch>] with components in 0..65535)", 0
m_req_pat:    byte "expected patch version integer (0..65535) after '.' in 'import ... require'", 0
m_exp_packed: byte "expected 'packed' after ',' in struct declaration", 0
m_bad_asm_role:   byte "expected ABI register role (abi.arg0..arg5, abi.ret0..ret1, abi.t0..t1)", 0
m_bad_asm_clause: byte "expected 'in', 'out', or 'clobber' in asm portable clause", 0
m_int_ovf:        byte "integer literal overflows u64", 0
m_bad_reg_attr:   byte "expected region attribute (exec, alloc, write, nobits, relro, allow_simd, align=N, requires=...)", 0
m_bad_reg_align:  byte "region align= must be a positive power-of-two integer", 0
s_ra_exec:        byte "exec", 0
s_ra_alloc:       byte "alloc", 0
s_ra_write:       byte "write", 0
s_ra_nobits:      byte "nobits", 0
s_ra_relro:       byte "relro", 0
s_ra_allow_simd:  byte "allow_simd", 0
s_ra_align:       byte "align", 0
s_ra_requires:    byte "requires", 0

k_none:       byte "NONE", 0
k_module:     byte "MODULE", 0
k_const:      byte "CONST_DECL", 0
k_struct:     byte "STRUCT_DECL", 0
k_field_d:    byte "FIELD_DECL", 0
k_func:       byte "FUNC_DECL", 0
k_param:      byte "PARAM", 0
k_cassert:    byte "CONST_ASSERT", 0
k_raw_asm:    byte "RAW_ASM", 0
k_import:     byte "IMPORT_DECL", 0
k_mod_ver:    byte "MOD_VERSION", 0
k_emit:       byte "EMIT_DECL", 0
k_region:     byte "REGION_DECL", 0
k_enum:       byte "ENUM_DECL", 0
k_enum_var:   byte "ENUM_VARIANT", 0
k_shader:     byte "SHADER_DECL", 0
k_sh_bind:    byte "SHADER_BIND", 0
k_sh_meta:    byte "SHADER_META", 0
k_sh_emit:    byte "SHADER_EMIT", 0
k_ty_name:    byte "TY_NAME", 0
k_ty_ptr:     byte "TY_PTR", 0
k_ty_arr:     byte "TY_ARRAY", 0
k_block:      byte "BLOCK", 0
k_local:      byte "LOCAL", 0
k_assign:     byte "ASSIGN", 0
k_if:         byte "IF", 0
k_while:      byte "WHILE", 0
k_for:        byte "FOR_RANGE", 0
k_break:      byte "BREAK", 0
k_cont:       byte "CONTINUE", 0
k_ret:        byte "RETURN", 0
k_expr_st:    byte "EXPR_STMT", 0
k_local2:     byte "LOCAL2", 0
k_match:      byte "MATCH", 0
k_when:       byte "WHEN_ARM", 0
k_const_if:   byte "CONST_IF", 0
k_const_for:  byte "CONST_FOR", 0
k_int:        byte "INT_LIT", 0
k_float:      byte "FLOAT_LIT", 0
k_bool:       byte "BOOL_LIT", 0
k_nil:        byte "NIL_LIT", 0
k_str:        byte "STR_LIT", 0
k_ident:      byte "IDENT", 0
k_unary:      byte "UNARY", 0
k_binary:     byte "BINARY", 0
k_cast:       byte "CAST", 0
k_field:      byte "FIELD", 0
k_index:      byte "INDEX", 0
k_call:       byte "CALL", 0
k_sizeof:     byte "SIZEOF", 0
k_alignof:    byte "ALIGNOF", 0
k_offsetof:   byte "OFFSETOF", 0
k_enum_dot:   byte "ENUM_DOT", 0
k_mcall:      byte "METHOD_CALL", 0
k_rec_lit:    byte "RECORD_LIT", 0
k_rec_fld:    byte "RECORD_FIELD", 0
k_ty_alias:   byte "TYPE_ALIAS", 0
k_ns:         byte "NAMESPACE", 0
k_pin:        byte "PIN_DECL", 0
k_ty_fn:      byte "TY_FN", 0
k_reg_align:  byte "REGION_ALIGN", 0
k_asm_port:   byte "ASM_PORTABLE", 0
k_asm_bind:   byte "ASM_BIND", 0
k_defer:      byte "DEFER", 0
k_op_pfx:     byte " op=", 0
k_val_pfx:    byte " val=", 0

align 4

// ---- Low-Level Helpers ----

// node_ptr(id: arg0) -> ptr: ret0 (paged, pointer-stable: pages[id >> 12] + ((id & 4095) << 6))
node_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 := a0
        t0 >>= defs.NODE_PAGE_SHIFT
        t1 = mem64[state + defs.State.nodes]
        t1 = mem64[t1 + t0 * 8]
        t0 := a0
        t0 &= defs.NODE_PAGE_MASK
        t0 <<= 6
        t1 += t0
        r0 := t1
        ret
    end

// cur_tok() -> tok_ptr: ret0 (lexed streams always include EOF; only check empty at the boundary)
cur_tok:
    do
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + defs.State.tok_pos]
        t1 = mem64[state + defs.State.tok_cnt]
        if t0 >=u t1 then
            if t1 == 0 then
                r0 = mem64[state + defs.State.toks]
                ret
            end
            t0 := t1
            t0 -= 1
        end
        t0 <<= 6
        t1 = mem64[state + defs.State.toks]
        t0 += t1
        r0 := t0
        ret
    end

// peek_kind() -> kind: ret0
peek_kind:
    do
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + defs.State.tok_pos]
        t1 = mem64[state + defs.State.tok_cnt]
        if t0 >=u t1 then
            if t1 == 0 then
                r0 = defs.TK_EOF
                ret
            end
            t0 := t1
            t0 -= 1
        end
        t0 <<= 6
        t1 = mem64[state + defs.State.toks]
        t0 += t1
        r0:32 = mem32[t0 + defs.Token.kind]
        ret
    end

// peek_kw() -> kw: ret0 (0 if not TK_KW)
peek_kw:
    do
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + defs.State.tok_pos]
        t1 = mem64[state + defs.State.tok_cnt]
        if t0 >=u t1 then
            if t1 == 0 then
                r0 = defs.KW_NONE
                ret
            end
            t0 := t1
            t0 -= 1
        end
        t0 <<= 6
        t1 = mem64[state + defs.State.toks]
        t0 += t1
        t1:32 = mem32[t0 + defs.Token.kind]
        if t1 ~= defs.TK_KW then
            r0 = defs.KW_NONE
            ret
        end
        r0:32 = mem32[t0 + defs.Token.sub]
        ret
    end

// peek_line() -> line: ret0
peek_line:
    do
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + defs.State.tok_pos]
        t1 = mem64[state + defs.State.tok_cnt]
        if t0 >=u t1 then
            if t1 == 0 then
                r0 = 1
                ret
            end
            t0 := t1
            t0 -= 1
        end
        t0 <<= 6
        t1 = mem64[state + defs.State.toks]
        t0 += t1
        r0:32 = mem32[t0 + defs.Token.line]
        ret
    end

// advance()
advance:
    do
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + defs.State.tok_pos]
        t1 = mem64[state + defs.State.tok_cnt]
        if t0 <u t1 then
            t0 += 1
            mem64[state + defs.State.tok_pos] = t0
        end
        ret
    end

// skip_semis()
skip_semis:
    do
        let r0 @ abi.ret0
        frame save abi.lr, align 16
        .loop:
            invoke peek_kind
            if r0 == defs.TK_SEMI then
                invoke advance
                goto .loop
            end
        end
        ret
    end

// enter_depth(line: arg0) -> ok: ret0 (1=ok, 0=overflow)
enter_depth:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        frame save abi.lr, align 16
            t0 = mem64[state + defs.State.parse_depth]
            if t0 >=u defs.MAX_PARSE_DEPTH then
                addr.near @a1, m_depth
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end
            t0 += 1
            mem64[state + defs.State.parse_depth] = t0
            r0 = 1
        .ret:
        end
        ret
    end

// leave_depth()
leave_depth:
    do
        let t0 @ abi.t0
        t0 = mem64[state + defs.State.parse_depth]
        if t0 >u 0 then
            t0 -= 1
            mem64[state + defs.State.parse_depth] = t0
        end
        ret
    end

// alloc_node(kind: arg0, line: arg1) -> id: ret0 (0 on u32 ID overflow)
alloc_node:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_kind @ abi.s0, s_line @ abi.s1, s_id @ abi.s2, s_pidx @ abi.s3, s_dir @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_kind := a0
            s_line := a1
            s_id = mem64[state + defs.State.node_cnt]
            movi @t1, 0xffffffff
            if s_id >=u t1 then
                a0 := s_line
                addr.near @a1, m_node_oom
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end
            t1 = mem64[state + defs.State.node_cap]
            if s_id >=u t1 then
                // Allocate next pointer-stable 256KiB page; grow page directory if full
                s_pidx := t1
                s_pidx >>= defs.NODE_PAGE_SHIFT
                t0 = mem64[state + defs.State.node_page_cap]
                if s_pidx >=u t0 then
                    a0 := t0
                    a0 <<= 1
                    mem64[state + defs.State.node_page_cap] = a0
                    a0 <<= 3
                    invoke hsys.alloc
                    s_dir := r0
                    a0 = mem64[state + defs.State.nodes]
                    a1 = 0
                    while a1 <u s_pidx do
                        a2 := a1
                        a2 <<= 3
                        t0 = mem64[a0 + a2]
                        mem64[s_dir + a2] = t0
                        a1 += 1
                    end
                    mem64[state + defs.State.nodes] = s_dir
                end
                movi @a0, defs.NODE_PAGE_BYTES
                invoke hsys.alloc
                s_dir = mem64[state + defs.State.nodes]
                t0 := s_pidx
                t0 <<= 3
                mem64[s_dir + t0] = r0
                t1 = mem64[state + defs.State.node_cap]
                movi @t0, defs.NODE_PAGE_CNT
                t1 += t0
                mem64[state + defs.State.node_cap] = t1
            end
            t1 := s_id
            t1 += 1
            mem64[state + defs.State.node_cnt] = t1
            // Resolve pointer to AstNode[s_id] and zero all 64 bytes
            t0 := s_id
            t0 >>= defs.NODE_PAGE_SHIFT
            t1 = mem64[state + defs.State.nodes]
            t1 = mem64[t1 + t0 * 8]
            t0 := s_id
            t0 &= defs.NODE_PAGE_MASK
            t0 <<= 6
            t0 += t1
            t1 = 0
            mem64[t0 + 0] = t1
            mem64[t0 + 8] = t1
            mem64[t0 + 16] = t1
            mem64[t0 + 24] = t1
            mem64[t0 + 32] = t1
            mem64[t0 + 40] = t1
            mem64[t0 + 48] = t1
            mem64[t0 + 56] = t1
            mem32[t0 + defs.AstNode.kind] = s_kind:32
            mem32[t0 + defs.AstNode.line] = s_line:32
            r0 := s_id
        .ret:
        end
        ret
    end

// expect(kind: arg0, msg: arg1) -> ok: ret0 (1=matched, 0=err)
// The matched paths fold advance in to avoid a call; EOF still clamps at tok_cnt.
expect:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_kind @ abi.s0, s_msg @ abi.s1, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_kind := a0
            s_msg := a1
            invoke peek_kind
            if r0 == s_kind then
                t0 = mem64[state + defs.State.tok_pos]
                t1 = mem64[state + defs.State.tok_cnt]
                if t0 <u t1 then
                    t0 += 1
                    mem64[state + defs.State.tok_pos] = t0
                end
                r0 = 1
                goto .ret
            end
            invoke peek_line
            a0 := r0
            a1 := s_msg
            invoke hsys.diag_err
            r0 = 0
        .ret:
        end
        ret
    end

// expect_kw(kw: arg0, msg: arg1) -> ok: ret0 (1=matched, 0=err)
expect_kw:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_kw @ abi.s0, s_msg @ abi.s1, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_kw := a0
            s_msg := a1
            invoke peek_kw
            if r0 == s_kw then
                t0 = mem64[state + defs.State.tok_pos]
                t1 = mem64[state + defs.State.tok_cnt]
                if t0 <u t1 then
                    t0 += 1
                    mem64[state + defs.State.tok_pos] = t0
                end
                r0 = 1
                goto .ret
            end
            invoke peek_line
            a0 := r0
            a1 := s_msg
            invoke hsys.diag_err
            r0 = 0
        .ret:
        end
        ret
    end

// infix_info() -> (prec: ret0, op: ret1)
// Precedence: or(1), and(2), cmp(3), |(4), ^(5), &(6), <</>>(7), +/-(8), *(9)
infix_info:
    do
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_KW then
                t1:32 = mem32[t0 + defs.Token.sub]
                if t1 == defs.KW_OR then
                    r0 = 1
                    r1 = defs.OP_OR
                    goto .ret
                end
                if t1 == defs.KW_AND then
                    r0 = 2
                    r1 = defs.OP_AND
                    goto .ret
                end
                goto .none
            end
            if t1 == defs.TK_EQEQ then
                r0 = 3
                r1 = defs.OP_EQ
                goto .ret
            end
            if t1 == defs.TK_NEQ then
                r0 = 3
                r1 = defs.OP_NEQ
                goto .ret
            end
            if t1 == defs.TK_LT then
                r0 = 3
                r1 = defs.OP_LT
                goto .ret
            end
            if t1 == defs.TK_LE then
                r0 = 3
                r1 = defs.OP_LE
                goto .ret
            end
            if t1 == defs.TK_GT then
                r0 = 3
                r1 = defs.OP_GT
                goto .ret
            end
            if t1 == defs.TK_GE then
                r0 = 3
                r1 = defs.OP_GE
                goto .ret
            end
            if t1 == defs.TK_PIPE then
                r0 = 4
                r1 = defs.OP_BITOR
                goto .ret
            end
            if t1 == defs.TK_CARET then
                r0 = 5
                r1 = defs.OP_BITXOR
                goto .ret
            end
            if t1 == defs.TK_AMP then
                r0 = 6
                r1 = defs.OP_BITAND
                goto .ret
            end
            if t1 == defs.TK_SHL then
                r0 = 7
                r1 = defs.OP_SHL
                goto .ret
            end
            if t1 == defs.TK_SHR then
                r0 = 7
                r1 = defs.OP_SHR
                goto .ret
            end
            if t1 == defs.TK_PLUS then
                r0 = 8
                r1 = defs.OP_ADD
                goto .ret
            end
            if t1 == defs.TK_MINUS then
                r0 = 8
                r1 = defs.OP_SUB
                goto .ret
            end
            if t1 == defs.TK_STAR then
                r0 = 9
                r1 = defs.OP_MUL
                goto .ret
            end
            if t1 == defs.TK_SLASH then
                r0 = 9
                r1 = defs.OP_DIV
                goto .ret
            end
            if t1 == defs.TK_PERCENT then
                r0 = 9
                r1 = defs.OP_MOD
                goto .ret
            end
        .none:
            r0 = 0
            r1 = defs.OP_NONE
        .ret:
        end
        ret
    end

// ---- Type Parser ----

// type_expr() -> node_id: ret0
type_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_flags @ abi.s1, s_a @ abi.s2, s_b @ abi.s3, s_nid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ptr: u64, len: u64, phead: u64, ptail: u64, pcnt: u64, ret2_n: u64), align 16
            invoke peek_line
            s_line := r0
            a0 := s_line
            invoke enter_depth
            if r0 == 0 then
                goto .ret_no_leave
            end

            invoke peek_kw
            if r0 == defs.KW_FUNCTION then
                invoke advance
                a0 = defs.TK_LPAREN
                addr.near @a1, m_exp_lparen
                invoke expect
                t0 = 0
                mem64[stack + frame.phead] = t0
                mem64[stack + frame.ptail] = t0
                mem64[stack + frame.pcnt] = t0
                invoke peek_kind
                if r0 ~= defs.TK_RPAREN then
                .fn_ty_ploop:
                    // Optional parameter name: `name: Type`
                    invoke peek_kind
                    if r0 == defs.TK_IDENT then
                        t0 = mem64[state + defs.State.tok_pos]
                        t0 += 1
                        t1 = mem64[state + defs.State.tok_cnt]
                        if t0 <u t1 then
                            t0 <<= 6
                            t1 = mem64[state + defs.State.toks]
                            t0 += t1
                            t1:32 = mem32[t0 + defs.Token.kind]
                            if t1 == defs.TK_COLON then
                                invoke advance
                                invoke advance
                            end
                        end
                    end
                    invoke type_expr
                    s_a := r0
                    if s_a ~= 0 then
                        t0 = mem64[stack + frame.phead]
                        if t0 == 0 then
                            mem64[stack + frame.phead] = s_a
                            mem64[stack + frame.ptail] = s_a
                        else
                            a0 := t0
                            a0 = mem64[stack + frame.ptail]
                            invoke node_ptr
                            mem32[r0 + defs.AstNode.next] = s_a:32
                            mem64[stack + frame.ptail] = s_a
                        end
                    end
                    t0 = mem64[stack + frame.pcnt]
                    t0 += 1
                    mem64[stack + frame.pcnt] = t0
                    invoke peek_kind
                    if r0 == defs.TK_COMMA then
                        invoke advance
                        goto .fn_ty_ploop
                    end
                end
                a0 = defs.TK_RPAREN
                addr.near @a1, m_exp_rparen
                invoke expect
                t0 = mem64[stack + frame.pcnt]
                if t0 >u defs.FN_PARAMS then
                    a0 := s_line
                    addr.near @a1, m_too_many_fnp
                    invoke hsys.diag_err
                end
                s_b = 0
                t0 = 0
                mem64[stack + frame.ret2_n] = t0
                invoke peek_kind
                if r0 == defs.TK_COLON then
                    invoke advance
                    invoke peek_kind
                    if r0 == defs.TK_LPAREN then
                        invoke advance
                        invoke type_expr
                        s_b := r0
                        a0 = defs.TK_COMMA
                        addr.near @a1, m_exp_comma
                        invoke expect
                        invoke type_expr
                        mem64[stack + frame.ret2_n] = r0
                        a0 = defs.TK_RPAREN
                        addr.near @a1, m_exp_rparen
                        invoke expect
                    else
                        invoke type_expr
                        s_b := r0
                    end
                end
                a0 = defs.NK_TY_FN
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0 = mem64[stack + frame.phead]
                    mem32[r0 + defs.AstNode.a] = t0:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                    t0 = mem64[stack + frame.ret2_n]
                    mem32[r0 + defs.AstNode.c] = t0:32
                    t0 = mem64[stack + frame.pcnt]
                    mem64[r0 + defs.AstNode.val] = t0
                end
                r0 := s_nid
                goto .ret
            end

            invoke peek_kind
            if r0 == defs.TK_STAR then
                invoke advance
                s_flags = 0
                invoke peek_kw
                if r0 == defs.KW_CONST then
                    invoke advance
                    s_flags = defs.NFLG_CONST_PTR
                end
                invoke type_expr
                s_a := r0
                a0 = defs.NK_TY_PTR
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.flags] = s_flags:32
                end
                r0 := s_nid
                goto .ret
            end

            if r0 == defs.TK_LBRACK then
                invoke advance
                s_flags = 0
                invoke peek_kind
                if r0 == defs.TK_RBRACK then
                    invoke advance
                    invoke peek_kw
                    if r0 == defs.KW_CONST then
                        invoke advance
                        s_flags = defs.NFLG_CONST_PTR
                    end
                    invoke type_expr
                    s_a := r0
                    a0 = defs.NK_TY_SPAN
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.a] = s_a:32
                        mem32[r0 + defs.AstNode.flags] = s_flags:32
                    end
                    r0 := s_nid
                    goto .ret
                end
                a0 = 1
                invoke expr
                s_b := r0
                a0 = defs.TK_RBRACK
                addr.near @a1, m_exp_rbrack
                invoke expect
                invoke type_expr
                s_a := r0
                a0 = defs.NK_TY_ARRAY
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                end
                r0 := s_nid
                goto .ret
            end

            if r0 == defs.TK_IDENT then
                invoke cur_tok
                t0 = mem64[r0 + defs.Token.ptr]
                mem64[stack + frame.ptr] = t0
                t0:32 = mem32[r0 + defs.Token.len]
                mem64[stack + frame.len] = t0
                invoke advance
                s_a = 0
                s_b = 0
            .ty_dot_loop:
                invoke peek_kind
                if r0 == defs.TK_DOT then
                    invoke advance
                    invoke peek_kind
                    if r0 ~= defs.TK_IDENT then
                        a0 := s_line
                        addr.near @a1, m_exp_type
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    // Append NK_IDENT segment to qualifier chain (head=s_a, tail=s_b)
                    a0 = defs.NK_IDENT
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        t0 = mem64[stack + frame.ptr]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t0 = mem64[stack + frame.len]
                        mem64[r0 + defs.AstNode.len] = t0
                        if s_a == 0 then
                            s_a := s_nid
                            s_b := s_nid
                        else
                            a0 := s_b
                            invoke node_ptr
                            mem32[r0 + defs.AstNode.next] = s_nid:32
                            s_b := s_nid
                        end
                    end
                    invoke cur_tok
                    t0 = mem64[r0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t0
                    t0:32 = mem32[r0 + defs.Token.len]
                    mem64[stack + frame.len] = t0
                    invoke advance
                    goto .ty_dot_loop
                end
                a0 = defs.NK_TY_NAME
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            a0 := s_line
            addr.near @a1, m_exp_type
            invoke hsys.diag_err
            r0 = 0
        .ret:
            s_nid := r0
            invoke leave_depth
            r0 := s_nid
        .ret_no_leave:
        end
        ret
    end

// ---- Expression Parser (Pratt) ----

// primary() -> node_id: ret0
primary:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_line @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_val @ abi.s3, s_nid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ty_id: u64, fptr: u64, flen: u64, rflags: u64, fline: u64), align 16
            invoke cur_tok
            t0 := r0
            s_line:32 = mem32[t0 + defs.Token.line]
            s_val:32 = mem32[t0 + defs.Token.kind]

            if s_val == defs.TK_INT then
                s_val = mem64[t0 + defs.Token.val]
                t0:32 = mem32[t0 + defs.Token.flags]
                t0 &= defs.TFLG_OVERFLOW
                if t0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_int_ovf
                    invoke hsys.diag_err
                end
                invoke advance
                a0 = defs.NK_INT_LIT
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem64[r0 + defs.AstNode.val] = s_val
                end
                r0 := s_nid
                goto .ret
            end

            if s_val == defs.TK_FLOAT then
                s_ptr = mem64[t0 + defs.Token.ptr]
                s_len:32 = mem32[t0 + defs.Token.len]
                s_val = mem64[t0 + defs.Token.val]
                t0 = mem64[t0 + defs.Token._pad0]
                mem64[stack + frame.ty_id] = t0
                invoke advance
                a0 = defs.NK_FLOAT_LIT
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem64[r0 + defs.AstNode.ptr] = s_ptr
                    mem64[r0 + defs.AstNode.len] = s_len
                    mem64[r0 + defs.AstNode.val] = s_val
                    t0 = mem64[stack + frame.ty_id]
                    mem32[r0 + defs.AstNode.a] = t0:32
                end
                r0 := s_nid
                goto .ret
            end

            if s_val == defs.TK_STR then
                s_ptr = mem64[t0 + defs.Token.ptr]
                s_len:32 = mem32[t0 + defs.Token.len]
                invoke advance
                a0 = defs.NK_STR_LIT
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem64[r0 + defs.AstNode.ptr] = s_ptr
                    mem64[r0 + defs.AstNode.len] = s_len
                end
                r0 := s_nid
                goto .ret
            end

            if s_val == defs.TK_KW then
                s_val:32 = mem32[t0 + defs.Token.sub]
                if s_val == defs.KW_TRUE then
                    invoke advance
                    a0 = defs.NK_BOOL_LIT
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        t0 = 1
                        mem64[r0 + defs.AstNode.val] = t0
                    end
                    r0 := s_nid
                    goto .ret
                end
                if s_val == defs.KW_FALSE then
                    invoke advance
                    a0 = defs.NK_BOOL_LIT
                    a1 := s_line
                    invoke alloc_node
                    goto .ret
                end
                if s_val == defs.KW_NIL then
                    invoke advance
                    a0 = defs.NK_NIL_LIT
                    a1 := s_line
                    invoke alloc_node
                    goto .ret
                end
                goto .err
            end

            if s_val == defs.TK_DOT then
                // Context-inferred enum variant: .Variant
                invoke advance
                invoke cur_tok
                t0 := r0
                s_val:32 = mem32[t0 + defs.Token.kind]
                if s_val == defs.TK_IDENT then
                    s_ptr = mem64[t0 + defs.Token.ptr]
                    s_len:32 = mem32[t0 + defs.Token.len]
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    s_ptr = 0
                    s_len = 0
                end
                a0 = defs.NK_ENUM_DOT
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem64[r0 + defs.AstNode.ptr] = s_ptr
                    mem64[r0 + defs.AstNode.len] = s_len
                end
                r0 := s_nid
                goto .ret
            end

            if s_val == defs.TK_LBRACE then
                // Struct record literal: { f = expr, ..., [..0] }
                invoke advance
                s_ptr = 0                       // head of NK_RECORD_FIELD list
                s_len = 0                       // tail of NK_RECORD_FIELD list
                t0 = 0
                mem64[stack + frame.rflags] = t0
            .rec_loop:
                invoke peek_kind
                if r0 == defs.TK_RBRACE then
                    goto .rec_done
                end
                if r0 == defs.TK_EOF then
                    goto .rec_done
                end
                if r0 == defs.TK_DOT_DOT then
                    invoke advance
                    invoke cur_tok
                    t0 := r0
                    s_val:32 = mem32[t0 + defs.Token.kind]
                    if s_val == defs.TK_INT then
                        s_val = mem64[t0 + defs.Token.val]
                        t0:32 = mem32[t0 + defs.Token.flags]
                        t0 &= defs.TFLG_OVERFLOW
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, m_int_ovf
                            invoke hsys.diag_err
                            invoke advance
                        elseif s_val == 0 then
                            invoke advance
                        else
                            a0 := s_line
                            addr.near @a1, m_exp_zero
                            invoke hsys.diag_err
                            invoke advance
                        end
                    else
                        a0 := s_line
                        addr.near @a1, m_exp_zero
                        invoke hsys.diag_err
                    end
                    t0 = defs.NFLG_ZERO_REST
                    mem64[stack + frame.rflags] = t0
                    invoke peek_kind
                    if r0 == defs.TK_COMMA then
                        invoke advance
                    end
                    goto .rec_done
                end
                invoke cur_tok
                t0 := r0
                s_val:32 = mem32[t0 + defs.Token.line]
                mem64[stack + frame.fline] = s_val
                s_val:32 = mem32[t0 + defs.Token.kind]
                if s_val == defs.TK_IDENT then
                    s_val = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.fptr] = s_val
                    s_val:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.flen] = s_val
                    invoke advance
                else
                    a0 = mem64[stack + frame.fline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    invoke advance
                    goto .rec_done
                end
                a0 = defs.TK_EQ
                addr.near @a1, m_exp_eq
                invoke expect
                a0 = 1
                invoke expr
                s_val := r0
                a0 = defs.NK_RECORD_FIELD
                a1 = mem64[stack + frame.fline]
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_val:32
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                    if s_ptr == 0 then
                        s_ptr := s_nid
                        s_len := s_nid
                    else
                        a0 := s_len
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.next] = s_nid:32
                        s_len := s_nid
                    end
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                    goto .rec_loop
                end
            .rec_done:
                a0 = defs.TK_RBRACE
                addr.near @a1, m_exp_rbrace
                invoke expect
                a0 = defs.NK_RECORD_LIT
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_ptr:32
                    t0 = mem64[stack + frame.rflags]
                    mem32[r0 + defs.AstNode.flags] = t0:32
                end
                r0 := s_nid
                goto .ret
            end

            if s_val == defs.TK_LPAREN then
                invoke advance
                a0 = 1
                invoke expr
                s_nid := r0
                a0 = defs.TK_RPAREN
                addr.near @a1, m_exp_rparen
                invoke expect
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.flags]
                    t0 |= defs.NFLG_PAREN
                    mem32[r0 + defs.AstNode.flags] = t0:32
                end
                r0 := s_nid
                goto .ret
            end

            if s_val == defs.TK_IDENT then
                s_ptr = mem64[t0 + defs.Token.ptr]
                s_len:32 = mem32[t0 + defs.Token.len]
                invoke advance

                // Check compile-time layout intrinsics: sizeof(T), alignof(T), offsetof(S, f)
                invoke peek_kind
                if r0 == defs.TK_LPAREN then
                    a0 := s_ptr
                    a1 := s_len
                    addr.near @a2, s_sizeof
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        invoke type_expr
                        mem64[stack + frame.ty_id] = r0
                        a0 = defs.TK_RPAREN
                        addr.near @a1, m_exp_rparen
                        invoke expect
                        a0 = defs.NK_SIZEOF
                        a1 := s_line
                        invoke alloc_node
                        s_nid := r0
                        if s_nid ~= 0 then
                            a0 := s_nid
                            invoke node_ptr
                            t0 = mem64[stack + frame.ty_id]
                            mem32[r0 + defs.AstNode.a] = t0:32
                        end
                        r0 := s_nid
                        goto .ret
                    end

                    a0 := s_ptr
                    a1 := s_len
                    addr.near @a2, s_alignof
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        invoke type_expr
                        mem64[stack + frame.ty_id] = r0
                        a0 = defs.TK_RPAREN
                        addr.near @a1, m_exp_rparen
                        invoke expect
                        a0 = defs.NK_ALIGNOF
                        a1 := s_line
                        invoke alloc_node
                        s_nid := r0
                        if s_nid ~= 0 then
                            a0 := s_nid
                            invoke node_ptr
                            t0 = mem64[stack + frame.ty_id]
                            mem32[r0 + defs.AstNode.a] = t0:32
                        end
                        r0 := s_nid
                        goto .ret
                    end

                    a0 := s_ptr
                    a1 := s_len
                    addr.near @a2, s_offsetof
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        invoke type_expr
                        mem64[stack + frame.ty_id] = r0
                        a0 = defs.TK_COMMA
                        addr.near @a1, m_exp_comma
                        invoke expect
                        invoke cur_tok
                        t0 := r0
                        s_val:32 = mem32[t0 + defs.Token.kind]
                        if s_val == defs.TK_IDENT then
                            s_ptr = mem64[t0 + defs.Token.ptr]
                            s_len:32 = mem32[t0 + defs.Token.len]
                            mem64[stack + frame.fptr] = s_ptr
                            mem64[stack + frame.flen] = s_len
                            invoke advance
                        else
                            a0 := s_line
                            addr.near @a1, m_exp_ident
                            invoke hsys.diag_err
                            t0 = 0
                            mem64[stack + frame.fptr] = t0
                            mem64[stack + frame.flen] = t0
                        end
                        a0 = defs.TK_RPAREN
                        addr.near @a1, m_exp_rparen
                        invoke expect
                        a0 = defs.NK_OFFSETOF
                        a1 := s_line
                        invoke alloc_node
                        s_nid := r0
                        if s_nid ~= 0 then
                            a0 := s_nid
                            invoke node_ptr
                            t0 = mem64[stack + frame.ty_id]
                            mem32[r0 + defs.AstNode.a] = t0:32
                            t0 = mem64[stack + frame.fptr]
                            mem64[r0 + defs.AstNode.ptr] = t0
                            t0 = mem64[stack + frame.flen]
                            mem64[r0 + defs.AstNode.len] = t0
                        end
                        r0 := s_nid
                        goto .ret
                    end
                end

                a0 = defs.NK_IDENT
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem64[r0 + defs.AstNode.ptr] = s_ptr
                    mem64[r0 + defs.AstNode.len] = s_len
                end
                r0 := s_nid
                goto .ret
            end

        .err:
            a0 := s_line
            addr.near @a1, m_exp_expr
            invoke hsys.diag_err
            r0 = 0
        .ret:
        end
        ret
    end

// postfix(lhs: arg0) -> node_id: ret0
postfix:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_lhs @ abi.s0, s_line @ abi.s1, s_nid @ abi.s2, s_head @ abi.s3, s_tail @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argc: u64, fptr: u64, flen: u64), align 16
            s_lhs := a0
            if s_lhs == 0 then
                r0 = 0
                goto .ret
            end
        .loop:
            invoke peek_kind
            if r0 == defs.TK_DOT_STAR then
                invoke peek_line
                s_line := r0
                invoke advance
                a0 = defs.NK_UNARY
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0 = defs.OP_DEREF
                    mem32[r0 + defs.AstNode.op] = t0:32
                    mem32[r0 + defs.AstNode.a] = s_lhs:32
                end
                s_lhs := s_nid
                goto .loop
            end

            if r0 == defs.TK_DOT then
                invoke peek_line
                s_line := r0
                invoke advance
                invoke cur_tok
                t0 := r0
                s_nid:32 = mem32[t0 + defs.Token.kind]
                if s_nid == defs.TK_IDENT then
                    s_head = mem64[t0 + defs.Token.ptr]
                    s_tail:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.fptr] = s_head
                    mem64[stack + frame.flen] = s_tail
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.fptr] = t0
                    mem64[stack + frame.flen] = t0
                end
                a0 = defs.NK_FIELD
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_lhs:32
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                s_lhs := s_nid
                goto .loop
            end

            if r0 == defs.TK_COLON then
                // Method call sugar: recv:method(args...)
                invoke peek_line
                s_line := r0
                invoke advance
                invoke cur_tok
                t0 := r0
                s_nid:32 = mem32[t0 + defs.Token.kind]
                if s_nid == defs.TK_IDENT then
                    s_head = mem64[t0 + defs.Token.ptr]
                    s_tail:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.fptr] = s_head
                    mem64[stack + frame.flen] = s_tail
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.fptr] = t0
                    mem64[stack + frame.flen] = t0
                end
                a0 = defs.TK_LPAREN
                addr.near @a1, m_exp_lparen
                invoke expect
                s_head = 0
                s_tail = 0
                t0 = 0
                mem64[stack + frame.argc] = t0
            .marg_loop:
                invoke peek_kind
                if r0 == defs.TK_RPAREN then
                    goto .marg_done
                end
                if r0 == defs.TK_EOF then
                    goto .marg_done
                end
                a0 = 1
                invoke expr
                s_nid := r0
                if s_nid ~= 0 then
                    if s_head == 0 then
                        s_head := s_nid
                        s_tail := s_nid
                    else
                        a0 := s_tail
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.next] = s_nid:32
                        s_tail := s_nid
                    end
                    t0 = mem64[stack + frame.argc]
                    t0 += 1
                    mem64[stack + frame.argc] = t0
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                    goto .marg_loop
                end
            .marg_done:
                a0 = defs.TK_RPAREN
                addr.near @a1, m_exp_rparen
                invoke expect
                a0 = defs.NK_METHOD_CALL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_lhs:32
                    mem32[r0 + defs.AstNode.b] = s_head:32
                    t0 = mem64[stack + frame.argc]
                    mem32[r0 + defs.AstNode.c] = t0:32
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                s_lhs := s_nid
                goto .loop
            end

            if r0 == defs.TK_LBRACK then
                invoke peek_line
                s_line := r0
                invoke advance
                a0 = 1
                invoke expr
                s_head := r0
                s_tail = 0
                invoke peek_kind
                if r0 == defs.TK_DOT_DOT_LT then
                    invoke advance
                    a0 = 1
                    invoke expr
                    s_tail := r0
                end
                a0 = defs.TK_RBRACK
                addr.near @a1, m_exp_rbrack
                invoke expect
                a0 = defs.NK_INDEX
                if s_tail ~= 0 then
                    a0 = defs.NK_SUBSPAN
                end
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_lhs:32
                    mem32[r0 + defs.AstNode.b] = s_head:32
                    mem32[r0 + defs.AstNode.c] = s_tail:32
                end
                s_lhs := s_nid
                goto .loop
            end

            if r0 == defs.TK_LPAREN then
                invoke peek_line
                s_line := r0
                invoke advance
				a0 = defs.TK_RPAREN
				invoke _expr_list
				s_head := r0
				let amount @ abi.ret1
				mem64[stack + frame.argc] = amount
                a0 = defs.TK_RPAREN
                addr.near @a1, m_exp_rparen
                invoke expect
                a0 = defs.NK_CALL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_lhs:32
                    mem32[r0 + defs.AstNode.b] = s_head:32
                    t0 = mem64[stack + frame.argc]
                    mem32[r0 + defs.AstNode.c] = t0:32
                    if t0 == 2 then
                        a0 := s_lhs
                        invoke node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_IDENT then
                            a1 = mem64[r0 + defs.AstNode.len]
                            a0 = mem64[r0 + defs.AstNode.ptr]
                            addr.near @a2, s_span
                            invoke hsys.streq_cstr
                            if r0 ~= 0 then
                                a0 := s_nid
                                invoke node_ptr
                                t0 = defs.NK_SPAN_CTOR
                                mem32[r0 + defs.AstNode.kind] = t0:32
                                a0 := s_head
                                invoke node_ptr
                                t0:32 = mem32[r0 + defs.AstNode.next]
                                mem64[stack + frame.fptr] = t0
                                t1 = 0
                                mem32[r0 + defs.AstNode.next] = t1:32
                                a0 := s_nid
                                invoke node_ptr
                                mem32[r0 + defs.AstNode.a] = s_head:32
                                t0 = mem64[stack + frame.fptr]
                                mem32[r0 + defs.AstNode.b] = t0:32
                                mem32[r0 + defs.AstNode.d] = s_lhs:32
                                t0 = 0
                                mem32[r0 + defs.AstNode.c] = t0:32
                            end
                        end
                    end
                end
                s_lhs := s_nid
                goto .loop
            end

            r0 := s_lhs
        .ret:
        end
        ret
    end

contract _expr_list
	inputs abi.arg0, state
	outputs abi.ret0, abi.ret1
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_expr_list:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let s_head @ abi.s0, s_tail @ abi.s1, s_nid @ abi.s2, closing @ abi.s3, amount @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			closing := a0
			s_head = 0
			s_tail = 0
			amount = 0
		.arg_loop:
			invoke peek_kind
			if r0 == closing then
				goto .arg_done
			end
			if r0 == defs.TK_EOF then
				goto .arg_done
			end
			a0 = 1
			invoke expr
			s_nid := r0
			if s_nid ~= 0 then
				if s_head == 0 then
					s_head := s_nid
					s_tail := s_nid
				else
					a0 := s_tail
					invoke node_ptr
					mem32[r0 + defs.AstNode.next] = s_nid:32
					s_tail := s_nid
				end
				amount += 1
			end
			invoke peek_kind
			if r0 == defs.TK_COMMA then
				invoke advance
				goto .arg_loop
			end
		.arg_done:
			r0 := s_head
			r1 := amount
		end
		ret
	end

// expr(min_prec: arg0) -> node_id: ret0
expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_min @ abi.s0, s_lhs @ abi.s1, s_line @ abi.s2, s_op @ abi.s3, s_rhs @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(prec: u64, nid: u64), align 16
            s_min := a0
            invoke peek_line
            s_line := r0
            a0 := s_line
            invoke enter_depth
            if r0 == 0 then
                goto .ret_no_leave
            end

            // Prefix unary operators (prec 11)
            s_op = defs.OP_NONE
            invoke peek_kind
            if r0 == defs.TK_MINUS then
                s_op = defs.OP_NEG
            elseif r0 == defs.TK_TILDE then
                s_op = defs.OP_BITNOT
            elseif r0 == defs.TK_AMP then
                s_op = defs.OP_ADDR
            elseif r0 == defs.TK_KW then
                invoke peek_kw
                if r0 == defs.KW_NOT then
                    s_op = defs.OP_NOT
                end
            end

            if s_op ~= defs.OP_NONE then
                invoke advance
                a0 = 11
                invoke expr
                s_rhs := r0
                a0 = defs.NK_UNARY
                a1 := s_line
                invoke alloc_node
                s_lhs := r0
                if s_lhs ~= 0 then
                    a0 := s_lhs
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.op] = s_op:32
                    mem32[r0 + defs.AstNode.a] = s_rhs:32
                end
            else
                invoke primary
                a0 := r0
                invoke postfix
                s_lhs := r0
            end

            if s_lhs == 0 then
                r0 = 0
                goto .ret
            end

            // Infix / cast loop
        .infix_loop:
            // Cast `expr as Type` at prec 10
            invoke peek_kw
            if r0 == defs.KW_AS then
                t0 = 10
                if t0 <u s_min then
                    goto .done
                end
                invoke peek_line
                s_line := r0
                invoke advance
                invoke type_expr
                s_rhs := r0
                a0 = defs.NK_CAST
                a1 := s_line
                invoke alloc_node
                mem64[stack + frame.nid] = r0
                if r0 ~= 0 then
                    a0 := r0
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_lhs:32
                    mem32[r0 + defs.AstNode.b] = s_rhs:32
                end
                s_lhs = mem64[stack + frame.nid]
                goto .infix_loop
            end

            invoke infix_info
            if r0 == 0 then
                goto .done
            end
            if r0 <u s_min then
                goto .done
            end
            mem64[stack + frame.prec] = r0
            s_op := r1
            invoke peek_line
            s_line := r0
            invoke advance

            a0 = mem64[stack + frame.prec]
            a0 += 1
            invoke expr
            s_rhs := r0

            a0 = defs.NK_BINARY
            a1 := s_line
            invoke alloc_node
            mem64[stack + frame.nid] = r0
            if r0 ~= 0 then
                a0 := r0
                invoke node_ptr
                mem32[r0 + defs.AstNode.op] = s_op:32
                mem32[r0 + defs.AstNode.a] = s_lhs:32
                mem32[r0 + defs.AstNode.b] = s_rhs:32
            end
            s_lhs = mem64[stack + frame.nid]
            goto .infix_loop

        .done:
            r0 := s_lhs
        .ret:
            s_lhs := r0
            invoke leave_depth
            r0 := s_lhs
        .ret_no_leave:
        end
        ret
    end

// ---- Statement & Block Parser ----

// Parse leading contextual function contracts; zero means an ordinary statement.
parse_fn_contract:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_op @ abi.s0, s_line @ abi.s1, s_n @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(next: u64), align 16
            s_op = 0
            invoke peek_kind
            if r0 ~= defs.TK_IDENT then
                goto .none
            end
            invoke peek_line
            s_line := r0
            invoke cur_tok
            t0 := r0
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            t1 = mem64[state + defs.State.tok_pos]
            t1 += 1
            t0 = mem64[state + defs.State.tok_cnt]
            if t1 >=u t0 then
                goto .none
            end
            t1 <<= 6
            t0 = mem64[state + defs.State.toks]
            t1 += t0
            mem64[stack + frame.next] = t1
            addr.near @a2, s_stack_max
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_op = defs.FNC_STACK_MAX
            else
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_spills
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    s_op = defs.FNC_SPILLS
                else
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_calls
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        s_op = defs.FNC_CALLS_NONE
                    else
                        invoke cur_tok
                        t0 := r0
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_requires
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            s_op = defs.FNC_REQUIRES
                        else
                            invoke cur_tok
                            t0 := r0
                            a0 = mem64[t0 + defs.Token.ptr]
                            a1:32 = mem32[t0 + defs.Token.len]
                            addr.near @a2, s_ensures
                            invoke hsys.streq_cstr
                            if r0 ~= 0 then
                                s_op = defs.FNC_ENSURES
                            else
                                invoke cur_tok
                                t0 := r0
                                a0 = mem64[t0 + defs.Token.ptr]
                                a1:32 = mem32[t0 + defs.Token.len]
                                addr.near @a2, s_writes
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    s_op = defs.FNC_WRITES
                                else
                                    invoke cur_tok
                                    t0 := r0
                                    a0 = mem64[t0 + defs.Token.ptr]
                                    a1:32 = mem32[t0 + defs.Token.len]
                                    addr.near @a2, s_reads
                                    invoke hsys.streq_cstr
                                    if r0 ~= 0 then
                                        s_op = defs.FNC_READS
                                    else
                                        invoke cur_tok
                                        t0 := r0
                                        a0 = mem64[t0 + defs.Token.ptr]
                                        a1:32 = mem32[t0 + defs.Token.len]
                                        addr.near @a2, s_disjoint
                                        invoke hsys.streq_cstr
                                        if r0 ~= 0 then
                                            s_op = defs.FNC_DISJOINT
                                        else
                                            invoke cur_tok
                                            t0 := r0
                                            a0 = mem64[t0 + defs.Token.ptr]
                                            a1:32 = mem32[t0 + defs.Token.len]
                                            addr.near @a2, s_allocations
                                            invoke hsys.streq_cstr
                                            if r0 ~= 0 then
                                                s_op = defs.FNC_ALLOCS_NONE
                                            else
                                                invoke cur_tok
                                                t0 := r0
                                                a0 = mem64[t0 + defs.Token.ptr]
                                                a1:32 = mem32[t0 + defs.Token.len]
                                                addr.near @a2, s_syscalls
                                                invoke hsys.streq_cstr
                                                if r0 ~= 0 then
                                                    s_op = defs.FNC_SYSCALLS_NONE
                                                else
                                                    invoke cur_tok
                                                    t0 := r0
                                                    a0 = mem64[t0 + defs.Token.ptr]
                                                    a1:32 = mem32[t0 + defs.Token.len]
                                                    addr.near @a2, s_trusted
                                                    invoke hsys.streq_cstr
                                                    if r0 ~= 0 then
                                                        s_op = defs.FNC_TRUSTED
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
			if s_op == 0 then
				t1 = mem64[stack + frame.next]
				t0 = mem32[t1 + defs.Token.kind]
				if t0 ~= defs.TK_IDENT then
					goto .none
				end
				invoke cur_tok
				t0 := r0
				a0 = mem64[t0 + defs.Token.ptr]
				a1 = mem32[t0 + defs.Token.len]
				addr.near @a2, s_secret
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					s_op = defs.FNC_SECRET
				else
					invoke cur_tok
					t0 := r0
					a0 = mem64[t0 + defs.Token.ptr]
					a1 = mem32[t0 + defs.Token.len]
					addr.near @a2, s_secret_mem
					invoke hsys.streq_cstr
					if r0 == 0 then
						goto .none
					end
					s_op = defs.FNC_SECRET_MEM
				end
			end
            t1 = mem64[stack + frame.next]
            t0:32 = mem32[t1 + defs.Token.kind]
            if s_op <=u defs.FNC_SPILLS then
                if t0 == defs.TK_MINUS then
                    goto .budget_minus
                end
                if t0 ~= defs.TK_INT then
                    goto .none
                end
            .budget_minus:
            elseif s_op == defs.FNC_CALLS_NONE then
                goto .chk_none
            elseif s_op == defs.FNC_ALLOCS_NONE then
                goto .chk_none
            elseif s_op == defs.FNC_SYSCALLS_NONE then
            .chk_none:
                if t0 ~= defs.TK_IDENT then
                    goto .none
                end
                a0 = mem64[t1 + defs.Token.ptr]
                a1:32 = mem32[t1 + defs.Token.len]
                addr.near @a2, s_none
                invoke hsys.streq_cstr
                if r0 == 0 then
                    goto .none
                end
            elseif s_op == defs.FNC_TRUSTED then
                if t0 == defs.TK_EQ then
                    goto .none
                end
                if t0 == defs.TK_LPAREN then
                    goto .none
                end
                if t0 == defs.TK_DOT then
                    goto .none
                end
                if t0 == defs.TK_DOT_STAR then
                    goto .none
                end
                if t0 == defs.TK_LBRACK then
                    goto .none
                end
                if t0 == defs.TK_COLON then
                    goto .none
                end
                if t0 == defs.TK_SLASH_EQ then
                    goto .none
                end
                if t0 >=u defs.TK_PLUS_EQ then
                    if t0 <=u defs.TK_SHR_EQ then
                        goto .none
                    end
                end
            else
                if t0 == defs.TK_EQ then
                    goto .none
                end
                if t0 == defs.TK_EOF then
                    goto .none
                end
                if t0 == defs.TK_COLON then
                    goto .none
                end
                if t0 == defs.TK_SLASH_EQ then
                    goto .none
                end
                if t0 >=u defs.TK_PLUS_EQ then
                    if t0 <=u defs.TK_SHR_EQ then
                        goto .none
                    end
                end
            end
            invoke advance
            a0 = defs.NK_FN_CONTRACT
            a1 := s_line
            invoke alloc_node
            s_n := r0
            if s_n == 0 then
                goto .none
            end
            a0 := s_n
            invoke node_ptr
            mem32[r0 + defs.AstNode.op] = s_op:32
            if s_op <=u defs.FNC_SPILLS then
                invoke peek_kind
                if r0 == defs.TK_MINUS then
                    invoke advance
                    a0 := s_n
                    invoke node_ptr
                    movi @t0, defs.NFLG_PAREN
                    mem32[r0 + defs.AstNode.flags] = t0:32
                    invoke peek_kind
                    if r0 ~= defs.TK_INT then
                        a0 := s_line
                        addr.near @a1, m_contract
                        invoke hsys.diag_err
                        r0 := s_n
                        goto .ret
                    end
                end
                invoke cur_tok
                t0 = mem64[r0 + defs.Token.val]
                mem64[stack + frame.next] = t0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem64[r0 + defs.AstNode.val] = t0
                invoke advance
            elseif s_op == defs.FNC_CALLS_NONE then
                invoke advance
            elseif s_op == defs.FNC_ALLOCS_NONE then
                invoke advance
            elseif s_op == defs.FNC_SYSCALLS_NONE then
                invoke advance
            elseif s_op == defs.FNC_TRUSTED then
                // Standalone `trusted` clause; already advanced past keyword.
			elseif s_op == defs.FNC_SECRET then
				goto .secret_list
			elseif s_op == defs.FNC_SECRET_MEM then
			.secret_list:
				s_line := r0
				s_line += defs.AstNode.a
			.secret_name:
				invoke peek_kind
				if r0 ~= defs.TK_IDENT then
					invoke peek_line
					a0 := r0
					addr.near @a1, m_exp_ident
					invoke hsys.diag_err
					goto .secret_done
				end
				invoke peek_line
				a1 := r0
				a0 = defs.NK_IDENT
				invoke alloc_node
				if r0 == 0 then
					goto .none
				end
				mem32[s_line] = r0:32
				a0 := r0
				invoke node_ptr
				s_line := r0
				invoke cur_tok
				t0 = mem64[r0 + defs.Token.ptr]
				mem64[s_line + defs.AstNode.ptr] = t0
				t0 = mem32[r0 + defs.Token.len]
				mem64[s_line + defs.AstNode.len] = t0
				s_line += defs.AstNode.next
				invoke advance
				invoke peek_kind
				if r0 == defs.TK_COMMA then
					invoke advance
					goto .secret_name
				end
			.secret_done:
            elseif s_op == defs.FNC_DISJOINT then
                a0 = 1
                invoke expr
                mem64[stack + frame.next] = r0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem32[r0 + defs.AstNode.a] = t0:32
                a0 = defs.TK_COMMA
                addr.near @a1, m_exp_comma
                invoke expect
                a0 = 1
                invoke expr
                mem64[stack + frame.next] = r0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem32[r0 + defs.AstNode.b] = t0:32
                a0 = defs.TK_COMMA
                addr.near @a1, m_exp_comma
                invoke expect
                a0 = 1
                invoke expr
                mem64[stack + frame.next] = r0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem32[r0 + defs.AstNode.c] = t0:32
                a0 = defs.TK_COMMA
                addr.near @a1, m_exp_comma
                invoke expect
                a0 = 1
                invoke expr
                mem64[stack + frame.next] = r0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem32[r0 + defs.AstNode.d] = t0:32
            elseif s_op == defs.FNC_READS then
                goto .parse_rw
            elseif s_op == defs.FNC_WRITES then
            .parse_rw:
                a0 = 1
                invoke expr
                mem64[stack + frame.next] = r0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem32[r0 + defs.AstNode.a] = t0:32
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                    a0 = 1
                    invoke expr
                    mem64[stack + frame.next] = r0
                    a0 := s_n
                    invoke node_ptr
                    t0 = mem64[stack + frame.next]
                    mem32[r0 + defs.AstNode.b] = t0:32
                end
            else
                a0 = 1
                invoke expr
                mem64[stack + frame.next] = r0
                a0 := s_n
                invoke node_ptr
                t0 = mem64[stack + frame.next]
                mem32[r0 + defs.AstNode.a] = t0:32
            end
            r0 := s_n
            goto .ret
        .none:
            r0 = 0
        .ret:
        end
        ret
    end

// block() -> block_id: ret0
block:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_blk @ abi.s0, s_head @ abi.s1, s_tail @ abi.s2, s_st @ abi.s3, s_pos @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(contracts: u64), align 16
            mem64[stack + frame.contracts] = a0
            invoke peek_line
            a1 := r0
            a0 = defs.NK_BLOCK
            invoke alloc_node
            s_blk := r0
            s_head = 0
            s_tail = 0

        .loop:
            invoke skip_semis
            invoke peek_kind
            if r0 == defs.TK_EOF then
                goto .done
            end
            invoke peek_kw
            if r0 == defs.KW_END then
                goto .done
            end
            if r0 == defs.KW_ELSE then
                goto .done
            end
            if r0 == defs.KW_ELSEIF then
                goto .done
            end
            if r0 == defs.KW_WHEN then
                goto .done
            end

            s_pos = mem64[state + defs.State.tok_pos]
            s_st = 0
            t0 = mem64[stack + frame.contracts]
            if t0 ~= 0 then
                invoke parse_fn_contract
                s_st := r0
                if s_st ~= 0 then
                    goto .append
                end
                t0 = 0
                mem64[stack + frame.contracts] = t0
            end
            invoke stmt
            s_st := r0
        .append:
            if s_st ~= 0 then
                if s_head == 0 then
                    s_head := s_st
                    s_tail := s_st
                else
                    a0 := s_tail
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.next] = s_st:32
                    s_tail := s_st
                end
            end
            t0 = mem64[state + defs.State.tok_pos]
            if t0 == s_pos then
                invoke advance
            end
            goto .loop

        .done:
            if s_blk ~= 0 then
                a0 := s_blk
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_head:32
            end
            r0 := s_blk
        end
        ret
    end

// if_stmt(expect_end: arg0, line: arg1) -> if_node_id: ret0
if_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_head @ abi.s0, s_prev @ abi.s1, s_cond @ abi.s2, s_then @ abi.s3, s_cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exp_end: u64, line: u64), align 16
            mem64[stack + frame.exp_end] = a0
            mem64[stack + frame.line] = a1
            s_head = 0
            s_prev = 0

        .branch:
            invoke advance                      // consume 'if' or 'elseif'
            a0 = 1
            invoke expr
            s_cond := r0
            a0 = defs.KW_THEN
            addr.near @a1, m_exp_then
            invoke expect_kw
            a0 = 0
            invoke block
            s_then := r0

            a0 = defs.NK_IF
            a1 = mem64[stack + frame.line]
            invoke alloc_node
            s_cur := r0
            if s_cur ~= 0 then
                a0 := s_cur
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_cond:32
                mem32[r0 + defs.AstNode.b] = s_then:32
            end
            if s_head == 0 then
                s_head := s_cur
            elseif s_prev ~= 0 then
                a0 := s_prev
                invoke node_ptr
                mem32[r0 + defs.AstNode.c] = s_cur:32
            end
            s_prev := s_cur

            invoke peek_kw
            if r0 == defs.KW_ELSEIF then
                invoke peek_line
                mem64[stack + frame.line] = r0
                goto .branch
            elseif r0 == defs.KW_ELSE then
                invoke advance
                a0 = 0
            invoke block
                s_cur := r0
                if s_prev ~= 0 then
                    a0 := s_prev
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.c] = s_cur:32
                end
            end

            t0 = mem64[stack + frame.exp_end]
            if t0 ~= 0 then
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
            end
            r0 := s_head
        end
        ret
    end

// const_if_stmt(expect_end: arg0, line: arg1) -> const_if_id: ret0
const_if_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_head @ abi.s0, s_prev @ abi.s1, s_cond @ abi.s2, s_then @ abi.s3, s_cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exp_end: u64, line: u64), align 16
            mem64[stack + frame.exp_end] = a0
            mem64[stack + frame.line] = a1
            s_head = 0
            s_prev = 0

        .branch:
            invoke advance                      // consume 'if' or 'elseif'
            a0 = 1
            invoke expr
            s_cond := r0
            a0 = defs.KW_THEN
            addr.near @a1, m_exp_then
            invoke expect_kw
            a0 = 0
            invoke block
            s_then := r0

            a0 = defs.NK_CONST_IF
            a1 = mem64[stack + frame.line]
            invoke alloc_node
            s_cur := r0
            if s_cur ~= 0 then
                a0 := s_cur
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_cond:32
                mem32[r0 + defs.AstNode.b] = s_then:32
            end
            if s_head == 0 then
                s_head := s_cur
            elseif s_prev ~= 0 then
                a0 := s_prev
                invoke node_ptr
                mem32[r0 + defs.AstNode.c] = s_cur:32
            end
            s_prev := s_cur

            invoke peek_kw
            if r0 == defs.KW_ELSEIF then
                invoke peek_line
                mem64[stack + frame.line] = r0
                goto .branch
            elseif r0 == defs.KW_ELSE then
                invoke advance
                a0 = 0
            invoke block
                s_cur := r0
                if s_prev ~= 0 then
                    a0 := s_prev
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.c] = s_cur:32
                end
            end

            t0 = mem64[stack + frame.exp_end]
            if t0 ~= 0 then
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
            end
            r0 := s_head
        end
        ret
    end

// const_if_top(expect_end: arg0, line: arg1) -> const_if_id: ret0
const_if_top:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_head @ abi.s0, s_prev @ abi.s1, s_cond @ abi.s2, s_then @ abi.s3, s_cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(exp_end: u64, line: u64, tail: u64, decl: u64, pos: u64), align 16
            mem64[stack + frame.exp_end] = a0
            mem64[stack + frame.line] = a1
            a0 := a1
            invoke enter_depth
            if r0 == 0 then
                goto .ret
            end
            s_head = 0
            s_prev = 0

        .branch:
            invoke advance                      // consume 'if' or 'elseif'
            a0 = 1
            invoke expr
            s_cond := r0
            a0 = defs.KW_THEN
            addr.near @a1, m_exp_then
            invoke expect_kw

            // Parse then decl list
            s_then = 0
            t0 = 0
            mem64[stack + frame.tail] = t0
        .then_lp:
            invoke skip_semis
            invoke peek_kind
            if r0 == defs.TK_EOF then
                goto .then_dn
            end
            invoke peek_kw
            if r0 == defs.KW_END then
                goto .then_dn
            end
            if r0 == defs.KW_ELSE then
                goto .then_dn
            end
            if r0 == defs.KW_ELSEIF then
                goto .then_dn
            end
            t0 = mem64[state + defs.State.tok_pos]
            mem64[stack + frame.pos] = t0
            invoke top_decl
            mem64[stack + frame.decl] = r0
            if r0 ~= 0 then
                if s_then == 0 then
                    s_then := r0
                    mem64[stack + frame.tail] = r0
                else
                    a0 = mem64[stack + frame.tail]
                    invoke node_ptr
                    t0 = mem64[stack + frame.decl]
                    mem32[r0 + defs.AstNode.next] = t0:32
                    mem64[stack + frame.tail] = t0
                end
            end
            t0 = mem64[state + defs.State.tok_pos]
            t1 = mem64[stack + frame.pos]
            if t0 == t1 then
                invoke advance
            end
            goto .then_lp
        .then_dn:

            a0 = defs.NK_CONST_IF
            a1 = mem64[stack + frame.line]
            invoke alloc_node
            s_cur := r0
            if s_cur ~= 0 then
                a0 := s_cur
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_cond:32
                mem32[r0 + defs.AstNode.b] = s_then:32
                t0 = defs.NFLG_TOP_CONST_IF
                mem32[r0 + defs.AstNode.flags] = t0:32
            end
            if s_head == 0 then
                s_head := s_cur
            elseif s_prev ~= 0 then
                a0 := s_prev
                invoke node_ptr
                mem32[r0 + defs.AstNode.c] = s_cur:32
            end
            s_prev := s_cur

            invoke peek_kw
            if r0 == defs.KW_ELSEIF then
                invoke peek_line
                mem64[stack + frame.line] = r0
                goto .branch
            elseif r0 == defs.KW_ELSE then
                invoke advance
                s_cur = 0
                t0 = 0
                mem64[stack + frame.tail] = t0
            .else_lp:
                invoke skip_semis
                invoke peek_kind
                if r0 == defs.TK_EOF then
                    goto .else_dn
                end
                invoke peek_kw
                if r0 == defs.KW_END then
                    goto .else_dn
                end
                t0 = mem64[state + defs.State.tok_pos]
                mem64[stack + frame.pos] = t0
                invoke top_decl
                mem64[stack + frame.decl] = r0
                if r0 ~= 0 then
                    if s_cur == 0 then
                        s_cur := r0
                        mem64[stack + frame.tail] = r0
                    else
                        a0 = mem64[stack + frame.tail]
                        invoke node_ptr
                        t0 = mem64[stack + frame.decl]
                        mem32[r0 + defs.AstNode.next] = t0:32
                        mem64[stack + frame.tail] = t0
                    end
                end
                t0 = mem64[state + defs.State.tok_pos]
                t1 = mem64[stack + frame.pos]
                if t0 == t1 then
                    invoke advance
                end
                goto .else_lp
            .else_dn:
                if s_prev ~= 0 then
                    a0 := s_prev
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.c] = s_cur:32
                end
            end

            t0 = mem64[stack + frame.exp_end]
            if t0 ~= 0 then
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
            end
            invoke leave_depth
            r0 := s_head
        .ret:
        end
        ret
    end

// stmt() -> stmt_id: ret0
stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_a @ abi.s1, s_b @ abi.s2, s_c @ abi.s3, s_nid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ptr: u64, len: u64, flags: u64, ptr2: u64, len2: u64, ty2: u64), align 16
            invoke peek_line
            s_line := r0
            a0 := s_line
            invoke enter_depth
            if r0 == 0 then
                goto .ret_no_leave
            end

            t0 = 0
            mem64[stack + frame.flags] = t0
            invoke peek_kind
            if r0 == defs.TK_IDENT then
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_reg_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t1 = mem64[state + defs.State.tok_cnt]
                    t0 += 1
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_KW then
                            t1 = mem32[t0 + defs.Token.sub]
                            if t1 == defs.KW_LOCAL then
                                invoke advance
                                movi @t0, defs.NFLG_REG_LOCAL
                                mem64[stack + frame.flags] = t0
                            end
                        end
                    end
                end
            end
            invoke peek_kw

            // [reg] local <name> [: <Type>] [= <expr>]
            if r0 == defs.KW_LOCAL then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                s_a = 0
                s_b = 0
                invoke peek_kind
                if r0 == defs.TK_COLON then
                    invoke advance
                    invoke type_expr
                    s_a := r0
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    // 2-value destructuring: local a [: T1], b [: T2] = call(...)
                    t0 = mem64[stack + frame.flags]
                    movi @t1, defs.NFLG_REG_LOCAL
                    t0 &= t1
                    if t0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_reg_pair
                        invoke hsys.diag_err
                    end
                    invoke advance
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        t1 = mem64[t0 + defs.Token.ptr]
                        mem64[stack + frame.ptr2] = t1
                        t1:32 = mem32[t0 + defs.Token.len]
                        mem64[stack + frame.len2] = t1
                        invoke advance
                    else
                        a0 := s_line
                        addr.near @a1, m_exp_ident
                        invoke hsys.diag_err
                        t0 = 0
                        mem64[stack + frame.ptr2] = t0
                        mem64[stack + frame.len2] = t0
                    end
                    t0 = 0
                    mem64[stack + frame.ty2] = t0
                    invoke peek_kind
                    if r0 == defs.TK_COLON then
                        invoke advance
                        invoke type_expr
                        mem64[stack + frame.ty2] = r0
                    end
                    a0 = defs.TK_EQ
                    addr.near @a1, m_exp_eq
                    invoke expect
                    a0 = 1
                    invoke expr
                    s_b := r0
                    // Allocate child NK_LOCAL node for binding 2
                    a0 = defs.NK_LOCAL
                    a1 := s_line
                    invoke alloc_node
                    s_c := r0
                    if s_c ~= 0 then
                        a0 := s_c
                        invoke node_ptr
                        t0 = mem64[stack + frame.ty2]
                        mem32[r0 + defs.AstNode.a] = t0:32
                        t0 = defs.NFLG_HAS_INIT
                        mem32[r0 + defs.AstNode.flags] = t0:32
                        t0 = mem64[stack + frame.ptr2]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t0 = mem64[stack + frame.len2]
                        mem64[r0 + defs.AstNode.len] = t0
                    end
                    a0 = defs.NK_LOCAL2
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.a] = s_a:32
                        mem32[r0 + defs.AstNode.b] = s_b:32
                        mem32[r0 + defs.AstNode.c] = s_c:32
                        t0 = defs.NFLG_HAS_INIT
                        mem32[r0 + defs.AstNode.flags] = t0:32
                        t0 = mem64[stack + frame.ptr]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t0 = mem64[stack + frame.len]
                        mem64[r0 + defs.AstNode.len] = t0
                    end
                    r0 := s_nid
                    goto .ret
                end
                invoke peek_kind
                if r0 == defs.TK_EQ then
                    invoke advance
                    a0 = 1
                    invoke expr
                    s_b := r0
                    t0 = mem64[stack + frame.flags]
                    t0 |= defs.NFLG_HAS_INIT
                    mem64[stack + frame.flags] = t0
                end
                a0 = defs.NK_LOCAL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                    t0 = mem64[stack + frame.flags]
                    mem32[r0 + defs.AstNode.flags] = t0:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // if <cond> then <block> { elseif ... } [ else <block> ] end
            if r0 == defs.KW_IF then
                a0 = 1
                a1 := s_line
                invoke if_stmt
                goto .ret
            end

            // while <cond> do <block> end
            if r0 == defs.KW_WHILE then
                invoke advance
                a0 = 1
                invoke expr
                s_a := r0
                a0 = defs.KW_DO
                addr.near @a1, m_exp_do
                invoke expect_kw
                a0 = 0
            invoke block
                s_b := r0
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                a0 = defs.NK_WHILE
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                end
                r0 := s_nid
                goto .ret
            end

            // for <name> in <lo> ..< <hi> do <block> end
            if r0 == defs.KW_FOR then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                a0 = defs.KW_IN
                addr.near @a1, m_exp_in
                invoke expect_kw
                a0 = 1
                invoke expr
                s_a := r0
                a0 = defs.TK_DOT_DOT_LT
                addr.near @a1, m_exp_ddlt
                invoke expect
                a0 = 1
                invoke expr
                s_b := r0
                a0 = defs.KW_DO
                addr.near @a1, m_exp_do
                invoke expect_kw
                a0 = 0
            invoke block
                s_c := r0
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                a0 = defs.NK_FOR_RANGE
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                    mem32[r0 + defs.AstNode.c] = s_c:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // break
            if r0 == defs.KW_BREAK then
                invoke advance
                a0 = defs.NK_BREAK
                a1 := s_line
                invoke alloc_node
                goto .ret
            end

            // continue
            if r0 == defs.KW_CONTINUE then
                invoke advance
                a0 = defs.NK_CONTINUE
                a1 := s_line
                invoke alloc_node
                goto .ret
            end

            // return [<expr1> [, <expr2>]]
            if r0 == defs.KW_RETURN then
                invoke advance
                s_a = 0
                s_b = 0
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_EOF then
                    goto .ret_make
                end
                if t1 == defs.TK_SEMI then
                    goto .ret_make
                end
                t1:32 = mem32[t0 + defs.Token.flags]
                t1 &= defs.TFLG_NEWLINE
                if t1 ~= 0 then
                    goto .ret_make
                end
                invoke peek_kw
                if r0 == defs.KW_END then
                    goto .ret_make
                end
                if r0 == defs.KW_ELSE then
                    goto .ret_make
                end
                if r0 == defs.KW_ELSEIF then
                    goto .ret_make
                end
                if r0 == defs.KW_WHEN then
                    goto .ret_make
                end
                a0 = 1
                invoke expr
                s_a := r0
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                    a0 = 1
                    invoke expr
                    s_b := r0
                end
            .ret_make:
                a0 = defs.NK_RETURN
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                end
                r0 := s_nid
                goto .ret
            end

            // match <expr> (when <expr>, ... then <block>)* [else <block>] end
            if r0 == defs.KW_MATCH then
                invoke advance
                a0 = 1
                invoke expr
                s_a := r0                       // selector expr
                s_b = 0                         // arm head
                s_c = 0                         // else block
                t0 = 0
                mem64[stack + frame.ptr] = t0   // arm tail
            .when_loop:
                invoke skip_semis
                invoke peek_kw
                if r0 ~= defs.KW_WHEN then
                    goto .when_done
                end
                invoke peek_line
                mem64[stack + frame.flags] = r0 // arm line
                invoke advance
                t0 = 0
                mem64[stack + frame.ptr2] = t0  // label head
                mem64[stack + frame.len2] = t0  // label tail
            .lbl_loop:
                a0 = 1
                invoke expr
                s_nid := r0
                if s_nid ~= 0 then
                    t0 = mem64[stack + frame.ptr2]
                    if t0 == 0 then
                        mem64[stack + frame.ptr2] = s_nid
                        mem64[stack + frame.len2] = s_nid
                    else
                        a0 = mem64[stack + frame.len2]
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.next] = s_nid:32
                        mem64[stack + frame.len2] = s_nid
                    end
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                    goto .lbl_loop
                end
                a0 = defs.KW_THEN
                addr.near @a1, m_exp_then
                invoke expect_kw
                a0 = 0
            invoke block
                mem64[stack + frame.ty2] = r0   // arm body
                a0 = defs.NK_WHEN_ARM
                a1 = mem64[stack + frame.flags]
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0 = mem64[stack + frame.ptr2]
                    mem32[r0 + defs.AstNode.a] = t0:32
                    t0 = mem64[stack + frame.ty2]
                    mem32[r0 + defs.AstNode.b] = t0:32
                    if s_b == 0 then
                        s_b := s_nid
                        mem64[stack + frame.ptr] = s_nid
                    else
                        a0 = mem64[stack + frame.ptr]
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.next] = s_nid:32
                        mem64[stack + frame.ptr] = s_nid
                    end
                end
                goto .when_loop
            .when_done:
                invoke peek_kw
                if r0 == defs.KW_ELSE then
                    invoke advance
                    a0 = 0
            invoke block
                    s_c := r0
                end
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                a0 = defs.NK_MATCH
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                    mem32[r0 + defs.AstNode.c] = s_c:32
                end
                r0 := s_nid
                goto .ret
            end

            // const assert(<expr>) | const if <expr> then ... end | const for <ident> in <lo> ..< <hi> do ... end
            if r0 == defs.KW_CONST then
                invoke advance
                invoke peek_kw
                if r0 == defs.KW_IF then
                    a0 = 1
                    a1 := s_line
                    invoke const_if_stmt
                    goto .ret
                end
                if r0 == defs.KW_FOR then
                    invoke advance
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        t1 = mem64[t0 + defs.Token.ptr]
                        mem64[stack + frame.ptr] = t1
                        t1:32 = mem32[t0 + defs.Token.len]
                        mem64[stack + frame.len] = t1
                        invoke advance
                    else
                        a0 := s_line
                        addr.near @a1, m_exp_ident
                        invoke hsys.diag_err
                        t0 = 0
                        mem64[stack + frame.ptr] = t0
                        mem64[stack + frame.len] = t0
                    end
                    a0 = defs.KW_IN
                    addr.near @a1, m_exp_in
                    invoke expect_kw
                    a0 = 1
                    invoke expr
                    s_a := r0
                    a0 = defs.TK_DOT_DOT_LT
                    addr.near @a1, m_exp_ddlt
                    invoke expect
                    a0 = 1
                    invoke expr
                    s_b := r0
                    a0 = defs.KW_DO
                    addr.near @a1, m_exp_do
                    invoke expect_kw
                    a0 = 0
            invoke block
                    s_c := r0
                    a0 = defs.KW_END
                    addr.near @a1, m_exp_end
                    invoke expect_kw
                    a0 = defs.NK_CONST_FOR
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.a] = s_a:32
                        mem32[r0 + defs.AstNode.b] = s_b:32
                        mem32[r0 + defs.AstNode.c] = s_c:32
                        t0 = mem64[stack + frame.ptr]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t0 = mem64[stack + frame.len]
                        mem64[r0 + defs.AstNode.len] = t0
                    end
                    r0 := s_nid
                    goto .ret
                end
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_assert
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        a0 = defs.TK_LPAREN
                        addr.near @a1, m_exp_lparen
                        invoke expect
                        a0 = 1
                        invoke expr
                        s_a := r0
                        a0 = defs.TK_RPAREN
                        addr.near @a1, m_exp_rparen
                        invoke expect
                        a0 = defs.NK_CONST_ASSERT
                        a1 := s_line
                        invoke alloc_node
                        s_nid := r0
                        if s_nid ~= 0 then
                            a0 := s_nid
                            invoke node_ptr
                            mem32[r0 + defs.AstNode.a] = s_a:32
                        end
                        r0 := s_nid
                        goto .ret
                    end
                end
                a0 := s_line
                addr.near @a1, m_exp_assert
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end

            // asm [=[ ... ]=]  |  asm portable (in(...), out(...), clobber(...)) [=[ ... ]=]
            if r0 == defs.KW_ASM then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_portable
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        a0 := s_line
                        a1 = 0
                        invoke parse_asm_portable
                        goto .ret
                    end
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    invoke asm_target_name
                    if r0 ~= 0 then
                        a1 := r0
                        invoke advance
                        a0 := s_line
                        invoke parse_asm_portable
                        goto .ret
                    end
                end
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_RAW then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_raw
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                a0 = defs.NK_RAW_ASM
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // Contextual: defer <stmt>  |  defer do ... end
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_defer_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    // Ensure next token does not start an assignment/call/field/index on a variable named `defer`
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 1
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_EQ then
                            goto .not_defer
                        end
                        if t1 == defs.TK_LPAREN then
                            goto .not_defer
                        end
                        if t1 == defs.TK_DOT then
                            goto .not_defer
                        end
                        if t1 == defs.TK_DOT_STAR then
                            goto .not_defer
                        end
                        if t1 == defs.TK_LBRACK then
                            goto .not_defer
                        end
                        if t1 == defs.TK_COLON then
                            goto .not_defer
                        end
                        if t1 == defs.TK_SLASH_EQ then
                            goto .not_defer
                        end
                        if t1 >=u defs.TK_PLUS_EQ then
                            if t1 <=u defs.TK_SHR_EQ then
                                goto .not_defer
                            end
                        end
                    end
                    invoke advance
                    invoke peek_kw
                    if r0 == defs.KW_DO then
                        invoke advance
                        a0 = 0
            invoke block
                        s_a := r0
                        a0 = defs.KW_END
                        addr.near @a1, m_exp_end
                        invoke expect_kw
                    else
                        invoke stmt
                        s_a := r0
                    end
                    a0 = defs.NK_DEFER
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.a] = s_a:32
                    end
                    r0 := s_nid
                    goto .ret
                end
            end
        .not_defer:
            // Contextual loop/proof annotations: invariant <expr>, decreases <expr>, assume <expr>
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                s_c = 0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_invariant
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    s_c = defs.FNC_INVARIANT
                else
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_decreases
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        s_c = defs.FNC_DECREASES
                    else
                        invoke cur_tok
                        t0 := r0
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_assume
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            s_c = defs.FNC_ASSUME
                        end
                    end
                end
                if s_c ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 1
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_EQ then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_LPAREN then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_EOF then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_SEMI then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_DOT then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_DOT_STAR then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_LBRACK then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_COLON then
                            goto .not_prove_stmt
                        end
                        if t1 == defs.TK_SLASH_EQ then
                            goto .not_prove_stmt
                        end
                        if t1 >=u defs.TK_PLUS_EQ then
                            if t1 <=u defs.TK_SHR_EQ then
                                goto .not_prove_stmt
                            end
                        end
                    else
                        goto .not_prove_stmt
                    end
                    invoke advance
                    a0 = 1
                    invoke expr
                    s_a := r0
                    a0 = defs.NK_FN_CONTRACT
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.op] = s_c:32
                        mem32[r0 + defs.AstNode.a] = s_a:32
                    end
                    r0 := s_nid
                    goto .ret
                end
            end
        .not_prove_stmt:

            // Expression statement or assignment
            a0 = 1
            invoke expr
            s_a := r0
            if s_a == 0 then
                invoke advance
                r0 = 0
                goto .ret
            end

            invoke peek_kind
            s_c := r0
            if s_c == defs.TK_EQ then
                goto .do_assign
            end
            if s_c == defs.TK_SLASH_EQ then
                goto .do_assign
            end
            if s_c >=u defs.TK_PLUS_EQ then
                if s_c <=u defs.TK_SHR_EQ then
                    goto .do_assign
                end
            end

            a0 = defs.NK_EXPR_STMT
            a1 := s_line
            invoke alloc_node
            s_nid := r0
            if s_nid ~= 0 then
                a0 := s_nid
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_a:32
            end
            r0 := s_nid
            goto .ret

        .do_assign:
            invoke advance
            a0 = 1
            invoke expr
            s_b := r0
            a0 = defs.NK_ASSIGN
            a1 := s_line
            invoke alloc_node
            s_nid := r0
            if s_nid ~= 0 then
                a0 := s_nid
                invoke node_ptr
                mem32[r0 + defs.AstNode.op] = s_c:32
                mem32[r0 + defs.AstNode.a] = s_a:32
                mem32[r0 + defs.AstNode.b] = s_b:32
            end
            r0 := s_nid

        .ret:
            s_nid := r0
            invoke leave_depth
            r0 := s_nid
        .ret_no_leave:
        end
        ret
    end

// Imported bodies discarded by the parser cannot be inlined. Frame the
// retained source slices by length, keeping locations after each omission.
contract _omit_body
	inputs state, abi.arg0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_omit_body:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let start @ abi.s0, length @ abi.s1, last @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			t0 = mem64[state + defs.State.tok_pos]
			if t0 <=u a0 then
				goto .done
			end
			t1 = mem64[state + defs.State.toks]
			a0 <<= 6
			a0 += t1
			t0 -= 1
			t0 <<= 6
			last := t1
			last += t0
			t0:32 = mem32[last + defs.Token.sub]
			if t0 ~= defs.KW_END then
				goto .done
			end
			t0 = mem64[state + defs.State.graph]
			start = mem64[t0 + defs.Graph.surface_start]
			length = mem64[a0 + defs.Token.ptr]
			t1 = mem64[last + defs.Token.ptr]
			if length <u start then
				goto .done
			end
			if length >u t1 then
				goto .done
			end
			mem64[t0 + defs.Graph.surface_start] = t1
			length -= start
			a0 := length
			invoke hsys.out_u64
			a0 = ':'
			invoke hsys.out_ch
			a0 := start
			a1 := length
			invoke hsys.out_bytes
			a0 := last
			a0 += defs.Token.line
			a1 = 8
			invoke hsys.out_bytes
		.done:
		end
		ret
	end

// ---- Top-Level Declaration Parsers ----

// Only accept naming exceptions immediately after the declaration's final token.
contract _name_exceptions
	inputs state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_name_exceptions:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let cur @ abi.t0, limit @ abi.t1, ch_v @ abi.arg3
		let start @ abi.s0, length @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			cur = mem64[state + defs.State.tok_pos]
			if cur == 0 then
				goto .none
			end
			cur -= 1
			cur <<= 6
			limit = mem64[state + defs.State.toks]
			cur += limit
			start = mem64[cur + defs.Token.ptr]
			ch_v = mem32[cur + defs.Token.len]
			start += ch_v
			limit = mem64[state + defs.State.src_ptr]
			if start <u limit then
				goto .none
			end
			ch_v = mem64[state + defs.State.src_len]
			limit += ch_v
			while start <u limit do
				ch_v = mem8[start]
				if ch_v == '/' then
					break
				end
				if ch_v ~= ' ' then
					if ch_v ~= 9 then
						goto .none
					end
				end
				start += 1
			end
			cur = start
			while cur <u limit do
				ch_v = mem8[cur]
				if ch_v == 10 then
					break
				end
				if ch_v == 13 then
					break
				end
				cur += 1
			end
			length = cur
			length -= start
			a0 = start
			a1 = length
			addr.near @a2, keep_prefix
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				movi @r0, defs.NFLG_KEEP_PREFIX
				goto .done
			end
			a0 = start
			a1 = length
			addr.near @a2, keep_c_name
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				movi @r0, defs.NFLG_KEEP_C_NAME
				goto .done
			end
			a0 = start
			a1 = length
			addr.near @a2, keep_both
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				movi @r0, defs.NFLG_KEEP_PREFIX | defs.NFLG_KEEP_C_NAME
				goto .done
			end
		.none:
			r0 = 0
		.done:
		end
		ret
	end

// func_decl(flags: arg0, line: arg1) -> func_id: ret0
func_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_flags @ abi.s0, s_line @ abi.s1, s_phead @ abi.s2, s_ptail @ abi.s3, s_nid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nptr: u64, nlen: u64, pidx: u64, pty: u64, pptr: u64, plen: u64, pline: u64, ret1: u64, ret2: u64, body: u64, recv_ty: u64, saved_nc: u64, body_pos: u64), align 16
            s_flags := a0
            s_line := a1
            t0 = 0
            mem64[stack + frame.recv_ty] = t0

            // Function name (or Type.method)
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.nptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.nlen] = t1
                invoke advance
                // Optional `.method` for method declarations: function Type.method(...)
                invoke peek_kind
                if r0 == defs.TK_DOT then
                    invoke advance
                    a0 = defs.NK_TY_NAME
                    a1 := s_line
                    invoke alloc_node
                    mem64[stack + frame.recv_ty] = r0
                    if r0 ~= 0 then
                        a0 := r0
                        invoke node_ptr
                        t0 = mem64[stack + frame.nptr]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t0 = mem64[stack + frame.nlen]
                        mem64[r0 + defs.AstNode.len] = t0
                    end
                    s_flags |= defs.NFLG_METHOD
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        t1 = mem64[t0 + defs.Token.ptr]
                        mem64[stack + frame.nptr] = t1
                        t1:32 = mem32[t0 + defs.Token.len]
                        mem64[stack + frame.nlen] = t1
                        invoke advance
                    else
                        a0 := s_line
                        addr.near @a1, m_exp_ident
                        invoke hsys.diag_err
                        t0 = 0
                        mem64[stack + frame.nptr] = t0
                        mem64[stack + frame.nlen] = t0
                    end
                end
            else
                a0 := s_line
                addr.near @a1, m_exp_ident
                invoke hsys.diag_err
                t0 = 0
                mem64[stack + frame.nptr] = t0
                mem64[stack + frame.nlen] = t0
            end

            a0 = defs.TK_LPAREN
            addr.near @a1, m_exp_lparen
            invoke expect

            s_phead = 0
            s_ptail = 0
            t0 = 0
            mem64[stack + frame.pidx] = t0

        .param_loop:
            invoke peek_kind
            if r0 == defs.TK_RPAREN then
                goto .param_done
            end
            if r0 == defs.TK_EOF then
                goto .param_done
            end
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.line]
            mem64[stack + frame.pline] = t1
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.pptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.plen] = t1
                invoke advance
            else
                a0 = mem64[stack + frame.pline]
                addr.near @a1, m_exp_ident
                invoke hsys.diag_err
                goto .param_done
            end
            a0 = defs.TK_COLON
            addr.near @a1, m_exp_colon
            invoke expect
            invoke type_expr
            mem64[stack + frame.pty] = r0

            a0 = defs.NK_PARAM
            a1 = mem64[stack + frame.pline]
            invoke alloc_node
            s_nid := r0
            if s_nid ~= 0 then
                a0 := s_nid
                invoke node_ptr
                t0 = mem64[stack + frame.pty]
                mem32[r0 + defs.AstNode.a] = t0:32
                t0 = mem64[stack + frame.pptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.plen]
                mem64[r0 + defs.AstNode.len] = t0
                t0 = mem64[stack + frame.pidx]
                mem64[r0 + defs.AstNode.val] = t0
                t0 += 1
                mem64[stack + frame.pidx] = t0
                if s_phead == 0 then
                    s_phead := s_nid
                    s_ptail := s_nid
                else
                    a0 := s_ptail
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.next] = s_nid:32
                    s_ptail := s_nid
                end
            end

            invoke peek_kind
            if r0 == defs.TK_COMMA then
                invoke advance
                goto .param_loop
            end

        .param_done:
            a0 = defs.TK_RPAREN
            addr.near @a1, m_exp_rparen
            invoke expect

            t0 = 0
            mem64[stack + frame.ret1] = t0
            mem64[stack + frame.ret2] = t0
            mem64[stack + frame.body] = t0

            // Optional return type(s): `: T` or `: (T1, T2)`
            invoke peek_kind
            if r0 == defs.TK_COLON then
                invoke advance
                invoke peek_kind
                if r0 == defs.TK_LPAREN then
                    invoke advance
                    invoke type_expr
                    mem64[stack + frame.ret1] = r0
                    invoke peek_kind
                    if r0 == defs.TK_COMMA then
                        invoke advance
                        invoke type_expr
                        mem64[stack + frame.ret2] = r0
                        s_flags |= defs.NFLG_HAS_RET2
                    end
                    a0 = defs.TK_RPAREN
                    addr.near @a1, m_exp_rparen
                    invoke expect
                else
                    invoke type_expr
                    mem64[stack + frame.ret1] = r0
                end
            end

            // Extern functions have no body (optional = "sym"); normal functions have block + end
            t0 := s_flags
            t0 &= defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM
            if t0 ~= 0 then
                invoke peek_kind
                if r0 == defs.TK_EQ then
                    invoke advance
                    a0 = defs.TK_STR
                    addr.near @a1, m_exp_str
                    invoke expect
                end
            else
                t0 := s_flags
                t0 &= defs.NFLG_EXPORT
                if t0 ~= 0 then
                    invoke _name_exceptions
                    s_flags |= r0
                end
                t0 = mem64[state + defs.State.node_cnt]
                mem64[stack + frame.saved_nc] = t0
                t0 = mem64[state + defs.State.tok_pos]
                mem64[stack + frame.body_pos] = t0
                a0 = 1
                invoke block
                mem64[stack + frame.body] = r0
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                // In interface-only direct .hydro imports, reclaim function body AST nodes (#69)
                // EXCEPT small loop-free, string-free functions (exported or private, <= 40 AST nodes,
                // 0 or 1 return value) for cross-module inlining!
                t0 = mem64[state + defs.State.import_depth]
                if t0 ~= 0 then
                    t1 := s_flags
                    movi @t0, defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM | defs.NFLG_NOINLINE
                    t1 &= t0
                    if t1 ~= 0 then
                        goto .imp_reclaim
                    end
                    t1 = mem64[stack + frame.ret2]
                    if t1 ~= 0 then
                        goto .imp_reclaim
                    end
                    s_ptail = mem64[state + defs.State.node_cnt]
                    s_nid = mem64[stack + frame.saved_nc]
                    t1 := s_ptail
                    t1 -= s_nid
                    // Explicit `inline` imported bodies get can_inline_leaf's 4x budget headroom
                    // (4 * INL_BUDGET = 192 nodes + decl overhead = 224 AST nodes).
                    t0 := s_flags
                    t0 &= defs.NFLG_INLINE
                    if t0 ~= 0 then
                        if t1 >u 224 then
                            goto .imp_reclaim
                        end
                    else
                        if t1 >u 56 then
                            goto .imp_reclaim
                        end
                    end
                    t1 = mem64[stack + frame.body]
                    if t1 == 0 then
                        goto .imp_reclaim
                    end
                .imp_scan:
                    if s_nid >=u s_ptail then
                        goto .imp_keep_leaf
                    end
                    a0 := s_nid
                    invoke node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.kind]
                    if t1 == defs.NK_STR_LIT then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_WHILE then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_FOR_RANGE then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_CONST_FOR then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_MATCH then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_DEFER then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_RAW_ASM then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_ASM_PORTABLE then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_RECORD_LIT then
                        goto .imp_reclaim
                    end
                    if t1 == defs.NK_LOCAL2 then
                        goto .imp_reclaim
                    end
                    s_nid += 1
                    goto .imp_scan
                .imp_reclaim:
                    t0 = mem64[state + defs.State.graph]
                    if t0 ~= 0 then
                        t1 = mem64[t0 + defs.Graph.surface_start]
                        if t1 ~= 0 then
                            a0 = mem64[stack + frame.body_pos]
                            invoke _omit_body
                        end
                    end
                    t0 = mem64[stack + frame.saved_nc]
                    mem64[state + defs.State.node_cnt] = t0
                    t0 = 0
                    mem64[stack + frame.body] = t0
                .imp_keep_leaf:
                end
            end

            a0 = defs.NK_FUNC_DECL
            a1 := s_line
            invoke alloc_node
            s_nid := r0
            if s_nid ~= 0 then
                a0 := s_nid
                invoke node_ptr
                mem32[r0 + defs.AstNode.flags] = s_flags:32
                mem32[r0 + defs.AstNode.a] = s_phead:32
                t0 = mem64[stack + frame.ret1]
                mem32[r0 + defs.AstNode.b] = t0:32
                t0 = mem64[stack + frame.body]
                mem32[r0 + defs.AstNode.c] = t0:32
                t0 = mem64[stack + frame.ret2]
                mem32[r0 + defs.AstNode.op] = t0:32
                t0 = mem64[stack + frame.nptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.nlen]
                mem64[r0 + defs.AstNode.len] = t0
                t0 = mem64[stack + frame.recv_ty]
                mem64[r0 + defs.AstNode.val] = t0
            end
            r0 := s_nid
        end
        ret
    end

// shader_decl(line: arg0) -> node_id: ret0
// Parses: shader compute <name>, local=(lx, ly, lz) [, max_vregs=N] [, shared=B]
//           (uniform <name>: T @ slot | buffer [readonly|writeonly] <name>: [T] @ slot)*
//           <stmts>
//         end
shader_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_meta @ abi.s1, s_bhead @ abi.s2, s_btail @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(nptr: u64, nlen: u64, bptr: u64, blen: u64, bkind: u64, bflg: u64, bty: u64, bslot: u64, bline: u64, body: u64, saved_nc: u64, stage: u64), align 16
            s_line := a0
            invoke enter_depth
            if r0 == 0 then
                goto .ret
            end
            invoke advance                      // consume 'shader'

            // Expect contextual 'compute' | 'vertex' | 'fragment'
            t0 = defs.SH_STAGE_COMPUTE
            mem64[stack + frame.stage] = t0
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_compute
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = defs.SH_STAGE_COMPUTE
                    mem64[stack + frame.stage] = t0
                    invoke advance
                    goto .got_stage
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_vertex
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = defs.SH_STAGE_VERTEX
                    mem64[stack + frame.stage] = t0
                    invoke advance
                    goto .got_stage
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_fragment
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = defs.SH_STAGE_FRAGMENT
                    mem64[stack + frame.stage] = t0
                    invoke advance
                    goto .got_stage
                end
            end
            a0 := s_line
            addr.near @a1, m_exp_compute
            invoke hsys.diag_err
        .got_stage:

            // Expect shader <name>
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.nptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.nlen] = t1
                invoke advance
            else
                a0 := s_line
                addr.near @a1, m_exp_ident
                invoke hsys.diag_err
                t0 = 0
                mem64[stack + frame.nptr] = t0
                mem64[stack + frame.nlen] = t0
            end

            // Allocate NK_SHADER_META
            a0 = defs.NK_SHADER_META
            a1 := s_line
            invoke alloc_node
            s_meta := r0

            // Parse comma-separated header clauses: local=(lx,ly,lz), max_vregs=N, shared=B
        .hdr_loop:
            invoke peek_kind
            if r0 ~= defs.TK_COMMA then
                goto .hdr_done
            end
            invoke advance                      // consume ','

            // Check 'local' (reserved keyword KW_LOCAL!)
            invoke peek_kw
            if r0 == defs.KW_LOCAL then
                invoke advance
                a0 = defs.TK_EQ
                addr.near @a1, m_exp_eq
                invoke expect
                a0 = defs.TK_LPAREN
                addr.near @a1, m_exp_lparen
                invoke expect
                a0 = 1
                invoke expr
                s_tmp := r0
                if s_meta ~= 0 then
                    a0 := s_meta
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_tmp:32
                end
                a0 = defs.TK_COMMA
                addr.near @a1, m_exp_comma
                invoke expect
                a0 = 1
                invoke expr
                s_tmp := r0
                if s_meta ~= 0 then
                    a0 := s_meta
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.b] = s_tmp:32
                end
                a0 = defs.TK_COMMA
                addr.near @a1, m_exp_comma
                invoke expect
                a0 = 1
                invoke expr
                s_tmp := r0
                if s_meta ~= 0 then
                    a0 := s_meta
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.c] = s_tmp:32
                end
                a0 = defs.TK_RPAREN
                addr.near @a1, m_exp_rparen
                invoke expect
                goto .hdr_loop
            end

            // Check contextual identifiers: max_vregs / shared
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_max_vregs
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    a0 = defs.TK_EQ
                    addr.near @a1, m_exp_eq
                    invoke expect
                    a0 = 1
                    invoke expr
                    s_tmp := r0
                    if s_meta ~= 0 then
                        a0 := s_meta
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.d] = s_tmp:32
                        t0:32 = mem32[r0 + defs.AstNode.flags]
                        t0 |= defs.SHM_HAS_MAX_VREGS
                        mem32[r0 + defs.AstNode.flags] = t0:32
                    end
                    goto .hdr_loop
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_shared
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    a0 = defs.TK_EQ
                    addr.near @a1, m_exp_eq
                    invoke expect
                    a0 = 1
                    invoke expr
                    s_tmp := r0
                    if s_meta ~= 0 then
                        a0 := s_meta
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.op] = s_tmp:32
                        t0:32 = mem32[r0 + defs.AstNode.flags]
                        t0 |= defs.SHM_HAS_SHARED
                        mem32[r0 + defs.AstNode.flags] = t0:32
                    end
                    goto .hdr_loop
                end
            end
            a0 := s_line
            addr.near @a1, m_bad_sh_hdr
            invoke hsys.diag_err
            invoke advance
            goto .hdr_loop

        .hdr_done:
            t0 = mem64[stack + frame.stage]
            if t0 == defs.SH_STAGE_COMPUTE then
                if s_meta ~= 0 then
                    a0 := s_meta
                    invoke node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.a]
                    if t0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_exp_sh_loc
                        invoke hsys.diag_err
                    end
                end
            end

            // Parse contextual binding clauses: uniform / buffer
            s_bhead = 0
            s_btail = 0
        .bind_loop:
            invoke skip_semis
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 ~= defs.TK_IDENT then
                goto .bind_done
            end
            t1:32 = mem32[t0 + defs.Token.line]
            mem64[stack + frame.bline] = t1

            // Check 'uniform'
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_uniform
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                invoke advance
                t0 = defs.SHB_UNIFORM
                mem64[stack + frame.bkind] = t0
                t0 = 0
                mem64[stack + frame.bflg] = t0

                // <name>
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.bptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.blen] = t1
                    invoke advance
                else
                    a0 = mem64[stack + frame.bline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.bptr] = t0
                    mem64[stack + frame.blen] = t0
                end
                a0 = defs.TK_COLON
                addr.near @a1, m_exp_colon
                invoke expect
                invoke type_expr
                mem64[stack + frame.bty] = r0
                a0 = defs.TK_AT
                addr.near @a1, m_exp_at
                invoke expect
                a0 = 1
                invoke expr
                mem64[stack + frame.bslot] = r0
                goto .bind_emit
            end

            // Check 'texture': texture <name> [: texture2d] @ <slot>
            invoke cur_tok
            t0 := r0
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_texture
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                invoke advance
                t0 = defs.SHB_TEXTURE
                mem64[stack + frame.bkind] = t0
                t0 = 0
                mem64[stack + frame.bflg] = t0
                mem64[stack + frame.bty] = t0
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.bptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.blen] = t1
                    invoke advance
                else
                    a0 = mem64[stack + frame.bline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.bptr] = t0
                    mem64[stack + frame.blen] = t0
                end
                a0 = defs.TK_COLON
                addr.near @a1, m_exp_colon
                invoke expect
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_texture2d
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                    else
                        a0 = mem64[stack + frame.bline]
                        addr.near @a1, m_exp_tex2d
                        invoke hsys.diag_err
                        invoke advance
                    end
                else
                    a0 = mem64[stack + frame.bline]
                    addr.near @a1, m_exp_tex2d
                    invoke hsys.diag_err
                end
                a0 = defs.TK_AT
                addr.near @a1, m_exp_at
                invoke expect
                a0 = 1
                invoke expr
                mem64[stack + frame.bslot] = r0
                goto .bind_emit
            end

            // Check 'mrt': mrt <slot>, <fmt>
            invoke cur_tok
            t0 := r0
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_mrt
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                invoke advance
                t0 = defs.SHB_MRT
                mem64[stack + frame.bkind] = t0
                t0 = 0
                mem64[stack + frame.bflg] = t0
                mem64[stack + frame.bty] = t0
                a0 = 1
                invoke expr
                mem64[stack + frame.bslot] = r0
                a0 = defs.TK_COMMA
                addr.near @a1, m_exp_comma
                invoke expect
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.bptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.blen] = t1
                    invoke advance
                else
                    a0 = mem64[stack + frame.bline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.bptr] = t0
                    mem64[stack + frame.blen] = t0
                end
                goto .bind_emit
            end

            // Check 'input': input <name>: <Type> @ <semantic>
            invoke cur_tok
            t0 := r0
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_input_kw
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                t0 = defs.SHB_INPUT
                goto .parse_io_bind
            end

            // Check 'output': output <name>: <Type> @ <semantic>
            invoke cur_tok
            t0 := r0
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_output_kw
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                t0 = defs.SHB_OUTPUT
            .parse_io_bind:
                mem64[stack + frame.bkind] = t0
                invoke advance
                t0 = 0
                mem64[stack + frame.bflg] = t0
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.bptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.blen] = t1
                    invoke advance
                else
                    a0 = mem64[stack + frame.bline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.bptr] = t0
                    mem64[stack + frame.blen] = t0
                end
                a0 = defs.TK_COLON
                addr.near @a1, m_exp_colon
                invoke expect
                invoke type_expr
                mem64[stack + frame.bty] = r0
                a0 = defs.TK_AT
                addr.near @a1, m_exp_at
                invoke expect
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.bslot] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.bflg] = t1
                    invoke advance
                    a0 = defs.NK_IDENT
                    a1 = mem64[stack + frame.bline]
                    invoke alloc_node
                    s_tmp := r0
                    if s_tmp ~= 0 then
                        a0 := s_tmp
                        invoke node_ptr
                        t0 = mem64[stack + frame.bslot]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t0 = mem64[stack + frame.bflg]
                        mem64[r0 + defs.AstNode.len] = t0
                    end
                    mem64[stack + frame.bslot] = s_tmp
                    t0 = 0
                    mem64[stack + frame.bflg] = t0
                else
                    a0 = mem64[stack + frame.bline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.bslot] = t0
                end
                goto .bind_emit
            end

            // Check 'buffer'
            invoke cur_tok
            t0 := r0
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_buffer
            invoke hsys.streq_cstr
            if r0 == 0 then
                goto .bind_done
            end
            invoke advance
            t0 = defs.SHB_BUFFER
            mem64[stack + frame.bkind] = t0
            t0 = 0
            mem64[stack + frame.bflg] = t0

            // Optional readonly | writeonly
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_readonly
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = defs.SHB_READONLY
                    mem64[stack + frame.bflg] = t0
                    invoke advance
                else
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_writeonly
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = defs.SHB_WRITEONLY
                        mem64[stack + frame.bflg] = t0
                        invoke advance
                    end
                end
            end

            // <name>
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.bptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.blen] = t1
                invoke advance
            else
                a0 = mem64[stack + frame.bline]
                addr.near @a1, m_exp_ident
                invoke hsys.diag_err
                t0 = 0
                mem64[stack + frame.bptr] = t0
                mem64[stack + frame.blen] = t0
            end
            a0 = defs.TK_COLON
            addr.near @a1, m_exp_colon
            invoke expect
            a0 = defs.TK_LBRACK
            addr.near @a1, m_exp_lbrack
            invoke expect
            invoke type_expr
            mem64[stack + frame.bty] = r0
            a0 = defs.TK_RBRACK
            addr.near @a1, m_exp_rbrack
            invoke expect
            a0 = defs.TK_AT
            addr.near @a1, m_exp_at
            invoke expect
            a0 = 1
            invoke expr
            mem64[stack + frame.bslot] = r0

        .bind_emit:
            a0 = defs.NK_SHADER_BIND
            a1 = mem64[stack + frame.bline]
            invoke alloc_node
            s_tmp := r0
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke node_ptr
                t0 = mem64[stack + frame.bkind]
                mem32[r0 + defs.AstNode.op] = t0:32
                t0 = mem64[stack + frame.bflg]
                mem32[r0 + defs.AstNode.flags] = t0:32
                t0 = mem64[stack + frame.bty]
                mem32[r0 + defs.AstNode.a] = t0:32
                t0 = mem64[stack + frame.bslot]
                mem32[r0 + defs.AstNode.b] = t0:32
                t0 = mem64[stack + frame.bptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.blen]
                mem64[r0 + defs.AstNode.len] = t0
                if s_bhead == 0 then
                    s_bhead := s_tmp
                    s_btail := s_tmp
                else
                    a0 := s_btail
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.next] = s_tmp:32
                    s_btail := s_tmp
                end
            end
            goto .bind_loop

        .bind_done:
            t0 = mem64[state + defs.State.node_cnt]
            mem64[stack + frame.saved_nc] = t0
            a0 = 0
            invoke block
            mem64[stack + frame.body] = r0
            a0 = defs.KW_END
            addr.near @a1, m_exp_end
            invoke expect_kw
            t0 = mem64[state + defs.State.import_depth]
            if t0 ~= 0 then
                t0 = mem64[stack + frame.saved_nc]
                mem64[state + defs.State.node_cnt] = t0
                t0 = 0
                mem64[stack + frame.body] = t0
            end

            a0 = defs.NK_SHADER_DECL
            a1 := s_line
            invoke alloc_node
            s_tmp := r0
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke node_ptr
                t0 = mem64[stack + frame.stage]
                mem32[r0 + defs.AstNode.op] = t0:32
                mem32[r0 + defs.AstNode.a] = s_bhead:32
                t0 = mem64[stack + frame.body]
                mem32[r0 + defs.AstNode.b] = t0:32
                mem32[r0 + defs.AstNode.c] = s_meta:32
                t0 = mem64[stack + frame.nptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.nlen]
                mem64[r0 + defs.AstNode.len] = t0
            end
            invoke leave_depth
            r0 := s_tmp
        .ret:
        end
        ret
    end

// shader_emit_tail(line: arg0, lbl_ptr: arg1, lbl_len: arg2, sh_ptr: arg3, sh_len: arg4) -> node_id: ret0
// Called right after consuming 'as' in `[lbl:] emit <shader_name> as <target>`
shader_emit_tail:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_sh @ abi.s1, s_tgt @ abi.s2, s_op @ abi.s3, s_nid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lptr: u64, llen: u64, sptr: u64, slen: u64, tptr: u64, tlen: u64), align 16
            s_line := a0
            mem64[stack + frame.lptr] = a1
            mem64[stack + frame.llen] = a2
            mem64[stack + frame.sptr] = a3
            mem64[stack + frame.slen] = a4

            // Parse target: <ident> or gpu.target
            s_op = 0
            s_tgt = 0
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.tptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.tlen] = t1
                invoke advance
            else
                a0 := s_line
                addr.near @a1, m_exp_ident
                invoke hsys.diag_err
                t0 = 0
                mem64[stack + frame.tptr] = t0
                mem64[stack + frame.tlen] = t0
            end

            invoke peek_kind
            if r0 == defs.TK_DOT then
                invoke advance
                a0 = mem64[stack + frame.tptr]
                a1 = mem64[stack + frame.tlen]
                addr.near @a2, s_gpu
                invoke hsys.streq_cstr
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_exp_target
                    invoke hsys.diag_err
                end
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_target
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        s_op = 1
                        goto .got_tgt
                    end
                end
                a0 := s_line
                addr.near @a1, m_exp_target
                invoke hsys.diag_err
                goto .got_tgt
            end

            // Single-ident target
            a0 = defs.NK_IDENT
            a1 := s_line
            invoke alloc_node
            s_tgt := r0
            if s_tgt ~= 0 then
                a0 := s_tgt
                invoke node_ptr
                t0 = mem64[stack + frame.tptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.tlen]
                mem64[r0 + defs.AstNode.len] = t0
            end

        .got_tgt:
            // Shader name ident node
            a0 = defs.NK_IDENT
            a1 := s_line
            invoke alloc_node
            s_sh := r0
            if s_sh ~= 0 then
                a0 := s_sh
                invoke node_ptr
                t0 = mem64[stack + frame.sptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.slen]
                mem64[r0 + defs.AstNode.len] = t0
            end

            a0 = defs.NK_SHADER_EMIT
            a1 := s_line
            invoke alloc_node
            s_nid := r0
            if s_nid ~= 0 then
                a0 := s_nid
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_sh:32
                mem32[r0 + defs.AstNode.b] = s_tgt:32
                mem32[r0 + defs.AstNode.op] = s_op:32
                t0 = mem64[stack + frame.lptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.llen]
                mem64[r0 + defs.AstNode.len] = t0
            end
            r0 := s_nid
        end
        ret
    end

// parse_asm_role(line: arg0) -> ASM_ROLE_* (0..9), or 0 on error
parse_asm_role:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_line := a0
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 ~= defs.TK_IDENT then
                goto .bad
            end
            a0 = mem64[t0 + defs.Token.ptr]
            a1:32 = mem32[t0 + defs.Token.len]
            addr.near @a2, s_abi_kw
            invoke hsys.streq_cstr
            if r0 == 0 then
                goto .bad
            end
            invoke advance
            a0 = defs.TK_DOT
            addr.near @a1, m_exp_dot
            invoke expect
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 ~= defs.TK_IDENT then
                goto .bad
            end
            s_ptr = mem64[t0 + defs.Token.ptr]
            s_len:32 = mem32[t0 + defs.Token.len]
            invoke advance

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_arg0
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_ARG0
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_arg1
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_ARG1
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_arg2
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_ARG2
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_arg3
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_ARG3
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_arg4
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_ARG4
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_arg5
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_ARG5
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_ret0
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_RET0
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_ret1
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_RET1
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_t0
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_T0
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r_t1
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = defs.ASM_ROLE_T1
                goto .ret
            end
        .bad:
            a0 := s_line
            addr.near @a1, m_bad_asm_role
            invoke hsys.diag_err
            r0 = 0
        .ret:
        end
        ret
    end

asm_target_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_ptr @ abi.s0, s_len @ abi.s1, s_target @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ptr := a0
            s_len := a1
            s_target = 0
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_x86_64
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_target = defs.ASM_TGT_X86_64
            else
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, s_x86
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    s_target = 9
                else
                    a0 := s_ptr
                    a1 := s_len
                    addr.near @a2, s_aarch64
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        s_target = defs.ASM_TGT_AARCH64
                    else
                        a0 := s_ptr
                        a1 := s_len
                        addr.near @a2, s_sysv_x64
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            s_target = defs.ASM_TGT_SYSV_X64
                        else
                            a0 := s_ptr
                            a1 := s_len
                            addr.near @a2, s_win64_x64
                            invoke hsys.streq_cstr
                            if r0 ~= 0 then
                                s_target = defs.ASM_TGT_WIN64_X64
                            else
                                a0 := s_ptr
                                a1 := s_len
                                addr.near @a2, s_darwin_x64
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    s_target = defs.ASM_TGT_DARWIN_X64
                                else
                                    a0 := s_ptr
                                    a1 := s_len
                                    addr.near @a2, s_aapcs64
                                    invoke hsys.streq_cstr
                                    if r0 ~= 0 then
                                        s_target = defs.ASM_TGT_AAPCS64
                                    else
                                        a0 := s_ptr
                                        a1 := s_len
                                        addr.near @a2, s_win64_a64
                                        invoke hsys.streq_cstr
                                        if r0 ~= 0 then
                                            s_target = defs.ASM_TGT_WIN64_A64
                                        else
                                            a0 := s_ptr
                                            a1 := s_len
                                            addr.near @a2, s_darwin_a64
                                            invoke hsys.streq_cstr
                                            if r0 ~= 0 then
                                                s_target = defs.ASM_TGT_DARWIN_A64
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 := s_target
        end
        ret
    end

// parse_asm_portable(line: arg0) -> NK_ASM_PORTABLE node_id
parse_asm_portable:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_in_h @ abi.s1, s_in_t @ abi.s2, s_out_h @ abi.s3, s_out_t @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(flags: u64, bptr: u64, blen: u64, bexpr: u64, brole: u64, bkind: u64, rptr: u64, rlen: u64, nid: u64, bpos: u64, target: u64, memory: u64), align 16
            s_line := a0
            mem64[stack + frame.target] = a1
            t0 = 0
            mem64[stack + frame.memory] = t0
            s_in_h = 0
            s_in_t = 0
            s_out_h = 0
            s_out_t = 0
            t0 = 0
            mem64[stack + frame.flags] = t0
            mem64[stack + frame.rptr] = t0
            mem64[stack + frame.rlen] = t0

            invoke peek_kind
            if r0 == defs.TK_LPAREN then
                goto .asm_clauses
            end
            if r0 == defs.TK_RAW then
                goto .asm_raw
            end
        .asm_clauses:
            a0 = defs.TK_LPAREN
            addr.near @a1, m_exp_lparen
            invoke expect

        .clause_loop:
            invoke peek_kind
            if r0 == defs.TK_EOF then
                goto .clause_done
            end
            if r0 == defs.TK_RPAREN then
                goto .clause_done
            end
            invoke peek_kw
            if r0 == defs.KW_IN then
                invoke advance
                t0 = 1
                mem64[stack + frame.bkind] = t0
                goto .parse_binds
            end
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_memory
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    a0 = defs.TK_LPAREN
                    addr.near @a1, m_exp_lparen
                    invoke expect
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_none
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = defs.ASM_MEM_NONE
                        t1 = mem64[stack + frame.memory]
                        t1 &= defs.ASM_MEM_VOLATILE
                        t0 |= t1
                        mem64[stack + frame.memory] = t0
                    else
                        invoke cur_tok
                        t0 := r0
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_read
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t0 = defs.ASM_MEM_READ
                            t1 = mem64[stack + frame.memory]
                            t1 &= defs.ASM_MEM_VOLATILE
                            t0 |= t1
                            mem64[stack + frame.memory] = t0
                        else
                            invoke cur_tok
                            t0 := r0
                            a0 = mem64[t0 + defs.Token.ptr]
                            a1:32 = mem32[t0 + defs.Token.len]
                            addr.near @a2, s_ra_write
                            invoke hsys.streq_cstr
                            if r0 ~= 0 then
                                t0 = defs.ASM_MEM_WRITE
                                t1 = mem64[stack + frame.memory]
                                t1 &= defs.ASM_MEM_VOLATILE
                                t0 |= t1
                                mem64[stack + frame.memory] = t0
                            else
                                invoke cur_tok
                                t0 := r0
                                a0 = mem64[t0 + defs.Token.ptr]
                                a1:32 = mem32[t0 + defs.Token.len]
                                addr.near @a2, s_rw
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    t0 = defs.ASM_MEM_RW
                                    t1 = mem64[stack + frame.memory]
                                    t1 &= defs.ASM_MEM_VOLATILE
                                    t0 |= t1
                                    mem64[stack + frame.memory] = t0
                                else
                                    a0 := s_line
                                    addr.near @a1, m_bad_asm_clause
                                    invoke hsys.diag_err
                                end
                            end
                        end
                    end
                    invoke advance
                    a0 = defs.TK_RPAREN
                    addr.near @a1, m_exp_rparen
                    invoke expect
                    goto .clause_next
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_r_vol
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    t0 = mem64[stack + frame.memory]
                    t0 |= defs.ASM_MEM_VOLATILE
                    mem64[stack + frame.memory] = t0
                    goto .clause_next
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_out_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    t0 = 2
                    mem64[stack + frame.bkind] = t0
                    goto .parse_binds
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_clobber_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    a0 = defs.TK_LPAREN
                    addr.near @a1, m_exp_lparen
                    invoke expect
                .clob_loop:
                    invoke peek_kind
                    if r0 == defs.TK_EOF then
                        goto .clob_done
                    end
                    if r0 == defs.TK_RPAREN then
                        goto .clob_done
                    end
                    // Consume ident (optionally ident.ident like abi.volatile or abi.volatile_gp)
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        invoke advance
                        invoke peek_kind
                        if r0 == defs.TK_DOT then
                            invoke advance
                            invoke cur_tok
                            t0 := r0
                            t1:32 = mem32[t0 + defs.Token.kind]
                            if t1 == defs.TK_IDENT then
                                a0 = mem64[t0 + defs.Token.ptr]
                                a1:32 = mem32[t0 + defs.Token.len]
                                addr.near @a2, s_r_vol
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    t1 = mem64[stack + frame.flags]
                                    t1 |= defs.NFLG_ASM_FP
                                    mem64[stack + frame.flags] = t1
                                else
                                    invoke cur_tok
                                    t0 := r0
                                    a0 = mem64[t0 + defs.Token.ptr]
                                    a1:32 = mem32[t0 + defs.Token.len]
                                    addr.near @a2, s_r_vol_gp
                                    invoke hsys.streq_cstr
                                    if r0 ~= 0 then
                                        t1 = mem64[stack + frame.flags]
                                        t1 |= defs.NFLG_ASM_WIDE
                                        mem64[stack + frame.flags] = t1
                                    end
                                end
                                invoke advance
                            end
                        end
                    else
                        invoke advance
                    end
                    invoke peek_kind
                    if r0 == defs.TK_COMMA then
                        invoke advance
                    end
                    goto .clob_loop
                .clob_done:
                    a0 = defs.TK_RPAREN
                    addr.near @a1, m_exp_rparen
                    invoke expect
                    goto .clause_next
                end
            end
            a0 := s_line
            addr.near @a1, m_bad_asm_clause
            invoke hsys.diag_err
            invoke advance
            goto .clause_next

        .parse_binds:
            a0 = defs.TK_LPAREN
            addr.near @a1, m_exp_lparen
            invoke expect
        .bind_loop:
            invoke peek_kind
            if r0 == defs.TK_EOF then
                goto .bind_done
            end
            if r0 == defs.TK_RPAREN then
                goto .bind_done
            end
            t0 = mem64[state + defs.State.tok_pos]
            mem64[stack + frame.bpos] = t0
            // alias = expr @ abi.role
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_IDENT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.bptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.blen] = t1
                invoke advance
            else
                a0 := s_line
                addr.near @a1, m_exp_ident
                invoke hsys.diag_err
                t0 = 0
                mem64[stack + frame.bptr] = t0
                mem64[stack + frame.blen] = t0
            end
            a0 = defs.TK_EQ
            addr.near @a1, m_exp_eq
            invoke expect
            a0 = 1
            invoke expr
            mem64[stack + frame.bexpr] = r0
            a0 = defs.TK_AT
            addr.near @a1, m_exp_at
            invoke expect
            a0 := s_line
            invoke parse_asm_role
            mem64[stack + frame.brole] = r0

            a0 = defs.NK_ASM_BIND
            a1 := s_line
            invoke alloc_node
            mem64[stack + frame.nid] = r0
            if r0 ~= 0 then
                a0 := r0
                invoke node_ptr
                t0 = mem64[stack + frame.bkind]
                mem32[r0 + defs.AstNode.op] = t0:32
                t0 = mem64[stack + frame.bexpr]
                mem32[r0 + defs.AstNode.a] = t0:32
                t0 = mem64[stack + frame.bptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.blen]
                mem64[r0 + defs.AstNode.len] = t0
                t0 = mem64[stack + frame.brole]
                mem64[r0 + defs.AstNode.val] = t0
                t0 = mem64[stack + frame.bkind]
                t1 = mem64[stack + frame.nid]
                if t0 == 1 then
                    if s_in_h == 0 then
                        s_in_h := t1
                        s_in_t := t1
                    else
                        a0 := s_in_t
                        invoke node_ptr
                        t1 = mem64[stack + frame.nid]
                        mem32[r0 + defs.AstNode.next] = t1:32
                        s_in_t := t1
                    end
                else
                    if s_out_h == 0 then
                        s_out_h := t1
                        s_out_t := t1
                    else
                        a0 := s_out_t
                        invoke node_ptr
                        t1 = mem64[stack + frame.nid]
                        mem32[r0 + defs.AstNode.next] = t1:32
                        s_out_t := t1
                    end
                end
            end
            invoke peek_kind
            if r0 == defs.TK_COMMA then
                invoke advance
            end
            t0 = mem64[state + defs.State.tok_pos]
            t1 = mem64[stack + frame.bpos]
            if t0 == t1 then
                invoke advance
            end
            goto .bind_loop
        .bind_done:
            a0 = defs.TK_RPAREN
            addr.near @a1, m_exp_rparen
            invoke expect

        .clause_next:
            invoke peek_kind
            if r0 == defs.TK_COMMA then
                invoke advance
            end
            goto .clause_loop

        .clause_done:
            a0 = defs.TK_RPAREN
            addr.near @a1, m_exp_rparen
            invoke expect

        .asm_raw:
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_RAW then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.rptr] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.rlen] = t1
                invoke advance
            else
                a0 := s_line
                addr.near @a1, m_exp_raw
                invoke hsys.diag_err
            end

            a0 = defs.NK_ASM_PORTABLE
            t0 = mem64[stack + frame.target]
            if t0 ~= 0 then
                a0 = defs.NK_ASM_TARGET
            end
            a1 := s_line
            invoke alloc_node
            mem64[stack + frame.nid] = r0
            if r0 ~= 0 then
                a0 := r0
                invoke node_ptr
                mem32[r0 + defs.AstNode.a] = s_in_h:32
                mem32[r0 + defs.AstNode.b] = s_out_h:32
                t0 = mem64[stack + frame.target]
                if t0 == 9 then
                    t0 = defs.ASM_TGT_X86_64
                end
                mem32[r0 + defs.AstNode.op] = t0:32
                t0 = mem64[stack + frame.memory]
                mem64[r0 + defs.AstNode.val] = t0
                t0 = mem64[stack + frame.flags]
                mem32[r0 + defs.AstNode.flags] = t0:32
                t0 = mem64[stack + frame.rptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.rlen]
                mem64[r0 + defs.AstNode.len] = t0
            end
            r0 = mem64[stack + frame.nid]
        end
        ret
    end

// Model the accessor as a regular two-result function in module interfaces.
contract embed_decl
	inputs state, abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
embed_decl:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let line @ abi.s0, flags_in @ abi.s1, name @ abi.s2, path @ abi.s3, item @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(attrs: u64[3], pointer: u64, length: u64), align 16
			line := a0
			flags_in := a1
			invoke advance
			t0 = mem64[state + defs.State.parse_depth]
			if t0 ~= 0 then
				goto .bad
			end
			invoke cur_tok
			name := result
			t0 = mem32[name + defs.Token.kind]
			if t0 ~= defs.TK_IDENT then
				goto .bad
			end
			invoke advance
			invoke peek_kind
			if result ~= defs.TK_STR then
				goto .bad
			end
			invoke primary
			path := result
			if path == 0 then
				goto .done
			end
			addr_stack @a0, frame.attrs
			invoke parse_region_attrs
			t0 = mem64[stack + frame.attrs]
			t1 = mem64[stack + frame.attrs + 16]
			t0 |= t1
			if t0 ~= 0 then
				goto .bad
			end
			a0 := path
			invoke node_ptr
			t0 = mem64[stack + frame.attrs + 8]
			if t0 == 0 then
				goto .bad
			end
			mem64[result + defs.AstNode.val] = t0
			t1 := result
			a0 = mem64[t1 + defs.AstNode.ptr]
			a1 = mem64[t1 + defs.AstNode.len]
			if a1 == 0 then
				goto .bad
			end
			t0 = mem8[a0]
			if t0 == '/' then
				goto .bad
			end
			a2 = 0
			a3 = 0
			while a2 <u a1 do
				t0 = mem8[a0 + a2]
				if t0 == 92 then
					goto .bad
				end
				if t0 == 0 then
					goto .bad
				end
				if t0 == '/' then
					t1 = a2
					t1 -= a3
					if t1 == 2 then
						t0 = mem8[a0 + a3]
						if t0 == '.' then
							t1 = a3
							t1 += 1
							t0 = mem8[a0 + t1]
							if t0 == '.' then
								goto .bad
							end
						end
					end
					a3 = a2
					a3 += 1
				end
				a2 += 1
			end
			t1 = a2
			t1 -= a3
			if t1 == 2 then
				t0 = mem8[a0 + a3]
				if t0 == '.' then
					t1 = a3
					t1 += 1
					t0 = mem8[a0 + t1]
					if t0 == '.' then
						goto .bad
					end
				end
			end
			a0 = defs.NK_TY_NAME
			a1 := line
			invoke alloc_node
			if result == 0 then
				goto .done
			end
			item := result
			a0 := item
			invoke node_ptr
			addr.near @t0, s_embed_byte
			mem64[result + defs.AstNode.ptr] = t0
			t0 = 2
			mem64[result + defs.AstNode.len] = t0
			a0 = defs.NK_TY_PTR
			a1 := line
			invoke alloc_node
			if result == 0 then
				goto .done
			end
			mem64[stack + frame.pointer] = result
			a0 := result
			invoke node_ptr
			mem32[result + defs.AstNode.a] = item:32
			t0 = defs.NFLG_CONST_PTR
			mem32[result + defs.AstNode.flags] = t0:32
			a0 = defs.NK_TY_NAME
			a1 := line
			invoke alloc_node
			if result == 0 then
				goto .done
			end
			mem64[stack + frame.length] = result
			a0 := result
			invoke node_ptr
			addr.near @t0, s_embed_len
			mem64[result + defs.AstNode.ptr] = t0
			t0 = 5
			mem64[result + defs.AstNode.len] = t0
			a0 = defs.NK_FUNC_DECL
			a1 := line
			invoke alloc_node
			if result == 0 then
				goto .done
			end
			item := result
			a0 := item
			invoke node_ptr
			t0 = mem64[name + defs.Token.ptr]
			mem64[result + defs.AstNode.ptr] = t0
			t0 = mem32[name + defs.Token.len]
			mem64[result + defs.AstNode.len] = t0
			movi @t0, defs.NFLG_EMBED | defs.NFLG_HAS_RET2
			t0 |= flags_in
			mem32[result + defs.AstNode.flags] = t0:32
			t0 = mem64[stack + frame.pointer]
			mem32[result + defs.AstNode.b] = t0:32
			t0 = mem64[stack + frame.length]
			mem32[result + defs.AstNode.op] = t0:32
			mem64[result + defs.AstNode.val] = path
			result := item
			goto .done
		.bad:
			a0 := line
			addr.near @a1, m_embed
			invoke hsys.diag_err
			result = 0
		.done:
		end
		ret
	end

contract image_field
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
	stack_net 0
end
align 4
image_field:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let pointer @ abi.s0, length @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
		pointer := a0
		length := a1
		addr.near @a2, s_image_entry
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_ENTRY
			goto .done
		end
		a0 := pointer
		a1 := length
		addr.near @a2, s_image_align
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_ALIGN
			goto .done
		end
		a0 := pointer
		a1 := length
		addr.near @a2, s_image_imports
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_IMPORTS
			goto .done
		end
		a0 := pointer
		a1 := length
		addr.near @a2, s_image_import_start
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_IMPORT_START
			goto .done
		end
		a0 := pointer
		a1 := length
		addr.near @a2, s_image_import_end
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_IMPORT_END
			goto .done
		end
		a0 := pointer
		a1 := length
		addr.near @a2, s_image_iat_start
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_IAT_START
			goto .done
		end
		a0 := pointer
		a1 := length
		addr.near @a2, s_image_iat_end
		invoke hsys.streq_cstr
		if result ~= 0 then
			result = defs.IMAGE_IAT_END
			goto .done
		end
		result = 0
	.done:
		end
		ret
	end

contract parse_image
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
parse_image:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let line @ abi.s0, head @ abi.s1, tail @ abi.s2, seen @ abi.s3, field @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(key: u64, kind: u64, value: u64, member: u64, pos: u64), align 16
			line := a0
			head = 0
			tail = 0
			seen = 0
			invoke advance
			t0 = mem64[state + defs.State.parse_depth]
			if t0 ~= 0 then
				a0 := line
				addr.near @a1, m_image_top
				invoke hsys.diag_err
			end
		.loop:
			invoke skip_semis
			invoke peek_kind
			if result == defs.TK_EOF then
				goto .finish
			end
			invoke peek_kw
			if result == defs.KW_END then
				goto .finish
			end
			t0 = mem64[state + defs.State.tok_pos]
			mem64[stack + frame.pos] = t0
			invoke cur_tok
			mem64[stack + frame.key] = result
			t0 = mem64[stack + frame.key]
			t0 = mem32[t0 + defs.Token.kind]
			if t0 ~= defs.TK_IDENT then
				goto .bad_field
			end
			a2 = mem64[stack + frame.key]
			a0 = mem64[a2 + defs.Token.ptr]
			a1 = mem32[a2 + defs.Token.len]
			invoke image_field
			if result == 0 then
				goto .bad_field
			end
			mem64[stack + frame.kind] = result
			t0 = 1
			result -= 1
			t0 <<= result
			t1 := seen
			t1 &= t0
			if t1 ~= 0 then
				goto .bad_field
			end
			seen |= t0
			invoke advance
			a0 = defs.TK_EQ
			addr.near @a1, m_exp_eq
			invoke expect
			invoke cur_tok
			field := result
			t0 = mem64[stack + frame.kind]
			if t0 == defs.IMAGE_ALIGN then
				t0 = mem32[field + defs.Token.kind]
				if t0 ~= defs.TK_INT then
					goto .bad_value
				end
				t0 = mem32[field + defs.Token.flags]
				t0 &= defs.TFLG_OVERFLOW
				if t0 ~= 0 then
					goto .bad_align
				end
				t0 = mem64[field + defs.Token.val]
				if t0 == 0 then
					goto .bad_align
				end
				movi @t1, 0x400000
				if t0 >u t1 then
					goto .bad_align
				end
				t1 := t0
				t1 -= 1
				t1 &= t0
				if t1 ~= 0 then
					goto .bad_align
				end
				a0 = defs.NK_INT_LIT
				a1 = mem32[field + defs.Token.line]
				invoke alloc_node
				mem64[stack + frame.value] = result
				if result ~= 0 then
					a0 := result
					invoke node_ptr
					t0 = mem64[field + defs.Token.val]
					mem64[result + defs.AstNode.val] = t0
				end
				invoke advance
			else
				t0 = mem32[field + defs.Token.kind]
				if t0 ~= defs.TK_IDENT then
					goto .bad_value
				end
				a0 = defs.NK_IDENT
				a1 = mem32[field + defs.Token.line]
				invoke alloc_node
				mem64[stack + frame.value] = result
				if result ~= 0 then
					a0 := result
					invoke node_ptr
					t0 = mem64[field + defs.Token.ptr]
					mem64[result + defs.AstNode.ptr] = t0
					t0 = mem32[field + defs.Token.len]
					mem64[result + defs.AstNode.len] = t0
				end
				invoke advance
				invoke peek_kind
				if result == defs.TK_DOT then
					invoke advance
					invoke cur_tok
					field := result
					t0 = mem32[field + defs.Token.kind]
					if t0 ~= defs.TK_IDENT then
						goto .bad_value
					end
					a0 = defs.NK_IDENT
					a1 = mem32[field + defs.Token.line]
					invoke alloc_node
					mem64[stack + frame.member] = result
					if result ~= 0 then
						a0 := result
						invoke node_ptr
						t0 = mem64[field + defs.Token.ptr]
						mem64[result + defs.AstNode.ptr] = t0
						t0 = mem32[field + defs.Token.len]
						mem64[result + defs.AstNode.len] = t0
					end
					a0 = mem64[stack + frame.value]
					invoke node_ptr
					t0 = mem64[stack + frame.member]
					mem32[result + defs.AstNode.a] = t0:32
					invoke advance
				end
			end
			a0 = defs.NK_RECORD_FIELD
			t0 = mem64[stack + frame.key]
			a1 = mem32[t0 + defs.Token.line]
			invoke alloc_node
			field := result
			if field ~= 0 then
				a0 := field
				invoke node_ptr
				t0 = mem64[stack + frame.key]
				t0 = mem64[t0 + defs.Token.ptr]
				mem64[result + defs.AstNode.ptr] = t0
				t0 = mem64[stack + frame.key]
				t0 = mem32[t0 + defs.Token.len]
				mem64[result + defs.AstNode.len] = t0
				t0 = mem64[stack + frame.kind]
				mem32[result + defs.AstNode.op] = t0:32
				t0 = mem64[stack + frame.value]
				mem32[result + defs.AstNode.a] = t0:32
				if head == 0 then
					head := field
				else
					a0 := tail
					invoke node_ptr
					mem32[result + defs.AstNode.next] = field:32
				end
				tail := field
			end
			goto .loop
		.bad_field:
			a0 = mem64[stack + frame.key]
			a0 = mem32[a0 + defs.Token.line]
			addr.near @a1, m_image_field
			invoke hsys.diag_err
			goto .recover
		.bad_value:
			a0 = mem32[field + defs.Token.line]
			addr.near @a1, m_image_value
			invoke hsys.diag_err
			goto .recover
		.bad_align:
			a0 = mem32[field + defs.Token.line]
			addr.near @a1, m_image_align
			invoke hsys.diag_err
		.recover:
			t0 = mem64[state + defs.State.tok_pos]
			t1 = mem64[stack + frame.pos]
			if t0 == t1 then
				invoke peek_kind
				if result == defs.TK_EOF then
					goto .finish
				end
				invoke peek_kw
				if result == defs.KW_END then
					goto .finish
				end
				invoke advance
			end
			goto .loop
		.finish:
			a0 = defs.KW_END
			addr.near @a1, m_exp_end
			invoke expect_kw
			t0 := seen
			t0 &= 1
			if t0 == 0 then
				a0 := line
				addr.near @a1, m_image_entry
				invoke hsys.diag_err
			end
			a0 = defs.NK_IMAGE
			a1 := line
			invoke alloc_node
			field := result
			if field ~= 0 then
				a0 := field
				invoke node_ptr
				mem32[result + defs.AstNode.a] = head:32
			end
			result := field
		end
		ret
	end

// top_decl() -> decl_id: ret0
top_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_a @ abi.s1, s_b @ abi.s2, s_c @ abi.s3, s_nid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ptr: u64, len: u64, fptr: u64, flen: u64, fline: u64, fty: u64, sflg: u64, pos: u64, rattrs: u8[24]), align 16
            invoke peek_line
            s_line := r0
            invoke peek_kw
            if r0 == defs.KW_NONE then
                invoke cur_tok
                t0 := r0
                t1 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_image_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        a0 := s_line
                        invoke parse_image
                        goto .ret
                    end
                end
                r0 = defs.KW_NONE
            end

            // const <name> [: <Type>] = <expr>  |  const assert(<expr>)  |  const if ... end
            if r0 == defs.KW_CONST then
                invoke advance
                invoke peek_kw
                if r0 == defs.KW_IF then
                    a0 = 1
                    a1 := s_line
                    invoke const_if_top
                    goto .ret
                end
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_assert
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        a0 = defs.TK_LPAREN
                        addr.near @a1, m_exp_lparen
                        invoke expect
                        a0 = 1
                        invoke expr
                        s_a := r0
                        a0 = defs.TK_RPAREN
                        addr.near @a1, m_exp_rparen
                        invoke expect
                        a0 = defs.NK_CONST_ASSERT
                        a1 := s_line
                        invoke alloc_node
                        s_nid := r0
                        if s_nid ~= 0 then
                            a0 := s_nid
                            invoke node_ptr
                            mem32[r0 + defs.AstNode.a] = s_a:32
                        end
                        r0 := s_nid
                        goto .ret
                    end
                    invoke cur_tok
                    t0 := r0
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end

                s_a = 0
                invoke peek_kind
                if r0 == defs.TK_COLON then
                    invoke advance
                    invoke type_expr
                    s_a := r0
                end
                a0 = defs.TK_EQ
                addr.near @a1, m_exp_eq
                invoke expect
			invoke peek_kind
			if r0 == defs.TK_LBRACE then
				invoke advance
				a0 = defs.TK_RBRACE
				invoke _expr_list
				s_b := r0
				a0 = defs.TK_RBRACE
				addr.near @a1, m_exp_rbrace
				invoke expect
				t0 = 1
			else
				a0 = 1
				invoke expr
				s_b := r0
				t0 = 0
			end
			mem64[stack + frame.fty] = t0
                invoke _name_exceptions
                s_c := r0
                a0 = defs.NK_CONST_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
				t0 = mem64[stack + frame.fty]
				mem32[r0 + defs.AstNode.op] = t0:32
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                    mem32[r0 + defs.AstNode.flags] = s_c:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // enum <Name>: <IntType> <Variant> [= <expr>] ... end
            if r0 == defs.KW_ENUM then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                a0 = defs.TK_COLON
                addr.near @a1, m_exp_colon
                invoke expect
                invoke type_expr
                mem64[stack + frame.fty] = r0   // underlying type node
                s_a = 0                         // variant head
                s_b = 0                         // variant tail
            .enum_loop:
                invoke skip_semis
                invoke peek_kind
                if r0 == defs.TK_EOF then
                    goto .enum_done
                end
                invoke peek_kw
                if r0 == defs.KW_END then
                    goto .enum_done
                end
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.line]
                mem64[stack + frame.fline] = t1
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.fptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.flen] = t1
                    invoke advance
                else
                    a0 = mem64[stack + frame.fline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    invoke advance
                    goto .enum_loop
                end
                s_nid = 0
                invoke peek_kind
                if r0 == defs.TK_EQ then
                    invoke advance
                    a0 = 1
                    invoke expr
                    s_nid := r0
                end
                a0 = defs.NK_ENUM_VARIANT
                a1 = mem64[stack + frame.fline]
                invoke alloc_node
                s_c := r0
                if s_c ~= 0 then
                    a0 := s_c
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_nid:32
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                    if s_a == 0 then
                        s_a := s_c
                        s_b := s_c
                    else
                        a0 := s_b
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.next] = s_c:32
                        s_b := s_c
                    end
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                end
                goto .enum_loop
            .enum_done:
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                a0 = defs.NK_ENUM_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0 = mem64[stack + frame.fty]
                    mem32[r0 + defs.AstNode.a] = t0:32
                    mem32[r0 + defs.AstNode.b] = s_a:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // struct <Name> [, packed] <field>: <Type> ... end
            if r0 == defs.KW_STRUCT then
                invoke advance
                t0 = 0
                mem64[stack + frame.sflg] = t0
            .struct_common:
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_packed
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.sflg]
                            t0 |= defs.NFLG_PACKED
                            mem64[stack + frame.sflg] = t0
                            invoke advance
                        else
                            a0 := s_line
                            addr.near @a1, m_exp_packed
                            invoke hsys.diag_err
                            invoke advance
                        end
                    else
                        a0 := s_line
                        addr.near @a1, m_exp_packed
                        invoke hsys.diag_err
                    end
                end
                s_a = 0
                s_b = 0
            .field_loop:
                invoke skip_semis
                invoke peek_kind
                if r0 == defs.TK_EOF then
                    goto .field_done
                end
                invoke peek_kw
                if r0 == defs.KW_END then
                    goto .field_done
                end
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.line]
                mem64[stack + frame.fline] = t1
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.fptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.flen] = t1
                    invoke advance
                else
                    a0 = mem64[stack + frame.fline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    invoke advance
                    goto .field_loop
                end
                a0 = defs.TK_COLON
                addr.near @a1, m_exp_colon
                invoke expect
                invoke type_expr
                mem64[stack + frame.fty] = r0
                a0 = defs.NK_FIELD_DECL
                a1 = mem64[stack + frame.fline]
                invoke alloc_node
                s_c := r0
                if s_c ~= 0 then
                    a0 := s_c
                    invoke node_ptr
                    t0 = mem64[stack + frame.fty]
                    mem32[r0 + defs.AstNode.a] = t0:32
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                    if s_a == 0 then
                        s_a := s_c
                        s_b := s_c
                    else
                        a0 := s_b
                        invoke node_ptr
                        mem32[r0 + defs.AstNode.next] = s_c:32
                        s_b := s_c
                    end
                end
                invoke peek_kind
                if r0 == defs.TK_COMMA then
                    invoke advance
                end
                goto .field_loop
            .field_done:
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                a0 = defs.NK_STRUCT_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    t0 = mem64[stack + frame.sflg]
                    mem32[r0 + defs.AstNode.flags] = t0:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // export "c" function ...  |  export function|struct|enum|const ...
            if r0 == defs.KW_EXPORT then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_STR then
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_abi_c
                    invoke hsys.streq_cstr
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_bad_export
                        invoke hsys.diag_err
                    end
                    invoke advance
					invoke peek_kind
					if r0 == defs.TK_IDENT then
						s_c = defs.LINK_C_ALIAS
						invoke cur_tok
						s_b := r0
						invoke advance
						a0 = defs.TK_EQ
						addr.near @a1, m_exp_eq
						invoke expect
						goto .qualified_member
					end
                    a0 = defs.KW_FUNCTION
                    addr.near @a1, m_exp_fn
                    invoke expect_kw
                    a0 = defs.NFLG_EXPORT_C | defs.NFLG_EXPORT
                    a1 := s_line
                    invoke func_decl
                    goto .ret
                end
                invoke peek_kw
                if r0 == defs.KW_FUNCTION then
                    invoke advance
                    a0 = defs.NFLG_EXPORT
                    a1 := s_line
                    invoke func_decl
                    goto .ret
                elseif r0 == defs.KW_EXTERN then
                    goto .exp_decl
                elseif r0 == defs.KW_STRUCT then
                    goto .exp_decl
                elseif r0 == defs.KW_ENUM then
                    goto .exp_decl
                elseif r0 == defs.KW_PIN then
                    goto .exp_decl
                elseif r0 == defs.KW_SHADER then
                    goto .exp_decl
                elseif r0 == defs.KW_IMPORT then
                    goto .exp_decl
                elseif r0 == defs.KW_CONST then
                .exp_decl:
                    invoke top_decl
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_FUNC_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t0 := t1
                            t0 &= defs.NFLG_EXTERN_C
                            if t0 == 0 then
                                a0 := s_line
                                addr.near @a1, m_bad_export
                                invoke hsys.diag_err
								r0 = 0
                                goto .ret
                            end
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_STRUCT_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_ENUM_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_CONST_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_TYPE_ALIAS then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_PIN_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_SHADER_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        elseif t0 == defs.NK_IMPORT_DECL then
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_EXPORT
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        else
                            a0 := s_line
                            addr.near @a1, m_bad_export
                            invoke hsys.diag_err
                        end
                    end
                    r0 := s_nid
                    goto .ret
                else
                    // Check contextual `export inline function ...` or `export noinline function ...` (next token must be KW_FUNCTION)
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_inline_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t0 = mem64[state + defs.State.tok_pos]
                            t0 += 1
                            t1 = mem64[state + defs.State.tok_cnt]
                            if t0 <u t1 then
                                t0 <<= 6
                                t1 = mem64[state + defs.State.toks]
                                t0 += t1
                                t1:32 = mem32[t0 + defs.Token.kind]
                                if t1 == defs.TK_KW then
                                    t1:32 = mem32[t0 + defs.Token.sub]
                                    if t1 == defs.KW_FUNCTION then
                                        invoke advance          // consume 'inline'
                                        invoke advance          // consume 'function'
                                        movi @a0, defs.NFLG_EXPORT | defs.NFLG_INLINE
                                        a1 := s_line
                                        invoke func_decl
                                        goto .ret
                                    end
                                end
                            end
                        end
                        invoke cur_tok
                        t0 := r0
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_noinline_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t0 = mem64[state + defs.State.tok_pos]
                            t0 += 1
                            t1 = mem64[state + defs.State.tok_cnt]
                            if t0 <u t1 then
                                t0 <<= 6
                                t1 = mem64[state + defs.State.toks]
                                t0 += t1
                                t1:32 = mem32[t0 + defs.Token.kind]
                                if t1 == defs.TK_KW then
                                    t1:32 = mem32[t0 + defs.Token.sub]
                                    if t1 == defs.KW_FUNCTION then
                                        invoke advance          // consume 'noinline'
                                        invoke advance          // consume 'function'
                                        movi @a0, defs.NFLG_EXPORT | defs.NFLG_NOINLINE
                                        a1 := s_line
                                        invoke func_decl
                                        goto .ret
                                    end
                                end
                            end
                        end
                    end
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_embed
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        a0 := s_line
                        a1 = defs.NFLG_EXPORT
                        invoke embed_decl
                        goto .ret
                    end
                    // Check contextual `export type <Ident> = <Type>` or `export union <Ident> ... end`
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_type_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            goto .exp_decl
                        end
                        invoke cur_tok
                        t0 := r0
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_union_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            goto .exp_decl
                        end
                        invoke cur_tok
                        t0 := r0
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_from_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            invoke advance
                            a0 := s_line
                            invoke parse_export_from
                            goto .ret
                        end
                    end
                    a0 := s_line
                    addr.near @a1, m_bad_export
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
            end

            // pin <name>: <Type> [@ abi.s5 | @ <abi>:<reg>, ...]
            if r0 == defs.KW_PIN then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                a0 = defs.TK_COLON
                addr.near @a1, m_exp_colon
                invoke expect
                invoke type_expr
                s_a := r0
                s_b = 0
                invoke peek_kind
                if r0 == defs.TK_AT then
                    invoke advance
                    // Check `@ abi.s5` shorthand -> default 6-ABI r15/x28 mapping (s_b = 0)
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        a0 = mem64[t0 + defs.Token.ptr]
                        a1:32 = mem32[t0 + defs.Token.len]
                        addr.near @a2, s_abi_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            invoke advance
                            a0 = defs.TK_DOT
                            addr.near @a1, m_exp_dot
                            invoke expect
                            invoke cur_tok
                            t0 := r0
                            t1:32 = mem32[t0 + defs.Token.kind]
                            if t1 == defs.TK_IDENT then
                                a0 = mem64[t0 + defs.Token.ptr]
                                a1:32 = mem32[t0 + defs.Token.len]
                                addr.near @a2, s_s5_reg
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    invoke advance
                                    goto .pin_done_spec
                                end
                            end
                            a0 := s_line
                            addr.near @a1, m_exp_abi_s5
                            invoke hsys.diag_err
                            goto .pin_done_spec
                        end
                    end
                    // Explicit `@ <abi>:<reg> (, <abi>:<reg>)*` slice
                    invoke cur_tok
                    t0 = mem64[r0 + defs.Token.ptr]
                    mem64[stack + frame.fptr] = t0
                    mem64[stack + frame.flen] = t0
                .pin_spec_lp:
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 ~= defs.TK_IDENT then
                        a0 := s_line
                        addr.near @a1, m_exp_ident
                        invoke hsys.diag_err
                        goto .pin_spec_end
                    end
                    invoke advance
                    a0 = defs.TK_COLON
                    addr.near @a1, m_exp_colon
                    invoke expect
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 ~= defs.TK_IDENT then
                        a0 := s_line
                        addr.near @a1, m_exp_ident
                        invoke hsys.diag_err
                        goto .pin_spec_end
                    end
                    t1 = mem64[t0 + defs.Token.ptr]
                    a0:32 = mem32[t0 + defs.Token.len]
                    t1 += a0
                    mem64[stack + frame.flen] = t1
                    invoke advance
                    invoke peek_kind
                    if r0 == defs.TK_COMMA then
                        invoke advance
                        goto .pin_spec_lp
                    end
                .pin_spec_end:
                    a0 = defs.NK_RAW_ASM
                    a1 := s_line
                    invoke alloc_node
                    s_b := r0
                    if s_b ~= 0 then
                        a0 := s_b
                        invoke node_ptr
                        t0 = mem64[stack + frame.fptr]
                        mem64[r0 + defs.AstNode.ptr] = t0
                        t1 = mem64[stack + frame.flen]
                        t1 -= t0
                        mem64[r0 + defs.AstNode.len] = t1
                    end
                .pin_done_spec:
                end
                a0 = defs.NK_PIN_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    mem32[r0 + defs.AstNode.b] = s_b:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // function ...
            if r0 == defs.KW_FUNCTION then
                invoke advance
                a0 = 0
                a1 := s_line
                invoke func_decl
                goto .ret
            end

            // extern "c"|"asm" function ...
            if r0 == defs.KW_EXTERN then
                invoke advance
                s_a = 0
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_STR then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                    a0 = mem64[stack + frame.ptr]
                    a1 = mem64[stack + frame.len]
                    addr.near @a2, s_abi_c
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        s_a = defs.NFLG_EXTERN_C
                    else
                        a0 = mem64[stack + frame.ptr]
                        a1 = mem64[stack + frame.len]
                        addr.near @a2, s_abi_asm
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            s_a = defs.NFLG_EXTERN_ASM
                        else
                            a0 := s_line
                            addr.near @a1, m_bad_extern
                            invoke hsys.diag_err
                            s_a = defs.NFLG_EXTERN_C
                        end
                    end
                else
                    a0 := s_line
                    addr.near @a1, m_exp_str
                    invoke hsys.diag_err
                    s_a = defs.NFLG_EXTERN_C
                end
                a0 = defs.KW_FUNCTION
                addr.near @a1, m_exp_fn
                invoke expect_kw
                a0 := s_a
                a1 := s_line
                invoke func_decl
                goto .ret
            end

            // import "path" [as alias] [require ^M.m[.p]]
            if r0 == defs.KW_IMPORT then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_STR then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_str
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                invoke peek_kw
                if r0 == defs.KW_AS then
                    invoke advance
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_IDENT then
                        t1 = mem64[t0 + defs.Token.ptr]
                        mem64[stack + frame.fptr] = t1
                        t1:32 = mem32[t0 + defs.Token.len]
                        mem64[stack + frame.flen] = t1
                        invoke advance
                    else
                        a0 := s_line
                        addr.near @a1, m_exp_ident
                        invoke hsys.diag_err
                        t0 = 0
                        mem64[stack + frame.fptr] = t0
                        mem64[stack + frame.flen] = t0
                    end
                else
                    a0 = mem64[stack + frame.ptr]
                    a1 = mem64[stack + frame.len]
                    invoke derive_path_alias
                    mem64[stack + frame.fptr] = r0
                    mem64[stack + frame.flen] = r1
                end
                s_b = 0
                invoke peek_kind
                if r0 == defs.TK_IDENT then
                    invoke cur_tok
                    t0 := r0
                    a0 = mem64[t0 + defs.Token.ptr]
                    a1:32 = mem32[t0 + defs.Token.len]
                    addr.near @a2, s_require_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        invoke advance
                        a0 := s_line
                        invoke parse_require_ver
                        s_b := r0
                    end
                end
                a0 = defs.NK_IDENT
                a1 := s_line
                invoke alloc_node
                s_a := r0
                if s_a ~= 0 then
                    a0 := s_a
                    invoke node_ptr
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                a0 = defs.NK_IMPORT_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                    mem64[r0 + defs.AstNode.val] = s_b
                end
                r0 := s_nid
                goto .ret
            end

			// link module.symbol | export "c" name = module.function
			if r0 == defs.KW_NONE then
				invoke cur_tok
				t0 = mem32[r0 + defs.Token.kind]
				if t0 == defs.TK_IDENT then
					a1 = mem32[r0 + defs.Token.len]
					a0 = mem64[r0 + defs.Token.ptr]
					addr.near @a2, s_link_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						s_b = 0
						s_c = defs.LINK_SYMBOL
						invoke advance
						goto .qualified_member
					end
				end
				r0 = defs.KW_NONE
			end
            // emit alias.region  |  emit shader_name as target
            if r0 == defs.KW_EMIT then
				s_b = 0
				s_c = defs.PLACE_REGION
                invoke advance
			.qualified_member:
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
				if s_c ~= defs.PLACE_REGION then
					goto .member_dot
				end
                invoke peek_kw
                if r0 == defs.KW_AS then
                    invoke advance
                    a0 := s_line
                    a1 = 0
                    a2 = 0
                    a3 = mem64[stack + frame.ptr]
                    a4 = mem64[stack + frame.len]
                    invoke shader_emit_tail
                    goto .ret
                end
				invoke peek_kind
				if r0 ~= defs.TK_DOT then
					s_a = 0
					goto .emit_decl
				end
			.member_dot:
                a0 = defs.TK_DOT
                addr.near @a1, m_exp_dot
                invoke expect
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.fptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.flen] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.fptr] = t0
                    mem64[stack + frame.flen] = t0
                end
                a0 = defs.NK_IDENT
                a1 := s_line
                invoke alloc_node
                s_a := r0
                if s_a ~= 0 then
                    a0 := s_a
                    invoke node_ptr
                    t0 = mem64[stack + frame.fptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.flen]
                    mem64[r0 + defs.AstNode.len] = t0
                end
				if s_c == defs.LINK_C_ALIAS then
					a0 = defs.NK_IDENT
					a1 := s_line
					invoke alloc_node
					if r0 == 0 then
						r0 = 0
						goto .ret
					end
					s_nid := r0
					a0 := r0
					invoke node_ptr
					t0 = mem64[s_b + defs.Token.ptr]
					mem64[r0 + defs.AstNode.ptr] = t0
					t0 = mem32[s_b + defs.Token.len]
					mem64[r0 + defs.AstNode.len] = t0
					s_b := s_nid
				end
			.emit_decl:
                a0 = defs.NK_EMIT_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
					mem32[r0 + defs.AstNode.op] = s_c:32
					mem32[r0 + defs.AstNode.b] = s_b:32
                end
                r0 := s_nid
                goto .ret
            end

            // region <name> ... end
            if r0 == defs.KW_REGION then
                a0 := s_line
                invoke enter_depth
                if r0 == 0 then
                    goto .ret
                end
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_IDENT then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                addr_stack @a0, frame.rattrs
                invoke parse_region_attrs
                s_a = 0
                s_b = 0
            .reg_loop:
                invoke skip_semis
                invoke peek_kind
                if r0 == defs.TK_EOF then
                    goto .reg_done
                end
                invoke peek_kw
                if r0 == defs.KW_END then
                    goto .reg_done
                end
                t0 = mem64[state + defs.State.tok_pos]
                mem64[stack + frame.pos] = t0
                invoke top_decl
                s_c := r0
                if s_c ~= 0 then
                    a0 := s_c
                    invoke node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_MOD_VERSION then
                        a0:32 = mem32[r0 + defs.AstNode.line]
                        addr.near @a1, m_mv_in_reg
                        invoke hsys.diag_err
                    else
                        if s_a == 0 then
                            s_a := s_c
                            s_b := s_c
                        else
                            a0 := s_b
                            invoke node_ptr
                            mem32[r0 + defs.AstNode.next] = s_c:32
                            s_b := s_c
                        end
                    end
                end
                t0 = mem64[state + defs.State.tok_pos]
                t1 = mem64[stack + frame.pos]
                if t0 == t1 then
                    invoke advance
                end
                goto .reg_loop
            .reg_done:
                a0 = defs.KW_END
                addr.near @a1, m_exp_end
                invoke expect_kw
                a0 = defs.NK_REGION_DECL
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.a] = s_a:32
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                    addr_stack @t1, frame.rattrs
                    t0 = mem64[t1]
                    mem32[r0 + defs.AstNode.op] = t0:32
                    t0 = mem64[t1 + 8]
                    mem64[r0 + defs.AstNode.val] = t0
                    t0 = mem64[t1 + 16]
                    mem32[r0 + defs.AstNode.b] = t0:32
                end
                invoke leave_depth
                r0 := s_nid
                goto .ret
            end

            // asm [=[ ... ]=]
            if r0 == defs.KW_ASM then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_RAW then
                    t1 = mem64[t0 + defs.Token.ptr]
                    mem64[stack + frame.ptr] = t1
                    t1:32 = mem32[t0 + defs.Token.len]
                    mem64[stack + frame.len] = t1
                    invoke advance
                else
                    a0 := s_line
                    addr.near @a1, m_exp_raw
                    invoke hsys.diag_err
                    t0 = 0
                    mem64[stack + frame.ptr] = t0
                    mem64[stack + frame.len] = t0
                end
                a0 = defs.NK_RAW_ASM
                a1 := s_line
                invoke alloc_node
                s_nid := r0
                if s_nid ~= 0 then
                    a0 := s_nid
                    invoke node_ptr
                    t0 = mem64[stack + frame.ptr]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.len]
                    mem64[r0 + defs.AstNode.len] = t0
                end
                r0 := s_nid
                goto .ret
            end

            // shader compute <name>, local=(lx, ly, lz) ... end
            if r0 == defs.KW_SHADER then
                a0 := s_line
                invoke shader_decl
                goto .ret
            end

            // Contextual `namespace <Name> ... end`, `type <Name> = <Type>`, or `<lbl>: emit ...`
            invoke peek_kind
            if r0 == defs.TK_IDENT then
                // Contextual `inline function ...` or `noinline function ...` (only when NEXT token is KW_FUNCTION)
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_inline_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 1
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_KW then
                            t1:32 = mem32[t0 + defs.Token.sub]
                            if t1 == defs.KW_FUNCTION then
                                invoke advance          // consume 'inline'
                                invoke advance          // consume 'function'
                                movi @a0, defs.NFLG_INLINE
                                a1 := s_line
                                invoke func_decl
                                goto .ret
                            end
                        end
                    end
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_noinline_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 1
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_KW then
                            t1:32 = mem32[t0 + defs.Token.sub]
                            if t1 == defs.KW_FUNCTION then
                                invoke advance          // consume 'noinline'
                                invoke advance          // consume 'function'
                                movi @a0, defs.NFLG_NOINLINE
                                a1 := s_line
                                invoke func_decl
                                goto .ret
                            end
                        end
                    end
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_mod_ver_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance          // consume 'module_version'
                    s_a = 1
                    s_a <<= 48
                    // Major
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 ~= defs.TK_INT then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1:32 = mem32[t0 + defs.Token.flags]
                    t1 &= defs.TFLG_OVERFLOW
                    if t1 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1 = mem64[t0 + defs.Token.val]
                    movi @t0, 65535
                    if t1 >u t0 then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1 <<= 32
                    s_a |= t1
                    invoke advance
                    a0 = defs.TK_COMMA
                    addr.near @a1, m_exp_comma
                    invoke expect
                    // Minor
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 ~= defs.TK_INT then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1:32 = mem32[t0 + defs.Token.flags]
                    t1 &= defs.TFLG_OVERFLOW
                    if t1 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1 = mem64[t0 + defs.Token.val]
                    movi @t0, 65535
                    if t1 >u t0 then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1 <<= 16
                    s_a |= t1
                    invoke advance
                    a0 = defs.TK_COMMA
                    addr.near @a1, m_exp_comma
                    invoke expect
                    // Patch
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 ~= defs.TK_INT then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1:32 = mem32[t0 + defs.Token.flags]
                    t1 &= defs.TFLG_OVERFLOW
                    if t1 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    t1 = mem64[t0 + defs.Token.val]
                    movi @t0, 65535
                    if t1 >u t0 then
                        a0 := s_line
                        addr.near @a1, m_mv_int
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    s_a |= t1
                    invoke advance
                    a0 = defs.NK_MOD_VERSION
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem64[r0 + defs.AstNode.val] = s_a
                    end
                    r0 := s_nid
                    goto .ret
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_embed
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    a0 := s_line
                    a1 = 0
                    invoke embed_decl
                    goto .ret
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_ns_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 1
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_IDENT then
                            a0 := s_line
                            invoke enter_depth
                            if r0 == 0 then
                                goto .ret
                            end
                            invoke advance          // consume 'namespace'
                            invoke cur_tok
                            t0 := r0
                            t1 = mem64[t0 + defs.Token.ptr]
                            mem64[stack + frame.ptr] = t1
                            t1:32 = mem32[t0 + defs.Token.len]
                            mem64[stack + frame.len] = t1
                            invoke advance          // consume ns name
                            s_a = 0
                            s_b = 0
                        .ns_loop:
                            invoke skip_semis
                            invoke peek_kind
                            if r0 == defs.TK_EOF then
                                goto .ns_done
                            end
                            invoke peek_kw
                            if r0 == defs.KW_END then
                                goto .ns_done
                            end
                            t0 = mem64[state + defs.State.tok_pos]
                            mem64[stack + frame.pos] = t0
                            invoke top_decl
                            s_c := r0
                            if s_c ~= 0 then
                                if s_a == 0 then
                                    s_a := s_c
                                    s_b := s_c
                                else
                                    a0 := s_b
                                    invoke node_ptr
                                    mem32[r0 + defs.AstNode.next] = s_c:32
                                    s_b := s_c
                                end
                            end
                            t0 = mem64[state + defs.State.tok_pos]
                            t1 = mem64[stack + frame.pos]
                            if t0 == t1 then
                                invoke advance
                            end
                            goto .ns_loop
                        .ns_done:
                            a0 = defs.KW_END
                            addr.near @a1, m_exp_end
                            invoke expect_kw
                            a0 = defs.NK_NAMESPACE
                            a1 := s_line
                            invoke alloc_node
                            s_nid := r0
                            if s_nid ~= 0 then
                                a0 := s_nid
                                invoke node_ptr
                                mem32[r0 + defs.AstNode.a] = s_a:32
                                t0 = mem64[stack + frame.ptr]
                                mem64[r0 + defs.AstNode.ptr] = t0
                                t0 = mem64[stack + frame.len]
                                mem64[r0 + defs.AstNode.len] = t0
                            end
                            invoke leave_depth
                            r0 := s_nid
                            goto .ret
                        end
                    end
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_union_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 1
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_IDENT then
                            invoke advance          // consume 'union'
                            movi @t0, defs.NFLG_UNION
                            mem64[stack + frame.sflg] = t0
                            goto .struct_common
                        end
                    end
                end
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_type_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[state + defs.State.tok_pos]
                    t0 += 2
                    t1 = mem64[state + defs.State.tok_cnt]
                    if t0 <u t1 then
                        t0 = mem64[state + defs.State.tok_pos]
                        t0 += 1
                        t0 <<= 6
                        t1 = mem64[state + defs.State.toks]
                        t0 += t1
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_IDENT then
                            t1:32 = mem32[t0 + 64 + defs.Token.kind]
                            if t1 == defs.TK_EQ then
                                invoke advance          // consume 'type'
                                invoke cur_tok
                                t0 := r0
                                t1 = mem64[t0 + defs.Token.ptr]
                                mem64[stack + frame.ptr] = t1
                                t1:32 = mem32[t0 + defs.Token.len]
                                mem64[stack + frame.len] = t1
                                invoke advance          // consume alias name
                                invoke advance          // consume '='
                                t0 = 0
                                mem64[stack + frame.sflg] = t0
                                invoke cur_tok
                                t0 := r0
                                t1:32 = mem32[t0 + defs.Token.kind]
                                if t1 == defs.TK_IDENT then
                                    a0 = mem64[t0 + defs.Token.ptr]
                                    a1:32 = mem32[t0 + defs.Token.len]
                                    addr.near @a2, s_distinct
                                    invoke hsys.streq_cstr
                                    if r0 ~= 0 then
                                        invoke advance
                                        movi @t0, defs.NFLG_DISTINCT
                                        mem64[stack + frame.sflg] = t0
                                    end
                                end
                                invoke type_expr
                                s_a := r0
                                a0 = defs.NK_TYPE_ALIAS
                                a1 := s_line
                                invoke alloc_node
                                s_nid := r0
                                if s_nid ~= 0 then
                                    a0 := s_nid
                                    invoke node_ptr
                                    mem32[r0 + defs.AstNode.a] = s_a:32
                                    t0 = mem64[stack + frame.sflg]
                                    mem32[r0 + defs.AstNode.flags] = t0:32
                                    t0 = mem64[stack + frame.ptr]
                                    mem64[r0 + defs.AstNode.ptr] = t0
                                    t0 = mem64[stack + frame.len]
                                    mem64[r0 + defs.AstNode.len] = t0
                                end
                                r0 := s_nid
                                goto .ret
                            end
                        end
                    end
                end
                // Check `align <int>` inside region / top-level
                invoke cur_tok
                t0 := r0
                a0 = mem64[t0 + defs.Token.ptr]
                a1:32 = mem32[t0 + defs.Token.len]
                addr.near @a2, s_align_dir
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    invoke advance
                    invoke cur_tok
                    t0 := r0
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_INT then
                        s_b = mem64[t0 + defs.Token.val]
                        t1:32 = mem32[t0 + defs.Token.flags]
                        t1 &= defs.TFLG_OVERFLOW
                        if t1 ~= 0 then
                            a0 := s_line
                            addr.near @a1, m_int_ovf
                            invoke hsys.diag_err
                        end
                        invoke advance
                    else
                        a0 := s_line
                        addr.near @a1, m_bad_top
                        invoke hsys.diag_err
                        s_b = 1
                    end
                    a0 = defs.NK_REGION_ALIGN
                    a1 := s_line
                    invoke alloc_node
                    s_nid := r0
                    if s_nid ~= 0 then
                        a0 := s_nid
                        invoke node_ptr
                        mem64[r0 + defs.AstNode.val] = s_b
                    end
                    r0 := s_nid
                    goto .ret
                end
                t0 = mem64[state + defs.State.tok_pos]
                t0 += 1
                t1 = mem64[state + defs.State.tok_cnt]
                if t0 <u t1 then
                    t0 <<= 6
                    t1 = mem64[state + defs.State.toks]
                    t0 += t1
                    t1:32 = mem32[t0 + defs.Token.kind]
                    if t1 == defs.TK_COLON then
                        invoke cur_tok
                        t0 := r0
                        t1 = mem64[t0 + defs.Token.ptr]
                        mem64[stack + frame.ptr] = t1
                        t1:32 = mem32[t0 + defs.Token.len]
                        mem64[stack + frame.len] = t1
                        invoke advance                  // consume label
                        invoke advance                  // consume ':'
                        a0 = defs.KW_EMIT
                        addr.near @a1, m_exp_emit
                        invoke expect_kw
                        invoke cur_tok
                        t0 := r0
                        t1:32 = mem32[t0 + defs.Token.kind]
                        if t1 == defs.TK_IDENT then
                            t1 = mem64[t0 + defs.Token.ptr]
                            mem64[stack + frame.fptr] = t1
                            t1:32 = mem32[t0 + defs.Token.len]
                            mem64[stack + frame.flen] = t1
                            invoke advance
                        else
                            a0 := s_line
                            addr.near @a1, m_exp_ident
                            invoke hsys.diag_err
                            t0 = 0
                            mem64[stack + frame.fptr] = t0
                            mem64[stack + frame.flen] = t0
                        end
                        a0 = defs.KW_AS
                        addr.near @a1, m_exp_as
                        invoke expect_kw
                        a0 := s_line
                        a1 = mem64[stack + frame.ptr]
                        a2 = mem64[stack + frame.len]
                        a3 = mem64[stack + frame.fptr]
                        a4 = mem64[stack + frame.flen]
                        invoke shader_emit_tail
                        goto .ret
                    end
                end
            end

            a0 := s_line
            addr.near @a1, m_bad_top
            invoke hsys.diag_err
            invoke advance
            r0 = 0
        .ret:
        end
        ret
    end

// ---- Explicit Re-Export Parser (`export from "<path>" [require M.m.p] { Name1, Name2, ... }`) ----

contract parse_export_from
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
parse_export_from:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_line @ abi.s0, s_head @ abi.s1, s_tail @ abi.s2, s_nid @ abi.s3, s_req @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pptr: u64, plen: u64, ap: u64, alen: u64, iline: u64, iptr: u64, ilen: u64, alias_nid: u64), align 16
			s_line := a0
			t0 = 0
			mem64[stack + frame.pptr] = t0
			mem64[stack + frame.plen] = t0
			s_req = 0
			s_head = 0
			s_tail = 0

			invoke cur_tok
			t0 := r0
			t1:32 = mem32[t0 + defs.Token.kind]
			if t1 == defs.TK_STR then
				t1 = mem64[t0 + defs.Token.ptr]
				mem64[stack + frame.pptr] = t1
				t1:32 = mem32[t0 + defs.Token.len]
				mem64[stack + frame.plen] = t1
				invoke advance
			else
				a0 := s_line
				addr.near @a1, m_exp_str
				invoke hsys.diag_err
			end

			// Optional `require M.m.p`
			invoke peek_kind
			if r0 == defs.TK_IDENT then
				invoke cur_tok
				t0 := r0
				a0 = mem64[t0 + defs.Token.ptr]
				a1:32 = mem32[t0 + defs.Token.len]
				addr.near @a2, s_require_kw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					invoke advance
					a0 := s_line
					invoke parse_require_ver
					s_req := r0
				end
			end

			a0 = defs.TK_LBRACE
			addr.near @a1, m_exp_lbrace
			invoke expect

		.item_loop:
			invoke peek_kind
			if r0 == defs.TK_RBRACE then
				goto .items_done
			end
			if r0 == defs.TK_EOF then
				goto .items_done
			end
			if r0 == defs.TK_STAR then
				invoke cur_tok
				a0:32 = mem32[r0 + defs.Token.line]
				addr.near @a1, m_wildcard_reexp
				invoke hsys.diag_err
				invoke advance
				goto .after_item
			end
			if r0 == defs.TK_IDENT then
				invoke cur_tok
				t0 := r0
				t1:32 = mem32[t0 + defs.Token.line]
				mem64[stack + frame.iline] = t1
				t1 = mem64[t0 + defs.Token.ptr]
				mem64[stack + frame.iptr] = t1
				t1:32 = mem32[t0 + defs.Token.len]
				mem64[stack + frame.ilen] = t1
				invoke advance

				a0 = defs.NK_IDENT
				a1 = mem64[stack + frame.iline]
				invoke alloc_node
				s_nid := r0
				if s_nid ~= 0 then
					a0 := s_nid
					invoke node_ptr
					t0 = mem64[stack + frame.iptr]
					mem64[r0 + defs.AstNode.ptr] = t0
					t0 = mem64[stack + frame.ilen]
					mem64[r0 + defs.AstNode.len] = t0
					if s_head == 0 then
						s_head := s_nid
						s_tail := s_nid
					else
						a0 := s_tail
						invoke node_ptr
						mem32[r0 + defs.AstNode.next] = s_nid:32
						s_tail := s_nid
					end
				end
			else
				invoke cur_tok
				a0:32 = mem32[r0 + defs.Token.line]
				addr.near @a1, m_exp_ident
				invoke hsys.diag_err
				invoke advance
			end

		.after_item:
			invoke peek_kind
			if r0 == defs.TK_COMMA then
				invoke advance
				goto .item_loop
			end
			if r0 == defs.TK_RBRACE then
				goto .items_done
			end
			if r0 == defs.TK_EOF then
				goto .items_done
			end
			invoke cur_tok
			a0:32 = mem32[r0 + defs.Token.line]
			addr.near @a1, m_exp_comma
			invoke hsys.diag_err
			goto .items_done

		.items_done:
			a0 = defs.TK_RBRACE
			addr.near @a1, m_exp_rbrace
			invoke expect

			if s_head == 0 then
				a0 := s_line
				addr.near @a1, m_empty_reexp
				invoke hsys.diag_err
			end

			// Allocate deterministic synthetic alias "__hydro_reexp_<seq>"
			a0 = 40
			invoke hsys.alloc
			mem64[stack + frame.ap] = r0
			if r0 ~= 0 then
				a0 := r0
				a1 = 0
				a2 = 38
				addr.near @a3, s_reexp_pfx
				invoke interop.buf_app_cstr
				a1 := r0
				a0 = mem64[stack + frame.ap]
				a2 = 38
				a3 = mem64[state + defs.State.reexp_seq]
				t0 := a3
				t0 += 1
				mem64[state + defs.State.reexp_seq] = t0
				invoke interop.buf_app_u16
				mem64[stack + frame.alen] = r0
			end

			a0 = defs.NK_IDENT
			a1 := s_line
			invoke alloc_node
			mem64[stack + frame.alias_nid] = r0
			if r0 ~= 0 then
				a0 := r0
				invoke node_ptr
				t0 = mem64[stack + frame.ap]
				mem64[r0 + defs.AstNode.ptr] = t0
				t0 = mem64[stack + frame.alen]
				mem64[r0 + defs.AstNode.len] = t0
			end

			a0 = defs.NK_IMPORT_DECL
			a1 := s_line
			invoke alloc_node
			s_nid := r0
			if s_nid ~= 0 then
				a0 := s_nid
				invoke node_ptr
				t0 = 1
				mem32[r0 + defs.AstNode.op] = t0:32
				t0 = defs.NFLG_EXPORT
				mem32[r0 + defs.AstNode.flags] = t0:32
				t0 = mem64[stack + frame.alias_nid]
				mem32[r0 + defs.AstNode.a] = t0:32
				mem32[r0 + defs.AstNode.b] = s_head:32
				t0 = mem64[stack + frame.pptr]
				mem64[r0 + defs.AstNode.ptr] = t0
				t0 = mem64[stack + frame.plen]
				mem64[r0 + defs.AstNode.len] = t0
				mem64[r0 + defs.AstNode.val] = s_req
			end
			r0 := s_nid
		end
		ret
	end

// ---- Module Version & Import Require Helpers ----

align 4
// parse_u16_dec(ptr: arg0, len: arg1) -> (val: ret0, ok: ret1)
parse_u16_dec:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1
        let p @ abi.arg2, n @ abi.arg3, idx @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        p := ptr_in
        n := len_in
        if n == 0 then
            r0 = 0
            r1 = 0
            ret
        end
        r0 = 0
        idx = 0
        while idx <u n do
            t0:32 = mem8[p + idx]
            if t0 <u '0' then
                r0 = 0
                r1 = 0
                ret
            end
            if t0 >u '9' then
                r0 = 0
                r1 = 0
                ret
            end
            t0 -= '0'
            t1 := r0
            t1 <<= 3
            r0 <<= 1
            r0 += t1
            r0 += t0
            movi @t1, 65535
            if r0 >u t1 then
                r0 = 0
                r1 = 0
                ret
            end
            idx += 1
        end
        r1 = 1
        ret
    end

align 4
// derive_path_alias(path_ptr: arg0, path_len: arg1) -> (alias_ptr: ret0, alias_len: ret1)
derive_path_alias:
    do
        let ptr_in @ abi.arg0, len_in @ abi.arg1
        let p @ abi.arg2, n @ abi.arg3, idx @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        p := ptr_in
        n := len_in
        t0 = 0
        idx = 0
        while idx <u n do
            t1:32 = mem8[p + idx]
            if t1:32 == '/' then
                t0 := idx
                t0 += 1
            end
            idx += 1
        end
        p += t0
        n -= t0
        // Strip trailing extension (last '.')
        idx = n
        while idx >u 0 do
            idx -= 1
            t1:32 = mem8[p + idx]
            if t1:32 == '.' then
                n := idx
                break
            end
        end
        r0 := p
        r1 := n
        ret
    end

align 4
// parse_region_attrs(node_id: arg0) -> populates NK_REGION_DECL.op/val/b
parse_region_attrs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_nid @ abi.s0, s_flags @ abi.s1, s_align @ abi.s2, s_rhead @ abi.s3, s_rtail @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ap: u64, alen: u64, aline: u64, fid: u64), align 16
            s_nid := a0
            s_flags = 0
            s_align = 0
            s_rhead = 0
            s_rtail = 0
        .loop:
            invoke peek_kind
            if r0 ~= defs.TK_COMMA then
                goto .done
            end
            invoke advance
            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.line]
            mem64[stack + frame.aline] = t1
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 ~= defs.TK_IDENT then
                a0 = mem64[stack + frame.aline]
                addr.near @a1, m_bad_reg_attr
                invoke hsys.diag_err
                goto .done
            end
            t1 = mem64[t0 + defs.Token.ptr]
            mem64[stack + frame.ap] = t1
            t1:32 = mem32[t0 + defs.Token.len]
            mem64[stack + frame.alen] = t1
            invoke advance

            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_exec
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_flags |= defs.REG_ATTR_EXEC
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_alloc
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_flags |= defs.REG_ATTR_ALLOC
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_write
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_flags |= defs.REG_ATTR_WRITE
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_nobits
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_flags |= defs.REG_ATTR_NOBITS
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_relro
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_flags |= defs.REG_ATTR_RELRO
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_allow_simd
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_flags |= defs.REG_ATTR_ALLOW_SIMD
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_align
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                a0 = defs.TK_EQ
                addr.near @a1, m_exp_eq
                invoke expect
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 == defs.TK_INT then
                    t1:32 = mem32[t0 + defs.Token.flags]
                    t1 &= defs.TFLG_OVERFLOW
                    if t1 ~= 0 then
                        a0 = mem64[stack + frame.aline]
                        addr.near @a1, m_int_ovf
                        invoke hsys.diag_err
                        invoke advance
                        goto .loop
                    end
                    t1 = mem64[t0 + defs.Token.val]
                    if t1 ~= 0 then
                        t0 := t1
                        t0 -= 1
                        t0 &= t1
                        if t0 == 0 then
                            s_align := t1
                            invoke advance
                            goto .loop
                        end
                    end
                end
                a0 = mem64[stack + frame.aline]
                addr.near @a1, m_bad_reg_align
                invoke hsys.diag_err
                goto .loop
            end
            a0 = mem64[stack + frame.ap]
            a1 = mem64[stack + frame.alen]
            addr.near @a2, s_ra_requires
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                a0 = defs.TK_EQ
                addr.near @a1, m_exp_eq
                invoke expect
            .req_feat:
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 ~= defs.TK_IDENT then
                    a0 = mem64[stack + frame.aline]
                    addr.near @a1, m_exp_ident
                    invoke hsys.diag_err
                    goto .loop
                end
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.ap] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.alen] = t1
                invoke advance
                a0 = defs.NK_IDENT
                a1 = mem64[stack + frame.aline]
                invoke alloc_node
                mem64[stack + frame.fid] = r0
                if r0 ~= 0 then
                    a0 := r0
                    invoke node_ptr
                    t0 = mem64[stack + frame.ap]
                    mem64[r0 + defs.AstNode.ptr] = t0
                    t0 = mem64[stack + frame.alen]
                    mem64[r0 + defs.AstNode.len] = t0
                    t1 = mem64[stack + frame.fid]
                    if s_rhead == 0 then
                        s_rhead := t1
                        s_rtail := t1
                    else
                        a0 := s_rtail
                        invoke node_ptr
                        t1 = mem64[stack + frame.fid]
                        mem32[r0 + defs.AstNode.next] = t1:32
                        s_rtail := t1
                    end
                end
                invoke peek_kind
                if r0 == defs.TK_PLUS then
                    invoke advance
                    goto .req_feat
                end
                goto .loop
            end
            a0 = mem64[stack + frame.aline]
            addr.near @a1, m_bad_reg_attr
            invoke hsys.diag_err
            goto .loop
        .done:
            mem64[s_nid] = s_flags
            mem64[s_nid + 8] = s_align
            mem64[s_nid + 16] = s_rhead
        end
        ret
    end

align 4
// parse_require_ver(line: arg0) -> packed_ver: ret0 (0 on err)
parse_require_ver:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_line @ abi.s0, s_maj @ abi.s1, s_min @ abi.s2, s_pat @ abi.s3, s_dot @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tp: u64, tl: u64), align 16
            s_line := a0
            s_maj = 0
            s_min = 0
            s_pat = 0

            invoke peek_kind
            if r0 ~= defs.TK_CARET then
                a0 := s_line
                addr.near @a1, m_req_caret
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end
            invoke advance

            invoke cur_tok
            t0 := r0
            t1:32 = mem32[t0 + defs.Token.kind]
            if t1 == defs.TK_FLOAT then
                t1 = mem64[t0 + defs.Token.ptr]
                mem64[stack + frame.tp] = t1
                t1:32 = mem32[t0 + defs.Token.len]
                mem64[stack + frame.tl] = t1
                s_dot = 0
                a0 = mem64[stack + frame.tp]
                a1 = mem64[stack + frame.tl]
                while s_dot <u a1 do
                    t0:32 = mem8[a0 + s_dot]
                    if t0:32 == '.' then
                        break
                    end
                    s_dot += 1
                end
                if s_dot >=u a1 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                a0 = mem64[stack + frame.tp]
                a1 := s_dot
                invoke parse_u16_dec
                if r1 == 0 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                s_maj := r0
                a0 = mem64[stack + frame.tp]
                a0 += s_dot
                a0 += 1
                a1 = mem64[stack + frame.tl]
                a1 -= s_dot
                a1 -= 1
                invoke parse_u16_dec
                if r1 == 0 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                s_min := r0
                invoke advance
            elseif t1 == defs.TK_INT then
                t1:32 = mem32[t0 + defs.Token.flags]
                t1 &= defs.TFLG_OVERFLOW
                if t1 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                s_maj = mem64[t0 + defs.Token.val]
                movi @t1, 65535
                if s_maj >u t1 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                invoke advance
                invoke peek_kind
                if r0 ~= defs.TK_DOT then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 ~= defs.TK_INT then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                t1:32 = mem32[t0 + defs.Token.flags]
                t1 &= defs.TFLG_OVERFLOW
                if t1 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                s_min = mem64[t0 + defs.Token.val]
                movi @t1, 65535
                if s_min >u t1 then
                    a0 := s_line
                    addr.near @a1, m_req_ver
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                invoke advance
            else
                a0 := s_line
                addr.near @a1, m_req_ver
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end

            // Optional .<patch>
            invoke peek_kind
            if r0 == defs.TK_DOT then
                invoke advance
                invoke cur_tok
                t0 := r0
                t1:32 = mem32[t0 + defs.Token.kind]
                if t1 ~= defs.TK_INT then
                    a0 := s_line
                    addr.near @a1, m_req_pat
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                t1:32 = mem32[t0 + defs.Token.flags]
                t1 &= defs.TFLG_OVERFLOW
                if t1 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_req_pat
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                s_pat = mem64[t0 + defs.Token.val]
                movi @t1, 65535
                if s_pat >u t1 then
                    a0 := s_line
                    addr.near @a1, m_req_pat
                    invoke hsys.diag_err
                    r0 = 0
                    goto .ret
                end
                invoke advance
            end

            r0 = 1
            r0 <<= 48
            t0 := s_maj
            t0 <<= 32
            r0 |= t0
            t0 := s_min
            t0 <<= 16
            r0 |= t0
            r0 |= s_pat
        .ret:
        end
        ret
    end

// ---- Exported Entry Point: module() -> root_node: ret0 (0 on err) ----

module:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_root @ abi.s0, s_head @ abi.s1, s_tail @ abi.s2, s_decl @ abi.s3, s_pos @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mv_val: u64), align 16
            // Reserve node ID 0 as NK_NONE
            t0 = mem64[state + defs.State.node_cnt]
            if t0 == 0 then
                t0 = 1
                mem64[state + defs.State.node_cnt] = t0
            end
            t0 = 0
            mem64[state + defs.State.tok_pos] = t0
            mem64[state + defs.State.parse_depth] = t0

            a0 = defs.NK_MODULE
            a1 = 1
            invoke alloc_node
            s_root := r0
            if s_root == 0 then
                goto .ret
            end
            s_head = 0
            s_tail = 0

        .loop:
            invoke skip_semis
            invoke peek_kind
            if r0 == defs.TK_EOF then
                goto .done
            end
            s_pos = mem64[state + defs.State.tok_pos]
            invoke top_decl
            s_decl := r0
            if s_decl ~= 0 then
                a0 := s_decl
                invoke node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_MOD_VERSION then
                    a0 := s_root
                    invoke node_ptr
                    t0 = mem64[r0 + defs.AstNode.val]
                    if t0 ~= 0 then
                        a0 := s_decl
                        invoke node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.line]
                        addr.near @a1, m_mv_dup
                        invoke hsys.diag_err
                    else
                        a0 := s_decl
                        invoke node_ptr
                        t0 = mem64[r0 + defs.AstNode.val]
                        mem64[stack + frame.mv_val] = t0
                        a0 := s_root
                        invoke node_ptr
                        t0 = mem64[stack + frame.mv_val]
                        mem64[r0 + defs.AstNode.val] = t0
                    end
                end
                if s_head == 0 then
                    s_head := s_decl
                    s_tail := s_decl
                else
                    a0 := s_tail
                    invoke node_ptr
                    mem32[r0 + defs.AstNode.next] = s_decl:32
                    s_tail := s_decl
                end
            end
            t0 = mem64[state + defs.State.tok_pos]
            if t0 == s_pos then
                invoke advance
            end
            goto .loop

        .done:
            a0 := s_root
            invoke node_ptr
            mem32[r0 + defs.AstNode.a] = s_head:32
            mem64[state + defs.State.root_node] = s_root

            t0 = mem64[state + defs.State.err_cnt]
            if t0 ~= 0 then
                r0 = 0
            else
                r0 := s_root
            end
        .ret:
        end
        ret
    end

// ---- AST Dumper ----

// emit_indent(n: arg0)
emit_indent:
    do
        let a0 @ abi.arg0
        let s_n @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_n := a0
        .loop:
            if s_n == 0 then
                goto .done
            end
            a0 = 32
            invoke hsys.out_ch
            a0 = 32
            invoke hsys.out_ch
            s_n -= 1
            goto .loop
        .done:
        end
        ret
    end

// kind_name(kind: arg0) -> cstr: ret0
kind_name:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        if a0 >u defs.NK_IMAGE then
            addr.near @r0, k_none
            ret
        end
        addr.near @t0, k_off_tbl
        t0 = mem32[t0 + a0 * 4]
        addr.near @r0, k_none
        r0 += t0
        ret
    end

align 4
k_off_tbl:
    dword k_none - k_none       // 0  NK_NONE
    dword k_module - k_none     // 1  NK_MODULE
    dword k_const - k_none      // 2  NK_CONST_DECL
    dword k_struct - k_none     // 3  NK_STRUCT_DECL
    dword k_field_d - k_none    // 4  NK_FIELD_DECL
    dword k_func - k_none       // 5  NK_FUNC_DECL
    dword k_param - k_none      // 6  NK_PARAM
    dword k_cassert - k_none    // 7  NK_CONST_ASSERT
    dword k_raw_asm - k_none    // 8  NK_RAW_ASM
    dword k_import - k_none     // 9  NK_IMPORT_DECL
    dword k_emit - k_none       // 10 NK_EMIT_DECL
    dword k_region - k_none     // 11 NK_REGION_DECL
    dword k_enum - k_none       // 12 NK_ENUM_DECL
    dword k_enum_var - k_none   // 13 NK_ENUM_VARIANT
    dword k_shader - k_none     // 14 NK_SHADER_DECL
    dword k_sh_bind - k_none    // 15 NK_SHADER_BIND
    dword k_ty_name - k_none    // 16 NK_TY_NAME
    dword k_ty_ptr - k_none     // 17 NK_TY_PTR
    dword k_ty_arr - k_none     // 18 NK_TY_ARRAY
    dword k_sh_meta - k_none    // 19 NK_SHADER_META
    dword k_sh_emit - k_none    // 20 NK_SHADER_EMIT
    dword k_ty_alias - k_none   // 21 NK_TYPE_ALIAS
    dword k_ns - k_none         // 22 NK_NAMESPACE
    dword k_mod_ver - k_none    // 23 NK_MOD_VERSION
    dword k_pin - k_none        // 24 NK_PIN_DECL
    dword k_ty_fn - k_none      // 25 NK_TY_FN
    dword k_reg_align - k_none  // 26 NK_REGION_ALIGN
    dword k_ty_span - k_none    // 27 NK_TY_SPAN
    dword k_fn_contract - k_none // 28 NK_FN_CONTRACT
    dword k_none - k_none       // 29
    dword k_none - k_none       // 30
    dword k_none - k_none       // 31
    dword k_block - k_none      // 32 NK_BLOCK
    dword k_local - k_none      // 33 NK_LOCAL
    dword k_assign - k_none     // 34 NK_ASSIGN
    dword k_if - k_none         // 35 NK_IF
    dword k_while - k_none      // 36 NK_WHILE
    dword k_for - k_none        // 37 NK_FOR_RANGE
    dword k_break - k_none      // 38 NK_BREAK
    dword k_cont - k_none       // 39 NK_CONTINUE
    dword k_ret - k_none        // 40 NK_RETURN
    dword k_expr_st - k_none    // 41 NK_EXPR_STMT
    dword k_local2 - k_none     // 42 NK_LOCAL2
    dword k_match - k_none      // 43 NK_MATCH
    dword k_when - k_none       // 44 NK_WHEN_ARM
    dword k_const_if - k_none   // 45 NK_CONST_IF
    dword k_const_for - k_none  // 46 NK_CONST_FOR
    dword k_asm_port - k_none   // 47 NK_ASM_PORTABLE
    dword k_int - k_none        // 48 NK_INT_LIT
    dword k_bool - k_none       // 49 NK_BOOL_LIT
    dword k_nil - k_none        // 50 NK_NIL_LIT
    dword k_str - k_none        // 51 NK_STR_LIT
    dword k_ident - k_none      // 52 NK_IDENT
    dword k_unary - k_none      // 53 NK_UNARY
    dword k_binary - k_none     // 54 NK_BINARY
    dword k_cast - k_none       // 55 NK_CAST
    dword k_field - k_none      // 56 NK_FIELD
    dword k_index - k_none      // 57 NK_INDEX
    dword k_call - k_none       // 58 NK_CALL
    dword k_sizeof - k_none     // 59 NK_SIZEOF
    dword k_alignof - k_none    // 60 NK_ALIGNOF
    dword k_offsetof - k_none   // 61 NK_OFFSETOF
    dword k_enum_dot - k_none   // 62 NK_ENUM_DOT
    dword k_mcall - k_none      // 63 NK_METHOD_CALL
    dword k_rec_lit - k_none    // 64 NK_RECORD_LIT
    dword k_rec_fld - k_none    // 65 NK_RECORD_FIELD
    dword k_float - k_none      // 66 NK_FLOAT_LIT
    dword k_asm_bind - k_none   // 67 NK_ASM_BIND
    dword k_defer - k_none      // 68 NK_DEFER
    dword k_subspan - k_none    // 69 NK_SUBSPAN
    dword k_span_ctor - k_none  // 70 NK_SPAN_CTOR
    dword k_asm_target - k_none // 71 NK_ASM_TARGET
    dword k_image - k_none      // 72 NK_IMAGE

align 4

// dump_list(head_id: arg0, indent: arg1)
dump_list:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s_cur @ abi.s0, s_ind @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_cur := a0
            s_ind := a1
        .loop:
            if s_cur == 0 then
                goto .done
            end
            a0 := s_cur
            a1 := s_ind
            invoke dump_ast
            a0 := s_cur
            invoke node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.next]
            goto .loop
        .done:
        end
        ret
    end

// dump_ast(node_id: arg0, indent: arg1)
dump_ast:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_nid @ abi.s0, s_ind @ abi.s1, s_ptr @ abi.s2, s_kind @ abi.s3, s_nind @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_nid := a0
            s_ind := a1
            if s_nid == 0 then
                goto .ret
            end
            a0 := s_ind
            invoke emit_indent

            a0 := s_nid
            invoke node_ptr
            s_ptr := r0
            s_kind:32 = mem32[s_ptr + defs.AstNode.kind]

            a0 := s_kind
            invoke kind_name
            a0 := r0
            invoke hsys.out_cstr

            // Print name slice if present (skip raw_asm body to keep dump compact)
            if s_kind ~= defs.NK_RAW_ASM then
                t0 = mem64[s_ptr + defs.AstNode.len]
                if t0 ~= 0 then
                    a0 = 32
                    invoke hsys.out_ch
                    a0 = mem64[s_ptr + defs.AstNode.ptr]
                    a1 = mem64[s_ptr + defs.AstNode.len]
                    invoke hsys.out_bytes
                end
            end

            // Print op for unary/binary/assign
            if s_kind == defs.NK_UNARY then
                goto .show_op
            end
            if s_kind == defs.NK_BINARY then
                goto .show_op
            end
            if s_kind == defs.NK_ASSIGN then
            .show_op:
                addr.near @a0, k_op_pfx
                invoke hsys.out_cstr
                a0:32 = mem32[s_ptr + defs.AstNode.op]
                invoke hsys.out_u64
            end

            if s_kind == defs.NK_FN_CONTRACT then
                addr.near @a0, k_op_pfx
                invoke hsys.out_cstr
                a0:32 = mem32[s_ptr + defs.AstNode.op]
                invoke hsys.out_u64
                goto .show_val
            end
            if s_kind == defs.NK_ASM_TARGET then
                addr.near @a0, k_op_pfx
                invoke hsys.out_cstr
                a0:32 = mem32[s_ptr + defs.AstNode.op]
                invoke hsys.out_u64
                goto .show_val
            end

            // Print val for int/bool literals
            if s_kind == defs.NK_INT_LIT then
                goto .show_val
            end
            if s_kind == defs.NK_BOOL_LIT then
            .show_val:
                addr.near @a0, k_val_pfx
                invoke hsys.out_cstr
                a0 = mem64[s_ptr + defs.AstNode.val]
                invoke hsys.out_u64
            end

            invoke hsys.out_nl

            s_nind := s_ind
            s_nind += 1

            // Dump children according to node kind
            if s_kind == defs.NK_MODULE then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_IMAGE then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_REGION_DECL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_STRUCT_DECL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_BLOCK then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_FUNC_DECL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.op]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.c]
                a1 := s_nind
                invoke dump_ast
                goto .ret
            end
            if s_kind == defs.NK_CALL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_METHOD_CALL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_ENUM_DECL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_MATCH then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_list
                a0:32 = mem32[s_ptr + defs.AstNode.c]
                a1 := s_nind
                invoke dump_ast
                goto .ret
            end
            if s_kind == defs.NK_WHEN_ARM then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_ast
                goto .ret
            end
            if s_kind == defs.NK_RECORD_LIT then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_SHADER_DECL then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_ast
                a0:32 = mem32[s_ptr + defs.AstNode.c]
                a1 := s_nind
                invoke dump_ast
                goto .ret
            end
            if s_kind == defs.NK_NAMESPACE then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_TY_FN then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_ast
                goto .ret
            end
            if s_kind == defs.NK_ASM_PORTABLE then
                a0:32 = mem32[s_ptr + defs.AstNode.a]
                a1 := s_nind
                invoke dump_list
                a0:32 = mem32[s_ptr + defs.AstNode.b]
                a1 := s_nind
                invoke dump_list
                goto .ret
            end
            if s_kind == defs.NK_CONST_IF then
                t0:32 = mem32[s_ptr + defs.AstNode.flags]
                t0 &= defs.NFLG_TOP_CONST_IF
                if t0 ~= 0 then
                    a0:32 = mem32[s_ptr + defs.AstNode.a]
                    a1 := s_nind
                    invoke dump_ast
                    a0:32 = mem32[s_ptr + defs.AstNode.b]
                    a1 := s_nind
                    invoke dump_list
                    a0:32 = mem32[s_ptr + defs.AstNode.c]
                    a1 := s_nind
                    invoke dump_list
                    goto .ret
                end
            end
            if s_kind == defs.NK_FLOAT_LIT then
                goto .ret
            end
            if s_kind == defs.NK_SHADER_META then
                goto .ret
            end

            // Generic a, b, c children
            a0:32 = mem32[s_ptr + defs.AstNode.a]
            a1 := s_nind
            invoke dump_ast
            a0:32 = mem32[s_ptr + defs.AstNode.b]
            a1 := s_nind
            invoke dump_ast
            a0:32 = mem32[s_ptr + defs.AstNode.c]
            a1 := s_nind
            invoke dump_ast
        .ret:
        end
        ret
    end
