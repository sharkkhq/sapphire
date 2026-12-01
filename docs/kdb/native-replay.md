# kdb Native Record/Replay (`kdbrr`) on AMD Zen 4

Pure Kyogre x86-64 assembly implementation of an rr-style deterministic record/replay engine (`kdbrr`), implementing `docs/kdb/architecture.md` §3.2–§3.3 and `docs/kdb/research/cpu-debug.md` §1.3–§1.4, §5, §8.

## 1. Architecture and Module Layout

All code is pure freestanding x86-64 Kyogre assembly (~24 KiB W^X ELF64 binary, zero libc, 90/90 `advise --contracts` PROVEN, 0 findings):

| File | Role |
|---|---|
| `tools/kdb/replay/native.asm` | Standalone CLI driver `kdbrr` (`record`, `replay`, `check`) |
| `tools/kdb/replay/native/abi.asm` | Layer 0 Linux ABI constants, `RrManifest` (448 B), `RrRecordHdr` (288 B), `RrSkidStats` |
| `tools/kdb/replay/native/sys.asm` | Thin syscall helpers not in `tools/kdb/platform/linux/sys.asm` (`personality`, `prctl`, `arch_prctl`, `process_vm_writev`, `ioctl`, `fcntl`, `mkdirat`, `read/write/openat/close/getpid`) |
| `tools/kdb/platform/linux/io.asm` | Shared stdout formatting & `sha256_file` helper (reused directly now that module aliases are lexically scoped) |
| `tools/kdb/replay/native/mem.asm` | `PTRACE_GETREGSET`/`SETREGSET` (`NT_PRSTATUS`), `PTRACE_GETSIGINFO`, `process_vm_readv`/`writev` with `POKETEXT` fallback, `/proc/<tid>/maps` CRC32C |
| `tools/kdb/replay/native/perf.asm` | Zen 4 Retired Conditional Branch PMU counter (`PERF_TYPE_RAW`, `config=0x5100D1`, `pinned`, `exclude_kernel`, `exclude_hv`, optional `sigtrap=1`) |
| `tools/kdb/replay/native/syscalls.asm` | Whitelisted syscall classifier (`EMULATE` / `EXEC_REPLAY` / `REFUSE`) and per-syscall kernel output-buffer model |
| `tools/kdb/replay/native/trace_io.asm` | Trace directory `manifest.bin` (CRC32C) and KTR v1 `events.ktr` writer/reader (`KTR_CHUNK_EVENT_COLUMNS` + `KTR_CHUNK_NONDET_INPUT`) |
| `tools/kdb/replay/native/record.asm` | Recorder engine (`PTRACE_SYSCALL`, RDTSC/RDTSCP/CPUID SIGSEGV trapping, async signal capture) |
| `tools/kdb/replay/native/replay.asm` | Replayer (`PTRACE_SYSEMU` + executed memory/signal syscalls, PMU overflow + `INT3`/`SINGLESTEP` signal delivery, per-event divergence checker, `--to N` seek, `check`) |

## 2. CLI Usage

```sh
# Build kdbrr
./kyogre as --abi sysv_x64 --gc -I . tools/kdb/replay/native.asm -o kdbrr
chmod +x kdbrr

# Record a single-threaded program into <trace_dir>
./kdbrr record <trace_dir> [--] <prog> [args...]

# Validate manifest CRC32C, binary SHA-256, and KTR v1 chunk CRCs
./kdbrr check <trace_dir>

# Deterministic replay with full register + RCB verification at every event
./kdbrr replay <trace_dir>

# Seek to event N (0-based; supports forward and backward seeks)
./kdbrr replay <trace_dir> --to <N>
```

Exit codes: `0` = success, `1` = error or replay divergence (`[RR_DIVERGENCE]`), `2` = unsupported workload explicitly refused (`[RR_REFUSE]`).

## 3. On-Disk Trace Format

A trace directory `<trace_dir>/` contains:

1. **`manifest.bin`**: 448-byte CRC32C-protected `RrManifest` header followed by NUL-separated `argv` bytes. Stores `rcb_config`, `cpuid_faulting`, event/syscall/signal/rdtsc/cpuid counts, exit status, `initial_rip`/`initial_rsp`, initial `/proc/<pid>/maps` CRC32C, and the recorded executable's SHA-256 digest.
2. **`events.ktr`**: Standard KTR v1 trace (`docs/kdb/ktr-format.md`) written via `tools/kdb/trace/writer.asm`. Each recorded event emits:
   - A 64-byte `KtrEvent` (`EVT_SYSCALL`, `EVT_SIGNAL`, `EVT_DEBUG_ACTION`, or `EVT_SNAPSHOT`) in `KTR_CHUNK_EVENT_COLUMNS` with `local_tick = rcb_count`.
   - A `KTR_CHUNK_NONDET_INPUT` chunk containing the 288-byte `RrRecordHdr` (full 216-byte `UserRegsX64` snapshot, `rcb_count`, `ev_type`, `syscall_nr`/signal, `aux0`, `aux1`, `mem_len`) followed by `mem_len` bytes of recorded kernel-written memory.

## 4. Supported Deterministic Envelope

### 4.1 Launch Normalization
- **ASLR disabled** via `personality(ADDR_NO_RANDOMIZE)` on both record and replay.
- **Deterministic environment**: both record and replay pass an empty `envp` (`[NULL]`) and identical serialized `argv` to `execve`, ensuring identical initial `rsp` and stack layout.
- **RDTSC / RDTSCP trapping**: `prctl(PR_SET_TSC, PR_TSC_SIGSEGV)` is set before `execve` (inherited across `execve`). On `SIGSEGV`, the tracer inspects bytes at `RIP`: `0F 31` (`rdtsc`) and `0F 01 F9` (`rdtscp`) are emulated and recorded; on replay, the recorded values are injected and `SIGSEGV` is suppressed.
- **CPUID faulting**: re-armed at the post-`execve` stop (before the first user instruction) on both record and replay by injecting a 2-byte `syscall` (`arch_prctl(ARCH_SET_CPUID, 0)`) and restoring the original instruction bytes and registers. This works around Linux's `flush_thread()` clearing `TIF_NOCPUID` across `execve`, so `cpuid` instructions trap with `SIGSEGV` and are recorded/replayed deterministically (`cpuid=1` verified on `rdtsc`).
- **vDSO handling (patching chosen over disabling)**: at the post-`execve` stop on both record and replay, `patch_vdso_clock_gettime` reads `AT_SYSINFO_EHDR` from the tracee's initial `auxv`, parses the vDSO `PT_DYNAMIC` symbol table, and patches `__vdso_clock_gettime`/`clock_gettime` (and `gettimeofday`/`time`/`getcpu`) with an 8-byte `mov eax, SYS_NR; syscall; ret` stub via `PTRACE_POKETEXT` (creating a private COW page for the tracee only). Patching is chosen over zeroing `AT_SYSINFO_EHDR` because it preserves valid auxv/ELF layout for dynamic loaders and direct auxv callers alike while routing all vDSO time calls through trapped, deterministically replayed syscalls.
- **Full vector xstate verification**: every recorded event hashes `MXCSR` + `XMM0..15` + `YMM_Hi` + AVX-512 `K0..7`/`ZMM0..31` (`NT_X86_XSTATE`) into `RrRecordHdr.xstate_crc32c` and `RrRecordHdr.mxcsr`; `kdbrr replay` verifies both alongside all 18 GP registers at every event (`field=mxcsr` / `field=xstate` divergence).
- **Multi-threaded serialized execution**: `clone(CLONE_THREAD)` is supported (`fork`/`vfork`/`clone3`/non-thread `clone` remain refused). Only one thread executes at a time; when >1 thread is runnable, the active thread's Zen 4 RCB counter is armed with `sigtrap=1` (`RR_PREEMPT_QUANTUM = 50,000` RCBs) to preempt and record `RR_EV_SCHED` scheduling decisions by `(tid, rcb_count, rip)`. `sched_yield` triggers an explicit switch, and `futex(FUTEX_WAIT)` on a blocking word parks the waiter in the kernel and switches to another runnable thread until `FUTEX_WAKE` completes it; on replay, `futex` is emulated via `PTRACE_SYSEMU` in the exact recorded `(tid, rcb)` order.
- **Exclusive `MAP_SHARED` & streaming syscall buffers (>256 KiB)**: `MAP_SHARED` is allowed for anonymous mappings and files exclusively owned by the tracee (`memfd_create` or `openat(O_CREAT|O_EXCL)`, propagated across `dup*`, cleared on `close`), and explicitly refused (`rc=2`) for non-exclusive external files. Syscalls writing >256 KiB (e.g., 512 KiB `read()`) stream their payloads into following `KTR_CHUNK_BLOB` chunks (`RR_FLAG_MEM_STREAMED`), removing the 256 KiB per-syscall cap.

### 4.2 Whitelisted Syscalls

| Mode on Replay | Syscalls | Recorded Kernel Output Buffers |
|---|---|---|
| **Emulated (`PTRACE_SYSEMU`)** — skipped in kernel; result & memory injected | `read` (0), `write` (1), `close` (3), `fstat` (5), `poll` (7), `lseek` (8), `ioctl(TCGETS)` (16), `access` (21), `pipe` (22), `sched_yield` (24), `dup/dup2/dup3` (32/33/292), `nanosleep` (35), `alarm` (37), `setitimer` (38), `getpid` (39), `uname` (63), `fcntl(F_GETFD/F_GETFL)` (72), `getuid/gid/euid/egid` (102/104/107/108), `gettid` (186), `futex` (202), `getdents64` (217), `set_tid_address` (218), `clock_gettime` (228), `clock_nanosleep` (230), `epoll_wait/ctl/pwait/create1` (232/233/281/291), `openat` (257), `newfstatat` (262), `readlinkat` (267), `faccessat` (269), `ppoll` (271), `pipe2` (293), `prlimit64` (302), `getrandom` (318), `memfd_create` (319) | `read`: `rsi[0..rax)` (streamed if >256 KiB); `getrandom`: `rdi[0..rax)`; `fstat`: `rsi[0..144)`; `newfstatat`: `rdx[0..144)`; `clock_gettime`: `rsi[0..16)`; `pipe/pipe2`: `rdi[0..8)`; `ioctl(TCGETS)`: `rdx[0..36)`; `setitimer`: `rdx[0..32)`; `uname`: `rdi[0..390)`; `prlimit64`: `r10[0..16)`; `getdents64`: `rsi[0..rax)`; `readlinkat`: `rdx[0..rax)`; `poll/ppoll`: `rdi[0..rsi*8)`; `epoll_wait/pwait`: `rsi[0..rax*12)` |
| **Executed on Replay (`PTRACE_SYSCALL`)** — modifies tracee address space / threads / signal state | `mmap(MAP_PRIVATE or exclusive MAP_SHARED)` (9, forced `MAP_FIXED\|MAP_ANONYMOUS` at recorded address; file-backed initial bytes restored/streamed), `mprotect` (10), `munmap` (11), `brk` (12), `rt_sigaction` (13), `rt_sigprocmask` (14), `rt_sigreturn` (15), `mremap` (25, forced `MREMAP_FIXED`), `madvise` (28), `clone(CLONE_THREAD)` (56), `arch_prctl(ARCH_SET_FS/GET_FS)` (158), `exit` (60), `exit_group` (231) | `mmap` (file-backed): `rax[0..rsi)` (streamed if >256 KiB); `rt_sigaction`: `rdx[0..32)`; `rt_sigprocmask`: `rdx[0..r10)` |
| **Explicitly Refused (exit 2)** | `fork` (57), `vfork` (58), `clone` without `CLONE_THREAD`, `clone3` (435), `shmget` (29), `shmat` (30), non-exclusive `mmap(MAP_SHARED)`, `rseq` (334), `io_uring_setup` (425), non-`TCGETS` `ioctl`, non-whitelisted `fcntl`/`arch_prctl`, any unlisted syscall | Refused immediately at syscall entry with `[RR_REFUSE] syscall=<nr> reason=...` |

Note on `PTRACE_SYSEMU` → `PTRACE_SYSCALL` transitions: on Linux x86-64, resuming from a `PTRACE_SYSEMU` stop with `PTRACE_SYSCALL` causes the kernel to emit a syscall-exit stop for the skipped syscall before returning to user space. `replay.asm` tracks `after_sysemu` and drains that exit stop cleanly.

## 5. PMU Progress Counter & Asynchronous Signal Replay

- **Counter**: `perf_event_open` with `PERF_TYPE_RAW (4)`, `config = 0x5100D1` (AMD Zen 4 Retired Conditional Branches), `pinned=1`, `exclude_kernel=1`, `exclude_hv=1`, `read_format = TOTAL_TIME_ENABLED | TOTAL_TIME_RUNNING`. Every read verifies `time_enabled == time_running`; multiplexed counts are never scaled and trigger an immediate error.
- **Asynchronous signal replay (`RR_EV_SIGNAL`)**:
  1. **Phase 1 (coarse PMU overflow)**: While `target_rcb - cur_rcb > RR_SKID_MARGIN` (10,000 branches, matching rr's Zen 4 nominal skid allowance), `replay.asm` opens a synchronous `sigtrap=1` (`remove_on_exec=1`) perf counter with `sample_period = (target_rcb - cur_rcb) - 10000` and runs the tracee natively via `PTRACE_SYSEMU` until `SIGTRAP` (`TRAP_PERF`). Measured skid (`count - sample_period`) is recorded in `RrSkidStats`. Any overshoot (`cur_rcb > target_rcb`) is immediately reported as `[RR_DIVERGENCE] field=rcb_overshoot`.
  2. **Phase 2 (precise landing)**: Within 10,000 branches of `target_rcb`, `replay.asm` plants a temporary `INT3` (`0xCC`) at `target_rip` and runs natively between hits; once `cur_rcb == target_rcb`, it single-steps (`PTRACE_SINGLESTEP`) if needed until `rip == target_rip`.
  3. **Phase 3 (verify & inject)**: Verifies `cur_rcb` and all 18 architectural registers (`r15..rdi`, `rip`, `rsp`, `eflags`) against the recording, then queues `sig` for delivery on the next `ptrace` resume.

## 6. Seek / Reverse Strategy

`kdbrr replay <trace> --to <N>` implements forward and backward seeks by **deterministic re-execution from start** to event `N`.

Per `docs/kdb/architecture.md` §3.3, injecting `fork()` into an arbitrary tracee alters PID trees, FD/signal semantics, and internal locks; re-running from start avoids target perturbation entirely and completes in **~0.25 ms** for typical syscall traces (and <2 ms for 4M-branch compute loops). Opt-in fork-based checkpoints at coarse intervals can be layered on top of this engine in a future wave for multi-second traces without changing the trace format or verification semantics.

## 7. Measured Performance and Zen 4 Counter-Skid Statistics

Measured on this AMD Zen 4 host (`nice -n 10`, `kernel.perf_event_paranoid=2`):

| Workload | Native | `kdbrr record` | `kdbrr replay` | Notes |
|---|---:|---:|---:|---|
| `compute` (2M iterations, 4,000,000 RCB) | 1.80 ms | 3.53 ms (1.96x) | 1.71 ms (0.95x) | Steady-state user execution is ~1.0x; record includes `fork`+`exec`+KTR/SHA-256 I/O |
| `fileio` (9 syscalls, 51 RCB) | — | 2.05 ms | 0.26 ms | Input file deleted before replay; 100% emulated |
| `pipeio` (6 syscalls, 32 RCB) | — | 1.92 ms | 0.24 ms | `pipe2`+`read`+`write` emulated |
| `rdtsc` (2 RDTSC/P traps, 102–200 RCB) | — | 1.82–2.00 ms | 0.21 ms | Branch count depends on trapped TSC bits |
| `getrandom` (3 syscalls, ~550 RCB) | — | 1.86–2.00 ms | 0.19 ms | Branch count depends on injected random bytes + `clock_gettime` |
| `sigalrm` (5 ms `ITIMER_REAL`, ~26.5M RCB) | ~5 ms | 6.9–7.1 ms | ~190 ms | Phase 2 `INT3` hits ~9,800 loop iterations inside the 10,000-branch safety margin |

**Zen 4 PMU Overflow Skid (5x `sigalrm` runs, `config=0x5100D1`, `sigtrap=1`)**:
- Observed skid values: **208, 209, 213, 214, 218 branches** (min=208, max=218, 0 overshoots against the 10,000-branch margin).

## 8. Limitations and Residual Risks

1. **Multi-process (`fork`/`vfork`/`clone3`)**: single-process (multi-threaded via `clone(CLONE_THREAD)`, up to 16 threads) is supported; child process creation is explicitly refused.
2. **External shared memory**: non-exclusive `MAP_SHARED`, `shmget`, `shmat`, `io_uring`, `rseq`, and device/GPU mappings are explicitly refused (`rc=2`).
3. **Nondeterministic instructions beyond RDTSC/RDTSCP/CPUID**: `RDRAND`/`RDSEED` cannot be trapped unprivileged on x86-64; workloads using them will trigger divergence detection on replay rather than silent corruption.
