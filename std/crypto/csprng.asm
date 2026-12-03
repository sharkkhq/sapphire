// std/crypto/csprng.asm — Layer 1: Dual-Arch Freestanding CSPRNG + Hardware TRNG Seeder
// Dependencies: Layer 1 only (chacha20_poly1305.asm, sha256.asm).
// Zero OS dependencies, zero syscalls, zero libc, zero heap, zero hidden mutable globals.
// Emits 0 bytes on import.
// Supports both AArch64 (--target aapcs64) and x86-64 (--target sysv_x64).

if_arch x86
    bits 64
end

import "chacha20_poly1305.asm" as cc
import "sha256.asm" as sha

// ---- Constants ----
CSPRNG_KEY_SIZE   = 32
CSPRNG_NONCE_SIZE = 12
CSPRNG_STATE_SIZE = 48

// ---- Caller-Owned CSPRNG State (48 bytes, C layout) ----
struct Csprng, layout=c
    key:   u8[32]               // +0..31   256-bit ChaCha20 key (ratcheted on every fill)
    nonce: u8[12]               // +32..43  96-bit ChaCha20 nonce (zeroed on init)
    _pad:  u32                  // +44..47  alignment padding
end
assert Csprng.SIZE == 48
assert Csprng.key == 0
assert Csprng.nonce == 32
assert Csprng._pad == 44

// ============================================================================
// Contracts
// ============================================================================

// hydro: function csprng_init(rng: *Csprng, seed32: *const u8)
contract csprng_init
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

// hydro: function csprng_reseed(rng: *Csprng, entropy: *const u8, len: usize)
contract csprng_reseed
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.volatile_gp, flags
    stack_max 624
    stack_net 0
end

// hydro: function csprng_fill(rng: *Csprng, dst: *u8, len: usize)
contract csprng_fill
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end

// hydro: function csprng_u64(rng: *Csprng): u64
contract csprng_u64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 416
    stack_net 0
end

// hydro: function csprng_u64_range(rng: *Csprng, bound: u64): u64
contract csprng_u64_range
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 464
    stack_net 0
end

// Internal helper: returns hardware TRNG capability bitmask
// (aapcs64: bit 0 = FEAT_RNG; sysv_x64: bit 0 = RDRAND, bit 1 = RDSEED)
contract csprng_hw_caps
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 16
    stack_net 0
end

// hydro: function csprng_hw_has_rng(): bool
contract csprng_hw_has_rng
    inputs    none
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

// hydro: function csprng_hw_entropy(dst: *u8, len: usize): bool
contract csprng_hw_entropy
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function csprng_init_hw(rng: *Csprng): bool
contract csprng_init_hw
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

align 4
csprng_reseed_domain:
    byte "KYOGRE-CSPRNG-RESEED"

// ---- csprng_init(rng: *Csprng, seed32: *const u8) ----
align 4
csprng_init:
    do
        let rng @ abi.arg0, seed @ abi.arg1, t0 @ abi.t0
        t0 = mem64[seed + 0]
        mem64[rng + 0] = t0
        t0 = mem64[seed + 8]
        mem64[rng + 8] = t0
        t0 = mem64[seed + 16]
        mem64[rng + 16] = t0
        t0 = mem64[seed + 24]
        mem64[rng + 24] = t0
        t0 = 0
        mem64[rng + 32] = t0
        mem64[rng + 40] = t0
        ret
    end

// ---- csprng_reseed(rng: *Csprng, entropy: *const u8, len: usize) ----
// Domain-separated SHA-256("KYOGRE-CSPRNG-RESEED" || rng.key[0..32] || entropy[0..len]) -> rng.key
align 4
csprng_reseed:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1
        let rng_s @ abi.s0, ent_s @ abi.s1, len_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(ctx: sha.Sha256Ctx), align 16
            rng_s = a0
            ent_s = a1
            len_s = a2

            addr_stack @a0, frame.ctx
            invoke sha.sha256_init

            addr_stack @a0, frame.ctx
            addr.near @a1, csprng_reseed_domain
            a2 = 20
            invoke sha.sha256_update

            addr_stack @a0, frame.ctx
            a1 = rng_s
            a2 = 32
            invoke sha.sha256_update

            if len_s ~= 0 then
                addr_stack @a0, frame.ctx
                a1 = ent_s
                a2 = len_s
                invoke sha.sha256_update
            end

            addr_stack @a0, frame.ctx
            a1 = rng_s
            invoke sha.sha256_final

            // Scrub SHA-256 context on stack (112 bytes = 14 * 8)
            addr_stack @a0, frame.ctx
            t0 = 0
            t1 = 0
            while t1 <u 112 do
                mem64[a0 + t1] = t0
                t1 += 8
            end
        end
        ret
    end

// ---- csprng_fill(rng: *Csprng, dst: *u8, len: usize) ----
// Canonical DJB fast-key-erasure ChaCha20 CSPRNG:
//   blk0 = ChaCha20(rng.key, counter=0, rng.nonce)
//   new_key = blk0[0..32]; emit min(len, 32) bytes from blk0[32..64]
//   for remaining bytes: ChaCha20(rng.key, counter=1,2,..., rng.nonce)
//   rng.key = new_key; scrub stack temporaries
align 4
csprng_fill:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let rng_s @ abi.s0, dst_s @ abi.s1, rem_s @ abi.s2, ctr_s @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(blk: u8[64], new_key: u8[32]), align 16
            rng_s = a0
            dst_s = a1
            rem_s = a2

            // Block 0: key erasure + first 32 output bytes
            a0 = rng_s
            a1 = 0
            a2 = rng_s
            a2 += Csprng.nonce
            addr_stack @a3, frame.blk
            invoke cc.chacha20_block

            // Save new_key = blk[0..32]
            t0 = mem64[stack + frame.blk + 0]
            mem64[stack + frame.new_key + 0] = t0
            t0 = mem64[stack + frame.blk + 8]
            mem64[stack + frame.new_key + 8] = t0
            t0 = mem64[stack + frame.blk + 16]
            mem64[stack + frame.new_key + 16] = t0
            t0 = mem64[stack + frame.blk + 24]
            mem64[stack + frame.new_key + 24] = t0

            // Copy up to 32 bytes from blk[32..64] into dst
            if rem_s ~= 0 then
                a4 = rem_s
                if a4 >u 32 then
                    a4 = 32
                end
                addr_stack @a3, frame.blk + 32
                a5 = 0
                while a5 <u a4 do
                    t0 = mem8[a3 + a5]
                    mem8[dst_s + a5] = t0
                    a5 += 1
                end
                dst_s += a4
                rem_s -= a4
            end

            // Remaining bytes: counter = 1, 2, ...
            ctr_s = 1
            while rem_s ~= 0 do
                a0 = rng_s
                a1:32 = ctr_s:32
                a2 = rng_s
                a2 += Csprng.nonce
                addr_stack @a3, frame.blk
                invoke cc.chacha20_block

                ctr_s:32 += 1

                a4 = rem_s
                if a4 >u 64 then
                    a4 = 64
                end
                addr_stack @a3, frame.blk
                a5 = 0
                while a5 <u a4 do
                    t0 = mem8[a3 + a5]
                    mem8[dst_s + a5] = t0
                    a5 += 1
                end
                dst_s += a4
                rem_s -= a4
            end

            // Overwrite rng.key with new_key (forward secrecy)
            t0 = mem64[stack + frame.new_key + 0]
            mem64[rng_s + 0] = t0
            t0 = mem64[stack + frame.new_key + 8]
            mem64[rng_s + 8] = t0
            t0 = mem64[stack + frame.new_key + 16]
            mem64[rng_s + 16] = t0
            t0 = mem64[stack + frame.new_key + 24]
            mem64[rng_s + 24] = t0

            // Scrub blk[64] and new_key[32] on stack
            t0 = 0
            mem64[stack + frame.blk + 0] = t0
            mem64[stack + frame.blk + 8] = t0
            mem64[stack + frame.blk + 16] = t0
            mem64[stack + frame.blk + 24] = t0
            mem64[stack + frame.blk + 32] = t0
            mem64[stack + frame.blk + 40] = t0
            mem64[stack + frame.blk + 48] = t0
            mem64[stack + frame.blk + 56] = t0
            mem64[stack + frame.new_key + 0] = t0
            mem64[stack + frame.new_key + 8] = t0
            mem64[stack + frame.new_key + 16] = t0
            mem64[stack + frame.new_key + 24] = t0
        end
        ret
    end

// ---- csprng_u64(rng: *Csprng): u64 ----
align 4
csprng_u64:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, locals(tmp: u64), align 16
            addr_stack @a1, frame.tmp
            a2 = 8
            invoke csprng_fill
            rv = mem64[stack + frame.tmp]
            t0 = 0
            mem64[stack + frame.tmp] = t0
        end
        ret
    end

// ---- csprng_u64_range(rng: *Csprng, bound: u64): u64 ----
// Unbiased uniform integer in [0, bound) via Lemire's nearly-divisionless rejection sampling.
// Returns 0 if bound <= 1.
align 4
csprng_u64_range:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let rv @ abi.ret0, lo @ abi.t0, hi @ abi.t1
        let rng_s @ abi.s0, bound_s @ abi.s1, thresh_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            rng_s = a0
            bound_s = a1
            if bound_s <=u 1 then
                rv = 0
            else
                a0 = rng_s
                invoke csprng_u64

                // (hi, lo) = rv * bound_s (64x64 -> 128 unsigned)
                if_arch aarch64
                    mul   @lo, @rv, @bound_s
                    umulh @hi, @rv, @bound_s
                elseif_arch x86
                    xor   edx, edx
                    mul   @bound_s
                    mov   @lo, rax
                    mov   @hi, rdx
                end

                if lo <u bound_s then
                    // thresh_s = (-bound_s) % bound_s
                    a1 = bound_s
                    a1 = -a1
                    if_arch aarch64
                        udiv @a2, @a1, @bound_s
                        msub @thresh_s, @a2, @bound_s, @a1
                    elseif_arch x86
                        xor edx, edx
                        mov rax, @a1
                        div @bound_s
                        mov @thresh_s, rdx
                    end

                    while lo <u thresh_s do
                        a0 = rng_s
                        invoke csprng_u64
                        if_arch aarch64
                            mul   @lo, @rv, @bound_s
                            umulh @hi, @rv, @bound_s
                        elseif_arch x86
                            xor   edx, edx
                            mul   @bound_s
                            mov   @lo, rax
                            mov   @hi, rdx
                        end
                    end
                end

                rv = hi
            end
        end
        ret
    end

// ---- Internal: csprng_hw_caps() -> bitmask ----
// Pure CPU probe (zero OS syscalls).
//   aapcs64: ID_AA64ISAR0_EL1[63:60] >= 1 -> 1 (FEAT_RNG), else 0
//   sysv_x64: bit 0 = CPUID.1:ECX[30] (RDRAND), bit 1 = CPUID.7.0:EBX[18] (RDSEED)
align 4
csprng_hw_caps:
    do
        let rv @ abi.ret0, max_leaf @ abi.t0, caps @ abi.t1
        frame save abi.s0, align 16
            if_arch aarch64
                mrs @rv, s3_0_c0_c6_0
                lsr @rv, @rv, 60
                cmp @rv, 0
                cset @rv, ne
            elseif_arch x86
                xor @caps:32, @caps:32
                xor eax, eax
                cpuid
                mov @max_leaf:32, eax
                cmp @max_leaf:32, 1
                jb .x86_caps_done
                mov eax, 1
                xor ecx, ecx
                cpuid
                test ecx, 0x40000000
                jz .x86_chk_leaf7
                or @caps:32, 1
            .x86_chk_leaf7:
                cmp @max_leaf:32, 7
                jb .x86_caps_done
                mov eax, 7
                xor ecx, ecx
                cpuid
                test ebx, 0x00040000
                jz .x86_caps_done
                or @caps:32, 2
            .x86_caps_done:
                mov @rv, @caps
            end
        end
        ret
    end

// ---- csprng_hw_has_rng(): bool ----
align 4
csprng_hw_has_rng:
    do
        let rv @ abi.ret0
        frame save abi.lr, align 16
            invoke csprng_hw_caps
            if rv ~= 0 then
                rv = 1
            end
        end
        ret
    end

// ---- csprng_hw_entropy(dst: *u8, len: usize): bool ----
// Direct hardware TRNG fill (zero OS syscalls, fail-closed: returns 0 if unavailable or exhausted).
align 4
csprng_hw_entropy:
    do
        let dst @ abi.arg0, len @ abi.arg1
        let rv @ abi.ret0, w @ abi.t0, tries @ abi.t1
        let dst_s @ abi.s0, rem_s @ abi.s1, caps_s @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            dst_s = dst
            rem_s = len

            invoke csprng_hw_caps
            caps_s = rv
            rv = 0

            if caps_s ~= 0 then
                rv = 1
                while rem_s ~= 0 do
                    w = 0
                    if_arch aarch64
                        mov @tries, 64
                    .a64_rndrrs_lp:
                        mrs @w, s3_3_c2_c4_1
                        b.ne .hw_got_word
                        sub @tries, @tries, 1
                        cbnz @tries, .a64_rndrrs_lp
                        mov @tries, 16
                    .a64_rndr_lp:
                        mrs @w, s3_3_c2_c4_0
                        b.ne .hw_got_word
                        sub @tries, @tries, 1
                        cbnz @tries, .a64_rndr_lp
                        b .hw_word_fail
                    elseif_arch x86
                        test @caps_s:32, 2
                        jz .x86_try_rdrand
                        mov @tries:32, 64
                    .x86_rdseed_lp:
                        rdseed @w
                        jc .hw_got_word
                        sub @tries:32, 1
                        jnz .x86_rdseed_lp
                    .x86_try_rdrand:
                        test @caps_s:32, 1
                        jz .hw_word_fail
                        mov @tries:32, 16
                    .x86_rdrand_lp:
                        rdrand @w
                        jc .hw_got_word
                        sub @tries:32, 1
                        jnz .x86_rdrand_lp
                        jmp .hw_word_fail
                    end

                .hw_word_fail:
                    tries = 0

                .hw_got_word:
                    if tries == 0 then
                        rv = 0
                        rem_s = 0
                    else
                        if rem_s >=u 8 then
                            mem64[dst_s] = w
                            dst_s += 8
                            rem_s -= 8
                        else
                            while rem_s ~= 0 do
                                mem8[dst_s] = w
                                w >>= 8
                                dst_s += 1
                                rem_s -= 1
                            end
                        end
                    end
                end
                w = 0
            end
        end
        ret
    end

// ---- csprng_init_hw(rng: *Csprng): bool ----
// Seeds Csprng from hardware TRNG, scrubs stack seed buffer. Returns 0 cleanly on failure.
align 4
csprng_init_hw:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rv @ abi.ret0, t0 @ abi.t0
        let rng_s @ abi.s0
        frame save abi.lr, abi.s0, locals(seed: u8[32]), align 16
            rng_s = a0

            addr_stack @a0, frame.seed
            a1 = 32
            invoke csprng_hw_entropy

            if rv ~= 0 then
                a0 = rng_s
                addr_stack @a1, frame.seed
                invoke csprng_init
                rv = 1
            else
                rv = 0
            end

            // Scrub 32-byte seed buffer on stack
            t0 = 0
            mem64[stack + frame.seed + 0] = t0
            mem64[stack + frame.seed + 8] = t0
            mem64[stack + frame.seed + 16] = t0
            mem64[stack + frame.seed + 24] = t0
        end
        ret
    end

end
