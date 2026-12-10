# Defogger implementation lane rules

These rules apply to every parallel implementation lane.

## Shared machine

- The main checkout `/home/sky/Projects/sapphire` is shared with live GPU and graphics work. Never edit, build, `make`, check out, stash or commit there.
- Never touch `/dev/dri`, GPU debugfs or amdgpu PMUs. Never run `aquarium`, `tests/test_gpu.sh` or `tests/test_gfx.sh`. Never open windows on the real display; GUI tests go through the offscreen sandbox (the `offscreen` skill) only.
- QEMU runs headless only: `-display none -net none -nodefaults`, TCG, no passthrough, with a bounded `timeout`. Kill every QEMU you start, by PID.
- Profile or trace only processes you spawn yourself. Never change system settings.
- Run builds and tests under `nice -n 10`, and never with a high `-j`.

## GPU access (wave 5 and later, owner-approved while graphics work is paused)

Only lanes whose spec explicitly grants GPU access may use `/dev/dri/renderD*`. Those lanes must follow these rules:

- Use render nodes only, from processes you spawn. Never use the primary `card*` nodes, never touch the display or KMS, and never write to debugfs or sysfs.
- Never trigger a GPU reset, hang test, power or clock change, or firmware change. Bound every workload, use timeouts, and never leave a context or process running.
- Anything that needs root (umr, KFD debug traps, debugfs register reads) is investigated and documented, never forced. No sudo.
- If the other agent's graphics work resumes (watch for `aquarium` or `copilot` GPU processes using `/dev/dri`), stop GPU experiments and report.

## Live GPU rules (wave 7+, full GPU integration approved by the owner)

- **Serialize GPU use across lanes:** wrap every live GPU run in `flock -w 600 /tmp/kdb-gpu.lock <cmd>`. Hold the lock only while the GPU workload actually runs.
- **Fail-closed guard before every launch.** Abort if any process holding `/dev/kfd` or a render node is in D state, or if a kfd/amdgpu-related task is in D state for 2 or more consecutive samples taken 1 s apart. Ordinary `events_unbound`/`kcryptd`/`btrfs`/`ttm` kworker transients are not stop conditions.
- **Never SIGKILL** a process holding `/dev/kfd` or a DBG_TRAP. Terminate with SIGTERM or SIGINT, wait gracefully, and report a hang instead of escalating.
- **Respect the kernel-hazard table** (`tools/defogger/target/kfd/hazard.asm`, docs/defogger/gpu-waves.md). Known oops paths are refused, never retried. In particular, DBG_TRAP SUSPEND_QUEUES on gfx1032 under Linux 7.2.x oopses.
- **If a kernel oops, GPU fault storm, or wedge occurs:** stop all live work immediately, record evidence (`journalctl -k -b`), and report. Do not attempt recovery.
- **Clocks and power:** profiling may use the unprivileged, context-scoped stable-pstate ioctl, which reverts when the context closes. Never write sysfs or debugfs, and never change module parameters.

## GPU profiling freeze (2026-12-01 incident)

- **Partly lifted:** issue #4 is fixed (Mesa-aligned reserved-VMID routing, plus teardown and guards). It was verified live on the iGPU (gfx1036) on 2026-12-01: SQTT 30,055 tokens with 0 lost, SPM 407 samples with 0 overflow, and 0 kernel faults, resets or VRAM loss. Live SPM/SQTT is now allowed **only on non-display GPUs**: Defogger refuses a GPU with a connected display, and requires `KDB_GPU_PROFILING_ACK=issue-4-fixed`. The display GPU remains off-limits for profiling.
- **Incident:** SPM ring writes from the RLC landed in VMID 0 (the kernel GPU address space) at VA 0x8600000. The GPU hung, and the mode1 reset failed with -62. The display GPU (Navi 22, which runs Hyprland) died, and the OS crashed.
- **Earlier incident, misreported:** the 13:33 gpuperf run also triggered a ring timeout plus a GPU reset with VRAM lost. That was reported as only page faults.
- **Live-test fault check:** it must also fail on `ring .* timeout`, `GPU reset`, and `VRAM is lost` lines in `journalctl -k`, not only on `page fault`.
- **Display GPU:** live experiments that program privileged or perf engines run on the iGPU (gfx1036) only. Never use the GPU that drives the display until a change has been proven on the iGPU.

## Worktree workflow

- Do not edit the shared main checkout directly while parallel lanes are active; create a dedicated worktree and branch from `main` (or the active integration branch):
  `git worktree add ../sapphire-wt/<lane> -b defogger-<lane> main`
- Build the native host assembler (`HOST_ABI` auto-detects `sysv_x64` / `aapcs64`):
  `nice -n 10 make sapphire`
  Never commit `./sapphire` or build artifacts.
- Commit small and often, with scoped subjects (e.g. `defogger/trace: ...`) and the trailer `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>`.
- Stay inside the files your lane owns. Any exception must be minimal and called out in your report.

## Engineering invariants

- Ship only pure Sapphire assembly: no C and no libc. Go is allowed only in `tools/gpu-specgen`, and Python only in test harnesses.
- Never cover up a bug. No sleeps, retries, heuristics or workarounds: investigate to the root and fix it cleanly. If the root cause is an assembler or advisor gap, fix it in `src/` with tests and keep the self-host fixed point (`tests/test_selfhost.sh`).
- Never widen a contract (`stack_max`, clobbers, outputs) to make the gate pass. Fix the code. A contract may change only if it was genuinely wrong, and then it must be proven as tight as possible.
- Unknown stays unknown. Keep evidence classes distinct: exact, sampled, inferred and unavailable.
- Deterministic outputs: the same inputs produce the same bytes.

## Done criteria

- Your new suite passes, and so does the full gate: `nice -n 10 make test-defogger` (or `nice -n 10 make -f tools/defogger/build.mk test-defogger`). That target runs all 29 Defogger suites via `tools/run_suites.py --tier defogger`, including `tests/defogger/test_advise_gate.sh` (`sapphire check --contracts` over all 37 entry points). Register any new entry point in the gate.
- If you touched `src/`, these also pass: `tests/test_selfhost.sh`, `tests/verify_oracle.sh`, `tests/test_privisa.sh`, `tests/test_std.sh`, `tests/test_obj.sh`, `tests/test_abi.sh`, `tests/test_simd.sh`, `tests/test_advise_callbacks.sh` and `tests/test_imports.sh` (or `make check`).
- Before finishing, merge the integration branch into your branch, re-run the full gate, and resolve any integration breakage yourself.
- Clean up: delete every artifact you created (binaries, logs, traces, `/tmp` directories, `./sapphire`) and make sure no processes you started are still running. Then remove your worktree with `git worktree remove ../sapphire-wt/<lane>`; keep the branch.
- Final report: branch, commits, what works (test summary), measured numbers, limitations, out-of-lane changes, and assembler bugs found or fixed.
