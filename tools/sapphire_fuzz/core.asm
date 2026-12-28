// tools/sapphire_fuzz/core.asm
// TigerBeetle-inspired deterministic fuzzing core in 100% freestanding dual-arch Sapphire assembly
// (supports both Linux sysv_x64 and Linux aapcs64).
//
// Features:
//   - Deterministic xoshiro256** PRNG seeded by splitmix64 (exact `--seed` & `--op` replay)
//   - Swarm testing (per-seed randomized feature weights)
//   - Reusable [PROT_NONE | RW | PROT_NONE] GuardSlots catching 1-byte OOB reads/writes
//   - Async-signal-safe SIGSEGV handler on sigaltstack printing exact reproducer command
//   - Dual-arch ABI canary trampoline (`abi_call`) checking callee-saved regs + SP
//     while poisoning caller-saved temps
//   - Direct Linux clone/execve/wait4 subprocess runner with bounded millisecond timeout

import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/fmt.hydro" as fmt
import "std/os/linux.asm" as linux

if_arch x86
    bits 64
end

// Signal / altstack constants not in std/abi/linux.asm
if_arch aarch64
    SYS_SIGALTSTACK = 132
elseif_arch x86_64
    SYS_SIGALTSTACK = 131
    SYS_RT_SIGRETURN = 15
    SA_RESTORER      = 0x04000000
else
    assert 0
end

SIGSEGV          = 11
SA_SIGINFO       = 0x00000004
SA_ONSTACK       = 0x08000000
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
    clobber_mask: u64                   // +176 bit 0=SP, 1..N=callee-saved regs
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
    cov_virgin:      u64                // +360 64 KiB virgin edge bitmap (0xFF = unseen, 0x00 = seen)
    cov_min_virgin:  u64                // +368 64 KiB scratch virgin map for corpus minimization
    cov_corpus:      u64                // +376 dynamic array of CovEntry (16B: op_idx, new_edges)
    cov_corpus_len:  u64                // +384 number of corpus entries
    cov_corpus_cap:  u64                // +392 capacity in CovEntry units
    cov_enabled:     u64                // +400 1 when --fuzz-cov is active
    cov_minimize:    u64                // +408 1 when --minimize is active
    cov_edges_total: u64                // +416 total unique edges discovered
    cov_min_kept:    u64                // +424 minimized corpus size
end
assert FuzzCtx.SIZE == 432

struct CovEntry
    op_idx:    u64                      // +0
    new_edges: u64                      // +8
end
assert CovEntry.SIZE == 16

// Offsets inside the single RW page holding FuzzCtx:
//   +0..367   : FuzzCtx
//   +512..703 : AbiFrame (192 bytes)
CTX_FRAME_OFF = 512

// ============================================================================
// Region `rw_data` — Global breadcrumb pointer for SIGSEGV handler & ABI trampoline
// ============================================================================
region rw_data, align=8
g_active_ctx:    qword 0
g_abi_saved_rsp: qword 0
g_abi_frame_ptr: qword 0
end

// ============================================================================
// Region `text` — Core Fuzzer Engine
// ============================================================================
region text, align=16

// ---- Constant strings & tables ----
s_segv_hdr:    byte "\n[SAPPHIRE-FUZZ SIGSEGV] OOB/fault caught! target=", 0
s_segv_seed:   byte " seed=", 0
s_segv_op:     byte " op=", 0
s_segv_addr:   byte " fault_addr=0x", 0
s_segv_rep:    byte "\n  replay: ./sapphire_fuzz --target ", 0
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
BOUNDARY_U64_CNT = 29
assert ($ - boundary_u64_tbl) >> 3 == BOUNDARY_U64_CNT

interesting_bytes_tbl:
    byte 0x00, 0x01, 0x09, 0x0a, 0x0d, 0x1f, 0x20, '"'
    byte '\\', '/', ',', ':', '[', ']', '{', '}'
    byte '-', '+', '.', '0', '9', 'e', 'E', 'u'
    byte 0x7f, 0x80, 0xc0, 0xc2, 0xed, 0xf0, 0xf4, 0xff
INTERESTING_BYTES_CNT = 32
assert $ - interesting_bytes_tbl == INTERESTING_BYTES_CNT

// ---- Async-signal-safe minimal print helpers (use SYS_WRITE directly) ----

// write_cstr(arg0=fd, arg1=cstr*)
align 4
write_cstr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        if a1 == 0 then
            ret
        end
        a2 = 0
        while a0 == a0 do
            a3 = mem8[a1 + a2]
            if a3 == 0 then
                break
            end
            a2 += 1
        end
        if a2 == 0 then
            ret
        end
        if_arch aarch64
            sys_trap sys.SYS_WRITE
        elseif_arch x86_64
            sys_trap sys.SYS_WRITE
        end
        ret
    end

// write_u64(arg0=fd, arg1=val)
align 4
write_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_fd @ abi.s0, s_buf @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(buf: u8[32]), align 16
            s_fd = a0
            a2 = a1
            addr_stack @s_buf, frame.buf
            a0 = s_buf
            a1 = 32
            invoke fmt.u64_dec
            a2 = r0
            a0 = s_fd
            a1 = s_buf
            if_arch aarch64
                sys_trap sys.SYS_WRITE
            elseif_arch x86_64
                sys_trap sys.SYS_WRITE
            end
        end
        ret
    end

// write_hex64(arg0=fd, arg1=val)
align 4
write_hex64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0
        let s_fd @ abi.s0
        frame save abi.lr, abi.s0, locals(buf: u8[32]), align 16
            s_fd = a0
            addr.near @a4, s_hex_dig
            addr_stack @a5, frame.buf
            a3 = 16
            while a3 ~= 0 do
                a3 -= 1
                t0 = a1
                t0 &= 15
                a2 = mem8[a4 + t0]
                mem8[a5 + a3] = a2
                a1 >>= 4
            end
            a0 = s_fd
            a1 = a5
            a2 = 16
            if_arch aarch64
                sys_trap sys.SYS_WRITE
            elseif_arch x86_64
                sys_trap sys.SYS_WRITE
            end
        end
        ret
    end

// ---- Async-signal-safe SIGSEGV handler (arg0=sig, arg1=siginfo_t*, arg2=ucontext*) ----
// siginfo_t.si_addr is at offset +16 on both Linux x86-64 and Linux AArch64.
align 4
segv_handler:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let s_si @ abi.s0, s_ctx @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_si = a1
            addr @s_ctx, g_active_ctx
            s_ctx = mem64[s_ctx]

            a0 = sys.STDERR
            addr.near @a1, s_segv_hdr
            invoke write_cstr
            if s_ctx ~= 0 then
                a0 = sys.STDERR
                a1 = mem64[s_ctx + FuzzCtx.target_name]
                invoke write_cstr
                a0 = sys.STDERR
                addr.near @a1, s_segv_seed
                invoke write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + FuzzCtx.seed]
                invoke write_u64
                a0 = sys.STDERR
                addr.near @a1, s_segv_op
                invoke write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + FuzzCtx.op_idx]
                invoke write_u64
                if s_si ~= 0 then
                    a0 = sys.STDERR
                    addr.near @a1, s_segv_addr
                    invoke write_cstr
                    a0 = sys.STDERR
                    a1 = mem64[s_si + 16]       // si->si_addr
                    invoke write_hex64
                end
                a0 = sys.STDERR
                addr.near @a1, s_segv_rep
                invoke write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + FuzzCtx.target_name]
                invoke write_cstr
                a0 = sys.STDERR
                addr.near @a1, s_segv_rep2
                invoke write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + FuzzCtx.seed]
                invoke write_u64
                a0 = sys.STDERR
                addr.near @a1, s_segv_rep3
                invoke write_cstr
                a0 = sys.STDERR
                a1 = mem64[s_ctx + FuzzCtx.op_idx]
                invoke write_u64
                a0 = sys.STDERR
                addr.near @a1, s_nl
                invoke write_cstr
            end
            a0 = 139
            if_arch aarch64
                sys_trap sys.SYS_EXIT_GROUP
            elseif_arch x86_64
                sys_trap sys.SYS_EXIT_GROUP
            end
        end
        ret
    end

if_arch x86_64
align 4
sigreturn_trampoline:
    mov eax, SYS_RT_SIGRETURN
    syscall
end

// ---- Deterministic PRNG: splitmix64 -> xoshiro256** ----

// splitmix64_step(arg0=state) -> ret0=out, ret1=next_state
align 4
splitmix64_step:
    do
        let st @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        movi @t0, 0x9e3779b97f4a7c15
        r1 = st
        r1 += t0
        r0 = r1
        t1 = r0
        t1 >>= 30
        r0 ^= t1
        movi @t0, 0xbf58476d1ce4e5b9
        r0 *= t0
        t1 = r0
        t1 >>= 27
        r0 ^= t1
        movi @t0, 0x94d049bb133111eb
        r0 *= t0
        t1 = r0
        t1 >>= 31
        r0 ^= t1
        ret
    end

// prng_seed(arg0=FuzzCtx*, arg1=seed)
align 4
prng_seed:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_ctx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ctx = a0
            a0 = a1
            invoke splitmix64_step
            mem64[s_ctx + FuzzCtx.prng_s0] = r0
            a0 = r1
            invoke splitmix64_step
            mem64[s_ctx + FuzzCtx.prng_s1] = r0
            a0 = r1
            invoke splitmix64_step
            mem64[s_ctx + FuzzCtx.prng_s2] = r0
            a0 = r1
            invoke splitmix64_step
            mem64[s_ctx + FuzzCtx.prng_s3] = r0
        end
        ret
    end

// prng_u64(arg0=FuzzCtx*) -> ret0=u64
align 4
prng_u64:
    do
        let ctx @ abi.arg0, p0 @ abi.arg1, p1 @ abi.arg2, p2 @ abi.arg3, p3 @ abi.arg4
        let res @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        p0 = mem64[ctx + FuzzCtx.prng_s0]
        p1 = mem64[ctx + FuzzCtx.prng_s1]
        p2 = mem64[ctx + FuzzCtx.prng_s2]
        p3 = mem64[ctx + FuzzCtx.prng_s3]
        // res = rotl64(p1 * 5, 7) * 9
        t0 = p1
        t0 <<= 2
        res = p1
        res += t0                       // p1 * 5
        t0 = res
        t0 <<= 7
        res >>= 57
        res |= t0                       // rotl64(..., 7)
        t0 = res
        t0 <<= 3
        res += t0                       // * 9

        t1 = p1
        t1 <<= 17                       // t = p1 << 17
        p2 ^= p0
        p3 ^= p1
        p1 ^= p2
        p0 ^= p3
        p2 ^= t1
        // p3 = rotl64(p3, 45)
        t0 = p3
        t0 <<= 45
        p3 >>= 19
        p3 |= t0

        mem64[ctx + FuzzCtx.prng_s0] = p0
        mem64[ctx + FuzzCtx.prng_s1] = p1
        mem64[ctx + FuzzCtx.prng_s2] = p2
        mem64[ctx + FuzzCtx.prng_s3] = p3
        r0 = res
        ret
    end

// prng_range(arg0=FuzzCtx*, arg1=lo, arg2=hi) -> ret0 in [lo, hi] inclusive
align 4
prng_range:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_lo @ abi.s0, s_span @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a2 <=u a1 then
                r0 = a1
            else
                s_lo = a1
                s_span = a2
                s_span -= a1
                s_span += 1             // span = hi - lo + 1
                invoke prng_u64
                if_arch aarch64
                    umulh @r0, @r0, @s_span
                elseif_arch x86_64
                    mul @s_span
                    mov @r0, rdx
                end
                r0 += s_lo
            end
        end
        ret
    end

// prng_pct(arg0=FuzzCtx*, arg1=pct_0_100) -> ret0=1 or 0
align 4
prng_pct:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_pct @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a1 == 0 then
                r0 = 0
            else
                if a1 >=u 100 then
                    r0 = 1
                else
                    s_pct = a1
                    a1 = 0
                    a2 = 99
                    invoke prng_range
                    if r0 <u s_pct then
                        r0 = 1
                    else
                        r0 = 0
                    end
                end
            end
        end
        ret
    end

// prng_boundary_u64(arg0=FuzzCtx*) -> ret0=adversarial u64
align 4
prng_boundary_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        let s_ctx @ abi.s0, s_val @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ctx = a0
            a1 = 0
            a2 = 3
            invoke prng_range
            if r0 == 0 then
                a0 = s_ctx
                a1 = 0
                a2 = BOUNDARY_U64_CNT - 1
                invoke prng_range
                addr.near @t0, boundary_u64_tbl
                r0 = mem64[t0 + r0 * 8]
            else
                if r0 == 1 then
                    a0 = s_ctx
                    a1 = 0
                    a2 = 63
                    invoke prng_range
                    t0 = 1
                    if_arch aarch64
                        lsl @t0, @t0, @r0
                    elseif_arch x86_64
                        mov rcx, @r0
                        shl @t0, cl
                    end
                    s_val = t0
                    a0 = s_ctx
                    a1 = 0
                    a2 = 4
                    invoke prng_range
                    r0 -= 2
                    r0 += s_val
                else
                    if r0 == 2 then
                        a0 = s_ctx
                        invoke prng_u64
                        movi @t0, 0xfffff
                        r0 &= t0
                    else
                        a0 = s_ctx
                        invoke prng_u64
                    end
                end
            end
        end
        ret
    end

// prng_fill_bytes(arg0=FuzzCtx*, arg1=dst*, arg2=len)
align 4
prng_fill_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_ctx @ abi.s0, s_dst @ abi.s1, s_len @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_ctx = a0
            s_dst = a1
            s_len = a2
            while s_len >=u 8 do
                a0 = s_ctx
                invoke prng_u64
                mem64[s_dst] = r0
                s_dst += 8
                s_len -= 8
            end
            if s_len ~= 0 then
                a0 = s_ctx
                invoke prng_u64
                while s_len ~= 0 do
                    mem8[s_dst] = r0
                    s_dst += 1
                    r0 >>= 8
                    s_len -= 1
                end
            end
        end
        ret
    end

// mutate_bytes(arg0=FuzzCtx*, arg1=buf*, arg2=len, arg3=cap, arg4=max_edits) -> ret0=new_len
align 4
mutate_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_buf @ abi.s1, s_len @ abi.s2, s_cap @ abi.s3, s_ed @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_pos: u64), align 16
            s_ctx = a0
            s_buf = a1
            s_len = a2
            s_cap = a3
            a1 = 1
            a2 = a4
            invoke prng_range
            s_ed = r0
            while s_ed ~= 0 do
                s_ed -= 1
                if s_len == 0 then
                    if s_cap == 0 then
                        break
                    end
                    a0 = s_ctx
                    invoke prng_u64
                    mem8[s_buf] = r0
                    s_len = 1
                else
                    a0 = s_ctx
                    a1 = 0
                    a2 = 5
                    invoke prng_range
                    if r0 == 0 then
                        // op 0: bitflip
                        a0 = s_ctx
                        a1 = 0
                        a2 = s_len
                        a2 -= 1
                        invoke prng_range
                        mem64[stack + frame.f_pos] = r0
                        a0 = s_ctx
                        a1 = 0
                        a2 = 7
                        invoke prng_range
                        t0 = 1
                        if_arch aarch64
                            lsl @t0, @t0, @r0
                        elseif_arch x86_64
                            mov rcx, @r0
                            shl @t0, cl
                        end
                        t1 = mem64[stack + frame.f_pos]
                        a1 = mem8[s_buf + t1]
                        a1 ^= t0
                        mem8[s_buf + t1] = a1
                    else
                        if r0 == 1 then
                            // op 1: interesting byte
                            a0 = s_ctx
                            a1 = 0
                            a2 = s_len
                            a2 -= 1
                            invoke prng_range
                            mem64[stack + frame.f_pos] = r0
                            a0 = s_ctx
                            a1 = 0
                            a2 = INTERESTING_BYTES_CNT - 1
                            invoke prng_range
                            addr.near @t0, interesting_bytes_tbl
                            a1 = mem8[t0 + r0]
                            t1 = mem64[stack + frame.f_pos]
                            mem8[s_buf + t1] = a1
                        else
                            if r0 == 2 then
                                // op 2: random byte
                                a0 = s_ctx
                                a1 = 0
                                a2 = s_len
                                a2 -= 1
                                invoke prng_range
                                mem64[stack + frame.f_pos] = r0
                                a0 = s_ctx
                                invoke prng_u64
                                t1 = mem64[stack + frame.f_pos]
                                mem8[s_buf + t1] = r0
                            else
                                if r0 == 3 then
                                    // op 3: truncate
                                    if s_len >u 1 then
                                        a0 = s_ctx
                                        a1 = 0
                                        a2 = s_len
                                        a2 -= 1
                                        invoke prng_range
                                        s_len = r0
                                    end
                                else
                                    if r0 == 4 then
                                        // op 4: insert interesting byte
                                        if s_len <u s_cap then
                                            a0 = s_ctx
                                            a1 = 0
                                            a2 = s_len
                                            invoke prng_range
                                            mem64[stack + frame.f_pos] = r0
                                            t0 = s_len
                                            while t0 >u r0 do
                                                t1 = t0
                                                t1 -= 1
                                                a1 = mem8[s_buf + t1]
                                                mem8[s_buf + t0] = a1
                                                t0 = t1
                                            end
                                            a0 = s_ctx
                                            a1 = 0
                                            a2 = INTERESTING_BYTES_CNT - 1
                                            invoke prng_range
                                            addr.near @t0, interesting_bytes_tbl
                                            a1 = mem8[t0 + r0]
                                            t1 = mem64[stack + frame.f_pos]
                                            mem8[s_buf + t1] = a1
                                            s_len += 1
                                        end
                                    else
                                        // op 5: overwrite 4-byte boundary u32 (fallback bitflip if len < 4)
                                        if s_len <u 4 then
                                            a0 = s_ctx
                                            a1 = 0
                                            a2 = s_len
                                            a2 -= 1
                                            invoke prng_range
                                            mem64[stack + frame.f_pos] = r0
                                            a0 = s_ctx
                                            a1 = 0
                                            a2 = 7
                                            invoke prng_range
                                            t0 = 1
                                            if_arch aarch64
                                                lsl @t0, @t0, @r0
                                            elseif_arch x86_64
                                                mov rcx, @r0
                                                shl @t0, cl
                                            end
                                            t1 = mem64[stack + frame.f_pos]
                                            a1 = mem8[s_buf + t1]
                                            a1 ^= t0
                                            mem8[s_buf + t1] = a1
                                        else
                                            a0 = s_ctx
                                            a1 = 0
                                            a2 = s_len
                                            a2 -= 4
                                            invoke prng_range
                                            mem64[stack + frame.f_pos] = r0
                                            a0 = s_ctx
                                            invoke prng_boundary_u64
                                            t1 = mem64[stack + frame.f_pos]
                                            mem8[s_buf + t1] = r0
                                            r0 >>= 8
                                            t1 += 1
                                            mem8[s_buf + t1] = r0
                                            r0 >>= 8
                                            t1 += 1
                                            mem8[s_buf + t1] = r0
                                            r0 >>= 8
                                            t1 += 1
                                            mem8[s_buf + t1] = r0
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = s_len
        end
        ret
    end

// swarm_init(arg0=FuzzCtx*, arg1=master_seed)
align 4
swarm_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let s_ctx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ctx = a0
            invoke prng_seed
            a0 = s_ctx
            a1 = 25
            a2 = 85
            invoke prng_range
            mem32[s_ctx + FuzzCtx.swarm_valid] = r0:32
            a0 = s_ctx
            a1 = 15
            a2 = 80
            invoke prng_range
            mem32[s_ctx + FuzzCtx.swarm_mutate] = r0:32
            a0 = s_ctx
            a1 = 10
            a2 = 70
            invoke prng_range
            mem32[s_ctx + FuzzCtx.swarm_deep] = r0:32
            a0 = s_ctx
            a1 = 15
            a2 = 70
            invoke prng_range
            mem32[s_ctx + FuzzCtx.swarm_tight] = r0:32
            a0 = s_ctx
            a1 = 15
            a2 = 80
            invoke prng_range
            mem32[s_ctx + FuzzCtx.swarm_extreme] = r0:32
            a0 = s_ctx
            a1 = 2
            a2 = 8
            invoke prng_range
            mem32[s_ctx + FuzzCtx.swarm_maxdepth] = r0:32
        end
        ret
    end

// mix(arg0=FuzzCtx*, arg1=val) — fold observable result into deterministic transcript hash
align 4
mix:
    do
        let ctx @ abi.arg0, val @ abi.arg1, h @ abi.t0, p @ abi.t1
        h = mem64[ctx + FuzzCtx.transcript_hash]
        h ^= val
        movi @p, 1099511628211          // FNV-1a 64-bit prime
        h *= p
        mem64[ctx + FuzzCtx.transcript_hash] = h
        ret
    end

// ---- GuardSlot Allocator ([PROT_NONE | RW | PROT_NONE]) ----

// guard_alloc(arg0=GuardSlot*, arg1=min_rw_bytes) -> ret0=1 ok / 0 fail
align 4
guard_alloc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_slot @ abi.s0, s_rw @ abi.s1, s_tot @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_slot = a0
            s_rw = a1
            s_rw += PAGE_SIZE - 1
            movi @t0, ~(PAGE_SIZE - 1)
            s_rw &= t0                  // rw_bytes aligned up to PAGE_SIZE
            s_tot = s_rw
            movi @t0, PAGE_SIZE * 2
            s_tot += t0                 // total = rw_bytes + 2 guard pages

            a0 = 0
            a1 = s_tot
            a2 = sys.PROT_READ | sys.PROT_WRITE
            a3 = sys.MAP_PRIVATE | sys.MAP_ANONYMOUS
            a4 = -1
            a5 = 0
            invoke linux.mmap
            if r0 <=s 0 then
                r0 = 0
            else
                mem64[s_slot + GuardSlot.base] = r0
                t0 = r0
                movi @t1, PAGE_SIZE
                t0 += t1
                mem64[s_slot + GuardSlot.rw_start] = t0
                t0 += s_rw
                mem64[s_slot + GuardSlot.rw_end] = t0
                mem64[s_slot + GuardSlot.total_bytes] = s_tot
                // Protect leading guard page: mprotect(base, PAGE_SIZE, PROT_NONE)
                a0 := r0
                a1 = PAGE_SIZE
                a2 = sys.PROT_NONE
                invoke linux.mprotect
                if r0 ~= 0 then
                    r0 = 0
                else
                    // Protect trailing guard page: mprotect(rw_end, PAGE_SIZE, PROT_NONE)
                    a0 = mem64[s_slot + GuardSlot.rw_end]
                    a1 = PAGE_SIZE
                    a2 = sys.PROT_NONE
                    invoke linux.mprotect
                    if r0 ~= 0 then
                        r0 = 0
                    else
                        r0 = 1
                    end
                end
            end
        end
        ret
    end

// guard_place_bytes(arg0=GuardSlot*, arg1=src*, arg2=len) -> ret0=start, ret1=end
// Places [src, src+len) right-aligned against trailing PROT_NONE page!
align 4
guard_place_bytes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_end @ abi.s0, s_start @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_end = mem64[a0 + GuardSlot.rw_end]
            s_start = s_end
            s_start -= a2
            if a2 ~= 0 then
                a0 = s_start
                invoke mem.copy
            end
            r0 = s_start
            r1 = s_end
        end
        ret
    end

// guard_place_aligned(arg0=GuardSlot*, arg1=size, arg2=align_pow2) -> ret0=ptr (zeroed)
align 4
guard_place_aligned:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ptr @ abi.s0, s_sz @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            t0 = a2
            t0 -= 1
            t1 = a1
            t1 += t0
            t0 = ~t0
            t1 &= t0                    // padded = align_up(size, align)
            s_ptr = mem64[a0 + GuardSlot.rw_end]
            s_ptr -= t1
            s_ptr &= t0
            s_sz = a1
            if s_sz ~= 0 then
                a0 = s_ptr
                a1 = s_sz
                invoke mem.zero
            end
            r0 = s_ptr
        end
        ret
    end

// ctx_init(arg0=FuzzCtx*, arg1=envp) -> ret0=1 ok / 0 fail
align 4
ctx_init:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0
        frame save abi.lr, abi.s0, locals(sa: u8[32], ss: u8[24]), align 16
            s_ctx = a0
            mem64[s_ctx + FuzzCtx.envp] = a1
            t0 = s_ctx
            t0 += CTX_FRAME_OFF
            mem64[s_ctx + FuzzCtx.frame_base] = t0

            // Allocate 5 GuardSlots: in0(256K), in1(64K), out0(256K), out1(64K), aux(64K)
            while s_ctx == s_ctx do
                a0 = s_ctx
                a0 += FuzzCtx.in0_base
                movi @a1, 262144
                invoke guard_alloc
                if r0 == 0 then
                    break
                end

                a0 = s_ctx
                a0 += FuzzCtx.in1_base
                movi @a1, 65536
                invoke guard_alloc
                if r0 == 0 then
                    break
                end

                a0 = s_ctx
                a0 += FuzzCtx.out0_base
                movi @a1, 262144
                invoke guard_alloc
                if r0 == 0 then
                    break
                end

                a0 = s_ctx
                a0 += FuzzCtx.out1_base
                movi @a1, 65536
                invoke guard_alloc
                if r0 == 0 then
                    break
                end

                a0 = s_ctx
                a0 += FuzzCtx.aux_base
                movi @a1, 65536
                invoke guard_alloc
                if r0 == 0 then
                    break
                end

                // Allocate 256 KiB general scratch buffer + 32 KiB sigaltstack
                movi @a0, 262144
                a1 = sys.PROT_READ | sys.PROT_WRITE
                invoke linux.mmap_anon
                if r0 <=s 0 then
                    r0 = 0
                    break
                end
                mem64[s_ctx + FuzzCtx.scratch_buf] = r0

                a0 = 32768
                a1 = sys.PROT_READ | sys.PROT_WRITE
                invoke linux.mmap_anon
                if r0 <=s 0 then
                    r0 = 0
                    break
                end
                mem64[s_ctx + FuzzCtx.altstack_buf] = r0

                // Allocate 64 KiB virgin bitmap + 64 KiB min_virgin + initial 16 KiB corpus table (1024 entries, grows via mmap)
                movi @a0, 65536
                a1 = sys.PROT_READ | sys.PROT_WRITE
                invoke linux.mmap_anon
                if r0 <=s 0 then
                    r0 = 0
                    break
                end
                mem64[s_ctx + FuzzCtx.cov_virgin] = r0

                movi @a0, 65536
                a1 = sys.PROT_READ | sys.PROT_WRITE
                invoke linux.mmap_anon
                if r0 <=s 0 then
                    r0 = 0
                    break
                end
                mem64[s_ctx + FuzzCtx.cov_min_virgin] = r0

                a0 = 16384
                a1 = sys.PROT_READ | sys.PROT_WRITE
                invoke linux.mmap_anon
                if r0 <=s 0 then
                    r0 = 0
                    break
                end
                mem64[s_ctx + FuzzCtx.cov_corpus] = r0
                t0 = 1024
                mem64[s_ctx + FuzzCtx.cov_corpus_cap] = t0
                t0 = 0
                mem64[s_ctx + FuzzCtx.cov_corpus_len] = t0
                mem64[s_ctx + FuzzCtx.cov_edges_total] = t0
                mem64[s_ctx + FuzzCtx.cov_min_kept] = t0
                r0 = mem64[s_ctx + FuzzCtx.altstack_buf]

                // Install sigaltstack so SIGSEGV handler runs cleanly even on stack overflow
                addr_stack @t0, frame.ss
                mem64[t0 + 0] = r0              // ss_sp
                t1 = 0
                mem64[t0 + 8] = t1              // ss_flags = 0
                t1 = 32768
                mem64[t0 + 16] = t1             // ss_size
                a0 = t0
                a1 = 0
                if_arch aarch64
                    sys_trap SYS_SIGALTSTACK
                elseif_arch x86_64
                    sys_trap SYS_SIGALTSTACK
                end

                // Publish active ctx pointer and install rt_sigaction(SIGSEGV)
                addr @t0, g_active_ctx
                mem64[t0] = s_ctx

                addr_stack @a1, frame.sa
                addr.near @t0, segv_handler
                mem64[a1 + 0] = t0              // sa_handler
                t0 = 0
                mem64[a1 + 16] = t0             // sa_restorer = 0 (updated on x86-64 below)
                mem64[a1 + 24] = t0             // sa_mask = 0
                a0 = SIGSEGV
                a2 = 0
                if_arch aarch64
                    movi @t0, SA_SIGINFO | SA_ONSTACK
                    str @t0, [@a1, 8]
                    mov @a3, 8
                    sys_trap sys.SYS_RT_SIGACTION
                elseif_arch x86_64
                    mov @t0, SA_SIGINFO | SA_ONSTACK | SA_RESTORER
                    mov qword [@a1 + 8], @t0
                    lea @t0, [rel sigreturn_trampoline]
                    mov qword [@a1 + 16], @t0
                    mov r10, 8
                    sys_trap sys.SYS_RT_SIGACTION
                end
                r0 = 1
                break
            end
        end
        ret
    end

// ---- Dual-Arch ABI Canary Trampoline ----
// abi_call(arg0 = fn_ptr, arg1 = AbiFrame*) -> ret0 = clobber_mask (0 == clean!)
if_arch aarch64
align 4
abi_call:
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

elseif_arch x86_64
align 16
abi_call:
    // Entry: rdi = fn_ptr, rsi = AbiFrame*; rsp % 16 == 8
    // Push 6 callee-saved GPRs (48 bytes -> rsp % 16 == 8), then sub rsp, 24 -> rsp % 16 == 0!
    // [rsp+0] = arg6 (in_x6), [rsp+8] = arg7 (in_x7) for SysV AMD64 stack args.
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24

    lea r10, [rel g_abi_saved_rsp]
    mov qword [r10], rsp
    lea r10, [rel g_abi_frame_ptr]
    mov qword [r10], rsi

    mov rax, rdi                        // fn_ptr
    mov r10, rsi                        // AbiFrame*

    // Place SysV stack args 6 & 7
    mov r11, qword [r10 + 48]
    mov qword [rsp + 0], r11
    mov r11, qword [r10 + 56]
    mov qword [rsp + 8], r11

    // Load unique deterministic canaries into all 6 SysV callee-saved regs (rbx, rbp, r12..r15)
    mov rbx, 0xa501a501a501a501
    mov rbp, 0xa502a502a502a502
    mov r12, 0xa512a512a512a512
    mov r13, 0xa513a513a513a513
    mov r14, 0xa514a514a514a514
    mov r15, 0xa515a515a515a515

    // Load SysV register inputs: rdi, rsi, rdx, rcx, r8, r9, xmm0..xmm7
    mov rdi, qword [r10 + 0]
    mov rsi, qword [r10 + 8]
    mov rdx, qword [r10 + 16]
    mov rcx, qword [r10 + 24]
    mov r8,  qword [r10 + 32]
    mov r9,  qword [r10 + 40]
    movq xmm0, qword [r10 + 64]
    movq xmm1, qword [r10 + 72]
    movq xmm2, qword [r10 + 80]
    movq xmm3, qword [r10 + 88]
    movq xmm4, qword [r10 + 96]
    movq xmm5, qword [r10 + 104]
    movq xmm6, qword [r10 + 112]
    movq xmm7, qword [r10 + 120]

    // Poison caller-saved temps (r10, r11, xmm8..xmm15)
    mov r10, 0x7ff80000deadc0de
    movq xmm8,  r10
    movq xmm9,  r10
    movq xmm10, r10
    movq xmm11, r10
    movq xmm12, r10
    movq xmm13, r10
    movq xmm14, r10
    movq xmm15, r10
    mov r10, 0xdeadbeefcafebabe
    mov r11, r10

    call rax

    // Check RSP and capture outputs
    xor r10d, r10d                      // clobber_mask = 0
    lea r11, [rel g_abi_saved_rsp]
    mov r11, qword [r11]
    cmp rsp, r11
    je .sp_ok
    or r10, 1
    mov rsp, r11
.sp_ok:
    lea r11, [rel g_abi_frame_ptr]
    mov r11, qword [r11]                // AbiFrame*
    mov qword [r11 + 128], rax          // out_x0
    mov qword [r11 + 136], rdx          // out_x1
    movq qword [r11 + 160], xmm0        // out_d0
    movq qword [r11 + 168], xmm1        // out_d1

    mov rcx, 0xa501a501a501a501
    cmp rbx, rcx
    je .c_rbp
    or r10, (1 << 1)
.c_rbp:
    mov rcx, 0xa502a502a502a502
    cmp rbp, rcx
    je .c_r12
    or r10, (1 << 2)
.c_r12:
    mov rcx, 0xa512a512a512a512
    cmp r12, rcx
    je .c_r13
    or r10, (1 << 3)
.c_r13:
    mov rcx, 0xa513a513a513a513
    cmp r13, rcx
    je .c_r14
    or r10, (1 << 4)
.c_r14:
    mov rcx, 0xa514a514a514a514
    cmp r14, rcx
    je .c_r15
    or r10, (1 << 5)
.c_r15:
    mov rcx, 0xa515a515a515a515
    cmp r15, rcx
    je .done
    or r10, (1 << 6)
.done:
    mov qword [r11 + AbiFrame.clobber_mask], r10
    mov rax, r10

    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
end

// call_target(arg0=FuzzCtx*, arg1=fn_ptr) -> ret0=0 ok / 1 ABI_CLOBBER
// Calls fn_ptr using ctx.frame; on ABI clobber, sets ctx.fail_msg & fail_d0=mask.
align 4
call_target:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let s_ctx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_ctx = a0
            a0 = a1
            a1 = mem64[s_ctx + FuzzCtx.frame_base]
            invoke abi_call
            if r0 ~= 0 then
                addr.near @t0, s_abi_clobber
                mem64[s_ctx + FuzzCtx.fail_msg] = t0
                mem64[s_ctx + FuzzCtx.fail_d0] = r0
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end

// set_fail(arg0=FuzzCtx*, arg1=msg_cstr*, arg2=d0, arg3=d1) -> ret0=1
align 4
set_fail:
    do
        let ctx @ abi.arg0, msg @ abi.arg1, fv0 @ abi.arg2, fv1 @ abi.arg3, r0 @ abi.ret0
        mem64[ctx + FuzzCtx.fail_msg] = msg
        mem64[ctx + FuzzCtx.fail_d0] = fv0
        mem64[ctx + FuzzCtx.fail_d1] = fv1
        r0 = 1
        ret
    end

// ---- File & Subprocess Helpers (for CLI differential targets) ----

// write_file(arg0=path_cstr*, arg1=data*, arg2=len) -> ret0=1 ok / 0 fail
align 4
write_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_data @ abi.s0, s_len @ abi.s1, s_fd @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_data = a1
            s_len = a2
            a1 = a0
            a0 = sys.AT_FDCWD
            a2 = sys.O_WRCREAT
            a3 = 0x1a4
            invoke linux.openat
            if r0 <s 0 then
                r0 = 0
            else
                s_fd = r0
                a0 = s_fd
                a1 = s_data
                a2 = s_len
                invoke linux.write_all
                if r0 ~= s_len then
                    a0 = s_fd
                    invoke linux.close
                    r0 = 0
                else
                    a0 = s_fd
                    invoke linux.close
                    r0 = 1
                end
            end
        end
        ret
    end

// read_file(arg0=path_cstr*, arg1=buf*, arg2=cap) -> ret0=bytes_read or -1
align 4
read_file:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_buf @ abi.s0, s_cap @ abi.s1, s_fd @ abi.s2, s_tot @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_buf = a1
            s_cap = a2
            a1 = a0
            a0 = sys.AT_FDCWD
            a2 = sys.O_RDONLY
            a3 = 0
            invoke linux.openat
            if r0 <s 0 then
                r0 = -1
            else
                s_fd = r0
                s_tot = 0
                while s_tot <u s_cap do
                    a0 = s_fd
                    a1 = s_buf
                    a1 += s_tot
                    a2 = s_cap
                    a2 -= s_tot
                    invoke linux.read
                    if r0 <=s 0 then
                        break
                    end
                    s_tot += r0
                end
                a0 = s_fd
                invoke linux.close
                r0 = s_tot
            end
        end
        ret
    end

// run_cmd(arg0=FuzzCtx*, arg1=exe_cstr*, arg2=argv**, arg3=timeout_ms, arg4=stdout_path_or_0)
//   -> ret0 = exit_code (>=0) if normal exit, -(signal) if killed by signal, -999 if timeout, -998 on fork fail.
align 4
run_cmd:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_exe @ abi.s1, s_argv @ abi.s2, s_tms @ abi.s3, s_outp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(wstatus: u32, pad0: u32, ts: u8[16], pid: u64), align 16
            s_ctx = a0
            s_exe = a1
            s_argv = a2
            s_tms = a3
            s_outp = a4

            // clone(SIGCHLD, 0, 0, 0, 0) == fork() on Linux x86-64 & AArch64
            a0 = sys.SIGCHLD
            a1 = 0
            a2 = 0
            a3 = 0
            a4 = 0
            if_arch aarch64
                sys_trap sys.SYS_CLONE
            elseif_arch x86_64
                xor r10d, r10d
                xor r8d, r8d
                sys_trap sys.SYS_CLONE
            end
            if r0 <s 0 then
                r0 = -998
            else
                if r0 == 0 then
                    // ---- Child process: redirect stdout & stderr, then execve ----
                    a0 = sys.AT_FDCWD
                    addr.near @a1, s_dev_null
                    a2 = sys.O_RDWR
                    a3 = 0
                    invoke linux.openat
                    if r0 >=s 0 then
                        mem64[stack + frame.pid] = r0   // reuse local as null_fd
                        a0 := r0
                        a1 = sys.STDERR
                        a2 = 0
                        if_arch aarch64
                            sys_trap sys.SYS_DUP3
                        elseif_arch x86_64
                            sys_trap sys.SYS_DUP3
                        end
                        if s_outp == 0 then
                            a0 = mem64[stack + frame.pid]
                            a1 = sys.STDOUT
                            a2 = 0
                            if_arch aarch64
                                sys_trap sys.SYS_DUP3
                            elseif_arch x86_64
                                sys_trap sys.SYS_DUP3
                            end
                        end
                        a0 = mem64[stack + frame.pid]
                        if a0 >s 2 then
                            invoke linux.close
                        end
                    end
                    if s_outp ~= 0 then
                        a0 = sys.AT_FDCWD
                        a1 = s_outp
                        a2 = sys.O_WRCREAT
                        a3 = 0x1a4
                        invoke linux.openat
                        if r0 >=s 0 then
                            mem64[stack + frame.pid] = r0
                            a0 := r0
                            a1 = sys.STDOUT
                            a2 = 0
                            if_arch aarch64
                                sys_trap sys.SYS_DUP3
                            elseif_arch x86_64
                                sys_trap sys.SYS_DUP3
                            end
                            a0 = mem64[stack + frame.pid]
                            if a0 >s 2 then
                                invoke linux.close
                            end
                        end
                    end
                    a0 = s_exe
                    a1 = s_argv
                    a2 = mem64[s_ctx + FuzzCtx.envp]
                    if_arch aarch64
                        sys_trap sys.SYS_EXECVE
                    elseif_arch x86_64
                        sys_trap sys.SYS_EXECVE
                    end
                    a0 = 127
                    if_arch aarch64
                        sys_trap sys.SYS_EXIT_GROUP
                    elseif_arch x86_64
                        sys_trap sys.SYS_EXIT_GROUP
                    end
                else
                    // ---- Parent process: wait4 loop with 1ms sleeps ----
                    mem64[stack + frame.pid] = r0
                    while a0 == a0 do
                        a0 = mem64[stack + frame.pid]
                        addr_stack @a1, frame.wstatus
                        a2 = sys.WNOHANG
                        a3 = 0
                        if_arch aarch64
                            sys_trap sys.SYS_WAIT4
                        elseif_arch x86_64
                            xor r10d, r10d
                            sys_trap sys.SYS_WAIT4
                        end
                        t0 = mem64[stack + frame.pid]
                        if r0 == t0 then
                            t0 = mem32[stack + frame.wstatus]
                            t1 = t0
                            t1 &= 0x7f
                            if t1 ~= 0 then
                                r0 = 0
                                r0 -= t1                // -WTERMSIG
                            else
                                r0 = t0
                                r0 >>= 8
                                r0 &= 0xff              // WEXITSTATUS
                            end
                            break
                        end
                        if s_tms == 0 then
                            a0 = mem64[stack + frame.pid]
                            a1 = sys.SIGKILL
                            if_arch aarch64
                                sys_trap sys.SYS_KILL
                            elseif_arch x86_64
                                sys_trap sys.SYS_KILL
                            end
                            a0 = mem64[stack + frame.pid]
                            addr_stack @a1, frame.wstatus
                            a2 = 0
                            a3 = 0
                            if_arch aarch64
                                sys_trap sys.SYS_WAIT4
                            elseif_arch x86_64
                                xor r10d, r10d
                                sys_trap sys.SYS_WAIT4
                            end
                            r0 = -999
                            break
                        end
                        s_tms -= 1
                        addr_stack @a0, frame.ts
                        t0 = 0
                        mem64[a0 + 0] = t0
                        movi @t0, 1000000
                        mem64[a0 + 8] = t0
                        a1 = 0
                        if_arch aarch64
                            sys_trap sys.SYS_NANOSLEEP
                        elseif_arch x86_64
                            sys_trap sys.SYS_NANOSLEEP
                        end
                    end
                end
            end
        end
        ret
    end

// ---- Coverage-Guided 64 KiB Edge Bitmap & Corpus Minimization ----

// cov_target_reset(arg0=FuzzCtx*) — reset virgin_bits to 0xFF and clear corpus for a new target
align 4
cov_target_reset:
    do
        let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, p @ abi.arg1, n @ abi.arg2
        p = mem64[a0 + FuzzCtx.cov_virgin]
        if p ~= 0 then
            movi @t0, -1
            t1 = 0
            movi @n, 65536
            while t1 <u n do
                mem64[p + t1] = t0
                t1 += 8
            end
        end
        t0 = 0
        mem64[a0 + FuzzCtx.cov_corpus_len] = t0
        mem64[a0 + FuzzCtx.cov_edges_total] = t0
        mem64[a0 + FuzzCtx.cov_min_kept] = t0
        ret
    end

// cov_clear_trace(arg0=map_ptr, arg1=prev_ptr) — zero 64 KiB __fuzz_cov_map & __fuzz_cov_prev (uninstrumented)
align 4
cov_clear_trace:
    if_arch x86_64
        mov qword [rsi], 0
        xor eax, eax
        mov ecx, 8192
        rep stosq
        ret
    elseif_arch aarch64
        str xzr, [x1]
        mov x2, 65536
    .cct_lp:
        sub x2, x2, 16
        add x3, x0, x2
        stp xzr, xzr, [x3]
        cbnz x2, .cct_lp
        ret
    end

// cov_scan_new(arg0=map_ptr, arg1=virgin_ptr) -> ret0=new_edges
// Pure native bitmap scan (zero portable `do` branches => zero --fuzz-cov self-instrumentation!)
align 4
cov_scan_new:
    if_arch x86
        xor eax, eax
        xor ecx, ecx
    .csn_x_lp:
        mov rdx, qword [rdi + rcx]
        test rdx, rdx
        jz .csn_x_nx
        mov r8, qword [rsi + rcx]
        test rdx, r8
        jz .csn_x_nx
        xor r9d, r9d
    .csn_x_b:
        mov r10, rcx
        add r10, r9
        cmp byte [rdi + r10], 0
        je .csn_x_bn
        cmp byte [rsi + r10], 0
        je .csn_x_bn
        mov byte [rsi + r10], 0
        inc rax
    .csn_x_bn:
        inc r9
        cmp r9, 8
        jb .csn_x_b
    .csn_x_nx:
        add rcx, 8
        cmp rcx, 65536
        jb .csn_x_lp
        ret
    elseif_arch aarch64
        mov x9, 0
        mov x2, 0
        mov x3, 65536
    .csn_a_lp:
        ldr x4, [x0, x2]
        cbz x4, .csn_a_nx
        ldr x5, [x1, x2]
        tst x4, x5
        b.eq .csn_a_nx
        mov x6, 0
    .csn_a_b:
        add x7, x2, x6
        ldrb w10, [x0, x7]
        cbz w10, .csn_a_bn
        ldrb w11, [x1, x7]
        cbz w11, .csn_a_bn
        strb wzr, [x1, x7]
        add x9, x9, 1
    .csn_a_bn:
        add x6, x6, 1
        cmp x6, 8
        b.lo .csn_a_b
    .csn_a_nx:
        add x2, x2, 8
        cmp x2, x3
        b.lo .csn_a_lp
        mov x0, x9
        ret
    end

// cov_harvest(arg0=FuzzCtx*, arg1=map_ptr, arg2=op_idx) -> ret0=new_edges
// Uses native cov_scan_new (zero self-pollution) and records op_idx in dynamic corpus when new_edges > 0.
align 4
cov_harvest:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_map @ abi.s1, s_vir @ abi.s2, s_op @ abi.s3, s_new @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_ptr: u64, old_bytes: u64, new_cap: u64), align 16
            s_ctx = a0
            s_map = a1
            s_op = a2
            s_vir = mem64[s_ctx + FuzzCtx.cov_virgin]
            a0 = s_map
            a1 = s_vir
            invoke cov_scan_new
            s_new := r0
            if s_new ~= 0 then
                t0 = mem64[s_ctx + FuzzCtx.cov_edges_total]
                t0 += s_new
                mem64[s_ctx + FuzzCtx.cov_edges_total] = t0

                // Append to dynamic corpus table (grow by doubling with zero artificial cap)
                t0 = mem64[s_ctx + FuzzCtx.cov_corpus_len]
                t1 = mem64[s_ctx + FuzzCtx.cov_corpus_cap]
                if t0 >=u t1 then
                    a0 = mem64[s_ctx + FuzzCtx.cov_corpus]
                    mem64[stack + frame.old_ptr] = a0
                    a0 = t1
                    a0 <<= 4
                    mem64[stack + frame.old_bytes] = a0
                    t1 <<= 1
                    mem64[stack + frame.new_cap] = t1
                    a0 := t1
                    a0 <<= 4
                    a1 = sys.PROT_READ | sys.PROT_WRITE
                    invoke linux.mmap_anon
                    if r0 >s 0 then
                        a3 := r0
                        a2 = mem64[stack + frame.old_ptr]
                        a0 = mem64[s_ctx + FuzzCtx.cov_corpus_len]
                        a0 <<= 4
                        t0 = 0
                        while t0 <u a0 do
                            t1 = mem64[a2 + t0]
                            mem64[a3 + t0] = t1
                            t0 += 8
                        end
                        mem64[s_ctx + FuzzCtx.cov_corpus] = a3
                        t1 = mem64[stack + frame.new_cap]
                        mem64[s_ctx + FuzzCtx.cov_corpus_cap] = t1
                        a0 = mem64[stack + frame.old_ptr]
                        a1 = mem64[stack + frame.old_bytes]
                        invoke linux.munmap
                    end
                end
                t0 = mem64[s_ctx + FuzzCtx.cov_corpus_len]
                t1 = mem64[s_ctx + FuzzCtx.cov_corpus_cap]
                if t0 <u t1 then
                    a0 = mem64[s_ctx + FuzzCtx.cov_corpus]
                    a1 := t0
                    a1 <<= 4
                    a0 += a1
                    mem64[a0 + CovEntry.op_idx] = s_op
                    mem64[a0 + CovEntry.new_edges] = s_new
                    t0 += 1
                    mem64[s_ctx + FuzzCtx.cov_corpus_len] = t0
                end
            end
            r0 := s_new
        end
        ret
    end

// cov_minimize(arg0=FuzzCtx*, arg1=fn_ptr, arg2=map_ptr, arg3=prev_ptr) -> ret0=kept_count
// Set-cover corpus minimization preserving stat_ok/stat_rej/stat_edge/transcript_hash/op_idx.
align 4
cov_minimize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_fn @ abi.s1, s_i @ abi.s2, s_kept @ abi.s3, s_len @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_map: u64, f_prev: u64, f_seed: u64, f_cur_op: u64, sv_ok: u64, sv_rej: u64, sv_edge: u64, sv_hash: u64, sv_op: u64), align 16
            s_ctx = a0
            s_fn = a1
            mem64[stack + frame.f_map] = a2
            mem64[stack + frame.f_prev] = a3
            t0 = mem64[s_ctx + FuzzCtx.seed]
            mem64[stack + frame.f_seed] = t0
            t0 = mem64[s_ctx + FuzzCtx.stat_ok]
            mem64[stack + frame.sv_ok] = t0
            t0 = mem64[s_ctx + FuzzCtx.stat_rej]
            mem64[stack + frame.sv_rej] = t0
            t0 = mem64[s_ctx + FuzzCtx.stat_edge]
            mem64[stack + frame.sv_edge] = t0
            t0 = mem64[s_ctx + FuzzCtx.transcript_hash]
            mem64[stack + frame.sv_hash] = t0
            t0 = mem64[s_ctx + FuzzCtx.op_idx]
            mem64[stack + frame.sv_op] = t0

            // Reset min_virgin to 0xFF
            a0 = mem64[s_ctx + FuzzCtx.cov_min_virgin]
            movi @t0, -1
            t1 = 0
            movi @a1, 65536
            while t1 <u a1 do
                mem64[a0 + t1] = t0
                t1 += 8
            end

            // Iterate corpus in reverse (later ops often subsume earlier ones)
            s_len = mem64[s_ctx + FuzzCtx.cov_corpus_len]
            s_kept = 0
            s_i = s_len
            while s_i >u 0 do
                s_i -= 1
                a0 = mem64[s_ctx + FuzzCtx.cov_corpus]
                t0 := s_i
                t0 <<= 4
                t1 = mem64[a0 + t0]
                mem64[stack + frame.f_cur_op] = t1
                mem64[s_ctx + FuzzCtx.op_idx] = t1

                // Re-seed deterministic PRNG for (seed, op_idx)
                a1 = t1
                a1 += 1
                movi @t0, 0x9e3779b97f4a7c15
                a1 *= t0
                t0 = mem64[stack + frame.f_seed]
                a1 ^= t0
                a0 = s_ctx
                invoke prng_seed

                // Clear trace bitmap and re-execute target op
                a0 = mem64[stack + frame.f_map]
                a1 = mem64[stack + frame.f_prev]
                invoke cov_clear_trace

                a0 = s_ctx
                a1 = mem64[stack + frame.f_cur_op]
                invoke_ind @s_fn

                // Native scan (zero self-pollution of __fuzz_cov_map!)
                a0 = mem64[stack + frame.f_map]
                a1 = mem64[s_ctx + FuzzCtx.cov_min_virgin]
                invoke cov_scan_new
                if r0 ~= 0 then
                    s_kept += 1
                end
            end

            // Restore fuzzing stats & transcript_hash unchanged by replay minimization
            t0 = mem64[stack + frame.sv_ok]
            mem64[s_ctx + FuzzCtx.stat_ok] = t0
            t0 = mem64[stack + frame.sv_rej]
            mem64[s_ctx + FuzzCtx.stat_rej] = t0
            t0 = mem64[stack + frame.sv_edge]
            mem64[s_ctx + FuzzCtx.stat_edge] = t0
            t0 = mem64[stack + frame.sv_hash]
            mem64[s_ctx + FuzzCtx.transcript_hash] = t0
            t0 = mem64[stack + frame.sv_op]
            mem64[s_ctx + FuzzCtx.op_idx] = t0

            mem64[s_ctx + FuzzCtx.cov_min_kept] = s_kept
            r0 := s_kept
        end
        ret
    end

end
