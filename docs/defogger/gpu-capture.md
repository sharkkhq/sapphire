# Defogger GPU Submission Capture (`gpucap`)

CPU↔GPU submission tracing for Linux `amdgpu`, Qualcomm Adreno (`msm`/freedreno DRM), and WSL2 `/dev/dxg` (WDDM D3DKMT) via a portable `GpuDriverHooks` vtable and offline `"KGPU"` v1 transcript replay.

## Architecture

| Module | Layer | Role |
|---|---|---|
| `tools/defogger/target/linux/drm_abi.asm` | 0 | DRM/AMDGPU/MSM/DXG ioctl constants, `GpuDriverHooks` vtable, `"KGPU"` v1 offline transcript binary schema (`TREC_*` incl. `TREC_RAW_IOCTL`), and `GpuOfflineMemCtx` |
| `tools/defogger/capture/gpu/state.asm` | 1 | Freestanding BO/VA/CTX/submit/IB/calibration state tables, interval-intersection calibration (`gpu_cal_fit`), `gpu_ib_resolver` for nested `INDIRECT_BUFFER` / `CP_INDIRECT_BUFFER` chains, and `RELEASE_MEM` EOP timestamp scanner |
| `tools/defogger/capture/gpu/ktr_emit.asm` | 2 | Emits `EVT_ENTITY`, `EVT_CMD_PACKET`, `EVT_SYNC`, `EVT_CLOCK_CAL`, `KTR_CHUNK_CLOCK_CAL`, and `KTR_CHUNK_BLOB` into KTR v1 streams |
| `tools/defogger/capture/gpu/msm.asm` | 2 | Qualcomm Adreno (Linux freedreno MSM DRM) capture decoder, shared live/offline memory reader (`gpu_vendor_read_mem` / `gpu_vendor_read_gpu_va`), and Adreno A7xx `CP_EVENT_WRITE7(EV_WRITE_ALWAYSON)` EOP timestamp scanner |
| `tools/defogger/capture/gpu/dxg.asm` | 2 | WSL2 `/dev/dxg` (WDDM D3DKMT) capture decoder covering device/context/HW-queue/allocation lifecycle, GPU VA mapping, Lock2/Unlock2, `SubmitCommand` / `SubmitCommandToHwQueue`, sync objects, adapter info, and clock calibration |
| `tools/defogger/target/linux/drm_trace.asm` | 2 | Linux `ptrace` (`PTRACE_SYSCALL` + `PTRACE_O_TRACESYSGOOD`) DRM ioctl tracer, `process_vm_readv` with `PTRACE_PEEKDATA` fallback for `VM_IO`/`PFNMAP` GEM mappings, `pidfd_getfd` non-blocking `WAIT_CS(timeout=0)` fence polling, `AMDGPU_INFO_TIMESTAMP` calibration, `GpuDriverHooks` registration, and offline KGPU transcript replay |
| `tools/defogger/capture/gpu/format.asm` | 1 | Pure formatters for `gpu submits`, `gpu ib <n>` (via `tools/defogger/decode/pm4.asm` + KHD), `gpu timeline`, and `gpu bo <va>` |
| `tools/defogger/capture/gpu/commands.asm` | 2 | Command table (`gpu_fill_cmd_descs`) and CLI dispatcher wired into `tools/defogger/main.asm` |
| `tools/defogger/capture/gpu_driver.asm` | 2 | Standalone freestanding `defogger-gpu` binary |

## Tracked DRM Ioctls (`amdgpu`)

- `openat`/`open` on `/dev/dri/renderD*` (never `card*`), `close`, `dup`/`dup2`/`dup3`, `mmap`, `munmap`
- `DRM_IOCTL_AMDGPU_CTX` (create/free)
- `DRM_IOCTL_AMDGPU_GEM_CREATE` (size, domains, `NO_CPU_ACCESS` visibility)
- `DRM_IOCTL_AMDGPU_GEM_MMAP` + `mmap` (correlates DRM mmap offset → tracee CPU VA)
- `DRM_IOCTL_AMDGPU_GEM_VA` (64-byte and legacy 40-byte MAP/UNMAP/CLEAR/REPLACE)
- `DRM_IOCTL_AMDGPU_CS` (chunks: `IB`, `SYNCOBJ_IN`, `SYNCOBJ_OUT`, `BO_HANDLES`; captures IB dwords and backing BO bytes at submit entry before union overwrite)
- `DRM_IOCTL_AMDGPU_WAIT_CS`, `DRM_IOCTL_SYNCOBJ_WAIT`, `DRM_IOCTL_AMDGPU_INFO` (`DEV_INFO`, `TIMESTAMP`), `DRM_IOCTL_GEM_CLOSE`

## Evidence & Memory Read Path

- Ordinary tracee memory (ioctl structs, chunk pointer arrays) is read with `process_vm_readv`.
- Host-visible GEM CPU mappings (`VM_IO`/`PFNMAP`) return `-EFAULT` under `process_vm_readv`; `drm_read_tracee_mem` transparently falls back to `PTRACE_PEEKDATA`.
- Non-CPU-visible (`AMDGPU_GEM_CREATE_NO_CPU_ACCESS`) or unmapped BOs are explicitly recorded as `unavailable` and never fabricated.

## Clock Calibration & GPU Timeline

On DRM render-node open, `drm_trace_calibrate_fd` duplicates the tracee's DRM fd via `pidfd_open` + `pidfd_getfd` and collects 16 bracketed `(CLOCK_MONOTONIC before_ns, AMDGPU_INFO_TIMESTAMP gpu_tick, CLOCK_MONOTONIC after_ns)` pairs. `gpu_cal_fit` intersects the offset intervals `[before_ns - gpu_ns, after_ns - gpu_ns]` using nominal `gpu_counter_freq` (kHz) and records both `cal_offset_ns` and the measured half-width uncertainty `cal_half_err_ns` in KTR `KTR_CHUNK_CLOCK_CAL` metadata.

When a captured IB contains a `PKT3_RELEASE_MEM` packet with `data_sel == 3` (64-bit GPU timestamp), the tracer reads the EOP timestamp from the tracee's BO mapping once the submit's fence signals (observed via `WAIT_CS` or polled with `WAIT_CS(timeout=0)`).

## Commands

```text
gpu capture on [--out <file.ktr>] [--khd <file.khd>]
gpu capture off
gpu capture run [--out <file.ktr>] [--khd <file.khd>] -- <prog> [args...]
gpu capture replay <transcript.kgpu> [--out <file.ktr>] [--khd <file.khd>]
gpu submits
gpu ib <n> [symbolic|bitfield|raw|all]
gpu timeline
gpu bo <va>
```

KTR traces written by `--out <file.ktr>` emit standard `EVT_CMD_PACKET` and `EVT_SYNC` records, which automatically populate the GPU and SYNC activity lanes in `defogger-tui` and `defogger-gui` via the existing KIDX LOD query path.

## Portability Hooks & Vendor Backends

`GpuDriverHooks` (`tools/defogger/target/linux/drm_abi.asm`) decouples ioctl interception, fence polling, and timestamp calibration from vendor protocols:

- **`amdgpu`** (`drm_init_amdgpu_hooks`): full live ptrace + offline transcript capture for AMD RDNA2/RDNA3.
- **`msm` / Adreno** (`drm_init_msm_hooks`, `tools/defogger/capture/gpu/msm.asm`): verified against Linux kernel uAPI `<drm/msm_drm.h>` (cross-checked against `std/abi/drm.asm`, 0 mismatches). Tracks `DRM_IOCTL_MSM_GET_PARAM` (`GPU_ID`, `CHIP_ID`, `TIMESTAMP` at 19.2 MHz XO clock), `SUBMITQUEUE_NEW`/`CLOSE`, `GEM_NEW`, `GEM_INFO` (`GET_OFFSET`, `GET_IOVA`/`SET_IOVA`), `GEM_SUBMIT` (`bos[]`, `cmds[]`, kernel fence, `in_syncobjs`/`out_syncobjs`), `WAIT_FENCE`, `GEM_CLOSE`, and `SYNCOBJ_WAIT`. Decodes Adreno PM4 Type-4/Type-7 via `adreno_a7xx.khd`, follows `CP_INDIRECT_BUFFER` through the captured VA map, and scans `CP_EVENT_WRITE7(EV_WRITE_ALWAYSON)` for EOP timestamps.
- **`dxg` / WSL2 WDDM** (`drm_init_dxg_hooks`, `tools/defogger/capture/gpu/dxg.asm`): verified against Microsoft WSL2 Linux Kernel `include/uapi/misc/d3dkmthk.h` (`linux-msft-wsl-6.18.y`, cross-checked against `std/abi/dxg.asm`, 0 mismatches). Tracks `CreateDevice`/`DestroyDevice`, `CreateContextVirtual`/`DestroyContext`, `CreateHwQueue`/`DestroyHwQueue`, `CreateAllocation`/`DestroyAllocation2`, `MapGpuVirtualAddress`/`FreeGpuVirtualAddress`, `Lock2`/`Unlock2`, `SubmitCommand`/`SubmitCommandToHwQueue`, synchronization objects (`Create`/`Destroy`, `SignalFromGpu2`, `WaitFromCpu`, `WaitFromGpu`, `SignalFromCpu`, HW-queue wait/signal), `QueryAdapterInfo`, and `QueryClockCalibration`.

Offline `"KGPU"` v1 transcripts support `TREC_RAW_IOCTL` (type `14`) carrying raw syscall enter/exit structs plus optional `GpuRawSubBuf` pointer snapshots so offline replay exercises the exact same `msm_on_ioctl_*` and `dxg_on_ioctl_*` decoders as live tracing.

## Building & Testing

- Standalone driver: `./sapphire build --target sysv_x64 tools/defogger/capture/gpu_driver.asm -o defogger-gpu`
- Offline verification suite (covers `amdgpu`, `msm`/Adreno, and `dxg`/WSL2 transcripts): `bash tests/defogger/test_gpucap.sh` (also run by `make test-defogger`).
