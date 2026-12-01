# kdb AMDKFD Wave Debugger (`tools/kdb/target/kfd/`)

Pure Kyogre x86-64 assembly AMDKFD 1.23 wave-debugging backend for AMD RDNA2 (GFX10.3: `gfx1032` Navi 22 and `gfx1036` Raphael), following the ordered plan in `docs/kdb/research/gpu-live.md` §6.B.

## 1. Module Architecture

| File | Responsibility | OS Calls |
|---|---|---|
| `tools/kdb/target/kfd/abi.asm` | KFD 1.23 UAPI ioctl numbers, structs (with compile-time `assert`s), exception masks, capability flags, and GFX10.3 CWSR layout constants | None |
| `tools/kdb/target/kfd/sys.asm` | Thin Linux x86-64 syscalls (`openat`, `close`, `ioctl`, `pipe2`, `poll`, `read`, `clock_gettime(CLOCK_MONOTONIC)`) | Linux syscalls |
| `tools/kdb/target/kfd/cwsr.asm` | Freestanding GFX10.3 CWSR context-save-area header validation, control-stack iteration, downward wave-area addressing, and HWREG/SGPR decoding | None (100% offline testable) |
| `tools/kdb/target/kfd/client.asm` | `KfdSession` lifecycle (`kfd_attach`, `kfd_detach`), device/queue snapshots, `SUSPEND_QUEUES`/`RESUME_QUEUES`, wave launch mode/override, debug event queries, tracee memory reads (`process_vm_readv` with `PTRACE_PEEKDATA` fallback), and CWSR wave loading | KFD ioctl + ptrace |
| `tools/kdb/target/kfd/commands.asm` | `gpu` CLI command registration and handlers, wired to `tools/kdb/arch/gpu/rdna/` for RDNA2 instruction disassembly | stdout via `io.asm` |

## 2. CLI Commands

| Command | Action |
|---|---|
| `gpu attach [pid]` | Opens `/dev/kfd`, queries `GET_VERSION`, creates a nonblocking notification pipe (`pipe2`), calls `DBG_TRAP ENABLE`, and populates `GET_DEVICE_SNAPSHOT`. Defaults to the currently attached CPU target PID. |
| `gpu detach` | Mandatory cleanup: resumes any suspended queues, restores wave launch mode to `NORMAL`, calls `DBG_TRAP DISABLE`, and closes the notification pipe and `/dev/kfd`. Also called automatically on `kdb` normal exit. |
| `gpu info` | Prints KFD version, `kfd_runtime_info` (`runtime_state`, `ttmp_setup`), all devices from `GET_DEVICE_SNAPSHOT`, and all queues from `GET_QUEUE_SNAPSHOT`. |
| `gpu suspend [queue_id]` | Suspends all queues (or a specific `queue_id`) via `DBG_TRAP SUSPEND_QUEUES`, tracking suspended IDs for mandatory resume on detach. |
| `gpu resume [queue_id]` | Resumes suspended queues via `DBG_TRAP RESUME_QUEUES`. |
| `gpu mode <normal\|halt\|debug>` | Sets wave launch mode (`0=NORMAL`, `1=HALT`, `3=DEBUG`) via `DBG_TRAP SET_WAVE_LAUNCH_MODE`. |
| `gpu events` | Drains pending exceptions via `DBG_TRAP QUERY_DEBUG_EVENT` until `-EAGAIN`. |
| `gpu waves` | Refreshes `GET_QUEUE_SNAPSHOT`, reads each queue's CWSR header/control stack/HWREGs/SGPRs from tracee memory, and prints the saved wave table. |
| `gpu wave <id> regs` | Prints HWREGs (`PC`, `EXEC`, `VCC`, `STATUS`, `TRAPSTS`, `MODE`, `M0`), `s0..s15`, and `v0..v3` lane 0 from the wave's saved context area. |
| `gpu wave <id> disas [n]` | Reads shader bytes at `wave.pc` from tracee memory and decodes up to `n` (default 8, max 16) RDNA2 instructions using `tools/kdb/arch/gpu/rdna/`. |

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

## 4. Mandatory Cleanup and `kdb` Crash Behavior

- On every normal exit path (`quit`, `gpu detach`, `kdb` exit), `kfd_detach()` executes:
  1. `RESUME_QUEUES` for all tracked suspended queue IDs;
  2. `SET_WAVE_LAUNCH_MODE(NORMAL)` if modified;
  3. `DBG_TRAP DISABLE`;
  4. `close(pipe_r)`, `close(pipe_w)`, `close(kfd_fd)`.
- **Empirically observed `kdb` crash / `SIGKILL` hazard:** If `kdb` is abruptly terminated (`SIGKILL` or fatal crash) while holding `DBG_TRAP ENABLE` on a `ptrace`-attached tracee that has an active KFD compute queue, the kernel's `kfd_process_notifier_release` can block in uninterruptible sleep (`D` state) while the tracee waits as a `ptrace` zombie (`Z` state), and subsequent `/dev/kfd` closes can block in `synchronize_srcu` until the kernel lock clears or the host reboots. Therefore:
  - Always detach cleanly via `gpu detach` before exiting or detaching `ptrace`;
  - Never use `SIGKILL` against `kdb` during an active KFD queue debug session unless unavoidable;
  - Automated tests default to running Step 1 (no-queue KFD attach) and offline CWSR unit tests, gating live queue dispatch behind `KDB_KFD_LIVE_QUEUE=1`.

## 5. Empirical Host Verification Matrix (Linux 7.2.15, KFD 1.23)

| Step / Operation | `gfx1032` (Node 1, `gpu_id=57311`, `renderD128`, KFD target `100301`) | `gfx1036` (Node 2, `gpu_id=6471`, `renderD129`, KFD target `100306`) | Notes / Errno |
|---|---|---|---|
| `/dev/kfd` open + `GET_VERSION` | **PASS** (`1.23`) | **PASS** (`1.23`) | Unprivileged, no root |
| `DBG_TRAP ENABLE` (untraced child) | Refused (`EPERM=1`) | Refused (`EPERM=1`) | Expected: ptrace relationship required |
| `DBG_TRAP ENABLE` (ptraced child) + `DISABLE` | **PASS** (`ret=0`) | **PASS** (`ret=0`) | Verified via `kdb` + `kfd_idle` |
| `GET_DEVICE_SNAPSHOT` | **PASS** (`simd=80, cap=0x2803a280, dbg=0x5d7`) | **PASS** (`simd=4, cap=0x2843a280, dbg=0x5d7`) | Both nodes returned accurately |
| `ACQUIRE_VM` + `GET_PROCESS_APERTURES_NEW` | **PASS** (`gpuvm=[0x10000..0x7fffffffffff]`) | **PASS** (`gpuvm=[0x10000..0x7fffffffffff]`) | — |
| `RUNTIME_ENABLE(ENABLE \| TTMP_SAVE)` | **PASS** (`runtime_state=1, ttmp_setup=1`) | **PASS** | Must precede `CREATE_QUEUE` |
| `ALLOC_MEMORY_OF_GPU` + `MAP_FIXED mmap` + `MAP_MEMORY_TO_GPU` | **PASS** | **PASS** | Separate 4 KiB BOs required for `wptr`/`rptr` (`kfd_queue_buffer_get` exact-size check); CWSR BO must be `ALIGN(cwsr_size + debug_memory_size, 4096)` (`13983744` / `704512`), otherwise `CREATE_QUEUE` returns `EINVAL=22` |
| `CREATE_QUEUE` (`COMPUTE` PM4) + `mmap` doorbell (8 KiB) | **PASS** (`qid=0, db_off=0xf7f7c00000000000`) | **PASS** (`qid=0, db_off=0xc651c00000000000`) | Doorbell mmap requires 8192 bytes (4096 returns `EINVAL=22`) |
| `GET_QUEUE_SNAPSHOT` + `QUERY_DEBUG_EVENT` (`EC_QUEUE_NEW`) + `RESUME_QUEUES` | **PASS** (`queues=1`, `EC_QUEUE_NEW=0x40000000`, `resumed=1`) | Not run after node-1 `SIGKILL` hazard | `SUSPEND_QUEUES` returns 0 if `EC_QUEUE_NEW` has not been cleared first |
| Doorbell ring -> PM4/AQL ring execution (`rptr` advance / output write) | **TIMEOUT** (`rptr=0, out=0`) | **TIMEOUT** (`rptr=0, out=0`) | Tested GTT & USERPTR, dword & byte `wptr`, PM4 `NOP`/`WRITE_DATA`/`RELEASE_MEM`/dispatch and AQL barrier; stopped before further live queue experiments per `LANES.md` safety rules |
| Offline CWSR parser + RDNA2 wave PC disassembly | **PASS** | **PASS** | Verified in `tests/kdb/fixtures/kfd/test_cwsr_driver.asm` (`CWSR_OFFLINE_PASS`) |
