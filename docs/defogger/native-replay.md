# Defogger Native Record/Replay (`defogger-rr`) on AMD Zen 4

Pure Sapphire x86-64 assembly implementation of an rr-style deterministic record/replay engine (`defogger-rr`), implementing `docs/defogger/architecture.md` §3.2–§3.3 and `docs/defogger/research/cpu-debug.md` §1.3–§1.4, §5, §8.

## 1. Architecture and Module Layout

All code is pure freestanding x86-64 Sapphire assembly (~32 KiB W^X ELF64 binary, zero libc, 128/128 `advise --contracts` PROVEN, 0 findings):

| File | Role |
|---|---|
| `tools/defogger/replay/native.asm` | Standalone CLI driver `defogger-rr` (`record`, `replay`, `check`) |
| `tools/defogger/replay/native/abi.asm` | Layer 0 Linux ABI constants, `RrManifest` (448 B), `RrRecordHdr` (288 B), `RrThread` (128 B), `RrIoUring` (1152 B), `RrSkidStats` |
| `tools/defogger/replay/native/sys.asm` | Thin syscall helpers not in `tools/defogger/platform/linux/sys.asm` (`personality`, `prctl`, `arch_prctl`, `process_vm_writev`, `ioctl`, `fcntl`, `mkdirat`, `read/write/openat/close/getpid`) |
| `tools/defogger/platform/linux/io.asm` | Shared stdout formatting & `sha256_file` helper (reused directly now that module aliases are lexically scoped) |
| `tools/defogger/replay/native/mem.asm` | `PTRACE_GETREGSET`/`SETREGSET` (`NT_PRSTATUS`), `PTRACE_GETSIGINFO`, `process_vm_readv`/`writev` with `POKETEXT` fallback, `/proc/<tid>/maps` CRC32C, `NT_X86_XSTATE` hashing, post-`execve` CPUID faulting & vDSO patching |
| `tools/defogger/replay/native/perf.asm` | Zen 4 Retired Conditional Branch PMU counter (`PERF_TYPE_RAW`, `config=0x5100D1`, `pinned`, `exclude_kernel`, `exclude_hv`, optional `sigtrap=1`) |
| `tools/defogger/replay/native/syscalls.asm` | Whitelisted syscall classifier (`EMULATE` / `EXEC_REPLAY` / `REFUSE`), FD-kind-aware I/O routing, and per-syscall kernel output-buffer model |
| `tools/defogger/replay/native/iouring.asm` | `io_uring` SQ/CQ ring tracker, pending `IORING_OP_READ` buffer capture, packed ring-patch serializer & replay injector |
| `tools/defogger/replay/native/trace_io.asm` | Trace directory `manifest.bin` (CRC32C) and KTR v1 `events.ktr` writer/reader (`KTR_CHUNK_EVENT_COLUMNS` + `KTR_CHUNK_NONDET_INPUT` + `KTR_CHUNK_BLOB`) |
| `tools/defogger/replay/native/record.asm` | Multi-process/multi-thread serialized recorder engine (`PTRACE_SYSCALL`, `PTRACE_O_TRACE{FORK,VFORK,VFORKDONE,CLONE,EXEC}`, RDTSC/RDTSCP/CPUID trapping, `rseq` emulation + deterministic abort, async signal capture) |
| `tools/defogger/replay/native/replay.asm` | Deterministic replayer (`PTRACE_SYSEMU` + executed process-tree/IPC/memory/signal syscalls, `rec_fd -> live_fd` translation, PMU overflow + `INT3`/`SINGLESTEP` signal delivery, per-event GP + XSTATE divergence checker, `--to N` seek, `check`) |

## 2. CLI Usage

```sh
# Build defogger-rr
./sapphire build --target sysv_x64 --prune tools/defogger/replay/native.asm -o defogger-rr
chmod +x defogger-rr

# Record a program (single- or multi-threaded/multi-process) into <trace_dir>
./defogger-rr record <trace_dir> [--] <prog> [args...]

# Validate manifest CRC32C, binary SHA-256, and KTR v1 chunk CRCs
./defogger-rr check <trace_dir>

# Deterministic replay with full register + RCB verification at every event
./defogger-rr replay <trace_dir>

# Seek to event N (0-based; supports forward and backward seeks)
./defogger-rr replay <trace_dir> --to <N>

# Run full native record/replay test suite (24 fixtures)
bash tests/defogger/test_rr.sh
```

Exit codes: `0` = success, `1` = error or replay divergence (`[RR_DIVERGENCE]`), `2` = unsupported workload explicitly refused (`[RR_REFUSE]`). All manifest, `/proc/<tid>/maps`, XSTATE, and KTR chunk checksums use the shared cached SSE4.2 CRC32C implementation in `tools/defogger/trace/crc.asm` (`crc.bss`).

## 3. On-Disk Trace Format

A trace directory `<trace_dir>/` contains:

1. **`manifest.bin`**: 448-byte CRC32C-protected `RrManifest` header followed by NUL-separated `argv` bytes. Stores `rcb_config`, `cpuid_faulting`, event/syscall/signal/rdtsc/cpuid counts, exit status, `initial_rip`/`initial_rsp`, initial `/proc/<pid>/maps` CRC32C, and the recorded executable's SHA-256 digest.
2. **`events.ktr`**: Standard KTR v1 trace (`docs/defogger/ktr-format.md`) written via `tools/defogger/trace/writer.asm`. Each recorded event emits:
   - A 64-byte `KtrEvent` (`EVT_SYSCALL`, `EVT_SIGNAL`, `EVT_DEBUG_ACTION`, or `EVT_SNAPSHOT`) in `KTR_CHUNK_EVENT_COLUMNS` with `local_tick = rcb_count`.
   - A `KTR_CHUNK_NONDET_INPUT` chunk containing the 288-byte `RrRecordHdr` (full 216-byte `UserRegsX64` snapshot, `rcb_count`, `ev_type`, `syscall_nr`/signal, `aux0`, `aux1`, `mem_len`) followed by `mem_len` bytes of recorded kernel-written memory.

## 4. Supported Deterministic Envelope

### 4.1 Launch Normalization
- **ASLR disabled** via `personality(ADDR_NO_RANDOMIZE)` on both record and replay.
- **Deterministic environment**: both record and replay pass an empty `envp` (`[NULL]`) and identical serialized `argv` to `execve`, ensuring identical initial `rsp` and stack layout.
- **RDTSC / RDTSCP trapping**: `prctl(PR_SET_TSC, PR_TSC_SIGSEGV)` is set before `execve` (inherited across `execve`). On `SIGSEGV`, the tracer inspects bytes at `RIP`: `0F 31` (`rdtsc`) and `0F 01 F9` (`rdtscp`) are emulated and recorded; on replay, the recorded values are injected and `SIGSEGV` is suppressed.
- **CPUID faulting**: re-armed at the post-`execve` stop (before the first user instruction) on both record and replay by injecting a 2-byte `syscall` (`arch_prctl(ARCH_SET_CPUID, 0)`) and restoring the original instruction bytes and registers. This works around Linux's `flush_thread()` clearing `TIF_NOCPUID` across `execve`, so `cpuid` instructions trap with `SIGSEGV` and are recorded/replayed deterministically (`cpuid=1` verified on `rdtsc`).
- **vDSO handling (patching chosen over disabling)**: at the post-`execve` stop on both record and replay, `patch_vdso_clock_gettime` reads `AT_SYSINFO_EHDR` from the tracee's initial `auxv`, parses the vDSO `PT_DYNAMIC` symbol table, and patches `__vdso_clock_gettime`/`clock_gettime` (and `gettimeofday`/`time`/`getcpu`) with an 8-byte `mov eax, SYS_NR; syscall; ret` stub via `PTRACE_POKETEXT` (creating a private COW page for the tracee only). Patching is chosen over zeroing `AT_SYSINFO_EHDR` because it preserves valid auxv/ELF layout for dynamic loaders and direct auxv callers alike while routing all vDSO time calls through trapped, deterministically replayed syscalls.
- **Full vector xstate verification**: every recorded event hashes `MXCSR` + `XMM0..15` + `YMM_Hi` + AVX-512 `K0..7`/`ZMM0..31` (`NT_X86_XSTATE`) into `RrRecordHdr.xstate_crc32c` and `RrRecordHdr.mxcsr`; `defogger-rr replay` verifies both alongside all 18 GP registers at every event (`field=mxcsr` / `field=xstate` divergence).
- **Process trees & multi-threaded serialized execution**: `fork` (57), `vfork` (58), `clone` (56, both `CLONE_THREAD` and non-thread process clones), and `clone3` (435) are supported (up to 16 tasks in the recorded tree). Each process/thread is recorded as its own per-`tid` replay stream interleaved in a single global serialized schedule (`events.ktr`). Only one task executes at a time; when >1 task is runnable, the active task's Zen 4 RCB counter is armed with `sigtrap=1` (`RR_PREEMPT_QUANTUM = 50,000` RCBs) to preempt and record `RR_EV_SCHED` decisions by `(tid, rcb_count, rip)`.
  - **`vfork` handling**: at `PTRACE_EVENT_VFORK`, the recorder emits `RR_EV_VFORK_START` (recording the child `tid`), parks the parent (`BLOCK_VFORK`), and switches directly to the vfork child. When the child calls `execve` or exits, the parent is unblocked and completes its `vfork` syscall-exit stop (`PTRACE_EVENT_VFORK_DONE` consumed cleanly).
  - **`execve` in children**: `SYS_EXECVE` executes on both record and replay; on `PTRACE_EVENT_EXEC`, `defogger-rr` consumes the syscall-exit stop, re-arms CPUID faulting (`inject_arch_set_cpuid`), re-patches vDSO (`patch_vdso_clock_gettime`), resets the child's RCB counter to 0, clears any `rseq` registration, and emits `RR_EV_EXEC` for the new image.
  - **`wait4`/`waitid` & exact `SIGCHLD` delivery**: blocking `wait4`/`waitid` parks the waiter in the kernel and switches to runnable children; on replay, `wait4`/`waitid` are emulated via `PTRACE_SYSEMU` (restoring exact `wstatus`/`siginfo_t` and recorded child PID). `SIGCHLD` is recorded as `RR_EV_SIGNAL` at exact `(rcb_count, rip)` and injected at that exact point on replay; spurious kernel-generated `SIGCHLD` stops from live replay children exiting are suppressed (`expect_sigchld` distinguishes injected vs spurious stops).
- **Intra-tree vs external I/O classification**: each task maintains a 64-entry `FD_KIND_*` table (inherited on `fork`/`vfork`/`clone`/`clone3`, shared across `CLONE_THREAD` siblings, propagated across `dup*`, cleared on `close`):
  - `FD_KIND_EXTERNAL (0)`: stdin/stdout/stderr, regular files opened externally — `read`/`write`/`close`/`dup*` are **emulated** (`PTRACE_SYSEMU`) with recorded payloads.
  - `FD_KIND_INTERNAL_IPC (3)`: FDs created by `pipe`, `pipe2`, or `socketpair(AF_UNIX, ...)` — **internal** to the recorded process tree. `pipe`/`pipe2`/`socketpair` and `read`/`write`/`close`/`dup*` on these FDs execute in the real kernel on replay (`EXEC_REPLAY`) with `mem_len = 0` (data is delivered purely by kernel re-execution, not emulation). Replay maintains a per-task `rec_fd -> live_fd` map so tracee registers and memory see identical recorded FD numbers even when external emulated FDs shift live FD numbering. Blocking internal `read()` parks the reader (`BLOCK_IPC_READ`) during record and switches to the writer so replay always executes the writer before the reader.
  - `FD_KIND_EXCL_MEMFD (2)` / `FD_KIND_EXCL_FILE (1)`: exclusive `memfd_create` (executed on replay with `rec_fd -> live_fd` mapping so `MAP_SHARED` mappings in parent and child share the exact same live kernel pages!) and `openat(O_CREAT|O_EXCL)` files.
  - `FD_KIND_IO_URING (4)`: `io_uring_setup` FDs whose ring `MAP_SHARED` mmaps are backed by private anonymous pages on replay.
- **Cross-process `MAP_SHARED` & streaming syscall buffers (>256 KiB)**: `MAP_SHARED` is allowed for anonymous mappings (shared across `fork`), exclusive `memfd_create` mappings (shared across processes via live `memfd` re-execution), `openat(O_CREAT|O_EXCL)` files, and `io_uring` rings; because execution is globally serialized, all cross-process loads/stores are deterministic. Non-exclusive external `MAP_SHARED` files and SysV `shmget`/`shmat` remain explicitly refused (`rc=2`). Syscalls writing >256 KiB stream their payloads into following `KTR_CHUNK_BLOB` chunks (`RR_FLAG_MEM_STREAMED`).
- **Glibc-independent `rseq` emulation & deterministic abort**: because Sapphire targets are static binaries, `defogger-rr` intercepts `SYS_rseq` (334) at syscall entry, skips it in the real kernel (`orig_rax = -1`), and emulates registration (`flags == 0`) with deterministic virtual CPU `0` (`cpu_id_start = 0, cpu_id = 0, mm_cid = 0, node_id = 0`) and unregistration (`RSEQ_FLAG_UNREGISTER = 1`). Because the real kernel never registers `rseq`, asynchronous kernel writes and nondeterministic CPU-migration aborts cannot occur. On `RR_EV_SIGNAL` or `RR_EV_SCHED` while `RIP` lies inside `[rseq_cs.start_ip, start_ip + post_commit_offset)`, both recorder and replayer deterministically clear `rseq.rseq_cs = 0` and redirect `RIP` to `rseq_cs.abort_ip` (`RR_FLAG_RSEQ_ABORT`, `aux1 = pre_abort_rip`). Unsupported `rseq` flags are explicitly refused (`rc=2`).
- **`io_uring` deterministic record & replay**: `io_uring_setup` (425) and `io_uring_enter` (426) are recorded and replayed via `PTRACE_SYSEMU` (`IORING_SETUP_SQPOLL`, `IORING_SETUP_IOPOLL`, and `io_uring_register` are explicitly refused with `rc=2` because kernel polling threads mutate rings asynchronously outside syscalls). On `io_uring_enter` entry, `iouring.asm` walks submitted SQEs and tracks pending `IORING_OP_READ` destination buffers; on exit, it packs exact memory patches (`RR_FLAG_IO_URING_ENTER`) for the updated `sq_head`, every newly produced CQE in exact completion order, every completed `IORING_OP_READ` user buffer, and `cq_tail`. On replay, `io_uring_enter` applies those patches directly into the tracee's mapped SQ/CQ rings without opening a real kernel `io_uring`. Supports `IORING_OP_READ`, `IORING_OP_WRITE`, `IORING_OP_OPENAT`, `IORING_OP_CLOSE`, `IORING_OP_TIMEOUT`, and `IORING_OP_NOP`.

### 4.2 Whitelisted Syscalls

| Mode on Replay | Syscalls | Recorded Kernel Output Buffers |
|---|---|---|
| **Emulated (`PTRACE_SYSEMU`)** — skipped in kernel; result & memory injected | `read`/`write`/`close`/`dup*` on external FDs (0/1/3/32/33/292), `fstat` (5), `poll` (7), `lseek` (8), `ioctl(TCGETS)` (16), `access` (21), `sched_yield` (24), `nanosleep` (35), `alarm` (37), `setitimer` (38), `getpid` (39), `wait4` (61), `uname` (63), `fcntl(F_GETFD/F_GETFL)` (72), `ftruncate` on external FDs (77), `getuid/gid/euid/egid` (102/104/107/108), `getppid` (110), `gettid` (186), `futex` (202), `getdents64` (217), `set_tid_address` (218), `clock_gettime` (228), `clock_nanosleep` (230), `epoll_wait/ctl/pwait/create1` (232/233/281/291), `waitid` (247), `openat` (257), `newfstatat` (262), `readlinkat` (267), `faccessat` (269), `ppoll` (271), `prlimit64` (302), `getrandom` (318), `rseq(0\|UNREGISTER)` (334), `io_uring_setup` (425), `io_uring_enter` (426) | `read` (external): `rsi[0..rax)` (streamed if >256 KiB); `getrandom`: `rdi[0..rax)`; `fstat`: `rsi[0..144)`; `newfstatat`: `rdx[0..144)`; `clock_gettime`: `rsi[0..16)`; `wait4`: `rsi[0..4)`; `waitid`: `rdx[0..128)`; `ioctl(TCGETS)`: `rdx[0..36)`; `setitimer`: `rdx[0..32)`; `uname`: `rdi[0..390)`; `prlimit64`: `r10[0..16)`; `getdents64`: `rsi[0..rax)`; `readlinkat`: `rdx[0..rax)`; `poll/ppoll`: `rdi[0..rsi*8)`; `epoll_wait/pwait`: `rsi[0..rax*12)`; `rseq`: `rdi[0..32)`; `io_uring_setup`: `rsi[0..120)`; `io_uring_enter`: packed SQ/CQ/READ patches |
| **Executed on Replay (`PTRACE_SYSCALL`)** — modifies tracee process tree / internal IPC / memory / signal state | `read`/`write`/`close`/`dup*` on `FD_KIND_INTERNAL_IPC` or `FD_KIND_EXCL_MEMFD` (no payload recorded for internal `read`), `mmap(MAP_PRIVATE or exclusive/anon/memfd/io_uring MAP_SHARED)` (9), `mprotect` (10), `munmap` (11), `brk` (12), `rt_sigaction` (13), `rt_sigprocmask` (14), `rt_sigreturn` (15), `pipe/pipe2` (22/293), `mremap` (25, forced `MREMAP_FIXED`), `madvise` (28), `socketpair(AF_UNIX)` (53), `clone` (56), `fork` (57), `vfork` (58), `execve` (59), `exit` (60), `ftruncate` on `FD_KIND_EXCL_MEMFD` (77), `arch_prctl(ARCH_SET_FS/GET_FS)` (158), `exit_group` (231), `memfd_create` (319), `clone3` (435) | `pipe/pipe2`: `rdi[0..8)` (FD numbers for map); `socketpair`: `r10[0..8)` (FD numbers for map); `mmap` (non-memfd file/io_uring): `rax[0..rsi)` (streamed if >256 KiB); `rt_sigaction`: `rdx[0..32)`; `rt_sigprocmask`: `rdx[0..r10)` |
| **Explicitly Refused (exit 2)** | `shmget` (29), `shmat` (30), non-exclusive `mmap(MAP_SHARED)`, non-`AF_UNIX` `socketpair`, `rseq` with unsupported flags, `io_uring_setup(IORING_SETUP_SQPOLL\|IOPOLL)`, `io_uring_register` (427), non-`TCGETS` `ioctl`, non-whitelisted `fcntl`/`arch_prctl`, any unlisted syscall | Refused immediately at syscall entry with `[RR_REFUSE] syscall=<nr> reason=...` |

Note on `PTRACE_SYSEMU` → `PTRACE_SYSCALL` transitions: on Linux x86-64, resuming from a `PTRACE_SYSEMU` stop with `PTRACE_SYSCALL` causes the kernel to emit a syscall-exit stop for the skipped syscall before returning to user space. `replay.asm` tracks `after_sysemu` and drains that exit stop cleanly.

## 5. PMU Progress Counter & Asynchronous Signal Replay

- **Counter**: `perf_event_open` with `PERF_TYPE_RAW (4)`, `config = 0x5100D1` (AMD Zen 4 Retired Conditional Branches), `pinned=1`, `exclude_kernel=1`, `exclude_hv=1`, `read_format = TOTAL_TIME_ENABLED | TOTAL_TIME_RUNNING`. Every read verifies `time_enabled == time_running`; multiplexed counts are never scaled and trigger an immediate error.
- **Asynchronous signal replay (`RR_EV_SIGNAL`)**:
  1. **Phase 1 (coarse PMU overflow)**: While `target_rcb - cur_rcb > RR_SKID_MARGIN` (10,000 branches, matching rr's Zen 4 nominal skid allowance), `replay.asm` opens a synchronous `sigtrap=1` (`remove_on_exec=1`) perf counter with `sample_period = (target_rcb - cur_rcb) - 10000` and runs the tracee natively via `PTRACE_SYSEMU` until `SIGTRAP` (`TRAP_PERF`). Measured skid (`count - sample_period`) is recorded in `RrSkidStats`. Any overshoot (`cur_rcb > target_rcb`) is immediately reported as `[RR_DIVERGENCE] field=rcb_overshoot`.
  2. **Phase 2 (precise landing)**: Within 10,000 branches of `target_rcb`, `replay.asm` plants a temporary `INT3` (`0xCC`) at `target_rip` and runs natively between hits; once `cur_rcb == target_rcb`, it single-steps (`PTRACE_SINGLESTEP`) if needed until `rip == target_rip`.
  3. **Phase 3 (verify & inject)**: Verifies `cur_rcb` and all 18 architectural registers (`r15..rdi`, `rip`, `rsp`, `eflags`) against the recording, then queues `sig` for delivery on the next `ptrace` resume.

## 6. Seek / Reverse Strategy

`defogger-rr replay <trace> --to <N>` implements forward and backward seeks by **deterministic re-execution from start** to event `N`.

Per `docs/defogger/architecture.md` §3.3, injecting `fork()` into an arbitrary tracee alters PID trees, FD/signal semantics, and internal locks; re-running from start avoids target perturbation entirely and completes in **~0.25 ms** for typical syscall traces (and <2 ms for 4M-branch compute loops). Opt-in fork-based checkpoints at coarse intervals can be layered on top of this engine in a future wave for multi-second traces without changing the trace format or verification semantics.

## 7. Measured Performance and Zen 4 Counter-Skid Statistics

Measured on this AMD Zen 4 host (`nice -n 10`, `kernel.perf_event_paranoid=2`):

| Workload | Native | `defogger-rr record` | `defogger-rr replay` | Notes |
|---|---:|---:|---:|---|
| `compute` (2M iterations, 4,000,000 RCB) | 1.84 ms | 3.69 ms (2.01x) | 1.85 ms (1.01x) | Steady-state user execution is ~1.0x; record includes `fork`+`exec`+KTR/SHA-256 I/O |
| `fork_pipe` (2 procs, internal pipe2 + wait4) | 0.24 ms | 2.41 ms (10.17x) | 0.61 ms (2.57x) | Internal pipe data delivered by kernel re-execution, 0 emulated payload |
| `map_shared_proc` (2 procs, anon + memfd `MAP_SHARED`) | 0.25 ms | 2.17 ms (8.72x) | 0.61 ms (2.43x) | Both mappings shared live across processes on replay |
| `iouring_ops` (openat/write/read/close/timeout) | 0.36 ms | 2.31 ms (6.47x) | 0.46 ms (1.28x) | Backing file deleted before replay; 100% emulated SQ/CQ ring replay |
| `fileio` (9 syscalls, 51 RCB) | — | 2.05 ms | 0.26 ms | Input file deleted before replay; 100% emulated |
| `pipeio` (6 syscalls, 32 RCB) | — | 2.23 ms | 0.24 ms | `pipe2`+`read`+`write` re-executed internally |
| `rdtsc` (2 RDTSC/P traps, ~100–270 RCB) | — | 2.15 ms | 0.21 ms | Branch count depends on trapped TSC bits |
| `sigalrm` (5 ms `ITIMER_REAL`, ~26.5M RCB) | ~5 ms | 7.3 ms | ~190 ms | Phase 2 `INT3` hits ~9,800 loop iterations inside the 10,000-branch safety margin |

**Zen 4 PMU Overflow Skid (5x `sigalrm` runs, `config=0x5100D1`, `sigtrap=1`)**:
- Observed skid values: **173–233 branches** (0 overshoots against the 10,000-branch margin).

## 8. Limitations and Residual Risks

1. **Task-table cap**: up to `RR_MAX_THREADS = 16` concurrent/lifetime tasks (processes + threads) and `RR_MAX_OWNED_FDS = 64` tracked FDs per task, and up to 4 concurrent `io_uring` rings (`IORING_MAX_PENDING = 32` in-flight reads per ring).
2. **External shared memory & asynchronous kernel polling**: non-exclusive external `MAP_SHARED`, SysV `shmget`/`shmat`, `io_uring` with `IORING_SETUP_SQPOLL`/`IOPOLL`, `io_uring_register`, unsupported `rseq` flags, and device/GPU mappings are explicitly refused (`rc=2`).
3. **Nondeterministic instructions beyond RDTSC/RDTSCP/CPUID**: `RDRAND`/`RDSEED` cannot be trapped unprivileged on x86-64; workloads using them will trigger divergence detection on replay rather than silent corruption.
