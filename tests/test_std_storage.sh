#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"

TMP="$(mktemp -d /tmp/opencode/test_std_storage.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (aapcs64 & sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/storage/wal.asm" as wal
import "std/storage/kkv.asm" as kkv
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on both aapcs64 and sysv_x64."

echo "=== 2. Build Full Dual-Arch Storage Test Fixture ==="
cat > "$TMP/test_storage.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/fs.asm" as osfs
import "std/hash/crc32c.hydro" as crc32c
import "std/compress/lz4.hydro" as lz4
import "std/ds/hashmap.hydro" as hm
import "std/storage/wal.asm" as wal
import "std/storage/kkv.asm" as kkv

org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit crc32c.rodata
emit crc32c.text
emit osfs.text
emit lz4.text
emit hm.text
emit wal.text
emit kkv.text

// ---- Test Helper Contracts ----
contract sys_exit
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.ret0, abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract mem_eq
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 0
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 1024
    noreturn
end

align 16
sys_exit:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit
    end

// mem_eq(a, b, len) -> 1 if equal, 0 else
mem_eq:
    do
        let a @ abi.arg0, b @ abi.arg1, len @ abi.arg2
        let idx @ abi.arg3, c1 @ abi.arg4, c2 @ abi.arg5
        let res @ abi.ret0
        idx = 0
        while idx <u len do
            c1 = mem8[a + idx]
            c2 = mem8[b + idx]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            idx += 1
        end
        res = 1
        ret
    end

align 16
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let p_db @ abi.s0, p_buf @ abi.s1, off0 @ abi.s2, off1 @ abi.s3, idx @ abi.s4, fd @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(hdr: u8[16]), align 16
            // ================================================================
            // PART A: Direct WAL Unit Tests (open, append, read_at,
            //         sync, -EINVAL/-ENOSPC/-EIO, recover, close)
            // ================================================================
            addr.near @p_db, g_wal
            a0 = p_db
            addr.near @a1, s_wal_path
            invoke wal.open
            if r0 ~= 0 then
                a0 = 1
                invoke fail_code
            end

            // Reject payload > 0x01000000 with -EINVAL
            a0 = p_db
            a1 = 1
            addr.near @a2, s_val_small
            movi @a3, 0x01000001
            invoke wal.append
            t0 = -sys.EINVAL
            if r0 ~= t0 then
                a0 = 2
                invoke fail_code
            end

            // Append record 0 at offset 0
            a0 = p_db
            a1 = 7
            addr.near @a2, s_val_small
            a3 = 9
            invoke wal.append
            if r0 ~= 0 then
                a0 = 3
                invoke fail_code
            end
            off0 = r0

            // Append record 1 at offset 25 (16 + 9)
            a0 = p_db
            a1 = 9
            addr.near @a2, s_val_old
            a3 = 6
            invoke wal.append
            if r0 ~= 25 then
                a0 = 4
                invoke fail_code
            end
            off1 = r0

            // Sync WAL
            a0 = p_db
            invoke wal.sync
            if r0 ~= 0 then
                a0 = 5
                invoke fail_code
            end

            // read_at with too-small dst_cap returns -ENOSPC
            a0 = p_db
            a1 = off0
            addr_stack @a2, frame.hdr
            addr.near @a3, g_read_buf
            a4 = 4
            invoke wal.read_at
            t0 = -sys.ENOSPC
            if r0 ~= t0 then
                a0 = 6
                invoke fail_code
            end

            // read_at valid record 0
            a0 = p_db
            a1 = off0
            addr_stack @a2, frame.hdr
            addr.near @a3, g_read_buf
            a4 = 256
            invoke wal.read_at
            if r0 ~= 9 then
                a0 = 7
                invoke fail_code
            end
            t0 = mem32[stack + frame.hdr + wal.WalRecHdr.flags]
            if t0 ~= 7 then
                a0 = 8
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, s_val_small
            a2 = 9
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 9
                invoke fail_code
            end

            // Append 11 bytes of corrupt tail directly to WAL fd, then recover
            a0 = mem64[p_db + wal.Wal.fd]
            addr.near @a1, s_corrupt_tail
            a2 = 11
            a3 = mem64[p_db + wal.Wal.write_off]
            invoke osfs.pwrite
            if r0 ~= 11 then
                a0 = 10
                invoke fail_code
            end

            a0 = p_db
            addr.near @a1, g_scratch
            a2 = 1024
            invoke wal.recover
            if r0 ~= 2 then
                a0 = 11
                invoke fail_code
            end
            t0 = mem64[p_db + wal.Wal.truncated_tail]
            if t0 ~= 1 then
                a0 = 12
                invoke fail_code
            end
            t0 = mem64[p_db + wal.Wal.write_off]
            // 16+9 + 16+6 = 47
            if t0 ~= 47 then
                a0 = 13
                invoke fail_code
            end

            // Also verify 4-arg wal.read_record on record 0 -> (9, 25)
            a0 = p_db
            a1 = off0
            addr.near @a2, g_read_buf
            a3 = 256
            invoke wal.read_record
            if r0 ~= 9 then
                a0 = 83
                invoke fail_code
            end
            if r1 ~= 25 then
                a0 = 84
                invoke fail_code
            end

            // Flip 1 byte in record 1's payload -> read_at must return -EIO
            a0 = mem64[p_db + wal.Wal.fd]
            addr.near @a1, s_bad_byte
            a2 = 1
            a3 = 42
            invoke osfs.pwrite
            a0 = p_db
            a1 = off1
            addr_stack @a2, frame.hdr
            addr.near @a3, g_read_buf
            a4 = 256
            invoke wal.read_at
            t0 = -sys.EIO
            if r0 ~= t0 then
                a0 = 14
                invoke fail_code
            end

            a0 = p_db
            invoke wal.close
            if r0 ~= 0 then
                a0 = 15
                invoke fail_code
            end

            // ================================================================
            // PART B: Build 2048-byte compressible pattern in g_big_val
            //         (64 repetitions of 32-byte phrase)
            // ================================================================
            addr.near @p_buf, g_big_val
            addr.near @a1, s_phrase32
            idx = 0
            while idx <u 2048 do
                t0 = idx
                t0 &= 31
                t1 = mem8[a1 + t0]
                mem8[p_buf + idx] = t1:32
                idx += 1
            end

            // ================================================================
            // PART C: KKV Full Lifecycle (open, LZ4 enable, put raw + LZ4 +
            //         empty, get, overwrite, del, sync, close)
            // ================================================================
            addr.near @p_db, g_kkv
            a0 = p_db
            addr.near @a1, s_kkv_path
            addr.near @a2, g_hm_entries
            a3 = 64
            addr.near @a4, g_scratch
            movi @a5, 8192
            invoke kkv.open
            if r0 ~= 0 then
                a0 = 20
                invoke fail_code
            end

            // Enable LZ4 compression
            a0 = p_db
            addr.near @a1, g_lz4_scratch
            invoke kkv.set_lz4_scratch

            // Put key 10 -> small raw "hello-kkv" (9B)
            a0 = p_db
            a1 = 10
            addr.near @a2, s_val_small
            a3 = 9
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 21
                invoke fail_code
            end
            off0 = mem64[p_db + kkv.Kkv.wal + wal.Wal.write_off]

            // Put key 20 -> 2048B compressible value (should LZ4-compress dramatically!)
            a0 = p_db
            a1 = 20
            addr.near @a2, g_big_val
            a3 = 2048
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 22
                invoke fail_code
            end
            off1 = mem64[p_db + kkv.Kkv.wal + wal.Wal.write_off]
            off1 -= off0
            // Verify real LZ4 compression: on-disk record (16B WAL hdr + 16B KV subhdr + compressed) < 256B!
            if off1 >=u 256 then
                a0 = 23
                invoke fail_code
            end

            // Put key 30 -> "old-v1" (6B, will be overwritten)
            a0 = p_db
            a1 = 30
            addr.near @a2, s_val_old
            a3 = 6
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 24
                invoke fail_code
            end

            // Put key 40 -> "to-be-deleted" (13B, will be deleted)
            a0 = p_db
            a1 = 40
            addr.near @a2, s_val_del
            a3 = 13
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 25
                invoke fail_code
            end

            // Put key 50 -> empty value (0B)
            a0 = p_db
            a1 = 50
            addr.near @a2, s_val_small
            a3 = 0
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 26
                invoke fail_code
            end

            // Verify get(10)
            a0 = p_db
            a1 = 10
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 27
                invoke fail_code
            end
            if r0 ~= 9 then
                a0 = 28
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, s_val_small
            a2 = 9
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 29
                invoke fail_code
            end

            // Verify get(20) decompresses 2048B byte-for-byte
            a0 = p_db
            a1 = 20
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 30
                invoke fail_code
            end
            if r0 ~= 2048 then
                a0 = 31
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, g_big_val
            a2 = 2048
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 32
                invoke fail_code
            end

            // Verify get(999) missing -> (0, 0)
            a0 = p_db
            a1 = 999
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 0 then
                a0 = 33
                invoke fail_code
            end

            // Verify get(20) with undersized dst_cap=100 -> (0, 0)
            a0 = p_db
            a1 = 20
            addr.near @a2, g_read_buf
            a3 = 100
            invoke kkv.get
            if r1 ~= 0 then
                a0 = 34
                invoke fail_code
            end

            // Overwrite key 30 -> "new-value-v2-updated" (20B)
            a0 = p_db
            a1 = 30
            addr.near @a2, s_val_new
            a3 = 20
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 35
                invoke fail_code
            end

            // Delete key 40
            a0 = p_db
            a1 = 40
            invoke kkv.remove
            if r0 ~= 0 then
                a0 = 36
                invoke fail_code
            end

            // Verify key 40 deleted and live_count == 4
            a0 = p_db
            a1 = 40
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 0 then
                a0 = 37
                invoke fail_code
            end
            t0 = mem64[p_db + kkv.Kkv.live_count]
            if t0 ~= 4 then
                a0 = 38
                invoke fail_code
            end

            // Sync and close
            a0 = p_db
            invoke kkv.sync
            if r0 ~= 0 then
                a0 = 39
                invoke fail_code
            end
            a0 = p_db
            invoke kkv.close
            if r0 ~= 0 then
                a0 = 40
                invoke fail_code
            end

            // ================================================================
            // PART D: Simulated Crash / Torn-Tail Corruption & Recovery
            // ================================================================
            // Open test.kkv directly and append 23 bytes of torn-tail garbage
            a0 = sys.AT_FDCWD
            addr.near @a1, s_kkv_path
            a2 = sys.O_RDWR
            if_arch x86
                xor r10d, r10d
                sys_trap sys.SYS_OPENAT
            elseif_arch aarch64
                mov @a3, 0
                sys_trap sys.SYS_OPENAT
            end
            if r0 <s 0 then
                a0 = 41
                invoke fail_code
            end
            fd = r0

            a0 = fd
            a1 = 0
            a2 = osfs.SEEK_END
            invoke osfs.seek
            if r0 <=s 0 then
                a0 = 42
                invoke fail_code
            end
            off0 = r0                         // valid file size before corruption

            a0 = fd
            addr.near @a1, s_corrupt_tail
            a2 = 23
            a3 = off0
            invoke osfs.pwrite
            if r0 ~= 23 then
                a0 = 43
                invoke fail_code
            end

            a0 = fd
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // Reopen with open -> must recover, truncate torn tail, replay 7 valid records
            a0 = p_db
            addr.near @a1, s_kkv_path
            addr.near @a2, g_hm_entries
            a3 = 64
            addr.near @a4, g_scratch
            movi @a5, 8192
            invoke kkv.open
            if r0 ~= 7 then
                a0 = 44
                invoke fail_code
            end
            t0 = mem64[p_db + kkv.Kkv.wal + wal.Wal.truncated_tail]
            if t0 ~= 1 then
                a0 = 45
                invoke fail_code
            end
            t0 = mem64[p_db + kkv.Kkv.wal + wal.Wal.write_off]
            if t0 ~= off0 then
                a0 = 46
                invoke fail_code
            end
            t0 = mem64[p_db + kkv.Kkv.live_count]
            if t0 ~= 4 then
                a0 = 47
                invoke fail_code
            end

            // Verify all keys after crash recovery:
            // Key 10 intact
            a0 = p_db
            a1 = 10
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 48
                invoke fail_code
            end
            if r0 ~= 9 then
                a0 = 49
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, s_val_small
            a2 = 9
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 50
                invoke fail_code
            end

            // Key 20 (LZ4 2048B) intact
            a0 = p_db
            a1 = 20
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 51
                invoke fail_code
            end
            if r0 ~= 2048 then
                a0 = 52
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, g_big_val
            a2 = 2048
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 53
                invoke fail_code
            end

            // Key 30 has latest overwritten value
            a0 = p_db
            a1 = 30
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 54
                invoke fail_code
            end
            if r0 ~= 20 then
                a0 = 55
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, s_val_new
            a2 = 20
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 56
                invoke fail_code
            end

            // Key 40 stays deleted
            a0 = p_db
            a1 = 40
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 0 then
                a0 = 57
                invoke fail_code
            end

            // Key 50 empty (0B) intact
            a0 = p_db
            a1 = 50
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 58
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 59
                invoke fail_code
            end

            // ================================================================
            // PART E: Compaction Test (many overwrites -> compact ->
            //         verify dramatic WAL shrink + reopen byte-for-byte check)
            // ================================================================
            // Overwrite key 30 25 times with 256B incompressible-ish / raw values (lz4_scratch = 0)
            addr.near @p_buf, g_junk_val
            idx = 0
            while idx <u 256 do
                t0 = idx
                t0 *= idx
                t0 += 17
                mem8[p_buf + idx] = t0:32
                idx += 1
            end

            idx = 0
            while idx <u 25 do
                a0 = p_db
                a1 = 30
                addr.near @a2, g_junk_val
                a3 = 256
                invoke kkv.put
                if r0 ~= 0 then
                    a0 = 60
                    invoke fail_code
                end
                idx += 1
            end

            // Final overwrite of key 30 back to s_val_new (20B)
            a0 = p_db
            a1 = 30
            addr.near @a2, s_val_new
            a3 = 20
            invoke kkv.put
            if r0 ~= 0 then
                a0 = 61
                invoke fail_code
            end

            // Record WAL size before compaction (should be > 7000 bytes)
            off0 = mem64[p_db + kkv.Kkv.wal + wal.Wal.write_off]
            movi @t0, 6000
            if off0 <u t0 then
                a0 = 62
                invoke fail_code
            end

            // Re-enable LZ4 scratch before compacting to verify compact preserves it
            a0 = p_db
            addr.near @a1, g_lz4_scratch
            invoke kkv.set_lz4_scratch

            // Compact!
            a0 = p_db
            addr.near @a1, s_kkv_tmp
            addr.near @a2, s_kkv_path
            invoke kkv.compact
            if r0 ~= 4 then
                a0 = 63
                invoke fail_code
            end

            // Verify lz4_scratch preserved across compaction
            t0 = mem64[p_db + kkv.Kkv.lz4_scratch]
            addr.near @t1, g_lz4_scratch
            if t0 ~= t1 then
                a0 = 64
                invoke fail_code
            end

            // Verify WAL file shrunk dramatically (< 512 bytes vs > 6000 bytes before!)
            off1 = mem64[p_db + kkv.Kkv.wal + wal.Wal.write_off]
            if off1 >=u 512 then
                a0 = 65
                invoke fail_code
            end

            // Close and reopen after compaction
            a0 = p_db
            invoke kkv.close
            if r0 ~= 0 then
                a0 = 66
                invoke fail_code
            end

            a0 = p_db
            addr.near @a1, s_kkv_path
            addr.near @a2, g_hm_entries
            a3 = 64
            addr.near @a4, g_scratch
            movi @a5, 8192
            invoke kkv.open
            if r0 ~= 4 then
                a0 = 67
                invoke fail_code
            end
            t0 = mem64[p_db + kkv.Kkv.wal + wal.Wal.truncated_tail]
            if t0 ~= 0 then
                a0 = 68
                invoke fail_code
            end
            t0 = mem64[p_db + kkv.Kkv.live_count]
            if t0 ~= 4 then
                a0 = 69
                invoke fail_code
            end

            // Verify all 4 live keys byte-for-byte after reopen
            a0 = p_db
            a1 = 10
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 70
                invoke fail_code
            end
            if r0 ~= 9 then
                a0 = 71
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, s_val_small
            a2 = 9
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 72
                invoke fail_code
            end

            a0 = p_db
            a1 = 20
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 73
                invoke fail_code
            end
            if r0 ~= 2048 then
                a0 = 74
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, g_big_val
            a2 = 2048
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 75
                invoke fail_code
            end

            a0 = p_db
            a1 = 30
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 76
                invoke fail_code
            end
            if r0 ~= 20 then
                a0 = 77
                invoke fail_code
            end
            addr.near @a0, g_read_buf
            addr.near @a1, s_val_new
            a2 = 20
            invoke mem_eq
            if r0 ~= 1 then
                a0 = 78
                invoke fail_code
            end

            a0 = p_db
            a1 = 40
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 0 then
                a0 = 79
                invoke fail_code
            end

            a0 = p_db
            a1 = 50
            addr.near @a2, g_read_buf
            a3 = 4096
            invoke kkv.get
            if r1 ~= 1 then
                a0 = 80
                invoke fail_code
            end
            if r0 ~= 0 then
                a0 = 81
                invoke fail_code
            end

            a0 = p_db
            invoke kkv.close
            if r0 ~= 0 then
                a0 = 82
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

// ---- Read-only test strings ----
s_wal_path:     byte "unit.wal", 0
s_kkv_path:     byte "test.kkv", 0
s_kkv_tmp:      byte "test.kkv.tmp", 0
s_val_small:    byte "hello-kkv"
s_val_old:      byte "old-v1"
s_val_del:      byte "to-be-deleted"
s_val_new:      byte "new-value-v2-updated"
s_phrase32:     byte "SAPPHIRE-KKV-LZ4-PAYLOAD-12345678!"
s_bad_byte:     byte 0xFF
// 23 bytes starting with valid WAL1 magic + bogus length & CRC (simulates torn/corrupt tail)
s_corrupt_tail: byte 0x57, 0x41, 0x4C, 0x31, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07

align 0x1000
text_end:

rw_start:
    qword 0
file_end:

region bss, nobits, align=16
g_wal:         reserve u8[wal.Wal.SIZE]
g_kkv:         reserve u8[kkv.Kkv.SIZE]
g_hm_entries:  reserve u8[64 * hm.HmEntry.SIZE]
g_lz4_scratch: reserve u8[lz4.LZ4_SCRATCH_BYTES]
g_scratch:     reserve u8[8192]
g_big_val:     reserve u8[2048]
g_junk_val:    reserve u8[256]
g_read_buf:    reserve u8[4096]
end
emit bss
mem_end:
EOF

echo "=== 3. Multi-Target Contract Check (sysv_x64,aapcs64) ==="
set +e
CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/test_storage.asm" 2>&1)
CHECK_RC=$?
set -e
printf '%s\n' "$CHECK_OUT"
if [ "$CHECK_RC" -ne 0 ]; then
    echo "FAIL: sapphire check exited with status $CHECK_RC"
    exit 1
fi
for target in sysv_x64 aapcs64; do
    summary=$(printf '%s\n' "$CHECK_OUT" | awk -v t="# target: $target" '
        $0 == t { in_t = 1; next }
        /^# target: / { in_t = 0 }
        in_t && /^# check summary:/ { print }
    ')
    if [ -z "$summary" ]; then
        echo "FAIL: missing check summary for $target"
        exit 1
    fi
    if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
        echo "FAIL: unexpected check summary for $target: $summary"
        exit 1
    fi
done
echo "PASS: sapphire check --target sysv_x64,aapcs64 --contracts -> 0 violated, 0 unproven, 0 findings on BOTH targets."

echo "=== 4. Build Freestanding W^X ELF64 Binaries (aapcs64 & sysv_x64) ==="
"$KY" build --target aapcs64 "$TMP/test_storage.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 "$TMP/test_storage.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

echo "=== 5. Execute Natively (aapcs64) ==="
mkdir -p "$TMP/run_a64"
(cd "$TMP/run_a64" && run_a64 "$TMP/test_a64")
echo "PASS: Native aapcs64 execution succeeded (exit 0)."

echo "=== 6. Execute via qemu-x86_64 (sysv_x64) ==="
mkdir -p "$TMP/run_x64"
(cd "$TMP/run_x64" && run_x64 "$TMP/test_x64")
echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."

echo "=== ALL STORAGE (WAL + KKV) TESTS PASSED ==="
