# kdb implementation lane rules

These rules apply to every parallel implementation lane.

## Shared machine

- The main checkout `/home/sky/Projects/kyogre` is shared with live GPU and graphics work. Never edit, build, `make`, check out, stash or commit there.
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

## Worktree workflow

- The integration branch `kdb` is checked out at `/home/sky/Projects/kyogre-wt/kdb`. Do not edit it.
- Create your own worktree and branch:
  `git -C /home/sky/Projects/kyogre-wt/kdb worktree add /home/sky/Projects/kyogre-wt/<lane> -b kdb-<lane> kdb`
- Build the assembler from your branch:
  `mkdir -p bootstrap && ln -sf /home/sky/Projects/kyogre/bootstrap/kyogre bootstrap/kyogre && nice -n 10 make kyogre`
  Never commit `./kyogre` or the symlink.
- Commit small and often, with scoped subjects and the trailer `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>`.
- Stay inside the files your lane owns. Any exception must be minimal and called out in your report.

## Engineering invariants

- Ship only pure Kyogre assembly: no C and no libc. Go is allowed only in `tools/gpu-specgen`, and Python only in test harnesses.
- Never cover up a bug. No sleeps, retries, heuristics or workarounds: investigate to the root and fix it cleanly. If the root cause is an assembler or advisor gap, fix it in `src/` with tests and keep the self-host fixed point (`tests/test_selfhost.sh`).
- Never widen a contract (`stack_max`, clobbers, outputs) to make the gate pass. Fix the code. A contract may change only if it was genuinely wrong, and then it must be proven as tight as possible.
- Unknown stays unknown. Keep evidence classes distinct: exact, sampled, inferred and unavailable.
- Deterministic outputs: the same inputs produce the same bytes.

## Done criteria

- Your new suite passes, and so does the full gate: `nice -n 10 make -f tools/kdb/build.mk test-kdb`. That target starts with `tests/kdb/test_advise_gate.sh` (`kyogre advise --strict --contracts` over every entry point). Register any new entry point in the gate.
- If you touched `src/`, these also pass: `tests/test_selfhost.sh`, `verify_oracle.sh`, `test_privisa.sh`, `test_std.sh`, `test_obj.sh`, `test_abi.sh`, `test_simd.sh`, `test_advise_callbacks.sh` and `test_imports.sh`.
- Before finishing, `git merge kdb` into your branch, re-run the full gate, and resolve any integration breakage yourself.
- Clean up: delete every artifact you created (binaries, logs, traces, `/tmp` directories, `./kyogre`, the symlink) and make sure no processes you started are still running. Then remove your worktree with `git -C /home/sky/Projects/kyogre-wt/kdb worktree remove /home/sky/Projects/kyogre-wt/<lane>`; keep the branch.
- Final report: branch, commits, what works (test summary), measured numbers, limitations, out-of-lane changes, and assembler bugs found or fixed.
