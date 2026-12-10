# Defogger live GPU investigation — this host, 2026-12-01

> **Implementation status (post-investigation):** This document is the preserved 2026-12-01 empirical bring-up record that guided Defogger's GPU stack. Since this investigation, items §6.A–C have been implemented and verified in `tools/defogger/`: DRM submission capture (`amdgpu`/`msm`/`dxg`, [`../gpu-capture.md`](../gpu-capture.md)), AMDKFD wave debugging and CWSR inspection ([`../gpu-waves.md`](../gpu-waves.md)), GFX10.3 2nd-level trap handler, breakpoints, single-step, and watchpoints ([`../gpu-breakpoints.md`](../gpu-breakpoints.md)), graphics-pipeline draw-state and surface inspection ([`../gpu-graphics.md`](../gpu-graphics.md)), GPU performance counters, SQTT, SPM, and RGP `.rgp` export ([`../gpu-perf.md`](../gpu-perf.md)), deterministic GPU replay and differential debugging ([`../gpu-replay.md`](../gpu-replay.md)), and unified CPU+GPU debugging ([`../gpu.md`](../gpu.md)). Historical paths below (such as the temporary worktree `/home/sky/Projects/sapphire-wt/kdb`) are preserved verbatim from the 2026-12-01 session.

## Result and evidence boundary

**Verified:** unprivileged render-node access on both GPUs; DRM 3.64.0; timestamp queries and short-baseline CPU/GPU calibration; one Sapphire-built COMPUTE-ring PM4 submission captured under ptrace, including its IB and output BO; RELEASE_MEM timestamp completion; KFD 1.23; process-only KFD debugger attachment requiring a ptrace relationship but **not root**.

**Important correction to the offline investigation:** `process_vm_readv` returned **EFAULT** on the real GEM CPU mapping. **PTRACE_PEEKDATA worked**, both before submission and after completion. Reading ordinary argument/stack memory through `process_vm_readv` worked.

**Not verified:** SQ/GRBM/TCP/TCC counter programming or SQTT capture; KFD queue creation, wave suspension/stepping, or a functioning runtime/trap-handler ABI on either GPU. These are not reported as successes or as kernel permission denials.

Read: `docs/defogger/LANES.md`, `docs/defogger/research/gpu-hw-tracing.md`, `docs/defogger/khd.md`, `std/gpu/drm/amdgpu_rt.asm`, and `std/abi/drm.asm` in `/home/sky/Projects/sapphire-wt/kdb`. Source revision observed: `0e409d81f8252e4aad8af5b5eb71c19d37ce5adb`.

No repository files were changed; no build was started in either checkout. The existing main-checkout assembler was executed read-only, writing only into the session artifact workspace. Scratch was `files/investigations/gpu-live-work` in this session, **not `/tmp`**, and was removed afterward. No sudo, primary-node opens, display operations, debugfs access, sysfs writes, resets, register/counter programming, clock/power changes, or persistent GPU processes.

### Workload safety gate

The initial process scan found:

```text
596948 make    make aquarium-browser
596949 python3 python3 tools/aquarium_compare.py --open
```

I initially paused hardware experiments, then investigated those indicators passively. Both started **Nov 30 19:03:18**, before this investigation. PID 596948 waited for its child; PID 596949 slept in `poll_schedule_timeout.constprop.0`, had no children, and held terminal/pipe/socket descriptors only. The script's main loop is `httpd.serve_forever()`. **Neither held a DRM/KFD descriptor.** This was an idle comparison HTTP server, not evidence of a current graphics-agent GPU workload.

A user-owned `/proc/*/fd` readlink scan found only existing desktop clients: Hyprland, Xwayland, xdg-desktop-portal-hyprland, and quickshell. Their descriptors were identified, never opened or traced. Guards before device access, during timestamp sampling, and immediately before CS rejected any other user-owned GPU client; the final guard passed. No aquarium/copilot process with a GPU descriptor appeared. This scan does not establish visibility into inaccessible processes or constitute a system-wide profiling lease, which is an additional reason not to run global profiling.

All tests were foreground, `nice -n 10`, bounded by `timeout` (5–30 s). The GPU trace allowed **one** submission, at most 256 IB bytes, one 64-KiB BO, only WRITE_DATA/RELEASE_MEM/NOP packets, and used PTRACE_O_EXITKILL. It replaced the fixture's infinite WAIT_CS timeout **in its own tracee's memory only** with a one-second absolute CLOCK_MONOTONIC deadline. No source was patched.

## 1. Exact host identity, permissions, firmware

Commands:

```sh
id
uname -a
cat /proc/sys/kernel/perf_event_paranoid /proc/sys/kernel/yama/ptrace_scope
ls -l /dev/dri/renderD128 /dev/dri/renderD129 /dev/kfd
getfacl -p /dev/kfd /dev/dri/renderD128 /dev/dri/renderD129
readlink -f /sys/class/drm/renderD128/device
readlink -f /sys/class/drm/renderD129/device
lspci -D -nn -s 03:00.0
lspci -D -nn -s 12:00.0
modinfo amdgpu
```

Observed:

```text
uid=1000(sky) gid=1000(sky) groups=1000(sky),998(wheel)
Linux sky-home 7.2.15-4-omarchy #1 SMP PREEMPT_DYNAMIC Sun, 22 Nov 2026 15:33:45 +0000 x86_64 GNU/Linux
perf_event_paranoid: 2
ptrace_scope: 1
renderD128: crw-rw-rw- root render 226,128
renderD129: crw-rw-rw- root render 226,129
/dev/kfd:   crw-rw-rw- root render 237,0
ACLs: user::rw- group::rw- other::rw- (all three nodes)
amdgpu srcversion: 94894CC57CFE990FF3B51B3
amdgpu vermagic: 7.2.15-4-omarchy SMP preempt mod_unload
/sys/module/amdgpu/version: absent
module: /lib/modules/7.2.15-4-omarchy/kernel/drivers/gpu/drm/amd/amdgpu/amdgpu.ko.zst
```

The user is in **neither render nor video**, but mode 0666 makes these nodes usable. Actual O_RDWR|O_CLOEXEC opens and queries succeeded; this is stronger evidence than `os.access`. Effective/permitted capability masks of the test process were both zero; Seccomp=0.

| Render node | PCI identity | GPU / physical GC IP | KFD identity |
|---|---|---|---|
| `/dev/dri/renderD128` | `0000:03:00.0`, `1002:73df`, rev c1, subsystem `1eae:6601` | Navi 22, Radeon RX 6700/6700 XT/6750 XT/6800M/6850M XT family; GC **10.3.2** | node 1, gpu_id **57311**, `navy_flounder`, gfx_target_version **100301** |
| `/dev/dri/renderD129` | `0000:12:00.0`, `1002:164e`, rev c1, subsystem `1043:8877` | Raphael Radeon 610M; GC **10.3.6** | node 2, gpu_id **6471**, `ip discovery`, gfx_target_version **100306** |

Both bind to `/sys/bus/pci/drivers/amdgpu`. Full device paths:

```text
renderD128 -> /sys/devices/pci0000:00/0000:00:01.1/0000:01:00.0/0000:02:00.0/0000:03:00.0
renderD129 -> /sys/devices/pci0000:00/0000:00:08.1/0000:12:00.0
```

**Do not conflate target namespaces:** the discrete GPU's physical GC discovery says 10.3.2, while KFD advertises target 10.3.1. Preserve both facts; do not silently substitute one for the other or turn KHD target IDs into PCI IDs.

Actual `ioctl(fd, 0xc0406400, drm_version*)` output on **both** render nodes:

```text
DRM_VERSION=(3,64,0) name=b'amdgpu' desc=b'AMD GPU'
```

Packages observed with `pacman -Q`:

```text
linux-omarchy 7.2.15-4             linux-omarchy-headers 7.2.15-4
linux-api-headers 7.3-1           libdrm 2.4.134-1
mesa 1:26.2.5-1                  vulkan-radeon 1:26.2.5-1
linux-firmware-amdgpu 20260916-1
```

### Loaded firmware versions (passive sysfs reads)

Command: enumerate and `cat /sys/class/drm/renderD{128,129}/device/fw_version/*`. “—” means no corresponding file was returned, not firmware version zero.

| `*_fw_version` | renderD128 | renderD129 |
|---|---|---|
| asd | `0x21000118` | — |
| ce | `0x00000025` | `0x00000003` |
| dmcub | `0x02020022` | `0x05003500` |
| mec2 | `0x00000086` | `0x0000001c` |
| mec | `0x00000086` | `0x0000001c` |
| me | `0x00000040` | `0x0000000e` |
| pfp | `0x0000006d` | `0x0000000f` |
| rlc | `0x0000004a` | `0x0000001f` |
| rlc_srlc | — | `0x00000001` |
| rlc_srlg | — | `0x00000001` |
| rlc_srls | — | `0x00000001` |
| sdma2 | `0x00000054` | — |
| sdma | `0x00000054` | `0x00000009` |
| smc | `0x00413f00` | `0x04540400` |
| sos | `0x0022100c` | — |
| vcn | `0x0412100e` | `0x0412100f` |

## 2. Live ptrace submission and BO capture

### Build and test commands actually run

From the session scratch directory:

```sh
timeout 30s nice -n 10 /home/sky/Projects/sapphire/sapphire build --target x86 \
  -I /home/sky/Projects/sapphire-wt/kdb \
  /home/sky/Projects/sapphire-wt/kdb/examples/gpu/amd_phase1.asm -o amd_phase1
wc -c amd_phase1
sha256sum amd_phase1
file amd_phase1
chmod u+x amd_phase1
timeout 10s nice -n 10 python -u trace_gpu.py
```

```text
10080 amd_phase1
5f3edd3534547e0aec00adc555bb3170ff7fc32e106120adaba88460a9d0bb6a  amd_phase1
ELF 64-bit LSB executable, x86-64, statically linked, no section header
assembler sha256: 1300b3bcbbb259fe59a938cb8a4c536643c0c0a89d25f11f2cc33ebc47de2005
```

This existing offline-test fixture is a small **compute-ring PM4 proof**, not a shader dispatch: it submits WRITE_DATA and RELEASE_MEM, writes known values and a timestamp, and verifies them. No claim is made here that a shader ran or wave debugging was tested.

The temporary Python/ctypes tracer used fork -> PTRACE_TRACEME -> SIGSTOP -> exec, waitpid, PTRACE_SETOPTIONS(TRACESYSGOOD|EXITKILL), PTRACE_SYSCALL and PTRACE_GETREGS. It decoded ioctl arguments at entry and outputs at exit, resolved the CS pointer graph, tracked GEM_MMAP offset -> mmap CPUVA and GEM_VA handle -> GPUVA, and stopped before the one CS ioctl was allowed to execute. It did not attach to any existing process.

Own-child CPU-only control test:

```text
PTRACE_TRACEME/SIGSTOP succeeded
anonymous mmap process_vm_readv=8 errno=0 bytes=b'KDB-CPU!'
anonymous mmap PTRACE_PEEKDATA=0x215550432d42444b
synthetic ioctl fd=-1 request=0xc0186444: entry rax=-38, exit rax=-9
child exit=0
```

The last line is explicitly an **EBADF synthetic CPU control**, not GPU evidence. At a syscall-entry stop, RAX=-ENOSYS is the entry marker, not the result.

### Actual trace excerpts

All entries below returned zero. Raw byte strings are little-endian argument contents; pointer values are from this run only.

```text
CTX req=0xc0106442 size=16
  in=01000000000000000000000000feffff
  out=01000000000000000000000000feffff
  decoded: ALLOC_CTX op=1 flags=0 priority=-512 -> ctx_id=1

GEM_CREATE req=0xc0206440 size=32
  in=0000010000000000001000000000000002000000000000004100000000000000
  decoded: size=65536 alignment=4096 domain=GTT(2) flags=0x41
  out handle=1
GEM_MMAP req=0xc0086441 size=8
  in=0100000000000000 out=0010560201000000
  decoded: handle=1 -> mmap offset=0x102561000
mmap len=65536 prot=3 flags=1 fd=3 offset=0x102561000
  -> CPUVA=0x7f139b403000
GEM_VA req=0x40406448 size=64
  handle=1 operation=MAP(1) flags=0xe
  GPUVA=0x10000000 BO_offset=0 size=65536

CS req=0xc0186444 size=24 arg=0x7ffebdc3d468
  in=0100000000000000010000000000000060d4c3bdfe7f0000
  ctx=1 bo_list=0 num_chunks=1 flags=0 chunks_ptr=0x7ffebdc3d460
  chunk_id=IB(1) length_dw=8
  IB=(pad=0,flags=0,va_start=268435456,ib_bytes=128,ip_type=1,ip_instance=0,ring=0)
  out=0100000000000000010000000000000060d4c3bdfe7f0000
  returned submission sequence=1

WAIT_CS req=0xc0206449 size=32
  original in=0100000000000000ffffffffffffffff01000000000000000000000001000000
  decoded: seq=1 timeout=UINT64_MAX ip=COMPUTE(1) instance=0 ring=0 ctx=1
  SAFETY timeout replacement: absolute_MONOTONIC_ns=226660984141022
  ret=0 out=0000000000000000000000000000000000000000000000000000000000000000
  decoded completion status=0
```

INFO calls captured before allocation included DEV_INFO query=0x16 (440-byte destination), MEMORY=0x19 (96 bytes), and HW_IP_INFO=2 with GFX/COMPUTE parameters and 40-byte destinations. CTX allocation/free also appeared while `amdgpu_open_auto` examined devices before reopening the selected discrete device. No error was concealed.

**Memory reads at CS entry:**

```text
IB at CS entry process_vm_readv=-1 errno=14 (Bad address)
IB at CS entry PTRACE_PEEKDATA success bytes=128
output BO at CS entry process_vm_readv=-1 errno=14 (Bad address)
output BO at CS entry PTRACE_PEEKDATA success bytes=32
output pre-submit=0000000000000000000000000000000000000000000000000000000000000000
```

Exact 32-dword IB read from the tracee's mapped BO before submission:

```text
c0033702 00100500 10001000 00000000 4b594f47
c0043702 00100500 10001008 00000000 55667788 11223344
c0064900 00200528 20000000 10001010 00000000 c0ffee01 00000000 00000000
c0064900 00200528 60000000 10001018 00000000 00000000 00000000 00000000
c0031000 00000000 00000000 00000000 00000000
```

After WAIT_CS, while the inferior remained stopped:

```text
output BO after WAIT_CS process_vm_readv=-1 errno=14 (Bad address)
output BO after WAIT_CS PTRACE_PEEKDATA success bytes=32
output completed=474f594b00000000887766554433221101eeffc0000000006f7a659d9d140000
AMD_RDNA2_PHASE1_PM4_PROVEN: dev=0x73df magic32=0x4b594f47 magic64=0x1122334455667788 fence32=0xc0ffee01 gpu_ts=22667183094383
GEM_VA UNMAP -> 0; GEM_CLOSE handle=1 -> 0; CTX FREE ctx=1 -> 0
tracee exit=0 submissions=1 memory_methods=['PTRACE_PEEKDATA','process_vm_readv']
```

**Interpretation:** ptrace permission is not the reason for the GEM `process_vm_readv` failure, because ordinary memory was readable and PEEKDATA could read the same GEM address. This is consistent with the distinction between page-pinning reads and TTM/device VMA access callbacks; VMA flags and matching kernel implementation source were not captured, so that underlying implementation explanation remains inferred. The practical fallback is **empirically proven**. No `/proc/pid/mem` fallback was needed.

BO association is `CPUVA = mapped_base + BO_offset + (GPUVA - VA_mapping_base)`, with checked bounds. GPUVA is not directly dereferenceable. Here the output occupied BO offset 4096; timestamps occupied output offset 24. VM_ALWAYS_VALID meant **bo_list_handle=0**, so relying only on a BO_LIST ioctl would miss the resource entirely.

This proves capture for this host-visible GTT BO, not arbitrary VRAM-only/unmapped BOs or coherent snapshots of a concurrently running GPU. Stopping CPU threads does not stop outstanding GPU producers.

### Observed and compiled ABI

The trace observed requests marked “live” below. A CPU-only C helper printed `sizeof`, `offsetof`, and ioctl macros from installed headers, then from the **running kernel's build UAPI**. The versions differ byte-for-byte, so they were checked separately; all values below agreed. Initial compilation against raw kernel headers rejected `__user`/header warnings; the successful command explicitly elided user annotations, without changing headers:

```sh
timeout 15s nice -n 10 cc -Wall -Wextra -Werror abi.c -o abi-installed
timeout 5s ./abi-installed
timeout 15s nice -n 10 cc -Wall -Wextra -Werror \
  -D__EXPORTED_HEADERS__ -D__user= \
  -I /usr/lib/modules/$(uname -r)/build/include/uapi abi.c -o abi-running
timeout 5s ./abi-running
```

| Request | Hex | Argument bytes | Evidence |
|---|---:|---:|---|
| DRM VERSION | `0xc0406400` | 64 | live |
| AMDGPU GEM_CREATE | `0xc0206440` | 32 | live |
| AMDGPU GEM_MMAP | `0xc0086441` | 8 | live |
| AMDGPU CTX | `0xc0106442` | 16 | live |
| AMDGPU BO_LIST | `0xc0186443` | 24 | headers only; not used |
| AMDGPU CS | `0xc0186444` | 24 | live |
| AMDGPU INFO | `0x40206445` | 32 | live |
| AMDGPU GEM_VA | `0x40406448` | **64** | live, accepted |
| AMDGPU WAIT_CS | `0xc0206449` | 32 | live |
| DRM SYNCOBJ_WAIT | `0xc02864c3` | **40** | headers only; not used |
| DRM GEM_CLOSE | `0x40086409` | 8 | live |

Layouts, `field:type@byte-offset`:

```text
GEM_CREATE in (32): bo_size:u64@0 alignment:u64@8 domains:u64@16 domain_flags:u64@24
           out: handle:u32@0 pad:u32@4 (same union allocation)
CTX in (16): op:u32@0 flags:u32@4 ctx_id:u32@8 priority:i32@12
    alloc out: ctx_id:u32@0 pad:u32@4
GEM_MMAP (8): in handle:u32@0 pad:u32@4; out addr_ptr:u64@0 (mmap offset, NOT CPU pointer)
GEM_VA (64): handle:u32@0 pad:u32@4 operation:u32@8 flags:u32@12
             va_address:u64@16 offset_in_bo:u64@24 map_size:u64@32
             vm_timeline_point:u64@40 vm_timeline_syncobj_out:u32@48
             num_syncobj_handles:u32@52 input_fence_syncobj_handles:u64@56
CS in (24): ctx_id:u32@0 bo_list_handle:u32@4 num_chunks:u32@8 flags:u32@12 chunks:u64@16
   out: handle:u64@0
CS chunk (16): chunk_id:u32@0 length_dw:u32@4 chunk_data:u64@8
IB chunk (32): pad:u32@0 flags:u32@4 va_start:u64@8 ib_bytes:u32@16
               ip_type:u32@20 ip_instance:u32@24 ring:u32@28
BO_LIST in (24): operation:u32@0 list_handle:u32@4 bo_number:u32@8 bo_info_size:u32@12 bo_info_ptr:u64@16
BO entry (8): bo_handle:u32@0 bo_priority:u32@4
WAIT_CS in (32): handle:u64@0 timeout:u64@8 ip_type:u32@16 ip_instance:u32@20 ring:u32@24 ctx_id:u32@28
        out: status:u64@0
INFO (32): return_pointer:u64@0 return_size:u32@8 query:u32@12 query_union:16bytes@16
SYNCOBJ_WAIT (40): handles:u64@0 timeout_nsec:i64@8 count_handles:u32@16 flags:u32@20
                   first_signaled:u32@24 pad:u32@28 deadline_nsec:u64@32
```

CS `chunks` points to an **array of u64 pointers**, each pointing to a chunk header, which points to payload bytes. Save union inputs before the kernel overwrites them. This host really accepts the newer 64-byte GEM_VA request; do not downgrade it to a guessed 40-byte request. Conversely, decode other hosts by their actual encoded size/version.

## 3. Timestamp queries, EOP timestamps, measured calibration error

Command: `timeout 15s nice -n 10 python -u query.py`. The helper opened render nodes only and issued INFO DEV_INFO, HW_IP_INFO, and **256** INFO TIMESTAMP calls per GPU.

```text
renderD128:
 device_id=0x73df gpu_counter_freq=100000 kHz max_engine_clock=2855000 kHz
 HW_IP=0 version=(10,0) available_rings=0x1
 HW_IP=1 version=(10,0) available_rings=0xf
 TIMESTAMP first=(226594838187837,22660346616584,226594838499656)
           last=(226594877211758,22660350488624,226594877216758)
 CPU brackets ns min/median/max=4840/4920/311819 span_ns=39028921
 calibration offset_ns=-8627672333.000 anchor_halfwidth_ns=2308.000
 validation midpoint_abs_error_ns median=273.000 max=134631.500
 max_outside_CPU_bracket_ns=0.000

renderD129:
 device_id=0x164e gpu_counter_freq=100000 kHz max_engine_clock=2200000 kHz
 HW_IP=0 version=(10,0) available_rings=0x1
 HW_IP=1 version=(10,0) available_rings=0xf
 TIMESTAMP first=(226594905741377,22663385028608,226594905777827)
           last=(226594944019931,22663388853712,226594944025541)
 CPU brackets ns min/median/max=5600/5710/36450 span_ns=38284164
 calibration offset_ns=-38944514266.500 anchor_halfwidth_ns=2727.500
 validation midpoint_abs_error_ns median=106.000 max=10803.000
 max_outside_CPU_bracket_ns=0.000
```

Tuples are `(CLOCK_MONOTONIC_RAW before_ns, GPU ticks, CLOCK_MONOTONIC_RAW after_ns)`.

**Availability:** INFO query=5, return_size=8 succeeded on both. Counter frequency is **100 MHz, 10 ns/tick**, independent of the reported maximum shader clocks **2855 MHz / 2200 MHz**. The latter are reported maxima, not measured current clocks. INFO HW_IP's coarse `(10,0)` result is not the physical GC revision.

**Calibration actually used:** nominal slope `s=1,000,000/freq_kHz` ns/tick. For each of the first 128 queries, bound offset by `[before - s*gpu, after - s*gpu]`. Intersect those intervals; both intersections were nonempty. Use the intersection midpoint as offset and half-width as short-run uncertainty estimate, then validate on the next 128 samples.

The measured fit intervals were **±2.308 µs** (discrete) and **±2.7275 µs** (integrated). Validation midpoint residuals reached **134.6315 µs / 10.803 µs**, reflecting asymmetric CPU/driver scheduling within broad query brackets; all predicted timestamps remained inside their independently observed CPU brackets. Midpoint residuals are **not measurements of true hardware clock error**. These are only ~39-ms experiments; no long-term drift, suspend/reset continuity, or universal sub-microsecond accuracy is established. Allow a hardware-tick quantization margin, recalibrate periodically, segment discontinuities, and store uncertainty.

### RELEASE_MEM empirical result

The timestamp packet in the captured IB was:

```text
c0064900 00200528 60000000 10001018 00000000 00000000 00000000 00000000
```

Interpretation: PKT3 RELEASE_MEM opcode `0x49`, count=6 (eight total dwords); BOTTOM_OF_PIPE_TS event `0x28`, event index=5, GL2_WB bit21; data_sel=3 (64-bit timestamp), memory destination, address `0x10001018`, no interrupt.

The tracer queried the same device immediately before releasing the CS entry stop and after WAIT_CS:

```text
INFO_TIMESTAMP before CS=22667183079616
EOP written to BO       =22667183094383
INFO_TIMESTAMP after wait=22667183099328
bracketed=True
```

The 19,712-tick bracket is **197.12 µs**, including ptrace/submission/CPU overhead; it is not pure GPU execution time. This directly supports use of INFO and EOP in the same timestamp domain for this discrete GPU/path/run. EOP on the iGPU was not tested. No cross-GPU common epoch should be assumed.

## 4. Counters and SQTT: available evidence versus intentionally untested operations

### Passive module configuration and safe context queries

Command run: iterate `/sys/module/amdgpu/parameters/*`, printing name and readable contents. Selected results:

```text
cwsr_enable=1              sched_policy=0
sched_hw_submission=2      sched_jobs=32
debug_mask=0               enforce_isolation=-1
async_gfx_ring=1           compute_multipipe=-1
num_kcq=-1                 max_num_of_queues_per_device=4096
mcbp=-1                    mes_log_enable=0
uni_mes=1                  user_queue=-1
no_queue_eviction_on_vm_fault=0
queue_preemption_timeout_ms=9000
ppfeaturemask=0xfff7bfff
gpu_recovery=-1            reset_method=-1
runpm=-1                   dpm=-1
```

`gartsize`, `gttsize`, `moverate`, and `vramlimit` reads returned Permission denied. No parameter was changed. No readable parameter named `perfmon` was present; absence is not proof of permission to program any counter.

Safe operations performed with `timeout 8s nice -n 10 python -u kfd_probe.py`:

```text
renderD128 CTX_GET_STABLE_PSTATE op=5 ctx=1 ret=0 out=0000000000000000010000000000000000
renderD129 CTX_GET_STABLE_PSTATE op=5 ctx=1 ret=0 out=0000000000000000010000000000000000
```

Each used an own NORMAL-priority context and freed it afterward. The returned pstate flags were zero/NONE. **CTX SET_STABLE_PSTATE op=6 was never issued.** Normal/LOW context creation is unprivileged; headers explicitly require CAP_SYS_NICE or DRM_MASTER for priorities above NORMAL. Those facts do not answer perf-register access policy.

Additional read-only KFD query:

```text
ioctl(/dev/kfd,0xc0104b28,{op=KFD_IOC_PROFILER_VERSION(2),...})
ret=0 out=0200000001000000000000000000000000
```

This establishes **profiler ABI version 1**, not permission for `KFD_IOC_PROFILER_PMC` op=0. The latter's `{gpu_id,lock,perfcount_enable}` settings were not changed.

### What is and is not established about SQ/GRBM/TCP/TCC

**Host result: unknown, not “blocked.”** No SET_UCONFIG_REG counter-select/reset/start/stop sequence or COPY_DATA PERF sample was submitted. There is therefore no EPERM/EINVAL/GPU-fault result establishing a block, nor a counter value establishing success. `perf_event_paranoid=2` constrains the CPU perf interface; it does not by itself prohibit a render-node PM4 mechanism.

The prior source investigation documents Mesa's user-CS mechanism: per-ASIC selectors and GRBM instance selection, CP_PERFMON controls, queue-specific enables, and COPY_DATA perf-register sampling. Packet opcodes from local assembly are SET_UCONFIG_REG=`0x79`, COPY_DATA=`0x40`, EVENT_WRITE=`0x46`. RDNA2 config-space accesses may need COPY_DATA's PERF path rather than SET_UCONFIG_REG; one generic packet is not a universal register-access API.

Kernel/firmware register policy, effective isolation, global selector interaction, and allowed counter addresses **were not empirically resolved**. Running arbitrary register packets risks a protection fault/hang, and global counter ownership/reset could interfere with desktop clients. No clock/pstate change was permitted. The safe conclusion is a conditional, exclusive profiling feature—not “needs root” and not “works now.”

### Installed Mesa / RGP feasibility

No Vulkan program, vulkaninfo, SQTT trigger, VMID reservation, or profiling lock was run. Installed `/usr/lib/libvulkan_radeon.so` was inspected **as a file**, using `strings` and exact NUL-terminated-token checks:

```text
RADV_THREAD_TRACE_BUFFER_SIZE / RADV_CACHE_COUNTERS_BUFFER_SIZE (diagnostic text)
RADV_THREAD_TRACE_INSTRUCTION_TIMING
RADV_THREAD_TRACE_INSTRUCTION_TIMING_SE_MASK
RADV_THREAD_TRACE_QUEUE_EVENTS
RADV_THREAD_TRACE_CACHE_COUNTERS
RADV_PROFILE_PSTATE
MESA_VK_TRACE
MESA_VK_TRACE_PER_SUBMIT
MESA_VK_TRACE_FRAME
MESA_VK_TRACE_TRIGGER
radv: Failed to reserve VMID for SQTT tracing.
radv: Failed to resize the SQTT buffer.
VK_KHR_performance_query
VK_EXT_calibrated_timestamps
```

Exact token `RADV_THREAD_TRACE\0`: **absent**. Exact `MESA_VK_TRACE\0`, `MESA_VK_TRACE_FRAME\0`, `MESA_VK_TRACE_TRIGGER\0`, `RADV_PROFILE_PSTATE\0`: **present**. Thus blindly copying the legacy `RADV_THREAD_TRACE` environment recipe is not justified for this Mesa build; verify its current `MESA_VK_TRACE=rgp` interface against matching release source before use. Binary strings prove compiled paths, not successful runtime support.

The prior source report describes RADV/ac_sqtt's buffer allocation, VMID/profiling ownership, per-SE trace registers, START/FINISH/status-copy and `.rgp` metadata. Those are ordinary userspace driver operations in supported configurations, not intrinsically root-only. However, reservation/profiling-pstate code may affect device-wide state; SQTT can stall work and consume trace bandwidth. With no verified clock-neutral sequence or exclusive profiling lease, even a “minimal capture” was **not clearly safe under this task's restrictions**, so none was attempted. Matching kernel C implementation sources and Mesa sources were not installed; no claim is made to have audited this exact build's permission checks.

## 5. KFD wave-debug path

### Device and version access: actually verified

```text
/dev/kfd open(O_RDWR|O_CLOEXEC) success
AMDKFD_IOC_GET_VERSION 0x80084b01 -> (1,23)
```

The running kernel's UAPI headers also report 1.23. Kernel config (passive `zgrep`):

```text
CONFIG_DRM_AMDGPU=m
CONFIG_HSA_AMD=y
CONFIG_HSA_AMD_SVM=y
CONFIG_SECURITY_YAMA=y
CONFIG_PERF_EVENTS=y
CONFIG_FTRACE=y
```

### No-root relationship check: actually verified, without queues

A fresh child opened `/dev/kfd` and blocked on a CPU pipe. It created **no GPU queues, no runtime, no allocations, no doorbell mapping**, and issued no wave-debug hardware operation. The parent had CapEff=CapPrm=0. It created a notification pipe and a 16-byte runtime-info destination, then used DBG_TRAP_ENABLE:

```text
untraced own child DBG_TRAP_ENABLE: errno=1 Operation not permitted
own child PTRACE_SEIZE + PTRACE_INTERRUPT succeeded; no KFD queues, no RUNTIME_ENABLE
ptraced own child DBG_TRAP_ENABLE: ret=0
  out=14480e0000000000000000000000000000e6d3bf207f0000100000000500000000
  runtime_info=00000000000000000000000000000000
DBG_TRAP_DISABLE: ret=0
own KFD child reaped; no queues created and no GPU debug hardware operation issued
```

The zeroed runtime-info runtime_state is DISABLED. This disproves the blanket claim that **KFD process debugger attachment requires root on this host**. A ptrace relationship was necessary for this same-user test and sufficient for ENABLE on a runtime-disabled target. It does **not** show that ptrace alone suffices for wave operations or bypasses dumpability/Yama/security policy.

Exact tested DBG_TRAP ABI: ioctl **`0xc0204b26`**, 32 bytes:

```text
pid:u32@0 op:u32@4 union:24bytes@8
ENABLE(op=0) union:
 exception_mask:u64@8 rinfo_ptr:u64@16 rinfo_size:u32@24 dbg_fd:u32@28
DISABLE(op=1): same outer envelope
```

The matching header explicitly documents EPERM for a target not PTRACE_ATTACHED (DISABLE cleanup excepted), EACCES for hardware operations before RUNTIME_ENABLE, ENODEV for unsupported GPUs, and EINVAL for missing debug enablement or unsupported hardware scheduling. Thus **relationship + runtime/queue/hardware support**, not “ptrace only.”

### Both GPU nodes advertise debug support, but live wave control is unverified

Passive commands read `/sys/class/kfd/kfd/topology/nodes/{1,2}/{gpu_id,name,properties}`; masks were decoded using installed `linux/kfd_sysfs.h`, which byte-matched the running kernel build header:

```text
node 1: capability=0x2803a280 debug_prop=0x5d7
node 2: capability=0x2843a280 debug_prop=0x5d7
both:
 TRAP_DEBUG_SUPPORT=True
 TRAP_DEBUG_FIRMWARE_SUPPORTED=True
 WAVE_LAUNCH_TRAP_OVERRIDE=True
 WAVE_LAUNCH_MODE=True
 WATCH_POINTS_SUPPORTED=True
 PRECISE_MEMORY=False
 PRECISE_ALU=False
```

This is positive kernel-advertised capability evidence for Navi 22 and Raphael, beyond the offline report. It is not proof of correct ROCr trap/context-save setup or successful queue suspension/single stepping. No KFD COMPUTE or COMPUTE_AQL queue was created; support for those actual debugger operations remains a separate bring-up test on each device.

The Sapphire fixture's DRM CS IP=COMPUTE **is not a KFD queue**. KFD does not automatically make that DRM queue visible to its snapshots or retrofit runtime/trap state.

ROCm userspace checks:

```text
command -v rocgdb / rocminfo / rocprof / rocprofv3: no result
/opt/rocm: absent
/usr/bin/rocgdb, /usr/bin/rocminfo: absent
/usr/lib/libhsa-runtime64.so, /usr/lib/libamd-dbgapi.so: absent
pacman package scan: no matching installed ROCm/HSA/HIP runtime tools found
```

### TBA/TMA

The public **KFD** SET_TRAP_HANDLER request is `0x40184b13`, 24 bytes:

```text
tba_addr:u64@0 tma_addr:u64@8 gpu_id:u32@16 pad:u32@20
```

It was not issued. A KFD trap-handler/runtime path is a plausible unprivileged implementation route, subject to the actual CWSR/TTMP/runtime ABI. It is **not** a graphics-queue SET_TBA API. Stock DRM CS here exposes no established process-safe graphics-wave debugger/trap-registration interface. Arbitrarily programming privileged TBA/TMA-related state in graphics PM4 is not an acceptable substitute; root alone does not turn it into a supported isolated API. Graphics stepping needs a supported driver extension/kernel integration or a separately isolated device/runtime architecture.

## 6. Ordered implementation plan for Defogger

### A. Works unprivileged now (scope demonstrated above)

1. **Preflight/device identity.** Select an explicit render node by sysfs PCI identity, verify DRM VERSION, retain physical GC IP and KFD target separately. Deny card nodes. Restrict tracing to spawned descendants; scan for competing GPU work before every bounded experiment. Do not equate group membership with access. Use wall, memory, packet, queue and capture-byte budgets; never recover by reset.
2. **Assembly syscall recorder.** On x86-64 use fork/execve, ptrace(101), wait4(61), PTRACE_SYSCALL, GETREGS, TRACESYSGOOD, EXITKILL, plus explicit signal/exec/restart handling. Track openat(257), close(3), dup variants, mmap(9), munmap(11), ioctl(16); ioctl arguments are RDI/RSi/RDX and result RAX. Add clone/fork lifetime handling before supporting multithreaded targets. Prefer explicit syscall-stop information to fragile entry/exit alternation in production.
3. **Copy complete pointer graphs at the correct phase.** Implement the tested AMDGPU ioctl profile above. Save create/submit input unions at entry and returned IDs/fences at exit. Track fd/file-description lifetime, GEM handles, mmap offsets, CPU mappings, GPUVA ranges and unmaps. Follow CS pointer-array -> chunk -> payload with checked multiplication, depth, and byte limits.
4. **Robust memory capture.** Try process_vm_readv(310) for ordinary memory; on mapped GEM EFAULT use PTRACE_PEEKDATA, as proven here. Capture only mapped/authorized ranges; preserve explicit unavailable/read-error records for other BOs. Snapshot all tracked VM_ALWAYS_VALID allocations, not just BO_LIST. Wait for producers/coherency before promising completed data, and mark CPU-stop-only snapshots as potentially racing GPU work. Optimize later with an optional cooperative copy/ring hook rather than assuming page-pinning access will start working.
5. **Connect existing KHD decode.** Feed immutable captured bytes to the validated KHD1/PM4 decoder; use RDNA2 generation masks and preserve unknown words. The exact trace exercises WRITE_DATA(0x37), RELEASE_MEM(0x49), NOP(0x10), and COMPUTE IP=1. Add a one-workgroup shader fixture separately before claiming dispatch/wave coverage. Never interpret SDMA packets as PM4.
6. **Timeline.** INFO(0x40206445) TIMESTAMP=5, DEV_INFO=0x16 and gpu_counter_freq@28; CLOCK_MONOTONIC_RAW(4) brackets with per-device interval/error metadata. Convert at measured 10 ns/tick. Optional cooperative RELEASE_MEM boundaries must write only owned aligned BO memory; follow with tested WAIT_CS completion. Use CLOCK_MONOTONIC(1), not RAW, for absolute DRM wait deadlines; decode 40-byte syncobj waits when actually encountered. Recalibrate/segment on discontinuities. Do not label ioctl latency as execution latency.

### B. Needs a KFD/runtime path (not inherently root; not yet wave-verified)

7. **KFD attachment backend first, no waves.** Reproduce the verified no-root relationship check, then versioned runtime/device/queue snapshots. Required tested requests: GET_VERSION=`0x80084b01`, DBG_TRAP=`0xc0204b26` ENABLE=0/DISABLE=1. Use a debugger notification pipe, checked runtime-info sizes and mandatory cleanup.
8. **Separate minimal KFD compute inferior.** Implement the process VM/queue bootstrap and runtime/trap/context-save ABI rather than pretending DRM CS is KFD. Header-compiled requests on this host:

   ```text
   ACQUIRE_VM          0x40084b15 (drm_fd,gpu_id)
   ALLOC_MEMORY_OF_GPU 0xc0284b16
   MAP_MEMORY_TO_GPU   0xc0184b18
   CREATE_QUEUE        0xc0604b02
   DESTROY_QUEUE       0xc0084b03
   SET_TRAP_HANDLER    0x40184b13
   RUNTIME_ENABLE      0xc0104b25 (r_debug:u64,mode_mask:u32,capabilities_mask:u32)
   ```

   RUNTIME_ENABLE must precede active queues as required by its ABI; handle its debugger/runtime handshake, not a blocking ad-hoc call. Start with one bounded compute/AQL dispatch, owned doorbell/ring/context-save allocations, and no global debug state. Test each GPU independently, preserving the discrete KFD target/GC distinction. If using ROCdbgapi/ROCr as a reference, arrange tools explicitly; none are installed now. Production Defogger remains pure assembly.
9. **Only then wave control.** DBG_TRAP GET_DEVICE_SNAPSHOT=14, GET_QUEUE_SNAPSHOT=13, QUERY_DEBUG_EVENT=11, QUERY_EXCEPTION_INFO=12; SUSPEND_QUEUES=6/RESUME_QUEUES=7; wave launch override=4/mode=5. Gate every hardware operation on negotiated per-node capability/runtime readiness. Implement finally-path resume/disable/queue destruction. Do not promise precise memory/ALU operations that these capability bits explicitly do not advertise.

### C. Exclusive profiling needed; privilege status still unresolved

10. **Counters/SQTT as a distinct opt-in backend, not baseline debugging.** First audit matching Mesa 26.2.5/kernel 7.2.15 sources for clock-neutral ownership and permitted per-ASIC register paths. KFD PROFILER=`0xc0104b28` VERSION op=2 works, but PMC op=0 was not tested. CTX GET_STABLE_PSTATE op=5 works; SET op=6 is forbidden in this session. DRM VM=`0xc0086453` exists in headers; VMID reservation was not tried. Acquire an explicit exclusive profiling lease before any selector writes/resets or trace enables. If ownership necessarily changes clocks/power or contends with other clients, stop rather than work around it.
11. **Then one vetted counter or one-frame SQTT capture.** Use generation-correct SET_UCONFIG_REG/COPY_DATA PERF paths and exact status/overflow checks, not arbitrary register probing. Port a bounded Mesa sequence with timeout/fence and owned BOs; record overhead and restore only owned state. Confirm actual modern Mesa trigger semantics before invoking RGP capture. Failure must be reported as its actual errno/status, not converted into “root required.” Root is neither demonstrated necessary nor sufficient for this feature here.

### D. Needs admin setup or kernel/driver changes; forbidden in this investigation

12. **Kernel scheduler/IRQ trace observability** may need tracefs ACL/capability/admin setup; this investigation did not request or enable it. **Process-safe graphics-wave stop/step/TBA/TMA control** needs a supported driver/kernel interface beyond the tested render-node UAPI. Raw MMIO/debugfs, mmiotrace, BAR/VFIO ownership changes and recovery/reset work belong to a separately authorized isolated lab device, never either live display GPU. No implementation should silently escalate or change sysctls/module parameters to make these paths work.

## Completion

The strongest new empirical findings are the **GEM PEEKDATA fallback**, successful **raw user PM4 EOP timestamps**, measured **100-MHz per-device clocks/calibration bounds**, and **no-root KFD process debug attach after ptrace**, together with positive debug-capability bits for both devices. Counters/SQTT and real KFD wave control remain explicitly unverified, with bounded next steps rather than invented results.
