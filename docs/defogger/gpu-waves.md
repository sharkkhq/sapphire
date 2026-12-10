# Defogger AMDKFD Wave Debugger (`tools/defogger/target/kfd/`)

Pure Sapphire x86-64 assembly AMDKFD 1.23 wave-debugging backend for AMD RDNA2 (GFX10.3: `gfx1032` Navi 22 and `gfx1036` Raphael), following the ordered plan in `docs/defogger/research/gpu-live.md` §6.B.

## 1. Module Architecture

| File | Responsibility | OS Calls |
|---|---|---|
| `tools/defogger/target/kfd/abi.asm` | KFD 1.23 UAPI ioctl numbers, structs (with compile-time `assert`s), exception masks, capability flags, and GFX10.3 CWSR layout constants | None |
| `tools/defogger/target/kfd/sys.asm` | Thin Linux x86-64 syscalls (`openat`, `close`, `ioctl`, `pipe2`, `poll`, `read`, `clock_gettime(CLOCK_MONOTONIC)`) | Linux syscalls |
| `tools/defogger/target/kfd/cwsr.asm` | Freestanding GFX10.3 CWSR context-save-area header validation, control-stack iteration, downward wave-area addressing, and HWREG/SGPR decoding | None (100% offline testable) |
| `tools/defogger/target/kfd/hazard.asm` | Declarative device/kernel hazard table (`gfx_target`, `uname` version range, op, doc anchor) refusing known kernel oops/deadlock combinations before the ioctl | None (100% offline testable) |
| `tools/defogger/target/kfd/signal.asm` | Alternate-stack (`sigaltstack`) async-signal-safe termination and crash handlers running `kfd_detach()` before exit | Linux `sigaltstack`/`rt_sigaction` |
| `tools/defogger/target/kfd/client.asm` | `KfdSession` lifecycle (`kfd_attach`, `kfd_detach`), `uname` probing, hazard enforcement, device/queue snapshots, `SUSPEND_QUEUES`/`RESUME_QUEUES`, wave launch mode/override, debug event queries, tracee memory reads (`process_vm_readv` with `PTRACE_PEEKDATA` fallback), and CWSR wave loading | KFD ioctl + ptrace + uname |
| `tools/defogger/target/kfd/wave_inspect.asm` | Unified wave inspection (`info threads`, `regs [hex\|f32\|i32] [all]`, `where`, `list`, `disas`) over `GpuWaveEntity` with `.defogger` `SHADER_RANGES`/`SHADER_REGS` annotations | stdout via `io.asm` |
| `tools/defogger/target/kfd/commands.asm` | `gpu` CLI command registration and handlers, interactive `--unsafe-known-kernel-bug` confirmation (refused in batch/script mode), `.defogger` GPU shader provenance, wired to `tools/defogger/arch/gpu/rdna/` | stdout via `io.asm` |

*(Shader breakpoints, single-step, and hardware watchpoint modules `trap.asm`, `break.asm`, and `break_cmd.asm` are documented in [`gpu-breakpoints.md`](gpu-breakpoints.md).)*

## 2. CLI Commands

| Command | Action |
|---|---|
| `gpu attach [pid]` | Opens `/dev/kfd`, queries `GET_VERSION`, creates a nonblocking notification pipe (`pipe2`), calls `DBG_TRAP ENABLE`, and populates `GET_DEVICE_SNAPSHOT`. Defaults to the currently attached CPU target PID. |
| `gpu detach` | Mandatory cleanup: resumes any suspended queues, restores wave launch mode to `NORMAL`, calls `DBG_TRAP DISABLE`, and closes the notification pipe and `/dev/kfd`. Also called automatically on `defogger` normal exit. |
| `gpu info` | Prints KFD version, `kfd_runtime_info` (`runtime_state`, `ttmp_setup`), all devices from `GET_DEVICE_SNAPSHOT`, and all queues from `GET_QUEUE_SNAPSHOT`. |
| `gpu suspend [queue_id] [--unsafe-known-kernel-bug]` | Suspends all queues (or a specific `queue_id`) via `DBG_TRAP SUSPEND_QUEUES`, tracking suspended IDs for mandatory resume on detach. Checks the declarative hazard table (`hazard.asm`) before the ioctl and refuses known-oops combinations (e.g. `gfx_target 100301` on Linux 7.2.x). `--unsafe-known-kernel-bug` prints the hazard, requires typing `yes` on a tty in interactive mode, and is unconditionally refused in batch/script/non-tty mode. |
| `gpu resume [queue_id]` | Resumes suspended queues via `DBG_TRAP RESUME_QUEUES`. |
| `gpu mode <normal\|halt\|debug>` | Sets wave launch mode (`0=NORMAL`, `1=HALT`, `3=DEBUG`) via `DBG_TRAP SET_WAVE_LAUNCH_MODE`. |
| `gpu events` | Drains pending exceptions via `DBG_TRAP QUERY_DEBUG_EVENT` until `-EAGAIN`. |
| `gpu waves` | Refreshes `GET_QUEUE_SNAPSHOT`, reads each queue's CWSR header/control stack/HWREGs/SGPRs from tracee memory, and prints the saved wave table (with `src=<file>:<line>` when `.defogger` GPU provenance is mapped via `gpu shader`). |
| `gpu wave <id> regs` | Prints HWREGs (`PC`, `EXEC`, `VCC`, `STATUS`, `TRAPSTS`, `MODE`, `M0`), `s0..s15`, and `v0..v3` lane 0 from the wave's saved context area. |
| `gpu wave <id> disas [n]` | Reads shader bytes at `wave.pc` from tracee memory and decodes up to `n` (default 8, max 16) RDNA2 instructions using `tools/defogger/arch/gpu/rdna/`, annotating each instruction with `; <file>:<line>` when `.defogger` GPU provenance is mapped. |
| `gpu shader <name\|id> <gpu_va>` | Registers a `.defogger` shader (loaded via `-g <file.defogger>`) at runtime GPU address `gpu_va` so `gpu waves` and `gpu wave <id> disas` map live wave PCs to source file and line. |

## 3. GFX10.3 CWSR Context Save Area Format

Sources cited:
- Linux 7.2.15 `include/uapi/linux/kfd_ioctl.h` (`struct kfd_context_save_area_header`)
- Linux `drivers/gpu/drm/amd/amdkfd/cwsr_trap_handler_gfx10.asm` (`CHIP_SIENNA_CICHLID` / GFX10.3)
- Linux `drivers/gpu/drm/amd/amdkfd/kfd_mqd_manager_v10.c` (`get_wave_state`)
- ROCm/ROCdbgapi `src/architecture.cpp` (`gfx10_architecture_t::cwsr_record_t`) and `src/queue.cpp`

Layout starting at `ctx_save_restore_address`:
1. **Header (40 bytes at `+0`):** `control_stack_offset`, `control_stack_size`, `wave_state_offset`, `wave_state_size`, `debug_offset`, `debug_size`, `err_payload_addr`, `err_event_id`.
2. **Control stack:** `[base + control_stack_offset .. base + control_stack_offset + control_stack_size)`. Must be contiguous with wave area (`control_stack_end == wave_area_begin`).
   - Dwords `0..1` are skipped (2 PM4 header words).
   - Bit 30 set: event record (1 dword, skipped).
   - Bit 31 set: state record (2 dwords on GFX10: `state0`, `state1`):
     - `w32 = state0[24]` (`lane_count = w32 ? 32 : 64`)
     - `vgpr_count = (1 + state0[5:0]) * (w32 ? 8 : 4)`
     - `lds_size = state0[17:10] * 512` (present on `first_wave` only)
     - `shared_vgpr_count = state0[29:26] * 8`
   - Otherwise: wave record (`scoreboard_id = w[9:0]`, `first_wave = w[12]`, `se_id = w[25:24]`, `last_wave = w[29]`).
3. **Wave save area (grows downward from `base + wave_state_offset` to `wave_area_end - wave_state_size`):**
   - LDS (`lds_size` bytes if `first_wave`, else 0)
   - HWREG + TTMP block (`128` bytes): `M0@+0x00`, `PC_LO@+0x04`, `PC_HI@+0x08` (48-bit PC; bit 31 `S_SAVE_PC_HI_FIRST_WAVE_MASK` masked off), `EXEC_LO@+0x0C`, `EXEC_HI@+0x10`, `STATUS@+0x14`, `TRAPSTS@+0x18`, `XNACK_MASK@+0x1C`, `MODE@+0x20`, `FLAT_SCRATCH_LO@+0x24`, `FLAT_SCRATCH_HI@+0x28`, `TTMP0..15@+0x40..+0x7C`
   - SGPR block (`512` bytes = 128 dwords; `vcc_lo = s106`, `vcc_hi = s107`)
   - Shared VGPR block (`shared_vgpr_count * 128` bytes)
   - VGPR block (`vgpr_count * lane_count * 4` bytes)

## 4. Mandatory Cleanup, Signal Handlers, and Watchdog Design

- **Normal exit:** On every normal exit path (`quit`, `gpu detach`, `defogger` exit), `kfd_detach()` executes in strict order:
  1. `RESUME_QUEUES` for all tracked suspended queue IDs;
  2. `SET_WAVE_LAUNCH_MODE(NORMAL)` if modified;
  3. `DBG_TRAP DISABLE`;
  4. `close(pipe_r)`, `close(pipe_w)`, `close(kfd_fd)`.
- **Signal handlers (`tools/defogger/target/kfd/signal.asm`):** `defogger` installs a 16 KiB alternate signal stack (`sigaltstack`) and `rt_sigaction` (`SA_RESTORER | SA_ONSTACK | SA_RESETHAND`) handlers for both termination signals (`SIGTERM`, `SIGINT`, `SIGHUP`, `SIGPIPE`) and fatal synchronous signals (`SIGSEGV`, `SIGBUS`, `SIGFPE`, `SIGILL`, `SIGABRT`). The handler runs the exact same async-signal-safe `kfd_detach()` finally-path (guarded against re-entrancy and masking all handled signals) before calling `exit_group(128 + signum)`. Verified offline via mock `KfdOpsVtable` in `tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm`.
- **Declarative device/kernel hazard guard (`tools/defogger/target/kfd/hazard.asm`):** Before issuing `DBG_TRAP SUSPEND_QUEUES` or `kill` (SIGKILL of a tracee while `DBG_TRAP` is active), `defogger` matches the host `uname(2)` release and target device `gfx_target_version` against a declarative rule table (`KfdHazardRule`) and refuses known kernel-oops / deadlock combinations with the hazard summary and doc anchor below. For Kernel Hazard #2 (`gfx1032` `SUSPEND_QUEUES` under Linux 7.2.x, marked `KFD_HAZARD_FLAG_UNLESS_ALL_VM`), `defogger` allows suspend **only** when it has complete ptrace syscall-stop observation from before the debuggee's first `/dev/kfd` open (`drm_trace.asm`, recording `AMDKFD_IOC_ACQUIRE_VM` `0x40084b15` exit `ret == 0` per `gpu_id`) covering every device in `GET_DEVICE_SNAPSHOT`; late attach fails closed because Linux 7.2.15 exposes no sound userspace proof of `pdd->drm_priv != NULL`. `gpu suspend --unsafe-known-kernel-bug` is refused in batch/script/non-tty mode and requires explicit interactive `yes` confirmation on a tty. `kill` is refused while `DBG_TRAP` is active on Linux 7.2.x until `gpu detach` is run.
- **Interactive warning:** `gpu attach` prints a prominent warning on stdout advising against `SIGKILL` while `DBG_TRAP` is active.
- **Watchdog design options (evaluated; no kernel changes):**
  1. *`PR_SET_PDEATHSIG(SIGTERM)` on spawned inferior:* Useful when `defogger` spawns the inferior directly so the inferior receives a catchable `SIGTERM` if `defogger` dies, allowing the inferior to run `DESTROY_QUEUE` and `close(/dev/kfd)`. Does **not** help when `defogger` attaches to an external PID or if the inferior is already stopped in `ptrace` when `defogger` receives `SIGKILL`.
  2. *`PTRACE_O_EXITKILL` on tracee:* Causes the kernel to send `SIGKILL` to the tracee immediately when the tracer dies, which **does not avoid** the `kfd_process_notifier_release` deadlock below because the tracer and tracee enter KFD/mm teardown concurrently while `DBG_TRAP` is still enabled.
  3. *Helper supervisor process holding a pipe to `defogger`:* Cannot issue `DBG_TRAP DISABLE` for another process's `kfd` attachment unless the helper itself owns `/dev/kfd` and the `ptrace` relationship, and still cannot protect against `SIGKILL` of the helper.
  4. *Conclusion:* In userspace, catching all catchable termination/crash signals on an alternate stack (implemented in `signal.asm`) plus never using `SIGKILL` in test harnesses (implemented in `tests/defogger/test_kfd.sh`) is the soundest mitigation without a kernel fix in `amdkfd`.

## 5. Kernel Hazards (tracked in sharkkhq/sapphire#1, #2, #3)

<a id="kernel-hazard-1-sigkill-deadlock"></a>
### Kernel Hazard #1 (#2): `SIGKILL` of `DBG_TRAP` Debugger Wedges `kfd_process_notifier_release` / `synchronize_srcu`

#### Summary
`SIGKILL`ing an unprivileged `ptrace` debugger while `AMDKFD_IOC_DBG_TRAP` (`KFD_IOC_DBG_TRAP_ENABLE`) is active on a tracee with an active KFD compute queue wedges the exiting debugger in uninterruptible sleep (`D` state) inside `kfd_process_notifier_release`, leaves the tracee as a `Z`-state zombie, and blocks all subsequent `/dev/kfd` closes system-wide in `synchronize_srcu` (requiring a reboot to clear).

### Environment
- **Kernel:** `Linux 7.2.15-4-omarchy #1 SMP PREEMPT_DYNAMIC Sun, 22 Nov 2026 15:33:45 +0000 x86_64`
- **Driver:** `amdgpu` (`srcversion: 94894CC57CFE990FF3B51B3`), `CONFIG_HSA_AMD=y`, `CONFIG_HSA_AMD_SVM=y`, `CONFIG_SECURITY_YAMA=y` (`ptrace_scope=1`), `cwsr_enable=1`, `sched_policy=0`, `queue_preemption_timeout_ms=9000`
- **KFD ABI version:** `1.23` (`AMDKFD_IOC_GET_VERSION`)
- **GPUs present:**
  - Node 1: `0000:03:00.0`, PCI `1002:73df` rev `c1` (Navi 22 / RX 6700 XT, GC `10.3.2`, KFD `gpu_id=57311`, `gfx_target_version=100301`, MEC fw `0x86`, RLC fw `0x4a`)
  - Node 2: `0000:12:00.0`, PCI `1002:164e` rev `c1` (Raphael 610M, GC `10.3.6`, KFD `gpu_id=6471`, `gfx_target_version=100306`, MEC fw `0x1c`, RLC fw `0x1f`)
- **Privileges:** Unprivileged user (`uid=1000`, `CapEff=0`, `CapPrm=0`), `/dev/kfd` and `/dev/dri/renderD128` mode `0666`.

### Minimal Reproduction Sequence
1. **Inferior (PID A):**
   - `prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY)`
   - `open("/dev/kfd", O_RDWR|O_CLOEXEC)` and `open("/dev/dri/renderD128", O_RDWR|O_CLOEXEC)`
   - `AMDKFD_IOC_ACQUIRE_VM(drm_fd, gpu_id=57311)`
   - `AMDKFD_IOC_RUNTIME_ENABLE(mode_mask = ENABLE | TTMP_SAVE)`
   - `AMDKFD_IOC_ALLOC_MEMORY_OF_GPU` + `MAP_FIXED mmap(drm_fd)` + `AMDKFD_IOC_MAP_MEMORY_TO_GPU` for ring (4 KiB), EOP (4 KiB), `wptr` (4 KiB), `rptr` (4 KiB), CWSR (`13983744` B), and shader/work buffer (64 KiB)
   - `AMDKFD_IOC_CREATE_QUEUE(queue_type=KFD_IOC_QUEUE_TYPE_COMPUTE, cwsr_size=13942784, ctl_stack_size=16384)` -> `queue_id=0`
   - `mmap` 8192-byte doorbell aperture from `/dev/kfd`, write PM4 packets to ring, write `wptr` and ring doorbell, poll completion fence.
2. **Debugger (PID B):**
   - `ptrace(PTRACE_ATTACH, PID_A)` + `wait4`
   - `open("/dev/kfd", O_RDWR|O_CLOEXEC)`
   - `pipe2(pfds, O_NONBLOCK|O_CLOEXEC)`
   - `AMDKFD_IOC_DBG_TRAP(pid=PID_A, op=KFD_IOC_DBG_TRAP_ENABLE, dbg_fd=pfds[1], exception_mask=KFD_EC_MASK_DEFAULT)`
   - `AMDKFD_IOC_DBG_TRAP(op=GET_DEVICE_SNAPSHOT)`, `GET_QUEUE_SNAPSHOT`, `QUERY_DEBUG_EVENT`, `SUSPEND_QUEUES`
3. **Trigger:** Send `SIGKILL` to PID B (and PID A) while `DBG_TRAP_ENABLE` is active (e.g. parent harness timeout).

### Observed Kernel State (`ps -eo pid,stat,wchan:24,comm`)
*(Verbatim capture from the 2026-12-01 incident, when Defogger's binary name was `kdb`.)*
```text
992030 ZN   -                        kfd_compute <defunct>
992032 DN   kfd_process_notifier_rel kdb
999300 DN   synchronize_srcu         kfd_idle      (subsequent unrelated /dev/kfd open+close)
999301 DN   synchronize_srcu         kdb           (subsequent unrelated /dev/kfd open+close)
1001281                              kworker       (wedged worker)
```

### Expected vs. Actual Behavior
- **Expected:** When the debugger process exits via `SIGKILL`, `amdkfd` tears down the debug session cleanly (disabling `DBG_TRAP` / resuming or evicting queues within `queue_preemption_timeout_ms=9000`), releases the SRCU/process lock, and allows both processes to exit and subsequent `/dev/kfd` clients to proceed.
- **Actual:** PID `992032` remains permanently stuck in `D` state inside `kfd_process_notifier_release` past `queue_preemption_timeout_ms` (>10 minutes), PID `992030` remains a `ptrace` zombie (`ZN`), and every subsequent process that opens and closes `/dev/kfd` blocks permanently in `D` state inside `synchronize_srcu`.

<a id="kernel-hazard-2-gfx1032-suspend-oops"></a>
### Kernel Hazard #2 (#1): Kernel NULL-Pointer Dereference in `suspend_queues+0x6d8` on Multi-GPU Non-MES `gfx1032` (`CR2=0x88`)

#### Summary
On a multi-GPU host (`p->n_pdds == 2`: `pdds[0]` = `gfx1032`/`gpu_id=57311`, `pdds[1]` = `gfx1036`/`gpu_id=6471`), issuing `AMDKFD_IOC_DBG_TRAP` (`KFD_IOC_DBG_TRAP_SUSPEND_QUEUES`) against a process that created a queue on `pdds[0]` without calling `AMDKFD_IOC_ACQUIRE_VM` on `pdds[1]` triggers a supervisor NULL-pointer dereference (`CR2=0x88`, `RDX=0`) inside `suspend_queues+0x6d8/0x800 [amdgpu]`, killing the debugger in kernel mode with IRQs disabled (`taint=128`), wedging the debugger in `D`-state inside `kfd_process_notifier_release_internal`, and stranding the tracee in `ptrace_stop` until reboot.

#### Exact Ioctl Sequence (Reproducer)
1. **Inferior (`kfd_spin 1`, PID `67160`):**
   - `open("/dev/kfd")` + `open("/dev/dri/renderD128")` + `close(dup(drm_fd))`
   - `AMDKFD_IOC_ACQUIRE_VM(drm_fd=renderD128, gpu_id=57311)` (only node 1; node 2 `pdds[1]->drm_priv` remains `NULL`)
   - `AMDKFD_IOC_RUNTIME_ENABLE(ENABLE | TTMP_SAVE)`
   - Allocate/map GTT BOs with `EXECUTABLE` and `AMDKFD_IOC_CREATE_QUEUE` (PM4 compute queue `qid=0` on `gpu_id=57311`)
   - Ring doorbell to start a bounded RDNA2 compute shader spin loop.
2. **Debugger (`defogger`, PID `67161`):**
   - `ptrace(PTRACE_SEIZE, 67160)` + `PTRACE_INTERRUPT`
   - `open("/dev/kfd")` -> `AMDKFD_IOC_GET_VERSION` -> `pipe2` -> `AMDKFD_IOC_DBG_TRAP(ENABLE)` -> `GET_DEVICE_SNAPSHOT`
   - `AMDKFD_IOC_DBG_TRAP(QUERY_DEBUG_EVENT)` (drains `EC_QUEUE_NEW`)
   - `AMDKFD_IOC_DBG_TRAP(GET_QUEUE_SNAPSHOT)` -> `AMDKFD_IOC_DBG_TRAP(SUSPEND_QUEUES, queue_ids=[0])` -> **immediate kernel oops**.

#### Kernel Oops & Call Trace (`journalctl -k -b -1`, `Dec 01 12:50:38`)
*(Verbatim kernel log capture; `Comm: kdb` was Defogger's pre-rebrand binary name.)*
```text
Dec 01 12:50:38 sky-home kernel: BUG: kernel NULL pointer dereference, address: 0000000000000088
Dec 01 12:50:38 sky-home kernel: #PF: supervisor read access in kernel mode
Dec 01 12:50:38 sky-home kernel: #PF: error_code(0x0000) - not-present page
Dec 01 12:50:38 sky-home kernel: Oops: Oops: 0000 [#1] SMP NOPTI
Dec 01 12:50:38 sky-home kernel: CPU: 7 UID: 1000 PID: 67161 Comm: kdb Not tainted 7.2.15-4-omarchy #1 PREEMPT(full)
Dec 01 12:50:38 sky-home kernel: RIP: 0010:suspend_queues+0x6d8/0x800 [amdgpu]
Dec 01 12:50:38 sky-home kernel: Code: 74 b4 4c 21 8f c8 00 00 00 eb ab 49 8b 87 38 01 00 00 48 8b 78 08 e8 77 ce fc ff 49 8b 04 24 49 8b 94 24 18 01 00 00 8b 48 28 <48> 8b b2 88 00 00 00 ba 02 00 00 00 48 8b 78 08 e8 73 98 cd ff e9
Dec 01 12:50:38 sky-home kernel: RDX: 0000000000000000 R12: ffff8f358177ec00 R15: ffff8f358ec16400 CR2: 0000000000000088
Dec 01 12:50:38 sky-home kernel: Call Trace:
Dec 01 12:50:38 sky-home kernel:  <TASK>
Dec 01 12:50:38 sky-home kernel:  ? amdgpu_device_rreg+0x7c/0x130 [amdgpu]
Dec 01 12:50:38 sky-home kernel:  kfd_ioctl_set_debug_trap+0x44a/0x6f0 [amdgpu]
Dec 01 12:50:38 sky-home kernel:  kfd_ioctl+0x303/0x5f0 [amdgpu]
Dec 01 12:50:38 sky-home kernel:  __x64_sys_ioctl+0xb9/0xf0
Dec 01 12:50:38 sky-home kernel:  do_syscall_64+0xaa/0x630
Dec 01 12:50:38 sky-home kernel:  entry_SYSCALL_64_after_hwframe+0x76/0x7e
Dec 01 12:50:38 sky-home kernel:  </TASK>
Dec 01 12:50:38 sky-home kernel: note: kdb[67161] exited with irqs disabled
```

#### Exact Root Cause (Linux v7.2.15 Source + Disassembly Proof)
In `drivers/gpu/drm/amd/amdkfd/kfd_device_queue_manager.c:3651-3691`, `suspend_queues()` iterates `for (i = 0; i < p->n_pdds; i++)`:
```c
if (!per_device_suspended) {
    dqm_unlock(dqm);
    mutex_unlock(&p->event_mutex);
    if (total_suspended) {
        amdgpu_amdkfd_debug_mem_fence(dqm->dev->adev);
        /* Heavy-weight TLB flush after MES suspends queues */
        kfd_flush_tlb(pdd);
    }
    continue;
}
```
1. On `i = 0` (`p->pdds[0]` = `gfx1032`, non-MES HWS), `per_device_suspended = 1`, `execute_queues_cpsch()` succeeds, and `total_suspended` becomes `1`.
2. On `i = 1` (`p->pdds[1]` = `gfx1036`, no queues and `pdd->drm_priv == NULL`), `per_device_suspended == 0`, so control enters `if (!per_device_suspended)` and tests the **cross-device** `total_suspended` (1!) instead of a per-device MES count (`per_device_mes_suspended` / `is_mes`).
3. It therefore executes the MES-only TLB flush `kfd_flush_tlb(pdd)` (`kfd_priv.h:1567`) on `p->pdds[1]`, which calls `drm_priv_to_vm(pdd->drm_priv)` on `NULL`. The crashing instruction sequence matches byte-for-byte:
   - `mov rax, [r12]` (`pdd->dev`), `mov rdx, [r12+0x118]` (`pdd->drm_priv == 0`), `mov ecx, [rax+0x28]` (`xcc_mask`), **`mov rsi, [rdx+0x88]`** (`CR2=0x88` NULL deref), `mov edx, 2` (`TLB_FLUSH_HEAVYWEIGHT`), `call amdgpu_vm_flush_compute_tlb`.
4. **Why `gfx1036` (node 2) worked while `gfx1032` (node 1) oopsed:** `gfx1036` is `p->pdds[1]` (the last PDD), so `total_suspended` was still `0` during `i = 0` and the loop ended immediately after `i = 1`.
5. **Why `libhsakmt` avoids it & verified userspace mitigation (Wave 7 Lane F):** `libhsakmt`'s `hsaKmtAcquireSystemProperties()` calls `AMDKFD_IOC_ACQUIRE_VM` on **every** GPU in the topology so `pdd->drm_priv` is never `NULL`. `kfd_spin.asm` and `kfd_gpubreak_fixture.asm` now read dynamic per-boot `gpu_id`s from `/sys/class/kfd/kfd/topology/nodes/{1,2}/gpu_id` and fail-closed `ACQUIRE_VM` on **both** KFD GPU nodes before creating any queue.
   - **Live verification on `gfx1032` (Linux 7.2.15, 2026-12-01):** Under `flock -w 600 /tmp/kdb-gpu.lock` with all preconditions green (`taint=0`, 0 `BUG:` journal lines, 0 D-state tasks, 0 `/dev/kfd` holders), `kfd_spin 1` (`pid=113573`, `gpu_id=57311`, `queue=0`) + `defogger` PTY interactive `gpu suspend --unsafe-known-kernel-bug` succeeded cleanly: `gpu: suspended queues=1`, `waves=1`, `wave 0 pc=0x00007f70a719c080` (`src=tests/defogger/fixtures/kfd/kfd_spin.asm:65`), `regs` + 6-insn RDNA2 `disas` + `thread w0` + `where`, `gpu: resumed queues=1`, `gpu: detached`, `SPIN_DONE iters=3453313 done=444f4e45`, `taint=0`, 0 `amdgpu`/`kfd` kernel log messages.
   - **Sound narrowed hazard guard (no heuristics):** `defogger` narrows Rule 0 with `KFD_HAZARD_FLAG_UNLESS_ALL_VM`, allowing `SUSPEND_QUEUES` on `gfx1032` / Linux 7.2.x **only** when `kfd_verify_observed_vms()` proves both: (1) `defogger` launched/traced the debuggee under ptrace since before its first `/dev/kfd` open (`kfd_obs_complete == 1`, tracked by `tools/defogger/target/linux/drm_trace.asm`), and (2) `AMDKFD_IOC_ACQUIRE_VM` (`0x40084b15`) returned `0` for every `gpu_id` present in `GET_DEVICE_SNAPSHOT`. Any failed `ACQUIRE_VM` (`ret != 0`), missing node, or late attach (`kfd_obs_complete == 0`) fails closed and refuses suspend with an explanation of the evidence required.
   - **Why late-attach userspace alternatives are unsound on Linux 7.2.15:** Inspected `drivers/gpu/drm/amd/amdkfd/kfd_process.c` (`kfd_create_process_sysfs`, `kfd_process_device_init_vm`) and `kfd_debug.c` (`kfd_dbg_trap_device_snapshot`): `GET_DEVICE_SNAPSHOT` and `/sys/class/kfd/kfd/proc/<pid>/{pasid,vram_<gpuid>,sdma_<gpuid>}` are created for every `p->pdds[i]` on `/dev/kfd` open before `ACQUIRE_VM`; `/proc/<pid>/fdinfo/*` shows `drm-driver: amdgpu` and per-file `pasid` as soon as `/dev/dri/renderD*` is opened even if `ACQUIRE_VM` was never called (and is therefore NOT used as an allow-path). Thus complete ptrace syscall observation is the only sound userspace proof of `pdd->drm_priv != NULL` on Linux 7.2.15.

#### Post-Oops State & Userspace Cleanup Boundary (Correction of Record)
When this oops occurred during Wave 6 validation, **PID `67161` (`defogger`) remained wedged in `DN` (`kfd_process_notifier_release_internal`) and PID `67160` (`kfd_spin 1`) remained stranded in `tN` (`ptrace_stop`, holding `/dev/kfd`) with kernel taint `128`** until the host was rebooted. Once a kernel oops kills the tracer in kernel mode and wedges its exit path in `D`-state, userspace **cannot** detach `ptrace`, wake `t`-state `kfd_spin`, or reap either process (and `SIGKILL` has no effect on `D`-state tasks). `tests/defogger/test_kfd.sh` now installs `SIGTERM`/`SIGINT` handlers so its `finally:` block always runs on harness abort, writes the exit flag to `kfd_spin`, reaps the inferior whenever the tracer is not wedged, and explicitly reports the un-reapable `D`-state/`ptrace_stop` condition if a kernel oops occurs.

## 6. Empirical Host Verification Matrix (Linux 7.2.15, KFD 1.23)

| Step / Operation | `gfx1032` (Node 1, `gpu_id=57311`, `renderD128`, KFD target `100301`) | `gfx1036` (Node 2, `gpu_id=6471`, `renderD129`, KFD target `100306`) | Notes / Errno |
|---|---|---|---|
| `/dev/kfd` open + `GET_VERSION` | **PASS** (`1.23`) | **PASS** (`1.23`) | Unprivileged, no root |
| `DBG_TRAP ENABLE` (untraced child) | Refused (`EPERM=1`) | Refused (`EPERM=1`) | Expected: ptrace relationship required |
| `DBG_TRAP ENABLE` (ptraced child) + `DISABLE` | **PASS** (`ret=0`) | **PASS** (`ret=0`) | Verified via `defogger` + `kfd_idle` |
| `GET_DEVICE_SNAPSHOT` | **PASS** (`simd=80, cap=0x2803a280, dbg=0x5d7`) | **PASS** (`simd=4, cap=0x2843a280, dbg=0x5d7`) | Both nodes returned accurately |
| `ACQUIRE_VM` + `GET_PROCESS_APERTURES_NEW` | **PASS** (`gpuvm=[0x10000..0x7fffffffffff]`) | **PASS** (`gpuvm=[0x10000..0x7fffffffffff]`) | — |
| `RUNTIME_ENABLE(ENABLE \| TTMP_SAVE)` | **PASS** (`runtime_state=1, ttmp_setup=1`) | **PASS** | Must precede `CREATE_QUEUE` |
| `ALLOC_MEMORY_OF_GPU` + `MAP_FIXED mmap` + `MAP_MEMORY_TO_GPU` | **PASS** | **PASS** | Separate 4 KiB BOs required for `wptr`/`rptr` (`kfd_queue_buffer_get` exact-size check); CWSR BO must be `ALIGN(cwsr_size + debug_memory_size, 4096)` (`13983744` / `704512`), otherwise `CREATE_QUEUE` returns `EINVAL=22` |
| `CREATE_QUEUE` (`COMPUTE` PM4) + `mmap` doorbell (8 KiB) | **PASS** (`qid=0, db_off=0xf7f7c00000000000`) | **PASS** (`qid=0, db_off=0xc651c00000000000`) | Doorbell mmap requires 8192 bytes (4096 returns `EINVAL=22`) |
| `GET_QUEUE_SNAPSHOT` + `QUERY_DEBUG_EVENT` (`EC_QUEUE_NEW`) + `RESUME_QUEUES` | **PASS** (`queues=1`, `EC_QUEUE_NEW=0x40000000`, `resumed=1`) | Not run after node-1 `SIGKILL` hazard | `SUSPEND_QUEUES` returns 0 if `EC_QUEUE_NEW` has not been cleared first |
| Doorbell ring -> PM4 compute dispatch (`kfd_compute.asm`, pure Sapphire) | **PASS** (`out0=cafebabe out1=12345678 xor=d8caecc6`, 0 faults) | **PASS** (`out0=cafebabe out1=12345678 xor=d8caecc6`, 0 faults) | Requires two fixes documented in §7: `close(dup(drm_fd))` before `ACQUIRE_VM` and `KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE` on queue BOs |
| Doorbell ring -> AQL barrier queue (direct KFD, no `libhsakmt`) | **PASS** (`rp=1 wp=1 sig=0`, 0 faults) | **PASS** (`rp=1 wp=1 sig=0`, 0 faults) | AQL doorbell takes 0-based packet index (`0`), `wptr` takes next packet index (`1`); poll both `sig[1]==0` and `*rptr==1` |
| Live `DBG_TRAP` wave suspend -> CWSR -> `regs` -> RDNA2 `disas` -> `.defogger` provenance -> resume (`kfd_spin.asm`) | **PASS** with all-node `ACQUIRE_VM` (`waves=1`, `src=kfd_spin.asm:65`, `disas` `:65..68`, `SPIN_DONE iters=3453313 done=444f4e45`, `taint=0`, 0 faults); **KERNEL OOPS** (`CR2=0x88` in `suspend_queues+0x6d8`) if sibling PDD lacks `ACQUIRE_VM` | **PASS** (`waves=1`, `src=kfd_spin.asm:66`, `disas` `:66..69`, `SPIN_DONE iters=148134 done=444f4e45`, 0 faults) | `defogger` allows `gfx1032` `SUSPEND_QUEUES` under Linux 7.2.x only with complete ptrace-observed `ACQUIRE_VM` (`ret=0`) on all KFD nodes; late attach fails closed |
| Offline CWSR parser + RDNA2 wave PC disassembly + `.defogger` shader mapping | **PASS** | **PASS** | Verified in `tests/defogger/test_kfd.sh` (live wave control is opt-in via `DEFOGGER_KFD_LIVE_WAVES=1`, defaulting to node 2 / `DEFOGGER_KFD_WAVES_NODES`) |

## 7. Root Causes of KFD Queue No-Execute & Fixes (Linux 7.2.15, GFX10.3)

Captured via full ptrace syscall/ioctl tracing of working `libhsakmt` vs. failing direct-KFD binaries and bisected one change at a time:

1. **Root cause #1 (#3) — `amdgpu_vm_make_compute()` race with `amdgpu_vm_init()`'s async SDMA root-PD clear (`CPF UTCL2 PERMISSION_FAULTS=0x3` on `wptr`; arguably Upstream Kernel Bug #3):**
   - `open("/dev/dri/renderD*")` calls `amdgpu_driver_open_kms()` (`drivers/gpu/drm/amd/amdgpu/amdgpu_kms.c:1476`) -> `amdgpu_vm_init()` (`amdgpu_vm.c:2549`), which queues an asynchronous SDMA job (`amdgpu_vm_pt_clear`) to zero the root page directory (`vm->root.bo`).
   - `AMDKFD_IOC_ACQUIRE_VM` calls `amdgpu_vm_make_compute()` (`amdgpu_vm.c:2620-2645`). When `vm->use_cpu_for_update == false` (SDMA VM updates, the default on GFX10.3), `amdgpu_vm_make_compute()` **skips** `amdgpu_bo_sync_wait(vm->root.bo, ...)` and unconditionally overwrites `vm->last_update = dma_fence_get_stub()`, dropping the fence of the in-flight root-PD clear. A fast client that maps BOs and rings the doorbell within ~1 ms races with the root-PD clear, leaving invalid/unreadable PTEs (`PERMISSION_FAULTS=0x3`). This is arguably a third upstream kernel bug worth reporting (`amdgpu_vm_make_compute` should wait on `vm->root.bo` or preserve `vm->last_update` even when `!vm->use_cpu_for_update`).
   - `libhsakmt` avoids this inadvertently because `libdrm`'s `amdgpu_device_initialize()` duplicates the render fd (`fcntl(F_DUPFD_CLOEXEC)`) and closes the original fd — and `close()` invokes `amdgpu_flush()` (`amdgpu_drv.c:3036`), which synchronously calls `amdgpu_vm_wait_idle(&fpriv->vm)`.
   - **Deterministic pure-Sapphire fix (no sleeps):** immediately after `open("/dev/dri/renderD*")`, execute `close(dup(drm_fd))` before `AMDKFD_IOC_ACQUIRE_VM`.
2. **Root cause #2 — Missing `KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE` on ring BO (`CPF UTCL2 PERMISSION_FAULTS=0x8` on `ring`):**
   - On GFX10.3 (`gmc_v10_0.c`), CPF fetches PM4/AQL command packets from the ring buffer with execute permission. Omitting `KFD_IOC_ALLOC_MEM_FLAGS_EXECUTABLE` (`0x40000000`) causes an immediate execute fault (`PERMISSION_FAULTS=0x8`) on the ring page.
3. **AQL completion semantics:**
   - AQL queues require pre-filling the ring with `HSA_PACKET_TYPE_INVALID` (`1`), writing `completion_signal` (64-byte aligned user signal with `kind=1` at `+0` and `value=1` at `+8`), releasing the packet header with atomic release semantics (`0x1503` for `BARRIER_AND`), storing `*wptr = 1` (next packet index), and ringing the 64-bit doorbell with `0` (0-based index of the submitted packet).
   - The round-2 `thunk.c` AQL run actually succeeded (`signal=0`, exit status `0`); it only printed `rp=0` because its poll loop exited as soon as `signal` reached `0`, before the CP wrote back `read_dispatch_id=1` asynchronously. Polling `sig[1] == 0 && *rptr == 1` confirms `rp=1 wp=1 sig=0` on both GPUs.
