# Intel GPU Architecture Research & Implementation Blueprint (Gen4 → Xe3)

This document records the silicon-accurate research findings from our parallel audit of Intel GPU generations (from 2006 laptop integrated graphics through 2026 Arc Battlemage and Panther Lake), verified directly against upstream Mesa (`src/intel/{genxml,compiler,dev}`, `include/pci_ids`) and Linux kernel DRM uAPI headers (`/usr/include/drm/{i915_drm.h,xe_drm.h}`).

---

## 1. Intel GPU Generation & Architectural Floor Matrix

| Mesa `verx10` | Codename / Family | Example Hardware | Year | GRF / Min Compute SIMD | GPU VA / Softpin | Stateless A64 | Compute Dispatch | Linux KMD |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `40`–`60` | Gen4–Gen6 (965GM, GM45, ILK, SNB) | ThinkPad T61–T420, HD 2000/3000 | 2006–11 | 32B / N/A | 32-bit GGTT / aliasing PPGTT, no softpin | No | **None** (no `GPGPU_WALKER`/SLM/atomics) | `i915` |
| `70`–`75` | Gen7 / Gen7.5 (IVB, BYT, HSW) | HD 4000 / 4400 / 4600, Iris Pro 5200 | 2012–13 | 32B / SIMD8 | 32-bit aliasing PPGTT (≤2 GiB), relocs | **No** (BTI-only) | `GPGPU_WALKER` (11 dw), 64 KB SLM | `i915` |
| **`80`** | **Gen8** (Broadwell, CHV) | HD 5300–6000, Iris 6100/6200 | 2014–15 | 32B / SIMD8 | **48-bit full PPGTT + softpin** | **Yes** (HDC1 A64) | `GPGPU_WALKER` (15 dw), `MEDIA_VFE_STATE` | `i915` |
| **`90`** | **Gen9** (SKL, BXT, KBL, GLK, CFL, WHL, CML) | HD 510–630, UHD 600–630 (6th–10th gen) | 2015–20 | 32B / SIMD8 | **48-bit full PPGTT + softpin** | **Yes** (HDC1 A64) | `GPGPU_WALKER` (15 dw), `MEDIA_VFE_STATE` | `i915` |
| `110` | Gen11 (ICL, EHL, JSL) | 10th-gen 10nm Iris Plus / UHD | 2019–21 | 32B / SIMD8 | 48-bit full PPGTT + softpin | Yes (HDC1 A64) | `GPGPU_WALKER` (15 dw), `MEDIA_VFE_STATE` | `i915` |
| **`120`** | **Gen12.0** (TGL, RKL, DG1, ADL, RPL) | 11th–14th gen Iris Xe / UHD 710–770, DG1 | 2020–24 | 32B / SIMD8 (`XE` + 8-bit SWSB) | 48-bit full PPGTT + softpin | Yes (HDC1 A64) | `GPGPU_WALKER` (15 dw), `MEDIA_VFE_STATE` | `i915` (default) / `xe` |
| **`125`** | **Gen12.5 / 12.7** (DG2, ATS-M, MTL, ARL) | **Arc A310–A770**, Core Ultra 100/200 iGPU | 2022–25 | 32B / SIMD8 (`XE` + multi-pipe SWSB) | 48-bit + softpin / `VM_BIND` | **Yes (LSC UGM A64)** | **`COMPUTE_WALKER` (39 dw)** + `CFE_STATE` | `i915` / `xe` |
| **`200`** | **Xe2** (LNL, BMG) | Core Ultra 200V (130V/140V), **Arc B570/B580** | 2024–25 | **64B / SIMD16 min** (`XE2` + 10-bit SWSB) | 48/57-bit + `VM_BIND` | **Yes (LSC UGM A64)** | **`COMPUTE_WALKER` (40 dw)** + `CFE_STATE` | **`xe` only** |
| **`300`** | **Xe3** (PTL, WCL, NVL-U) | Core Ultra Series 3 (Arc B370/B390) | 2025–26 | **64B / SIMD16 min** (`XE2` + 10-bit SWSB) | 48/57-bit + `VM_BIND` | **Yes (LSC UGM A64)** | **`COMPUTE_WALKER` (40 dw)** + `CFE_STATE` | **`xe` only** |
| `350` | Xe3P (NVL-P, unreleased) | Future Nova Lake-P (`FORCE_PROBE`) | 2026+ | 64B / SIMD16 (`XE3P` + `SENDG`) | 57-bit + `VM_BIND` | Yes (`SENDG`) | `COMPUTE_WALKER` + `CFE_STATE` | `xe` only |

### Architectural Floor Verdict
**Gen8 Broadwell (`verx10 = 80`) / Gen9 Skylake (`verx10 = 90`) is the clean architectural floor.**
- Gen4–Gen6 lack general compute (`GPGPU_WALKER`, SLM, untyped atomics).
- Gen7/7.5 (Ivy Bridge / Haswell) lack 48-bit full PPGTT, lack A64 stateless 64-bit addressing (forcing BTI + Surface State tables for every buffer), and use legacy 16-bit QWord JIP/UIP and different 2-src/3-src bitfield layouts.
- Starting at Gen8/Gen9, Intel provides 48-bit full PPGTT + `i915` `EXEC_OBJECT_PINNED` softpin, HDC1 A64 stateless 64-bit addressing matching Sapphire's `buf0..buf3` VA ABI directly, scalar-everywhere `pre_xe.json` EU encoding, and hardware register scoreboarding.

---

## 2. Canonical Sapphire `--gpu` Target Split (4 Targets, 3 EU Encodings)

Keeping existing `--gpu intel_xe` (`GPU_INTEL_XE = 7`) backward-compatible for Gen12.5/12.7 (Arc Alchemist + Meteor Lake / Arrow Lake), **4 canonical targets** cover 12+ years of Intel laptops and 100% of Intel Arc dGPUs:

| `--gpu` Target | `WAVE_SIZE` | Silicon Coverage | EU ISA Encoding | Memory / Compute Dispatch | Linux Driver |
| :--- | :---: | :--- | :--- | :--- | :--- |
| **`intel_gen9`** | `8` | Gen8 (BDW) + Gen9 (SKL/BXT/KBL/GLK/CFL/WHL/CML) | `Pre_Xe` (32B GRF, HW scoreboard, `SEND`, Align16 3-src, `Wa_220160235` `ELSE` NOP) | HDC1 A64 + BTI `0xFE` SLM, `MEDIA_VFE_STATE` + `MEDIA_CURBE_LOAD` + `GPGPU_WALKER` (15 dw) | `i915` (48-bit softpin) |
| **`intel_gen12`** | `8` | Gen12.0 (TGL, RKL, DG1, ADL, RPL) | `Xe` (32B GRF, 8-bit single-pipe SWSB, `SEND` split-send, `SFID_THREAD_SPAWNER` EOT from `r112`) | HDC1 A64 + BTI `0xFE` SLM, `MEDIA_VFE_STATE` + `MEDIA_CURBE_LOAD` + `GPGPU_WALKER` (15 dw) | `i915` / `xe` |
| **`intel_xe`** *(existing)* | `8` | Gen12.5 / 12.7 (Arc Alchemist DG2, Flex, MTL, ARL) | `Xe` (32B GRF, 8-bit multi-pipe SWSB `A@1`, `SFID_MESSAGE_GATEWAY` EOT from `r112`) | **LSC** (`UGM=0xf, SLM=0xe, TGM=0xd`, 3-bit cc), `CFE_STATE` + **`COMPUTE_WALKER` (39 dw, IDD@DW18)** | `i915` / `xe` |
| **`intel_xe2`** | **`16`** | Xe2 (LNL, Arc Battlemage BMG) + Xe3 (PTL, WCL, NVL-U) | **`Xe2`** (**64B GRF**, **SIMD16 min**, 10-bit SWSB `[17:8]` + in-order `MATH` pipe, `subnr[0]` in `[33]`/`[87]`, native `UQ` ADD) | **LSC** (4-bit cc, `ExBSO` implicit), `CFE_STATE` + **`COMPUTE_WALKER` (40 dw, IDD@DW19)** | **`xe` only** |

*Note on Gen11 (Ice Lake / Elkhart Lake / Jasper Lake):* Gen11 is a 1-generation silicon orphan that renumbered `DataType` (`F: 7→9`, `HF: 10/11→8`), removed 3-src `Align16` (requiring 3-src `Align1`), changed the Barrier ID mask to `0x7F000000`, and cleared EOT bit 4 (`0x82000000`). It can be added later as an encoder sub-mode if needed without cluttering the canonical target list.

*Note on macOS Intel Macs (Gen7–Gen11):* Already supported via `--target darwin_x64 --gpu apple_msl` (`std/gpu/backend_gpuapple_msl_abidarwin_x64.asm`), where Apple's Metal driver compiles MSL directly to Intel EU machine code.

---

## 3. Audit Findings on Existing Sapphire Intel Modules

Our line-by-line audit against Mesa `pre_xe.json`, `xe.json`, `genxml/*.xml`, and `/usr/include/drm/xe_drm.h` uncovered fatal real-silicon defects across all three layers of Sapphire's existing Intel skeleton:

1. **`std/gpu/intel/eu.asm` (2,343 lines, copy-pasted boilerplate):**
   - Wrong DW0..DW3 ALU bitfields: `COND_MODIFIER`/`MATH_FC`/`SYNC_CTRL` placed at `DW0[23:20]` instead of `DW2[31:28]` (`[95:92]`); `SATURATE` placed at `DW0[31]` (which is `NoMask`!) instead of `DW1[2]` (`[34]`); `SRC0_TYPE` at `DW2[3:0]` instead of `DW1[11:8]`; `SRC1_TYPE` at `DW3[3:0]` instead of `DW2[27:24]`; `SRC0`/`SRC1` regfile bits wrong; vector ALU regioning left `<0;1,0>` (scalar broadcast) instead of `<8;8,1>`.
   - Every `DataType` enum value used Gen11 instead of Gen12+/Xe (`UD=2, D=6, UW=1, W=5, HF=9, F=10, UQ=3`).
   - `SWSB_SBID_0 = 0x10` is invalid on every generation (`0x40` on Gen12/12.5, `0xc0` on Xe2/Xe3).
   - `SFID_SLM` set to `0xc` (`HDC1`) instead of `0xe` (`GEN_SFID_SLM`).
   - `SEND` `desc` / `ex_desc` written flat to `DW3` instead of scattered across the 5+5 hardware bitfields; all LSC descriptors (`UGM_LOAD/STORE_D32`, `SLM_LOAD/STORE_D32`) had wrong `mlen`/`rlen`/`addr_size`/`data_size` and omitted split-send `src1` + `ex_mlen`.
   - `OP_MAD` used 2-src encoding and `a * b + c` operand order instead of 3-src encoding and Intel's `src0 + src1 * src2`.
   - Emitted illegal 32×32 integer `MUL` (only 32×16 is legal pre-Xe3P; must lower via 3-insn `MUL`/`MUL`/`ADD`) and illegal `ADD.UQ` on Gen12.0/12.5 (must lower via `ADDC` + `ADD`).
   - Broken EOT: sent from `r0` instead of `r112..r127`, used `SFID_THREAD_SPAWNER` on Gen12.5+ instead of `SFID_MESSAGE_GATEWAY (0x3)`, omitted `NoMask` and `Wa_14013672992` (`@1`).
   - Broken `SH_OP_BARRIER`: missing committed SLM memory fence + stall before Gateway signal, raw `r0` payload instead of per-gen formatted `m0.2`, emitted `sync.nop` instead of `sync.bar (func=0xe, SWSB=0)`.
   - Broken control flow (`IF`/`ELSE`/`BREAK` omitted `UIP` in `DW2` and `SRC0_IS_IMM`), wrong `UD` read of 16-bit `UW` `local_id`, and 44 of 83 `ShaderIr` ops missing.

2. **`std/gpu/intel/{mi_regs,cmd,compute,gfx}.asm` (11 Critical + 7 High GenXML bugs):**
   - `COMPUTE_WALKER` hardcoded to 39 dw (`0x72080025`, IDD@DW18) — hangs Xe2/Xe3 which require 40 dw (`0x72080026`, IDD@DW19, `SIMT16/32` only) and invalid on Gen12.0 (`GPGPU_WALKER`).
   - `INTERFACE_DESCRIPTOR_DATA` encoded SLM size linearly (`bytes / 4096`, Gen8 only) instead of the Gen9–Xe3 logarithmic table (`0=0K, 1=1K, 2=2K, 3=4K, 4=8K, 5=16K, 6=32K, 7=64K`), and never set `BarrierEnable` / `NumberOfBarriers`.
   - `MI_SEMAPHORE_WAIT` hardcoded to 5-dw Xe2 length (`0x0e000003`) — invalid on Gen8–Gen12.5 (4 dw, `0x0e000002`).
   - `MI_STORE_DATA_IMM_HDR64` omitted `DW0[21]` (`Store Qword`).
   - `PIPE_CONTROL` omitted `DW0[11]` (`Untyped Data Port Cache Flush Enable`), causing stale LSC reads on Gen12.5+/Xe2+.
   - `3DSTATE_DEPTH_BUFFER` placed format at bit 18 instead of `[26:24]`, swapped & mis-shifted Width/Height, used 8 dw on Gen12.5 (needs 10 dw `0x78050008`), and left Tiled Mode = 0 (reserved).
   - `3DSTATE_PS` kernel enable moved from `DW6[0]` to `DW1[0]` on Xe2/Xe3; `write_rt_surface_state` left `VALIGN=0`, `MOCS=0`, and `SCS=ZERO` instead of identity `RGBA` (`0x09670000`).

3. **`std/gpu/backend/intel_xe.asm` & `std/abi/drm.asm` (8 Backend Showstoppers):**
   - `cmd_dispatch` never bound `buf0..buf3` or `uniforms[0..63]` (`indirect_data_va = 0`, `binding_table_off = 0`).
   - Short-running VM (`flags = 0`) submitted `XE_SYNC_TYPE_USER_FENCE` (`-EOPNOTSUPP` in `xe.ko`); `wait` hardcoded `compute_queue_id` even for render submissions.
   - `pat_index = 0` (incoherent `COH_NONE` on MTL/LNL/BMG), `placement = 1` & `min_align = 4096` hardcoded without querying `MEM_REGIONS` or `CONFIG` (breaks 64 KiB Arc VRAM).
   - `device_open` hardcoded `/dev/dri/renderD128` without scanning `128..135` or `O_CLOEXEC` and hardcoded `engine_instance = 0, gt_id = 0`.
   - Missing `DrmXeMemRegion`, `DrmXeEngine`, `DrmXeGt.ip_ver_*`, all `i915` uAPI structs/ioctls, `slab_export_dmabuf`, `tex_write_desc`, and `std/gpu/backend_gpuintel_*.asm` auto-selectors.

---

## 4. Verified Silicon ABI & Design Choices

### 4.1 Compute Payload & Uniform Delivery
- **Gen8 / Gen9 / Gen12.0 (`GPGPU_WALKER`)**: Set `GPGPU_WALKER.IndirectDataLength = 0` and deliver constants via `MEDIA_CURBE_LOAD` (relative to `DynamicStateBaseAddress`):
  - Cross-thread (`IDD.DW7 = 9` GRFs): `r1` = `buf0..buf3` (4 × 64-bit VAs), `r2..r9` = `u0..u63`.
  - Per-thread (`IDD.DW5[31:16] = 1` GRF): `r10.0:ud` = `subgroup_id` (`0..threads_per_tg-1`); shader computes `linear_id = subgroup_id * 8 + lane_id` and derives `local_id.xyz`.
  - Follow `GPGPU_WALKER` with `MEDIA_STATE_FLUSH`.
- **Gen12.5 & Xe2 / Xe3 (`COMPUTE_WALKER`)**:
  - `Emit Local = XYZ (7)` + `Generate Local ID = 1` delivers 16-bit `UW` local IDs in **`r1`, `r2`, `r3`** (on **Xe2/Xe3 SIMD16**, hardware allocates **one full 64-byte physical GRF per coordinate**, placing `local_id.x/y/z` in the lower 32 bytes `r1..r3[0..15]:uw`!).
  - Avoid `COMPUTE_WALKER.IndirectDataLength` (context-save/restore errata & `GeneralStateBaseAddress` 32-bit offset limit). Instead set **`Emit Inline Parameter = 1`** and pass the full **64-bit GPU VA** of the `{buf0..buf3, u0..u63}` argument block in **`InlineData[0..1]`** (lands in **`r4.0..1:ud`** after `r1..r3`!).

### 4.2 Workgroup Barrier & SLM Fence Sequences
- **Gen9**: Committed `HDC0` `MEMORY_FENCE` (`0x0211e000`, `rlen=1`) + dummy `mov` stall -> `m0 = 0`, `m0.2 = r0.2 & 0x0f000000` (with `IDD.GlobalBarrierEnable=0`, also Gen8-safe!) -> `send.gtwy` (`0x02000004`, `NoMask`) -> `wait n0.0`.
- **Gen12.0**: `(W) sync.allwr` -> committed `HDC0` fence (`0x0211e0fe`, `rlen=1`, `$0`) -> `sync.nop ($0.dst)` -> `m0 = 0`, `m0.2 = r0.2 & 0x7f000000` -> `send.gtwy` (`0x02000004`, `$0`) -> `(W) sync.bar (1) null` (`SWSB=0`).
- **Gen12.5**: `(W) sync.allwr` (`Wa_14014063774`) -> `send.slm` (`SFID=0xe`, `0x0210029f`, `$0`) -> `sync.nop ($0.dst)` -> `m0 = 0`, duplicate `r0.2[31:24]` into `m0.2[31:24]` AND `m0.2[23:16]` -> `send.gtwy` (`0x02000004`, `$0`) -> `(W) sync.bar (1) null` (`SWSB=0`).
- **Xe2 / Xe3**: Same as Gen12.5, zero 64B `m0` with `mov (16)`, plus `m0.2 |= 0x100` (Active Threads Barrier).

### 4.3 Unified Linux DRM Backend (`i915` + `xe`)
- One `std/gpu/backend/intel_drm.asm` scans `/dev/dri/renderD128..135` (`O_RDWR | O_CLOEXEC`) and dispatches via `DRM_IOCTL_VERSION` (`"xe"` vs `"i915"`):
  - **`xe`**: Short-running VM (`DRM_XE_VM_CREATE_FLAG_SCRATCH_PAGE`) + **`DRM_XE_SYNC_TYPE_SYNCOBJ`** (`VM_BIND` signals `syncobj_bind`, `XE_EXEC` waits `syncobj_bind` & signals `syncobj_exec`, `DRM_IOCTL_SYNCOBJ_WAIT` handles `wait`/`poll`), queried `MEM_REGIONS`/`ENGINES`/`GT_LIST` (`ip_ver_major/minor`), coherent platform `pat_index` + `WB` caching.
  - **`i915`**: 48-bit PPGTT softpin (`EXEC_OBJECT_PINNED | EXEC_OBJECT_SUPPORTS_48B_ADDRESS`), `GEM_CREATE` / `GEM_CREATE_EXT`, `GEM_MMAP_OFFSET` (`FIXED` on dGPU, `WC`/`WB` on iGPU + `GEM_MMAP_GTT` fallback), `DRM_IOCTL_I915_GEM_WAIT` (works back to Linux 3.6 / Broadwell), CCS/RCS engine selection via `DRM_I915_QUERY_ENGINE_INFO`.

### 4.4 Self-Host Peak RSS Budget (`< 128 MiB`)
- Existing `std/gpu/intel/eu.asm` is 2,343 lines of duplicated lowering inside `src/sapphire.asm`.
- Rewriting `std/gpu/intel/eu.asm` as a single compact **table-driven 3-ISA lowerer** (`PRE_XE`, `XE`, `XE2`) covering all 83 `ShaderIr` ops targets ~1,500–1,800 lines — **reclaiming** self-host peak RSS below the current `126.89 MiB` ceiling.

---

## 5. Phased Implementation Roadmap (Small, Verified, Pushable Milestones)

- **I0 (this commit):** Research swarm synthesis & architecture blueprint (`docs/intel-gpu-architecture.md`).
- **I1:** Layer-0 DRM uAPI (`i915` + complete `xe` `MemRegion`/`Engine`/`GMD_ID` in `std/abi/drm.asm`) + `std/gpu/intel/{mi_regs,xe_regs}.asm` fixes, verified bit-exact against `/usr/include/drm/{i915_drm.h,xe_drm.h}` C oracles & Mesa GenXML.
- **I2:** Compact table-driven 3-ISA `std/gpu/intel/eu.asm` covering `intel_gen9`, `intel_gen12`, `intel_xe`, and `intel_xe2` across all 83 `ShaderIr` ops + independent Mesa JSON-driven (`pre_xe.json`/`xe.json`) decoder, static silicon linter, and calibrated SIMD8/SIMD16 multi-thread EU emulator (`tests/intel_eu_emu.py`, `tests/test_std_gpu_intel_eu.sh`).
- **I3:** Fix all GenXML command-streamer, compute (`GPGPU_WALKER` + `COMPUTE_WALKER` 39/40 dw, logarithmic SLM, MOCS, barriers), and 3D (`3DSTATE_DEPTH_BUFFER`, `3DSTATE_PS`, `write_rt_surface_state`) bugs in `std/gpu/intel/{cmd,compute,gfx}.asm` with Mesa GenXML XML-driven oracles (`tests/test_std_gpu_intel_cmd.sh`).
- **I4:** Wire `--gpu intel_gen9`, `intel_gen12`, `intel_xe`, `intel_xe2` (`WAVE_SIZE=16`) across `src/`, `Makefile`, `tools/hydro/shader.asm`, `tests/difftest/*`, and `tests/test_gpu_g3_ops.sh`; verify byte-identical self-host `s1 == s2` and `< 128 MiB` RSS (`test_ruby_exe.sh`).
- **I5:** Unified Layer-2 `std/gpu/backend/intel_drm.asm` (`i915` + `xe`), `std/gpu/backend_gpuintel_{gen9,gen12,xe,xe2}.asm` auto-selectors, `std/display/intel.asm` Battlemage/Panther Lake/Pipe D update, `docs/portable-gpu-shaders.md`, `tools/run_suites.py`, and full 4-target E2E tests.
- **I6:** Adversarial post-implementation silicon audit by Carbon, fix all findings, regenerate `std/manifest.{toml,kidx}`, and verify full `make check`.
