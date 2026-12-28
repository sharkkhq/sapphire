// tools/sapphire_fuzz/main.asm
// Standalone 100% Freestanding Dual-Arch Sapphire Assembly Fuzzer (`sapphire_fuzz`, Linux x86-64 & AArch64 ELF64).
//
// Extensible target registry:
//   To add a new fuzz target:
//     1. Create `t_<name>.asm` implementing `run_one(arg0=FuzzCtx*, arg1=op_idx) -> ret0=0|1`.
//     2. Add 1 `import`, 1 `emit`, and 1 entry to `target_tbl` below!
//
// CLI usage:
//   ./sapphire_fuzz --list
//   ./sapphire_fuzz [--target <name>|all] [--seed <u64>] [--ops <u64>] [--op <u64>]

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "std/os/linux.asm" as linux
import "std/math/math3d.hydro" as m3d
import "std/scene/material.hydro" as mat
import "std/image/types.asm" as it
import "std/image/qoi.hydro" as qoi
import "std/image/tga.hydro" as tga
import "std/scene/gltf.hydro" as gltf
import "std/math/f64_bits.hydro" as f64b
import "std/audio/pcm.hydro" as apcm
import "std/audio/mixer.hydro" as amix
import "std/audio/spatial.hydro" as aspat
import "std/audio/simd.hydro" as asimd
import "std/gpu/mem.hydro" as gmem
import "std/gpu/spirv.hydro" as gspv
import "std/gpu/adreno/ir3.hydro" as ir3
import "std/gpu/amd/rdna.hydro" as rdna
if_arch aarch64
    import "std/gpu/adreno/pm4.hydro" as pm4
    import "std/gpu/adreno/gfx.hydro" as gfx
end

import "core.asm" as fc
import "t_parse.asm" as tp
import "t_json.asm" as tj
import "t_material.asm" as tm
import "t_image.asm" as ti
import "t_gltf.asm" as tg
import "t_audio.asm" as ta
import "t_gpu_mem.asm" as tgm
import "t_gpu_ir.asm" as tgi
import "t_cli.asm" as tcli
if_arch aarch64
    import "t_gpu_pm4.asm" as tgp
end

if_arch x86
    bits 64
end
org 0x400000

emit elf_exe.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)

// ---- CLI strings & target registry ----
s_fl_list:   byte "--list", 0
s_fl_target: byte "--target", 0
s_fl_seed:   byte "--seed", 0
s_fl_ops:    byte "--ops", 0
s_fl_op:     byte "--op", 0
s_fl_cov:    byte "--fuzz-cov", 0
s_fl_min:    byte "--minimize", 0
s_all:       byte "all", 0

s_t_parse:   byte "parse", 0
s_t_json:    byte "json", 0
s_t_mat:     byte "material", 0
s_t_img:     byte "image", 0
s_t_gltf:    byte "gltf", 0
s_t_audio:   byte "audio", 0
s_t_gmem:    byte "gpu_mem", 0
s_t_gir:     byte "gpu_ir", 0
s_t_asm:     byte "asm_diff", 0
s_t_sh:      byte "shader_asm", 0
s_t_adv:     byte "advise_diff", 0
s_t_dis:     byte "dis_diff", 0
if_arch aarch64
s_t_gpm4:    byte "gpu_pm4", 0
end

s_d_parse:   byte "std/parse.hydro ground-truth round-trip + overflow/guard-page oracle", 0
s_d_json:    byte "std/json.hydro RFC 8259 DOM/writer/surrogate/depth/guard-page oracle", 0
s_d_mat:     byte "std/scene/material.hydro (.kmat + GGX) & math3d inverse-transpose oracle", 0
s_d_img:     byte "std/image/{qoi,tga}.asm QOI lossless round-trip + TGA 24/32 RLE guard-page oracle", 0
s_d_gltf:    byte "std/scene/gltf.hydro GLB/glTF ground-truth + adversarial negative oracle", 0
s_d_audio:   byte "std/audio/{spatial,mixer,simd}.asm VBAP/IIR/FOA/invariance/SIMD guard-page oracle", 0
s_d_gmem:    byte "std/gpu/mem.hydro TigerBeetle GpuPool/GpuArena state-machine model checker", 0
s_d_gir:     byte "std/gpu/adreno/ir3 + spirv + amd/rdna lowering & structural/CFG validator", 0
s_d_asm:     byte "./sapphire vs ./bootstrap/sapphire differential assembler + disasm fuzzer", 0
s_d_sh:      byte "./sapphire shader compute/vertex/fragment compiler crash/hang fuzzer", 0
s_d_adv:     byte "./sapphire vs ./bootstrap/sapphire advise --contracts differential fuzzer", 0
s_d_dis:     byte "./sapphire disasm vs ./bootstrap/sapphire disasm random-bytes differential fuzzer", 0
if_arch aarch64
s_d_gpm4:    byte "std/gpu/adreno/pm4 + gfx.asm odd-parity decoder & atomic rollback", 0
end

s_hdr_list:  byte "sapphire_fuzz targets (100% pure Sapphire assembly, TigerBeetle swarm + PROT_NONE guard pages):\n", 0
s_two_sp:    byte "  ", 0
s_colon_sp:  byte ": ", 0
s_ok_pre:    byte "PASS target=", 0
s_k_seed:    byte " seed=", 0
s_k_ops:     byte " ops=", 0
s_k_ok:      byte " ok=", 0
s_k_rej:     byte " rej=", 0
s_k_edge:    byte " edge=", 0
s_k_cov:     byte " cov_edges=", 0
s_k_corp:    byte " corpus=", 0
s_k_min:     byte " min_corpus=", 0
s_k_hash:    byte " hash=0x", 0
s_fail_pre:  byte "FAIL target=", 0
s_k_op:      byte " op=", 0
s_k_msg:     byte " msg=", 0
s_k_d0:      byte " d0=", 0
s_k_d1:      byte " d1=", 0
s_rep_pre:   byte "\n  replay: ./sapphire_fuzz --target ", 0
s_rep_s:     byte " --seed ", 0
s_rep_o:     byte " --op ", 0
s_bad_tgt:   byte "sapphire_fuzz: unknown target (use --list)\n", 0
s_init_err:  byte "sapphire_fuzz: failed to initialize GuardSlots\n", 0
s_nl:        byte "\n", 0

// Target Registry Table (32 bytes per entry: name*, desc*, default_ops, fn*)
struct TargetEntry
    name:        u64
    desc:        u64
    default_ops: u64
    fn_ptr:      u64
end
assert TargetEntry.SIZE == 32

align 8
target_tbl:
    qword s_t_parse, s_d_parse, 2000, tp.run_one
    qword s_t_json,  s_d_json,  1500, tj.run_one
    qword s_t_mat,   s_d_mat,   1500, tm.run_one
    qword s_t_img,   s_d_img,   1500, ti.run_one
    qword s_t_gltf,  s_d_gltf,  1000, tg.run_one
    qword s_t_audio, s_d_audio, 1000, ta.run_one
    qword s_t_gmem,  s_d_gmem,   500, tgm.run_one
    qword s_t_gir,   s_d_gir,   1000, tgi.run_one
if_arch aarch64
    qword s_t_gpm4,  s_d_gpm4,  1500, tgp.run_one
end
    qword s_t_asm,   s_d_asm,     80, tcli.asm_diff_one
    qword s_t_sh,    s_d_sh,      80, tcli.shader_asm_one
    qword s_t_adv,   s_d_adv,     80, tcli.advise_diff_one
    qword s_t_dis,   s_d_dis,    120, tcli.dis_diff_one
if_arch aarch64
TARGET_COUNT = 13
elseif_arch x86_64
TARGET_COUNT = 12
end
assert ($ - target_tbl) >> 5 == TARGET_COUNT

// Helper: parse_arg_u64(arg0=cstr*) -> ret0=u64 (via std/str.hydro + std/parse.hydro)
align 4
parse_arg_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_str @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_str = a0
            invoke str.len
            a1 = s_str
            a1 += r0
            a0 = s_str
            invoke prs.scan_u64
            if r0 == 0 then
                r0 = 0
            else
                r0 = r1
            end
        end
        ret
    end

// run_one_target(arg0=FuzzCtx*, arg1=TargetEntry*, arg2=seed, arg3=ops_override, arg4=single_op_or_neg1) -> ret0=0 ok / 1 fail
align 4
run_one_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_ent @ abi.s1, s_seed @ abi.s2, s_op @ abi.s3, s_end @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_ops: u64, f_single: u64, f_fn: u64), align 16
            s_ctx = a0
            s_ent = a1
            s_seed = a2
            if a3 == 0 then
                a3 = mem64[s_ent + TargetEntry.default_ops]
            end
            mem64[stack + frame.f_ops] = a3
            mem64[stack + frame.f_single] = a4

            // Initialize deterministic Swarm + reset stats & transcript hash
            t0 = mem64[s_ent + TargetEntry.name]
            mem64[s_ctx + fc.FuzzCtx.target_name] = t0
            mem64[s_ctx + fc.FuzzCtx.seed] = s_seed
            movi @t0, 14695981039346656037
            mem64[s_ctx + fc.FuzzCtx.transcript_hash] = t0
            t0 = 0
            mem64[s_ctx + fc.FuzzCtx.stat_ok] = t0
            mem64[s_ctx + fc.FuzzCtx.stat_rej] = t0
            mem64[s_ctx + fc.FuzzCtx.stat_edge] = t0
            mem64[s_ctx + fc.FuzzCtx.fail_msg] = t0

            a0 = s_ctx
            a1 = s_seed
            invoke fc.swarm_init

            t0 = mem64[s_ctx + fc.FuzzCtx.cov_enabled]
            if t0 ~= 0 then
                a0 = s_ctx
                invoke fc.cov_target_reset
            end

            // Determine loop range [s_op, s_end)
            s_op = 0
            s_end = mem64[stack + frame.f_ops]
            t0 = mem64[stack + frame.f_single]
            if t0 >=s 0 then
                s_op = t0
                s_end = t0
                s_end += 1
            end

            t0 = mem64[s_ent + TargetEntry.fn_ptr]
            mem64[stack + frame.f_fn] = t0

            r0 = 0
            while s_op <u s_end do
                mem64[s_ctx + fc.FuzzCtx.op_idx] = s_op
                // Derive deterministic op PRNG directly from (seed, op) for O(1) `--op K` exact replay!
                a1 = s_op
                a1 += 1
                movi @t0, 0x9e3779b97f4a7c15
                a1 *= t0
                a1 ^= s_seed
                a0 = s_ctx
                invoke fc.prng_seed

                t0 = mem64[s_ctx + fc.FuzzCtx.cov_enabled]
                if t0 ~= 0 then
                    addr.near @a0, __fuzz_cov_map
                    addr.near @a1, __fuzz_cov_prev
                    invoke fc.cov_clear_trace
                end

                a0 = s_ctx
                a1 = s_op
                t0 = mem64[stack + frame.f_fn]
                invoke_ind @t0
                if r0 ~= 0 then
                    break
                end

                t0 = mem64[s_ctx + fc.FuzzCtx.cov_enabled]
                if t0 ~= 0 then
                    a0 = s_ctx
                    addr.near @a1, __fuzz_cov_map
                    a2 = s_op
                    invoke fc.cov_harvest
                    r0 = 0
                end
                s_op += 1
            end

            if r0 == 0 then
                t0 = mem64[s_ctx + fc.FuzzCtx.cov_enabled]
                if t0 ~= 0 then
                    t1 = mem64[s_ctx + fc.FuzzCtx.cov_minimize]
                    if t1 ~= 0 then
                        a0 = s_ctx
                        a1 = mem64[stack + frame.f_fn]
                        addr.near @a2, __fuzz_cov_map
                        addr.near @a3, __fuzz_cov_prev
                        invoke fc.cov_minimize
                    end
                end
                a0 = sys.STDOUT
                addr.near @a1, s_ok_pre
                invoke fc.write_cstr
                a0 = sys.STDOUT
                a1 = mem64[s_ent + TargetEntry.name]
                invoke fc.write_cstr
                a0 = sys.STDOUT
                addr.near @a1, s_k_seed
                invoke fc.write_cstr
                a0 = sys.STDOUT
                a1 = s_seed
                invoke fc.write_u64
                a0 = sys.STDOUT
                addr.near @a1, s_k_ops
                invoke fc.write_cstr
                a0 = sys.STDOUT
                t0 = mem64[stack + frame.f_single]
                if t0 >=s 0 then
                    a1 = 1
                else
                    a1 = mem64[stack + frame.f_ops]
                end
                invoke fc.write_u64
                a0 = sys.STDOUT
                addr.near @a1, s_k_ok
                invoke fc.write_cstr
                a0 = sys.STDOUT
                a1 = mem64[s_ctx + fc.FuzzCtx.stat_ok]
                invoke fc.write_u64
                a0 = sys.STDOUT
                addr.near @a1, s_k_rej
                invoke fc.write_cstr
                a0 = sys.STDOUT
                a1 = mem64[s_ctx + fc.FuzzCtx.stat_rej]
                invoke fc.write_u64
                a0 = sys.STDOUT
                addr.near @a1, s_k_edge
                invoke fc.write_cstr
                a0 = sys.STDOUT
                a1 = mem64[s_ctx + fc.FuzzCtx.stat_edge]
                invoke fc.write_u64
                t0 = mem64[s_ctx + fc.FuzzCtx.cov_enabled]
                if t0 ~= 0 then
                    a0 = sys.STDOUT
                    addr.near @a1, s_k_cov
                    invoke fc.write_cstr
                    a0 = sys.STDOUT
                    a1 = mem64[s_ctx + fc.FuzzCtx.cov_edges_total]
                    invoke fc.write_u64
                    a0 = sys.STDOUT
                    addr.near @a1, s_k_corp
                    invoke fc.write_cstr
                    a0 = sys.STDOUT
                    a1 = mem64[s_ctx + fc.FuzzCtx.cov_corpus_len]
                    invoke fc.write_u64
                    t1 = mem64[s_ctx + fc.FuzzCtx.cov_minimize]
                    if t1 ~= 0 then
                        a0 = sys.STDOUT
                        addr.near @a1, s_k_min
                        invoke fc.write_cstr
                        a0 = sys.STDOUT
                        a1 = mem64[s_ctx + fc.FuzzCtx.cov_min_kept]
                        invoke fc.write_u64
                    end
                end
                a0 = sys.STDOUT
                addr.near @a1, s_k_hash
                invoke fc.write_cstr
                a0 = sys.STDOUT
                a1 = mem64[s_ctx + fc.FuzzCtx.transcript_hash]
                invoke fc.write_hex64
                a0 = sys.STDOUT
                addr.near @a1, s_nl
                invoke fc.write_cstr
                r0 = 0
            else
                a0 = sys.STDERR
                addr.near @a1, s_fail_pre
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ent + TargetEntry.name]
                invoke fc.write_cstr
                a0 = sys.STDERR
                addr.near @a1, s_k_seed
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = s_seed
                invoke fc.write_u64
                a0 = sys.STDERR
                addr.near @a1, s_k_op
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = s_op
                invoke fc.write_u64
                a0 = sys.STDERR
                addr.near @a1, s_k_msg
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + fc.FuzzCtx.fail_msg]
                invoke fc.write_cstr
                a0 = sys.STDERR
                addr.near @a1, s_k_d0
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + fc.FuzzCtx.fail_d0]
                invoke fc.write_u64
                a0 = sys.STDERR
                addr.near @a1, s_k_d1
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + fc.FuzzCtx.fail_d1]
                invoke fc.write_u64
                a0 = sys.STDERR
                addr.near @a1, s_rep_pre
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ent + TargetEntry.name]
                invoke fc.write_cstr
                a0 = sys.STDERR
                addr.near @a1, s_rep_s
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = s_seed
                invoke fc.write_u64
                a0 = sys.STDERR
                addr.near @a1, s_rep_o
                invoke fc.write_cstr
                a0 = sys.STDERR
                a1 = s_op
                invoke fc.write_u64
                a0 = sys.STDERR
                addr.near @a1, s_nl
                invoke fc.write_cstr
                r0 = 1
            end
        end
        ret
    end

// entry_main(arg0=argc, arg1=argv**, arg2=envp**) -> ret0=exit_code
align 4
entry_main:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_argc @ abi.s0, s_argv @ abi.s1, s_i @ abi.s2, s_arg @ abi.s3, s_ctx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_envp: u64, f_tgt: u64, f_seed: u64, f_ops: u64, f_single: u64, f_list: u64, f_cov: u64, f_min: u64), align 16
            s_argc = a0
            s_argv = a1
            mem64[stack + frame.f_envp] = a2

            // Defaults: target="all", seed=1, ops=0 (use target default), single_op=-1, list=0, cov=0, min=0
            addr.near @t0, s_all
            mem64[stack + frame.f_tgt] = t0
            t0 = 1
            mem64[stack + frame.f_seed] = t0
            t0 = 0
            mem64[stack + frame.f_ops] = t0
            mem64[stack + frame.f_list] = t0
            mem64[stack + frame.f_cov] = t0
            mem64[stack + frame.f_min] = t0
            t0 = -1
            mem64[stack + frame.f_single] = t0

            s_i = 1
            while s_i <u s_argc do
                s_arg = mem64[s_argv + s_i * 8]
                a0 = s_arg
                addr.near @a1, s_fl_list
                invoke str.eq
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.f_list] = t0
                    s_i += 1
                    continue
                end
                a0 = s_arg
                addr.near @a1, s_fl_target
                invoke str.eq
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=u s_argc then
                        break
                    end
                    t0 = mem64[s_argv + s_i * 8]
                    mem64[stack + frame.f_tgt] = t0
                    s_i += 1
                    continue
                end
                a0 = s_arg
                addr.near @a1, s_fl_seed
                invoke str.eq
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=u s_argc then
                        break
                    end
                    a0 = mem64[s_argv + s_i * 8]
                    invoke parse_arg_u64
                    mem64[stack + frame.f_seed] = r0
                    s_i += 1
                    continue
                end
                a0 = s_arg
                addr.near @a1, s_fl_ops
                invoke str.eq
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=u s_argc then
                        break
                    end
                    a0 = mem64[s_argv + s_i * 8]
                    invoke parse_arg_u64
                    mem64[stack + frame.f_ops] = r0
                    s_i += 1
                    continue
                end
                a0 = s_arg
                addr.near @a1, s_fl_cov
                invoke str.eq
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.f_cov] = t0
                    s_i += 1
                    continue
                end
                a0 = s_arg
                addr.near @a1, s_fl_min
                invoke str.eq
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.f_min] = t0
                    mem64[stack + frame.f_cov] = t0
                    s_i += 1
                    continue
                end
                a0 = s_arg
                addr.near @a1, s_fl_op
                invoke str.eq
                if r0 ~= 0 then
                    s_i += 1
                    if s_i >=u s_argc then
                        break
                    end
                    a0 = mem64[s_argv + s_i * 8]
                    invoke parse_arg_u64
                    mem64[stack + frame.f_single] = r0
                    s_i += 1
                    continue
                end
                s_i += 1
            end

            t0 = mem64[stack + frame.f_list]
            if t0 ~= 0 then
                a0 = sys.STDOUT
                addr.near @a1, s_hdr_list
                invoke fc.write_cstr
                s_i = 0
                while s_i <u TARGET_COUNT do
                    addr.near @t0, target_tbl
                    t1 = s_i
                    t1 <<= 5
                    s_arg = t0
                    s_arg += t1
                    a0 = sys.STDOUT
                    addr.near @a1, s_two_sp
                    invoke fc.write_cstr
                    a0 = sys.STDOUT
                    a1 = mem64[s_arg + TargetEntry.name]
                    invoke fc.write_cstr
                    a0 = sys.STDOUT
                    addr.near @a1, s_colon_sp
                    invoke fc.write_cstr
                    a0 = sys.STDOUT
                    a1 = mem64[s_arg + TargetEntry.desc]
                    invoke fc.write_cstr
                    a0 = sys.STDOUT
                    addr.near @a1, s_nl
                    invoke fc.write_cstr
                    s_i += 1
                end
                r0 = 0
            else
                // Allocate 4 KiB RW page for FuzzCtx + AbiFrame
                a0 = 4096
                a1 = sys.PROT_READ | sys.PROT_WRITE
                invoke linux.mmap_anon
                if r0 <=s 0 then
                    a0 = sys.STDERR
                    addr.near @a1, s_init_err
                    invoke fc.write_cstr
                    r0 = 1
                else
                    s_ctx = r0
                    a0 = s_ctx
                    a1 = mem64[stack + frame.f_envp]
                    invoke fc.ctx_init
                    if r0 == 0 then
                        a0 = sys.STDERR
                        addr.near @a1, s_init_err
                        invoke fc.write_cstr
                        r0 = 1
                    else
                        t0 = mem64[stack + frame.f_cov]
                        mem64[s_ctx + fc.FuzzCtx.cov_enabled] = t0
                        t0 = mem64[stack + frame.f_min]
                        mem64[s_ctx + fc.FuzzCtx.cov_minimize] = t0
                        a0 = mem64[stack + frame.f_tgt]
                        addr.near @a1, s_all
                        invoke str.eq
                        if r0 ~= 0 then
                            s_i = 0
                            r0 = 0
                            while s_i <u TARGET_COUNT do
                                addr.near @t0, target_tbl
                                t1 = s_i
                                t1 <<= 5
                                a0 = s_ctx
                                a1 = t0
                                a1 += t1
                                a2 = mem64[stack + frame.f_seed]
                                a3 = mem64[stack + frame.f_ops]
                                a4 = mem64[stack + frame.f_single]
                                invoke run_one_target
                                if r0 ~= 0 then
                                    break
                                end
                                s_i += 1
                            end
                        else
                            s_i = 0
                            s_arg = 0
                            while s_i <u TARGET_COUNT do
                                addr.near @t0, target_tbl
                                t1 = s_i
                                t1 <<= 5
                                t0 += t1
                                a0 = mem64[stack + frame.f_tgt]
                                a1 = mem64[t0 + TargetEntry.name]
                                invoke str.eq
                                if r0 ~= 0 then
                                    addr.near @t0, target_tbl
                                    t1 = s_i
                                    t1 <<= 5
                                    s_arg = t0
                                    s_arg += t1
                                    break
                                end
                                s_i += 1
                            end
                            if s_arg == 0 then
                                a0 = sys.STDERR
                                addr.near @a1, s_bad_tgt
                                invoke fc.write_cstr
                                r0 = 1
                            else
                                a0 = s_ctx
                                a1 = s_arg
                                a2 = mem64[stack + frame.f_seed]
                                a3 = mem64[stack + frame.f_ops]
                                a4 = mem64[stack + frame.f_single]
                                invoke run_one_target
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Entry Point ----
// Linux enters _start with 16-byte aligned SP: [sp+0]=argc, [sp+8]=argv[0], ...
if_arch aarch64
align 4
_start:
    ldr x0, [sp, 0]                     // argc
    add x1, sp, 8                       // argv
    add x2, x1, x0, lsl 3
    add x2, x2, 8                       // envp = &argv[argc + 1]
    bl entry_main
    b linux.exit
elseif_arch x86_64
align 16
_start:
    mov rdi, qword [rsp + 0]            // argc
    lea rsi, [rsp + 8]                  // argv
    lea rdx, [rsi + rdi * 8 + 8]        // envp = &argv[argc + 1]
    call entry_main
    mov rdi, rax
    jmp linux.exit
end

// ---- Emit all libraries + fuzzer core + targets ----
emit mem.text
emit str.text
emit fmt.text
emit prs.text
emit prs.text_fp
emit json.text
emit json.text_fp
emit linux.text
emit m3d.text
emit mat.text
emit qoi.text
emit tga.text
emit gltf.text
emit f64b.text
emit apcm.text
emit amix.text
emit aspat.rodata
emit aspat.text
emit asimd.text
emit gmem.text
emit gspv.text
emit ir3.text
emit rdna.text
if_arch aarch64
    emit pm4.text
    emit gfx.text
end

emit fc.text
emit tp.text
emit tj.text
emit tm.text
emit ti.text
emit tg.text
emit ta.text
emit tgm.text
emit tgi.text
emit tcli.text
if_arch aarch64
    emit tgp.text
end

text_end:
align 0x1000
emit fc.rw_data
align 8
__fuzz_cov_prev:
    qword 0
__fuzz_cov_map:
    fill 65536, 0
file_end:
