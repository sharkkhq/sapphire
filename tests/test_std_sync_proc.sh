#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/kyogre"
QEMU_X64="$(command -v qemu-x86_64 || echo /usr/local/bin/qemu-x86_64)"
QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"

TMP="$(mktemp -d /tmp/opencode/test_std_sync_proc.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee & Layer 1 Freestanding Check ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/linux_proc.asm" as proc
EOF

for target in aapcs64 sysv_x64; do
    "$KY" build --target "$target" -I "$ROOT" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done

# Layer 1 freestanding check on std/atomic.asm: zero imports, zero svc/syscall/sys_trap
if grep -qE '^\s*import\b' "$ROOT/std/atomic.asm"; then
    echo "FAIL: std/atomic.asm must have 0 imports (Layer 1 freestanding)"
    exit 1
fi
if grep -qE '\b(svc|syscall|sys_trap)\b' "$ROOT/std/atomic.asm"; then
    echo "FAIL: std/atomic.asm must have 0 svc/syscall/sys_trap instructions"
    exit 1
fi
echo "PASS: Import-only emits 0 bytes on aapcs64 & sysv_x64; std/atomic.asm is Layer 1 freestanding."

echo "=== 2. Build Host-Arch Child Helpers & Full Dual-Arch Test Fixture ==="
case "$(uname -m)" in
    aarch64|arm64) HOST_TARGET="aapcs64" ;;
    x86_64|amd64)  HOST_TARGET="sysv_x64" ;;
    *) echo "FAIL: unsupported host arch $(uname -m)"; exit 1 ;;
esac

cat > "$TMP/child_helper.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 4
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        a0 = sys.STDOUT
        addr.near @a1, msg_out
        a2 = 10
        if_arch x86
            sys_trap sys.SYS_WRITE
        elseif_arch aarch64
            sys_trap sys.SYS_WRITE
        end

        a0 = sys.STDERR
        addr.near @a1, msg_err
        a2 = 13
        if_arch x86
            sys_trap sys.SYS_WRITE
        elseif_arch aarch64
            sys_trap sys.SYS_WRITE
        end

        a0 = 42
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

msg_out:
    byte "STDOUT_OK", 10
msg_err:
    byte "STDERR_NOISE", 10
align 0x1000
text_end:
rw_start:
file_end:
mem_end:
EOF

cat > "$TMP/child_big.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 4
_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let chunks @ abi.s0, off @ abi.s1, base @ abi.s2, limit @ abi.s3

        chunks = 20
        movi @limit, 4096
        addr.near @base, big_buf
        while chunks >u 0 do
            off = 0
            while off <u limit do
                a0 = sys.STDOUT
                a1 = base
                a1 += off
                a2 = limit
                a2 -= off
                if_arch x86
                    sys_trap sys.SYS_WRITE
                elseif_arch aarch64
                    sys_trap sys.SYS_WRITE
                end
                if res >s 0 then
                    off += res
                else
                    a0 = 99
                    if_arch x86
                        sys_trap sys.SYS_EXIT_GROUP
                    elseif_arch aarch64
                        sys_trap sys.SYS_EXIT_GROUP
                    end
                end
            end
            chunks -= 1
        end

        a0 = 7
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

big_buf:
    fill 4096, 65
align 0x1000
text_end:
rw_start:
file_end:
mem_end:
EOF

"$KY" build --target "$HOST_TARGET" -I "$ROOT" "$TMP/child_helper.asm" -o "$TMP/child_helper"
"$KY" build --target "$HOST_TARGET" -I "$ROOT" "$TMP/child_big.asm" -o "$TMP/child_big"
chmod +x "$TMP/child_helper" "$TMP/child_big"

cat > "$TMP/test_sync_proc.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/atomic.asm" as atom
import "std/os/sync_linux.asm" as sync
import "std/os/linux_proc.asm" as proc
import "std/os/epoll_linux.asm" as ep

if_arch x86
    bits 64
end
org 0x400000

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit atom.text
emit sync.text
emit proc.text
emit ep.text

contract sys_exit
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

contract _start
    inputs    none
    outputs   none
    clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
    stack_max 512
    noreturn
end

align 4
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

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let res @ abi.ret0, ok @ abi.ret1
        let fd0 @ abi.s0, fd1 @ abi.s1, pid @ abi.s2, tmp @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ts: u8[32], wstat: u64, val64: u64, mask: u64, oldmask: u64, zmask: u64, ssi: sys.SignalfdSiginfo, ev: ep.EvResult, capbuf: u8[64]), align 16

            // ==== A. 32-bit Atomics ====
            // store_rel(42) + load_acq() == 42
            addr.near @a0, rw_u32
            a1 = 42
            invoke atom.atomic_store_rel_u32

            addr.near @a0, rw_u32
            invoke atom.atomic_load_acq_u32
            if res:32 ~= 42 then
                a0 = 1
                invoke fail_code
            end

            // cas_u32 miss: expected=99, desired=100 -> observed=42, ok=0, mem stays 42
            addr.near @a0, rw_u32
            a1 = 99
            a2 = 100
            invoke atom.atomic_cas_u32
            if res:32 ~= 42 then
                a0 = 2
                invoke fail_code
            end
            if ok:32 ~= 0 then
                a0 = 3
                invoke fail_code
            end

            // cas_u32 hit: expected=42, desired=100 -> observed=42, ok=1, mem becomes 100
            addr.near @a0, rw_u32
            a1 = 42
            a2 = 100
            invoke atom.atomic_cas_u32
            if res:32 ~= 42 then
                a0 = 4
                invoke fail_code
            end
            if ok:32 ~= 1 then
                a0 = 5
                invoke fail_code
            end
            addr.near @a0, rw_u32
            invoke atom.atomic_load_acq_u32
            if res:32 ~= 100 then
                a0 = 6
                invoke fail_code
            end

            // xchg_u32(250) -> old=100, mem=250
            addr.near @a0, rw_u32
            a1 = 250
            invoke atom.atomic_xchg_u32
            if res:32 ~= 100 then
                a0 = 7
                invoke fail_code
            end

            // fetch_add_u32(50) -> old=250, mem=300
            addr.near @a0, rw_u32
            a1 = 50
            invoke atom.atomic_fetch_add_u32
            if res:32 ~= 250 then
                a0 = 8
                invoke fail_code
            end
            addr.near @a0, rw_u32
            invoke atom.atomic_load_acq_u32
            if res:32 ~= 300 then
                a0 = 9
                invoke fail_code
            end

            // fetch_sub_u32(75) -> old=300, mem=225
            addr.near @a0, rw_u32
            a1 = 75
            invoke atom.atomic_fetch_sub_u32
            if res:32 ~= 300 then
                a0 = 10
                invoke fail_code
            end
            addr.near @a0, rw_u32
            invoke atom.atomic_load_acq_u32
            if res:32 ~= 225 then
                a0 = 11
                invoke fail_code
            end

            // ==== B. 64-bit Atomics (using values > 32-bit!) ====
            addr.near @a0, rw_u64
            movi @a1, 0x1122334455667788
            invoke atom.atomic_store_rel_u64

            addr.near @a0, rw_u64
            invoke atom.atomic_load_acq_u64
            movi @tmp, 0x1122334455667788
            if res ~= tmp then
                a0 = 12
                invoke fail_code
            end

            // cas_u64 miss
            addr.near @a0, rw_u64
            movi @a1, 0x1122334455667799
            movi @a2, 0x2233445566778899
            invoke atom.atomic_cas_u64
            if res ~= tmp then
                a0 = 13
                invoke fail_code
            end
            if ok:32 ~= 0 then
                a0 = 14
                invoke fail_code
            end

            // cas_u64 hit
            addr.near @a0, rw_u64
            movi @a1, 0x1122334455667788
            movi @a2, 0x2233445566778899
            invoke atom.atomic_cas_u64
            if res ~= tmp then
                a0 = 15
                invoke fail_code
            end
            if ok:32 ~= 1 then
                a0 = 16
                invoke fail_code
            end

            // xchg_u64
            addr.near @a0, rw_u64
            movi @a1, 0x0000000200000000
            invoke atom.atomic_xchg_u64
            movi @tmp, 0x2233445566778899
            if res ~= tmp then
                a0 = 17
                invoke fail_code
            end

            // fetch_add_u64(0x100000001) -> old=0x200000000, mem=0x300000001
            addr.near @a0, rw_u64
            movi @a1, 0x0000000100000001
            invoke atom.atomic_fetch_add_u64
            movi @tmp, 0x0000000200000000
            if res ~= tmp then
                a0 = 18
                invoke fail_code
            end

            // fetch_sub_u64(0x100000000) -> old=0x300000001, mem=0x200000001
            addr.near @a0, rw_u64
            movi @a1, 0x0000000100000000
            invoke atom.atomic_fetch_sub_u64
            movi @tmp, 0x0000000300000001
            if res ~= tmp then
                a0 = 19
                invoke fail_code
            end
            addr.near @a0, rw_u64
            invoke atom.atomic_load_acq_u64
            movi @tmp, 0x0000000200000001
            if res ~= tmp then
                a0 = 20
                invoke fail_code
            end

            // Fences & cpu_relax
            invoke atom.fence_acquire
            invoke atom.fence_release
            invoke atom.fence_seqcst
            invoke atom.cpu_relax

            // ==== C. Mutex ====
            addr.near @a0, rw_mutex
            invoke sync.mutex_init

            addr.near @a0, rw_mutex
            invoke sync.mutex_lock

            // trylock must fail while held
            addr.near @a0, rw_mutex
            invoke sync.mutex_trylock
            if res:32 ~= 0 then
                a0 = 21
                invoke fail_code
            end

            addr.near @a0, rw_mutex
            invoke sync.mutex_unlock

            // trylock must succeed after unlock
            addr.near @a0, rw_mutex
            invoke sync.mutex_trylock
            if res:32 ~= 1 then
                a0 = 22
                invoke fail_code
            end

            addr.near @a0, rw_mutex
            invoke sync.mutex_unlock

            // ==== D. Once ====
            addr.near @a0, rw_once
            invoke sync.once_init

            addr.near @a0, rw_once
            invoke sync.once_begin
            if res:32 ~= 1 then
                a0 = 23
                invoke fail_code
            end

            addr.near @a0, rw_once
            invoke sync.once_finish

            addr.near @a0, rw_once
            invoke sync.once_begin
            if res:32 ~= 0 then
                a0 = 24
                invoke fail_code
            end

            // ==== E. Semaphore ====
            addr.near @a0, rw_sem
            a1 = 2
            invoke sync.sem_init

            addr.near @a0, rw_sem
            invoke sync.sem_trywait
            if res:32 ~= 1 then
                a0 = 25
                invoke fail_code
            end

            addr.near @a0, rw_sem
            invoke sync.sem_trywait
            if res:32 ~= 1 then
                a0 = 26
                invoke fail_code
            end

            // 3rd trywait must fail (count == 0)
            addr.near @a0, rw_sem
            invoke sync.sem_trywait
            if res:32 ~= 0 then
                a0 = 27
                invoke fail_code
            end

            // post -> count == 1, trywait ok
            addr.near @a0, rw_sem
            invoke sync.sem_post

            addr.near @a0, rw_sem
            invoke sync.sem_trywait
            if res:32 ~= 1 then
                a0 = 28
                invoke fail_code
            end

            // post -> wait -> trywait fails
            addr.near @a0, rw_sem
            invoke sync.sem_post

            addr.near @a0, rw_sem
            invoke sync.sem_wait

            addr.near @a0, rw_sem
            invoke sync.sem_trywait
            if res:32 ~= 0 then
                a0 = 29
                invoke fail_code
            end

            // ==== F. getppid() > 0 ====
            invoke proc.getppid
            if res <=s 0 then
                a0 = 30
                invoke fail_code
            end

            // ==== G. eventfd2 + write u64(5) + read back 5 + dup3 ====
            a0 = 0
            movi @a1, sys.EFD_CLOEXEC
            invoke proc.eventfd2
            if res <s 0 then
                a0 = 31
                invoke fail_code
            end
            fd0 = res

            tmp = 5
            mem64[stack + frame.val64] = tmp
            a0 = fd0
            addr_stack @a1, frame.val64
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_WRITE
            elseif_arch aarch64
                sys_trap sys.SYS_WRITE
            end
            if res ~= 8 then
                a0 = 32
                invoke fail_code
            end

            tmp = 0
            mem64[stack + frame.val64] = tmp
            a0 = fd0
            addr_stack @a1, frame.val64
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            if res ~= 8 then
                a0 = 33
                invoke fail_code
            end
            tmp = mem64[stack + frame.val64]
            if tmp ~= 5 then
                a0 = 34
                invoke fail_code
            end

            // dup3(fd0, 42, O_CLOEXEC), write u64(3) to fd 42, read back 3 from fd0
            a0 = fd0
            a1 = 42
            movi @a2, sys.O_CLOEXEC
            invoke proc.dup3
            if res ~= 42 then
                a0 = 35
                invoke fail_code
            end
            fd1 = res

            tmp = 3
            mem64[stack + frame.val64] = tmp
            a0 = fd1
            addr_stack @a1, frame.val64
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_WRITE
            elseif_arch aarch64
                sys_trap sys.SYS_WRITE
            end
            if res ~= 8 then
                a0 = 36
                invoke fail_code
            end

            tmp = 0
            mem64[stack + frame.val64] = tmp
            a0 = fd0
            addr_stack @a1, frame.val64
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            if res ~= 8 then
                a0 = 37
                invoke fail_code
            end
            tmp = mem64[stack + frame.val64]
            if tmp ~= 3 then
                a0 = 38
                invoke fail_code
            end

            a0 = fd1
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end
            a0 = fd0
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // ==== H. timerfd_create + timerfd_settime (1ms one-shot) ====
            a0 = sys.CLOCK_MONOTONIC
            movi @a1, sys.TFD_CLOEXEC
            invoke proc.timerfd_create
            if res <s 0 then
                a0 = 39
                invoke fail_code
            end
            fd0 = res

            // Itimerspec: interval = 0, value = 1ms (1_000_000 ns)
            tmp = 0
            mem64[stack + frame.ts + sys.Itimerspec.it_interval_sec] = tmp
            mem64[stack + frame.ts + sys.Itimerspec.it_interval_nsec] = tmp
            mem64[stack + frame.ts + sys.Itimerspec.it_value_sec] = tmp
            movi @tmp, 1000000
            mem64[stack + frame.ts + sys.Itimerspec.it_value_nsec] = tmp

            a0 = fd0
            a1 = 0
            addr_stack @a2, frame.ts
            a3 = 0
            invoke proc.timerfd_settime
            if res ~= 0 then
                a0 = 40
                invoke fail_code
            end

            tmp = 0
            mem64[stack + frame.val64] = tmp
            a0 = fd0
            addr_stack @a1, frame.val64
            a2 = 8
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            if res ~= 8 then
                a0 = 41
                invoke fail_code
            end
            tmp = mem64[stack + frame.val64]
            if tmp <u 1 then
                a0 = 42
                invoke fail_code
            end

            a0 = fd0
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // ==== I. fork_proc() + child exits(17) + parent wait4 reaps ====
            invoke proc.fork_proc
            if res <s 0 then
                a0 = 43
                invoke fail_code
            end
            if res == 0 then
                // Child process: exit with code 17
                a0 = 17
                invoke sys_exit
            end
            // Parent process: reap child with wait4
            pid = res
            tmp = 0
            mem64[stack + frame.wstat] = tmp
            a0 = pid
            addr_stack @a1, frame.wstat
            a2 = 0
            a3 = 0
            invoke proc.wait4
            if res ~= pid then
                a0 = 44
                invoke fail_code
            end
            tmp = mem32[stack + frame.wstat]
            tmp:32 >>= 8
            if tmp:32 ~= 17 then
                a0 = 45
                invoke fail_code
            end

            // ==== J. rt_sigprocmask + signalfd4 + epoll_linux + SignalfdSiginfo ====
            // Block SIGUSR1 (bit = 1 << (10 - 1) = 0x200)
            movi @tmp, 0x200
            mem64[stack + frame.mask] = tmp
            tmp = 0
            mem64[stack + frame.oldmask] = tmp
            mem64[stack + frame.zmask] = tmp

            a0 = sys.SIG_BLOCK
            addr_stack @a1, frame.mask
            addr_stack @a2, frame.oldmask
            a3 = sys.SIGSET_SIZE
            invoke proc.rt_sigprocmask
            if res ~= 0 then
                a0 = 46
                invoke fail_code
            end

            // Create non-blocking close-on-exec signalfd for SIGUSR1
            a0 = -1
            addr_stack @a1, frame.mask
            a2 = sys.SIGSET_SIZE
            movi @a3, sys.SFD_NONBLOCK | sys.SFD_CLOEXEC
            invoke proc.signalfd4
            if res <s 0 then
                a0 = 47
                invoke fail_code
            end
            fd0 = res

            // Empty non-blocking read must return -EAGAIN
            a0 = fd0
            addr_stack @a1, frame.ssi
            a2 = sys.SignalfdSiginfo.SIZE
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            movi @tmp, -sys.EAGAIN
            if res ~= tmp then
                a0 = 48
                invoke fail_code
            end

            // Wire signalfd into epoll
            movi @a0, sys.EPOLL_CLOEXEC
            invoke ep.epoll_create
            if res <s 0 then
                a0 = 49
                invoke fail_code
            end
            fd1 = res

            a0 = fd1
            a1 = sys.EPOLL_CTL_ADD
            a2 = fd0
            a3 = sys.EPOLLIN
            movi @a4, 0x5160
            invoke ep.epoll_ctl
            if res ~= 0 then
                a0 = 50
                invoke fail_code
            end

            // Send SIGUSR1 to self
            if_arch x86
                sys_trap sys.SYS_GETPID
            elseif_arch aarch64
                sys_trap sys.SYS_GETPID
            end
            pid = res

            a0 = pid
            a1 = sys.SIGUSR1
            invoke proc.kill_proc
            if res ~= 0 then
                a0 = 51
                invoke fail_code
            end

            // epoll_wait must wake immediately with tag 0x5160
            a0 = fd1
            addr_stack @a1, frame.ev
            a2 = 1
            a3 = 1000
            invoke ep.epoll_wait
            if res ~= 1 then
                a0 = 52
                invoke fail_code
            end
            tmp = mem64[stack + frame.ev + ep.EvResult.data]
            movi @a0, 0x5160
            if tmp ~= a0 then
                a0 = 53
                invoke fail_code
            end

            // Read SignalfdSiginfo and check ssi_signo == SIGUSR1 & ssi_pid == pid
            a0 = fd0
            addr_stack @a1, frame.ssi
            a2 = sys.SignalfdSiginfo.SIZE
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            if res ~= sys.SignalfdSiginfo.SIZE then
                a0 = 54
                invoke fail_code
            end
            tmp = mem32[stack + frame.ssi + sys.SignalfdSiginfo.ssi_signo]
            if tmp:32 ~= sys.SIGUSR1 then
                a0 = 55
                invoke fail_code
            end
            tmp = mem32[stack + frame.ssi + sys.SignalfdSiginfo.ssi_pid]
            if tmp:32 ~= pid:32 then
                a0 = 56
                invoke fail_code
            end

            // Update existing signalfd to empty mask; send SIGUSR1; read must return -EAGAIN
            a0 = fd0
            addr_stack @a1, frame.zmask
            a2 = sys.SIGSET_SIZE
            a3 = 0
            invoke proc.signalfd4
            if res ~= fd0 then
                a0 = 57
                invoke fail_code
            end

            a0 = pid
            a1 = sys.SIGUSR1
            invoke proc.kill_proc
            if res ~= 0 then
                a0 = 58
                invoke fail_code
            end

            a0 = fd0
            addr_stack @a1, frame.ssi
            a2 = sys.SignalfdSiginfo.SIZE
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            movi @tmp, -sys.EAGAIN
            if res ~= tmp then
                a0 = 59
                invoke fail_code
            end

            // Restore SIGUSR1 mask on existing signalfd; pending signal must now drain without re-sending
            a0 = fd0
            addr_stack @a1, frame.mask
            a2 = sys.SIGSET_SIZE
            a3 = 0
            invoke proc.signalfd4
            if res ~= fd0 then
                a0 = 60
                invoke fail_code
            end

            a0 = fd0
            addr_stack @a1, frame.ssi
            a2 = sys.SignalfdSiginfo.SIZE
            if_arch x86
                sys_trap sys.SYS_READ
            elseif_arch aarch64
                sys_trap sys.SYS_READ
            end
            if res ~= sys.SignalfdSiginfo.SIZE then
                a0 = 61
                invoke fail_code
            end
            tmp = mem32[stack + frame.ssi + sys.SignalfdSiginfo.ssi_signo]
            if tmp:32 ~= sys.SIGUSR1 then
                a0 = 62
                invoke fail_code
            end

            // Error paths: rt_sigprocmask bad sigsetsize -> -EINVAL; signalfd4 bad fd -> -EBADF
            a0 = sys.SIG_BLOCK
            addr_stack @a1, frame.mask
            a2 = 0
            a3 = 4
            invoke proc.rt_sigprocmask
            movi @tmp, -sys.EINVAL
            if res ~= tmp then
                a0 = 63
                invoke fail_code
            end

            a0 = -2
            addr_stack @a1, frame.mask
            a2 = sys.SIGSET_SIZE
            a3 = 0
            invoke proc.signalfd4
            movi @tmp, -sys.EBADF
            if res ~= tmp then
                a0 = 64
                invoke fail_code
            end

            // Restore original signal mask and verify oldset writeback had SIGUSR1 bit set
            tmp = 0
            mem64[stack + frame.mask] = tmp
            a0 = sys.SIG_SETMASK
            addr_stack @a1, frame.oldmask
            addr_stack @a2, frame.mask
            a3 = sys.SIGSET_SIZE
            invoke proc.rt_sigprocmask
            if res ~= 0 then
                a0 = 65
                invoke fail_code
            end
            tmp = mem64[stack + frame.mask]
            movi @a0, 0x200
            tmp &= a0
            if tmp == 0 then
                a0 = 66
                invoke fail_code
            end

            // Close epoll & signalfd
            a0 = fd1
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end
            a0 = fd0
            if_arch x86
                sys_trap sys.SYS_CLOSE
            elseif_arch aarch64
                sys_trap sys.SYS_CLOSE
            end

            // ==== K. proc.spawn_capture ====
            // K1. Normal capture (cap = 64, &wstat): ret == 10, "STDOUT_OK\n", exit status 42
            tmp = 0
            mem64[stack + frame.wstat] = tmp
            addr.near @a0, sc_path_helper
            addr.near @a1, sc_argv_helper
            addr.near @a2, sc_envp_empty
            addr_stack @a3, frame.capbuf
            a4 = 64
            addr_stack @a5, frame.wstat
            invoke proc.spawn_capture
            if res ~= 10 then
                a0 = 67
                invoke fail_code
            end
            tmp:32 = mem32[stack + frame.wstat]
            tmp:32 >>= 8
            if tmp:32 ~= 42 then
                a0 = 68
                invoke fail_code
            end
            // Compare capbuf[0..10] against sc_exp_stdout ("STDOUT_OK\n")
            addr_stack @fd0, frame.capbuf
            addr.near @fd1, sc_exp_stdout
            pid = 0
            while pid <u 10 do
                a0 = mem8[fd0 + pid]
                a1 = mem8[fd1 + pid]
                if a0 ~= a1 then
                    a0 = 69
                    invoke fail_code
                end
                pid += 1
            end

            // K2. Truncation + out_wstatus == NULL (cap = 4, 0): ret == 4, "STDO"
            tmp = 0
            mem64[stack + frame.capbuf] = tmp
            addr.near @a0, sc_path_helper
            addr.near @a1, sc_argv_helper
            addr.near @a2, sc_envp_empty
            addr_stack @a3, frame.capbuf
            a4 = 4
            a5 = 0
            invoke proc.spawn_capture
            if res ~= 4 then
                a0 = 70
                invoke fail_code
            end
            addr_stack @fd0, frame.capbuf
            addr.near @fd1, sc_exp_stdout
            pid = 0
            while pid <u 4 do
                a0 = mem8[fd0 + pid]
                a1 = mem8[fd1 + pid]
                if a0 ~= a1 then
                    a0 = 71
                    invoke fail_code
                end
                pid += 1
            end
            a0 = mem8[fd0 + 4]
            if a0 ~= 0 then
                a0 = 72
                invoke fail_code
            end

            // K3. Chatty >64 KiB child (child_big, 80 KiB) with cap = 16 -> ret == 16, exit status 7
            tmp = 0
            mem64[stack + frame.wstat] = tmp
            mem64[stack + frame.capbuf] = tmp
            mem64[stack + frame.capbuf + 8] = tmp
            addr.near @a0, sc_path_big
            addr.near @a1, sc_argv_big
            addr.near @a2, sc_envp_empty
            addr_stack @a3, frame.capbuf
            a4 = 16
            addr_stack @a5, frame.wstat
            invoke proc.spawn_capture
            if res ~= 16 then
                a0 = 73
                invoke fail_code
            end
            tmp:32 = mem32[stack + frame.wstat]
            tmp:32 >>= 8
            if tmp:32 ~= 7 then
                a0 = 74
                invoke fail_code
            end
            addr_stack @fd0, frame.capbuf
            pid = 0
            while pid <u 16 do
                a0 = mem8[fd0 + pid]
                if a0 ~= 65 then
                    a0 = 75
                    invoke fail_code
                end
                pid += 1
            end

            // K4. cap == 0, out_buf == 0 -> ret == 0, exit status 42
            tmp = 0
            mem64[stack + frame.wstat] = tmp
            addr.near @a0, sc_path_helper
            addr.near @a1, sc_argv_helper
            addr.near @a2, sc_envp_empty
            a3 = 0
            a4 = 0
            addr_stack @a5, frame.wstat
            invoke proc.spawn_capture
            if res ~= 0 then
                a0 = 76
                invoke fail_code
            end
            tmp:32 = mem32[stack + frame.wstat]
            tmp:32 >>= 8
            if tmp:32 ~= 42 then
                a0 = 77
                invoke fail_code
            end

            // K5. Missing executable "/nonexistent_kyogre_spawn_bin" -> ret == 0, exit status 127
            tmp = 0
            mem64[stack + frame.wstat] = tmp
            addr.near @a0, sc_path_missing
            addr.near @a1, sc_argv_missing
            addr.near @a2, sc_envp_empty
            addr_stack @a3, frame.capbuf
            a4 = 64
            addr_stack @a5, frame.wstat
            invoke proc.spawn_capture
            if res ~= 0 then
                a0 = 78
                invoke fail_code
            end
            tmp:32 = mem32[stack + frame.wstat]
            tmp:32 >>= 8
            if tmp:32 ~= 127 then
                a0 = 79
                invoke fail_code
            end

            // K6. Negative cap (< 0 / > ISIZE_MAX) -> -EINVAL
            addr.near @a0, sc_path_helper
            addr.near @a1, sc_argv_helper
            addr.near @a2, sc_envp_empty
            addr_stack @a3, frame.capbuf
            a4 = -1
            a5 = 0
            invoke proc.spawn_capture
            movi @tmp, -sys.EINVAL
            if res ~= tmp then
                a0 = 80
                invoke fail_code
            end

            // All checks passed!
            a0 = 0
            invoke sys_exit
        end
    end

sc_exp_stdout:
    byte "STDOUT_OK", 10
sc_path_missing:
    byte "/nonexistent_kyogre_spawn_bin", 0
EOF

cat >> "$TMP/test_sync_proc.asm" <<EOF
sc_path_helper:
    byte "$TMP/child_helper", 0
sc_path_big:
    byte "$TMP/child_big", 0
align 8
sc_argv_helper:
    qword sc_path_helper, 0
sc_argv_big:
    qword sc_path_big, 0
sc_argv_missing:
    qword sc_path_missing, 0
sc_envp_empty:
    qword 0
EOF

cat >> "$TMP/test_sync_proc.asm" <<'EOF'
align 0x1000
text_end:
rw_start:
rw_u32:   fill 8, 0
rw_u64:   fill 8, 0
rw_mutex: fill 8, 0
rw_once:  fill 8, 0
rw_sem:   fill 8, 0
file_end:
mem_end:
EOF

echo "=== 3. Multi-Target Contract Check (sysv_x64,aapcs64) ==="
set +e
CHECK_OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts -I "$ROOT" "$TMP/test_sync_proc.asm" 2>&1)
CHECK_RC=$?
set -e
printf '%s\n' "$CHECK_OUT"
if [ "$CHECK_RC" -ne 0 ]; then
    echo "FAIL: kyogre check exited with status $CHECK_RC"
    exit 1
fi
if printf '%s\n' "$CHECK_OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    echo "FAIL: contract check had VIOLATED or UNPROVEN entries!"
    exit 1
fi
PROVEN_CNT=$(printf '%s\n' "$CHECK_OUT" | grep -c '^\[PROVEN' || true)
if [ "$PROVEN_CNT" -lt 80 ]; then
    echo "FAIL: expected >= 80 PROVEN entries across both targets (got $PROVEN_CNT)"
    exit 1
fi
echo "PASS: kyogre check --target sysv_x64,aapcs64 --contracts -> $PROVEN_CNT PROVEN, 0 VIOLATED, 0 UNPROVEN."

echo "=== 4. Build Freestanding W^X ELF64 Binaries (aapcs64 & sysv_x64) ==="
"$KY" build --target aapcs64 -I "$ROOT" "$TMP/test_sync_proc.asm" -o "$TMP/test_a64"
"$KY" build --target sysv_x64 -I "$ROOT" "$TMP/test_sync_proc.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_a64" "$TMP/test_x64"
echo "PASS: Built test_a64 ($(wc -c < "$TMP/test_a64")B) and test_x64 ($(wc -c < "$TMP/test_x64")B)."

echo "=== 5. Execute aapcs64 ==="
if [ "$HOST_TARGET" = "aapcs64" ]; then
    "$TMP/test_a64"
    echo "PASS: Native aapcs64 execution succeeded (exit 0)."
else
    "$QEMU_A64" "$TMP/test_a64"
    echo "PASS: Emulated aapcs64 execution succeeded (exit 0)."
fi

echo "=== 6. Execute sysv_x64 ==="
if [ "$HOST_TARGET" = "sysv_x64" ]; then
    "$TMP/test_x64"
    echo "PASS: Native sysv_x64 execution succeeded (exit 0)."
else
    "$QEMU_X64" "$TMP/test_x64"
    echo "PASS: Emulated sysv_x64 execution succeeded (exit 0)."
fi

echo "=== ALL TESTS PASSED ==="
