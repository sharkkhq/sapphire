// Shared WP11 portable test harness (exposes all routines in src/core.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp11_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "std/os/vm.asm" as vm
import "std/alloc/growth.hydro" as growth
include once "std/alloc/growth.hydro" as growth
emit vm.text
emit growth.text
include once "src/storage.asm" as storage
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "src/lexer.asm" as lexer
include once "src/expr.asm" as expr
include once "tests/difftest/fixtures/wp11/stubs_core_abi.asm" as core_abi
include once "tests/difftest/fixtures/wp11/stubs_core_decl.asm" as core_decl
include once "tests/difftest/fixtures/wp11/stubs_linkplan.asm" as linkplan
include once "tests/difftest/fixtures/wp11/stubs_dbg.asm" as debug_info
include once "tests/difftest/fixtures/wp11/stubs_frames.asm" as frames
include once "tests/difftest/fixtures/wp11/stubs_ext.asm" as ext
include once "tests/difftest/fixtures/wp11/stubs_shdr.asm" as shdr
include once "tests/difftest/fixtures/wp11/stubs_enc_a64.asm" as a64_enc
include once "tests/difftest/fixtures/wp11/stubs_enc_x86.asm" as x86_enc
include once "tests/difftest/fixtures/wp11/hydro_paths.asm" as hydro_paths
include once "tests/difftest/fixtures/wp11/direct_lower.asm" as direct_lower
include once "tests/difftest/fixtures/wp11/interop.asm" as interop
include once "src/core.asm" as core

mod_ptr                = core.mod_ptr
sym_ptr                = core.sym_ptr
stmt_ptr               = core.stmt_ptr
reg_ptr                = core.reg_ptr
cur_stmt_count         = core.cur_stmt_count
cur_stmt_ptr           = core.cur_stmt_ptr
mark_org_blocked       = core.mark_org_blocked
emit_obj_reloc         = core.emit_obj_reloc
symbol_needs_reloc     = core.symbol_needs_reloc
is_directive           = core.is_directive
is_reserved            = core.is_reserved
find_mod_alias         = core.find_mod_alias
bind_mod_alias         = core.bind_mod_alias
find_mod_by_canon_name = core.find_mod_by_canon_name
fmt_mod_disambig       = core.fmt_mod_disambig
alloc_unique_mod_name  = core.alloc_unique_mod_name
find_mod_in_scope      = core.find_mod_in_scope
find_mod_by_name       = core.find_mod_by_name
find_ordinary_sym      = core.find_ordinary_sym
find_local_sym         = core.find_local_sym
resolve_alias_sym      = core.resolve_alias_sym
add_sym                = core.add_sym
add_stmt               = core.add_stmt
create_priv_label      = core.create_priv_label
place_priv_label       = core.place_priv_label
emit_insn_stmt         = core.emit_insn_stmt
define_user_label      = core.define_user_label
reset_const_caches     = core.reset_const_caches
skip_eol               = core.skip_eol
expect_eol             = core.expect_eol
layout_address_regions = core.layout_address_regions

// Helper: mmap scratch arena (2 MiB + both symbol hash tables) + allocate core tables inside state
align 4
_wp11_init_tables:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            if_arch aarch64
                mov x0, 0
                movi x1, 2097152 + 8 * core.SYM_HT_CAP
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
                mov esi, 2097152 + 8 * core.SYM_HT_CAP
                mov edx, 3
                mov r10d, 0x22
                mov r8, -1
                xor r9d, r9d
                syscall
                mov @t0, rax
            end
            mem64[state + sapphire.ST_ARENA_CUR] = t0
            movi @t1, 2097152 + 8 * core.SYM_HT_CAP
            t0 += t1
            mem64[state + sapphire.ST_ARENA_END] = t0
            movi @a0, 32 * sapphire.MOD_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_MODS] = r0
            movi @a0, 256 * sapphire.SM_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_SYMS] = r0
            movi @a0, 256 * sapphire.SN_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_STMTS] = r0
            movi @a0, 32 * sapphire.RG_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_REGIONS] = r0
            movi @a0, 64 * sapphire.ED_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_EXPORTS] = r0
            movi @a0, 65536
            invoke sys.alloc
            mem64[state + sapphire.ST_TMP_BUF] = r0
            movi @a0, core.SYM_HT_CAP * 4
            invoke sys.alloc
            mem64[state + sapphire.ST_SYM_HT] = r0
            movi @a0, core.SYM_HT_CAP * 4
            invoke sys.alloc
            mem64[state + sapphire.ST_LOC_HT] = r0
            t0 = -1
            mem64[state + sapphire.ST_ACT_REG] = t0
            mem64[state + sapphire.ST_EVAL_REGION] = t0
            mem64[state + sapphire.ST_EMIT_REG] = t0
            mem64[state + sapphire.ST_CUR_SCOPE] = t0
            mem64[state + sapphire.ST_EV_RSYM] = t0
            mem64[state + sapphire.ST_EV_RREG] = t0
        end
        ret
    end

align 4
// w_try_eval_region_param(Expr* @ a0, out[40] @ a1) -> found
w_try_eval_region_param:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_out = a1
            invoke core.try_eval_region_param
            mem64[s_out] = r0
            mem64[s_out + 8] = a1
            mem64[s_out + 16] = a2
            mem64[s_out + 24] = a3
            mem64[s_out + 32] = a4
            r0 = a4
        end
        ret
    end

align 4
// w_resolve_sym(Expr* @ a0, out[32] @ a1) -> ok
w_resolve_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, s_out @ abi.s0, s_ex @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ex = a0
            s_out = a1
            invoke _wp11_alloc_hts
            a0 = s_ex
            invoke core.resolve_sym
            mem64[s_out] = r0
            mem64[s_out + 8] = a1
            mem64[s_out + 16] = a2
            mem64[s_out + 24] = a3
            r0 = a3
        end
        ret
    end

align 4
// w_eval_layout_int(Expr* @ a0, mod @ a1, scope @ a2, out[24] @ a3) -> ok
w_eval_layout_int:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_out = a3
            invoke core.eval_layout_int
            mem64[s_out] = r0
            mem64[s_out + 8] = a1
            mem64[s_out + 16] = a2
            r0 = a2
        end
        ret
    end

align 4
// w_fmt_mod_disambig(base @ a0, num @ a1, out_buf @ a2) -> len
w_fmt_mod_disambig:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, s_out @ abi.s0, s_src @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_out = a2
            invoke core.fmt_mod_disambig
            s_src = r0
            t0 = 0
        .wfmd_lp:
            t1:32 = mem8[s_src + t0]
            mem8[s_out + t0] = t1:32
            if t1 ~= 0 then
                t0 += 1
                goto .wfmd_lp
            end
            r0 = t0
        end
        ret
    end

align 4
// w_alloc_unique_mod_name(pref @ a0, path @ a1, out_buf @ a2) -> len
w_alloc_unique_mod_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1, s_out @ abi.s0, s_src @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_out = a2
            invoke core.alloc_unique_mod_name
            s_src = r0
            t0 = 0
        .waum_lp:
            t1:32 = mem8[s_src + t0]
            mem8[s_out + t0] = t1:32
            if t1 ~= 0 then
                t0 += 1
                goto .waum_lp
            end
            r0 = t0
        end
        ret
    end

align 4
// w_parse_data_src(width @ a0, src_cstr @ a1, is_float @ a2, out[32] @ a3) -> stmt_len
w_parse_data_src:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let s_w @ abi.s0, s_src @ abi.s1, s_flt @ abi.s2, s_out @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(pos: u64, pda: u8[64]), align 16
            s_w = a0
            s_src = a1
            s_flt = a2
            s_out = a3
            invoke _wp11_init_tables
            a0 = s_src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, _wp11_fname
            a1 = s_src
            invoke lexer.lex_source
            t0 = 0
            mem64[stack + frame.pos] = t0
            mem64[stack + frame.pda + core.PDA_WIDTH] = s_w
            mem64[stack + frame.pda + core.PDA_TOKS] = r0
            mem64[stack + frame.pda + core.PDA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.pda + core.PDA_POS_PTR] = t0
            addr.near @t0, _wp11_fname
            mem64[stack + frame.pda + core.PDA_FILE] = t0
            t0 = 1
            mem64[stack + frame.pda + core.PDA_LINE] = t0
            t0 = 0
            mem64[stack + frame.pda + core.PDA_MID] = t0
            t0 = -1
            mem64[stack + frame.pda + core.PDA_SCOPE] = t0
            addr_stack @a0, frame.pda
            if s_flt == 0 then
                invoke core.parse_data_stmt
            else
                invoke core.parse_float_data_stmt
            end
            t0 = mem64[state + sapphire.ST_STMT_LEN]
            mem64[s_out] = t0
            t1 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[s_out + 8] = t1
            if t0 >s 0 then
                a0 = 0
                invoke core.stmt_ptr
                t1 = mem64[r0 + sapphire.SN_ARG1]
                mem64[s_out + 16] = t1
                t1 = mem64[r0 + sapphire.SN_ARG3]
                mem64[s_out + 24] = t1
            else
                t1 = 0
                mem64[s_out + 16] = t1
                mem64[s_out + 24] = t1
            end
            r0 = mem64[state + sapphire.ST_STMT_LEN]
        end
        ret
    end

align 4
// w_parse_tokens_src(src_cstr @ a0, is_root @ a1, is_import @ a2, out[32] @ a3) -> err_count
w_parse_tokens_src:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_src @ abi.s0, s_root @ abi.s1, s_imp @ abi.s2, s_out @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_src = a0
            s_root = a1
            s_imp = a2
            s_out = a3
            invoke _wp11_init_tables
            // Register mod 0
            t0 = 1
            mem64[state + sapphire.ST_MOD_LEN] = t0
            a0 = 0
            invoke core.mod_ptr
            addr.near @t0, _wp11_fname
            mem64[r0 + sapphire.MOD_PATH] = t0
            mem64[r0 + sapphire.MOD_NORM] = t0
            mem64[r0 + sapphire.MOD_NAME] = t0
            t0 = sapphire.MODF_UNIT
            mem64[r0 + sapphire.MOD_FLAGS] = t0

            a0 = s_src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, _wp11_fname
            a1 = s_src
            invoke lexer.lex_source
            a2 = r0
            a3 = r1
            a0 = 0
            a1 = 64
            a4 = s_root
            a5 = s_imp
            invoke core.parse_file_tokens
            t0 = mem64[state + sapphire.ST_STMT_LEN]
            mem64[s_out] = t0
            t0 = mem64[state + sapphire.ST_SYM_LEN]
            mem64[s_out + 8] = t0
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[s_out + 16] = t0
            t0 = mem64[state + sapphire.ST_ORG]
            mem64[s_out + 24] = t0
            r0 = mem64[state + sapphire.ST_ERR_COUNT]
        end
        ret
    end

align 4
// w_parse_include(path_cstr @ a0, out[32] @ a1) -> ok
w_parse_include:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_path @ abi.s0, s_out @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_path = a0
            s_out = a1
            invoke _wp11_init_tables
            a0 = s_path
            addr.near @a1, _wp11_fname
            a2 = 1
            a3 = 64
            a4 = 1
            invoke core.parse_include
            mem64[s_out] = r0
            t0 = mem64[state + sapphire.ST_MOD_LEN]
            mem64[s_out + 8] = t0
            t0 = mem64[state + sapphire.ST_STMT_LEN]
            mem64[s_out + 16] = t0
            t0 = mem64[state + sapphire.ST_SYM_LEN]
            mem64[s_out + 24] = t0
        end
        ret
    end

align 4
// w_parse_include_ex(path_cstr @ a0, alias @ a1, is_once @ a2, is_imp @ a3, out[32] @ a4) -> ok
w_parse_include_ex:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_path @ abi.s0, s_al @ abi.s1, s_once @ abi.s2, s_imp @ abi.s3, s_out @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pia: u8[64]), align 16
            s_path = a0
            s_al = a1
            s_once = a2
            s_imp = a3
            s_out = a4
            invoke _wp11_init_tables
            mem64[stack + frame.pia + core.PIA_PATH] = s_path
            addr.near @t0, _wp11_fname
            mem64[stack + frame.pia + core.PIA_INC_FILE] = t0
            t0 = 1
            mem64[stack + frame.pia + core.PIA_INC_LINE] = t0
            t0 = 64
            mem64[stack + frame.pia + core.PIA_BITS] = t0
            t0 = 1
            mem64[stack + frame.pia + core.PIA_IS_ROOT] = t0
            mem64[stack + frame.pia + core.PIA_ALIAS] = s_al
            mem64[stack + frame.pia + core.PIA_IS_ONCE] = s_once
            mem64[stack + frame.pia + core.PIA_IS_IMP] = s_imp
            addr_stack @a0, frame.pia
            invoke core.parse_include_ex
            mem64[s_out] = r0
            t0 = mem64[state + sapphire.ST_MOD_LEN]
            mem64[s_out + 8] = t0
            t0 = mem64[state + sapphire.ST_STMT_LEN]
            mem64[s_out + 16] = t0
            t0 = mem64[state + sapphire.ST_SYM_LEN]
            mem64[s_out + 24] = t0
        end
        ret
    end

// Helper: ensure ST_SYM_HT and ST_LOC_HT are allocated (256 KiB each via mmap)
align 4
_wp11_alloc_hts:
    do
        let t0 @ abi.t0, t1 @ abi.t1
        if_arch aarch64
            mov x0, 0
            movi x1, 8 * core.SYM_HT_CAP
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
            mov esi, 8 * core.SYM_HT_CAP
            mov edx, 3
            mov r10d, 0x22
            mov r8, -1
            xor r9d, r9d
            syscall
            mov @t0, rax
        end
        mem64[state + sapphire.ST_SYM_HT] = t0
        movi @t1, 4 * core.SYM_HT_CAP
        t0 += t1
        mem64[state + sapphire.ST_LOC_HT] = t0
        ret
    end

align 4
// w_add_sym(kind, name, mod, parent, file, line) -> sym_idx
w_add_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ln: u64), align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            sv4 = a4
            mem64[stack + frame.ln] = a5
            invoke _wp11_alloc_hts
            a0 = sv0
            a1 = sv1
            a2 = sv2
            a3 = sv3
            a4 = sv4
            a5 = mem64[stack + frame.ln]
            invoke core.add_sym
        end
        ret
    end

align 4
// w_define_user_label(args: DefineUserLabelArgs*)
w_define_user_label:
    do
        let a0 @ abi.arg0, sv0 @ abi.s0
        frame save abi.lr, abi.s0, align 16
            sv0 = a0
            invoke _wp11_alloc_hts
            a0 = sv0
            invoke core.define_user_label
        end
        ret
    end

align 4
// w_find_ordinary_sym(mod, name, slot_idx, slot_val) -> sym_idx
w_find_ordinary_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            invoke _wp11_alloc_hts
            if sv3 ~= 0 then
                t0 = mem64[state + sapphire.ST_SYM_HT]
                mem32[t0 + sv2 * 4] = sv3:32
            end
            a0 = sv0
            a1 = sv1
            invoke core.find_ordinary_sym
        end
        ret
    end

align 4
// w_find_local_sym(par, name, slot_idx, slot_val) -> sym_idx
w_find_local_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            sv3 = a3
            invoke _wp11_alloc_hts
            if sv3 ~= 0 then
                t0 = mem64[state + sapphire.ST_LOC_HT]
                mem32[t0 + sv2 * 4] = sv3:32
            end
            a0 = sv0
            a1 = sv1
            invoke core.find_local_sym
        end
        ret
    end

align 4
// w_resolve_alias_sym(sid, slot_idx, slot_val) -> canon_sid
w_resolve_alias_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            sv0 = a0
            sv1 = a1
            sv2 = a2
            invoke _wp11_alloc_hts
            if sv2 ~= 0 then
                t0 = mem64[state + sapphire.ST_SYM_HT]
                mem32[t0 + sv1 * 4] = sv2:32
            end
            a0 = sv0
            invoke core.resolve_alias_sym
        end
        ret
    end

_wp11_fname: byte "test.asm", 0
align 4
