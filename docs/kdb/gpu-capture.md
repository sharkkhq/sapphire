# kdb GPU Submission Capture (`gpucap`)

Live CPU↔GPU submission tracing for Linux `amdgpu` render nodes (`/dev/dri/renderD*`), with portable vendor hook interfaces for `msm`/Adreno and `dxg`.

## Architecture

| Module | Layer | Role |
|---|---|---|
| `tools/kdb/target/linux/drm_abi.asm` | 0 | DRM/AMDGPU/MSM/DXG ioctl constants, `GpuDriverHooks` vtable, and `"KGPU"` v1 offline transcript binary schema |
| `tools/kdb/capture/gpu/state.asm` | 1 | Freestanding BO/VA/CTX/submit/IB/calibration state tables, interval-intersection calibration (`gpu_cal_fit`), `gpu_ib_resolver` for nested `INDIRECT_BUFFER` chains, and `RELEASE_MEM` EOP timestamp scanner |
| `tools/kdb/capture/gpu/ktr_emit.asm` | 2 | Emits `EVT_ENTITY`, `EVT_CMD_PACKET`, `EVT_SYNC`, `EVT_CLOCK_CAL`, `KTR_CHUNK_CLOCK_CAL`, and `KTR_CHUNK_BLOB` into KTR v1 streams |
| `tools/kdb/target/linux/drm_trace.asm` | 2 | Linux `ptrace` (`PTRACE_SYSCALL` + `PTRACE_O_TRACESYSGOOD`) DRM ioctl tracer, `process_vm_readv` with `PTRACE_PEEKDATA` fallback for `VM_IO`/`PFNMAP` GEM mappings, `pidfd_getfd` non-blocking `WAIT_CS(timeout=0)` fence polling, `AMDGPU_INFO_TIMESTAMP` calibration, and offline KGPU transcript replay |
| `tools/kdb/capture/gpu/format.asm` | 1 | Pure formatters for `gpu submits`, `gpu ib <n>` (via `tools/kdb/decode/pm4.asm` + KHD), `gpu timeline`, and `gpu bo <va>` |
| `tools/kdb/capture/gpu/commands.asm` | 2 | Command table (`gpu_fill_cmd_descs`) and CLI dispatcher wired into `tools/kdb/main.asm` |
| `tools/kdb/capture/gpu_driver.asm` | 2 | Standalone freestanding `kdbgpu` binary |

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

KTR traces written by `--out <file.ktr>` emit standard `EVT_CMD_PACKET` and `EVT_SYNC` records, which automatically populate the GPU and SYNC activity lanes in `kdbtui` and `kdbgui` via the existing KIDX LOD query path.

## Portability Hooks

`GpuDriverHooks` (`tools/kdb/target/linux/drm_abi.asm`) decouples ioctl interception, fence polling, and timestamp calibration from vendor protocols. `drm_init_amdgpu_hooks` implements full `amdgpu` tracing; `drm_init_msm_hooks` (Adreno) and `drm_init_dxg_hooks` (WSL2/Windows DXG) provide registered hook slots for future vendor backends.
