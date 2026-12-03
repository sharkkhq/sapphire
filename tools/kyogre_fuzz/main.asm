// tools/kyogre_fuzz/main.asm
// Standalone 100% Freestanding Kyogre Assembly Fuzzer (`kyogre_fuzz`, Linux AArch64 ELF64).
//
// Extensible target registry:
//   To add a new fuzz target:
//     1. Create `t_<name>.asm` implementing `fuzz_<name>_one(x0=FuzzCtx*, x1=op_idx) -> x0=0|1`.
//     2. Add 1 `import`, 1 `emit`, and 1 entry to `target_tbl` below!
//
// CLI usage:
//   ./kyogre_fuzz --list
//   ./kyogre_fuzz [--target <name>|all] [--seed <u64>] [--ops <u64>] [--op <u64>]

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/os/linux.asm" as linux
import "std/gfx/math3d.asm" as m3d
import "std/gfx/material.asm" as mat
import "std/gfx/image.asm" as img
import "std/gfx/gltf.asm" as gltf
import "std/gpu/mem.asm" as gmem
import "std/gpu/spirv.asm" as gspv
import "std/gpu/adreno/pm4.asm" as pm4
import "std/gpu/adreno/gfx.asm" as gfx
import "std/gpu/adreno/ir3.asm" as ir3
import "std/gpu/amd/rdna.asm" as rdna

import "core.asm" as fc
import "t_parse.asm" as tp
import "t_json.asm" as tj
import "t_material.asm" as tm
import "t_image.asm" as ti
import "t_gltf.asm" as tg
import "t_gpu_mem.asm" as tgm
import "t_gpu_ir.asm" as tgi
import "t_gpu_pm4.asm" as tgp
import "t_cli.asm" as tcli

bits 64
org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_AARCH64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 2
    word 0, 0, 0
assert $ - ehdr == elf.Elf64Ehdr.SIZE

phdr:
    // PT_LOAD[0]: RX code + rodata
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword text_end - ehdr
    qword text_end - ehdr
    qword 0x1000
    // PT_LOAD[1]: RW data (g_active_ctx)
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_W
    qword rw_start - ehdr
    qword rw_vaddr
    qword rw_vaddr
    qword file_end - rw_start
    qword file_end - rw_start
    qword 0x1000

// ---- CLI strings & target registry ----
s_fl_list:   byte "--list", 0
s_fl_target: byte "--target", 0
s_fl_seed:   byte "--seed", 0
s_fl_ops:    byte "--ops", 0
s_fl_op:     byte "--op", 0
s_all:       byte "all", 0

s_t_parse:   byte "parse", 0
s_t_json:    byte "json", 0
s_t_mat:     byte "material", 0
s_t_img:     byte "image", 0
s_t_gltf:    byte "gltf", 0
s_t_gmem:    byte "gpu_mem", 0
s_t_gir:     byte "gpu_ir", 0
s_t_gpm4:    byte "gpu_pm4", 0
s_t_asm:     byte "asm_diff", 0
s_t_sh:      byte "shader_asm", 0
s_t_adv:     byte "advise_diff", 0
s_t_dis:     byte "dis_diff", 0

s_d_parse:   byte "std/parse.asm ground-truth round-trip + overflow/guard-page oracle", 0
s_d_json:    byte "std/json.asm RFC 8259 DOM/writer/surrogate/depth/guard-page oracle", 0
s_d_mat:     byte "std/gfx/material.asm (.kmat + GGX) & math3d inverse-transpose oracle", 0
s_d_img:     byte "std/gfx/image.asm QOI lossless round-trip + TGA 24/32 RLE guard-page oracle", 0
s_d_gltf:    byte "std/gfx/gltf.asm GLB/glTF ground-truth + adversarial negative oracle", 0
s_d_gmem:    byte "std/gpu/mem.asm TigerBeetle GpuPool/GpuArena state-machine model checker", 0
s_d_gir:     byte "std/gpu/adreno/ir3 + spirv + amd/rdna lowering & structural/CFG validator", 0
s_d_gpm4:    byte "std/gpu/adreno/pm4 + gfx.asm odd-parity decoder & atomic rollback", 0
s_d_asm:     byte "./kyogre vs ./bootstrap/kyogre differential assembler + disasm fuzzer", 0
s_d_sh:      byte "./kyogre shader compute/vertex/fragment compiler crash/hang fuzzer", 0
s_d_adv:     byte "./kyogre vs ./bootstrap/kyogre advise --contracts differential fuzzer", 0
s_d_dis:     byte "./kyogre disasm vs ./bootstrap/kyogre disasm random-bytes differential fuzzer", 0

s_hdr_list:  byte "kyogre_fuzz targets (100% pure Kyogre assembly, TigerBeetle swarm + PROT_NONE guard pages):\n", 0
s_two_sp:    byte "  ", 0
s_colon_sp:  byte ": ", 0
s_ok_pre:    byte "PASS target=", 0
s_k_seed:    byte " seed=", 0
s_k_ops:     byte " ops=", 0
s_k_ok:      byte " ok=", 0
s_k_rej:     byte " rej=", 0
s_k_edge:    byte " edge=", 0
s_k_hash:    byte " hash=0x", 0
s_fail_pre:  byte "FAIL target=", 0
s_k_op:      byte " op=", 0
s_k_msg:     byte " msg=", 0
s_k_d0:      byte " d0=", 0
s_k_d1:      byte " d1=", 0
s_rep_pre:   byte "\n  replay: ./kyogre_fuzz --target ", 0
s_rep_s:     byte " --seed ", 0
s_rep_o:     byte " --op ", 0
s_bad_tgt:   byte "kyogre_fuzz: unknown target (use --list)\n", 0
s_init_err:  byte "kyogre_fuzz: failed to initialize GuardSlots\n", 0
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
    qword s_t_parse, s_d_parse, 2000, tp.fuzz_parse_one
    qword s_t_json,  s_d_json,  1500, tj.fuzz_json_one
    qword s_t_mat,   s_d_mat,   1500, tm.fuzz_material_one
    qword s_t_img,   s_d_img,   1500, ti.fuzz_image_one
    qword s_t_gltf,  s_d_gltf,  1000, tg.fuzz_gltf_one
    qword s_t_gmem,  s_d_gmem,   500, tgm.fuzz_gpu_mem_one
    qword s_t_gir,   s_d_gir,   1000, tgi.fuzz_gpu_ir_one
    qword s_t_gpm4,  s_d_gpm4,  1500, tgp.fuzz_gpu_pm4_one
    qword s_t_asm,   s_d_asm,     80, tcli.fuzz_asm_diff_one
    qword s_t_sh,    s_d_sh,      80, tcli.fuzz_shader_asm_one
    qword s_t_adv,   s_d_adv,     80, tcli.fuzz_advise_diff_one
    qword s_t_dis,   s_d_dis,    120, tcli.fuzz_dis_diff_one
TARGET_COUNT = ($ - target_tbl) >> 5

// Helper: cstr_eq(x0=a*, x1=b*) -> x0=1 equal / 0 not
align 4
cstr_eq:
    ldrb w2, [x0], 1
    ldrb w3, [x1], 1
    cmp w2, w3
    b.ne .no
    cbnz w2, cstr_eq
    mov x0, 1
    ret
.no:
    mov x0, 0
    ret

// Helper: parse_cstr_u64(x0=cstr*) -> x0=val
align 4
parse_cstr_u64:
    mov x1, 0
    mov x2, 10
.lp:
    ldrb w3, [x0], 1
    cbz w3, .done
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .done
    madd x1, x1, x2, x3
    b .lp
.done:
    mov x0, x1
    ret

// run_one_target(x0=FuzzCtx*, x1=TargetEntry*, x2=seed, x3=ops_override, x4=single_op_or_neg1) -> x0=0 ok / 1 fail
align 4
run_one_target:
    frame save x30, x19..x26 align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // entry
        mov x21, x2                     // seed
        mov x22, x3                     // ops
        mov x23, x4                     // single_op
        cbnz x22, .have_ops
        ldr x22, [x20, TargetEntry.default_ops]
    .have_ops:
        // Initialize deterministic Swarm + reset stats & transcript hash
        ldr x0, [x20, TargetEntry.name]
        str x0, [x19, fc.FuzzCtx.target_name]
        str x21, [x19, fc.FuzzCtx.seed]
        movi x0, 14695981039346656037
        str x0, [x19, fc.FuzzCtx.transcript_hash]
        str xzr, [x19, fc.FuzzCtx.stat_ok]
        str xzr, [x19, fc.FuzzCtx.stat_rej]
        str xzr, [x19, fc.FuzzCtx.stat_edge]
        str xzr, [x19, fc.FuzzCtx.fail_msg]

        mov x0, x19
        mov x1, x21
        bl fc.fuzz_swarm_init

        // Determine loop range [x24, x25)
        mov x24, 0
        mov x25, x22
        cmp x23, 0
        b.lt .go_lp
        mov x24, x23
        add x25, x23, 1
    .go_lp:
        ldr x26, [x20, TargetEntry.fn_ptr]
    .lp:
        cmp x24, x25
        b.hs .pass
        str x24, [x19, fc.FuzzCtx.op_idx]
        // Derive deterministic op PRNG directly from (seed, op) for O(1) `--op K` exact replay!
        add x1, x24, 1
        movi x2, 0x9e3779b97f4a7c15
        mul x1, x1, x2
        eor x1, x1, x21
        mov x0, x19
        bl fc.fuzz_prng_seed

        mov x0, x19
        mov x1, x24
        blr x26
        cbnz x0, .failed
        add x24, x24, 1
        b .lp

    .pass:
        mov x0, sys.STDOUT
        adr x1, s_ok_pre
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        ldr x1, [x20, TargetEntry.name]
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        adr x1, s_k_seed
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        mov x1, x21
        bl fc.fuzz_write_u64
        mov x0, sys.STDOUT
        adr x1, s_k_ops
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        sub x1, x25, x24                // Wait: x24 == x25 here; print total executed = (single ? 1 : x22)
        cmp x23, 0
        csel x1, x22, x1, lt
        mov x2, 1
        cmp x23, 0
        csel x1, x2, x1, ge
        bl fc.fuzz_write_u64
        mov x0, sys.STDOUT
        adr x1, s_k_ok
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        ldr x1, [x19, fc.FuzzCtx.stat_ok]
        bl fc.fuzz_write_u64
        mov x0, sys.STDOUT
        adr x1, s_k_rej
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        ldr x1, [x19, fc.FuzzCtx.stat_rej]
        bl fc.fuzz_write_u64
        mov x0, sys.STDOUT
        adr x1, s_k_edge
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        ldr x1, [x19, fc.FuzzCtx.stat_edge]
        bl fc.fuzz_write_u64
        mov x0, sys.STDOUT
        adr x1, s_k_hash
        bl fc.fuzz_write_cstr
        mov x0, sys.STDOUT
        ldr x1, [x19, fc.FuzzCtx.transcript_hash]
        bl fc.fuzz_write_hex64
        mov x0, sys.STDOUT
        adr x1, s_nl
        bl fc.fuzz_write_cstr
        mov x0, 0
        b .done

    .failed:
        mov x0, sys.STDERR
        adr x1, s_fail_pre
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        ldr x1, [x20, TargetEntry.name]
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        adr x1, s_k_seed
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        mov x1, x21
        bl fc.fuzz_write_u64
        mov x0, sys.STDERR
        adr x1, s_k_op
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        mov x1, x24
        bl fc.fuzz_write_u64
        mov x0, sys.STDERR
        adr x1, s_k_msg
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        ldr x1, [x19, fc.FuzzCtx.fail_msg]
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        adr x1, s_k_d0
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        ldr x1, [x19, fc.FuzzCtx.fail_d0]
        bl fc.fuzz_write_u64
        mov x0, sys.STDERR
        adr x1, s_k_d1
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        ldr x1, [x19, fc.FuzzCtx.fail_d1]
        bl fc.fuzz_write_u64
        mov x0, sys.STDERR
        adr x1, s_rep_pre
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        ldr x1, [x20, TargetEntry.name]
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        adr x1, s_rep_s
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        mov x1, x21
        bl fc.fuzz_write_u64
        mov x0, sys.STDERR
        adr x1, s_rep_o
        bl fc.fuzz_write_cstr
        mov x0, sys.STDERR
        mov x1, x24
        bl fc.fuzz_write_u64
        mov x0, sys.STDERR
        adr x1, s_nl
        bl fc.fuzz_write_cstr
        mov x0, 1
    .done:
    end
    ret

// ---- Entry Point ----
align 4
_start:
    ldr x19, [sp, 0]                    // argc
    add x20, sp, 8                      // argv
    add x21, x20, x19, lsl 3
    add x21, x21, 8                     // envp = &argv[argc + 1]

    // Defaults: target="all", seed=1, ops=0 (use target default), single_op=-1
    adr x22, s_all                      // target_name
    mov x23, 1                          // seed
    mov x24, 0                          // ops override
    mov x25, -1                         // single_op
    mov x26, 0                          // list_mode

    mov x27, 1                          // i = 1
.arg_lp:
    cmp x27, x19
    b.hs .args_done
    ldr x28, [x20, x27, lsl 3]
    mov x0, x28
    adr x1, s_fl_list
    bl cstr_eq
    cbz x0, .a_tgt
    mov x26, 1
    add x27, x27, 1
    b .arg_lp
.a_tgt:
    mov x0, x28
    adr x1, s_fl_target
    bl cstr_eq
    cbz x0, .a_seed
    add x27, x27, 1
    cmp x27, x19
    b.hs .args_done
    ldr x22, [x20, x27, lsl 3]
    add x27, x27, 1
    b .arg_lp
.a_seed:
    mov x0, x28
    adr x1, s_fl_seed
    bl cstr_eq
    cbz x0, .a_ops
    add x27, x27, 1
    cmp x27, x19
    b.hs .args_done
    ldr x0, [x20, x27, lsl 3]
    bl parse_cstr_u64
    mov x23, x0
    add x27, x27, 1
    b .arg_lp
.a_ops:
    mov x0, x28
    adr x1, s_fl_ops
    bl cstr_eq
    cbz x0, .a_op
    add x27, x27, 1
    cmp x27, x19
    b.hs .args_done
    ldr x0, [x20, x27, lsl 3]
    bl parse_cstr_u64
    mov x24, x0
    add x27, x27, 1
    b .arg_lp
.a_op:
    mov x0, x28
    adr x1, s_fl_op
    bl cstr_eq
    cbz x0, .a_next
    add x27, x27, 1
    cmp x27, x19
    b.hs .args_done
    ldr x0, [x20, x27, lsl 3]
    bl parse_cstr_u64
    mov x25, x0
    add x27, x27, 1
    b .arg_lp
.a_next:
    add x27, x27, 1
    b .arg_lp

.args_done:
    cbz x26, .do_run
    // --list: print all registered targets and exit 0
    mov x0, sys.STDOUT
    adr x1, s_hdr_list
    bl fc.fuzz_write_cstr
    mov x27, 0
    adr x28, target_tbl
.list_lp:
    cmp x27, TARGET_COUNT
    b.hs .exit_ok
    add x19, x28, x27, lsl 5
    mov x0, sys.STDOUT
    adr x1, s_two_sp
    bl fc.fuzz_write_cstr
    mov x0, sys.STDOUT
    ldr x1, [x19, TargetEntry.name]
    bl fc.fuzz_write_cstr
    mov x0, sys.STDOUT
    adr x1, s_colon_sp
    bl fc.fuzz_write_cstr
    mov x0, sys.STDOUT
    ldr x1, [x19, TargetEntry.desc]
    bl fc.fuzz_write_cstr
    mov x0, sys.STDOUT
    adr x1, s_nl
    bl fc.fuzz_write_cstr
    add x27, x27, 1
    b .list_lp

.do_run:
    // Allocate 4 KiB RW page for FuzzCtx + AbiFrame
    mov x0, 4096
    mov x1, sys.PROT_READ | sys.PROT_WRITE
    bl linux.mmap_anon
    cmp x0, 0
    b.le .init_fail
    mov x26, x0                         // FuzzCtx*
    mov x1, x21                         // envp
    bl fc.fuzz_ctx_init
    cbz x0, .init_fail

    // Check if target == "all"
    mov x0, x22
    adr x1, s_all
    bl cstr_eq
    cbz x0, .run_single

    mov x27, 0
    adr x28, target_tbl
.all_lp:
    cmp x27, TARGET_COUNT
    b.hs .exit_ok
    mov x0, x26
    add x1, x28, x27, lsl 5
    mov x2, x23
    mov x3, x24
    mov x4, x25
    bl run_one_target
    cbnz x0, .exit_fail
    add x27, x27, 1
    b .all_lp

.run_single:
    mov x27, 0
    adr x28, target_tbl
.find_lp:
    cmp x27, TARGET_COUNT
    b.hs .unknown_tgt
    add x19, x28, x27, lsl 5
    mov x0, x22
    ldr x1, [x19, TargetEntry.name]
    bl cstr_eq
    cbnz x0, .found_tgt
    add x27, x27, 1
    b .find_lp
.found_tgt:
    mov x0, x26
    mov x1, x19
    mov x2, x23
    mov x3, x24
    mov x4, x25
    bl run_one_target
    cbnz x0, .exit_fail
    b .exit_ok

.unknown_tgt:
    mov x0, sys.STDERR
    adr x1, s_bad_tgt
    bl fc.fuzz_write_cstr
    b .exit_fail
.init_fail:
    mov x0, sys.STDERR
    adr x1, s_init_err
    bl fc.fuzz_write_cstr
.exit_fail:
    mov x0, 1
    b linux.exit
.exit_ok:
    mov x0, 0
    b linux.exit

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
emit img.text
emit gltf.text
emit gmem.text
emit gspv.text
emit pm4.text
emit gfx.text
emit ir3.text
emit rdna.text

emit fc.text
emit tp.text
emit tj.text
emit tm.text
emit ti.text
emit tg.text
emit tgm.text
emit tgi.text
emit tgp.text
emit tcli.text

text_end:
align 0x1000
rw_start:
rw_vaddr = rw_start
emit fc.rw_data
file_end:
