# Bifrost Silicon Drivers — Architecture Map & Investigation Roadmap

Bifrost drivers sit directly between **hardware silicon** and **Bifrost Core**, mirroring how Core sits beneath Ergo:

```text
Ergo (intent)  ──▶  Bifrost Core (portable contracts)  ──▶  Drivers (silicon contracts)  ──▶  Hardware / Kernel
```

## 1. Silicon Contract Design (`std/bifrost/drivers/silicon.asm`)

- **Zero ceremony, zero bytes on import:** `silicon.asm` defines `SiliconFamily`, `SiliconGen`, `XPORT_*`, four orthogonal 64-bit capability masks (`SIL_EXEC_*`, `SIL_GFX_*`, `SIL_TEX_*`, `SIL_SYNC_*`), the 128-byte `SiliconProfile` struct, and the 64-byte `SiliconOps` primitive table.
- **Honest silicon vs. wired split:** Every architecture file declares both:
  - `SIL_*` — what the physical silicon supports (so Core and planning tools know the hardware ceiling).
  - `WIRED_*` — what the Bifrost driver actually implements and verifies today (never claiming unimplemented hardware as runnable).
- **Per-family folders:** Each target family owns a folder under `std/bifrost/drivers/<family>/` containing per-generation silicon profiles and focused low-level hardware contract modules (command packets, tiling/compression, tile memory). Existing top-level entry points (`amd.asm`, `adreno.asm`, `intel.asm`, `nvidia.asm`, `metal.asm`, `cpu.asm`, `sim.asm`) remain stable while progressively migrating hardware details into their family folders.

## 2. Target GPU Matrix & Investigation Items

### AMD Radeon (`std/bifrost/drivers/amd/`)
- **Files:** `rdna2.asm`, `rdna3.asm`, `rdna4.asm`, `pm4.asm`, `tiling.asm` (active entry: `drivers/amd.asm`)
- **Status:** RDNA2 is the **live dual-GPU reference** (RX 6700 XT + Radeon 610M). RDNA3 is ISA-verified offline (`llvm-mc gfx1100`). RDNA4 is scaffolded.
- **ISA / Packets / Tiling:** RDNA2/3/4 Wave32/64 (`std/gpu/amd/rdna.asm`), PM4 Type-3, `SW_4KB_S` / `SW_64KB_S` / `SW_256KB_Z`, DCC.
- **Transports:** Linux `AMDGPU` DRM (`std/gpu/drm/amdgpu_rt.asm`), future Windows D3D12/WDDM.
- **Investigate & Do:**
  1. **RDNA2 (GFX10.3):** Wire native 2×/4×/8× MSAA + FMASK/CMASK resolve (`CB_COLOR_INFO`, `DB_EQAA`); wire SDMA async transfer queue; wire `DRM_SYNCOBJ_TIMELINE_WAIT/SIGNAL`; expose subgroup ballot/shuffle/arith and `image_bvh_intersect_ray` RayQuery.
  2. **RDNA3 (GFX11):** Validate live GFX11 PM4 graphics context registers (`PA_SC_*`, `CB_*`, `DB_*`, `VGT_*`, `SPI_*`) and `VIMAGE` `image_store` descriptors on physical RDNA3 hardware; expose WMMA (`v_wmma_*`) and dual-issue `VOPD`.
  3. **RDNA4 (GFX12):** Add GFX12 target to `std/gpu/amd/rdna.asm` (split wait counters `s_wait_loadcnt`/`storecnt`/`samplecnt`, updated `VBUFFER`/`VIMAGE` encodings); map GFX12 PTE-only unified DCC (no separate DCC metadata surface) and BVH8 ray traversal.

### NVIDIA GeForce / RTX (`std/bifrost/drivers/nvidia/`)
- **Files:** `turing.asm`, `ampere.asm`, `ada.asm`, `blackwell.asm`, `pushbuf.asm`, `tiling.asm` (active entry: `drivers/nvidia.asm`)
- **Status:** Ampere SM80 has offline packet verification (`std/gpu/nvidia/sass64.asm`, `cmd/compute/gfx.asm`); Turing, Ada, and Blackwell are scaffolded. (Legacy `sm30`/`sm35`/`sm50` shader emitters exist in `std/gpu/nvidia/sass.asm` for older Kepler/Maxwell targets.)
- **ISA / Packets / Tiling:** 128-bit SASS (`sass64.asm`), GPFIFO pushbuffers + subchannel classes (`0xC597..0xCD97` 3D, `0xC5C0..0xCDC0` Compute QMD, `0xC5B5..` Copy Engine), 64B×8 GOB block-linear + TIC/TSC headers.
- **Transports:** Linux Nouveau DRM (`VM_BIND` + `EXEC`), NVIDIA `open-gpu-kernel-modules` RM (`/dev/nvidiactl`), future Linux Nova DRM & Windows D3D12/WDDM.
- **Investigate & Do:**
  1. **Immediate Core parity (Ampere):** Wire indexed drawing (`SET_INDEX_BUFFER` + `DRAW_INDEX_BUFFER_32`), native indirect draw/dispatch via MME (Macro Method Expander), and Copy Engine bulk transfers/fills.
  2. **Textures & Tiling:** Implement 64B×8 GOB block-linear mip layout + 32-byte TIC/TSC encoders; test against Mesa NVK reference layouts.
  3. **Generations:** Verify SASS64 instruction deltas across SM75 (Turing), SM89 (Ada: FP8, OMM, SER), and SM100/SM120 (Blackwell: QMD v4+, cluster BVH); validate live execution on real NVIDIA hardware via Nouveau GSP `VM_BIND` or open RM.

### Intel Arc / Xe / Gen (`std/bifrost/drivers/intel/`)
- **Files:** `gen9.asm`, `gen12.asm`, `xe.asm`, `xe2.asm`, `ring.asm`, `tiling.asm` (active entry: `drivers/intel.asm`)
- **Status:** Offline packet verified across Gen9/Gen12/Xe/Xe2 (`std/gpu/intel/eu.asm`, `cmd/compute/gfx.asm`); indexed draws and submesh offsets wired.
- **ISA / Packets / Tiling:** Intel EU SIMD8/16/32 (Xe2 is SIMD16/32-only), MI / `3DSTATE` / `COMPUTE_WALKER` batch buffers, TileY / Tile4 / Tile64, Flat CCS (Xe) & PAT-indexed compression (Xe2).
- **Transports:** Linux `Xe` DRM (`VM_BIND` + exec queues), legacy `i915` DRM, future Windows D3D12/WDDM.
- **Investigate & Do:**
  1. **Indirect & Transfers:** Wire native indirect draw/dispatch (`3DPRIMITIVE_EXTENDED`, `MI_PREDICATE`, Xe2 `MI_EXECUTE_INDIRECT`) and `XY_FAST_COPY_BLT`/`XY_FAST_COLOR_BLT` bulk ops.
  2. **Shaders & Bindings:** Wire LSC (Load/Store Cache) stateless & typed `image_store` messages in `std/gpu/intel/eu.asm`; verify Xe2 SIMD16/32-only GRF allocation.
  3. **Surface State & Silicon:** Implement Tile4/Tile64 mip layout + 64-byte `RENDER_SURFACE_STATE` / 16-byte `SAMPLER_STATE` encoders; validate live on Xe/Xe2 silicon (Arc / Meteor Lake / Lunar Lake / Battlemage) over Xe DRM.

### Qualcomm Adreno (`std/bifrost/drivers/adreno/`)
- **Files:** `a6xx.asm`, `a7xx.asm`, `a8xx.asm`, `gmem.asm`, `tiling.asm` (active entry: `drivers/adreno.asm`)
- **Status:** A7xx is cross-build verified (`aapcs64`, `win64_a64`) with IR3 + PM4 Type-7 (`std/gpu/adreno/`). A6xx and A8xx are scaffolded.
- **ISA / Packets / Tiling:** IR3 Wave64/128, PM4 Type-7, TBDR with on-chip GMEM + Sysmem bypass, Macro-tiling + UBWC, LRZ.
- **Transports:** Linux DRM/MSM, WSL2 `/dev/dxg`, Windows 11 `gdi32.dll!D3DKMT*`.
- **Investigate & Do:**
  1. **Indirect Execution:** Wire device-side `CP_DRAW_INDIRECT` / `CP_EXEC_CS_INDIRECT` (replacing host replay where supported).
  2. **TBDR GMEM Scheduler (`gmem.asm`):** Implement tile-size solver, visibility-stream binning pass, concurrent resolves, LRZ fast-clear, and GMEM 2×/4× MSAA (instead of Sysmem-only direct rendering).
  3. **Tiling & Validation (`tiling.asm`):** Wire UBWC4 macro-tiling + 64-byte TPL1 descriptor encoder; validate live on Snapdragon X Elite (Windows D3DKMT / WSL2 DXG / Linux MSM) and track Freedreno/Turnip A8xx sliced-GMEM register deltas.

### Apple Silicon AGX (`std/bifrost/drivers/apple/`)
- **Files:** `agx.asm`, `tile.asm`, `tiling.asm` (active entry: `drivers/metal.asm`)
- **Status:** Darwin `darwin_a64` & `darwin_x64` mock-runtime verified (`std/gpu/apple/{metal_gfx,metal_rt,msl,agx}.asm`); indexed draws and inline compute constants wired.
- **ISA / Packets / Tiling:** Apple AGX SIMD32 (G13..G16 / M1..M4), TBDR tile memory / imageblocks, Morton-twiddled + lossless compression.
- **Transports:** macOS Metal (ObjC runtime), future Linux Asahi AGX DRM (bare-metal).
- **Investigate & Do:**
  1. **Metal Parity:** Wire native indirect draw/dispatch (indirect command buffers), GPU timestamps, argument-buffer bindless heaps, texture mip/array views, and native MSAA resolves in `drivers/metal.asm`.
  2. **Bare-Metal AGX (`std/gpu/apple/agx.asm`):** Track upstream Asahi Linux AGX DRM UAPI; investigate direct USC/PPP/VDM/CDM command encoding and native AGX ISA lowering (bypassing MSL text generation on Linux).
  3. **Live Silicon:** Validate on physical Apple Silicon (M1–M4) hardware.

### ARM Mali / Immortalis (`std/bifrost/drivers/mali/`)
- **Files:** `valhall.asm`, `gen5.asm`, `csf.asm`, `tiling.asm`
- **Status:** Scaffolded (new target family).
- **ISA / Packets / Tiling:** Valhall / 5th-Gen 64-bit ISA (16-wide warp), CSF (Command Stream Frontend) 64-bit queues, TBDR (IDVS on Valhall, Deferred Vertex Shading DVS on 5th Gen), 16×16 U-interleaved + AFBC / AFRC.
- **Transports:** Linux `Panthor` DRM (`VM_BIND`, CSF groups/queues, syncobj timelines).
- **Investigate & Do:**
  1. **ISA Backend:** Design `std/gpu/mali/valhall.asm` lowering from `shader_ir.asm` (referencing Mesa Panfrost/Bifrost/Valhall ISA docs).
  2. **Transport & CSF (`csf.asm`):** Implement `DRM_IOCTL_PANTHOR_*` transport + CSF ring instructions (`RUN_IDVS`, `RUN_COMPUTE`, `RUN_FRAGMENT`, `FLUSH_CACHE2`, `SYNC_ADD64`/`WAIT64`) and tiler heap allocation.
  3. **Descriptors & Tiling (`tiling.asm`):** Implement U-interleaved / AFBC superblock layouts, Framebuffer/Render-Target Descriptors (FBD/RTD), and 64-byte Texture/Plane descriptors; test on RK3588 (Mali-G610) or similar Panthor Linux hardware.

### Broadcom VideoCore VI / VII (`std/bifrost/drivers/videocore/`)
- **Files:** `v3d.asm`
- **Status:** Scaffolded (new target family for Raspberry Pi 4/5 SBCs).
- **ISA / Packets / Tiling:** QPU 16-way SIMD 64-bit VLIW dual ALU, BCL (Binning Control List) + RCL (Rendering Control List) + CSD (Compute Shader Dispatch), TBDR tile buffer + UIF tiling.
- **Transports:** Linux `V3D` DRM (`DRM_IOCTL_V3D_CREATE_BO`, `SUBMIT_CL`, `SUBMIT_CSD`, `SUBMIT_TFU`).
- **Investigate & Do:**
  1. **ISA Backend:** Design `std/gpu/videocore/qpu.asm` 64-bit VLIW QPU emitter (V3D 4.2 & 7.1).
  2. **Control Lists & UIF:** Implement BCL/RCL packet builders, CSD compute submission, and UIF micro/macro tiling layouts; validate on Raspberry Pi 4/5 Linux.

### Reference CPU & Behavioral SIM (`std/bifrost/drivers/cpu/`, `std/bifrost/drivers/sim/`)
- **Files:** `cpu/x64.asm`, `cpu/a64.asm`, `sim/model.asm` (active entries: `drivers/cpu.asm`, `drivers/sim.asm`)
- **Status:** **Active references.** CPU x64 is live-verified; CPU A64 is QEMU-AArch64 bit-exact verified; SIM is 250/250 contract-proven across 6 ABIs.
- **Investigate & Do:**
  1. **CPU:** Wire `CAP_WORKGROUP_SHARED` barrier synchronization (lowering already exists in `x64_avx2.asm`/`a64_neon.asm`), add worker-thread parallel tile rasterization, add subgroup ballot/shuffle/arith reference lowering, and investigate AVX-512 (16-wide) & AArch64 SVE backends.
  2. **SIM:** Keep SIM tracking every new Core contract (timeline sync, queries, sparse residency, mesh/RT validation) as the zero-hardware behavioral oracle.
