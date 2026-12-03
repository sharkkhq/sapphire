// std/storage/wal.asm — Layer 2: Portable Dual-Arch Crash-Safe Write-Ahead Log (WAL)
// Dependencies: Layer 0 (std/abi/linux.asm), Layer 1 (std/hash/crc32c.asm), Layer 2 (std/os/linux_fs.asm)
// Regions: text (0 bytes emitted on import)
// Zero hidden globals, zero heap — caller-owned Wal state struct & scratch buffers.

import "../abi/linux.asm" as sys
import "../os/linux_fs.asm" as lfs
import "../hash/crc32c.asm" as crc32c

if_arch x86
    bits 64
end

// ---- Constants ----
WAL_MAGIC       = 0x314C4157    // "WAL1" little-endian
WAL_MAX_PAYLOAD = 0x01000000    // 16 MiB max payload per record

// ---- On-Disk Little-Endian Record Header (16 bytes) ----
// CRC32C is computed over [flags(4) || payload_len(4) || payload(payload_len)].
struct WalRecHdr, layout=c
    magic:       u32            // +0  (WAL_MAGIC)
    flags:       u32            // +4
    payload_len: u32            // +8
    crc32c:      u32            // +12
end
assert WalRecHdr.magic == 0
assert WalRecHdr.flags == 4
assert WalRecHdr.payload_len == 8
assert WalRecHdr.crc32c == 12
assert WalRecHdr.SIZE == 16

// ---- Caller-Owned WAL Handle (32 bytes) ----
struct Wal, layout=c
    fd:             i64         // +0
    write_off:      u64         // +8
    valid_records:  u64         // +16
    truncated_tail: u64         // +24
end
assert Wal.fd == 0
assert Wal.write_off == 8
assert Wal.valid_records == 16
assert Wal.truncated_tail == 24
assert Wal.SIZE == 32

// ============================================================================
// Internal Helper Contracts
// ============================================================================

contract wal_pread_all
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

contract wal_pwrite_all
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.syscall_clobbers, flags
    stack_max 48
    stack_net 0
end

// ============================================================================
// Public Routine Contracts
// ============================================================================

// hydro: function wal_open(w: *Wal, path: *const u8): isize
contract wal_open
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

// hydro: function wal_append(w: *Wal, flags: u32, payload: *const u8, len: usize): isize
contract wal_append
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 128
    stack_net 0
end

// hydro: function wal_sync(w: *Wal): i32
contract wal_sync
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.syscall_clobbers, flags
    stack_max 0
    stack_net 0
end

// hydro: function wal_read_at(w: *Wal, off: u64, hdr_out: *WalRecHdr, dst: *u8, dst_cap: usize): isize
contract wal_read_at
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 144
    stack_net 0
end

// hydro: function wal_recover(w: *Wal, scratch: *u8, scratch_cap: usize): isize
contract wal_recover
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 192
    stack_net 0
end

// hydro: function wal_close(w: *Wal): i32
contract wal_close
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

// Internal: wal_pread_all(fd, dst, len, off) -> bytes read (0..len) or -errno
wal_pread_all:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let fd @ abi.s0, dst @ abi.s1, rem @ abi.s2, off @ abi.s3, total @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            fd = a0
            dst = a1
            rem = a2
            off = a3
            total = 0

            while rem ~= 0 do
                a0 = fd
                a1 = dst
                a1 += total
                a2 = rem
                a3 = off
                a3 += total
                invoke lfs.pread64
                if res >s 0 then
                    total += res
                    rem -= res
                elseif res == 0 then
                    break
                else
                    a4 = -sys.EINTR
                    if res ~= a4 then
                        total = res
                        break
                    end
                end
            end
            res = total
        end
        ret
    end

// Internal: wal_pwrite_all(fd, src, len, off) -> len on success or -errno
wal_pwrite_all:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let fd @ abi.s0, src @ abi.s1, rem @ abi.s2, off @ abi.s3, total @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            fd = a0
            src = a1
            rem = a2
            off = a3
            total = 0

            while rem ~= 0 do
                a0 = fd
                a1 = src
                a1 += total
                a2 = rem
                a3 = off
                a3 += total
                invoke lfs.pwrite64
                if res >s 0 then
                    total += res
                    rem -= res
                elseif res == 0 then
                    total = -sys.EIO
                    break
                else
                    a4 = -sys.EINTR
                    if res ~= a4 then
                        total = res
                        break
                    end
                end
            end
            res = total
        end
        ret
    end

// wal_open(w: *Wal, path: *const u8) -> 0 or -errno
wal_open:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, res @ abi.ret0
        let w @ abi.s0, fd @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                res = -sys.EINVAL
                goto .wo_done
            end
            if a1 == 0 then
                res = -sys.EINVAL
                goto .wo_done
            end
            w = a0

            // openat(AT_FDCWD, path, O_RDWR | O_CREAT, 0644)
            a0 = sys.AT_FDCWD
            // a1 is already path
            a2 = sys.O_RDWR | sys.O_CREAT
            if_arch x86
                mov r10d, 0x1a4
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0x1a4
                sys_trap sys.SYS_OPENAT
            end
            if res <s 0 then
                goto .wo_done
            end
            fd = res

            // lseek(fd, 0, SEEK_END) to discover current file size
            a0 = fd
            a1 = 0
            a2 = sys.SEEK_END
            invoke lfs.lseek
            if res <s 0 then
                t0 = res
                a0 = fd
                if_arch x86
                    sys_trap sys.SYS_CLOSE
                elseif_arch aarch64
                    sys_trap sys.SYS_CLOSE
                end
                res = t0
                goto .wo_done
            end

            mem64[w + Wal.fd] = fd
            mem64[w + Wal.write_off] = res
            t0 = 0
            mem64[w + Wal.valid_records] = t0
            mem64[w + Wal.truncated_tail] = t0
            res = 0
        .wo_done:
        end
        ret
    end

// wal_append(w: *Wal, flags: u32, payload: *const u8, len: usize) -> record offset (>= 0) or -errno
wal_append:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, res @ abi.ret0
        let w @ abi.s0, payload @ abi.s1, plen @ abi.s2, off @ abi.s3, fd @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hdr: u8[16]), align 16
            if a0 == 0 then
                res = -sys.EINVAL
                goto .wa_done
            end
            movi @t0, WAL_MAX_PAYLOAD
            if a3 >u t0 then
                res = -sys.EINVAL
                goto .wa_done
            end
            if a3 ~= 0 then
                if a2 == 0 then
                    res = -sys.EINVAL
                    goto .wa_done
                end
            end

            w = a0
            payload = a2
            plen = a3
            fd = mem64[w + Wal.fd]
            off = mem64[w + Wal.write_off]

            // Build 16B header on stack
            movi @t0, WAL_MAGIC
            mem32[stack + frame.hdr + WalRecHdr.magic] = t0:32
            mem32[stack + frame.hdr + WalRecHdr.flags] = a1:32
            mem32[stack + frame.hdr + WalRecHdr.payload_len] = plen:32

            // CRC32C over [flags(4) || payload_len(4) || payload(plen)]
            a0 = 0
            addr_stack @a1, frame.hdr + WalRecHdr.flags
            a2 = 8
            invoke crc32c.crc32c_update
            if plen ~= 0 then
                a0 := res
                a1 = payload
                a2 = plen
                invoke crc32c.crc32c_update
            end
            mem32[stack + frame.hdr + WalRecHdr.crc32c] = res:32

            // Write 16B header at off
            a0 = fd
            addr_stack @a1, frame.hdr
            a2 = WalRecHdr.SIZE
            a3 = off
            invoke wal_pwrite_all
            if res <s 0 then
                goto .wa_done
            end

            // Write payload at off + 16
            if plen ~= 0 then
                a0 = fd
                a1 = payload
                a2 = plen
                a3 = off
                a3 += WalRecHdr.SIZE
                invoke wal_pwrite_all
                if res <s 0 then
                    goto .wa_done
                end
            end

            // Advance write_off and valid_records
            t0 = off
            t0 += WalRecHdr.SIZE
            t0 += plen
            mem64[w + Wal.write_off] = t0
            t0 = mem64[w + Wal.valid_records]
            t0 += 1
            mem64[w + Wal.valid_records] = t0
            res = off
        .wa_done:
        end
        ret
    end

// wal_sync(w: *Wal) -> 0 or -errno
wal_sync:
    do
        let w @ abi.arg0
        w = mem64[w + Wal.fd]
        tail_invoke lfs.fdatasync
    end

// wal_read_at(w: *Wal, off: u64, hdr_out: *WalRecHdr, dst: *u8, dst_cap: usize) -> payload_len (>= 0) or -errno
wal_read_at:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, res @ abi.ret0
        let fd @ abi.s0, off @ abi.s1, hdr_out @ abi.s2, dst @ abi.s3, dst_cap @ abi.s4, plen @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr: u8[16]), align 16
            if a0 == 0 then
                res = -sys.EINVAL
                goto .wr_done
            end
            fd = mem64[a0 + Wal.fd]
            off = a1
            hdr_out = a2
            dst = a3
            dst_cap = a4

            // Read 16B header at off
            a0 = fd
            addr_stack @a1, frame.hdr
            a2 = WalRecHdr.SIZE
            a3 = off
            invoke wal_pread_all
            if res <s 0 then
                goto .wr_done
            end
            if res <u WalRecHdr.SIZE then
                res = -sys.EIO
                goto .wr_done
            end

            // Verify magic
            a0 = mem32[stack + frame.hdr + WalRecHdr.magic]
            movi @t0, WAL_MAGIC
            if a0:32 ~= t0:32 then
                res = -sys.EIO
                goto .wr_done
            end

            // Check payload_len against max and dst_cap
            plen = mem32[stack + frame.hdr + WalRecHdr.payload_len]
            movi @t0, WAL_MAX_PAYLOAD
            if plen >u t0 then
                res = -sys.EIO
                goto .wr_done
            end
            if plen >u dst_cap then
                res = -sys.ENOSPC
                goto .wr_done
            end

            // Read payload if non-empty
            if plen ~= 0 then
                if dst == 0 then
                    res = -sys.EINVAL
                    goto .wr_done
                end
                a0 = fd
                a1 = dst
                a2 = plen
                a3 = off
                a3 += WalRecHdr.SIZE
                invoke wal_pread_all
                if res <s 0 then
                    goto .wr_done
                end
                if res <u plen then
                    res = -sys.EIO
                    goto .wr_done
                end
            end

            // Verify CRC32C over [flags(4) || payload_len(4) || payload(plen)]
            a0 = 0
            addr_stack @a1, frame.hdr + WalRecHdr.flags
            a2 = 8
            invoke crc32c.crc32c_update
            if plen ~= 0 then
                a0 := res
                a1 = dst
                a2 = plen
                invoke crc32c.crc32c_update
            end
            t0 = mem32[stack + frame.hdr + WalRecHdr.crc32c]
            if res:32 ~= t0:32 then
                res = -sys.EIO
                goto .wr_done
            end

            // Copy header to hdr_out if non-null
            if hdr_out ~= 0 then
                t0 = mem64[stack + frame.hdr]
                mem64[hdr_out] = t0
                t0 = mem64[stack + frame.hdr + 8]
                mem64[hdr_out + 8] = t0
            end
            res = plen
        .wr_done:
        end
        ret
    end

// wal_recover(w: *Wal, scratch: *u8, scratch_cap: usize) -> valid record count (>= 0) or -errno
wal_recover:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, res @ abi.ret0
        let w @ abi.s0, scratch @ abi.s1, scap @ abi.s2, off @ abi.s3, fsize @ abi.s4, valid @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr: u8[16], fd: u64, plen: u64, pay_off: u64, pay_rem: u64, crc: u64, chunk: u64), align 16
            if a0 == 0 then
                res = -sys.EINVAL
                goto .wrec_done
            end
            if a1 == 0 then
                res = -sys.EINVAL
                goto .wrec_done
            end
            if a2 == 0 then
                res = -sys.EINVAL
                goto .wrec_done
            end

            w = a0
            scratch = a1
            scap = a2
            t0 = mem64[w + Wal.fd]
            mem64[stack + frame.fd] = t0

            // Discover exact current file size via lseek(fd, 0, SEEK_END)
            a0 = t0
            a1 = 0
            a2 = sys.SEEK_END
            invoke lfs.lseek
            if res <s 0 then
                goto .wrec_done
            end
            fsize = res
            off = 0
            valid = 0

        .wrec_loop:
            if off >=u fsize then
                goto .wrec_finish
            end
            // Must have at least 16 bytes for header
            t0 = fsize
            t0 -= off
            if t0 <u WalRecHdr.SIZE then
                goto .wrec_finish
            end

            // Read 16B header
            a0 = mem64[stack + frame.fd]
            addr_stack @a1, frame.hdr
            a2 = WalRecHdr.SIZE
            a3 = off
            invoke wal_pread_all
            if res <s 0 then
                goto .wrec_done
            end
            if res <u WalRecHdr.SIZE then
                goto .wrec_finish
            end

            // Validate magic
            a0 = mem32[stack + frame.hdr + WalRecHdr.magic]
            movi @t0, WAL_MAGIC
            if a0:32 ~= t0:32 then
                goto .wrec_finish
            end

            // Validate payload_len bounds
            a0 = mem32[stack + frame.hdr + WalRecHdr.payload_len]
            movi @t0, WAL_MAX_PAYLOAD
            if a0 >u t0 then
                goto .wrec_finish
            end
            t0 = fsize
            t0 -= off
            t0 -= WalRecHdr.SIZE
            if a0 >u t0 then
                goto .wrec_finish
            end
            mem64[stack + frame.plen] = a0
            mem64[stack + frame.pay_rem] = a0
            t0 = off
            t0 += WalRecHdr.SIZE
            mem64[stack + frame.pay_off] = t0

            // Stream CRC32C over [flags(4) || payload_len(4) || payload] in chunks up to scap
            a0 = 0
            addr_stack @a1, frame.hdr + WalRecHdr.flags
            a2 = 8
            invoke crc32c.crc32c_update
            mem64[stack + frame.crc] = res

        .wrec_pay_loop:
            t0 = mem64[stack + frame.pay_rem]
            if t0 == 0 then
                goto .wrec_pay_done
            end
            if t0 >u scap then
                t0 = scap
            end
            mem64[stack + frame.chunk] = t0

            a0 = mem64[stack + frame.fd]
            a1 = scratch
            a2 = t0
            a3 = mem64[stack + frame.pay_off]
            invoke wal_pread_all
            if res <s 0 then
                goto .wrec_done
            end
            t0 = mem64[stack + frame.chunk]
            if res <u t0 then
                goto .wrec_finish
            end

            a0 = mem64[stack + frame.crc]
            a1 = scratch
            a2 = t0
            invoke crc32c.crc32c_update
            mem64[stack + frame.crc] = res

            t0 = mem64[stack + frame.chunk]
            a0 = mem64[stack + frame.pay_off]
            a0 += t0
            mem64[stack + frame.pay_off] = a0
            a0 = mem64[stack + frame.pay_rem]
            a0 -= t0
            mem64[stack + frame.pay_rem] = a0
            goto .wrec_pay_loop

        .wrec_pay_done:

            // Compare CRC32C
            a0 = mem64[stack + frame.crc]
            t0 = mem32[stack + frame.hdr + WalRecHdr.crc32c]
            if a0:32 ~= t0:32 then
                goto .wrec_finish
            end

            // Valid record: advance off and valid count
            t0 = mem64[stack + frame.plen]
            off += WalRecHdr.SIZE
            off += t0
            valid += 1
            goto .wrec_loop

        .wrec_finish:
            mem64[w + Wal.write_off] = off
            mem64[w + Wal.valid_records] = valid
            if off <u fsize then
                // Truncate corrupt/incomplete tail
                a0 = mem64[stack + frame.fd]
                a1 = off
                if_arch x86
                    sys_trap sys.SYS_FTRUNCATE
                elseif_arch aarch64
                    sys_trap sys.SYS_FTRUNCATE
                end
                if res <s 0 then
                    goto .wrec_done
                end
                t0 = 1
                mem64[w + Wal.truncated_tail] = t0
            else
                t0 = 0
                mem64[w + Wal.truncated_tail] = t0
            end
            res = valid
        .wrec_done:
        end
        ret
    end

// wal_close(w: *Wal) -> 0 or -errno
wal_close:
    do
        let a0 @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
        assert_distinct a0, t0
        assert_distinct a0, t1
        if a0 == 0 then
            res = -sys.EINVAL
            ret
        end
        t0 = mem64[a0 + Wal.fd]
        if t0 <s 0 then
            res = 0
            ret
        end
        t1 = -1
        mem64[a0 + Wal.fd] = t1
        a0 = t0
        if_arch x86
            sys_trap sys.SYS_CLOSE
        elseif_arch aarch64
            sys_trap sys.SYS_CLOSE
        end
        ret
    end

end
