// tools/kyogre_fuzz/core.asm
// TigerBeetle-inspired deterministic fuzzing core in 100% freestanding Kyogre AArch64 assembly.
//
// Features:
//   - Deterministic xoshiro256** PRNG seeded by splitmix64 (exact `--seed` & `--op` replay)
//   - Swarm testing (per-seed randomized feature weights)
//   - Reusable [PROT_NONE | RW | PROT_NONE] GuardSlots catching 1-byte OOB reads/writes
//   - Async-signal-safe SIGSEGV handler on sigaltstack printing exact reproducer command
//   - Generic AArch64 ABI canary trampoline (`fuzz_abi_call`) checking SP, x18..x28, d8..d15
//     while poisoning caller-saved temps (x9..x15, d16..d31)
//   - Direct Linux clone/execve/wait4 subprocess runner with bounded millisecond timeout

import "std/abi/linux.asm" as sys
import "std/mem.asm" as mem
import "std/fmt.asm" as fmt
import "std/os/linux.asm" as linux

// Extra Linux AArch64 syscall numbers (from /usr/include/asm-generic/unistd.h)
SYS_DUP3         = 24
SYS_MKDIRAT      = 34
SYS_UNLINKAT     = 35
SYS_KILL         = 129
SYS_SIGALTSTACK  = 132
SYS_RT_SIGACTION = 134
SYS_CLONE        = 220
SYS_EXECVE       = 221
SYS_WAIT4        = 260

SIGKILL          = 9
SIGSEGV          = 11
SIGCHLD          = 17
SA_SIGINFO       = 0x00000004
SA_ONSTACK       = 0x08000000
WNOHANG          = 1
PAGE_SIZE        = 4096

// ---- Core Structs ----

struct GuardSlot
    base:        u64                    // +0  mmap start (leading PROT_NONE page)
    rw_start:    u64                    // +8  base + PAGE_SIZE
    rw_end:      u64                    // +16 rw_start + rw_bytes (trailing PROT_NONE starts here)
    total_bytes: u64                    // +24 total mmap size
end
assert GuardSlot.SIZE == 32

struct AbiFrame
    in_x0:        u64                   // +0
    in_x1:        u64                   // +8
    in_x2:        u64                   // +16
    in_x3:        u64                   // +24
    in_x4:        u64                   // +32
    in_x5:        u64                   // +40
    in_x6:        u64                   // +48
    in_x7:        u64                   // +56
    in_d0:        u64                   // +64
    in_d1:        u64                   // +72
    in_d2:        u64                   // +80
    in_d3:        u64                   // +88
    in_d4:        u64                   // +96
    in_d5:        u64                   // +104
    in_d6:        u64                   // +112
    in_d7:        u64                   // +120
    out_x0:       u64                   // +128
    out_x1:       u64                   // +136
    out_x2:       u64                   // +144
    out_x3:       u64                   // +152
    out_d0:       u64                   // +160
    out_d1:       u64                   // +168
    clobber_mask: u64                   // +176 bit 0=SP, 1..11=x18..x28, 12..19=d8..d15
    pad0:         u64                   // +184
end
assert AbiFrame.SIZE == 192

struct SwarmCfg
    valid_pct:     u32                  // +0  25..85
    mutate_pct:    u32                  // +4  15..80
    deep_pct:      u32                  // +8  10..70
    tight_cap_pct: u32                  // +12 15..70
    extreme_pct:   u32                  // +16 15..80
    max_depth:     u32                  // +20 2..10
    pad0:          u32                  // +24
    pad1:          u32                  // +28
end
assert SwarmCfg.SIZE == 32

struct FuzzCtx
    prng_s0:         u64                // +0   xoshiro256** state
    prng_s1:         u64                // +8
    prng_s2:         u64                // +16
    prng_s3:         u64                // +24
    seed:            u64                // +32
    op_idx:          u64                // +40
    target_name:     u64                // +48  cstr*
    envp:            u64                // +56  char** from _start
    transcript_hash: u64                // +64  FNV-1a deterministic run hash
    fail_msg:        u64                // +72  cstr*
    fail_d0:         u64                // +80
    fail_d1:         u64                // +88
    stat_ok:         u64                // +96  outcome histogram counters
    stat_rej:        u64                // +104
    stat_edge:       u64                // +112
    stat_x0:         u64                // +120
    stat_x1:         u64                // +128
    stat_x2:         u64                // +136
    swarm_valid:     u32                // +144 SwarmCfg (32 bytes inline)
    swarm_mutate:    u32                // +148
    swarm_deep:      u32                // +152
    swarm_tight:     u32                // +156
    swarm_extreme:   u32                // +160
    swarm_maxdepth:  u32                // +164
    swarm_pad0:      u32                // +168
    swarm_pad1:      u32                // +172
    in0_base:        u64                // +176 GuardSlot in0  (256 KiB)
    in0_rw_start:    u64                // +184
    in0_rw_end:      u64                // +192
    in0_total:       u64                // +200
    in1_base:        u64                // +208 GuardSlot in1  (64 KiB)
    in1_rw_start:    u64                // +216
    in1_rw_end:      u64                // +224
    in1_total:       u64                // +232
    out0_base:       u64                // +240 GuardSlot out0 (256 KiB)
    out0_rw_start:   u64                // +248
    out0_rw_end:     u64                // +256
    out0_total:      u64                // +264
    out1_base:       u64                // +272 GuardSlot out1 (64 KiB)
    out1_rw_start:   u64                // +280
    out1_rw_end:     u64                // +288
    out1_total:      u64                // +296
    aux_base:        u64                // +304 GuardSlot aux  (64 KiB)
    aux_rw_start:    u64                // +312
    aux_rw_end:      u64                // +320
    aux_total:       u64                // +328
    scratch_buf:     u64                // +336 256 KiB general RW scratch (generators / copies)
    altstack_buf:    u64                // +344 32 KiB sigaltstack
    frame_base:      u64                // +352 pointer to 192-byte AbiFrame (in ctx_page + 512)
    pad_end:         u64                // +360
end
assert FuzzCtx.SIZE == 368

// Offsets inside the single RW page holding FuzzCtx:
//   +0..367   : FuzzCtx
//   +512..703 : AbiFrame (192 bytes)
//   +768..831 : breadcrumb mirror for SIGSEGV handler (active FuzzCtx* stored in RW BSS via pointer)
CTX_FRAME_OFF = 512

// ============================================================================
// Region `rw_data` — Global breadcrumb pointer for async-signal-safe SIGSEGV handler
// ============================================================================
region rw_data, align=8
g_active_ctx: qword 0
end

// ============================================================================
// Region `text` — Core Fuzzer Engine
// ============================================================================
region text, requires=asimd, align=16

// ---- Constant strings & tables ----
s_segv_hdr:    byte "\n[KYOGRE-FUZZ SIGSEGV] OOB/fault caught! target=", 0
s_segv_seed:   byte " seed=", 0
s_segv_op:     byte " op=", 0
s_segv_addr:   byte " fault_addr=0x", 0
s_segv_rep:    byte "\n  replay: ./kyogre_fuzz --target ", 0
s_segv_rep2:   byte " --seed ", 0
s_segv_rep3:   byte " --op ", 0
s_abi_clobber: byte "ABI CLOBBER: callee-saved register or SP corrupted", 0
s_dev_null:    byte "/dev/null", 0
s_hex_dig:     byte "0123456789abcdef"
s_nl:          byte "\n", 0

align 8
boundary_u64_tbl:
    qword 0, 1, 2, 3, 4, 7, 8, 15, 16, 31, 32, 63, 64, 127, 128, 255, 256
    qword 0x7fff, 0x8000, 0xffff, 0x10000
    qword 0x7fffffff, 0x80000000, 0xffffffff, 0x100000000
    qword 0x7fffffffffffffff, 0x8000000000000000, 0xfffffffffffffffe, 0xffffffffffffffff
BOUNDARY_U64_CNT = ($ - boundary_u64_tbl) >> 3

interesting_bytes_tbl:
    byte 0x00, 0x01, 0x09, 0x0a, 0x0d, 0x1f, 0x20, '"'
    byte '\\', '/', ',', ':', '[', ']', '{', '}'
    byte '-', '+', '.', '0', '9', 'e', 'E', 'u'
    byte 0x7f, 0x80, 0xc0, 0xc2, 0xed, 0xf0, 0xf4, 0xff
INTERESTING_BYTES_CNT = $ - interesting_bytes_tbl

// ---- Async-signal-safe minimal print helpers (use SYS_WRITE directly) ----

// fuzz_write_cstr(x0=fd, x1=cstr*)
align 4
fuzz_write_cstr:
    cbz x1, .ret
    mov x2, 0
.len:
    ldrb w3, [x1, x2]
    cbz w3, .go
    add x2, x2, 1
    b .len
.go:
    cbz x2, .ret
    mov x8, sys.SYS_WRITE
    svc 0
.ret:
    ret

// fuzz_write_u64(x0=fd, x1=val)
align 4
fuzz_write_u64:
    sub sp, sp, 48
    add x3, sp, 40
    mov x4, x3
    mov x5, 10
.lp:
    udiv x6, x1, x5
    msub x7, x6, x5, x1
    add w7, w7, '0'
    strb w7, [x3, -1]!
    mov x1, x6
    cbnz x1, .lp
    mov x1, x3
    sub x2, x4, x3
    mov x8, sys.SYS_WRITE
    svc 0
    add sp, sp, 48
    ret

// fuzz_write_hex64(x0=fd, x1=val)
align 4
fuzz_write_hex64:
    sub sp, sp, 32
    adr x4, s_hex_dig
    mov x3, 16
    add x5, sp, 16
.lp:
    and x6, x1, 0xf
    ldrb w7, [x4, x6]
    strb w7, [x5, -1]!
    lsr x1, x1, 4
    subs x3, x3, 1
    b.ne .lp
    mov x1, sp
    mov x2, 16
    mov x8, sys.SYS_WRITE
    svc 0
    add sp, sp, 32
    ret

// ---- Async-signal-safe SIGSEGV handler (x0=sig, x1=siginfo_t*, x2=ucontext*) ----
// siginfo_t.si_addr on Linux AArch64 is at offset +16!
align 4
fuzz_segv_handler:
    mov x19, x1                         // siginfo_t*
    addr x20, g_active_ctx
    ldr  x20, [x20]                     // FuzzCtx*

    mov x0, sys.STDERR
    adr x1, s_segv_hdr
    bl fuzz_write_cstr
    cbz x20, .exit_now
    mov x0, sys.STDERR
    ldr x1, [x20, FuzzCtx.target_name]
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    adr x1, s_segv_seed
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    ldr x1, [x20, FuzzCtx.seed]
    bl fuzz_write_u64
    mov x0, sys.STDERR
    adr x1, s_segv_op
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    ldr x1, [x20, FuzzCtx.op_idx]
    bl fuzz_write_u64
    cbz x19, .rep
    mov x0, sys.STDERR
    adr x1, s_segv_addr
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    ldr x1, [x19, 16]                   // si->si_addr
    bl fuzz_write_hex64
.rep:
    mov x0, sys.STDERR
    adr x1, s_segv_rep
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    ldr x1, [x20, FuzzCtx.target_name]
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    adr x1, s_segv_rep2
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    ldr x1, [x20, FuzzCtx.seed]
    bl fuzz_write_u64
    mov x0, sys.STDERR
    adr x1, s_segv_rep3
    bl fuzz_write_cstr
    mov x0, sys.STDERR
    ldr x1, [x20, FuzzCtx.op_idx]
    bl fuzz_write_u64
    mov x0, sys.STDERR
    adr x1, s_nl
    bl fuzz_write_cstr
.exit_now:
    mov x0, 139
    mov x8, sys.SYS_EXIT_GROUP
    svc 0

// ---- Deterministic PRNG: splitmix64 -> xoshiro256** ----

// splitmix64_step(x0=state) -> x0=out, x1=next_state
align 4
splitmix64_step:
    movi x2, 0x9e3779b97f4a7c15
    add x1, x0, x2
    mov x0, x1
    eor x0, x0, x0, lsr 30
    movi x2, 0xbf58476d1ce4e5b9
    mul x0, x0, x2
    eor x0, x0, x0, lsr 27
    movi x2, 0x94d049bb133111eb
    mul x0, x0, x2
    eor x0, x0, x0, lsr 31
    ret

// fuzz_prng_seed(x0=FuzzCtx*, x1=seed)
align 4
fuzz_prng_seed:
    frame save x30, x19 align 16
        mov x19, x0
        mov x0, x1
        bl splitmix64_step
        str x0, [x19, FuzzCtx.prng_s0]
        mov x0, x1
        bl splitmix64_step
        str x0, [x19, FuzzCtx.prng_s1]
        mov x0, x1
        bl splitmix64_step
        str x0, [x19, FuzzCtx.prng_s2]
        mov x0, x1
        bl splitmix64_step
        str x0, [x19, FuzzCtx.prng_s3]
    end
    ret

// fuzz_prng_u64(x0=FuzzCtx*) -> x0=u64
align 4
fuzz_prng_u64:
    ldp x1, x2, [x0, FuzzCtx.prng_s0]   // s0, s1
    ldp x3, x4, [x0, FuzzCtx.prng_s2]   // s2, s3
    // res = rotl64(s1 * 5, 7) * 9
    add x5, x2, x2, lsl 2               // s1 * 5
    ror x5, x5, 57                      // rotl 7 = ror 57
    add x5, x5, x5, lsl 3               // * 9
    lsl x6, x2, 17                      // t = s1 << 17
    eor x3, x3, x1                      // s2 ^= s0
    eor x4, x4, x2                      // s3 ^= s1
    eor x2, x2, x3                      // s1 ^= s2
    eor x1, x1, x4                      // s0 ^= s3
    eor x3, x3, x6                      // s2 ^= t
    ror x4, x4, 19                      // s3 = rotl(s3, 45) = ror(s3, 19)
    stp x1, x2, [x0, FuzzCtx.prng_s0]
    stp x3, x4, [x0, FuzzCtx.prng_s2]
    mov x0, x5
    ret

// fuzz_prng_range(x0=FuzzCtx*, x1=lo, x2=hi) -> x0 in [lo, hi] inclusive
align 4
fuzz_prng_range:
    frame save x30, x19..x20 align 16
        cmp x2, x1
        b.ls .ret_lo
        mov x19, x1
        sub x20, x2, x1
        add x20, x20, 1                 // span = hi - lo + 1
        bl fuzz_prng_u64
        umulh x0, x0, x20               // Lemire unbiased range reduction
        add x0, x0, x19
        b .done
    .ret_lo:
        mov x0, x1
    .done:
    end
    ret

// fuzz_prng_pct(x0=FuzzCtx*, x1=pct_0_100) -> x0=1 or 0
align 4
fuzz_prng_pct:
    frame save x30, x19 align 16
        cbz x1, .no
        cmp x1, 100
        b.hs .yes
        mov x19, x1
        mov x1, 0
        mov x2, 99
        bl fuzz_prng_range
        cmp x0, x19
        cset x0, lo
        b .done
    .yes:
        mov x0, 1
        b .done
    .no:
        mov x0, 0
    .done:
    end
    ret

// fuzz_prng_boundary_u64(x0=FuzzCtx*) -> x0=adversarial u64
align 4
fuzz_prng_boundary_u64:
    frame save x30, x19 align 16
        mov x19, x0
        mov x1, 0
        mov x2, 3
        bl fuzz_prng_range
        cbz x0, .from_tbl
        cmp x0, 1
        b.eq .pow2_off
        cmp x0, 2
        b.eq .small_mask
        mov x0, x19
        bl fuzz_prng_u64
        b .done
    .from_tbl:
        mov x0, x19
        mov x1, 0
        mov x2, BOUNDARY_U64_CNT - 1
        bl fuzz_prng_range
        adr x1, boundary_u64_tbl
        ldr x0, [x1, x0, lsl 3]
        b .done
    .pow2_off:
        mov x0, x19
        mov x1, 0
        mov x2, 63
        bl fuzz_prng_range
        mov x1, 1
        lsl x1, x1, x0
        mov x0, x19
        mov x2, 4
        mov x3, x1
        mov x1, 0
        bl fuzz_prng_range              // 0..4 -> -2..+2
        sub x0, x0, 2
        add x0, x3, x0
        b .done
    .small_mask:
        mov x0, x19
        bl fuzz_prng_u64
        and x0, x0, 0xfffff
    .done:
    end
    ret

// fuzz_prng_fill_bytes(x0=FuzzCtx*, x1=dst*, x2=len)
align 4
fuzz_prng_fill_bytes:
    frame save x30, x19..x21 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
    .lp8:
        cmp x21, 8
        b.lo .tail
        mov x0, x19
        bl fuzz_prng_u64
        str x0, [x20], 8
        sub x21, x21, 8
        b .lp8
    .tail:
        cbz x21, .done
        mov x0, x19
        bl fuzz_prng_u64
        mov x1, x0
    .tlp:
        strb w1, [x20], 1
        lsr x1, x1, 8
        subs x21, x21, 1
        b.ne .tlp
    .done:
    end
    ret

// fuzz_mutate_bytes(x0=FuzzCtx*, x1=buf*, x2=len, x3=cap, x4=max_edits) -> x0=new_len
align 4
fuzz_mutate_bytes:
    frame save x30, x19..x24 align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // buf
        mov x21, x2                     // len
        mov x22, x3                     // cap
        mov x1, 1
        mov x2, x4
        bl fuzz_prng_range
        mov x23, x0                     // edits
    .elp:
        cbz x23, .done
        sub x23, x23, 1
        cbnz x21, .pick_op
        cbz x22, .done
        mov x0, x19
        bl fuzz_prng_u64
        strb w0, [x20, 0]
        mov x21, 1
        b .elp
    .pick_op:
        mov x0, x19
        mov x1, 0
        mov x2, 5
        bl fuzz_prng_range
        cbz x0, .op_bitflip
        cmp x0, 1
        b.eq .op_interest
        cmp x0, 2
        b.eq .op_randbyte
        cmp x0, 3
        b.eq .op_trunc
        cmp x0, 4
        b.eq .op_insert
        // op 5: overwrite 4-byte boundary u32
        cmp x21, 4
        b.lo .op_bitflip
        mov x0, x19
        mov x1, 0
        sub x2, x21, 4
        bl fuzz_prng_range
        mov x24, x0
        mov x0, x19
        bl fuzz_prng_boundary_u64
        strb w0, [x20, x24]
        lsr w0, w0, 8
        add x24, x24, 1
        strb w0, [x20, x24]
        lsr w0, w0, 8
        add x24, x24, 1
        strb w0, [x20, x24]
        lsr w0, w0, 8
        add x24, x24, 1
        strb w0, [x20, x24]
        b .elp
    .op_bitflip:
        mov x0, x19
        mov x1, 0
        sub x2, x21, 1
        bl fuzz_prng_range
        mov x24, x0
        mov x0, x19
        mov x1, 0
        mov x2, 7
        bl fuzz_prng_range
        mov w1, 1
        lsl w1, w1, w0
        ldrb w2, [x20, x24]
        eor w2, w2, w1
        strb w2, [x20, x24]
        b .elp
    .op_interest:
        mov x0, x19
        mov x1, 0
        sub x2, x21, 1
        bl fuzz_prng_range
        mov x24, x0
        mov x0, x19
        mov x1, 0
        mov x2, INTERESTING_BYTES_CNT - 1
        bl fuzz_prng_range
        adr x1, interesting_bytes_tbl
        ldrb w2, [x1, x0]
        strb w2, [x20, x24]
        b .elp
    .op_randbyte:
        mov x0, x19
        mov x1, 0
        sub x2, x21, 1
        bl fuzz_prng_range
        mov x24, x0
        mov x0, x19
        bl fuzz_prng_u64
        strb w0, [x20, x24]
        b .elp
    .op_trunc:
        cmp x21, 1
        b.ls .elp
        mov x0, x19
        mov x1, 0
        sub x2, x21, 1
        bl fuzz_prng_range
        mov x21, x0
        b .elp
    .op_insert:
        cmp x21, x22
        b.hs .elp
        mov x0, x19
        mov x1, 0
        mov x2, x21
        bl fuzz_prng_range
        mov x24, x0                     // insert pos
        // shift tail right by 1
        mov x1, x21
    .sh_lp:
        cmp x1, x24
        b.ls .sh_done
        sub x2, x1, 1
        ldrb w3, [x20, x2]
        strb w3, [x20, x1]
        mov x1, x2
        b .sh_lp
    .sh_done:
        mov x0, x19
        mov x1, 0
        mov x2, INTERESTING_BYTES_CNT - 1
        bl fuzz_prng_range
        adr x1, interesting_bytes_tbl
        ldrb w2, [x1, x0]
        strb w2, [x20, x24]
        add x21, x21, 1
        b .elp
    .done:
        mov x0, x21
    end
    ret

// fuzz_swarm_init(x0=FuzzCtx*, x1=master_seed)
align 4
fuzz_swarm_init:
    frame save x30, x19 align 16
        mov x19, x0
        bl fuzz_prng_seed
        mov x0, x19
        mov x1, 25
        mov x2, 85
        bl fuzz_prng_range
        str w0, [x19, FuzzCtx.swarm_valid]
        mov x0, x19
        mov x1, 15
        mov x2, 80
        bl fuzz_prng_range
        str w0, [x19, FuzzCtx.swarm_mutate]
        mov x0, x19
        mov x1, 10
        mov x2, 70
        bl fuzz_prng_range
        str w0, [x19, FuzzCtx.swarm_deep]
        mov x0, x19
        mov x1, 15
        mov x2, 70
        bl fuzz_prng_range
        str w0, [x19, FuzzCtx.swarm_tight]
        mov x0, x19
        mov x1, 15
        mov x2, 80
        bl fuzz_prng_range
        str w0, [x19, FuzzCtx.swarm_extreme]
        mov x0, x19
        mov x1, 2
        mov x2, 8
        bl fuzz_prng_range
        str w0, [x19, FuzzCtx.swarm_maxdepth]
    end
    ret

// fuzz_mix(x0=FuzzCtx*, x1=val) — fold observable result into deterministic transcript hash
align 4
fuzz_mix:
    ldr x2, [x0, FuzzCtx.transcript_hash]
    eor x2, x2, x1
    movi x3, 1099511628211              // FNV-1a 64-bit prime
    mul x2, x2, x3
    str x2, [x0, FuzzCtx.transcript_hash]
    ret

// ---- GuardSlot Allocator ([PROT_NONE | RW | PROT_NONE]) ----

// fuzz_guard_alloc(x0=GuardSlot*, x1=min_rw_bytes) -> x0=1 ok / 0 fail
align 4
fuzz_guard_alloc:
    frame save x30, x19..x21 align 16
        mov x19, x0
        add x20, x1, PAGE_SIZE - 1
        bic x20, x20, PAGE_SIZE - 1     // rw_bytes aligned up to PAGE_SIZE
        add x21, x20, PAGE_SIZE * 2     // total = rw_bytes + 2 guard pages
        mov x0, 0
        mov x1, x21
        mov x2, sys.PROT_READ | sys.PROT_WRITE
        mov x3, sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
        mov x4, -1
        mov x5, 0
        bl linux.mmap
        cmp x0, 0
        b.le .fail
        str x0, [x19, GuardSlot.base]
        add x1, x0, PAGE_SIZE
        str x1, [x19, GuardSlot.rw_start]
        add x2, x1, x20
        str x2, [x19, GuardSlot.rw_end]
        str x21, [x19, GuardSlot.total_bytes]
        // Protect leading guard page: mprotect(base, PAGE_SIZE, PROT_NONE)
        mov x1, PAGE_SIZE
        mov x2, sys.PROT_NONE
        mov x8, sys.SYS_MPROTECT
        svc 0
        cbnz x0, .fail
        // Protect trailing guard page: mprotect(rw_end, PAGE_SIZE, PROT_NONE)
        ldr x0, [x19, GuardSlot.rw_end]
        mov x1, PAGE_SIZE
        mov x2, sys.PROT_NONE
        mov x8, sys.SYS_MPROTECT
        svc 0
        cbnz x0, .fail
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// fuzz_guard_place_bytes(x0=GuardSlot*, x1=src*, x2=len) -> x0=start, x1=end
// Places [src, src+len) right-aligned against trailing PROT_NONE page!
align 4
fuzz_guard_place_bytes:
    frame save x30, x19..x20 align 16
        ldr x19, [x0, GuardSlot.rw_end] // end
        sub x20, x19, x2                // start = end - len
        cbz x2, .ok
        mov x0, x20
        bl mem.copy
    .ok:
        mov x0, x20
        mov x1, x19
    end
    ret

// fuzz_guard_place_aligned(x0=GuardSlot*, x1=size, x2=align_pow2) -> x0=ptr (zeroed)
align 4
fuzz_guard_place_aligned:
    frame save x30, x19..x20 align 16
        sub x3, x2, 1
        add x4, x1, x3
        bic x4, x4, x3                  // padded = align_up(size, align)
        ldr x5, [x0, GuardSlot.rw_end]
        sub x19, x5, x4
        bic x19, x19, x3
        mov x20, x1
        cbz x20, .ok
        mov x0, x19
        mov x1, x20
        bl mem.zero
    .ok:
        mov x0, x19
    end
    ret

// fuzz_ctx_init(x0=FuzzCtx*, x1=envp) -> x0=1 ok / 0 fail
align 4
fuzz_ctx_init:
    frame save x30, x19, locals(sa: u8[32], ss: u8[24]) align 16
        mov x19, x0
        str x1, [x19, FuzzCtx.envp]
        add x2, x19, CTX_FRAME_OFF
        str x2, [x19, FuzzCtx.frame_base]

        // Allocate 5 GuardSlots: in0(256K), in1(64K), out0(256K), out1(64K), aux(64K)
        add x0, x19, FuzzCtx.in0_base
        mov x1, 262144
        bl fuzz_guard_alloc
        cbz x0, .fail
        add x0, x19, FuzzCtx.in1_base
        mov x1, 65536
        bl fuzz_guard_alloc
        cbz x0, .fail
        add x0, x19, FuzzCtx.out0_base
        mov x1, 262144
        bl fuzz_guard_alloc
        cbz x0, .fail
        add x0, x19, FuzzCtx.out1_base
        mov x1, 65536
        bl fuzz_guard_alloc
        cbz x0, .fail
        add x0, x19, FuzzCtx.aux_base
        mov x1, 65536
        bl fuzz_guard_alloc
        cbz x0, .fail

        // Allocate 256 KiB general scratch buffer + 32 KiB sigaltstack
        mov x0, 262144
        mov x1, sys.PROT_READ | sys.PROT_WRITE
        bl linux.mmap_anon
        cmp x0, 0
        b.le .fail
        str x0, [x19, FuzzCtx.scratch_buf]

        mov x0, 32768
        mov x1, sys.PROT_READ | sys.PROT_WRITE
        bl linux.mmap_anon
        cmp x0, 0
        b.le .fail
        str x0, [x19, FuzzCtx.altstack_buf]

        // Install sigaltstack so SIGSEGV handler runs cleanly even on stack overflow
        add x1, sp, frame.ss
        str x0,  [x1, 0]                // ss_sp
        str xzr, [x1, 8]                // ss_flags = 0
        mov x2, 32768
        str x2,  [x1, 16]               // ss_size
        mov x0, x1
        mov x1, 0
        mov x8, SYS_SIGALTSTACK
        svc 0

        // Publish active ctx pointer and install rt_sigaction(SIGSEGV)
        addr x1, g_active_ctx
        str  x19, [x1]

        add x1, sp, frame.sa
        adr x2, fuzz_segv_handler
        str x2, [x1, 0]                 // sa_handler
        movi x2, SA_SIGINFO | SA_ONSTACK
        str x2, [x1, 8]                 // sa_flags
        str xzr, [x1, 16]               // sa_restorer = 0 (kernel uses vDSO on AArch64)
        str xzr, [x1, 24]               // sa_mask = 0
        mov x0, SIGSEGV
        mov x2, 0
        mov x3, 8                       // sizeof(sigset_t) = 8 on Linux AArch64
        mov x8, SYS_RT_SIGACTION
        svc 0
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// ---- Generic AArch64 ABI Canary Trampoline ----
// fuzz_abi_call(x0 = fn_ptr, x1 = AbiFrame*) -> x0 = clobber_mask (0 == clean!)
align 4
fuzz_abi_call:
    sub sp, sp, 192
    stp x29, x30, [sp, 0]
    stp x18, x19, [sp, 16]
    stp x20, x21, [sp, 32]
    stp x22, x23, [sp, 48]
    stp x24, x25, [sp, 64]
    stp x26, x27, [sp, 80]
    stp x28, x1,  [sp, 96]              // [sp, 104] = AbiFrame*
    stp d8,  d9,  [sp, 112]
    stp d10, d11, [sp, 128]
    stp d12, d13, [sp, 144]
    stp d14, d15, [sp, 160]
    mov x29, sp

    mov x16, x0
    mov x17, x1

    // Load unique deterministic canaries into x18..x28 & d8..d15
    movi x18, 0xa518a518a518a518
    movi x19, 0xa519a519a519a519
    movi x20, 0xa520a520a520a520
    movi x21, 0xa521a521a521a521
    movi x22, 0xa522a522a522a522
    movi x23, 0xa523a523a523a523
    movi x24, 0xa524a524a524a524
    movi x25, 0xa525a525a525a525
    movi x26, 0xa526a526a526a526
    movi x27, 0xa527a527a527a527
    movi x28, 0xa528a528a528a528

    movi x9, 0x3fd80000a508a508
    fmov d8, x9
    movi x9, 0x3fd90000a509a509
    fmov d9, x9
    movi x9, 0x3fda0000a510a510
    fmov d10, x9
    movi x9, 0x3fdb0000a511a511
    fmov d11, x9
    movi x9, 0x3fdc0000a512a512
    fmov d12, x9
    movi x9, 0x3fdd0000a513a513
    fmov d13, x9
    movi x9, 0x3fde0000a514a514
    fmov d14, x9
    movi x9, 0x3fdf0000a515a515
    fmov d15, x9

    // Poison caller-saved temps (x9..x15, d16..d31) to catch uninitialized-register reads
    movi x9, 0xdeadbeefcafebabe
    mov x10, x9
    mov x11, x9
    mov x12, x9
    mov x13, x9
    mov x14, x9
    mov x15, x9
    movi x8, 0x7ff80000deadc0de
    fmov d16, x8
    fmov d17, x8
    fmov d18, x8
    fmov d19, x8
    fmov d20, x8
    fmov d21, x8
    fmov d22, x8
    fmov d23, x8
    fmov d24, x8
    fmov d25, x8
    fmov d26, x8
    fmov d27, x8
    fmov d28, x8
    fmov d29, x8
    fmov d30, x8
    fmov d31, x8

    ldp x0, x1, [x17, 0]
    ldp x2, x3, [x17, 16]
    ldp x4, x5, [x17, 32]
    ldp x6, x7, [x17, 48]
    ldp d0, d1, [x17, 64]
    ldp d2, d3, [x17, 80]
    ldp d4, d5, [x17, 96]
    ldp d6, d7, [x17, 112]

    blr x16

    mov x10, 0
    mov x11, sp
    cmp x11, x29
    b.eq .sp_ok
    orr x10, x10, 1
    mov sp, x29
.sp_ok:
    ldr x17, [sp, 104]
    stp x0, x1, [x17, 128]
    stp x2, x3, [x17, 144]
    stp d0, d1, [x17, 160]

    movi x12, 0xa518a518a518a518
    cmp x18, x12
    b.eq .c19
    orr x10, x10, (1 << 1)
.c19:
    movi x12, 0xa519a519a519a519
    cmp x19, x12
    b.eq .c20
    orr x10, x10, (1 << 2)
.c20:
    movi x12, 0xa520a520a520a520
    cmp x20, x12
    b.eq .c21
    orr x10, x10, (1 << 3)
.c21:
    movi x12, 0xa521a521a521a521
    cmp x21, x12
    b.eq .c22
    orr x10, x10, (1 << 4)
.c22:
    movi x12, 0xa522a522a522a522
    cmp x22, x12
    b.eq .c23
    orr x10, x10, (1 << 5)
.c23:
    movi x12, 0xa523a523a523a523
    cmp x23, x12
    b.eq .c24
    orr x10, x10, (1 << 6)
.c24:
    movi x12, 0xa524a524a524a524
    cmp x24, x12
    b.eq .c25
    orr x10, x10, (1 << 7)
.c25:
    movi x12, 0xa525a525a525a525
    cmp x25, x12
    b.eq .c26
    orr x10, x10, (1 << 8)
.c26:
    movi x12, 0xa526a526a526a526
    cmp x26, x12
    b.eq .c27
    orr x10, x10, (1 << 9)
.c27:
    movi x12, 0xa527a527a527a527
    cmp x27, x12
    b.eq .c28
    orr x10, x10, (1 << 10)
.c28:
    movi x12, 0xa528a528a528a528
    cmp x28, x12
    b.eq .cd8
    orr x10, x10, (1 << 11)
.cd8:
    fmov x11, d8
    movi x12, 0x3fd80000a508a508
    cmp x11, x12
    b.eq .cd9
    orr x10, x10, (1 << 12)
.cd9:
    fmov x11, d9
    movi x12, 0x3fd90000a509a509
    cmp x11, x12
    b.eq .cd10
    orr x10, x10, (1 << 13)
.cd10:
    fmov x11, d10
    movi x12, 0x3fda0000a510a510
    cmp x11, x12
    b.eq .cd11
    orr x10, x10, (1 << 14)
.cd11:
    fmov x11, d11
    movi x12, 0x3fdb0000a511a511
    cmp x11, x12
    b.eq .cd12
    orr x10, x10, (1 << 15)
.cd12:
    fmov x11, d12
    movi x12, 0x3fdc0000a512a512
    cmp x11, x12
    b.eq .cd13
    orr x10, x10, (1 << 16)
.cd13:
    fmov x11, d13
    movi x12, 0x3fdd0000a513a513
    cmp x11, x12
    b.eq .cd14
    orr x10, x10, (1 << 17)
.cd14:
    fmov x11, d14
    movi x12, 0x3fde0000a514a514
    cmp x11, x12
    b.eq .cd15
    orr x10, x10, (1 << 18)
.cd15:
    fmov x11, d15
    movi x12, 0x3fdf0000a515a515
    cmp x11, x12
    b.eq .ret
    orr x10, x10, (1 << 19)
.ret:
    str x10, [x17, AbiFrame.clobber_mask]
    mov x0, x10

    ldp d14, d15, [sp, 160]
    ldp d12, d13, [sp, 144]
    ldp d10, d11, [sp, 128]
    ldp d8,  d9,  [sp, 112]
    ldr x28,      [sp, 96]
    ldp x26, x27, [sp, 80]
    ldp x24, x25, [sp, 64]
    ldp x22, x23, [sp, 48]
    ldp x20, x21, [sp, 32]
    ldp x18, x19, [sp, 16]
    ldp x29, x30, [sp, 0]
    add sp, sp, 192
    ret

// fuzz_call(x0=FuzzCtx*, x1=fn_ptr) -> x0=0 ok / 1 ABI_CLOBBER
// Calls fn_ptr using ctx.frame; on ABI clobber, sets ctx.fail_msg & fail_d0=mask.
align 4
fuzz_call:
    frame save x30, x19 align 16
        mov x19, x0
        mov x0, x1
        ldr x1, [x19, FuzzCtx.frame_base]
        bl fuzz_abi_call
        cbz x0, .ok
        adr x1, s_abi_clobber
        str x1, [x19, FuzzCtx.fail_msg]
        str x0, [x19, FuzzCtx.fail_d0]
        mov x0, 1
        b .done
    .ok:
        mov x0, 0
    .done:
    end
    ret

// fuzz_set_fail(x0=FuzzCtx*, x1=msg_cstr*, x2=d0, x3=d1) -> x0=1
align 4
fuzz_set_fail:
    str x1, [x0, FuzzCtx.fail_msg]
    str x2, [x0, FuzzCtx.fail_d0]
    str x3, [x0, FuzzCtx.fail_d1]
    mov x0, 1
    ret

// ---- File & Subprocess Helpers (for CLI differential targets) ----

// fuzz_write_file(x0=path_cstr*, x1=data*, x2=len) -> x0=1 ok / 0 fail
align 4
fuzz_write_file:
    frame save x30, x19..x21 align 16
        mov x19, x1
        mov x20, x2
        mov x1, x0
        mov x0, sys.AT_FDCWD
        mov x2, sys.O_WRCREAT
        mov x3, 0x1a4
        mov x8, sys.SYS_OPENAT
        svc 0
        cmp x0, 0
        b.lt .fail
        mov x21, x0
        mov x1, x19
        mov x2, x20
        bl linux.write_all
        cmp x0, x20
        b.ne .close_fail
        mov x0, x21
        mov x8, sys.SYS_CLOSE
        svc 0
        mov x0, 1
        b .done
    .close_fail:
        mov x0, x21
        mov x8, sys.SYS_CLOSE
        svc 0
    .fail:
        mov x0, 0
    .done:
    end
    ret

// fuzz_read_file(x0=path_cstr*, x1=buf*, x2=cap) -> x0=bytes_read or -1
align 4
fuzz_read_file:
    frame save x30, x19..x22 align 16
        mov x19, x1
        mov x20, x2
        mov x1, x0
        mov x0, sys.AT_FDCWD
        mov x2, sys.O_RDONLY
        mov x3, 0
        mov x8, sys.SYS_OPENAT
        svc 0
        cmp x0, 0
        b.lt .fail
        mov x21, x0
        mov x22, 0
    .rlp:
        sub x2, x20, x22
        cbz x2, .rdone
        mov x0, x21
        add x1, x19, x22
        mov x8, sys.SYS_READ
        svc 0
        cmp x0, 0
        b.le .rdone
        add x22, x22, x0
        b .rlp
    .rdone:
        mov x0, x21
        mov x8, sys.SYS_CLOSE
        svc 0
        mov x0, x22
        b .done
    .fail:
        mov x0, -1
    .done:
    end
    ret

// fuzz_run_cmd(x0=FuzzCtx*, x1=exe_cstr*, x2=argv**, x3=timeout_ms, x4=stdout_path_or_0)
//   -> x0 = exit_code (>=0) if normal exit, -(signal) if killed by signal, -999 if timeout, -998 on fork fail.
align 4
fuzz_run_cmd:
    frame save x30, x19..x24, locals(wstatus: u32, pad0: u32, ts: u8[16]) align 16
        mov x19, x0                     // ctx
        mov x20, x1                     // exe
        mov x21, x2                     // argv
        mov x22, x3                     // timeout_ms
        mov x23, x4                     // stdout_path (or 0 -> /dev/null)

        // clone(SIGCHLD, 0, 0, 0, 0) == fork() on Linux AArch64
        mov x0, SIGCHLD
        mov x1, 0
        mov x2, 0
        mov x3, 0
        mov x4, 0
        mov x8, SYS_CLONE
        svc 0
        cmp x0, 0
        b.lt .fork_fail
        cbnz x0, .parent

        // ---- Child process: redirect stdout & stderr, then execve ----
        mov x0, sys.AT_FDCWD
        adr x1, s_dev_null
        mov x2, sys.O_RDWR
        mov x3, 0
        mov x8, sys.SYS_OPENAT
        svc 0
        cmp x0, 0
        b.lt .ch_stdout
        mov x24, x0                     // null_fd
        mov x1, sys.STDERR
        mov x2, 0
        mov x8, SYS_DUP3
        svc 0
        cbnz x23, .ch_stdout
        mov x0, x24
        mov x1, sys.STDOUT
        mov x2, 0
        mov x8, SYS_DUP3
        svc 0
        cmp x24, 2
        b.le .ch_exec
        mov x0, x24
        mov x8, sys.SYS_CLOSE
        svc 0
        b .ch_exec
    .ch_stdout:
        cbz x23, .ch_exec
        mov x0, sys.AT_FDCWD
        mov x1, x23
        mov x2, sys.O_WRCREAT
        mov x3, 0x1a4
        mov x8, sys.SYS_OPENAT
        svc 0
        cmp x0, 0
        b.lt .ch_exec
        mov x24, x0
        mov x1, sys.STDOUT
        mov x2, 0
        mov x8, SYS_DUP3
        svc 0
        cmp x24, 2
        b.le .ch_exec
        mov x0, x24
        mov x8, sys.SYS_CLOSE
        svc 0
    .ch_exec:
        mov x0, x20
        mov x1, x21
        ldr x2, [x19, FuzzCtx.envp]
        mov x8, SYS_EXECVE
        svc 0
        mov x0, 127
        mov x8, sys.SYS_EXIT_GROUP
        svc 0

    .parent:
        mov x24, x0                     // child pid
    .wlp:
        mov x0, x24
        add x1, sp, frame.wstatus
        mov x2, WNOHANG
        mov x3, 0
        mov x8, SYS_WAIT4
        svc 0
        cmp x0, x24
        b.eq .reaped
        cbz x22, .timed_out
        sub x22, x22, 1
        // Sleep 1 ms
        add x0, sp, frame.ts
        str xzr, [x0, 0]
        movi x1, 1000000
        str x1, [x0, 8]
        mov x1, 0
        mov x8, sys.SYS_NANOSLEEP
        svc 0
        b .wlp
    .timed_out:
        mov x0, x24
        mov x1, SIGKILL
        mov x8, SYS_KILL
        svc 0
        mov x0, x24
        add x1, sp, frame.wstatus
        mov x2, 0
        mov x3, 0
        mov x8, SYS_WAIT4
        svc 0
        mov x0, -999
        b .done
    .reaped:
        ldr w1, [sp, frame.wstatus]
        and w2, w1, 0x7f
        cbnz w2, .was_sig
        ubfx x0, x1, 8, 8               // WEXITSTATUS
        b .done
    .was_sig:
        neg x0, x2                      // -WTERMSIG
        b .done
    .fork_fail:
        mov x0, -998
    .done:
    end
    ret

end
