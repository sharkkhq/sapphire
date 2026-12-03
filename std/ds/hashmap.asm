// std/ds/hashmap.asm — Layer 1: Freestanding open-addressing u64->u64 HashMap
// Dependencies: none (genuinely freestanding, 0 bytes emitted on import)
// Portable dual-arch (`aapcs64`, `sysv_x64`), explicit caller-owned storage.
// Regions: text

HM_EMPTY = 0
HM_USED  = 1
HM_TOMB  = 2

struct HmEntry, layout=c
    key:   u64
    val:   u64
    state: u64
end
assert HmEntry.SIZE == 24
assert HmEntry.key == 0
assert HmEntry.val == 8
assert HmEntry.state == 16

struct HashMap, layout=c
    entries:    u64
    cap_mask:   u64
    len:        u64
    tombstones: u64
end
assert HashMap.SIZE == 32
assert HashMap.entries == 0
assert HashMap.cap_mask == 8
assert HashMap.len == 16
assert HashMap.tombstones == 24

if_arch x86
    bits 64
end

// ============================================================================
// Contracts (Unified Portable ABI)
// ============================================================================

// hydro: function hm_hash_u64(k: u64): u64
contract hm_hash_u64
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function hm_hash_bytes(ptr: *const u8, len: usize): u64
contract hm_hash_bytes
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function hm_init(hm: *HashMap, entries: *HmEntry, cap_pow2: usize): bool
contract hm_init
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// hydro: function hm_get(hm: *const HashMap, key: u64): (u64, bool)
contract hm_get
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function hm_put(hm: *HashMap, key: u64, val: u64): (u64, bool)
contract hm_put
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// hydro: function hm_del(hm: *HashMap, key: u64): (u64, bool)
contract hm_del
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// SplitMix64 finalizer for strong 64-bit integer mixing
hm_hash_u64:
    do
        let k @ abi.arg0, z @ abi.ret0
        let tmp @ abi.t0, c @ abi.t1
        assert_distinct z, tmp
        assert_distinct z, c
        assert_distinct tmp, c

        z := k
        tmp = z
        tmp >>= 30
        z ~= tmp
        movi @c, 0xbf58476d1ce4e5b9
        z *= c
        tmp = z
        tmp >>= 27
        z ~= tmp
        movi @c, 0x94d049bb133111eb
        z *= c
        tmp = z
        tmp >>= 31
        z ~= tmp
        ret
    end

// 64-bit FNV-1a hash over [ptr, ptr + len)
hm_hash_bytes:
    do
        let ptr @ abi.arg0, len @ abi.arg1
        let idx @ abi.arg2, b @ abi.arg3
        let h @ abi.t0, prime @ abi.t1
        let out @ abi.ret0
        assert_distinct ptr, h
        assert_distinct len, h
        assert_distinct ptr, prime
        assert_distinct len, prime

        movi @h, 0xcbf29ce484222325
        movi @prime, 0x100000001b3
        idx = 0
        while idx <u len do
            b = mem8[ptr + idx]
            h ~= b
            h *= prime
            idx += 1
        end
        out = h
        ret
    end

// Validate cap_pow2 >= 2 and power-of-2, zero entry states, initialize HashMap
hm_init:
    do
        let hm @ abi.arg0, entries @ abi.arg1, cap @ abi.arg2
        let mask @ abi.arg3, tst @ abi.arg4
        let cur @ abi.t0, rem @ abi.t1
        let out @ abi.ret0

        if hm == 0 then
            out = 0
            ret
        end
        if entries == 0 then
            out = 0
            ret
        end
        if cap <u 2 then
            out = 0
            ret
        end
        mask = cap
        mask -= 1
        tst = cap
        tst &= mask
        if tst ~= 0 then
            out = 0
            ret
        end

        cur = entries
        rem = cap
        tst = HM_EMPTY
        while rem ~= 0 do
            mem64[cur + HmEntry.state] = tst
            cur += HmEntry.SIZE
            rem -= 1
        end

        mem64[hm + HashMap.entries] = entries
        mem64[hm + HashMap.cap_mask] = mask
        mem64[hm + HashMap.len] = tst
        mem64[hm + HashMap.tombstones] = tst
        out = 1
        ret
    end

// Lookup key in HashMap -> (val, 1) or (0, 0)
hm_get:
    do
        let hm_in @ abi.arg0, key_in @ abi.arg1
        let hm @ abi.s0, key @ abi.s1, entries @ abi.s2
        let cap_mask @ abi.arg2, idx @ abi.arg3, rem @ abi.arg4
        let ep @ abi.arg5, st @ abi.t0, tmp @ abi.t1
        let h_arg @ abi.arg0, h_ret @ abi.ret0
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            hm = hm_in
            key = key_in
            entries = mem64[hm + HashMap.entries]

            h_arg = key
            invoke hm_hash_u64

            cap_mask = mem64[hm + HashMap.cap_mask]
            idx = h_ret
            idx &= cap_mask
            rem = cap_mask
            rem += 1

            while rem ~= 0 do
                // ep = entries + idx * 24 (idx * 3 * 8)
                ep = idx
                ep <<= 1
                ep += idx
                ep <<= 3
                ep += entries

                st = mem64[ep + HmEntry.state]
                if st == HM_EMPTY then
                    r0 = 0
                    r1 = 0
                    break
                end
                if st == HM_USED then
                    tmp = mem64[ep + HmEntry.key]
                    if tmp == key then
                        r0 = mem64[ep + HmEntry.val]
                        r1 = 1
                        break
                    end
                end
                idx += 1
                idx &= cap_mask
                rem -= 1
            end
            if rem == 0 then
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

// Insert or update (key, val) in HashMap, reusing first tombstone -> (old_val, 1) or (0, 0)
hm_put:
    do
        let hm_in @ abi.arg0, key_in @ abi.arg1, val_in @ abi.arg2
        let hm @ abi.s0, key @ abi.s1, val @ abi.s2
        let entries @ abi.s3, first_tomb @ abi.s4
        let cap_mask @ abi.arg2, idx @ abi.arg3, rem @ abi.arg4
        let ep @ abi.arg5, st @ abi.t0, tmp @ abi.t1
        let h_arg @ abi.arg0, h_ret @ abi.ret0
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            hm = hm_in
            key = key_in
            val = val_in
            entries = mem64[hm + HashMap.entries]
            first_tomb = 0

            h_arg = key
            invoke hm_hash_u64

            cap_mask = mem64[hm + HashMap.cap_mask]
            idx = h_ret
            idx &= cap_mask
            rem = cap_mask
            rem += 1

            while rem ~= 0 do
                ep = idx
                ep <<= 1
                ep += idx
                ep <<= 3
                ep += entries

                st = mem64[ep + HmEntry.state]
                if st == HM_EMPTY then
                    if first_tomb ~= 0 then
                        mem64[first_tomb + HmEntry.key] = key
                        mem64[first_tomb + HmEntry.val] = val
                        tmp = HM_USED
                        mem64[first_tomb + HmEntry.state] = tmp
                        tmp = mem64[hm + HashMap.len]
                        tmp += 1
                        mem64[hm + HashMap.len] = tmp
                        tmp = mem64[hm + HashMap.tombstones]
                        tmp -= 1
                        mem64[hm + HashMap.tombstones] = tmp
                    else
                        mem64[ep + HmEntry.key] = key
                        mem64[ep + HmEntry.val] = val
                        tmp = HM_USED
                        mem64[ep + HmEntry.state] = tmp
                        tmp = mem64[hm + HashMap.len]
                        tmp += 1
                        mem64[hm + HashMap.len] = tmp
                    end
                    r0 = 0
                    r1 = 1
                    break
                end
                if st == HM_USED then
                    tmp = mem64[ep + HmEntry.key]
                    if tmp == key then
                        tmp = mem64[ep + HmEntry.val]
                        mem64[ep + HmEntry.val] = val
                        r0 = tmp
                        r1 = 1
                        break
                    end
                else
                    // HM_TOMB
                    if first_tomb == 0 then
                        first_tomb = ep
                    end
                end
                idx += 1
                idx &= cap_mask
                rem -= 1
            end

            if rem == 0 then
                if first_tomb ~= 0 then
                    mem64[first_tomb + HmEntry.key] = key
                    mem64[first_tomb + HmEntry.val] = val
                    tmp = HM_USED
                    mem64[first_tomb + HmEntry.state] = tmp
                    tmp = mem64[hm + HashMap.len]
                    tmp += 1
                    mem64[hm + HashMap.len] = tmp
                    tmp = mem64[hm + HashMap.tombstones]
                    tmp -= 1
                    mem64[hm + HashMap.tombstones] = tmp
                    r0 = 0
                    r1 = 1
                else
                    r0 = 0
                    r1 = 0
                end
            end
        end
        ret
    end

// Delete key from HashMap (marks HM_TOMB) -> (old_val, 1) or (0, 0)
hm_del:
    do
        let hm_in @ abi.arg0, key_in @ abi.arg1
        let hm @ abi.s0, key @ abi.s1, entries @ abi.s2
        let cap_mask @ abi.arg2, idx @ abi.arg3, rem @ abi.arg4
        let ep @ abi.arg5, st @ abi.t0, tmp @ abi.t1
        let h_arg @ abi.arg0, h_ret @ abi.ret0
        let r0 @ abi.ret0, r1 @ abi.ret1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            hm = hm_in
            key = key_in
            entries = mem64[hm + HashMap.entries]

            h_arg = key
            invoke hm_hash_u64

            cap_mask = mem64[hm + HashMap.cap_mask]
            idx = h_ret
            idx &= cap_mask
            rem = cap_mask
            rem += 1

            while rem ~= 0 do
                ep = idx
                ep <<= 1
                ep += idx
                ep <<= 3
                ep += entries

                st = mem64[ep + HmEntry.state]
                if st == HM_EMPTY then
                    r0 = 0
                    r1 = 0
                    break
                end
                if st == HM_USED then
                    tmp = mem64[ep + HmEntry.key]
                    if tmp == key then
                        r0 = mem64[ep + HmEntry.val]
                        tmp = HM_TOMB
                        mem64[ep + HmEntry.state] = tmp
                        tmp = mem64[hm + HashMap.len]
                        tmp -= 1
                        mem64[hm + HashMap.len] = tmp
                        tmp = mem64[hm + HashMap.tombstones]
                        tmp += 1
                        mem64[hm + HashMap.tombstones] = tmp
                        r1 = 1
                        break
                    end
                end
                idx += 1
                idx &= cap_mask
                rem -= 1
            end
            if rem == 0 then
                r0 = 0
                r1 = 0
            end
        end
        ret
    end
end
