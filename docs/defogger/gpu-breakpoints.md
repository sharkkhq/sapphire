# Defogger GPU Instruction-Level Breakpoints, Single-Step & Watchpoints (GFX10.3 / AMDKFD)

Pure Sapphire assembly end-to-end instruction-level shader debugging on AMD RDNA2 (GFX10.3) KFD compute queues — including Defogger's own GPU-side second-level trap handler written in Sapphire RDNA2 assembly (`tools/defogger/stub/gpu/`).

## 1. Sources Cited

- **Linux 7.2.15 AMDKFD & AMDGPU:**
  - `include/uapi/linux/kfd_ioctl.h` (`AMDKFD_IOC_SET_TRAP_HANDLER`, `AMDKFD_IOC_RUNTIME_ENABLE`, `AMDKFD_IOC_DBG_TRAP`, `kfd_dbg_trap_operations`, `kfd_dbg_trap_address_watch_mode`, `kfd_dbg_trap_exception_code`)
  - `drivers/gpu/drm/amd/amdkfd/cwsr_trap_handler_gfx10.asm` (1st-level CWSR trap handler ABI, `L_FETCH_2ND_TRAP`, `SINGLE_STEP_MISSED_WORKAROUND`, `TTMP11_DEBUG_TRAP_ENABLED`)
  - `drivers/gpu/drm/amd/amdkfd/kfd_debug.c` (`kfd_dbg_ev_raise`, `kfd_dbg_trap_activate`, `kfd_dbg_trap_set_dev_address_watch`, `kfd_dbg_trap_set_wave_launch_override`, `kfd_dbg_trap_set_wave_launch_mode`)
  - `drivers/gpu/drm/amd/amdkfd/kfd_chardev.c` (`kfd_ioctl_set_trap_handler`, `kfd_ioctl_runtime_enable`, `kfd_ioctl_set_debug_trap`)
  - `drivers/gpu/drm/amd/amdkfd/kfd_int_process_v9.c` (`SQ_INTERRUPT_WORD_ENCODING_INST` -> `kfd_set_dbg_ev_from_interrupt(KFD_DEBUG_DOORBELL_ID(m0), KFD_DEBUG_TRAP_CODE(m0))`)
  - `drivers/gpu/drm/amd/amdgpu/amdgpu_amdkfd_gfx_v10.c` (`kgd_gfx_v10_enable_debug_trap`, `kgd_gfx_v10_validate_trap_override_request`, `kgd_gfx_v10_set_wave_launch_trap_override`, `kgd_gfx_v10_set_address_watch`)
- **ROCm Userspace ABI Reference:**
  - `ROCm/rocm-systems` `projects/rocr-runtime/runtime/hsa-runtime/core/runtime/trap_handler/trap_handler.s` (2nd-level trap handler v2 ABI, `ttmp6` saved `trap_id`/`status.halt`/`wave_stopped`, `MSG_GET_DOORBELL`, `MSG_INTERRUPT`)
  - `ROCm/rocm-systems` `projects/rocdbgapi/src/architecture.cpp`, `wave.cpp`, `agent.cpp`, `os_driver_kfd.cpp` (`wave_set_state`, `sq_wave_mode_debug_en_mask`, `sq_wave_trapsts_*`, `alignment_to_mask`)

## 2. Module Architecture

| File | Responsibility |
|---|---|
| `tools/defogger/stub/gpu/rdna2_isa.asm` | Pure Sapphire RDNA2 (GFX10.3) scalar ISA encoding constants (SOP1/SOP2/SOPC/SOPK/SOPP, TTMP0..15, HWREGs, `s_sendmsg`, `s_trap`, `s_icache_inv`, `s_rfe_b64`), verified against `llvm-mc -mcpu=gfx1030` and decoded by `tools/defogger/arch/gpu/rdna/` |
| `tools/defogger/stub/gpu/trap_gfx103.asm` | Defogger's GFX10.3 2nd-level GPU trap handler TBA (71 RDNA2 instructions, 344 bytes, 256-byte aligned) + 64-byte `KdbGpuTma` metadata struct |
| `tools/defogger/target/kfd/trap.asm` | Hazard-guard delegation (`hazard.asm`), tracee memory writes (`PTRACE_PEEKDATA`/`POKEDATA` for GEM/KFD BOs), freestanding wave stop classifier (`kfd_trap_classify_wave`), CWSR HWREG/TTMP6/PC state mutator (`kfd_trap_set_wave_state`), hardware address watchpoints (`SET_NODE_ADDRESS_WATCH`/`CLEAR_NODE_ADDRESS_WATCH`), and bounded debug-event wait + full exception subscription |
| `tools/defogger/target/kfd/break.asm` | Software breakpoint table (32 slots), `s_trap <id>` patching/save/restore with `EffectLedger` recording, and freestanding lane-aware host-side condition evaluator (`ANY_LANE`/`ALL_LANES` over `EXEC` for SGPRs and VGPRs) |
| `tools/defogger/target/kfd/break_cmd.asm` | `gbreak` CLI command handler (`set`, `del`, `list`, `cond`, `wait`, `wait-ev`, `step`, `cont`, `watch`, `unwatch`, `status`, `release`, `pause`) |

## 3. Trap Handler & `RUNTIME_ENABLE` Cooperation

1. **Two-level trap chain:** On GFX10.3 with CWSR enabled, KFD's 1st-level trap handler (`cwsr_trap_handler_gfx10.asm`) owns hardware `TBA`/`TMA` and handles `SAVECTX` context save/restore. For non-`SAVECTX` traps (`s_trap`, `MODE.DEBUG_EN` single-step, `MEM_VIOL`, `ILLEGAL_INST`, `ADDR_WATCH`, math exceptions), 1st-level loads the 2nd-level `TBA`/`TMA` from 1st-level TMA (`+0x00`/`+0x08`), copies `debug_trap_enabled` (`+0x10`) into `ttmp11[23]`, and jumps via `s_setpc_b64`.
2. **Installation & inferior cooperation:** `AMDKFD_IOC_SET_TRAP_HANDLER(tba_addr, tma_addr, gpu_id)` is a process-local KFD ioctl (it takes no `pid` argument), so the KFD inferior must install the 2nd-level TBA/TMA before creating its compute queue. Pure-Sapphire KFD inferiors import `tools/defogger/stub/gpu/trap_gfx103.asm`, copy `kdb_gpu_trap_gfx103_tba` into an executable GTT BO, initialize `KdbGpuTma`, and call `AMDKFD_IOC_SET_TRAP_HANDLER` after `AMDKFD_IOC_RUNTIME_ENABLE(ENABLE | TTMP_SAVE)`.
3. **Multi-GPU `ACQUIRE_VM` invariant:** On multi-GPU hosts under Linux 7.2.x, any KFD inferior must call `close(dup(drm_fd))` + `AMDKFD_IOC_ACQUIRE_VM` on **all** KFD GPU nodes (matching `libhsakmt`), and `defogger` still enforces `tools/defogger/target/kfd/hazard.asm` to refuse `SUSPEND_QUEUES` on `gfx1032` unless complete ptrace observation from launch proves `ACQUIRE_VM` succeeded on every KFD node (late attach fails closed).
4. **Trap handler behavior (`trap_gfx103.asm`):**
   - Advances `ttmp0:ttmp1` (PC) by `+4` for `s_trap` except `TRAP_ID_ABORT (2)`.
   - Ignores `TRAP_ID_DEBUGTRAP (3)` when `ttmp11[23] == 0` (no debugger attached).
   - Saves clamped `trap_id` (`0..15`) and original `STATUS.HALT` into `ttmp6[29:25]`.
   - Queries queue `doorbell_id` via `s_sendmsg(MSG_GET_DOORBELL)` (preserving `EXEC` in `ttmp2:ttmp3`).
   - Maps `TRAPSTS` (`XNACK_ERROR`, `MEM_VIOL`, `ILLEGAL_INST`, maskable math, `TRAP_ID_ABORT`, or default `WAVE_TRAP`) into `m0 = (EC_QUEUE_WAVE_*_M0) | doorbell_id` and notifies KFD via `s_sendmsg(MSG_INTERRUPT)`.
   - Halts the wave in place (`ttmp6.wave_stopped=1`, `STATUS.HALT=1`, `STATUS.SKIP_EXPORT=1`), restores `STATUS.EXECZ`/`VCCZ` (`s_and_b64 exec/vcc`), invalidates SQC instruction cache (`s_icache_inv`), and returns via `s_rfe_b64 ttmp[0:1]`.

## 4. Breakpoints, Instruction-Cache Coherency & Effect Ledger

- **Patching:** `gbreak set <gpu_va> [trap_id]` reads the original 32-bit RDNA2 instruction dword via `kfd_read_tracee_mem` (`process_vm_readv` with `PTRACE_PEEKDATA` fallback) and writes `0xBF920000 | trap_id` (`s_trap <id>`) via `kfd_write_tracee_mem` (`PTRACE_PEEKDATA`/`POKEDATA` on 8-byte aligned words, which succeeds on KFD GTT mappings where `process_vm_writev` fails with `EFAULT`).
- **Instruction-cache invalidation:**
  - Before initial wave launch: the compute PM4 stream emits `ACQUIRE_MEM` with SQ I$ invalidation prior to `DISPATCH_DIRECT`.
  - On every trap exit (step-over disarm, re-arm, and continue): Defogger's 2nd-level trap handler executes `s_icache_inv` immediately before `s_rfe_b64`, ensuring modified shader dwords are freshly fetched by the SQC after resume without requiring a separate debugger-owned PM4 queue.
- **Effect Ledger (`tools/defogger/core/effects.asm`):**
  - `EFF_KIND_GPU_PATCH = 10`: records `(gpu_va, orig_dw, patch_dw)` on `kfd_bp_set`, `kfd_bp_disarm_one`, `kfd_bp_rearm_one`, and `kfd_bp_del`.
  - `EFF_KIND_GPU_HWREG = 11`: records `(hwregs_va, (orig_mode<<32)|orig_status, (new_mode<<32)|new_status)` on every `kfd_trap_set_wave_state` mutation.
  - `EFF_KIND_GPU_WATCH = 12`: reserved for hardware address watchpoint install/clear accounting.

## 5. Single-Step, Conditions, Watchpoints & Exceptions

- **Single-step (`gbreak step [wave_id]`):** If stopped at an armed software breakpoint (`effective_pc = pc - 4`), disarms the breakpoint, rewinds CWSR `PC` to `effective_pc`, sets `MODE.DEBUG_EN = 1` (`0x800`), clears `STATUS.HALT` and `ttmp6.wave_stopped`/`saved_trap_id`, clears reported `TRAPSTS` bits, resumes queues, waits for `EC_QUEUE_WAVE_TRAP`, checks `hazard.asm`, suspends queues, re-arms the breakpoint, and prints the new wave PC + RDNA2 disassembly.
- **Lane-aware conditions (`gbreak cond <id> <any|all> <sN|vN> <eq|ne|lt|le|gt|ge> <imm>`):** Evaluated host-side against CWSR SGPRs or per-lane VGPRs masked by `EXEC` (`KfdWaveInfo.exec_mask`).
- **Hardware address watchpoints (`gbreak watch <gpu_id> <addr> <mask> <read|write|atomic|all>`):** Calls `KFD_IOC_DBG_TRAP_SET_NODE_ADDRESS_WATCH` (e.g. `mask=0xffffff80` for a 128-byte TCP cache line) and `SET_WAVE_LAUNCH_OVERRIDE(OR, KFD_DBG_TRAP_MASK_DBG_ADDRESS_WATCH)`.
  - *Empirical `gfx1036` (Linux 7.2.15, RLC fw `0x1f`) note:* `SET_WAVE_LAUNCH_OVERRIDE` returns `0`, but `SPI_GDBG_TRAP_MASK` does not persist across GFXOFF on `gfx1036` (newly launched waves arrive with `MODE=0x000000c0`, bit 19 clear). When `watch_count > 0`, `gbreak cont`/`gbreak step` automatically sets `MODE.EXCP_EN.ADDR_WATCH` (bit 19 = `0x00080000`) in the wave's CWSR `MODE` register on resume so `TCP_WATCH0` traps reliably.
- **Exception subscription:** `gbreak wait-ev` calls `KFD_IOC_DBG_TRAP_SET_EXCEPTIONS_ENABLED` with `KFD_EC_MASK_DEFAULT | KFD_EC_MASK_WAVE_MATH_ERROR | KFD_EC_MASK_WAVE_APERTURE_VIOL | KFD_EC_MASK_DEVICE_MEM_VIOL` so GFX10.3 non-XNACK memory violations (`EC_QUEUE_WAVE_APERTURE_VIOLATION = 0x20`, `TRAPSTS.MEM_VIOL = 0x100`) wake the debug event pipe immediately.

## 6. Empirical Live Verification (`gfx1036` / KFD Node 2 / `renderD129`, Linux 7.2.15)

Run via `DEFOGGER_GPU_LIVE=1 bash tests/defogger/test_gpubreak.sh` (defaults to node 2 / `gfx1036`, override via `DEFOGGER_GPU_LIVE_NODES`; serialized with `flock -w 600 /tmp/kdb-gpu.lock` + D-state preflight guard; never `SIGKILL`):

1. **Offline suite:** All 71 RDNA2 instructions (344 bytes) of `kdb_gpu_trap_gfx103_tba` decode and format cleanly via `tools/defogger/arch/gpu/rdna/`; `s_trap 1` encodes/decodes as `0xBF920001` (`s_trap 1`); stop classifier and `ANY_LANE`/`ALL_LANES` EXEC-masked condition evaluator pass all vectors.
2. **Live Scenario A (Breakpoint + Regs + 3x Single-Step + Continue):**
   - Patched `s_trap 1` (`0xbf920001`) over `v_mov_b32_e32 v4, s8` (`0x7e080208`) at `shader+0x08`; received `EC_QUEUE_WAVE_TRAP (0x2)`; classified `reason=BREAKPOINT`, rewound `effective_pc = shader+0x08`, `.defogger` source `kfd_gpubreak_fixture.asm:49`, `s8=0x0a`, `s9=0x20`.
   - 3x `gbreak step 0` advanced PC deterministically by +4 bytes per instruction (`v_mov_b32_e32 v5, s9` -> `v_add_nc_u32_e32 v6, v4, v5` -> `v_add_nc_u32_e32 v7, v6, v6`) with `reason=SINGLE_STEP`, `mode=000008c0`.
   - Deleted BP and continued -> shader completed with exact output `out0=00000054` (`84`), `out4=444f4e45` (`"DONE"`), `fence=c0ffee99`.
3. **Live Scenario B (Hardware Address Watchpoint):**
   - Installed `SET_NODE_ADDRESS_WATCH` (`mask=0xffffff80`, `mode=write`) on `out[0]`; wave trapped with `EC_QUEUE_WAVE_TRAP (0x2)`, `reason=WATCHPOINT`, `trapsts=40000080` (`ADDR_WATCH0=1`), `mode=000800c0`, `.defogger` source `kfd_gpubreak_fixture.asm:54`.
   - Cleared watchpoint (`unwatch`) and continued -> `out0=00000054`, `out4=444f4e45`, `fence=c0ffee99`.
4. **Live Scenario C (Out-of-Bounds Store -> Memory Violation):**
   - Shader stored to unmapped `0x0000DEAD00000000`; received `event mask=0x20` (`EC_QUEUE_WAVE_APERTURE_VIOLATION`); wave halted with `reason=MEM_VIOL`, `trapsts=40000100` (`MEM_VIOL=1`), `.defogger` source `kfd_gpubreak_fixture.asm:68`.
