// Shared WP14 portable test harness (exposes all 15 routines in src/shader.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp14_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "tests/difftest/fixtures/wp14_core.asm" as core
include once "tests/difftest/fixtures/wp14_debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp14_core_decl.asm" as core_decl
include once "src/expr.asm" as expr
import "std/gpu/shader_ir.hydro" as shir
include once "std/gpu/shader_ir.hydro" as shir
import "std/gpu/adreno/ir3.hydro" as gpu_ir3
include once "std/gpu/adreno/ir3.hydro" as gpu_ir3
import "std/gpu/adreno/ir3_v2.hydro" as gpu_ir3_2
include once "std/gpu/adreno/ir3_v2.hydro" as gpu_ir3_2
import "std/gpu/spirv.hydro" as gpu_spv
include once "std/gpu/spirv.hydro" as gpu_spv
import "std/gpu/spirv_v2.hydro" as gpu_spv2
include once "std/gpu/spirv_v2.hydro" as gpu_spv2
import "std/gpu/amd/rdna.hydro" as gpu_rdna
include once "std/gpu/amd/rdna.hydro" as gpu_rdna
import "std/gpu/amd/rdna_v2.hydro" as gpu_rdna2
include once "std/gpu/amd/rdna_v2.hydro" as gpu_rdna2
import "std/gpu/apple/msl.hydro" as gpu_msl
include once "std/gpu/apple/msl.hydro" as gpu_msl
import "std/gpu/apple/msl_v2.hydro" as gpu_msl2
include once "std/gpu/apple/msl_v2.hydro" as gpu_msl2
import "std/gpu/dxil.hydro" as gpu_dxil
include once "std/gpu/dxil.hydro" as gpu_dxil
import "std/gpu/intel/eu.hydro" as gpu_eu
include once "std/gpu/intel/eu.hydro" as gpu_eu
import "std/gpu/intel/eu_v2.hydro" as gpu_eu2
include once "std/gpu/intel/eu_v2.hydro" as gpu_eu2
import "std/gpu/nvidia/sass.hydro" as gpu_sass
include once "std/gpu/nvidia/sass.hydro" as gpu_sass
import "std/gpu/nvidia/sass64.hydro" as gpu_sass64
include once "std/gpu/nvidia/sass64.hydro" as gpu_sass64
import "std/gpu/cpu/a64_neon.hydro" as gpu_cpu_neon
include once "std/gpu/cpu/a64_neon.hydro" as gpu_cpu_neon
import "std/gpu/cpu/x64_sse2.hydro" as gpu_cpu_sse2
include once "std/gpu/cpu/x64_sse2.hydro" as gpu_cpu_sse2
import "std/gpu/cpu/x64_avx2.hydro" as gpu_cpu_avx2
include once "std/gpu/cpu/x64_avx2.hydro" as gpu_cpu_avx2
emit shir.text
emit gpu_ir3.text
emit gpu_ir3_2.text
emit gpu_spv.text
emit gpu_spv2.text
emit gpu_rdna.text
emit gpu_rdna2.text
emit gpu_msl.text
emit gpu_msl2.text
emit gpu_dxil.text
emit gpu_eu.text
emit gpu_eu2.text
emit gpu_sass.text
emit gpu_sass64.text
emit gpu_cpu_neon.text
emit gpu_cpu_sse2.text
emit gpu_cpu_avx2.text
include once "src/shader.asm" as shdr

// Direct pass-throughs
parse_raw_vreg = shdr.parse_raw_vreg
is_sh_reserved = shdr.is_sh_reserved
find_alias     = shdr.find_alias
resolve_vreg   = shdr.resolve_vreg
find_decl      = shdr.find_decl

f_test: byte "test_shader.asm", 0
s_al_px: byte "px", 0
s_sh_name: byte "s0", 0

align 4
// w_sh_ptr(arg0=idx) -> ret0 = sh_ptr(idx) - ST_SHADERS
w_sh_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, base @ abi.t0
        frame save abi.lr, align 16
            invoke shdr.ptr
            base = mem64[state + sapphire.ST_SHADERS]
            r0 -= base
        end
        ret
    end

align 4
// w_at_eol(arg0=src_cstr, arg1=pos) -> ret0=1/0
w_at_eol:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0, pos @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            src = a0
            pos = a1
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = src
            invoke lexer.lex_source
            if_abi sysv_x64
                mov @a0, @r0
            elseif_abi aapcs64
            end
            a1 = r1
            a2 = pos
            invoke shdr.at_eol
        end
        ret
    end

align 4
// w_sh_skip_line(arg0=src_cstr, arg1=start_pos) -> ret0=end_pos
w_sh_skip_line:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0
        frame save abi.lr, abi.s0, locals(pos: u64), align 16
            src = a0
            mem64[stack + frame.pos] = a1
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = src
            invoke lexer.lex_source
            if_abi sysv_x64
                mov @a0, @r0
            elseif_abi aapcs64
            end
            a1 = r1
            addr_stack @a2, frame.pos
            invoke shdr.skip_line
            r0 = mem64[stack + frame.pos]
        end
        ret
    end

align 4
// w_sh_expr_uses_binding(arg0=src_cstr, arg1=with_px_alias) -> ret0=1/0
w_sh_expr_uses_binding:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let src @ abi.s0, with_al @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(pos: u64, al: u64[3]), align 16
            src = a0
            with_al = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = src
            invoke lexer.lex_source
            if_abi sysv_x64
                mov @a0, @r0
            elseif_abi aapcs64
            end
            a1 = r1
            addr_stack @a2, frame.pos
            addr.near @a3, f_test
            invoke expr.parse
            if_abi sysv_x64
                mov @a0, @r0
            elseif_abi aapcs64
            end
            if with_al ~= 0 then
                addr.near @t0, s_al_px
                mem64[stack + frame.al + shdr.SA_NAME] = t0
                t0 = shdr.SH_ALIAS_VREG
                mem64[stack + frame.al + shdr.SA_KIND] = t0
                t0 = 3
                mem64[stack + frame.al + shdr.SA_INDEX] = t0
                addr_stack @a1, frame.al
                a2 = 1
            else
                a1 = 0
                a2 = 0
            end
            invoke shdr.expr_uses_binding
        end
        ret
    end

align 4
// w_sh_eval_const(arg0=src_cstr, arg1=with_px_alias, arg2=out[24]) -> ret0=ok
w_sh_eval_const:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let src @ abi.s0, with_al @ abi.s1, outp @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64, al: u64[3], seca: u64[8]), align 16
            src = a0
            with_al = a1
            outp = a2
            t0 = 0
            mem64[stack + frame.pos] = t0
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = src
            invoke lexer.lex_source
            mem64[stack + frame.seca + shdr.SECA_TOKS] = r0
            mem64[stack + frame.seca + shdr.SECA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.seca + shdr.SECA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.seca + shdr.SECA_FILE] = t0
            t0 = 0
            mem64[stack + frame.seca + shdr.SECA_MID] = t0
            mem64[stack + frame.seca + shdr.SECA_SCOPE] = t0
            if with_al ~= 0 then
                addr.near @t0, s_al_px
                mem64[stack + frame.al + shdr.SA_NAME] = t0
                t0 = shdr.SH_ALIAS_VREG
                mem64[stack + frame.al + shdr.SA_KIND] = t0
                t0 = 3
                mem64[stack + frame.al + shdr.SA_INDEX] = t0
                addr_stack @t0, frame.al
                mem64[stack + frame.seca + shdr.SECA_ALIASES] = t0
                t0 = 1
                mem64[stack + frame.seca + shdr.SECA_ALIAS_LEN] = t0
            else
                t0 = 0
                mem64[stack + frame.seca + shdr.SECA_ALIASES] = t0
                mem64[stack + frame.seca + shdr.SECA_ALIAS_LEN] = t0
            end
            addr_stack @a0, frame.seca
            invoke shdr.eval_const
            mem64[outp + 0] = r0
            mem64[outp + 8] = a1
            mem64[outp + 16] = a2
            r0 = a2
        end
        ret
    end

align 4
// w_sh_push_op(arg0=count, arg1=init_cap, arg2=op_base, arg3=imm32, arg4=out[40]) -> ret0=final_len
// out: [final_len, final_cap, first_op_u64, last_op_u64, last_line]
w_sh_push_op:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let cnt @ abi.s0, icap @ abi.s1, opb @ abi.s2, imm @ abi.s3, outp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sob: u64[5], i: u64), align 16
            cnt = a0
            icap = a1
            opb = a2
            imm = a3
            outp = a4
            a0 = icap
            a0 <<= 3
            invoke sys.alloc
            mem64[stack + frame.sob + shdr.SOB_OPS] = r0
            t0 = 0
            mem64[stack + frame.sob + shdr.SOB_LEN] = t0
            mem64[stack + frame.sob + shdr.SOB_CAP] = icap
            a0 = icap
            a0 <<= 2
            invoke sys.alloc
            mem64[stack + frame.sob + shdr.SOB_LINES] = r0
            t0 = 0
            mem64[stack + frame.i] = t0
            while t0 <s cnt do
                t1 = t0
                t1 += 10
                mem64[stack + frame.sob + shdr.SOB_CUR_LINE] = t1
                addr_stack @a0, frame.sob
                a1 = opb
                a2 = t0
                a2 &= 15
                a3 = 1
                a4 = 2
                a5 = imm
                a5 += t0
                invoke shdr.push_op
                t0 = mem64[stack + frame.i]
                t0 += 1
                mem64[stack + frame.i] = t0
            end
            t0 = mem64[stack + frame.sob + shdr.SOB_LEN]
            mem64[outp + 0] = t0
            t1 = mem64[stack + frame.sob + shdr.SOB_CAP]
            mem64[outp + 8] = t1
            a1 = mem64[stack + frame.sob + shdr.SOB_OPS]
            t1 = mem64[a1 + 0]
            mem64[outp + 16] = t1
            t0 -= 1
            t1 = mem64[a1 + t0 * 8]
            mem64[outp + 24] = t1
            a1 = mem64[stack + frame.sob + shdr.SOB_LINES]
            t1 = mem32[a1 + t0 * 4]
            mem64[outp + 32] = t1
            r0 = mem64[stack + frame.sob + shdr.SOB_LEN]
        end
        ret
    end

align 4
// w_sh_push_alias(arg0=count, arg1=init_cap, arg2=kind, arg3=out[32]) -> ret0=final_len
// out: [final_len, final_cap, last_kind, last_idx]
w_sh_push_alias:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let cnt @ abi.s0, icap @ abi.s1, kind @ abi.s2, outp @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sab: u64[3]), align 16
            cnt = a0
            icap = a1
            kind = a2
            outp = a3
            a0 = icap
            t0 = shdr.SA_SIZE
            a0 *= t0
            invoke sys.alloc
            mem64[stack + frame.sab + shdr.SAB_BUF] = r0
            t0 = 0
            mem64[stack + frame.sab + shdr.SAB_LEN] = t0
            mem64[stack + frame.sab + shdr.SAB_CAP] = icap
            idx = 0
            while idx <s cnt do
                addr_stack @a0, frame.sab
                addr.near @a1, s_al_px
                a2 = kind
                a3 = idx
                invoke shdr.push_alias
                idx += 1
            end
            t0 = mem64[stack + frame.sab + shdr.SAB_LEN]
            mem64[outp + 0] = t0
            t1 = mem64[stack + frame.sab + shdr.SAB_CAP]
            mem64[outp + 8] = t1
            a1 = mem64[stack + frame.sab + shdr.SAB_BUF]
            t0 -= 1
            t1 = shdr.SA_SIZE
            t0 *= t1
            a1 += t0
            t1 = mem64[a1 + shdr.SA_KIND]
            mem64[outp + 16] = t1
            t1 = mem64[a1 + shdr.SA_INDEX]
            mem64[outp + 24] = t1
            r0 = mem64[stack + frame.sab + shdr.SAB_LEN]
        end
        ret
    end

align 4
// w_parse_decl(arg0=src_cstr, arg1=out[136]) -> ret0=err_count
// out: [err_cnt, sh_len, lx, ly, lz, num_bufs, stage, op_len, alias_len, op0..op7 (64B)]
w_parse_decl:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, outp @ abi.s1, sd @ abi.s2, idx @ abi.s3, olen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64), align 16
            src = a0
            outp = a1
            t0 = 0
            mem64[stack + frame.pos] = t0
            // Init State.shaders
            a0 = 4 * shdr.SD_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_SHADERS] = r0
            t0 = 0
            mem64[state + sapphire.ST_SHADER_LEN] = t0
            t0 = 4
            mem64[state + sapphire.ST_SHADER_CAP] = t0

            a0 = src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = src
            invoke lexer.lex_source
            a2 = r0
            a3 = r1
            a0 = 0
            a1 = 0
            addr_stack @a4, frame.pos
            addr.near @a5, f_test
            invoke shdr.parse_decl

            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 0] = t0
            t1 = mem64[state + sapphire.ST_SHADER_LEN]
            mem64[outp + 8] = t1
            if t1 >s 0 then
                a0 = 0
                invoke shdr.ptr
                sd = r0
                t0 = mem64[sd + shdr.SD_LOCAL_X]
                mem64[outp + 16] = t0
                t0 = mem64[sd + shdr.SD_LOCAL_Y]
                mem64[outp + 24] = t0
                t0 = mem64[sd + shdr.SD_LOCAL_Z]
                mem64[outp + 32] = t0
                t0 = mem32[sd + shdr.SD_NUM_BUFS]
                mem64[outp + 40] = t0
                t0 = mem32[sd + shdr.SD_STAGE]
                mem64[outp + 48] = t0
                olen = mem64[sd + shdr.SD_OP_LEN]
                mem64[outp + 56] = olen
                t0 = mem64[sd + shdr.SD_ALIAS_LEN]
                mem64[outp + 64] = t0
                a1 = mem64[sd + shdr.SD_OPS]
                idx = 0
                while idx <s 8 do
                    if idx <s olen then
                        t0 = mem64[a1 + idx * 8]
                    else
                        t0 = 0
                    end
                    a2 = outp
                    a2 += 72
                    mem64[a2 + idx * 8] = t0
                    idx += 1
                end
            end
            r0 = mem64[state + sapphire.ST_ERR_COUNT]
        end
        ret
    end

align 4
// w_lower_target(arg0=src_cstr, arg1=target_cstr, arg2=with_prov, arg3=out[256]) -> ret0=gpu_tgt
// out: [gpu_tgt, bytes_len, rec_cnt, meta[0..11] (96B), first 128 bytes of lowered code]
w_lower_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, tgt @ abi.s1, outp @ abi.s2, bptr @ abi.s3, blen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, with_p: u64, sink: u64, smeta: u64[12]), align 16
            src = a0
            tgt = a1
            mem64[stack + frame.with_p] = a2
            outp = a3
            t0 = 0
            mem64[stack + frame.pos] = t0
            mem64[stack + frame.sink] = t0
            a0 = 4 * shdr.SD_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_SHADERS] = r0
            t0 = 0
            mem64[state + sapphire.ST_SHADER_LEN] = t0
            t0 = 4
            mem64[state + sapphire.ST_SHADER_CAP] = t0

            a0 = src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = src
            invoke lexer.lex_source
            a2 = r0
            a3 = r1
            a0 = 0
            a1 = 0
            addr_stack @a4, frame.pos
            addr.near @a5, f_test
            invoke shdr.parse_decl

            t0 = mem64[stack + frame.with_p]
            if t0 ~= 0 then
                a0 = shir.ShaderProvSink.SIZE
                invoke sys.alloc
                bptr = r0
                mem64[stack + frame.sink] = bptr
                t0 = 256
                mem64[bptr + shir.ShaderProvSink.rec_cap] = t0
                t1 = 0
                mem64[bptr + shir.ShaderProvSink.rec_cnt] = t1
                a0 = 256 * 16
                invoke sys.alloc
                mem64[bptr + shir.ShaderProvSink.recs] = r0
                t0 = 256
                mem64[bptr + shir.ShaderProvSink.reg_cap] = t0
                t1 = 0
                mem64[bptr + shir.ShaderProvSink.reg_cnt] = t1
                a0 = 256 * 16
                invoke sys.alloc
                mem64[bptr + shir.ShaderProvSink.regs] = r0
            end

            a0 = 0
            invoke shdr.ptr
            if_abi sysv_x64
                mov @a0, @r0
            elseif_abi aapcs64
            end
            a1 = tgt
            addr_stack @a2, frame.smeta
            a3 = mem64[stack + frame.sink]
            invoke shdr.lower_target
            bptr = r0
            blen = a1
            mem64[outp + 0] = a2
            mem64[outp + 8] = blen
            t0 = mem64[stack + frame.sink]
            if t0 ~= 0 then
                t1 = mem64[t0 + shir.ShaderProvSink.rec_cnt]
                mem64[outp + 16] = t1
            else
                t1 = 0
                mem64[outp + 16] = t1
            end
            // Copy 12 meta qwords to outp+24..119
            addr_stack @a3, frame.smeta
            a4 = outp
            a4 += 24
            t0 = 0
            while t0 <s 12 do
                t1 = mem64[a3 + t0 * 8]
                mem64[a4 + t0 * 8] = t1
                t0 += 1
            end
            // Copy up to 128 bytes of lowered output to outp+120..247
            if bptr ~= 0 then
                a4 = outp
                a4 += 120
                t0 = 0
                while t0 <s 128 do
                    if t0 >=s blen then
                        break
                    end
                    t1 = mem8[bptr + t0]
                    mem8[a4 + t0] = t1
                    t0 += 1
                end
            end
            r0 = mem64[outp + 0]
        end
        ret
    end

align 4
// w_emit_as(arg0=decl_src, arg1=emit_src, arg2=with_defogger, arg3=gpu_name_or_0, arg4=out[256]) -> ret0=err_count
// out: [err_cnt, stmt_len, org_blk, prov_calls, prov_tgt, const_calls, const_lo[0..11] (96B), di_len, first 64 bytes]
w_emit_as:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let dsrc @ abi.s0, esrc @ abi.s1, outp @ abi.s2, bptr @ abi.s3, blen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, eaa: u64[12]), align 16
            dsrc = a0
            esrc = a1
            outp = a4
            if a2 ~= 0 then
                addr.near @t0, f_test
                mem64[state + sapphire.ST_DEFOGGER_PATH] = t0
            end
            mem64[state + sapphire.ST_GPU_NAME] = a3
            a0 = 4 * shdr.SD_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_SHADERS] = r0
            t0 = 0
            mem64[state + sapphire.ST_SHADER_LEN] = t0
            t0 = 4
            mem64[state + sapphire.ST_SHADER_CAP] = t0
            a0 = 4 * sapphire.SN_SIZE
            invoke sys.alloc
            mem64[state + sapphire.ST_STMT_ARR] = r0
            a0 = outp
            a0 += 48
            mem64[state + sapphire.ST_CONST_OUT] = a0

            // Parse shader decl
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = dsrc
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = dsrc
            invoke lexer.lex_source
            a2 = r0
            a3 = r1
            a0 = 0
            a1 = 0
            addr_stack @a4, frame.pos
            addr.near @a5, f_test
            invoke shdr.parse_decl

            // Lex emit_src ("as <target> [, meta=pfx]")
            t0 = 0
            mem64[stack + frame.pos] = t0
            a0 = esrc
            invoke sys.strlen
            a2 = r0
            addr.near @a0, f_test
            a1 = esrc
            invoke lexer.lex_source
            t0 = 0
            mem64[stack + frame.eaa + shdr.EAA_MID] = t0
            mem64[stack + frame.eaa + shdr.EAA_SCOPE] = t0
            t0 = 64
            mem64[stack + frame.eaa + shdr.EAA_BITS] = t0
            t0 = 0
            mem64[stack + frame.eaa + shdr.EAA_TARGET_MOD] = t0
            addr.near @t0, s_sh_name
            mem64[stack + frame.eaa + shdr.EAA_SH_NAME] = t0
            mem64[stack + frame.eaa + shdr.EAA_TOKS] = r0
            mem64[stack + frame.eaa + shdr.EAA_NTOKS] = r1
            addr_stack @t0, frame.pos
            mem64[stack + frame.eaa + shdr.EAA_POS_PTR] = t0
            addr.near @t0, f_test
            mem64[stack + frame.eaa + shdr.EAA_FILE] = t0
            t0 = 42
            mem64[stack + frame.eaa + shdr.EAA_LINE] = t0
            t0 = -1
            mem64[stack + frame.eaa + shdr.EAA_PREV_LBL] = t0
            mem64[stack + frame.eaa + shdr.EAA_CUR_REGION] = t0
            addr_stack @a0, frame.eaa
            invoke shdr.emit_as

            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[outp + 0] = t0
            t0 = mem64[state + sapphire.ST_STMT_LEN]
            mem64[outp + 8] = t0
            t0 = mem64[state + sapphire.ST_ORG_BLOCKED]
            mem64[outp + 16] = t0
            t0 = mem64[state + sapphire.ST_PROV_CALLS]
            mem64[outp + 24] = t0
            t0 = mem64[state + sapphire.ST_PROV_LAST_TGT]
            mem64[outp + 32] = t0
            t0 = mem64[state + sapphire.ST_CONST_CALLS]
            mem64[outp + 40] = t0
            t0 = mem64[state + sapphire.ST_STMT_LEN]
            if t0 >s 0 then
                a1 = mem64[state + sapphire.ST_STMT_ARR]
                a2 = mem64[a1 + sapphire.SN_ARG2]     // DataItem*
                bptr = mem64[a2 + sapphire.DI_PTR]
                blen = mem64[a2 + sapphire.DI_LEN]
                mem64[outp + 144] = blen
                a4 = outp
                a4 += 152
                t0 = 0
                while t0 <s 64 do
                    if t0 >=s blen then
                        break
                    end
                    t1 = mem8[bptr + t0]
                    mem8[a4 + t0] = t1
                    t0 += 1
                end
            end
            r0 = mem64[state + sapphire.ST_ERR_COUNT]
        end
        ret
    end
