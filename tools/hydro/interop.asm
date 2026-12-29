// tools/hydro/interop.asm — Zero-drift Sapphire .asm import path resolution & `// hydro: function` scanner
// Pure portable Sapphire assembly (do portable, frame, contract; never uses abi.s5).

INTEROP_SCOPE_CLOSED = defs.SCOPE_CLOSED

// ---- Contracts ----

contract is_ident_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
    ensures   abi.ret0 == if((old(abi.arg0) >=u 97 && old(abi.arg0) <=u 122) || (old(abi.arg0) >=u 65 && old(abi.arg0) <=u 90) || old(abi.arg0) == 95, 1, 0)
end

contract is_ident_cont
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
	ensures   abi.ret0 == if((old(abi.arg0) >=u 97 && old(abi.arg0) <=u 122) || (old(abi.arg0) >=u 65 && old(abi.arg0) <=u 90) || (old(abi.arg0) >=u 48 && old(abi.arg0) <=u 57) || old(abi.arg0) == 95, 1, 0)
end

contract skip_ws
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract copy_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract normalize_path
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end

contract lookup_mod_cache
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract mod_ht_insert
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract imp_cache_lookup
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract imp_cache_insert
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract resolve_import_path
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract lookup_mod_member
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract add_sub_import
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract lookup_sub_import
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract lookup_asm_contract
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract eval_asm_cond_pred
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract parse_abi_pred
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract strip_line_comments
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract is_root_self_import
	inputs    abi.arg0, abi.arg1, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end

contract step_asm_cond
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract push_hydro_line
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract push_contract_span
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract resolve_one_alias
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract resolve_asm_aliases
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract finalize_asm_clobbers
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract load_asm_sub_import
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract load_asm_import
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract lookup_mod_method_mangled
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_sig_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract hash_asm_slice
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract alloc_asm_ctbl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract insert_asm_const
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract lookup_asm_const
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_primary
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_unary
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_mul
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_add
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_shift
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_and
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_xor
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract eval_asm_or
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_asm_int128
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_asm_int
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_asm_field_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract scan_asm_structs
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract is_asm_blk_open
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end

contract parse_hydro_line
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract buf_has_hydro_prov
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_net 0
end

contract is_tight_clobber_tok
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end

contract apply_contract_spans
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract is_fp_clobber_tok
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract load_import
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract _mangle_ns_sym
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

contract collect_hydro_exports
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract clone_cached_members
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract load_hydro_import
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

if_abi sysv_x64
	contract settle_digests
		inputs    state
		clobbers  abi.volatile_gp, ymm0..ymm15, flags
		stack_net 0
	end
else
	contract settle_digests
		inputs    state
		clobbers  abi.volatile_gp, flags
		stack_net 0
	end
end

contract semver_caret_matches
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
	ensures   (old(abi.arg1) & 0xffff00000000) != 0 ==> (abi.ret0 == if((old(abi.arg0) & 0xffff00000000) == (old(abi.arg1) & 0xffff00000000) && zext32(old(abi.arg0)) >=u zext32(old(abi.arg1)), 1, 0))
	ensures   ((old(abi.arg1) & 0xffff00000000) == 0 && (old(abi.arg1) & 0xffff0000) != 0) ==> (abi.ret0 == if((old(abi.arg0) & 0xffffffff0000) == (old(abi.arg1) & 0xffffffff0000) && zext16(old(abi.arg0)) >=u zext16(old(abi.arg1)), 1, 0))
	ensures   (old(abi.arg1) & 0xffffffff0000) == 0 ==> (abi.ret0 == if((old(abi.arg0) & 0xffffffffffff) == (old(abi.arg1) & 0xffffffffffff), 1, 0))
end

contract buf_app_cstr
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.t0, flags
	stack_max 0
	stack_net 0
end

contract buf_app_slice
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	outputs   abi.ret0
	clobbers  abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract buf_app_u16
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract format_ver_err
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end

contract is_x86_cond_pred
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end

// ---- String Constants ----

s_hydro_pfx:      byte "hydro:", 0
s_prov_marker:    byte "// @hydro-tool ", 0
s_function_kw:    byte "function", 0
s_struct_kw:      byte "struct", 0
s_layout_kw:      byte "layout", 0
s_packed_kw:      byte "packed", 0
s_abi_kw:         byte "abi", 0
s_const_kw:       byte "const", 0
s_std_pfx:        byte "std/", 0
s_hydro_ext:      byte ".hydro", 0
s_dotdot:         byte "../", 0
s_contract_kw:    byte "contract", 0
s_end_kw:         byte "end", 0
s_do_kw:          byte "do", 0
s_region_kw:      byte "region", 0
s_shader_kw:      byte "shader", 0
s_macro_kw:       byte "macro", 0
s_frame_kw:       byte "frame", 0
s_if_kw:          byte "if", 0
s_while_kw:       byte "while", 0
s_match_kw:       byte "match", 0
s_enum_kw:        byte "enum", 0
s_import_kw:      byte "import", 0
s_mod_ver_kw:     byte "module_version", 0
s_include_kw:     byte "include", 0
s_once_kw:        byte "once", 0
s_as_kw:          byte "as", 0
s_if_arch_kw:     byte "if_arch", 0
s_if_abi_kw:      byte "if_abi", 0
s_if_gpu_kw:      byte "if_gpu", 0
s_if_const_kw:    byte "if_const", 0
s_elseif_arch_kw: byte "elseif_arch", 0
s_elseif_abi_kw:  byte "elseif_abi", 0
s_elseif_gpu_kw:  byte "elseif_gpu", 0
s_else_kw:        byte "else", 0
s_alias_kw:       byte "alias", 0
s_dll_import_kw:  byte "dll_import", 0
s_bitfield_kw:    byte "bitfield", 0
s_pred_linux:     byte "linux", 0
s_pred_linux_x64: byte "linux_x86_64", 0
s_pred_sysv_amd64: byte "sysv_amd64", 0
s_pred_linux_a64: byte "linux_aarch64", 0
s_pred_sysv_a64:  byte "sysv_aarch64", 0
s_pred_sysv:      byte "sysv", 0
s_pred_lp64:      byte "lp64", 0
s_pred_llp64:     byte "llp64", 0
s_pred_sysv_x64:  byte "sysv_x64", 0
s_pred_aapcs64:   byte "aapcs64", 0
s_pred_darwin:    byte "darwin", 0
s_pred_macos:     byte "macos", 0
s_pred_darwin_a64: byte "darwin_a64", 0
s_pred_macos_a64: byte "macos_aarch64", 0
s_pred_darwin_x64: byte "darwin_x64", 0
s_pred_macos_x64: byte "macos_x86_64", 0
s_pred_win64:     byte "win64", 0
s_pred_windows:   byte "windows", 0
s_pred_win64_x64: byte "win64_x64", 0
s_pred_win_x64:   byte "windows_x86_64", 0
s_pred_win64_a64: byte "win64_a64", 0
s_pred_win_a64:   byte "windows_aarch64", 0
s_pred_win_arm64: byte "win_arm64", 0
s_pred_x86:       byte "x86", 0
s_pred_x86_64:    byte "x86_64", 0
s_pred_x64:       byte "x64", 0
s_pred_amd64:     byte "amd64", 0
s_pred_aarch64:   byte "aarch64", 0
s_pred_arm64:     byte "arm64", 0
s_pred_a64:       byte "a64", 0
s_clobbers_kw:    byte "clobbers", 0
s_abi_vol_tok:    byte "abi.volatile", 0
s_abi_volgp_tok:  byte "abi.volatile_gp", 0
s_abi_tok:        byte "abi", 0
s_volatile_tok:   byte "volatile", 0
s_popcnt32_tok:   byte "popcnt32", 0
s_popcnt64_tok:   byte "popcnt64", 0
s_abi_farg_pfx:   byte "abi.farg", 0
s_abi_fret_pfx:   byte "abi.fret", 0
s_outputs_kw:     byte "outputs", 0
s_none_tok:       byte "none", 0
s_abi_ret0_tok:   byte "abi.ret0", 0
s_abi_ret1_tok:   byte "abi.ret1", 0
s_ret0_tok:       byte "ret0", 0
s_ret1_tok:       byte "ret1", 0
s_x1_tok:         byte "x1", 0
s_x0_tok:         byte "x0", 0
s_xmm0_tok:       byte "xmm0", 0
s_v0_tok:         byte "v0", 0
s_abi_fret0_tok:  byte "abi.fret0", 0
s_size_tok:       byte "SIZE", 0
s_count_tok:      byte "COUNT", 0
s_flags_tok:      byte "flags", 0
s_abi_arg_pfx:    byte "abi.arg", 0
s_abi_ret_pfx:    byte "abi.ret", 0
s_abi_t_pfx:      byte "abi.t", 0
s_x10_tok:        byte "x10", 0
s_rax_tok:        byte "rax", 0
s_rcx_tok:        byte "rcx", 0
s_rdx_tok:        byte "rdx", 0
s_rsi_tok:        byte "rsi", 0
s_rdi_tok:        byte "rdi", 0
s_r8_tok:         byte "r8", 0
s_r9_tok:         byte "r9", 0
s_r10_tok:        byte "r10", 0
s_r11_tok:        byte "r11", 0
s_ptr_ty:         byte "ptr", 0
s_c_long_ty:      byte "c_long", 0
s_c_ulong_ty:     byte "c_ulong", 0
s_byte_ty:        byte "byte", 0
s_word_ty:        byte "word", 0
s_dword_ty:       byte "dword", 0
s_qword_ty:       byte "qword", 0

m_import_open:    byte "cannot open imported file", 0
m_dup_import_sym: byte "duplicate imported function in module", 0
m_bad_sig:        byte "malformed '// hydro: function' signature", 0
m_boundary:       byte "// hydro: return disagrees with assembly contract outputs", 0
s_none_kw:        byte "none", 0
m_sig_too_many:   byte "imported function exceeds maximum of 6 parameters", 0
m_sig_arr_ovf:    byte "array type size overflow in signature", 0
m_sig_unk_type:   byte "unknown type in '// hydro: function' signature", 0
m_cyclic_alias:   byte "cyclic alias declaration in imported .asm module", 0
m_unresolved_alias: byte "unresolved alias target in imported .asm module", 0
s_sv_pfx:         byte "module '", 0
s_sv_nover:       byte "' declares no 'module_version', but import requires ^", 0
s_sv_ver:         byte "' version ", 0
s_sv_unsat:       byte " does not satisfy required ^", 0
s_sv_dot:         byte ".", 0

align 4

// ---- Character & Buffer Helpers ----

// is_ident_start(cbyte: arg0) -> bool: ret0
is_ident_start:
    do
        let cbyte @ abi.arg0, r0 @ abi.ret0
        if cbyte >=u 'a' then
            if cbyte <=u 'z' then
                r0 = 1
                ret
            end
        end
        if cbyte >=u 'A' then
            if cbyte <=u 'Z' then
                r0 = 1
                ret
            end
        end
        if cbyte == '_' then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_ident_cont(cbyte: arg0) -> bool: ret0
is_ident_cont:
    do
        let cbyte @ abi.arg0, r0 @ abi.ret0
        if cbyte >=u 'a' then
            if cbyte <=u 'z' then
                r0 = 1
                ret
            end
        end
        if cbyte >=u 'A' then
            if cbyte <=u 'Z' then
                r0 = 1
                ret
            end
        end
        if cbyte >=u '0' then
            if cbyte <=u '9' then
                r0 = 1
                ret
            end
        end
        if cbyte == '_' then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// skip_ws(p: arg0, end_p: arg1) -> new_p: ret0
skip_ws:
    do
        let p @ abi.arg0, endp @ abi.arg1, r0 @ abi.ret0, cbyte @ abi.t0
        while p <u endp do
            cbyte = mem8[p]
            if cbyte == ' ' then
                p += 1
            elseif cbyte == 9 then
                p += 1
            else
                break
            end
        end
        r0 := p
        ret
    end

// buf_has_hydro_prov(buf: arg0, end: arg1) -> ret0 = 1 iff buffer contains a line starting (after optional ws) with "// @hydro-tool "
buf_has_hydro_prov:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0
        let s_start @ abi.s0, s_last @ abi.s1, s_off @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_start := a0
            t0 := a1
            t0 -= a0
            if t0 <u 15 then
                r0 = 0
                goto .bhp_done
            end
            t0 -= 15
            s_last := t0
            s_off = 0
            while s_off <=u s_last do
                // Skip leading spaces/tabs on each line
                while s_off <=u s_last do
                    t0 = mem8[s_start + s_off]
                    if t0 ~= 32 then
                        if t0 ~= 9 then
                            break
                        end
                    end
                    s_off += 1
                end
                if s_off >u s_last then
                    break
                end
                t0 = mem8[s_start + s_off]
                if t0 == '/' then
                    a0 := s_start
                    a0 += s_off
                    a1 = 15
                    addr.near @a2, s_prov_marker
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        r0 = 1
                        goto .bhp_done
                    end
                end
                // Advance to next line
                while s_off <=u s_last do
                    t0 = mem8[s_start + s_off]
                    s_off += 1
                    if t0 == 10 then
                        break
                    end
                end
            end
            r0 = 0
        .bhp_done:
        end
        ret
    end

// copy_bytes(dst: arg0, src: arg1, len: arg2) -> end_dst: ret0
copy_bytes:
    do
        let dst @ abi.arg0, src @ abi.arg1, len @ abi.arg2, r0 @ abi.ret0, cbyte @ abi.t0
        while len ~= 0 do
            cbyte = mem8[src]
            mem8[dst] = cbyte
            dst += 1
            src += 1
            len -= 1
        end
        r0 := dst
        ret
    end

// normalize_path(dst: arg0, src: arg1) -> len: ret0
// Collapses '//', '/./', and 'dir/../' segments in NUL-terminated path src into dst.
align 4
normalize_path:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dst @ abi.s0, s_out @ abi.s1, s_cur @ abi.s2, s_abs @ abi.s3, s_cstart @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_dst := a0
            s_out := a0
            s_cur := a1
            s_abs = 0
            t0 = mem8[s_cur]
            if t0 == '/' then
                s_abs = 1
                mem8[s_out] = t0
                s_out += 1
                s_cur += 1
            end
        .seg_loop:
            // Skip repeated '/'
            t0 = mem8[s_cur]
            while t0 == '/' do
                s_cur += 1
                t0 = mem8[s_cur]
            end
            if t0 == 0 then
                goto .done
            end
            s_cstart := s_cur
            while t0 ~= 0 do
                if t0 == '/' then
                    break
                end
                s_cur += 1
                t0 = mem8[s_cur]
            end
            a2 := s_cur
            a2 -= s_cstart // comp len
            // Ignore "."
            if a2 == 1 then
                t0 = mem8[s_cstart]
                if t0 == '.' then
                    goto .seg_loop
                end
            end
            // Handle ".."
            if a2 == 2 then
                t0 = mem8[s_cstart]
                if t0 == '.' then
                    t0 = mem8[s_cstart + 1]
                    if t0 == '.' then
                        // Check if there is a previous non-".." component to pop
                        t0 := s_dst
                        if s_abs ~= 0 then
                            t0 += 1
                        end
                        if s_out >u t0 then
                            // Find start of last component in [t0..s_out)
                            t1 := s_out
                            while t1 >u t0 do
                                a3 = mem8[t1 - 1]
                                if a3 == '/' then
                                    break
                                end
                                t1 -= 1
                            end
                            // Check if last component is ".."
                            a3 := s_out
                            a3 -= t1
                            if a3 == 2 then
                                a0 = mem8[t1]
                                if a0 == '.' then
                                    a0 = mem8[t1 + 1]
                                    if a0 == '.' then
                                        goto .emit_seg
                                    end
                                end
                            end
                            // Pop component (and preceding '/' if not right after root)
                            s_out := t1
                            if s_out >u t0 then
                                s_out -= 1
                            end
                            goto .seg_loop
                        end
                        if s_abs ~= 0 then
                            // At root '/': ignore leading '..'
                            goto .seg_loop
                        end
                    end
                end
            end
        .emit_seg:
            t0 := s_dst
            if s_abs ~= 0 then
                t0 += 1
            end
            if s_out >u t0 then
                t1 = '/'
                mem8[s_out] = t1
                s_out += 1
            end
            a0 := s_out
            a1 := s_cstart
            invoke copy_bytes
            s_out := r0
            goto .seg_loop
        .done:
            if s_out == s_dst then
                t0 = '.'
                mem8[s_out] = t0
                s_out += 1
            end
            t0 = 0
            mem8[s_out] = t0
            r0 := s_out
            r0 -= s_dst
        end
        ret
    end

// ---- Module Cache Lookup & Deterministic Path Resolution ----

MOD_HT_INIT    = 128
IMP_CACHE_INIT = 128

struct ImpCacheEntry, layout=c
	dir_ptr:  u64
	dir_len:  u64
	raw_ptr:  u64
	raw_len:  u64
	res_ptr:  u64
	res_len:  u64
	hash:     u64
	occupied: u64
end
assert ImpCacheEntry.SIZE == 64

// lookup_mod_cache(rpath: arg0, rlen: arg1) -> entry_ptr: ret0 (0 if not cached)
// O(1) open-addressed hash table lookup via State.mod_ht_ptr / State.mod_ht_cap
// keyed on (path_ptr, path_len, target_abi).
align 4
lookup_mod_cache:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_path @ abi.s0, s_len @ abi.s1, s_idx @ abi.s2, s_mask @ abi.s3, s_abi @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ent: u64), align 16
			s_path := a0
			s_len := a1
			s_abi = mem64[state + defs.State.target_abi]
			t0 = mem64[state + defs.State.mod_ht_ptr]
			if t0 == 0 then
				r0 = 0
				goto .ret
			end
			t0 = mem64[state + defs.State.mod_cache]
			if t0 == 0 then
				r0 = 0
				goto .ret
			end
			s_mask = mem64[state + defs.State.mod_ht_cap]
			if s_mask == 0 then
				r0 = 0
				goto .ret
			end
			s_mask -= 1

			a0 := s_path
			a1 := s_len
			invoke hash_asm_slice
			t0 := s_abi
			movi @t1, 0x9e3779b9
			t0 *= t1
			r0 ^= t0
			s_idx := r0
			s_idx &= s_mask

		.probe:
			t0 = mem64[state + defs.State.mod_ht_ptr]
			t1 := s_idx
			t1 <<= 2
			t0:32 = mem32[t0 + t1]
			if t0 == 0 then
				r0 = 0
				goto .ret
			end
			t0 -= 1
			t0 <<= 6
			t1 = mem64[state + defs.State.mod_cache]
			t0 += t1
			mem64[stack + frame.ent] = t0
			t1 = mem64[t0 + defs.ModCacheEntry.target_abi]
			if t1 == s_abi then
				a0 = mem64[t0 + defs.ModCacheEntry.path_ptr]
				a1 = mem64[t0 + defs.ModCacheEntry.path_len]
				a2 := s_path
				a3 := s_len
				invoke hsys.streq_slice
				if r0 ~= 0 then
					r0 = mem64[stack + frame.ent]
					goto .ret
				end
			end
			s_idx += 1
			s_idx &= s_mask
			goto .probe
		.ret:
		end
		ret
	end

// mod_ht_insert(entry_idx: arg0)
// Indexes State.mod_cache[entry_idx] into State.mod_ht_ptr (growing geometrically on >50% load).
align 4
mod_ht_insert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_idx @ abi.s0, s_ht @ abi.s1, s_mask @ abi.s2, s_cnt @ abi.s3, s_i @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_idx := a0
			s_cnt = mem64[state + defs.State.mod_cache_cnt]
			s_ht = mem64[state + defs.State.mod_ht_ptr]
			t0 = mem64[state + defs.State.mod_ht_cap]
			t1 := s_cnt
			t1 += 1
			t1 <<= 1
			if s_ht == 0 then
				goto .grow
			end
			if t1 >u t0 then
			.grow:
				if t0 == 0 then
					movi @t0, MOD_HT_INIT
				end
				while t1 >u t0 do
					t0 <<= 1
				end
				mem64[state + defs.State.mod_ht_cap] = t0
				s_mask := t0
				s_mask -= 1
				a0 := t0
				a0 <<= 2
				invoke hsys.alloc
				s_ht := r0
				mem64[state + defs.State.mod_ht_ptr] = s_ht
				if s_ht == 0 then
					goto .ret
				end
				// Rehash all existing entries [0 .. s_cnt - 1] (includes s_idx)
				s_i = 0
				while s_i <u s_cnt do
					t0 := s_i
					t0 <<= 6
					t1 = mem64[state + defs.State.mod_cache]
					t0 += t1
					a0 = mem64[t0 + defs.ModCacheEntry.path_ptr]
					a1 = mem64[t0 + defs.ModCacheEntry.path_len]
					invoke hash_asm_slice
					t0 := s_i
					t0 <<= 6
					t1 = mem64[state + defs.State.mod_cache]
					t0 += t1
					t0 = mem64[t0 + defs.ModCacheEntry.target_abi]
					movi @t1, 0x9e3779b9
					t0 *= t1
					r0 ^= t0
					r0 &= s_mask
					while r0 <=u s_mask do
						t1 := r0
						t1 <<= 2
						t0:32 = mem32[s_ht + t1]
						if t0 == 0 then
							t0 := s_i
							t0 += 1
							mem32[s_ht + t1] = t0:32
							break
						end
						r0 += 1
						r0 &= s_mask
					end
					s_i += 1
				end
				goto .ret
			end

			// Insert single entry s_idx into existing table
			s_mask := t0
			s_mask -= 1
			t0 := s_idx
			t0 <<= 6
			t1 = mem64[state + defs.State.mod_cache]
			t0 += t1
			a0 = mem64[t0 + defs.ModCacheEntry.path_ptr]
			a1 = mem64[t0 + defs.ModCacheEntry.path_len]
			invoke hash_asm_slice
			t0 := s_idx
			t0 <<= 6
			t1 = mem64[state + defs.State.mod_cache]
			t0 += t1
			t0 = mem64[t0 + defs.ModCacheEntry.target_abi]
			movi @t1, 0x9e3779b9
			t0 *= t1
			r0 ^= t0
			r0 &= s_mask
			while r0 <=u s_mask do
				t1 := r0
				t1 <<= 2
				t0:32 = mem32[s_ht + t1]
				if t0 == 0 then
					t0 := s_idx
					t0 += 1
					mem32[s_ht + t1] = t0:32
					break
				end
				r0 += 1
				r0 &= s_mask
			end
		.ret:
		end
		ret
	end

// imp_cache_lookup(dir_ptr: arg0, dir_len: arg1, raw_ptr: arg2, raw_len: arg3) -> (res_ptr: ret0, res_len: ret1)
// O(1) lookup in State.imp_cache_ptr keyed on (src_dir, raw_path).
align 4
imp_cache_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dptr @ abi.s0, s_dlen @ abi.s1, s_rptr @ abi.s2, s_rlen @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hval: u64, mask: u64, ent: u64), align 16
			s_dptr := a0
			s_dlen := a1
			s_rptr := a2
			s_rlen := a3
			t0 = mem64[state + defs.State.imp_cache_ptr]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			t0 = mem64[state + defs.State.imp_cache_cap]
			if t0 == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			t0 -= 1
			mem64[stack + frame.mask] = t0

			a0 := s_rptr
			a1 := s_rlen
			invoke hash_asm_slice
			mem64[stack + frame.hval] = r0
			if s_dlen ~= 0 then
				a0 := s_dptr
				a1 := s_dlen
				invoke hash_asm_slice
				movi @t1, 0x9e3779b97f4a7c15
				r0 *= t1
				t0 = mem64[stack + frame.hval]
				t0 ^= r0
				mem64[stack + frame.hval] = t0
			end

			s_idx = mem64[stack + frame.hval]
			t0 = mem64[stack + frame.mask]
			s_idx &= t0

		.probe:
			t0 := s_idx
			t0 <<= 6
			t1 = mem64[state + defs.State.imp_cache_ptr]
			t0 += t1
			mem64[stack + frame.ent] = t0
			t1 = mem64[t0 + ImpCacheEntry.occupied]
			if t1 == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			t1 = mem64[t0 + ImpCacheEntry.hash]
			a0 = mem64[stack + frame.hval]
			if t1 == a0 then
				t1 = mem64[t0 + ImpCacheEntry.raw_len]
				if t1 == s_rlen then
					t1 = mem64[t0 + ImpCacheEntry.dir_len]
					if t1 == s_dlen then
						a0 = mem64[t0 + ImpCacheEntry.raw_ptr]
						a1 := s_rlen
						a2 := s_rptr
						a3 := s_rlen
						invoke hsys.streq_slice
						if r0 ~= 0 then
							if s_dlen == 0 then
								goto .hit
							end
							t0 = mem64[stack + frame.ent]
							a0 = mem64[t0 + ImpCacheEntry.dir_ptr]
							a1 := s_dlen
							a2 := s_dptr
							a3 := s_dlen
							invoke hsys.streq_slice
							if r0 ~= 0 then
							.hit:
								t0 = mem64[stack + frame.ent]
								r0 = mem64[t0 + ImpCacheEntry.res_ptr]
								r1 = mem64[t0 + ImpCacheEntry.res_len]
								goto .ret
							end
						end
					end
				end
			end
			s_idx += 1
			t0 = mem64[stack + frame.mask]
			s_idx &= t0
			goto .probe
		.ret:
		end
		ret
	end

// imp_cache_insert(dir_ptr: arg0, dir_len: arg1, raw_ptr: arg2, raw_len: arg3, res_ptr: arg4, res_len: arg5)
// Inserts (src_dir, raw_path) -> (res_ptr, res_len) into State.imp_cache_ptr (grows on >50% load).
align 4
imp_cache_insert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_dptr @ abi.s0, s_dlen @ abi.s1, s_rptr @ abi.s2, s_rlen @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(res_ptr: u64, res_len: u64, hval: u64, mask: u64, old_ptr: u64, old_cap: u64, new_ptr: u64, new_cap: u64), align 16
			s_dptr := a0
			s_dlen := a1
			s_rptr := a2
			s_rlen := a3
			mem64[stack + frame.res_ptr] = a4
			mem64[stack + frame.res_len] = a5

			// Allocate or grow imp_cache_ptr when (cnt + 1) * 2 > cap
			t0 = mem64[state + defs.State.imp_cache_ptr]
			if t0 == 0 then
				movi @a0, IMP_CACHE_INIT * 64
				invoke hsys.alloc
				if r0 == 0 then
					goto .ret
				end
				mem64[state + defs.State.imp_cache_ptr] = r0
				movi @t0, IMP_CACHE_INIT
				mem64[state + defs.State.imp_cache_cap] = t0
			else
				t0 = mem64[state + defs.State.imp_cache_cnt]
				t0 += 1
				t0 <<= 1
				t1 = mem64[state + defs.State.imp_cache_cap]
				if t0 >u t1 then
					mem64[stack + frame.old_cap] = t1
					t0 = mem64[state + defs.State.imp_cache_ptr]
					mem64[stack + frame.old_ptr] = t0
					t1 <<= 1
					mem64[stack + frame.new_cap] = t1
					a0 := t1
					a0 <<= 6
					invoke hsys.alloc
					if r0 == 0 then
						goto .ret
					end
					mem64[stack + frame.new_ptr] = r0
					t0 = mem64[stack + frame.new_cap]
					t0 -= 1
					mem64[stack + frame.mask] = t0

					s_idx = 0
					a2 = mem64[stack + frame.old_cap]
					while s_idx <u a2 do
						t0 := s_idx
						t0 <<= 6
						t1 = mem64[stack + frame.old_ptr]
						t0 += t1
						t1 = mem64[t0 + ImpCacheEntry.occupied]
						if t1 ~= 0 then
							a0 = mem64[t0 + ImpCacheEntry.hash]
							a1 = mem64[stack + frame.mask]
							a0 &= a1
							while a0 <=u a1 do
								a3 := a0
								a3 <<= 6
								a4 = mem64[stack + frame.new_ptr]
								a3 += a4
								a5 = mem64[a3 + ImpCacheEntry.occupied]
								if a5 == 0 then
									a4 = mem64[t0 + 0]
									mem64[a3 + 0] = a4
									a4 = mem64[t0 + 8]
									mem64[a3 + 8] = a4
									a4 = mem64[t0 + 16]
									mem64[a3 + 16] = a4
									a4 = mem64[t0 + 24]
									mem64[a3 + 24] = a4
									a4 = mem64[t0 + 32]
									mem64[a3 + 32] = a4
									a4 = mem64[t0 + 40]
									mem64[a3 + 40] = a4
									a4 = mem64[t0 + 48]
									mem64[a3 + 48] = a4
									a4 = mem64[t0 + 56]
									mem64[a3 + 56] = a4
									break
								end
								a0 += 1
								a0 &= a1
							end
						end
						s_idx += 1
					end
					t0 = mem64[stack + frame.new_ptr]
					mem64[state + defs.State.imp_cache_ptr] = t0
					t0 = mem64[stack + frame.new_cap]
					mem64[state + defs.State.imp_cache_cap] = t0
				end
			end

			// Compute combined hash
			a0 := s_rptr
			a1 := s_rlen
			invoke hash_asm_slice
			mem64[stack + frame.hval] = r0
			if s_dlen ~= 0 then
				a0 := s_dptr
				a1 := s_dlen
				invoke hash_asm_slice
				movi @t1, 0x9e3779b97f4a7c15
				r0 *= t1
				t0 = mem64[stack + frame.hval]
				t0 ^= r0
				mem64[stack + frame.hval] = t0
			end

			t0 = mem64[state + defs.State.imp_cache_cap]
			t0 -= 1
			mem64[stack + frame.mask] = t0
			s_idx = mem64[stack + frame.hval]
			s_idx &= t0

		.ins_probe:
			t0 := s_idx
			t0 <<= 6
			t1 = mem64[state + defs.State.imp_cache_ptr]
			t0 += t1
			t1 = mem64[t0 + ImpCacheEntry.occupied]
			if t1 == 0 then
				mem64[t0 + ImpCacheEntry.dir_ptr] = s_dptr
				mem64[t0 + ImpCacheEntry.dir_len] = s_dlen
				mem64[t0 + ImpCacheEntry.raw_ptr] = s_rptr
				mem64[t0 + ImpCacheEntry.raw_len] = s_rlen
				a0 = mem64[stack + frame.res_ptr]
				mem64[t0 + ImpCacheEntry.res_ptr] = a0
				a0 = mem64[stack + frame.res_len]
				mem64[t0 + ImpCacheEntry.res_len] = a0
				a0 = mem64[stack + frame.hval]
				mem64[t0 + ImpCacheEntry.hash] = a0
				a0 = 1
				mem64[t0 + ImpCacheEntry.occupied] = a0
				t1 = mem64[state + defs.State.imp_cache_cnt]
				t1 += 1
				mem64[state + defs.State.imp_cache_cnt] = t1
				goto .ret
			end
			s_idx += 1
			t0 = mem64[stack + frame.mask]
			s_idx &= t0
			goto .ins_probe
		.ret:
		end
		ret
	end

// is_root_self_import(rpath: arg0, rlen: arg1) -> bool: ret0
// Returns 1 if (rpath, rlen) matches normalized State.src_path (direct root self-import).
align 4
is_root_self_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_path @ abi.s0, s_len @ abi.s1, s_nbuf @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(nbuf: u8[4096]), align 16
			s_path := a0
			s_len := a1
			t0 = mem64[state + defs.State.imp_chain]
			if t0 ~= 0 then
				a0 = mem64[t0 + interop_pkg.ImpFrame.prev]
				while a0 ~= 0 do
					t0 := a0
					a0 = mem64[t0 + interop_pkg.ImpFrame.prev]
				end
				t0 = mem64[t0 + interop_pkg.ImpFrame.path_ptr]
			else
				t0 = mem64[state + defs.State.src_path]
			end
			if t0 == 0 then
				r0 = 0
				goto .ret
			end
			addr_stack @s_nbuf, frame.nbuf
			a0 := s_nbuf
			a1 := t0
			invoke normalize_path
			a1 := r0
			a0 := s_nbuf
			a2 := s_path
			a3 := s_len
			invoke hsys.streq_slice
		.ret:
		end
		ret
	end

// resolve_import_path(path_ptr: arg0, path_len: arg1) -> (rpath: ret0, rlen: ret1)
// Resolves candidate path via sys.file_exists (no disk read) and normalizes it.
// Reuses existing mod_cache path pointer on hit (0 arena bytes allocated).
// Deterministic precedence:
//   1. Exact absolute path (starts with '/')
//   2. If path starts with "std/" (rejecting '..' traversal): <std_dir>/<rest>
//   3. Input source file directory (<src_dir>/<path>)
//   4. Explicit -I/--include directories in CLI order (<inc_dirs[i]>/<path>)
//   5. Literal CWD (<path>) + ancestor fallback (src_path parents, ../.. from CWD)
resolve_import_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_ptr @ abi.s0, s_len @ abi.s1, s_buf @ abi.s2, s_src @ abi.s3, s_idx @ abi.s4
		// Locals = 8*8 + 4032 + 4096 = 8192 (0x2000) and nbuf at 4096 (0x1000) for AArch64 imm encoding
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(src_slash: u64, inc_cnt: u64, dir_ptr: u64, dir_len: u64, raw_ptr: u64, raw_len: u64, res_ptr: u64, res_len: u64, pbuf: u8[defs.IMPORT_PATH_BYTES], nbuf: u8[4096]), align 16
			s_ptr := a0
			s_len := a1
			mem64[stack + frame.raw_ptr] = s_ptr
			mem64[stack + frame.raw_len] = s_len
			mem64[stack + frame.res_len] = a2 // import line until a path is found
			addr_stack @s_buf, frame.pbuf

			if s_len == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			if s_len >=u 3900 then
				r0 = 0
				r1 = 0
				goto .ret
			end

			// Compute (src_dir_ptr, src_dir_len) and probe O(1) import path cache before any syscalls
			t0 = 0
			mem64[stack + frame.dir_ptr] = t0
			mem64[stack + frame.dir_len] = t0
			t0 = mem8[s_ptr]
			if t0 ~= '/' then
				s_src = mem64[state + defs.State.src_path]
				if s_src ~= 0 then
					a0 := s_src
					invoke hsys.strlen
					s_idx := r0
					while s_idx >u 0 do
						s_idx -= 1
						t0 = mem8[s_src + s_idx]
						if t0 == '/' then
							mem64[stack + frame.dir_ptr] = s_src
							s_idx += 1
							mem64[stack + frame.dir_len] = s_idx
							break
						end
					end
				end
			end
			a0 = mem64[stack + frame.dir_ptr]
			a1 = mem64[stack + frame.dir_len]
			a2 := s_ptr
			a3 := s_len
			invoke imp_cache_lookup
			if r0 ~= 0 then
				mem64[state + defs.State.last_import_path] = r0
				goto .ret
			end

			// 1. Exact absolute path (starts with '/')
			t0 = mem8[s_ptr]
			if t0 == '/' then
				a0 := s_buf
				a1 := s_ptr
				a2 := s_len
				invoke copy_bytes
				t0 = 0
				mem8[r0] = t0
				a0 := s_buf
				invoke hsys.file_exists
				if r0 ~= 0 then
					goto .found
				end
				r0 = 0
				r1 = 0
				goto .ret
			end

			// 2. If path starts with "std/", reject '..' traversal and probe <std_dir>/<rest>
			if s_len >=u 4 then
				a0 := s_ptr
				a1 = 4
				addr.near @a2, s_std_pfx
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					// Reject any '..' path component after "std/"
					s_idx = 4
				.chk_dotdot:
					if s_idx >=u s_len then
						goto .std_ok
					end
					t0 = mem8[s_ptr + s_idx]
					if t0 == '.' then
						t1 := s_idx
						t1 += 1
						if t1 <u s_len then
							t0 = mem8[s_ptr + t1]
							if t0 == '.' then
								t1 += 1
								if t1 == s_len then
									r0 = 0
									r1 = 0
									goto .ret
								end
								t0 = mem8[s_ptr + t1]
								if t0 == '/' then
									r0 = 0
									r1 = 0
									goto .ret
								end
							end
						end
					end
					// Advance to next '/' component
					while s_idx <u s_len do
						t0 = mem8[s_ptr + s_idx]
						s_idx += 1
						if t0 == '/' then
							break
						end
					end
					goto .chk_dotdot

				.std_ok:
					s_src = mem64[state + defs.State.std_dir]
					if s_src ~= 0 then
						a0 := s_src
						invoke hsys.strlen
						s_idx := r0
						t0 := s_idx
						t0 += s_len
						if t0 <u 3960 then
							a0 := s_buf
							a1 := s_src
							a2 := s_idx
							invoke copy_bytes
							s_src := r0
							if s_idx ~= 0 then
								t0 = mem8[s_src - 1]
								if t0 ~= '/' then
									t0 = '/'
									mem8[s_src] = t0
									s_src += 1
								end
							end
							a0 := s_src
							a1 := s_ptr
							a1 += 4
							a2 := s_len
							a2 -= 4
							invoke copy_bytes
							t0 = 0
							mem8[r0] = t0
							a0 := s_buf
							invoke hsys.file_exists
							if r0 ~= 0 then
								goto .found
							end
						end
					end
				end
			end

			// 2b. Local package resolution via nearest enclosing sapphire.toml ([packages] & [package] hydro)
			a0 = mem64[stack + frame.dir_ptr]
			a1 = mem64[stack + frame.dir_len]
			a2 := s_ptr
			a3 := s_len
			a4 := s_buf
			a5 = mem64[stack + frame.res_len]
			invoke interop_pkg.resolve_pkg_import
			if r0 == 1 then
				goto .found
			end
			if r0 == 2 then
				r0 = 0
				r1 = 1
				goto .ret
			end

			// 3. Input source file directory (<src_dir>/<path>)
			t0 = 0
			mem64[stack + frame.src_slash] = t0
			s_src = mem64[state + defs.State.src_path]
			if s_src ~= 0 then
				a0 := s_src
				invoke hsys.strlen
				s_idx := r0
			.find_src_dir:
				if s_idx == 0 then
					goto .try_inc
				end
				s_idx -= 1
				t0 = mem8[s_src + s_idx]
				if t0 == '/' then
					mem64[stack + frame.src_slash] = s_idx
					t1 := s_idx
					t1 += 1
					t1 += s_len
					if t1 <u 3965 then
						a0 := s_buf
						a1 := s_src
						a2 := s_idx
						a2 += 1
						invoke copy_bytes
						a0 := r0
						a1 := s_ptr
						a2 := s_len
						invoke copy_bytes
						t0 = 0
						mem8[r0] = t0
						a0 := s_buf
						invoke hsys.file_exists
						if r0 ~= 0 then
							goto .found
						end
					end
					goto .try_inc
				end
				goto .find_src_dir
			end

			// 4. Explicit -I/--include directories in CLI order
		.try_inc:
			t0 = mem64[state + defs.State.inc_len]
			mem64[stack + frame.inc_cnt] = t0
			s_idx = 0
		.inc_loop:
			t0 = mem64[stack + frame.inc_cnt]
			if s_idx >=u t0 then
				goto .try_cwd
			end
			t0 = mem64[state + defs.State.inc_dirs]
			if t0 == 0 then
				goto .try_cwd
			end
			t1 := s_idx
			t1 <<= 3
			s_src = mem64[t0 + t1]
			if s_src ~= 0 then
				a0 := s_src
				invoke hsys.strlen
				t0 := r0
				t1 := t0
				t1 += s_len
				if t1 <u 3960 then
					a0 := s_buf
					a1 := s_src
					a2 := t0
					invoke copy_bytes
					s_src := r0
					if s_src >u s_buf then
						t1 = mem8[s_src - 1]
						if t1 ~= '/' then
							t1 = '/'
							mem8[s_src] = t1
							s_src += 1
						end
					end
					a0 := s_src
					a1 := s_ptr
					a2 := s_len
					invoke copy_bytes
					t0 = 0
					mem8[r0] = t0
					a0 := s_buf
					invoke hsys.file_exists
					if r0 ~= 0 then
						goto .found
					end
				end
			end
			s_idx += 1
			goto .inc_loop

			// 5a. Literal CWD (<path>)
		.try_cwd:
			a0 := s_buf
			a1 := s_ptr
			a2 := s_len
			invoke copy_bytes
			t0 = 0
			mem8[r0] = t0
			a0 := s_buf
			invoke hsys.file_exists
			if r0 ~= 0 then
				goto .found
			end

			// 5b. Ancestor directories of src_path (above immediate dir)
			s_src = mem64[state + defs.State.src_path]
			s_idx = mem64[stack + frame.src_slash]
			if s_src ~= 0 then
			.dir_loop:
				if s_idx == 0 then
					goto .try_up
				end
				s_idx -= 1
				t0 = mem8[s_src + s_idx]
				if t0 == '/' then
					t1 := s_idx
					t1 += 1
					t1 += s_len
					if t1 <u 3965 then
						a0 := s_buf
						a1 := s_src
						a2 := s_idx
						a2 += 1
						invoke copy_bytes
						a0 := r0
						a1 := s_ptr
						a2 := s_len
						invoke copy_bytes
						t0 = 0
						mem8[r0] = t0
						a0 := s_buf
						invoke hsys.file_exists
						if r0 ~= 0 then
							goto .found
						end
					end
				end
				goto .dir_loop
			end

			// 5c. Try ../, ../../, ../../../ from CWD
		.try_up:
			s_idx = 1
		.up_loop:
			if s_idx >u 3 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			t0 := s_idx
			t0 <<= 1
			t0 += s_idx
			t0 += s_len
			if t0 <u 3965 then
				s_src := s_buf
				t1 := s_idx
				while t1 ~= 0 do
					a0 := s_src
					addr.near @a1, s_dotdot
					a2 = 3
					invoke copy_bytes
					s_src := r0
					t1 -= 1
				end
				a0 := s_src
				a1 := s_ptr
				a2 := s_len
				invoke copy_bytes
				t0 = 0
				mem8[r0] = t0
				a0 := s_buf
				invoke hsys.file_exists
				if r0 ~= 0 then
					goto .found
				end
			end
			s_idx += 1
			goto .up_loop

		.found:
			// Normalize into nbuf, then check mod_cache before allocating in arena
			addr_stack @s_src, frame.nbuf
			a0 := s_src
			a1 := s_buf
			invoke normalize_path
			s_len := r0
			a0 := s_src
			a1 := s_len
			invoke lookup_mod_cache
			if r0 ~= 0 then
				t1 = mem64[r0 + 8]
				t0 = mem64[r0]
				mem64[stack + frame.res_ptr] = t0
				mem64[stack + frame.res_len] = t1
				mem64[state + defs.State.last_import_path] = t0
				a0 = mem64[stack + frame.dir_ptr]
				a1 = mem64[stack + frame.dir_len]
				a2 = mem64[stack + frame.raw_ptr]
				a3 = mem64[stack + frame.raw_len]
				a4 := t0
				a5 := t1
				invoke imp_cache_insert
				r0 = mem64[stack + frame.res_ptr]
				r1 = mem64[stack + frame.res_len]
				goto .ret
			end
			a0 := s_len
			a0 += 1
			invoke hsys.alloc
			s_ptr := r0
			if s_ptr == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			a0 := s_ptr
			a1 := s_src
			a2 := s_len
			a2 += 1
			invoke copy_bytes
			mem64[state + defs.State.last_import_path] = s_ptr
			a0 = mem64[stack + frame.dir_ptr]
			a1 = mem64[stack + frame.dir_len]
			a2 = mem64[stack + frame.raw_ptr]
			a3 = mem64[stack + frame.raw_len]
			a4 := s_ptr
			a5 := s_len
			invoke imp_cache_insert
			r0 := s_ptr
			r1 := s_len

		.ret:
		end
		ret
	end

// ---- Module Member Lookup ----

// lookup_mod_member(mod_sym_id: arg0, name_ptr: arg1, name_len: arg2) -> sym_id: ret0
lookup_mod_member:
    do
        let r0 @ abi.ret0
        frame save abi.lr, align 16
            invoke interop_reexp.lookup_mod_member_nested
        end
        ret
    end

// ---- Per-Module Private Sub-Import Map (linked from SYMK_MODULE Sym.aux) ----
struct SubImport, layout=c
    ptr:  u64       // alias_ptr
    len:  u64       // alias_len
    mod:  u64       // target_mod_sym
    next: u64       // next SubImport*
end
assert SubImport.SIZE == 32

// add_sub_import(owner_mod: arg0, alias_ptr: arg1, alias_len: arg2, target_mod: arg3)
align 4
add_sub_import:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_own @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_tgt @ abi.s3, s_rec @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_own := a0
            s_ptr := a1
            s_len := a2
            s_tgt := a3
            if s_own == 0 then
                goto .ret
            end
            a0 = 32
            invoke hsys.alloc
            s_rec := r0
            mem64[s_rec + SubImport.ptr] = s_ptr
            mem64[s_rec + SubImport.len] = s_len
            mem64[s_rec + SubImport.mod] = s_tgt
            a0 := s_own
            invoke sema.sym_ptr
            t0 = mem64[r0 + defs.Sym.aux]
            mem64[s_rec + SubImport.next] = t0
            mem64[r0 + defs.Sym.aux] = s_rec
        .ret:
        end
        ret
    end

// lookup_sub_import(owner_mod: arg0, alias_ptr: arg1, alias_len: arg2) -> target_mod_sym: ret0
align 4
lookup_sub_import:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            s_ptr := a1
            s_len := a2
            invoke sema.sym_ptr
            s_cur = mem64[r0 + defs.Sym.aux]
        .loop:
            if s_cur == 0 then
                r0 = 0
                goto .ret
            end
            a0 = mem64[s_cur + SubImport.mod]
            if a0 ~= 0 then
                a0 := s_ptr
                a1 := s_len
                a2 = mem64[s_cur + SubImport.ptr]
                a3 = mem64[s_cur + SubImport.len]
                invoke hsys.streq_slice
                if r0 ~= 0 then
                    r0 = mem64[s_cur + SubImport.mod]
                    goto .ret
                end
            end
            s_cur = mem64[s_cur + SubImport.next]
            goto .loop
        .ret:
        end
        ret
    end

// lookup_asm_contract(owner_mod: arg0, name_ptr: arg1, name_len: arg2) -> found: ret0 (1/0)
// Checks unannotated `contract <name>` records stored on owner_mod.aux with SubImport.mod == 0.
align 4
lookup_asm_contract:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				r0 = 0
				goto .ret
			end
			s_ptr := a1
			s_len := a2
			invoke sema.sym_ptr
			s_cur = mem64[r0 + defs.Sym.aux]
		.loop:
			if s_cur == 0 then
				r0 = 0
				goto .ret
			end
			a0 = mem64[s_cur + SubImport.mod]
			if a0 == 0 then
				a0 := s_ptr
				a1 := s_len
				a2 = mem64[s_cur + SubImport.ptr]
				a3 = mem64[s_cur + SubImport.len]
				invoke hsys.streq_slice
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
			end
			s_cur = mem64[s_cur + SubImport.next]
			goto .loop
		.ret:
		end
		ret
	end

// ---- Signature Type Parser ----

// parse_sig_type(p: arg0, end_p: arg1, line: arg2, allow_opaque: arg3, mod_sym: arg4) -> (tid: ret0, new_p: ret1)
parse_sig_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_p @ abi.s0, s_end @ abi.s1, s_line @ abi.s2, s_const @ abi.s3, s_start @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(allow_op: u64, mod_sym: u64, fnp: u32[defs.FN_PARAMS], fnc: u64, fnr: u64, fnr2: u64), align 16
            s_end := a1
            s_line := a2
            mem64[stack + frame.allow_op] = a3
            mem64[stack + frame.mod_sym] = a4
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                r0 = 0
                r1 := s_p
                goto .ret
            end

            t0 = mem8[s_p]
            if t0 == '[' then
                s_p += 1
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                s_start = 0
                s_const = 0
                while s_p <u s_end do
                    t0 = mem8[s_p]
                    if t0 >=u '0' then
                        if t0 <=u '9' then
                            t0 -= '0'
                            movi @a0, 0xffffffff
                            if s_const <=u a0 then
                                a0 = 10
                                s_const *= a0
                                s_const += t0
                            end
                            s_start = 1
                            s_p += 1
                            goto .arr_cnt_next
                        end
                    end
                    break
                .arr_cnt_next:
                end
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                if s_start == 0 then
                    if s_p >=u s_end then
                        r0 = 0
                        r1 := s_p
                        goto .ret
                    end
                    t0 = mem8[s_p]
                    if t0 ~= ']' then
                        r0 = 0
                        r1 := s_p
                        goto .ret
                    end
                    s_p += 1
                    a0 := s_p
                    a1 := s_end
                    invoke skip_ws
                    s_p := r0
                    s_const = 0
                    t0 := s_p
                    t0 += 5
                    if t0 <=u s_end then
                        a0 := s_p
                        a1 = 5
                        addr.near @a2, s_const_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t0 := s_p
                            t0 += 5
                            if t0 == s_end then
                                s_const = 1
                                s_p := t0
                            else
                                a0 = mem8[t0]
                                invoke is_ident_cont
                                if r0 == 0 then
                                    s_const = 1
                                    s_p += 5
                                end
                            end
                        end
                    end
                    a0 := s_p
                    a1 := s_end
                    a2 := s_line
                    a3 = mem64[stack + frame.allow_op]
                    a4 = mem64[stack + frame.mod_sym]
                    invoke parse_sig_type
                    s_p := r1
                    if r0 == 0 then
                        r0 = 0
                        r1 := s_p
                        goto .ret
                    end
                    a0 := r0
                    a1 := s_const
                    a2 := s_line
                    invoke sema.intern_span_type
                    r1 := s_p
                    goto .ret
                end
                if s_const == 0 then
                    a0 := s_line
                    addr.near @a1, m_bad_sig
                    invoke hsys.diag_err
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                movi @a0, 0xffffffff
                if s_const >u a0 then
                    a0 := s_line
                    addr.near @a1, m_sig_arr_ovf
                    invoke hsys.diag_err
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                if s_p >=u s_end then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                t0 = mem8[s_p]
                if t0 ~= ']' then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                s_p += 1
                a0 := s_p
                a1 := s_end
                a2 := s_line
                a3 = mem64[stack + frame.allow_op]
                a4 = mem64[stack + frame.mod_sym]
                invoke parse_sig_type
                s_p := r1
                if r0 == 0 then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                s_start := r0
                a0 := s_start
                invoke sema.type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.size]
                t0 *= s_const
                movi @a0, 0xffffffff
                if t0 >u a0 then
                    a0 := s_line
                    addr.near @a1, m_sig_arr_ovf
                    invoke hsys.diag_err
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                a0 := s_start
                a1 := s_const
                a2 := s_line
                invoke sema.intern_array_type
                r1 := s_p
                goto .ret
            end
            if t0 == '*' then
                s_p += 1
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                s_const = 0

                // Optional `const` keyword after '*'
                t0 := s_p
                t0 += 5
                if t0 <=u s_end then
                    a0 := s_p
                    a1 = 5
                    addr.near @a2, s_const_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 := s_p
                        t0 += 5
                        if t0 == s_end then
                            s_const = 1
                            s_p := t0
                        else
                            a0 = mem8[t0]
                            invoke is_ident_cont
                            if r0 == 0 then
                                s_const = 1
                                s_p += 5
                            end
                        end
                    end
                end

                a0 := s_p
                a1 := s_end
                a2 := s_line
                a3 = 1
                a4 = mem64[stack + frame.mod_sym]
                invoke parse_sig_type
                s_p := r1
                if r0 == 0 then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                a0 := r0
                a1 := s_const
                a2 := s_line
                invoke sema.intern_ptr_type
                r1 := s_p
                goto .ret
            end

            // Named type (primitive, module struct, or declared Hydro struct)
            a0 := t0
            invoke is_ident_start
            if r0 == 0 then
                a0 := s_line
                addr.near @a1, m_sig_unk_type
                invoke hsys.diag_err
                r0 = 0
                r1 := s_p
                goto .ret
            end
            s_start := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end

            s_const := s_p
            s_const -= s_start

            // Function pointer type: function(T1, T2)[: R]
            a0 := s_start
            a1 := s_const
            addr.near @a2, s_function_kw
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                if s_p >=u s_end then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                t0 = mem8[s_p]
                if t0 ~= '(' then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                s_p += 1
                t0 = 0
                mem64[stack + frame.fnc] = t0
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                if s_p <u s_end then
                    t0 = mem8[s_p]
                    if t0 ~= ')' then
                    .sig_fn_plp:
                        a0 := s_p
                        a1 := s_end
                        a2 := s_line
                        a3 = mem64[stack + frame.allow_op]
                        a4 = mem64[stack + frame.mod_sym]
                        invoke parse_sig_type
                        s_p := r1
                        if r0 == 0 then
                            r0 = 0
                            r1 := s_p
                            goto .ret
                        end
                        t0 = mem64[stack + frame.fnc]
                        if t0 >=u defs.FN_PARAMS then
                            a0 := s_line
                            addr.near @a1, sema.m_c_args
                            invoke hsys.diag_err
                            r0 = 0
                            r1 := s_p
                            goto .ret
                        end
                        addr_stack @a1, frame.fnp
                        mem32[a1 + t0 * 4] = r0:32
                        t0 += 1
                        mem64[stack + frame.fnc] = t0
                        a0 := s_p
                        a1 := s_end
                        invoke skip_ws
                        s_p := r0
                        if s_p <u s_end then
                            t0 = mem8[s_p]
                            if t0 == ',' then
                                s_p += 1
                                goto .sig_fn_plp
                            end
                        end
                    end
                end
                if s_p >=u s_end then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                t0 = mem8[s_p]
                if t0 ~= ')' then
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
                s_p += 1
                t0 = defs.TY_ID_VOID
                mem64[stack + frame.fnr] = t0
                t0 = 0
                mem64[stack + frame.fnr2] = t0
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                if s_p <u s_end then
                    t0 = mem8[s_p]
                    if t0 == ':' then
                        s_p += 1
                        a0 := s_p
                        a1 := s_end
                        invoke skip_ws
                        s_p := r0
                        if s_p <u s_end then
                            t0 = mem8[s_p]
                            if t0 == '(' then
                                s_p += 1
                                a0 := s_p
                                a1 := s_end
                                a2 := s_line
                                a3 = mem64[stack + frame.allow_op]
                                a4 = mem64[stack + frame.mod_sym]
                                invoke parse_sig_type
                                s_p := r1
                                if r0 == 0 then
                                    r0 = 0
                                    r1 := s_p
                                    goto .ret
                                end
                                mem64[stack + frame.fnr] = r0
                                a0 := s_p
                                a1 := s_end
                                invoke skip_ws
                                s_p := r0
                                if s_p >=u s_end then
                                    r0 = 0
                                    r1 := s_p
                                    goto .ret
                                end
                                t0 = mem8[s_p]
                                if t0 ~= ',' then
                                    r0 = 0
                                    r1 := s_p
                                    goto .ret
                                end
                                s_p += 1
                                a0 := s_p
                                a1 := s_end
                                a2 := s_line
                                a3 = mem64[stack + frame.allow_op]
                                a4 = mem64[stack + frame.mod_sym]
                                invoke parse_sig_type
                                s_p := r1
                                if r0 == 0 then
                                    r0 = 0
                                    r1 := s_p
                                    goto .ret
                                end
                                mem64[stack + frame.fnr2] = r0
                                a0 := s_p
                                a1 := s_end
                                invoke skip_ws
                                s_p := r0
                                if s_p >=u s_end then
                                    r0 = 0
                                    r1 := s_p
                                    goto .ret
                                end
                                t0 = mem8[s_p]
                                if t0 ~= ')' then
                                    r0 = 0
                                    r1 := s_p
                                    goto .ret
                                end
                                s_p += 1
                                goto .sig_fn_intern
                            end
                        end
                        a0 := s_p
                        a1 := s_end
                        a2 := s_line
                        a3 = mem64[stack + frame.allow_op]
                        a4 = mem64[stack + frame.mod_sym]
                        invoke parse_sig_type
                        s_p := r1
                        if r0 == 0 then
                            r0 = 0
                            r1 := s_p
                            goto .ret
                        end
                        mem64[stack + frame.fnr] = r0
                    end
                end
            .sig_fn_intern:
                addr_stack @a0, frame.fnp
                a1 = mem64[stack + frame.fnc]
                a2 = mem64[stack + frame.fnr]
                a3 := s_line
                a4 = mem64[stack + frame.fnr2]
                invoke sema.intern_fn_type
                r1 := s_p
                goto .ret
            end

            // Check qualified type `<alias>.<Type>` FIRST (before prim/local lookup!)
            // Resolves `<alias>` in the declaring .asm module's own private sub-imports first,
            // falling back to consumer's lexical scope only for hand-written .asm headers.
            if s_p <u s_end then
                t0 = mem8[s_p]
                if t0 == '.' then
                    s_p += 1
                    a0 = mem64[stack + frame.mod_sym]
                    a1 := s_start
                    a2 := s_const
                    invoke lookup_sub_import
                    if r0 == 0 then
                        a0 := s_start
                        a1 := s_const
                        invoke sema.lookup_sym
                        if r0 ~= 0 then
                            s_start := r0
                            a0 := r0
                            invoke sema.sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_MODULE then
                                r0 := s_start
                            else
                                r0 = 0
                            end
                        end
                    end
                    if r0 ~= 0 then
                        s_start := r0
                        if s_p <u s_end then
                            a0 = mem8[s_p]
                            invoke is_ident_start
                            if r0 ~= 0 then
                                s_const := s_p
                                s_p += 1
                                while s_p <u s_end do
                                    a0 = mem8[s_p]
                                    invoke is_ident_cont
                                    if r0 == 0 then
                                        break
                                    end
                                    s_p += 1
                                end
                                a0 := s_start
                                a1 := s_const
                                a2 := s_p
                                a2 -= s_const
                                invoke lookup_mod_member
                                if r0 ~= 0 then
                                    a0 := r0
                                    invoke sema.sym_ptr
                                    t0:32 = mem32[r0 + defs.Sym.kind]
                                    if t0 == defs.SYMK_STRUCT then
                                        r0:32 = mem32[r0 + defs.Sym.type_id]
                                        r1 := s_p
                                        goto .ret
                                    elseif t0 == defs.SYMK_ENUM then
                                        r0:32 = mem32[r0 + defs.Sym.type_id]
                                        r1 := s_p
                                        goto .ret
                                    elseif t0 == defs.SYMK_TYPE_ALIAS then
                                        r0:32 = mem32[r0 + defs.Sym.type_id]
                                        r1 := s_p
                                        goto .ret
                                    end
                                end
                            end
                        end
                    end
                    a0 := s_line
                    addr.near @a1, m_sig_unk_type
                    invoke hsys.diag_err
                    r0 = 0
                    r1 := s_p
                    goto .ret
                end
            end

            a0 := s_start
            a1 := s_const
            invoke sema.resolve_prim_name
            if r0 ~= 0 then
                r1 := s_p
                goto .ret
            end

            // Look up imported struct/enum/alias in the same .asm module first
            a0 = mem64[stack + frame.mod_sym]
            if a0 ~= 0 then
                a1 := s_start
                a2 := s_const
                invoke lookup_mod_member
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_STRUCT then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                        r1 := s_p
                        goto .ret
                    elseif t0 == defs.SYMK_ENUM then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                        r1 := s_p
                        goto .ret
                    elseif t0 == defs.SYMK_TYPE_ALIAS then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                        r1 := s_p
                        goto .ret
                    end
                end
            end

            a0 := s_start
            a1 := s_const
            invoke sema.lookup_sym
            if r0 ~= 0 then
                a0 := r0
                invoke sema.sym_ptr
                t0:32 = mem32[r0 + defs.Sym.kind]
                if t0 == defs.SYMK_STRUCT then
                    r0:32 = mem32[r0 + defs.Sym.type_id]
                    r1 := s_p
                    goto .ret
                elseif t0 == defs.SYMK_ENUM then
                    r0:32 = mem32[r0 + defs.Sym.type_id]
                    r1 := s_p
                    goto .ret
                end
            end

            t0 = mem64[stack + frame.allow_op]
            if t0 ~= 0 then
                // Opaque foreign .asm struct pointer target -> map pointee to u8 (*u8 / *const u8)
                r0 = defs.TY_ID_U8
                r1 := s_p
                goto .ret
            end

            a0 := s_line
            addr.near @a1, m_sig_unk_type
            invoke hsys.diag_err
            r0 = 0
            r1 := s_p
        .ret:
        end
        ret
    end

// ---- Annotation Line Scanner ----

// parse_hydro_line(p: arg0, end_p: arg1, mod_sym_id: arg2, import_line: arg3, flags: arg4)
// flags: bit 0 = allow_gt6, bit 1 = allow_override_reexp
// Matches: [ws] "//" [ws] "hydro:" [ws] "function" ws <name> "(" [params] ")" [":" (T | "(" T1 "," T2 ")")]
parse_hydro_line:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_line @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fn_ptr: u64, fn_len: u64, owner_sym: u64, phead: u64, ptail: u64, pidx: u64, pn_ptr: u64, pn_len: u64, ptid: u64, ret1: u64, ret2: u64, fn_nid: u64, allow_gt6: u64, ov_sym: u64), align 16
            s_end := a1
            s_mod := a2
            s_line := a3
            mem64[stack + frame.allow_gt6] = a4
            t0 = 0
            mem64[stack + frame.owner_sym] = t0
            mem64[stack + frame.ov_sym] = t0
            invoke skip_ws
            s_p := r0

            // Must start with "//"
            t0 := s_p
            t0 += 2
            if t0 >u s_end then
                goto .ret
            end
            t0 = mem8[s_p]
            if t0 ~= '/' then
                goto .ret
            end
            t0 = mem8[s_p + 1]
            if t0 ~= '/' then
                goto .ret
            end
            s_p += 2

            // Skip ws and match "hydro:"
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            t0 := s_p
            t0 += 6
            if t0 >u s_end then
                goto .ret
            end
            a0 := s_p
            a1 = 6
            addr.near @a2, s_hydro_pfx
            invoke hsys.streq_cstr
            if r0 == 0 then
                goto .ret
            end
            s_p += 6

            // Skip ws and match "function" followed by ws
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            t0 := s_p
            t0 += 9
            if t0 >u s_end then
                goto .ret
            end
            a0 := s_p
            a1 = 8
            addr.near @a2, s_function_kw
            invoke hsys.streq_cstr
            if r0 == 0 then
                goto .ret
            end
            t0 = mem8[s_p + 8]
            if t0 ~= ' ' then
                if t0 ~= 9 then
                    goto .ret
                end
            end
            s_p += 9

            // Parse function name
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            a0 = mem8[s_p]
            invoke is_ident_start
            if r0 == 0 then
                goto .bad_sig
            end
            s_tmp := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            mem64[stack + frame.fn_ptr] = s_tmp
            t0 := s_p
            t0 -= s_tmp
            mem64[stack + frame.fn_len] = t0

            // Optional `.method` for exported methods (`// hydro: function Type.method(...)`)
            if s_p <u s_end then
                t1 = mem8[s_p]
                if t1 == '.' then
                    s_p += 1
                    // Resolve owner Type (SYMK_STRUCT or SYMK_ENUM) in this module
                    a0 := s_mod
                    a1 := s_tmp
                    a2 := t0
                    invoke lookup_mod_member
                    if r0 == 0 then
                        goto .bad_sig
                    end
                    mem64[stack + frame.owner_sym] = r0
                    a0 := r0
                    invoke sema.sym_ptr
                    t1:32 = mem32[r0 + defs.Sym.kind]
                    if t1 ~= defs.SYMK_STRUCT then
                        if t1 ~= defs.SYMK_ENUM then
                            goto .bad_sig
                        end
                    end
                    if s_p >=u s_end then
                        goto .bad_sig
                    end
                    a0 = mem8[s_p]
                    invoke is_ident_start
                    if r0 == 0 then
                        goto .bad_sig
                    end
                    s_tmp := s_p
                    s_p += 1
                    while s_p <u s_end do
                        a0 = mem8[s_p]
                        invoke is_ident_cont
                        if r0 == 0 then
                            break
                        end
                        s_p += 1
                    end
                    mem64[stack + frame.fn_ptr] = s_tmp
                    t0 := s_p
                    t0 -= s_tmp
                    mem64[stack + frame.fn_len] = t0

                    // Reject duplicate method on this owner type
                    a0 = mem64[stack + frame.owner_sym]
                    a1 := s_tmp
                    a2 := t0
                    invoke sema.lookup_method
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_dup_import_sym
                        invoke hsys.diag_err
                        goto .ret
                    end
                    goto .fn_name_ok
                end
            end

            // Reject duplicate free symbol in this module (unless overriding a re-exported function in a .hydro facade)
            a0 := s_mod
            a1 := s_tmp
            a2 := t0
            invoke lookup_mod_member
            if r0 ~= 0 then
                t1 = mem64[stack + frame.allow_gt6]
                t1 &= 2
                if t1 ~= 0 then
                    mem64[stack + frame.ov_sym] = r0
                    a0 := r0
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_IMPORT_FUNC then
                        t1:32 = mem32[r0 + defs.Sym.flags]
                        t1 &= defs.SFLG_NOINLINE
                        if t1 ~= 0 then
                            goto .fn_name_ok
                        end
                    end
                    t0 = 0
                    mem64[stack + frame.ov_sym] = t0
                end
                a0 := s_line
                addr.near @a1, m_dup_import_sym
                invoke hsys.diag_err
                goto .ret
            end
        .fn_name_ok:

            // Expect '('
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 ~= '(' then
                goto .bad_sig
            end
            s_p += 1

            t0 = 0
            mem64[stack + frame.phead] = t0
            mem64[stack + frame.ptail] = t0
            mem64[stack + frame.pidx] = t0

            // Parse 0..6 params
        .prm_loop:
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 == ')' then
                s_p += 1
                goto .prm_done
            end

            // Param name
            a0 := t0
            invoke is_ident_start
            if r0 == 0 then
                goto .bad_sig
            end
            s_tmp := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            mem64[stack + frame.pn_ptr] = s_tmp
            t0 := s_p
            t0 -= s_tmp
            mem64[stack + frame.pn_len] = t0

            // Expect ':'
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 ~= ':' then
                goto .bad_sig
            end
            s_p += 1

            // Param type
            a0 := s_p
            a1 := s_end
            a2 := s_line
            a3 = 0
            a4 := s_mod
            invoke parse_sig_type
            s_p := r1
            if r0 == 0 then
                goto .ret
            end
            mem64[stack + frame.ptid] = r0
            a0 := r0
            invoke sema.type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_STRUCT then
                goto .bad_sig
            elseif t0 == defs.TY_ARRAY then
                goto .bad_sig
            end

            // Allocate synthetic NK_PARAM node
            a0 = defs.NK_PARAM
            a1 := s_line
            invoke parser.alloc_node
            s_tmp := r0
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke parser.node_ptr
                t0 = mem64[stack + frame.ptid]
                mem32[r0 + defs.AstNode.type_id] = t0:32
                t0 = mem64[stack + frame.pn_ptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.pn_len]
                mem64[r0 + defs.AstNode.len] = t0
                t0 = mem64[stack + frame.pidx]
                mem64[r0 + defs.AstNode.val] = t0
                t0 += 1
                mem64[stack + frame.pidx] = t0

                t1 = mem64[stack + frame.phead]
                if t1 == 0 then
                    mem64[stack + frame.phead] = s_tmp
                    mem64[stack + frame.ptail] = s_tmp
                else
                    a0 = mem64[stack + frame.ptail]
                    invoke parser.node_ptr
                    mem32[r0 + defs.AstNode.next] = s_tmp:32
                    mem64[stack + frame.ptail] = s_tmp
                end
            end

            // Optional ',' or ')'
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                goto .bad_sig
            end
            t0 = mem8[s_p]
            if t0 == ',' then
                s_p += 1
                goto .prm_loop
            end
            if t0 == ')' then
                s_p += 1
                goto .prm_done
            end
            goto .bad_sig

        .prm_done:
            t0 = mem64[stack + frame.pidx]
            if t0 >u 6 then
                // Hydro-generated .asm modules carry `// @hydro-tool ` provenance and use the
                // internal xargs stack-pack convention for >6 params; hand-written .asm FFI stays 6 GP args.
                t1 = mem64[stack + frame.allow_gt6]
                t1 &= 1
                if t1 == 0 then
                    a0 := s_line
                    addr.near @a1, m_sig_too_many
                    invoke hsys.diag_err
                    goto .ret
                end
            end

            // Optional return type: `: T` or `: (T1, T2)`
            t0 = defs.TY_ID_VOID
            mem64[stack + frame.ret1] = t0
            mem64[stack + frame.ret2] = t0

            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p <u s_end then
                t0 = mem8[s_p]
                if t0 == ':' then
                    s_p += 1
                    a0 := s_p
                    a1 := s_end
                    invoke skip_ws
                    s_p := r0
                    if s_p >=u s_end then
                        goto .bad_sig
                    end
                    t0 = mem8[s_p]
                    if t0 == '(' then
                        s_p += 1
                        a0 := s_p
                        a1 := s_end
                        a2 := s_line
                        a3 = 0
                        a4 := s_mod
                        invoke parse_sig_type
                        s_p := r1
                        if r0 == 0 then
                            goto .ret
                        end
                        mem64[stack + frame.ret1] = r0
                        a0 := s_p
                        a1 := s_end
                        invoke skip_ws
                        s_p := r0
                        if s_p <u s_end then
                            t0 = mem8[s_p]
                            if t0 == ',' then
                                s_p += 1
                                a0 := s_p
                                a1 := s_end
                                a2 := s_line
                                a3 = 0
                                a4 := s_mod
                                invoke parse_sig_type
                                s_p := r1
                                if r0 == 0 then
                                    goto .ret
                                end
                                mem64[stack + frame.ret2] = r0
                            end
                        end
                        a0 := s_p
                        a1 := s_end
                        invoke skip_ws
                        s_p := r0
                        if s_p >=u s_end then
                            goto .bad_sig
                        end
                        t0 = mem8[s_p]
                        if t0 ~= ')' then
                            goto .bad_sig
                        end
                    else
                        a0 := s_p
                        a1 := s_end
                        a2 := s_line
                        a3 = 0
                        a4 := s_mod
                        invoke parse_sig_type
                        s_p := r1
                        if r0 == 0 then
                            goto .ret
                        end
                        mem64[stack + frame.ret1] = r0
                    end
                end
            end

            // Reject aggregate struct/array return types on imported // hydro: function signatures
            // Also reject 2-value returns containing *x3/*x4 vectors (which already use ret0+ret1)
            a0 = mem64[stack + frame.ret1]
            if a0 ~= 0 then
                invoke sema.type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                t1:32 = mem32[r0 + defs.TypeDesc.size]
                if t0 == defs.TY_STRUCT then
                    goto .bad_sig
                elseif t0 == defs.TY_ARRAY then
                    goto .bad_sig
                elseif t0 == defs.TY_VEC then
                    if t1 >u 8 then
                        a0 = mem64[stack + frame.ret2]
                        if a0 ~= defs.TY_ID_VOID then
                            goto .bad_sig
                        end
                    end
                end
            end
            a0 = mem64[stack + frame.ret2]
            if a0 ~= 0 then
                invoke sema.type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                t1:32 = mem32[r0 + defs.TypeDesc.size]
                if t0 == defs.TY_STRUCT then
                    goto .bad_sig
                elseif t0 == defs.TY_ARRAY then
                    goto .bad_sig
                elseif t0 == defs.TY_VEC then
                    if t1 >u 8 then
                        goto .bad_sig
                    end
                end
            end

            // Allocate synthetic NK_FUNC_DECL node
            a0 = defs.NK_FUNC_DECL
            a1 := s_line
            invoke parser.alloc_node
            mem64[stack + frame.fn_nid] = r0
            if r0 ~= 0 then
                a0 := r0
                invoke parser.node_ptr
                t0 = mem64[stack + frame.phead]
                mem32[r0 + defs.AstNode.a] = t0:32
                t0 = mem64[stack + frame.ret1]
                mem32[r0 + defs.AstNode.type_id] = t0:32
                t0 = defs.NFLG_EXTERN_ASM
                t1 = mem64[stack + frame.ret2]
                if t1 ~= defs.TY_ID_VOID then
                    t0 |= defs.NFLG_HAS_RET2
                end
                mem32[r0 + defs.AstNode.flags] = t0:32
                t0 = mem64[stack + frame.fn_ptr]
                mem64[r0 + defs.AstNode.ptr] = t0
                t0 = mem64[stack + frame.fn_len]
                mem64[r0 + defs.AstNode.len] = t0
            end

            // If overriding a re-exported facade function, update its signature in-place
            s_tmp = mem64[stack + frame.ov_sym]
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke sema.sym_ptr
                t0 = mem64[stack + frame.ret1]
                mem32[r0 + defs.Sym.type_id] = t0:32
                t0 = mem64[stack + frame.ret2]
                mem32[r0 + defs.Sym.ret2_type_id] = t0:32
                t0:32 = mem32[r0 + defs.Sym.flags]
                movi @t1, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS | defs.SFLG_CLOBBER_PROVEN
                t0 &= t1
                t1 := t0
                t1 &= defs.SFLG_CLOBBER_PROVEN
                if t1 == 0 then
                    t0 |= defs.SFLG_WIDE_CLOBBERS
                end
                t0 |= defs.SFLG_EXTERN_ASM
                mem32[r0 + defs.Sym.flags] = t0:32
                t0 = mem64[stack + frame.fn_nid]
                mem32[r0 + defs.Sym.node_id] = t0:32
                t0 = mem64[stack + frame.pidx]
                mem64[r0 + defs.Sym.val] = t0
                goto .ret
            end

            // Allocate SYMK_METHOD (if owner_sym != 0) or SYMK_IMPORT_FUNC
            t0 = mem64[stack + frame.owner_sym]
            if t0 ~= 0 then
                a0 = defs.SYMK_METHOD
            else
                a0 = defs.SYMK_IMPORT_FUNC
            end
            movi @a1, INTEROP_SCOPE_CLOSED
            a2 = mem64[stack + frame.fn_ptr]
            a3 = mem64[stack + frame.fn_len]
            a4 := s_line
            invoke sema.alloc_sym
            s_tmp := r0
            if s_tmp ~= 0 then
                a0 := s_tmp
                invoke sema.sym_ptr
                t0 = mem64[stack + frame.ret1]
                mem32[r0 + defs.Sym.type_id] = t0:32
                t0 = mem64[stack + frame.ret2]
                mem32[r0 + defs.Sym.ret2_type_id] = t0:32
                t0 = defs.SFLG_EXTERN_ASM
                t0 |= defs.SFLG_WIDE_CLOBBERS
                mem32[r0 + defs.Sym.flags] = t0:32
                t1 = mem64[stack + frame.owner_sym]
                if t1 ~= 0 then
                    mem32[r0 + defs.Sym.slot] = t1:32
                else
                    mem32[r0 + defs.Sym.slot] = s_mod:32
                end
                t0 = mem64[stack + frame.fn_nid]
                mem32[r0 + defs.Sym.node_id] = t0:32
                t0 = mem64[stack + frame.pidx]
                mem64[r0 + defs.Sym.val] = t0
                t0 = 0
                mem64[r0 + defs.Sym.aux] = t0

                // Prepend to owner_sym.val (method) or mod_sym.val (free function)
                s_p := r0
                a0 = mem64[stack + frame.owner_sym]
                if a0 == 0 then
                    a0 := s_mod
                end
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem32[s_p + defs.Sym.next_field] = t0:32
                mem64[r0 + defs.Sym.val] = s_tmp
            end
            goto .ret

        .bad_sig:
            a0 := s_line
            addr.near @a1, m_bad_sig
            invoke hsys.diag_err
        .ret:
        end
        ret
    end

// lookup_mod_method_mangled(mod_sym: arg0, ptr: arg1, len: arg2) -> sym_id: ret0
// Matches `<Owner>__<method>` against methods attached to SYMK_STRUCT/SYMK_ENUM members of mod_sym.
lookup_mod_method_mangled:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_mod @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_i @ abi.s3, s_owner @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_mod := a0
            s_ptr := a1
            s_len := a2
            if s_len <u 4 then
                r0 = 0
                goto .ret
            end
            s_i = 1
        .scan:
            t0 := s_i
            t0 += 2
            if t0 >=u s_len then
                r0 = 0
                goto .ret
            end
            t0 = mem8[s_ptr + s_i]
            if t0 == '_' then
                t1 := s_i
                t1 += 1
                t0 = mem8[s_ptr + t1]
                if t0 == '_' then
                    a0 := s_mod
                    a1 := s_ptr
                    a2 := s_i
                    invoke lookup_mod_member
                    if r0 ~= 0 then
                        s_owner := r0
                        a0 := r0
                        invoke sema.sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_STRUCT then
                            goto .try_meth
                        elseif t0 == defs.SYMK_ENUM then
                        .try_meth:
                            a0 := s_owner
                            a1 := s_ptr
                            a1 += s_i
                            a1 += 2
                            a2 := s_len
                            a2 -= s_i
                            a2 -= 2
                            invoke sema.lookup_method
                            if r0 ~= 0 then
                                goto .ret
                            end
                        elseif t0 == defs.SYMK_MODULE then
                            a0 := s_owner
                            a1 := s_ptr
                            a1 += s_i
                            a1 += 2
                            a2 := s_len
                            a2 -= s_i
                            a2 -= 2
                            invoke lookup_mod_member
                            if r0 ~= 0 then
                                goto .ret
                            end
                            a0 := s_owner
                            a1 := s_ptr
                            a1 += s_i
                            a1 += 2
                            a2 := s_len
                            a2 -= s_i
                            a2 -= 2
                            invoke lookup_mod_method_mangled
                            if r0 ~= 0 then
                                goto .ret
                            end
                        end
                    end
                end
            end
            s_i += 1
            goto .scan
        .ret:
        end
        ret
    end

// ---- Imported .asm Contract Clobber Tightness Scanner (Issue #48) ----

// is_volgp_clobber_tok(ptr: arg0, len: arg1) -> ret0 = 1 iff token is exact `abi.volatile_gp`
contract is_volgp_clobber_tok
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
is_volgp_clobber_tok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_ptr @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ptr := a0
            s_len := a1
            r0 = 0
            if s_len == 15 then
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, s_abi_volgp_tok
                invoke hsys.streq_cstr
            end
        end
        ret
    end

// is_tight_clobber_tok(ptr: arg0, len: arg1) -> bool: ret0
// Returns 1 iff token is within the tight portable GP clobber set:
//   none, flags, abi.arg0..5, abi.ret0..1, abi.t0..1,
//   x0..x5, x9, x10 (aapcs64), rax, rcx, rdx, rsi, rdi, r8..r11 (sysv_x64).
is_tight_clobber_tok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_ptr @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ptr := a0
            s_len := a1

            // x0..x5, x9 (2-char aapcs64 tight GP regs)
            if s_len == 2 then
                t0 = mem8[s_ptr]
                if t0 == 'x' then
                    t0 = mem8[s_ptr + 1]
                    if t0 >=u '0' then
                        if t0 <=u '5' then
                            r0 = 1
                            goto .ret
                        end
                    end
                    if t0 == '9' then
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // abi.arg0..5 and abi.ret0..1 (8-char portable aliases)
            if s_len == 8 then
                a0 := s_ptr
                a1 = 7
                addr.near @a2, s_abi_arg_pfx
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem8[s_ptr + 7]
                    if t0 >=u '0' then
                        if t0 <=u '5' then
                            r0 = 1
                            goto .ret
                        end
                    end
                end
                a0 := s_ptr
                a1 = 7
                addr.near @a2, s_abi_ret_pfx
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem8[s_ptr + 7]
                    if t0 == '0' then
                        r0 = 1
                        goto .ret
                    end
                    if t0 == '1' then
                        r0 = 1
                        goto .ret
                    end
                end
            end

            // abi.t0..1 (6-char portable aliases)
            if s_len == 6 then
                a0 := s_ptr
                a1 = 5
                addr.near @a2, s_abi_t_pfx
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem8[s_ptr + 5]
                    if t0 == '0' then
                        r0 = 1
                        goto .ret
                    end
                    if t0 == '1' then
                        r0 = 1
                        goto .ret
                    end
                end
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_none_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_flags_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_x10_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rax_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rcx_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_rdx_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            // Only treat rsi/rdi as tight volatile on concrete SysV/Darwin x64 (callee-saved on win64_x64 & unsafe in portable)
            t0 = mem64[state + defs.State.target_abi]
            if t0 == defs.ABI_SYSV_X64 then
                goto .chk_rsi_rdi
            elseif t0 == defs.ABI_DARWIN_X64 then
            .chk_rsi_rdi:
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, s_rsi_tok
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    goto .ret
                end

                a0 := s_ptr
                a1 := s_len
                addr.near @a2, s_rdi_tok
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    goto .ret
                end
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r8_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r9_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r10_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .ret
            end

            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_r11_tok
            invoke hsys.streq_cstr
        .ret:
        end
        ret
    end

// is_fp_clobber_tok(ptr: arg0, len: arg1) -> ret0 = 1 if token clobbers FP/vector regs
// Recognizes: abi.volatile (exact), abi.farg*, abi.fret*, xmm*, ymm*, zmm*, v<d>*, s<d>*, d<d>*, q<d>*, h<d>*
align 4
is_fp_clobber_tok:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ptr @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ptr := a0
            s_len := a1
            if s_len == 0 then
                r0 = 0
                goto .ret
            end

            // Exact `abi.volatile` (note: `abi.volatile_gp` is GP-only, must NOT match!)
            addr.near @a2, s_abi_vol_tok
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                r0 = 1
                goto .ret
            end

            // Prefix `abi.farg` or `abi.fret` (len >= 8)
            if s_len >=u 8 then
                a0 := s_ptr
                a1 = 8
                addr.near @a2, s_abi_farg_pfx
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = 1
                    goto .ret
                end
                a0 := s_ptr
                a1 = 8
                addr.near @a2, s_abi_fret_pfx
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = 1
                    goto .ret
                end
            end

            // x86 vector regs: xmm*, ymm*, zmm* (len >= 4)
            if s_len >=u 4 then
                t0 = mem8[s_ptr]
                if t0 == 'x' then
                    goto .chk_mm
                elseif t0 == 'y' then
                    goto .chk_mm
                elseif t0 == 'z' then
                .chk_mm:
                    t0 = mem8[s_ptr + 1]
                    if t0 == 'm' then
                        t0 = mem8[s_ptr + 2]
                        if t0 == 'm' then
                            t0 = mem8[s_ptr + 3]
                            if t0 >=u '0' then
                                if t0 <=u '9' then
                                    r0 = 1
                                    goto .ret
                                end
                            end
                        end
                    end
                end
            end

            // AArch64 vector/FP regs: v0..v31, s0..s31, d0..d31, q0..q31, h0..h31, b0..b31
            // Also handles ranges like v0..v7, v16..v31, d0..d7, q0..q7, b0..b31.
            if s_len >=u 2 then
                t0 = mem8[s_ptr]
                t1 = mem8[s_ptr + 1]
                if t1 >=u '0' then
                    if t1 <=u '9' then
                        match t0
                        when 'v', 's', 'd', 'q', 'h', 'b' then
                            if s_len == 2 then
                                r0 = 1
                                goto .ret
                            end
                            t0 = mem8[s_ptr + 2]
                            if t0 >=u '0' then
                                if t0 <=u '9' then
                                    if s_len == 3 then
                                        r0 = 1
                                        goto .ret
                                    end
                                    if s_len >=u 5 then
                                        t0 = mem8[s_ptr + 3]
                                        if t0 == '.' then
                                            t0 = mem8[s_ptr + 4]
                                            if t0 == '.' then
                                                r0 = 1
                                                goto .ret
                                            end
                                        end
                                    end
                                end
                            elseif t0 == '.' then
                                if s_len >=u 4 then
                                    t0 = mem8[s_ptr + 3]
                                    if t0 == '.' then
                                        r0 = 1
                                        goto .ret
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
        .ret:
        end
        ret
    end

// strip_line_comments(p: arg0, end_p: arg1, in_blk_cmt_ptr: arg2, cmt_ptr_out: arg3, cmt_end_out: arg4) -> (new_p: ret0, new_end: ret1)
// Quote-aware line comment stripper. Zero-alloc on normal lines; allocates an arena copy only when
// an inline `/* ... */` comment closes on the same line, preserving trailing `//` slices if requested.
align 4
strip_line_comments:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_p @ abi.s0, s_end @ abi.s1, s_blk @ abi.s2, s_cptr @ abi.s3, s_cend @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf_start: u64), align 16
			s_p := a0
			s_end := a1
			s_blk := a2
			s_cptr := a3
			s_cend := a4
			t0 = 0
			if s_cptr ~= 0 then
				mem64[s_cptr] = t0
			end
			if s_cend ~= 0 then
				mem64[s_cend] = t0
			end

			// Fast path: scan [s_p, s_end) for '/' first — lines without '/' have no // or /* comments
			t0 := s_p
			while t0 <u s_end do
				t1 = mem8[t0]
				if t1 == '/' then
					goto .has_slash
				end
				t0 += 1
			end
			r0 := s_p
			r1 := s_end
			goto .ret

		.has_slash:
			// Quote-aware scan [s_p, s_end) with zero allocations
			t0 := s_p
			a2 = 0
			while t0 <u s_end do
				t1 = mem8[t0]
				if a2 ~= 0 then
					if t1 == 92 then
						t0 += 2
						continue
					end
					if t1 == a2 then
						a2 = 0
					end
					t0 += 1
					continue
				end
				if t1 == 34 then
					a2 = 34
					t0 += 1
					continue
				end
				if t1 == 39 then
					a2 = 39
					t0 += 1
					continue
				end
				if t1 == '/' then
					t1 := t0
					t1 += 1
					if t1 <u s_end then
						t1 = mem8[t1]
						if t1 == '/' then
							if s_cptr ~= 0 then
								a3 := t0
								a3 += 2
								mem64[s_cptr] = a3
							end
							if s_cend ~= 0 then
								mem64[s_cend] = s_end
							end
							r0 := s_p
							r1 := t0
							goto .ret
						elseif t1 == '*' then
							a3 := t0
							a3 += 2
							a4 = 0
							while a3 <u s_end do
								t1 = mem8[a3]
								if t1 == '*' then
									t1 := a3
									t1 += 1
									if t1 <u s_end then
										t1 = mem8[t1]
										if t1 == '/' then
											a4 = 1
											break
										end
									end
								end
								a3 += 1
							end
							if a4 ~= 0 then
								goto .copy_inline
							end
							t1 = 1
							mem64[s_blk] = t1
							r0 := s_p
							r1 := t0
							goto .ret
						end
					end
				end
				t0 += 1
			end
			r0 := s_p
			r1 := s_end
			goto .ret

		.copy_inline:
			a0 := s_end
			a0 -= s_p
			invoke hsys.alloc
			if r0 == 0 then
				r0 := s_p
				r1 := s_end
				goto .ret
			end
			mem64[stack + frame.buf_start] = r0
			a5 := r0
			t0 := s_p
			a2 = 0
			while t0 <u s_end do
				t1 = mem8[t0]
				if a2 ~= 0 then
					if t1 == 92 then
						mem8[a5] = t1
						a5 += 1
						t0 += 1
						if t0 <u s_end then
							t1 = mem8[t0]
							mem8[a5] = t1
							a5 += 1
							t0 += 1
						end
						continue
					end
					if t1 == a2 then
						a2 = 0
					end
					mem8[a5] = t1
					a5 += 1
					t0 += 1
					continue
				end
				if t1 == 34 then
					a2 = 34
					mem8[a5] = t1
					a5 += 1
					t0 += 1
					continue
				end
				if t1 == 39 then
					a2 = 39
					mem8[a5] = t1
					a5 += 1
					t0 += 1
					continue
				end
				if t1 == '/' then
					t1 := t0
					t1 += 1
					if t1 <u s_end then
						t1 = mem8[t1]
						if t1 == '/' then
							if s_cptr ~= 0 then
								a3 := t0
								a3 += 2
								mem64[s_cptr] = a3
							end
							if s_cend ~= 0 then
								mem64[s_cend] = s_end
							end
							break
						elseif t1 == '*' then
							a3 := t0
							a3 += 2
							a4 = 0
							while a3 <u s_end do
								t1 = mem8[a3]
								if t1 == '*' then
									t1 := a3
									t1 += 1
									if t1 <u s_end then
										t1 = mem8[t1]
										if t1 == '/' then
											a4 = 1
											break
										end
									end
								end
								a3 += 1
							end
							if a4 ~= 0 then
								t1 = ' '
								mem8[a5] = t1
								a5 += 1
								t0 := a3
								t0 += 2
								continue
							end
							t1 = 1
							mem64[s_blk] = t1
							break
						end
					end
				end
				t1 = mem8[t0]
				mem8[a5] = t1
				a5 += 1
				t0 += 1
			end
			r0 = mem64[stack + frame.buf_start]
			r1 := a5
		.ret:
		end
		ret
	end

struct ScanOut, layout=c
	alias_head:  u64
	mod_ver:     u64
	hlines_ptr:  u64
	hlines_cnt:  u64
	hlines_cap:  u64
	cspans_ptr:  u64
	cspans_cnt:  u64
	cspans_cap:  u64
end
assert ScanOut.SIZE == 64

// push_hydro_line(out: arg0, ptr: arg1, end_p: arg2, line_no: arg3)
// Appends a `// hydro: function` line slice (32B: ptr, end_p, line_no, 0) to ScanOut.hlines.
align 4
push_hydro_line:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_out @ abi.s0, s_ptr @ abi.s1, s_end @ abi.s2, s_ln @ abi.s3, s_old @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_out := a0
			s_ptr := a1
			s_end := a2
			s_ln := a3
			if s_out == 0 then
				goto .ret
			end
			t0 = mem64[s_out + ScanOut.hlines_cnt]
			t1 = mem64[s_out + ScanOut.hlines_cap]
			if t0 >=u t1 then
				if t1 == 0 then
					t1 = 32
				else
					t1 <<= 1
				end
				s_old = mem64[s_out + ScanOut.hlines_ptr]
				mem64[s_out + ScanOut.hlines_cap] = t1
				a0 := t1
				a0 <<= 5
				invoke hsys.alloc
				if r0 == 0 then
					goto .ret
				end
				if s_old ~= 0 then
					t0 = mem64[s_out + ScanOut.hlines_cnt]
					t0 <<= 5
					a1 = 0
					while a1 <u t0 do
						t1 = mem64[s_old + a1]
						mem64[r0 + a1] = t1
						a1 += 8
					end
				end
				mem64[s_out + ScanOut.hlines_ptr] = r0
			end
			t0 = mem64[s_out + ScanOut.hlines_cnt]
			t1 := t0
			t1 <<= 5
			a0 = mem64[s_out + ScanOut.hlines_ptr]
			t1 += a0
			mem64[t1] = s_ptr
			mem64[t1 + 8] = s_end
			mem64[t1 + 16] = s_ln
			t0 += 1
			mem64[s_out + ScanOut.hlines_cnt] = t0
		.ret:
		end
		ret
	end

// push_contract_span(out: arg0, start: arg1, end_p: arg2, flags: arg3)
// Appends a contract/dll_import block span (32B: start, end_p, flags, 0) to ScanOut.cspans.
align 4
push_contract_span:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_out @ abi.s0, s_st @ abi.s1, s_en @ abi.s2, s_fl @ abi.s3, s_old @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_out := a0
			s_st := a1
			s_en := a2
			s_fl := a3
			if s_out == 0 then
				goto .ret
			end
			t0 = mem64[s_out + ScanOut.cspans_cnt]
			t1 = mem64[s_out + ScanOut.cspans_cap]
			if t0 >=u t1 then
				if t1 == 0 then
					t1 = 32
				else
					t1 <<= 1
				end
				s_old = mem64[s_out + ScanOut.cspans_ptr]
				mem64[s_out + ScanOut.cspans_cap] = t1
				a0 := t1
				a0 <<= 5
				invoke hsys.alloc
				if r0 == 0 then
					goto .ret
				end
				if s_old ~= 0 then
					t0 = mem64[s_out + ScanOut.cspans_cnt]
					t0 <<= 5
					a1 = 0
					while a1 <u t0 do
						t1 = mem64[s_old + a1]
						mem64[r0 + a1] = t1
						a1 += 8
					end
				end
				mem64[s_out + ScanOut.cspans_ptr] = r0
			end
			t0 = mem64[s_out + ScanOut.cspans_cnt]
			t1 := t0
			t1 <<= 5
			a0 = mem64[s_out + ScanOut.cspans_ptr]
			t1 += a0
			mem64[t1] = s_st
			mem64[t1 + 8] = s_en
			mem64[t1 + 16] = s_fl
			t0 += 1
			mem64[s_out + ScanOut.cspans_cnt] = t0
		.ret:
		end
		ret
	end

// apply_contract_spans(spans_ptr: arg0, spans_cnt: arg1, mod_sym: arg2)
// Processes ONLY recorded `contract` and `dll_import` spans collected in Pass 1, then finalizes clobber flags.
align 4
apply_contract_spans:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_p @ abi.s3, s_lend @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(spans_ptr: u64, spans_cnt: u64, span_i: u64, cur_sym: u64, wstart: u64, wlen: u64, tstart: u64, in_blk_cmt: u64, flags: u64, first_line: u64, out_line: u64, ret_type: u64, out_mask: u64, ret2_type: u64), align 16
			mem64[stack + frame.spans_ptr] = a0
			mem64[stack + frame.spans_cnt] = a1
			s_mod := a2
			t0 = 0
			mem64[stack + frame.span_i] = t0

		.span_loop:
			t0 = mem64[stack + frame.span_i]
			t1 = mem64[stack + frame.spans_cnt]
			if t0 >=u t1 then
				goto .finalize
			end
			t1 := t0
			t1 <<= 5
			a0 = mem64[stack + frame.spans_ptr]
			t1 += a0
			s_cur = mem64[t1]
			s_end = mem64[t1 + 8]
			a0 = mem64[t1 + 16]
			mem64[stack + frame.flags] = a0
			t0 += 1
			mem64[stack + frame.span_i] = t0
			t0 = 0
			mem64[stack + frame.cur_sym] = t0
			mem64[stack + frame.in_blk_cmt] = t0
			t0 = 1
			mem64[stack + frame.first_line] = t0

		.line_loop:
			if s_cur >=u s_end then
				goto .span_loop
			end
			s_p := s_cur
			while s_cur <u s_end do
				t0 = mem8[s_cur]
				if t0 == 10 then
					break
				end
				s_cur += 1
			end
			s_lend := s_cur
			if s_cur <u s_end then
				s_cur += 1
			end
			if s_lend >u s_p then
				t0 = mem8[s_lend - 1]
				if t0 == 13 then
					s_lend -= 1
				end
			end

			// Track multi-line `/* ... */` block comments across lines
			t0 = mem64[stack + frame.in_blk_cmt]
			if t0 ~= 0 then
				while s_p <u s_lend do
					t0 = mem8[s_p]
					if t0 == '*' then
						t1 := s_p
						t1 += 1
						if t1 <u s_lend then
							t1 = mem8[t1]
							if t1 == '/' then
								s_p += 2
								t0 = 0
								mem64[stack + frame.in_blk_cmt] = t0
								break
							end
						end
					end
					s_p += 1
				end
				t0 = mem64[stack + frame.in_blk_cmt]
				if t0 ~= 0 then
					goto .line_loop
				end
			end

			// Strip comments (quote-aware)
			a0 := s_p
			a1 := s_lend
			addr_stack @a2, frame.in_blk_cmt
			a3 = 0
			a4 = 0
			invoke strip_line_comments
			s_p := r0
			s_lend := r1

			a0 := s_p
			a1 := s_lend
			invoke skip_ws
			s_p := r0
			if s_p >=u s_lend then
				goto .line_loop
			end

			// Read first word
			mem64[stack + frame.wstart] = s_p
			while s_p <u s_lend do
				t0 = mem8[s_p]
				if t0 == ' ' then
					break
				end
				if t0 == 9 then
					break
				end
				s_p += 1
			end
			t0 := s_p
			t1 = mem64[stack + frame.wstart]
			t0 -= t1
			mem64[stack + frame.wlen] = t0

			// First line of span: `dll_import ...` or `contract <name>`
			t0 = mem64[stack + frame.first_line]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.first_line] = t0
				t0 = mem64[stack + frame.flags]
				t0 &= 2
				if t0 ~= 0 then
					goto .line_loop
				end
				// `contract <name>` header
				a0 := s_p
				a1 := s_lend
				invoke skip_ws
				s_p := r0
				if s_p >=u s_lend then
					goto .span_loop
				end
				mem64[stack + frame.wstart] = s_p
				while s_p <u s_lend do
					a0 = mem8[s_p]
					invoke is_ident_cont
					if r0 == 0 then
						break
					end
					s_p += 1
				end
				a1 = mem64[stack + frame.wstart]
				a2 := s_p
				a2 -= a1
				if a2 == 0 then
					goto .span_loop
				end
				a0 := s_mod
				invoke lookup_mod_member
				if r0 ~= 0 then
					s_p := r0
					a0 := s_p
					invoke sema.sym_ptr
					t0:32 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_IMPORT_FUNC then
						mem64[stack + frame.cur_sym] = s_p
						t0 = mem64[r0 + defs.Sym.aux]
						t0 |= 1
						mem64[r0 + defs.Sym.aux] = t0
						goto .line_loop
					end
					goto .span_loop
				end
				a0 := s_mod
				a1 = mem64[stack + frame.wstart]
				a2 := s_p
				a2 -= a1
				invoke lookup_mod_method_mangled
				if r0 ~= 0 then
					s_p := r0
					a0 := s_p
					invoke sema.sym_ptr
					mem64[stack + frame.cur_sym] = s_p
					t0 = mem64[r0 + defs.Sym.aux]
					t0 |= 1
					mem64[r0 + defs.Sym.aux] = t0
					goto .line_loop
				end
				// Unannotated contract: record on s_mod.aux only if branch was active
				t0 = mem64[stack + frame.flags]
				t0 &= 1
				if t0 ~= 0 then
					a0 := s_mod
					a1 = mem64[stack + frame.wstart]
					a2 := s_p
					a2 -= a1
					a3 = 0
					invoke add_sub_import
				end
				goto .span_loop
			end

			// Check for `end`
			t0 = mem64[stack + frame.wlen]
			if t0 == 3 then
				a0 = mem64[stack + frame.wstart]
				a1 = 3
				addr.near @a2, s_end_kw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					goto .span_loop
				end
			end

			// Inside `dll_import ... end`: mark imported Win32 funcs as wide + FP clobbers
			t0 = mem64[stack + frame.flags]
			t0 &= 2
			if t0 ~= 0 then
				a0 := s_mod
				a1 = mem64[stack + frame.wstart]
				a2 = mem64[stack + frame.wlen]
				invoke lookup_mod_member
				if r0 ~= 0 then
					a0 := r0
					invoke sema.sym_ptr
					t0:32 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_IMPORT_FUNC then
						t0 = mem64[r0 + defs.Sym.aux]
						t0 |= 7
						mem64[r0 + defs.Sym.aux] = t0
					end
				end
				goto .line_loop
			end

			// Inside a tracked contract: check for `clobbers` or `outputs`
			t0 = 0
			mem64[stack + frame.out_line] = t0
			t0 = mem64[stack + frame.wlen]
			if t0 == 8 then
				a0 = mem64[stack + frame.wstart]
				a1 = 8
				addr.near @a2, s_clobbers_kw
				invoke hsys.streq_cstr
				if r0 == 0 then
					goto .line_loop
				end
			elseif t0 == 7 then
				a0 = mem64[stack + frame.wstart]
				a1 = 7
				addr.near @a2, s_outputs_kw
				invoke hsys.streq_cstr
				if r0 == 0 then
					goto .line_loop
				end
				t0 = 1
				mem64[stack + frame.out_line] = t0
				t0 = 0
				mem64[stack + frame.out_mask] = t0
			else
				goto .line_loop
			end

			// Parse comma-separated register/alias tokens on the rest of the line
		.tok_loop:
			a0 := s_p
			a1 := s_lend
			invoke skip_ws
			s_p := r0
			if s_p >=u s_lend then
				goto .tok_done
			end
			mem64[stack + frame.tstart] = s_p
			while s_p <u s_lend do
				t0 = mem8[s_p]
				if t0 == ',' then
					break
				end
				if t0 == ' ' then
					break
				end
				if t0 == 9 then
					break
				end
				s_p += 1
			end
			a0 = mem64[stack + frame.tstart]
			a1 := s_p
			a1 -= a0
			if a1 >u 0 then
				t0 = mem64[stack + frame.out_line]
				if t0 ~= 0 then
					a0 = mem64[stack + frame.cur_sym]
					if a0 ~= 0 then
						invoke sema.sym_ptr
						t0:32 = mem32[r0 + defs.Sym.type_id]
						mem64[stack + frame.ret_type] = t0
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_none_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							t0 = 8
							goto .out_mark
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_abi_ret0_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_ret0
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_ret0_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_ret0
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_rax_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_ret0
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_x0_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
						.out_ret0:
							t0 = 1
							goto .out_mark
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_abi_ret1_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_ret1
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_ret1_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_ret1
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_rdx_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_ret1
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_x1_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
						.out_ret1:
							t0 = 2
							goto .out_mark
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_xmm0_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_fp
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_v0_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .out_fp
						end
						a0 = mem64[stack + frame.tstart]
						a1 := s_p
						a1 -= a0
						addr.near @a2, s_abi_fret0_tok
						invoke hsys.streq_cstr
						if r0 ~= 0 then
						.out_fp:
							t0 = 16
							goto .out_mark
						end
						t0 = 4
					.out_mark:
						t1 = mem64[stack + frame.out_mask]
						t1 |= t0
						mem64[stack + frame.out_mask] = t1
					end
				end
				t0 = mem64[stack + frame.out_line]
				if t0 ~= 0 then
					goto .tok_next
				end
				a0 = mem64[stack + frame.tstart]
				a1 := s_p
				a1 -= a0
				invoke is_tight_clobber_tok
				if r0 == 0 then
					// abi.volatile_gp is tight ONLY inside provably x86-only contract spans (flags & 4);
					// on AArch64 / portable spans it includes x6..x17 and must remain wide (bit 1 = 2).
					a0 = mem64[stack + frame.tstart]
					a1 := s_p
					a1 -= a0
					invoke is_volgp_clobber_tok
					if r0 ~= 0 then
						t0 = mem64[stack + frame.flags]
						t0 &= 4
						if t0 == 0 then
							a0 = mem64[stack + frame.cur_sym]
							invoke sema.sym_ptr
							t0 = mem64[r0 + defs.Sym.aux]
							t0 |= 2
							mem64[r0 + defs.Sym.aux] = t0
						end
					else
						a0 = mem64[stack + frame.cur_sym]
						invoke sema.sym_ptr
						t0 = mem64[r0 + defs.Sym.aux]
						t0 |= 2
						mem64[r0 + defs.Sym.aux] = t0
					end
				end
				a0 = mem64[stack + frame.tstart]
				a1 := s_p
				a1 -= a0
				invoke is_fp_clobber_tok
				if r0 ~= 0 then
					a0 = mem64[stack + frame.cur_sym]
					invoke sema.sym_ptr
					t0 = mem64[r0 + defs.Sym.aux]
					t0 |= 4
					mem64[r0 + defs.Sym.aux] = t0
				end
			end
		.tok_next:
			a0 := s_p
			a1 := s_lend
			invoke skip_ws
			s_p := r0
			if s_p <u s_lend then
				t0 = mem8[s_p]
				if t0 == ',' then
					s_p += 1
				end
			end
			goto .tok_loop

		.tok_done:
			t0 = mem64[stack + frame.out_line]
			if t0 ~= 0 then
				a0 = mem64[stack + frame.cur_sym]
				if a0 ~= 0 then
					invoke sema.sym_ptr
					t0:32 = mem32[r0 + defs.Sym.type_id]
					mem64[stack + frame.ret_type] = t0
					t0:32 = mem32[r0 + defs.Sym.ret2_type_id]
					mem64[stack + frame.ret2_type] = t0
					if t0 ~= 0 then
						if t0 ~= defs.TY_ID_VOID then
							goto .need_ret1
						end
					end
					a0 = mem64[stack + frame.ret_type]
					invoke sema.is_span_type
					if r0 ~= 0 then
					.need_ret1:
						t0 = mem64[stack + frame.out_mask]
						t1 = t0
						t1 &= 1
						if t1 == 0 then
							goto .boundary_err
						end
						t1 = t0
						t1 &= 2
						if t1 == 0 then
							t0 &= 16
							if t0 == 0 then
								goto .boundary_err
							end
							a0 = mem64[stack + frame.ret2_type]
							invoke sema.unwrap_distinct
							a0 := r0
							invoke sema.is_float_type
							if r0 == 0 then
								goto .boundary_err
							end
						end
					end
					t0 = mem64[stack + frame.out_mask]
					t1 = mem64[stack + frame.ret_type]
					if t1 == defs.TY_ID_VOID then
						if t0 ~= 8 then
							goto .boundary_err
						end
					else
						if t0 == 0 then
							goto .boundary_err
						end
						t1 = t0
						t1 &= 8
						if t1 ~= 0 then
							goto .boundary_err
						end
					end
					goto .line_loop
				.boundary_err:
					a0 = mem64[stack + frame.cur_sym]
					invoke sema.sym_ptr
					a0:32 = mem32[r0 + defs.Sym.node_id]
					invoke parser.node_ptr
					a0:32 = mem32[r0 + defs.AstNode.line]
					if a0 == 0 then
						a0 = 1
					end
					addr.near @a1, m_boundary
					invoke hsys.diag_err
				end
			end
			goto .line_loop

		.finalize:
			// Clear SFLG_WIDE_CLOBBERS on any imported func or method whose contracts were all tight
			a0 := s_mod
			invoke sema.sym_ptr
			s_p = mem64[r0 + defs.Sym.val]
			while s_p ~= 0 do
				a0 := s_p
				invoke sema.sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 == defs.SYMK_IMPORT_FUNC then
					t0 = mem64[r0 + defs.Sym.aux]
					if t0 ~= 0 then
						t1 = t0
						t1 &= 1
						if t1 ~= 0 then
							t1 = t0
							t1 &= 2
							if t1 == 0 then
								t1:32 = mem32[r0 + defs.Sym.flags]
								t1 &= ~defs.SFLG_WIDE_CLOBBERS
								t1 |= defs.SFLG_CLOBBER_PROVEN
								mem32[r0 + defs.Sym.flags] = t1:32
							else
								t1:32 = mem32[r0 + defs.Sym.flags]
								t1 |= defs.SFLG_CLOBBER_PROVEN
								mem32[r0 + defs.Sym.flags] = t1:32
							end
						end
					end
					t1 := t0
					t1 &= 4
					if t1 ~= 0 then
						t1:32 = mem32[r0 + defs.Sym.flags]
						t1 |= defs.SFLG_FP_CLOBBERS
						mem32[r0 + defs.Sym.flags] = t1:32
					end
					t0 = 0
					mem64[r0 + defs.Sym.aux] = t0
				elseif t0 == defs.SYMK_STRUCT then
					goto .fin_meths
				elseif t0 == defs.SYMK_ENUM then
				.fin_meths:
					s_lend = mem64[r0 + defs.Sym.val]
					while s_lend ~= 0 do
						a0 := s_lend
						invoke sema.sym_ptr
						t0 = mem64[r0 + defs.Sym.aux]
						if t0 ~= 0 then
							t1 = t0
							t1 &= 1
							if t1 ~= 0 then
								t1 = t0
								t1 &= 2
								if t1 == 0 then
									t1:32 = mem32[r0 + defs.Sym.flags]
									t1 &= ~defs.SFLG_WIDE_CLOBBERS
									t1 |= defs.SFLG_CLOBBER_PROVEN
									mem32[r0 + defs.Sym.flags] = t1:32
								else
									t1:32 = mem32[r0 + defs.Sym.flags]
									t1 |= defs.SFLG_CLOBBER_PROVEN
									mem32[r0 + defs.Sym.flags] = t1:32
								end
							end
						end
						t1 := t0
						t1 &= 4
						if t1 ~= 0 then
							t1:32 = mem32[r0 + defs.Sym.flags]
							t1 |= defs.SFLG_FP_CLOBBERS
							mem32[r0 + defs.Sym.flags] = t1:32
						end
						t0 = 0
						mem64[r0 + defs.Sym.aux] = t0
						s_lend:32 = mem32[r0 + defs.Sym.next_field]
					end
					a0 := s_p
					invoke sema.sym_ptr
				end
				s_p:32 = mem32[r0 + defs.Sym.next_field]
			end
		end
		ret
	end

// ---- Imported .asm Constant & Struct Scanner (Issues #54, #68) ----

ASM_CTBL_INIT      = 256    // initial power-of-two hash table capacity (doubles on demand)
MAX_ASM_EXPR_DEPTH = 64     // recursion depth guard for pathological parenthesized/unary chains

struct AsmConstTbl, layout=c
    cnt:     u64
    cap:     u64    // power of two
    slots:   u64    // ptr to cap * 32B slots: [name_ptr, name_len, lo, hi]
    mod_sym: u64    // owning SYMK_MODULE sym_id
end
assert AsmConstTbl.SIZE == 32

struct ExprCtx, layout=c
    cur:     u64
    end_ptr: u64
    ctbl:    u64
    depth:   u64
    lo:      u64
    hi:      u64
end
assert ExprCtx.SIZE == 48

// is_asm_blk_open(ptr: arg0, len: arg1, inside: arg2) -> bool: ret0
// Returns 1 if word opens an `end`-terminated Sapphire .asm block.
// At top-level (inside == 0), only code/region/contract/shader/macro blocks enter skip mode
// so top-level `if_arch`/`if_abi` conditional constants & structs remain visible.
is_asm_blk_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_p @ abi.s0, s_l @ abi.s1, s_in @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a1 <u 2 then
				goto .no
			end
			if a1 >u 10 then
				goto .no
			end
			t0 = mem8[a0]
			s_p := a0
			s_l := a1
			s_in := a2

			match t0
			when 'd' then
				if s_l == 2 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_do_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
				elseif s_l == 10 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_dll_import_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
				end
			when 'c' then
				if s_l == 8 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_contract_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
				end
			when 'r' then
				if s_l == 6 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_region_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
				end
			when 's' then
				if s_l == 6 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_shader_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
					if s_in ~= 0 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_struct_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					end
				end
			when 'm' then
				if s_l == 5 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_macro_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
					if s_in ~= 0 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_match_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					end
				end
			when 'e' then
				if s_in ~= 0 then
					if s_l == 4 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_enum_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					end
				end
			when 'b' then
				if s_l == 8 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_bitfield_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
				end
			when 'i' then
				if s_l == 8 then
					a0 := s_p
					a1 := s_l
					addr.near @a2, s_if_const_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						goto .yes
					end
				elseif s_in ~= 0 then
					if s_l == 2 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_if_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					elseif s_l == 6 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_if_abi_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_if_gpu_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					elseif s_l == 7 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_if_arch_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					end
				end
			when 'f' then
				if s_in ~= 0 then
					if s_l == 5 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_frame_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					end
				end
			when 'w' then
				if s_in ~= 0 then
					if s_l == 5 then
						a0 := s_p
						a1 := s_l
						addr.near @a2, s_while_kw
						invoke hsys.streq_cstr
						if r0 ~= 0 then
							goto .yes
						end
					end
				end
			end
		.no:
			r0 = 0
			goto .ret
		.yes:
			r0 = 1
		.ret:
		end
		ret
	end

// hash_asm_slice(ptr: arg0, len: arg1) -> hash: ret0 (64-bit FNV-1a)
align 4
hash_asm_slice:
    do
        let p @ abi.arg0, len @ abi.arg1, cbyte @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        movi @t0, 0xcbf29ce484222325
        movi @t1, 0x100000001b3
        while len ~= 0 do
            cbyte = mem8[p]
            t0 ^= cbyte
            t0 *= t1
            p += 1
            len -= 1
        end
        r0 := t0
        ret
    end

// alloc_asm_ctbl(mod_sym: arg0) -> ctbl: ret0
align 4
alloc_asm_ctbl:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_mod @ abi.s0, s_hdr @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_mod := a0
            a0 = 32
            invoke hsys.alloc
            s_hdr := r0
            movi @a0, ASM_CTBL_INIT * 32
            invoke hsys.alloc
            t0 = 0
            mem64[s_hdr + AsmConstTbl.cnt] = t0
            movi @t0, ASM_CTBL_INIT
            mem64[s_hdr + AsmConstTbl.cap] = t0
            mem64[s_hdr + AsmConstTbl.slots] = r0
            mem64[s_hdr + AsmConstTbl.mod_sym] = s_mod
            r0 := s_hdr
        end
        ret
    end

// insert_asm_const(ctbl: arg0, ptr: arg1, len: arg2, lo: arg3, hi: arg4)
// Dynamically grows and rehashes when load factor > 50% (O(1) lookup, no 1024 cap).
align 4
insert_asm_const:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_tbl @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_lo @ abi.s3, s_hi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_cap: u64, old_sl: u64, new_cap: u64, new_sl: u64, idx: u64, mask: u64, sl: u64), align 16
            s_tbl := a0
            s_ptr := a1
            s_len := a2
            s_lo := a3
            s_hi := a4

            // Grow & rehash if (cnt + 1) * 2 > cap
            t0 = mem64[s_tbl + AsmConstTbl.cnt]
            t0 += 1
            t0 <<= 1
            t1 = mem64[s_tbl + AsmConstTbl.cap]
            if t0 >u t1 then
                mem64[stack + frame.old_cap] = t1
                t0 = mem64[s_tbl + AsmConstTbl.slots]
                mem64[stack + frame.old_sl] = t0
                t1 <<= 1
                mem64[stack + frame.new_cap] = t1
                a0 := t1
                a0 <<= 5
                invoke hsys.alloc
                mem64[stack + frame.new_sl] = r0
                t0 = mem64[stack + frame.new_cap]
                t0 -= 1
                mem64[stack + frame.mask] = t0

                // Rehash occupied slots from old_sl[0..old_cap) into new_sl
                t0 = 0
                mem64[stack + frame.idx] = t0
            .rehash_lp:
                t0 = mem64[stack + frame.idx]
                t1 = mem64[stack + frame.old_cap]
                if t0 >=u t1 then
                    goto .rehash_done
                end
                t1 := t0
                t1 <<= 5
                a0 = mem64[stack + frame.old_sl]
                t1 += a0
                a0 = mem64[t1]
                if a0 ~= 0 then
                    mem64[stack + frame.sl] = t1
                    a1 = mem64[t1 + 8]
                    invoke hash_asm_slice
                    t0 = mem64[stack + frame.mask]
                    a2 := r0
                    a2 &= t0
                .rehash_probe:
                    t1 := a2
                    t1 <<= 5
                    a0 = mem64[stack + frame.new_sl]
                    t1 += a0
                    a1 = mem64[t1]
                    if a1 == 0 then
                        a0 = mem64[stack + frame.sl]
                        a1 = mem64[a0]
                        mem64[t1] = a1
                        a1 = mem64[a0 + 8]
                        mem64[t1 + 8] = a1
                        a1 = mem64[a0 + 16]
                        mem64[t1 + 16] = a1
                        a1 = mem64[a0 + 24]
                        mem64[t1 + 24] = a1
                        goto .rehash_next
                    end
                    a2 += 1
                    a2 &= t0
                    goto .rehash_probe
                end
            .rehash_next:
                t0 = mem64[stack + frame.idx]
                t0 += 1
                mem64[stack + frame.idx] = t0
                goto .rehash_lp

            .rehash_done:
                t0 = mem64[stack + frame.new_cap]
                mem64[s_tbl + AsmConstTbl.cap] = t0
                t0 = mem64[stack + frame.new_sl]
                mem64[s_tbl + AsmConstTbl.slots] = t0
            end

            // Insert or update (s_ptr, s_len) -> (s_lo, s_hi)
            a0 := s_ptr
            a1 := s_len
            invoke hash_asm_slice
            t0 = mem64[s_tbl + AsmConstTbl.cap]
            t0 -= 1
            mem64[stack + frame.mask] = t0
            r0 &= t0
            mem64[stack + frame.idx] = r0
        .ins_probe:
            t0 = mem64[stack + frame.idx]
            t0 <<= 5
            t1 = mem64[s_tbl + AsmConstTbl.slots]
            t0 += t1
            mem64[stack + frame.sl] = t0
            a2 = mem64[t0]
            if a2 == 0 then
                mem64[t0] = s_ptr
                mem64[t0 + 8] = s_len
                mem64[t0 + 16] = s_lo
                mem64[t0 + 24] = s_hi
                t1 = mem64[s_tbl + AsmConstTbl.cnt]
                t1 += 1
                mem64[s_tbl + AsmConstTbl.cnt] = t1
                r0 = 1
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            a3 = mem64[t0 + 8]
            invoke hsys.streq_slice
            if r0 ~= 0 then
                t0 = mem64[stack + frame.sl]
                mem64[t0 + 16] = s_lo
                mem64[t0 + 24] = s_hi
                r0 = 0
                goto .ret
            end
            t0 = mem64[stack + frame.idx]
            t0 += 1
            t1 = mem64[stack + frame.mask]
            t0 &= t1
            mem64[stack + frame.idx] = t0
            goto .ins_probe
        .ret:
        end
        ret
    end

// lookup_asm_const(ctbl: arg0, ptr: arg1, len: arg2, out_hi: arg3) -> (lo: ret0, found: ret1)
align 4
lookup_asm_const:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_tbl @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_out @ abi.s3, s_idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mask: u64, sl: u64), align 16
            s_tbl := a0
            s_ptr := a1
            s_len := a2
            s_out := a3
            if s_tbl == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            invoke hash_asm_slice
            t0 = mem64[s_tbl + AsmConstTbl.cap]
            if t0 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            t0 -= 1
            mem64[stack + frame.mask] = t0
            s_idx := r0
            s_idx &= t0
        .loop:
            t0 := s_idx
            t0 <<= 5
            t1 = mem64[s_tbl + AsmConstTbl.slots]
            t0 += t1
            mem64[stack + frame.sl] = t0
            a2 = mem64[t0]
            if a2 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            a0 := s_ptr
            a1 := s_len
            a3 = mem64[t0 + 8]
            invoke hsys.streq_slice
            if r0 ~= 0 then
                t0 = mem64[stack + frame.sl]
                if s_out ~= 0 then
                    t1 = mem64[t0 + 24]
                    mem64[s_out] = t1
                end
                r0 = mem64[t0 + 16]
                r1 = 1
                goto .ret
            end
            s_idx += 1
            t1 = mem64[stack + frame.mask]
            s_idx &= t1
            goto .loop
        .ret:
        end
        ret
    end

// eval_asm_primary(ctx: arg0) -> ok: ret0 (writes 128-bit result into ctx.lo/ctx.hi)
align 4
eval_asm_primary:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_p @ abi.s1, s_end @ abi.s2, s_lo @ abi.s3, s_hi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(start1: u64, len1: u64, start2: u64, len2: u64, tmp_hi: u64, fcur: u64), align 16
            s_ctx := a0
            a0 = mem64[s_ctx + ExprCtx.cur]
            s_end = mem64[s_ctx + ExprCtx.end_ptr]
            a1 := s_end
            invoke skip_ws
            s_p := r0
            mem64[s_ctx + ExprCtx.cur] = s_p
            if s_p >=u s_end then
                r0 = 0
                goto .ret
            end

            t0 = mem8[s_p]

            // 1. Parenthesized subexpression: '(' expr ')'
            if t0 == '(' then
                t1 = mem64[s_ctx + ExprCtx.depth]
                if t1 >=u MAX_ASM_EXPR_DEPTH then
                    r0 = 0
                    goto .ret
                end
                t1 += 1
                mem64[s_ctx + ExprCtx.depth] = t1
                s_p += 1
                mem64[s_ctx + ExprCtx.cur] = s_p
                a0 := s_ctx
                invoke eval_asm_or
                t1 = mem64[s_ctx + ExprCtx.depth]
                t1 -= 1
                mem64[s_ctx + ExprCtx.depth] = t1
                if r0 == 0 then
                    goto .ret
                end
                a0 = mem64[s_ctx + ExprCtx.cur]
                a1 := s_end
                invoke skip_ws
                s_p := r0
                if s_p >=u s_end then
                    r0 = 0
                    goto .ret
                end
                t0 = mem8[s_p]
                if t0 ~= ')' then
                    r0 = 0
                    goto .ret
                end
                s_p += 1
                mem64[s_ctx + ExprCtx.cur] = s_p
                r0 = 1
                goto .ret
            end

            // 2. Character literal: 'A', '\n', '\xHH', etc.
            if t0 == 39 then
                s_p += 1
                if s_p >=u s_end then
                    r0 = 0
                    goto .ret
                end
                t0 = mem8[s_p]
                if t0 == 39 then
                    r0 = 0
                    goto .ret
                end
                if t0 == 92 then
                    // Escape sequence
                    s_p += 1
                    if s_p >=u s_end then
                        r0 = 0
                        goto .ret
                    end
                    t0 = mem8[s_p]
                    s_p += 1
                    if t0 == 'n' then
                        s_lo = 10
                    elseif t0 == 'r' then
                        s_lo = 13
                    elseif t0 == 't' then
                        s_lo = 9
                    elseif t0 == '0' then
                        s_lo = 0
                    elseif t0 == 92 then
                        s_lo = 92
                    elseif t0 == 39 then
                        s_lo = 39
                    elseif t0 == 34 then
                        s_lo = 34
                    elseif t0 == 'x' then
                        t1 := s_p
                        t1 += 2
                        if t1 >u s_end then
                            r0 = 0
                            goto .ret
                        end
                        a0 = mem8[s_p]
                        invoke hlex.hex_val
                        if r0 <s 0 then
                            r0 = 0
                            goto .ret
                        end
                        s_lo := r0
                        s_lo <<= 4
                        a0 = mem8[s_p + 1]
                        invoke hlex.hex_val
                        if r0 <s 0 then
                            r0 = 0
                            goto .ret
                        end
                        s_lo |= r0
                        s_p += 2
                    else
                        r0 = 0
                        goto .ret
                    end
                else
                    s_lo := t0
                    s_p += 1
                end
                if s_p >=u s_end then
                    r0 = 0
                    goto .ret
                end
                t0 = mem8[s_p]
                if t0 ~= 39 then
                    r0 = 0
                    goto .ret
                end
                s_p += 1
                mem64[s_ctx + ExprCtx.cur] = s_p
                mem64[s_ctx + ExprCtx.lo] = s_lo
                s_hi = 0
                mem64[s_ctx + ExprCtx.hi] = s_hi
                r0 = 1
                goto .ret
            end

            // 3. Integer literal (decimal, 0x hex, 0b binary; 128-bit accumulation)
            if t0 >=u '0' then
                if t0 <=u '9' then
                    s_lo = 0
                    s_hi = 0
                    if t0 == '0' then
                        t1 := s_p
                        t1 += 1
                        if t1 <u s_end then
                            t1 = mem8[t1]
                            if t1 == 'x' then
                                goto .hex
                            end
                            if t1 == 'X' then
                                goto .hex
                            end
                            if t1 == 'b' then
                                goto .bin
                            end
                            if t1 == 'B' then
                                goto .bin
                            end
                        end
                    end
                    // Decimal digits (128-bit: val = val * 10 + d)
                    while s_p <u s_end do
                        t0 = mem8[s_p]
                        if t0 == '_' then
                            s_p += 1
                            continue
                        end
                        if t0 <u '0' then
                            break
                        end
                        if t0 >u '9' then
                            break
                        end
                        t0 -= '0'
                        // 128-bit (s_hi:s_lo) = (s_hi:s_lo) * 10 + t0
                        a0 = 10
                        if_arch aarch64
                            umulh @t1, @s_lo, @a0
                            mul   @s_lo, @s_lo, @a0
                            madd  @s_hi, @s_hi, @a0, @t1
                            adds  @s_lo, @s_lo, @t0
                            adc   @s_hi, @s_hi, xzr
                        elseif_arch x86
                            mov   rax, @s_lo
                            mul   @a0
                            mov   @s_lo, rax
                            imul  @s_hi, @a0
                            add   @s_hi, rdx
                            add   @s_lo, @t0
                            adc   @s_hi, 0
                        end
                        s_p += 1
                    end
                    goto .num_done

                .hex:
                    s_p += 2
                    a2 = 0
                    while s_p <u s_end do
                        t0 = mem8[s_p]
                        if t0 == '_' then
                            s_p += 1
                            continue
                        end
                        a0 := t0
                        invoke hlex.hex_val
                        if r0 <s 0 then
                            break
                        end
                        // 128-bit shift left 4 and OR digit
                        t1 := s_lo
                        t1 >>= 60
                        s_hi <<= 4
                        s_hi |= t1
                        s_lo <<= 4
                        s_lo |= r0
                        a2 = 1
                        s_p += 1
                    end
                    if a2 == 0 then
                        r0 = 0
                        goto .ret
                    end
                    goto .num_done

                .bin:
                    s_p += 2
                    a2 = 0
                    while s_p <u s_end do
                        t0 = mem8[s_p]
                        if t0 == '_' then
                            s_p += 1
                            continue
                        end
                        if t0 == '0' then
                            t0 = 0
                        elseif t0 == '1' then
                            t0 = 1
                        else
                            break
                        end
                        t1 := s_lo
                        t1 >>= 63
                        s_hi <<= 1
                        s_hi |= t1
                        s_lo <<= 1
                        s_lo |= t0
                        a2 = 1
                        s_p += 1
                    end
                    if a2 == 0 then
                        r0 = 0
                        goto .ret
                    end

                .num_done:
                    // Reject malformed trailing identifier chars (e.g., 123abc)
                    if s_p <u s_end then
                        a0 = mem8[s_p]
                        invoke is_ident_cont
                        if r0 ~= 0 then
                            r0 = 0
                            goto .ret
                        end
                    end
                    mem64[s_ctx + ExprCtx.cur] = s_p
                    mem64[s_ctx + ExprCtx.lo] = s_lo
                    mem64[s_ctx + ExprCtx.hi] = s_hi
                    r0 = 1
                    goto .ret
                end
            end

            // 4. Identifier (constant in ctbl, or Struct.SIZE / Struct.field)
            a0 := t0
            invoke is_ident_start
            if r0 == 0 then
                r0 = 0
                goto .ret
            end
            mem64[stack + frame.start1] = s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            t0 := s_p
            t1 = mem64[stack + frame.start1]
            t0 -= t1
            mem64[stack + frame.len1] = t0

            // Check optional `.member` (Struct.SIZE, Struct.field, or submod.CONST)
            if s_p <u s_end then
                t0 = mem8[s_p]
                if t0 == '.' then
                    t1 := s_p
                    t1 += 1
                    if t1 <u s_end then
                        a0 = mem8[t1]
                        invoke is_ident_start
                        if r0 ~= 0 then
                            s_p += 1
                            mem64[stack + frame.start2] = s_p
                            s_p += 1
                            while s_p <u s_end do
                                a0 = mem8[s_p]
                                invoke is_ident_cont
                                if r0 == 0 then
                                    break
                                end
                                s_p += 1
                            end
                            t0 := s_p
                            t1 = mem64[stack + frame.start2]
                            t0 -= t1
                            mem64[stack + frame.len2] = t0

                            t0 = mem64[s_ctx + ExprCtx.ctbl]
                            if t0 == 0 then
                                r0 = 0
                                goto .ret
                            end
                            a0 = mem64[t0 + AsmConstTbl.mod_sym]
                            if a0 == 0 then
                                r0 = 0
                                goto .ret
                            end
                            // First check private sub-import `alias.CONST`
                            a1 = mem64[stack + frame.start1]
                            a2 = mem64[stack + frame.len1]
                            invoke lookup_sub_import
                            if r0 ~= 0 then
                                a0 := r0
                                a1 = mem64[stack + frame.start2]
                                a2 = mem64[stack + frame.len2]
                                invoke lookup_mod_member
                                if r0 ~= 0 then
                                    a0 := r0
                                    invoke sema.sym_ptr
                                    t0:32 = mem32[r0 + defs.Sym.kind]
                                    if t0 == defs.SYMK_CONST then
                                        t0 = mem64[r0 + defs.Sym.val]
                                        mem64[s_ctx + ExprCtx.cur] = s_p
                                        mem64[s_ctx + ExprCtx.lo] = t0
                                        t1 = 0
                                        if t0 <s 0 then
                                            t1 = -1
                                        end
                                        mem64[s_ctx + ExprCtx.hi] = t1
                                        r0 = 1
                                        goto .ret
                                    end
                                end
                            end
                            // Else check local `Enum.MEMBER` or `Struct.SIZE` / `Struct.field`
                            t0 = mem64[s_ctx + ExprCtx.ctbl]
                            a0 = mem64[t0 + AsmConstTbl.mod_sym]
                            a1 = mem64[stack + frame.start1]
                            a2 = mem64[stack + frame.len1]
                            invoke lookup_mod_member
                            if r0 == 0 then
                                r0 = 0
                                goto .ret
                            end
                            s_lo := r0
                            a0 := r0
                            invoke sema.sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_NAMESPACE then
                                a0 := s_lo
                                a1 = mem64[stack + frame.start2]
                                a2 = mem64[stack + frame.len2]
                                invoke lookup_mod_member
                                if r0 == 0 then
                                    r0 = 0
                                    goto .ret
                                end
                                a0 := r0
                                invoke sema.sym_ptr
                                t0:32 = mem32[r0 + defs.Sym.kind]
                                if t0 ~= defs.SYMK_CONST then
                                    r0 = 0
                                    goto .ret
                                end
                                t0 = mem64[r0 + defs.Sym.val]
                                t1 = mem64[r0 + defs.Sym.aux]
                                mem64[s_ctx + ExprCtx.cur] = s_p
                                mem64[s_ctx + ExprCtx.lo] = t0
                                mem64[s_ctx + ExprCtx.hi] = t1
                                r0 = 1
                                goto .ret
                            end
                            if t0 ~= defs.SYMK_STRUCT then
                                r0 = 0
                                goto .ret
                            end
                            a0:32 = mem32[r0 + defs.Sym.type_id]
                            invoke sema.type_ptr
                            s_lo := r0  // TypeDesc*
                            // Check `.SIZE`
                            a0 = mem64[stack + frame.start2]
                            a1 = mem64[stack + frame.len2]
                            addr.near @a2, s_size_tok
                            invoke hsys.streq_cstr
                            if r0 ~= 0 then
                                t0:32 = mem32[s_lo + defs.TypeDesc.size]
                                mem64[s_ctx + ExprCtx.cur] = s_p
                                mem64[s_ctx + ExprCtx.lo] = t0
                                t1 = 0
                                mem64[s_ctx + ExprCtx.hi] = t1
                                r0 = 1
                                goto .ret
                            end
                            // Search struct fields for `.field` byte offset
                            t0:32 = mem32[s_lo + defs.TypeDesc.elem]
                            mem64[stack + frame.fcur] = t0
                        .fld_lp:
                            a0 = mem64[stack + frame.fcur]
                            if a0 == 0 then
                                r0 = 0
                                goto .ret
                            end
                            invoke sema.sym_ptr
                            s_hi := r0
                            a0 = mem64[stack + frame.start2]
                            a1 = mem64[stack + frame.len2]
                            a2 = mem64[s_hi + defs.Sym.name_ptr]
                            a3 = mem64[s_hi + defs.Sym.name_len]
                            invoke hsys.streq_slice
                            if r0 ~= 0 then
                                t0:32 = mem32[s_hi + defs.Sym.slot]
                                mem64[s_ctx + ExprCtx.cur] = s_p
                                mem64[s_ctx + ExprCtx.lo] = t0
                                t1 = 0
                                mem64[s_ctx + ExprCtx.hi] = t1
                                r0 = 1
                                goto .ret
                            end
                            t0:32 = mem32[s_hi + defs.Sym.next_field]
                            mem64[stack + frame.fcur] = t0
                            goto .fld_lp
                        end
                    end
                end
            end

            // Unqualified identifier: lookup in ctbl
            a0 = mem64[s_ctx + ExprCtx.ctbl]
            a1 = mem64[stack + frame.start1]
            a2 = mem64[stack + frame.len1]
            addr_stack @a3, frame.tmp_hi
            invoke lookup_asm_const
            if r1 == 0 then
                r0 = 0
                goto .ret
            end
            mem64[s_ctx + ExprCtx.cur] = s_p
            mem64[s_ctx + ExprCtx.lo] = r0
            t0 = mem64[stack + frame.tmp_hi]
            mem64[s_ctx + ExprCtx.hi] = t0
            r0 = 1
        .ret:
        end
        ret
    end

// eval_asm_unary(ctx: arg0) -> ok: ret0
align 4
eval_asm_unary:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_lo @ abi.s2, s_hi @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ctx := a0
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            if r0 >=u a1 then
                r0 = 0
                goto .ret
            end
            s_op = mem8[r0]
            if s_op == '+' then
                goto .is_un
            end
            if s_op == '-' then
                goto .is_un
            end
            if s_op == '~' then
                goto .is_un
            end
            a0 := s_ctx
            invoke eval_asm_primary
            goto .ret

        .is_un:
            t1 = mem64[s_ctx + ExprCtx.depth]
            if t1 >=u MAX_ASM_EXPR_DEPTH then
                r0 = 0
                goto .ret
            end
            t1 += 1
            mem64[s_ctx + ExprCtx.depth] = t1
            r0 += 1
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_unary
            t1 = mem64[s_ctx + ExprCtx.depth]
            t1 -= 1
            mem64[s_ctx + ExprCtx.depth] = t1
            if r0 == 0 then
                goto .ret
            end
            if s_op == '+' then
                r0 = 1
                goto .ret
            end
            s_lo = mem64[s_ctx + ExprCtx.lo]
            s_hi = mem64[s_ctx + ExprCtx.hi]
            if s_op == '~' then
                s_lo = ~s_lo
                s_hi = ~s_hi
                mem64[s_ctx + ExprCtx.lo] = s_lo
                mem64[s_ctx + ExprCtx.hi] = s_hi
                r0 = 1
                goto .ret
            end
            // 128-bit unary negate
            if_arch aarch64
                subs @s_lo, xzr, @s_lo
                sbc  @s_hi, xzr, @s_hi
            elseif_arch x86
                neg @s_lo
                adc @s_hi, 0
                neg @s_hi
            end
            mem64[s_ctx + ExprCtx.lo] = s_lo
            mem64[s_ctx + ExprCtx.hi] = s_hi
            r0 = 1
        .ret:
        end
        ret
    end

// eval_asm_mul(ctx: arg0) -> ok: ret0 (precedence 0: '*')
align 4
eval_asm_mul:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2, s_rlo @ abi.s3, s_rhi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx := a0
            invoke eval_asm_unary
            if r0 == 0 then
                goto .ret
            end
        .loop:
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            if r0 >=u a1 then
                r0 = 1
                goto .ret
            end
            t0 = mem8[r0]
            if t0 ~= '*' then
                r0 = 1
                goto .ret
            end
            s_llo = mem64[s_ctx + ExprCtx.lo]
            s_lhi = mem64[s_ctx + ExprCtx.hi]
            r0 += 1
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_unary
            if r0 == 0 then
                goto .ret
            end
            s_rlo = mem64[s_ctx + ExprCtx.lo]
            s_rhi = mem64[s_ctx + ExprCtx.hi]
            // 128-bit mul matching src/expr.asm:1161-1176
            if_arch aarch64
                mul   @t0, @s_llo, @s_rlo
                umulh @t1, @s_llo, @s_rlo
                madd  @t1, @s_lhi, @s_rlo, @t1
                madd  @t1, @s_llo, @s_rhi, @t1
            elseif_arch x86
                xor  edx, edx
                mov  rax, @s_llo
                mul  @s_rlo
                mov  @t0, rax
                mov  @t1, rdx
                imul @s_lhi, @s_rlo
                add  @t1, @s_lhi
                imul @s_llo, @s_rhi
                add  @t1, @s_llo
            end
            mem64[s_ctx + ExprCtx.lo] = t0
            mem64[s_ctx + ExprCtx.hi] = t1
            goto .loop
        .ret:
        end
        ret
    end

// eval_asm_add(ctx: arg0) -> ok: ret0 (precedence 1: '+', '-')
align 4
eval_asm_add:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2, s_rlo @ abi.s3, s_rhi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64), align 16
            s_ctx := a0
            invoke eval_asm_mul
            if r0 == 0 then
                goto .ret
            end
        .loop:
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            if r0 >=u a1 then
                r0 = 1
                goto .ret
            end
            t0 = mem8[r0]
            if t0 ~= '+' then
                if t0 ~= '-' then
                    r0 = 1
                    goto .ret
                end
            end
            mem64[stack + frame.op] = t0
            s_llo = mem64[s_ctx + ExprCtx.lo]
            s_lhi = mem64[s_ctx + ExprCtx.hi]
            r0 += 1
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_mul
            if r0 == 0 then
                goto .ret
            end
            s_rlo = mem64[s_ctx + ExprCtx.lo]
            s_rhi = mem64[s_ctx + ExprCtx.hi]
            t0 = mem64[stack + frame.op]
            if t0 == '+' then
                if_arch aarch64
                    adds @t0, @s_llo, @s_rlo
                    adc  @t1, @s_lhi, @s_rhi
                elseif_arch x86
                    mov @t0, @s_llo
                    mov @t1, @s_lhi
                    add @t0, @s_rlo
                    adc @t1, @s_rhi
                end
            else
                if_arch aarch64
                    subs @t0, @s_llo, @s_rlo
                    sbc  @t1, @s_lhi, @s_rhi
                elseif_arch x86
                    mov @t0, @s_llo
                    mov @t1, @s_lhi
                    sub @t0, @s_rlo
                    sbb @t1, @s_rhi
                end
            end
            mem64[s_ctx + ExprCtx.lo] = t0
            mem64[s_ctx + ExprCtx.hi] = t1
            goto .loop
        .ret:
        end
        ret
    end

// eval_asm_shift(ctx: arg0) -> ok: ret0 (precedence 2: '<<', '>>'; exact 128-bit matching src/expr.asm)
align 4
eval_asm_shift:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2, s_rlo @ abi.s3, s_rhi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(op: u64), align 16
            s_ctx := a0
            invoke eval_asm_add
            if r0 == 0 then
                goto .ret
            end
        .loop:
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            t1 := r0
            t1 += 1
            if t1 >=u a1 then
                r0 = 1
                goto .ret
            end
            t0 = mem8[r0]
            if t0 == '<' then
                t1 = mem8[r0 + 1]
                if t1 ~= '<' then
                    r0 = 1
                    goto .ret
                end
            elseif t0 == '>' then
                t1 = mem8[r0 + 1]
                if t1 ~= '>' then
                    r0 = 1
                    goto .ret
                end
            else
                r0 = 1
                goto .ret
            end
            mem64[stack + frame.op] = t0
            s_llo = mem64[s_ctx + ExprCtx.lo]
            s_lhi = mem64[s_ctx + ExprCtx.hi]
            r0 += 2
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_add
            if r0 == 0 then
                goto .ret
            end
            s_rlo = mem64[s_ctx + ExprCtx.lo]
            s_rhi = mem64[s_ctx + ExprCtx.hi]
            // Reject negative shift count
            if s_rhi <s 0 then
                r0 = 0
                goto .ret
            end
            t0 = mem64[stack + frame.op]
            if t0 == '<' then
                // 128-bit SHL
                if s_rhi ~= 0 then
                    t0 = 0
                    t1 = 0
                elseif s_rlo >=u 128 then
                    t0 = 0
                    t1 = 0
                elseif s_rlo == 0 then
                    t0 := s_llo
                    t1 := s_lhi
                elseif s_rlo >=u 64 then
                    t0 = 0
                    if_arch aarch64
                        sub @a0, @s_rlo, 64
                        lsl @t1, @s_llo, @a0
                    elseif_arch x86
                        mov rcx, @s_rlo
                        sub rcx, 64
                        mov @t1, @s_llo
                        shl @t1, cl
                    end
                else
                    if_arch aarch64
                        lsl @t0, @s_llo, @s_rlo
                        mov @a0, 64
                        sub @a0, @a0, @s_rlo
                        lsr @a1, @s_llo, @a0
                        lsl @t1, @s_lhi, @s_rlo
                        orr @t1, @t1, @a1
                    elseif_arch x86
                        mov rcx, @s_rlo
                        mov @t0, @s_llo
                        shl @t0, cl
                        mov @t1, @s_lhi
                        shl @t1, cl
                        mov rcx, 64
                        sub rcx, @s_rlo
                        mov @a1, @s_llo
                        shr @a1, cl
                        or  @t1, @a1
                    end
                end
            else
                // 128-bit arithmetic SHR matching src/expr.asm:1240-1299
                if s_rhi ~= 0 then
                    t1 := s_lhi
                    t1 >>>= 63
                    t0 := t1
                elseif s_rlo >=u 128 then
                    t1 := s_lhi
                    t1 >>>= 63
                    t0 := t1
                elseif s_rlo == 0 then
                    t0 := s_llo
                    t1 := s_lhi
                elseif s_rlo >=u 64 then
                    t1 := s_lhi
                    t1 >>>= 63
                    if_arch aarch64
                        sub @a0, @s_rlo, 64
                        asr @t0, @s_lhi, @a0
                    elseif_arch x86
                        mov rcx, @s_rlo
                        sub rcx, 64
                        mov @t0, @s_lhi
                        sar @t0, cl
                    end
                else
                    if_arch aarch64
                        lsr @t0, @s_llo, @s_rlo
                        mov @a0, 64
                        sub @a0, @a0, @s_rlo
                        lsl @a1, @s_lhi, @a0
                        orr @t0, @t0, @a1
                        asr @t1, @s_lhi, @s_rlo
                    elseif_arch x86
                        mov rcx, @s_rlo
                        mov @t0, @s_llo
                        shr @t0, cl
                        mov @t1, @s_lhi
                        sar @t1, cl
                        mov rcx, 64
                        sub rcx, @s_rlo
                        mov @a1, @s_lhi
                        shl @a1, cl
                        or  @t0, @a1
                    end
                end
            end
            mem64[s_ctx + ExprCtx.lo] = t0
            mem64[s_ctx + ExprCtx.hi] = t1
            goto .loop
        .ret:
        end
        ret
    end

// eval_asm_and(ctx: arg0) -> ok: ret0 (precedence 3: '&')
align 4
eval_asm_and:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ctx := a0
            invoke eval_asm_shift
            if r0 == 0 then
                goto .ret
            end
        .loop:
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            if r0 >=u a1 then
                r0 = 1
                goto .ret
            end
            t0 = mem8[r0]
            if t0 ~= '&' then
                r0 = 1
                goto .ret
            end
            // Do not consume '&&'
            t1 := r0
            t1 += 1
            if t1 <u a1 then
                t1 = mem8[t1]
                if t1 == '&' then
                    r0 = 1
                    goto .ret
                end
            end
            s_llo = mem64[s_ctx + ExprCtx.lo]
            s_lhi = mem64[s_ctx + ExprCtx.hi]
            r0 += 1
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_shift
            if r0 == 0 then
                goto .ret
            end
            t0 = mem64[s_ctx + ExprCtx.lo]
            t1 = mem64[s_ctx + ExprCtx.hi]
            t0 &= s_llo
            t1 &= s_lhi
            mem64[s_ctx + ExprCtx.lo] = t0
            mem64[s_ctx + ExprCtx.hi] = t1
            goto .loop
        .ret:
        end
        ret
    end

// eval_asm_xor(ctx: arg0) -> ok: ret0 (precedence 4: '^')
align 4
eval_asm_xor:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ctx := a0
            invoke eval_asm_and
            if r0 == 0 then
                goto .ret
            end
        .loop:
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            if r0 >=u a1 then
                r0 = 1
                goto .ret
            end
            t0 = mem8[r0]
            if t0 ~= '^' then
                r0 = 1
                goto .ret
            end
            s_llo = mem64[s_ctx + ExprCtx.lo]
            s_lhi = mem64[s_ctx + ExprCtx.hi]
            r0 += 1
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_and
            if r0 == 0 then
                goto .ret
            end
            t0 = mem64[s_ctx + ExprCtx.lo]
            t1 = mem64[s_ctx + ExprCtx.hi]
            t0 ^= s_llo
            t1 ^= s_lhi
            mem64[s_ctx + ExprCtx.lo] = t0
            mem64[s_ctx + ExprCtx.hi] = t1
            goto .loop
        .ret:
        end
        ret
    end

// eval_asm_or(ctx: arg0) -> ok: ret0 (precedence 5: '|')
align 4
eval_asm_or:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ctx := a0
            invoke eval_asm_xor
            if r0 == 0 then
                goto .ret
            end
        .loop:
            a0 = mem64[s_ctx + ExprCtx.cur]
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            invoke skip_ws
            mem64[s_ctx + ExprCtx.cur] = r0
            a1 = mem64[s_ctx + ExprCtx.end_ptr]
            if r0 >=u a1 then
                r0 = 1
                goto .ret
            end
            t0 = mem8[r0]
            if t0 ~= '|' then
                r0 = 1
                goto .ret
            end
            // Do not consume '||'
            t1 := r0
            t1 += 1
            if t1 <u a1 then
                t1 = mem8[t1]
                if t1 == '|' then
                    r0 = 1
                    goto .ret
                end
            end
            s_llo = mem64[s_ctx + ExprCtx.lo]
            s_lhi = mem64[s_ctx + ExprCtx.hi]
            r0 += 1
            mem64[s_ctx + ExprCtx.cur] = r0
            a0 := s_ctx
            invoke eval_asm_xor
            if r0 == 0 then
                goto .ret
            end
            t0 = mem64[s_ctx + ExprCtx.lo]
            t1 = mem64[s_ctx + ExprCtx.hi]
            t0 |= s_llo
            t1 |= s_lhi
            mem64[s_ctx + ExprCtx.lo] = t0
            mem64[s_ctx + ExprCtx.hi] = t1
            goto .loop
        .ret:
        end
        ret
    end

// parse_asm_int128(p: arg0, end_p: arg1, ctbl: arg2, out_hi: arg3) -> (lo: ret0, ok: ret1)
align 4
parse_asm_int128:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_end @ abi.s0, s_out @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(ctx: u8[48]), align 16
            s_end := a1
            s_out := a3
            addr_stack @t0, frame.ctx
            mem64[t0 + ExprCtx.cur] = a0
            mem64[t0 + ExprCtx.end_ptr] = a1
            mem64[t0 + ExprCtx.ctbl] = a2
            a0 = 0
            mem64[t0 + ExprCtx.depth] = a0
            mem64[t0 + ExprCtx.lo] = a0
            mem64[t0 + ExprCtx.hi] = a0

            a0 := t0
            invoke eval_asm_or
            if r0 == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end

            addr_stack @t0, frame.ctx
            a0 = mem64[t0 + ExprCtx.cur]
            a1 := s_end
            invoke skip_ws
            if r0 ~= s_end then
                r0 = 0
                r1 = 0
                goto .ret
            end

            addr_stack @t0, frame.ctx
            if s_out ~= 0 then
                a0 = mem64[t0 + ExprCtx.hi]
                mem64[s_out] = a0
            end
            r0 = mem64[t0 + ExprCtx.lo]
            r1 = 1
        .ret:
        end
        ret
    end

// parse_asm_int(p: arg0, end_p: arg1, ctbl: arg2) -> (val: ret0, ok: ret1)
align 4
parse_asm_int:
    do
        let a3 @ abi.arg3
        a3 = 0
        tail_invoke parse_asm_int128
    end

// parse_asm_field_type(p: arg0, end_p: arg1, mod_sym: arg2, ctbl: arg3, line: arg4) -> tid: ret0
parse_asm_field_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_p @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_tbl @ abi.s3, s_tmp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, is_const: u64, base_tid: u64, nlen: u64), align 16
            s_end := a1
            s_mod := a2
            s_tbl := a3
            mem64[stack + frame.line] = a4

            invoke skip_ws
            s_p := r0
            if s_p >=u s_end then
                r0 = 0
                goto .ret
            end

            // Pointer type: *T or *const T
            t0 = mem8[s_p]
            if t0 == '*' then
                s_p += 1
                a0 := s_p
                a1 := s_end
                invoke skip_ws
                s_p := r0
                t0 = 0
                mem64[stack + frame.is_const] = t0

                // Optional `const`
                t0 := s_p
                t0 += 5
                if t0 <=u s_end then
                    a0 := s_p
                    a1 = 5
                    addr.near @a2, s_const_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 := s_p
                        t0 += 5
                        if t0 == s_end then
                            t0 = 1
                            mem64[stack + frame.is_const] = t0
                            s_p += 5
                        else
                            a0 = mem8[t0]
                            invoke is_ident_cont
                            if r0 == 0 then
                                t0 = 1
                                mem64[stack + frame.is_const] = t0
                                s_p += 5
                            end
                        end
                    end
                end

                a0 := s_p
                a1 := s_end
                a2 := s_mod
                a3 := s_tbl
                a4 = mem64[stack + frame.line]
                invoke parse_asm_field_type
                if r0 == 0 then
                    r0 = defs.TY_ID_U8
                end
                a0 := r0
                a1 = mem64[stack + frame.is_const]
                a2 = mem64[stack + frame.line]
                invoke sema.intern_ptr_type
                goto .ret
            end

            // Base named type (qualified `alias.Struct`, primitive, or local struct/enum in this module)
            a0 := t0
            invoke is_ident_start
            if r0 == 0 then
                r0 = 0
                goto .ret
            end
            s_tmp := s_p
            s_p += 1
            while s_p <u s_end do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            t0 := s_p
            t0 -= s_tmp
            mem64[stack + frame.nlen] = t0

            // Check module-qualified embedded type `<alias>.<StructName>` (#70)
            if s_p <u s_end then
                t0 = mem8[s_p]
                if t0 == '.' then
                    s_p += 1
                    if s_p >=u s_end then
                        r0 = 0
                        goto .ret
                    end
                    a0 = mem8[s_p]
                    invoke is_ident_start
                    if r0 == 0 then
                        r0 = 0
                        goto .ret
                    end
                    // Resolve <alias> via this .asm module's private sub-imports first,
                    // falling back to consumer's lexical scope only if not found privately.
                    a0 := s_mod
                    a1 := s_tmp
                    a2 = mem64[stack + frame.nlen]
                    invoke lookup_sub_import
                    if r0 == 0 then
                        a0 := s_tmp
                        a1 = mem64[stack + frame.nlen]
                        invoke sema.lookup_sym
                        if r0 ~= 0 then
                            s_tmp := r0
                            a0 := r0
                            invoke sema.sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_MODULE then
                                r0 := s_tmp
                            else
                                r0 = 0
                            end
                        end
                    end
                    if r0 == 0 then
                        goto .ret
                    end
                    mem64[stack + frame.base_tid] = r0 // temporarily holds target_mod_sym
                    s_tmp := s_p
                    s_p += 1
                    while s_p <u s_end do
                        a0 = mem8[s_p]
                        invoke is_ident_cont
                        if r0 == 0 then
                            break
                        end
                        s_p += 1
                    end
                    a0 = mem64[stack + frame.base_tid]
                    a1 := s_tmp
                    a2 := s_p
                    a2 -= s_tmp
                    invoke lookup_mod_member
                    if r0 == 0 then
                        goto .ret
                    end
                    a0 := r0
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_STRUCT then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                    elseif t0 == defs.SYMK_ENUM then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                    elseif t0 == defs.SYMK_TYPE_ALIAS then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                    else
                        r0 = 0
                    end
                    if r0 == 0 then
                        goto .ret
                    end
                    mem64[stack + frame.base_tid] = r0
                    goto .chk_arr
                end
            end

            a0 := s_tmp
            a1 = mem64[stack + frame.nlen]
            invoke sema.resolve_prim_name
            if r0 == 0 then
                // Recognize Sapphire .asm primitive field type names
                t0 = mem64[stack + frame.nlen]
                if t0 == 3 then
                    a0 := s_tmp
                    a1 := t0
                    addr.near @a2, s_ptr_ty
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        r0 = defs.TY_ID_U64
                    end
                elseif t0 == 4 then
                    a0 := s_tmp
                    a1 := t0
                    addr.near @a2, s_byte_ty
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        r0 = defs.TY_ID_U8
                    else
                        a0 := s_tmp
                        a1 = 4
                        addr.near @a2, s_word_ty
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            r0 = defs.TY_ID_U16
                        end
                    end
                elseif t0 == 5 then
                    a0 := s_tmp
                    a1 := t0
                    addr.near @a2, s_dword_ty
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        r0 = defs.TY_ID_U32
                    else
                        a0 := s_tmp
                        a1 = 5
                        addr.near @a2, s_qword_ty
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            r0 = defs.TY_ID_U64
                        end
                    end
                elseif t0 == 6 then
                    a0 := s_tmp
                    a1 := t0
                    addr.near @a2, s_c_long_ty
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = mem64[state + defs.State.target_abi]
                        if t0 == defs.ABI_WIN64_X64 then
                            r0 = defs.TY_ID_I32
                        elseif t0 == defs.ABI_WIN64_A64 then
                            r0 = defs.TY_ID_I32
                        else
                            r0 = defs.TY_ID_I64
                        end
                    end
                elseif t0 == 7 then
                    a0 := s_tmp
                    a1 := t0
                    addr.near @a2, s_c_ulong_ty
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = mem64[state + defs.State.target_abi]
                        if t0 == defs.ABI_WIN64_X64 then
                            r0 = defs.TY_ID_U32
                        elseif t0 == defs.ABI_WIN64_A64 then
                            r0 = defs.TY_ID_U32
                        else
                            r0 = defs.TY_ID_U64
                        end
                    end
                end
            end
            if r0 == 0 then
                a0 := s_mod
                a1 := s_tmp
                a2 = mem64[stack + frame.nlen]
                invoke lookup_mod_member
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_STRUCT then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                    elseif t0 == defs.SYMK_ENUM then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                    elseif t0 == defs.SYMK_TYPE_ALIAS then
                        r0:32 = mem32[r0 + defs.Sym.type_id]
                    else
                        r0 = 0
                    end
                end
            end
            if r0 == 0 then
                goto .ret
            end
            mem64[stack + frame.base_tid] = r0

        .chk_arr:
            // Optional fixed array suffix: [N] or [CONST_EXPR]
            a0 := s_p
            a1 := s_end
            invoke skip_ws
            s_p := r0
            if s_p <u s_end then
                t0 = mem8[s_p]
                if t0 == '[' then
                    s_p += 1
                    s_tmp := s_p
                    while s_p <u s_end do
                        t0 = mem8[s_p]
                        if t0 == ']' then
                            break
                        end
                        s_p += 1
                    end
                    if s_p >=u s_end then
                        r0 = 0
                        goto .ret
                    end
                    a0 := s_tmp
                    a1 := s_p
                    a2 := s_tbl
                    invoke parse_asm_int
                    if r1 == 0 then
                        r0 = 0
                        goto .ret
                    end
                    if r0 == 0 then
                        goto .ret
                    end
                    a1 := r0
                    a0 = mem64[stack + frame.base_tid]
                    a2 = mem64[stack + frame.line]
                    invoke sema.intern_array_type
                    mem64[stack + frame.base_tid] = r0
                    s_p += 1
                    a0 := s_p
                    a1 := s_end
                    invoke skip_ws
                    s_p := r0
                end
            end

            // Require full consumption of field type slice (reject trailing garbage)
            if s_p ~= s_end then
                r0 = 0
                goto .ret
            end
            r0 = mem64[stack + frame.base_tid]
        .ret:
        end
        ret
    end

// ---- Imported .asm Alias Re-Export Records & Conditional Evaluation (Issue #132) ----

COND_STK_MAX    = 32
MAX_ALIAS_DEPTH = 32

struct AsmAlias, layout=c
	next:    u64    // +0  next AsmAlias in this module
	pub_ptr: u64    // +8  public alias name ptr
	pub_len: u64    // +16 public alias name len
	sub_ptr: u64    // +24 submodule alias ptr (0 for local alias)
	sub_len: u64    // +32 submodule alias len
	tgt_ptr: u64    // +40 target symbol name ptr
	tgt_len: u64    // +48 target symbol name len
	state:   u32    // +56 0=unvisited, 1=resolving, 2=resolved, 3=error, 4=inactive-branch probe
	line:    u32    // +60 import_line for diagnostics
	sub_mod: u64    // +64 resolved SYMK_MODULE sym_id at parse time (0 for local alias)
end
assert AsmAlias.SIZE == 72

// eval_asm_cond_pred(kind: arg0, p: arg1, end_p: arg2) -> match: ret0 (1/0)
// kind: 0 = if_abi/elseif_abi, 1 = if_arch/elseif_arch, 2 = if_gpu/elseif_gpu
align 4
eval_asm_cond_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_kind @ abi.s0, s_p @ abi.s1, s_end @ abi.s2, s_len @ abi.s3, s_abi @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_kind := a0
			s_end := a2
			a0 := a1
			a1 := a2
			invoke skip_ws
			s_p := r0
			if s_p >=u s_end then
				r0 = 0
				goto .ret
			end
			a0 = mem8[s_p]
			invoke is_ident_start
			if r0 == 0 then
				r0 = 0
				goto .ret
			end
			s_len = 1
		.scan_pred:
			t0 := s_p
			t0 += s_len
			if t0 >=u s_end then
				goto .scan_pred_done
			end
			a0 = mem8[t0]
			invoke is_ident_cont
			if r0 == 0 then
				goto .scan_pred_done
			end
			s_len += 1
			goto .scan_pred
		.scan_pred_done:

			s_abi = mem64[state + defs.State.target_abi]
			if s_kind == 0 then
				if s_abi == defs.ABI_DARWIN_A64 then
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_darwin
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_macos
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_darwin_a64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_macos_a64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_lp64
					invoke hsys.streq_cstr
					goto .ret
				elseif s_abi == defs.ABI_DARWIN_X64 then
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_darwin
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_macos
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_darwin_x64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_macos_x64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_lp64
					invoke hsys.streq_cstr
					goto .ret
				elseif s_abi == defs.ABI_WIN64_X64 then
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_windows
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win64_x64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win_x64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_llp64
					invoke hsys.streq_cstr
					goto .ret
				elseif s_abi == defs.ABI_WIN64_A64 then
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_windows
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win64_a64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win_a64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_win_arm64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_llp64
					invoke hsys.streq_cstr
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_linux
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_sysv
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_lp64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				if s_abi == defs.ABI_AAPCS64 then
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_aapcs64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_linux_a64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_sysv_a64
					invoke hsys.streq_cstr
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_sysv_x64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_linux_x64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_sysv_amd64
				invoke hsys.streq_cstr
				goto .ret
			elseif s_kind == 1 then
				if s_abi == defs.ABI_AAPCS64 then
					goto .arch_a64
				elseif s_abi == defs.ABI_DARWIN_A64 then
					goto .arch_a64
				elseif s_abi == defs.ABI_WIN64_A64 then
				.arch_a64:
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_aarch64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_arm64
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						r0 = 1
						goto .ret
					end
					a0 := s_p
					a1 := s_len
					addr.near @a2, s_pred_a64
					invoke hsys.streq_cstr
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_x86
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_x86_64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_x64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_amd64
				invoke hsys.streq_cstr
				goto .ret
			else
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_none_tok
				invoke hsys.streq_cstr
				goto .ret
			end
		.ret:
		end
		ret
	end

// parse_abi_pred(p: arg0, end_p: arg1) -> abi: ret0 (defs.ABI_*, or 0 if unrecognized)
// Maps an `if_abi`/`elseif_abi` predicate identifier to a concrete target ABI for portable probing.
align 4
parse_abi_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_p @ abi.s0, s_end @ abi.s1, s_len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_end := a1
			invoke skip_ws
			s_p := r0
			if s_p >=u s_end then
				r0 = defs.ABI_PORTABLE
				goto .ret
			end
			a0 = mem8[s_p]
			invoke is_ident_start
			if r0 == 0 then
				r0 = defs.ABI_PORTABLE
				goto .ret
			end
			s_len = 1
		.scan:
			t0 := s_p
			t0 += s_len
			if t0 >=u s_end then
				goto .scan_done
			end
			a0 = mem8[t0]
			invoke is_ident_cont
			if r0 == 0 then
				goto .scan_done
			end
			s_len += 1
			goto .scan
		.scan_done:
			// Win64 x64
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_windows
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win64_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_llp64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_X64
				goto .ret
			end
			// Win64 AArch64
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win64_a64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_A64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win_a64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_A64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win_arm64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_WIN64_A64
				goto .ret
			end
			// Darwin AArch64 / generic Darwin
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_darwin
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_DARWIN_A64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_macos
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_DARWIN_A64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_darwin_a64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_DARWIN_A64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_macos_a64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_DARWIN_A64
				goto .ret
			end
			// Darwin x64
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_darwin_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_DARWIN_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_macos_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_DARWIN_X64
				goto .ret
			end
			// Linux AArch64
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_aapcs64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_AAPCS64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_linux_a64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_AAPCS64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv_a64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_AAPCS64
				goto .ret
			end
			// Linux / SysV x64
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_linux
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_SYSV_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_SYSV_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_SYSV_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_linux_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_SYSV_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv_amd64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_SYSV_X64
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_lp64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = defs.ABI_SYSV_X64
				goto .ret
			end
			r0 = defs.ABI_PORTABLE
		.ret:
		end
		ret
	end

// is_x86_cond_pred(kind: arg0 [0=abi, 1=arch, 2=gpu], rest_p: arg1, lend: arg2) -> ret0 = 1 iff strictly x86-only predicate
align 4
is_x86_cond_pred:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_kind @ abi.s0, s_p @ abi.s1, s_len @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_kind := a0
			if s_kind >=u 2 then
				r0 = 0
				goto .ret
			end
			a0 := a1
			a1 := a2
			invoke skip_ws
			s_p := r0
			s_len = 0
			while s_p <u a2 do
				t0 = mem8[s_p]
				if t0 == ' ' then
					break
				end
				if t0 == 9 then
					break
				end
				if t0 == '/' then
					break
				end
				s_p += 1
				s_len += 1
			end
			s_p -= s_len
			if s_len == 0 then
				r0 = 0
				goto .ret
			end
			if s_kind == 1 then
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_x86
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_x86_64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_x64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				a0 := s_p
				a1 := s_len
				addr.near @a2, s_pred_amd64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = 1
					goto .ret
				end
				r0 = 0
				goto .ret
			end
			// s_kind == 0 (if_abi / elseif_abi): ONLY strictly x86-64 ABIs (never linux/darwin/win64/lp64!)
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_linux_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_sysv_amd64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win64_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_win_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_darwin_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			a0 := s_p
			a1 := s_len
			addr.near @a2, s_pred_macos_x64
			invoke hsys.streq_cstr
			if r0 ~= 0 then
				r0 = 1
				goto .ret
			end
			r0 = 0
		.ret:
		end
		ret
	end

// step_asm_cond(wstart: arg0, wlen: arg1, rest_p: arg2, lend: arg3, cond_stk: arg4, cond_sp_ptr: arg5) -> handled: ret0 (1/0)
// Updates conditional stack entries: bit0=active, bit1=any_taken, bit2=parent_active, bits3..5=branch_abi, bit6=in_x86_only.
align 4
step_asm_cond:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_stk @ abi.s0, s_spp @ abi.s1, s_kind @ abi.s2, s_sp @ abi.s3, s_val @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wstart: u64, wlen: u64, rest_p: u64, lend: u64), align 16
			// Fast first-byte + length pre-filter (only 'i' len 6..7 and 'e' len 4,10..11 can match)
			if a1 <u 4 then
				r0 = 0
				goto .ret
			end
			if a1 >u 11 then
				r0 = 0
				goto .ret
			end
			t0 = mem8[a0]
			if t0 ~= 'i' then
				if t0 ~= 'e' then
					r0 = 0
					goto .ret
				end
			end

			mem64[stack + frame.wstart] = a0
			mem64[stack + frame.wlen] = a1
			mem64[stack + frame.rest_p] = a2
			mem64[stack + frame.lend] = a3
			s_stk := a4
			s_spp := a5

			if t0 == 'i' then
				if a1 == 6 then
					addr.near @a2, s_if_abi_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						s_kind = 0
						goto .do_if
					end
					a0 = mem64[stack + frame.wstart]
					a1 = mem64[stack + frame.wlen]
					addr.near @a2, s_if_gpu_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						s_kind = 2
						goto .do_if
					end
				elseif a1 == 7 then
					addr.near @a2, s_if_arch_kw
					invoke hsys.streq_cstr
					if r0 ~= 0 then
						s_kind = 1
						goto .do_if
					end
				end
				r0 = 0
				goto .ret
			end

			// t0 == 'e'
			if a1 == 4 then
				addr.near @a2, s_else_kw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					goto .do_else
				end
			elseif a1 == 10 then
				addr.near @a2, s_elseif_abi_kw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					s_kind = 0
					goto .do_elseif
				end
				a0 = mem64[stack + frame.wstart]
				a1 = mem64[stack + frame.wlen]
				addr.near @a2, s_elseif_gpu_kw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					s_kind = 2
					goto .do_elseif
				end
			elseif a1 == 11 then
				addr.near @a2, s_elseif_arch_kw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					s_kind = 1
					goto .do_elseif
				end
			end
			r0 = 0
			goto .ret

		.do_if:
			s_sp = mem64[s_spp]
			if s_sp <u COND_STK_MAX then
				t1 = 1
				if s_sp ~= 0 then
					t0 := s_sp
					t0 -= 1
					t1 = mem8[s_stk + t0]
					t1 &= 1
				end
				if t1 == 0 then
					s_val = 2
				else
					a0 := s_kind
					a1 = mem64[stack + frame.rest_p]
					a2 = mem64[stack + frame.lend]
					invoke eval_asm_cond_pred
					if r0 ~= 0 then
						s_val = 7
					else
						s_val = 4
					end
					if s_kind == 0 then
						a0 = mem64[stack + frame.rest_p]
						a1 = mem64[stack + frame.lend]
						invoke parse_abi_pred
						r0 <<= 3
						s_val |= r0
					end
				end
				// Track bit 6 (64) = strictly x86-only branch (inherited from parent OR this predicate)
				if s_sp ~= 0 then
					t0 := s_sp
					t0 -= 1
					t1 = mem8[s_stk + t0]
					t1 &= 64
					s_val |= t1
				end
				a0 := s_kind
				a1 = mem64[stack + frame.rest_p]
				a2 = mem64[stack + frame.lend]
				invoke is_x86_cond_pred
				if r0 ~= 0 then
					s_val |= 64
				end
				mem8[s_stk + s_sp] = s_val
				s_sp += 1
				mem64[s_spp] = s_sp
			end
			r0 = 1
			goto .ret

		.do_elseif:
			s_sp = mem64[s_spp]
			if s_sp ~= 0 then
				s_sp -= 1
				s_val = mem8[s_stk + s_sp]
				s_val &= 7
				t1 := s_val
				t1 &= 2
				if t1 ~= 0 then
					s_val &= 6
				else
					a0 := s_kind
					a1 = mem64[stack + frame.rest_p]
					a2 = mem64[stack + frame.lend]
					invoke eval_asm_cond_pred
					if r0 ~= 0 then
						s_val = 7
					else
						s_val = 4
					end
				end
				if s_kind == 0 then
					t1 := s_val
					t1 &= 4
					if t1 ~= 0 then
						a0 = mem64[stack + frame.rest_p]
						a1 = mem64[stack + frame.lend]
						invoke parse_abi_pred
						r0 <<= 3
						s_val |= r0
					end
				end
				// Recompute bit 6 (64) from parent OR this elseif predicate
				if s_sp ~= 0 then
					t0 := s_sp
					t0 -= 1
					t1 = mem8[s_stk + t0]
					t1 &= 64
					s_val |= t1
				end
				a0 := s_kind
				a1 = mem64[stack + frame.rest_p]
				a2 = mem64[stack + frame.lend]
				invoke is_x86_cond_pred
				if r0 ~= 0 then
					s_val |= 64
				end
				mem8[s_stk + s_sp] = s_val
			end
			r0 = 1
			goto .ret

		.do_else:
			s_sp = mem64[s_spp]
			if s_sp ~= 0 then
				s_sp -= 1
				s_val = mem8[s_stk + s_sp]
				s_val &= 7
				t1 := s_val
				t1 &= 2
				if t1 ~= 0 then
					s_val &= 6
				else
					s_val = 7
				end
				// Else branch inherits bit 6 (64) ONLY from parent (not from the preceding if/elseif predicate)
				if s_sp ~= 0 then
					t0 := s_sp
					t0 -= 1
					t1 = mem8[s_stk + t0]
					t1 &= 64
					s_val |= t1
				end
				mem8[s_stk + s_sp] = s_val
			end
			r0 = 1
		.ret:
		end
		ret
	end

// scan_asm_structs(buf: arg0, end_p: arg1, mod_sym: arg2, import_line: arg3, scan_out: arg4) -> alias_head: ret0
// Single-pass .asm scanner: collects sub-imports, aliases, constants, enums, C-layout structs,
// `module_version`, `// hydro: function` line slices, and `contract`/`dll_import` block spans.
scan_asm_structs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_p @ abi.s3, s_lend @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, line_no: u64, ctbl: u64, in_st: u64, blk_depth: u64, st_bad: u64, st_nptr: u64, st_nlen: u64, off: u64, maxal: u64, fcnt: u64, fhead: u64, ftail: u64, wstart: u64, wlen: u64, ftid: u64, fsize: u64, falign: u64, fsym: u64, stid: u64, cur_st_sym: u64, cmt_ptr: u64, cmt_end: u64, in_enum: u64, en_native: u64, en_sym: u64, en_tid: u64, en_nptr: u64, en_nlen: u64, en_vhead: u64, en_vtail: u64, en_next: u64, en_next_hi: u64, en_cnt: u64, const_hi: u64, in_blk_cmt: u64, cond_sp: u64, reg_cond_base: u64, alias_head: u64, al_sub_ptr: u64, al_sub_len: u64, in_region: u64, is_packed: u64, prev_mod_head: u64, probe_abi: u64, probe_subs: u64, al_sub_mod: u64, al_state: u64, scan_out: u64, sv_shadow: u64, line_p: u64, cspan_start: u64, cspan_flags: u64, cspan_depth: u64, mv_ds: u64, mv_acc: u64, mv_pi: u64, cond_stk: u8[32]), align 16
            s_cur := a0
            s_end := a1
            s_mod := a2
            mem64[stack + frame.line] = a3
            mem64[stack + frame.scan_out] = a4

            // Allocate growable hashed constant table (no 1024-const cap!)
            a0 := s_mod
            invoke alloc_asm_ctbl
            mem64[stack + frame.ctbl] = r0
            t0 = 0
            mem64[stack + frame.line_no] = t0
            mem64[stack + frame.in_st] = t0
            mem64[stack + frame.blk_depth] = t0
            mem64[stack + frame.in_enum] = t0
            mem64[stack + frame.cur_st_sym] = t0
            mem64[stack + frame.in_blk_cmt] = t0
            mem64[stack + frame.cond_sp] = t0
            mem64[stack + frame.reg_cond_base] = t0
            mem64[stack + frame.alias_head] = t0
            mem64[stack + frame.in_region] = t0
            mem64[stack + frame.is_packed] = t0
            mem64[stack + frame.prev_mod_head] = t0
            mem64[stack + frame.probe_abi] = t0
            mem64[stack + frame.probe_subs] = t0
            mem64[stack + frame.cspan_start] = t0
            mem64[stack + frame.cspan_flags] = t0
            mem64[stack + frame.cspan_depth] = t0

        .line_loop:
            if s_cur >=u s_end then
                goto .ret
            end
            t0 = mem64[stack + frame.line_no]
            t0 += 1
            mem64[stack + frame.line_no] = t0
            s_p := s_cur
            while s_cur <u s_end do
                t0 = mem8[s_cur]
                if t0 == 10 then
                    break
                end
                s_cur += 1
            end
            s_lend := s_cur
            if s_cur <u s_end then
                s_cur += 1
            end
            if s_lend >u s_p then
                t0 = mem8[s_lend - 1]
                if t0 == 13 then
                    s_lend -= 1
                end
            end

            // Track multi-line `/* ... */` block comments across lines
            t0 = mem64[stack + frame.in_blk_cmt]
            if t0 ~= 0 then
                while s_p <u s_lend do
                    t0 = mem8[s_p]
                    if t0 == '*' then
                        t1 := s_p
                        t1 += 1
                        if t1 <u s_lend then
                            t1 = mem8[t1]
                            if t1 == '/' then
                                s_p += 2
                                t0 = 0
                                mem64[stack + frame.in_blk_cmt] = t0
                                break
                            end
                        end
                    end
                    s_p += 1
                end
                t0 = mem64[stack + frame.in_blk_cmt]
                if t0 ~= 0 then
                    goto .line_loop
                end
            end

            // Record start of active line (after any closed multi-line block comment) for contract span capture
            mem64[stack + frame.line_p] = s_p

            // Strip trailing '//' and inline/multi-line '/* ... */' comments (preserving '//' slice)
            a0 := s_p
            a1 := s_lend
            addr_stack @a2, frame.in_blk_cmt
            addr_stack @a3, frame.cmt_ptr
            addr_stack @a4, frame.cmt_end
            invoke strip_line_comments
            s_p := r0
            s_lend := r1

            // Trim leading ws
            a0 := s_p
            a1 := s_lend
            invoke skip_ws
            s_p := r0
            if s_p >=u s_lend then
                // Pure comment line: capture `// hydro: function` (at any blk_depth in active branch)
                // and parse `// hydro: enum <Name>: <IntType>` / `// hydro: end` at top-level.
                a0 = mem64[stack + frame.cmt_ptr]
                if a0 == 0 then
                    goto .line_loop
                end
                t0 = mem64[stack + frame.cond_sp]
                if t0 ~= 0 then
                    t0 -= 1
                    addr_stack @t1, frame.cond_stk
                    t0 = mem8[t1 + t0]
                    t0 &= 1
                    if t0 == 0 then
                        goto .line_loop
                    end
                end
                a1 = mem64[stack + frame.cmt_end]
                invoke skip_ws
                s_p := r0
                s_lend = mem64[stack + frame.cmt_end]
                t0 := s_p
                t0 += 6
                if t0 >u s_lend then
                    goto .line_loop
                end
                a0 := s_p
                a1 = 6
                addr.near @a2, s_hydro_pfx
                invoke hsys.streq_cstr
                if r0 == 0 then
                    goto .line_loop
                end
                s_p += 6
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                // Check `// hydro: function ` -> record slice for Pass 2 (eliminates full-file Pass 2 scan!)
                t0 := s_p
                t0 += 9
                if t0 <=u s_lend then
                    a0 := s_p
                    a1 = 8
                    addr.near @a2, s_function_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = mem8[s_p + 8]
                        if t0 == ' ' then
                            goto .rec_hline
                        elseif t0 == 9 then
                        .rec_hline:
                            a0 = mem64[stack + frame.scan_out]
                            a1 = mem64[stack + frame.cmt_ptr]
                            a1 -= 2
                            a2 = mem64[stack + frame.cmt_end]
                            a3 = mem64[stack + frame.line_no]
                            invoke push_hydro_line
                            goto .line_loop
                        end
                    end
                end
                t0 = mem64[stack + frame.in_st]
                if t0 ~= 0 then
                    goto .line_loop
                end
                t0 = mem64[stack + frame.blk_depth]
                if t0 ~= 0 then
                    goto .line_loop
                end
                t0 = mem64[stack + frame.in_enum]
                if t0 >=u 2 then
                    goto .line_loop
                end
                // Check `// hydro: end`
                t0 := s_p
                t0 += 3
                if t0 <=u s_lend then
                    a0 := s_p
                    a1 = 3
                    addr.near @a2, s_end_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.in_enum]
                        if t0 == 1 then
                            a0 = mem64[stack + frame.en_tid]
                            invoke sema.type_ptr
                            t0 = mem64[stack + frame.en_vhead]
                            mem32[r0 + defs.TypeDesc.elem] = t0:32
                            t0 = 0
                            mem64[stack + frame.in_enum] = t0
                            mem64[stack + frame.en_native] = t0
                        end
                        goto .line_loop
                    end
                end
                // Check `// hydro: enum <Name>: <IntType>`
                t0 := s_p
                t0 += 5
                if t0 <=u s_lend then
                    a0 := s_p
                    a1 = 4
                    addr.near @a2, s_enum_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = mem8[s_p + 4]
                        if t0 == ' ' then
                            s_p += 5
                            a0 := s_p
                            a1 := s_lend
                            invoke skip_ws
                            s_p := r0
                            if s_p >=u s_lend then
                                goto .line_loop
                            end
                            a0 = mem8[s_p]
                            invoke is_ident_start
                            if r0 == 0 then
                                goto .line_loop
                            end
                            mem64[stack + frame.en_nptr] = s_p
                            s_p += 1
                            while s_p <u s_lend do
                                a0 = mem8[s_p]
                                invoke is_ident_cont
                                if r0 == 0 then
                                    break
                                end
                                s_p += 1
                            end
                            t0 := s_p
                            t1 = mem64[stack + frame.en_nptr]
                            t0 -= t1
                            mem64[stack + frame.en_nlen] = t0
                            a0 := s_p
                            a1 := s_lend
                            invoke skip_ws
                            s_p := r0
                            if s_p >=u s_lend then
                                goto .line_loop
                            end
                            t0 = mem8[s_p]
                            if t0 ~= ':' then
                                goto .line_loop
                            end
                            s_p += 1
                            a0 := s_p
                            a1 := s_lend
                            a2 = mem64[stack + frame.line]
                            a3 = 0
                            a4 := s_mod
                            invoke parse_sig_type
                            if r0 == 0 then
                                goto .line_loop
                            end
                            mem64[stack + frame.ftid] = r0     // underlying int tid
                            a0 := r0
                            invoke sema.type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.size]
                            mem64[stack + frame.fsize] = t0
                            t1:32 = mem32[r0 + defs.TypeDesc.align]
                            mem64[stack + frame.falign] = t1
                            // Allocate TY_ENUM and SYMK_ENUM on mod_sym.val
                            a0 = defs.TY_ENUM
                            a1 = mem64[stack + frame.fsize]
                            a2 = mem64[stack + frame.falign]
                            a3 = mem64[stack + frame.line]
                            invoke sema.alloc_type
                            mem64[stack + frame.en_tid] = r0
                            a0 = defs.SYMK_ENUM
                            movi @a1, INTEROP_SCOPE_CLOSED
                            a2 = mem64[stack + frame.en_nptr]
                            a3 = mem64[stack + frame.en_nlen]
                            a4 = mem64[stack + frame.line]
                            invoke sema.alloc_sym
                            mem64[stack + frame.en_sym] = r0
                            if r0 ~= 0 then
                                t1 = mem64[stack + frame.en_tid]
                                if t1 ~= 0 then
                                    a0 := t1
                                    invoke sema.type_ptr
                                    t0 = mem64[stack + frame.ftid]
                                    mem32[r0 + defs.TypeDesc.count] = t0:32
                                    t0 = mem64[stack + frame.en_sym]
                                    mem32[r0 + defs.TypeDesc.sym_id] = t0:32
                                    t0 = mem64[stack + frame.en_nptr]
                                    mem64[r0 + defs.TypeDesc.name_ptr] = t0
                                    a0 = mem64[stack + frame.en_sym]
                                    invoke sema.sym_ptr
                                    t0 = mem64[stack + frame.en_tid]
                                    mem32[r0 + defs.Sym.type_id] = t0:32
                                    mem32[r0 + defs.Sym.slot] = s_mod:32
                                    s_p := r0
                                    a0 := s_mod
                                    invoke sema.sym_ptr
                                    t0 = mem64[r0 + defs.Sym.val]
                                    mem32[s_p + defs.Sym.next_field] = t0:32
                                    t1 = mem64[stack + frame.en_sym]
                                    mem64[r0 + defs.Sym.val] = t1
                                    t0 = 1
                                    mem64[stack + frame.in_enum] = t0
                                    t0 = 0
                                    mem64[stack + frame.en_vhead] = t0
                                    mem64[stack + frame.en_vtail] = t0
                                    mem64[stack + frame.en_native] = t0
                                end
                            end
                        end
                    end
                end
                goto .line_loop
            end

            // Trim trailing ws
            while s_lend >u s_p do
                t0 = mem8[s_lend - 1]
                if t0 == ' ' then
                    s_lend -= 1
                elseif t0 == 9 then
                    s_lend -= 1
                else
                    break
                end
            end

            t0 = mem64[stack + frame.in_st]
            if t0 ~= 0 then
                // Inside struct body: check for `end`
                mem64[stack + frame.wstart] = s_p
                t0 := s_p
                while t0 <u s_lend do
                    t1 = mem8[t0]
                    if t1 == ' ' then
                        break
                    end
                    if t1 == 9 then
                        break
                    end
                    t0 += 1
                end
                a0 = mem64[stack + frame.wstart]
                a1 := t0
                a1 -= a0
                addr.near @a2, s_end_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.in_st]
                    t1 = mem64[stack + frame.st_bad]
                    if t0 == 1 then
                        if t1 == 0 then
                            // Finalize pre-allocated struct TypeDesc (size/align/elem/count)
                            t0 = mem64[stack + frame.is_packed]
                            if t0 == 0 then
                                t0 = mem64[stack + frame.off]
                                t1 = mem64[stack + frame.maxal]
                                t1 -= 1
                                t0 += t1
                                t1 = ~t1
                                t0 &= t1
                                mem64[stack + frame.off] = t0
                            end
                            a0 = mem64[stack + frame.stid]
                            if a0 ~= 0 then
                                invoke sema.type_ptr
                                t0 = mem64[stack + frame.off]
                                mem32[r0 + defs.TypeDesc.size] = t0:32
                                t0 = mem64[stack + frame.maxal]
                                mem32[r0 + defs.TypeDesc.align] = t0:32
                                t0 = mem64[stack + frame.fhead]
                                mem32[r0 + defs.TypeDesc.elem] = t0:32
                                t0 = mem64[stack + frame.fcnt]
                                mem32[r0 + defs.TypeDesc.count] = t0:32
                            end
                        else
                            // Unlink failed pre-allocated SYMK_STRUCT from mod_sym.val (no 0-byte zombie!)
                            a0 := s_mod
                            invoke sema.sym_ptr
                            t0 = mem64[stack + frame.prev_mod_head]
                            mem64[r0 + defs.Sym.val] = t0
                        end
                    end
                    t0 = 0
                    mem64[stack + frame.in_st] = t0
                    mem64[stack + frame.cur_st_sym] = t0
                    goto .line_loop
                end

                // If skipping a non-layout=c struct, ignore body lines
                t0 = mem64[stack + frame.in_st]
                if t0 ~= 1 then
                    goto .line_loop
                end
                t0 = mem64[stack + frame.st_bad]
                if t0 ~= 0 then
                    goto .line_loop
                end

                // Parse struct field line: `<name> : <type>`
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    t0 = 1
                    mem64[stack + frame.st_bad] = t0
                    goto .line_loop
                end
                mem64[stack + frame.wstart] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.wstart]
                t0 -= t1
                mem64[stack + frame.wlen] = t0

                // Reject duplicate field names within this struct
                t0 = mem64[stack + frame.fhead]
                mem64[stack + frame.fsym] = t0
            .chk_dup_fld:
                a0 = mem64[stack + frame.fsym]
                if a0 ~= 0 then
                    invoke sema.sym_ptr
                    t1 := r0
                    t0:32 = mem32[t1 + defs.Sym.next_field]
                    mem64[stack + frame.fsym] = t0
                    a0 = mem64[t1 + defs.Sym.name_ptr]
                    a1 = mem64[t1 + defs.Sym.name_len]
                    a2 = mem64[stack + frame.wstart]
                    a3 = mem64[stack + frame.wlen]
                    invoke hsys.streq_slice
                    if r0 ~= 0 then
                        t0 = 1
                        mem64[stack + frame.st_bad] = t0
                        goto .line_loop
                    end
                    goto .chk_dup_fld
                end

                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    t0 = 1
                    mem64[stack + frame.st_bad] = t0
                    goto .line_loop
                end
                t0 = mem8[s_p]
                if t0 ~= ':' then
                    t0 = 1
                    mem64[stack + frame.st_bad] = t0
                    goto .line_loop
                end
                s_p += 1

                a0 := s_p
                a1 := s_lend
                a2 := s_mod
                a3 = mem64[stack + frame.ctbl]
                a4 = mem64[stack + frame.line]
                invoke parse_asm_field_type
                if r0 == 0 then
                    t0 = 1
                    mem64[stack + frame.st_bad] = t0
                    goto .line_loop
                end
                mem64[stack + frame.ftid] = r0

                a0 := r0
                invoke sema.type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.size]
                mem64[stack + frame.fsize] = t0
                t1:32 = mem32[r0 + defs.TypeDesc.align]
                if t1 == 0 then
                    t1 = 1
                end
                mem64[stack + frame.falign] = t1

                // Lossless Hydro field type override: trailing `// hydro: <HydroType>`
                a0 = mem64[stack + frame.cmt_ptr]
                if a0 ~= 0 then
                    a1 = mem64[stack + frame.cmt_end]
                    invoke skip_ws
                    s_p := r0
                    s_lend = mem64[stack + frame.cmt_end]
                    t0 := s_p
                    t0 += 6
                    if t0 <=u s_lend then
                        a0 := s_p
                        a1 = 6
                        addr.near @a2, s_hydro_pfx
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            s_p += 6
                            a0 := s_p
                            a1 := s_lend
                            a2 = mem64[stack + frame.line]
                            a3 = 0
                            a4 := s_mod
                            invoke parse_sig_type
                            if r0 ~= 0 then
                                s_p := r0
                                a0 := r0
                                invoke sema.type_ptr
                                t0:32 = mem32[r0 + defs.TypeDesc.size]
                                t1 = mem64[stack + frame.fsize]
                                if t0 == t1 then
                                    t0:32 = mem32[r0 + defs.TypeDesc.align]
                                    if t0 == 0 then
                                        t0 = 1
                                    end
                                    t1 = mem64[stack + frame.falign]
                                    if t0 == t1 then
                                        mem64[stack + frame.ftid] = s_p
                                    end
                                end
                            end
                        end
                    end
                end

                // Guard against self-embedding value fields (Foo or [N]Foo directly inside Foo)
                t0 = mem64[stack + frame.ftid]
            .chk_self_emb:
                t1 = mem64[stack + frame.stid]
                if t0 == t1 then
                    t0 = 1
                    mem64[stack + frame.st_bad] = t0
                    goto .line_loop
                end
                a0 := t0
                invoke sema.type_ptr
                t1:32 = mem32[r0 + defs.TypeDesc.kind]
                if t1 == defs.TY_ARRAY then
                    t0:32 = mem32[r0 + defs.TypeDesc.elem]
                    if t0 ~= 0 then
                        goto .chk_self_emb
                    end
                end

                // Align off up to falign (only for C/ABI layout; packed structs keep exact cumulative offset)
                t0 = mem64[stack + frame.is_packed]
                if t0 == 0 then
                    t0 = mem64[stack + frame.off]
                    t1 = mem64[stack + frame.falign]
                    t1 -= 1
                    t0 += t1
                    t1 = ~t1
                    t0 &= t1
                    mem64[stack + frame.off] = t0
                end

                // Allocate SYMK_FIELD
                a0 = defs.SYMK_FIELD
                movi @a1, INTEROP_SCOPE_CLOSED
                a2 = mem64[stack + frame.wstart]
                a3 = mem64[stack + frame.wlen]
                a4 = mem64[stack + frame.line]
                invoke sema.alloc_sym
                mem64[stack + frame.fsym] = r0
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.sym_ptr
                    t0 = mem64[stack + frame.ftid]
                    mem32[r0 + defs.Sym.type_id] = t0:32
                    t0 = mem64[stack + frame.off]
                    mem32[r0 + defs.Sym.slot] = t0:32
                    t0 = mem64[stack + frame.fsize]
                    mem64[r0 + defs.Sym.aux] = t0
                    t0 = mem64[stack + frame.fhead]
                    if t0 == 0 then
                        t1 = mem64[stack + frame.fsym]
                        mem64[stack + frame.fhead] = t1
                        mem64[stack + frame.ftail] = t1
                    else
                        a0 = mem64[stack + frame.ftail]
                        invoke sema.sym_ptr
                        t1 = mem64[stack + frame.fsym]
                        mem32[r0 + defs.Sym.next_field] = t1:32
                        mem64[stack + frame.ftail] = t1
                    end
                end

                // Advance off, update maxal & fcnt
                t0 = mem64[stack + frame.off]
                t1 = mem64[stack + frame.fsize]
                t0 += t1
                mem64[stack + frame.off] = t0
                t0 = mem64[stack + frame.is_packed]
                if t0 == 0 then
                    t0 = mem64[stack + frame.falign]
                    t1 = mem64[stack + frame.maxal]
                    if t0 >u t1 then
                        mem64[stack + frame.maxal] = t0
                    end
                end
                t0 = mem64[stack + frame.fcnt]
                t0 += 1
                mem64[stack + frame.fcnt] = t0
                goto .line_loop
            end

            // Inside native Sapphire `enum <Name> ... end` block (in_enum == 2 active, 3 skipping)
            t0 = mem64[stack + frame.in_enum]
            if t0 >=u 2 then
                // Check if trimmed line is exactly `end`
                t0 := s_lend
                t0 -= s_p
                if t0 == 3 then
                    a0 := s_p
                    a1 = 3
                    addr.near @a2, s_end_kw
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.in_enum]
                        if t0 == 2 then
                            // Emit auto-generated `COUNT` member if not already defined
                            a0 = mem64[stack + frame.en_sym]
                            addr.near @a1, s_count_tok
                            a2 = 5
                            invoke lookup_mod_member
                            if r0 == 0 then
                                a0 = defs.SYMK_CONST
                                movi @a1, INTEROP_SCOPE_CLOSED
                                addr.near @a2, s_count_tok
                                a3 = 5
                                a4 = mem64[stack + frame.line]
                                invoke sema.alloc_sym
                                mem64[stack + frame.fsym] = r0
                                if r0 ~= 0 then
                                    a0 := r0
                                    invoke sema.sym_ptr
                                    t0 = defs.TY_ID_UNTYPED_INT
                                    mem32[r0 + defs.Sym.type_id] = t0:32
                                    t0 = mem64[stack + frame.en_sym]
                                    mem32[r0 + defs.Sym.slot] = t0:32
                                    t0 = mem64[stack + frame.en_cnt]
                                    mem64[r0 + defs.Sym.val] = t0
                                    t0 = 0
                                    mem64[r0 + defs.Sym.aux] = t0
                                    s_p := r0
                                    a0 = mem64[stack + frame.en_sym]
                                    invoke sema.sym_ptr
                                    t0 = mem64[r0 + defs.Sym.val]
                                    mem32[s_p + defs.Sym.next_field] = t0:32
                                    t1 = mem64[stack + frame.fsym]
                                    mem64[r0 + defs.Sym.val] = t1
                                end
                            end
                        end
                        t0 = 0
                        mem64[stack + frame.in_enum] = t0
                        goto .line_loop
                    end
                end

                // If skipping a duplicate/malformed enum body, ignore lines until `end`
                t0 = mem64[stack + frame.in_enum]
                if t0 ~= 2 then
                    goto .line_loop
                end

                // Parse member: `<IDENT>` or `<IDENT> = <expr>`
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    goto .enum_abort
                end
                mem64[stack + frame.wstart] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.wstart]
                t0 -= t1
                mem64[stack + frame.wlen] = t0

                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p <u s_lend then
                    t0 = mem8[s_p]
                    if t0 ~= '=' then
                        goto .enum_abort
                    end
                    s_p += 1
                    a0 := s_p
                    a1 := s_lend
                    a2 = mem64[stack + frame.ctbl]
                    addr_stack @a3, frame.const_hi
                    invoke parse_asm_int128
                    if r1 == 0 then
                        goto .enum_abort
                    end
                    mem64[stack + frame.en_next] = r0
                    t0 = mem64[stack + frame.const_hi]
                    mem64[stack + frame.en_next_hi] = t0
                end

                // Register `<IDENT>` as SYMK_CONST on `en_sym` unless already defined
                a0 = mem64[stack + frame.en_sym]
                a1 = mem64[stack + frame.wstart]
                a2 = mem64[stack + frame.wlen]
                invoke lookup_mod_member
                if r0 == 0 then
                    a0 = defs.SYMK_CONST
                    movi @a1, INTEROP_SCOPE_CLOSED
                    a2 = mem64[stack + frame.wstart]
                    a3 = mem64[stack + frame.wlen]
                    a4 = mem64[stack + frame.line]
                    invoke sema.alloc_sym
                    mem64[stack + frame.fsym] = r0
                    if r0 ~= 0 then
                        a0 := r0
                        invoke sema.sym_ptr
                        t0 = defs.TY_ID_UNTYPED_INT
                        mem32[r0 + defs.Sym.type_id] = t0:32
                        t0 = mem64[stack + frame.en_sym]
                        mem32[r0 + defs.Sym.slot] = t0:32
                        t0 = mem64[stack + frame.en_next]
                        mem64[r0 + defs.Sym.val] = t0
                        t0 = mem64[stack + frame.en_next_hi]
                        mem64[r0 + defs.Sym.aux] = t0
                        s_p := r0
                        a0 = mem64[stack + frame.en_sym]
                        invoke sema.sym_ptr
                        t0 = mem64[r0 + defs.Sym.val]
                        mem32[s_p + defs.Sym.next_field] = t0:32
                        t1 = mem64[stack + frame.fsym]
                        mem64[r0 + defs.Sym.val] = t1
                    end
                end
                // 128-bit increment (en_next, en_next_hi) += 1
                t0 = mem64[stack + frame.en_next]
                t0 += 1
                mem64[stack + frame.en_next] = t0
                if t0 == 0 then
                    t1 = mem64[stack + frame.en_next_hi]
                    t1 += 1
                    mem64[stack + frame.en_next_hi] = t1
                end
                t0 = mem64[stack + frame.en_cnt]
                t0 += 1
                mem64[stack + frame.en_cnt] = t0
                goto .line_loop
            .enum_abort:
                // Unlink partially scanned enum from s_mod.val so failed initializers never drift values/COUNT
                a0 := s_mod
                invoke sema.sym_ptr
                t0 = mem64[stack + frame.prev_mod_head]
                mem64[r0 + defs.Sym.val] = t0
                t0 = 3
                mem64[stack + frame.in_enum] = t0
                goto .line_loop
            end

            // Outside struct: scan first identifier token
            a0 = mem8[s_p]
            invoke is_ident_start
            if r0 == 0 then
                goto .line_loop
            end
            mem64[stack + frame.wstart] = s_p
            s_p += 1
            while s_p <u s_lend do
                a0 = mem8[s_p]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                s_p += 1
            end
            t0 := s_p
            t1 = mem64[stack + frame.wstart]
            t0 -= t1
            mem64[stack + frame.wlen] = t0

            // Track non-struct block nesting (`do`/`region`/`contract`/`shader`/`macro`/`dll_import` ... `end`)
            // and top-level conditional branches (`if_abi`/`if_arch`/`if_gpu` ... `elseif_*`/`else`/`end`).
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            if a1 == 3 then
                addr.near @a2, s_end_kw
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.blk_depth]
                    if t0 == 1 then
                        t1 = mem64[stack + frame.in_region]
                        if t1 ~= 0 then
                            t0 = mem64[stack + frame.cond_sp]
                            t1 = mem64[stack + frame.reg_cond_base]
                            if t0 >u t1 then
                                t0 -= 1
                                mem64[stack + frame.cond_sp] = t0
                                goto .line_loop
                            end
                            t0 = 1
                        end
                    end
                    if t0 ~= 0 then
                        t0 -= 1
                        mem64[stack + frame.blk_depth] = t0
                        a0 = mem64[stack + frame.cspan_start]
                        if a0 ~= 0 then
                            t1 = mem64[stack + frame.cspan_depth]
                            if t0 == t1 then
                                a1 := a0
                                a0 = mem64[stack + frame.scan_out]
                                a2 := s_cur
                                a3 = mem64[stack + frame.cspan_flags]
                                invoke push_contract_span
                                t0 = 0
                                mem64[stack + frame.cspan_start] = t0
                                t0 = mem64[stack + frame.blk_depth]
                            end
                        end
                        if t0 == 0 then
                            mem64[stack + frame.in_region] = t0
                        end
                    else
                        t0 = mem64[stack + frame.cond_sp]
                        if t0 ~= 0 then
                            t0 -= 1
                            mem64[stack + frame.cond_sp] = t0
                        end
                    end
                    goto .line_loop
                end
            end
            t0 = mem64[stack + frame.blk_depth]
            if t0 == 0 then
                goto .try_asm_cond
            elseif t0 == 1 then
                t1 = mem64[stack + frame.in_region]
                if t1 ~= 0 then
                .try_asm_cond:
                    // Ignore labels like `else:` (immediately followed by ':')
                    t1 = 0
                    if s_p <u s_lend then
                        t0 = mem8[s_p]
                        if t0 == ':' then
                            t1 = 1
                        end
                    end
                    if t1 == 0 then
                        a0 = mem64[stack + frame.wstart]
                        a1 = mem64[stack + frame.wlen]
                        a2 := s_p
                        a3 := s_lend
                        addr_stack @a4, frame.cond_stk
                        addr_stack @a5, frame.cond_sp
                        invoke step_asm_cond
                        if r0 ~= 0 then
                            goto .line_loop
                        end
                    end
                end
            end
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            a2 = mem64[stack + frame.blk_depth]
            invoke is_asm_blk_open
            if r0 ~= 0 then
                // Ignore labels like `do:` (immediately followed by ':')
                if s_p <u s_lend then
                    t0 = mem8[s_p]
                    if t0 == ':' then
                        goto .chk_skip_blk
                    end
                end
                t0 = mem64[stack + frame.blk_depth]
                if t0 == 0 then
                    a1 = mem64[stack + frame.wlen]
                    if a1 == 6 then
                        a0 = mem64[stack + frame.wstart]
                        addr.near @a2, s_region_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t1 = 1
                            mem64[stack + frame.in_region] = t1
                            t1 = mem64[stack + frame.cond_sp]
                            mem64[stack + frame.reg_cond_base] = t1
                            goto .inc_blk_depth
                        end
                    end
                    goto .chk_cspan_open
                elseif t0 == 1 then
                    t1 = mem64[stack + frame.in_region]
                    if t1 ~= 0 then
                    .chk_cspan_open:
                        t0 = mem64[stack + frame.cspan_start]
                        if t0 == 0 then
                            a1 = mem64[stack + frame.wlen]
                            if a1 == 8 then
                                a0 = mem64[stack + frame.wstart]
                                addr.near @a2, s_contract_kw
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    a3 = 0
                                    goto .start_cspan
                                end
                            elseif a1 == 10 then
                                a0 = mem64[stack + frame.wstart]
                                addr.near @a2, s_dll_import_kw
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    a3 = 2
                                .start_cspan:
                                    t0 = mem64[stack + frame.cond_sp]
                                    if t0 ~= 0 then
                                        t0 -= 1
                                        addr_stack @t1, frame.cond_stk
                                        t0 = mem8[t1 + t0]
                                        t1 := t0
                                        t1 &= 64
                                        if t1 ~= 0 then
                                            a3 |= 4
                                        end
                                        t0 &= 1
                                    else
                                        t0 = 1
                                    end
                                    t1 = mem64[state + defs.State.target_abi]
                                    if t1 == defs.ABI_SYSV_X64 then
                                        a3 |= 4
                                    elseif t1 == defs.ABI_WIN64_X64 then
                                        a3 |= 4
                                    elseif t1 == defs.ABI_DARWIN_X64 then
                                        a3 |= 4
                                    end
                                    if t0 ~= 0 then
                                        goto .rec_cspan
                                    elseif t1 == defs.ABI_PORTABLE then
                                    .rec_cspan:
                                        a3 |= t0
                                        t0 = mem64[stack + frame.line_p]
                                        mem64[stack + frame.cspan_start] = t0
                                        mem64[stack + frame.cspan_flags] = a3
                                        t0 = mem64[stack + frame.blk_depth]
                                        mem64[stack + frame.cspan_depth] = t0
                                    end
                                end
                            end
                        end
                    end
                end
            .inc_blk_depth:
                t0 = mem64[stack + frame.blk_depth]
                t0 += 1
                mem64[stack + frame.blk_depth] = t0
                goto .line_loop
            end
        .chk_skip_blk:
            // Skip inactive `if_abi`/`if_arch`/`if_gpu` branches (still track `struct ... end` nesting at blk_depth == 0!)
            // Under ABI_PORTABLE, probe inactive `if_abi` branches for `import` + `alias` so cross-OS facade clobbers union cleanly.
            t0 = 0
            mem64[stack + frame.probe_abi] = t0
            t0 = mem64[stack + frame.cond_sp]
            if t0 ~= 0 then
                t0 -= 1
                addr_stack @t1, frame.cond_stk
                t1 = mem8[t1 + t0]
                t0 := t1
                t0 &= 1
                if t0 == 0 then
                    t0 = mem64[stack + frame.blk_depth]
                    if t0 == 0 then
                        a0 = mem64[stack + frame.wstart]
                        a1 = mem64[stack + frame.wlen]
                        addr.near @a2, s_struct_kw
                        invoke hsys.streq_cstr
                        if r0 == 0 then
                            a0 = mem64[stack + frame.wstart]
                            a1 = mem64[stack + frame.wlen]
                            addr.near @a2, s_enum_kw
                            invoke hsys.streq_cstr
                        end
                        if r0 ~= 0 then
                            t1 = 0
                            if s_p <u s_lend then
                                t0 = mem8[s_p]
                                if t0 == ':' then
                                    t1 = 1
                                end
                            end
                            if t1 == 0 then
                                t0 = mem64[stack + frame.blk_depth]
                                t0 += 1
                                mem64[stack + frame.blk_depth] = t0
                            end
                            goto .line_loop
                        end
                        // Portable cross-ABI facade probing: parse `import` and `alias` in inactive `if_abi` branches
                        t0 = mem64[state + defs.State.target_abi]
                        if t0 == defs.ABI_PORTABLE then
                            t0 = mem64[stack + frame.cond_sp]
                            t0 -= 1
                            addr_stack @t1, frame.cond_stk
                            t1 = mem8[t1 + t0]
                            t1 >>= 3
                            t1 &= 7
                            if t1 ~= 0 then
                                mem64[stack + frame.probe_abi] = t1
                                a0 = mem64[stack + frame.wstart]
                                a1 = mem64[stack + frame.wlen]
                                addr.near @a2, s_import_kw
                                invoke hsys.streq_cstr
                                if r0 == 0 then
                                    a0 = mem64[stack + frame.wstart]
                                    a1 = mem64[stack + frame.wlen]
                                    addr.near @a2, s_include_kw
                                    invoke hsys.streq_cstr
                                end
                                if r0 ~= 0 then
                                    goto .parse_import
                                end
                                a0 = mem64[stack + frame.wstart]
                                a1 = mem64[stack + frame.wlen]
                                addr.near @a2, s_alias_kw
                                invoke hsys.streq_cstr
                                if r0 ~= 0 then
                                    goto .parse_alias
                                end
                            end
                        end
                    end
                    goto .line_loop
                end
            end

            // Active branch: record plain top-level/region label definitions (`name:`) as unannotated symbols
            // and allow `alias` declarations inside `region ... end` blocks (docs/abi-profiles.md §3).
            t0 = mem64[stack + frame.blk_depth]
            if t0 ~= 0 then
                if t0 == 1 then
                    t1 = mem64[stack + frame.in_region]
                    if t1 ~= 0 then
                        if s_p <u s_lend then
                            t0 = mem8[s_p]
                            if t0 == ':' then
                                a0 := s_mod
                                a1 = mem64[stack + frame.wstart]
                                a2 = mem64[stack + frame.wlen]
                                a3 = 0
                                invoke add_sub_import
                                goto .line_loop
                            end
                        end
                        a0 = mem64[stack + frame.wstart]
                        a1 = mem64[stack + frame.wlen]
                        addr.near @a2, s_alias_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            goto .parse_alias
                        end
                    end
                end
                goto .line_loop
            end

            // Active top-level label definition (`name:`)
            if s_p <u s_lend then
                t0 = mem8[s_p]
                if t0 == ':' then
                    a0 := s_mod
                    a1 = mem64[stack + frame.wstart]
                    a2 = mem64[stack + frame.wlen]
                    a3 = 0
                    invoke add_sub_import
                    goto .line_loop
                end
            end

            // Case 0: Top-level `import "<path>" as <alias>` or `include [once] "<path>" as <alias>` (#70)
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            addr.near @a2, s_import_kw
            invoke hsys.streq_cstr
            if r0 == 0 then
                a0 = mem64[stack + frame.wstart]
                a1 = mem64[stack + frame.wlen]
                addr.near @a2, s_include_kw
                invoke hsys.streq_cstr
            end
            if r0 ~= 0 then
            .parse_import:
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                // Optional `once` keyword after `include`
                t0 = mem8[s_p]
                if t0 ~= 34 then
                    a0 := t0
                    invoke is_ident_start
                    if r0 == 0 then
                        goto .line_loop
                    end
                    t1 := s_p
                    s_p += 1
                    while s_p <u s_lend do
                        a0 = mem8[s_p]
                        invoke is_ident_cont
                        if r0 == 0 then
                            break
                        end
                        s_p += 1
                    end
                    a0 := t1
                    a1 := s_p
                    a1 -= t1
                    addr.near @a2, s_once_kw
                    invoke hsys.streq_cstr
                    if r0 == 0 then
                        goto .line_loop
                    end
                    a0 := s_p
                    a1 := s_lend
                    invoke skip_ws
                    s_p := r0
                    if s_p >=u s_lend then
                        goto .line_loop
                    end
                    t0 = mem8[s_p]
                    if t0 ~= 34 then
                        goto .line_loop
                    end
                end
                // Parse quoted path `"..."`
                s_p += 1
                mem64[stack + frame.st_nptr] = s_p
                while s_p <u s_lend do
                    t0 = mem8[s_p]
                    if t0 == 34 then
                        break
                    end
                    s_p += 1
                end
                if s_p >=u s_lend then
                    goto .line_loop
                end
                t0 := s_p
                t1 = mem64[stack + frame.st_nptr]
                t0 -= t1
                mem64[stack + frame.st_nlen] = t0
                s_p += 1
                // Expect `as <alias>`
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                t0 := s_p
                t0 += 2
                if t0 >u s_lend then
                    goto .line_loop
                end
                a0 := s_p
                a1 = 2
                addr.near @a2, s_as_kw
                invoke hsys.streq_cstr
                if r0 == 0 then
                    goto .line_loop
                end
                s_p += 2
                if s_p >=u s_lend then
                    goto .line_loop
                end
                t0 = mem8[s_p]
                if t0 ~= ' ' then
                    if t0 ~= 9 then
                        goto .line_loop
                    end
                end
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    goto .line_loop
                end
                mem64[stack + frame.wstart] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.wstart]
                t0 -= t1
                mem64[stack + frame.wlen] = t0
                // Load transitive .asm module and bind alias on s_mod's private sub-import list
                // (For inactive if_abi probe branches under ABI_PORTABLE, temporarily switch State.target_abi
                // and move the new SubImport record to probe_subs so active s_mod.aux is untouched!)
                t0 = mem64[stack + frame.probe_abi]
                if t0 ~= 0 then
                    a0 := s_mod
                    invoke sema.sym_ptr
                    t1 = mem64[r0 + defs.Sym.aux]
                    mem64[stack + frame.al_sub_mod] = t1
                    t0 = mem64[stack + frame.probe_abi]
                    mem64[state + defs.State.target_abi] = t0
                    t0 = mem64[state + defs.State.shadow_probe]
                    mem64[stack + frame.sv_shadow] = t0
                    t0 = 1
                    mem64[state + defs.State.shadow_probe] = t0
                    a0 := s_mod
                    a1 = mem64[stack + frame.st_nptr]
                    a2 = mem64[stack + frame.st_nlen]
                    a3 = mem64[stack + frame.wstart]
                    a4 = mem64[stack + frame.wlen]
                    a5 = mem64[stack + frame.line]
                    invoke load_asm_sub_import
                    t0 = mem64[stack + frame.sv_shadow]
                    mem64[state + defs.State.shadow_probe] = t0
                    t0 = defs.ABI_PORTABLE
                    mem64[state + defs.State.target_abi] = t0
                    a0 := s_mod
                    invoke sema.sym_ptr
                    t0 = mem64[r0 + defs.Sym.aux]
                    t1 = mem64[stack + frame.al_sub_mod]
                    if t0 ~= t1 then
                        mem64[r0 + defs.Sym.aux] = t1
                        t1 = mem64[stack + frame.probe_subs]
                        mem64[t0 + SubImport.next] = t1
                        mem64[stack + frame.probe_subs] = t0
                    end
                else
                    a0 := s_mod
                    a1 = mem64[stack + frame.st_nptr]
                    a2 = mem64[stack + frame.st_nlen]
                    a3 = mem64[stack + frame.wstart]
                    a4 = mem64[stack + frame.wlen]
                    a5 = mem64[stack + frame.line]
                    invoke load_asm_sub_import
                end
                goto .line_loop
            end

            // Case 0b: Top-level / active-branch / region `alias <pub_name> = [<submod>.]<target_sym>` (Issue #132)
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            addr.near @a2, s_alias_kw
            invoke hsys.streq_cstr
            if r0 ~= 0 then
            .parse_alias:
                if s_p >=u s_lend then
                    goto .line_loop
                end
                t0 = mem8[s_p]
                if t0 ~= ' ' then
                    if t0 ~= 9 then
                        goto .line_loop
                    end
                end
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    goto .line_loop
                end
                mem64[stack + frame.st_nptr] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.st_nptr]
                t0 -= t1
                mem64[stack + frame.st_nlen] = t0

                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                t0 = mem8[s_p]
                if t0 ~= '=' then
                    goto .line_loop
                end
                s_p += 1
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    goto .line_loop
                end
                mem64[stack + frame.wstart] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.wstart]
                t0 -= t1
                mem64[stack + frame.wlen] = t0

                t0 = 0
                mem64[stack + frame.al_sub_ptr] = t0
                mem64[stack + frame.al_sub_len] = t0
                if s_p <u s_lend then
                    t0 = mem8[s_p]
                    if t0 == '.' then
                        t0 = mem64[stack + frame.wstart]
                        mem64[stack + frame.al_sub_ptr] = t0
                        t0 = mem64[stack + frame.wlen]
                        mem64[stack + frame.al_sub_len] = t0
                        s_p += 1
                        if s_p >=u s_lend then
                            goto .line_loop
                        end
                        a0 = mem8[s_p]
                        invoke is_ident_start
                        if r0 == 0 then
                            goto .line_loop
                        end
                        mem64[stack + frame.wstart] = s_p
                        s_p += 1
                        while s_p <u s_lend do
                            a0 = mem8[s_p]
                            invoke is_ident_cont
                            if r0 == 0 then
                                break
                            end
                            s_p += 1
                        end
                        t0 := s_p
                        t1 = mem64[stack + frame.wstart]
                        t0 -= t1
                        mem64[stack + frame.wlen] = t0
                    end
                end

                // Resolve current sub_mod at parse time so multiple if_abi branches reusing `as impl` never collide
                t0 = 0
                mem64[stack + frame.al_sub_mod] = t0
                t1 = mem64[stack + frame.probe_abi]
                if t1 ~= 0 then
                    t0 = 4
                end
                mem64[stack + frame.al_state] = t0
                a1 = mem64[stack + frame.al_sub_ptr]
                if a1 ~= 0 then
                    t1 = mem64[stack + frame.probe_abi]
                    if t1 ~= 0 then
                        t0 = mem64[stack + frame.probe_subs]
                        mem64[stack + frame.fsym] = t0
                    .find_psub:
                        t0 = mem64[stack + frame.fsym]
                        if t0 ~= 0 then
                            a0 = mem64[t0 + SubImport.ptr]
                            a1 = mem64[t0 + SubImport.len]
                            a2 = mem64[stack + frame.al_sub_ptr]
                            a3 = mem64[stack + frame.al_sub_len]
                            invoke hsys.streq_slice
                            if r0 ~= 0 then
                                t0 = mem64[stack + frame.fsym]
                                t0 = mem64[t0 + SubImport.mod]
                                mem64[stack + frame.al_sub_mod] = t0
                                goto .psub_done
                            end
                            t0 = mem64[stack + frame.fsym]
                            t0 = mem64[t0 + SubImport.next]
                            mem64[stack + frame.fsym] = t0
                            goto .find_psub
                        end
                    .psub_done:
                        t0 = mem64[stack + frame.al_sub_mod]
                        if t0 == 0 then
                            a0 := s_mod
                            a1 = mem64[stack + frame.al_sub_ptr]
                            a2 = mem64[stack + frame.al_sub_len]
                            invoke lookup_sub_import
                            mem64[stack + frame.al_sub_mod] = r0
                        end
                    else
                        a0 := s_mod
                        a1 = mem64[stack + frame.al_sub_ptr]
                        a2 = mem64[stack + frame.al_sub_len]
                        invoke lookup_sub_import
                        mem64[stack + frame.al_sub_mod] = r0
                    end
                end

                a0 = AsmAlias.SIZE
                invoke hsys.alloc
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.alias_head]
                    mem64[r0 + AsmAlias.next] = t0
                    t0 = mem64[stack + frame.st_nptr]
                    mem64[r0 + AsmAlias.pub_ptr] = t0
                    t0 = mem64[stack + frame.st_nlen]
                    mem64[r0 + AsmAlias.pub_len] = t0
                    t0 = mem64[stack + frame.al_sub_ptr]
                    mem64[r0 + AsmAlias.sub_ptr] = t0
                    t0 = mem64[stack + frame.al_sub_len]
                    mem64[r0 + AsmAlias.sub_len] = t0
                    t0 = mem64[stack + frame.wstart]
                    mem64[r0 + AsmAlias.tgt_ptr] = t0
                    t0 = mem64[stack + frame.wlen]
                    mem64[r0 + AsmAlias.tgt_len] = t0
                    t0 = mem64[stack + frame.al_state]
                    mem32[r0 + AsmAlias.state] = t0:32
                    t0 = mem64[stack + frame.line]
                    mem32[r0 + AsmAlias.line] = t0:32
                    t0 = mem64[stack + frame.al_sub_mod]
                    mem64[r0 + AsmAlias.sub_mod] = t0
                    mem64[stack + frame.alias_head] = r0
                end
                goto .line_loop
            end

            // Case 1: `struct <Name> [, layout=c]`
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            addr.near @a2, s_struct_kw
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                // Must be followed by whitespace and identifier
                if s_p >=u s_lend then
                    goto .line_loop
                end
                t0 = mem8[s_p]
                if t0 ~= ' ' then
                    if t0 ~= 9 then
                        goto .line_loop
                    end
                end
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    goto .line_loop
                end
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    goto .line_loop
                end
                mem64[stack + frame.st_nptr] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.st_nptr]
                t0 -= t1
                mem64[stack + frame.st_nlen] = t0

                // Check optional `, layout=c|abi|packed` or `, packed` (bare `struct Name` is packed in Sapphire!)
                t0 = 1
                mem64[stack + frame.is_packed] = t0
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p <u s_lend then
                    t0 = mem8[s_p]
                    if t0 ~= ',' then
                        t0 = 2
                        mem64[stack + frame.in_st] = t0
                        goto .line_loop
                    end
                    s_p += 1
                    a0 := s_p
                    a1 := s_lend
                    invoke skip_ws
                    s_p := r0
                    // Accept `, packed`
                    t0 := s_lend
                    t0 -= s_p
                    if t0 == 6 then
                        a0 := s_p
                        a1 = 6
                        addr.near @a2, s_packed_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            goto .st_layout_ok
                        end
                    end
                    // Otherwise expect `layout = c|abi|packed`
                    t0 := s_p
                    t0 += 6
                    if t0 >u s_lend then
                        t0 = 2
                        mem64[stack + frame.in_st] = t0
                        goto .line_loop
                    end
                    a0 := s_p
                    a1 = 6
                    addr.near @a2, s_layout_kw
                    invoke hsys.streq_cstr
                    if r0 == 0 then
                        t0 = 2
                        mem64[stack + frame.in_st] = t0
                        goto .line_loop
                    end
                    s_p += 6
                    a0 := s_p
                    a1 := s_lend
                    invoke skip_ws
                    s_p := r0
                    if s_p >=u s_lend then
                        t0 = 2
                        mem64[stack + frame.in_st] = t0
                        goto .line_loop
                    end
                    t0 = mem8[s_p]
                    if t0 ~= '=' then
                        t0 = 2
                        mem64[stack + frame.in_st] = t0
                        goto .line_loop
                    end
                    s_p += 1
                    a0 := s_p
                    a1 := s_lend
                    invoke skip_ws
                    s_p := r0
                    if s_p >=u s_lend then
                        t0 = 2
                        mem64[stack + frame.in_st] = t0
                        goto .line_loop
                    end
                    t0 := s_lend
                    t0 -= s_p
                    if t0 == 1 then
                        t1 = mem8[s_p]
                        if t1 == 'c' then
                            t0 = 0
                            mem64[stack + frame.is_packed] = t0
                            goto .st_layout_ok
                        end
                    elseif t0 == 3 then
                        a0 := s_p
                        a1 = 3
                        addr.near @a2, s_abi_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t0 = 0
                            mem64[stack + frame.is_packed] = t0
                            goto .st_layout_ok
                        end
                    elseif t0 == 6 then
                        a0 := s_p
                        a1 = 6
                        addr.near @a2, s_packed_kw
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            goto .st_layout_ok
                        end
                    end
                    t0 = 2
                    mem64[stack + frame.in_st] = t0
                    goto .line_loop
                end
            .st_layout_ok:

                // Check if struct name already registered in this module
                a0 := s_mod
                a1 = mem64[stack + frame.st_nptr]
                a2 = mem64[stack + frame.st_nlen]
                invoke lookup_mod_member
                if r0 ~= 0 then
                    t0 = 2
                    mem64[stack + frame.in_st] = t0
                    goto .line_loop
                end

                // Pre-allocate TY_STRUCT and SYMK_STRUCT immediately so self-referential `*Node` fields resolve
                a0 = defs.TY_STRUCT
                a1 = 0
                a2 = 1
                a3 = mem64[stack + frame.line]
                invoke sema.alloc_type
                mem64[stack + frame.stid] = r0

                a0 = defs.SYMK_STRUCT
                movi @a1, INTEROP_SCOPE_CLOSED
                a2 = mem64[stack + frame.st_nptr]
                a3 = mem64[stack + frame.st_nlen]
                a4 = mem64[stack + frame.line]
                invoke sema.alloc_sym
                mem64[stack + frame.cur_st_sym] = r0
                if r0 ~= 0 then
                    t1 = mem64[stack + frame.stid]
                    if t1 ~= 0 then
                        a0 := t1
                        invoke sema.type_ptr
                        t0 = mem64[stack + frame.cur_st_sym]
                        mem32[r0 + defs.TypeDesc.sym_id] = t0:32
                        t0 = mem64[stack + frame.st_nptr]
                        mem64[r0 + defs.TypeDesc.name_ptr] = t0

                        a0 = mem64[stack + frame.cur_st_sym]
                        invoke sema.sym_ptr
                        t0 = mem64[stack + frame.stid]
                        mem32[r0 + defs.Sym.type_id] = t0:32
                        mem32[r0 + defs.Sym.slot] = s_mod:32
                        t0 = mem64[stack + frame.is_packed]
                        if t0 ~= 0 then
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_PACKED
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                        s_p := r0

                        a0 := s_mod
                        invoke sema.sym_ptr
                        t0 = mem64[r0 + defs.Sym.val]
                        mem64[stack + frame.prev_mod_head] = t0
                        mem32[s_p + defs.Sym.next_field] = t0:32
                        t1 = mem64[stack + frame.cur_st_sym]
                        mem64[r0 + defs.Sym.val] = t1
                    end
                end

                t0 = 1
                mem64[stack + frame.in_st] = t0
                mem64[stack + frame.maxal] = t0
                t0 = 0
                mem64[stack + frame.st_bad] = t0
                mem64[stack + frame.off] = t0
                mem64[stack + frame.fcnt] = t0
                mem64[stack + frame.fhead] = t0
                mem64[stack + frame.ftail] = t0
                goto .line_loop
            end

            // Case 1a: `enum <Name>` (native Sapphire scoped integer constants)
            a0 = mem64[stack + frame.wstart]
            a1 = mem64[stack + frame.wlen]
            addr.near @a2, s_enum_kw
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                // Inside `// hydro: enum <Name>: <T>`: enter native enum block (verbatim variant names)
                t0 = mem64[stack + frame.in_enum]
                if t0 == 1 then
                    t0 = 1
                    mem64[stack + frame.en_native] = t0
                    goto .line_loop
                end
                // Must be followed by whitespace and identifier, with no trailing tokens
                if s_p >=u s_lend then
                    goto .line_loop
                end
                t0 = mem8[s_p]
                if t0 ~= ' ' then
                    if t0 ~= 9 then
                        goto .line_loop
                    end
                end
                a0 := s_p
                a1 := s_lend
                invoke skip_ws
                s_p := r0
                if s_p >=u s_lend then
                    t0 = 3
                    mem64[stack + frame.in_enum] = t0
                    goto .line_loop
                end
                a0 = mem8[s_p]
                invoke is_ident_start
                if r0 == 0 then
                    t0 = 3
                    mem64[stack + frame.in_enum] = t0
                    goto .line_loop
                end
                mem64[stack + frame.en_nptr] = s_p
                s_p += 1
                while s_p <u s_lend do
                    a0 = mem8[s_p]
                    invoke is_ident_cont
                    if r0 == 0 then
                        break
                    end
                    s_p += 1
                end
                t0 := s_p
                t1 = mem64[stack + frame.en_nptr]
                t0 -= t1
                mem64[stack + frame.en_nlen] = t0

                // Trailing ws was already trimmed; skip body if extra tokens appear after `<Name>`
                if s_p <u s_lend then
                    t0 = 3
                    mem64[stack + frame.in_enum] = t0
                    goto .line_loop
                end

                // If `<Name>` already exists on `s_mod`, skip body cleanly without duplicating
                a0 := s_mod
                a1 = mem64[stack + frame.en_nptr]
                a2 = mem64[stack + frame.en_nlen]
                invoke lookup_mod_member
                if r0 ~= 0 then
                    t0 = 3
                    mem64[stack + frame.in_enum] = t0
                    goto .line_loop
                end

                // Allocate SYMK_NAMESPACE `<Name>` on `s_mod.val`
                a0 = defs.SYMK_NAMESPACE
                movi @a1, INTEROP_SCOPE_CLOSED
                a2 = mem64[stack + frame.en_nptr]
                a3 = mem64[stack + frame.en_nlen]
                a4 = mem64[stack + frame.line]
                invoke sema.alloc_sym
                mem64[stack + frame.en_sym] = r0
                if r0 == 0 then
                    t0 = 3
                    mem64[stack + frame.in_enum] = t0
                    goto .line_loop
                end
                a0 := r0
                invoke sema.sym_ptr
                mem32[r0 + defs.Sym.slot] = s_mod:32
                t0 = 0
                mem64[r0 + defs.Sym.val] = t0
                s_p := r0

                a0 := s_mod
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem64[stack + frame.prev_mod_head] = t0
                mem32[s_p + defs.Sym.next_field] = t0:32
                t1 = mem64[stack + frame.en_sym]
                mem64[r0 + defs.Sym.val] = t1

                t0 = 0
                mem64[stack + frame.en_next] = t0
                mem64[stack + frame.en_next_hi] = t0
                mem64[stack + frame.en_cnt] = t0
                t0 = 2
                mem64[stack + frame.in_enum] = t0
                goto .line_loop
            end

            // Case 1b: Top-level `module_version M, m, p` (fused from Pass 5)
            t0 = mem64[stack + frame.wlen]
            if t0 == 14 then
                a0 = mem64[stack + frame.scan_out]
                if a0 ~= 0 then
                    t1 = mem64[a0 + ScanOut.mod_ver]
                    if t1 == 0 then
                        a0 = mem64[stack + frame.wstart]
                        addr.near @a1, s_mod_ver_kw
                        t1 = 0
                        while t1 <u 14 do
                            t0 = mem8[a0 + t1]
                            if t0 >=u 'A' then
                                if t0 <=u 'Z' then
                                    t0 += 32
                                end
                            end
                            a2 = mem8[a1 + t1]
                            if t0 ~= a2 then
                                break
                            end
                            t1 += 1
                        end
                        if t1 == 14 then
                            if s_p <u s_lend then
                                t0 = mem8[s_p]
                                if t0 == ' ' then
                                    goto .mv_parse
                                elseif t0 == 9 then
                                .mv_parse:
                                    s_p += 1
                                    t0 = 1
                                    t0 <<= 48
                                    mem64[stack + frame.mv_acc] = t0
                                    t0 = 0
                                    mem64[stack + frame.mv_pi] = t0
                                .mv_loop:
                                    t0 = mem64[stack + frame.mv_pi]
                                    if t0 >=u 3 then
                                        t0 = mem64[stack + frame.scan_out]
                                        t1 = mem64[stack + frame.mv_acc]
                                        mem64[t0 + ScanOut.mod_ver] = t1
                                        goto .line_loop
                                    end
                                    a0 := s_p
                                    a1 := s_lend
                                    invoke skip_ws
                                    s_p := r0
                                    t0 = mem64[stack + frame.mv_pi]
                                    if t0 >u 0 then
                                        if s_p >=u s_lend then
                                            goto .line_loop
                                        end
                                        t0 = mem8[s_p]
                                        if t0 ~= ',' then
                                            goto .line_loop
                                        end
                                        s_p += 1
                                        a0 := s_p
                                        a1 := s_lend
                                        invoke skip_ws
                                        s_p := r0
                                    end
                                    mem64[stack + frame.mv_ds] = s_p
                                    while s_p <u s_lend do
                                        t0 = mem8[s_p]
                                        if t0 <u '0' then
                                            break
                                        end
                                        if t0 >u '9' then
                                            break
                                        end
                                        s_p += 1
                                    end
                                    a0 = mem64[stack + frame.mv_ds]
                                    a1 := s_p
                                    a1 -= a0
                                    invoke parser.parse_u16_dec
                                    if r1 == 0 then
                                        goto .line_loop
                                    end
                                    t0 = mem64[stack + frame.mv_pi]
                                    if t0 == 0 then
                                        r0 <<= 32
                                    elseif t0 == 1 then
                                        r0 <<= 16
                                    end
                                    t1 = mem64[stack + frame.mv_acc]
                                    t1 |= r0
                                    mem64[stack + frame.mv_acc] = t1
                                    t0 += 1
                                    mem64[stack + frame.mv_pi] = t0
                                    goto .mv_loop
                                end
                            end
                        end
                    end
                end
            end

            // Case 2: Top-level constant `<IDENT> = <int_or_const>`
            a0 := s_p
            a1 := s_lend
            invoke skip_ws
            s_p := r0
            if s_p >=u s_lend then
                goto .line_loop
            end
            t0 = mem8[s_p]
            if t0 ~= '=' then
                goto .line_loop
            end
            t0 := s_p
            t0 += 1
            if t0 <u s_lend then
                t1 = mem8[t0]
                if t1 == '=' then
                    goto .line_loop
                end
            end
            s_p += 1
            a0 := s_p
            a1 := s_lend
            a2 = mem64[stack + frame.ctbl]
            addr_stack @a3, frame.const_hi
            invoke parse_asm_int128
            if r1 ~= 0 then
                mem64[stack + frame.ftid] = r0  // save parsed constant lo value
                // If inside `// hydro: enum <Name>: <T>`, register variant as SYMK_ENUM_VAR:
                // - inside native `enum <Name> ... end` (en_native == 1): keep variant name verbatim, skip flat ctbl
                // - outside native `enum` (en_native == 0): legacy `<Name>__<Variant>` prefix stripping + flat ctbl
                t0 = mem64[stack + frame.in_enum]
                if t0 == 1 then
                    t0 = mem64[stack + frame.en_native]
                    if t0 ~= 0 then
                        a2 = mem64[stack + frame.wstart]
                        a3 = mem64[stack + frame.wlen]
                        t0 = 1
                        mem64[stack + frame.en_cnt] = t0
                        goto .en_reg_var
                    end
                    t0 = mem64[stack + frame.en_nlen]
                    t1 = mem64[stack + frame.wlen]
                    a0 := t0
                    a0 += 2
                    if t1 >u a0 then
                        a0 = mem64[stack + frame.wstart]
                        a1 := t0
                        a2 = mem64[stack + frame.en_nptr]
                        a3 := t0
                        invoke hsys.streq_slice
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.wstart]
                            t1 = mem64[stack + frame.en_nlen]
                            t0 += t1
                            a0 = mem8[t0]
                            if a0 == '_' then
                                a0 = mem8[t0 + 1]
                                if a0 == '_' then
                                    a2 := t0
                                    a2 += 2
                                    a3 = mem64[stack + frame.wlen]
                                    a3 -= t1
                                    a3 -= 2
                                    t0 = 0
                                    mem64[stack + frame.en_cnt] = t0
                                    goto .en_reg_var
                                end
                            end
                        end
                    end
                    goto .en_after_var
                .en_reg_var:
                    a0 = defs.SYMK_ENUM_VAR
                    movi @a1, INTEROP_SCOPE_CLOSED
                    a4 = mem64[stack + frame.line]
                    invoke sema.alloc_sym
                    mem64[stack + frame.fsym] = r0
                    if r0 ~= 0 then
                        a0 := r0
                        invoke sema.sym_ptr
                        t0 = mem64[stack + frame.en_tid]
                        mem32[r0 + defs.Sym.type_id] = t0:32
                        t0 = mem64[stack + frame.ftid]
                        mem64[r0 + defs.Sym.val] = t0
                        t0 = mem64[stack + frame.en_vhead]
                        if t0 == 0 then
                            t1 = mem64[stack + frame.fsym]
                            mem64[stack + frame.en_vhead] = t1
                            mem64[stack + frame.en_vtail] = t1
                        else
                            a0 = mem64[stack + frame.en_vtail]
                            invoke sema.sym_ptr
                            t1 = mem64[stack + frame.fsym]
                            mem32[r0 + defs.Sym.next_field] = t1:32
                            mem64[stack + frame.en_vtail] = t1
                        end
                    end
                    t0 = mem64[stack + frame.en_cnt]
                    if t0 ~= 0 then
                        goto .line_loop
                    end
                .en_after_var:
                end
                // Insert full 128-bit (lo, hi) into growable hashed constant table (returns 1 iff newly inserted)
                a0 = mem64[stack + frame.ctbl]
                a1 = mem64[stack + frame.wstart]
                a2 = mem64[stack + frame.wlen]
                a3 = mem64[stack + frame.ftid]
                a4 = mem64[stack + frame.const_hi]
                invoke insert_asm_const
                // Register as SYMK_CONST member on mod_sym.val only when newly inserted (O(1) dedup via ctbl!)
                if r0 ~= 0 then
                    a0 = defs.SYMK_CONST
                    movi @a1, INTEROP_SCOPE_CLOSED
                    a2 = mem64[stack + frame.wstart]
                    a3 = mem64[stack + frame.wlen]
                    a4 = mem64[stack + frame.line]
                    invoke sema.alloc_sym
                    mem64[stack + frame.fsym] = r0
                    if r0 ~= 0 then
                        a0 := r0
                        invoke sema.sym_ptr
                        t0 = defs.TY_ID_UNTYPED_INT
                        mem32[r0 + defs.Sym.type_id] = t0:32
                        mem32[r0 + defs.Sym.slot] = s_mod:32
                        t0 = mem64[stack + frame.ftid]
                        mem64[r0 + defs.Sym.val] = t0
                        s_p := r0
                        a0 := s_mod
                        invoke sema.sym_ptr
                        t0 = mem64[r0 + defs.Sym.val]
                        mem32[s_p + defs.Sym.next_field] = t0:32
                        t1 = mem64[stack + frame.fsym]
                        mem64[r0 + defs.Sym.val] = t1
                    end
                end
            end
            goto .line_loop
        .ret:
            a1 = mem64[stack + frame.cspan_start]
            if a1 ~= 0 then
                a0 = mem64[stack + frame.scan_out]
                a2 := s_end
                a3 = mem64[stack + frame.cspan_flags]
                invoke push_contract_span
            end
            r0 = mem64[stack + frame.alias_head]
            t0 = mem64[stack + frame.scan_out]
            if t0 ~= 0 then
                mem64[t0 + ScanOut.alias_head] = r0
            end
        end
        ret
    end

// ---- Direct .hydro Module Imports (Issue #65) ----

MOD_CACHE_INIT = 64
IMPORT_BUCKETS_INIT = 64
IMPORT_SCOPES_INIT = 8

// collect_hydro_exports(head_id: arg0, mod_sym_id: arg1, import_line: arg2)
// Walks parsed & interface-checked .hydro AST declarations, extracting ONLY `export`-marked
// symbols onto mod_sym_id.val while filtering private methods off exported structs/enums.
// _mangle_ns_sym(sym_ptr: arg0)
// If sym_ptr.slot refers to a SYMK_NAMESPACE, allocate `<ns>__<name>` in arena and update name_ptr/name_len.
align 4
_mangle_ns_sym:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_sym @ abi.s0, s_ns @ abi.s1, s_buf @ abi.s2, s_nlen @ abi.s3, s_ilen @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_sym := a0
			a0:32 = mem32[s_sym + defs.Sym.slot]
			if a0 == 0 then
				goto .ret
			end
			invoke sema.sym_ptr
			s_ns := r0
			t0:32 = mem32[s_ns + defs.Sym.kind]
			if t0 ~= defs.SYMK_NAMESPACE then
				goto .ret
			end
			s_nlen = mem64[s_ns + defs.Sym.name_len]
			s_ilen = mem64[s_sym + defs.Sym.name_len]
			a0 := s_nlen
			a0 += 2
			a0 += s_ilen
			invoke hsys.alloc
			s_buf := r0
			if s_buf == 0 then
				goto .ret
			end
			a0 = mem64[s_ns + defs.Sym.name_ptr]
			t0 = 0
			while t0 <u s_nlen do
				t1 = mem8[a0 + t0]
				mem8[s_buf + t0] = t1
				t0 += 1
			end
			t1 = '_'
			mem8[s_buf + s_nlen] = t1
			t0 := s_nlen
			t0 += 1
			mem8[s_buf + t0] = t1
			t0 += 1
			a0 = mem64[s_sym + defs.Sym.name_ptr]
			a1 = 0
			while a1 <u s_ilen do
				t1 = mem8[a0 + a1]
				mem8[s_buf + t0] = t1
				t0 += 1
				a1 += 1
			end
			mem64[s_sym + defs.Sym.name_ptr] = s_buf
			mem64[s_sym + defs.Sym.name_len] = t0
		.ret:
		end
		ret
	end

collect_hydro_exports:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_mod @ abi.s1, s_line @ abi.s2, s_np @ abi.s3, s_sym @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mcur: u64, mhead: u64, sym_id: u64, prefix: ptr), align 16
            s_cur := a0
            s_mod := a1
            s_line := a2
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_np := r0
            t0:32 = mem32[s_np + defs.AstNode.kind]
            if t0 == defs.NK_REGION_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_mod
                a2 := s_line
                invoke collect_hydro_exports
                goto .next
            elseif t0 == defs.NK_NAMESPACE then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_mod
                a2 := s_line
                invoke collect_hydro_exports
                goto .next
            elseif t0 == defs.NK_CONST_IF then
                t1 = mem64[s_np + defs.AstNode.val]
                if t1 == 1 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_mod
                    a2 := s_line
                    invoke collect_hydro_exports
                elseif t1 == 2 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    a1 := s_mod
                    a2 := s_line
                    invoke collect_hydro_exports
                end
                goto .next
            end

			t1:32 = mem32[s_np + defs.AstNode.flags]
			t1 &= defs.NFLG_EXPORT
			if t1 == 0 then
				if t0 == defs.NK_FUNC_DECL then
					t1:32 = mem32[s_np + defs.AstNode.flags]
					movi @a0, defs.NFLG_METHOD | defs.NFLG_EXTERN_C | defs.NFLG_EXTERN_ASM
					t1 &= a0
					if t1 == 0 then
						a0:32 = mem32[s_np + defs.AstNode.d]
						if a0 ~= 0 then
							invoke sema.sym_ptr
							s_sym := r0
							a0 := s_sym
							invoke _mangle_ns_sym
							mem32[s_sym + defs.Sym.slot] = s_mod:32
							a0 := s_mod
							a1 = mem64[s_sym + defs.Sym.name_ptr]
							a2 = mem64[s_sym + defs.Sym.name_len]
							a3:32 = mem32[s_np + defs.AstNode.line]
							a4 = mem64[state + defs.State.src_path]
							invoke interop_reexp.record_priv_sym
						end
					end
				elseif t0 == defs.NK_STRUCT_DECL then
					goto .rec_priv_decl
				elseif t0 == defs.NK_ENUM_DECL then
					goto .rec_priv_decl
				elseif t0 == defs.NK_CONST_DECL then
					goto .rec_priv_decl
				elseif t0 == defs.NK_TYPE_ALIAS then
				.rec_priv_decl:
					a0 := s_mod
					a1 = mem64[s_np + defs.AstNode.ptr]
					a2 = mem64[s_np + defs.AstNode.len]
					a3:32 = mem32[s_np + defs.AstNode.line]
					a4 = mem64[state + defs.State.src_path]
					invoke interop_reexp.record_priv_sym
				elseif t0 == defs.NK_IMPORT_DECL then
					a0:32 = mem32[s_np + defs.AstNode.a]
					if a0 ~= 0 then
						invoke parser.node_ptr
						a1 = mem64[r0 + defs.AstNode.ptr]
						a2 = mem64[r0 + defs.AstNode.len]
						a0 := s_mod
						a3:32 = mem32[s_np + defs.AstNode.line]
						a4 = mem64[state + defs.State.src_path]
						invoke interop_reexp.record_priv_sym
						a3:32 = mem32[s_np + defs.AstNode.d]
						if a3 ~= 0 then
							a0:32 = mem32[s_np + defs.AstNode.a]
							invoke parser.node_ptr
							a1 = mem64[r0 + defs.AstNode.ptr]
							a2 = mem64[r0 + defs.AstNode.len]
							a0 := s_mod
							a3:32 = mem32[s_np + defs.AstNode.d]
							invoke add_sub_import
						end
					end
				end
				goto .next
			end

            if t0 == defs.NK_IMPORT_DECL then
                t1:32 = mem32[s_np + defs.AstNode.op]
                if t1 == 1 then
                    // export from "<path>" { Name1, Name2, ... }
                    t0:32 = mem32[s_np + defs.AstNode.b]
                    mem64[stack + frame.mcur] = t0
                .ef_exp_loop:
                    t0 = mem64[stack + frame.mcur]
                    if t0 == 0 then
                        goto .next
                    end
                    a0 := t0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.mcur] = t1
                    a0:32 = mem32[r0 + defs.AstNode.d]
                    if a0 ~= 0 then
                        a1 := s_mod
                        a2 := s_mod
                        a3 = 0
                        a4 = 0
                        a5 := s_line
                        a5 <<= 8
                        a5 |= 2
                        invoke interop_reexp.clone_one_sym
                    end
                    goto .ef_exp_loop
                end
                // export import "<path>" as <alias>: expose nested SYMK_MODULE member on s_mod
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 == 0 then
                    goto .next
                end
                mem64[stack + frame.mcur] = a0
                invoke sema.sym_ptr
                s_sym := r0
                a0 = defs.SYMK_MODULE
                movi @a1, INTEROP_SCOPE_CLOSED
                a2 = mem64[s_sym + defs.Sym.name_ptr]
                a3 = mem64[s_sym + defs.Sym.name_len]
                a4 := s_line
                invoke sema.alloc_sym
                mem64[stack + frame.sym_id] = r0
                if r0 ~= 0 then
                    a0 := r0
                    invoke sema.sym_ptr
                    mem32[r0 + defs.Sym.slot] = s_mod:32
                    t0 = defs.SFLG_EXPORT
                    mem32[r0 + defs.Sym.flags] = t0:32
                    t0 = 0
                    mem64[r0 + defs.Sym.val] = t0
                    // Prepend nested SYMK_MODULE onto s_mod.val
                    a0 := s_mod
                    invoke sema.sym_ptr
                    t0 = mem64[r0 + defs.Sym.val]
                    mem64[stack + frame.mhead] = t0
                    a0 = mem64[stack + frame.sym_id]
                    invoke sema.sym_ptr
                    t0 = mem64[stack + frame.mhead]
                    mem32[r0 + defs.Sym.next_field] = t0:32
                    a0 := s_mod
                    invoke sema.sym_ptr
                    t1 = mem64[stack + frame.sym_id]
                    mem64[r0 + defs.Sym.val] = t1

                    // Build prefix "<alias>__" and clone all members of imported module into nested SYMK_MODULE
					a0 = mem64[s_sym + defs.Sym.name_len]
					a0 += 2
					invoke hsys.alloc
					mem64[stack + frame.prefix] = r0
					a0 := r0
					a1 = mem64[s_sym + defs.Sym.name_ptr]
					a2 = mem64[s_sym + defs.Sym.name_len]
					invoke copy_bytes
					t0 = '_'
					mem8[r0] = t0
					mem8[r0 + 1] = t0
					a4 = mem64[s_sym + defs.Sym.name_len]
					a4 += 2
                    a0 = mem64[stack + frame.mcur]
                    a1 := s_mod
                    a2 = mem64[stack + frame.sym_id]
					a3 = mem64[stack + frame.prefix]
                    a5 := s_line
                    a5 <<= 8
                    a5 |= 2
                    invoke interop_reexp.clone_mod_tree
                end
                goto .next
            end

            if t0 == defs.NK_STRUCT_DECL then
                goto .exp_type
            elseif t0 == defs.NK_ENUM_DECL then
            .exp_type:
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 == 0 then
                    goto .next
                end
                mem64[stack + frame.sym_id] = a0
                invoke sema.sym_ptr
                s_sym := r0
                movi @t0, INTEROP_SCOPE_CLOSED
                mem32[s_sym + defs.Sym.scope] = t0:32
                a0 := s_sym
                invoke _mangle_ns_sym
                mem32[s_sym + defs.Sym.slot] = s_mod:32
                // Filter method list on s_sym.val to keep ONLY SFLG_EXPORT methods
                t0 = mem64[s_sym + defs.Sym.val]
                mem64[stack + frame.mcur] = t0
                t0 = 0
                mem64[stack + frame.mhead] = t0
            .m_loop:
                t0 = mem64[stack + frame.mcur]
                if t0 == 0 then
                    goto .m_done
                end
                a2 := t0
                a0 := t0
                invoke sema.sym_ptr
                t1:32 = mem32[r0 + defs.Sym.next_field]
                mem64[stack + frame.mcur] = t1
                t1:32 = mem32[r0 + defs.Sym.flags]
                a1 := t1
                a1 &= defs.SFLG_EXPORT
                if a1 ~= 0 then
                    t1 |= defs.SFLG_EXTERN_ASM
                    t1 |= defs.SFLG_WIDE_CLOBBERS
                    mem32[r0 + defs.Sym.flags] = t1:32
                    a0 = mem64[state + defs.State.root_node]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.flags]
                        t0 &= defs.NFLG_USES_FP
                        if t0 ~= 0 then
                            a0 := a2
                            invoke sema.sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_FP_CLOBBERS
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                    a0 = mem64[state + defs.State.pin_head]
                    if a0 ~= 0 then
                        a0 := a2
                        invoke sema.sym_ptr
                        t1:32 = mem32[r0 + defs.Sym.flags]
                        t1 |= defs.SFLG_PIN_READ
                        t1 |= defs.SFLG_PIN_WRITE
                        mem32[r0 + defs.Sym.flags] = t1:32
                    end
                    a0 := a2
                    invoke sema.sym_ptr
                    t1 = mem64[stack + frame.mhead]
                    mem32[r0 + defs.Sym.next_field] = t1:32
                    mem64[stack + frame.mhead] = a2
                end
                goto .m_loop
            .m_done:
                t0 = mem64[stack + frame.mhead]
                mem64[s_sym + defs.Sym.val] = t0
                // Prepend s_sym onto mod_sym.val
                a0 := s_mod
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem32[s_sym + defs.Sym.next_field] = t0:32
                t1 = mem64[stack + frame.sym_id]
                mem64[r0 + defs.Sym.val] = t1
            elseif t0 == defs.NK_CONST_DECL then
                goto .exp_plain
            elseif t0 == defs.NK_SHADER_DECL then
                goto .exp_plain
            elseif t0 == defs.NK_TYPE_ALIAS then
            .exp_plain:
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 == 0 then
                    goto .next
                end
                mem64[stack + frame.sym_id] = a0
                invoke sema.sym_ptr
                s_sym := r0
                movi @t0, INTEROP_SCOPE_CLOSED
                mem32[s_sym + defs.Sym.scope] = t0:32
                a0 := s_sym
                invoke _mangle_ns_sym
                mem32[s_sym + defs.Sym.slot] = s_mod:32
                a0 := s_mod
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem32[s_sym + defs.Sym.next_field] = t0:32
                t1 = mem64[stack + frame.sym_id]
                mem64[r0 + defs.Sym.val] = t1
            elseif t0 == defs.NK_FUNC_DECL then
                t1:32 = mem32[s_np + defs.AstNode.flags]
                t1 &= defs.NFLG_METHOD
                if t1 ~= 0 then
                    goto .next          // methods already attached to owner struct/enum
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 == 0 then
                    goto .next
                end
                mem64[stack + frame.sym_id] = a0
                invoke sema.sym_ptr
                s_sym := r0
                t0 = defs.SYMK_IMPORT_FUNC
                mem32[s_sym + defs.Sym.kind] = t0:32
                movi @t0, INTEROP_SCOPE_CLOSED
                mem32[s_sym + defs.Sym.scope] = t0:32
                a0 := s_sym
                invoke _mangle_ns_sym
                mem32[s_sym + defs.Sym.slot] = s_mod:32
                t0:32 = mem32[s_sym + defs.Sym.flags]
                t0 |= defs.SFLG_EXTERN_ASM
                t0 |= defs.SFLG_WIDE_CLOBBERS
                mem32[s_sym + defs.Sym.flags] = t0:32
                a0 = mem64[state + defs.State.root_node]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.flags]
                    t0 &= defs.NFLG_USES_FP
                    if t0 ~= 0 then
                        t0:32 = mem32[s_sym + defs.Sym.flags]
                        t0 |= defs.SFLG_FP_CLOBBERS
                        mem32[s_sym + defs.Sym.flags] = t0:32
                    end
                end
                a0 = mem64[state + defs.State.pin_head]
                if a0 ~= 0 then
                    t0:32 = mem32[s_sym + defs.Sym.flags]
                    t0 |= defs.SFLG_PIN_READ
                    t0 |= defs.SFLG_PIN_WRITE
                    mem32[s_sym + defs.Sym.flags] = t0:32
                end
                a0 := s_mod
                invoke sema.sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem32[s_sym + defs.Sym.next_field] = t0:32
                t1 = mem64[stack + frame.sym_id]
                mem64[r0 + defs.Sym.val] = t1
            end

        .next:
            s_cur:32 = mem32[s_np + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

// clone_cached_members(src_mod: arg0, dst_mod: arg1, is_root: arg2, import_line: arg3)
// Clones lightweight Sym headers (including nested SYMK_MODULE trees) onto dst_mod.val sharing identical canonical TypeDesc IDs.
clone_cached_members:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let s_src @ abi.s0, s_dst @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_src := a0
			s_dst := a1
			a5 := a3
			a5 <<= 8
			if a2 ~= 0 then
				a5 |= 1
			end
			a0 := s_src
			a1 := s_dst
			a2 := s_dst
			a3 = 0
			a4 = 0
			invoke interop_reexp.clone_mod_tree
			a0 := s_src
			a1 := s_dst
			invoke interop_reexp.clone_priv_syms
		end
		ret
	end

// settle_digests() — hashes every import digest still pending in State.mod_cache.
// Call before reading SourceDigest.content; a source is hashed at most once.
align 4
settle_digests:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
		let entry @ abi.s0, left @ abi.s1, digest @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			entry = mem64[state + defs.State.mod_cache]
			left = mem64[state + defs.State.mod_cache_cnt]
			while left ~= 0 do
				digest = mem64[entry + defs.ModCacheEntry.hash_ptr]
				if digest ~= 0 then
					a0 = mem64[digest + defs.SourceDigest.source_ptr]
					if a0 ~= 0 then
						a1 = mem64[digest + defs.SourceDigest.source_len]
						a2 := digest
						invoke hsys.hash_blake3
						t0 = 0
						mem64[digest + defs.SourceDigest.source_ptr] = t0
					end
				end
				entry += defs.ModCacheEntry.SIZE
				left -= 1
			end
		end
		ret
	end

// load_hydro_import(rpath: arg0, rlen: arg1, mod_sym_id: arg2, import_line: arg3) -> ok: ret0
// Checks mod_cache BEFORE calling sys.read_file (zero disk I/O or buffer allocation on cache hits).
load_hydro_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_buf @ abi.s0, s_len @ abi.s1, s_mod @ abi.s2, s_line @ abi.s3, s_ent @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rpath: u64, rlen: u64, sv_spath: u64, sv_sptr: u64, sv_slen: u64, sv_tcnt: u64, sv_tpos: u64, sv_ht: u64, sv_ht_cap: u64, sv_ht_cnt: u64, sv_sc: u64, sv_scap: u64, sv_cursc: u64, sv_pdep: u64, sv_root: u64, sv_pin: u64, sv_reexp: u64, sub_head: u64, cidx: u64, sub_ver: u64, hptr: u64, sv_scnt: u64, iface_prev: u64, buckets: u64[IMPORT_BUCKETS_INIT], scopes: u64[IMPORT_SCOPES_INIT]), align 16
			mem64[stack + frame.rpath] = a0
			mem64[stack + frame.rlen] = a1
			s_mod := a2
			s_line := a3
			t0 = 0
			mem64[stack + frame.sub_ver] = t0

			t0 = mem64[state + defs.State.import_depth]
			if t0 >=u defs.MAX_IMPORT_DEPTH then
				a0 := s_line
				a1 = mem64[stack + frame.rpath]
				a2 = mem64[stack + frame.rlen]
				invoke interop_pkg.emit_cycle_err
				r0 = 1
				goto .ret
			end

			a0 = mem64[stack + frame.rpath]
			if a0 == 0 then
				r0 = 0
				goto .ret
			end

			// Catch direct or transitive self-import of the root source file before reading from disk
			t0 = mem64[state + defs.State.iface_building]
			if t0 == 0 then
				a0 = mem64[stack + frame.rpath]
				a1 = mem64[stack + frame.rlen]
				invoke is_root_self_import
				if r0 ~= 0 then
					a0 := s_line
					a1 = mem64[stack + frame.rpath]
					a2 = mem64[stack + frame.rlen]
					invoke interop_pkg.emit_cycle_err
					r0 = 1
					goto .ret
				end
			end

			// Check cache BEFORE reading file from disk (cycle detection + diamond reuse)
			a0 = mem64[stack + frame.rpath]
			a1 = mem64[stack + frame.rlen]
			invoke lookup_mod_cache
			if r0 ~= 0 then
				t1 = mem64[r0 + 24]
				if t1 == defs.IFACE_PENDING then
					a0 := r0
					a1 := s_mod
					invoke interop_iface.iface_reach
					r0 = 1
					goto .ret
				end
				if t1 ~= 0 then
					a0 := s_line
					a1 = mem64[stack + frame.rpath]
					a2 = mem64[stack + frame.rlen]
					invoke interop_pkg.emit_cycle_err
					r0 = 1
					goto .ret
				end
				// Cache hit: clone Sym headers with shared canonical TypeDesc IDs
				mem64[stack + frame.hptr] = r0
				a0 = mem64[r0 + 16]
				a1 := s_mod
				a2 = 0
				t0 = mem64[state + defs.State.import_depth]
				if t0 == 0 then
					t0 = mem64[state + defs.State.iface_building]
					if t0 == 0 then
						a2 = 1
					end
				end
				a3 := s_line
				invoke clone_cached_members
				a0 = mem64[stack + frame.hptr]
				a1 := s_mod
				invoke interop_iface.iface_edge
				r0 = 1
				goto .ret
			end

			// Cache miss: read source file from disk now
			a0 = mem64[stack + frame.rpath]
			invoke hsys.read_file
			if r0 == 0 then
				r0 = 0
				goto .ret
			end
			s_buf := r0
			s_len := r1

			// The raw digest remains the provenance identity, settled from these
			// exact retained bytes only when a consumer needs it. Graph discovery
			// also fingerprints the source retained by the import parser.
			t0 = mem64[state + defs.State.graph]
			if t0 ~= 0 then
				t1 = mem64[t0 + defs.Graph.nodes]
				if t1 == 0 then
					mem64[t0 + defs.Graph.surface_start] = s_buf
					mem64[state + defs.State.out_len] = t1
				end
			end
			a0 = defs.SourceDigest.SIZE
			invoke hsys.alloc
			mem64[stack + frame.hptr] = r0
			mem64[r0 + defs.SourceDigest.source_ptr] = s_buf
			mem64[r0 + defs.SourceDigest.source_len] = s_len

			// Ensure mod_cache table is allocated (entry = 64 bytes: defs.ModCacheEntry)
			t0 = mem64[state + defs.State.mod_cache]
			if t0 == 0 then
				movi @a0, MOD_CACHE_INIT * 64
				invoke hsys.alloc
				mem64[state + defs.State.mod_cache] = r0
				movi @t0, MOD_CACHE_INIT
				mem64[state + defs.State.mod_cache_cap] = t0
			end

			// Grow mod_cache geometrically if full (no 64-module cap!)
			t1 = mem64[state + defs.State.mod_cache_cnt]
			t0 = mem64[state + defs.State.mod_cache_cap]
			if t1 >=u t0 then
				t0 <<= 1
				mem64[state + defs.State.mod_cache_cap] = t0
				a0 := t0
				a0 <<= 6
				invoke hsys.alloc
				s_ent := r0
				a0 = mem64[state + defs.State.mod_cache]
				a1 = mem64[state + defs.State.mod_cache_cnt]
				a1 <<= 6
				a2 = 0
				while a2 <u a1 do
					t0 = mem64[a0 + a2]
					mem64[s_ent + a2] = t0
					a2 += 8
				end
				mem64[state + defs.State.mod_cache] = s_ent
			end

			// Register new in-progress cache entry (store 1-based index, NEVER raw pointer across recursion!)
			t1 = mem64[state + defs.State.mod_cache_cnt]
			t0 := t1
			t0 <<= 6
			a0 = mem64[state + defs.State.mod_cache]
			t0 += a0
			a0 = mem64[stack + frame.rpath]
			mem64[t0 + defs.ModCacheEntry.path_ptr] = a0
			a0 = mem64[stack + frame.rlen]
			mem64[t0 + defs.ModCacheEntry.path_len] = a0
			mem64[t0 + defs.ModCacheEntry.mod_sym] = s_mod
			a0 = 1
			mem64[t0 + defs.ModCacheEntry.in_prog] = a0
			a0 = 0
			mem64[t0 + defs.ModCacheEntry.packed_ver] = a0
			a0 = defs.MOD_KIND_HYDRO
			mem64[t0 + defs.ModCacheEntry.kind] = a0
			a0 = mem64[stack + frame.hptr]
			mem64[t0 + defs.ModCacheEntry.hash_ptr] = a0
			a0 = mem64[state + defs.State.target_abi]
			mem64[t0 + defs.ModCacheEntry.target_abi] = a0
			a0 := t1
			t1 += 1
			mem64[state + defs.State.mod_cache_cnt] = t1
			mem64[stack + frame.cidx] = t1
			invoke mod_ht_insert
			a0 = mem64[stack + frame.cidx]
			invoke interop_iface.iface_begin
			mem64[stack + frame.iface_prev] = r0

			// Save importer frontend/scope state
			t0 = mem64[state + defs.State.src_path]
			mem64[stack + frame.sv_spath] = t0
			t0 = mem64[state + defs.State.src_ptr]
			mem64[stack + frame.sv_sptr] = t0
			t0 = mem64[state + defs.State.src_len]
			mem64[stack + frame.sv_slen] = t0
			t0 = mem64[state + defs.State.tok_cnt]
			mem64[stack + frame.sv_tcnt] = t0
			t0 = mem64[state + defs.State.tok_pos]
			mem64[stack + frame.sv_tpos] = t0
			t0 = mem64[state + defs.State.sym_ht]
			mem64[stack + frame.sv_ht] = t0
			t0 = mem64[state + defs.State.sym_ht_cap]
			mem64[stack + frame.sv_ht_cap] = t0
			t0 = mem64[state + defs.State.sym_ht_cnt]
			mem64[stack + frame.sv_ht_cnt] = t0
			t0 = mem64[state + defs.State.scope_starts]
			mem64[stack + frame.sv_sc] = t0
			t0 = mem64[state + defs.State.scope_cap]
			mem64[stack + frame.sv_scap] = t0
			t0 = mem64[state + defs.State.cur_scope]
			mem64[stack + frame.sv_cursc] = t0
			t0 = mem64[state + defs.State.parse_depth]
			mem64[stack + frame.sv_pdep] = t0
			t0 = mem64[state + defs.State.root_node]
			mem64[stack + frame.sv_root] = t0
			t0 = mem64[state + defs.State.pin_head]
			mem64[stack + frame.sv_pin] = t0
			t0 = mem64[state + defs.State.reexp_seq]
			mem64[stack + frame.sv_reexp] = t0
			t0 = 0
			mem64[state + defs.State.pin_head] = t0
			mem64[state + defs.State.reexp_seq] = t0

			// Push active import frame for cycle & re-export diagnostics
			a0 = mem64[stack + frame.rpath]
			a1 = mem64[stack + frame.rlen]
			a2 := s_line
			invoke interop_pkg.push_imp_frame

			// Install fresh isolated scope/lex state for the imported .hydro module
			t0 = mem64[state + defs.State.import_depth]
			t0 += 1
			mem64[state + defs.State.import_depth] = t0
			t0 = mem64[stack + frame.rpath]
			mem64[state + defs.State.src_path] = t0
			mem64[state + defs.State.src_ptr] = s_buf
			mem64[state + defs.State.src_len] = s_len
			t0 = 0
			mem64[state + defs.State.tok_cnt] = t0
			mem64[state + defs.State.tok_pos] = t0
			mem64[state + defs.State.cur_scope] = t0
			mem64[state + defs.State.parse_depth] = t0

			// Only the active import chain needs lexical tables. Larger interfaces
			// grow into the arena via grow_sym_ht and open_scope as usual.
			addr_stack @a0, frame.buckets
			mem64[state + defs.State.sym_ht] = a0
			mem64[state + defs.State.sym_ht_cnt] = t0
			t1 = IMPORT_BUCKETS_INIT
			mem64[state + defs.State.sym_ht_cap] = t1
			while t1 ~= 0 do
				mem64[a0] = t0
				a0 += 8
				t1 -= 1
			end
			addr_stack @r0, frame.scopes
			mem64[state + defs.State.scope_starts] = r0
			t0 = IMPORT_SCOPES_INIT
			mem64[state + defs.State.scope_cap] = t0
			t0 = mem64[state + defs.State.sym_cnt]
			mem64[r0] = t0

			// Lex, parse (with body reclamation), and run interface passes (p1a -> p1_imports -> p1b -> p1c)
			t0 = mem64[state + defs.State.iface_building]
			if t0 ~= 0 then
				a0 := state
				invoke interop_tokens.acquire
			else
				invoke hlex.tokenize
			end
			if r0 ~= 0 then
				invoke parser.module
				if r0 ~= 0 then
					// Switch active root_node to imported module (sv_root restores caller's root_node below)
					mem64[state + defs.State.root_node] = r0
					// Scan imported module's tokens for FP/SIMD/popcnt/abi.volatile so NFLG_USES_FP propagates across body reclamation
					a0 := r0
					invoke parser.node_ptr
					t1 = mem64[r0 + defs.AstNode.val]
					mem64[stack + frame.sub_ver] = t1
					t0:32 = mem32[r0 + defs.AstNode.a]
					mem64[stack + frame.sub_head] = t0
					a0 = mem64[state + defs.State.toks]
					a1 = mem64[state + defs.State.tok_cnt]
					t0 = 0
					while t0 <u a1 do
						t1 := t0
						t1 <<= 6
						t1 += a0
						a2:32 = mem32[t1 + defs.Token.kind]
						if a2 == defs.TK_FLOAT then
							goto .sub_has_fp
						elseif a2 == defs.TK_KW then
							a2:32 = mem32[t1 + defs.Token.sub]
							if a2 == defs.KW_FUNCTION then
								a2 := t0
								a2 += 1
								if a2 <u a1 then
									a3:32 = mem32[t1 + 64 + defs.Token.kind]
									if a3 == defs.TK_LPAREN then
										goto .sub_has_fp
									end
								end
							end
						elseif a2 == defs.TK_IDENT then
							a2:32 = mem32[t1 + defs.Token.len]
							if a2 == 3 then
								a2 = mem64[t1 + defs.Token.ptr]
								a3 = mem8[a2]
								if a3 == 'f' then
									a3 = mem8[a2 + 1]
									if a3 == '3' then
										a3 = mem8[a2 + 2]
										if a3 == '2' then
											goto .sub_has_fp
										end
									elseif a3 == '6' then
										a3 = mem8[a2 + 2]
										if a3 == '4' then
											goto .sub_has_fp
										end
									end
								elseif a3 == 'a' then
									a3 = mem8[a2 + 1]
									if a3 == 'b' then
										a3 = mem8[a2 + 2]
										if a3 == 'i' then
											// Check `abi.volatile` (3 tokens: TK_IDENT("abi"), TK_DOT, TK_IDENT("volatile"))
											a2 := t0
											a2 += 2
											if a2 <u a1 then
												a3:32 = mem32[t1 + 64 + defs.Token.kind]
												if a3 == defs.TK_DOT then
													a3:32 = mem32[t1 + 128 + defs.Token.kind]
													if a3 == defs.TK_IDENT then
														a3:32 = mem32[t1 + 128 + defs.Token.len]
														if a3 == 8 then
															a2 = mem64[t1 + 128 + defs.Token.ptr]
															a3 = mem8[a2]
															if a3 == 'v' then
																a3 = mem8[a2 + 1]
																if a3 == 'o' then
																	a3 = mem8[a2 + 2]
																	if a3 == 'l' then
																		a3 = mem8[a2 + 3]
																		if a3 == 'a' then
																			a3 = mem8[a2 + 4]
																			if a3 == 't' then
																				a3 = mem8[a2 + 5]
																				if a3 == 'i' then
																					a3 = mem8[a2 + 6]
																					if a3 == 'l' then
																						a3 = mem8[a2 + 7]
																						if a3 == 'e' then
																							goto .sub_has_fp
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
											end
										end
									end
								end
							elseif a2 == 5 then
								// SIMD vector types: f32x2..4, i32x2..4, u32x2..4
								a2 = mem64[t1 + defs.Token.ptr]
								a3 = mem8[a2]
								if a3 == 'f' then
									goto .chk_vec32
								elseif a3 == 'i' then
									goto .chk_vec32
								elseif a3 == 'u' then
								.chk_vec32:
									a3 = mem8[a2 + 1]
									if a3 == '3' then
										a3 = mem8[a2 + 2]
										if a3 == '2' then
											a3 = mem8[a2 + 3]
											if a3 == 'x' then
												a3 = mem8[a2 + 4]
												if a3 >=u '2' then
													if a3 <=u '4' then
														goto .sub_has_fp
													end
												end
											end
										end
									end
								end
							elseif a2 == 8 then
								// popcnt32 / popcnt64 (uses vector/FP unit on AArch64)
								a2 = mem64[t1 + defs.Token.ptr]
								a3 = mem8[a2]
								if a3 == 'p' then
									a3 = mem8[a2 + 1]
									if a3 == 'o' then
										a3 = mem8[a2 + 2]
										if a3 == 'p' then
											a3 = mem8[a2 + 3]
											if a3 == 'c' then
												a3 = mem8[a2 + 4]
												if a3 == 'n' then
													a3 = mem8[a2 + 5]
													if a3 == 't' then
														a3 = mem8[a2 + 6]
														if a3 == '3' then
															a3 = mem8[a2 + 7]
															if a3 == '2' then
																goto .sub_has_fp
															end
														elseif a3 == '6' then
															a3 = mem8[a2 + 7]
															if a3 == '4' then
															.sub_has_fp:
																a0 = mem64[state + defs.State.root_node]
																invoke parser.node_ptr
																t1:32 = mem32[r0 + defs.AstNode.flags]
																t1 |= defs.NFLG_USES_FP
																mem32[r0 + defs.AstNode.flags] = t1:32
																break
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
						t0 += 1
					end
					// The token scan above sees clobbers even in discarded bodies.
					t0 = mem64[state + defs.State.graph]
					if t0 ~= 0 then
						a0 = mem64[t0 + defs.Graph.surface_start]
						if a0 ~= 0 then
							t1 = 0
							mem64[t0 + defs.Graph.surface_start] = t1
							mem64[stack + frame.sv_scnt] = a0
							a0 = 0
							invoke hsys.out_ch
							a0 = mem64[stack + frame.sv_scnt]
							a1 := s_buf
							a1 += s_len
							a1 -= a0
							invoke hsys.out_bytes
							a0 = mem64[state + defs.State.root_node]
							invoke parser.node_ptr
							a0 := r0
							a0 += defs.AstNode.flags
							a1 = 4
							invoke hsys.out_bytes
							a0 = mem64[state + defs.State.out_buf]
							a1 = mem64[state + defs.State.out_len]
							a2 = mem64[stack + frame.hptr]
							a2 += defs.SourceDigest.interface_key
							a3 = 32
							invoke blake3.hash
							t0 = 0
							mem64[state + defs.State.out_len] = t0
						end
					end
					a0 = mem64[stack + frame.sub_head]
					invoke sema.collect_types
					t0 = mem64[state + defs.State.sym_cnt]
					mem64[stack + frame.sv_scnt] = t0
					a0 = mem64[stack + frame.sub_head]
					invoke sema.resolve_imports
					a0 = mem64[stack + frame.sub_head]
					invoke sema.collect_decls
					a0 = mem64[stack + frame.sub_head]
					invoke sema.layout_structs
					a0 = mem64[stack + frame.sub_head]
					invoke sema.check_bodies
					t0 = 0
					mem64[state + defs.State.cur_fn_node] = t0
					// Propagate transitive SFLG_FP_CLOBBERS from imported modules and extern "c" functions
					s_ent = mem64[stack + frame.sv_scnt]
					t1 = mem64[state + defs.State.sym_cnt]
					while s_ent <u t1 do
						a0 := s_ent
						invoke sema.sym_ptr
						t0:32 = mem32[r0 + defs.Sym.kind]
						if t0 == defs.SYMK_IMPORT_FUNC then
							goto .chk_tr_fp
						elseif t0 == defs.SYMK_METHOD then
							goto .chk_tr_fp
						elseif t0 == defs.SYMK_FUNC then
						.chk_tr_fp:
							t0:32 = mem32[r0 + defs.Sym.flags]
							t0 &= defs.SFLG_FP_CLOBBERS
							if t0 ~= 0 then
								a0 = mem64[state + defs.State.root_node]
								invoke parser.node_ptr
								t0:32 = mem32[r0 + defs.AstNode.flags]
								t0 |= defs.NFLG_USES_FP
								mem32[r0 + defs.AstNode.flags] = t0:32
								break
							end
						end
						s_ent += 1
						t1 = mem64[state + defs.State.sym_cnt]
					end
					a0 = mem64[stack + frame.sub_head]
					a1 := s_mod
					a2 := s_line
					invoke collect_hydro_exports
					a0 = mem64[stack + frame.sub_head]
					a1 := s_mod
					a2 := s_line
					invoke collect_hydro_raw_asm
				end
			end

			// Re-index cache entry safely by 1-based cidx (in case recursive import grew mod_cache!)
			t1 = mem64[stack + frame.cidx]
			if t1 ~= 0 then
				t1 -= 1
				t1 <<= 6
				t0 = mem64[state + defs.State.mod_cache]
				t0 += t1
				a0 = 0
				mem64[t0 + 24] = a0
				a0 = mem64[stack + frame.sub_ver]
				mem64[t0 + 32] = a0
			end
			t0 = mem64[state + defs.State.import_depth]
			t0 -= 1
			mem64[state + defs.State.import_depth] = t0
			t0 = mem64[stack + frame.sv_spath]
			mem64[state + defs.State.src_path] = t0
			t0 = mem64[stack + frame.sv_sptr]
			mem64[state + defs.State.src_ptr] = t0
			t0 = mem64[stack + frame.sv_slen]
			mem64[state + defs.State.src_len] = t0
			t0 = mem64[stack + frame.sv_tcnt]
			mem64[state + defs.State.tok_cnt] = t0
			t0 = mem64[stack + frame.sv_tpos]
			mem64[state + defs.State.tok_pos] = t0
			t0 = mem64[stack + frame.sv_ht]
			mem64[state + defs.State.sym_ht] = t0
			t0 = mem64[stack + frame.sv_ht_cap]
			mem64[state + defs.State.sym_ht_cap] = t0
			t0 = mem64[stack + frame.sv_ht_cnt]
			mem64[state + defs.State.sym_ht_cnt] = t0
			t0 = mem64[stack + frame.sv_sc]
			mem64[state + defs.State.scope_starts] = t0
			t0 = mem64[stack + frame.sv_scap]
			mem64[state + defs.State.scope_cap] = t0
			t0 = mem64[stack + frame.sv_cursc]
			mem64[state + defs.State.cur_scope] = t0
			t0 = mem64[stack + frame.sv_pdep]
			mem64[state + defs.State.parse_depth] = t0
			t0 = mem64[stack + frame.sv_root]
			mem64[state + defs.State.root_node] = t0
			invoke interop_pkg.pop_imp_frame
			t0 = mem64[stack + frame.sv_pin]
			mem64[state + defs.State.pin_head] = t0
			t0 = mem64[stack + frame.sv_reexp]
			mem64[state + defs.State.reexp_seq] = t0
			a0 = mem64[stack + frame.cidx]
			a1 = mem64[stack + frame.iface_prev]
			a2 := s_mod
			invoke interop_iface.iface_end
			r0 = 1
		.ret:
		end
		ret
	end

// load_asm_sub_import(owner_mod: arg0, path_ptr: arg1, path_len: arg2, alias_ptr: arg3, alias_len: arg4, line: arg5)
// Resolves and loads a sub-imported .asm module in the declaring .asm file's context,
// binding (alias -> sub_mod_sym) onto owner_mod's private sub-import list.
align 4
load_asm_sub_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		let s_own @ abi.s0, s_aptr @ abi.s1, s_alen @ abi.s2, s_line @ abi.s3, s_sub @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rpath: u64, rlen: u64), align 16
			s_own := a0
			s_aptr := a3
			s_alen := a4
			s_line := a5

			t0 = mem64[state + defs.State.import_depth]
			if t0 >=u defs.MAX_IMPORT_DEPTH then
				goto .ret
			end

			// Resolve relative to current State.src_path (already set to owner .asm file!) without disk read
			a0 := a1
			a1 := a2
			a2 := s_line
			invoke resolve_import_path
			if r0 == 0 then
				goto .ret
			end
			mem64[stack + frame.rpath] = r0
			mem64[stack + frame.rlen] = r1

			// Allocate closed private SYMK_MODULE for the sub-import (never pollutes consumer sym_ht!)
			a0 = defs.SYMK_MODULE
			movi @a1, INTEROP_SCOPE_CLOSED
			a2 := s_aptr
			a3 := s_alen
			a4 := s_line
			invoke sema.alloc_sym
			s_sub := r0
			if s_sub == 0 then
				goto .ret
			end

			// Bind alias BEFORE loading so self/mutual sub-imports see the alias
			a0 := s_own
			a1 := s_aptr
			a2 := s_alen
			a3 := s_sub
			invoke add_sub_import

			// Dispatch sub-import by resolved extension (.hydro vs .asm) through canonical module cache
			a1 = mem64[stack + frame.rlen]
			if a1 >=u 6 then
				a0 = mem64[stack + frame.rpath]
				a0 += a1
				a0 -= 6
				a1 = 6
				addr.near @a2, s_hydro_ext
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					a0 = mem64[stack + frame.rpath]
					a1 = mem64[stack + frame.rlen]
					a2 := s_sub
					a3 := s_line
					invoke load_hydro_import
					goto .ret
				end
			end
			a0 = mem64[stack + frame.rpath]
			a1 = mem64[stack + frame.rlen]
			a2 := s_sub
			a3 := s_line
			invoke load_asm_import
		.ret:
		end
		ret
	end

// collect_hydro_raw_asm(head: arg0, mod_sym: arg1, import_line: arg2)
// Exposes `// hydro: function ...` annotations inside raw `asm [=[ ... ]=]` blocks of imported .hydro modules.
contract collect_hydro_raw_asm
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
collect_hydro_raw_asm:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_mod @ abi.s1, s_line @ abi.s2, s_np @ abi.s3, s_idx @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(scan_out: u8[64], alias_head: u64), align 16
			s_cur := a0
			s_mod := a1
			s_line := a2
		.loop:
			if s_cur == 0 then
				goto .ret
			end
			a0 := s_cur
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.kind]
			if t0 == defs.NK_REGION_DECL then
				a0:32 = mem32[s_np + defs.AstNode.a]
				a1 := s_mod
				a2 := s_line
				invoke collect_hydro_raw_asm
			elseif t0 == defs.NK_NAMESPACE then
				a0:32 = mem32[s_np + defs.AstNode.a]
				a1 := s_mod
				a2 := s_line
				invoke collect_hydro_raw_asm
			elseif t0 == defs.NK_CONST_IF then
				t1 = mem64[s_np + defs.AstNode.val]
				if t1 == 1 then
					a0:32 = mem32[s_np + defs.AstNode.b]
					a1 := s_mod
					a2 := s_line
					invoke collect_hydro_raw_asm
				elseif t1 == 2 then
					a0:32 = mem32[s_np + defs.AstNode.c]
					a1 := s_mod
					a2 := s_line
					invoke collect_hydro_raw_asm
				end
			elseif t0 == defs.NK_RAW_ASM then
				addr_stack @t1, frame.scan_out
				t0 = 0
				mem64[t1 + 0] = t0
				mem64[t1 + 8] = t0
				mem64[t1 + 16] = t0
				mem64[t1 + 24] = t0
				mem64[t1 + 32] = t0
				mem64[t1 + 40] = t0
				mem64[t1 + 48] = t0
				mem64[t1 + 56] = t0
				a0 = mem64[s_np + defs.AstNode.ptr]
				a1 = mem64[s_np + defs.AstNode.len]
				a1 += a0
				a2 := s_mod
				a3 := s_line
				addr_stack @a4, frame.scan_out
				invoke scan_asm_structs
				mem64[stack + frame.alias_head] = r0
				addr_stack @t1, frame.scan_out
				t0 = mem64[t1 + ScanOut.hlines_cnt]
				if t0 ~= 0 then
					s_idx = 0
				.hlp:
					addr_stack @t1, frame.scan_out
					a0 = mem64[t1 + ScanOut.hlines_cnt]
					if s_idx >=u a0 then
						goto .hdone
					end
					a1 = mem64[t1 + ScanOut.hlines_ptr]
					t1 := s_idx
					t1 <<= 5
					t1 += a1
					s_idx += 1
					a0 = mem64[t1]
					a1 = mem64[t1 + 8]
					a2 := s_mod
					a3 = mem64[t1 + 16]
					a4 = 3
					invoke parse_hydro_line
					goto .hlp
				.hdone:
					addr_stack @t1, frame.scan_out
					a0 = mem64[t1 + ScanOut.cspans_ptr]
					a1 = mem64[t1 + ScanOut.cspans_cnt]
					a2 := s_mod
					invoke apply_contract_spans
					a0 = mem64[stack + frame.alias_head]
					if a0 ~= 0 then
						a1 := s_mod
						invoke resolve_asm_aliases
					end
				end
			end
			s_cur:32 = mem32[s_np + defs.AstNode.next]
			goto .loop
		.ret:
		end
		ret
	end

// resolve_one_alias(cur_alias: arg0, alias_head: arg1, mod_sym: arg2, depth: arg3) -> ok: ret0 (1/0)
// Resolves one AsmAlias transitively (including same-module chains) with cycle & depth guards.
align 4
resolve_one_alias:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_head @ abi.s1, s_mod @ abi.s2, s_dep @ abi.s3, s_tmod @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(it: u64, tgt_sym: u64, new_id: u64, new_ptr: u64, mcur: u64), align 16
			s_cur := a0
			s_head := a1
			s_mod := a2
			s_dep := a3

			t0:32 = mem32[s_cur + AsmAlias.state]
			if t0 == 2 then
				r0 = 1
				goto .ret
			end
			if t0 == 3 then
				r0 = 0
				goto .ret
			end
			if t0 == 1 then
				goto .cyclic
			end
			if s_dep >=u MAX_ALIAS_DEPTH then
			.cyclic:
				a0:32 = mem32[s_cur + AsmAlias.line]
				addr.near @a1, m_cyclic_alias
				invoke hsys.diag_err
				t0 = 3
				mem32[s_cur + AsmAlias.state] = t0:32
				r0 = 0
				goto .ret
			end

			t0 = 1
			mem32[s_cur + AsmAlias.state] = t0:32

			// Determine target module (prefer parse-time recorded sub_mod, then lookup_sub_import, else local module)
			a0 = mem64[s_cur + AsmAlias.sub_mod]
			if a0 ~= 0 then
				s_tmod := a0
			else
				a1 = mem64[s_cur + AsmAlias.sub_ptr]
				if a1 ~= 0 then
					a0 := s_mod
					a2 = mem64[s_cur + AsmAlias.sub_len]
					invoke lookup_sub_import
					if r0 == 0 then
						goto .unresolved
					end
					s_tmod := r0
				else
					s_tmod := s_mod
					// Check if local target is another AsmAlias in this module (supports chains & forward refs)
					t0 := s_head
					mem64[stack + frame.it] = t0
				.find_local_al:
					t0 = mem64[stack + frame.it]
					if t0 == 0 then
						goto .lookup_target
					end
					t1:32 = mem32[t0 + AsmAlias.state]
					if t1 == 4 then
						t0 = mem64[t0 + AsmAlias.next]
						mem64[stack + frame.it] = t0
						goto .find_local_al
					end
					a0 = mem64[t0 + AsmAlias.pub_ptr]
					a1 = mem64[t0 + AsmAlias.pub_len]
					a2 = mem64[s_cur + AsmAlias.tgt_ptr]
					a3 = mem64[s_cur + AsmAlias.tgt_len]
					invoke hsys.streq_slice
					if r0 ~= 0 then
						a0 = mem64[stack + frame.it]
						a1 := s_head
						a2 := s_mod
						a3 := s_dep
						a3 += 1
						invoke resolve_one_alias
						if r0 == 0 then
							t0 = 3
							mem32[s_cur + AsmAlias.state] = t0:32
							r0 = 0
							goto .ret
						end
						goto .lookup_target
					end
					t0 = mem64[stack + frame.it]
					t0 = mem64[t0 + AsmAlias.next]
					mem64[stack + frame.it] = t0
					goto .find_local_al
				end
			end

		.lookup_target:
			// 1. Check Hydro-exported members on target module (functions, consts, structs, enums, type aliases, or mangled methods).
			a0 := s_tmod
			a1 = mem64[s_cur + AsmAlias.tgt_ptr]
			a2 = mem64[s_cur + AsmAlias.tgt_len]
			invoke lookup_mod_member
			if r0 == 0 then
				a0 := s_tmod
				a1 = mem64[s_cur + AsmAlias.tgt_ptr]
				a2 = mem64[s_cur + AsmAlias.tgt_len]
				invoke lookup_mod_method_mangled
			end
			if r0 ~= 0 then
				mem64[stack + frame.tgt_sym] = r0
				a0 := r0
				invoke sema.sym_ptr
				mem64[stack + frame.it] = r0 // reuse frame.it as tgt_sym_ptr
				t0:32 = mem32[r0 + defs.Sym.kind]
				if t0 ~= defs.SYMK_IMPORT_FUNC then
					if t0 ~= defs.SYMK_METHOD then
						if t0 ~= defs.SYMK_CONST then
							if t0 ~= defs.SYMK_ENUM_VAR then
								if t0 ~= defs.SYMK_STRUCT then
									if t0 ~= defs.SYMK_ENUM then
										if t0 ~= defs.SYMK_TYPE_ALIAS then
											if t0 ~= defs.SYMK_NAMESPACE then
												a0 := s_mod
												a1 = mem64[s_cur + AsmAlias.pub_ptr]
												a2 = mem64[s_cur + AsmAlias.pub_len]
												a3 = 0
												invoke add_sub_import
												t0 = 2
												mem32[s_cur + AsmAlias.state] = t0:32
												r0 = 1
												goto .ret
											end
										end
									end
								end
							end
						end
					end
				end
				// Avoid duplicating if already registered on s_mod; if both are SYMK_IMPORT_FUNC, union clobber flags!
				a0 := s_mod
				a1 = mem64[s_cur + AsmAlias.pub_ptr]
				a2 = mem64[s_cur + AsmAlias.pub_len]
				invoke lookup_mod_member
				if r0 ~= 0 then
					a0 := r0
					invoke sema.sym_ptr
					a3 := r0
					t0:32 = mem32[a3 + defs.Sym.kind]
					if t0 == defs.SYMK_IMPORT_FUNC then
						t1 = mem64[stack + frame.it]
						a0:32 = mem32[t1 + defs.Sym.kind]
						if a0 == defs.SYMK_IMPORT_FUNC then
							a1:32 = mem32[t1 + defs.Sym.flags]
							movi @a2, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS | defs.SFLG_CLOBBER_PROVEN
							a1 &= a2
							t0:32 = mem32[a3 + defs.Sym.flags]
							t0 |= a1
							mem32[a3 + defs.Sym.flags] = t0:32
						end
					end
				else
					t1 = mem64[stack + frame.it]
					a0:32 = mem32[t1 + defs.Sym.kind]
					if a0 == defs.SYMK_METHOD then
						a0 = defs.SYMK_IMPORT_FUNC
					end
					movi @a1, INTEROP_SCOPE_CLOSED
					a2 = mem64[s_cur + AsmAlias.pub_ptr]
					a3 = mem64[s_cur + AsmAlias.pub_len]
					a4:32 = mem32[s_cur + AsmAlias.line]
					invoke sema.alloc_sym
					mem64[stack + frame.new_id] = r0
					if r0 ~= 0 then
						a0 := r0
						invoke sema.sym_ptr
						mem64[stack + frame.new_ptr] = r0
						t1 = mem64[stack + frame.it]
						t0:32 = mem32[t1 + defs.Sym.type_id]
						mem32[r0 + defs.Sym.type_id] = t0:32
						t0:32 = mem32[t1 + defs.Sym.ret2_type_id]
						mem32[r0 + defs.Sym.ret2_type_id] = t0:32
						t0:32 = mem32[t1 + defs.Sym.flags]
						mem32[r0 + defs.Sym.flags] = t0:32
						mem32[r0 + defs.Sym.slot] = s_mod:32
						t0:32 = mem32[t1 + defs.Sym.node_id]
						mem32[r0 + defs.Sym.node_id] = t0:32
						t0 = mem64[t1 + defs.Sym.val]
						mem64[r0 + defs.Sym.val] = t0
						t0 = mem64[t1 + defs.Sym.aux]
						mem64[r0 + defs.Sym.aux] = t0
						// Prepend onto s_mod.val
						a0 := s_mod
						invoke sema.sym_ptr
						t0 = mem64[r0 + defs.Sym.val]
						t1 = mem64[stack + frame.new_ptr]
						mem32[t1 + defs.Sym.next_field] = t0:32
						t0 = mem64[stack + frame.new_id]
						mem64[r0 + defs.Sym.val] = t0

						// If s_mod is a root import and target is a struct/enum whose TypeDesc.sym_id
						// is not already owned by a root module, rebind TypeDesc.sym_id & attached methods
						// to new_id so emitted Sapphire .asm uses s_mod's root alias.
						a0 := s_mod
						invoke sema.sym_ptr
						t0:32 = mem32[r0 + defs.Sym.flags]
						movi @t1, defs.SFLG_ROOT_MOD
						t0 &= t1
						if t0 ~= 0 then
							t1 = mem64[stack + frame.it]
							t0:32 = mem32[t1 + defs.Sym.kind]
							if t0 == defs.SYMK_STRUCT then
								goto .rebind_ty
							elseif t0 == defs.SYMK_ENUM then
							.rebind_ty:
								a0:32 = mem32[t1 + defs.Sym.type_id]
								if a0 ~= 0 then
									invoke sema.type_ptr
									mem64[stack + frame.mcur] = r0
									a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
									if a0 ~= 0 then
										invoke sema.sym_ptr
										a0:32 = mem32[r0 + defs.Sym.slot]
										if a0 ~= 0 then
											invoke sema.sym_ptr
											t0:32 = mem32[r0 + defs.Sym.flags]
											movi @t1, defs.SFLG_ROOT_MOD
											t0 &= t1
											if t0 ~= 0 then
												goto .rebind_done
											end
										end
									end
									r0 = mem64[stack + frame.mcur]
									t0 = mem64[stack + frame.new_id]
									mem32[r0 + defs.TypeDesc.sym_id] = t0:32
								end
								t1 = mem64[stack + frame.it]
								t0 = mem64[t1 + defs.Sym.val]
								mem64[stack + frame.mcur] = t0
							.rb_mloop:
								t0 = mem64[stack + frame.mcur]
								if t0 ~= 0 then
									a0 := t0
									invoke sema.sym_ptr
									t1 = mem64[stack + frame.new_id]
									mem32[r0 + defs.Sym.slot] = t1:32
									t0:32 = mem32[r0 + defs.Sym.next_field]
									mem64[stack + frame.mcur] = t0
									goto .rb_mloop
								end
							.rebind_done:
							end
						end
					end
				end
				t0 = 2
				mem32[s_cur + AsmAlias.state] = t0:32
				r0 = 1
				goto .ret
			end

			// 2. Check unannotated `contract <name>` on target module (silently skip, propagate for chains)
			a0 := s_tmod
			a1 = mem64[s_cur + AsmAlias.tgt_ptr]
			a2 = mem64[s_cur + AsmAlias.tgt_len]
			invoke lookup_asm_contract
			if r0 ~= 0 then
				a0 := s_mod
				a1 = mem64[s_cur + AsmAlias.pub_ptr]
				a2 = mem64[s_cur + AsmAlias.pub_len]
				a3 = 0
				invoke add_sub_import
				t0 = 2
				mem32[s_cur + AsmAlias.state] = t0:32
				r0 = 1
				goto .ret
			end

		.unresolved:
			a0:32 = mem32[s_cur + AsmAlias.line]
			addr.near @a1, m_unresolved_alias
			invoke hsys.diag_err
			t0 = 3
			mem32[s_cur + AsmAlias.state] = t0:32
			r0 = 0
		.ret:
		end
		ret
	end

// resolve_asm_aliases(alias_head: arg0, mod_sym: arg1)
// Pass 1: resolve active-branch aliases (state == 0) to establish the canonical module surface.
// Pass 2: union SFLG_WIDE_CLOBBERS | SFLG_FP_CLOBBERS from inactive if_abi probe aliases (state == 4) under ABI_PORTABLE.
align 4
resolve_asm_aliases:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_head @ abi.s0, s_mod @ abi.s1, s_cur @ abi.s2, s_ex @ abi.s3, s_fl @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_head := a0
			s_mod := a1
			// Pass 1: active aliases
			s_cur := s_head
			while s_cur ~= 0 do
				t0:32 = mem32[s_cur + AsmAlias.state]
				if t0 == 0 then
					a0 := s_cur
					a1 := s_head
					a2 := s_mod
					a3 = 0
					invoke resolve_one_alias
				end
				s_cur = mem64[s_cur + AsmAlias.next]
			end
			// Pass 2: inactive-branch probe aliases (union clobber flags onto existing SYMK_IMPORT_FUNC only)
			s_cur := s_head
			while s_cur ~= 0 do
				t0:32 = mem32[s_cur + AsmAlias.state]
				if t0 == 4 then
					t0 = 2
					mem32[s_cur + AsmAlias.state] = t0:32
					t1 = mem64[s_cur + AsmAlias.sub_mod]
					if t1 ~= 0 then
						a0 := s_mod
						a1 = mem64[s_cur + AsmAlias.pub_ptr]
						a2 = mem64[s_cur + AsmAlias.pub_len]
						invoke lookup_mod_member
						if r0 ~= 0 then
							s_ex := r0
							a0 = mem64[s_cur + AsmAlias.sub_mod]
							a1 = mem64[s_cur + AsmAlias.tgt_ptr]
							a2 = mem64[s_cur + AsmAlias.tgt_len]
							invoke lookup_mod_member
							if r0 ~= 0 then
								a0 := r0
								invoke sema.sym_ptr
								t0:32 = mem32[r0 + defs.Sym.kind]
								if t0 == defs.SYMK_IMPORT_FUNC then
									s_fl:32 = mem32[r0 + defs.Sym.flags]
									movi @t0, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS
									s_fl &= t0
									a0 := s_ex
									invoke sema.sym_ptr
									t0:32 = mem32[r0 + defs.Sym.kind]
									if t0 == defs.SYMK_IMPORT_FUNC then
										t1:32 = mem32[r0 + defs.Sym.flags]
										t1 |= s_fl
										mem32[r0 + defs.Sym.flags] = t1:32
									end
								end
							end
						end
					end
				end
				s_cur = mem64[s_cur + AsmAlias.next]
			end
		end
		ret
	end

// finalize_asm_clobbers(mod_sym: arg0)
// Fail-closed: imported .asm functions/methods whose clobbers were not proven by a
// local contract or a resolved alias target conservatively get abi.volatile.
align 4
finalize_asm_clobbers:
	do
		let a0 @ abi.arg0
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_mod @ abi.s0, s_cur @ abi.s1, s_sp @ abi.s2, s_m @ abi.s3, s_mp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_mod := a0
			a0 := s_mod
			invoke sema.sym_ptr
			s_cur = mem64[r0 + defs.Sym.val]
		.loop:
			if s_cur == 0 then
				goto .ret
			end
			a0 := s_cur
			invoke sema.sym_ptr
			s_sp := r0
			t0:32 = mem32[s_sp + defs.Sym.kind]
			if t0 == defs.SYMK_IMPORT_FUNC then
				t0:32 = mem32[s_sp + defs.Sym.flags]
				t1 = t0
				t1 &= defs.SFLG_CLOBBER_PROVEN
				if t1 == 0 then
					movi @t1, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS
					t0 |= t1
					mem32[s_sp + defs.Sym.flags] = t0:32
				end
			elseif t0 == defs.SYMK_STRUCT then
				goto .methods
			elseif t0 == defs.SYMK_ENUM then
			.methods:
				s_m = mem64[s_sp + defs.Sym.val]
				while s_m ~= 0 do
					a0 := s_m
					invoke sema.sym_ptr
					s_mp := r0
					t0:32 = mem32[s_mp + defs.Sym.flags]
					t1 = t0
					t1 &= defs.SFLG_CLOBBER_PROVEN
					if t1 == 0 then
						movi @t1, defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS
						t0 |= t1
						mem32[s_mp + defs.Sym.flags] = t0:32
					end
					s_m:32 = mem32[s_mp + defs.Sym.next_field]
				end
			end
			s_cur:32 = mem32[s_sp + defs.Sym.next_field]
			goto .loop
		.ret:
		end
		ret
	end

// load_asm_import(rpath: arg0, rlen: arg1, mod_sym_id: arg2, import_line: arg3) -> ok: ret0
// Canonical cached loader for .asm imports (shares State.mod_cache with .hydro imports).
// Checks mod_cache BEFORE calling sys.read_file (zero disk I/O or buffer allocation on cache hits).
// Preserves diamond TypeDesc identity across differing aliases and sets State.src_path
// to the .asm file's resolved path so relative sub-imports resolve in its own directory.
align 4
load_asm_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_end @ abi.s1, s_mod @ abi.s2, s_line @ abi.s3, s_lstart @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf_start: u64, rpath: u64, rlen: u64, sv_spath: u64, cidx: u64, cached_mod: u64, hptr: u64, alias_head: u64, hidx: u64, has_prov: u64, iface_prev: u64, scan_out: u8[64]), align 16
			mem64[stack + frame.rpath] = a0
			mem64[stack + frame.rlen] = a1
			s_mod := a2
			s_line := a3

			t0 = mem64[state + defs.State.import_depth]
			if t0 >=u defs.MAX_IMPORT_DEPTH then
				r0 = 1
				goto .ret
			end

			t0 = 0
			mem64[stack + frame.cidx] = t0
			a0 = mem64[stack + frame.rpath]
			if a0 == 0 then
				r0 = 0
				goto .ret
			end

			// Check canonical cache BEFORE reading file from disk
			a1 = mem64[stack + frame.rlen]
			invoke lookup_mod_cache
			if r0 ~= 0 then
				t1 = mem64[r0 + 24]
				if t1 == defs.IFACE_PENDING then
					a0 := r0
					a1 := s_mod
					invoke interop_iface.iface_reach
					r0 = 1
					goto .ret
				end
				if t1 ~= 0 then
					// Already in progress (cyclic .asm import): skip re-scanning.
					// An interface cache cannot replay this order-dependent skip.
					t0 = mem64[state + defs.State.iface_building]
					if t0 ~= 0 then
						t0 = 1
						mem64[state + defs.State.iface_disabled] = t0
					end
					r0 = 1
					goto .ret
				end
				// If previously shadow-probed (hash_ptr == 0) and now imported actively, retain a fresh read for its digest
				t0 = mem64[state + defs.State.shadow_probe]
				if t0 == 0 then
					t1 = mem64[r0 + defs.ModCacheEntry.hash_ptr]
					if t1 == 0 then
						mem64[stack + frame.hptr] = r0
						a0 = mem64[stack + frame.rpath]
						invoke hsys.read_file
						if r0 ~= 0 then
							s_cur := r0
							s_end := r1
							a0 = defs.SourceDigest.SIZE
							invoke hsys.alloc
							if r0 ~= 0 then
								mem64[r0 + defs.SourceDigest.source_ptr] = s_cur
								mem64[r0 + defs.SourceDigest.source_len] = s_end
								t0 = mem64[stack + frame.hptr]
								mem64[t0 + defs.ModCacheEntry.hash_ptr] = r0
							end
						end
						r0 = mem64[stack + frame.hptr]
					end
				end
				// Cache hit: clone canonical Sym headers & share TypeDesc IDs (diamond identity!)
				mem64[stack + frame.hptr] = r0
				a0 = mem64[r0 + 16]
				mem64[stack + frame.cached_mod] = a0
				a1 := s_mod
				a2 = 0
				t0 = mem64[state + defs.State.import_depth]
				if t0 == 0 then
					t0 = mem64[state + defs.State.iface_building]
					if t0 == 0 then
						a2 = 1
					end
				end
				a3 := s_line
				invoke clone_cached_members
				// Also copy sub-import alias list onto s_mod.aux
				a0 = mem64[stack + frame.cached_mod]
				invoke sema.sym_ptr
				a1 = mem64[r0 + defs.Sym.aux]
				a0 := s_mod
				invoke sema.sym_ptr
				mem64[r0 + defs.Sym.aux] = a1
				a0 = mem64[stack + frame.hptr]
				a1 := s_mod
				invoke interop_iface.iface_edge
				r0 = 1
				goto .ret
			end

			// Cache miss: read .asm file from disk now
			a0 = mem64[stack + frame.rpath]
			invoke hsys.read_file
			if r0 == 0 then
				r0 = 0
				goto .ret
			end
			mem64[stack + frame.buf_start] = r0
			s_cur := r0
			s_end := r0
			s_end += r1

			// Detect Hydro provenance marker once per imported .asm buffer (enables >6-param xargs interop)
			a0 := s_cur
			a1 := s_end
			invoke buf_has_hydro_prov
			mem64[stack + frame.has_prov] = r0

			// Retain exact raw bytes for the deferred provenance digest (none for shadow ABI clobber probes)
			t0 = mem64[state + defs.State.shadow_probe]
			if t0 ~= 0 then
				t0 = 0
				mem64[stack + frame.hptr] = t0
			else
				a0 = defs.SourceDigest.SIZE
				invoke hsys.alloc
				mem64[stack + frame.hptr] = r0
				t1 = mem64[stack + frame.buf_start]
				mem64[r0 + defs.SourceDigest.source_ptr] = t1
				t0 := s_end
				t0 -= t1
				mem64[r0 + defs.SourceDigest.source_len] = t0
			end

			// Ensure unified mod_cache is allocated
			t0 = mem64[state + defs.State.mod_cache]
			if t0 == 0 then
				movi @a0, MOD_CACHE_INIT * 64
				invoke hsys.alloc
				mem64[state + defs.State.mod_cache] = r0
				movi @t0, MOD_CACHE_INIT
				mem64[state + defs.State.mod_cache_cap] = t0
			end

			// Grow mod_cache geometrically if full
			t1 = mem64[state + defs.State.mod_cache_cnt]
			t0 = mem64[state + defs.State.mod_cache_cap]
			if t1 >=u t0 then
				t0 <<= 1
				mem64[state + defs.State.mod_cache_cap] = t0
				a0 := t0
				a0 <<= 6
				invoke hsys.alloc
				s_lstart := r0
				a0 = mem64[state + defs.State.mod_cache]
				a1 = mem64[state + defs.State.mod_cache_cnt]
				a1 <<= 6
				a2 = 0
				while a2 <u a1 do
					t0 = mem64[a0 + a2]
					mem64[s_lstart + a2] = t0
					a2 += 8
				end
				mem64[state + defs.State.mod_cache] = s_lstart
			end

			// Register in-progress cache entry (store 1-based cidx!)
			t1 = mem64[state + defs.State.mod_cache_cnt]
			t0 := t1
			t0 <<= 6
			a0 = mem64[state + defs.State.mod_cache]
			t0 += a0
			a0 = mem64[stack + frame.rpath]
			mem64[t0 + defs.ModCacheEntry.path_ptr] = a0
			a0 = mem64[stack + frame.rlen]
			mem64[t0 + defs.ModCacheEntry.path_len] = a0
			mem64[t0 + defs.ModCacheEntry.mod_sym] = s_mod
			a0 = 1
			mem64[t0 + defs.ModCacheEntry.in_prog] = a0
			a0 = 0
			mem64[t0 + defs.ModCacheEntry.packed_ver] = a0
			a0 = defs.MOD_KIND_ASM
			mem64[t0 + defs.ModCacheEntry.kind] = a0
			a0 = mem64[stack + frame.hptr]
			mem64[t0 + defs.ModCacheEntry.hash_ptr] = a0
			a0 = mem64[state + defs.State.target_abi]
			mem64[t0 + defs.ModCacheEntry.target_abi] = a0
			a0 := t1
			t1 += 1
			mem64[state + defs.State.mod_cache_cnt] = t1
			mem64[stack + frame.cidx] = t1
			invoke mod_ht_insert
			a0 = mem64[stack + frame.cidx]
			invoke interop_iface.iface_begin
			mem64[stack + frame.iface_prev] = r0

			// Save importer src_path & enter .asm file's directory context
			t0 = mem64[state + defs.State.src_path]
			mem64[stack + frame.sv_spath] = t0
			t0 = mem64[state + defs.State.import_depth]
			t0 += 1
			mem64[state + defs.State.import_depth] = t0
			t0 = mem64[stack + frame.rpath]
			mem64[state + defs.State.src_path] = t0

			// Zero stack-allocated ScanOut (64B)
			addr_stack @t1, frame.scan_out
			t0 = 0
			mem64[t1 + 0] = t0
			mem64[t1 + 8] = t0
			mem64[t1 + 16] = t0
			mem64[t1 + 24] = t0
			mem64[t1 + 32] = t0
			mem64[t1 + 40] = t0
			mem64[t1 + 48] = t0
			mem64[t1 + 56] = t0

			// Pass 1 (single full-buffer scan): structs, consts, enums, sub-imports, aliases,
			// module_version, `// hydro: function` slices, and `contract`/`dll_import` spans.
			a0 := s_cur
			a1 := s_end
			a2 := s_mod
			a3 := s_line
			addr_stack @a4, frame.scan_out
			invoke scan_asm_structs
			mem64[stack + frame.alias_head] = r0

			// Pass 2: Parse ONLY recorded `// hydro: function` slices (all local & sub-imported structs already resolved!)
			t0 = 0
			mem64[stack + frame.hidx] = t0
		.hline_loop:
			addr_stack @t1, frame.scan_out
			t0 = mem64[stack + frame.hidx]
			a0 = mem64[t1 + ScanOut.hlines_cnt]
			if t0 >=u a0 then
				goto .hlines_done
			end
			a1 = mem64[t1 + ScanOut.hlines_ptr]
			t1 := t0
			t1 <<= 5
			t1 += a1
			t0 += 1
			mem64[stack + frame.hidx] = t0
			a0 = mem64[t1]
			a1 = mem64[t1 + 8]
			a2 := s_mod
			a3 = mem64[t1 + 16]
			a4 = mem64[stack + frame.has_prov]
			invoke parse_hydro_line
			goto .hline_loop
		.hlines_done:

			// Pass 3: Apply clobbers from ONLY recorded `contract`/`dll_import` spans + finalize
			addr_stack @t1, frame.scan_out
			a0 = mem64[t1 + ScanOut.cspans_ptr]
			a1 = mem64[t1 + ScanOut.cspans_cnt]
			a2 := s_mod
			invoke apply_contract_spans

			// Pass 4: Resolve `alias` re-exports transitively onto s_mod (functions, consts, structs)
			a0 = mem64[stack + frame.alias_head]
			if a0 ~= 0 then
				a1 := s_mod
				invoke resolve_asm_aliases
			end

			// Pass 4b: Reconstruct nested SYMK_MODULE namespaces from `// hydro: export module <path>` markers
			a0 = mem64[stack + frame.buf_start]
			a1 := s_end
			a1 -= a0
			a2 := s_mod
			invoke interop_reexp.scan_asm_export_modules

			// Pass 5: Fail-closed clobber finalization for unproven imported functions/methods (#274)
			a0 := s_mod
			invoke finalize_asm_clobbers

			addr_stack @t1, frame.scan_out
			s_lstart = mem64[t1 + ScanOut.mod_ver]

			// Restore src_path, import_depth, and mark cache entry ready (re-indexed by cidx!)
			t1 = mem64[stack + frame.cidx]
			if t1 ~= 0 then
				t1 -= 1
				t1 <<= 6
				t0 = mem64[state + defs.State.mod_cache]
				t0 += t1
				a0 = 0
				mem64[t0 + 24] = a0
				mem64[t0 + 32] = s_lstart
			end
			t0 = mem64[state + defs.State.import_depth]
			t0 -= 1
			mem64[state + defs.State.import_depth] = t0
			t0 = mem64[stack + frame.sv_spath]
			mem64[state + defs.State.src_path] = t0
			a0 = mem64[stack + frame.cidx]
			a1 = mem64[stack + frame.iface_prev]
			a2 := s_mod
			invoke interop_iface.iface_end
			r0 = 1
		.ret:
		end
		ret
	end

// ---- SemVer Module Version Caret Validation ----

// semver_caret_matches(mod_ver: arg0, req_ver: arg1) -> ok: ret0 (1/0)
align 4
semver_caret_matches:
	do
		let mod_ver @ abi.arg0, req_ver @ abi.arg1, r0 @ abi.ret0
		let mv @ abi.t0, rv @ abi.t1, diff @ abi.arg2
		// Left-align the three u16 components, discarding non-version bits.
		mv := mod_ver
		rv := req_ver
		mv <<= 16
		rv <<= 16
		if mv <u rv then
			r0 = 0
			ret
		end
		// Caret compatibility fixes the prefix through the first nonzero component.
		diff := mv
		diff ^= rv
		mv := rv
		mv >>= 48
		if mv ~= 0 then
			diff >>= 48
		else
			rv >>= 32
			if rv ~= 0 then
				diff >>= 32
			end
		end
		if diff == 0 then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

// buf_app_cstr(buf: arg0, pos: arg1, cap: arg2, cstr: arg3) -> new_pos: ret0
align 4
buf_app_cstr:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, src @ abi.arg3
		let buf @ abi.arg4, t0 @ abi.t0, r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		repeat
			t0:32 = mem8[src]
			if t0:32 == 0 then
				break
			end
			if r0 >=u cap then
				break
			end
			mem8[buf + r0] = t0
			r0 += 1
			src += 1
		until t0:32 == 0
		t0 = 0
		mem8[buf + r0] = t0
		ret
	end

// buf_app_slice(buf: arg0, pos: arg1, cap: arg2, ptr: arg3, len: arg4) -> new_pos: ret0
align 4
buf_app_slice:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, ptr @ abi.arg3, len @ abi.arg4
		let buf @ abi.arg5, idx @ abi.t0, bval @ abi.t1, r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		idx = 0
		while idx <u len do
			if r0 >=u cap then
				break
			end
			bval:32 = mem8[ptr + idx]
			mem8[buf + r0] = bval
			r0 += 1
			idx += 1
		end
		bval = 0
		mem8[buf + r0] = bval
		ret
	end

// buf_app_u16(buf: arg0, pos: arg1, cap: arg2, val: arg3) -> new_pos: ret0
align 4
buf_app_u16:
	do
		let buf_in @ abi.arg0, pos_in @ abi.arg1, cap @ abi.arg2, val @ abi.arg3
		let buf @ abi.arg4, started @ abi.arg5, dig @ abi.t0, p10 @ abi.t1
		let r0 @ abi.ret0
		buf := buf_in
		r0 := pos_in
		started = 0
		movi @p10, 10000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 1000
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 100
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		p10 = 10
		dig = 0
		while val >=u p10 do
			val -= p10
			dig += 1
		end
		if dig ~= 0 then
			started = 1
		end
		if started ~= 0 then
			if r0 <u cap then
				dig += '0'
				mem8[buf + r0] = dig
				r0 += 1
			end
		end
		if r0 <u cap then
			val += '0'
			mem8[buf + r0] = val
			r0 += 1
		end
		dig = 0
		mem8[buf + r0] = dig
		ret
	end

// format_ver_err(buf_384: arg0, path_ptr: arg1, path_len: arg2, mod_ver: arg3, req_ver: arg4)
align 4
format_ver_err:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		let s_buf @ abi.s0, s_pp @ abi.s1, s_pl @ abi.s2, s_mv @ abi.s3, s_rv @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64), align 16
			s_buf := a0
			s_pp := a1
			s_pl := a2
			s_mv := a3
			s_rv := a4

			a0 := s_buf
			a1 = 0
			a2 = 380
			addr.near @a3, s_sv_pfx
			invoke buf_app_cstr
			mem64[stack + frame.pos] = r0

			a0 := s_buf
			a1 = mem64[stack + frame.pos]
			a2 = 380
			a3 := s_pp
			a4 := s_pl
			invoke buf_app_slice
			mem64[stack + frame.pos] = r0

			if s_mv == 0 then
				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				addr.near @a3, s_sv_nover
				invoke buf_app_cstr
				mem64[stack + frame.pos] = r0
			else
				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				addr.near @a3, s_sv_ver
				invoke buf_app_cstr
				mem64[stack + frame.pos] = r0

				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				a3 := s_mv
				a3 >>= 32
				a3 &= 0xffff
				invoke buf_app_u16
				mem64[stack + frame.pos] = r0

				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				addr.near @a3, s_sv_dot
				invoke buf_app_cstr
				mem64[stack + frame.pos] = r0

				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				a3 := s_mv
				a3 >>= 16
				a3 &= 0xffff
				invoke buf_app_u16
				mem64[stack + frame.pos] = r0

				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				addr.near @a3, s_sv_dot
				invoke buf_app_cstr
				mem64[stack + frame.pos] = r0

				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				a3 := s_mv
				a3 &= 0xffff
				invoke buf_app_u16
				mem64[stack + frame.pos] = r0

				a0 := s_buf
				a1 = mem64[stack + frame.pos]
				a2 = 380
				addr.near @a3, s_sv_unsat
				invoke buf_app_cstr
				mem64[stack + frame.pos] = r0
			end

			a0 := s_buf
			a1 = mem64[stack + frame.pos]
			a2 = 380
			a3 := s_rv
			a3 >>= 32
			a3 &= 0xffff
			invoke buf_app_u16
			mem64[stack + frame.pos] = r0

			a0 := s_buf
			a1 = mem64[stack + frame.pos]
			a2 = 380
			addr.near @a3, s_sv_dot
			invoke buf_app_cstr
			mem64[stack + frame.pos] = r0

			a0 := s_buf
			a1 = mem64[stack + frame.pos]
			a2 = 380
			a3 := s_rv
			a3 >>= 16
			a3 &= 0xffff
			invoke buf_app_u16
			mem64[stack + frame.pos] = r0

			a0 := s_buf
			a1 = mem64[stack + frame.pos]
			a2 = 380
			addr.near @a3, s_sv_dot
			invoke buf_app_cstr
			mem64[stack + frame.pos] = r0

			a0 := s_buf
			a1 = mem64[stack + frame.pos]
			a2 = 380
			a3 := s_rv
			a3 &= 0xffff
			invoke buf_app_u16
		end
		ret
	end

// ---- Exported Entry Point ----

// load_import(import_node_id: arg0, mod_sym_id: arg1)
load_import:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0
		let s_mod @ abi.s0, s_line @ abi.s1, s_rpath @ abi.s2, s_rlen @ abi.s3, s_req @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(path_ptr: u64, path_len: u64, mod_ver: u64, pushed_root: u64, err_buf: u8[384]), align 16
			s_mod := a1
			t0 = 0
			mem64[stack + frame.pushed_root] = t0
			invoke parser.node_ptr
			s_line:32 = mem32[r0 + defs.AstNode.line]
			s_req = mem64[r0 + defs.AstNode.val]
			a1 = mem64[r0 + defs.AstNode.len]
			a0 = mem64[r0 + defs.AstNode.ptr]
			mem64[stack + frame.path_ptr] = a0
			mem64[stack + frame.path_len] = a1

			// Push root file frame onto import chain if stack is empty
			t0 = mem64[state + defs.State.imp_chain]
			if t0 == 0 then
				a0 = mem64[state + defs.State.src_path]
				if a0 ~= 0 then
					invoke hsys.strlen
					a1 := r0
					a0 = mem64[state + defs.State.src_path]
					a2 := s_line
					invoke interop_pkg.push_imp_frame
					t0 = 1
					mem64[stack + frame.pushed_root] = t0
				end
			end

			a0 = mem64[stack + frame.path_ptr]
			a1 = mem64[stack + frame.path_len]
			a2 := s_line
			invoke resolve_import_path
			if r0 == 0 then
				if r1 == 0 then
					a0 = mem64[stack + frame.path_ptr]
					a1 = mem64[stack + frame.path_len]
					a2 := s_line
					invoke _diag_missing_asm_or_open
				end
				goto .ret
			end

			s_rpath := r0
			s_rlen := r1

			// Direct .hydro module import if RESOLVED path ends with ".hydro"
			if s_rlen >=u 6 then
				a0 := s_rpath
				a0 += s_rlen
				a0 -= 6
				a1 = 6
				addr.near @a2, s_hydro_ext
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					a0 := s_rpath
					a1 := s_rlen
					a2 := s_mod
					a3 := s_line
					invoke load_hydro_import
					if r0 == 0 then
						a0 := s_line
						addr.near @a1, m_import_open
						invoke hsys.diag_err
						goto .ret
					end
					goto .chk_ver
				end
			end

			// Canonical cached .asm module import
			a0 := s_rpath
			a1 := s_rlen
			a2 := s_mod
			a3 := s_line
			invoke load_asm_import
			if r0 == 0 then
				a0 = mem64[stack + frame.path_ptr]
				a1 = mem64[stack + frame.path_len]
				a2 := s_line
				invoke _diag_missing_asm_or_open
				goto .ret
			end

		.chk_ver:
			t0 = mem64[state + defs.State.graph]
			if t0 ~= 0 then
				a0 := s_rpath
				a1 := s_rlen
				invoke graph.record_import
			end
			if s_req ~= 0 then
				a0 := s_rpath
				a1 := s_rlen
				invoke lookup_mod_cache
				t0 = 0
				if r0 ~= 0 then
					t0 = mem64[r0 + 32]
				end
				mem64[stack + frame.mod_ver] = t0
				if t0 == 0 then
					goto .ver_err
				end
				a0 := t0
				a1 := s_req
				invoke semver_caret_matches
				if r0 == 0 then
				.ver_err:
					addr_stack @a0, frame.err_buf
					a1 = mem64[stack + frame.path_ptr]
					a2 = mem64[stack + frame.path_len]
					a3 = mem64[stack + frame.mod_ver]
					a4 := s_req
					invoke format_ver_err
					a0 := s_line
					addr_stack @a1, frame.err_buf
					invoke hsys.diag_err
				end
			end
		.ret:
			t0 = mem64[stack + frame.pushed_root]
			if t0 ~= 0 then
				invoke interop_pkg.pop_imp_frame
			end
		end
		ret
	end

m_miss_asm_1: byte "cannot read '", 0
m_miss_asm_2: byte "'; canonical Hydro source '", 0
m_miss_asm_3: byte "' exists", 0
s_asm_ext_4:  byte ".asm", 0

// _diag_missing_asm_or_open(path_ptr: arg0, path_len: arg1, line: arg2)
// Diagnostic-only probe: when an .asm import is missing, check whether the .hydro sibling exists
// through the same resolver and emit a located diagnostic (never redirects).
contract _diag_missing_asm_or_open
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_diag_missing_asm_or_open:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1, s_line @ abi.s2, s_hbuf @ abi.s3, s_ec @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rpath: u64, rlen: u64, epos: u64, ebuf: u8[768]), align 16
			s_ptr := a0
			s_len := a1
			s_line := a2
			if s_len <u 4 then
				goto .fallback
			end
			a0 := s_ptr
			a0 += s_len
			a0 -= 4
			a1 = 4
			addr.near @a2, s_asm_ext_4
			invoke hsys.streq_cstr
			if r0 == 0 then
				goto .fallback
			end
			a0 := s_len
			a0 += 3
			invoke hsys.alloc
			if r0 == 0 then
				goto .fallback
			end
			s_hbuf := r0
			a0 := s_hbuf
			a1 := s_ptr
			a2 := s_len
			a2 -= 4
			invoke copy_bytes
			a0 := r0
			addr.near @a1, s_hydro_ext
			a2 = 7
			invoke copy_bytes
			s_ec = mem64[state + defs.State.err_cnt]
			a0 := s_hbuf
			a1 := s_len
			a1 += 2
			a2 := s_line
			invoke resolve_import_path
			if r0 ~= 0 then
				mem64[stack + frame.rpath] = r0
				mem64[stack + frame.rlen] = r1
				addr_stack @a0, frame.ebuf
				a1 = 0
				a2 = 760
				addr.near @a3, m_miss_asm_1
				invoke buf_app_cstr
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				a3 := s_ptr
				a4 := s_len
				invoke buf_app_slice
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				addr.near @a3, m_miss_asm_2
				invoke buf_app_cstr
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				a3 = mem64[stack + frame.rpath]
				a4 = mem64[stack + frame.rlen]
				invoke buf_app_slice
				mem64[stack + frame.epos] = r0
				addr_stack @a0, frame.ebuf
				a1 = mem64[stack + frame.epos]
				a2 = 760
				addr.near @a3, m_miss_asm_3
				invoke buf_app_cstr
				a0 := s_line
				addr_stack @a1, frame.ebuf
				invoke hsys.diag_err
				goto .ret
			end
			t0 = mem64[state + defs.State.err_cnt]
			if t0 ~= s_ec then
				goto .ret
			end
		.fallback:
			a0 := s_line
			addr.near @a1, m_import_open
			invoke hsys.diag_err
		.ret:
		end
		ret
	end

contract reset_interface_cache
	inputs    state
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
// reset_interface_cache() — releases the per-compilation module interface cache
// (interop_iface.asm). Call with the host State pinned at a compilation boundary,
// when no Hydro workspace of that compilation is still live. No-op standalone.
align 4
reset_interface_cache:
	do
		tail_invoke hsys.reset_interface_cache
	end

include once "interop_pkg.asm"
include once "interop_reexp.asm"
include once "interop_iface.asm"
include once "interop_tokens.asm"
