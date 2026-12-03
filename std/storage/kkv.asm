// std/storage/kkv.asm — Layer 2: Embedded Crash-Safe Log-Structured KV Store
// Dependencies: std/storage/wal.asm, std/ds/hashmap.asm, std/compress/lz4.asm,
//               std/os/linux_fs.asm, std/abi/linux.asm
// Regions: text (0 bytes emitted on import)
// Zero hidden globals, zero heap — caller-owned Kkv state, HashMap entries, and scratch buffers.

import "wal.asm" as wal
import "../ds/hashmap.asm" as hm
import "../compress/lz4.asm" as lz4
import "../os/linux_fs.asm" as lfs
import "../abi/linux.asm" as sys

if_arch x86
    bits 64
end

// ---- WAL Record Flags ----
KKV_REC_PUT_RAW = 1
KKV_REC_PUT_LZ4 = 2
KKV_REC_DEL     = 3

// ---- On-Disk KV Payload Subheader (16 bytes, followed by value bytes) ----
struct KkvRecSubHdr, layout=c
    key:              u64       // +0
    uncompressed_len: u32       // +8
    stored_len:       u32       // +12
end
assert KkvRecSubHdr.key == 0
assert KkvRecSubHdr.uncompressed_len == 8
assert KkvRecSubHdr.stored_len == 12
assert KkvRecSubHdr.SIZE == 16

// ---- Caller-Owned KKV Handle (96 bytes) ----
struct Kkv, layout=c
    wal:         wal.Wal        // +0  (32B)
    index:       hm.HashMap     // +32 (32B)
    scratch:     u64            // +64
    scratch_cap: u64            // +72
    lz4_scratch: u64            // +80 (optional 4 KiB *u32 pointer, 0 = raw-only)
    live_count:  u64            // +88
end
assert Kkv.wal == 0
assert Kkv.index == 32
assert Kkv.scratch == 64
assert Kkv.scratch_cap == 72
assert Kkv.lz4_scratch == 80
assert Kkv.live_count == 88
assert Kkv.SIZE == 96

// ============================================================================
// Public Routine Contracts
// ============================================================================

// hydro: function kkv_open(db: *Kkv, path: *const u8, entries: *HmEntry, cap_pow2: usize, scratch: *u8, scratch_cap: usize): isize
contract kkv_open
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 336
    stack_net 0
end

// hydro: function kkv_set_lz4_scratch(db: *Kkv, lz4_scratch_4k: *u32)
contract kkv_set_lz4_scratch
    inputs    abi.arg0, abi.arg1
    outputs   none
    clobbers  flags
    stack_max 0
    stack_net 0
end

// hydro: function kkv_put(db: *Kkv, key: u64, val: *const u8, val_len: usize): isize
contract kkv_put
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 224
    stack_net 0
end

// hydro: function kkv_get(db: *Kkv, key: u64, dst: *u8, dst_cap: usize): (usize, bool)
contract kkv_get
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 240
    stack_net 0
end

// hydro: function kkv_del(db: *Kkv, key: u64): isize
contract kkv_del
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 192
    stack_net 0
end

// hydro: function kkv_sync(db: *Kkv): i32
contract kkv_sync
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function kkv_compact(db: *Kkv, tmp_path: *const u8, db_path: *const u8): isize
contract kkv_compact
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 512
    stack_net 0
end

// hydro: function kkv_close(db: *Kkv): i32
contract kkv_close
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Code Region
// ============================================================================
region text, align=16

// kkv_open(db, path, entries, cap_pow2, scratch, scratch_cap) -> recovered record count or -errno
kkv_open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
        let db @ abi.s0, path @ abi.s1, entries @ abi.s2, cap @ abi.s3, scratch @ abi.s4, scap @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr: u8[16], sub: u8[16], valid_recs: u64, off: u64, end_off: u64, err: u64), align 16
            if a0 == 0 then
                r0 = -sys.EINVAL
                goto .ko_done
            end
            if a1 == 0 then
                r0 = -sys.EINVAL
                goto .ko_done
            end
            if a2 == 0 then
                r0 = -sys.EINVAL
                goto .ko_done
            end
            if a4 == 0 then
                r0 = -sys.EINVAL
                goto .ko_done
            end
            if a5 <u KkvRecSubHdr.SIZE then
                r0 = -sys.EINVAL
                goto .ko_done
            end

            db = a0
            path = a1
            entries = a2
            cap = a3
            scratch = a4
            scap = a5

            mem64[db + Kkv.scratch] = scratch
            mem64[db + Kkv.scratch_cap] = scap
            t0 = 0
            mem64[db + Kkv.lz4_scratch] = t0
            mem64[db + Kkv.live_count] = t0

            // Initialize HashMap index
            a0 = db
            a0 += Kkv.index
            a1 = entries
            a2 = cap
            invoke hm.hm_init
            if r0 == 0 then
                r0 = -sys.EINVAL
                goto .ko_done
            end

            // Open WAL
            a0 = db
            a1 = path
            invoke wal.wal_open
            if r0 <s 0 then
                goto .ko_done
            end

            // Recover WAL (validates CRC32C and truncates any torn/corrupt tail)
            a0 = db
            a1 = scratch
            a2 = scap
            invoke wal.wal_recover
            if r0 <s 0 then
                mem64[stack + frame.err] = r0
                a0 = db
                invoke wal.wal_close
                r0 = mem64[stack + frame.err]
                goto .ko_done
            end
            mem64[stack + frame.valid_recs] = r0

            // Replay all valid records from offset 0 .. db.wal.write_off
            t0 = 0
            mem64[stack + frame.off] = t0
            t0 = mem64[db + Kkv.wal + wal.Wal.write_off]
            mem64[stack + frame.end_off] = t0

        .ko_replay:
            a3 = mem64[stack + frame.off]
            t0 = mem64[stack + frame.end_off]
            if a3 >=u t0 then
                goto .ko_replayed
            end

            // Read 16B WAL header
            a0 = mem64[db + Kkv.wal + wal.Wal.fd]
            addr_stack @a1, frame.hdr
            a2 = wal.WalRecHdr.SIZE
            // a3 is already off
            invoke wal.wal_pread_all
            if r0 <s 0 then
                mem64[stack + frame.err] = r0
                goto .ko_fail_close
            end
            if r0 <u wal.WalRecHdr.SIZE then
                t0 = -sys.EIO
                mem64[stack + frame.err] = t0
                goto .ko_fail_close
            end

            // Check payload_len >= KkvRecSubHdr.SIZE
            t0 = mem32[stack + frame.hdr + wal.WalRecHdr.payload_len]
            if t0 >=u KkvRecSubHdr.SIZE then
                // Read 16B KV subheader at off + 16
                a0 = mem64[db + Kkv.wal + wal.Wal.fd]
                addr_stack @a1, frame.sub
                a2 = KkvRecSubHdr.SIZE
                a3 = mem64[stack + frame.off]
                a3 += wal.WalRecHdr.SIZE
                invoke wal.wal_pread_all
                if r0 <s 0 then
                    mem64[stack + frame.err] = r0
                    goto .ko_fail_close
                end
                if r0 <u KkvRecSubHdr.SIZE then
                    t0 = -sys.EIO
                    mem64[stack + frame.err] = t0
                    goto .ko_fail_close
                end

                t0 = mem32[stack + frame.hdr + wal.WalRecHdr.flags]
                if t0 == KKV_REC_PUT_RAW then
                    a0 = db
                    a0 += Kkv.index
                    a1 = mem64[stack + frame.sub + KkvRecSubHdr.key]
                    a2 = mem64[stack + frame.off]
                    invoke hm.hm_put
                    if r1 == 0 then
                        t0 = -sys.ENOSPC
                        mem64[stack + frame.err] = t0
                        goto .ko_fail_close
                    end
                elseif t0 == KKV_REC_PUT_LZ4 then
                    a0 = db
                    a0 += Kkv.index
                    a1 = mem64[stack + frame.sub + KkvRecSubHdr.key]
                    a2 = mem64[stack + frame.off]
                    invoke hm.hm_put
                    if r1 == 0 then
                        t0 = -sys.ENOSPC
                        mem64[stack + frame.err] = t0
                        goto .ko_fail_close
                    end
                elseif t0 == KKV_REC_DEL then
                    a0 = db
                    a0 += Kkv.index
                    a1 = mem64[stack + frame.sub + KkvRecSubHdr.key]
                    invoke hm.hm_del
                end
            end

            // Advance off += 16 + payload_len
            t0 = mem32[stack + frame.hdr + wal.WalRecHdr.payload_len]
            a0 = mem64[stack + frame.off]
            a0 += wal.WalRecHdr.SIZE
            a0 += t0
            mem64[stack + frame.off] = a0
            goto .ko_replay

        .ko_fail_close:
            a0 = db
            invoke wal.wal_close
            r0 = mem64[stack + frame.err]
            goto .ko_done

        .ko_replayed:
            t0 = mem64[db + Kkv.index + hm.HashMap.len]
            mem64[db + Kkv.live_count] = t0
            r0 = mem64[stack + frame.valid_recs]
        .ko_done:
        end
        ret
    end

// kkv_set_lz4_scratch(db: *Kkv, lz4_scratch_4k: *u32)
kkv_set_lz4_scratch:
    do
        let db @ abi.arg0, sc @ abi.arg1
        if db ~= 0 then
            mem64[db + Kkv.lz4_scratch] = sc
        end
        ret
    end

// kkv_put(db: *Kkv, key: u64, val: *const u8, val_len: usize) -> 0 or -errno
kkv_put:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let db @ abi.s0, key @ abi.s1, val @ abi.s2, vlen @ abi.s3, scratch @ abi.s4, data_cap @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(flags: u64, stored_len: u64), align 16
            if a0 == 0 then
                r0 = -sys.EINVAL
                goto .kp_done
            end
            if a3 ~= 0 then
                if a2 == 0 then
                    r0 = -sys.EINVAL
                    goto .kp_done
                end
            end

            db = a0
            key = a1
            val = a2
            vlen = a3

            scratch = mem64[db + Kkv.scratch]
            data_cap = mem64[db + Kkv.scratch_cap]
            if data_cap <u KkvRecSubHdr.SIZE then
                r0 = -sys.ENOSPC
                goto .kp_done
            end
            data_cap -= KkvRecSubHdr.SIZE

            // Reject early if index is completely full and key is not an overwrite
            t0 = mem64[db + Kkv.index + hm.HashMap.cap_mask]
            t0 += 1
            t1 = mem64[db + Kkv.index + hm.HashMap.len]
            if t1 >=u t0 then
                a0 = db
                a0 += Kkv.index
                a1 = key
                invoke hm.hm_get
                if r1 == 0 then
                    r0 = -sys.ENOSPC
                    goto .kp_done
                end
            end

            // Try LZ4 compression if lz4_scratch is configured and vlen > 0
            a4 = mem64[db + Kkv.lz4_scratch]
            if a4 ~= 0 then
                if vlen ~= 0 then
                    a0 = val
                    a1 = vlen
                    a2 = scratch
                    a2 += KkvRecSubHdr.SIZE
                    a3 = data_cap
                    // a4 is lz4_scratch
                    invoke lz4.lz4_compress
                    if r1 == 1 then
                        if r0 <u vlen then
                            mem64[stack + frame.stored_len] = r0
                            t0 = KKV_REC_PUT_LZ4
                            mem64[stack + frame.flags] = t0
                            goto .kp_emit
                        end
                    end
                end
            end

            // Raw path: verify vlen <= data_cap and copy value bytes to scratch + 16
            if vlen >u data_cap then
                r0 = -sys.ENOSPC
                goto .kp_done
            end
            a0 = val
            a1 = scratch
            a1 += KkvRecSubHdr.SIZE
            a2 = vlen
            while a2 >=u 8 do
                t0 = mem64[a0]
                mem64[a1] = t0
                a0 += 8
                a1 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0 = mem8[a0]
                mem8[a1] = t0:32
                a0 += 1
                a1 += 1
                a2 -= 1
            end
            mem64[stack + frame.stored_len] = vlen
            t0 = KKV_REC_PUT_RAW
            mem64[stack + frame.flags] = t0

        .kp_emit:
            // Write 16B KkvRecSubHdr at scratch
            mem64[scratch + KkvRecSubHdr.key] = key
            mem32[scratch + KkvRecSubHdr.uncompressed_len] = vlen:32
            t0 = mem64[stack + frame.stored_len]
            mem32[scratch + KkvRecSubHdr.stored_len] = t0:32

            // Append record to WAL
            a0 = db
            a1 = mem64[stack + frame.flags]
            a2 = scratch
            a3 = t0
            a3 += KkvRecSubHdr.SIZE
            invoke wal.wal_append
            if r0 <s 0 then
                goto .kp_done
            end

            // Update index: key -> wal_record_offset
            a2 = r0
            a0 = db
            a0 += Kkv.index
            a1 = key
            invoke hm.hm_put
            if r1 == 0 then
                r0 = -sys.ENOSPC
                goto .kp_done
            end
            t0 = mem64[db + Kkv.index + hm.HashMap.len]
            mem64[db + Kkv.live_count] = t0
            r0 = 0
        .kp_done:
        end
        ret
    end

// kkv_get(db: *Kkv, key: u64, dst: *u8, dst_cap: usize) -> (val_len, 1) or (0, 0)
kkv_get:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
        let db @ abi.s0, key @ abi.s1, dst @ abi.s2, dst_cap @ abi.s3, scratch @ abi.s4, uncomp_len @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr: u8[16]), align 16
            if a0 == 0 then
                goto .kg_miss
            end
            db = a0
            key = a1
            dst = a2
            dst_cap = a3

            // Lookup WAL offset in index
            a0 = db
            a0 += Kkv.index
            a1 = key
            invoke hm.hm_get
            if r1 == 0 then
                goto .kg_miss
            end

            // Read & CRC-verify WAL record into db.scratch
            scratch = mem64[db + Kkv.scratch]
            a1 = r0
            a0 = db
            addr_stack @a2, frame.hdr
            a3 = scratch
            a4 = mem64[db + Kkv.scratch_cap]
            invoke wal.wal_read_at
            if r0 <s KkvRecSubHdr.SIZE then
                goto .kg_miss
            end

            // Verify KV subheader matches key and payload length
            t0 = mem64[scratch + KkvRecSubHdr.key]
            if t0 ~= key then
                goto .kg_miss
            end
            uncomp_len = mem32[scratch + KkvRecSubHdr.uncompressed_len]
            a1 = mem32[scratch + KkvRecSubHdr.stored_len]
            t0 = a1
            t0 += KkvRecSubHdr.SIZE
            if t0 ~= r0 then
                goto .kg_miss
            end
            if uncomp_len >u dst_cap then
                goto .kg_miss
            end
            if uncomp_len ~= 0 then
                if dst == 0 then
                    goto .kg_miss
                end
            end

            t0 = mem32[stack + frame.hdr + wal.WalRecHdr.flags]
            if t0 == KKV_REC_PUT_RAW then
                if a1 ~= uncomp_len then
                    goto .kg_miss
                end
                // Copy raw value bytes to dst
                a0 = scratch
                a0 += KkvRecSubHdr.SIZE
                a2 = dst
                a3 = uncomp_len
                while a3 >=u 8 do
                    t0 = mem64[a0]
                    mem64[a2] = t0
                    a0 += 8
                    a2 += 8
                    a3 -= 8
                end
                while a3 ~= 0 do
                    t0 = mem8[a0]
                    mem8[a2] = t0:32
                    a0 += 1
                    a2 += 1
                    a3 -= 1
                end
                r0 = uncomp_len
                r1 = 1
                goto .kg_done
            elseif t0 == KKV_REC_PUT_LZ4 then
                // Decompress LZ4 value into dst
                a0 = scratch
                a0 += KkvRecSubHdr.SIZE
                // a1 is already stored_len
                a2 = dst
                a3 = uncomp_len
                invoke lz4.lz4_decompress
                if r1 == 0 then
                    goto .kg_miss
                end
                if r0 ~= uncomp_len then
                    goto .kg_miss
                end
                // r0 = uncomp_len, r1 = 1
                goto .kg_done
            end

        .kg_miss:
            r0 = 0
            r1 = 0
        .kg_done:
        end
        ret
    end

// kkv_del(db: *Kkv, key: u64) -> 0 or -errno
kkv_del:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, r0 @ abi.ret0
        let db @ abi.s0, key @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, locals(sub: u8[16]), align 16
            if a0 == 0 then
                r0 = -sys.EINVAL
                goto .kd_done
            end
            db = a0
            key = a1

            // Build 16B tombstone subheader
            mem64[stack + frame.sub + KkvRecSubHdr.key] = key
            t0 = 0
            mem64[stack + frame.sub + KkvRecSubHdr.uncompressed_len] = t0

            // Append KKV_REC_DEL record to WAL
            a0 = db
            a1 = KKV_REC_DEL
            addr_stack @a2, frame.sub
            a3 = KkvRecSubHdr.SIZE
            invoke wal.wal_append
            if r0 <s 0 then
                goto .kd_done
            end

            // Remove key from index
            a0 = db
            a0 += Kkv.index
            a1 = key
            invoke hm.hm_del
            t0 = mem64[db + Kkv.index + hm.HashMap.len]
            mem64[db + Kkv.live_count] = t0
            r0 = 0
        .kd_done:
        end
        ret
    end

// kkv_sync(db: *Kkv) -> 0 or -errno
kkv_sync:
    do
        tail_invoke wal.wal_sync
    end

// kkv_compact(db: *Kkv, tmp_path: *const u8, db_path: *const u8) -> live entry count or -errno
kkv_compact:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, r0 @ abi.ret0
        let db @ abi.s0, tmp_path @ abi.s1, db_path @ abi.s2, entries @ abi.s3, cap @ abi.s4, idx @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(tmp_wal: u8[32], hdr: u8[16], err: u64, saved_lz4: u64, saved_sc: u64, saved_scap: u64), align 16
            if a0 == 0 then
                r0 = -sys.EINVAL
                goto .kc_done
            end
            if a1 == 0 then
                r0 = -sys.EINVAL
                goto .kc_done
            end
            if a2 == 0 then
                r0 = -sys.EINVAL
                goto .kc_done
            end

            db = a0
            tmp_path = a1
            db_path = a2

            // Remove any stale tmp_path (ignore error if missing)
            a0 = sys.AT_FDCWD
            a1 = tmp_path
            a2 = 0
            invoke lfs.unlinkat

            // Open fresh temporary WAL at tmp_path
            addr_stack @a0, frame.tmp_wal
            a1 = tmp_path
            invoke wal.wal_open
            if r0 <s 0 then
                goto .kc_done
            end

            // Iterate all slots in db.index and copy live (HM_USED) records
            entries = mem64[db + Kkv.index + hm.HashMap.entries]
            cap = mem64[db + Kkv.index + hm.HashMap.cap_mask]
            cap += 1
            idx = 0

        .kc_loop:
            if idx >=u cap then
                goto .kc_finish_tmp
            end
            // ep = entries + idx * 24 (HmEntry.SIZE)
            a0 = idx
            a0 <<= 1
            a0 += idx
            a0 <<= 3
            a0 += entries

            t0 = mem64[a0 + hm.HmEntry.state]
            if t0 == hm.HM_USED then
                // Read live record from old WAL into db.scratch
                a1 = mem64[a0 + hm.HmEntry.val]
                a0 = db
                addr_stack @a2, frame.hdr
                a3 = mem64[db + Kkv.scratch]
                a4 = mem64[db + Kkv.scratch_cap]
                invoke wal.wal_read_at
                if r0 <s 0 then
                    mem64[stack + frame.err] = r0
                    goto .kc_fail_tmp
                end

                // Append record verbatim (preserving raw or LZ4 flag) to tmp_wal
                a3 = r0
                addr_stack @a0, frame.tmp_wal
                a1 = mem32[stack + frame.hdr + wal.WalRecHdr.flags]
                a2 = mem64[db + Kkv.scratch]
                invoke wal.wal_append
                if r0 <s 0 then
                    mem64[stack + frame.err] = r0
                    goto .kc_fail_tmp
                end
            end

            idx += 1
            goto .kc_loop

        .kc_finish_tmp:
            // Sync and close tmp_wal
            addr_stack @a0, frame.tmp_wal
            invoke wal.wal_sync
            if r0 <s 0 then
                mem64[stack + frame.err] = r0
                goto .kc_fail_tmp
            end
            addr_stack @a0, frame.tmp_wal
            invoke wal.wal_close
            if r0 <s 0 then
                mem64[stack + frame.err] = r0
                goto .kc_unlink_tmp
            end

            // Atomically replace db_path with tmp_path
            a0 = sys.AT_FDCWD
            a1 = tmp_path
            a2 = sys.AT_FDCWD
            a3 = db_path
            a4 = 0
            invoke lfs.renameat2
            if r0 <s 0 then
                mem64[stack + frame.err] = r0
                goto .kc_unlink_tmp
            end

            // Close old WAL and reopen + rebuild index from compacted db_path
            t0 = mem64[db + Kkv.lz4_scratch]
            mem64[stack + frame.saved_lz4] = t0
            t0 = mem64[db + Kkv.scratch]
            mem64[stack + frame.saved_sc] = t0
            t0 = mem64[db + Kkv.scratch_cap]
            mem64[stack + frame.saved_scap] = t0

            a0 = db
            invoke wal.wal_close

            a0 = db
            a1 = db_path
            a2 = entries
            a3 = cap
            a4 = mem64[stack + frame.saved_sc]
            a5 = mem64[stack + frame.saved_scap]
            invoke kkv_open
            // Always restore caller's lz4_scratch setting
            t0 = mem64[stack + frame.saved_lz4]
            mem64[db + Kkv.lz4_scratch] = t0
            if r0 <s 0 then
                goto .kc_done
            end
            r0 = mem64[db + Kkv.live_count]
            goto .kc_done

        .kc_fail_tmp:
            addr_stack @a0, frame.tmp_wal
            invoke wal.wal_close
        .kc_unlink_tmp:
            a0 = sys.AT_FDCWD
            a1 = tmp_path
            a2 = 0
            invoke lfs.unlinkat
            r0 = mem64[stack + frame.err]
        .kc_done:
        end
        ret
    end

// kkv_close(db: *Kkv) -> 0 or -errno
kkv_close:
    do
        tail_invoke wal.wal_close
    end

end
