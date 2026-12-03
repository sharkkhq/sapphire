# Defogger Unified GPU Debugging Guide

`defogger` treats the GPU as a first-class debug target alongside CPU threads, combining AMDKFD 1.23 wave debugging, DRM submission capture (`gpucap`), `.defogger` shader provenance (`SHADERS` / `SHADER_RANGES` / `SHADER_REGS`), and unified CPU+GPU timeline views in both `defogger-tui` and `defogger-gui`.

All components are pure Kyogre assembly (zero libc, zero C runtime) and verified by `kyogre advise --strict --contracts`.

---

## 1. Unified Entity Model

`tools/defogger/target/common/gpu_entity.asm` models GPU state in the common target interface with explicit capability bits (`TCAP_GPU_DEVICES`, `TCAP_GPU_QUEUES`, `TCAP_GPU_WAVES`, `TCAP_GPU_MEM`, `TCAP_GPU_SUSPEND`, `TCAP_GPU_CAPTURE`):

- **Devices** (`GpuDeviceEntity`): KFD `gpu_id`, GFX target version (`gfx1032`, `gfx1036`, etc.), SIMD count, max waves/SIMD, apertures (`gpuvm`, `lds`, `scratch`), and hardware debug capabilities.
- **Queues** (`GpuQueueEntity`): `queue_id`, `gpu_id`, type (`COMPUTE`, `SDMA`, `COMPUTE_AQL`), ring and CWSR save-area addresses, and suspend state.
- **Dispatches** (`GpuDispatchEntity`): dispatch ID, queue, shader ID, code VA, grid/workgroup dimensions, and calibrated submit tick.
- **Waves** (`GpuWaveEntity`): thread-like execution entity (`W0`, `W1`, ...) with placement (`se`, `simd`, `slot`, `scoreboard_id`, `HW_ID`), lane count (`32` or `64`), `EXEC` mask, `PC`, `VCC`, `M0`, `STATUS`, `MODE`, `TRAPSTS`, `FLAT_SCRATCH`, `TTMP0..15`, CWSR save-area VAs, and associated `.defogger` shader metadata.

---

## 2. Integrated Commands (`info`, `thread`, `regs`, `where`, `list`, `disas`, `x`)

Once GPU waves are available (via live `gpu suspend` + `gpu waves` or offline `gpu cwsr`), standard `defogger` commands operate seamlessly on either CPU threads or GPU waves:

| Command | Behavior on Selected GPU Wave |
|---|---|
| `info threads` | Lists CPU threads and GPU waves (`W0`, `W1`, ...) together with `*` on the currently selected entity, showing `gpu`, `q`, `se`, `simd`, `slot`, `w32`/`w64`, `exec`, `pc`, and auto-associated `<shader>+<off> (<file>:<line>)`. |
| `thread w<id>` / `thread W<id>` | Selects GPU wave `<id>` (numeric CPU thread IDs switch back to CPU threads). |
| `regs [hex\|f32\|i32] [all]` | Shows wave special registers (`PC`, `EXEC`, `VCC`, `M0`, `STATUS`, `MODE`, `TRAPSTS`, `HW_ID`, `FLAT_SCRATCH`, `TTMP0..15`), SGPRs (`s0..s15`), and VGPRs as a **lane table** filtered by `EXEC` (or all lanes with `all`, inactive lanes marked `(off)`), formatted as `hex`, IEEE-754 `f32`, or signed `i32`, annotated with `.defogger` `SHADER_REGS` IR register and `let` alias names (e.g. `v4 [ir:v0 alias:v_iter]`). |
| `where` | Shows wave PC, auto-associated shader name + byte offset, source `file:line`, actual source line text, and RDNA2 instruction disassembly. |
| `list` | Displays the source window around the wave's current `.defogger` `SHADER_RANGES` line. |
| `disas [addr] [n]` | Disassembles up to `n` RDNA2 instructions at `wave.pc` (or `addr`) with `=>` cursor and `.defogger` `SHADER_RANGES` `file:line` / `[generated]` annotations. |
| `x/<n>[bhwg][x] <addr>` | Reads GPU-visible memory through the inferior's CPU mapping (or captured BO snapshot / offline CWSR window). Unmapped or `NO_CPU_ACCESS` GPU memory is explicitly reported as unavailable and never fabricated. |

---

## 3. Automatic Shader Association

`defogger` maps a wave's runtime GPU `PC` to its `.defogger` `SHADERS` entry **automatically** — no manual `gpu shader <name> <va>` step is required:

1. When a target binary and `.defogger` sidecar are loaded (automatically on launch or via `-g <file.defogger>` + `gpu image <bin>`), `defogger` precomputes the SHA-256 content hash of every emitted GPU shader blob referenced by `.defogger` `SHADERS[i].host_range_idx`.
2. When inspecting a wave at `wave.pc`, `defogger` reads the containing code page from the inferior's memory (or captured BO / offline CWSR buffer), scans candidate aligned shader bases covering `wave.pc`, and matches the exact SHA-256 digest against the indexed `.defogger` shaders.
3. Matched runtime base VAs are cached in `GpuEntityTable.shader_maps[]` (inspectable with `gpu shaders`), so subsequent `info threads`, `regs`, `where`, `list`, and `disas` calls resolve `SHADER_RANGES` and `SHADER_REGS` immediately.

---

## 4. Consolidated `gpu` Command Family

Run `gpu help` for the full command summary or `gpu complete <prefix>` for subcommand completion:

| Subcommand | Description |
|---|---|
| `gpu attach [pid]` | Attach AMDKFD `DBG_TRAP` debugger (defaults to active CPU target PID). |
| `gpu detach` | Resume suspended queues, restore launch mode, `DBG_TRAP DISABLE`, close fds. |
| `gpu info` | Show KFD version, `runtime_state`, devices, and queues. |
| `gpu suspend [qid]` | Suspend GPU compute queues (refuses known kernel hazards via `hazard.asm`). |
| `gpu resume [qid]` | Resume suspended GPU queues. |
| `gpu mode <normal\|halt\|debug>` | Set wave launch mode. |
| `gpu events` | Drain pending KFD debug exception events. |
| `gpu waves` | Refresh CWSR wave snapshots and sync into the unified entity table. |
| `gpu wave <id> regs\|disas [n]` | Direct wave register or RDNA2 disassembly inspection. |
| `gpu shaders` | List indexed `.defogger` shaders and active runtime VA mappings. |
| `gpu shader <name\|id> <va>` | Manually associate a `.defogger` shader with runtime GPU address `<va>` (see [`gpu-waves.md`](gpu-waves.md)). |
| `gpu image <bin>` | Index `.defogger` shader SHA-256 hashes from a host binary image (hex `0x...` arguments route to `gpugfx` surface inspection). |
| `gpu cwsr <file> [base_va]` | Load a recorded GFX10.3 CWSR binary fixture offline. |
| `gpu capture on\|off\|run\|replay` | Capture/replay DRM submissions (`amdgpu`, `msm`, `dxg`) and export KTR v1 traces (see [`gpu-capture.md`](gpu-capture.md)). |
| `gpu submits\|ib\|timeline\|bo` | Inspect captured submissions, KHD-decoded PM4 IBs, calibrated timeline, and BOs. |
| `gpu bin\|draws\|draw\|image 0x<va>` | Graphics-pipeline draw-state, shader provenance, RT/depth, and surface inspection (see [`gpu-graphics.md`](gpu-graphics.md)). |
| `gpu plan\|replay\|goto\|diff-replay\|diff-cap` | Deterministic GPU replay, GPU reverse (`gpu goto submit`), and differential debugging (see [`gpu-replay.md`](gpu-replay.md)). |
| `gpu perf stat\|record\|report\|export\|export-rgp` | GPU performance counters, SQTT thread trace, SPM, Perfetto, and RGP `.rgp` export (see [`gpu-perf.md`](gpu-perf.md)). |
| `gpu complete <prefix>` | Prefix-complete `gpu` subcommands. |

Top-level `gbreak` provides GFX10.3 shader breakpoints, single-step, lane-aware conditions, and hardware address watchpoints (see [`gpu-breakpoints.md`](gpu-breakpoints.md)). Offline structured GPU ISA decoders in `tools/defogger/arch/gpu/` cover AMD RDNA2 (`gfx1030`/`gfx1032`/`gfx1036`), AMD RDNA3 (`gfx1100`), Adreno A7xx `ir3`, and SPIR-V 1.x.

---

## 5. Unified CPU+GPU Timeline in TUI (`defogger-tui`) and GUI (`defogger-gui`)

Both `defogger-tui` and `defogger-gui` share `tools/defogger/ui/model_offline.asm` and `tools/defogger/ui/gpu_views.asm`:

- KTR v1 traces exported by `gpu capture --out trace.ktr` carry `EVT_CMD_PACKET`, `EVT_SYNC`, `EVT_GPU_WAVE`, and `EVT_CLOCK_CAL` records on calibrated clock domains alongside CPU/syscall events.
- Passing `--gpu-shader <shader.bin> --defogger <prog.defogger> --src <prog.asm> --khd <amd_pm4.khd>` binds the RDNA2 shader to the Source+Disasm view:
  - Selecting a GPU event (`EVT_CMD_PACKET` or `EVT_GPU_WAVE`) or running `:isa rdna2` displays RDNA2 disassembly annotated with `.defogger` `SHADER_RANGES` source lines.
  - Layout `3` (Memory & Packets) shows KHD-decoded PM4 packets with nested IB expansion (`Symbolic`, `Bitfield`, `Raw`, `Protocol` views).

---

## 6. Live GPU Safety Rules & Known Kernel Hazards

- **Hazard guard (`tools/defogger/target/kfd/hazard.asm`)**: `defogger` refuses `DBG_TRAP SUSPEND_QUEUES` on `gfx1032` under Linux 7.2.x (known kernel NULL-deref oops in `suspend_queues`) unless complete ptrace syscall observation from before the debuggee's first `/dev/kfd` open proves `AMDKFD_IOC_ACQUIRE_VM` (`ret == 0`) on every KFD GPU node (late attach fails closed). Use `gfx1036` (KFD node 2, `/dev/dri/renderD129`) for late-attach live suspend/resume debugging.
- **Never `SIGKILL`** a process holding `/dev/kfd` or `DBG_TRAP`; always use `gpu detach`, `SIGTERM`, or `SIGINT` (see [`gpu-waves.md`](gpu-waves.md)).
- **Multi-GPU `ACQUIRE_VM`**: Any KFD compute inferior on a multi-GPU host must call `AMDKFD_IOC_ACQUIRE_VM` on all KFD GPU nodes (as `libhsakmt` and `tests/defogger/fixtures/kfd/kfd_spin.asm` do).
- **Testing**:
  - Offline suite (no GPU required): `nice -n 10 bash tests/defogger/test_gpuunify.sh` (also run by `make test-defogger`)
  - Live opt-in on `gfx1036` (serialized under `flock -w 600 /tmp/kdb-gpu.lock` + fail-closed D-state guard): `DEFOGGER_GPU_LIVE=1 nice -n 10 bash tests/defogger/test_gpuunify.sh`
