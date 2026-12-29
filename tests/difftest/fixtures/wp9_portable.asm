// Shared WP9 portable test harness (exposes all 44 routines: 17 core_abi + 27 core_decl)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp9_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "std/os/vm.asm" as vm
import "std/alloc/growth.hydro" as growth
include once "std/alloc/growth.hydro" as growth
emit vm.text
emit growth.text
include once "src/storage.asm" as storage
include once "src/toml.asm" as toml
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "tests/difftest/fixtures/wp9_a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp9_x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp9_core.asm" as core
include once "tests/difftest/fixtures/wp9_frames.asm" as frames
include once "tests/difftest/fixtures/wp9_ext.asm" as ext
include once "tests/difftest/fixtures/wp9_advise_contracts.asm" as advise_contracts
include once "tests/difftest/fixtures/wp9_debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp9_core_emit.asm" as core_emit
include once "src/expr.asm" as expr
include once "tests/difftest/fixtures/frag_cache.asm" as frag_cache
include once "src/core_decl.asm" as core_decl
include once "src/core_abi.asm" as core_abi

// Direct pass-throughs (<=6 args, <=2 rets)
abi_lookup_const        = core_abi.abi_lookup_const
gpu_lookup_const        = core_abi.gpu_lookup_const
abi_canon_name          = core_abi.abi_canon_name
abi_phys_reg_name       = core_abi.abi_phys_reg_name
pin_buf_app             = core_abi.pin_buf_app
pin_find                = core_abi.pin_find
pin_find_by_reg         = core_abi.pin_find_by_reg
pin_active_reg          = core_abi.pin_active_reg
err_pin_unmapped        = core_abi.err_pin_unmapped
err_pin_reserved        = core_abi.err_pin_reserved
err_pin_alias_conflict  = core_abi.err_pin_alias_conflict
is_cmp_op               = core_decl.is_cmp_op
eval_cmp_i128           = core_decl.eval_cmp_i128
is_end_closed_opener    = core_decl.is_end_closed_opener
lookup_prim_type        = core_decl.lookup_prim_type
make_tag_variant_path   = core_decl.make_tag_variant_path
make_gpu_abi_combo_path = core_decl.make_gpu_abi_combo_path
// probe_dir_variants wrapped below so sys.read_file gets a real 16 MiB+ mmap arena (required under qemu-aarch64)
resolve_inc_path        = core_decl.resolve_inc_path
add_inc_dir             = core_decl.add_inc_dir
add_cli_define          = core_decl.add_cli_define
find_region             = core_decl.find_region
find_or_create_region   = core_decl.find_or_create_region
validate_asserts        = core_decl.validate_asserts
emit_region_into_current = core_decl.emit_region_into_current

// ---- Multi-return & Lex-driven Wrappers ----

align 4
probe_dir_variants:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
        let s_dir @ abi.s0, s_cands @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_dir = a0
            s_cands = a1
            if_arch aarch64
                mov x0, 0
                movi x1, 16 * 1024 * 1024 + 65536
                mov x2, 3
                mov x3, 0x22
                mov x4, -1
                mov x5, 0
                mov x8, 222
                svc 0
                mov @t0, x0
            elseif_arch x86
                mov eax, 9
                xor edi, edi
                mov esi, 16 * 1024 * 1024 + 65536
                mov edx, 3
                mov r10d, 0x22
                mov r8, -1
                xor r9d, r9d
                syscall
                mov @t0, rax
            end
            mem64[state + sapphire.ST_ARENA_CUR] = t0
            movi @t1, 16 * 1024 * 1024 + 65536
            t0 += t1
            mem64[state + sapphire.ST_ARENA_END] = t0
            a0 = s_dir
            a1 = s_cands
            invoke core_decl.probe_dir_variants
        end
        ret
    end

align 4
// w_abi_resolve_role(arg0=role_name, arg1=out[32]) -> ret0=kind
w_abi_resolve_role:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let outp @ abi.s0
        frame save abi.lr, abi.s0, align 16
            outp = a1
            invoke core_abi.abi_resolve_role
            mem64[outp + 0] = r0
            mem64[outp + 8] = a1
            mem64[outp + 16] = a2
            mem64[outp + 24] = a3
        end
        ret
    end

align 4
// w_parse_contract_reg_num(arg0=name, arg1=out[24]) -> ret0=ok
w_parse_contract_reg_num:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let outp @ abi.s0
        frame save abi.lr, abi.s0, align 16
            outp = a1
            invoke core_abi.parse_contract_reg_num
            mem64[outp + 0] = r0
            mem64[outp + 8] = a1
            mem64[outp + 16] = a2
        end
        ret
    end

align 4
// w_parse_contract_reg_list(arg0=src_cstr, arg1=allow_flags, arg2=out[32]) -> ret0=flags_seen
// out: [gp_mask, vec_mask, err_count, pos]
w_parse_contract_reg_list:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let src @ abi.s0, allow @ abi.s1, outp @ abi.s2, slen @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pos: u64, gp: u64, vec: u64, crla: u64[8]), align 16
            src = a0
            allow = a1
            outp = a2
            t0 = 0
            mem64[stack + frame.pos] = t0
            mem64[stack + frame.gp] = t0
            mem64[stack + frame.vec] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            mem64[stack + frame.crla + core_abi.CRLA_ALLOW_FLAGS] = allow
            mem64[stack + frame.crla + core_abi.CRLA_TOKS] = r0
            mem64[stack + frame.crla + core_abi.CRLA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.crla + core_abi.CRLA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.crla + core_abi.CRLA_FILE] = t0
            t0 = 1
            mem64[stack + frame.crla + core_abi.CRLA_LINE] = t0
            addr_stack @t0, frame.gp
            mem64[stack + frame.crla + core_abi.CRLA_GP_PTR] = t0
            addr_stack @t0, frame.vec
            mem64[stack + frame.crla + core_abi.CRLA_VEC_PTR] = t0
            addr_stack @a0, frame.crla
            invoke core_abi.parse_contract_reg_list
            t0 = mem64[stack + frame.gp]
            mem64[outp + 0] = t0
            t0 = mem64[stack + frame.vec]
            mem64[outp + 8] = t0
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 16] = t0
            t0 = mem64[stack + frame.pos]
            mem64[outp + 24] = t0
        end
        ret
    end

align 4
// w_parse_contract_decl(arg0=src_cstr, arg1=out[88]) -> ret0=contract_len
// out: [in_mask, in_vec, out_mask, out_vec, clob_mask, clob_vec, smax, snet, flags, err_count, contract_len]
w_parse_contract_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64, cda: u64[7]), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            t0 = 0
            mem64[stack + frame.cda + core_abi.CDA_MOD] = t0
            t0 = -1
            mem64[stack + frame.cda + core_abi.CDA_SCOPE] = t0
            mem64[stack + frame.cda + core_abi.CDA_TOKS] = r0
            mem64[stack + frame.cda + core_abi.CDA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.cda + core_abi.CDA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.cda + core_abi.CDA_FILE] = t0
            t0 = 1
            mem64[stack + frame.cda + core_abi.CDA_LINE] = t0
            addr_stack @a0, frame.cda
            invoke core_abi.parse_contract_decl
            t1 = mem64[state + sapphire.ST_CONTRACT_LEN]
            if t1 >s 0 then
                t0 = mem64[state + sapphire.ST_CONTRACTS]
                a0 = mem64[t0 + sapphire.CT_IN_MASK]
                mem64[outp + 0] = a0
                a0 = mem64[t0 + sapphire.CT_IN_VEC]
                mem64[outp + 8] = a0
                a0 = mem64[t0 + sapphire.CT_OUT_MASK]
                mem64[outp + 16] = a0
                a0 = mem64[t0 + sapphire.CT_OUT_VEC]
                mem64[outp + 24] = a0
                a0 = mem64[t0 + sapphire.CT_CLOB_MASK]
                mem64[outp + 32] = a0
                a0 = mem64[t0 + sapphire.CT_CLOB_VEC]
                mem64[outp + 40] = a0
                a0 = mem64[t0 + sapphire.CT_STACK_MAX]
                mem64[outp + 48] = a0
                a0 = mem64[t0 + sapphire.CT_STACK_NET]
                mem64[outp + 56] = a0
                a0 = mem64[t0 + sapphire.CT_FLAGS]
                mem64[outp + 64] = a0
            end
            a0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 72] = a0
            mem64[outp + 80] = t1
            r0 = t1
        end
        ret
    end

align 4
// w_parse_dll_import(arg0=src_cstr, arg1=out[16]) -> ret0=pft_calls
// out: [pft_calls, err_count]
w_parse_dll_import:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64, dia: u64[8]), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            t0 = 0
            mem64[stack + frame.dia + core_abi.DIA_MOD] = t0
            t0 = -1
            mem64[stack + frame.dia + core_abi.DIA_SCOPE] = t0
            t0 = 64
            mem64[stack + frame.dia + core_abi.DIA_BITS] = t0
            mem64[stack + frame.dia + core_abi.DIA_TOKS] = r0
            mem64[stack + frame.dia + core_abi.DIA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.dia + core_abi.DIA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.dia + core_abi.DIA_FILE] = t0
            t0 = 1
            mem64[stack + frame.dia + core_abi.DIA_KW_LINE] = t0
            addr_stack @a0, frame.dia
            invoke core_abi.parse_dll_import
            r0 = mem64[state + sapphire.ST_PFT_CALLS]
            mem64[outp + 0] = r0
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 8] = t0
        end
        ret
    end

align 4
// w_parse_pin_decl(arg0=src_cstr, arg1=out[64]) -> ret0=pin_len
// out: [pin_len, err_count, regs[0..5]]
w_parse_pin_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = 1
            invoke core_abi.parse_pin_decl
            t1 = mem64[state + sapphire.ST_PIN_LEN]
            mem64[outp + 0] = t1
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 8] = t0
            if t1 >s 0 then
                t0 = mem64[state + sapphire.ST_PINS]
                a0 = mem64[t0 + core_abi.PIN_REGS + 0]
                mem64[outp + 16] = a0
                a0 = mem64[t0 + core_abi.PIN_REGS + 8]
                mem64[outp + 24] = a0
                a0 = mem64[t0 + core_abi.PIN_REGS + 16]
                mem64[outp + 32] = a0
                a0 = mem64[t0 + core_abi.PIN_REGS + 24]
                mem64[outp + 40] = a0
                a0 = mem64[t0 + core_abi.PIN_REGS + 32]
                mem64[outp + 48] = a0
                a0 = mem64[t0 + core_abi.PIN_REGS + 40]
                mem64[outp + 56] = a0
            end
            r0 = t1
        end
        ret
    end

align 4
// w_find_cli_define(arg0=spec_to_add, arg1=query, arg2=out[24]) -> ret0=found
w_find_cli_define:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let query @ abi.s0, outp @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            query = a1
            outp = a2
            if a0 ~= 0 then
                invoke core_decl.add_cli_define
            end
            a0 = query
            invoke core_decl.find_cli_define
            mem64[outp + 0] = r0
            mem64[outp + 8] = a1
            mem64[outp + 16] = a2
            r0 = a2
        end
        ret
    end

align 4
// w_eval_arch_cond(arg0=src_cstr, arg1=cur_bits) -> ret0=1/0
w_eval_arch_cond:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, cbits @ abi.s1, slen @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64), align 16
            src = a0
            cbits = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = cbits
            a5 = 1
            invoke core_decl.eval_arch_cond
        end
        ret
    end

align 4
// w_eval_abi_cond(arg0=src_cstr) -> ret0=1/0
w_eval_abi_cond:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, slen @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(pos: u64), align 16
            src = a0
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = 1
            invoke core_decl.eval_abi_cond
        end
        ret
    end

align 4
// w_eval_gpu_cond(arg0=src_cstr) -> ret0=1/0
w_eval_gpu_cond:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, slen @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(pos: u64), align 16
            src = a0
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = 1
            invoke core_decl.eval_gpu_cond
        end
        ret
    end

align 4
// w_eval_const_cond(arg0=src_cstr) -> ret0=1/0
w_eval_const_cond:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, slen @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(pos: u64), align 16
            src = a0
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = 0
            a5 = -1
            invoke core_decl.eval_const_cond
        end
        ret
    end

align 4
// w_add_const_int(arg0=name, arg1=lo, arg2=hi) -> ret0=sym_len, ret1=err_count
w_add_const_int:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        frame save abi.lr, locals(acia: u64[7]), align 16
            t0 = 0
            mem64[stack + frame.acia + core_decl.ACIA_MOD] = t0
            t0 = -1
            mem64[stack + frame.acia + core_decl.ACIA_SCOPE] = t0
            mem64[stack + frame.acia + core_decl.ACIA_NAME] = a0
            mem64[stack + frame.acia + core_decl.ACIA_LO] = a1
            mem64[stack + frame.acia + core_decl.ACIA_HI] = a2
            addr.near @t0, f_test
            mem64[stack + frame.acia + core_decl.ACIA_FILE] = t0
            t0 = 1
            mem64[stack + frame.acia + core_decl.ACIA_LINE] = t0
            addr_stack @a0, frame.acia
            invoke core_decl.add_const_int
            r0 = mem64[state + sapphire.ST_SYM_LEN]
            r1 = mem64[state + sapphire.ST_ERR_COUNT]
        end
        ret
    end

align 4
// w_parse_struct_decl(arg0=src_cstr, arg1=out[64]) -> ret0=sym_len
// out: [sym_len, err_count, cb_calls, sym0..4 lo values]
w_parse_struct_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2, idx @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pos: u64, dba: u64[8]), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            t0 = 0
            mem64[stack + frame.dba + core_decl.DBA_MOD] = t0
            t0 = -1
            mem64[stack + frame.dba + core_decl.DBA_SCOPE] = t0
            t0 = 64
            mem64[stack + frame.dba + core_decl.DBA_BITS] = t0
            mem64[stack + frame.dba + core_decl.DBA_TOKS] = r0
            mem64[stack + frame.dba + core_decl.DBA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.dba + core_decl.DBA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.dba + core_decl.DBA_FILE] = t0
            t0 = 1
            mem64[stack + frame.dba + core_decl.DBA_KW_LINE] = t0
            addr_stack @a0, frame.dba
            invoke core_decl.parse_struct_decl
            slen = mem64[state + sapphire.ST_SYM_LEN]
            mem64[outp + 0] = slen
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 8] = t0
            t0 = mem64[state + sapphire.ST_CB_CALLS]
            mem64[outp + 16] = t0
            idx = 0
            while idx <s slen do
                if idx >=s 5 then
                    goto .wsd_done
                end
                a0 = idx
                invoke core.sym_ptr
                t0 = mem64[r0 + sapphire.SM_ADDR]
                t1 = mem64[t0 + sapphire.EX_LO]
                a1 = idx
                a1 += 3
                mem64[outp + a1 * 8] = t1
                idx += 1
            end
        .wsd_done:
            r0 = slen
        end
        ret
    end

align 4
// w_parse_enum_decl(arg0=src_cstr, arg1=out[80]) -> ret0=sym_len
// out: [sym_len, err_count, (lo, hi) for first 4 syms]
w_parse_enum_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2, idx @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pos: u64, dba: u64[8]), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            t0 = 0
            mem64[stack + frame.dba + core_decl.DBA_MOD] = t0
            t0 = -1
            mem64[stack + frame.dba + core_decl.DBA_SCOPE] = t0
            t0 = 64
            mem64[stack + frame.dba + core_decl.DBA_BITS] = t0
            mem64[stack + frame.dba + core_decl.DBA_TOKS] = r0
            mem64[stack + frame.dba + core_decl.DBA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.dba + core_decl.DBA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.dba + core_decl.DBA_FILE] = t0
            t0 = 1
            mem64[stack + frame.dba + core_decl.DBA_KW_LINE] = t0
            addr_stack @a0, frame.dba
            invoke core_decl.parse_enum_decl
            slen = mem64[state + sapphire.ST_SYM_LEN]
            mem64[outp + 0] = slen
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 8] = t0
            idx = 0
            while idx <s slen do
                if idx >=s 4 then
                    goto .wed_done
                end
                a0 = idx
                invoke core.sym_ptr
                t0 = mem64[r0 + sapphire.SM_ADDR]
                t1 = mem64[t0 + sapphire.EX_LO]
                a1 = idx
                a1 <<= 1
                a1 += 2
                mem64[outp + a1 * 8] = t1
                t1 = mem64[t0 + sapphire.EX_HI]
                a1 += 1
                mem64[outp + a1 * 8] = t1
                idx += 1
            end
        .wed_done:
            r0 = slen
        end
        ret
    end

align 4
// w_record_and_validate_assert(arg0=lhs_lo, arg1=op, arg2=rhs_lo, arg3=no_dollar) -> ret0=err_count, ret1=as_stmt
w_record_and_validate_assert:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let op @ abi.s0, rhs_v @ abi.s1, nodol @ abi.s2, lhs_ex @ abi.s3, rhs_ex @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(raa: u64[8]), align 16
            op = a1
            rhs_v = a2
            nodol = a3
            a1 = 0
            a2 = 1
            addr.near @a3, f_test
            invoke expr.make_int
            lhs_ex = r0
            rhs_ex = 0
            if op ~= 0 then
                a0 = rhs_v
                a1 = 0
                a2 = 1
                addr.near @a3, f_test
                invoke expr.make_int
                rhs_ex = r0
            end
            t0 = 0
            mem64[stack + frame.raa + core_decl.RAA_MOD] = t0
            t0 = -1
            mem64[stack + frame.raa + core_decl.RAA_SCOPE] = t0
            mem64[stack + frame.raa + core_decl.RAA_LHS] = lhs_ex
            mem64[stack + frame.raa + core_decl.RAA_OP] = op
            mem64[stack + frame.raa + core_decl.RAA_RHS] = rhs_ex
            t0 = 1
            mem64[stack + frame.raa + core_decl.RAA_LINE] = t0
            addr.near @t0, f_test
            mem64[stack + frame.raa + core_decl.RAA_FILE] = t0
            mem64[stack + frame.raa + core_decl.RAA_NO_DOLLAR] = nodol
            addr_stack @a0, frame.raa
            invoke core_decl.record_assert
            invoke core_decl.validate_asserts
            r0 = mem64[state + sapphire.ST_ERR_COUNT]
            t0 = mem64[state + sapphire.ST_ASSERTS]
            r1 = mem64[t0 + sapphire.AS_STMT]
        end
        ret
    end

align 4
// w_parse_reserve_type(arg0=src_cstr, arg1=out[24]) -> ret0=ok
w_parse_reserve_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = 0
            invoke core_decl.parse_reserve_type
            mem64[outp + 0] = r0
            mem64[outp + 8] = a1
            mem64[outp + 16] = a2
            r0 = a2
        end
        ret
    end

align 4
// w_region_params_and_bind(arg0=decl_src, arg1=emit_src, arg2=out[24]) -> ret0=bind_ok
// out: [param_cnt, bind_ok, err_count]
w_region_params_and_bind:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let dsrc @ abi.s0, esrc @ abi.s1, outp @ abi.s2, rid @ abi.s3, slen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, brpa: u64[7]), align 16
            dsrc = a0
            esrc = a1
            outp = a2
            a0 = 0
            addr.near @a1, s_reg
            invoke core_decl.find_or_create_region
            rid = r0

            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = dsrc
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = dsrc
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            invoke core_decl.parse_region_params
            mem64[outp + 0] = r1
            a3 = r1
            a2 = r0
            a0 = rid
            invoke core.reg_ptr
            mem64[r0 + sapphire.RG_PARAMS] = a2
            mem64[r0 + sapphire.RG_PARAM_LEN] = a3

            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = esrc
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = esrc
            a2 = slen
            invoke lexer.lex_source
            mem64[stack + frame.brpa + core_decl.BRPA_TOKS] = r0
            mem64[stack + frame.brpa + core_decl.BRPA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.brpa + core_decl.BRPA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.brpa + core_decl.BRPA_FILE] = t0
            mem64[stack + frame.brpa + core_decl.BRPA_RID] = rid
            t0 = 0
            mem64[stack + frame.brpa + core_decl.BRPA_MOD] = t0
            t0 = -1
            mem64[stack + frame.brpa + core_decl.BRPA_SCOPE] = t0
            addr_stack @a0, frame.brpa
            invoke core_decl.bind_region_params
            mem64[outp + 8] = r0
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 16] = t0
        end
        ret
    end

align 4
// w_parse_region_attrs(arg0=src_cstr, arg1=out[56]) -> ret0=ok
// out: [ok, reqs, align_val, has_attrs, elf_attrs, has_addr_expr, err_count]
w_parse_region_attrs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, outp @ abi.s1, slen @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = src
            invoke sys.strlen
            slen = r0
            addr.near @a0, f_test
            a1 = src
            a2 = slen
            invoke lexer.lex_source
            a1 = r1
            a0 = r0
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            a4 = 0
            a5 = -1
            invoke core_decl.parse_region_attrs
            mem64[outp + 0] = r0
            mem64[outp + 8] = a1
            mem64[outp + 16] = a2
            mem64[outp + 24] = a3
            mem64[outp + 32] = a4
            if a5 ~= 0 then
                t0 = 1
            else
                t0 = 0
            end
            mem64[outp + 40] = t0
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 48] = t0
        end
        ret
    end

align 4
// w_emit_region(arg0=rid, arg1=out[56]) -> ret0=stmt_len
// out: [stmt_len, assert_len, mcase_len, marm_len, rmc_last_file, org_blocked, marm_cmp_start]
w_emit_region:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let outp @ abi.s0
        frame save abi.lr, abi.s0, align 16
            outp = a1
            invoke core_decl.emit_region_into_current
            r0 = mem64[state + sapphire.ST_STMT_LEN]
            mem64[outp + 0] = r0
            t0 = mem64[state + sapphire.ST_ASSERT_LEN]
            mem64[outp + 8] = t0
            t0 = mem64[state + sapphire.ST_MCASE_LEN]
            mem64[outp + 16] = t0
            t0 = mem64[state + sapphire.ST_MARM_LEN]
            mem64[outp + 24] = t0
            t0 = mem64[state + sapphire.ST_RMC_LAST_FILE]
            mem64[outp + 32] = t0
            t0 = mem64[state + sapphire.ST_ORG_BLOCKED]
            mem64[outp + 40] = t0
            t1 = 0
            t0 = mem64[state + sapphire.ST_MARMS]
            if t0 ~= 0 then
                t1 = mem64[t0 + sapphire.MAM_CMP_START]
            end
            mem64[outp + 48] = t1
        end
        ret
    end

f_test: byte "test.asm", 0
s_reg:  byte "r0", 0

align 4
// w_pin_buf_app(arg0=cur, arg1=cap, arg2=src_or_empty_null) -> ret0=len_written
w_pin_buf_app:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let base @ abi.s0
        frame save abi.lr, abi.s0, align 16
            base = a0
            a1 += a0
            invoke core_abi.pin_buf_app
            r0 -= base
        end
        ret
    end

align 4
// w_err_pin_reserved(arg0=file, arg1=line, arg2=rnum, arg3=role_cstr_or_empty, arg4=pname)
w_err_pin_reserved:
    do
        let a3 @ abi.arg3, t0 @ abi.t0
        frame save abi.lr, align 16
            t0:32 = mem8[a3]
            if t0:32 == 0 then
                a3 = 0
            end
            invoke core_abi.err_pin_reserved
        end
        ret
    end
