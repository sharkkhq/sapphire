#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_std_thread_linux.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/thread_linux.asm" as thr
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64."

echo "=== 2. Multi-Target Contract Verification ==="
cat > "$TMP/check_thr.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/thread_linux.asm" as thr

if_arch x86
    bits 64
end
org 0x400000

emit atom.text
emit sync.text
emit thr.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/check_thr.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: kyogre check had VIOLATED or UNPROVEN"
    exit 1
fi
SUMMARY_OK=$(printf '%s\n' "$OUT" | grep -c '47 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$SUMMARY_OK" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 47 proven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: kyogre check (sysv_x64+aapcs64) -> 47/47 PROVEN, 0 VIOLATED, 0 UNPROVEN, 0 findings."

echo "=== 3. Build Dual-Arch Multi-Threaded W^X ELF64 Test Fixture ==="
cat > "$TMP/test_thread.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/thread_linux.asm" as thr

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit atom.text
emit sync.text
emit thr.text

contract sys_exit_group
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract fail_code
    inputs    abi.arg0
    outputs   none
    clobbers  abi.syscall_clobbers, flags
    stack_max 0
    noreturn
end

contract sleep_5ms
    inputs    none
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.syscall_clobbers, flags
    stack_max 32
    stack_net 0
end

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

align 4
sys_exit_group:
    do
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

fail_code:
    do
        tail_invoke sys_exit_group
    end

sleep_5ms:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0
        frame locals(ts: u8[16]), align 16
            t0 = 0
            mem64[stack + frame.ts + 0] = t0
            movi @t0, 5000000               // 5ms in ns
            mem64[stack + frame.ts + 8] = t0
            addr_stack @a0, frame.ts
            a1 = 0
            if_arch x86
                sys_trap sys.SYS_NANOSLEEP
            elseif_arch aarch64
                sys_trap sys.SYS_NANOSLEEP
            end
        end
        ret
    end

// ---- Worker 1: Alignment proof + thread_self() + 5ms sleep (forces parent to park in thread_join) ----
align 16
worker_align_sleep:
    do
        let a0 @ abi.arg0
        let r0 @ abi.ret0
        let s_out @ abi.s0
        frame save abi.lr, abi.s0, locals(vec: u8[32]), align 16
            s_out = a0
            // Prove strict 16-byte stack alignment via aligned vector store!
            if_arch x86
                pxor xmm0, xmm0
                movaps [rsp], xmm0
            elseif_arch aarch64
                stp q0, q1, [sp]
            end
            invoke sleep_5ms
            invoke thr.thread_self
            mem64[s_out] = r0
        end
        ret
    end

// ---- Worker 2: Fast-exit worker (immediately writes magic + returns) ----
align 16
worker_fast:
    do
        let a0 @ abi.arg0
        let t0 @ abi.t0
        t0 = 1
        mem64[a0] = t0
        ret
    end

// ---- Worker 3: Condvar broadcast waiter ----
align 16
worker_cond_wait:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0
        frame save abi.lr, align 16
            addr.near @a0, rw_cv_mtx
            invoke sync.mutex_lock

            addr.near @t0, rw_cv_ready
            a0 = mem64[t0]
            a0 += 1
            mem64[t0] = a0

            addr.near @t0, rw_cv_go
            a0 = mem64[t0]
            while a0 == 0 do
                addr.near @a0, rw_cv
                addr.near @a1, rw_cv_mtx
                invoke thr.cond_wait
                addr.near @t0, rw_cv_go
                a0 = mem64[t0]
            end

            addr.near @t0, rw_cv_woken
            a0 = mem64[t0]
            a0 += 1
            mem64[t0] = a0

            addr.near @a0, rw_cv_mtx
            invoke sync.mutex_unlock
        end
        ret
    end

// ---- Worker 4: Reusable 4-thread Barrier stress (arg0 = slot index 1..3) ----
align 16
worker_barrier:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let idx_s @ abi.s0, ep_s @ abi.s1, base_s @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            idx_s = a0
            ep_s = 0
            while ep_s <u 32 do
                // Write (ep_s + 1) to our slot
                addr.near @base_s, rw_bar_slots
                t0 = idx_s
                t0 <<= 3
                t1 = ep_s
                t1 += 1
                mem64[base_s + t0] = t1

                // Phase 1 barrier
                addr.near @a0, rw_bar
                invoke thr.barrier_wait
                if r0 ~= 0 then
                    addr.near @a0, rw_bar_leaders
                    t0 = ep_s
                    t0 <<= 2
                    a0 += t0
                    a1 = 1
                    invoke atom.atomic_fetch_add_u32
                end

                // Verify ALL 4 slots equal (ep_s + 1) (all-to-all visibility!)
                t1 = ep_s
                t1 += 1
                t0 = mem64[base_s + 0]
                if t0 ~= t1 then
                    a0 = 70
                    invoke fail_code
                end
                t0 = mem64[base_s + 8]
                if t0 ~= t1 then
                    a0 = 71
                    invoke fail_code
                end
                t0 = mem64[base_s + 16]
                if t0 ~= t1 then
                    a0 = 72
                    invoke fail_code
                end
                t0 = mem64[base_s + 24]
                if t0 ~= t1 then
                    a0 = 73
                    invoke fail_code
                end

                // Phase 2 barrier before next epoch overwrites slots
                addr.near @a0, rw_bar
                invoke thr.barrier_wait
                ep_s += 1
            end
        end
        ret
    end

// ---- Worker 5: RwLock writer (200 iterations, increments val_a then val_b under wlock) ----
align 16
worker_rw_writer:
    do
        let a0 @ abi.arg0
        let t0 @ abi.t0, t1 @ abi.t1
        let it_s @ abi.s0, sp_s @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            it_s = 0
            while it_s <u 200 do
                addr.near @a0, rw_rwl
                invoke thr.rwlock_wlock

                addr.near @t0, rw_rw_a
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1

                // Short spin between updates to expose any reader/writer race immediately
                sp_s = 0
                while sp_s <u 16 do
                    invoke atom.cpu_relax
                    sp_s += 1
                end

                addr.near @t0, rw_rw_b
                t1 = mem64[t0]
                t1 += 1
                mem64[t0] = t1

                // Assert invariant val_a == val_b under wlock
                addr.near @t0, rw_rw_a
                t0 = mem64[t0]
                if t0 ~= t1 then
                    a0 = 80
                    invoke fail_code
                end

                addr.near @a0, rw_rwl
                invoke thr.rwlock_wunlock
                it_s += 1
            end
        end
        ret
    end

// ---- Worker 6: RwLock reader (200 iterations, verifies val_a == val_b under rlock) ----
align 16
worker_rw_reader:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let t0 @ abi.t0, t1 @ abi.t1
        let it_s @ abi.s0

        frame save abi.lr, abi.s0, align 16
            it_s = 0
            while it_s <u 200 do
                addr.near @a0, rw_rwl
                invoke thr.rwlock_rlock

                addr.near @t0, rw_rw_a
                t0 = mem64[t0]
                addr.near @t1, rw_rw_b
                t1 = mem64[t1]
                if t0 ~= t1 then
                    a0 = 81
                    invoke fail_code
                end

                addr.near @a0, rw_rw_reads
                a1 = 1
                invoke atom.atomic_fetch_add_u32

                addr.near @a0, rw_rwl
                invoke thr.rwlock_runlock
                it_s += 1
            end
        end
        ret
    end

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

        // ====================================================================
        // PART A: thread_spawn validation, stack alignment, delayed & MAP_SHARED join
        // ====================================================================

        // A1: Reject invalid args -> -EINVAL
        a0 = 0
        a1 = 0
        addr.near @a2, rw_stk0_top
        addr.near @a3, rw_ctid0
        invoke thr.thread_spawn
        movi @t0, -sys.EINVAL
        if r0 ~= t0 then
            a0 = 1
            invoke fail_code
        end

        addr.near @a0, worker_fast
        a1 = 0
        a2 = 16                         // < 32
        addr.near @a3, rw_ctid0
        invoke thr.thread_spawn
        movi @t0, -sys.EINVAL
        if r0 ~= t0 then
            a0 = 2
            invoke fail_code
        end

        addr.near @a0, worker_fast
        a1 = 0
        addr.near @a2, rw_stk0_top
        addr.near @a3, rw_ctid0
        a3 += 1                         // misaligned ctid
        invoke thr.thread_spawn
        movi @t0, -sys.EINVAL
        if r0 ~= t0 then
            a0 = 3
            invoke fail_code
        end

        // A2: Spawn delayed worker on private BSS ctid (forces parent to park in FUTEX_WAIT)
        invoke thr.thread_self
        sv0 = r0                        // main_tid

        addr.near @a0, worker_align_sleep
        addr.near @a1, rw_w1_tid
        addr.near @a2, rw_stk0_top
        addr.near @a3, rw_ctid0
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 4
            invoke fail_code
        end
        sv1 = r0                        // child_tid

        addr.near @a0, rw_ctid0
        invoke thr.thread_join
        if r0 ~= 0 then
            a0 = 5
            invoke fail_code
        end

        addr.near @t0, rw_w1_tid
        t0 = mem64[t0]
        if t0 ~= sv1 then
            a0 = 6
            invoke fail_code
        end
        if t0 == sv0 then
            a0 = 7
            invoke fail_code
        end

        // A3: Spawn delayed worker with ctid on a MAP_SHARED page (proves non-private FUTEX_WAIT!)
        a0 = 0
        movi @a1, 4096
        a2 = sys.PROT_READ | sys.PROT_WRITE
        a4 = -1
        a5 = 0
        if_arch x86
            mov r10d, sys.MAP_SHARED | sys.MAP_ANONYMOUS
            sys_trap sys.SYS_MMAP
        elseif_arch aarch64
            mov @a3, sys.MAP_SHARED | sys.MAP_ANONYMOUS
            sys_trap sys.SYS_MMAP
        end
        movi @t0, -4095
        if r0 >=u t0 then
            a0 = 8
            invoke fail_code
        end
        sv2 = r0                        // shared_ctid page

        addr.near @a0, worker_align_sleep
        addr.near @a1, rw_w1_tid
        addr.near @a2, rw_stk0_top
        a3 = sv2
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 9
            invoke fail_code
        end
        sv1 = r0

        a0 = sv2
        invoke thr.thread_join
        if r0 ~= 0 then
            a0 = 10
            invoke fail_code
        end
        addr.near @t0, rw_w1_tid
        t0 = mem64[t0]
        if t0 ~= sv1 then
            a0 = 11
            invoke fail_code
        end

        // Unmap shared page
        a0 = sv2
        movi @a1, 4096
        if_arch x86
            sys_trap sys.SYS_MUNMAP
        elseif_arch aarch64
            sys_trap sys.SYS_MUNMAP
        end

        // A4: Tight 8-iteration fast-exit spawn/join loop
        sv0 = 0
        while sv0 <u 8 do
            addr.near @t0, rw_fast_flag
            t1 = 0
            mem64[t0] = t1

            addr.near @a0, worker_fast
            addr.near @a1, rw_fast_flag
            addr.near @a2, rw_stk0_top
            addr.near @a3, rw_ctid0
            invoke thr.thread_spawn
            if r0 <=s 0 then
                a0 = 12
                invoke fail_code
            end
            addr.near @a0, rw_ctid0
            invoke thr.thread_join
            if r0 ~= 0 then
                a0 = 13
                invoke fail_code
            end
            addr.near @t0, rw_fast_flag
            t0 = mem64[t0]
            if t0 ~= 1 then
                a0 = 14
                invoke fail_code
            end
            sv0 += 1
        end

        // ====================================================================
        // PART B: Condvar Broadcast (4 threads)
        // ====================================================================
        addr.near @a0, rw_cv_mtx
        invoke sync.mutex_init
        addr.near @a0, rw_cv
        invoke thr.cond_init

        addr.near @a0, worker_cond_wait
        a1 = 0
        addr.near @a2, rw_stk0_top
        addr.near @a3, rw_ctid0
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 20
            invoke fail_code
        end
        addr.near @a0, worker_cond_wait
        a1 = 0
        addr.near @a2, rw_stk1_top
        addr.near @a3, rw_ctid1
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 21
            invoke fail_code
        end
        addr.near @a0, worker_cond_wait
        a1 = 0
        addr.near @a2, rw_stk2_top
        addr.near @a3, rw_ctid2
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 22
            invoke fail_code
        end
        addr.near @a0, worker_cond_wait
        a1 = 0
        addr.near @a2, rw_stk3_top
        addr.near @a3, rw_ctid3
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 23
            invoke fail_code
        end

        // Wait until all 4 workers are queued on cond_wait
        sv0 = 0
        while sv0 <u 4 do
            addr.near @a0, rw_cv_mtx
            invoke sync.mutex_lock
            addr.near @t0, rw_cv_ready
            sv0 = mem64[t0]
            addr.near @a0, rw_cv_mtx
            invoke sync.mutex_unlock
            if sv0 <u 4 then
                invoke atom.cpu_relax
            end
        end

        addr.near @a0, rw_cv_mtx
        invoke sync.mutex_lock
        addr.near @t0, rw_cv_go
        t1 = 1
        mem64[t0] = t1
        addr.near @a0, rw_cv
        invoke thr.cond_broadcast
        addr.near @a0, rw_cv_mtx
        invoke sync.mutex_unlock

        addr.near @a0, rw_ctid0
        invoke thr.thread_join
        addr.near @a0, rw_ctid1
        invoke thr.thread_join
        addr.near @a0, rw_ctid2
        invoke thr.thread_join
        addr.near @a0, rw_ctid3
        invoke thr.thread_join

        addr.near @t0, rw_cv_woken
        t0 = mem64[t0]
        if t0 ~= 4 then
            a0 = 24
            invoke fail_code
        end

        // ====================================================================
        // PART C: Reusable Barrier (4 threads x 32 epochs)
        // ====================================================================
        addr.near @a0, rw_bar
        a1 = 0
        invoke thr.barrier_init
        movi @t0, -sys.EINVAL
        if r0 ~= t0 then
            a0 = 30
            invoke fail_code
        end

        addr.near @a0, rw_bar
        a1 = 4
        invoke thr.barrier_init
        if r0 ~= 0 then
            a0 = 31
            invoke fail_code
        end

        addr.near @a0, worker_barrier
        a1 = 1
        addr.near @a2, rw_stk0_top
        addr.near @a3, rw_ctid0
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 32
            invoke fail_code
        end
        addr.near @a0, worker_barrier
        a1 = 2
        addr.near @a2, rw_stk1_top
        addr.near @a3, rw_ctid1
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 33
            invoke fail_code
        end
        addr.near @a0, worker_barrier
        a1 = 3
        addr.near @a2, rw_stk2_top
        addr.near @a3, rw_ctid2
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 34
            invoke fail_code
        end

        // Main thread participates as slot 0 across 32 epochs
        sv0 = 0
        addr.near @sv1, rw_bar_slots
        while sv0 <u 32 do
            t1 = sv0
            t1 += 1
            mem64[sv1 + 0] = t1

            addr.near @a0, rw_bar
            invoke thr.barrier_wait
            if r0 ~= 0 then
                addr.near @a0, rw_bar_leaders
                t0 = sv0
                t0 <<= 2
                a0 += t0
                a1 = 1
                invoke atom.atomic_fetch_add_u32
            end

            t1 = sv0
            t1 += 1
            t0 = mem64[sv1 + 8]
            if t0 ~= t1 then
                a0 = 35
                invoke fail_code
            end
            t0 = mem64[sv1 + 16]
            if t0 ~= t1 then
                a0 = 36
                invoke fail_code
            end
            t0 = mem64[sv1 + 24]
            if t0 ~= t1 then
                a0 = 37
                invoke fail_code
            end

            addr.near @a0, rw_bar
            invoke thr.barrier_wait
            sv0 += 1
        end

        addr.near @a0, rw_ctid0
        invoke thr.thread_join
        addr.near @a0, rw_ctid1
        invoke thr.thread_join
        addr.near @a0, rw_ctid2
        invoke thr.thread_join

        // Every epoch 0..31 MUST have had exactly 1 leader!
        addr.near @sv1, rw_bar_leaders
        sv0 = 0
        while sv0 <u 32 do
            t0 = sv0
            t0 <<= 2
            t1:32 = mem32[sv1 + t0]
            if t1 ~= 1 then
                a0 = 38
                invoke fail_code
            end
            sv0 += 1
        end

        // ====================================================================
        // PART D: Writer-Preferring RwLock (try_* + 2 writers & 2 readers stress)
        // ====================================================================
        addr.near @a0, rw_rwl
        invoke thr.rwlock_init

        addr.near @a0, rw_rwl
        invoke thr.rwlock_try_rlock
        if r0 ~= 1 then
            a0 = 40
            invoke fail_code
        end
        addr.near @a0, rw_rwl
        invoke thr.rwlock_try_rlock
        if r0 ~= 1 then
            a0 = 41
            invoke fail_code
        end
        addr.near @a0, rw_rwl
        invoke thr.rwlock_try_wlock
        if r0 ~= 0 then
            a0 = 42
            invoke fail_code
        end
        addr.near @a0, rw_rwl
        invoke thr.rwlock_runlock
        addr.near @a0, rw_rwl
        invoke thr.rwlock_runlock

        addr.near @a0, rw_rwl
        invoke thr.rwlock_try_wlock
        if r0 ~= 1 then
            a0 = 43
            invoke fail_code
        end
        addr.near @a0, rw_rwl
        invoke thr.rwlock_try_rlock
        if r0 ~= 0 then
            a0 = 44
            invoke fail_code
        end
        addr.near @a0, rw_rwl
        invoke thr.rwlock_try_wlock
        if r0 ~= 0 then
            a0 = 45
            invoke fail_code
        end
        addr.near @a0, rw_rwl
        invoke thr.rwlock_wunlock

        // Spawn 2 writers + 2 readers (200 iterations each)
        addr.near @a0, worker_rw_writer
        a1 = 0
        addr.near @a2, rw_stk0_top
        addr.near @a3, rw_ctid0
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 46
            invoke fail_code
        end
        addr.near @a0, worker_rw_writer
        a1 = 0
        addr.near @a2, rw_stk1_top
        addr.near @a3, rw_ctid1
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 47
            invoke fail_code
        end
        addr.near @a0, worker_rw_reader
        a1 = 0
        addr.near @a2, rw_stk2_top
        addr.near @a3, rw_ctid2
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 48
            invoke fail_code
        end
        addr.near @a0, worker_rw_reader
        a1 = 0
        addr.near @a2, rw_stk3_top
        addr.near @a3, rw_ctid3
        invoke thr.thread_spawn
        if r0 <=s 0 then
            a0 = 49
            invoke fail_code
        end

        addr.near @a0, rw_ctid0
        invoke thr.thread_join
        addr.near @a0, rw_ctid1
        invoke thr.thread_join
        addr.near @a0, rw_ctid2
        invoke thr.thread_join
        addr.near @a0, rw_ctid3
        invoke thr.thread_join

        addr.near @t0, rw_rw_a
        t0 = mem64[t0]
        if t0 ~= 400 then
            a0 = 50
            invoke fail_code
        end
        addr.near @t0, rw_rw_b
        t0 = mem64[t0]
        if t0 ~= 400 then
            a0 = 51
            invoke fail_code
        end
        addr.near @t0, rw_rw_reads
        t0:32 = mem32[t0]
        if t0 ~= 400 then
            a0 = 52
            invoke fail_code
        end

        // All multi-threaded checks passed!
        a0 = 0
        invoke sys_exit_group
    end

align 0x1000
text_end:
rw_start:
align 8
rw_ctid0:       fill 8, 0
rw_ctid1:       fill 8, 0
rw_ctid2:       fill 8, 0
rw_ctid3:       fill 8, 0
rw_w1_tid:      fill 8, 0
rw_fast_flag:   fill 8, 0

align 8
rw_cv_mtx:      fill 8, 0
rw_cv:          fill 8, 0
rw_cv_ready:    fill 8, 0
rw_cv_go:       fill 8, 0
rw_cv_woken:    fill 8, 0

align 8
rw_bar:         fill 16, 0
rw_bar_slots:   fill 32, 0
rw_bar_leaders: fill 128, 0

align 8
rw_rwl:         fill 16, 0
rw_rw_a:        fill 8, 0
rw_rw_b:        fill 8, 0
rw_rw_reads:    fill 8, 0

file_end:
align 16
rw_stk0_bot:    fill 16384, 0
rw_stk0_top:
rw_stk1_bot:    fill 16384, 0
rw_stk1_top:
rw_stk2_bot:    fill 16384, 0
rw_stk2_top:
rw_stk3_bot:    fill 16384, 0
rw_stk3_top:
mem_end:
EOF

"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_thread.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_thread.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

RAN_ANY=0
if [ "$HOST_ARCH" = "x86_64" ]; then
    echo "=== 4. Execute Natively (sysv_x64, real multi-threaded Linux kernel) ==="
    timeout 15 "$TMP/test_x64"
    echo "PASS: Native sysv_x64 multi-threaded execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        echo "=== 5. Execute via $QEMU_A64 (aapcs64) ==="
        timeout 30 "$QEMU_A64" "$TMP/test_a64"
        echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
    else
        echo "INFO: qemu-aarch64 not installed; aapcs64 verified via dual-arch build + contract proofs."
    fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    echo "=== 4. Execute Natively (aapcs64, real multi-threaded Linux kernel) ==="
    timeout 15 "$TMP/test_a64"
    echo "PASS: Native aapcs64 multi-threaded execution succeeded (exit 0)."
    RAN_ANY=1

    QEMU_X64="$(command -v qemu-x86_64 || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$QEMU_X64" ]; then
        echo "=== 5. Execute via $QEMU_X64 (sysv_x64) ==="
        timeout 30 "$QEMU_X64" "$TMP/test_x64"
        echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
    fi
fi

if [ "$RAN_ANY" -eq 0 ]; then
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi

echo "=== ALL STD/OS/THREAD_LINUX TESTS PASSED ==="
