# Defogger: GPU hardware tracing and debugging investigation

> **Implementation status (post-investigation):** This document is the preserved 2026-11-30 design and hardware-tracing research report. Many deliverables from §8 are now implemented in `tools/defogger/`: KHD hardware descriptions & `gpu-specgen` ([`../khd.md`](../khd.md)), offline GPU ISA decoders for RDNA2/RDNA3/Adreno `ir3`/SPIR-V (`tools/defogger/arch/gpu/`), DRM submission capture for `amdgpu`/`msm`/`dxg` ([`../gpu-capture.md`](../gpu-capture.md)), graphics draw-state & surface inspection ([`../gpu-graphics.md`](../gpu-graphics.md)), deterministic compute replay & differential debugging ([`../gpu-replay.md`](../gpu-replay.md)), user-PM4 counters/SQTT/SPM & RGP `.rgp` export ([`../gpu-perf.md`](../gpu-perf.md)), AMDKFD wave debugging ([`../gpu-waves.md`](../gpu-waves.md)), GFX10.3 shader breakpoints/single-step/watchpoints ([`../gpu-breakpoints.md`](../gpu-breakpoints.md)), and unified CPU+GPU views ([`../gpu.md`](../gpu.md)).

**Investigation:** 2026-11-30, read-only; host `/home/sky/Projects/sapphire`.
**Local revision observed:** `3a93c18d0e3efae2ff8ea98edb3b96b81c173b62`.
**Scope:** an assembly implementation of a universal debugger, not a proposal to replace the kernel GPU driver.

## Executive conclusions

1. Both installed GPUs are **RDNA2**, not RDNA3: Navi 22 `gfx1032` and Raphael `gfx1036`. Their render-node numbering does not follow card numbering.
2. The highest-value first feature is **cooperative recording at Sapphire's submission boundary**, with an offline PM4/ISA decoder and BO/VA lifetime database. An assembly-only implementation needs no libdrm, root, kernel changes, or physical-register access.
3. `ptrace` can capture the same ioctl graph without modifying the inferior, but cannot obtain a coherent snapshot of arbitrary running GPU memory merely by stopping CPU threads.
4. Existing register constants are useful **generated outputs**, not a sufficiently expressive source of truth. Extend `gpu-specgen` to preserve a typed, versioned hardware-description IR and emit both assembly constants and compact decoder metadata.
5. ROCgdb/KFD debugging is **not a drop-in debugger for Sapphire's DRM GFX or DRM COMPUTE submissions**. KFD-managed queues, runtime/trap ABI, device support, and a debugger/inferior relationship are prerequisites.
6. SQTT and SPM can be configured through user command streams on supported AMD driver/hardware combinations. **Unprivileged does not mean isolated or non-interfering**: configuration, counters, clocks, stalls, and trace bandwidth can affect other work.
7. MMIO access, SQ wave halting, VFIO reassignment, and replay are **for a separately reserved device/lab**, never automatic diagnostic fallbacks on this shared host.
8. “Universal” should mean a common event/address/source model with explicit vendor capability adapters—not one packet format, one wave-control mechanism, or cross-generation binary replay.

### Safety and evidence boundary

No `/dev/dri/*` device was opened. No DRM/debugfs interface was read or written; no `umr`, GPU workload, display application, build, driver reconfiguration, trace activation, perf recording, or ptrace attachment was run. Repository files were only read. Device inspection used `lspci -nn`, sysfs symlinks, `vendor/device/revision/uevent`, and passive `ip_discovery` **identification** attributes. Read-only `/proc/sys` policy and `uname` were also inspected. The only authored artifact is this report outside the repository.

“Observed” below means local source/passive identification. “Supported upstream mechanism” means source/documentation evidence, **not validation on these particular GPUs/kernel**. Future experiments described here were not performed. Another agent is optimizing GPU performance now; even ordinary recording overhead or extra timestamp ioctls must wait for coordination.

## 1. Host inventory and backend mapping

| DRM card | Render node, from sysfs symlink | PCI BDF | Vendor:device / rev | Passive GC IP discovery | Identification | Sapphire mapping |
|---|---|---|---|---|---|---|
| `card0` | `renderD129` | `0000:12:00.0` | `1002:164e` / `c1` | `10.3.6` | Raphael integrated Radeon 610M-class GPU, `gfx1036` | `--gpu amd_rdna2`; AMD DRM backend |
| `card1` | `renderD128` | `0000:03:00.0` | `1002:73df` / `c1` | `10.3.2` | Navi 22; PCI ID spans RX 6700/6700 XT/6750 XT and mobile variants, `gfx1032` | `--gpu amd_rdna2`; AMD DRM backend |

Both `uevent` files report `DRIVER=amdgpu`. Subsystem IDs were `1043:8877` for Raphael and `1eae:6601` for Navi 22; the broad PCI description alone is not proof of an exact retail SKU or CU count.

Exact GC discovery files read: `/sys/class/drm/card{0,1}/device/ip_discovery/die/0/GC/0/{major,minor,revision}`. These reported the triples above. **PCI revision `c1` and GC revision `2`/`6` are different namespaces.** Mapping render nodes used `/sys/class/drm/renderD*/device` symlinks, not device opens.

Host kernel: `7.2.15-4-omarchy`. Observed policies: `perf_event_paranoid=2`, Yama `ptrace_scope=1`, `kptr_restrict=0`. None of these proves tracefs ACLs, Linux capabilities, KFD support, or permission to access unrelated users' processes.

Local source distinctions:

* `std/gpu/backend_gpuamd_rdna2.asm` and `backend_gpuamd_rdna3.asm` both import the **same** `amd/{pm4,compute,cmd,gfx,cmd_gfx}.asm`, `drm/amdgpu_rt.asm`, and `backend/amd_drm.asm`. The RDNA3 selector is not evidence that all graphics state/register programming is RDNA3-qualified.
* `std/gpu/amd/rdna.asm` has separate `rdna_lower_shader_ir` / `rdna3_lower_shader_ir` entry points feeding a generation-selectable lowerer. Shader instruction selection and command-state compatibility must be tracked separately.
* `std/gpu/spirv.asm` is a portable shader representation/backend component, not a DRM submission protocol. SPIR-V would still need an API/driver adapter for command capture.
* Adreno `ir3.asm`, PM4 and command encoders are relevant to portability, but no Adreno GPU was identified on this host. The inspected runnable Adreno backend is DXG/Win32-oriented; MSM UAPI declarations are not proof of an implemented Linux MSM runtime.

**Device identity for captures:** store BDF, vendor/device/subsystem IDs, GC/IP triple, firmware/driver version when legitimately available, backend/compiler revision, and BO address-space ID. Do not select by `cardN` alone. Linux documents informational PCI sysfs files separately from active resource/configuration interfaces. [S1, S2]

## 2. Current Sapphire GPU submission path

### 2.1 Local evidence map

Paths are relative to the repository; line numbers describe the inspected checkout and may move during concurrent development.

| Source | Relevant evidence |
|---|---|
| `std/gpu/types.asm:119–160,250–275` | Slabs, suballocated buffers/arenas, 48-byte `GpuCmdBuf`, 24-byte `GpuFence` |
| `std/gpu/backend/amd_drm.asm:299,343,475,535,554` | Compute submit/wait; multi-queue submit and queue-aware fence operations |
| `std/gpu/drm/amdgpu_rt.asm:146,383,509,731,803,841,910` | Open/probe, allocation, CS graph, wait, timestamp, shared-BO submission |
| `std/abi/drm.asm` | Exact ioctl encoding and fixed-width ABI structures; AMD, MSM, DRM syncobj declarations |
| `std/gpu/amd/cmd.asm:109,267,493,588` | IB setup, dispatch, timestamp, completion/padding |
| `std/gpu/amd/compute.asm` | RDNA2 register state, dispatch and cache barriers |
| `std/gpu/amd/{pm4,pm4_regs,gfx10_regs,gfx10_3d_regs,gfx,cmd_gfx}.asm` | Packet emitters, symbolic registers, graphics state/draw streams |
| `std/gpu/adreno/{pm4,pm4_regs,a7xx_cs_regs,a7xx_3d_regs,cmd,ir3}.asm` | Type-4/7 encoder and A7xx state/ISA |
| `std/gpu/backend/adreno_dxg.asm:740+`, `std/gpu/dxg/{rt,win32}.asm`, `std/abi/dxg.asm:416+` | GPUVA submission and monitored-fence handling on DXG/Windows |
| `tools/gpu-specgen/main.go:167,501,553` | XML/AMD-JSON ingestion and flattened assembly emission |

### 2.2 Initialization and BO/VA lifecycle

1. `amdgpu_open_path` opens the chosen render node `O_RDWR|O_CLOEXEC`; verifies `DRM_IOCTL_VERSION` driver string `amdgpu`.
2. It issues `AMDGPU_INFO_DEV_INFO` (`0x16`), optional MEMORY (`0x19`), HW_IP_INFO (`0x02`) for GFX (`0`) and COMPUTE (`1`). It records CU count, wave-front-size information, timestamp frequency, VA range, GFX major/minor, ring masks and IB start alignment. The runtime information field does not override the explicit Wave32 dispatch setting.
3. It creates a context with `AMDGPU_CTX_OP_ALLOC_CTX=1`, LOW priority `-512`, falling back to normal priority on failure. LOW priority is not a hang-prevention guarantee.
4. `amdgpu_open_auto` scans `renderD128…135`, opens/probes/closes each supported device, selects highest active CU count, then reopens it. **This is active device access and must not be used by a passive Defogger inventory command.**
5. `amdgpu_bo_alloc` rounds size to 4 KiB; GEM_CREATE alignment is 4096. Normal host-visible storage is GTT with CPU_ACCESS_REQUIRED and VM_ALWAYS_VALID. Shader-code/device-local-with-host-visible allocations request `VRAM|GTT` with CPU access; pure device-local allocations request VRAM with NO_CPU_ACCESS. Exportable storage clears VM_ALWAYS_VALID.
6. CPU mapping, if requested/appropriate: GEM_MMAP returns a **DRM mmap offset**, then `mmap(PROT_READ|PROT_WRITE,MAP_SHARED,fd,offset)`. This is not the GPUVA or physical address.
7. GPUVA comes from a 64-KiB-aligned bump cursor. Initial cursor is `max(driver VA offset,0x10000000)`, rounded to 2 MiB. GEM_VA MAP maps the allocation, offset zero, with READABLE|WRITEABLE|EXECUTABLE and zeroed extension/sync fields. Defogger should preserve actual flags, not assume all future allocations are RWX.
8. The caller-owned slab records CPUVA, GPUVA, size, handle, flags and backend. Buffers/arenas can suballocate a slab: capture **slab/BO ownership plus subrange identity**, not a fictional GEM handle per `GpuBuffer`.
9. Freeing unmaps GPUVA, unmaps CPUVA and GEM_CLOSEs the handle. Export uses PRIME_HANDLE_TO_FD with CLOEXEC|RDWR. Imported/exported dma-bufs and other writers become replay dependencies.

The kernel owns BO residency, VM page-table updates, hardware-ring scheduling and hardware fence emission. Sapphire is direct-to-DRM userspace, **not bare-metal control of the physical ring/doorbell**. The kernel may add preambles, VM flushes, ring packets and fence/interrupt commands that never appear in the userspace IB. [S3, S4]

### 2.3 Command construction and shader ABI

`GpuCmdBuf` layout: `ib_gpu_va:u64@0`, `ib_cpu_va:u64@8`, `ib_cap_bytes:u64@16`, `cursor_bytes:u64@24`, `dispatch_count:u32@32`, `flags:u32@36`, sticky `err:i32@40`, pad.

`amd_cmd_begin` takes an existing CPU-mapped GPU buffer, validates nonzero/dword-aligned addresses and capacity ≥64 bytes, and resets cursor/count/error. `AmdPm4Stream` overlays its base/count/capacity in **dwords**. Recorders must not confuse its dword count with `cursor_bytes` or CS `ib_bytes`.

Pipeline initialization uploads a 256-byte-sized/aligned shader allocation and records metadata. The inspected compute emitter:

* Invalidates instruction/scalar/vector/L1/L2 state with ACQUIRE_MEM before dispatch.
* Programs `COMPUTE_PGM_LO/HI` from shader GPUVA shifted right eight, RSRC1/2 (VGPR allocation in eight-register units, float/WGP/memory-ordering flags, 16 user SGPRs, workgroup/thread IDs, LDS), RSRC3/resource limits/scratch-ring size, and local dimensions.
* Programs USER_DATA_0…15: four 64-bit buffer addresses in `s0…s7`, eight 32-bit uniforms in `s8…s15`.
* Emits DISPATCH_DIRECT with grid dimensions and initiator `0x8005`, including **Wave32**.
* Defaults to CS_PARTIAL_FLUSH then ACQUIRE_MEM with GLV/GL1 invalidation and GL2 writeback/invalidation. `NO_FLUSH` omits this; `L1_ONLY` retains L2. A recorder must preserve these distinctions: adding “helpful” flushes can hide bugs.
* Graphics uses the corresponding gfx/cmd_gfx emitters: context/uconfig/SH state, draws/indirect addresses, render/depth/texture descriptors, barriers and timestamps. Shader pointers, indirect buffers, descriptors and draw-state dependencies need address annotations.

`amd_cmd_end` pads to **eight dwords / 32 bytes** with NOPs and performs `sfence`. The runtime queried IB alignment is metadata, but the inspected command-end routine uses this fixed padding. A replay validator should enforce the actual target's start **and size** requirements rather than extrapolate from it.

`amd_cmd_timestamp` emits eight-dword RELEASE_MEM, BOTTOM_OF_PIPE_TS, timestamp data selection, memory destination, GL2 writeback. `amd_cmd_marker32` uses the corresponding 32-bit value selection. These are **commands inserted into a workload**, not passive observations.

### 2.4 Exact AMD CS graph and ABI

For the inspected 64-bit Linux ABI, these are the literal local values; field offsets are byte offsets. Linux UAPI is authoritative for kernel-version differences. [S3]

| Ioctl | Local value | Argument and useful fields |
|---|---|---|
| DRM VERSION | `0xc0406400` | `DrmVersion` 64 B; indirect name/date/description buffers |
| GEM CREATE | `0xc0206440` | 32-B input `{u64 size,alignment,domains,domain_flags}`; output handle `u32@0` overwrites union |
| GEM MMAP | `0xc0086441` | 8-B input handle/pad; output `u64 offset@0` |
| CTX | `0xc0106442` | 16-B `{u32 op,flags,ctx_id; i32 priority}`; allocation returns context at offset 0 |
| BO LIST | `0xc0186443` | 24-B `{u32 op,list_handle,count,entry_stride; u64 entries@16}`; declared, not used as a separate ioctl by these submit routines |
| CS | `0xc0186444` | 24-B `{u32 ctx@0,bo_list_handle@4,num_chunks@8,flags@12;u64 chunks@16}`; output `u64 sequence@0` |
| INFO | `0x40206445` | 32-B `{u64 return_pointer@0;u32 return_size@8,query@12;16-B query union@16}`; `_IOC_WRITE` despite writing through return_pointer |
| GEM WAIT IDLE | `0xc0106447` | 16-B handle/flags/absolute timeout; declared |
| GEM VA | `0x40406448` | **64 B** local/new UAPI; fields below |
| WAIT CS | `0xc0206449` | 32-B `{u64 seq@0,absolute_timeout@8;u32 ip@16,instance@20,ring@24,ctx@28}`; output busy status `u64@0` |
| GEM CLOSE | `0x40086409` | 8-B handle/pad |
| PRIME HANDLE_TO_FD | `0xc00c642d` | 12-B handle/flags/returned fd |

GEM_VA: `handle:u32@0,pad@4,operation@8,flags@12,va:u64@16,offset:u64@24,size:u64@32,vm_timeline_point:u64@40,vm_timeline_syncobj_out:u32@48,num_syncobj_handles:u32@52,input_fence_syncobj_handles:u64@56`. Older deployed UAPIs commonly have the 40-byte prefix and differently sized ioctl encoding. **Decode by actual request/size and explicit version profile; never rewrite a captured ioctl to “the latest constant.”** The current upstream UAPI fetched for this investigation includes the 64-byte extension.

The CS pointer graph is:

```text
ioctl(fd, CS, &cs_union)
  cs.chunks -> u64 chunk_pointer_array[cs.num_chunks]
    each element -> { u32 chunk_id, u32 length_dw, u64 chunk_data }  // 16 B
      IB chunk_data -> { u32 pad,flags; u64 GPUVA;
                         u32 ib_bytes,ip_type,ip_instance,ring }     // 32 B
      optional BO_HANDLES chunk_data -> BO-list input                // 24 B
        bo_info_ptr -> { u32 handle, u32 priority } entries           // 8 B each
```

`amdgpu_submit_ib` builds one IB chunk (`id=1,length_dw=8`), flags/pad/instance zero, caller-supplied IP/ring/GPUVA/byte length. `bo_list_handle=0`, CS flags zero, chunk count one; most BOs are VM_ALWAYS_VALID. After `sfence`, it submits CS and records the returned sequence in `dev.last_seq` and optional output pointer.

`amdgpu_submit_ib_bo` always uses ring zero and adds `BO_HANDLES` (`id=6,length_dw=6`) only when a shared GEM handle is nonzero. Its BO-list payload has count one, entry size eight, operation/list handle zero and priority zero. This supplies residency/implicit synchronization for the exportable/shared BO, rather than a persistent BO-list handle. **The single listed shared BO is not the whole process's GPU memory working set**; VM_ALWAYS_VALID allocations remain essential capture inputs.

`backend/amd_drm.submit` chooses COMPUTE IP 1/ring 0. `submit_queue` chooses GFX IP 0 or COMPUTE IP 1/ring 0 and the optional shared-BO path. It returns a `GpuFence`:

* `value@0` = CS sequence.
* `fence_cpu_va@8` = zero.
* `sync_obj@16` = **queue/IP discriminator** for queue-aware submissions, zero for the basic compute-only path—not a DRM syncobj handle.
* `backend_tag@20` = AMD DRM.

Fence identity is `(DRM file/VM lifetime, context, IP, instance, ring, sequence)`, not sequence alone. User-space sequence, DRM scheduler fence sequence, and hardware ring fence sequence need not be numerically identical.

### 2.5 Waits, syncobjs and observability traps

`amdgpu_wait_cs` passes its timeout directly to WAIT_CS, tests returned status `0=done,1=busy`, and executes `lfence` on success. Its argument is **absolute CLOCK_MONOTONIC nanoseconds**, not a duration. The higher-level `wait`/`wait_fence` wrappers convert **every nonzero timeout to `-1` / infinite**; zero is polling. Thus a positive “timeout_ns” at that API is not a bounded wait. A Defogger watchdog must use its own CPU deadline plus polling, or a separately implemented true absolute timeout—not reuse the existing positive-timeout wrapper. [S3, S4]

Local ABI declarations include:

| Generic DRM syncobj ioctl | Local value | Structure |
|---|---|---|
| CREATE | `0xc00864bf` | 8-B `{handle,flags}` |
| DESTROY | `0xc00864c0` | 8-B handle/pad |
| WAIT | `0xc02864c3` | 40-B handles pointer, absolute timeout, count, flags, first_signaled, pad, deadline extension |

CS chunk constants `SYNCOBJ_IN=4`, `SYNCOBJ_OUT=5` and a 16-byte `{handle,flags,point}` struct also exist. **The inspected AMD submit path does not create/use these syncobjs or emit dependency chunks.** Binary chunks historically use semaphore-handle entries; timeline wait/signal use their distinct chunk IDs and 16-byte entries in upstream UAPI. Do not attach the local 16-byte type to every chunk merely because its name contains “syncobj.”

No explicit dependencies across GFX/COMPUTE are emitted by these routines. Host waits, memory-ordering packets, and implicit shared-BO dependencies can provide ordering; capture actual use rather than invent a complete DAG from submission order.

### 2.6 Practical interception without driver changes

**Preferred cooperative mode:** a small assembly hook or optional backend-ops wrapper at allocation/map/free, pipeline creation, command end, submit entry/exit and fence completion. Record immutable shader identity/source mapping, semantic dispatch/draw arguments, nested PM4 and exact pre-submit IB bytes; snapshot tracked input BOs only after their producers have completed. Copy ioctl pointer graphs **before** union inputs are overwritten and capture outputs immediately on return. A preallocated append-only CPU ring and separate writer avoid I/O in the hot path. Mark dropped records rather than silently treating them as a complete capture.

**External mode:** launch the inferior under `PTRACE_TRACEME`/`PTRACE_SEIZE` and syscall tracing, monitor `openat/close/dup*/mmap/munmap/ioctl` plus process/thread/fork/exec lifetime. On x86-64 ioctl syscall entry is `orig_rax=16`, `rdi=fd,rsi=request,rdx=arg`; on AArch64 it is syscall 29 in `x8`, arguments `x0…x2`. Resolve CS's array-of-pointers, chunk payloads and BO entries with bounded `process_vm_readv` or ptrace memory reads. Capture the return value/errno and output union at exit. Follow DRM mmap offsets to CPU mappings and GPUVA mappings from GEM_VA.

Limitations:

* A static freestanding assembly program may bypass libc entirely: `LD_PRELOAD` is not a universal interception point.
* Stopping one submitting CPU thread does not stop sibling writers or an already-running GPU. Stop relevant CPU threads/cooperate; wait for predecessor GPU fences before claiming snapshot consistency. GPU-written indirect IBs require capture at the correct producer boundary.
* Pure VRAM/NO_CPU_ACCESS BOs need a cooperative readback/staging operation or a specifically supported mapping—not arbitrary `process_vm_readv`. That is active GPU work and currently forbidden.
* An attach after allocation misses handle/VA/content history. Mark capture incomplete rather than infer it.
* Track fd duplication, shared file descriptions, dma-buf transfers and handle reuse; ioctl number `0x…6440` means different things for AMD/MSM/Xe. Dispatch by driver and architecture/ABI.
* Yama scope 1 permits the usual dumpable child debugging relationship; unrelated-process attach normally needs explicit `PR_SET_PTRACER` consent or CAP_SYS_PTRACE plus all applicable checks. Neither route is authorized here. [S5]

### 2.7 Adreno/MSM and DXG portability boundary

`std/abi/drm.asm` declares MSM GET_PARAM `0xc0186440`, GEM_NEW `0xc0106442`, GEM_INFO `0xc0186443`, GEM_SUBMIT `0xc0486446`, WAIT_FENCE `0x40206447`, SUBMITQUEUE_NEW `0xc00c644a`, CLOSE `0x4004644b`. The submit is 72 B: flags/fence/counts, BO pointer at 16, command pointer at 24, fence fd at 32, queue ID at 36, in/out syncobj pointers at 40/48, counts at 56/60 and stride at 64. BO entries are 16 B; command entries are 32 B with submit index, byte offset/size, relocation count/pointer. These form a second ioctl protocol decoder, **not an observed AMD path**. [S20]

The actual inspected Adreno DXG backend allocates Windows-style resources, makes allocations resident, maps GPUVA and waits for paging fences; creates a monitored fence with CPU/GPU addresses. Submission builds 384-B `D3dkmtSubmitCommand`: GPU command address `u64@0`, length `u32@8`, flags `@12`, broadcast-context count `@24`, first context `@28`, private data pointer `@288`/size `@296`. It performs `dsb sy`, submits, then separately signals the next monitored-fence value.

For Linux `/dev/dxg`, the local ioctl values include SUBMIT `0xc180470f`, CREATE_ALLOCATION `0xc0484706`, MAKE_RESIDENT `0xc030470b`, MAP_GPU_VA `0xc068470c`, LOCK2 `0xc0184725`, CREATE_SYNCOBJ `0xc0604710`, SIGNAL_GPU2 `0xc0604733`, WAIT_CPU `0xc028473a`, QUERY_CLOCK_CALIBRATION `0xc028473d`. The signal structure is 96 B with indirect objects/contexts/value arrays; the wait structure is 40 B with object/value arrays.

Capture the separate submit and signal outcomes: work may have been accepted even if signaling later fails. Here `GpuFence.sync_obj` really is a monitored-fence handle, unlike AMD's overloaded field. Native Windows `dxg/win32.asm` uses D3DKMT entry points, not Linux ioctl syscall interception. Its transport and proprietary private data require a distinct adapter/version profile; PM4 decoding remains reusable.

## 3. Packet decoding and the hardware-description source

### 3.1 Packet framing

All formulas below operate on little-endian 32-bit command words. Framing is vendor/generation-specific even when packet/opcode names overlap.

| Family | Header | Payload/interpretation |
|---|---|---|
| AMD Type-3 | `(3<<30) | ((N-1)<<16) | (op<<8) | (shader_type<<1) | predicate` | `N=((h>>16)&0x3fff)+1` payload dwords; total `N+1`. Opcode 8 bits at 8; shader-type/predication low bits. Validate generation-specific flags too. |
| AMD special NOP padding | local `0xffff1000` | Header-only padding exception, **not a request to read 16384 payload words**. Restrict special handling to documented NOP form. |
| Adreno Type-4 | `0x40000000 | (N&0x7f) | (odd(N)<<7) | ((reg&0x3ffff)<<8) | (odd(reg)<<27)` | `N` is actual payload count, register is a **dword index**, consecutive register writes. Count/parity reserved bits must be checked. |
| Adreno Type-7 | `0x70000000 | (N&0x3fff) | (odd(N)<<15) | ((op&0x7f)<<16) | (odd(op)<<23)` | Actual payload count, seven-bit opcode, both odd-parity checks. A zero-payload command is representable. |

`odd(x)` is the bit that makes the parity of the encoded value plus parity bit odd; not the ordinary XOR parity bit without inversion. Sapphire implements the helper and both formats in `adreno/pm4.asm`. AMD header top **two** bits and Adreno type top **nibble** must not be conflated. [S6, S19]

For AMD SET_SH_REG/SET_CONTEXT_REG/SET_UCONFIG_REG, reconstruct byte addresses from the packet's register offset and the correct base (`0xb000`, `0x28000`, `0x30000`), multiplied by four, preserving index selector bits separately. Linux register headers often use **dword offsets plus IP-instance base**, while Mesa JSON uses byte offsets. Unit metadata is mandatory.

Decoder minimum: NOP; register writes/bursts/indexed writes; DISPATCH_DIRECT; draw and indirect-draw forms; INDIRECT_BUFFER; WRITE_DATA; COPY_DATA; DMA_DATA; EVENT_WRITE; ACQUIRE_MEM; RELEASE_MEM; WAIT_REG_MEM; relevant Adreno CP_LOAD_STATE6/EXEC_CS/SET_DRAW_STATE/EVENT_WRITE7/REG_TO_MEM. Reconstruct per-context register state and annotate memory ranges, shader entry addresses, descriptor types and cache/order effects.

Never infer SDMA packet format from AMD GFX/COMPUTE PM4. A DMA IP submission needs an SDMA-specific decoder. Adreno SQE/QRISC microcode is another ISA again, not IR3 shader ISA.

**Robustness:** bound every length/multiplication/offset; depth/byte-budget limit nested IB traversal; detect cycles; distinguish chain vs call/return; preserve unknown words and generation ambiguity; never dereference GPUVA on the host. A dump is untrusted input. Decode raw + symbolic + bitfields together and mark unknown/reserved bits, not silently discard them.

### 3.2 Can existing assembly tables be the single source?

**No, not as presently represented.** They can cover an initial decoder for Sapphire-emitted streams and remain a stable assembly-facing interface.

Observed strengths:

* AMD `gfx10_regs.asm` is generated from `gfx103.json`; Adreno tables identify generated Freedreno XML/`A7XX` provenance.
* Masks/shifts, register names and selected enum constants are already available.
* `gpu-specgen` imports Freedreno/Envytools XML, Intel genxml and Mesa AMD JSON, sorts output and rejects conflicting flattened symbol values.

Observed information loss in `main.go`:

* Output `SpecOutput.Defs` is a flat list of `{Name,Value,Hex}`; no first-class register, field, enum reference, packet or address-space objects survive.
* XML imports are not resolved as an import graph by the inspected parser. Referenced types across files need explicit resolution.
* Variant matching chiefly understands coarse `A2XX…A8XX` ranges; non-`chip` varsets are generally passed through or qualified, not a full constraint solver for A7xx subvariants/pipeline contexts.
* Registers/fields/enums are flattened, losing display type, signedness/scaling, enum linkage, address unit/alignment, arrays/stride, access semantics and nested packet relationships. Stripes do not become a retained general address-expression model.
* AMD parsing preserves mapping address, field masks/shifts and enum values, but not field-to-enum/type semantics. It has no packet/protocol state-machine IR.
* Hand-written `amd/pm4_regs.asm` is useful but incomplete for a full decoder: selected opcodes and control constants cannot describe dynamic length, conditional layouts, address relocation or generation quirks.

### 3.3 Recommended declarative model

Use **versioned JSON as canonical normalized IR**, with schema validation and small expression operators—not arbitrary executable code. Keep vendor XML/JSON imports as pinned source inputs with license/provenance; manual Sapphire overlays express missing packet/protocol semantics and confirmed quirks. JSON is already parsed by specgen; it avoids writing a runtime XML/YAML parser in assembly.

| Entity | Required information |
|---|---|
| Target | Vendor, PCI/IP selectors, GC version/range, stepping/subvariant, source revision, confidence/provenance |
| Address space | MMIO vs SH/context/uconfig register space, byte/dword units, IP base and instance selectors |
| Register | Offset expression, width, arrays/stride, bank selection, read/write/clear-on-read/W1C semantics, privilege and side-effect class |
| Field | Bit ranges across words, integer/signed/float/fixed representation, shift/scale, enum reference, valid variants/reserved bits |
| Enum | Scoped symbols, aliases and version guards; preserve identical values with different names |
| Packet | Header match/mask, count convention, legal lengths, payload layout/repetition, conditional fields, shader/engine applicability |
| Address | Split low/high fields, encoded shifts/alignment, BO-relative vs GPUVA, length and read/write/execute direction |
| Protocol | ioctl request/size variants, structs/unions, pointers/counts/stride, input/output phases, object create/map/free and fence semantics |
| Effect | State register writes, nested-IB edges, waits/signals, cache effects; **decode semantics separate from permission to execute** |

Example semantics, expressed compactly: `SET_SH_REG.values[]` writes `SH.byte_base + 4*(offset+i)`; `COMPUTE_PGM_LO/HI` combines a shifted GPUVA; `CS.chunks` is `pointer_array(num_chunks, pointer<Chunk>)`, not `Chunk[num_chunks]`. Special NOP length is an opcode-specific override. Access risks must survive generation.

Build-time outputs from one typed graph:

1. Current zero-byte-import `.asm` constants, preserving compatible symbol names.
2. Compact read-only binary tables/string pools emitted into the assembly debugger.
3. Encoder validation metadata and generated offline test vectors/round-trip fixtures.
4. Human-readable schema/provenance documentation and completeness reports.

The deployed Defogger can remain pure assembly; a Go build-time spec compiler already exists. Pin input commits/hashes, schema version and generated-table hash in each capture. Unknown/new hardware must fall back to raw decoding, **not** to guessed write capability.

### 3.4 Alternatives and interoperability

| Source/format | Best use | Limits / integration decision |
|---|---|---|
| Mesa Freedreno rnndb XML | Mature chip variants, enums, bitsets, imports, arrays/stripes; packet/register decoder ecosystem | Best source for Adreno; retain semantics, don't retype thousands of constants. Extend importer rather than flatten and reverse-engineer names later. |
| Mesa AMD `src/amd/registers/*.json`, `pkt3.json`, `sid.h` | Typed register mappings/enums and practical PM4 definitions used by Mesa | Strong AMD graphics source; device/generation coverage and packet semantic details still need overlays. [S6, S7] |
| AMD open Linux `asic_reg` offset/`sh_mask` headers | Broad, IP-version-specific hardware register and bitfield names; cross-check wave/debug/perf registers | Dword/base-index conventions; little packet sequencing or safe-access policy. Generated headers are not a complete programming manual. [S8] |
| UMR `database/ip/*.reg` / related versioned register databases | Broad IP/register/bitfield lookup and live diagnostic terminology | Import/cross-check names, widths and fields; register database alone cannot describe submission pointers, PM4 control flow or replay dependencies. Verify format against pinned UMR source before writing importer. [S9] |
| Sapphire normalized JSON IR | Cross-vendor decoder/protocol generation, compact assembly runtime | Do not fork all vendor data manually; imports + small reviewed overlays and deterministic generation are the maintainable boundary. |

**UMR source-access limitation:** the requested canonical repository is `https://gitlab.freedesktop.org/tomstdenis/umr`; direct source/tree fetches returned 404 during this investigation. Its official generated documentation, including callback structure definitions and halt/single-step semantics, was accessible. A discovered GitHub snapshot was old and lacked the sought current paths; it was not treated as current evidence. Consequently this report does **not** assert an exact current `.reg` grammar or verified new UMR source implementation. Kernel wave-reading source independently verifies the relevant indirect-register mechanism. [S8–S10]

## 4. Shader/wave debugging and profiling

### 4.1 AMD wave control is not ordinary process-local register access

| Mechanism | Capability | Boundary / hazard |
|---|---|---|
| `GRBM_GFX_INDEX` + `SQ_IND_INDEX/SQ_IND_DATA` | Select physical SE/SH/WGP/SIMD/wave and read PC, EXEC, STATUS, MODE, allocation/trap state; appropriate paths expose SGPRs and per-lane VGPRs | Bank/index selection itself writes shared hardware state. Live values race wave retirement/preemption. Requires driver-coordinated access/power management/serialization. |
| `SQ_CMD` HALT/RESUME / single-step | Halt resident waves; step a selected halted wave where supported | Physical scope is not a safe process boundary. A halt can catch compositor/other-process waves, miss short-lived waves, or leave new work unhalted. |
| TBA/TMA + trap-enabled dispatch | Trap-handler entry and metadata, TTMP context, controlled save/stop/resume | Per-VM/queue and generation/runtime ABI; driver-owned setup, privilege and context-switch correctness matter. Not just setting a shader pointer. |
| `s_trap` | Software breakpoint/trap instruction | Requires a valid enabled trap path and handler; absent/misconfigured handler can fault/hang. Not equivalent to CPU SIGTRAP on a DRM process. |
| `s_setreg` of `MODE.DEBUG_EN` | Part of architectural debug/single-step trap behavior | Does not install TBA/TMA, establish exception delivery or isolate the wave. Use an ISA/runtime-qualified implementation, not a universal “enable debugger” bit. |
| Compiler instrumentation | Write selected registers/PC tags/values to owned buffers at safe points | Lower privilege and process-local; changes timing/register pressure and is not exact hardware stepping. Avoid unbounded spin-wait breakpoints on shared GPUs. |

The Linux `gfx_v10_0.c` implementation explicitly writes SQ_IND_INDEX with wave/index (and workitem for register reads), then reads SQ_IND_DATA; RDNA10 SIMD selection is part of the selected instance rather than copied blindly from pre-RDNA examples. ISA references describe architectural MODE/trap/register behavior, **not userspace authorization to read arbitrary wave registers**. [S8, S11, S12]

UMR's documentation confirms that halting currently executing waves does not stop acceptance of later jobs and is nondeterministic; its wave-status documentation explicitly warns that the **display can freeze**, including if output blocks or the tool dies before resume. Its API documents selected-wave single-step. These are design warnings, not permission to run it here. [S9, S10]

### 4.2 What ROCgdb/ROCdbgapi actually does

```text
ROCgdb -> ROCdbgapi architecture/queue/wave model
       -> /dev/kfd AMDKFD_IOC_DBG_TRAP
       -> KFD process/PASID and KFD queues, debug exceptions,
          queue suspension/preemption and saved wave state
       -> runtime trap/context-save ABI and device-specific wave control
```

UAPI: ioctl type `'K'`, command `0x26`, `_IOWR(...,struct kfd_ioctl_dbg_trap_args)`; arguments begin `pid:u32,op:u32`, followed by an operation-specific union. Keep the structure/version in the protocol database rather than hardcoding one guessed numeric request across versions.

Operations include ENABLE/DISABLE, set enabled exceptions, wave-launch override/mode, SUSPEND/RESUME_QUEUES, address-watch install/remove, debug flags, QUERY_DEBUG_EVENT/exception info, queue snapshot and device snapshot. Queue snapshots expose queue/context-save bookkeeping; the debugger derives/register-decodes waves from supported saved-state ABIs. It is not a syscall that simply returns every live SGPR/VGPR as a universal array. [S13–S15]

Breakpoints require code patching with the architecture's trap instruction, correct PC adjustment and instruction-cache coherency; ROCdbgapi's API explicitly leaves breakpoint insertion and source/DWARF mapping to its client. Displaced stepping and instruction simulation handle instructions that cannot be naively single-stepped in place. A pure-assembly Defogger can port these protocols/ABIs over time, but cannot call a C++ library and still claim a dependency-free assembly runtime. [S15]

**Permissions/support:** access to `/dev/kfd`, normal process-memory/ptrace checks, runtime debug enablement, supported KFD agent/firmware and trap ABI are required. Current KFD source verifies an active cross-process ptrace/debugger relationship. Root is not inherently needed for a supported dumpable child, but root does not make an unsupported GPU/runtime supported. The installed Raphael and Navi 22 devices were not probed for KFD/debug support; architecture-name resemblance is insufficient.

**Graphics versus KFD:** Sapphire uses DRM CS with GFX/COMPUTE IP—not KFD queue creation/AQL/runtime setup. Merely changing the DRM IP selector to COMPUTE does not turn a queue into a KFD queue. KFD debug snapshots do not enumerate arbitrary DRM graphics queues, and enabling KFD debugging does not retrofit the ROCr trap/context-save ABI onto those submissions. Physical SQ debug hardware can see graphics waves, but no process-safe stock DRM render-node wave-debug API was established here. Such graphics stepping needs a driver-supported extension, a deliberately integrated trap/runtime path, or isolated lab ownership—not a promise that `AMDKFD_IOC_DBG_TRAP` handles it. [S4, S13, S14]

### 4.3 SQTT / thread trace and RGP

**SQTT is hardware execution trace, not memory capture and not a breakpoint debugger.** It yields wave lifecycle/events, PC/instruction/timing-related tokens, pipeline/register events and stalls according to masks. Detailed instruction tracing selects particular WGP/CU/SIMD resources per SE; do not promise every instruction/value of every wave. Occupancy and timing are decoded with device topology, shader binaries and markers. Truncation/dropped-token counts must be first-class validity indicators. [S16–S18]

Mesa provides a directly reusable **sequence reference**, not a binary dependency:

1. Allocate aligned trace BO storage per SE plus status/info storage; add residency/VA mappings.
2. Quiesce/order relevant work and select each SE through GRBM_GFX_INDEX.
3. Program trace buffer size then base (4-KiB address/size units), shader/WGP/SIMD mask, token mask, control/high-water settings. RDNA2 uses config-space `SQ_THREAD_TRACE_*` around `0x008d00`; RDNA3 uses different uconfig registers around `0x0367a0`. Follow generation/stepping workarounds, harvested-unit masks and active-CU selection.
4. Restore broadcast selection. GFX starts via THREAD_TRACE_START EVENT_WRITE; compute uses COMPUTE_THREAD_TRACE_ENABLE.
5. Emit marker/userdata and shader/code-object metadata so tokens can be associated with Sapphire dispatch/draw/source IDs.
6. Stop/FINISH; wait for the applicable FINISH_DONE/BUSY conditions with required errata handling; copy WPTR/status/dropped counters to memory; flush and wait for fence before CPU parsing. RDNA3 WPTR accounting has an initial-address adjustment.
7. Store raw trace and metadata. Mesa `ac_rgp.c` shows the chunked RGP container with ASIC/API/clock/code-object/queue/SQTT and optional SPM information. Raw bytes alone are not a useful complete `.rgp` file.

Current Mesa moved driver orchestration to `src/amd/vulkan/tools/radv_sqtt.c` and common register sequences into `src/amd/common/ac_sqtt.c`; older trees keep more of it in `src/amd/vulkan/radv_sqtt.c`. Both layouts were inspected through public mirrors. [S16, S17]

“Privileged config register” is a **GPU command mechanism**, not synonymous with Linux UID 0: Mesa emits COPY_DATA immediate-to-PERF for appropriate config registers, and uses generation/queue-specific set-register paths. This is not a license to direct PM4 at arbitrary protected registers. Use only a vetted per-ASIC sequence allowed by the actual kernel/firmware. [S17]

**Shared-host impact:** trace DMA bandwidth, stall settings and finite buffers alter performance; some settings are global/shared or incompletely scoped. Mesa acquires performance-counter ownership through its device/pstate machinery; that can alter the **device's** power/clock behavior and contend with another profiler. It is not proof that all physical trace/counter state is fully virtualized per process. No SQTT or profiling lock/pstate operation is safe to introduce during the ongoing optimization session.

### 4.4 SPM and ordinary performance counters

| Facility | Data | Programming outline / key limitations |
|---|---|---|
| GRBM counters | GPU/block busy or activity cycles | ASIC-specific SELECT, reset/start/stop/sample; aggregate activity may include other clients |
| SQ | Wave/instruction/ALU/occupancy/stall events | Shader masks, SIMD/CU/SE scope, limited selectors/slots; event IDs vary by IP |
| TCP | Vector/L0 texture/cache requests/hits/misses | Per-instance events; not a dump of cache contents |
| TCC / GL2-related blocks | L2/memory traffic, requests/hits/misses | Names/topology change across generations; not interchangeable universal event numbers |
| SPM | Periodic counter streams with timestamps into a GPU ring | RLC SPM mux selection, segments, ring layout, sample interval, overflow/wrap and counter-width handling |

Standard user-stream recipe: acquire authorized exclusive profiling access; order prior work; program `GRBM_GFX_INDEX` and per-block `*_PERFCOUNTER*_SELECT` selectors/SQ stage masks; reset `CP_PERFMON_CNTL`; enable event/window controls (GFX PERFCOUNTER_START/STOP and COMPUTE_PERFCOUNT_ENABLE as appropriate); start; execute the measured region; sample/stop; COPY_DATA from supported perf registers into owned memory; restore selectors/state and release ownership. Some combinations require multiple passes. **Do not copy one pair of SELECT/LO/HI addresses across RDNA2/RDNA3.**

SPM additionally programs `RLC_SPM_PERFMON_{CNTL,RING_BASE_LO,RING_BASE_HI,RING_SIZE}`, sample interval, global/per-SE segment sizing and muxsel RAM, block counter selectors, then starts/stops streaming through the corresponding perf controls. Mesa `ac_spm.c`, `ac_perfcounter*`, and RADV perfcounter/SPM orchestration define layouts/limits/workarounds. The ring must be mapped/resident for the entire capture, and data must not be trusted after wrap/loss without decoding status. [S17, S18]

RGP's cache graphs are sampled, not an instruction-by-instruction account of every memory transaction. SQTT instruction trace and SPM sampling complement each other; neither exposes all loads/stores or DMA payloads.

### 4.5 Adreno a7xx equivalents

* **Command decoding:** Mesa Freedreno `cffdump`/cff decoder follows PM4 and BO/address data; rnndb provides symbolic registers/packets. `crashdec` decodes MSM devcoredump captures, CP state, cluster context/pipeline queues, shader state and microcode-related buffers. This is postmortem visibility, not guaranteed live wave stepping. [S19, S21]
* **CP firmware:** historical `afuc` tools, and current Mesa `qrisc` documentation/tools, describe ME/PFP/SQE firmware ISA and its emulation/disassembly. A7xx SQE/BV/BR and internal control/state can be important for CP stalls. They are **not shader execution emulators**, and emulating firmware is not deterministic emulation of the entire GPU.
* **Debug registers/crashdump hardware:** CP SQE debug, indexed debug memories, crashdump scripts and snapshot registers can expose command/pipeline state; protected access, power/clocks, firmware and SoC-specific sequencing matter. Do not upload CP microcode or run crashdump scripts on a shared active device.
* **Counters:** A7xx CP/RBBM/SP/TP/UCHE/RB/CCU and related event definitions are in Mesa's `a7xx_perfcntrs.xml`/tables. MSM applications can use driver-allowed command-stream counter programming/readback where supported. There is no assumption of a portable MSM ioctl identical to KGSL's counter allocation API.
* **KGSL:** Qualcomm UAPI has PERFCOUNTER_GET (`_IOWR(type,0x38,kgsl_perfcounter_get)`), PUT (`0x39`), QUERY (`0x3a`) and READ (`0x3b`), with group/countable/reservation/read arrays. Availability and rights depend on downstream driver, device-node permissions, Android SELinux and reserved counters; no claim that every counter is app-readable. MSM privileged/SUDO submissions are a separate feature requiring CONFIG_DRM_MSM_GPU_SUDO and **CAP_SYS_RAWIO** in inspected upstream code. [S20, S22]

There is no established universal Adreno a7xx equivalent of process-safe ROCdbgapi stepping for the inspected Sapphire transport. Start with shader instrumentation, timestamps, PM4 state and offline crashdump decoding.

## 5. System transactions and CPU↔GPU correlation

### 5.1 What can actually be observed?

| Layer | What Defogger can observe | What it cannot infer | Privilege / risk |
|---|---|---|---|
| Own syscalls | Arguments, return/error, timings, descriptor/object lifetimes; pointed-to data with explicit capture | Kernel-added command packets or GPU execution from ioctl duration alone | Cooperative: none; ptrace: process checks/Yama |
| Kernel DRM/amdgpu scheduler/fences | Enqueue/run/dependency/wait/completion events, VM maps/faults, IRQ handling | Full BO contents or all PM4 automatically | Usually CAP_PERFMON and tracefs access/admin setup; disabled under default policy without authorization |
| CPU MMIO | Driver register accesses if explicitly instrumented; mmiotrace can fault/step suitable mappings | GPU-internal register writes or DMA memory traffic | Root/trace configuration; mmiotrace can offline CPUs and require driver reload—**lab only** |
| Device-owned userspace MMIO | Log every access made by Defogger's own MMIO accessor under exclusive VFIO/bare-metal ownership | Direct uninstrumented mapped stores, device-internal transactions, or other devices | Admin ownership setup; exclusive device; never borrow active amdgpu BARs |
| DMA/IOMMU | Mappings/unmappings, faults, explicit SDMA/CP DMA commands, completion and known before/after BO bytes | Every successful DMA transaction/payload from an IOMMU log | Kernel tracing/admin access; readbacks change workload; fault tricks can stall/reset |
| PCIe | Identity/topology, negotiated link properties, AER events/counters, selected traffic counters | Arbitrary TLP headers/payloads, ordering and per-transaction timing | Informational access varies; configuration writes/reset/retrain forbidden |
| Interrupts | `/proc/interrupts` coarse counts; IRQ/softirq entry/exit; driver IH trace events if present | One IRQ = one draw/fence, or all GPU interrupts by CPU IRQ count | Counts often unprivileged; detailed trace privileged |

### 5.2 MMIO: mmiotrace, VFIO, bare-metal

`mmiotrace` is x86/x86-64 kernel support built with CONFIG_MMIOTRACE. It tracks mappings created while active and uses page faults plus CPU single-step to log CPU MMIO reads/writes. Its documentation says activation takes all but one CPU offline for reliable capture and normally expects loading the driver after activation. It does **not** support general userspace MMIO tracing and does not record GPU DMA or register writes executed internally by the CP. This makes it deeply inappropriate for “passive tracing” during live performance work. [S23]

With an **already exclusively VFIO-owned** device, a userspace driver can route its own config/MMIO access through logging accessors and receive MSI/MSI-X eventfd notifications. Raw mmapped BAR accesses are not automatically trapped/logged; a VMM may use trapped/emulated accesses selectively. VFIO's IOMMU/group ownership is crucial; modern iommufd/cdev variants change plumbing, not that ownership requirement. A driver-bound active GPU cannot be non-invasively “also VFIO-owned.” Binding/unbinding may terminate display/compute clients and reset hardware. [S24]

A bare-metal stub can log its own register operations, interrupt handlers and DMA descriptors with exact software provenance. It must initialize firmware, memory controller/VRAM, GPUVM, rings, clocks and interrupt handling correctly—far more than the present DRM runtime does. Even bare metal does not let a CPU instruction logger see every on-chip or PCIe bus transaction. Prefer one spare board with recovery hardware.

MMIO writes can be posted. CPU ordering/fences and a safe readback where specified establish useful device-ordering boundaries; an `sfence` by itself is not a trace of completed PCIe transactions. Some register reads have side effects, and index/data “reads” require writes. No bulk BAR scanning or arbitrary register-read inventory mode. [S25]

### 5.3 DMA, GPUVM and SDMA

Keep distinct namespaces: CPUVA → CPU physical memory; GPUVA → GPU page tables → VRAM or system/bus DMA address; system IOMMU IOVA → host physical memory. A GEM mmap offset is yet another namespace. BO migration can change physical backing without changing GPUVA.

IOMMU map/unmap/fault tracing records translation management and violations, **not successful reads/writes on every access**; cached translations avoid walks. PCIe-visible DMA to host memory and device-local VRAM traffic are also different. Forcing faults or write protection to “trace DMA” changes semantics and may create unrecoverable/no-retry GPU faults. [S26, S27]

AMDGPU SDMA engines are separate rings/IP (`AMDGPU_HW_IP_DMA=2`) with their own packet dialect. Capture a target process's submitted SDMA IBs if it actually uses them; kernel TTM migrations/page-table updates may use other SDMA jobs outside its userspace stream. Sapphire's current compute/graphics DMA_DATA packets are **CP DMA**, not proof of SDMA-ring submission. Both need timeline/data-dependency modeling; neither gives visibility into all shader memory traffic.

### 5.4 PCIe and interrupts

PCIe memory writes are normally posted; reads return completions; DMA, doorbells, configuration requests and MSI/MSI-X have distinct semantics. Link speed/width/config-space capability values describe state, not a transaction log. AER records detected errors and may preserve the offending TLP header, rate-limited with recovery behavior; it is **not** a general PCIe sniffer. AMD's documented `pcie_bw` is an estimate based on packet counts and maximum payload size, not actual per-packet byte capture; `pcie_replay_count` counts link-layer retries, not workload replay. Neither was read here. [S1, S2, S28]

Without a hardware PCIe analyzer, firmware debug facility, or suitable platform-specific root-complex trace hardware, expect aggregate/link/error information—not arbitrary traffic capture. CPU performance trace is not a PCIe payload analyzer. The integrated Raphael GPU also need not send its core memory traffic over an external PCIe link.

`/proc/interrupts` offers coarse per-CPU interrupt counts and names. Kernel `irq:irq_handler_entry/exit`, `irq:softirq_*` and applicable amdgpu IH events expose handling latency and payload metadata. The IH ring is GPU-written memory consumed by the driver, with client/source/ring/VM/PASID/timestamp information depending on generation. Directly reading/manipulating the ring races the driver and requires privileged access; never advance its pointers or consume entries as a second driver. Interrupt coalescing, polling and deferred signaling prevent one-to-one mappings between job, fence and IRQ. [S29, S30]

### 5.5 Linux tracepoints and least privilege

Candidate upstream events; discover actual names/field layouts from the deployed kernel **later, with permission**, because they are not a stable ABI:

| Group | Useful examples / purpose |
|---|---|
| `amdgpu` | `amdgpu_cs`, `amdgpu_cs_ioctl`, `amdgpu_sched_run_job`, `amdgpu_cs_bo_status`, VM map/unmap/flush/update events, applicable interrupt/IH events |
| `gpu_scheduler` | `drm_sched_job_queue`, `drm_sched_job_run`, `drm_sched_job_done`, dependency events; older kernels may differ |
| `dma_fence` | `dma_fence_init`, `dma_fence_emit`, `dma_fence_enable_signal`, `dma_fence_signaled`, `dma_fence_wait_start/end` |
| `drm` | Driver/display/vblank/synchronization events where relevant; do not indiscriminately capture display activity |
| `irq`, `sched`, `syscalls` | IRQ duration/deferral, CPU scheduling context, syscall enter/exit; raw syscall events are still kernel tracing |

Read `events/<system>/<event>/{id,format}` for runtime schema; `perf_event_open(PERF_TYPE_TRACEPOINT,config=id,...)` yields mmap rings with RAW/TIME/TID/CPU metadata. Parse record loss and format/alignment/endianness robustly. Set a common `clockid` when supported and store it. Tracefs instances can isolate buffers/configuration, **not eliminate global instrumentation overhead**. Do not touch another tracer's global `current_tracer`, enable-all controls or buffer size. [S29–S33]

At observed `perf_event_paranoid=2`, assume unprivileged per-process **userspace CPU** sampling only; kernel/raw tracepoint capture and system-wide IRQ/GPU scheduler observation are not available by default. `exclude_kernel=1` is not a way to turn kernel GPU tracepoints into userspace events. A privileged broker with CAP_PERFMON, permitted tracefs ID/format access and explicit policy can pass a narrowly filtered event FD to Defogger; CAP_SYS_PTRACE is not a substitute for CAP_PERFMON. CAP_SYS_ADMIN is broader than needed and should not be the default recommendation. Tracefs ownership/ACLs are a separate control from perf paranoia. LSM/lockdown may add restrictions. [S32, S33]

Filter by actual device/context/PASID/fence identifiers and authorized processes. Scheduler/IRQ work often runs in worker/interrupt context: filtering everything by submitting PID **loses completion events**. Keep context-to-job/fence edges from submission events. Kernel pointers/IDs are session-local and can be reused. GPU traces may expose other clients' activity; a multiuser broker must filter before forwarding.

### 5.6 Clock calibration and a useful timeline

`amdgpu_query_timestamp` already issues INFO TIMESTAMP (`query=0x05`, 8-byte destination). Upstream reads `amdgpu_gfx_get_gpu_clock_counter`; this operation may runtime-resume the device, hence is **not passive identification**. Device `gpu_counter_freq` is in kHz: nominal `ns_per_tick = 1,000,000 / freq_khz`. Do not substitute max engine clock or assume DVFS shader cycles have the same frequency. [S3, S34]

For a future authorized capture:

1. Read CPU `CLOCK_MONOTONIC` at `c0`; query GPU timestamp `g`; read at `c1`.
2. Associate `g` with midpoint `(c0+c1)/2`, retaining interval `[c0,c1]` and at least half-width uncertainty. Repeat and prefer narrow brackets.
3. Fit `cpu_ns ≈ a*gpu_tick+b` over the capture; compare `a` to reported counter frequency. Use integer/rational math if avoiding floating point in Defogger.
4. Add in-stream EOP/RELEASE_MEM timestamps into owned BOs at dispatch/draw boundaries; read only after appropriate completion/coherency. A bottom-of-pipe marker may serialize and measures a completion boundary, not launch time.
5. Tag CPU submit entry/exit, scheduler queue/run, timestamp execution, hardware/scheduler fence signal, and CPU wait return as separate events. Their differences expose userspace overhead, queue delay, execution, IRQ/driver delay and wakeup latency.

Do not assume RLC/GFX/SQTT cycle counters, EOP timestamps, CPU TSC, perf trace clocks and CLOCK_MONOTONIC_RAW are interchangeable. Prove common-domain behavior for the selected ASIC/path, calibrate additional domains, and segment fits across reset/suspend/power transitions, wrap or discontinuities. Store uncertainty/drift and missing events; never print fabricated nanosecond precision. DXG has its distinct QueryClockCalibration transport and CPU counter convention.

## 6. Capture and replay feasibility

### 6.1 What must be captured

| Category | Required state |
|---|---|
| Identity | Exact GPU/IP/stepping, driver/firmware/features, compiler and hardware-description revisions |
| Objects | BO size/flags/domain intent, mapping permissions, GPUVA ranges/offsets/aliases, CPU mappings, imported/exported status and lifetimes |
| Contents | All initial shader/descriptors/input/indirect/IB state, initialized output bytes where read-modify-write matters, GPU-produced inputs from earlier submissions |
| Commands | Exact IBs, nested/chained IBs, shader code, register state/preambles, indirect counts/draw states and generated commands |
| Ordering | Context/IP/ring, dependencies/implicit dma-buf fences, CPU writes, cross-queue waits/signals, external inputs |
| Validation | Fence/error/reset state, defined output ranges and hashes/values, expected FP tolerance, loss/incompleteness flags |

The whole BO is the conservative first unit. Shader pointers/descriptors make static “only referenced bytes” discovery unreliable. VM_ALWAYS_VALID means the ioctl BO list cannot be used as the sole resource enumerator. CPU dirty-page tracking alone misses GPU writes and shared external producers.

**Feasible first replay:** self-contained, finite, single-queue compute on the same supported ASIC, newly allocated owned BOs, no imported buffers/display, fixed validated VA reservations, all inputs initialized, no data races, and expected output comparison. Recreate objects and logical ordering through DRM; do not restore kernel ring pointers, physical addresses, VMIDs, original handles or foreign fence IDs.

Preserving GPUVA is especially valuable because addresses occur in shader instructions, SGPR user data, descriptors and arbitrary buffers. If the VA range cannot be recreated, do not scan-and-replace all 64-bit words: use compiler/schema-known relocation records or refuse raw replay. Recreate a fresh context and necessary initialization/preambles, not an arbitrary “middle IB” whose state came from an uncaptured predecessor.

### 6.2 Determinism limits

Bit-identical outputs can be expected only for a defined, race-free workload with controlled inputs and compatible execution semantics. Atomic ordering, inter-wave scheduling, uninitialized/private/LDS state, concurrent queues, shared buffers, clock/random input, floating-point reductions/denormal modes and undefined behavior can change results. Timing traces are **not deterministic replay targets**, even if final output bytes match.

Snapshot quiescence needs predecessor fences and control of CPU/GPU/external writers; stopping the CPU does not freeze VRAM. A post-hang capture may be partial, faulted or mid-write. Lossy capture must be visibly non-replayable. Reset invalidates more than a fence: treat it as a new device/context epoch.

Mesa Freedreno has a concrete **separate `replay` tool** in `src/freedreno/decode/replay.c`, alongside cffdump/crashdec. Inspected build logic supports MSM/KGSL/WSL variants, and source reconstructs buffers/IOVAs and submits recorded command streams. Calling all of that “cffdump replay” obscures the capture/decoder/replayer distinction. It is a useful architecture reference, not a promise of arbitrary A7xx cross-chip replay. [S21]

This investigation did **not** establish a turnkey, general-purpose upstream “Mesa amdgpu replay” equivalent for arbitrary Sapphire PM4 captures. Mesa CI/apitrace/RenderDoc replay normally recreates higher-level API calls/resources; AMD diagnostic command/ring decoders and driver tests are not automatically complete capture/replay systems. RenderDoc's API-level resource/state model is valuable, but it does not intercept a freestanding custom DRM application by magic. [S35]

### 6.3 RDNA2 versus RDNA3 differential replay

**Do not replay raw RDNA2 PM4/shader binaries on RDNA3.** ISA encodings, register maps, resource allocation, graphics pipeline programming, cache/barrier details, topology and errata differ. Sapphire's shared runtime selector imports do not eliminate these differences.

Instead record portable shader IR/source, kernel entry metadata, inputs, semantic dispatch/draw parameters, resources/formats and explicit synchronization intent. Recompile for `amd_rdna2` versus `amd_rdna3`, re-encode state for each target, normalize outputs, and compare exact integers or specified floating-point/image tolerances. Preserve ISA/source maps to explain divergence. Separate **semantic differential replay** from **same-ASIC raw-command replay** in the UI and file format.

Both host devices enable same-generation `gfx1032` versus `gfx1036` comparison in a future reserved session, but not RDNA3 hardware validation. No such replay was run.

## 7. Mandatory safety design

| Hazard | Why it can disrupt others | Required Defogger policy |
|---|---|---|
| Auto-probe/open-all devices | Wakes devices, creates contexts, competes with current users | Offline/passive inventory default; explicit BDF and owner-selected process/device for active modes |
| MMIO/debug-register “reads” | Power-gating, destructive reads, global bank/index writes and races | Separate privileged lab backend; reviewed allowlists and driver-coordinated access; no bulk scans |
| SQ halt/single-step/trap faults | Can freeze compositor/foreign waves, trip watchdog or never resume | Disabled on shared/display-active device; process-safe supported mechanism or exclusive lab ownership |
| Wrong packet/count/register/ISA | CP stalls, illegal accesses, GPUVM faults, full-device reset | Decode-only by default; generation-qualified validator, bounded traversal and whitelisted replay packets |
| GPU spin loops / WAIT_REG_MEM | CPU watchdog cannot reliably preempt a stuck GPU command | Bounded finite workloads; avoid arbitrary raw wait targets; no promise that closing an fd cancels work |
| Replay with stale/foreign addresses | Reads/writes wrong BOs; shared dma-buf corruption | Owned isolated VM/resources, complete capture/relocations, refuse external/display targets |
| SQTT/SPM/counter/pstate setup | Shared selectors, clocks, trace bandwidth/stalls and profiler contention | Explicit exclusive profiling lease/reservation; never steal/reset another profiler; restore only state owned |
| Instrumentation/extra barriers | Alters register pressure, races, occupancy and performance conclusions | Tag all injected commands; preserve unmodified mode; separate correctness and performance sessions |
| Tracefs/perf misuse | Global overhead, buffer disruption and cross-user leakage | Brokered narrow events, own buffers/instance, no global resets; bounded rate/size and loss reporting |
| VFIO/unbind/reset/retrain | Tears down active clients, possibly host display | Never automatic; admin-controlled maintenance session on spare device |
| Capture files | Shaders and BOs can contain proprietary code or unrelated shared data | Owner-only files, process/BO scope, explicit dma-buf consent, redaction/export policy |

Operational gates should be enforceable, not warning banners:

* Capability classes: `offline`, `cooperative-record`, `ptrace-record`, `kernel-events`, `instrumented-run`, `profile-exclusive`, `raw-control-lab`.
* This investigation is restricted to **offline/passive source and identity**; the ongoing optimizer owns the active GPU session.
* An active backend requires an explicit reservation/lease, exact device identity, allowed process/BO scope, byte/time limits and a capture reason. Non-root access is not a waiver.
* No transparent fallback from missing permissions to debugfs, `/dev/mem`, BAR mapping, root elevation or alternate process attachment.
* Child/process failure cleanup and a separate supervisor help, but restoring debug state after a kernel reset or SIGKILL is not guaranteed. Avoid entering unsafe hardware states in the first place.
* Do not treat LOW scheduler priority as isolation, finite API timeout as actual cancellation, or GPU reset as a local debugging convenience.

## 8. Ordered implementation recommendations

| Order | Deliverable | Privilege / operating condition | Acceptance evidence |
|---|---|---|---|
| 1 | Offline capture container, address/object/queue/fence model and robust AMD Type-3 + Adreno Type-4/7 decoder | No device access | Golden packet fixtures, malformed/truncated/unknown packet tests, nested-IB cycle limits; exact raw preservation |
| 2 | Typed specgen IR; dual assembly-constant and decoder-table emission | Build-time tooling only | Deterministic output, enum/address/variant tests, provenance hashes; no runtime Go dependency |
| 3 | Cooperative recorder in AMD runtime/backend; shader identity/source maps | Own authorized workload; no root/kernel changes | Allocation→VA→IB→sequence→completion trace with BO hashes; dropped/incomplete-state handling |
| 4 | External syscall/ptrace adapter for a launched inferior | Child ptrace permission/Yama; no root normally | Correct entry/exit union capture, mmap/dup/fork/handle lifetimes, multithread-race limitations visible |
| 5 | Basic CPU timeline, existing fence polling, optional GPU clock calibration and timestamp markers | Ordinary permitted render-node workload, **coordinated after optimization ends** | Clock uncertainty shown; finite watchdog does not use current infinite-wait wrapper |
| 6 | Postmortem/import adapters: RGP/SQTT metadata, MSM crashdec-style captures, offline ISA/source association | Files only | Correct generation/version handling; no “inspect dump” command opens hardware |
| 7 | Small privileged trace broker for scheduler/fence/IRQ correlation | Admin provisioning/CAP_PERFMON + tracefs policy; explicit shared-host agreement | Runtime schema discovery, identity joins, worker-context completion capture, loss/redaction validation |
| 8 | Same-ASIC, finite compute-only record/replay | Reserved device; ordinary DRM permissions may suffice | Complete input snapshot, VA recreation, new context, deterministic defined output across repeats |
| 9 | SQTT + RGP export, then discrete counters/SPM | Exclusive profiling session; driver-supported user PM4 where available, no root inherently required | Per-ASIC sequences/errata, ownership/no-steal behavior, overflow detection, restored state; characterize overhead |
| 10 | Compiler-assisted shader checkpoints/value dumps | Authorized isolated test workload | Bounded output, no unbounded shader waits, instrumentation effects explicit |
| 11 | KFD native debugging adapter | Supported KFD device/runtime/trap ABI and ptraced inferior; often no root | Queue snapshots, saved wave registers, traps/breakpoints/step verified **on KFD workloads**, not DRM-graphics claims |
| 12 | Graphics wave control, raw MMIO/VFIO/bare-metal backends | Driver extension/kernel module or admin-reserved spare board | Process/isolation proof or exclusive device, robust recovery, no display/foreign users; independent lab validation |

**Kernel changes are not needed** for the first useful debugger: allocation/command/ISA inspection, source correlation, user-level captures, clocks and controlled replay all have userspace paths. Existing tracepoints need permission/configuration, not necessarily a new module. A process-safe graphics-wave debug API or specially coordinated raw register access is where driver work may be justified. mmiotrace and VFIO are not intermediate “least privilege” milestones.

### Immediate project decisions

1. Split capture files into **portable semantic** and **hardware-specific raw** records linked by IDs.
2. Define BO/GPUVA provenance and fence identity before UI work.
3. Keep the assembly runtime small by compiling rich schemas into static decoder data.
4. Qualify runtime command encoding separately from shader ISA generation; explicitly audit RDNA3 state instead of relying on selector aliases.
5. Expose infinite-wait behavior, missing snapshots and unsupported facilities honestly.
6. Do not run any validation workloads until the active optimizer releases the device.

## Sources and verification notes

Primary upstream documentation/source is preferred. Mesa GitLab may be inaccessible from this environment; its public GitHub mirror was used for source reads. At lookup time upstream reference SHAs were Linux `19cc08c1a6a650f8e54c0461ff198be6448f425d`, Mesa mirror `d6ad437c38f871ff88955a3d8a880ad7f517148f`, ROCm systems `07b86b412494eccb38aa189b30f13d3dc223d367`. Main/master links below are convenient navigation; use those SHAs when pinning implementation inputs. The running custom kernel was **not** proven to match upstream master.

* **S1 — PCI sysfs ABI / passive versus active resources:** https://www.kernel.org/doc/html/latest/PCI/sysfs-pci.html
* **S2 — AMD sysfs information and PCIe accounting limits:** https://docs.kernel.org/gpu/amdgpu/driver-misc.html
* **S3 — AMDGPU UAPI (ioctls, chunks, info and absolute waits):** https://github.com/torvalds/linux/blob/master/include/uapi/drm/amdgpu_drm.h ; generic syncobjs: https://github.com/torvalds/linux/blob/master/include/uapi/drm/drm.h
* **S4 — Kernel AMDGPU CS processing / wait implementation:** https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/amdgpu/amdgpu_cs.c
* **S5 — Yama process-debug permissions:** https://www.kernel.org/doc/html/latest/admin-guide/LSM/Yama.html
* **S6 — Mesa AMD PM4 definitions:** https://gitlab.freedesktop.org/mesa/mesa/-/blob/main/src/amd/common/sid.h ; readable mirror: https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/common/sid.h
* **S7 — Mesa AMD register/packet JSON:** https://gitlab.freedesktop.org/mesa/mesa/-/tree/main/src/amd/registers ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/tree/main/src/amd/registers
* **S8 — AMD indirect wave-register implementation / open register headers:** https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/amdgpu/gfx_v10_0.c ; https://github.com/torvalds/linux/tree/master/drivers/gpu/drm/amd/include/asic_reg
* **S9 — UMR canonical source and official wave/register documentation:** https://gitlab.freedesktop.org/tomstdenis/umr ; https://umr.readthedocs.io/en/main/wave_status.html ; https://umr.readthedocs.io/en/main/libwave_status.html ; https://umr.readthedocs.io/en/main/libregister_access.html
* **S10 — UMR halt nondeterminism and single-step callback contract:** https://umr.readthedocs.io/en/main/libhalt_waves.html
* **S11 — AMD RDNA2 ISA, architectural state, MODE and trap instructions:** https://docs.amd.com/v/u/en-US/rdna2-shader-instruction-set-architecture ; announcement: https://gpuopen.com/news/rdna2-isa-available/
* **S12 — AMD RDNA3 ISA:** https://docs.amd.com/v/u/en-US/rdna3-shader-instruction-set-architecture-feb-2023_0 ; https://gpuopen.com/news/rdna3-isa-guide-now-available/
* **S13 — KFD debug ioctl definitions:** https://github.com/torvalds/linux/blob/master/include/uapi/linux/kfd_ioctl.h
* **S14 — KFD permission/process/queue/debug implementation:** https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/amdkfd/kfd_chardev.c ; https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/amdkfd/kfd_debug.c
* **S15 — ROCdbgapi API, breakpoint responsibilities, limitations and implementation:** https://rocm.docs.amd.com/projects/ROCdbgapi/en/latest/doxygen/html/index.html ; https://rocm.docs.amd.com/projects/ROCdbgapi/en/latest/reference/known-issues.html ; https://github.com/ROCm/rocm-systems/tree/develop/projects/rocdbgapi ; older standalone source directly inspected: https://github.com/ROCm/ROCdbgapi/blob/master/src/os_driver_kfd.cpp and https://github.com/ROCm/ROCdbgapi/blob/master/src/architecture.cpp
* **S16 — Current Mesa SQTT common implementation and RADV orchestration:** https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/common/ac_sqtt.c ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/vulkan/tools/radv_sqtt.c ; older source layout inspected: https://github.com/edge-aosp-bsp/external-mesa/blob/main/src/amd/vulkan/radv_sqtt.c
* **S17 — Mesa PM4 perf access, SPM, counters, RGP writing and ownership:** https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/common/ac_cmdbuf.h ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/common/ac_spm.c ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/vulkan/radv_perfcounter.c ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/vulkan/tools/radv_spm.c ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/amd/vulkan/radv_device.c ; older RGP serializer directly inspected: https://github.com/edge-aosp-bsp/external-mesa/blob/main/src/amd/common/ac_rgp.c
* **S18 — AMD GPUOpen RGP execution/occupancy/counter interpretation:** https://gpuopen.com/manuals/rgp_manual/ ; https://gpuopen.com/manuals/rgp_manual/events_windows/
* **S19 — Freedreno packet/rnndb register and perf descriptions:** https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/freedreno/registers/adreno/adreno_pm4.xml ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/freedreno/registers/adreno/a7xx_perfcntrs.xml ; https://gitlab.freedesktop.org/mesa/mesa/-/tree/main/src/freedreno/registers
* **S20 — MSM UAPI and protected submissions:** https://github.com/torvalds/linux/blob/master/include/uapi/drm/msm_drm.h ; https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/msm/msm_gem_submit.c
* **S21 — Freedreno decode/replay and CP firmware architecture:** https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/tree/main/src/freedreno/decode ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/freedreno/decode/replay.c ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/freedreno/decode/meson.build ; https://github.com/intel-lgci-fdo-gitlab-mirror/mesa.mesa/blob/main/src/freedreno/qrisc/README.rst ; https://docs.mesa3d.org/drivers/freedreno.html
* **S22 — Qualcomm KGSL public perfcounter UAPI:** https://github.com/qualcomm-linux/kgsl/blob/gfx-kernel.le.0.0/include/uapi/linux/msm_kgsl.h
* **S23 — mmiotrace mechanics, scope and CPU-offline warning:** https://docs.kernel.org/trace/mmiotrace.html
* **S24 — VFIO ownership, IOMMU groups, region/IRQ/DMA interfaces:** https://docs.kernel.org/driver-api/vfio.html
* **S25 — MMIO accessor ordering and PCI posted writes:** https://docs.kernel.org/driver-api/device-io.html
* **S26 — DMA address spaces and IOMMU translation:** https://docs.kernel.org/core-api/dma-api-howto.html
* **S27 — AMD GPUVM faults and diagnostic limitations:** https://docs.kernel.org/gpu/amdgpu/debugging.html
* **S28 — PCIe AER, TLP error headers, recovery and rate limits:** https://docs.kernel.org/PCI/pcieaer-howto.html
* **S29 — AMDGPU tracepoint definitions:** https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/amdgpu/amdgpu_trace.h
* **S30 — IRQ tracepoint definitions:** https://github.com/torvalds/linux/blob/master/include/trace/events/irq.h
* **S31 — Fence/scheduler tracepoints:** https://github.com/torvalds/linux/blob/master/include/trace/events/dma_fence.h ; https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/scheduler/gpu_scheduler_trace.h
* **S32 — Tracefs event discovery, format and filtering:** https://docs.kernel.org/trace/events.html
* **S33 — Perf capabilities/paranoid security model:** https://docs.kernel.org/admin-guide/perf-security.html
* **S34 — Timestamp INFO implementation:** https://github.com/torvalds/linux/blob/master/drivers/gpu/drm/amd/amdgpu/amdgpu_kms.c
* **S35 — Mesa API-level trace replay context:** https://docs.mesa3d.org/ci/local-traces.html ; https://github.com/apitrace/apitrace/blob/master/docs/USAGE.markdown

**Unvalidated intentionally:** live queue/ring support, KFD compatibility, exact driver firmware, register access permissions, tracefs event availability/ACLs, SQTT/SPM correctness and overhead, replay success, graphics-wave stepping. These require explicit future authorization and a reserved device; none is silently inferred from a source-code mechanism.
